#!/usr/bin/env bash
# ReShade downloads and installation.

bats_require_minimum_version 1.5.0

setup() {
	load helpers
	tg_load
	source "$TG_ROOT/lang/english.txt"

	RS_DLCALLS="$BATS_TEST_TMPDIR/dl.calls"
	: > "$RS_DLCALLS"
	writelog() { :; }
	notiShow() { :; }
	D3D47DLDIR="$BATS_TEST_TMPDIR/d3d47"
	setDefaultCfgValues url
	setDefaultCfgValues global

	# records url and destination, writes the destination unless RS_DLFAIL is set
	dlCheck() {
		printf '%s -> %s\n' "$1" "$2" >> "$RS_DLCALLS"
		[ -z "${RS_DLFAIL:-}" ] || return 8
		printf 'dll' > "$2"
	}
}

@test "dld3d47: downloads the 32bit and 64bit dll straight to their cache names" {
	dld3d47 32
	dld3d47 64
	[ -s "$D3D47DLDIR/d3dcompiler_47_32.dll" ]
	[ -s "$D3D47DLDIR/d3dcompiler_47_64.dll" ]
	grep -qx "https://raw.githubusercontent.com/mozilla/fxc2/master/dll/d3dcompiler_47_32.dll -> $D3D47DLDIR/d3dcompiler_47_32.dll" "$RS_DLCALLS"
	grep -q "^https://lutris.net/files/tools/dll/d3dcompiler_47.dll -> " "$RS_DLCALLS"
}

@test "dld3d47: a cached dll is not downloaded again" {
	mkdir -p "$D3D47DLDIR"
	printf 'dll' > "$D3D47DLDIR/d3dcompiler_47_32.dll"
	dld3d47 32
	[ ! -s "$RS_DLCALLS" ]
}

@test "loadCfg: the dead dgVoodoo d3dcompiler url in url.conf is replaced by the default" {
	STLURLCFG="$BATS_TEST_TMPDIR/url.conf"
	printf '%s\n' 'DL_D3D47_32="http://dege.freeweb.hu/dgVoodoo2/bin/D3DCompiler_47.zip"' 'CP_PROTONGE="x"' > "$STLURLCFG"
	loadCfg "$STLURLCFG" X || true	# not errexit-safe
	local NEW="https://raw.githubusercontent.com/mozilla/fxc2/master/dll/d3dcompiler_47_32.dll"
	[ "$DL_D3D47_32" = "$NEW" ]
	grep -qx "DL_D3D47_32=\"$NEW\"" "$STLURLCFG"
	grep -qx 'CP_PROTONGE="x"' "$STLURLCFG"
}

@test "loadCfg: a custom 32bit d3dcompiler url is kept" {
	STLURLCFG="$BATS_TEST_TMPDIR/url.conf"
	printf '%s\n' 'DL_D3D47_32="https://example.invalid/d3dcompiler_47.dll"' > "$STLURLCFG"
	loadCfg "$STLURLCFG" X || true	# not errexit-safe
	[ "$DL_D3D47_32" = "https://example.invalid/d3dcompiler_47.dll" ]
}
