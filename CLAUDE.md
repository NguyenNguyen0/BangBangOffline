# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

Offline, single-machine private server for the Bang Bang tank game with an HTML5 client. This repo is the **player distribution**: `server/` (stdlib-only Python, no pip), `www/` (client and assets, ~3 GB), `data/` (SQLite save + XML templates), `runtime/` (bundled Windows CPython 3.13.15; Linux uses system Python 3.11+). UI text, README and many error messages are Vietnamese. README.md is the player manual.

`.gitignore` excludes `docs/`, `tests/`, `tools/` and `flash/`, and none of them exist here. There is **no test suite, linter or build step**, and messages pointing at `tools/*.py` refer to files you do not have.

## Running

Players start `server/portable_launcher.py` (it also owns `--check`) through `Choi_Ngay.bat` (Windows) or `Choi_Ngay.sh` (Linux); both use the live save. For development run `app.py` directly, **against a copy of the database**, because `data/bangbang.sqlite3` is a tracked file holding the live save:

```bash
# consistent copy (includes WAL pages)
python3 -c "import sqlite3,sys;s=sqlite3.connect('data/bangbang.sqlite3');s.backup(sqlite3.connect(sys.argv[1]))" /tmp/bb-dev.sqlite3

BB_DATABASE=/tmp/bb-dev.sqlite3 python3 -B -X utf8 server/app.py \
  --html5-local --bind 127.0.0.1 --port 19083 --native-port 49119 --log-level INFO
# game: http://127.0.0.1:19083/html5/    health: /health
```

- `--enable-admin-buff` turns on `/admin/buff/` and creates a key file (`data/admin_buff.key`, or `--admin-key-file`).
- `--log-level DEBUG` also dumps raw TCP packets.
- `BB_ACCELERATION=auto|python|cpp`; `python3 server/cpp_backend.py --require-cpp` verifies the native backend.
- With no tests, verify changes by importing/exercising the module under a DB copy, then by playing the flow in the browser.

## Architecture

### Request path

```
browser (www/html5) ──WebSocket /html5/ws?role=AUTH|GATE|CHAT──> app.py Handler
  └─ html5_bridge.py  (cookie auth, C->S allowlist + body validation, byte relay)
       └─ TCP loopback ──> sixcube_server.py  (one thread per connection, native binary protocol)
```

- The server speaks the original Flash client's binary protocol; the HTML5 client re-implements it in `*_protocol.js`. Frames are `<H length><H message_id>` with an 8-byte header, little-endian.
- **A new client→server message needs both** a handler in `sixcube_server._client_handler` (or `multiplayer_gate`, or the arena) **and** an entry in `ALLOWED_MESSAGES`/`M8_MESSAGES` plus validation in `html5_bridge.NativeGuard`, otherwise the socket is closed with 1008.
- Lobby features follow `module.apply(session_state, ..., world_db)` returning `(packets, error)`, and commit their own state and receipt atomically (shop, mail, economy, boosters, crystals, guilds).
- HTTP also serves `/api/login|session|logout`, `/api/bots/*`, `/api/admin/*` and legacy `/capi*` endpoints (`capi.py`).
- A GET for a missing static asset makes `app.py` fetch it from an external mirror (`netzone.id.vn`, TLS verification off) and **write it into `www/`**. Check for unexpected new files there.

### Battles

- `battle_runtime.BattleArena` is the authoritative simulation: a heap of `(due_ms, order, bound_method, args)` events drained by `tick()`, plus per-actor `update()`.
- Each tank is a `TankActions` subclass in its own `<hero>_actions.py`, registered by numeric tank ID in `tank_action_classes()`.
- Modes and maps are installed onto the arena by map ID (`pk_rules`, `pve_*`, `base_mode`, `occupy_rules`, `death_mode`, `world_boss_mode`, `*_map.py`); bots are `bot_*.py`.
- Solo battles tick inside the owning GATE connection thread. Multiplayer rooms are owned by the single `multiplayer_battle.BattleService` worker; call it through its public methods, which queue onto `_<operation>` on that thread. That worker alone checkpoints those players' worlds.
- Combat damage uses `Decimal`; keep it that way.

### Checkpoints (easy to break)

Arenas are serialized to `worlds.arena` almost every tick and restored on reconnect (`battle_persistence.py`):

- Actor attributes must be plain data the graph encoder accepts (scalars, `Decimal`, `Shield`, dict/list/tuple/set).
- Scheduled callbacks may only be actor `_event`/`on_spawn` or arena `_bot_attack`/`_pk_tick`/`_map_tick`.
- Absolute timestamps are rebased on restore: new time fields must be covered by `TIMES` (or `EVENT_DATA_TIMES` for positional event args).
- New NPC actor classes need a reconstruction branch in `restore_arena`.
- Old VERSION 1 saves must keep loading; new behaviour is gated per match rather than retrofitted.

### Storage

Runtime code goes through `storage.connection()` (`BB_DATABASE`, schema `user_version=1`). Per-character context comes from `storage.for_profile()`; settings named in `PERSONAL_SETTINGS` are keyed per profile. `data/xmlpack/*.xml` were imported once into `client_*` tables (`template_rows`); editing the XML does not update an existing database, and a fresh import is not possible from this distribution.

### Native acceleration

`server/native/` holds prebuilt C++ (`.so` and `.dll`/`.pyd`). `cpp_backend.py` verifies source and binary SHA-256 against `build_manifest.json`; editing a `.cpp` without rebuilding both binaries and the manifest silently falls back to Python in `auto` mode. Python behaviour and C++ results must stay bit-identical.

## Editing the web client

Plain ES modules, no bundler. The `m<N>_` filename prefixes are historical milestones, and old-looking asset folders are still in use: do not rename or delete them.

Files are byte-exact (`.gitattributes: * -text`) and hashed. After changing any file listed in `www/html5/m813_runtime_manifest.json`:

1. Update its SHA-256 under `files` (or `catalogs`).
2. Set `bundleSha256` = SHA-256 of `json.dumps(manifest['files'], sort_keys=True, separators=(',', ':'))`.
3. Set `build` = `m<milestone>-<short-label>-<first 20 hex of bundleSha256>`.
4. Replace the old build string everywhere in `www/html5/index.html` (`?v=` cache-busters, import map, `bb-runtime-build` meta).

Many asset loaders also check SHA-256 in the browser against their catalog JSON, so changed assets need their catalog entry updated too. `crypto.subtle`/`randomUUID` require a secure context, so the game works on localhost but not over plain HTTP on a LAN IP.
