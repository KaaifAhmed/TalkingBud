# TalkingBud Solution Architecture

**Version:** 1.0  
**Status:** Phase 2 — Solution Design (Finalized Architecture)  
**Target Platform:** Android only (iOS deferred to a future phase)  
**Source:** [docs/srs.md](srs.md)  

## 1. Architectural Overview

TalkingBud uses a **fully-mobile, local-first, BYOC (Bring Your Own Cloud)** architecture built with **Flutter (Android)**, paired with a **minimal Cloudflare Workers + D1 token-broker** for authenticated, rate-limited access to Cloud AI. There is no application backend server, no central user database, and no server-side audio proxy.

All domain logic—including **meaning-first / no-interruption turn handling**, the **Coaching Filter**, **session recap generation**, and **progress aggregation**—lives inside the Flutter app's Logic Layer rather than being delegated to AI prompts.

```
┌──────────────────────────────────────────────────────────┐
│              Flutter Android Application                 │
│                                                          │
│  1. Application Layer (UI / Presentation)                │
│     - Google Sign-In & optional Drive appDataFolder opt-in│
│     - Live Conversation UI (avatar, mic/audio, live      │
│       transcripts, non-intrusive coaching display,       │
│       recoverable error states)                          │
│     - Recap Cards, Dashboard, History & Profile UI       │
│                                                          │
│  2. Logic Layer (Domain & Orchestration)                 │
│     - Session & Profile Manager (FR-01–04)               │
│     - Live Conversation & Coaching Engine (FR-05–16)     │
│       * Meaning-first, no-interruption (BR-01–03)        │
│       * Level-aware, uncertainty-aware Coaching Filter   │
│         enforced locally in app code (BR-04–06)          │
│     - Recap & Progress Engine (FR-17–24)                 │
│                                                          │
│  3. AI Layer (Provider-agnostic VoiceConversationProvider)│
│     - Direct Gemini Live WebSocket client (using         │
│       short-lived ephemeral tokens)        │
│     - Deterministic mock voice provider (tests/dev)      │
│                                                          │
│  4. Data Layer (Local SQLite + BYOC Sync)                │
│     - Local SQLite DB (5 derived entities, offline-first)│
│     - Versioned Google Drive Sync Adapter (appDataFolder)│
└──────────────┬───────────────────────────┬───────────────┘
               │                           │
               │ (1) Google ID Token       │ (3) Spaced Backup/Restore
               ▼                           ▼
┌────────────────────────────┐   ┌─────────────────────────┐
│  Cloudflare Worker         │   │   User's Google Drive   │
│  (Token-Broker)            │   │  (appDataFolder /       │
│  - Verifies Google Token   │   │   versioned snapshot)   │
│  - Enforces rate limits    │   └─────────────────────────┘
│    via Cloudflare D1       │
│  - Mints short-lived       │
│    Gemini Live token       │
│  - No audio proxying       │
└──────────────┬─────────────┘
               │ (2) Direct Client-to-Gemini WebSocket
               ▼
┌────────────────────────────┐
│     Gemini Live API        │
│  (v1beta Ephemeral Auth)   │
└────────────────────────────┘

```

## 2. Technology Stack

| Layer | Technology Choice | Rationale |
| --- | --- | --- |
| **Mobile Framework** | **Flutter (Android only)** | Single codebase, strong audio/mic plugin ecosystem, responsive mobile-first UI (`NFR-02`). iOS, web, and desktop are out of scope for v1.0. |
| **Local Persistence** | **SQLite** (e.g., `drift` or `sqflite`) | Relational structure fits the 5 SRS entities, supports offline-first usage, and simplifies `ProgressAggregate` queries. |
| **Cloud Backup (BYOC)** | **Google Drive `appDataFolder`** (`drive.appdata`) | Zero backend DB cost; user owns their data; hidden from the user's main Drive UI (`NFR-06`). |
| **AI Inference** | **Google Gemini Live API** (WebSocket, `v1beta`) | Low-latency direct client-to-AI voice streaming and transcripts without heavy on-device models. |
| **Token-Broker & Quotas** | **Cloudflare Workers + D1** | Stateless edge function verifies Google ID tokens, enforces per-user daily rate limits in D1, and mints short-lived ephemeral tokens so permanent API keys are never embedded in the APK. |
| **Local Testing** | **Deterministic Mock Voice Provider** | Implements `VoiceConversationProvider` for fast, offline widget and audio tests. |

## 3. Module Responsibilities & Requirements Mapping

### 3.1 Application Layer (Flutter UI)

* **Responsibilities:**
* Google Sign-In onboarding and optional Drive `appDataFolder` backup opt-in.
* Main home live conversation view with animated AI avatar, microphone capture, audio playback, and live transcript box (`NFR-02`).
* Profile setup and feedback-preference controls (`FR-01`, `FR-14`).
* Topic/scenario selection or suggestion (`FR-03`).
* Non-intrusive display of in-conversation coaching and unhelpful-feedback reporting (`FR-07`, `FR-10`, `FR-16`).
* Post-conversation recap cards (`FR-17`–`FR-20`), previous conversation history, and progress dashboard (`FR-21`–`FR-23`).
* Recoverable error states when live interaction, token minting, or network fails (`FR-08`, `NFR-05`).


* **Boundaries:** Communicates only with the Logic Layer; has no direct access to SQLite, Drive APIs, Cloudflare Worker endpoints, or Gemini endpoints.

### 3.2 Logic Layer (Domain & Orchestration)

* **Session & Profile Manager (`FR-01`–`FR-04`):**
* Manages `Learner` profiles (`name`, `nativeLanguage`, `targetLanguage = "en"`, `proficiencyLevel`, `interests`, `feedbackPreference`, `createdAt`).
* Provides curated/suggested topics and manages `ConversationSession` lifecycle (`active`, `completed`, `interrupted`/`failed`).


* **Live Conversation & Coaching Engine (`FR-05`–`FR-16`):**
* Orchestrates multi-turn voice interaction via the AI Layer.
* Enforces **meaning-first** responses (`BR-02`) and **no-interruption** while the learner is speaking (`FR-07`, `BR-03`) inside app logic.
* Applies the **Coaching Filter** (`FR-10`–`FR-15`, `BR-04`–`BR-06`) deterministically in Flutter: selects high-value, level-appropriate issues (`grammar`, `vocabulary`, `naturalness`, `communication_clarity`), distinguishes corrections from naturalness suggestions, suppresses confident corrections when confidence is low, and respects `feedbackPreference`.
* Emits `CoachingMoment` records.


* **Recap & Progress Engine (`FR-17`–`FR-24`):**
* Generates `ConversationRecap` cards on session completion (`BR-07`).
* Handles learner flags on `CoachingMoment` and `ConversationRecap` items (`FR-16`, `FR-20`).
* Computes `ProgressAggregate` (`activityMeasures`, `recurringPatternSummary`, `strengthSummary`, `suggestedFocus`) and contextualizes trends with speaking activity (`FR-22`).



### 3.3 AI Layer & Cloudflare Workers Token-Broker

* **Provider-agnostic `VoiceConversationProvider`:** Abstracts live voice sessions, transcript streams, and mock testing so providers can be swapped without changing the Logic Layer.
* **Direct Client-to-Gemini Live Transport:** Opens a WebSocket directly to the Gemini Live API using the short-lived ephemeral token minted by the Worker; raw audio never transits the Worker.
* **Serverless Token-Broker (Cloudflare Worker + D1):**
* Holds the permanent Gemini API key exclusively in Worker secrets.
* Verifies the learner's Google Sign-In ID token on every request.
* Enforces per-user daily/session rate limits using **Cloudflare D1** counters (failing cleanly until midnight UTC reset when free-tier daily limits are reached).
* Requests and returns a single-use, short-lived ephemeral token from the Gemini Live provisioning endpoint (`v1beta`).


* **Roles:** Conversational Partner (meaning-first replies), Coaching Evaluator (structured input to the local Coaching Filter), and Recap Summarizer.

### 3.4 Data Layer (SQLite + Google Drive `appDataFolder`)

* **Local SQLite Store:** Owns offline-first persistence of the 5 derived entities (`Learner`, `ConversationSession`, `CoachingMoment`, `ConversationRecap`, `ProgressAggregate`) with explicit schema versioning.
* **Google Drive Sync Adapter (`drive.appdata`):**
* **Backup:** Flushes/checkpoints SQLite before reading, packages a versioned snapshot with metadata (`schemaVersion`, `exportedAt`, checksum), and creates or updates the file inside `appDataFolder`.
* **Restore:** On a new Android device signed into the same Google account, checks remote metadata, prompts before overwriting newer local data, downloads to a temporary staging file, verifies integrity, and performs an atomic swap with rollback protection.
* **Sync Cadence:** Triggered on spaced events (manual action, post-session completion when online, or periodic check).



## 4. Data & Privacy Boundaries

* **Persisted Entities (SRS Section 8):** `Learner`, `ConversationSession`, `CoachingMoment`, `ConversationRecap`, `ProgressAggregate`.
* **Ephemeral Artifacts (`NFR-06`, `NFR-07`):** Raw audio and full conversation transcripts are processed in-memory during the active session and discarded once the session ends and `ConversationRecap` is generated. They are never written to SQLite, Google Drive, or Cloudflare D1.
* **Worker Data Minimization:** Cloudflare D1 stores only minimal rate-limit counters keyed by verified user identifier and date/window—no profiles, transcripts, or audio.
* **Observability (`NFR-08`):** Interaction failures, response latency, feedback display rates, and unhelpful-feedback flag rates are tracked without storing raw conversational content.

## 5. Phased Transition Summary

1. **Phase 1 — Local-First Core (Temp Key):** Unlink the FastAPI backend, port Profile/Conversation/Coaching Filter/Recap logic into Flutter + SQLite, and connect directly to Gemini Live using a temporary dev-only key.
2. **Phase 2 — Token-Broker (Cloudflare Workers + D1):** Deploy the Worker token-broker, integrate Google Sign-In and ephemeral token minting in Android, and remove the temporary key from the client.
3. **Phase 3 — BYOC Backup (`drive.appdata`):** Add the versioned backup/restore `SyncAdapter` with WAL checkpointing, staging, and rollback.
4. **Phase 4 — Cleanup & Finalization:** Archive/remove `backend/` and finalize Android-only documentation and release checks.
