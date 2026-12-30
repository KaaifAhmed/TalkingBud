### Phase 1: Cloudflare Worker Token-Broker & Config Service

**Goal:** Remove the embedded dev API key from Flutter and serve ephemeral credentials plus centralized runtime config.

1. **Provision Worker + D1 (`worker/`)**
* Create a minimal Cloudflare Worker bound to a D1 database for per-user daily rate-limit counters (`user_id`, `usage_date`, `sessions_minted`).
* Store `GEMINI_API_KEY`, `GOOGLE_WEB_CLIENT_ID`, and default config values (e.g., model name, daily session limit, optional flags like `minAppVersion`) in Worker secrets/vars.


2. **Implement `POST /api/token`**
* Verify the caller's Google Sign-In ID token via Web Crypto (`crypto.subtle`) against Google's JWKS keys, checking `iss`, `exp`, and `aud`.
* Atomically increment and check the user's daily quota in D1 (return `429` when exceeded).
* Provision a single-use Gemini Live ephemeral token via `POST [https://generativelanguage.googleapis.com/v1beta/auth_tokens](https://generativelanguage.googleapis.com/v1beta/auth_tokens)`.
* Return `{ token, model, expireTime, config }` with `Cache-Control: no-store`. *(Optionally lock `model` / `bidiGenerateContentSetup` server-side so clients can't override it.)*


3. **Wire Flutter to the broker**
* Fetch the token + model + config right before opening each Live session.
* Handle `429` (daily cap reached) and `401` (re-auth needed) gracefully in the UI, and purge the temporary API key from the Flutter codebase.



---

### Phase 2: Multi-Step Onboarding & Login Wizard (Replacing the Single Form)

**Goal:** Replace the cramped single-page form with a clear, 4-step wizard that supports returning users and previews avatars interactively.

1. **Step 1 — Welcome / Auth Choice**
* **"I already have an account (Sign in with Google)"**: runs Google Sign-In, checks `appDataFolder` for a backup, auto-restores + refreshes app state if found, and routes straight to Home. If no backup exists, pre-fills name and continues to Step 2.
* **"Create a new account"**: proceeds straight to Step 2 (offline-first).


2. **Step 2 — Learner Details**
* Collect `name`, `nativeLanguage`, and `proficiencyLevel`, plus optional `interests` chips. Keep validation lightweight and show a step progress indicator.


3. **Step 3 — AI Companion & Coaching Config**
* Collect `feedbackPreference` and `avatarId`.
* **Interactive Avatar Picker:** Create a reusable widget (so **Settings** can reuse it in Phase 4) displaying each avatar's animated graphic inside a swipeable card/carousel. Tapping an avatar plays a **pre-bundled local audio clip** according to their personality (e.g., *"Hi, I'm Alex, ready to practice?"*) while syncing the avatar's speaking animation. Using bundled local assets guarantees zero network latency and zero API token cost during onboarding.


4. **Step 4 — Cloud Backup Opt-In**
* Explain Drive `appDataFolder` backup briefly with two actions: **"Connect Google Drive"** (triggers Google Sign-In + `drive.appdata` permission, then runs initial backup) or **"Skip for now"**.
* Save the `Learner` profile to SQLite and transition to the Home / Live Conversation screen.



---

### Phase 3: Real Session Gating, Auto-Naming & Meaningful Recaps

**Goal:** Eliminate empty/junk sessions and hardcoded recap text so history and the sidebar actually help the learner.

1. **Empty-Session Guard (Discard Zero-Turn Sessions)**
* Track `userUtteranceCount` (meaningful learner speech turns, excluding silence/accidental mic taps) inside the active session.
* **If `userUtteranceCount == 0` when the session ends:** do **not** write `ConversationSession`, `CoachingMoment`, or `ConversationRecap` to SQLite, do **not** update `ProgressAggregate`, and do **not** trigger a Drive backup. Display a clean recap empty state: *"You didn't start a conversation this time"* with a **Start again** button.


2. **Short Conversation Title Generation**
* If `userUtteranceCount >= 1`, generate a concise 3–5 word title (e.g., *"Job Interview Warmup"*, *"Ordering Coffee"*) from the topic and first learner exchange right after the user's first exchange is taken—either using a short gemini live side call or a deterministic fallback using the time/date if offline.
* Persist the title on `ConversationSession` so the sidebar history list is scannable.


3. **Replace Hardcoded Recap Content**
* Build the recap screen strictly from the session's real data:
* **Header:** Generated title, date, duration, and turn count.
* **What went well:** Real strengths observed in the learner's turns.
* **Key coaching moments:** Up to 3–5 prioritized `CoachingMoment` items grouped by type (`grammar`, `vocabulary`, `naturalness`, `clarity`), with the unhelpful-feedback flag toggle preserved.
* **One clear next focus:** Actionable takeaway tied directly to the session's recurring pattern and fed into `ProgressAggregate`.
Use gemini-live for these, don't hardcode.


* Keep raw audio and full transcripts out of SQLite/Drive (`NFR-07`).



---

### Phase 4: Settings Page Refresh

**Goal:** Bring Settings up to the same polish level as the new onboarding wizard.

* **Reuse the Interactive Avatar Picker** from Phase 2 (animated preview + bundled voice line) inside Settings so changing companions feels alive.
* **Organize into clean Material 3 sections:**
1. **Learner Profile** (name, native language, proficiency level, interests).
2. **AI Coach & Avatar** (interactive avatar picker, feedback preference).
3. **Backup & Account** (connected Google account, last backed-up timestamp, **Back up now**, **Restore from Drive**, Disconnect).
4. **App & Legal** (version info, Privacy Policy, Terms & Conditions linking to the landing page).



---

### Phase 5: Minimal Landing Page & Android APK Distribution

**Goal:** A lightweight, zero-maintenance static site (e.g., Cloudflare Pages, matching your Worker setup).

* **Core sections:** Hero with value prop & live-conversation preview, 3–4 feature highlights, simple **How It Works**, and a clear **Download APK** button (linked to a versioned release asset / GitHub Release).
* **Required legal/trust pages:**
* `/privacy` (explicitly stating local-first SQLite, Drive `appDataFolder`, and no stored raw audio/transcripts).
* `/terms` (usage terms, beta/APK notice, daily rate-limit note).
* **Account Deletion:** Allow the users to delete their accounts and unlink their Google Account and Google Drive link.


* **APK hygiene:** Display the current APK version and release date on the button, and link `/privacy` and `/terms` from inside the app's Settings screen.

---

### Suggested Build Order

1. **Phase 1 (Worker + config)** first so real AI calls and recaps run on production auth.
2. **Phase 3 (Empty-session guard + real recaps + naming)** next so every session you test generates real data.
3. **Phase 2 & 4 (Wizard + Settings + shared Avatar Picker)** together so you build the interactive avatar widget once.
4. **Phase 5 (Landing page + APK + legal docs)** last once the Android release APK is ready to publish.