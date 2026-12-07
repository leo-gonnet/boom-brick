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
godot --headless --path game --import               # once, and after adding assets
cd game && godot --headless -s tests/run_tests.gd   # unit tests (a test that logs an engine error fails)
tools/net_smoke_test.sh                             # headless host + clients
tools/match_smoke_test.sh [clients=2] [target=2]    # full match with bots
tools/test.sh                                       # all of the above (CI runs this)
```
Both smoke tests accept `PORT=N` (game port N, discovery N+1; default 24680).
The match test also accepts `ITEM=kind` (item given at round start; default blowgun).
Performance: `tools/profile_match.sh` profiles a match; `godot --headless -s tests/bench.gd` runs micro-benchmarks.

## Assets
```sh
python3 tools/art/generate_sprites.py                               # sprites (Pillow)
uv run --with numpy --with pillow tools/audio/generate_sounds.py    # sound effects + waveform preview
```
The sound script needs numpy (Pillow only for `tools/audio/preview_contact.png`). It checks every WAV (peak, RMS, DC, clicks) and exits 1 on a problem. Run `godot --headless --path game --import` afterwards.

## Build
```sh
tools/build.sh Linux            # -> builds/linux/boom-brick.x86_64 (single file, PCK embedded)
tools/build.sh Android debug    # -> builds/android/boom-brick.apk
# Android release needs GODOT_ANDROID_KEYSTORE_RELEASE_PATH/_USER/_PASSWORD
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
The project started in 2021 as a Godot 3 prototype named Squib. It lives at tag `v0-legacy`, not on this branch.
