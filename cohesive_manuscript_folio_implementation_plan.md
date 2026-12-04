# Implementation Plan: Cohesive Manuscript Folios & Smart-Diff Multi-Page Publishing

## Role & Instructions for Gemini in Android Studio
You are implementing an architectural upgrade in the `bqopd` monorepo (`packages/bqopd_core`, `apps/bqopd_web`, and `functions/`). 

**Before writing any code:**
1. Search the workspace and read the exact current implementations of the files referenced in **Section 2 (Codebase Discovery Checklist)**.
2. Match existing naming conventions, serialization patterns (`toJson`/`fromJson` or Firestore maps), state management patterns, and error handling already used in `bqopd`.
3. Implement this plan **phase by phase**, running `dart analyze` / `flutter analyze` and relevant unit tests after each phase before moving to the next.
4. **Strict Backwards Compatibility:** Existing Single UGC Pages (`images/{imageId}`) and "Anthology / Bucket" Folios (ordered lists of standalone scans/uploads) **must continue working without breaking changes or required database migrations**.

---

## 1. Architectural Goal

Currently, `bqopd` treats a Folio (`fanzines/{fanzineId}`) purely as an ordered playlist ("bucket") of independent `images/{imageId}` documents:
- Clicking `new text page` creates one isolated `imageId` and forces manual page-by-page overflow splitting past $189$ grid lines.
- `AddressRadiusLetters.buildFolio` compiles a continuous 24-page Markdown document via `PublisherLayoutEngine.compileToDisplayList()`, rasterizes 24 pages, and **discards the unified manuscript**, shattering the output into 24 disconnected pages that cannot reflow if edited later or re-run without minting 24 brand-new `imageId`s and losing shortcodes/likes/comments.

We are introducing **Tier 3: The Cohesive Manuscript Folio** alongside existing Single UGC Pages and Anthology Folios:
1. **Folio-Owned Source of Truth:** A Folio can own a unified Markdown manuscript (`manuscriptText`) and a shared Folio image pool (`manuscriptImages`, mapping tags like `{{img01}}` to image URLs/metadata).
2. **Mixed Signatures (Hybrid Folios):** A single Folio can contain both **standalone locked pages** (e.g., Page 1 Front Cover art, centerfold photo spreads, Page 24 Back Cover) and **manuscript-flow pages** (`flowSource: 'manuscript'`) that automatically flow around standalone pages.
3. **In-Place Smart-Diff Reconciliation:** Re-rendering a manuscript hashes each compiled `PageLayoutSheet` (`sheetHash`), reuses existing `imageId`s in sequential order, **only re-rasterizes pages whose `sheetHash` actually changed**, and preserves likes, comments, view counts, and shortcodes on `images/{imageId}`.
4. **Upgraded `AddressRadiusLetters`:** `AddressRadiusLetters` saves its generated Markdown and image map into the Folio's manuscript fields and runs the reconciliation pipeline—turning machine-generated Radius Letters into living, human-editable publications that can also be refreshed non-destructively.

---

## 2. Step 0: Codebase Discovery Checklist

Inspect these files first to confirm exact class names, field names, and signatures:
- `packages/bqopd_core/lib/src/layout/publisher_layout_engine.dart` (and related display list / `PageLayoutSheet` / `FontMetrics` / `TextHtmlRenderer` classes)
- `packages/bqopd_core/` models for Folio / `Fanzine`, `FanzinePage`, `PageTemplateRegistry`, and Image metadata
- `apps/bqopd_web/lib/utils/publisher_compiler.dart`
- `apps/bqopd_web/` UI files: `upload_tab.dart`, `curator_upload_tab.dart`, `edit_text_panel.dart`
- `apps/bqopd_web/` service/feature for `AddressRadiusLetters` (`buildFolio` and helpers)
- `functions/main.py` (`compile_publisher_page` and `compile_publisher_folio`)
- `apps/bqopd_web/web/firebase_init.js` (`window.renderPublisherPage` and `window.renderPublisherPages`)

---

## 3. Phase 1: Core Data Models & Layout Engine (`packages/bqopd_core`)

### 1.1 Folio & Page Model Extensions
Update the Folio (`Fanzine`) and `FanzinePage` models (with null-safe defaults so all existing Firestore documents deserialize cleanly):

1. **On the Folio (`Fanzine`) model (or dedicated subdocument `fanzines/{fanzineId}/manuscript/main` if Folio doc size is constrained—prefer fields on Folio if lightweight, or subdoc if Folio docs are watched broadly in feed lists):**
   - *Architectural Check:* Inspect how `fanzines/{fanzineId}` is queried. If feed/grid views stream full `fanzines` documents in bulk, store the large text body in `fanzines/{fanzineId}/manuscript/main` (`manuscriptText`, `manuscriptImages`, `updatedAt`, `targetPageCount`) and keep lightweight summary flags on `fanzines/{fanzineId}` (`hasManuscript: bool`, `manuscriptSheetCount: int`). If `fanzines/{fanzineId}` is only loaded per-folio, keeping fields directly or in `manuscript/main` is fine—**prefer `fanzines/{fanzineId}/manuscript/main` for clean read bandwidth** while storing `hasManuscript: bool` on the parent Folio doc.
   - Define `FolioManuscript` model in `bqopd_core`:
     - `String rawMarkdown` (the unified multi-page Markdown text)
     - `Map<String, FolioManuscriptAsset> assets` (maps keys like `img01`, `img02` to asset storage URL / dimensions / caption / source `imageId`)
     - `String templateId` (default `'basic_text'`)
     - `int? targetMaxPages` (default `24`, soft warning threshold in UI)
     - `bool showRunningHeaders` (optional future-ready flag, default `false`)
     - `DateTime? updatedAt`

2. **On `FanzinePage`:**
   - `String? flowSource`: `'manuscript'` for pages managed by the Folio's continuous manuscript compiler; `null` or `'standalone'` for traditional UGC uploads, scans, covers, or standalone single-page text plates.
   - `String? sheetHash`: deterministic hash of the compiled `PageLayoutSheet` commands + resolved asset URLs for that page. Used to skip redundant server rasterization.
   - `int? manuscriptSheetIndex`: $0$-based index among the compiled manuscript sheets.

### 1.2 Explicit `{{PAGE_BREAK}}` & Per-Sheet Metadata in `PublisherLayoutEngine`
Inspect `PublisherLayoutEngine.compileToDisplayList()` in `packages/bqopd_core/lib/src/layout/publisher_layout_engine.dart`:

1. **Support `{{PAGE_BREAK}}`:**
   - Alongside `{{COLUMN_BREAK}}`, recognize `{{PAGE_BREAK}}` (case-insensitive or exact token matching `{{COLUMN_BREAK}}` conventions).
   - When encountered, immediately advance the layout cursor to Column $0$, Row $0$ of the **next page** (avoid creating an extra blank page if the cursor is already at Column $0$, Row $0$ of a fresh page, unless explicitly repeated).
2. **Per-Sheet Source Text & Static HTML Slice:**
   - Ensure each generated `PageLayoutSheet` carries (or can produce):
     - `sheetText`: the plain/Markdown text slice actually rendered on **that specific page** (so `images/{imageId}.text` and `text_html` remain accurate per page for search, accessibility, and reader overlays—not dumping all 24 pages of text onto every single `imageId`).
     - `sheetHtml`: pre-baked HTML for that specific sheet via `TextHtmlRenderer`.
3. **Deterministic `sheetHash` Calculation:**
   - Add a pure Dart helper method `String computeSheetHash()` on `PageLayoutSheet` (e.g., FNV-1a 64-bit hex or SHA-256 / MD5 from `crypto` if already in `pubspec.yaml`—do not add heavy external dependencies if pure Dart FNV-1a / DJB2 + length suffices, or use `package:crypto` if already present in `bqopd_core`).
   - Include in the hash input: sheet dimensions, background/theme settings, every draw command (text string, font family/weight/size, $x$, $y$), and every placed image's URL + bounding rect on that sheet.
   - Exclude volatile timestamps or page IDs from `sheetHash` so identical visual output always yields the exact same hash.

### 1.3 Phase 1 Unit Tests
Add unit tests in `packages/bqopd_core/test/`:
- Multi-page compilation with `{{PAGE_BREAK}}` and `{{COLUMN_BREAK}}`.
- Verifying `computeSheetHash()` changes on Page 2 when a typo changes on Page 2, while Page 1's `sheetHash` remains identical, and Pages 3+ keep identical `sheetHash` values when line wraps do not shift across the page boundary.
- Verifying per-sheet `sheetText` / `sheetHtml` contains only that page's content.

---

## 4. Phase 2: Non-Destructive In-Place Page Overwrite (`functions/main.py` & `PublisherCompiler`)

### 2.1 Audit Server & Fallback Rasterizers for In-Place Updates
Inspect `compile_publisher_page` in `functions/main.py` and `window.renderPublisherPage` in `apps/bqopd_web/web/firebase_init.js`:

1. **Firestore Merge Safety (`images/{imageId}`):**
   - Check how `compile_publisher_page` writes to `db.collection('images').document(image_id)`.
   - **CRITICAL:** When re-rendering an *existing* `imageId`, it **MUST** use `set(..., merge=True)` (or conditional update) and **MUST NOT** overwrite existing social/identity fields (`shortcode`, `createdAt`, `likesCount`, `commentsCount`, `viewsCount`, `ownerId`, `tags`, etc.) if the document already exists.
   - Only set initial creation fields (`createdAt`, `shortcode`, initial counters) when creating a brand-new `imageId` (or pass `isUpdate: true` in the payload).
   - Always update `text`, `text_html`, `updatedAt`, `sheetHash`, and any cache-busting version parameter / image URL metadata your app uses when WebP files are overwritten at the same Storage path (`original.webp`, `list.webp`, `grid.webp`).
2. **Cache-Busting Check:**
   - Inspect how `bqopd_web` loads `original.webp`, `list.webp`, and `grid.webp` URLs in `Image.network` / HTML `<img>`.
   - When `original.webp` is overwritten in Firebase Storage for an existing `imageId`, ensure the download URL or query parameter (e.g., `?v=<timestamp>` or refreshed Firebase Storage download token stored on `images/{imageId}` and `FanzinePage`) updates so browsers immediately display the newly rendered WebP plate instead of serving a stale cached image.

### 2.2 Implement `reconcileAndPublishManuscript` in `PublisherCompiler`
In `apps/bqopd_web/lib/utils/publisher_compiler.dart` (or a dedicated `ManuscriptReconciler` helper called by `PublisherCompiler`):

Implement a method with clear progress reporting:

```dart
typedef ManuscriptRenderProgressCallback = void Function(ManuscriptRenderProgress progress);
```

Where `ManuscriptRenderProgress` reports:
- `int totalSheets` (total manuscript pages compiled, e.g., $24$)
- `int dirtySheetsTotal` (how many pages actually need rendering, e.g., $2$ out of $24$)
- `int dirtySheetsCompleted`
- `int? currentPageNumber` ($1$-based Folio page number currently rendering)
- `String statusMessage`

#### Reconciliation Algorithm (Step-by-Step):
1. **Compile in Browser:**
   - Run `PublisherLayoutEngine.compileToDisplayList()` on `manuscript.rawMarkdown` + `manuscript.assets`, producing `sheets = [sheet_0, sheet_1, ..., sheet_{N-1}]`.
   - Compute `sheetHash` for each `sheet_k`.
2. **Partition Existing Folio Pages (Preserving Mixed Signatures):**
   - Read the Folio's current `pages` list (`List<FanzinePage>`).
   - Walk the existing `pages` list:
     - Pages with `flowSource != 'manuscript'` (such as a custom Front Cover at index $0$, a centerfold insert at index $11$, or a Back Cover) remain **pinned at their relative positions** (specifically: leading standalone pages stay at the front; mid-folio standalone pages stay anchored at their 0-based index if within bounds; trailing standalone pages like a Back Cover stay at the end if marked or positioned after all manuscript pages).
     - Collect existing `manuscriptSlots = pages.where((p) => p.flowSource == 'manuscript').toList()` in order.
3. **Match Sheets $0 \dots N-1$ to `manuscriptSlots`:**
   - For $k = 0 \dots N-1$:
     - **Case A ($k < \text{manuscriptSlots.length}$ — Existing Slot):**
       - Reuse `existingSlot = manuscriptSlots[k]` (`id`, `imageId`, `shortcode`).
       - Compare `existingSlot.sheetHash == sheets[k].sheetHash`.
       - If **equal** (clean): No Cloud Function call needed! Keep `existingSlot` as-is (just update `manuscriptSheetIndex: k`).
       - If **different** (dirty): Queue `sheets[k]` to render **in place** onto `existingSlot.imageId` (`isUpdate: true`), updating `sheetText`, `sheetHtml`, `sheetHash`, and refreshed image URLs.
     - **Case B ($k \ge \text{manuscriptSlots.length}$ — New Slot):**
       - Mint a new `FanzinePage` id + new `imageId` (and shortcode via your existing helper).
       - Queue `sheets[k]` to render onto the new `imageId` (`isUpdate: false`), tagged with `flowSource: 'manuscript'`, `manuscriptSheetIndex: k`, `sheetHash: sheets[k].sheetHash`.
4. **Handle Shrunk Manuscripts ($\text{manuscriptSlots.length} > N$):**
   - If the user deleted text and the manuscript shrank from e.g. $24$ sheets to $22$ sheets:
   - Remove the trailing excess `'manuscript'` entries ($k \ge N$) from the Folio's active `pages` array so blank/stale trailing text pages don't linger in the reader.
   - **Do NOT delete** the underlying `images/{imageId}` documents automatically if they have comments/likes—instead either keep them as unlinked archive docs or store their `imageId`s in a `recycledManuscriptImageIds: List<String>` list on `fanzines/{fanzineId}/manuscript/main` so if the manuscript grows back from $22$ to $24$ pages later, it can even reclaim those slots!
5. **Sequential / Small-Batch Execution Loop:**
   - Execute queued dirty sheet renders sequentially or in small bounded batches of $2\text{--}3$ concurrent `compile_publisher_page` calls (with automatic fallback to `window.renderPublisherPage` if the Cloud Function fails, matching existing `PublisherCompiler` behavior).
   - After each page (or small batch) completes, invoke `onProgress(...)` and incrementally persist updated `FanzinePage` state if helpful so the Folio workspace columns visibly update live as pages render.
6. **Persist Final State:**
   - Save `FolioManuscript` (`fanzines/{fanzineId}/manuscript/main`) and update `fanzines/{fanzineId}` (`pages`, `hasManuscript: true`, `manuscriptSheetCount: N`, `updatedAt`).

---

## 5. Phase 3: Unified Manuscript Editor UI (`apps/bqopd_web`)

Integrate the Manuscript workflow cleanly into the existing Folio editing UI without removing or breaking single-page `new text page` editing:

### 3.1 Entry Points
1. **`UploadTab` & `CuratorUploadTab`:**
   - Next to `new text page`, add a **`manuscript (multi-page)`** button (labeled **`edit manuscript`** if `folio.hasManuscript == true`).
2. **`EditTextPanel` Integration:**
   - If a user clicks on a page in Columns 1/2 whose `flowSource == 'manuscript'`, open the **Manuscript Editor** (optionally scrolled/focused near that page's text or showing a banner: *"This page is part of the Folio Manuscript (Sheet X of N)"*) rather than silently detaching it as an isolated 1-page overflow box. Provide an explicit secondary action *"Detach as Standalone Page"* only if the curator genuinely wants to break a single page out of the manuscript flow.

### 3.2 Manuscript Editor Panel / Drawer Features
Build `ManuscriptEditorPanel` (matching the visual design language, typography, colors, and chip buttons of `EditTextPanel`):
1. **Formatting & Tag Toolbar:**
   - Existing formatting chips: `# H1`, `## H2`, `---`, `{{COLUMN_BREAK}}`, plus **`{{PAGE_BREAK}}`**, `[[Wiki-Link]]` helper, and **Folio Image Pool Picker (`{{img01}}`)**.
2. **Shared Folio Image Pool (`manuscript.assets`):**
   - Allow picking existing images from the gallery/uploads or uploading photos into the Folio's shared asset pool (`img01`, `img02`, ...), showing small thumbnail chips that insert `{{img01}}` at the cursor position in the manuscript `<textarea>` / `TextField`.
3. **Zero-Latency Live Pagination Gauge:**
   - Debounce ($150\text{ ms}$) calls to `PublisherLayoutEngine.compileToDisplayList()` in pure Dart as the user types.
   - Display a live status bar:
     - **`Pages: 18 / 24 · Grid Lines: 3,310 / 4,536 · Dirty Pages: 3`**
     - Show how many pages will actually re-render based on `sheetHash` comparison against the currently published Folio pages!
     - If `totalSheets > targetMaxPages` (e.g., $> 24$), show an amber warning badge (still allowing compilation unless hard-capped by Folio settings).
4. **Dual Save Actions:**
   - **`Save Draft`** — Saves `rawMarkdown` and `assets` immediately to Firestore (`fanzines/{fanzineId}/manuscript/main`) in $< 200\text{ ms}$ without rasterizing WebP plates.
   - **`Render Updated Pages (K)`** (or **`Render All N Pages`** on first publish) — Runs `PublisherCompiler.reconcileAndPublishManuscript(...)` with a live progress bar (`Rendering page 5 of 24 (1 of 2 changed)...`).

---

## 6. Phase 4: Upgrade `AddressRadiusLetters` to Use Cohesive Manuscripts

Inspect `AddressRadiusLetters` (specifically `buildFolio` and any re-run / update flows):

1. **Stop "Compile and Shatter":**
   - Keep `AddressRadiusLetters`'s existing Markdown + `{{imgXX}}` assembly logic intact.
   - Instead of calling one-shot `compileAndPublishMultiPage` and discarding the Markdown source, save the assembled Markdown and `assets` map directly as the Folio's `FolioManuscript` (`fanzines/{fanzineId}/manuscript/main`).
   - Call `PublisherCompiler.reconcileAndPublishManuscript(...)` to materialize/update the Folio's `'manuscript'` page slots.
2. **Benefits Unlocked Automatically:**
   - Immediately after `AddressRadiusLetters` generates a 24-page Folio, a curator can click **`edit manuscript`**, tweak local history prose on Page 3, add a `{{PAGE_BREAK}}`, or insert another archival photo, and click **`Render Updated Pages`**—reflowing the entire Radius Letter cleanly.
   - Re-running `AddressRadiusLetters` on an existing Folio updates changed pages **in place**, reusing existing `imageId`s, preserving all shortcodes, likes, comments, and views, and skipping unchanged pages in $< 1\text{ s}$.
   - If the curator added a custom illustrated Front Cover (`flowSource: 'standalone'` at Page 1) or Back Cover (`flowSource: 'standalone'` at the end), re-running or editing the Radius Letter manuscript flows seamlessly between the covers without overwriting them.

---

## 7. Verification & Acceptance Criteria

Before marking implementation complete, verify all of the following:

- [ ] `dart test` passes in `packages/bqopd_core` (including new `{{PAGE_BREAK}}`, `sheetHash`, and per-sheet text slice tests).
- [ ] `flutter analyze` passes cleanly in `packages/bqopd_core` and `apps/bqopd_web` with zero errors or new warnings.
- [ ] Python syntax & type check passes on `functions/main.py` (`python3 -m py_compile functions/main.py`), confirming `compile_publisher_page` merges updates on existing `images/{imageId}` without clobbering `shortcode`, `createdAt`, `likesCount`, `commentsCount`, or `viewsCount`.
- [ ] **Scenario 1 (Fresh 24-Page Manuscript):** Pasting $\sim 12,000$ words into `ManuscriptEditorPanel` displays live page/line counts in $< 20\text{ ms}$, renders pages sequentially/in small batches with live progress, and populates `pages[]` with `flowSource: 'manuscript'` and valid `sheetHash` values.
- [ ] **Scenario 2 (1-Word Typo Fix on Page 5):** Fixing a single typo on Page 5 that doesn't shift Page 6's first line shows `Dirty Pages: 1` in the editor and re-renders **only Page 5** in place while reusing Page 5's `imageId` and leaving Pages 1–4 and 6–24 untouched.
- [ ] **Scenario 3 (Reflow Across Pages):** Inserting two paragraphs on Page 2 re-renders Pages 2+ in place (reusing their `imageId`s) while leaving Page 1 untouched.
- [ ] **Scenario 4 (Mixed Signature / Covers):** Adding a standalone uploaded Front Cover at index $0$ (`flowSource: null` / `'standalone'`) and re-rendering the manuscript keeps the Front Cover at Page 1 and flows manuscript sheets starting at Page 2.
- [ ] **Scenario 5 (`AddressRadiusLetters`):** Generating a Radius Letter populates `fanzines/{fanzineId}/manuscript/main`, can be opened and edited in `ManuscriptEditorPanel`, and re-running updates dirty pages in place without generating duplicate orphaned `imageId`s.
- [ ] **Scenario 6 (Backwards Compatibility):** Existing Single UGC uploads, standalone `new text page` items, and scanned Anthology Folios load, reorder, and edit identically to before.