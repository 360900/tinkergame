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

@test "loadCfg: the former default ReShade version follows the default, a chosen one is kept" {
	STLDEFGLOBALCFG="$BATS_TEST_TMPDIR/global.conf"
	printf '%s\n' 'RSVERS="6.6.2"' 'YADTHEME="x"' > "$STLDEFGLOBALCFG"
	unset RSVERS
	loadCfg "$STLDEFGLOBALCFG" X || true	# not errexit-safe
	[ "$RSVERS" = "6.8.0" ]
	grep -qx 'RSVERS="6.8.0"' "$STLDEFGLOBALCFG"
	grep -qx 'YADTHEME="x"' "$STLDEFGLOBALCFG"
	printf '%s\n' 'RSVERS="6.7.3"' > "$STLDEFGLOBALCFG"
	unset RSVERS
	loadCfg "$STLDEFGLOBALCFG" X || true
	[ "$RSVERS" = "6.7.3" ]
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
	( set +e; RESHADEDLLNAME=auto; installReshade; echo "$USERESHADE ${RSFRESH:-}" > "$BATS_TEST_TMPDIR/out" )
	[ "$(cat "$GAMEDIR/d3d9.dll")" = "ReShade 32" ]
	[ "$(cat "$GAMEDIR/ReShade.txt")" = "d3d9.dll" ]
	[ -f "$GAMEDIR/d3dcompiler_47.dll" ]
	[ "$(cat "$BATS_TEST_TMPDIR/out")" = "1 1" ]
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

@test "installReshade: switching ReShade back on is no new installation" {
	rs_setup; rs_cache
	printf 'ReShade 32' > "$GAMEDIR/d3d9.dll_off"
	echo "d3d9.dll" > "$GAMEDIR/ReShade.txt_off"
	( set +e; RESHADEDLLNAME=d3d9.dll; installReshade; echo "${RSFRESH:-no}" > "$BATS_TEST_TMPDIR/out" )
	[ "$(cat "$BATS_TEST_TMPDIR/out")" = "no" ]
}

# --- shaders ---

sh_setup() {
	rs_setup
	STLSHADDIR="$BATS_TEST_TMPDIR/shaders"
	SHADREPOLIST="$STLSHADDIR/repolist.txt"
	SHADERREPOBLOCKLIST="$STLSHADDIR/repoblocklist.txt"
	SHADLOG="$BATS_TEST_TMPDIR/shader.log"
	SH_CALLS="$BATS_TEST_TMPDIR/shader.calls"
	DLSHADER=1
	mkdir -p "$STLSHADDIR"
	: > "$SH_CALLS"
	printf '%s\n' \
		'"https://example.invalid/reshade-shaders";reshade-shaders;crosire;Utility effects' \
		'"https://example.invalid/SweetFX";SweetFX;CeeJay.dk;Sharpening <SMAA> & more' \
		'"https://example.invalid/qUINT";qUINT;Marty;MXAO; Lightroom' \
		'"https://example.invalid/prod80";prod80;prod80;Color effects' > "$SHADREPOLIST"
	echo "prod80" > "$SHADERREPOBLOCKLIST"
	createShaderRepoList() { :; }
	gitUpdate() { echo "clone ${1##*/} ${*:2}" >> "$SH_CALLS"; mkdir -p "$1/Shaders"; : > "$1/Shaders/${1##*/}.fx"; }
	statusProgress() { echo "progress $1 $2" >> "$SH_CALLS"; }
	fixShowGnAid() { :; }
	pollWinRes() { GEOM="--geometry=1x1"; }
	setShaderDest() { SHADDESTDIR="$GAMEDIR"; }
	spanFont() { echo "$1"; }
}

@test "gitUpdate: clones with the given options and pulls what is cloned" {
	rs_setup
	GIT=fakeGit ONSTEAMDECK=0
	local REPO="$BATS_TEST_TMPDIR/repo"
	fakeGit() { printf '%s\n' "$*" >> "$BATS_TEST_TMPDIR/git.calls"; }
	( set +e; gitUpdate "$REPO" https://example.invalid/r --depth=1 )
	mkdir -p "$REPO/.git"
	( set +e; gitUpdate "$REPO" https://example.invalid/r --depth=1 )
	[ "$(cat "$BATS_TEST_TMPDIR/git.calls")" = "clone --depth=1 https://example.invalid/r $REPO
--work-tree=$REPO --git-dir=$REPO/.git pull --ff-only" ]
}

@test "dlShaders: fetches the named repositories and counts them" {
	sh_setup
	( set +e; dlShaders reshade-shaders sweetfx )
	[ "$(cat "$SH_CALLS")" = "progress 0 1 of 2: reshade-shaders
clone reshade-shaders https://example.invalid/reshade-shaders --depth=1
progress 50 2 of 2: sweetfx
clone sweetfx https://example.invalid/SweetFX --depth=1" ]
}

@test "dlShaders: a single repository leaves the moving bar alone" {
	sh_setup
	( set +e; dlShaders quint; dlShaders nosuchrepo )
	[ "$(cat "$SH_CALLS")" = "clone quint https://example.invalid/qUINT --depth=1" ]
}

@test "dlShaders: without names it fetches everything that is not blocked" {
	sh_setup
	( set +e; dlShaders )
	[ "$(grep -c ^clone "$SH_CALLS")" -eq 3 ]
	run ! grep -q prod80 "$SH_CALLS"
	grep -q "progress 66 3 of 3: qUINT" "$SH_CALLS"
}

@test "dlShaders: DLSHADER=0 fetches nothing unasked, list prints all names" {
	sh_setup
	DLSHADER=0
	( set +e; dlShaders )
	[ ! -s "$SH_CALLS" ]
	[ "$(dlShaders list | tr '\n' ' ')" = '"prod80" "quint" "reshade-shaders" "sweetfx" ' ]
}

@test "createShaderRepoList: the standard repositories are listed even when the wiki list can't be fetched" {
	sh_setup
	unset -f createShaderRepoList
	source "$TG_ROOT/lib/launch/reshade.sh"
	rm "$SHADREPOLIST"
	JQ=false WGET=false GLOBALMISCDIR="$TG_ROOT/misc"
	( set +e; createShaderRepoList; createShaderRepoList )
	[ "$(cut -d ';' -f1,2 "$SHADREPOLIST")" = '"https://github.com/CeeJayDK/SweetFX";SweetFX
"https://github.com/crosire/reshade-shaders";reshade-shaders' ]
}

@test "applyGameShaders: sends no notification per repository" {
	sh_setup
	RSDSTE="$GAMEDIR/reshade-shaders/enabled"
	notiShow() { [ "$USENOTIFIER" -eq 0 ] || echo "notify $1" >> "$SH_CALLS"; }
	USENOTIFIER=1
	( set +e; applyGameShaders reshade-shaders sweetfx; applyGameShaders reshade-shaders )
	run ! grep -q ^notify "$SH_CALLS"
	[ "$(sh_enabled)" = "reshade-shaders " ]
}

@test "gameShaderChoice: explains the three choices, the given one preselected" {
	sh_setup
	( set +e; gameShaderChoice all )
	grep -q "<b>Standard effects</b>" "$RS_YAD"
	grep -q "All 3 collections" "$RS_YAD"
	[ "$(grep -A1 -x TRUE "$RS_YAD" | tail -n1)" = "all" ]
}

@test "gameShaderList: says what each repository does, the standard ones first, the game's ones checked, blocked ones left out" {
	sh_setup
	RSDSTE="$GAMEDIR/reshade-shaders/enabled"
	mkdir -p "$RSDSTE"; : > "$RSDSTE/quint"
	printf '%s\n' '"https://example.invalid/a";AstrayFX;Blue;Smart &amp; sharp' >> "$SHADREPOLIST"
	fakeYad() { cat > "$BATS_TEST_TMPDIR/rows"; }
	( set +e; gameShaderList )
	local DIM="<span fgalpha='60%'>"
	[ "$(cat "$BATS_TEST_TMPDIR/rows")" = "TRUE
reshade-shaders
<b>reshade-shaders</b>  ${DIM}crosire</span>&#10;${DIM}Utility effects</span>
FALSE
SweetFX
<b>SweetFX</b>  ${DIM}CeeJay.dk</span>&#10;${DIM}Sharpening &lt;SMAA&gt; &amp; more</span>
FALSE
AstrayFX
<b>AstrayFX</b>  ${DIM}Blue</span>&#10;${DIM}Smart &amp; sharp</span>
TRUE
qUINT
<b>qUINT</b>  ${DIM}Marty</span>&#10;${DIM}MXAO; Lightroom</span>" ]
}

@test "gameShaderPreset: matches what the game has" {
	sh_setup
	RSDSTE="$GAMEDIR/reshade-shaders/enabled"
	mkdir -p "$RSDSTE"
	[ "$(gameShaderPreset)" = "standard" ]
	: > "$RSDSTE/reshade-shaders"; : > "$RSDSTE/sweetfx"
	[ "$(gameShaderPreset)" = "standard" ]
	: > "$RSDSTE/quint"
	[ "$(gameShaderPreset)" = "all" ]
	echo "quint" >> "$SHADERREPOBLOCKLIST"; sed -i '/prod80/d' "$SHADERREPOBLOCKLIST"
	: > "$RSDSTE/prod80"; rm "$RSDSTE/quint"
	[ "$(gameShaderPreset)" = "all" ]
}

# runs GameShaderDialog with the answers of the choice ($1...) and of the list (SH_LIST)
sh_dialog() {
	printf '%s\n' "$@" > "$BATS_TEST_TMPDIR/answers"
	gameShaderChoice() {
		local A
		A="$(head -n1 "$BATS_TEST_TMPDIR/answers")"
		sed -i 1d "$BATS_TEST_TMPDIR/answers"
		echo "choice $1" >> "$SH_CALLS"
		[ -n "$A" ] && echo "$A"
	}
	gameShaderList() { echo "list" >> "$SH_CALLS"; [ -n "${SH_LIST:-}" ] && printf '%s\n' $SH_LIST; }
	( set +e; GameShaderDialog "$GAMEDIR" )
}

sh_enabled() { ls "$GAMEDIR/reshade-shaders/enabled" | tr '\n' ' '; }

@test "GameShaderDialog: standard effects fetches and enables the installer defaults" {
	sh_setup
	sh_dialog standard
	[ "$(grep -c ^clone "$SH_CALLS")" -eq 2 ]
	[ "$(sh_enabled)" = "reshade-shaders sweetfx " ]
	[ -L "$GAMEDIR/reshade-shaders/Shaders/sweetfx.fx" ]
}

@test "GameShaderDialog: everything enables all repositories that are not blocked" {
	sh_setup
	sh_dialog all
	[ "$(sh_enabled)" = "quint reshade-shaders sweetfx " ]
}

@test "GameShaderDialog: the list enables its picks with the standard repository and disables the rest" {
	sh_setup
	sh_dialog standard
	SH_LIST="qUINT"
	sh_dialog custom
	[ "$(sh_enabled)" = "quint reshade-shaders " ]
	[ ! -e "$GAMEDIR/reshade-shaders/Shaders/sweetfx.fx" ]
	grep -qx "choice standard" "$SH_CALLS"
}

@test "GameShaderDialog: an emptied list disables everything" {
	sh_setup
	sh_dialog standard
	: > "$SH_CALLS"
	gameShaderChoice() { echo custom; }
	gameShaderList() { echo; }
	( set +e; GameShaderDialog "$GAMEDIR" )
	[ -z "$(sh_enabled)" ]
	run ! grep -q ^clone "$SH_CALLS"
}

@test "GameShaderDialog: back in the list returns to the choice, cancel there changes nothing" {
	sh_setup
	sh_dialog custom ""
	[ "$(grep -c ^choice "$SH_CALLS")" -eq 2 ]
	[ "$(grep -c ^list "$SH_CALLS")" -eq 1 ]
	run ! grep -q ^clone "$SH_CALLS"
	[ -z "$(sh_enabled)" ]
}

@test "chooseShaders: offers the effects with a new ReShade installation only" {
	sh_setup
	GameShaderDialog() { echo "dialog" >> "$SH_CALLS"; }
	CHOOSESHADERS=0 INSTDESTDIR="$GAMEDIR"
	( set +e; chooseShaders; RSFRESH=1; chooseShaders )
	[ "$(grep -c dialog "$SH_CALLS")" -eq 1 ]
	mkdir -p "$GAMEDIR/reshade-shaders/enabled"; : > "$GAMEDIR/reshade-shaders/enabled/sweetfx"
	( set +e; RSFRESH=1; chooseShaders; USERESHADE=0; chooseShaders )
	[ "$(grep -c dialog "$SH_CALLS")" -eq 1 ]
	( set +e; CHOOSESHADERS=1; chooseShaders )
	[ "$(grep -c dialog "$SH_CALLS")" -eq 2 ]
}

@test "chooseShaders: downloads again the enabled repositories missing from the download folder" {
	sh_setup
	CHOOSESHADERS=0 INSTDESTDIR="$GAMEDIR"
	StatusWindow() { "$2" "${@:4}"; }
	( set +e; dlShaders reshade-shaders sweetfx )
	mkdir -p "$GAMEDIR/reshade-shaders/enabled"
	: > "$GAMEDIR/reshade-shaders/enabled/reshade-shaders"; : > "$GAMEDIR/reshade-shaders/enabled/sweetfx"
	rm -rf "$STLSHADDIR/sweetfx"
	: > "$SH_CALLS"
	( set +e; chooseShaders )
	[ "$(grep ^clone "$SH_CALLS")" = "clone sweetfx https://example.invalid/SweetFX --depth=1" ]
	: > "$SH_CALLS"
	( set +e; chooseShaders; DLSHADER=0; rm -rf "$STLSHADDIR/sweetfx"; chooseShaders )
	run ! grep -q ^clone "$SH_CALLS"
}
