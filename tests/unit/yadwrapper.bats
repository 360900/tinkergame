#!/usr/bin/env bash
# Regression tests for the X11 yad wrapper built in prepareGUI.
#
# The wrapper replaces $YAD with a small script that re-execs yad on the X11
# backend. Building one around a yad that cannot run produces a script that
# execs nothing, and since that script exists and is executable, every later
# "is yad usable?" check sees a healthy looking $YAD.

setup() {
	load helpers
	tg_load

	STLSHM="$BATS_TEST_TMPDIR/shm"
	mkdir -p "$STLSHM"

	# prepareGUI probes yad for supported options; a failing probe is harmless
	yadSupportsOption() { return 1; }
}

@test "prepareGUI: an empty YAD produces no wrapper" {
	YAD=""
	prepareGUI
	[ ! -e "$STLSHM/yad-x11" ]
}

@test "prepareGUI: an empty YAD stays empty so yad detection can still recover" {
	# checkIntDeps recovers with 'if [ -z "$YAD" ]; then YAD=$(command -v yad)'.
	# Pointing YAD at a wrapper here would make that test false forever, and the
	# user could not even fix it with 'set YAD global ...' because the dependency
	# check aborts before the command runs.
	YAD=""
	prepareGUI
	[ -z "$YAD" ]
}

@test "prepareGUI: a YAD that does not exist produces no wrapper" {
	YAD="$BATS_TEST_TMPDIR/definitely-not-yad"
	# The option probe earlier in prepareGUI runs $YAD too and returns 127 here.
	# Production does not use errexit and carries on with an empty probe result;
	# under the test runner it aborts the function, which is fine for this check.
	prepareGUI || true
	[ ! -e "$STLSHM/yad-x11" ]
	[ "$YAD" = "$BATS_TEST_TMPDIR/definitely-not-yad" ]
}

@test "prepareGUI: a usable YAD is wrapped as before" {
	YAD="$BATS_TEST_TMPDIR/fakeyad"
	printf '#!/bin/sh\necho "fake yad $*"\n' > "$YAD"
	chmod +x "$YAD"

	prepareGUI

	[ -x "$STLSHM/yad-x11" ]
	[ "$YAD" = "$STLSHM/yad-x11" ]
	grep -q "GDK_BACKEND=x11" "$STLSHM/yad-x11"
}

@test "prepareGUI: the wrapper actually runs the real yad" {
	YAD="$BATS_TEST_TMPDIR/fakeyad"
	printf '#!/bin/sh\necho "fake yad $*"\n' > "$YAD"
	chmod +x "$YAD"

	prepareGUI

	run "$STLSHM/yad-x11" --version
	[ "$status" -eq 0 ]
	[ "$output" = "fake yad --version" ]
}

@test "prepareGUI: a wrapper is never left execing nothing" {
	# The original failure: 'exec  "$@"' with an empty command, which reports
	# an empty yad version and aborts the whole run
	YAD=""
	prepareGUI
	if [ -e "$STLSHM/yad-x11" ]; then
		run grep -c "^exec ''" "$STLSHM/yad-x11"
		[ "$output" = "0" ]
	fi
}

@test "StatusWindow: shows a bar-less status window while the command runs" {
	YAD="$BATS_TEST_TMPDIR/fakeyad"
	cat >"$YAD" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$FAKEYAD_CALLS"
echo $$ >"$FAKEYAD_PID"
# stay open like a real dialog until the caller closes us
while :; do sleep 0.2; done
EOF
	chmod +x "$YAD"

	export FAKEYAD_CALLS="$BATS_TEST_TMPDIR/yad.calls"
	export FAKEYAD_PID="$BATS_TEST_TMPDIR/yad.pid"
	: >"$FAKEYAD_CALLS"

	# window geometry handling is not what this test covers
	pollWinRes() { :; }
	GEOM="--geometry=800x600+0+0"

	local marker="$BATS_TEST_TMPDIR/statuswindow.ran"
	local helper="$BATS_TEST_TMPDIR/slowcmd"
	printf '#!/bin/sh\nsleep 0.4\ntouch "%s"\n' "$marker" >"$helper"
	chmod +x "$helper"

	run StatusWindow "Downloading test thing" "$helper" "TestStatus"

	[ "$status" -eq 0 ]
	[ -f "$marker" ]
	grep -qF -- "Downloading test thing..." "$FAKEYAD_CALLS"
	grep -q -- "--no-buttons" "$FAKEYAD_CALLS"
	if grep -qE -- "--progress|--pulsate" "$FAKEYAD_CALLS"; then
		return 1
	fi
	# sized to its content, not to the saved geometry
	grep -q -- "--fixed" "$FAKEYAD_CALLS"
	if grep -q -- "--geometry" "$FAKEYAD_CALLS"; then
		return 1
	fi
	# the status window must be closed again once the command returned
	if kill -0 "$(cat "$FAKEYAD_PID")" 2>/dev/null; then
		return 1
	fi
}

@test "loadCfg: reloading the global config keeps the wrapper" {
	YAD="$BATS_TEST_TMPDIR/fakeyad"
	printf '#!/bin/sh\necho "fake yad $*"\n' > "$YAD"
	chmod +x "$YAD"
	prepareGUI

	printf 'YAD="%s"\n' "$BATS_TEST_TMPDIR/fakeyad" > "$BATS_TEST_TMPDIR/global.conf"
	loadCfg "$BATS_TEST_TMPDIR/global.conf" X
	[ "$YAD" = "$STLSHM/yad-x11" ]
	run "$YAD" --version
	[ "$output" = "fake yad --version" ]
}

@test "prepareGUI: a wrapper path from the config is not wrapped again" {
	YAD="$STLSHM/yad-x11"
	prepareGUI
	[ "$YAD" = "$STLSHM/yad-x11" ]
	[ "$YADBIN" = "$BATS_TEST_TMPDIR/stubbin/yad" ]
	grep -qF "$BATS_TEST_TMPDIR/stubbin/yad" "$STLSHM/yad-x11"
}

@test "checkIntDeps: a config without yad gets the real yad, not the wrapper" {
	source "$TG_ROOT/lang/english.txt"
	SKIPINTDEPCHECK=0 ONSTEAMDECK=0 INFLATPAK=0 DEPSMISSING=0 USENOTIFIER=0
	STLDEFGLOBALCFG="$BATS_TEST_TMPDIR/global.conf"
	printf 'YAD=""\n' > "$STLDEFGLOBALCFG"
	# only yad matters here, not the host's other tools
	TGSRC_COMMON="$BATS_TEST_TMPDIR/common.sh"
	printf '#STARTINTDEPS\nBASH="bash"\n#ENDINTDEPS\n' > "$TGSRC_COMMON"
	printf '#!/bin/sh\nexit 0\n' > "$BATS_TEST_TMPDIR/stubbin/steam"
	chmod +x "$BATS_TEST_TMPDIR/stubbin/steam"
	YAD="$BATS_TEST_TMPDIR/fakeyad"
	printf '#!/bin/sh\necho "15.0 (GTK+ 3.24.52)"\n' > "$YAD"
	chmod +x "$YAD"
	prepareGUI

	checkIntDeps
	grep -qx "YAD=\"$BATS_TEST_TMPDIR/fakeyad\"" "$STLDEFGLOBALCFG"
}
