<div align="center">

<img src="docs/banner.png" alt="Boom Brick" width="100%">

**Drop bombs. Blast crates. Be the last monkey standing.**

A party game for friends in the same room. Everyone joins from their own phone or laptop over the local Wi-Fi, with no accounts and no setup.

[![Download](https://img.shields.io/github/v/release/leo-gonnet/boom-brick?label=download&style=for-the-badge&color=f59e0b)](https://github.com/leo-gonnet/boom-brick/releases/latest)
[![CI](https://img.shields.io/github/actions/workflow/status/leo-gonnet/boom-brick/ci.yml?branch=main&label=tests&style=for-the-badge)](https://github.com/leo-gonnet/boom-brick/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-22c55e?style=for-the-badge)](LICENSE)
[![Made with Godot](https://img.shields.io/badge/made%20with-Godot-478cbf?style=for-the-badge&logo=godotengine&logoColor=white)](https://godotengine.org)

![Monkeys drop bombs in the jungle, blasts crack crates open and everyone runs for cover](docs/gameplay.gif)

| ![Pirate: a cannon shot sweeps the deck from wall to wall](docs/screenshot-pirate.jpg) | ![Christmas: gift boxes, snowmen and slippery ice ponds](docs/screenshot-christmas.jpg) |
|---|---|

</div>

## Why you'll love it
- **One button.** Move, drop a bomb. Anyone gets it at once.
- **Short rounds.** Then stone blocks spiral in and close the arena.
- **A new map every round.** Each brings its own twist: river currents, ice, cannons, a moody zoo keeper and more.
- **Items with attitude.** Blowguns, hidden mines, hammers, throwable pineapples and more.
- **Bots that play fair.** Several levels. They fill empty seats and see only what you see.
- **Made for phones.** Lost Wi-Fi, a call, a killed app: you rejoin and keep your seat.
- **All home-made.** Every sprite, sound and song comes from scripts in `tools/`.

## Download

<div align="center">

[![Android](https://img.shields.io/badge/Android-APK-3ddc84?style=for-the-badge&logo=android&logoColor=white)](https://github.com/leo-gonnet/boom-brick/releases/latest/download/boom-brick-android.apk)
[![Windows](https://img.shields.io/badge/Windows-EXE-0078d4?style=for-the-badge&logo=windows&logoColor=white)](https://github.com/leo-gonnet/boom-brick/releases/latest/download/boom-brick-windows.exe)
[![Linux](https://img.shields.io/badge/Linux-x86__64-fcc624?style=for-the-badge&logo=linux&logoColor=black)](https://github.com/leo-gonnet/boom-brick/releases/latest/download/boom-brick-linux.x86_64)

</div>

Everyone in the game needs the same version. Older versions are on the [Releases](https://github.com/leo-gonnet/boom-brick/releases) page.

- **Android:** open the APK and allow your browser to install apps when asked.
- **Windows:** the game is not signed. At "Windows protected your PC", click **More info → Run anyway**.
- **Linux:** make the file executable (`chmod +x boom-brick-linux.x86_64`), then run it.

## Play
1. Join the same Wi-Fi. A phone's hotspot works too.
2. One player taps **Multiplayer → Host**. The others tap **Join** and pick the game.
3. Or play **Single player** against bots.

Keys: arrows or WASD to move, Space to drop. Gamepads and touch work too.

## Troubleshooting
<details>
<summary><b>The game doesn't show up in Join</b></summary>

- Check that everyone is on the same Wi-Fi network, not a guest network: guest and public Wi-Fi often keep devices from seeing each other. A phone's hotspot is a good fallback.
- On Windows, allow the game through the firewall on private networks, and make your Wi-Fi a private network: **Settings → Network & internet → Wi-Fi → your network → Network profile type → Private**.
- Still nothing? On the Join screen, type the IP address shown in the host's lobby.
</details>

<details>
<summary><b>"Different version"</b></summary>

Everyone must run the same version. Download the latest one on every device.
</details>

<details>
<summary><b>Someone dropped out mid-game</b></summary>

Open the game again on the same device: it rejoins the match and takes back its seat. A bot plays for you while you're away.
</details>

## Contributing
Bug reports and ideas are welcome in [Issues](https://github.com/leo-gonnet/boom-brick/issues). To build the game or send a change, see [`CONTRIBUTING.md`](CONTRIBUTING.md).

## License
[MIT](LICENSE). Fonts in `game/assets/fonts/` keep their own licenses (Apache 2.0, OFL).
Born in 2021 as *Squib*; that Godot 3 prototype lives at tag `v0-legacy` and is **not** MIT.
