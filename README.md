# TinkerGame

[![Wiki](https://img.shields.io/badge/docs-wiki-66c0f4?logo=github)](https://github.com/360900/tinkergame/wiki)

![TinkerGame main menu](docs/img/tinkergame-main-gui.png)

> [!WARNING]
> This project is in beta. Expect bugs and some breaking changes.

> [!IMPORTANT]
> Coming from [SteamTinkerLaunch](https://github.com/sonic2kk/steamtinkerlaunch)?
> TinkerGame is a breaking rename and does not read the old configuration.
> Read [MIGRATION.md](MIGRATION.md) before installing.

TinkerGame is a Linux game-launch wrapper for Steam. It gives each game a
small graphical control panel for Proton, Wine, Gamescope, MangoHud, mod
managers, launch commands, environment variables, and troubleshooting tools.

It supports Proton games, native Linux games, non-Steam games launched through
Steam, X11, Wayland, and Steam Deck game mode.

> [!NOTE]
> TinkerGame is independent software. It is not affiliated with Valve or
> Steam. Use third-party tools and game modifications at your own risk.

## Quick Start

1. Install the [dependencies](#dependencies).
2. Download the [latest release](https://github.com/360900/tinkergame/releases/latest),
   extract it, and run the installer from the extracted folder:

   ```sh
   ./install.sh
   ```

3. Restart Steam, then select TinkerGame in a game's compatibility settings.

Every TinkerGame window opens its [wiki](https://github.com/360900/tinkergame/wiki)
page with the F1 key.

## What It Provides

- Per-game environment variables, launch commands, executables, and scripts.
- Proton and Wine selection, downloads, and prefix tools, with GE-Proton and
  CachyOS Proton kept up to date automatically.
- Gamescope, MangoHud, GameMode, DXVK, VKD3D, FSR, and related options.
- Frame generation and upscaling for any Vulkan game through
  [MAKO](https://github.com/eugeniosegala/MAKO), installed and updated on
  first use.
- Mod Organizer 2, Vortex, ReShade, Special K, Hedge Mod Manager, and other
  integrations.
- Native Linux game support through a Steam launch option.
- A YAD-based interface that works from the desktop and Steam Deck game mode.
- Command-line tools for installation, diagnostics, compatibility tools, and
  configuration.

## Install

### Dependencies

TinkerGame needs Bash, Make, YAD 7.2 or newer, Git, Wget, curl, Tar, Unzip, `jq`,
`xxd`, `xprop`, `xrandr`, `xwininfo`, and `switcheroo-control`.

Arch:

```sh
sudo pacman -S bash make yad git wget curl tar unzip jq xxd xorg-xprop xorg-xrandr xorg-xwininfo switcheroo-control
```

Fedora:

```sh
sudo dnf install bash make yad git wget tar unzip jq xxd xprop xrandr xwininfo switcheroo-control
```

Fedora always has curl, as rpm depends on it.

Debian/Ubuntu:

```sh
sudo apt install bash make git wget curl tar unzip jq xxd x11-xserver-utils x11-utils switcheroo-control
```

openSUSE:

```sh
sudo zypper install bash make git wget curl tar unzip jq xxd xprop xrandr xwininfo switcheroo-control
```

Debian, Ubuntu, and openSUSE do not ship YAD 7.2 or newer. After installing
TinkerGame, run `tinkergame config yad ai` to download a YAD AppImage, or see
the [YAD wiki page](https://github.com/360900/tinkergame/wiki/Yad). The
AppImage needs FUSE 2: `libfuse2t64` on Debian 13 and Ubuntu 24.04 or newer,
`libfuse2` elsewhere.

On PCs with more than one GPU, the installer and TinkerGame offer to install
switcheroo-control and enable its service when needed. To enable the service
yourself: `sudo systemctl enable --now switcheroo-control`. cardwire, which
replaces switcheroo-control on Bazzite, works too.

For a native tray icon, install PyGObject and libayatana-appindicator. Without
them the tray icon opens a window instead of a menu:

| Distribution | Packages |
| --- | --- |
| Arch | `python-gobject libayatana-appindicator` |
| Fedora | `python3-gobject libayatana-appindicator-gtk3` |
| Debian/Ubuntu | `python3-gi gir1.2-ayatanaappindicator3-0.1` |
| openSUSE | `python3-gobject-Gdk typelib-1_0-AyatanaAppIndicator3-0_1` |

Some features need extra tools, such as `xdotool` for X11 window automation
or `bsdtar` for Mod Organizer 2. See the
[optional dependencies](https://github.com/360900/tinkergame/wiki/Installation#optional-dependencies).

### Installer

`./install.sh` asks whether to install for the current user (recommended, no
root rights) or system-wide. Pass `--user` or `--system` to skip the question.
For a user install, make sure `~/.local/bin` is in `PATH`.

[ProtonPlus](https://github.com/Vysp3r/ProtonPlus) 0.6.9 or newer can also
install and update TinkerGame. To try unreleased changes, clone this
repository and run `./install.sh` from it.

### Steam Deck

In Desktop Mode, download TinkerGame, open a terminal in its folder, and run
`./tinkergame`. It installs itself to `~/tg`, downloads its own dependencies,
and registers as a compatibility tool. Steam Deck support gets little
testing; see the [Steam Deck wiki page](https://github.com/360900/tinkergame/wiki/Steam-Deck).

### Uninstall

Run `./uninstall.sh` from the downloaded folder. It removes every TinkerGame
installation it finds and the Steam compatibility tool, and keeps your
settings and downloads unless you add `--purge`.

## Use With Steam

### Proton games

Installing TinkerGame registers it as a Steam compatibility tool. Select it in
the game's compatibility settings, or set it as the default in Steam's Steam
Play settings. If the registration is missing, restore it with
`tinkergame compat add`.

### Native Linux games

Set this as the game's launch option:

```text
tinkergame %command%
```

Use only one method per game: either the compatibility tool or the launch
option, not both.

### Command line

Run `tinkergame help` for the complete command list, for example
`tinkergame settings` or `tinkergame config dir`.

## Configuration

Settings are stored in `${XDG_CONFIG_HOME:-$HOME/.config}/tinkergame`. Logs
are written to its `logs` folder, and the log of the last run to
`/dev/shm/tinkergame/tinkergame.log`.

## Troubleshooting

Check the [Troubleshooting wiki page](https://github.com/360900/tinkergame/wiki/Troubleshooting)
first. To report a problem, [open a bug report](https://github.com/360900/tinkergame/issues/new?template=bug-report.md)
with `/dev/shm/tinkergame/tinkergame.log` from right after the problem
happened. Remove personal paths and tokens first.

## Development

TinkerGame is primarily Bash. The main script remains intentionally portable,
but new code should use arrays for external command arguments, quote paths, and
handle optional dependencies explicitly.

```sh
make build   # syntax-check the entry point and all modules
make check   # smoke checks
make test    # full unit test suite
```

Packagers can stage files with `DESTDIR` without changing the runtime prefix:
`make PREFIX=/usr DESTDIR="$PWD/pkg" install`. An Arch recipe is in
[`packaging/arch/PKGBUILD`](packaging/arch/PKGBUILD).

See [CONTRIBUTING.md](CONTRIBUTING.md) for development notes.

## Credits

TinkerGame is a rename and continuation of
[SteamTinkerLaunch](https://github.com/sonic2kk/steamtinkerlaunch), created by
[`frostworx`](https://github.com/frostworx) and long maintained by
[`sonic2kk`](https://github.com/sonic2kk), with help from its community. The
complete history of the code remains in this repository's git log.

## License

TinkerGame is licensed under the GNU General Public License v3.0. See
[LICENSE](LICENSE).
