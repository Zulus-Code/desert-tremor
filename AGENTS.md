# AGENTS.md

Graboid-hunting desert driving game on a Chaborz M-3 buggy (**Desert Tremor**, «Дрожь пустыни»; public repo), built with **Godot 4.7.2** and **GDScript** (`mobile` renderer).
Speed drives vibration/noise across sand vs. rock and turret combat targets worm vulnerability windows; see [README.md](README.md) and [docs/PLAN.md](docs/PLAN.md) for current scope and roadmap.

## How to Run

```bash
godot --path .               # run the main scene
godot --editor --path .      # open the project in the Godot editor
```

## Gates

Local Git hooks ([.pre-commit-config.yaml](.pre-commit-config.yaml)) are **blocking**; **CI is intentionally absent**. Every Godot hook fails on non-zero exit **or** `SCRIPT ERROR:` / `ERROR:` in stderr:

- **`pre-commit`** (`*.gd` changes, < 10 s): `gdscript-check` (`godot --check-only` with `[debug]` `gdscript/warnings/*=2` in `project.godot`), `combat-rule-tests` (`test_combat_rules.gd`), and `gdlint` (via `.gdlintrc`).
- **`pre-push`**: `godot-import` (`--import`), `godot-scene-smoke` (`--quit-after 120`), and `combat-rule-tests-push` (`test_combat_rules.gd` when `*.gd` changed).

```bash
godot --headless --path . --import                                            # import assets and class registry
godot --headless --path . --script res://scripts/rules/test_combat_rules.gd   # run headless unit tests
godot --headless --path . --quit-after 120                                    # verify main scene starts cleanly
gdlint scripts/                                                               # run GDScript lint checks
pre-commit run --all-files                                                    # run pre-commit stage checks manually
pre-commit run --hook-stage pre-push --all-files                              # run pre-push stage checks manually
```

## Repo Map

- `.pre-commit-config.yaml` — blocking `pre-commit` and `pre-push` Git hook gates (no CI)
- `.gdlintrc` — `gdlint` rule config (disables line/file-length and member-order noise)
- `project.godot` — Godot 4.7 Mobile config (`scenes/main.tscn` entry scene, `[debug]` warnings-as-errors)
- `README.md` — project overview, run commands, gates, and module notes
- `docs/PLAN.md` — game design plan, core loop, missions, and roadmap
- `scenes/main.tscn` — main scene (`Main` node running `scripts/main.gd`)
- `scripts/main.gd` — driving sandbox, chase camera, and world/rig/HUD sync
- `scripts/buggy_rig.gd` — runtime rig builder for `chaborz.glb`, mesh merging, `CUSTOM0` camo bake
- `scripts/camo_materials.gd` — procedural 3D camo (`desert`/`forest`) and PBR material overrides
- `shaders/camo.gdshader` — 3D noise camo spatial shader driven by baked `CUSTOM0.xyz` coordinates
- `scripts/desert_track.gd` — procedural desert track, dunes, `MultiMesh` props, dust, LOS check
- `scripts/input_controller.gd` — unified Keyboard+Mouse and Logitech F710 input
- `scripts/gpu_hud.gd` — GPU metrics and driving HUD
- `scripts/diag.gd` — standalone `SceneTree` diagnostic dumping `chaborz.glb` node/AABB info
- `scripts/net_session.gd` — ENet lobby (`NetSession`): host/join/leave, protocol handshake, lobby slots and names
- `scripts/net_hunt.gd` — co-op free hunt (`NetHunt`): host-authoritative worms/armour/kills, pose streaming, remote buggies
- `scripts/rules/coop_rules.gd` — pure co-op rules: worm target choice, bite splash, spawns, respawn, packed snapshots, address parsing
- `scripts/rules/` — pure logic (`lock_rules.gd`) and headless unit tests (`test_combat_rules.gd`)
- `scripts/relay_link.gd` — host side of the UDP relay (`RelayLink`): control link + per-friend loopback bridges to the ENet server
- `scripts/rules/relay_rules.gd` — pure relay wire format, `key@host[:port]` parsing, friends' address
- `tools/relay/desert_relay.py` — stdlib-only UDP relay for a VPS (+ `test_desert_relay.py`, `desert-relay.service`)
- `tools/net_smoke.gd`, `tools/net_smoke.sh` — two-process localhost co-op smoke test (host + client drive, shoot, sync; `--relay` routes through the relay)
- `assets/models/chaborz.glb` — Chaborz M-3 3D model
- `assets/textures/camo_noise_3d.res` — pre-baked 3D camo noise texture

**Pure-logic rule:** Pure game logic (targeting, Tremor/vibration rules, state machines, combat math) must live in `scripts/rules/` as `RefCounted` classes with zero scene/node dependencies and be testable headless via `SceneTree` scripts.

## Co-op Networking

- **Topology:** Godot high-level multiplayer over ENet, UDP port `CoopRules.DEFAULT_PORT` (24680), up to `CoopRules.MAX_PLAYERS` (4). The host is authoritative for worms, armour, deaths and kills; every peer simulates its own buggy and streams its pose (`NetHunt._rpc_pose`, 20 Hz). The host streams packed snapshots (`CoopRules.pack_worm`, 15 Hz) that must stay under one UDP packet (asserted in `test_coop_rules.gd`).
- **RPC paths:** `NetSession` and `NetHunt` must stay direct children of `Main` named `NetSession` / `NetHunt` on every peer.
- **Protocol:** bump `CoopRules.PROTOCOL_VERSION` whenever an RPC signature or snapshot layout changes; mismatched peers are rejected with a readable reason.
- **Single-player stays untouched:** in a session `Mission` is idle (`CampaignRules.MODE_MENU`) and `NetHunt` drives worms, HUD and turret targets.
- **Relay:** with a relay spec the host's ENet server binds `127.0.0.1:RelayRules.LOCAL_SERVER_PORT` and `RelayLink` bridges each relayed friend through its own loopback socket. The relay never parses ENet. Its wire format lives twice — `desert_relay.py` and `RelayRules` — keep both and their tests in step.
- **Manual check:** `tools/net_smoke.sh` and `tools/net_smoke.sh 20 --relay` (host + client on localhost, ~25 s) after touching networking.

## Hard Contracts

- **GLB mesh names (`assets/models/chaborz.glb`):** `scripts/buggy_rig.gd` binds runtime pivots, hierarchy, and mesh merging by exact node/mesh names:
  - Wheels (`fl`, `fr`, `rl`, `rr`): `tire_*`, `rim_*`, `hub_*`, `brake_*`
  - Turret & steering: `turret_ring`, `turret_pintle_pin`, `mg_*`, `steering` (plus the base/steering lists in `scripts/buggy_rig.gd`)
- Pivots are derived from mesh bounds rather than Blender transforms. **Never rename these meshes in Blender without updating `scripts/buggy_rig.gd`.**

## Working Rules for AI Agents

- **Source of truth:** `docs/PLAN.md` is the source of truth for game direction; read it before gameplay work instead of duplicating or inventing design specs.
- **Blocking gates (no CI):** Local hooks from [.pre-commit-config.yaml](.pre-commit-config.yaml) (`pre-commit install` and `pre-commit install --hook-type pre-push`) are blocking; all Godot hooks fail on non-zero exit or `SCRIPT ERROR:` / `ERROR:` in stderr.
  - **`pre-commit`** (`*.gd` changes, < 10 s): `gdscript-check` (`--check-only`), `combat-rule-tests` (`test_combat_rules.gd`), and `gdlint`.
  - **`pre-push`**: `godot-import` (`--import`), `godot-scene-smoke` (`--quit-after 120`), and `combat-rule-tests-push` (when `*.gd` changed).
  - **Warnings-as-errors (`project.godot` `[debug]`):** 32 safe `gdscript/warnings/*=2` rules enforced by `--check-only` (unused vars/params/consts/signals/private vars, unassigned vars, local/global shadowing, unreachable code/patterns, standalone expr/ternary, `integer_division`, `narrowing_conversion`, `unsafe_void_return`, `static_called_on_instance`, `redundant_await`, constant asserts, enum casts/defaults, confusable constructs, member misuse). `shadowed_variable_base_class` stays off until 4 local `var basis` shadows are renamed.
  - **`gdlint` (`.gdlintrc`):** disables `max-line-length`, `max-file-lines`, `class-definitions-order`; sets `max-public-methods: 25`, `max-returns: 8`, `function-arguments-number: 10`; covers naming, `duplicated-load`, `expression-not-assigned`, `unnecessary-pass`, `unused-argument`, `comparison-with-itself`, `no-elif-return`/`no-else-return`, tabs/spaces, trailing whitespace.
  - **Bypass:** `git commit --no-verify` / `git push --no-verify` is a deliberate **owner-only** bypass—agents must never use `--no-verify`.
  - **Not automated (diff review + tests):** semantic duplication, architecture/module boundaries (`scripts/rules/` purity, `docs/PLAN.md` scope, GLB mesh contracts), and AI slop (over-engineered wrappers, meaningless fallbacks, weakened tests).
- **Pre-commit checks before committing:** Ensure `pre-commit` and `pre-push` gates pass cleanly after edits.
- **Headless tests:** Add headless `SceneTree` tests in `scripts/rules/` for non-trivial rules (branches, loops, game rules, state machines).
- **GDScript style:** Use **tabs** for indentation. Keep static typing (`class_name`, typed parameters/returns, `:=` inference) wherever existing code is typed.
- **Dependencies:** Do not add addons, plugins, or external dependencies without asking the owner.
- **Atomic changes:** Keep edits small, focused, and easy to review in diffs.
- **Ignored files:** Never commit `.godot/`, `node_modules/`, `dist/`, `*.log`, or `.DS_Store` (see `.gitignore`).
- **Commits & pushes:** Commit after completing a phase; **do NOT push** unless the owner asks.
- **Concurrent agents:** External coding agents (`agy`) may change the working tree; the owner reviews the diff and commits—inspect `git status`/`git diff` first and preserve unrelated edits.
