# bqopd Pre-Launch Plan — v1

A concrete, codebase-verified checklist of items to address before opening **bqopd** to live public users.

**How to use this document:**
- Every item below is designed as an **independent step** that you can pick up, skip, or reorder freely.
- The only exceptions are explicitly split into **`A → B` sub-steps** where **A must land before B** to avoid breaking production or wasting work.
- Check off the steps you decide to complete; anything deferred can roll into `pre_launch_v2.md` (or after launch).

---

## Priority 0 — Critical Security & Data Protection (Strongly Recommended Before Public Users)
~~~~
### [x] Step 1 — Require Authentication & Authorization on Cloud Functions
- **Dependency:** Independent
- **Where:** `functions/main.py`
- **Status:** Completed — `geocode_address`, `query_nearest_letters`, `fetch_static_map`, `compile_publisher_folio`, `compile_publisher_page`, and `compile_map_cover` now require non-anonymous Firebase Auth; compiler callables validate safe document IDs, derive `ownerUserId` from `req.auth.uid` for non-staff callers, and enforce fanzine + image ownership/editor/curator/staff checks; unused `check_server_fonts` diagnostic callable removed; client `geocodeAddress` skips the server callable when signed out so guest Entities map views fall straight back to client-side Maps JS Geocoder.

---

### [x] Step 2 — Fix `MAPS_API_KEY` Leak & SSRF Vector in Cloud Functions
- **Dependency:** Independent
- **Where:** `functions/main.py` (`fetch_static_map`, `compile_map_cover`, `download_remote_image`, `get_maps_api_key`, `resolve_or_cache_geocode`)
- **Status:** Completed — Removed `fallback_url` from `fetch_static_map` errors, removed client `apiKey`/`api_key` overrides from `get_maps_api_key()` / `fetch_static_map` / `compile_map_cover`, added `_redact_secrets()` across logs and numeric coordinate/size validation on static maps, and hardened `download_remote_image()` with HTTPS-only host allowlisting (`allow_maps=True` strictly for internal `compile_map_cover`), public-IP DNS verification, SSRF-safe redirect validation, and a 20 MB response cap.

---

### [x] Step 3 — Eliminate Stored XSS in Pre-Rendered Page HTML (`text_html`)
- **Dependency:** Independent
- **Where:**
  - `packages/bqopd_core/lib/src/utils/html_sanitizer.dart`
  - `packages/bqopd_core/lib/src/utils/text_html_renderer.dart`
  - `apps/bqopd_web/lib/components/panels/text_reader_panel.dart`
  - `apps/bqopd_web/lib/services/address_radius_letters.dart`
  - `functions/main.py` (`compile_map_cover`, `rasterize_display_sheet`)
- **Status:** Completed — Added strict allowlist `HtmlSanitizer` in `bqopd_core` (tokenizer-based tag, event-attribute, URL-scheme, and CSS sanitizer) and wired it into both `TextReaderRowPanel` and `TextReaderColumnPanel` before `RawText(_html!)`; hardened `TextHtmlRenderer` URL validation (`_renderStandardLink` & image tags); escaped `title`/`address` in `compile_map_cover` (server + client fallback) and added server-side `sanitize_reader_html()` in `functions/main.py`. Kept client-side `text_html` writes allowed in `firestore.rules` so offline/client compilation fallbacks continue working safely while render-time sanitization blocks all XSS.

---

### Step 4 — Remove Public Email Address Exposure in `usernames/{handle}` *(2-Step Chain)*

#### [x] Step 4A — Stop Writing `email` to `usernames/{handle}` in Client Code
- **Dependency:** None (must be done before Step 4B)
- **Where:** `apps/bqopd_web/web/firebase_init.js` (`registerWithFirebase`, `claimHandleWithFirebase`), `apps/bqopd_flutter/lib/repositories/firebase_auth_repository.dart` (`register`)
- **Status:** Completed — Removed `email` from `usernames/{handle}` document writes across both web (`firebase_init.js`) and Flutter (`firebase_auth_repository.dart`), and verified no code anywhere in the workspace reads `email` from `usernames/{handle}`. Deploy the updated web client before running Step 4B.

#### [x] Step 4B — Scrub Existing `usernames/*` Emails & Block Future Writes in Rules
- **Dependency:** **Depends on Step 4A** (deploy 4A first so sign-ups don't fail the new rule)
- **Where:** [scrub_usernames_emails.py](file:///C:/Users/kevla/StudioProjects/bqopd_workspace/scripts/scrub_usernames_emails.py), [firestore.rules](file:///C:/Users/kevla/StudioProjects/bqopd_workspace/firestore.rules), [functions/firestore.rules](file:///C:/Users/kevla/StudioProjects/bqopd_workspace/functions/firestore.rules)
- **Status:** Completed — Ran `scripts/scrub_usernames_emails.py --apply` against production `bqopd-9ce06` (scanned 130 `usernames/*` docs, removed `email` from the 2 affected docs `apptest` and `bqopdmail`, and verified 0 remain); added `!('email' in request.resource.data)` to both `create` and `update` rules on `usernames/{handle}` in `firestore.rules` and `functions/firestore.rules`. Ready for `firebase deploy --only firestore:rules` (can be deployed after Step 5 if doing both together).

---

### [x] Step 5 — Tighten Firestore Security Rules & Client Role Trust
- **Dependency:** Independent
- **Where:** `firestore.rules`, `functions/firestore.rules`, `apps/bqopd_web/lib/repositories/web_user_repository.dart`, `apps/bqopd_web/lib/components/panels/comments_panel.dart`, `apps/bqopd_web/test/repositories/web_user_repository_test.dart`
- **Status:** Completed —
  1. Gated `fanzines/{id}/pages/{pageId}` reads on the parent fanzine being live (`isParentFanzineLive()`) or caller having edit/staff permissions (`canEditParentFanzine()`).
  2. Restricted `profiles/{profileId}` partial updates to bounded `±1` integer `followerCount` deltas; restricted `images/{id}` counter updates to single-key bounded `±1` integer deltas (guests `+1` only on published view counts) and constrained non-uploader `usedInFanzines` updates to append-only single-item additions on published images.
  3. Hardened `shortcodes/{id}` creation with ID regex validation, `usernames` collision checks (for `fanzine`/`image` shortcodes), and `user`/`fanzine`/`image` ownership checks (`getAfter` for atomic user signup batches).
  4. Required `ownerId == request.auth.uid` on `game_characters` creation.
  5. Blocked self-assigned role fields on `Users/{uid}` and `profiles/{uid}` creates/updates (unless Admin), updated `WebUserRepository.mergeAccountWithRoles` to ignore legacy `Users/{uid}` role fields unless backed by `roles/{uid}` or Auth `tokenClaims`, and updated `comments_panel.dart` to check Auth claims / `roles/{uid}` instead of `profiles/{uid}`.
  6. Note on `images/{id}` `status`: creators continue to publish their own uploads directly into live/draft folios (`isImageUploader()`). Ready for `firebase deploy --only firestore:rules`.

---

### [x] Step 6 — Tighten Firebase Storage Rules
- **Dependency:** Independent
- **Where:** `storage.rules`, `apps/bqopd_web/lib/services/address_radius_letters.dart`
- **Status:** Completed —
  1. Restricted `match /fanzines/{fanzineId}/{allPaths=**}` writes in `storage.rules` to `isStaff()` (Cloud Functions use Admin SDK), and moved the client-side map-cover fallback in `address_radius_letters.dart` to upload under `uploads/$ownerUserId/folio_assets/$fanzineId/$coverImageId/` so regular users stay scoped to their own `uploads/{uid}/` path.
  2. Removed the broad `image/.*` fallback from `isValidImage()` and `isValidPdf()` so `image/svg+xml` and other arbitrary MIME types are rejected, leaving only `image/(webp|jpeg|jpg|png|gif)` (and `application/pdf` for curator PDF ingest).
  3. Explicitly guarded `/uploads/{userId}/{allPaths=**}` `create, update` with `userId != 'raw_pdfs'`. Ready for `firebase deploy --only storage`.

---

### [x] Step 7 — Lock Down API Keys & Verify OAuth Authorized Domains
- **Dependency:** Independent
- **Where:** Google Cloud Console, Firebase Auth Console, `apps/bqopd_web/lib/utils/server_env*.dart`, `apps/bqopd_web/lib/utils/server_firestore_client.dart`, `apps/bqopd_web/lib/utils/web_firebase_interop_web.dart`, `apps/bqopd_web/web/firebase_init.js`
- **Status:** Completed —
  - `ServerFirestoreClient` reads runtime `SERVER_FIREBASE_API_KEY` / `FIREBASE_WEB_API_KEY` (`server_env_io.dart` / `server_env_stub.dart`), and client `fetch_static_map` calls no longer send `api_key`.
  - Created dedicated `bqopd-server-key` (`Cloud Firestore API`, `Geocoding API`, `Maps Static API`), wired it into Cloud Run (`SERVER_FIREBASE_API_KEY`) and Secret Manager (`MAPS_API_KEY`), redeployed `bqopd-web` & Cloud Functions, restricted the public browser key by HTTP referrers & browser APIs, and verified `bqopd.com` / `www.bqopd.com` in Firebase Auth Authorized Domains.

---

## Priority 1 — Cost Controls, Reliability & Performance

### [x] Step 8 — Stop `/favicon.ico`, `/robots.txt`, and Bot Asset Probes from Hitting SSR & Firestore
- **Dependency:** Independent
- **Where:** `apps/bqopd_web/web/`, `apps/bqopd_web/lib/main.server.dart`, `apps/bqopd_web/web/index.html`, `apps/bqopd_web/lib/utils/server_firestore_client.dart`, `apps/bqopd_web/test/utils/server_firestore_client_test.dart`
- **Status:** Completed —
  1. Generated `favicon.ico` (16/32/48px), `favicon-16x16.png`, `favicon-32x32.png`, and `apple-touch-icon.png` (180×180) from `logo400.gif`, added `robots.txt` in `apps/bqopd_web/web/`, and linked the favicons in both `main.server.dart` (SSR `<head>`) and `web/index.html`.
  2. Added `ServerFirestoreClient.isStaticAssetOrProbe()` to short-circuit asset misses and scanner probes (`.env`, `wp-login.php`, `*.ico`, `*.png`, `*.php`, `*.txt`, `*.xml`, `*.map`, etc.) inside `resolveFullPayload()` before making any Firestore REST or JS SDK calls.
  3. **Deploy note:** Redeploy `bqopd-web` (Cloud Run) so `favicon.ico`, `apple-touch-icon.png`, `robots.txt`, and the new `<link rel="icon">` head tags go live on `bqopd.com`.

---

### Step 9 — Enable Firebase App Check *(2-Step Chain)*

#### [x] Step 9A — Wire Up App Check Client SDK & Monitor Traffic
- **Dependency:** None (must be done before Step 9B)
- **Where:** Firebase Console, Cloud Run env vars (`APP_CHECK_RECAPTCHA_SITE_KEY`), `apps/bqopd_web/lib/main.server.dart`, `apps/bqopd_web/web/index.html`, `apps/bqopd_web/web/firebase_init.js`
- **Status:** Completed —
  - Loaded `firebase-app-check-compat.js` in `main.server.dart` and `web/index.html`, injected `window.bqopdAppCheckConfig` from Cloud Run `APP_CHECK_RECAPTCHA_SITE_KEY`, and deferred `firebase.appCheck().activate(...)` until 50ms after `DOMContentLoaded` (post-Jaspr hydration cleanup) in `web/firebase_init.js`.
  - Verified live on `https://bqopd.com/WRbqopdA` in incognito: 0 errors, 0 warnings, reCAPTCHA Enterprise initialized cleanly, and Firestore + Storage loaded normally. Monitor Verified metrics in Firebase Console → App Check before proceeding to Step 9B.

#### [ ] Step 9B — Enforce App Check on Backends
- **Dependency:** **Depends on Step 9A** (do not enforce until verified traffic is >99% or you will lock out live users)
- **Where:** Firebase Console + `functions/main.py` (`enforce_app_check=True` on `@https_fn.on_call`)
- **What to do:**
  1. Enable App Check enforcement for Cloud Firestore, Cloud Storage, and Cloud Functions.
  2. Verify SSR (Cloud Run `ServerFirestoreClient`) continues working cleanly—note that unauthenticated REST API calls with only an API key are rejected once Firestore App Check is enforced, so ensure Cloud Run authenticates via GCP service account OAuth token if you enforce App Check on Firestore.

---

### [ ] Step 10 — Set GCP Billing Budgets, API Quotas & Cloud Run Scaling Caps
- **Dependency:** Independent
- **Where:** GCP Console + `cloudbuild.yaml`
- **Current issue:**
  - `cloudbuild.yaml` sets `--min-instances 1` on `bqopd-web` (which already incurs a baseline monthly cost) but does **not** set `--max-instances`, `--memory`, `--cpu`, or `--concurrency`. A traffic spike or bot flood can scale Cloud Run without an upper bound.
- **What to do:**
  1. Set GCP Billing Budgets & email alerts (e.g., $15 / $50 / $100) so there are no surprise bills.
  2. Set daily/per-minute quotas in GCP Console on Maps Geocoding API, Maps Static API, and Places API.
  3. Add explicit `--max-instances` (e.g. `10`), `--concurrency` (e.g. `80`), `--memory`, and `--timeout` flags in `cloudbuild.yaml`.
  4. Verify whether `--min-instances 1` is worth the baseline cost for initial soft launch (or if `0` is acceptable initially).

---

### [x] Step 11 — Harden `ServerFirestoreClient` SSR Timeouts, Pagination & Draft Safety
- **Dependency:** Independent
- **Where:** `apps/bqopd_web/lib/utils/server_firestore_client.dart`, `apps/bqopd_web/lib/pages/short_link_page.dart`, `apps/bqopd_web/test/utils/server_firestore_client_test.dart`
- **Status:** Completed —
  1. Reused a shared `http.Client` (`_sharedClient`) with a 6-second timeout (`requestTimeout`) on `getDocument`, `getCollection`, and `runQuery`.
  2. Updated `getCollection` to pass `pageSize=300` and paginate across `nextPageToken` (up to `maxPages=10`) so >20-page fanzines are never truncated during SSR.
  3. Gated verbose `[REST CLIENT]` / `[PAYLOAD RESOLVER]` / `[RESOLVE REST]` / `[SHORTLINK STATE]` / `[SHORTLINK RENDER]` `print(...)` logs behind `ServerFirestoreClient.verboseLogging` (`BQOPD_VERBOSE_SSR_LOGS=true` or `--dart-define=BQOPD_VERBOSE_LOGS=true`).
  4. Added defense-in-depth checks in `_resolveViaRest` so non-live fanzine and non-published image payloads are never serialized into SSR `_preloadedJson`.

---

### [x] Step 12 — Fix Static JS/CSS Caching Headers (`firebase.json`)
- **Dependency:** Independent
- **Where:** `firebase.json`
- **Status:** Completed — Changed `**/*.@(js|css)` `Cache-Control` from `no-cache, no-store, must-revalidate` to `public, max-age=0, must-revalidate` so browsers and Firebase Hosting CDN can cache JS/CSS and revalidate via `Last-Modified` (`304 Not Modified`) while new deploys still take effect immediately. Ready for `firebase deploy --only hosting`.

---

### [x] Step 13 — Enable Firestore Automated Backups & Point-in-Time Recovery (PITR)
- **Dependency:** Independent
- **Where:** GCP Firestore `(default)` in `nam5`, `gs://bqopd-9ce06-firestore-exports`, `docs/FIRESTORE_BACKUP_RESTORE.md`
- **Status:** Completed —
  1. Enabled **Point-in-Time Recovery (PITR)** and **Delete Protection** (`DELETE_PROTECTION_ENABLED`) on `(default)`.
  2. Created native managed backup schedules: **daily** (7-day retention) and **weekly on Sunday** (14-week retention).
  3. Created `gs://bqopd-9ce06-firestore-exports` (`US` multi-region, 30-day auto-delete lifecycle rule), completed a verified pre-launch export (`prelaunch-snapshot`), and documented restore commands in `docs/FIRESTORE_BACKUP_RESTORE.md`.

---

## Priority 2 — Auth, Accounts, Safety & Legal Readiness

### [x] Step 14 — Enforce Reserved Handle / Shortcode Blocklist & Validation
- **Dependency:** Independent
- **Where:** `packages/bqopd_core/lib/src/utils/handle_validator.dart`, `apps/bqopd_web/web/firebase_init.js`, `apps/bqopd_web/lib/components/auth/auth_card.dart`, `apps/bqopd_web/lib/components/profile/settings_tab.dart`, `apps/bqopd_web/lib/pages/edit_info_page.dart`, `apps/bqopd_flutter/lib/repositories/firebase_auth_repository.dart`, `firestore.rules`, `functions/firestore.rules`
- **Status:** Completed —
  1. Created shared `HandleValidator` (3–30 chars, alphanumeric start/end, `[a-z0-9_-]`, reserved route/brand/system blocklist, safe OAuth `suggest`) with unit tests in `packages/bqopd_core/test/handle_validator_test.dart`.
  2. Enforced the identical rules in `registerWithFirebase`, `claimHandleWithFirebase`, `_suggestHandleFromUser`, `AuthCard`, `SettingsTab._createManagedProfile`, `EditInfoPage._saveProfile`, and Flutter `FirebaseAuthRepository.register` (alongside checking both `shortcodes/{upper}` and `shortcodes/{lower}` collisions).
  3. Enforced `isNotReservedSlug` and `isValidHandle` in `firestore.rules` / `functions/firestore.rules` on `usernames/{handle}` and `shortcodes/{id}` creation (and blocked `usernames` collisions against `shortcodes/$(handle.upper())`). Ready for `firebase deploy --only firestore:rules` and `bqopd-web` redeploy.

---

### [x] Step 15 — Add Email Verification & Branded Auth Emails
- **Dependency:** Independent
- **Where:** Firebase Console → Authentication → Templates, `apps/bqopd_web/web/firebase_init.js`, `apps/bqopd_web/lib/utils/web_firebase_interop*.dart`, `apps/bqopd_web/lib/pages/edit_info_page.dart`, `apps/bqopd_flutter/lib/repositories/firebase_auth_repository.dart`
- **Status:** Completed —
  - Updated `registerWithFirebase` (`firebase_init.js`) and Flutter `FirebaseAuthRepository.register` to automatically call `sendEmailVerification()` after email/password signup.
  - Added `isCurrentUserEmailVerified()`, `reloadAndCheckEmailVerified()`, and `sendEmailVerificationFirebase()` interop helpers, plus the **Email Verification** status badge & **Resend verification email** / **Refresh status** controls on `EditInfoPage`.
  - Custom sender domain (`noreply@bqopd.com`, Sender name `bqopd`) is configured in Firebase Auth Templates using the default `https://bqopd-9ce06.firebaseapp.com/__/auth/action` Action URL.
- **Follow-up to come back to later:**
  - [ ] *(Optional polish)* Build a custom `/auth/action` handler page in `bqopd_web` (for verify-email & password-reset `oobCode`s) and update Firebase Auth Templates' **Action URL** to `https://bqopd.com/auth/action` so email links use `bqopd.com` instead of `bqopd-9ce06.firebaseapp.com`.

---

### Step 16 — Implement Account Deletion & Password Management *(2-Step Chain)*

#### [x] Step 16A — Build Server-Side `delete_my_account` Cloud Function
- **Dependency:** None (must be done before Step 16B)
- **Where:** `functions/main.py`, `functions/test_delete_my_account.py`
- **Status:** Completed —
  1. Added authenticated callable `delete_my_account` requiring recent auth (`auth_time` within 15 minutes):
     - Deletes `usernames/{handle}`, user `shortcodes/{HANDLE}`, `roles/{uid}`, `Users/{uid}` (and all nested subcollections), `profiles/{uid}` (cleaning up `followers`/`following` edges and decrementing counters safely), unshared draft fanzines/images, and unreferenced Storage objects under `uploads/{uid}/`.
     - **Community policy:** Live/published community folios and published page assets referenced by live folios remain intact in Storage so public spreads don't break, with personal `uid`/`uploaderId`/`ownerId`/`creators` attribution anonymized (`deleted_user` / `Deleted User`).
     - Deletes the Firebase Auth user record via `auth.delete_user(uid)`.
  2. Writes a PII-free `delete_my_account` record (`uidHash` + deletion counts) to `audit_log`. Ready for `firebase deploy --only functions`.

#### [x] Step 16B — Add Account Security & Delete Account UI in Settings
- **Dependency:** **Depends on Step 16A**
- **Where:** `apps/bqopd_web/lib/components/profile/account_security_panel.dart`, `apps/bqopd_web/lib/components/profile/settings_tab.dart`, `apps/bqopd_web/lib/pages/edit_info_page.dart`, `apps/bqopd_web/web/firebase_init.js`, `apps/bqopd_web/lib/utils/web_firebase_interop*.dart`
- **Status:** Completed —
  1. Added `AccountSecurityPanel` with inline-reauthenticated **Change Password** (for email/password accounts, with Google-only explanatory note) and a **Delete Account** modal requiring explicit `DELETE` confirmation + fresh password/Google re-authentication before invoking `delete_my_account` and signing out.
  2. Mounted `AccountSecurityPanel` in both **Profile → Settings → `account`** (`ProfileSettingsTab`) and at the bottom of **`EditInfoPage`** (own non-managed account). Ready for `bqopd-web` deploy (`gcloud builds submit --config cloudbuild.yaml .`).

---

### [ ] Step 17 — Publish Privacy Policy, Terms of Service & Copyright / DMCA Page
- **Dependency:** Independent
- **Where:** `apps/bqopd_web/lib/app.dart`, `apps/bqopd_web/lib/components/auth/auth_card.dart`, new static page(s)
- **Why it matters:** `bqopd` collects emails, optional physical mailing addresses (geocoded via Google Maps), Google OAuth data, user-uploaded artwork/text, and digitized historical fanzines.
- **What to do:**
  1. Add `/privacy`, `/terms`, and `/dmca` routes (and reserve those slugs in Step 14).
  2. Cover: mailing address privacy levels (`private` / `state` / `city` / `address`), third-party processors (Firebase/Google Cloud, Google Maps), UGC license & community rules, and a working DMCA/copyright takedown contact email.
  3. Link Terms & Privacy from the registration view in `AuthCard` and in a subtle footer/indicia area.

---

### [x] Step 18 — Add Basic Content Reporting, User Banning & Payload Size Limits
- **Dependency:** Independent
- **Where:** `firestore.rules`, `functions/firestore.rules`, `functions/main.py`, `functions/test_moderation.py`, `apps/bqopd_web/lib/components/modals/report_modal.dart`, `apps/bqopd_web/lib/components/panels/comments_panel.dart`, `apps/bqopd_web/lib/components/profile/profile_card.dart`, `apps/bqopd_web/lib/components/profile/settings_tab.dart`, `apps/bqopd_web/lib/utils/web_firebase_interop*.dart`
- **Status:** Completed —
  1. Added `reports/{reportId}` rules (`create` for signed-in users with `reporterUid == auth.uid` & bounded strings; `read`/`update`/`delete` for `admin`/`moderator`), `ReportModal`, and **Report** triggers on comments (`CommentItem`), pages/images (`CommentsRowPanel` / `CommentsColumnPanel` headers), and profiles (`ProfileCard`), plus a **Moderation Reports Queue** (`reports` tab) in `ProfileSettingsTab`.
  2. Added `set_user_disabled_status` Cloud Function (`auth.update_user(..., disabled=...)`, `auth.revoke_refresh_tokens(...)`, `roles/{uid}.isBanned` mirror, `audit_log` entry, preventing self-ban and moderator-banning-admin) with unit tests in `functions/test_moderation.py`, plus **Ban / Unban** actions in `ProfileSettingsTab`.
  3. Added max string-length bounds (`isValidOptionalString`) in `firestore.rules` / `functions/firestore.rules` across `comments` (`text <= 5000`), `profiles` (`displayName <= 120`, `bio <= 2000`, etc.), `Users`, `images` (`title <= 300`, `indicia <= 5000`, `text <= 100000`), and `fanzines` (`title <= 300`, `masterIndicia <= 10000`). Ready for `firebase deploy --only firestore:rules,functions` and `bqopd-web` redeploy.

---

## Priority 3 — SEO, UX Polish, Observability & Codebase Hygiene

### [x] Step 19 — Fix Root `/` SSR Metadata, Viewport Tag, Default OG Image & 404 Page
- **Dependency:** Independent
- **Where:** `apps/bqopd_web/lib/main.server.dart`, `apps/bqopd_web/lib/pages/home_page.dart`, `apps/bqopd_web/lib/pages/short_link_page.dart`, `apps/bqopd_web/lib/pages/fanzine_reader_page.dart`, `apps/bqopd_web/lib/utils/server_response*.dart`, `apps/bqopd_web/web/assets/og-default.png`
- **Status:** Completed —
  1. `main.server.dart` includes `<meta name="viewport" content="width=device-width, initial-scale=1.0">` and all favicon `<link>` tags (wired in Step 8).
  2. Generated `1200x630` branded `apps/bqopd_web/web/assets/og-default.png` and updated `HomePage`, `ShortLinkPage`, and `FanzineReaderPage` to use it as the default `og:image` / `twitter:image` with `summary_large_image`.
  3. Updated `HomePage` with `PreloadStateMixin` + `SyncStateMixin` to preload `app_settings/main_settings` (`login_zine_shortcode`) + Book-of-the-Week metadata on SSR, emit full `<Document.head>` OG/Twitter/canonical tags for `/`, and render a branded welcome card with direct link to the featured issue. Also removed stale `web/index.html` which previously shadowed `/` before Jaspr SSR (and skipped `main.server.dart` App Check injection).
  4. Added `setServerStatusCode` (`server_response_io.dart` / `server_response_stub.dart`), updated `ShortLinkPage` to return real HTTP `404` status + `noindex` metadata on unknown shortcodes, and polished the branded manila-envelope **404 — Not Found** card with navigation back to `/` and `/login`. Ready for `bqopd-web` deploy (`gcloud builds submit --config cloudbuild.yaml .`).

---

### [x] Step 20 — Set Up Uptime Monitoring, Error Alerting & Web Analytics
- **Dependency:** Independent
- **Where:** GCP Cloud Monitoring + `apps/bqopd_web/lib/main.server.dart`, `apps/bqopd_web/web/firebase_init.js`, `apps/bqopd_web/lib/utils/web_firebase_interop*.dart`
- **Status:** Completed —
  - Added `measurementId: "G-83CTK9L3NR"`, lazy-loaded `firebase-analytics-compat.js` with SPA route `page_view` tracking, and wired deduplicated client error/rejection telemetry (`exception` events).
  - Configured GCP Cloud Monitoring Uptime Checks, Error Reporting / Log-based alerts, and email notifications.
  - *(Reminder for Step 17: disclose Google Analytics in the Privacy Policy.)*

---

### [x] Step 21 — Establish a Safe Staging / Pre-Deploy Workflow
- **Dependency:** Independent
- **Where:** `.firebaserc`, `firebase.json`, `cloudbuild.yaml`, `apps/bqopd_web/lib/utils/server_firestore_client.dart`, `apps/bqopd_web/web/firebase_init.js`
- **Status:** Completed —
  1. Configured the local **Firebase Emulator Suite** in `firebase.json` (Auth `9099`, Functions `5001`, Firestore `8088`, Storage `9199`, Emulator UI `4000`, avoiding port `8080` used by Jaspr) plus an opt-in localhost SDK hook in `firebase_init.js` (`localStorage.bqopd_use_emulators = 'true'`) and `FIRESTORE_EMULATOR_HOST` support in `ServerFirestoreClient`.
  2. Added `"production": "bqopd-9ce06"` alias in `.firebaserc`, `$PROJECT_ID` / substitution parameterization in `cloudbuild.yaml`, and `FIREBASE_PROJECT_ID` runtime resolution in `ServerFirestoreClient` so a `bqopd-staging` Firebase project can be plugged in anytime with zero code changes.
- **Pre-deploy workflow:**
  1. Run `dart test` in `packages/bqopd_core` and `apps/bqopd_web`, plus `.\functions\venv\Scripts\python.exe -m unittest discover -s functions -p "test_*.py"`.
  2. Optionally test rules/functions locally with `firebase emulators:start` or validate with `firebase deploy --only firestore,storage --dry-run`.
  3. Deploy via `firebase deploy --only ...` / `gcloud builds submit --config cloudbuild.yaml .`.
- **Follow-up later (when ready post-launch):**
  - [ ] Create `bqopd-staging` Firebase project and add `"staging": "bqopd-staging"` to `.firebaserc`.

---

### [x] Step 22 — Clean Up Duplicate Config Files & Repo Hygiene
- **Dependency:** Independent
- **Where:** `.gitignore`, `apps/bqopd_flutter/firebase.json`, `apps/bqopd_flutter/assets/config.example.json`
- **Status:** Completed —
  1. Consolidated to root single sources of truth: removed duplicate `functions/firestore.rules`, `functions/firestore.indexes.json`, `apps/bqopd_web/firebase.json`, `apps/bqopd_web/.firebaserc`, legacy `apps/bqopd_flutter/functions/`, and trimmed `apps/bqopd_flutter/firebase.json` down to its `"flutter"` platform block only.
  2. Hardened root `.gitignore` (`*.local`, `.env`, `.env.*`, `apps/bqopd_flutter/assets/config.json`, `*.keystore`, `*.jks`, `key.properties`, `**/__pycache__/`, `*.pyc`, `.firebase/`, `firebase-debug*.log`), added `apps/bqopd_flutter/assets/config.example.json`, untracked `config.json` and `.firebase` cache files from Git (preserving local `config.json` on disk), and verified zero secrets in `git log`.
  3. Removed stray root scratch files (`consolidate_login.diff`, `bqopd-overview.md`, `build/`, `apps/bqopd_flutter/.env`, `.gitignore.bak`, `cors.bak`) and obsolete 0-byte stubs (`order_page_row.dart`, `upload_grid_item.dart`, `curator_workbench_bloc.dart`).

---

### [ ] Step 23 — Pre-Launch End-to-End Rehearsal & Smoke Test
- **Dependency:** Independent (best run last before inviting users)
- **What to do:**
  1. Run `dart test` in `packages/bqopd_core` and `apps/bqopd_web` and confirm all tests pass.
  2. Verify production `app_settings/main_settings` (`login_zine_shortcode` / `register_zine_shortcode`) points to a real **live** fanzine, and verify your admin account has custom claims properly set via `scripts/bootstrap_admin.py`.
  3. Test with a **brand-new non-admin test account** on both desktop and a real mobile phone (iOS Safari + Android Chrome):
     - Guest visits `/` → lands cleanly on Book of the Week; deep link `/CODE/2` scrolls to page 2; social share preview unfurls cleanly.
     - Email/password sign-up → verification email arrives → forgot password email arrives → login works.
     - Google Sign-In (popup + mobile redirect) → `@handle` claim → refresh stays logged in.
     - Upload image → create & publish folio → like, comment, hashtag vote → edit profile with `private` vs `city` address visibility (verify street address never appears on public profile when `private`/`city`).
     - Verify non-admin cannot access `/publisher`, `/terminal`, admin Settings tabs, or another user's draft fanzine.

---

## Optional — Flutter Mobile App Readiness *(Only If Launching Mobile Alongside Web)*

### Step 24 — Android & iOS Production Build & Store Setup *(2-Step Chain)*

#### [ ] Step 24A — Configure Release Signing, App Icons & Identifiers
- **Dependency:** None (must be done before Step 24B)
- **Where:** `apps/bqopd_flutter/android/app/build.gradle`, `apps/bqopd_flutter/pubspec.yaml`, `apps/bqopd_flutter/ios/`
- **Current issue:**
  - `android/app/build.gradle` signs `release` builds with `signingConfigs.debug` and still contains template `TODO` comments.
  - `flutter_launcher_icons` points to `assets/logo400.gif` (animated GIFs aren't ideal for Android Adaptive Icons / iOS App Store icons).
- **What to do:**
  1. Create a production Android upload keystore (stored outside Git, wired via `key.properties`), finalize `applicationId` / iOS Bundle ID, and confirm `compileSdk`/`targetSdk` meet current Google Play requirements.
  2. Replace `logo400.gif` launcher icon config with high-res static PNGs (and adaptive foreground/background layers for Android).

#### [ ] Step 24B — Mobile Crash Reporting, Deep Links & Store Disclosures
- **Dependency:** **Depends on Step 24A**
- **Where:** `apps/bqopd_flutter/`
- **What to do:**
  1. Add `firebase_crashlytics` to `apps/bqopd_flutter/pubspec.yaml` and wire `FlutterError.onError` / `PlatformDispatcher.instance.onError`.
  2. Configure Android App Links (`assetlinks.json`) and iOS Universal Links (`apple-app-site-association`) on `bqopd.com` if you want shortlinks to open in the native app.
  3. Complete Google Play Data Safety & Apple App Store Privacy forms (including Account Deletion support from Step 16).
