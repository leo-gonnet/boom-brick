# Boom Brick

Local multiplayer bomb game for up to 4 players on one Wi-Fi network. Android and PC (Linux first).

## Requirements
- Godot **4.7.2** (standard build) with export templates.
- Android builds: JDK 17, Android SDK (build-tools 36.1.0), set in Editor Settings > Export > Android.

## Run
```sh
godot --path game
```

## Test
```sh
cd game && godot --headless -s tests/run_tests.gd   # rules unit tests
tools/net_smoke_test.sh                             # headless host + clients
tools/match_smoke_test.sh [clients=2] [target=2]    # full match with bots
```
Both smoke tests accept `PORT=N` (game port N, discovery N+1; default 24680).
The match test also accepts `ITEM=kind` (item given at round start; default banana).

## Build
```sh
tools/build.sh Linux            # -> builds/linux/boom-brick.x86_64
tools/build.sh Android debug    # -> builds/android/boom-brick.apk
```

Music: `uv run --with numpy python tools/audio/generate_music.py` regenerates `game/assets/music/*.ogg` (needs ffmpeg).

Dev flags (after `--`) are listed in `docs/design-v1.md`. Rules and tuning are in the same file.

## Conventions
- GDScript, static types everywhere.
- `snake_case` files, functions, variables; `PascalCase` classes and nodes; `CONSTANT_CASE` constants.
- One folder per scene under `game/scenes/`, script beside it.
- Tuning values only in `game/rules/tuning.gd`.
- Follow the official GDScript style guide.

## Legacy
`Squib/` is the old Godot 3 prototype (tag `v0-legacy`). Do not open it with Godot 4.
