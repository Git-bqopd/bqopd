# `terminal` SSH MUD / MOO — Architecture, Heartbeat & Startup Plan

Companion design and implementation guide to [`TERMINAL_PLAN.md`](./TERMINAL_PLAN.md) covering **Phase 3: The Real-Time SSH MUD / MOO (`apps/terminal_ssh`)**.

---

## 1. Where We Are Starting From

Because Phases 1 and 2 of [`TERMINAL_PLAN.md`](./TERMINAL_PLAN.md) are already built in `packages/bqopd_core` and `apps/bqopd_web`, we do **not** have to build a MUD engine from scratch:

- **`TerminalWorldEngine` (`packages/bqopd_core/lib/src/game/terminal_world_engine.dart`)** is already pure Dart (no Flutter or Firebase dependencies) and already parses text commands via `executeCommand()` (`look`, `examine`, `go`, `buy`, `listen`, `kill`, `unlock`, `say`, `inventory`, `status`, `help`).
- **Canonical Models (`packages/bqopd_core/lib/src/models/game_models.dart`)** already define `WorldStateSnapshot`, `WorldRoom`, `MooObject`, `WorldEntity`, `PageEncounter`, `OverheadGridSpec`, and `WorldEvent`.
- **What is missing:**
  1. An always-on **SSH2 server process (`apps/terminal_ssh`)** that accepts `ssh handle@terminal.bqopd.com`.
  2. A **24/7 heartbeat loop** (`WorldTicker`) for live room broadcasts, NPC patrols/behaviors, timers, and world ticks.
  3. **Concurrency-safe synchronization** between `apps/terminal_ssh` and `apps/bqopd_web` (the `terminal` social button & Tabletop WebAR) so both mutate the same canonical world without overwriting each other.
  4. **MOO-style in-world creation & scripting verbs** so players can leave persistent artifacts, traps, notes, and programmable objects behind.

---

## 2. Answering the "Second Database / Riverpod / 24/7 Heartbeat" Question

### Riverpod vs. Redis (and Do You Need a Second Database?)
First, a quick name clarification:
- **Riverpod** is a Dart/Flutter *client-side state management* library (in the same category as `bloc`, which `bqopd_core` already uses). It is not a database.
- The product in the database/realtime-state category you are probably thinking of is **Redis** (or **Valkey** / **Google Cloud Memorystore**) — an ultra-fast, in-memory key-value and pub/sub server.

**Do you need Redis (or any second database) to run a 24/7 MUD heartbeat?**
**No — not for `terminal`.**

Here is why:
1. **Classic MUDs run the heartbeat in the server's RAM, not in a database.**
   - In classic MUDs/MOOs (DikuMUD, LambdaMOO, Evennia), a single long-running server process holds the live world graph, active TCP/SSH sockets, combat ticks, and NPC timers directly in **memory (RAM)**.
   - A `Timer.periodic` loop in Dart (e.g., ticking every 1–2 seconds) updates NPC positions, trace timers, or bleeding effects and pushes ANSI text directly down the open SSH sockets in microseconds—zero database queries per tick.
2. **Firestore remains your single durable database.**
   - You **do not** want to write every 1-second heartbeat tick to Firestore (that would burn reads/writes and cost money for idle ticks).
   - Instead, `terminal_ssh` loads the canonical world from **Firestore** on startup, runs the live heartbeat in RAM, and **persists meaningful state changes** (a player buys grenades, kills Razor, drops a MOO object, moves rooms, or a periodic 60-second dirty checkpoint) back to Firestore.
3. **When *would* you ever add Redis?**
   - Only if `terminal` grew so huge that you needed **multiple horizontal server processes** (for example, 5 separate SSH/WebSocket machines sharing live pub/sub room chat and distributed locks). Because `terminal`'s Prime Directive is **"One World, One Timeline, Zero Shards"**, a single Dart process handles thousands of concurrent text-only SSH connections effortlessly in RAM.

---

## 3. Critical Hosting Reality: Why `terminal_ssh` Cannot Run on Cloud Run

Right now, `apps/bqopd_web` deploys to **Google Cloud Run** (`cloudbuild.yaml`). However:
- **Cloud Run only routes HTTP, HTTPS, gRPC, and WebSockets (ports 80/443).** It does **not** accept raw inbound TCP connections on port `22` for SSH.
- Cloud Run instances also scale/idle and terminate connections after request timeouts, which breaks persistent 24/7 MUD heartbeats and long-lived SSH sessions.

### Recommended Infrastructure Setup
Run `apps/terminal_ssh` as a tiny, always-on Linux VM (or container host) right alongside your GCP project:
- **Host:** Google Compute Engine (`e2-micro` or `e2-small` in `us-central1`, same region as your Cloud Run & Firestore) — or Fly.io / Hetzner VPS.
- **DNS:** Point an `A` record for `terminal.bqopd.com` to the VM's static external IP.
- **Port Management (Important!):** Do not lock yourself out of server administration!
  - Either run the **host's administrative OpenSSH** on a private/IAP tunnel (GCP Identity-Aware Proxy) or port `22222`, and bind `apps/terminal_ssh` to **port `22`** so players can simply type `ssh handle@terminal.bqopd.com` with no `-p` flag.
  - Or run `terminal_ssh` on `2222` internally and use `iptables` / `nftables` to forward public port `22 -> 2222`.
- **Host Key Persistence:** Store the server's Ed25519 host key in a persistent volume / GCP Secret Manager so redeploying the server never triggers `WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!` for players.

---

## 4. Fixing the Single-Document Concurrency Problem Before Launch

Look closely at how `WebGameService` (`apps/bqopd_web/lib/repositories/web_game_service.dart`) and `firestore.rules` currently work:
- Today, the entire world is stored in **one document**: `artifacts/bqopd/public/data/terminal_world/canonical_prime`, and `firestore.rules` only allows `isTerminalGM()` to write to it.
- If a reader on the website clicks **"Buy hand grenades"** at the exact same second an SSH player types **`kill razor`**, two separate writers overwriting the entire `canonical_prime` JSON blob will **clobber each other's changes** (last writer wins).

### Two Ways to Solve This Cleanly
1. **Option A (Best & Simplest): Make `terminal_ssh` the Single Authoritative World Server**
   - `terminal_ssh` owns the canonical `WorldStateSnapshot` in RAM, runs the 24/7 heartbeat, and checkpoints to Firestore.
   - `terminal_ssh` also exposes a lightweight HTTPS/WebSocket API (using Dart's built-in `shelf` or `dart:io` `HttpServer` behind Caddy/Nginx TLS) on port `443` (e.g., `https://socket.terminal.bqopd.com`).
   - `WebGameService` (`bqopd_web`) sends `executePageAction`, `executeTerminalCommand`, and WebAR moves directly to that API (authenticated with the user's Firebase ID token!).
   - **Result:** Zero race conditions, true sub-50ms bidirectional sync between a web button click, a phone WebAR table, and an SSH terminal—and still **no second database**.
2. **Option B: Granular Firestore Documents + Transactions**
   - Split `canonical_prime` into subcollections (`rooms/{roomId}`, `entities/{entityId}`, `encounters/{imageId}`, `events/{eventId}`, `ar_sessions/{sessionId}`) and mutate via Firestore transactions or Cloud Functions (`functions/main.py`).
   - Still viable, though `terminal_ssh` must then subscribe to Firestore changes and reconcile them with its RAM heartbeat. Option A is much cleaner for real-time MUD play.

---

## 5. Step-by-Step Startup Roadmap for `apps/terminal_ssh`

### Step 1: Scaffold `apps/terminal_ssh`
- Create `apps/terminal_ssh/pubspec.yaml` inside the Dart workspace:
  - `bqopd_core` (path: `../../packages/bqopd_core`) — reuses `TerminalWorldEngine`, `WorldStateSnapshot`, `WorldRoom`, `MooObject`, `WorldEntity`, `WorldEvent`.
  - `dartssh2` — pure-Dart SSH2 server & client library (`SSHServer`, key auth, keyboard-interactive auth, PTY & shell channels).
  - `googleapis` + `googleapis_auth` (or `dart_firebase_admin`) — for reading/writing Firestore and verifying Firebase ID tokens from `bqopd_web`.
  - `shelf` / `shelf_web_socket` (if using Option A's unified HTTP/WS bridge for `bqopd_web`).

### Step 2: Authentication & Canonical Identity (`ssh handle@terminal.bqopd.com`)
Players need their SSH character to be the **same entity** tied to their `bqopd` account, fanzine turns, and inventory:
- **SSH Public Key Auth (Best UX):** Add an optional `sshPublicKeys: List<String>` field to `UserProfile` on `bqopd_web` so players can paste their `~/.ssh/id_ed25519.pub` once and jack straight in without a password.
- **One-Time Jack-In Code (Keyboard-Interactive Fallback):** If someone connects without a matching key, prompt them inside SSH for a 6-digit jack-in PIN generated from the `[JACK INTO SOCKET]` tab in `terminal_panel.dart`.
- **Guest Mode:** Allow `ssh guest@terminal.bqopd.com` (or unauthenticated new handles) to spawn into a public commons/alley as a temporary `Runner_xxxx` entity so curious zine readers who type the SSH address from a printed page can play immediately.

### Step 3: PTY Session Manager & ANSI Terminal Renderer
An SSH server is not a raw line-by-line HTTP endpoint—it manages live terminal sessions:
- **Negotiate PTY & Window Size:** Handle `pty-req` (`xterm-256color`, columns × rows) and `window-change` events from `dartssh2`.
- **Input Line Discipline:** Buffer keystrokes per connected `ClientSession`, handle `\r`/`\n`, backspace (`\x7f` / `\b`), arrow-key command history, `Ctrl+C` (interrupt/clear line), and `Ctrl+D` (clean disconnect).
- **ANSI Phosphor Theme:** Format `TerminalEngineResult.outputLines` with ANSI escape codes matching `terminal`'s visual identity (phosphor green `#00FF41`, terminal pink `#EC4899` alerts, dim slate descriptions, clean ASCII box headers for rooms & inventory).
- **Live Room Broadcasts:** Maintain a `Map<String, Set<ClientSession>>` (or `entityId -> ClientSession`). When any player or web button mutates a room, immediately push a formatted line to every SSH session currently in that `roomId` (clearing and redrawing their active input prompt cleanly).

### Step 4: Add the 24/7 Heartbeat (`TerminalWorldEngine.tick`)
Add a pure, deterministic tick method inside `bqopd_core`'s `TerminalWorldEngine`:
```dart
static TerminalEngineResult tickWorld({
  required WorldStateSnapshot state,
  required DateTime now,
})
```
Drive it from `apps/terminal_ssh` with a `Timer.periodic(const Duration(seconds: 2), ...)`:
- **NPC & Thug AI:** Patrol schedules, guard alertness decay, vendor restocks, or ambient flavor lines (`Razor ejects a spent mag and lights a synth-cigarette.`).
- **Timed Mechanics:** Subnet ICE trace countdowns, temporary door unlocks relocking, boombox mixtape playback finishing, or combat round resolution.
- **World Clock & ConWeek Sync:** Advance the canonical `WorldClock` and emit scheduled `WorldEvent`s (like Sector 7G power brownouts) so both the SSH world and the next weekly `/publisher` fanzine compile from the same timeline.
- **Dirty Checkpoint Persistence:** Track a `isDirty` flag and flush snapshots/events to Firestore on meaningful mutations (and every ~60s if dirty, plus on `SIGINT`/`SIGTERM` shutdown).

### Step 5: Expand MOO Capabilities (User-Created Objects & Rooms)
Right now `MooObject` (`game_models.dart`) has `verbs`, `description`, `kenneyAssetId`, and `state`. To deliver the **MOO** ("MUD, Object-Oriented") half of SSH MUD/MOO:
- Allow authorized players (e.g., inside a rented apartment/warehouse they own, or via earned MOO-craft items) to run safe building/scripting commands:
  - `@describe here as "..."` / `@describe <object> as "..."`
  - `@note <object> "..."` — leave persistent graffiti, dead-drop messages, or clues for future readers (including 2099 scans!).
  - `@rig <object> on <verb> -> <effect>` — attach declarative, sandboxed MOO behaviors (e.g., trigger an alarm `WorldEvent`, require a specific passkey, dispense an item, or play a mixtape URL) without allowing arbitrary unsafe code execution.
- Ensure any MOO object placed in a room has a `GridCoordinate` and `KenneyAssetCatalog` ID so it **automatically shows up** on the printed overhead grid map and in Smartphone WebAR!

### Step 6: Connect `/publisher` Weekly Turn & Drama Ad Pipeline
Once `terminal_ssh` is live and recording `WorldEvent`s in Firestore:
- Hook `FanzineBlueprintEngine` (already drafted for Phase 3 in `TERMINAL_PLAN.md`) to read the week's `WorldEvent`s, room layouts, and hired thugs from the canonical world.
- Actions players take over SSH (renting a warehouse, fortifying a room, stocking contraband, getting into a shootout) automatically compile into:
  1. The owner's private weekly **Overhead Grid Map** + **Dossier** pages.
  2. **1-page `terminal` Drama Ads** distributed into other subscribers' fanzines—pulling new web readers back into that room!

### Step 7: Hardening, Security & Deployment
- **SSH Brute-Force Protection:** Public port `22` on the internet gets constantly scanned by automated bots. Add per-IP connection rate limiting, max concurrent unauthenticated handshakes, and session idle timeouts in `apps/terminal_ssh`.
- **AOT Compilation & `systemd`:** Compile `apps/terminal_ssh` with `dart compile exe bin/server.dart -o terminal_ssh` in Docker/Debian and run under `systemd` with `Restart=always` and graceful `SIGTERM` flushing.
- **Observability:** Stream structured logs (active SSH connections, ticks/sec, Firestore flush latency, crashes) to Google Cloud Logging.

---

## 6. Quick Decision Checklist Before Coding

1. **Public SSH Port:** `ssh handle@terminal.bqopd.com` on standard port `22` (admin SSH moved to GCP IAP / alternate port), or `-p 2222`? *(Port `22` is far better for printed fanzines and casual players.)*
2. **Web-to-SSH Sync Architecture:** Route `WebGameService` through `terminal_ssh`'s HTTPS/WS API (**Option A**, strongly recommended to prevent single-doc overwrites) or split Firestore into subcollections (**Option B**)?
3. **Guest Policy:** Allow anonymous `ssh guest@terminal.bqopd.com` in read/explore/limited-interact mode, or require a `bqopd` account link code?
