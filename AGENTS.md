# AGENTS.md

Graboid-hunting desert driving game on a Chaborz M-3 buggy (working title **Tremor**; private repo), built with **Godot 4.7.2** and **GDScript** (`mobile` renderer).
Speed drives vibration/noise across sand vs. rock and turret combat targets worm vulnerability windows; see [README.md](README.md) and [docs/PLAN.md](docs/PLAN.md) for current scope and roadmap.

## How to Run

```bash
godot --path .               # run the main scene
godot --editor --path .      # open the project in the Godot editor
```

## Gates

Run all three headless gates cleanly before every commit:

```bash
godot --headless --path . --import                                            # import assets and class registry
godot --headless --path . --script res://scripts/rules/test_combat_rules.gd   # run headless unit tests
godot --headless --path . --quit-after 120                                    # verify main scene starts cleanly
```

## Repo Map

- `project.godot` — Godot 4.7 Mobile config (`scenes/main.tscn` entry scene)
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
- `scripts/rules/` — pure logic (`lock_rules.gd`) and headless unit tests (`test_combat_rules.gd`)
- `assets/models/chaborz.glb` — Chaborz M-3 3D model
- `assets/textures/camo_noise_3d.res` — pre-baked 3D camo noise texture

**Pure-logic rule:** Pure game logic (targeting, Tremor/vibration rules, state machines, combat math) must live in `scripts/rules/` as `RefCounted` classes with zero scene/node dependencies and be testable headless via `SceneTree` scripts.

## Hard Contracts

- **GLB mesh names (`assets/models/chaborz.glb`):** `scripts/buggy_rig.gd` binds runtime pivots, hierarchy, and mesh merging by exact node/mesh names:
  - Wheels (`fl`, `fr`, `rl`, `rr`): `tire_*`, `rim_*`, `hub_*`, `brake_*`
  - Turret & steering: `turret_ring`, `turret_pintle_pin`, `mg_*`, `steering` (plus the base/steering lists in `scripts/buggy_rig.gd`)
- Pivots are derived from mesh bounds rather than Blender transforms. **Never rename these meshes in Blender without updating `scripts/buggy_rig.gd`.**

## Working Rules for AI Agents

- **Source of truth:** `docs/PLAN.md` is the source of truth for game direction; read it before gameplay work instead of duplicating or inventing design specs.
- **Pre-commit gates:** Run all three Gates commands after edits and before every commit.
- **Headless tests:** Add headless `SceneTree` tests in `scripts/rules/` for non-trivial rules (branches, loops, game rules, state machines).
- **GDScript style:** Use **tabs** for indentation. Keep static typing (`class_name`, typed parameters/returns, `:=` inference) wherever existing code is typed.
- **Dependencies:** Do not add addons, plugins, or external dependencies without asking the owner.
- **Atomic changes:** Keep edits small, focused, and easy to review in diffs.
- **Ignored files:** Never commit `.godot/`, `node_modules/`, `dist/`, `*.log`, or `.DS_Store` (see `.gitignore`).
- **Commits & pushes:** Commit after completing a phase; **do NOT push** unless the owner asks.
- **Concurrent agents:** External coding agents (`agy`) may change the working tree; the owner reviews the diff and commits—inspect `git status`/`git diff` first and preserve unrelated edits.
