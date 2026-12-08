# bqopd Pre-Launch Plan — v2

A follow-up, codebase-verified checklist of remaining issues, bugs, security tightenings, and operational polish to address before inviting live public users to **bqopd**.

**How to use this document:**
- Every item below is structured as an **independent step** that you can complete, skip, or reorder freely.
- Where a larger change requires strict sequencing to avoid breaking live traffic, it is explicitly split into **`A → B` sub-steps** where **A must land before B**.
- Unfinished items and post-launch reminders from [`pre_launch_v1.md`](pre_launch_v1.md) are collected at the bottom under **Tabled Items & Carry-Overs from v1** so you have a single master checklist.

---

## Priority 0 — Launch Blockers & Security Gaps (Strongly Recommended Before Real Users)

### Step 1 — Fix `PERMISSION_DENIED` on Public Profile, Reader & Comment Queries + Backfill Legacy `printStatus` (`2-Step Chain`)
- **Dependency:** Strict `1A → 1B` ordering if `firestore.rules` (with `printStatus` restrictions from `dfea5c0`) is not yet deployed; otherwise deploy `1A` immediately before enabling those rules.

#### [x] Step 1A — Deploy Composite Indexes & Backfill `printStatus: 'printed'` on Legacy Comments
- **Dependency:** None *(**must run before deploying `dfea5c0` `firestore.rules` or `1B` client queries**)*
- **Where:** `firestore.indexes.json`, new one-off backfill script in `scripts/` (modeled on `scripts/sync_live_fanzine_image_statuses.py`)
- **Current issue:**
  - `firebase_init.js` (`fsListenCommentsForImage`) now queries `comments` with `.where('printStatus', '==', 'printed')`. Unlike `firestore.rules` (`resource.data.get('printStatus', 'printed') == 'printed'`), **Firestore queries do not match documents where `printStatus` is missing**. Every historical letter and comment created before Dec 6 will vanish for guests and non-staff readers until backfilled.
  - `firestore.indexes.json` has the new `comments` indexes (`aboutImageId+printStatus`, `contentId+printStatus`, `printedImageIds+printStatus`) in the working tree, but still needs `comments(userId, printStatus)` (and `fanzines`/`images` composite indexes for `1B`) deployed before client queries run.
- **What to do:**
  1. Add missing composite indexes to `firestore.indexes.json`: `fanzines(editorId, isLive)`, `fanzines(mentionedUsers, isLive)`, `images(uploaderId, status)`, `images(folioContext, status)`, and `comments(userId, printStatus)` (alongside the already-staged `comments` indexes).
  2. Deploy indexes (`firebase deploy --only firestore:indexes`) and wait for index build completion.
  3. Run a one-off Admin SDK backfill script to stamp `printStatus: 'printed'` on all existing `artifacts/bqopd/public/data/comments` documents where `printStatus` is absent (and `printedImageIds: [contentId]` where appropriate for legacy letters).

#### [x] Step 1B — Scope Public Queries, Fix Unscoped `comments` Reads & Add Query Error Callbacks
- **Dependency:** **Depends on Step 1A** *(composite indexes + legacy `printStatus` backfill must be live first)*
- **Where:**
  - `apps/bqopd_web/web/firebase_init.js`
  - `apps/bqopd_web/lib/utils/web_firebase_interop*.dart`
  - `apps/bqopd_web/lib/repositories/web_user_repository.dart` (`watchUserWorks`, `watchUserMentions`)
  - `apps/bqopd_web/lib/pages/profile_page.dart` (`_rawImagesSub`, `_rawCommentsSub`)
  - `apps/bqopd_web/lib/components/profile/maker_tab.dart` (`_resolveMissingCovers`)
  - `apps/bqopd_web/lib/components/profile/index_tab.dart` (`_listenToComments`, `MentionsWorkGridTile`)
  - `apps/bqopd_web/lib/components/panels/entities_panel.dart` (lines 868, 1620)
  - `apps/bqopd_web/lib/components/panels/share_panel.dart` (`_fetchCommentsIfNeeded`, line 721)
  - `apps/bqopd_web/lib/services/address_radius_letters.dart` (`_fallbackBoundedLetters`, line 536)
  - `apps/bqopd_flutter/lib/repositories/firebase_engagement_repository.dart` (`watchImageComments`, line 37)
  - `apps/bqopd_web/lib/utils/server_firestore_client.dart` (REST & JS fallback queries on `fanzines` and `images`)
- **Current issue:**
  - Firestore Security Rules validate queries statically rather than filtering results. Because `fanzines` requires `isLive == true`, `images` requires `status == 'published'`, and `comments` (as of `dfea5c0`) requires `printStatus == 'printed'` (or `authorUid == request.auth.uid` / staff), several public queries omit those filters and fail with `PERMISSION_DENIED` for guests and non-staff users:
    1. `WebUserRepository.watchUserWorks(uid)` queries `fanzines` where `editorId == uid` without `isLive == true` → `MakerTab` stays stuck on `"Loading..."` whenever a guest or another user views a creator's profile.
    2. `WebUserRepository.watchUserMentions(uid)` queries `fanzines` where `mentionedUsers array-contains user:$uid` without `isLive == true` → the **Mentions** tab stays stuck on `"Loading mentions..."` for all non-staff visitors.
    3. `ProfilePage` (`!_isMe`) queries `images` where `uploaderId == _targetUid` without `status == 'published'` → public image counts stay `0`.
    4. `ProfilePage._rawCommentsSub` (line 254) and `ProfileIndexTab._listenToComments` (line 120) query `comments` where `userId == targetUid` without `printStatus == 'printed'`. Even on a user's **own** profile, `firestore.rules` checks `authorUid == request.auth.uid` (not `userId`), so non-staff users hit `PERMISSION_DENIED` and the **Thoughts** tab hangs on `"Loading thoughts..."`.
    5. `MentionsWorkGridTile` (`index_tab.dart:782`) and `EntitiesPanel` (`entities_panel.dart:868, 1620`) query `images` by `folioContext` / `usedInFanzines` without `status == 'published'`.
    6. `SharePanel._fetchCommentsIfNeeded` (`share_panel.dart:721`), `AddressRadiusLetters._fallbackBoundedLetters` (`address_radius_letters.dart:536`), and Flutter's `FirebaseEngagementRepository.watchImageComments` (`firebase_engagement_repository.dart:37`) query `comments` without `printStatus == 'printed'`.
    7. `ServerFirestoreClient` fallback queries on `fanzines` (`shortCode`) and `images` (`shortCode` / `originShortCode`) omit `isLive == true` / `status == 'published'`, causing unauthenticated SSR fallback lookups to return `403`.
    8. `MakerTab._resolveMissingCovers()` (`maker_tab.dart:168`) attempts `fsUpdateDoc('fanzines/$fanzineId', ...)` even when viewing someone else's profile.
- **What to do:**
  1. Add a multi-filter query helper (`fsListenQueryMulti` / `fsQueryMulti` with an optional `onError` callback) in `firebase_init.js` + Dart interop so callers never hang indefinitely on `"Loading..."` if a query fails.
  2. Scope public/non-owner queries to `isLive == true` (`fanzines`), `status == 'published'` (`images`), and `printStatus == 'printed'` (`comments`), while keeping unfiltered queries only when `viewerUid == targetUid` (matching `authorUid` on comments) or viewer is staff.
  3. Update `SharePanel._fetchCommentsIfNeeded`, `AddressRadiusLetters._fallbackBoundedLetters`, and Flutter's `watchImageComments` to filter `printStatus == 'printed'` (or reuse `fsListenCommentsForImage` / `authorUid` split).
  4. Skip the `fsUpdateDoc` self-heal in `MakerTab._resolveMissingCovers()` unless `component.isMe` (or staff).

---

### [x] Step 2 — Close Remaining Firestore Rules Gaps (Handle Squatting, Managed Profiles, Hashtag Tampering & Ownership Takeover)
- **Dependency:** Deploy `firestore.rules` **together with the updated web/Flutter builds** (for `lastVotedTag` hashtag votes, `reserveUniqueCode` -> write doc -> `registerShortcode` ordering, and `game_battles.ownerId`)
- **Where:** `firestore.rules`, `web_shortcode_service.dart`, `shortcode_service.dart`, `hashtag_panel.dart`, `engagement_service.dart`, `web_game_service.dart`, `game_service.dart`, and image/fanzine creation call sites
- **Current issues:**
  1. **`usernames/{handle}` lacks `uid` ownership enforcement:** `allow create` does not require `request.resource.data.uid == request.auth.uid` (for non-staff), so any signed-in user can squat unlimited handles or point handles at arbitrary UIDs; `allow update` also allows mutating `uid`.
  2. **`profiles/{profileId}` lets any signed-in user create unlimited fake managed profiles:** `allow create` permits `request.auth.uid in request.resource.data.get('managers', [])` for *any* signed-in user—not just staff/curators—allowing anyone to create arbitrary `profiles/{anyId}` docs.
  3. **`shortcodes/{id}` allows squatting arbitrary strings & blocking future handles:** For `type == 'fanzine'` and `type == 'image'`, `!exists(.../fanzines/$(contentId))` evaluates to `true` for any fabricated nonexistent ID, letting a signed-in user reserve arbitrary shortcodes that collide with future handles.
  4. **`fanzines/{id}` `update` allows editors/curators to overwrite `ownerId`:** Non-owners in `editors` or `curators` can reassign `ownerId` to take over ownership.
  5. **`images/{id}` partial update hardening:**
     - `isValidHashtagVoteUpdate()` checks that at most 1 key changed in `tags`, but does not verify the value is a UID array changing only by adding/removing `request.auth.uid` (any user can wipe all votes on a tag or write arbitrary values).
     - `isValidAuthenticatedImageCounterUpdate()` does not require `status == 'published'` or exclude anonymous auth.
     - `isValidUsedInFanzinesAppend()` allows any signed-in user to append arbitrary strings (unbounded count/size) to another user's published image without proving ownership/edit rights on that fanzine.
  6. **`game_battles` & `view_logs`:** Both use bare `allow create: if isSignedIn()` with no `uid`/`ownerId` check or field-size bounds.
- **What to do:**
  1. Lock `usernames/{handle}` `create` to `request.resource.data.uid == request.auth.uid` for standard users (allowing managed/alias docs only for `isStaff()`), and make `uid` immutable on `update` unless `isAdmin()`.
  2. Gate `profiles/{profileId}` creation where `profileId != request.auth.uid` behind `isStaff()` (confirming whether regular users ever need to create managed profiles).
  3. Tighten `shortcodes/{id}` `create` for `fanzine`/`image` so `existsAfter(...)` verifies the referenced doc exists and is owned/edited by `request.auth.uid` (or restrict custom/non-standard codes to staff).
  4. Disallow modifying `ownerId` on `fanzines/{id}` updates unless `isFanzineOwner() || isAdmin()`.
  5. Tighten `isValidHashtagVoteUpdate()` (validate list diff contains only `[request.auth.uid]`), gate `isValidAuthenticatedImageCounterUpdate()` on `status == 'published'` + non-anonymous auth, and verify caller fanzine access (plus list cap) on `isValidUsedInFanzinesAppend()`.
  6. Add `uid`/`ownerId` checks and string-length bounds on `game_battles` and `view_logs`.

---

### [x] Step 3 — Make Handle Renaming Atomic & Clean Up Orphaned Handles in `EditInfoPage`
- **Dependency:** Deploy Cloud Functions (`change_my_handle`) together with the updated web build
- **Where:** `apps/bqopd_web/lib/pages/edit_info_page.dart`, `functions/main.py` (`change_my_handle`), `functions/test_change_my_handle.py`
- **Current issue:**
  - Changing a username in `EditInfoPage` performs separate non-atomic writes (`profiles/$uid`, `Users/$uid`, `usernames/$finalUsername`, `shortcodes/${finalUsername.toUpperCase()}`), **never updates `Users/$uid.username`**, and **never deletes the old `usernames/{old}` or `shortcodes/{OLD}`** (which regular users cannot delete under `firestore.rules`).
  - A user can hoard unlimited handles by renaming repeatedly, and a partial failure after line 563 leaves `profiles/$uid.username` out of sync with `usernames/`.
- **What to do:**
  - Implement a small authenticated Cloud Function `change_my_handle(newHandle)` that runs a Firestore transaction to validate the new handle (using the same reserved-slug rules), verify availability, release the old `usernames/{old}` and `shortcodes/{OLD}`, claim the new ones, and update both `profiles/{uid}` and `Users/{uid}` atomically. *(Alternatively, if handle changes aren't needed at launch, make the handle field read-only in `EditInfoPage` after signup and table the callable for post-launch.)*

---

### [x] Step 4 — Complete PII Anonymization in `delete_my_account`
- **Dependency:** Independent
- **Where:** `functions/main.py` (`delete_my_account`), `functions/test_delete_my_account.py`
- **Current issue:**
  - `delete_my_account` removes `Users/{uid}`, `profiles/{uid}`, `usernames/*`, `shortcodes/*`, drafts, and unreferenced Storage files under `uploads/{uid}/`, **but does not clean up**:
    1. `artifacts/bqopd/public/data/comments` where `authorUid == uid` or `userId == uid` — leaving the deleted user's `displayName`, `username`, `location`, and `geo` coordinates publicly visible on comments.
    2. `artifacts/bqopd/public/data/game_characters` where `ownerId == uid`.
    3. `fanzines` where `editorId == uid` (when `ownerId != uid`).
    4. Storage objects under `fanzines/{draftFanzineId}/` written by `compile_map_cover` (`functions/main.py:2681`) when deleting a draft fanzine.
- **What to do:**
  1. Anonymize `authorUid`, `userId`, `displayName` (`"Deleted User"`), `username` (`"deleted_user"`), `location` (`""`), and delete `geo` on non-archival comments authored by `uid` (or delete them, matching your Privacy Policy).
  2. Clear `editorId` on non-owned fanzines where `editorId == uid`, delete/anonymize `game_characters` where `ownerId == uid`, and delete blobs under `fanzines/{fz_doc.id}/` when deleting draft fanzines.
  3. Add unit tests covering these collections in `functions/test_delete_my_account.py` and redeploy functions.

---

### [x] Step 14 — Fix Firebase Hosting `public` Root (`app.exe` Exposure & Static CDN Bypass)
- **Dependency:** Independent *(pair cleanly with Step 6; rebuild & redeploy hosting at launch)*
- **Where:** `firebase.json` (`hosting.public` and `hosting.ignore`)
- **Current issue:**
  - `firebase.json` sets `"hosting.public": "apps/bqopd_web/build/jaspr"` instead of `"apps/bqopd_web/build/jaspr/web"`.
  - As confirmed in `.firebase/hosting.*.cache`, `firebase deploy --only hosting` is publicly uploading **`app.exe`** (the compiled server executable at `https://bqopd.com/app.exe`), `web/.dart_tool/package_config.json` (containing local Windows filesystem paths), and `web/packages/**` (Dart `analyzer`/`test` package sources).
  - Meanwhile, all actual web assets (`main.dart.js`, `styles.css`, `robots.txt`, `assets/...`) are uploaded under `/web/...` instead of `/...`, so every browser asset request misses Firebase Hosting CDN, bypasses `firebase.json` `Cache-Control` headers, and hits Cloud Run instead.
- **What to do:**
  1. [x] Change `"hosting.public"` in `firebase.json` to `"apps/bqopd_web/build/jaspr/web"`.
  2. [x] Add `".dart_tool/**"`, `"packages/**"`, and `".build.manifest"` to `"hosting.ignore"` (verified `packages/` only contains `analyzer`/`build_runner`/`test` build artifacts unused by `main.dart.js`).
  3. Rebuild (`jaspr build`), redeploy hosting, and verify `https://bqopd.com/app.exe` returns `404` and `https://bqopd.com/main.dart.js` serves directly from Firebase Hosting with the configured headers.

---

### [x] Step 15 — Exclude Local Secrets in `.gcloudignore` / `.dockerignore` & Commit Pending Workspace Changes
- **Dependency:** Independent *(complete before running `gcloud builds submit` or `firebase deploy`)*
- **Where:** `.gcloudignore`, `.dockerignore`, and uncommitted/untracked workspace files
- **Current issue:**
  - `.gcloudignore` does not ignore `*.local` or `.env*` (and `.gcloudignore` overrides `.gitignore`), so `gcloud builds submit` uploads `functions/.secret.local` and `functions/.env.local` into the Cloud Build GCS source tarball.
  - `.dockerignore` also lacks `*.local`, `.env*`, `functions/`, and `.firebase/`, so `COPY . .` in `apps/bqopd_web/Dockerfile` copies local secrets and `functions/venv/` into the Stage 1 Docker build context.
  - Additionally, `packages/bqopd_core/lib/bqopd_core.dart` (committed in `cd177c2`) exports 6 untracked files (`folio_manuscript.dart`, `characterbook_models.dart`, `characterbook_builder.dart`, `kenney_glb_synthesizer.dart`, `kenney_asset_catalog.dart`, `kenney_2d_tile_data_uris.dart`), and modified files remain uncommitted. Deploying `HEAD` or `firestore.rules` without them will fail builds or break comments.
- **What to do:**
  1. [x] Add `*.local`, `.env`, `.env.*`, `**/.env`, `**/.env.*`, `functions/`, and `.firebase/` to both `.gcloudignore` and `.dockerignore` (plus `**/venv/`, `**/.venv/`, `**/__pycache__/` to `.dockerignore`).
  2. [x] Stage and commit the 6 untracked `bqopd_core` files and verified working-tree edits before building/deploying.

---

## Priority 1 — Abuse Prevention, Privacy & Cost Hardening

### [x] Step 5 — Add Input Caps & Per-User Rate Limits on Expensive Cloud Functions
- **Dependency:** Independent
- **Where:** `functions/main.py` (`compile_publisher_folio`, `compile_publisher_page`, `compile_map_cover`, `geocode_address`, `fetch_static_map`, `query_nearest_letters`, `resolve_or_cache_geocode`)
- **Current issues:**
  - `compile_publisher_folio` (`2 vCPU / 2048 MB / 300s`) has **no upper limit** on page count in `displayList` or byte length of `fullText` — a single signed-in account can submit hundreds of pages in one call, burning CPU and writing hundreds of WebP objects to Storage.
  - `geocode_address` has no max length on `address`, and `geocode_address`, `fetch_static_map`, and `query_nearest_letters` (which can scan up to 960 comment docs per call) have no per-UID rate limiting.
  - `query_nearest_letters` (`functions/main.py:2046`) reads `comments` via Admin SDK without filtering `doc_data.get("printStatus", "printed") == "printed"`, so unprinted `queued` comments that carry `geo` metadata could be returned before print.
  - `resolve_or_cache_geocode` falls back to public **OpenStreetMap Nominatim** with `User-Agent: bqopd-fanzines-geocoder/1.0 (contact@bqopd.com)`. Nominatim enforces strict `<= 1 req/s` policies and requires a real monitored contact email.
- **What to do:**
  1. Enforce hard payload bounds: e.g., max 64 pages in `compile_publisher_folio`, max 250 KB `fullText`, max 300 chars on `geocode_address` `address`.
  2. Filter `query_nearest_letters` to `doc_data.get("printStatus", "printed") == "printed"` so `queued` comments are never surfaced by radius search.
  3. Add lightweight per-UID sliding-window rate limits (e.g., via a Firestore `rate_limits/{uid}` doc updated in a transaction) on `compile_*`, `geocode_address`, `fetch_static_map`, and `query_nearest_letters`.
  4. Confirm `contact@bqopd.com` is a real inbox (or remove/throttle the Nominatim fallback so Google Geocoding is the sole production provider).

---

### [x] Step 6 — Add HTTP Security Headers, `noindex` on Private Routes & Public SSR Edge Caching
- **Dependency:** Independent *(pair with Step 14 so Hosting CDN headers actually apply to static assets)*
- **Where:**
  - `firebase.json`
  - `apps/bqopd_web/lib/utils/server_response*.dart`
  - `apps/bqopd_web/lib/pages/home_page.dart`, `short_link_page.dart`, `login_page.dart`, `register_page.dart`, `edit_info_page.dart`, `publisher_page.dart`, `terminal_admin_page.dart`
- **Current issues:**
  - `firebase.json` defines caching headers for static assets, **but sets zero HTTP security headers** (`X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy`, `Permissions-Policy`, `Strict-Transport-Security`, `Content-Security-Policy`).
  - Public SSR routes (`/` and `/:code`) send no `Cache-Control` / `CDN-Cache-Control` header, so every viral share or bot hit triggers a fresh Cloud Run SSR render + 4–6 Firestore REST requests even though SSR HTML is identical for all visitors.
  - Utility/admin routes (`/login`, `/register`, `/edit-info`, `/publisher`, `/terminal`) lack `<meta name="robots" content="noindex">` and `Cache-Control: no-store`.
- **What to do:**
  1. Add `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy: strict-origin-when-cross-origin`, `Permissions-Policy`, and `Strict-Transport-Security` to `firebase.json`, plus an initial `Content-Security-Policy-Report-Only` header (covering Firebase, Google Fonts, Maps, reCAPTCHA Enterprise, and Analytics) that you can promote to enforcing once verified.
  2. Extend `server_response_io.dart` with `setServerHeader(context, name, value)` and emit `Cache-Control: public, max-age=0, s-maxage=60, stale-while-revalidate=300` on public `HomePage` and live `ShortLinkPage` SSR responses.
  3. Emit `Cache-Control: no-store` and `<meta name="robots" content="noindex">` on `/login`, `/register`, `/edit-info`, `/publisher`, and `/terminal`.

---

### [x] Step 7 — Validate Image Uploads Client-Side & Strip EXIF/GPS Metadata
- **Dependency:** Independent
- **Where:**
  - `apps/bqopd_web/lib/utils/web_utils_web.dart` (`triggerFilePicker`, `readSelectedFile`)
  - `apps/bqopd_web/lib/components/profile/maker_upload_form.dart`
  - `apps/bqopd_web/lib/components/editor/upload_tab.dart`
  - `apps/bqopd_web/lib/pages/edit_info_page.dart`
- **Current issues:**
  - `triggerFilePicker` uses `accept = 'image/*'` with **no client-side size or MIME check** before base64-reading via `FileReader`. Selecting a >20 MB image, `.heic`, or `.svg` either stalls the browser or fails with a generic Storage Rules error after upload starts.
  - Raw smartphone photos uploaded directly to public Firebase Storage retain **EXIF metadata—including exact GPS coordinates**—which can inadvertently reveal a user's home location even when `addressVisibility` is set to `private`.
- **What to do:**
  1. Restrict `accept` to `image/jpeg,image/png,image/webp,image/gif`, validate MIME type and file size (`<= 20 MB`, matching `storage.rules`) before reading, and surface a clear inline error message if rejected.
  2. Re-encode non-GIF uploads through an offscreen HTML `<canvas>` (preserving aspect ratio, optionally capping extreme dimensions, and exporting as WebP/JPEG) so all EXIF/GPS metadata is stripped before `stUpload`.

---

### [x] Step 8 — Gate Public Writes & Server Compilers Behind `email_verified` *(Anti-Spam)*
- **Dependency:** Independent
- **Where:** `firestore.rules`, `functions/main.py` (`_require_auth`), `apps/bqopd_web/lib/components/`
- **Current issue:**
  - Step 15 sends verification emails and shows a badge on `EditInfoPage`, but **unverified email/password signups can immediately post comments, file moderation reports, upload images, publish live folios, and invoke `compile_*` / `sync_fanzine_printed_comments` / `geocode_address` / `fetch_static_map`**.
- **What to do:**
  1. Decide which actions require `email_verified == true` (note: Google OAuth users are automatically verified). A balanced policy is letting new users browse, edit their own profile, and save private drafts immediately, while requiring `email_verified == true` for commenting, reporting, publishing live folios/images, and invoking server compilers/Maps callables.
  2. Enforce `request.auth.token.email_verified == true` in `firestore.rules` and `token.get("email_verified") is True` in `_require_auth` for those actions, and display a clear inline prompt with a **Resend verification email** button when an unverified user tries them.

---

### [x] Step 9 — Replace Hardcoded Personal Email (`kevin@712liberty.com`) with an Auth Claim
- **Dependency:** Independent
- **Where:**
  - `apps/bqopd_web/lib/repositories/web_upload_repository.dart:18`
  - `apps/bqopd_web/lib/components/profile/maker_tab.dart:242`
  - `apps/bqopd_web/lib/components/profile/curator_tab.dart:437`
  - `apps/bqopd_web/lib/components/editor/upload_tab.dart:238`
  - `apps/bqopd_web/lib/components/curator/curator_upload_tab.dart:238`
  - `apps/bqopd_web/lib/components/panels/manuscript_editor_panel.dart:917`
  - `apps/bqopd_flutter/lib/services/new_fanzine_modal.dart:30`
  - `apps/bqopd_flutter/lib/widgets/new_fanzine_modal.dart:30`
- **Current issue:**
  - Your personal email address (`kevin@712liberty.com`) is hardcoded across 6 web files (compiled into public `main.dart.js`) and 2 Flutter files to enable vanity shortcode generation.
- **What to do:**
  - Replace all 8 hardcoded email checks with an Auth custom claim / role check (e.g., `isAdmin` via `getAuthClaims()` / `UserAccount.isAdmin`).

---

## Priority 2 — Reliability, SEO & UX Polish

### [x] Step 10 — Fix `WebViewService` Session Deduplication & Remove Client Full-Collection Comment Scan
- **Dependency:** Independent
- **Where:** `apps/bqopd_web/lib/repositories/web_view_service.dart` (lines 114–126), `apps/bqopd_web/lib/services/address_radius_letters.dart` (line 545)
- **Current issues:**
  1. `WebViewService._readDefaultSessionStorage()` always returns `null` and `_writeDefaultSessionStorage()` is an empty no-op—so page refreshes ignore session deduplication, re-incrementing view counts and creating duplicate `view_logs` docs on every reload.
  2. `AddressRadiusLetters._fallbackBoundedLetters()` falls back to `fsQuery('artifacts/bqopd/public/data/comments', '', '', '', '')` — an **unbounded full-collection scan of every comment in Firestore**.
- **What to do:**
  1. Wire `_readDefaultSessionStorage` / `_writeDefaultSessionStorage` to `window.sessionStorage` (guarded with `try/catch` for Safari Private Mode).
  2. Replace the unbounded `fsQuery` in `_fallbackBoundedLetters()` with `fsQueryLimit(..., 200)` (or surface an error cleanly when the server callable is unavailable).

---

### [x] Step 11 — Guard Direct `/editor/:fanzineId` & Make Likes/Follows Atomic *(Emulator Hook Done)*
- **Dependency:** Independent
- **Where:**
  - `apps/bqopd_web/lib/pages/fanzine_reader_page.dart`
  - `apps/bqopd_web/lib/repositories/web_engagement_repository.dart`
  - ~~`apps/bqopd_web/web/firebase_init.js` (`ensureFirebaseStorage`, `ensureFirebaseFunctions`)~~ *(completed in commit `6d5bf5d`)*
- **Current issues:**
  1. Direct navigation to `/editor/:fanzineId` (`app.dart:235`) bypasses `ShortLinkPage`'s `canEdit` check, allowing guests or non-owners to open the editor UI on any live fanzine until Firestore rejects their writes.
  2. `WebEngagementRepository.toggleImageLike`, `toggleCommentLike`, and `setFollowStatus` run 2–4 separate non-atomic writes without an in-flight lock—rapid double-clicks or partial failures permanently drift `likeCount`, `followerCount`, and `followingCount`.
  3. ~~*(Local dev DX)* In `firebase_init.js`, lazy-loaded `ensureFirebaseStorage()` and `ensureFirebaseFunctions()` did not attach `.useEmulator(...)` when `window.__bqopdEmulatorsConnected` was true.~~
- **What to do:**
  1. [x] Verify owner/editor/curator/staff permissions inside `FanzineReaderPage` when `isEditingMode == true` and downgrade unauthorized visitors to `ToolScope.reader`.
  2. [x] Wrap like/follow mutations in a Firestore write batch (`db.batch()`) and guard against concurrent duplicate taps per target ID.
  3. [x] Apply `.useEmulator(...)` inside `ensureFirebaseStorage()` and `ensureFirebaseFunctions()` when `window.__bqopdEmulatorsConnected` is set *(verified in `6d5bf5d` / `firebase_init.js`)*.

---

### [ ] Step 12 — Add `sitemap.xml` & Verify `www.bqopd.com` Canonical Redirect
- **Dependency:** Independent
- **Where:** `apps/bqopd_web/web/robots.txt`, `apps/bqopd_web/lib/pages/sitemap_page.dart`, `apps/bqopd_web/lib/utils/server_firestore_client.dart`, Firebase Hosting Console
- **What to do:**
  1. [x] Serve a `/sitemap.xml` endpoint listing `/` plus live public fanzines and public user profiles (cached via `Cache-Control: public, max-age=3600, s-maxage=3600`) and add `Sitemap: https://bqopd.com/sitemap.xml` to `apps/bqopd_web/web/robots.txt`.
  2. [ ] Verify in Firebase Hosting Console that `www.bqopd.com` 301-redirects cleanly to `https://bqopd.com` so search engines don't split indexing across hostnames *(verified via Firebase Hosting API on `bqopd2026`: only `bqopd.com` is registered (`199.36.158.100`, `DOMAIN_ACTIVE`); add `www.bqopd.com` as a custom redirecting domain in Firebase Hosting Console + DNS)*.

---

### [x] Step 13 — Modal Accessibility, `Escape` Dismissal & Small-Screen Viewport Polish
- **Dependency:** Independent
- **Where:** `apps/bqopd_web/lib/app.dart` (`_buildGlobalLoginModalOverlay`), `apps/bqopd_web/lib/components/modals/report_modal.dart`, `apps/bqopd_web/lib/components/profile/account_security_panel.dart`, `apps/bqopd_web/web/styles.css`
- **Current issue:**
  - Modals currently lack `role="dialog"`, `aria-modal="true"`, and `Escape`-key dismissal, and `_buildGlobalLoginModalOverlay` uses `max-height: 600px; overflow: hidden;` which clips on short/landscape mobile screens.
- **What to do:**
  1. Add `role="dialog"`, `aria-modal="true"`, and `Escape` dismissal to the global login modal, `ReportModal`, and the Delete Account modal.
  2. Switch modal containers to `max-height: 92vh; max-width: min(400px, calc(100vw - 24px)); overflow-y: auto;` so they remain usable on compact mobile phones and landscape keyboards.

---

## Tabled Items & Carry-Overs from `pre_launch_v1.md`

### Recommended Before Going Live

#### [ ] Carry-Over 1 — Publish Privacy Policy, Terms of Service & Copyright / DMCA Page *(from v1 Step 17)*
- **Dependency:** Independent
- **Where:** `apps/bqopd_web/lib/app.dart`, `apps/bqopd_web/lib/components/auth/auth_card.dart`, new static page(s)
- **What to do:**
  1. Add `/privacy`, `/terms`, and `/dmca` routes (slugs are already reserved from v1 Step 14).
  2. Cover mailing address privacy levels (`private` / `state` / `city` / `address`), Google Analytics (`G-83CTK9L3NR` from v1 Step 20), Firebase/Google Cloud/Google Maps processors, UGC license & community guidelines, account deletion policy, and a working DMCA takedown email.
  3. Link Terms & Privacy from the `AuthCard` registration screen and a subtle footer/indicia area.

#### [ ] Carry-Over 2 — Set GCP Billing Budgets, API Quotas & Cloud Run Scaling Caps *(from v1 Step 10)*
- **Dependency:** Independent
- **Where:** GCP Console + `cloudbuild.yaml`
- **What to do:**
  1. [ ] Set GCP Billing Budgets & email alerts (e.g., $15 / $50 / $100).
  2. [ ] Set daily/per-minute quotas in GCP Console on Maps Geocoding API, Maps Static API, and Places API.
  3. [x] Add explicit `--max-instances` (`10`), `--concurrency` (`80`), `--memory` (`512Mi`), `--cpu` (`1`), and `--timeout` (`60s`) flags to `cloudbuild.yaml` (override `_MIN_INSTANCES=0` if you prefer scale-to-zero over 1 warm instance during soft launch).

#### Carry-Over 3 — Enforce Firebase App Check on Backends *(2-Step Chain — from v1 Step 9B + SSR Prerequisite)*

##### [x] Carry-Over 3A — Authenticate `ServerFirestoreClient` via Cloud Run Service Account OAuth
- **Dependency:** None *(**must land and deploy before Carry-Over 3B**)*
- **Where:** `apps/bqopd_web/lib/utils/server_firestore_client.dart`, `apps/bqopd_web/lib/utils/server_env*.dart`
- **Why this is required first:** `ServerFirestoreClient` currently calls the Firestore REST API using only `?key=apiKey`. Enforcing App Check on Firestore rejects unauthenticated API-key requests, which will immediately break SSR on `bqopd.com`.
- **What to do:** When running on Cloud Run, fetch and cache an OAuth Bearer token from the GCP Metadata Server (`http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token` with header `Metadata-Flavor: Google`) and send `Authorization: Bearer <token>` on Firestore REST requests (falling back to `?key=apiKey` on localhost/emulators), keeping SSR defense-in-depth `isLive`/`published` checks intact.

##### [ ] Carry-Over 3B — Enable App Check Enforcement on Firestore, Storage & Cloud Functions
- **Dependency:** **Depends on Carry-Over 3A** *(deploy Cloud Run with `ServerFirestoreClient` OAuth first, and verify >99% verified traffic in Firebase Console → App Check)*
- **Where:** Firebase Console + `functions/main.py` (`enforce_app_check=True`)
- **What to do:**
  1. [x] Set `enforce_app_check=True` in `functions/main.py` `set_global_options` (enforced on all `@https_fn.on_call` functions once deployed).
  2. [ ] Enable App Check enforcement for Cloud Firestore, Cloud Storage, and Cloud Functions in Firebase Console (after deploying Carry-Over 3A to Cloud Run and confirming `bqopd_flutter` status if mobile is active).
  3. [ ] Confirm SSR (`https://bqopd.com/` and `https://bqopd.com/<shortcode>`) and incognito browser sessions continue loading with zero errors.

#### [ ] Carry-Over 4 — Final Production Deploy, End-to-End Rehearsal & Smoke Test *(from v1 Step 23)*
- **Dependency:** Independent *(run last right before inviting real users)*
- **What to do:**
  1. Ensure all pending commits (including the 6 untracked `bqopd_core` files and working-tree changes), legacy `comments.printStatus` backfill, and deploys from v1 and v2 are live:
     - `firebase deploy --only firestore:rules,firestore:indexes,storage,functions,hosting`
     - `gcloud builds submit --config cloudbuild.yaml .`
  2. Run full automated tests and confirm 100% pass:
     - `dart test` in `packages/bqopd_core` and `apps/bqopd_web`
     - `.\functions\venv\Scripts\python.exe -m unittest discover -s functions -p "test_*.py"`
  3. Verify production `app_settings/main_settings` (`login_zine_shortcode` / `register_zine_shortcode`) points to a real **live** fanzine, verify admin custom claims via `scripts/bootstrap_admin.py`, and verify `https://bqopd.com/app.exe` returns `404` while `https://bqopd.com/main.dart.js` serves from Firebase Hosting CDN.
  4. Walk through with a **brand-new non-admin account** on desktop + iOS Safari + Android Chrome:
     - Guest visits `/` → lands cleanly on Book of the Week; deep link `/CODE/2` scrolls to page 2; social share preview unfurls cleanly; unknown URL returns HTTP 404.
     - Guest visits **another creator's profile** `/@handle` → Works, Mentions, **Thoughts (comments)**, and public image counts load cleanly with zero `PERMISSION_DENIED` console errors.
     - Email/password sign-up → verification email arrives → forgot password works → login works.
     - Google Sign-In (popup + mobile redirect) → `@handle` claim → refresh stays logged in.
     - Upload image → create & publish folio → like, comment (verify `Pending print` visibility for author before print and public visibility after print), hashtag vote, report → edit profile with `private` vs `city` address visibility (verify street address never appears on public profile).
     - Change password & test account deletion on a disposable test account.
     - Verify non-admin cannot access `/publisher`, `/terminal`, `/editor/<otherLiveFanzine>`, admin Settings tabs, or another user's draft fanzine.

---

### Post-Launch / Future Reminders *(Tabled from v1)*

- [ ] **Custom `/auth/action` page** *(from v1 Step 15)*: Build an in-app `/auth/action` handler in `bqopd_web` for verify-email and password-reset `oobCode`s, then switch Firebase Auth Templates' Action URL from `bqopd-9ce06.firebaseapp.com/__/auth/action` to `https://bqopd.com/auth/action`.
- [ ] **Dedicated `bqopd-staging` Firebase project** *(from v1 Step 21)*: Provision a separate `bqopd-staging` project and add `"staging": "bqopd-staging"` to `.firebaserc` (all runtime env/project parameterization is already in place).
- [ ] **Flutter Mobile App Store Readiness *(2-Step Chain — from v1 Steps 24A → 24B, only when launching native mobile alongside web)***:
  - [ ] **24A — Release Signing, Static/Adaptive App Icons & Identifiers**: Replace `signingConfigs.debug` in `apps/bqopd_flutter/android/app/build.gradle` with a production upload keystore outside Git (`key.properties`), finalize `applicationId` / iOS Bundle ID, and replace `assets/logo400.gif` launcher icons with static PNG / Android Adaptive Icon layers.
  - [ ] **24B — Mobile Crash Reporting, Deep Links & Store Disclosures** *(depends on 24A)*: Add `firebase_crashlytics` to `apps/bqopd_flutter`, configure Android App Links (`assetlinks.json`) & iOS Universal Links (`apple-app-site-association`) on `bqopd.com`, and complete Google Play Data Safety & Apple App Store Privacy forms.
