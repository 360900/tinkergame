#!/usr/bin/env bash
# Unit tests for the ModOrganizer 2 download and install from its release archive.

bats_require_minimum_version 1.5.0

setup() {
	load helpers
	tg_load
	notiShow() { echo "$1" >> "$BATS_TEST_TMPDIR/notes"; }
	MO2DLDIR="$BATS_TEST_TMPDIR/mo2dl"
	MO2PROJURL="$GHURL/o/r"
	WGET=fakewget
}

# GitHub's latest release redirect and its asset list, debug archives first
fakewget() {
	case "$2" in
		*/releases/latest) echo '<a href="/o/r/releases/tag/v2.5.2">' ;;
		*/expanded_assets/v2.5.2) printf '<a href="/o/r/releases/download/v2.5.2/%s" rel="nofollow">\n' \
			Mod.Organizer-2.5.2-pdbs.7z Mod.Organizer-2.5.2.7z Mod.Organizer-2.5.2.exe ;;
	esac
}

mk7z() {
	command -v bsdtar >/dev/null || skip "bsdtar not installed"
	mkdir -p "$BATS_TEST_TMPDIR/src/dlls"
	echo exe > "$BATS_TEST_TMPDIR/src/ModOrganizer.exe"
	(cd "$BATS_TEST_TMPDIR/src" && bsdtar --format 7zip -cf "$BATS_TEST_TMPDIR/mo2.7z" .)
}

# a global MO2 instance in the test dir, installed with a no-op Proton
mo2env() {
	printf '#!/bin/sh\nexit 0\n' > "$BATS_TEST_TMPDIR/proton"
	chmod +x "$BATS_TEST_TMPDIR/proton"
	setMO2DLMime() { :; }
	MOINST="global"
	MO2COMPDATA="$BATS_TEST_TMPDIR/compdata"
	MO2CODA="$MO2COMPDATA"
	MO2PFX="$MO2COMPDATA/pfx"
	MO2EXE="$MO2PFX/$MOERPATH"
	MO2WINE="$BATS_TEST_TMPDIR/proton"
	MO2RUNPROT="$BATS_TEST_TMPDIR/proton"
	MO2INSTFAIL="$BATS_TEST_TMPDIR/instfail"
}

@test "getGitHubExeVer: an exact asset pattern skips the other archives" {
	[ "$(getGitHubExeVer "Mod.Organizer" "$MO2PROJURL" "v2.5.2" '-[0-9.]+\.7z')" == "Mod.Organizer-2.5.2.7z" ]
}

@test "getGitHubExeVer: without a pattern keeps the first .exe match" {
	[ "$(getGitHubExeVer "Mod.Organizer" "$MO2PROJURL" "v2.5.2")" == "Mod.Organizer-2.5.2.exe" ]
}

@test "getLatestMO2Ver: picks the .7z of the latest stable release" {
	getLatestMO2Ver
	[ "$MO2SETUP" == "Mod.Organizer-2.5.2.7z" ]
}

@test "getLatestMO2Ver: no release found leaves nothing to download" {
	fakewget() { :; }
	getLatestMO2Ver
	[ -z "$MO2SETUP" ]
}

@test "dlLatestMO2: downloads the archive from its release tag" {
	dlCheck() { echo "$1" > "$BATS_TEST_TMPDIR/url"; }
	USEMO2CUSTOMINSTALLER=0
	dlLatestMO2
	[ "$(cat "$BATS_TEST_TMPDIR/url")" == "$MO2PROJURL/releases/download/v2.5.2/Mod.Organizer-2.5.2.7z" ]
	[ "$MO2SPATH" == "$MO2DLDIR/Mod.Organizer-2.5.2.7z" ]
}

@test "dlLatestMO2: a custom .exe installer falls back to the official archive" {
	dlCheck() { :; }
	NOTY_MO2NOT7Z="XXX"
	echo exe > "$BATS_TEST_TMPDIR/mo2.exe"
	USEMO2CUSTOMINSTALLER=1
	MO2CUSTOMINSTALLER="$BATS_TEST_TMPDIR/mo2.exe"
	dlLatestMO2
	[ "$MO2SPATH" == "$MO2DLDIR/Mod.Organizer-2.5.2.7z" ]
	grep -q "mo2.exe" "$BATS_TEST_TMPDIR/notes"
}

@test "installMO2: extracts a custom archive into the prefix" {
	mk7z
	mo2env
	USEMO2CUSTOMINSTALLER=1
	MO2CUSTOMINSTALLER="$BATS_TEST_TMPDIR/mo2.7z"
	installMO2
	[ -f "$MO2EXE" ]
	[ -d "$MO2PFX/$MOERDIR/dlls" ]
	[ ! -f "$MO2INSTFAIL" ]
}

@test "installMO2: a broken download is removed and retried later" {
	mo2env
	dlCheck() { echo broken > "$2"; }
	USEMO2CUSTOMINSTALLER=0
	run installMO2
	[ "$status" -eq 1 ]
	[ ! -f "$MO2DLDIR/Mod.Organizer-2.5.2.7z" ]
	[ ! -f "$MO2EXE" ]
	[ ! -f "$MO2INSTFAIL" ]
}

@test "installMO2: a broken custom archive is kept" {
	mo2env
	echo broken > "$BATS_TEST_TMPDIR/mo2.7z"
	USEMO2CUSTOMINSTALLER=1
	MO2CUSTOMINSTALLER="$BATS_TEST_TMPDIR/mo2.7z"
	run installMO2
	[ "$status" -eq 1 ]
	[ -f "$BATS_TEST_TMPDIR/mo2.7z" ]
	[ ! -f "$MO2INSTFAIL" ]
}

@test "installMO2: without an extractor nothing is marked as failed" {
	mo2env
	find7zX() { :; }
	echo 7z > "$BATS_TEST_TMPDIR/mo2.7z"
	USEMO2CUSTOMINSTALLER=1
	MO2CUSTOMINSTALLER="$BATS_TEST_TMPDIR/mo2.7z"
	run installMO2
	[ "$status" -eq 1 ]
	[ ! -d "$MO2PFX" ]
	[ ! -f "$MO2INSTFAIL" ]
}

@test "installMO2: an installed MO2 needs no extractor" {
	mo2env
	find7zX() { :; }
	mkdir -p "${MO2EXE%/*}"
	echo exe > "$MO2EXE"
	echo 7z > "$BATS_TEST_TMPDIR/mo2.7z"
	USEMO2CUSTOMINSTALLER=1
	MO2CUSTOMINSTALLER="$BATS_TEST_TMPDIR/mo2.7z"
	run installMO2
	[ "$status" -eq 0 ]
}

@test "checkMO2Wine: warns only below Wine 8.21" {
	NOTY_MO2OLDWINE="XXX has Wine YYY"
	SETMO2PROT="GE-Proton8-1"
	MO2WINE="$BATS_TEST_TMPDIR/wine"
	for v in "8.0 (Staging)" 8.21 9.0 11.0; do
		printf '#!/bin/sh\necho "wine-%s"\n' "$v" > "$MO2WINE"
		chmod +x "$MO2WINE"
		checkMO2Wine
	done
	[ "$(wc -l < "$BATS_TEST_TMPDIR/notes")" -eq 1 ]
	grep -q "Wine 8.0" "$BATS_TEST_TMPDIR/notes"
}

@test "migrateCfgOption: a custom .exe installer moves to the .7z next to it" {
	STLDEFGLOBALCFG="$BATS_TEST_TMPDIR/global.conf"
	echo 7z > "$BATS_TEST_TMPDIR/mo2.7z"
	USEMO2CUSTOMINSTALLER=1
	MO2CUSTOMINSTALLER="$BATS_TEST_TMPDIR/mo2.exe"
	printf 'USEMO2CUSTOMINSTALLER="1"\nMO2CUSTOMINSTALLER="%s"\n' "$MO2CUSTOMINSTALLER" > "$STLDEFGLOBALCFG"
	migrateCfgOption "$STLDEFGLOBALCFG"
	grep -qx "MO2CUSTOMINSTALLER=\"$BATS_TEST_TMPDIR/mo2.7z\"" "$STLDEFGLOBALCFG"
	grep -qx 'USEMO2CUSTOMINSTALLER="1"' "$STLDEFGLOBALCFG"
}

@test "migrateCfgOption: a custom .exe installer without a .7z is dropped" {
	STLDEFGLOBALCFG="$BATS_TEST_TMPDIR/global.conf"
	USEMO2CUSTOMINSTALLER=1
	MO2CUSTOMINSTALLER="$BATS_TEST_TMPDIR/mo2.EXE"
	printf 'USEMO2CUSTOMINSTALLER="1"\nMO2CUSTOMINSTALLER="%s"\n' "$MO2CUSTOMINSTALLER" > "$STLDEFGLOBALCFG"
	migrateCfgOption "$STLDEFGLOBALCFG"
	grep -qx "MO2CUSTOMINSTALLER=\"$NON\"" "$STLDEFGLOBALCFG"
	grep -qx 'USEMO2CUSTOMINSTALLER="0"' "$STLDEFGLOBALCFG"
}

@test "migrateCfgOption: a custom .7z archive is left alone" {
	STLDEFGLOBALCFG="$BATS_TEST_TMPDIR/global.conf"
	MO2CUSTOMINSTALLER="$BATS_TEST_TMPDIR/mo2.7z"
	printf 'MO2CUSTOMINSTALLER="%s"\n' "$MO2CUSTOMINSTALLER" > "$STLDEFGLOBALCFG"
	cp "$STLDEFGLOBALCFG" "$BATS_TEST_TMPDIR/before"
	migrateCfgOption "$STLDEFGLOBALCFG"
	cmp "$STLDEFGLOBALCFG" "$BATS_TEST_TMPDIR/before"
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
