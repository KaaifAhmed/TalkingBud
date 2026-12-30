import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../data/database/app_database.dart';
import 'google_auth_service.dart';

/// Versioned snapshot manifest stored alongside `talkingbud_backup.db` in
/// Google Drive `appDataFolder`.
class BackupManifest {
  const BackupManifest({
    required this.schemaVersion,
    required this.exportedAt,
    required this.deviceId,
    required this.sha256,
  });

  final int schemaVersion;
  final DateTime exportedAt;
  final String deviceId;
  final String sha256;

  Map<String, dynamic> toJson() => {
    'schemaVersion': schemaVersion,
    'exportedAt': exportedAt.toUtc().toIso8601String(),
    'deviceId': deviceId,
    'sha256': sha256,
  };

  factory BackupManifest.fromJson(Map<String, dynamic> json) {
    return BackupManifest(
      schemaVersion: (json['schemaVersion'] as num).toInt(),
      exportedAt: DateTime.parse(json['exportedAt'].toString()).toUtc(),
      deviceId: json['deviceId']?.toString() ?? '',
      sha256: json['sha256']?.toString() ?? '',
    );
  }
}

/// Metadata describing an existing remote backup in `appDataFolder`.
class RemoteBackupInfo {
  const RemoteBackupInfo({
    required this.dbFileId,
    required this.manifestFileId,
    required this.manifest,
    this.modifiedTime,
    this.sizeBytes,
  });

  final String dbFileId;
  final String manifestFileId;
  final BackupManifest manifest;
  final DateTime? modifiedTime;
  final int? sizeBytes;
}

/// Data-layer adapter for versioned Google Drive `appDataFolder` backup and
/// safe atomic restore with SHA-256 verification and rollback protection.
///
/// Privacy (`NFR-07`): only the local SQLite file containing the 5 derived
/// entities is uploaded; raw audio and full transcripts are never persisted
/// or uploaded.
class DriveSyncAdapter {
  DriveSyncAdapter({
    required GoogleAuthService authService,
    FlutterSecureStorage? storage,
    Uuid? uuid,
  }) : _auth = authService,
       _storage = storage ?? const FlutterSecureStorage(),
       _uuid = uuid ?? const Uuid();

  static const String manifestFileName = 'talkingbud_manifest.json';
  static const String backupFileName = 'talkingbud_backup.db';

  static const String _deviceIdKey = 'talkingbud_device_id';
  static const String _lastBackupAtKey = 'talkingbud_last_backup_at';
  static const String _backupEnabledKey = 'talkingbud_drive_backup_enabled';

  final GoogleAuthService _auth;
  final FlutterSecureStorage _storage;
  final Uuid _uuid;

  Timer? _debounceTimer;
  bool _isSyncing = false;

  Future<String> getOrCreateDeviceId() async {
    final existing = await _storage.read(key: _deviceIdKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final generated = _uuid.v4();
    await _storage.write(key: _deviceIdKey, value: generated);
    return generated;
  }

  Future<DateTime?> getLastBackupAt() async {
    final raw = await _storage.read(key: _lastBackupAtKey);
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw)?.toUtc();
  }

  Future<bool> isBackupEnabled() async {
    final raw = await _storage.read(key: _backupEnabledKey);
    return raw == 'true';
  }

  Future<void> setBackupEnabled(bool enabled) async {
    await _storage.write(
      key: _backupEnabledKey,
      value: enabled ? 'true' : 'false',
    );
  }

  /// Queries `appDataFolder` for `talkingbud_manifest.json` and
  /// `talkingbud_backup.db` without downloading the full database.
  Future<RemoteBackupInfo?> checkRemoteBackup({
    bool interactive = true,
  }) async {
    final driveApi = await _auth.getDriveApi(interactive: interactive);
    if (driveApi == null) {
      if (interactive) {
        throw StateError('Google Drive authorization is required.');
      }
      return null;
    }
    return _findRemoteBackup(driveApi);
  }

  /// Checkpoints and closes SQLite, builds a versioned manifest + SHA-256
  /// checksum, uploads/updates both files in `appDataFolder`, and reopens SQLite.
  Future<BackupManifest?> backupNow({bool interactive = true}) async {
    if (_isSyncing) return null;
    _isSyncing = true;
    try {
      final driveApi = await _auth.getDriveApi(interactive: interactive);
      if (driveApi == null) {
        if (interactive) {
          throw StateError('Google Drive authorization is required.');
        }
        return null;
      }

      final dbPath = await AppDatabase.databasePath();
      final dbFile = File(dbPath);
      if (!await dbFile.exists()) {
        throw StateError('No local database found to back up.');
      }

      // 1. Flush WAL pages and close active DB handle before reading bytes.
      Uint8List dbBytes;
      try {
        await AppDatabase.checkpointWal();
        await AppDatabase.close();
        dbBytes = await dbFile.readAsBytes();
      } finally {
        await AppDatabase.open();
      }

      // 2. Build versioned manifest and SHA-256 checksum.
      final digest = sha256.convert(dbBytes).toString();
      final now = DateTime.now().toUtc();
      final manifest = BackupManifest(
        schemaVersion: AppDatabase.schemaVersion,
        exportedAt: now,
        deviceId: await getOrCreateDeviceId(),
        sha256: digest,
      );
      final manifestBytes = Uint8List.fromList(
        utf8.encode(jsonEncode(manifest.toJson())),
      );

      // 3. Create or update DB file and manifest in `appDataFolder`.
      await _upsertAppDataFile(
        driveApi: driveApi,
        name: backupFileName,
        bytes: dbBytes,
        contentType: 'application/x-sqlite3',
      );
      await _upsertAppDataFile(
        driveApi: driveApi,
        name: manifestFileName,
        bytes: manifestBytes,
        contentType: 'application/json',
      );

      // 4. Record backup timestamp locally.
      await _storage.write(
        key: _lastBackupAtKey,
        value: now.toIso8601String(),
      );
      await setBackupEnabled(true);
      return manifest;
    } finally {
      _isSyncing = false;
    }
  }

  /// Downloads the remote backup to a staging file, verifies schema version
  /// and SHA-256 checksum, and performs an atomic swap with `.bak` rollback.
  Future<BackupManifest> restoreFromDrive({bool interactive = true}) async {
    if (_isSyncing) {
      throw StateError('A Drive sync operation is already in progress.');
    }
    _isSyncing = true;
    File? stagingFile;
    File? backupCopyFile;
    try {
      final driveApi = await _auth.getDriveApi(interactive: interactive);
      if (driveApi == null) {
        throw StateError('Google Drive authorization is required.');
      }

      final remote = await _findRemoteBackup(driveApi);
      if (remote == null) {
        throw StateError('No TalkingBud backup was found in Google Drive.');
      }

      // Validate schema version before downloading the full DB.
      if (remote.manifest.schemaVersion > AppDatabase.schemaVersion) {
        throw StateError(
          'This backup uses a newer database schema '
          '(v${remote.manifest.schemaVersion}). Please update TalkingBud '
          'before restoring.',
        );
      }

      // Download DB bytes to a staging temp file.
      final tempDir = await getTemporaryDirectory();
      stagingFile = File(p.join(tempDir.path, 'talkingbud_restore.tmp'));
      if (await stagingFile.exists()) {
        await stagingFile.delete();
      }
      final media =
          await driveApi.files.get(
                remote.dbFileId,
                downloadOptions: drive.DownloadOptions.fullMedia,
              )
              as drive.Media;
      final downloadedBytes = await _readStreamBytes(media.stream);

      // Verify integrity before touching live data.
      final actualHash = sha256.convert(downloadedBytes).toString();
      if (actualHash != remote.manifest.sha256) {
        throw StateError(
          'Backup integrity check failed (SHA-256 mismatch). '
          'Your local data was not modified.',
        );
      }
      await stagingFile.writeAsBytes(downloadedBytes, flush: true);

      // Atomic swap with rollback.
      final dbPath = await AppDatabase.databasePath();
      final liveDbFile = File(dbPath);
      backupCopyFile = File('$dbPath.bak');
      final walFile = File('$dbPath-wal');
      final shmFile = File('$dbPath-shm');

      await AppDatabase.close();
      final hadLiveDb = await liveDbFile.exists();
      try {
        if (hadLiveDb) {
          if (await backupCopyFile.exists()) {
            await backupCopyFile.delete();
          }
          await liveDbFile.copy(backupCopyFile.path);
        }
        if (await walFile.exists()) await walFile.delete();
        if (await shmFile.exists()) await shmFile.delete();

        // Replace live database with verified staging copy.
        if (await liveDbFile.exists()) {
          await liveDbFile.delete();
        }
        await stagingFile.copy(liveDbFile.path);

        // Reopen SQLite (runs any forward migrations) and sanity-check schema.
        final reopened = await AppDatabase.open();
        await reopened.rawQuery('SELECT COUNT(*) FROM learners');

        await _storage.write(
          key: _lastBackupAtKey,
          value: remote.manifest.exportedAt.toUtc().toIso8601String(),
        );
        await setBackupEnabled(true);
        return remote.manifest;
      } catch (e) {
        // Roll back to previous database on any swap/open error.
        await AppDatabase.close();
        if (hadLiveDb && await backupCopyFile.exists()) {
          await backupCopyFile.copy(liveDbFile.path);
        }
        await AppDatabase.open();
        rethrow;
      } finally {
        if (await backupCopyFile.exists()) {
          await backupCopyFile.delete();
        }
      }
    } finally {
      if (stagingFile != null && await stagingFile.exists()) {
        await stagingFile.delete();
      }
      _isSyncing = false;
    }
  }

  /// Schedules a debounced, non-blocking background backup after a session ends
  /// (only when Drive backup is enabled).
  void schedulePostSessionBackup({
    Duration delay = const Duration(seconds: 2),
    VoidCallback? onCompleted,
    void Function(Object error)? onError,
  }) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(delay, () async {
      try {
        final enabled = await isBackupEnabled();
        if (!enabled) return;
        await backupNow(interactive: false);
        onCompleted?.call();
      } catch (e) {
        debugPrint('Background Drive backup skipped/failed: $e');
        onError?.call(e);
      }
    });
  }

  void dispose() {
    _debounceTimer?.cancel();
  }

  Future<RemoteBackupInfo?> _findRemoteBackup(drive.DriveApi driveApi) async {
    final dbFile = await _findAppDataFile(driveApi, backupFileName);
    final manifestFile = await _findAppDataFile(driveApi, manifestFileName);
    if (dbFile?.id == null || manifestFile?.id == null) {
      return null;
    }

    final manifestMedia =
        await driveApi.files.get(
              manifestFile!.id!,
              downloadOptions: drive.DownloadOptions.fullMedia,
            )
            as drive.Media;
    final manifestBytes = await _readStreamBytes(manifestMedia.stream);
    final manifestJson =
        jsonDecode(utf8.decode(manifestBytes)) as Map<String, dynamic>;

    return RemoteBackupInfo(
      dbFileId: dbFile!.id!,
      manifestFileId: manifestFile.id!,
      manifest: BackupManifest.fromJson(manifestJson),
      modifiedTime: dbFile.modifiedTime,
      sizeBytes: int.tryParse(dbFile.size ?? ''),
    );
  }

  Future<drive.File?> _findAppDataFile(
    drive.DriveApi driveApi,
    String fileName,
  ) async {
    final list = await driveApi.files.list(
      spaces: 'appDataFolder',
      q: "name = '$fileName' and trashed = false",
      $fields: 'files(id, name, modifiedTime, size)',
    );
    final files = list.files;
    if (files == null || files.isEmpty) return null;
    return files.first;
  }

  Future<void> _upsertAppDataFile({
    required drive.DriveApi driveApi,
    required String name,
    required Uint8List bytes,
    required String contentType,
  }) async {
    final existing = await _findAppDataFile(driveApi, name);
    final media = drive.Media(
      Stream<List<int>>.value(bytes),
      bytes.length,
      contentType: contentType,
    );
    if (existing?.id != null) {
      await driveApi.files.update(
        drive.File(),
        existing!.id!,
        uploadMedia: media,
      );
    } else {
      await driveApi.files.create(
        drive.File(name: name, parents: const ['appDataFolder']),
        uploadMedia: media,
      );
    }
  }

  Future<Uint8List> _readStreamBytes(Stream<List<int>> stream) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }
}
