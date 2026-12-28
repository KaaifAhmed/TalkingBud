### Scope & Architectural Guardrails

* **Target platform:** **Android only** for this migration (ignore iOS, Web, Windows, macOS, and Linux until a future phase).
* **Core separation of concerns:** Move the backend's existing **Profile Module**, **Conversation Module**, **Coaching Filter**, **no-interruption / turn-handling logic**, and **Recap / Progress calculation** directly into Flutter's domain/logic layer—do *not* rely on AI prompts to enforce coaching rules.
* **Privacy boundary (`NFR-07`):** Keep raw audio and full transcripts in memory only during active sessions; persist only the 5 derived entities (`Learner`, `ConversationSession`, `CoachingMoment`, `ConversationRecap`, `ProgressAggregate`) in local SQLite.
* **Preserve testability:** Keep the deterministic mock voice provider behind the same `VoiceConversationProvider` abstraction so widget and flow tests continue to run offline.

---

### Phase 1: Unlink the Backend & Move Logic Into Flutter (Temporary API Key)

**Goal:** A standalone, Android-only Flutter app with zero dependency on the FastAPI server, reproducing all current backend behaviors locally.

1. **Audit & mirror backend contracts**
* Inspect `backend/app/profile/`, `backend/app/conversation/`, and `docs/contracts/` to list every responsibility, entity field, validation rule, coaching filter heuristic, and recap/progress aggregation formula currently executed on the server.
* Keep the `backend/` folder untouched as a reference until Phase 1 passes end-to-end testing (do not delete it first).


2. **Introduce local SQLite persistence**
* Add a local SQLite layer in Flutter modeling the 5 derived entities (`Learner`, `ConversationSession`, `CoachingMoment`, `ConversationRecap`, `ProgressAggregate`) with schema versioning from day one.
* Replace REST calls for profile, dashboard, history, and feedback flagging with local repository calls behind clean interfaces.


3. **Port domain logic & coaching rules to Flutter**
* Move the Profile and Conversation orchestration logic (session lifecycle, topic selection, meaning-first / no-interruption guards, level-aware/uncertainty-aware Coaching Filter, flagging, recap generation, and progress aggregation) into a dedicated Flutter logic/domain layer.
* Ensure the UI layer only talks to this logic layer and has no direct access to SQLite or AI transport code.


4. **Replace backend WebSocket with direct Gemini Live client**
* Implement `VoiceConversationProvider` in Flutter so it connects directly to the Gemini Live API over WebSocket using a **temporary, dev-only API key** loaded via environment/build configuration (never hardcode in committed source).
* Keep the deterministic mock provider implementing the same interface.
* Confirm streaming audio capture/playback, real-time transcripts, session teardown, and recoverable error states work on an Android device/emulator.


5. **Phase 1 Exit Criteria**
* App launches, onboards, runs a live conversation with coaching + recap, saves history, updates the dashboard, and records feedback flags with `backend/` stopped.
* Automated tests pass using the mock provider.



---

### Phase 2: Build the Cloudflare Worker Token-Broker & Remove the Embedded Key

**Goal:** Replace the temporary Flutter API key with Google Sign-In verification, per-user rate limiting, and short-lived ephemeral tokens.

1. **Create the Cloudflare Worker + D1 service**
* Set up a minimal stateless Worker backed by a D1 database for per-user daily/session rate-limit counters.
* Expose a single token-minting endpoint that:
1. Validates the client's Google Sign-In ID token.
2. Checks and increments the user's quota in D1 (handling daily reset errors cleanly).
3. Calls the Gemini Live ephemeral-token provisioning endpoint (`v1beta`, keeping the permanent API key only in Worker secrets).
4. Returns the short-lived ephemeral token with no-store cache headers.


* Do *not* proxy audio or WebSocket frames through the Worker.
* Keep non-Live structured coaching/recap requests aligned with the auth path you choose (either short-lived/scoped auth or a lightweight separate Worker route if you want zero client-side key exposure).


2. **Integrate Google Sign-In & ephemeral token flow in Android**
* Configure Android OAuth client credentials (package name + debug/release SHA-1 fingerprints) in Google Cloud Console.
* Update Flutter's `VoiceConversationProvider` to fetch a fresh ephemeral token from the Worker right before opening a Live WebSocket session.
* Handle token expiry/session-start windows gracefully (retry/re-mint cleanly on network drops or reconnects).


3. **Purge temporary secrets**
* Remove the temporary API key configuration from Flutter and verify no permanent secret exists in the Android build/bundle.


4. **Phase 2 Exit Criteria**
* Android app authenticates via Google Sign-In, obtains ephemeral tokens from Cloudflare Workers, enforces rate limits (verified by hitting a low test cap), and completes live voice sessions directly with Gemini Live.



---

### Phase 3: Google Drive `appDataFolder` Backup & Restore (Android)

**Goal:** Zero-server-DB backup and cross-device restore using the user's own Google Drive `appDataFolder`.

1. **Configure Drive API access**
* Enable Google Drive API in Google Cloud Console and request the `drive.appdata` scope during Drive backup opt-in (keep offline-first local usage working even if the user hasn't backed up yet).


2. **Implement a `SyncAdapter` in Flutter's data layer**
* **Backup flow:** Safely flush/checkpoint local SQLite before reading, package a versioned snapshot with metadata (`schemaVersion`, `exportedAt`, checksum), and create or update the file inside `appDataFolder`.
* **Restore flow:** Query `appDataFolder` on a new device, compare snapshot timestamp/schema against local state (prompt before overwriting newer local data), download to a temporary staging file, validate integrity, perform an atomic swap with a rollback copy, and reopen the DB.
* Verify raw audio and full transcripts are excluded from backups (`NFR-07`).


3. **Trigger policy & UX**
* Trigger backups on spaced/meaningful events (e.g., manual button, post-session completion when online, or periodic check) and surface clear status/error states in settings.


4. **Phase 3 Exit Criteria**
* User completes sessions on Android Device A, triggers backup, signs into the same Google account on Device B (or clean reinstall), restores, and sees exact profile, history, recaps, and dashboard state.



---

### Phase 4: Final Cleanup & Stabilization

* Archive or remove `backend/` once all functionality and parity checks are confirmed.
* Update `README.md` and `docs/` to reflect the Android-only scope, finalized **TalkingBud** naming, local-first + Cloudflare Worker architecture, and `drive.appdata` backup contract.
* Run a final check on Android release build, OAuth release SHA-1, error recovery under poor network, and rate-limit behavior.