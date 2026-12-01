#!/usr/bin/env bash
# MAKO frame generation: the per-game profile and launcher config TinkerGame writes,
# and installing and updating the standalone MAKO Renderer.

bats_require_minimum_version 1.5.0

setup() {
	load helpers
	tg_load

	AID=12345 GN="Test Game"
	STLGAMECFG="$BATS_TEST_TMPDIR/12345.conf"
	export XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/xdg"
	# shellcheck disable=SC2046
	unset $(tgSchemaKeys default_template | grep '^MAKO') MAKOAUTOUPDATE USEZINK MAKO_CONFIG MAKO_PROFILE MAKO_LAUNCH_CONFIG
	setDefaultCfgValues default_template
	setDefaultCfgValues url
	USEMAKO=1

	XRANDR="$BATS_TEST_TMPDIR/stubbin/xrandr"
	stub_xrandr "HDMI-1 connected 1920x1080+0+0
   1920x1080     60.00*+
DP-1 connected primary 2560x1440+1920+0
   2560x1440    143.97*+  59.95"

	NOTIFIED=""
	notiShow() { NOTIFIED+="$1"$'\n'; }
}

stub_xrandr() {
	printf '#!/bin/sh\ncat <<"EOF"\nScreen 0: minimum 320 x 200\n%s\nEOF\n' "$1" >"$XRANDR"
	chmod +x "$XRANDR"
}

# value of TOML key $1 in the written profile
toml() {
	sed -n "s/^$1 = //p" "$MAKODIR/12345.toml"
}

write_cfg() {
	makoWriteConfig "$MAKODIR/12345.toml" "$MAKODIR/12345-launcher.conf"
}

# a release archive like MAKO's, whose installer puts a launcher into the prefix
fake_release() {
	local VER="$1" REL="$BATS_TEST_TMPDIR/rel/MAKO-Renderer-v$1-linux"
	mkdir -p "$REL"
	cat >"$REL/Install MAKO Renderer" <<EOF
#!/bin/sh
[ "\$1" = "--install" ] && [ "\$MAKO_INSTALLER_ASSUME_YES" = 1 ] && [ "\$MAKO_INSTALLER_NO_LAUNCH" = 1 ] || exit 3
mkdir -p "\$MAKO_INSTALL_PREFIX/bin" "\$MAKO_INSTALL_PREFIX/share/mako-render"
printf '#!/bin/sh\nexec "\$@"\n' > "\$MAKO_INSTALL_PREFIX/bin/mako-launch"
chmod +x "\$MAKO_INSTALL_PREFIX/bin/mako-launch"
echo '{"owner": "standalone", "version": "$VER"}' > "\$MAKO_INSTALL_PREFIX/share/mako-render/active-renderer.json"
EOF
	chmod +x "$REL/Install MAKO Renderer"
	tar -cJf "$BATS_TEST_TMPDIR/rel/MAKO-Renderer-v$VER-linux.tar.xz" -C "$REL" .
}

# GitHub's release list: a newer Decky plugin release and a prerelease before the Renderer release
stub_github() {
	local VER="$1" SUM="${2-}"
	[ -n "$SUM" ] || SUM="$(sha256sum "$BATS_TEST_TMPDIR/rel/MAKO-Renderer-v$VER-linux.tar.xz" | cut -d ' ' -f1)"
	cat >"$BATS_TEST_TMPDIR/releases.json" <<EOF
[
 {"tag_name": "decky-v2.0.0", "draft": false, "prerelease": false, "assets": [{"name": "MAKO-Decky.zip", "browser_download_url": "https://example.invalid/decky.zip"}]},
 {"tag_name": "render-v9.9.9", "draft": false, "prerelease": true, "assets": [{"name": "MAKO-Renderer-v9.9.9-linux.tar.xz", "browser_download_url": "https://example.invalid/pre.tar.xz"}]},
 {"tag_name": "render-v$VER", "draft": false, "prerelease": false, "assets": [
  {"name": "MAKO-Renderer-v$VER-linux.tar.xz.sig", "browser_download_url": "https://example.invalid/sig"},
  {"name": "MAKO-Renderer-v$VER-linux.tar.xz", "digest": "sha256:$SUM", "browser_download_url": "https://example.invalid/MAKO-Renderer-v$VER-linux.tar.xz"}]}
]
EOF
	WGET="$BATS_TEST_TMPDIR/stubbin/wget"
	export WGETLOG="$BATS_TEST_TMPDIR/wget.log" STUBDIR="$BATS_TEST_TMPDIR"
	cat >"$WGET" <<'EOF'
#!/bin/sh
URL="" OUT=""
while [ $# -gt 0 ]; do
	case "$1" in
		-O) OUT="$2"; shift ;;
		-*) ;;
		*) URL="$1" ;;
	esac
	shift
done
echo "$URL" >>"$WGETLOG"
case "$URL" in
	*/releases\?*) SRC="$STUBDIR/releases.json" ;;
	*.tar.xz) SRC="$STUBDIR/rel/${URL##*/}" ;;
	*) exit 8 ;;
esac
if [ "$OUT" = "-" ]; then cat "$SRC"; else cp "$SRC" "$OUT"; fi
EOF
	chmod +x "$WGET"
}

@test "makoWriteConfig: Lossless Scaling-like defaults" {
	write_cfg
	[ "$(toml frame_generation_enabled)" = "true" ]
	[ "$(toml multiplier)" = "2" ]
	[ "$(toml adaptive)" = "false" ]
	# 144 Hz primary display: the game is capped at half of it for even pacing
	[ "$(toml base_fps_cap)" = "72" ]
	[ "$(toml target_fps)" = "144" ]
	[ "$(toml frame_generation_model)" = "'mako-fg'" ]
	[ "$(toml mako_fg_mode)" = "'balanced'" ]
	[ "$(toml flow_scale)" = "0.80" ]
	[ "$(toml scaling_enabled)" = "false" ]
	[ "$(toml scaling_factor)" = "1.5" ]
	[ "$(toml overlay)" = "false" ]
	grep -qx "name = \"$MAKOPROFILE\"" "$MAKODIR/12345.toml"
	[ ! -e "$MAKODIR/12345.toml.tmp" ]
	if command -v python3 >/dev/null; then
		python3 -I -c 'import sys, tomllib; tomllib.load(open(sys.argv[1], "rb"))' "$MAKODIR/12345.toml"
	fi
}

@test "makoWriteConfig: adaptive mode targets the refresh rate" {
	MAKOFG="adaptive" MAKOMAXMULT=4
	write_cfg
	[ "$(toml adaptive)" = "true" ]
	[ "$(toml adaptive_target_refresh_rate)" = "true" ]
	[ "$(toml target_fps)" = "144" ]
	[ "$(toml adaptive_max_multiplier)" = "4" ]
	# auto caps only a fixed multiplier
	[ "$(toml base_fps_cap)" = "0" ]

	MAKOTARGET=90 MAKOFPSCAP=45
	write_cfg
	[ "$(toml adaptive_target_refresh_rate)" = "false" ]
	[ "$(toml target_fps)" = "90" ]
	[ "$(toml base_fps_cap)" = "45" ]
}

@test "makoWriteConfig: values outside MAKO's limits fall back to defaults" {
	MAKOMULT=9 MAKOTARGET=5 MAKOMAXMULT=1 MAKOFPSCAP=abc MAKOFLOW=300 MAKOSHARP=-1
	MAKOFG=bogus MAKOMODEL=bogus MAKOQUALITY=bogus MAKOSCALE=bogus MAKOHEADROOM=7 MAKOSCALEFACTOR=3
	stub_xrandr ""
	write_cfg
	[ "$(toml multiplier)" = "2" ]
	[ "$(toml target_fps)" = "60" ]
	[ "$(toml adaptive_max_multiplier)" = "3" ]
	[ "$(toml base_fps_cap)" = "0" ]
	[ "$(toml flow_scale)" = "0.80" ]
	[ "$(toml scaling_sharpness)" = "0.80" ]
	[ "$(toml frame_generation_enabled)" = "true" ]
	[ "$(toml frame_generation_model)" = "'mako-fg'" ]
	[ "$(toml mako_fg_mode)" = "'balanced'" ]
	[ "$(toml scaling_enabled)" = "false" ]
	[ "$(toml gpu_headroom_percent)" = "0" ]
	[ "$(toml scaling_factor)" = "1.5" ]
}

@test "makoWriteConfig: scale factors are TOML floats in any locale" {
	MAKOSCALEFACTOR="1,75"; write_cfg; [ "$(toml scaling_factor)" = "1.75" ]
	MAKOSCALEFACTOR="2"; write_cfg; [ "$(toml scaling_factor)" = "2.0" ]
	MAKOSCALEFACTOR="1.33"; write_cfg; [ "$(toml scaling_factor)" = "1.33" ]
	MAKOSCALEFACTOR="2.5"; write_cfg; [ "$(toml scaling_factor)" = "1.5" ]
}

@test "makoWriteConfig: upscaling only, and the Lossless Scaling models" {
	MAKOFG=off MAKOSCALE=ls1 MAKOSHARP=35 MAKOSUPERSAMPLE=1
	write_cfg
	[ "$(toml frame_generation_provisioned)" = "false" ]
	[ "$(toml frame_generation_enabled)" = "false" ]
	[ "$(toml scaling_enabled)" = "true" ]
	[ "$(toml scaling_method)" = "'ls1'" ]
	[ "$(toml scaling_sharpness)" = "0.35" ]
	[ "$(toml scaling_supersampling)" = "true" ]

	MAKOFG=fixed MAKOMODEL=lsfg-performance MAKOFLOW=100
	write_cfg
	[ "$(toml frame_generation_model)" = "'lossless-scaling'" ]
	[ "$(toml performance_mode)" = "true" ]
	[ "$(toml flow_scale)" = "1.00" ]
	MAKOMODEL=lsfg
	write_cfg
	[ "$(toml performance_mode)" = "false" ]
}

@test "makoRefreshRate: primary display first, else the first active one" {
	[ "$(makoRefreshRate)" = "144" ]
	stub_xrandr "HDMI-1 connected 1920x1080+0+0
   1920x1080     59.94*+  50.00
DP-1 connected 2560x1440+1920+0
   2560x1440    165.00*+"
	[ "$(makoRefreshRate)" = "60" ]
	stub_xrandr "DP-2 disconnected"
	[ -z "$(makoRefreshRate)" ]
}

@test "makoWriteConfig: launcher config keeps the user's other settings" {
	mkdir -p "$XDG_CONFIG_HOME/mako-render"
	printf 'version=1\nforce_alsa_audio=1\ndisable_steam_overlay=0\n' >"$XDG_CONFIG_HOME/mako-render/launcher.conf"
	MAKOHDR=1 USEZINK=1
	write_cfg
	local L="$MAKODIR/12345-launcher.conf"
	grep -qx 'force_alsa_audio=1' "$L"
	[ "$(grep -c '^version=' "$L")" -eq 1 ]
	[ "$(grep '^disable_steam_overlay=' "$L")" = "disable_steam_overlay=1" ]
	grep -qx 'disable_hdr_exposure=0' "$L"
	grep -qx 'enable_zink=1' "$L"
}

@test "setMakoCmd: points mako-launch at the game's profile" {
	mkdir -p "$MAKOUSERDIR/bin"
	printf '#!/bin/sh\nexec "$@"\n' >"$MAKOUSERDIR/bin/$MAKOLAUNCH"
	chmod +x "$MAKOUSERDIR/bin/$MAKOLAUNCH"
	makoUpdate() { return 1; }
	setMakoCmd
	[ "$MAKOC" = "$MAKOUSERDIR/bin/$MAKOLAUNCH" ]
	[ "$MAKO_CONFIG" = "$MAKODIR/12345.toml" ]
	[ "$MAKO_PROFILE" = "$MAKOPROFILE" ]
	[ "$MAKO_LAUNCH_CONFIG" = "$MAKODIR/12345-launcher.conf" ]
	[ -s "$MAKO_CONFIG" ]
	[ -s "$MAKO_LAUNCH_CONFIG" ]
}

@test "setMakoCmd: off does nothing" {
	USEMAKO=0
	makoInstall() { echo called >"$BATS_TEST_TMPDIR/installed"; }
	setMakoCmd
	[ -z "$MAKOC" ]
	[ ! -e "$BATS_TEST_TMPDIR/installed" ]
	[ ! -e "$MAKODIR/12345.toml" ]
}

@test "setMakoCmd: installs MAKO Renderer on first use" {
	MAKOLAUNCH="mako-launch-test-$BATS_TEST_NUMBER"
	makoSupported() { true; }
	makoInstall() {
		mkdir -p "$MAKOUSERDIR/bin"
		printf '#!/bin/sh\n' >"$MAKOUSERDIR/bin/$MAKOLAUNCH"
		chmod +x "$MAKOUSERDIR/bin/$MAKOLAUNCH"
	}
	setMakoCmd
	[ "$MAKOC" = "$MAKOUSERDIR/bin/$MAKOLAUNCH" ]
	[ "$USEMAKO" -eq 1 ]
}

@test "setMakoCmd: disables the option when MAKO can't be installed" {
	MAKOLAUNCH="mako-launch-test-$BATS_TEST_NUMBER"
	makoSupported() { false; }
	setMakoCmd
	[ -z "$MAKOC" ]
	[ "$USEMAKO" -eq 0 ]
	[ -n "$NOTIFIED" ]
}

@test "makoLatestRelease: picks the newest stable Renderer release and caches it for a day" {
	fake_release 5.5.0
	stub_github 5.5.0
	IFS=$'\t' read -r VER URL SUM <<<"$(makoLatestRelease)"
	[ "$VER" = "5.5.0" ]
	[ "$URL" = "https://example.invalid/MAKO-Renderer-v5.5.0-linux.tar.xz" ]
	[ "$SUM" = "$(sha256sum "$BATS_TEST_TMPDIR/rel/MAKO-Renderer-v5.5.0-linux.tar.xz" | cut -d ' ' -f1)" ]
	grep -q "api.github.com/repos/eugeniosegala/MAKO/releases?per_page=" "$WGETLOG"

	makoLatestRelease >/dev/null
	[ "$(grep -c . "$WGETLOG")" -eq 1 ]
	makoLatestRelease force >/dev/null
	[ "$(grep -c . "$WGETLOG")" -eq 2 ]
}

@test "makoLatestRelease: offline costs one try a day" {
	WGET="$BATS_TEST_TMPDIR/stubbin/wget"
	export WGETLOG="$BATS_TEST_TMPDIR/wget.log"
	printf '#!/bin/sh\necho "$@" >>"$WGETLOG"\nexit 4\n' >"$WGET"
	chmod +x "$WGET"
	[ -z "$(makoLatestRelease)" ]
	[ -z "$(makoLatestRelease)" ]
	[ "$(grep -c . "$WGETLOG")" -eq 1 ]
}

@test "makoInstall: verifies and installs the release into the user prefix" {
	makoSupported() { true; }
	fake_release 5.5.0
	stub_github 5.5.0
	makoInstall
	[ -x "$MAKOUSERDIR/bin/mako-launch" ]
	[ "$(MAKOLAUNCH=mako-launch makoUserVersion)" = "5.5.0" ]
	[ -z "$(ls -A "$MAKODLDIR" | grep -v '^latest.txt$')" ]
	grep -qxF "$(strFix "$NOTY_MAKOINSTALLED" "5.5.0")" <<<"$NOTIFIED"
}

@test "makoInstall: a checksum mismatch installs nothing" {
	makoSupported() { true; }
	fake_release 5.5.0
	stub_github 5.5.0 0000000000000000000000000000000000000000000000000000000000000000
	run ! makoInstall
	[ ! -e "$MAKOUSERDIR/bin/mako-launch" ]
	[ -z "$(ls -A "$MAKODLDIR" | grep -v '^latest.txt$')" ]
}

@test "makoUpdate: only updates the standalone Renderer TinkerGame may manage" {
	MAKOLAUNCH="mako-launch-test-$BATS_TEST_NUMBER"
	mkdir -p "$MAKOUSERDIR/bin" "$MAKOUSERDIR/share/mako-render"
	printf '#!/bin/sh\n' >"$MAKOUSERDIR/bin/$MAKOLAUNCH"
	chmod +x "$MAKOUSERDIR/bin/$MAKOLAUNCH"
	fake_release 5.5.0
	stub_github 5.5.0

	echo '{"owner": "standalone", "version": "5.4.1"}' >"$MAKOUSERDIR/share/mako-render/active-renderer.json"
	[ "$(makoUpdate)" = "5.5.0" ]
	echo '{"owner": "standalone", "version": "5.5.0"}' >"$MAKOUSERDIR/share/mako-render/active-renderer.json"
	run ! makoUpdate
	echo '{"owner": "decky", "version": "5.4.1"}' >"$MAKOUSERDIR/share/mako-render/active-renderer.json"
	run ! makoUpdate
}

@test "setMakoCmd: updates the standalone Renderer unless disabled" {
	mkdir -p "$MAKOUSERDIR/bin"
	printf '#!/bin/sh\n' >"$MAKOUSERDIR/bin/$MAKOLAUNCH"
	chmod +x "$MAKOUSERDIR/bin/$MAKOLAUNCH"
	makoUpdate() { echo 5.5.0; }
	makoInstall() { echo called >>"$BATS_TEST_TMPDIR/installed"; }
	setMakoCmd
	[ "$(grep -c . "$BATS_TEST_TMPDIR/installed")" -eq 1 ]
	MAKOAUTOUPDATE=0
	setMakoCmd
	[ "$(grep -c . "$BATS_TEST_TMPDIR/installed")" -eq 1 ]
}

@test "makoDefault: the user's default template wins over the built-in default" {
	STLDEFGAMECFG="$BATS_TEST_TMPDIR/default_template.conf"
	[ "$(makoDefault MAKOMULT)" = "2" ]
	echo 'MAKOMULT="3"' >"$STLDEFGAMECFG"
	[ "$(makoDefault MAKOMULT)" = "3" ]
	[ "$(makoDefault MAKOQUALITY)" = "balanced" ]
}

# MakoGui with a yad stub printing STUB_OUT and exiting with the next code of STUB_RC
mako_gui() {
	# shellcheck source=/dev/null
	source "$TG_ROOT/lang/english.txt"
	YAD="$BATS_TEST_TMPDIR/stubbin/yad"
	export STUB_LOG="$BATS_TEST_TMPDIR/yad.log" STUB_RC
	cat >"$YAD" <<'EOS'
#!/usr/bin/env bash
echo "$*" >>"$STUB_LOG"
echo >>"$STUB_LOG.calls"
printf '%s\n' "$STUB_OUT"
read -r -a RC <<<"$STUB_RC"
exit "${RC[$(( $(wc -l <"$STUB_LOG.calls") - 1 ))]:-0}"
EOS
	chmod +x "$YAD"
	pollWinRes() { :; }
	setShowPic() { :; }
	setAIDCfgs() { :; }
	StatusWindow() { echo "$2" >>"$BATS_TEST_TMPDIR/status"; }
	printf 'USEMAKO="0"\nMAKOMULT="4"\nMAKOFLOW="80"\n' >"$STLGAMECFG"
	# loadCfg is not errexit-safe
	( set +e; MakoGui )
}

# a form result: LBL headings print empty slots, NUM fields print the locale's decimals
STUB_FORM='|TRUE|adaptive|3|120|4|auto|lsfg|quality|65,000000|FALSE||mako|1.75|40.000000|TRUE||TRUE|FALSE|10|FALSE|FALSE|TRUE|FALSE|FALSE|'

@test "MakoGui: one form field per MAKOFIELDSPEC entry" {
	export STUB_OUT="" STUB_RC="0"
	mako_gui
	[ "$(grep -o -- '--field=' "$STUB_LOG" | wc -l)" -eq 25 ]
	[ "$(grep -o -- ':LBL' "$STUB_LOG" | wc -l)" -eq 3 ]
}

@test "MakoGui: saves the form into the game config" {
	export STUB_OUT="$STUB_FORM" STUB_RC="4"
	mako_gui
	grep -qx 'USEMAKO="1"' "$STLGAMECFG"
	grep -qx 'MAKOFG="adaptive"' "$STLGAMECFG"
	grep -qx 'MAKOMULT="3"' "$STLGAMECFG"
	grep -qx 'MAKOTARGET="120"' "$STLGAMECFG"
	grep -qx 'MAKOMODEL="lsfg"' "$STLGAMECFG"
	grep -qx 'MAKOFLOW="65"' "$STLGAMECFG"
	grep -qx 'MAKOULTRA="0"' "$STLGAMECFG"
	grep -qx 'MAKOSCALE="mako"' "$STLGAMECFG"
	grep -qx 'MAKOSCALEFACTOR="1.75"' "$STLGAMECFG"
	grep -qx 'MAKOSHARP="40"' "$STLGAMECFG"
	grep -qx 'MAKOOVERLAY="1"' "$STLGAMECFG"
	grep -qx 'MAKOHEADROOM="10"' "$STLGAMECFG"
	grep -qx 'MAKOCADENCE="1"' "$STLGAMECFG"
	grep -qx 'MAKOMAILBOX="0"' "$STLGAMECFG"
	[ ! -e "$MAKODIR/12345.toml" ]
	[ ! -e "$BATS_TEST_TMPDIR/status" ]
}

@test "MakoGui: saving updates the profile of a running game" {
	write_cfg
	export STUB_OUT="$STUB_FORM" STUB_RC="4"
	mako_gui
	[ "$(toml adaptive)" = "true" ]
	[ "$(toml target_fps)" = "120" ]
	[ "$(toml scaling_method)" = "'mako'" ]
}

@test "MakoGui: Default resets the MAKO options except the toggle" {
	export STUB_OUT="" STUB_RC="2 0"
	mako_gui
	grep -qx 'USEMAKO="0"' "$STLGAMECFG"
	grep -qx 'MAKOMULT="2"' "$STLGAMECFG"
	grep -qx 'MAKOQUALITY="balanced"' "$STLGAMECFG"
	[ "$(wc -l <"$STUB_LOG.calls")" -eq 2 ]
}

@test "MakoGui: Install saves, installs and reopens the menu" {
	export STUB_OUT="$STUB_FORM" STUB_RC="6 0"
	mako_gui
	grep -qx 'MAKOMULT="3"' "$STLGAMECFG"
	grep -qx 'makoInstall' "$BATS_TEST_TMPDIR/status"
	[ "$(wc -l <"$STUB_LOG.calls")" -eq 2 ]
}
