#!/usr/bin/env bash
# setWineCmd wraps plain Wine games in the same launch wrappers as Proton games.

bats_require_minimum_version 1.5.0

setup() {
	load helpers
	tg_load

	printf '#!/bin/sh\necho wine-9.0\n' >"$BATS_TEST_TMPDIR/stubbin/wine"
	printf '#!/bin/sh\nexit 0\n' >"$BATS_TEST_TMPDIR/stubbin/$MAKOLAUNCH"
	printf '#!/bin/sh\nexit 0\n' >"$BATS_TEST_TMPDIR/stubbin/$GAMEMODERUN"
	chmod +x "$BATS_TEST_TMPDIR/stubbin/"*

	RUNWINE="$BATS_TEST_TMPDIR/stubbin/wine"
	WINE_LOG_DIR="$BATS_TEST_TMPDIR"
	AID=12345 GN="Test Game"
	GAMESTARTCMD=("waitforexitandrun" "game.exe")
	FINGAMECMD=()
	USEWINE=1 USEGAMEMODERUN=0 USEGAMESCOPE=0 USEOBSCAP=0 USEMAKO=0 USEMANGOHUD=0 USEPRIMERUN=0

	setWineVars() { :; }
	setCommandLaunchVars() { setMakoCmd; GMR=""; [ "$USEGAMEMODERUN" -eq 1 ] && GMR="$(command -v "$GAMEMODERUN")"; :; }
	notiShow() { :; }
	extWine64Run() { printf '%s\n' "$@" >"$BATS_TEST_TMPDIR/run"; }
}

@test "setWineCmd: MAKO wraps a Wine game" {
	USEMAKO=1
	setWineCmd
	[ "$(head -n1 "$BATS_TEST_TMPDIR/run")" = "$BATS_TEST_TMPDIR/stubbin/$MAKOLAUNCH" ]
	sed -n 2p "$BATS_TEST_TMPDIR/run" | grep -qx "$RUNWINE"
}

@test "setWineCmd: GameMode goes before MAKO" {
	USEMAKO=1 USEGAMEMODERUN=1
	setWineCmd
	[ "$(sed -n 1p "$BATS_TEST_TMPDIR/run")" = "$BATS_TEST_TMPDIR/stubbin/$GAMEMODERUN" ]
	[ "$(sed -n 2p "$BATS_TEST_TMPDIR/run")" = "$BATS_TEST_TMPDIR/stubbin/$MAKOLAUNCH" ]
}

@test "setWineCmd: no wrappers starts Wine directly" {
	setWineCmd
	[ "$(head -n1 "$BATS_TEST_TMPDIR/run")" = "$RUNWINE" ]
}

@test "setWineCmd: MAKO adds MangoHud itself" {
	USEMAKO=1 USEMANGOHUD=1 MAHUVAR=0 LDPMAHU=0 MAHUARGS="$NON" MAHUBIN="$BATS_TEST_TMPDIR/stubbin/mangohud"
	unset MANGOHUD ENABLE_VKBASALT
	setWineCmd
	[ "$MANGOHUD" = "1" ]
	run ! grep -qx "$MAHUBIN" "$BATS_TEST_TMPDIR/run"
}

@test "setWineCmd: MAKO drops MangoHud next to vkBasalt" {
	USEMAKO=1 USEMANGOHUD=1 MAHUVAR=0 LDPMAHU=0 MAHUARGS="$NON" MAHUBIN="$BATS_TEST_TMPDIR/stubbin/mangohud"
	unset MANGOHUD
	export ENABLE_VKBASALT=1
	setWineCmd
	[ -z "${MANGOHUD:-}" ]
	[ "$USEMANGOHUD" -eq 0 ]
	run ! grep -qx "$MAHUBIN" "$BATS_TEST_TMPDIR/run"
}
