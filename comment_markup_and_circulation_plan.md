# Implementation Plan: Comment Markup Tags & Paper-First 2-Level Threads

> **Status:** Design Locked (Ready for Implementation when approved)  
> **Scope:** `packages/bqopd_core`, `apps/bqopd_web` (Jaspr), `functions/`, and `firestore.rules`  
> **Deferred:** Circulation Social Toolbar Button & Panel (moved to Section 6 for a separate future pass)

---

## 1. Confirmed Design Decisions

1. **Comment Markup Syntax (`{{COMMENT: <id>}} ... {{/COMMENT}}`):**
   * Exact opening tag: **`{{COMMENT: <commentId>}}`** (no inline author/location hint on the opening tag).
   * Reply opening tag: **`{{REPLY: <commentId> | to=<parentCommentId>}} ... {{/REPLY}}`**.
2. **Sync Policy on Edit (Genesis vs. Reprint):**
   * **Genesis Page Edit:** Editing the body text inside `{{COMMENT: id}} ... {{/COMMENT}}` on its **genesis page** writes back to `comments/{id}.text` on save/publish (keeping the canonical comment, Text Panel, and Comments Panel identical).
   * **Reprint Edit:** Editing inside `{{COMMENT: id}} ... {{/COMMENT}}` on a **reprint** (where `currentImageId != genesisImageId`) acts as a **local print excerpt/override** for that page only, preserving `comments/{id}.text` intact while keeping the `commentId` link for the Comments Panel.
3. **Comments Panel Presentation (Unified Feed with Ordering & Badges):**
   * Single **unified feed** on any page:
     1. **Printed comments first (at the top)** — comments whose `{{COMMENT: id}}` / `{{REPLY: id}}` block is printed on this page (`P ∈ printedImageIds`), shown with a **`PRINTED HERE`** / **`LETTER`** badge (plus origin info if reprinted).
     2. **App comments below/after** — comments written *about* this page (`aboutImageId == P`, not printed on `P`), shown with either **`Pending print`** (while `printStatus == 'queued'`, visible to author/staff) or **`Printed in <Fanzine Title> · p. <N>`** (once `printStatus == 'printed'`).
4. **Circulation Social Panel:** Deferred to a separate follow-up implementation (data fields `printedImageIds` / `printAppearances` are still recorded on publish so future Circulation support works seamlessly without backfilling).

---

## 2. The Three-Relationship Comment Model (Zero Recursion)

Every document in `artifacts/bqopd/public/data/comments/{commentId}` participates in **three distinct, non-recursive relationships**:

| Relationship | Field(s) on `comments/{id}` | Meaning | Example (*Sandman* #29 + `"whatever"` + *Fractilezine*) |
| :--- | :--- | :--- | :--- |
| **1. `printedOn` (Genesis + Reprints)** | `genesisImageId`, `printedImageIds[]`, `printAppearances[]` | Every physical printed page carrying this comment’s ink. The first printed page is its **genesis page**. | • Neil Ahlquist’s letter → **genesis:** *Sandman* #29 (p. 2); **reprint:** Radius Letter `91bqopd0` (p. 12).<br>• `"whatever"` → **genesis:** *Fractilezine* #7 (p. 14) once printed. |
| **2. `aboutImageId` (Subject Page)** | `aboutImageId` (legacy fallback: `contentId`) | The page the reader was looking at when they wrote the comment. | • `"whatever"` → `aboutImageId` is *Sandman* #29 (p. 2). |
| **3. `replyTo` (Flat 2-Level Threading)** | `replyToCommentId` (nullable; **root comments only**) | Links a **Reply** to its parent **Root Comment**. Strictly capped at **2 levels** (Root → Reply; reply comments have **no** reply button under them). | • Editor’s italicized reply under Neil’s letter in *Sandman* #29 (`replyToCommentId = neil_cmt_id`).<br>• An app user replying to Neil’s letter or to `"whatever"`. |

### Strict 1-Hop Visibility Rules (Zero Recursion)
When opening the **Comments Panel** on any Page `P` (`imageId`):
1. **Top Group — Printed on Page `P`:**
   * Fetch all root comments where `P ∈ printedImageIds` (ordered by appearance order in Page `P`'s `referencedCommentIds`, or chronological fallback).
   * Attach any 2nd-layer replies (`replyToCommentId == root.id`), **plus** if a reply itself is printed on `P` while its root is not, fetch and display its parent root above it.
2. **Bottom Group — Written About Page `P`:**
   * Fetch all root comments where `aboutImageId == P` (excluding any already shown in the Top Group), ordered chronologically.
   * Attach any 2nd-layer replies (`replyToCommentId == root.id`).
3. **Hard Stop:** Never cascade across entity mentions (e.g., Neil mentioning *Sandman* #20 inside #29 stays an Entity link, not a comment on #20).

### Paper-First Visibility Lifecycle (`printStatus`)
* **`queued`** (new app comments & replies submitted in the reader):
  * Hidden from public readers until printed on paper.
  * Visible to the comment author and editors/curators/staff with a **`Pending print`** badge so writers see what they submitted and publishers can pull them into an upcoming `/publisher` issue.
* **`printed`** (historical curator transcriptions + any app comment once compiled onto a published page):
  * Visible publicly on its genesis page, any reprint pages, and its `aboutImageId` page (badged **`Printed in <Fanzine> · p. <N>`** when viewed on `aboutImageId`).

---

## 3. Comment Markup Tag Design (`packages/bqopd_core` & `apps/bqopd_web`)

### Syntax
```markdown
{{COMMENT: cmt_neil_91}}
Dear Sandfolk,

Neil has an uncanny way of topping the quality of his previous storylines...

Yours till waking,
Neil Ahlquist
Minneapolis, MN
{{/COMMENT}}

{{REPLY: cmt_ed_reply_91 | to=cmt_neil_91}}
Every time I try to remember how far the Sandman's realm extends, I feel drowsy, my eyelids feel heavy, and a Love Boat rerun comes on...
{{/REPLY}}
```

### Parsing & Rendering Behavior
1. **Metadata Resolution:**
   * `displayName`, `@handle` (`username`), `authorUid`, `location`, and `historicalDate` are read from `comments/{commentId}` (not duplicated inside the opening tag).
   * The inner text between `{{COMMENT: id}}` and `{{/COMMENT}}` (or `{{REPLY: id | to=parentId}}` and `{{/REPLY}}`) is rendered as the letter/reply body—supporting multi-paragraph prose, blank lines, and `[[Wiki-Links]]`.
   * `{{REPLY: ...}}` blocks render in *italics* (matching classic printed lettercols) and preserve the parent-child relationship.
2. **Print Plate Compilation (`PublisherLayoutEngine` + `PublisherCompiler`):**
   * `PublisherLayoutEngine.compileToDisplayList()` recognizes `{{COMMENT: ...}} ... {{/COMMENT}}` and `{{REPLY: ...}} ... {{/REPLY}}` blocks, formats the resolved author header + body (italics for replies) + `---` divider, and records `referencedCommentIds` in `PageLayoutSheet.metadata` (included in `computeSheetHash()` so editing a comment triggers smart-diff re-render of only that dirty sheet!).
   * `TextHtmlRenderer.renderToHtml()` renders the block into static HTML (`<article class="reader-comment-block" data-comment-id="...">`) for `TextReaderPanel`.
3. **Genesis Write-Back vs. Reprint Local Excerpt:**
   * When saving/publishing a page (`EditTextPanel` or `ManuscriptEditorPanel`):
     * Parse every `{{COMMENT: id}} ... {{/COMMENT}}` and `{{REPLY: id | ...}} ... {{/REPLY}}` block on the sheet.
     * Compare the sheet’s `imageId` against `comments/{id}.genesisImageId`:
       * **If `genesisImageId == imageId` (or unset):** update `comments/{id}.text` with the edited block body (if changed and caller has permission).
       * **If `genesisImageId != imageId` (reprint):** keep the edited body as the local print excerpt on that page’s Markdown/plate without overwriting `comments/{id}.text`.
   * Record `referencedCommentIds` on `images/{imageId}` and stamp `printStatus = 'printed'`, `genesisImageId` (if empty), `printedImageIds` (`arrayUnion`), and `printAppearances` on each `comments/{id}`.

---

## 4. Implementation Roadmap

### Phase 1: Core Models & Markup Parser (`packages/bqopd_core`)
* Extend `PageLayoutSheet` / `PublisherLayoutEngine` and `TextHtmlRenderer` to parse and render `{{COMMENT: id}} ... {{/COMMENT}}` and `{{REPLY: id | to=parentId}} ... {{/REPLY}}`.
* Track `referencedCommentIds` per compiled `PageLayoutSheet` and include resolved comment metadata/body in `computeSheetHash()`.
* Add unit tests in `packages/bqopd_core/test/` covering multi-paragraph comment blocks, italicized reply blocks, per-sheet `referencedCommentIds`, and `computeSheetHash()` sensitivity.

### Phase 2: Firestore Rules, Comment Schema & Server Stamping (`firestore.rules`, `functions/main.py`)
* Update `firestore.rules` for `artifacts/{appId}/public/data/comments/{commentId}`:
  * Read access: `resource.data.get('printStatus', 'printed') == 'printed' || (isSignedIn() && (resource.data.authorUid == request.auth.uid || isStaff()))` (backwards compatible: existing docs without `printStatus` default to `'printed'`).
* Update `compile_publisher_page` (and/or add a server helper) in `functions/main.py`:
  * Accept `referencedCommentIds` (and page appearance metadata), write `referencedCommentIds` onto `images/{imageId}`, and stamp `printStatus: 'printed'`, `genesisImageId` (if unset), `printedImageIds`, and `printAppearances` onto each referenced `comments/{commentId}` via Admin SDK.

### Phase 3: Curator & Publisher Integration (`apps/bqopd_web`)
* **Curator Workbench (`CommentsPanel`):**
  * Add 2-level reply support (`replyToCommentId`, max depth = 2 — reply button shown only on root comments).
  * When a curator transcribes a letter or reply in Curator mode on a scanned page (`images/{imageId}`), automatically append its `{{COMMENT: id}} ... {{/COMMENT}}` or `{{REPLY: id | to=parentId}} ... {{/REPLY}}` block to `images/{imageId}.text`, rebuild `text_html`, and stamp `referencedCommentIds` so the **Text** panel stays automatically populated without double-typing.
* **Compiler & Manuscript Editor (`PublisherCompiler`, `EditTextPanel`, `ManuscriptEditorPanel`):**
  * Hydrate `comments/{id}` metadata (`displayName`, `username`, `location`, `historicalDate`) when compiling pages containing `{{COMMENT: id}}` / `{{REPLY: id}}`.
  * Implement Genesis write-back vs. Reprint local-override sync on save/publish.
* **`AddressRadiusLetters`:**
  * Emit `{{COMMENT: id}} ... {{/COMMENT}}` (and paired `{{REPLY: ...}}` blocks when present) in the assembled `FolioManuscript` instead of detached flat Markdown.
  * When `/publisher` or `AddressRadiusLetters` prints a queued `replyToCommentId` comment, automatically include its parent root comment block directly above it.

### Phase 4: Unified 2-Level Comments Panel UI (`apps/bqopd_web`)
* Update `WebEngagementRepository` & `CommentsPanel`:
  * Query both `printedImageIds array-contains imageId` and `aboutImageId == imageId` (plus legacy `contentId == imageId` fallback).
  * Render a single **unified feed**:
    1. **Printed on this page** first (with `PRINTED HERE` / `LETTER` badge), each with its nested 2nd-level replies.
    2. **App responses written about this page** below (with `Pending print` for queued author/staff previews or `Printed in <Fanzine> · p. <N>` once printed), each with its nested 2nd-level replies.
  * Support submitting new `queued` root comments (`aboutImageId = currentImageId`) and 2nd-level replies (`replyToCommentId = root.id`, no reply button on replies).

---

## 5. Verification Plan (When Implemented)
* `dart test` in `packages/bqopd_core` and `apps/bqopd_web` covering `{{COMMENT}}`/`{{REPLY}}` parsing, `sheetHash`, genesis vs. reprint sync logic, and 1-hop unified feed merging/ordering.
* `dart analyze` clean across `packages/bqopd_core` and `apps/bqopd_web`.
* `python -m py_compile functions/main.py` and Firestore rules unit/emulator check for `queued` vs. `printed` comment visibility.
* Manual walkthrough:
  1. Transcribe a letter + italicized editor reply on *Sandman* #29 p. 2 → verify both appear in the **Text** panel automatically and in the **Comments** panel.
  2. Compile `AddressRadiusLetters` (`91bqopd0`) → verify the compiled page displays the letter in **both** the **Text** and **Comments** panels, and trimming a sentence on the reprint does **not** alter `comments/{id}.text`.
  3. Post a new `"whatever"` comment on *Sandman* #29 p. 2 → verify `Pending print` visibility before print, and `Printed in Fractilezine #X · p. Y` badge below Neil’s printed letter once printed.

---

## 6. Deferred: Circulation Social Panel (Separate Future Pass)
* Add `BonusRowType.circulation` and `ReaderTool(id: 'Circulation', label: 'circulation', ...)` in `ReaderToolsConfig`.
* Add `apps/bqopd_web/web/assets/social_toolbar/circulation.svg` and `CirculationRowPanel` / `CirculationColumnPanel` showing every fanzine (`printAppearances` + `usedInFanzines` fallback) where the page—and any `{{COMMENT: id}}` blocks printed on it—has appeared in print.
