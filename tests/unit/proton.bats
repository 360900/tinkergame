#!/usr/bin/env bash
# Unit tests for getProtonInternalName (compat tool name resolution).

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

@test "needNewProton: the picked Proton is used even though yad quotes it" {
	local c="$BATS_TEST_TMPDIR/compat"
	mkdir -p "$c/p1" "$BATS_TEST_TMPDIR/shm"
	touch "$c/p1/proton"
	touch -d '-2 min' "$c"
	export PROTONCSV="$BATS_TEST_TMPDIR/shm/ProtonCSV.txt"
	# two entries: a one-line list counts as empty and gets rebuilt
	printf '%s\n' "proton-good;$c/p1/proton" "proton-other;$c/p1/proton" >"$PROTONCSV"
	export YAD="$BATS_TEST_TMPDIR/yad"
	printf '#!/bin/sh\necho "'"'"'proton-good'"'"'"\n' >"$YAD"
	chmod +x "$YAD"
	getAvailableProtonVersions() { :; }
	pollWinRes() { :; }
	createProtonList() { PROTYADLIST="proton-good"; }
	setNewProtVars() { echo "SET:$1" >"$BATS_TEST_TMPDIR/set"; }
	HAVEINPROTON=0 USEPROTON="proton-gone"
	needNewProton
	[ "$(cat "$BATS_TEST_TMPDIR/set")" = "SET:$c/p1/proton" ]
}
