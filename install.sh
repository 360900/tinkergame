#!/usr/bin/env bash
# One-command installer for TinkerGame.
#
# Usage:
#   ./install.sh               ask where to install (user or system)
#   ./install.sh --user        install to ~/.local (default choice, no sudo)
#   ./install.sh --system      install to /usr (uses sudo)
#   ./install.sh --prefix=DIR  install to a custom prefix
#
# All real work is delegated to the Makefile; DESTDIR is passed through
# for packaging builds (DESTDIR=... ./install.sh ...).

set -eu

SCRIPTDIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
cd "$SCRIPTDIR"

MODE=""
PREFIX_ARG=""
DESTDIR_ARG="${DESTDIR:-}"

usage() {
	cat <<EOF
Usage: ./install.sh [--user|--system|--prefix=DIR]

  (no argument)   ask whether to install for the current user or system-wide
  --user          install to ~/.local (no sudo required)
  --system        install to /usr (uses sudo)
  --prefix=DIR    install to a custom prefix
  -h, --help      show this help
EOF
}

die() {
	printf 'install.sh: %s\n' "$1" >&2
	exit 1
}

asRoot() {
	if [ "$(id -u)" -eq 0 ]; then "$@"; else sudo "$@"; fi
}

while [ "$#" -gt 0 ]; do
	case "$1" in
		--user) MODE="user" ;;
		--system) MODE="system" ;;
		--prefix=*) MODE="prefix"; PREFIX_ARG="${1#--prefix=}" ;;
		-h|--help) usage; exit 0 ;;
		*) usage >&2; exit 2 ;;
	esac
	shift
done

command -v make >/dev/null 2>&1 || die "'make' is required but was not found"
test -f Makefile || die "run this script from a TinkerGame checkout (Makefile not found)"
command -v yad >/dev/null 2>&1 || printf '%s\n' "note: 'yad' was not found - TinkerGame needs it at runtime"

if [ -z "$MODE" ]; then
	printf '%s\n' "" "Where should TinkerGame be installed?" \
		"  1) For the current user only (~/.local - no sudo required)  [recommended]" \
		"  2) System-wide (/usr - requires sudo)"
	if [ -t 0 ]; then
		printf '%s' "Choose [1]: "
		read -r REPLY || REPLY=""
	else
		REPLY="1"
	fi
	case "${REPLY:-1}" in
		2) MODE="system" ;;
		*) MODE="user" ;;
	esac
fi

case "$MODE" in
	user)
		echo "Installing TinkerGame for the current user to '$HOME/.local'"
		make install-user
		BINDIR="$HOME/.local/bin"
		;;
	system)
		echo "Installing TinkerGame system-wide to '/usr'"
		asRoot make install
		BINDIR="/usr/bin"
		;;
	prefix)
		[ -n "$PREFIX_ARG" ] || die "--prefix=DIR requires a directory"
		echo "Installing TinkerGame to '$PREFIX_ARG'"
		make install PREFIX="$PREFIX_ARG"
		BINDIR="$PREFIX_ARG/bin"
		;;
esac

if [ -n "$DESTDIR_ARG" ]; then
	echo "Staged into DESTDIR '$DESTDIR_ARG' - no further steps."
	exit 0
fi

# Older releases installed a second helper ('tinkergame-uninstall') next to
# the entry point. It is no longer shipped; drop a stale copy if one is left.
if [ -e "$BINDIR/tinkergame-uninstall" ]; then
	if rm -f "$BINDIR/tinkergame-uninstall" 2>/dev/null; then
		echo "Removed the legacy '$BINDIR/tinkergame-uninstall' helper."
	else
		echo "note: could not remove the legacy '$BINDIR/tinkergame-uninstall' - remove it with sudo"
	fi
fi

# switcheroo-control, or cardwire in its place, finds the dedicated GPU, but only while its service runs
. lib/core/switcheroo.sh
CARDS="$(find /sys/class/drm -maxdepth 1 -name 'card[0-9]*' ! -name 'card*-*' 2>/dev/null | wc -l)"
SWCMD="systemctl enable --now switcheroo-control.service"
SWASK=""
if [ "$CARDS" -lt 2 ] || [ -n "$(switcherooList)" ]; then
	:
elif command -v cardwire >/dev/null 2>&1; then
	echo "note: cardwire's service is off, so TinkerGame can't switch to the dedicated GPU. To start it: sudo systemctl enable --now cardwired"
elif ! switcherooInstalled; then
	if [ -d /run/systemd/system ] && PKG="$(switcherooInstallCmd)"; then
		SWCMD="$PKG && $SWCMD"
		SWASK="Found $CARDS GPUs, but switcheroo-control is not installed. Install it to switch to the dedicated GPU?"
	else
		echo "note: switcheroo-control is not installed, so TinkerGame can't switch to the dedicated GPU"
	fi
elif [ -d /run/systemd/system ]; then
	SWASK="Found $CARDS GPUs, but the switcheroo-control service is off. Enable it to switch to the dedicated GPU?"
fi
if [ -n "$SWASK" ]; then
	REPLY="n"
	if [ -t 0 ]; then
		printf '\n%s [Y/n] ' "$SWASK"
		read -r REPLY || REPLY="n"
	fi
	case "${REPLY:-y}" in
		[Yy]*) asRoot sh -c "$SWCMD" || echo "note: could not set up switcheroo-control" ;;
		*) echo "note: to switch to the dedicated GPU, run: sudo sh -c '$SWCMD'" ;;
	esac
fi

echo ""
echo "TinkerGame installed ('$BINDIR/tinkergame')."
case ":$PATH:" in
	*":$BINDIR:"*) : ;;
	*) echo "note: '$BINDIR' is not in your PATH - add it to use the 'tinkergame' command" ;;
esac

cat <<EOF

Next steps:
  1. Restart Steam if it is running.
  2. Proton games: pick TinkerGame in the game's Properties > Compatibility
     (or set it as the default Steam Play tool).
     Native games: use the launch option 'tinkergame %command%'.
  3. Explore the per-game menu at runtime or run 'tinkergame help'.

Uninstall anytime with './uninstall.sh' from this checkout (add --purge to
also remove settings and data).
EOF
