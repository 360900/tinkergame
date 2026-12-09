#!/usr/bin/env bash
# Unit tests for Steam compatibility-tool registration (CompatTool).

setup() {
	load helpers
	tg_load

	PROGCMD="tinkergame"
	ONSTEAMDECK=0
	SROOT="$BATS_TEST_TMPDIR/steam"
	STEAMCOMPATOOLS="$SROOT/compatibilitytools.d"
	mkdir -p "$SROOT"
}

@test "CompatTool add: registers the tool and reports success" {
	local tool="$BATS_TEST_TMPDIR/fake/bin/tinkergame"
	mkdir -p "${tool%/*}"
	printf '#!/bin/sh\nexit 0\n' >"$tool"
	chmod +x "$tool"
	ONSTEAMDECK=1

	run CompatTool add "$tool"
	[ "$status" -eq 0 ]
	[ -f "$STEAMCOMPATOOLS/TinkerGame/$CTVDF" ]
	[ -f "$STEAMCOMPATOOLS/TinkerGame/toolmanifest.vdf" ]
	[ "$(readlink "$STEAMCOMPATOOLS/TinkerGame/$PROGCMD")" = "$(realpath "$tool")" ]
	grep -q "Proton-tg" "$STEAMCOMPATOOLS/TinkerGame/$CTVDF"
}

@test "CompatTool add: updates an existing symlink and reports success" {
	local old="$BATS_TEST_TMPDIR/old/tinkergame"
	local new="$BATS_TEST_TMPDIR/new/tinkergame"
	mkdir -p "${old%/*}" "${new%/*}"
	printf '#!/bin/sh\nexit 0\n' >"$old"
	printf '#!/bin/sh\nexit 0\n' >"$new"
	chmod +x "$old" "$new"
	ONSTEAMDECK=1

	run CompatTool add "$old"
	[ "$status" -eq 0 ]

	run CompatTool add "$new"
	[ "$status" -eq 0 ]
	[ "$(readlink "$STEAMCOMPATOOLS/TinkerGame/$PROGCMD")" = "$(realpath "$new")" ]
}

@test "CompatTool add: fails when the Steam root is missing" {
	rm -rf "$SROOT"

	run CompatTool add
	[ "$status" -ne 0 ]
}

@test "CompatTool add: fails when compatibilitytools.d cannot be created" {
	local blocked="$BATS_TEST_TMPDIR/not-a-dir"
	printf 'file\n' >"$blocked"
	STEAMCOMPATOOLS="$blocked/compatibilitytools.d"

	run CompatTool add
	[ "$status" -ne 0 ]
}

# a full copy in the compat dir, as ProtonPlus (.protonplus) or ProtonUp-Qt (VERSION.txt) installs it
managed_copy() {
	mkdir -p "$STEAMCOMPATOOLS/TinkerGame"
	printf '#!/bin/sh\nexit 0\n' >"$STEAMCOMPATOOLS/TinkerGame/$PROGCMD"
	touch "$STEAMCOMPATOOLS/TinkerGame/$1" "$STEAMCOMPATOOLS/TinkerGame/$CTVDF"
}

@test "CompatTool add: leaves a copy installed by ProtonPlus alone" {
	local tool="$BATS_TEST_TMPDIR/fake/bin/tinkergame"
	mkdir -p "${tool%/*}"
	printf '#!/bin/sh\nexit 0\n' >"$tool"
	ONSTEAMDECK=1
	managed_copy .protonplus

	run CompatTool add "$tool"
	[ "$status" -ne 0 ]
	[ ! -L "$STEAMCOMPATOOLS/TinkerGame/$PROGCMD" ]
	[[ "$output" == *"installed by ProtonPlus"* ]]

	run CompatTool add "$STEAMCOMPATOOLS/TinkerGame/$PROGCMD"
	[ "$status" -eq 0 ]
	[ ! -L "$STEAMCOMPATOOLS/TinkerGame/$PROGCMD" ]
}

@test "CompatTool del: leaves a copy installed by ProtonUp-Qt alone" {
	managed_copy VERSION.txt

	run CompatTool del
	[ "$status" -ne 0 ]
	[ -f "$STEAMCOMPATOOLS/TinkerGame/$PROGCMD" ]
	[ -f "$STEAMCOMPATOOLS/TinkerGame/VERSION.txt" ]
	[[ "$output" == *"installed by ProtonUp-Qt"* ]]
}

@test "keeps the lines ProtonPlus reads and patches" {
	grep -qF 'SYSTEMSTLCFGDIR="$PREFIX/share/${PROGNAME,,}"' "$TG_ROOT/lib/core/paths.sh"
	# it refuses releases without these
	[ -f "$TG_ROOT/data/options.def" ]
	for d in collections data eval guicfgs lang misc; do [ -d "$TG_ROOT/$d" ]; done
	# it finds the modules to check from these lines
	grep -q '^source "\$TG_LIBDIR/' "$TG_SCRIPT"
	[ -z "$(grep '^[[:space:]]*source "\$TG_LIBDIR/' "$TG_SCRIPT" | grep -v '^[[:space:]]*source "\$TG_LIBDIR/[^"]*"[[:space:]]*$')" ]
}

# prints SYSTEMSTLCFGDIR after setLocalInstall runs as $TG_ROOT/tinkergame with system data in $1 and lib/ in $2
local_install_dir() {
	bash -c 'TINKERGAME_NO_MAIN=1 source "$0"; LOGLEVEL=0 ONSTEAMDECK=0 INFLATPAK=0 SYSTEMSTLCFGDIR="$1" STLDEFGLOBALCFG=/nonexistent
		[ -z "$2" ] || TG_LIBDIR="$2"; setLocalInstall; echo "$SYSTEMSTLCFGDIR"' "$TG_ROOT/tinkergame" "$@" | tail -n1
}

@test "setLocalInstall: a copy with lib/ next to it uses its own data even with a system install" {
	[ "$(local_install_dir "$BATS_TEST_TMPDIR")" = "$(realpath "$TG_ROOT")" ]
	mkdir -p "$BATS_TEST_TMPDIR/share/lib"
	[ "$(local_install_dir "$BATS_TEST_TMPDIR" "$BATS_TEST_TMPDIR/share/lib")" = "$BATS_TEST_TMPDIR" ]
	[ "$(local_install_dir "$BATS_TEST_TMPDIR/none" "$BATS_TEST_TMPDIR/share/lib")" = "$(realpath "$TG_ROOT")" ]
}
