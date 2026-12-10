# OpenIGI for Mac

A Mac app for [OpenIGI](https://github.com/OpenIGI/OpenIGI), the open-source engine for *Project I.G.I.* and
*I.G.I. 2*. Choose your game folders, press **Play**, or play with others on your Wi-Fi.

You need your own copy of the original games. None are included.

## Setup

```sh
git clone <this repo> OpenIGI-Mac
cd OpenIGI-Mac
./setup.sh
```

That's all. The first run takes about 5–10 minutes. Later runs skip whatever is already done.

`setup.sh`:

1. checks for macOS 14 (Sonoma) or newer and Apple's Command Line Tools. If the tools are missing, macOS asks to
   install them. Run `./setup.sh` again once they're installed.
2. installs .NET 10 inside this folder (`.dotnet/`), with nothing installed system-wide
3. downloads OpenIGI at the pinned commit and applies `patches/`
4. builds the game for this Mac (Intel or Apple silicon) and the launcher
5. opens `dist/OpenIGI.app`

Options:

| Command | What it does |
|---|---|
| `./setup.sh` | Build for this Mac and open the app |
| `./setup.sh --intel` | Build the Intel version, to copy to an Intel Mac |
| `./setup.sh --no-open` | Build without opening |

To install it, drag `dist/OpenIGI.app` into Applications. To give the app to someone else, send them
`dist/OpenIGI-Mac-<arch>.zip`. The app isn't from the App Store, so the first time they open it they need to
right-click it and choose **Open**.

## Using the app

- **Project I.G.I. / I.G.I. 2**: press **Choose Folder…** and pick your game folder. For IGI 1 that's the
  folder with `config.qvm`. For IGI 2 it's the folder with `igi2.exe`, or its `pc` folder. Then press **Play**.
- **Light graphics**: the original game's look. Keep it on for older Macs.
- **Play on your Wi-Fi**
  - **Host Game**: pick the game, mode and mission. The app starts a game server that only your Wi-Fi can see,
    then puts you in the match.
  - **Scan Wi-Fi**: lists every game on the network. Press **Join**.
  - Everyone must be on the same Wi-Fi (not a guest network) and built from this repo, so they all run the
    same version. When macOS asks, allow incoming connections and Local Network access.

## Requirements

- macOS 14 Sonoma or newer, because the game's window and sound libraries need it. Intel Macs from about 2018
  onwards can run it.
- About 3 GB of free space for the build.
- Your own *Project I.G.I.* and/or *I.G.I. 2* game files.

## What's in `patches/`

`openigi-wifi.patch` changes OpenIGI in two ways:

- **Scanning works with a VPN on.** LAN discovery also sends to each network's own broadcast address (for example
  `192.168.0.255`). Before, a VPN took over `255.255.255.255` and games on the Wi-Fi never heard the scan.
- **`OpenIGI.Server -scan [seconds]`** lists the Wi-Fi's games as JSON lines. The app's **Scan Wi-Fi** uses it.

The launcher fixes one more thing every time it starts a game. It changes `r_renderer opengl` in
`~/Library/Application Support/OpenIGI/settings.cfg` to `auto`. Macs can't run the OpenGL version the game
asks for, so that setting crashes it on startup.

## Layout

```
setup.sh                the one command
scripts/build-engine.sh builds the game + server for osx-arm64 or osx-x64
scripts/build-app.sh    builds the launcher and puts the game inside it
launcher/               the SwiftUI launcher (Launcher.swift, WiFi.swift, Info.plist)
patches/                changes applied to OpenIGI
```

OpenIGI is licensed under the GPLv3. The patches here are under the same licence.
