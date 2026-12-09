#!/usr/bin/env bash
# checkTgUpdate asks GitHub for the newest release on every run and tells the
# user once when it is newer than the running version.

bats_require_minimum_version 1.5.0

setup() {
	load helpers
	tg_load

	PROGVERS="v0.2.0-beta.2"
	CHECKTGUPDATE=1
	TGLATESTFILE="$BATS_TEST_TMPDIR/dl/tinkergame-latest.txt"
	TGSKIPFILE="$BATS_TEST_TMPDIR/dl/tinkergame-skip.txt"
	NOTY_TGUPDATE="XXX YYY is out"

	WGETLOG="$BATS_TEST_TMPDIR/wget.log"
	WGET="$BATS_TEST_TMPDIR/stubbin/wget"
	export WGETLOG
	# prints the redirect like wget does, or every response URL like wget2 does
	cat >"$WGET" <<-'EOF'
		#!/bin/sh
		echo "$@" >>"$WGETLOG"
		[ -n "$STUB_TAG" ] || exit 4
		if [ -n "$STUB_WGET2" ]; then
			echo "HTTP response 302 Found [https://github.com/360900/tinkergame/releases/latest]" >&2
			echo "HTTP response 200 OK [https://github.com/360900/tinkergame/releases/tag/$STUB_TAG]" >&2
		else
			echo "Location: https://github.com/360900/tinkergame/releases/tag/$STUB_TAG [following]" >&2
		fi
	EOF
	chmod +x "$WGET"

	NOTIFIED=""
	notiShow() { NOTIFIED="$1"; }
}

@test "tgVersionNewer: compares cores and prereleases" {
	tgVersionNewer v0.2.0-beta.3 v0.2.0-beta.2
	tgVersionNewer v0.2.0-beta.10 v0.2.0-beta.9
	tgVersionNewer v0.2.0 v0.2.0-beta.2
	tgVersionNewer v0.2.0-beta.2 v0.2.0-alpha.9
	tgVersionNewer v0.10.0 v0.9.0
	tgVersionNewer v0.3.0-alpha.1 v0.2.0
	run ! tgVersionNewer v0.2.0-beta.2 v0.2.0-beta.2
	run ! tgVersionNewer v0.2.0-beta.2 v0.2.0
	run ! tgVersionNewer v0.2.0-beta.1 v0.2.0-beta.2
	run ! tgVersionNewer v0.1.9 v0.2.0-alpha.1
}

@test "checkTgUpdate: notifies about a newer release and caches it" {
	export STUB_TAG="v0.2.0-beta.3"
	checkTgUpdate
	grep -q -- "--spider .*https://github.com/360900/tinkergame/releases/latest" "$WGETLOG"
	[ "$NOTIFIED" = "TinkerGame v0.2.0-beta.3 is out" ]
	[ "$(getTgUpdate)" = "v0.2.0-beta.3" ]
}

@test "checkTgUpdate: stays quiet on the newest release" {
	export STUB_TAG="v0.2.0-beta.2"
	checkTgUpdate
	[ -z "$NOTIFIED" ]
	run getTgUpdate
	[ "$status" -ne 0 ]
	[ -z "$output" ]
}

@test "checkTgUpdate: reads the tag from wget2's output" {
	export STUB_TAG="v0.2.0-beta.3" STUB_WGET2=1
	checkTgUpdate
	[ "$(getTgUpdate)" = "v0.2.0-beta.3" ]
}

@test "checkTgUpdate: notifies once per release" {
	export STUB_TAG="v0.2.0-beta.3"
	checkTgUpdate
	NOTIFIED=""
	checkTgUpdate
	[ "$(grep -c . "$WGETLOG")" -eq 2 ]
	[ -z "$NOTIFIED" ]
	[ "$(getTgUpdate)" = "v0.2.0-beta.3" ]
	export STUB_TAG="v0.2.0-beta.4"
	checkTgUpdate
	[ "$NOTIFIED" = "TinkerGame v0.2.0-beta.4 is out" ]
}

@test "checkTgUpdate: keeps the last known release when GitHub can't be reached" {
	export STUB_TAG=""
	checkTgUpdate
	[ ! -f "$TGLATESTFILE" ]
	export STUB_TAG="v0.2.0-beta.3"
	checkTgUpdate
	NOTIFIED=""
	export STUB_TAG=""
	checkTgUpdate
	[ -z "$NOTIFIED" ]
	[ "$(getTgUpdate)" = "v0.2.0-beta.3" ]
}

@test "checkTgUpdateOnce: checks once per run" {
	export STUB_TAG="v0.2.0-beta.3"
	checkTgUpdateOnce
	checkTgUpdateOnce
	wait
	[ "$(grep -c . "$WGETLOG")" -eq 1 ]
}

@test "checkTgUpdate: does nothing when turned off" {
	export STUB_TAG="v0.2.0-beta.3"
	CHECKTGUPDATE=0
	checkTgUpdate
	[ ! -f "$WGETLOG" ]
	mkdir -p "${TGLATESTFILE%/*}"
	printf 'v0.2.0-beta.3\n' >"$TGLATESTFILE"
	run getTgUpdate
	[ "$status" -ne 0 ]
}

@test "checkTgUpdate: ignores a tag that is no plain version" {
	export STUB_TAG="v1<b>"
	checkTgUpdate
	[ -z "$NOTIFIED" ]
	[ ! -f "$TGLATESTFILE" ]
}

# --- self update ---------------------------------------------------------

# a prefix install at $1 and stubs for every tool the install method depends on
fake_install() {
	mkdir -p "$1/bin" "$1/share/tinkergame/lib"
	TG_LIBDIR="$1/share/tinkergame/lib"
	TG_ENTRYPOINT="$1/bin/tinkergame"
	local stub
	for stub in pacman dpkg rpm; do
		printf '#!/bin/sh\n[ -n "$STUB_OWNER" ] && [ "$STUB_OWNER" = "${0##*/}" ]\n' >"$BATS_TEST_TMPDIR/stubbin/$stub"
		chmod +x "$BATS_TEST_TMPDIR/stubbin/$stub"
	done
	printf '#!/bin/sh\necho "pkexec $*" >>"$PKEXECLOG"\nexec "$@"\n' >"$BATS_TEST_TMPDIR/stubbin/pkexec"
	printf '#!/bin/sh\necho "makepkg $* PKGDEST=$PKGDEST" >>"$PKEXECLOG"\n[ -f PKGBUILD ] && [ -f v0.2.0-beta.3.tar.gz ] || exit 1\nmkdir -p "$PKGDEST" && touch "$PKGDEST/tinkergame-0.2.0.beta.3-1-any.pkg.tar.zst" "$PKGDEST/tinkergame-debug-0.2.0.beta.3-1-any.pkg.tar.zst"\n' >"$BATS_TEST_TMPDIR/stubbin/makepkg"
	chmod +x "$BATS_TEST_TMPDIR/stubbin/pkexec" "$BATS_TEST_TMPDIR/stubbin/makepkg"
	export PKEXECLOG="$BATS_TEST_TMPDIR/pkexec.log"
}

# a release tarball whose 'make install' writes its PREFIX to $OUT, and a wget
# that serves it
fake_release() {
	local src="$BATS_TEST_TMPDIR/rel/tinkergame-0.2.0-beta.3"
	mkdir -p "$src/packaging/arch"
	printf 'install:\n\techo "$(PREFIX)" >"$(OUT)"\n' >"$src/Makefile"
	echo "pkgname=tinkergame" >"$src/packaging/arch/PKGBUILD"
	tar -czf "$BATS_TEST_TMPDIR/rel.tar.gz" -C "$BATS_TEST_TMPDIR/rel" tinkergame-0.2.0-beta.3
	export OUT="$BATS_TEST_TMPDIR/installed" RELTAR="$BATS_TEST_TMPDIR/rel.tar.gz"
	# shellcheck disable=SC2016
	printf '#!/bin/sh\necho "$@" >>"$WGETLOG"\nwhile [ "$1" != "-O" ]; do shift; done\ncp "$RELTAR" "$2"\n' >"$WGET"
	STLDLDIR="$BATS_TEST_TMPDIR/dl"
}

@test "tgInstallMethod: tells a git checkout, a package and a user or root prefix apart" {
	mkdir -p "$BATS_TEST_TMPDIR/co/lib" "$BATS_TEST_TMPDIR/co/.git"
	TG_LIBDIR="$BATS_TEST_TMPDIR/co/lib"
	tgInstallMethod
	[ "$TGUPMETHOD" = "git" ] && [ "$TGUPDIR" = "$BATS_TEST_TMPDIR/co" ]

	fake_install "$BATS_TEST_TMPDIR/pfx"
	tgInstallMethod
	[ "$TGUPMETHOD" = "user" ] && [ "$TGUPDIR" = "$BATS_TEST_TMPDIR/pfx" ]

	export STUB_OWNER=pacman
	tgInstallMethod
	[ "$TGUPMETHOD" = "pacman" ]

	for STUB_OWNER in dpkg rpm; do
		run ! tgInstallMethod
	done
	unset STUB_OWNER

	if [ "$(id -u)" -ne 0 ]; then
		chmod 555 "$BATS_TEST_TMPDIR/pfx/bin"
		tgInstallMethod
		chmod 755 "$BATS_TEST_TMPDIR/pfx/bin"
		[ "$TGUPMETHOD" = "root" ]
	fi
}

@test "tgInstallMethod: leaves a copy installed by ProtonPlus or ProtonUp-Qt to that app" {
	local dir="$BATS_TEST_TMPDIR/compat/TinkerGame"
	mkdir -p "$dir/lib" "$dir/.git"
	TG_LIBDIR="$dir/lib"
	touch "$dir/VERSION.txt"
	run ! tgInstallMethod
	tgInstallMethod || :
	[ "$TGUPMGR" = "ProtonUp-Qt" ] && [ -z "$TGUPMETHOD" ]
	touch "$dir/.protonplus"
	tgInstallMethod || :
	[ "$TGUPMGR" = "ProtonPlus" ] && [ -z "$TGUPMETHOD" ]
}

@test "tgUpdateCmd: shows the commands with the home directory shortened" {
	TGUPMETHOD="user" TGUPDIR="$HOME/.local"
	[ "$(tgUpdateCmd v0.2.0-beta.3)" = "wget https://github.com/360900/tinkergame/archive/refs/tags/v0.2.0-beta.3.tar.gz
make install PREFIX=~/.local" ]
	TGUPMETHOD="root" TGUPDIR="/usr"
	[ "$(tgUpdateCmd v0.2.0-beta.3 | tail -n1)" = "pkexec make install PREFIX=/usr" ]
	TGUPMETHOD="git" TGUPDIR="$HOME/tinkergame"
	[ "$(tgUpdateCmd v0.2.0-beta.3)" = "git -C ~/tinkergame pull --ff-only" ]
}

@test "tgSelfUpdate: installs the release into a user prefix and cleans up" {
	fake_install "$BATS_TEST_TMPDIR/pfx"
	fake_release
	tgInstallMethod
	tgSelfUpdate v0.2.0-beta.3
	grep -qF "/archive/refs/tags/v0.2.0-beta.3.tar.gz" "$WGETLOG"
	[ "$(cat "$OUT")" = "$BATS_TEST_TMPDIR/pfx" ]
	[ ! -f "$PKEXECLOG" ]
	[ -z "$(ls -A "$STLDLDIR")" ]
}

@test "tgSelfUpdate: a root prefix installs through pkexec" {
	[ "$(id -u)" -ne 0 ] || skip "root can write anywhere"
	fake_install "$BATS_TEST_TMPDIR/pfx"
	fake_release
	chmod 555 "$BATS_TEST_TMPDIR/pfx/bin"
	tgInstallMethod
	chmod 755 "$BATS_TEST_TMPDIR/pfx/bin"
	tgSelfUpdate v0.2.0-beta.3
	grep -qE "^pkexec /.*/make -C .*/tg install PREFIX=$BATS_TEST_TMPDIR/pfx$" "$PKEXECLOG"
	[ "$(cat "$OUT")" = "$BATS_TEST_TMPDIR/pfx" ]
}

@test "tgSelfUpdate: a pacman install builds the release's PKGBUILD and installs it through pkexec" {
	fake_install "$BATS_TEST_TMPDIR/pfx"
	fake_release
	export STUB_OWNER=pacman
	tgInstallMethod
	tgSelfUpdate v0.2.0-beta.3
	grep -qE "^makepkg -fd --noconfirm PKGDEST=.*/pkg$" "$PKEXECLOG"
	grep -qE "^pkexec pacman -U --noconfirm .*/pkg/tinkergame-0\.2\.0\.beta\.3-1-any\.pkg\.tar\.zst$" "$PKEXECLOG"
	[ ! -f "$OUT" ]
}

@test "tgSelfUpdate: a failed download fails, keeps a log and cleans up" {
	fake_install "$BATS_TEST_TMPDIR/pfx"
	fake_release
	printf '#!/bin/sh\necho "no network" >&2\nexit 4\n' >"$WGET"
	tgInstallMethod
	run tgSelfUpdate v0.2.0-beta.3
	[ "$status" -ne 0 ]
	grep -q "no network" "$STLSHM/tgSelfUpdate.log"
	[ ! -f "$OUT" ]
	[ -z "$(ls -A "$STLDLDIR")" ]
}

@test "tgSelfUpdate: a git checkout fast-forwards" {
	local origin="$BATS_TEST_TMPDIR/origin" co="$BATS_TEST_TMPDIR/co"
	git init -q "$origin"
	git -C "$origin" -c user.name=t -c user.email=t@t commit -q --allow-empty -m one
	git clone -q "$origin" "$co"
	git -C "$origin" -c user.name=t -c user.email=t@t commit -q --allow-empty -m two
	mkdir -p "$co/lib"
	TG_LIBDIR="$co/lib" ONSTEAMDECK=0
	tgInstallMethod
	tgSelfUpdate v0.2.0-beta.3
	[ "$(git -C "$co" rev-parse HEAD)" = "$(git -C "$origin" rev-parse HEAD)" ]
}

# --- popup ---------------------------------------------------------------

popup_setup() {
	YAD="$BATS_TEST_TMPDIR/stubbin/yadpop"
	export YADLOG="$BATS_TEST_TMPDIR/yad.log"
	# shellcheck disable=SC2016
	printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"$YADLOG"\nexit "${STUB_RC:-0}"\n' >"$YAD"
	chmod +x "$YAD"
	StatusWindow() { local f="$2"; shift 3; "$f" "$@"; }
	tgSelfUpdate() { echo "$1" >"$BATS_TEST_TMPDIR/updated"; TGUPDLOG="/log"; return "${STUB_UPRC:-0}"; }
	GUI_TGUPDATE="XXX YYY is out." GUI_TGUPDATECMD="Runs:" GUI_TGUPDATENOAUTO="Do it yourself."
	GUI_TGUPDATEMGR="Update in XXX." BUT_TGOPENMGR="Open XXX"
	BUT_LATER="Later" BUT_TGUPDATE="Update" BUT_DONE="Done" BUT_TGSKIP="Skip"
	GUI_TGUPDATED="XXX YYY is installed." GUI_TGUPDATEFAIL="Failed, see XXX."
}

@test "tgUpdateDialog: shows the commands and updates on a click" {
	popup_setup
	fake_install "$BATS_TEST_TMPDIR/pfx"
	tgUpdateDialog v0.2.0-beta.3
	head -n1 "$YADLOG" | grep -qF "<b>TinkerGame v0.2.0-beta.3 is out.</b>"
	head -n1 "$YADLOG" | grep -qF "Runs:\n<tt><small>wget "
	head -n1 "$YADLOG" | grep -qF -- "--button=Update:0"
	[ "$(cat "$BATS_TEST_TMPDIR/updated")" = "v0.2.0-beta.3" ]
	tail -n1 "$YADLOG" | grep -qF "TinkerGame v0.2.0-beta.3 is installed."

	: >"$YADLOG"
	export STUB_UPRC=1
	tgUpdateDialog v0.2.0-beta.3
	tail -n1 "$YADLOG" | grep -qF "Failed, see /log."
}

@test "tgUpdateDialog: Later does nothing" {
	popup_setup
	fake_install "$BATS_TEST_TMPDIR/pfx"
	export STUB_RC=1
	tgUpdateDialog v0.2.0-beta.3
	[ ! -f "$BATS_TEST_TMPDIR/updated" ]
	[ "$(grep -c . "$YADLOG")" -eq 1 ]
}

@test "tgUpdateDialog: no update button when TinkerGame can't update itself" {
	popup_setup
	fake_install "$BATS_TEST_TMPDIR/pfx"
	export STUB_OWNER=dpkg
	tgUpdateDialog v0.2.0-beta.3
	grep -qF "Do it yourself." "$YADLOG"
	[ "$(grep -cF -- "--button=Update" "$YADLOG")" -eq 0 ]
	[ ! -f "$BATS_TEST_TMPDIR/updated" ]
}

@test "tgUpdateDialog: a skipped release stays quiet until a newer one is out" {
	popup_setup
	fake_install "$BATS_TEST_TMPDIR/pfx"
	export STUB_RC=2 STUB_TAG="v0.2.0-beta.3"
	checkTgUpdate
	NOTIFIED=""
	tgUpdateDialog v0.2.0-beta.3
	grep -qF -- "--button=Skip:2" "$YADLOG"
	[ ! -f "$BATS_TEST_TMPDIR/updated" ]
	run getTgUpdate
	[ -z "$output" ]
	checkTgUpdate
	[ -z "$NOTIFIED" ]

	export STUB_TAG="v0.2.0-beta.4"
	checkTgUpdate
	[ "$NOTIFIED" = "TinkerGame v0.2.0-beta.4 is out" ]
	[ "$(getTgUpdate)" = "v0.2.0-beta.4" ]
}

# a PATH with the stubs and the basic tools only, so the real ProtonPlus or ProtonUp-Qt can't be found
no_apps_path() {
	local sys="$BATS_TEST_TMPDIR/sysbin" t
	mkdir -p "$sys"
	for t in sh date tee grep mkdir touch cat chmod sleep rm; do
		ln -sf "$(command -v "$t")" "$sys/$t"
	done
	PATH="$BATS_TEST_TMPDIR/stubbin:$sys"
}

@test "tgUpdateDialog: a copy installed by ProtonPlus opens ProtonPlus instead of updating" {
	popup_setup
	no_apps_path
	local dir="$BATS_TEST_TMPDIR/compat/TinkerGame"
	mkdir -p "$dir/lib"
	touch "$dir/.protonplus"
	TG_LIBDIR="$dir/lib"
	tgUpdateDialog v0.2.0-beta.3
	grep -qF "Update in ProtonPlus." "$YADLOG"
	[ "$(grep -cF -- "--button=Open" "$YADLOG")" -eq 0 ]
	[ ! -f "$BATS_TEST_TMPDIR/updated" ]

	: >"$YADLOG"
	export OPENED="$BATS_TEST_TMPDIR/opened"
	printf '#!/bin/sh\ntouch "$OPENED"\n' >"$BATS_TEST_TMPDIR/stubbin/protonplus"
	chmod +x "$BATS_TEST_TMPDIR/stubbin/protonplus"
	tgUpdateDialog v0.2.0-beta.3
	grep -qF -- "--button=Open ProtonPlus:0" "$YADLOG"
	for _ in 1 2 3 4 5 6 7 8 9 10; do [ -f "$OPENED" ] && break; sleep 0.2; done
	[ -f "$OPENED" ]
	[ ! -f "$BATS_TEST_TMPDIR/updated" ]
	[ "$(grep -c . "$YADLOG")" -eq 1 ]
}

@test "tgMgrCmd: falls back to the Flatpak" {
	no_apps_path
	printf '#!/bin/sh\n[ "$1 $2" = "info net.davidotek.pupgui2" ]\n' >"$BATS_TEST_TMPDIR/stubbin/flatpak"
	chmod +x "$BATS_TEST_TMPDIR/stubbin/flatpak"
	tgMgrCmd ProtonUp-Qt
	[ "${TGMGRCMD[*]}" = "flatpak run net.davidotek.pupgui2" ]
	run ! tgMgrCmd ProtonPlus
}
