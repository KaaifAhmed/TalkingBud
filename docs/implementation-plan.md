### Bugs

[x] when the ai says the greeting message, it glitches slightly at the end, like it's repeating the first three letters of the start of the sentence and then stops. 
[x] The app currently stays in loading while recieving the greeting message from AI. Instead, once a session is established, it should start displaying the conversation page (with the avatar, audio wave and empty transcription box) instead of waiting for the audio to start coming and then show the page. This way, the user doesn't see an empty loading page for long. 
[x] if the user's session limit is reached, the page just keeps loading like its trying to create a session when its not possible, instead of telling that your daily session limit has been reached. 
[x] the ai sometimes repeat the sentence, especially when the a coaching moment is received, repeating its sentence in the audio and even in the transcription. 
[x] when a session is broken due to something, such as changing the avatar, the app just gets stuck, if you do anything it just says session not found, and it won't fix itself. 
[x] sending an empty audio breaks the application, and it just gets stuck on thinking state. It happens because sending an empty audio to gemini returns an error, so if such error is recieved, the app should tell the user that the audio was empty and please say again, and finish the ai turn. 
[x] the gemini session has a 120 second timeout, so the connection breaks after that and throws an error. Instead, it should receive the error and tell the user that session was closed due to inavtivity and start a new session. 
[x] the coaching moments are still not appearing in the recap screen, even when they appear in the conversation and the coaching moments drawer. 

---

### Phase 5: Minimal Landing Page & Android APK Distribution

**Goal:** A lightweight, zero-maintenance static site (e.g., Cloudflare Pages, matching your Worker setup).

* **Core sections:** Hero with value prop & live-conversation preview, 3–4 feature highlights, simple **How It Works**, and a clear **Download APK** button (linked to a versioned release asset / GitHub Release).
* **Required legal/trust pages:**
* `/privacy` (explicitly stating local-first SQLite, Drive `appDataFolder`, and no stored raw audio/transcripts).
* `/terms` (usage terms, beta/APK notice, daily rate-limit note).
* **Account Deletion:** Allow the users to delete their accounts and unlink their Google Account and Google Drive link.


* **APK hygiene:** Display the current APK version and release date on the button, and link `/privacy` and `/terms` from inside the app's Settings screen.
