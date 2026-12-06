# Boom Brick

A local multiplayer bomb game for up to 4 players on the same Wi-Fi network.
Targets Android and PC (Linux first).

## Repository layout

| Path         | Content                                                         |
|--------------|-----------------------------------------------------------------|
| `game/`      | The Godot 4 project (the rewrite). Open this folder in Godot.   |
| `tools/`     | Helper scripts (builds).                                        |
| `Ressources/`| Source art: textures, logos, inspirations.                      |
| `Squib/`     | Legacy Godot 3 version, kept for reference only. See below.     |
| `builds/`    | Build outputs. Not tracked by git.                              |

## Requirements

- Godot **4.7.2** (standard build, not .NET) with its export templates.
- Android builds: JDK 17 and the Android SDK (platform-tools, build-tools 36.1.0),
  set in Godot's Editor Settings > Export > Android. A debug keystore is enough for now.

## Run

Open `game/project.godot` in Godot and press F5, or from a terminal:

```sh
godot --path game
```

## Test

```sh
cd game && godot --headless -s tests/run_tests.gd   # rules unit tests
tools/net_smoke_test.sh          # headless host + clients: join, discovery, match, results, refusals
tools/match_smoke_test.sh [N] [T]  # host + N --bot clients (default 2) + lobby bots in the free
                                   # slots play a match to T points (default 2); N=0: host vs 3 bots
```

Dev-only start-up flags (after `--`, e.g. `godot --path game -- --auto-host`) are listed
in `game/scenes/main/dev_flags.gd`.

## Build

```sh
tools/build.sh Linux            # -> builds/linux/boom-brick.x86_64
tools/build.sh Android debug    # -> builds/android/boom-brick.apk
```

## Code conventions

- GDScript with static types everywhere (the editor warns on untyped code).
- `snake_case` for files, functions and variables; `PascalCase` for classes and nodes;
  `CONSTANT_CASE` for constants and enum values.
- Each scene lives in its own folder under `game/scenes/`, with its script beside it.
- Follow the official [GDScript style guide](https://docs.godotengine.org/en/stable/tutorials/scripting/gdscript/gdscript_styleguide.html).

## Legacy version

The first prototype (2021–2022, Godot 3) is in `Squib/` and tagged `v0-legacy`.
Do **not** open it with Godot 4: the editor would convert and modify its files.
It will be removed once the rewrite covers its features.
