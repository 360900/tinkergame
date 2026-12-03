#!/usr/bin/env bash
# Unit tests for the ModOrganizer 2 download and install from its release archive.

bats_require_minimum_version 1.5.0

setup() {
	load helpers
	tg_load
	notiShow() { :; }
	MO2DLDIR="$BATS_TEST_TMPDIR/mo2dl"
}

@test "getLatestMO2Ver: picks the .7z of the latest stable release" {
	getLatestGitHubExeVer() { [ "$3" == "1" ] && echo "Mod.Organizer-2.5.2.exe"; }
	getLatestMO2Ver
	[ "$MO2SETUP" == "Mod.Organizer-2.5.2.7z" ]
}

@test "getLatestMO2Ver: no release found leaves nothing to download" {
	getLatestGitHubExeVer() { :; }
	getLatestMO2Ver
	[ -z "$MO2SETUP" ]
}

@test "dlLatestMO2: downloads the archive from its release tag" {
	getLatestGitHubExeVer() { echo "Mod.Organizer-2.5.2.exe"; }
	dlCheck() { echo "$1" > "$BATS_TEST_TMPDIR/url"; }
	USEMO2CUSTOMINSTALLER=0
	dlLatestMO2
	[ "$(cat "$BATS_TEST_TMPDIR/url")" == "$MO2PROJURL/releases/download/v2.5.2/Mod.Organizer-2.5.2.7z" ]
	[ "$MO2SPATH" == "$MO2DLDIR/Mod.Organizer-2.5.2.7z" ]
}

@test "installMO2: extracts a custom archive into the prefix" {
	mk7z
	printf '#!/bin/sh\nexit 0\n' > "$BATS_TEST_TMPDIR/proton"
	chmod +x "$BATS_TEST_TMPDIR/proton"
	setMO2DLMime() { :; }
	USEMO2CUSTOMINSTALLER=1
	MO2CUSTOMINSTALLER="$BATS_TEST_TMPDIR/mo2.7z"
	MOINST="global"
	MO2COMPDATA="$BATS_TEST_TMPDIR/compdata"
	MO2CODA="$MO2COMPDATA"
	MO2PFX="$MO2COMPDATA/pfx"
	MO2EXE="$MO2PFX/$MOERPATH"
	MO2WINE="$BATS_TEST_TMPDIR/proton"
	MO2RUNPROT="$BATS_TEST_TMPDIR/proton"
	MO2INSTFAIL="$BATS_TEST_TMPDIR/instfail"
	installMO2
	[ -f "$MO2EXE" ]
	[ -d "$MO2PFX/$MOERDIR/dlls" ]
	[ ! -f "$MO2INSTFAIL" ]
}

mk7z() {
	mkdir -p "$BATS_TEST_TMPDIR/src/dlls"
	echo exe > "$BATS_TEST_TMPDIR/src/ModOrganizer.exe"
	(cd "$BATS_TEST_TMPDIR/src" && bsdtar --format 7zip -cf "$BATS_TEST_TMPDIR/mo2.7z" .)
}

@test "extract7z: uses bsdtar when installed" {
	mk7z
	mkdir "$BATS_TEST_TMPDIR/out"
	extract7z "$BATS_TEST_TMPDIR/mo2.7z" "$BATS_TEST_TMPDIR/out"
	[ "$(find7zX)" == "$(command -v bsdtar)" ]
	[ -f "$BATS_TEST_TMPDIR/out/ModOrganizer.exe" ]
}

@test "extract7z: falls back to 7-Zip without bsdtar" {
	command -v 7z 7za 7zz >/dev/null || skip "7-Zip not installed"
	mk7z
	BSDTAR="tg-missing-bsdtar"
	mkdir "$BATS_TEST_TMPDIR/out"
	extract7z "$BATS_TEST_TMPDIR/mo2.7z" "$BATS_TEST_TMPDIR/out"
	[[ "$(find7zX)" == */7z* ]]
	[ -f "$BATS_TEST_TMPDIR/out/ModOrganizer.exe" ]
	[ -d "$BATS_TEST_TMPDIR/out/dlls" ]
}

@test "extract7z: fails without bsdtar and 7-Zip" {
	mkdir "$BATS_TEST_TMPDIR/bin"
	ln -s "$(command -v head)" "$BATS_TEST_TMPDIR/bin/head"
	PATH="$BATS_TEST_TMPDIR/bin" run extract7z "$BATS_TEST_TMPDIR/none.7z" "$BATS_TEST_TMPDIR"
	[ "$status" -eq 1 ]
}
