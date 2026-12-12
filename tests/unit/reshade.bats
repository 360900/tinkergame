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

# --- ReShade itself ---

rs_setup() {
	RESHADESRCDIR="$BATS_TEST_TMPDIR/reshade"
	GAMEDIR="$BATS_TEST_TMPDIR/game"
	RS_YAD="$BATS_TEST_TMPDIR/yad.calls"
	RS_CFG="$BATS_TEST_TMPDIR/cfg.calls"
	mkdir -p "$GAMEDIR" "$D3D47DLDIR"
	: > "$RS_YAD"; : > "$RS_CFG"
	LOGFILE="$BATS_TEST_TMPDIR/game.log"
	AID=4000 SGNAID="Game (4000)" STLGAMECFG="$BATS_TEST_TMPDIR/4000.conf"
	USERESHADE=1 USESPECIALK=0 RSOVRD=0 RESHADE_DEPTH3D=0 RESHADEUPDATE=0 DOWNLOAD_RESHADE=1
	YAD=fakeYad WINDECO=()
	fakeYad() { printf '%s\n' "$@" >> "$RS_YAD"; }
	UNZIP=fakeUnzip
	# the setup holds both dlls
	fakeUnzip() {
		mkdir -p "$4"
		printf 'ReShade 32' > "$4/$RS_32"
		printf 'ReShade 64' > "$4/$RS_64"
	}
	StatusWindow() { "$2" "${@:4}"; }
	updateConfigEntry() { printf '%s=%s\n' "$1" "$2" >> "$RS_CFG"; }
	setShadDestDir() { SHADDESTDIR="$GAMEDIR"; }
	getReShadeExeArch() { CHARCH="$GAMEDIR/game.exe"; }
	getArch() { echo 32; }
	installd3d47dll() { printf 'd3d47' > "$2/$D3D47"; }
	removeReShadeSpecialKInstallation() { :; }
	printf 'MZ' > "$GAMEDIR/game.exe"
}

# files the downloads would leave
rs_cache() {
	mkdir -p "$RESHADESRCDIR/$RSVERS"
	printf 'ReShade 32' > "$RESHADESRCDIR/$RSVERS/$RS_32"
	printf 'ReShade 64' > "$RESHADESRCDIR/$RSVERS/$RS_64"
	printf 'dll' > "$D3D47DLDIR/$D3D47_32"
	printf 'dll' > "$D3D47DLDIR/$D3D47_64"
}

@test "dlReShade: downloads the setup with curl and unpacks it" {
	rs_setup
	dlCheck() {
		printf '%s -> %s (%s)\n' "$1" "$2" "${DLTOOL:-}" >> "$RS_DLCALLS"
		printf 'setup' > "$2"
	}
	( set +e; dlReShade; echo "$?" > "$BATS_TEST_TMPDIR/rc" )
	[ "$(cat "$BATS_TEST_TMPDIR/rc")" = 0 ]
	grep -qx "https://reshade.me/downloads/ReShade_Setup_$RSVERS.exe -> $RESHADESRCDIR/ReShade_Setup_$RSVERS.exe (curl)" "$RS_DLCALLS"
	[ -s "$RESHADESRCDIR/$RSVERS/ReShade32.dll" ]
	[ -s "$RESHADESRCDIR/$RSVERS/ReShade64.dll" ]
}

@test "dlReShade: without curl nothing is downloaded" {
	rs_setup
	command() { if [ "$2" = curl ]; then return 1; fi; builtin command "$@"; }
	( set +e; dlReShade; echo "$?" > "$BATS_TEST_TMPDIR/rc" )
	[ "$(cat "$BATS_TEST_TMPDIR/rc")" = 127 ]
	[ ! -s "$RS_DLCALLS" ]
}

@test "prepareReshadeFiles: nothing is downloaded when the files are cached" {
	rs_setup; rs_cache
	( set +e; prepareReshadeFiles; echo "$?" > "$BATS_TEST_TMPDIR/rc" )
	[ "$(cat "$BATS_TEST_TMPDIR/rc")" = 0 ]
	[ ! -s "$RS_DLCALLS" ]
	[ ! -s "$RS_YAD" ]
}

@test "prepareReshadeFiles: downloads what is missing" {
	rs_setup
	( set +e; prepareReshadeFiles; echo "$?" > "$BATS_TEST_TMPDIR/rc" )
	[ "$(cat "$BATS_TEST_TMPDIR/rc")" = 0 ]
	[ "$(wc -l < "$RS_DLCALLS")" -eq 3 ]
	[ -s "$RESHADESRCDIR/$RSVERS/ReShade32.dll" ]
	[ ! -s "$RS_YAD" ]
}

@test "prepareReshadeFiles: a failed download is reported and not retried" {
	rs_setup
	RS_DLFAIL=1
	( set +e
		prepareReshadeFiles; echo "$?" > "$BATS_TEST_TMPDIR/rc"
		wc -l < "$RS_DLCALLS" > "$BATS_TEST_TMPDIR/calls"
		prepareReshadeFiles; echo "$?" >> "$BATS_TEST_TMPDIR/rc"
		wc -l < "$RS_DLCALLS" >> "$BATS_TEST_TMPDIR/calls" )
	[ "$(tr '\n' ' ' < "$BATS_TEST_TMPDIR/rc")" = "1 1 " ]
	[ "$(sort -u "$BATS_TEST_TMPDIR/calls" | wc -l)" -eq 1 ]
	grep -q "could not be downloaded from https://reshade.me/downloads. Details are in $LOGFILE" "$RS_YAD"
}

@test "prepareReshadeFiles: says that curl is missing" {
	rs_setup
	command() { if [ "$2" = curl ]; then return 1; fi; builtin command "$@"; }
	( set +e; prepareReshadeFiles; echo "$?" > "$BATS_TEST_TMPDIR/rc" )
	[ "$(cat "$BATS_TEST_TMPDIR/rc")" = 1 ]
	grep -q "needs 'curl'" "$RS_YAD"
}

@test "getPeGfxApi: names the newest graphics API a file mentions" {
	local F="$BATS_TEST_TMPDIR/pe"
	printf 'xx\0d3d9.dll\0yy' > "$F";              [ "$(getPeGfxApi "$F")" = "d3d9.dll" ]
	printf 'xx\0D3DX9_43.dll\0yy' > "$F";          [ "$(getPeGfxApi "$F")" = "d3d9.dll" ]
	printf 'xx\0d3d9.dll\0D3D11.DLL\0yy' > "$F";   [ "$(getPeGfxApi "$F")" = "dxgi.dll" ]
	printf 'xx\0d3d9.dll\0dxgi.dll\0yy' > "$F";    [ "$(getPeGfxApi "$F")" = "dxgi.dll" ]
	printf 'xx\0d3d12.dll\0yy' > "$F";             [ "$(getPeGfxApi "$F")" = "dxgi.dll" ]
	printf 'xx\0OPENGL32.dll\0yy' > "$F";          [ "$(getPeGfxApi "$F")" = "opengl32.dll" ]
	printf 'xx\0kernel32.dll\0yy' > "$F";          [ -z "$(getPeGfxApi "$F")" ]
	[ -z "$(getPeGfxApi "$BATS_TEST_TMPDIR/missing")" ]
}

@test "getGameGfxApis: the exe decides" {
	rs_setup
	printf 'MZ\0d3d9.dll\0' > "$GAMEDIR/game.exe"
	printf 'MZ\0d3d11.dll\0' > "$GAMEDIR/engine.dll"
	[ "$(getGameGfxApis "$GAMEDIR/game.exe")" = "d3d9.dll" ]
}

@test "getGameGfxApis: a silent exe leaves it to its libraries, middleware aside" {
	rs_setup
	mkdir -p "$GAMEDIR/bin"
	printf 'MZ\0d3d9.dll\0' > "$GAMEDIR/bin/shaderapidx9.dll"
	printf 'MZ\0dxgi.dll\0' > "$GAMEDIR/bin/libGLESv2.dll"
	printf 'MZ\0d3d11.dll\0' > "$GAMEDIR/bin/libcef.dll"
	printf 'MZ\0d3d11.dll\0' > "$GAMEDIR/bin/d3dcompiler_43.dll"
	printf 'MZ\0d3d11.dll\0' > "$GAMEDIR/dxgi.dll"
	[ "$(getGameGfxApis "$GAMEDIR/game.exe")" = "d3d9.dll" ]
}

@test "getGameGfxApis: reports every API when the libraries disagree, none when they are silent" {
	rs_setup
	[ -z "$(getGameGfxApis "$GAMEDIR/game.exe")" ]
	printf 'MZ\0d3d9.dll\0' > "$GAMEDIR/render9.dll"
	printf 'MZ\0d3d11.dll\0' > "$GAMEDIR/render11.dll"
	[ "$(getGameGfxApis "$GAMEDIR/game.exe" | tr '\n' ' ')" = "d3d9.dll dxgi.dll " ]
}

# runs setReShadeDllName for RESHADEDLLNAME $1, prints status and name
rs_name() {
	( set +e
		RESHADEDLLNAME="$1" INSTDESTDIR="$GAMEDIR" CHARCH="$GAMEDIR/game.exe"
		setReShadeDllName; echo "$? $RESHADEDLLNAME" )
}

@test "setReShadeDllName: auto becomes the detected name and is saved" {
	rs_setup
	printf 'MZ\0d3d9.dll\0' > "$GAMEDIR/game.exe"
	[ "$(rs_name auto)" = "0 d3d9.dll" ]
	grep -qx "RESHADEDLLNAME=d3d9.dll" "$RS_CFG"
}

@test "setReShadeDllName: a chosen name is kept" {
	rs_setup
	printf 'MZ\0d3d9.dll\0' > "$GAMEDIR/game.exe"
	[ "$(rs_name opengl32.dll)" = "0 opengl32.dll" ]
	[ ! -s "$RS_CFG" ]
}

@test "setReShadeDllName: the former default dxgi.dll is detected again until ReShade is installed under it" {
	rs_setup
	printf 'MZ\0d3d9.dll\0' > "$GAMEDIR/game.exe"
	echo "dxgi.dll" > "$GAMEDIR/ReShade.txt"
	[ "$(rs_name dxgi.dll)" = "0 d3d9.dll" ]
	printf 'ReShade' > "$GAMEDIR/dxgi.dll"
	[ "$(rs_name dxgi.dll)" = "0 dxgi.dll" ]
	# switched off
	mv "$GAMEDIR/dxgi.dll" "$GAMEDIR/dxgi.dll_off"
	mv "$GAMEDIR/ReShade.txt" "$GAMEDIR/ReShade.txt_off"
	[ "$(rs_name dxgi.dll)" = "0 dxgi.dll" ]
}

@test "setReShadeDllName: asks when the files don't tell, the newest API preselected" {
	rs_setup
	askReShadeApi() { echo "$1" > "$BATS_TEST_TMPDIR/asked"; echo "opengl32.dll"; }
	[ "$(rs_name auto)" = "0 opengl32.dll" ]
	[ -z "$(cat "$BATS_TEST_TMPDIR/asked")" ]
	printf 'MZ\0d3d9.dll\0' > "$GAMEDIR/render9.dll"
	printf 'MZ\0d3d11.dll\0' > "$GAMEDIR/render11.dll"
	[ "$(rs_name auto)" = "0 opengl32.dll" ]
	[ "$(cat "$BATS_TEST_TMPDIR/asked")" = "dxgi.dll" ]
}

@test "setReShadeDllName: a dismissed question fails without saving" {
	rs_setup
	askReShadeApi() { return 1; }
	[ "$(rs_name auto)" = "1 auto" ]
	[ ! -s "$RS_CFG" ]
}

@test "askReShadeApi: offers the three APIs with the given one preselected" {
	rs_setup
	( set +e; askReShadeApi "d3d9.dll" )
	[ "$(grep -A2 -x TRUE "$RS_YAD" | tr '\n' ' ')" = "TRUE d3d9.dll DirectX 9 " ]
	[ "$(grep -cx FALSE "$RS_YAD")" -eq 2 ]
	grep -q "appid=4000" "$RS_YAD"
}

@test "installReshade: installs the dll of the game's architecture under the detected name" {
	rs_setup; rs_cache
	printf 'MZ\0d3d9.dll\0' > "$GAMEDIR/game.exe"
	( set +e; RESHADEDLLNAME=auto; installReshade; echo "$USERESHADE" > "$BATS_TEST_TMPDIR/out" )
	[ "$(cat "$GAMEDIR/d3d9.dll")" = "ReShade 32" ]
	[ "$(cat "$GAMEDIR/ReShade.txt")" = "d3d9.dll" ]
	[ -f "$GAMEDIR/d3dcompiler_47.dll" ]
	[ "$(cat "$BATS_TEST_TMPDIR/out")" = "1" ]
}

@test "installReshade: a failed download installs and tracks nothing" {
	rs_setup
	RS_DLFAIL=1
	( set +e; RESHADEDLLNAME=auto; installReshade; echo "$USERESHADE" > "$BATS_TEST_TMPDIR/out" )
	[ "$(cat "$BATS_TEST_TMPDIR/out")" = 0 ]
	[ "$(ls "$GAMEDIR")" = "game.exe" ]
}

@test "installReshade: a dismissed API question skips ReShade for this launch" {
	rs_setup; rs_cache
	askReShadeApi() { return 1; }
	( set +e; RESHADEDLLNAME=auto; installReshade; echo "$USERESHADE" > "$BATS_TEST_TMPDIR/out" )
	[ "$(cat "$BATS_TEST_TMPDIR/out")" = 0 ]
	[ "$(ls "$GAMEDIR")" = "game.exe" ]
}

@test "installReshade: removes ReShade under a name that is no longer used, but no foreign dll" {
	rs_setup; rs_cache
	printf 'ReShade old' > "$GAMEDIR/dxgi.dll"
	printf 'game file' > "$GAMEDIR/opengl32.dll"
	printf '%s\n' dxgi.dll opengl32.dll > "$GAMEDIR/ReShade.txt"
	( set +e; RESHADEDLLNAME=d3d9.dll; installReshade )
	[ ! -e "$GAMEDIR/dxgi.dll" ]
	[ "$(cat "$GAMEDIR/opengl32.dll")" = "game file" ]
	[ "$(cat "$GAMEDIR/ReShade.txt")" = "d3d9.dll" ]
}

@test "installReshade: names without an extension get one, in the config too" {
	rs_setup; rs_cache
	( set +e; RESHADEDLLNAME="d3d9,opengl32"; installReshade )
	[ "$(cat "$GAMEDIR/ReShade.txt" | tr '\n' ' ')" = "d3d9.dll opengl32.dll " ]
	grep -qx "RESHADEDLLNAME=d3d9.dll,opengl32.dll" "$RS_CFG"
}

@test "installReshade: as the plugin of SpecialK it asks for no name and keeps 'auto'" {
	rs_setup; rs_cache
	USESPECIALK=1 USERESHSPEKPLUGIN=1
	askReShadeApi() { echo asked >> "$RS_YAD"; return 1; }
	( set +e; RESHADEDLLNAME=auto; installReshade; echo "$USERESHADE" > "$BATS_TEST_TMPDIR/out" )
	[ "$(cat "$BATS_TEST_TMPDIR/out")" = 1 ]
	[ ! -s "$RS_YAD" ]
	grep -qx "RESHADEDLLNAME=auto" "$RS_CFG"
	[ ! -e "$GAMEDIR/ReShade.txt" ]
}

@test "prepareReshadeFiles: no dialog for missing files when the download is turned off" {
	rs_setup
	DOWNLOAD_RESHADE=0
	( set +e; prepareReshadeFiles; echo "$?" > "$BATS_TEST_TMPDIR/rc" )
	[ "$(cat "$BATS_TEST_TMPDIR/rc")" = 1 ]
	[ ! -s "$RS_YAD" ]
	[ ! -s "$RS_DLCALLS" ]
}
