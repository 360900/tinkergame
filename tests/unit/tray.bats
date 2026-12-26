#!/usr/bin/env bash
# Tray icon: native through misc/tinkergame-tray.py, else a yad icon that opens a window.

setup() {
	load helpers
	tg_load
	setShadDestDir() { :; }
	TrayIconExports() { :; }
	ONSTEAMDECK=0 USETRAYICON=1 YADTRAYPID="" GLOBALMISCDIR="$TG_ROOT/misc"
	TRAYWINDOW="$BATS_TEST_TMPDIR/traywindow" CALLS="$BATS_TEST_TMPDIR/calls"
	export CALLS
	YAD="$BATS_TEST_TMPDIR/stubbin/yad"
	printf '#!/bin/sh\nprintf "yad %%s\\n" "$@" >>"$CALLS"\n' >"$YAD"
	YADHELP="--close-on-unfocus"
}

stub_python() {
	printf '#!/bin/sh\n[ "$#" -gt 1 ] || exit %s\nprintf "py %%s\\n" "$@" >>"$CALLS"\n' "$1" >"$BATS_TEST_TMPDIR/stubbin/python3"
	chmod +x "$BATS_TEST_TMPDIR/stubbin/python3"
}

@test "openTrayIcon: uses the native icon when its dependencies are installed" {
	stub_python 0
	openTrayIcon X
	wait "$YADTRAYPID"
	grep -qx "py killProtonGame" "$CALLS"
	! grep -q "^yad" "$CALLS" || false
}

@test "openTrayIcon: without them the yad icon opens a window and has no menu" {
	stub_python 1
	openTrayIcon X
	wait "$YADTRAYPID"
	grep -qx "yad --command=$TRAYWINDOW" "$CALLS"
	! grep -q "^yad --menu" "$CALLS" || false
	: >"$CALLS"
	"$TRAYWINDOW"
	grep -qx 'yad bash -c '"'"'kill $YAD_PID; killProtonGame'"'" "$CALLS"
	grep -qx "yad --close-on-unfocus" "$CALLS"
}

@test "writeTrayWindow: keeps a close button on a yad without --close-on-unfocus" {
	YADHELP="" BUT_EXIT="Exit"
	writeTrayWindow "Label" someFunction
	"$TRAYWINDOW"
	grep -qx "yad --button=Exit:0" "$CALLS"
	! grep -q "^yad --close-on-unfocus" "$CALLS" || false
}
