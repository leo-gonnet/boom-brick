# Contributing

Read [`AGENTS.md`](AGENTS.md) for the rules of the road and [`docs/design.md`](docs/design.md) for the design principles. Both apply to people and coding agents alike.

## Build and test
Needs Godot (exact version in [`AGENTS.md`](AGENTS.md)). Android builds also need a JDK and the Android SDK.
```sh
godot --headless --path game --import    # once per fresh clone
tools/test.sh                            # all tests (what CI runs)
tools/build.sh Linux                     # or Windows, or: tools/build.sh Android debug
```

## Art and sound
Every sprite, sound and song comes from a script in `tools/art` or `tools/audio`: edit the script, not its output. Each script's header says how to run it. `tools/art/generate_readme_art.py` makes the README banner and the GitHub social preview.

## Releases
See [`docs/release.md`](docs/release.md).
