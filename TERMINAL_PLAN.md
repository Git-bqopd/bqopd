# `terminal` — The Single-World Cyberpunk TTRPG & Variety Fanzine Architecture

Living design and architecture document for **`terminal`**, the cyberpunk TTRPG universe woven into `bqopd`.

---

## 1. The Prime Directive: One World, One Timeline, Zero Shards

**`terminal` is one canonical world no matter how a person interacts with it.**

- **Everything is Canon:** Whether you are reading a printed 24-page fanzine issue, flipping through an interactive digital folio in the browser, looking at a physical fanzine on a table through your smartphone's WebAR camera, or typing commands into a raw SSH socket at 2:00 AM, you are looking at the **exact same world**.
- **Never a Second Server or Shard:** There is no "Server East vs. Server West," no separate instances for different groups, and no isolated sandbox per reader. If a substation in Sector 7G is blown up, or a fixer NPC is bribed, or a dead-drop locker is emptied, that state change is immediate and universal across every medium.
- **Never a Reboot or Alternate Universe:** Time moves forward continuously (anchored to the `bqopd` 52-week publishing calendar and real-time world clock). Old fanzine issues are literal historical artifacts of what happened in the world during that week.
- **Why This Matters:** Because `terminal` is not a single monolithic game loop—it is **a setting that hosts multiple games and experiences**. And because `bqopd` is a **fanzine / magazine / variety show**, a single 24-page issue can mix essays, art, comics, local letters, and *several completely different `terminal` games or experiences* that all coexist in and mutate the same underlying cyberpunk world.

---

## 2. The Three Lenses: Folio/Fanzine, Tabletop WebAR, and the SSH MUD/MOO

Within the Flutter / Jaspr / Firebase stack, players inhabit `terminal` through three complementary surfaces that all read and mutate the exact same world:

| Dimension | 1. The Fanzine / Folio ("A Few Pages at a Time") | 2. Tabletop WebAR ("Paper on the Table + Phone Camera") | 3. The SSH MUD / MOO ("Real-Time Text-Only") |
| :--- | :--- | :--- | :--- |
| **How You Access It** | • Compiled 24-page weekly fanzines (print & digital via `/publisher`).<br>• Interactive Folio pages + `terminal` social button in `bqopd_web` & `bqopd_flutter`. | • Triggered from the **`terminal` social button** on a smartphone web browser while pointing the camera at physical fanzines laid on a table. | • Literal CLI `ssh handle@terminal.bqopd.com` from any terminal.<br>• Embedded CRT terminal panel (`terminal_panel.dart` / `combat_terminal.dart`). |
| **In-World Diegesis** | **Street Media, Paper & Dossiers:** Screamsheets, overhead HQ/apartment grid maps, hardware catalogs, zine articles, cyphers, and tactical turn sheets. | **AR Cyber-Optics / Tactical Tabletop Overlay:** Your phone acts as a cyberdeck scanner projecting animations, units, and tactical HUDs directly onto the printed grid map. | **Jacking into the Net / Local Grid:** Live node traversal, BBS chat, room-to-room movement, MOO object manipulation, packet sniffing, and fast text encounters. |
| **Temporal Rhythm** | **Asynchronous & Deliberate:** Weekly print-run cadence or page-by-page browsing. Study maps, decode clues, or trigger quick 1-click page encounters. | **Co-Located Tabletop Session:** Hybrid wargame + TTRPG + custom scenario app around a real table with 1–6 players scanning their physical pages in. | **Synchronous & Remote:** Tick-based and event-driven text world where you see who else is in the room right now, talk, trade, hack, or fight. |
| **Editorial Format** | **The Variety Show / Magazine:** Mixes 1-page micro-games, overhead grid maps, 4-page turn dossiers, and drama-inducing classified ads alongside UGC. | **1 Positional Anchor + $N$ Scan-Once Builders:** Tracks 1 central map page on the table while ingesting up to 5 other players' QR codes to assemble a custom scenario. | **The Persistent Commons:** A programmable, inspectable text world (MOO) where objects, rooms, NPCs, and terminals persist and react to player commands. |

---

## 3. Splitting the Fun: Page vs. Tabletop WebAR vs. Socket

A core design rule of `terminal` is **never forcing a medium to do what it's bad at**. Reading 8 pages of lore inside an 80×24 SSH window is tedious; trying to have a fast-paced room-to-room shootout via weekly magazine pages is clunky; and trying to live-track 6 separate QR codes simultaneously in mobile WebAR is jittery.

Instead, we split every game and experience across the lenses so each amplifies the others:

### A. What is Fun "A Few Pages at a Time" (Fanzine / Folio)
1. **Visual & Spatial Information That Text Can't Easily Convey**
   - **Overhead Grid Maps (Home / Apartment / HQ / Warehouse):** Top-down tactical grid layouts of a player's apartment, safehouse, or rented warehouse, printed with a clean fiducial/QR anchor so it works both as a readable blueprint and as a physical tabletop WebAR board.
   - **Hardware & Cyberware Catalogs:** 1- or 2-page illustrated spreads ("Chrome & Circuitry Quarterly") with part numbers, power draw specs, and QR/shortcodes.
2. **High-Stakes, Slow-Burn Decisions ("Play-by-Mail" / Downtime TTRPG)**
   - **The 2–4 Page Crew / Character Dossier:** Your weekly turn recap—showing your character's current condition, territory heat, faction standing, and strategic orders for the coming week.
   - **Territory & Syndicate Politics:** Faction influence maps across carrier routes / city sectors where players commit resources between issues.
3. **Magazine "Variety Show" Micro-Games (1–2 Pages Each)**
   - **Cryptograms & Signal Intercepts:** A 1-page hex/cipher puzzle or redacted corporate memo where readers deduce a password, frequency, or coordinate.
   - **In-World Classifieds & Personals:** Short 1-column or 1-page ads containing dead-drop locations, bounty contracts, or secret MOO command syntax.

### B. What is Fun on the Physical Tabletop (Smartphone WebAR via the `terminal` Button)
1. **Bringing the Printed Overhead Grid Map to Life**
   - A player lays their current game turn (e.g., the overhead grid map of their Apartment, HQ, or Rented Warehouse) flat on a table, opens `bqopd` on their smartphone browser, and taps the **`terminal` social button** to launch the WebAR camera view.
   - Looking at the physical page through the phone camera projects live animations and tactical overlays directly onto the paper grid (e.g., patrolling hired thugs, security camera cones, stashed grenade crates, holographic mixtape visualizers, or breach animations).
2. **The "1 Positional Anchor + 5 Scan-Once" Scenario Builder (Wargame + TTRPG Hybrid)**
   - **Why Not Track 6 QR Codes Live?** Continuously tracking 6 separate moving QR codes in a mobile web browser is computationally heavy and brittle when hands, dice, or coffee cups get in the way.
   - **The Solution — Track One, Ingest Five:**
     1. **Anchor Scan (Positionally Tracked):** The primary page laid on the table (e.g., Player 1's HQ / Warehouse Overhead Grid Map) is scanned as the **single positional AR reference point**. The browser camera locks onto this one page to align the 2.5D/3D grid overlay with the physical paper.
     2. **Participant / Modifier Scans (Scan-Once to "Learn About Them"):** Up to 5 other players at the table (or additional pages from back issues—characters, hired gang ads, weapon schematics) scan their QR codes **once**. The app reads each code, fetches that entity's live canonical state from Firestore, and registers them into the active tabletop scenario—**without needing to positionally track their pages afterward!**
     3. **Custom Scenario Assembly:** Whatever combination of QR codes the group scans dynamically builds the custom RPG/wargame scenario for that table session (e.g., *Host's Apartment Grid* + *3 Visiting Player Characters* + *1 Hired Gang Ad* = a live playable tactical defense or heist right on top of the physical zine page).

### C. What is Fun in "Real-Time Text-Only" (SSH MUD / MOO)
1. **Presence, Atmosphere & Co-Op Social Space**
   - Hanging out in a neon-lit noodle bar or underground relay node (`look`, `say`, `emote`, `whisper`), overhearing rumors from NPCs or other live players, and trading physical/digital items.
2. **MOO-Style Programmable Objects & World Tinkering**
   - Inspecting and interacting with persistent in-world machines: `examine vending_machine`, `insert token into slot`, `program drone`, `leave note in locker 42`, `splice cable`.
   - Players can leave behind graffiti, rigged traps, data-caches, or custom-scripted MOO objects that remain in that room for the next player who walks in.
3. **Live Netrunning, Stealth & Fast Resolution**
   - Real-time dungeon/subnet crawling where you use the map from your Fanzine to navigate blind text corridors, bypass ICE, and extract data before the trace completes.

---

## 4. "Keep on the Borderlands" Permanence, Private-to-Public Unfogging & Reader-Driven Drama

Three foundational `bqopd` platform rules turn every fanzine page into a permanent, playable TTRPG module:

### A. Evergreen "Live" Print Media & Digital Twins (2026 $\rightarrow$ 2099)
- Just like a D&D group today can pick up a 1979 printing of *The Keep on the Borderlands* and play it, **every printed `terminal` page is permanently "live."**
- Because every physical page mailed by `bqopd` has a permanent **Digital Twin** on the web (keyed by its `imageId` / `shortCode` and printed QR marker), if someone finds a physical copy of a 2026 fanzine turn, adventure, or advertisement in 2099, they can lay it on a table, scan it via the `terminal` button (or enter its shortcode in SSH), and interact with the state of that location, its survivors, its ruins, or its artifacts in the single world.
- Past game matter is never thrown away as "expired turns"—every printed page is a permanent geographical or historical node in the world.

### B. Weaponizing the `bqopd` "Private Until Made Public" Gimmick
- Across **all** of `bqopd` (not just game pages), newly printed and mailed fanzines are **hidden from public view** on the app.
- Only the **owner of the media** (the recipient it was compiled for and mailed to) can choose to make a fanzine **Public**. Once made public, it stays public **forever** on their profile.
- **`terminal` takes direct mechanical advantage of this rule:**
  - Suppose a few players rent a warehouse and hire thugs to protect it. That warehouse, its overhead grid layout, and its guards are printed in their weekly "game turn" pages.
  - While the fanzine is **Private**, their operation is hidden ("fog of war")—only people physically at their table (scanning the paper zine in WebAR) or invited in-game know where it is.
  - The moment a player flips that fanzine to **Public** on their profile (or when their in-world activity spawns **1-page `terminal` Advertisements** in other people's fanzines), **anyone reading that page on their profile can now interact with that warehouse and those thugs!**

### C. 1-Page `terminal` Ads & Turn Pages as Contextual Mini-Games (The `terminal` Social Button)
- Every `terminal` page or 1-page Advertisement is a self-contained micro-module:
  - **On the Page (Visual / Print Layer):** Shows the setting (e.g., *Sector 7G East Dock Warehouse* or an *Overhead Apartment Grid*), the characters/gang members involved, character or gear drawings, a chart of stats, weapons, prices, or mixtapes, and its scannable QR/AR anchor.
  - **On the `terminal` Social Toolbar Button (Interactive Layer):** Notice that `TerminalRowPanel` and `TerminalColumnPanel` in `terminal_panel.dart` already receive `final String imageId` of the exact page the reader is looking at!
  - When a reader presses the **`terminal` button** in the social toolbar while viewing that page, they can:
    1. **Interact Directly via the Contextual Menu:**
       - `[1] Buy hand grenades from gang member`
       - `[2] Listen to gang member's mixtape`
       - `[3] Kill gang member`
    2. **Launch Tabletop WebAR Camera Mode (on Smartphone Browser):**
       - Point their phone camera at the physical page on the table to see the overhead grid map animate, and scan up to 5 other players'/cards' QR codes to launch a live tabletop wargame/RPG scenario on that map!
- **Readers Become the "NPCs" & Ads Become Drama Generators:**
  - You don't need artificial AI filler traffic to make the world feel alive: **the "NPCs" are literally anyone reading your public fanzines on your profile page, or anyone flipping past a `terminal` Advertisement in their own fanzine.**
  - `terminal` Advertisements (which `/publisher` packs into 1-page slots and spread-alignment gaps across the circulation list) are **purposefully engineered to create in-game drama**—inviting random readers to buy contraband from your crew, play your gang's mixtape, or ambush your hired guards, immediately mutating your warehouse's canonical state in Firestore!

---

## 5. The Multi-Surface Bridge: How Paper, WebAR, Social Button & SSH MUD Talk to Each Other

The magic of the single world happens when an action in one medium causes a tangible effect in all the others.

```mermaid
flowchart TB
    subgraph Zine["Physical & Digital Fanzine Pages (imageId + QR Code)"]
        Z1["1. Overhead Grid Map Turn Page\n(Apartment / HQ / Warehouse)\nUsed as Positional WebAR Anchor"]
        Z2["2. Other Players' Turn / Gear Pages\n(Up to 5 Scanned Once to Ingest\ninto the Tabletop Scenario)"]
        Z3["3. 1-Page Terminal Ad\n(Gang Contraband / Mixtape)\nPacked into Other Zines"]
    end

    subgraph Button["'terminal' Social Toolbar Button (Smartphone & Web)"]
        B1["Contextual Page Menu:\n• Buy hand grenades\n• Listen to mixtape\n• Kill gang member"]
        B2["Smartphone WebAR Tabletop View:\n• Live 1-Anchor Grid Animation\n• +5 Scanned Player/Item Roster\n• Wargame / TTRPG Turn Resolution"]
    end

    subgraph World[("Single Canonical World\n(Firestore + World Engine)")]
        State["Canonical State\n• Page-Bound Encounters & Grid Maps (by imageId)\n• Active Tabletop AR Sessions\n• Rooms, Warehouses & MOO Objects\n• Characters, Thugs & Inventory\n• Immutable World Event Log"]
    end

    subgraph SSH["SSH MUD / MOO (Real-Time Text)"]
        M1["Walk into the Same Warehouse / HQ\nvia Room Graph or Shortcode"]
        M2["See Live Thug HP, Grid Positions,\nLoot, Mixtape Plays & Corpse State"]
    end

    Z1 -->|Positional AR Tracking| B2
    Z2 -->|Scan-Once QR Ingest| B2
    Z1 --> B1
    Z3 --> B1
    B1 -->|Mutates Canonical State| State
    B2 <-->|Real-Time Tabletop Sync| State
    M1 <--> State
    State --> M2
    State -->|Compiles next week's turn & ads| Z1
```

### Concrete Cross-Medium Loops
1. **Tabletop WebAR Session $\rightarrow$ Canonical World ("1 Anchor + 5 Scanned Players")**
   - A group of friends lays Player 1's **Apartment / HQ Overhead Grid Map** fanzine page on the table and taps the **`terminal` social button** on their smartphones to enter WebAR mode.
   - The phone camera tracks that single map page to render an animated tactical overlay on the physical paper grid.
   - Five other players scan their own turn/character QR codes once. The app learns who is at the table and spawns their characters (plus any scanned gear or gang ads) into a custom tactical wargame/TTRPG scenario on that grid. Every move or firefight resolved on the table updates the canonical Firestore world.
2. **Profile Readers & Ad Viewers $\rightarrow$ Canonical World ("Readers as NPCs")**
   - A player rents a warehouse and stocks it with hand grenades and a hired thug. An ad for the gang's surplus grenades (or the player's public turn page) is viewed by a reader.
   - The reader clicks the **`terminal` social button** on that page and selects `Buy hand grenades from gang member` (transferring credits/items in Firestore) or `Kill gang member` (initiating a quick resolution that wounds or kills that specific guard in the canonical database).
3. **Fanzine / WebAR $\rightarrow$ SSH MUD ("Paper & Tabletop Sync with the Socket")**
   - Every printed game page or overhead grid map is also a canonical `WorldRoom` in the SSH MUD. A player logged in via `ssh` while a tabletop WebAR session (or web button interaction) is happening in that warehouse literally sees the players, the thugs, and the aftermath in real time!
4. **SSH MUD $\rightarrow$ Fanzine ("The Socket Writes the Magazine")**
   - Actions taken in the SSH MUD (renting a warehouse, upgrading an apartment's defenses, hiring thugs, or raiding another crew's turf) generate both the **owner's private weekly overhead grid / turn pages** and the **drama-inducing 1-page `terminal` Advertisements** that `/publisher` distributes into other recipients' fanzines!

---

## 6. Technical Architecture in `bqopd_workspace`

We already have a unified Dart + Firebase workspace (`bqopd_core`, `bqopd_web`, `bqopd_flutter`, and `/publisher`'s `FanzineBlueprintEngine` + `PublisherLayoutEngine`). Here is how `terminal` fits cleanly into that architecture:

### Layer 1: Shared Canonical Models & Engine (`packages/bqopd_core`)
The current `game_models.dart` (`GameCharacter` and `BattleLog` auto-battler) is a placeholder and will be replaced by the canonical single-world schema:
- **`PageEncounter` & `OverheadGridMap` (Keyed by `imageId` / `shortCode`):**
  - Links any fanzine page or 1-page Ad (`imageId`)—whether printed in 2026 or scanned in 2099—to:
    1. Its live canonical `WorldRoom` and `WorldEntity` actors (e.g., the warehouse gang member).
    2. Its contextual **`TerminalPageAction`** list (`buy_item`, `play_media`, `attack_actor`, `scan_ar_tabletop`).
    3. Its **`OverheadGridSpec`** (grid dimensions e.g. `8×10`, wall/tile coordinates, furniture/cover nodes, spawn tiles, and Kenney asset IDs mapping each tile to both its 2D print sprite and 3D `.glb` WebAR model).
- **`TabletopArSession` ("1 Anchor + $N$ Ingest" State):**
  - Represents an active tabletop encounter anchored to a single scanned map page (`anchorPageId` / `roomId`), holding up to 5 ingested participant QR payloads (`ingestedEntityIds`, `ingestedPageIds`), unit grid positions `(gridX, gridY)`, initiative/turn state, and live animations.
- **`WorldState` & `WorldClock`:** Global canonical tick, current ConWeek/cycle, global sector states (power grid, alert levels, syndicate control).
- **`WorldRoom` & `MooObject`:**
  - `WorldRoom`: `id`, `sectorId`, `linkedPageIds`, `gridSpec`, `title`, `description`, `exits`, `occupantIds`, and embedded `MooObject` list.
  - `MooObject`: Inspectable, stateful objects inside rooms (`grenade_crate`, `boombox_mixtape`, `dead_drop_box`, `auto_turret`) with grid coordinates, Kenney asset IDs, and verbs that work across SSH, the `terminal` social button, and Tabletop WebAR!
- **`WorldEntity` (Player Characters, Hired Thugs & Persistent Actors):**
  - Replaces `GameCharacter`. Holds `ownerId`, `handle`, `role` (`player`, `hired_thug`, `vendor`), `currentRoomId`, `gridPos`, `kenneyCharacterId`, `stats`, `condition` (`alive`, `wounded`, `dead`), `inventory`, `mixtapeUrl`/`dialogue`, and `factionId`.
- **`WorldEvent` (The Canonical Ledger):**
  - Append-only event stream (`id`, `timestamp`, `weekId`, `roomId`, `sourcePageId`, `actorIds`, `verb`, `headlineCandidate`, `narrativeLog`).

### Layer 2: Contextual `terminal` Social Button, Smartphone WebAR & Real SSH Server
- **Upgrading `TerminalRowPanel` & `TerminalColumnPanel` (`terminal_panel.dart`):**
  - Because `TerminalRowPanel(imageId: ...)` and `TerminalColumnPanel(imageId: ...)` already receive the active page's `imageId`, clicking the `terminal` icon in the social toolbar provides three unified tabs/modes:
    1. **Contextual Page Encounter:** Immediate choices for the current page (`Buy hand grenades from gang member`, `Listen to mixtape`, `Kill gang member`) + live activity log.
    2. **Tabletop WebAR Scanner (`[SCAN TABLETOP / AR]`):**
       - Uses browser `navigator.mediaDevices.getUserMedia` + lightweight JS QR/marker pose detection + Three.js/WebGL `.glb` overlay right inside the Jaspr web app on mobile smartphones.
       - **Step 1 (Lock Anchor):** Point at an Overhead Grid Map fanzine page on the table to lock the 1 positional anchor and project Kenney `.glb` 3D props, characters, and animations onto the physical grid.
       - **Step 2 (+ Scan Players/Cards):** Tap `[+ SCAN PLAYER / PAGE QR]` to scan up to 5 other players' fanzine QR codes once, ingesting their characters/gear into the scenario roster without tracking their physical paper afterward.
    3. **Live MOO Console (`[JACK INTO SOCKET]`):** Direct text command prompt connected to the same room.
- **Pure Dart SSH Daemon (`apps/terminal_ssh` using `dartssh2`):**
  - Standalone Dart server application that accepts real `ssh <handle>@terminal.bqopd.com` connections and drops players into the exact same `WorldRoom` graph and `MooObject` state.

### Layer 3: Publisher & Fanzine Integration (`FanzineBlueprintEngine`)
- **Overhead HQ Grids + Turn Pages + Drama-Generating 1-Page Ads:**
  - Every `terminal` turn page and ad compiled by `/publisher` includes a clean scannable QR / fiducial badge tied to its canonical `shortCode` / `imageId`:
    1. **Overhead Grid Map Pages (`terminal_grid_map`):** Printed with an explicit tactical grid using Kenney 2D top-down sprites/orthographic renders so they double as physical tabletop wargame maps for WebAR.
    2. **Private Turn Pages (`BlueprintSlotSource.terminalTurn`):** Packed into the owner's weekly fanzine (hidden until the owner makes the fanzine public, or scanned physically at the table).
    3. **Drama-Engineered 1-Page Ads (`terminal_drama_ad`):** 1-page mini-game ads featuring that warehouse's gang members, gear chart, and mixtape, packed into *other* readers' fanzines!

---

## 7. Visual & 3D Asset Pipeline: Standardized on Kenney (`kenney.nl`) `CC0` Kits

We are standardizing `terminal`'s visual and WebAR asset library on **[Kenney (`kenney.nl`)](https://kenney.nl/assets)** public-domain (`CC0`) 2D + 3D asset packs.

### Why Kenney (`CC0`) Fits `terminal` Perfectly
1. **1:1 Matching 2D Print Tiles $\leftrightarrow$ 3D WebAR `.glb` Models:**
   - Kenney's modular kits are built on a strict unified unit grid and include **both 2D top-down/isometric sprites and matching 3D `.glb` (`glTF 2.0`) models**.
   - This means a single canonical `assetId` in `OverheadGridSpec` (e.g., `crate_explosives`, `wall_corridor`, `desk_terminal`, `character_thug`) renders as a crisp **2D high-contrast ink/blueprint tile on the printed fanzine page**, and pops up in the **exact same grid square as a 3D `.glb` object** when viewed through the smartphone WebAR camera!
2. **Ultra-Lightweight for Mobile Browser WebAR:**
   - Kenney `.glb` files are tiny (typically `10 KB – 150 KB` per model with shared texture atlases), meaning an entire apartment/warehouse grid + 6 scanned characters loads almost instantaneously over mobile data when a player taps the `terminal` button.
3. **Zero Licensing Friction (`CC0` Public Domain):**
   - Safe to bundle directly inside `apps/bqopd_web/web/assets/terminal/`, bake into printed fanzines mailed to subscribers, and preserve permanently in Digital Twins from 2026 to 2099 with zero royalties or DRM lock-in.

### Core Kenney Kits to Curate into `assets/terminal/kenney/`
- **Characters & Gang Units:** *Blocky Characters* / *Mini Arena* / *Animated Characters* (`.glb` low-poly characters + animations for players, hired thugs, fixers, and security guards).
- **Apartments, HQs & Warehouses (Grid Tiles & Props):** *Furniture Kit*, *Conveyor Kit* (industrial warehouse crates, rollers, lockers), *Space Kit* / *City Kit (Commercial & Industrial)* (terminals, servers, doors, walls, security props).
- **Weapons & Contraband:** *Blaster Kit* (modular sci-fi/cyberpunk firearms, grenade launchers, crates, and ammo pickups for both 1-page gear charts and 3D AR overlays).
- **Print vs. AR Shader Styling:**
  - **In Print (`2000×3200` Fanzine Page):** Rendered as high-contrast black-and-white blueprint linework / halftones so pages print cleanly and provide high-contrast edges for camera tracking.
  - **In Smartphone WebAR:** Rendered in Three.js/WebGL either with Kenney's crisp native palette or an optional **Cyberdeck Hologram / CRT cel-shader** (`#00FF41` phosphor green / `#EC4899` terminal pink accents) rising off the physical paper.

---

## 8. Phased Implementation Roadmap

### Phase 1: Canonical World, Kenney Asset Catalog & Weekly Turn Templates (`packages/bqopd_core`) — Complete
- [x] Replace placeholder `game_models.dart` and `i_game_service.dart` with canonical single-world models: `WorldRoom`, `OverheadGridSpec`, `MooObject`, `WorldEntity`, `PageEncounter` (bound to `imageId`), `TerminalTurnPacket`, `TabletopArSession` (1 positional anchor + up to 5 ingested QR entities), and `WorldEvent`.
- [x] Create a `KenneyAssetCatalog` in `bqopd_core` mapping canonical `terminal` tile/prop/character IDs to both their **2D fanzine print graphic** and their **3D `.glb` WebAR model path**.
- [x] Register the 4 core `terminal` page templates (`terminal_grid_map`, `terminal_dossier`, `terminal_screamsheet`, `terminal_drama_ad`) in `PageTemplateRegistry` and build the pure-Dart `TerminalWorldEngine`.
- [x] Seed the first canonical scenario: **The Sector 7G Warehouse & HQ Overhead Grid + Gang Ad** using Kenney kit assets.

### Phase 2: Contextual `terminal` Social Button & Kenney `.glb` Smartphone WebAR (`apps/bqopd_web`) — Complete
- [x] Bundle the selected Kenney 2D PNG/SVG tiles and 3D `.glb` models under `apps/bqopd_web/web/assets/terminal/kenney/`.
- [x] Upgrade `WebGameService` and `terminal_panel.dart` (`TerminalRowPanel` & `TerminalColumnPanel`) so pressing the `terminal` social button on a fanzine page or ad loads its `imageId`-bound `PageEncounter` menu (`Buy hand grenades from gang member`, `Listen to gang member's mixtape`, `Kill gang member`).
- [x] Add the **Smartphone WebAR Tabletop mode** inside `terminal_panel.dart`: camera feed with single-marker positional overlay rendering Kenney `.glb` 3D props/characters onto the physical overhead grid map + the **"Scan-Once (+5 QR)"** roster builder.

### Phase 3: Real SSH MUD Server (`apps/terminal_ssh`) & `/publisher` Turn/Ad Generation
- [ ] Create `apps/terminal_ssh` (`dartssh2` server) so players can `ssh` into the exact same warehouse/apartment room and MOO objects.
- [ ] Connect `/publisher` (`FanzineBlueprintEngine`) to output scannable Overhead Grid Map turn pages and 1-page drama-inducing `terminal` ads distributed across the circulation list.
