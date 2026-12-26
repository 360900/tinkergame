#!/usr/bin/env bash
# Unit tests for Proton name resolution and the missing-Proton picker.

setup() {
	load helpers
	tg_load
}

@test "getProtonInternalName: reads the '// Internal name' comment from compatibilitytool.vdf" {
	local tooldir="$BATS_TEST_TMPDIR/tools/GE-Proton9-20"
	mkdir -p "$tooldir"
	cp "$TG_FIXTURES/vdf/compatibilitytool.vdf" "$tooldir/"

	[ "$(getProtonInternalName "GE-Proton9-20;$tooldir/proton")" = "GE-Proton9-20" ]
}

@test "getProtonInternalName: TinkerGame's own tool resolves to Proton-tg" {
	local tooldir="$BATS_TEST_TMPDIR/tools/tinkergame"
	mkdir -p "$tooldir"
	sed 's/GE-Proton9-20/Proton-tg/' "$TG_FIXTURES/vdf/compatibilitytool.vdf" >"$tooldir/compatibilitytool.vdf"

	[ "$(getProtonInternalName "TinkerGame;$tooldir/tinkergame")" = "Proton-tg" ]
}

@test "getProtonInternalName: hardcodes Proton Experimental when no vdf exists" {
	local tooldir="$BATS_TEST_TMPDIR/tools/experimental"
	mkdir -p "$tooldir"

	[ "$(getProtonInternalName "experimental-9.0-20260801;$tooldir/proton")" = "proton_experimental" ]
}

@test "getProtonInternalName: hardcodes Proton Hotfix when no vdf exists" {
	local tooldir="$BATS_TEST_TMPDIR/tools/hotfix"
	mkdir -p "$tooldir"

	[ "$(getProtonInternalName "hotfix-9.0-20260801;$tooldir/proton")" = "proton_hotfix" ]
}

@test "getProtonInternalName: builds Valve Proton name from version (major only)" {
	local tooldir="$BATS_TEST_TMPDIR/tools/valve9"
	mkdir -p "$tooldir/files"  # Proton 9+ layout, no compatibilitytool.vdf

	[ "$(getProtonInternalName "9.0-2;$tooldir/proton")" = "proton_9" ]
}

@test "getProtonInternalName: builds Valve Proton name from version (major+minor)" {
	local tooldir="$BATS_TEST_TMPDIR/tools/valve411"
	mkdir -p "$tooldir/dist"  # legacy Proton layout

	[ "$(getProtonInternalName "4.11-12;$tooldir/proton")" = "proton_411" ]
}

@test "getProtonInternalName: falls back to the version string as internal name" {
	local tooldir="$BATS_TEST_TMPDIR/tools/boxtron"
	mkdir -p "$tooldir"  # no vdf, no dist/files -> not a Valve Proton

	[ "$(getProtonInternalName "Boxtron;$tooldir/run-dosbox")" = "Boxtron" ]
}

@test "getProtonDisplayName: reads display_name from compatibilitytool.vdf" {
	local tooldir="$BATS_TEST_TMPDIR/tools/GE-Proton9-20"
	mkdir -p "$tooldir"
	cp "$TG_FIXTURES/vdf/compatibilitytool.vdf" "$tooldir/"

	[ "$(getProtonDisplayName "$tooldir/proton")" = "GE-Proton9-20" ]
}

@test "getProtonDisplayName: Valve builds resolve to the appmanifest name" {
	local apps="$BATS_TEST_TMPDIR/steamapps"
	mkdir -p "$apps/common/Proton - Experimental"
	printf '"AppState"\n{\n\t"appid"\t\t"1493710"\n\t"name"\t\t"Proton Experimental"\n\t"installdir"\t\t"Proton - Experimental"\n}\n' >"$apps/appmanifest_1493710.acf"
	printf '"AppState"\n{\n\t"name"\t\t"Other"\n\t"installdir"\t\t"Other"\n}\n' >"$apps/appmanifest_1.acf"

	[ "$(getProtonDisplayName "$apps/common/Proton - Experimental/proton")" = "Proton Experimental" ]
}

@test "getProtonDisplayName: prints nothing for an unknown Proton" {
	local tooldir="$BATS_TEST_TMPDIR/somewhere/proton-x"
	mkdir -p "$tooldir"

	[ -z "$(getProtonDisplayName "$tooldir/proton")" ]
}

@test "getProtPathFromCSV: an exact name wins over a longer name with the same prefix" {
	local c="$BATS_TEST_TMPDIR/compat"
	mkdir -p "$c/p1" "$c/p10" "$BATS_TEST_TMPDIR/shm"
	touch "$c/p1/proton" "$c/p10/proton"
	touch -d '-2 min' "$c"
	export PROTONCSV="$BATS_TEST_TMPDIR/shm/ProtonCSV.txt"
	printf '%s\n' "proton-tkg_wow;$c/p10/proton" "proton-tkg;$c/p1/proton" >"$PROTONCSV"
	[ "$(getProtPathFromCSV proton-tkg)" = "$c/p1/proton" ]
	[ "$(getProtPathFromCSV proton-tkg_wow)" = "$c/p10/proton" ]
}

# needNewProton with two installed versions, the game's missing one and a yad
# stub that prints $STUB_PICK (quoted like yad with --quoted-output) and exits $STUB_RC
pick_setup() {
	HAVEINPROTON=0 ISGAME=2 USEPROTON="none"
	YAD="$BATS_TEST_TMPDIR/yad"
	export YADLOG="$BATS_TEST_TMPDIR/yad.log"
	cat >"$YAD" <<-'STUB'
		#!/bin/sh
		printf '%s\n' "$*" >>"$YADLOG"
		case "$*" in *--quoted-output*) q="'" ;; esac
		[ -n "$STUB_PICK" ] && printf '%s\n' "$q$STUB_PICK$q"
		exit "${STUB_RC:-0}"
	STUB
	chmod +x "$YAD"
	# real files, older than the list: a list naming missing Protons is rebuilt
	local c="$BATS_TEST_TMPDIR/p"
	mkdir -p "$c/ge" "$c/9" "$BATS_TEST_TMPDIR/shm"
	touch "$c/ge/proton" "$c/9/proton"
	touch -d '-2 min' "$c"
	ProtonCSV=("GE-Proton10-26;$c/ge/proton" "proton-9.0-4;$c/9/proton")
	PROTONCSV="$BATS_TEST_TMPDIR/shm/ProtonCSV.txt"
	printf '%s\n' "${ProtonCSV[@]}" >"$PROTONCSV"
	getAvailableProtonVersions() { :; }
	pollWinRes() { :; }
	setNewProtVars() { echo "$1" >"$BATS_TEST_TMPDIR/picked"; }
	setNOP() { echo nop >"$BATS_TEST_TMPDIR/picked"; }
}

@test "needNewProton: offers the installed versions and uses the pick" {
	pick_setup
	export STUB_PICK="GE-Proton10-26"
	needNewProton
	[ "$(cat "$BATS_TEST_TMPDIR/picked")" = "$BATS_TEST_TMPDIR/p/ge/proton" ]
	grep -qF "GE-Proton10-26!proton-9.0-4" "$YADLOG"
	[ -z "$(grep -F "none" "$YADLOG")" ]
}

@test "needNewProton: Cancel uses the newest official Proton instead of asking again" {
	pick_setup
	export STUB_PICK="" STUB_RC=1
	needNewProton
	[ "$(cat "$BATS_TEST_TMPDIR/picked")" = "nop" ]
	[ "$(grep -c . "$YADLOG")" -eq 1 ]
}

@test "redirectSCDP: an existing redirected prefix is kept" {
	local cd="$BATS_TEST_TMPDIR/compatdata"
	mkdir -p "$cd/tinkergame/42-proton-9.0-4"
	ln -s "$cd/tinkergame/42-proton-9.0-4" "$cd/42"
	echo "10.1000-201" >"$cd/42/version"
	export PROTONCSV="$BATS_TEST_TMPDIR/ProtonCSV.txt"
	printf '%s\n' "proton-9.0-4;/x/proton" "GE-Proton10-9;/y/proton" >"$PROTONCSV"
	STEAM_COMPAT_DATA_PATH="$cd/42" REDIRCOMPDATA="single-proton" ONLYPROTMAJORREDIRECT=0
	USEPROTON="GE-Proton10-9" AID=42 USENOTIFIER=0 ISGAME=2 USEWINE=0
	( set +e; redirectSCDP )
	[ "$(readlink "$cd/42")" = "$cd/tinkergame/42-proton-9.0-4" ]
}

@test "getAvailableProtonVersions: a listed Proton that is gone is not added" {
	local c="$BATS_TEST_TMPDIR/custom"
	mkdir -p "$c/here" "$c/gone"
	touch "$c/here/proton"
	STEAMCOMPATOOLS="$c/none" SYSSTEAMCOMPATOOLS="$c/none" DEFSTEAMAPPSCOMMON="$c/none" CUSTPROTEXTDIR="$c"
	STEAM_EXTRA_COMPAT_TOOLS_PATHS="" CFGVDF="$c/none" LFVDF="$c/none" ISGAME=1 USEWINE=0
	CUSTOMPROTONLIST="$BATS_TEST_TMPDIR/protonlist.txt"
	export PROTONCSV="$BATS_TEST_TMPDIR/ProtonCSV.txt"
	printf '%s\n' "p-here;$c/here/proton" "p-gone;$c/gone/proton" >"$CUSTOMPROTONLIST"
	( set +e; unset ProtonCSV; getAvailableProtonVersions up X )
	grep -q "^p-here;" "$PROTONCSV"
	! grep -q "p-gone" "$PROTONCSV" || false
}

# three official Protons, a GE build and optionally Experimental
newest_setup() {
	local d="$BATS_TEST_TMPDIR/common" v
	export PROTONCSV="$BATS_TEST_TMPDIR/ProtonCSV.txt"
	for v in proton-9.0-4 proton-11.0-3-x86_64 proton-10.0-4b GE-Proton11-19 "$@"; do
		mkdir -p "$d/$v"
		touch "$d/$v/proton"
	done
	touch -d '-2 min' "$d"
	for v in proton-9.0-4 proton-11.0-3-x86_64 proton-10.0-4b GE-Proton11-19 "$@"; do
		echo "$v;$d/$v/proton"
	done >"$PROTONCSV"
}

@test "Newest installed: Proton Experimental wins" {
	newest_setup experimental-11.0-20261209
	[ "$(getNewestProton)" = "experimental-11.0-20261209" ]
	[ "$(getProtPathFromCSV "$PROTNEWEST")" = "$BATS_TEST_TMPDIR/common/experimental-11.0-20261209/proton" ]
}

@test "Newest installed: else the newest official Proton, by version" {
	newest_setup
	[ "$(getNewestProton)" = "proton-11.0-3-x86_64" ]
	mapfile -t ProtonCSV <"$PROTONCSV"
	[ "$(getNOP v)" = "proton-11.0-3-x86_64" ]
}

@test "Newest installed: any Proton when there is no official one" {
	newest_setup
	sed -i '/^proton-/d' "$PROTONCSV"
	echo "GE-Proton11-9;$BATS_TEST_TMPDIR/common/GE-Proton11-19/proton" >>"$PROTONCSV"
	[ "$(getNewestProton)" = "GE-Proton11-19" ]
}

@test "Newest installed: resolved for the launch, kept in the config, a pinned version stays" {
	newest_setup
	STLGAMECFG="$BATS_TEST_TMPDIR/game.conf"
	echo "USEPROTON=\"$PROTNEWEST\"" >"$STLGAMECFG"
	ISGAME=2 USEWINE=0 EARLYUSEWINE=0 HAVEINPROTON=0 FIRSTGAMEUSEPROTON="" USEWINEDEBUGPROTON=0 STLWINEDLLOVERRIDES=""
	setNewProtVars() { echo "$1" >"$BATS_TEST_TMPDIR/path"; }
	loadCfg "$STLGAMECFG" || true
	prepareProton
	[ "$USEPROTON" = "proton-11.0-3-x86_64" ]
	[ "$(cat "$BATS_TEST_TMPDIR/path")" = "$BATS_TEST_TMPDIR/common/proton-11.0-3-x86_64/proton" ]
	grep -qx "USEPROTON=\"$PROTNEWEST\"" "$STLGAMECFG"

	USEPROTON="proton-9.0-4"
	resolveUseProton
	[ "$USEPROTON" = "proton-9.0-4" ]
}

@test "Newest installed: the default, and not touched by the official Proton update" {
	unset USEPROTON
	setDefaultCfgValues default_template || true
	[ "$USEPROTON" = "$PROTNEWEST" ]
	newest_setup
	ISGAME=2 AUTOBUMPPROTON=1
	autoBumpProton
	[ "$USEPROTON" = "$PROTNEWEST" ]
}
