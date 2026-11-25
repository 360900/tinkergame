#!/usr/bin/env bash
# checkTgUpdate asks GitHub for the newest release at most once a day and
# tells the user when it is newer than the running version.

bats_require_minimum_version 1.5.0

setup() {
	load helpers
	tg_load

	PROGVERS="v0.2.0-beta.2"
	CHECKTGUPDATE=1
	TGLATESTFILE="$BATS_TEST_TMPDIR/dl/tinkergame-latest.txt"
	NOTY_TGUPDATE="XXX YYY is out"

	WGETLOG="$BATS_TEST_TMPDIR/wget.log"
	WGET="$BATS_TEST_TMPDIR/stubbin/wget"
	export WGETLOG
	printf '#!/bin/sh\necho "$@" >>"$WGETLOG"\n[ -n "$STUB_TAG" ] && printf %s "{\\"url\\": \\"x\\", \\"tag_name\\": \\"$STUB_TAG\\", \\"name\\": \\"y\\"}"\nexit 0\n' >"$WGET"
	chmod +x "$WGET"

	NOTIFIED=""
	notiShow() { NOTIFIED="$1"; }
}

@test "tgVersionNewer: compares cores and prereleases" {
	tgVersionNewer v0.2.0-beta.3 v0.2.0-beta.2
	tgVersionNewer v0.2.0-beta.10 v0.2.0-beta.9
	tgVersionNewer v0.2.0 v0.2.0-beta.2
	tgVersionNewer v0.2.0-beta.2 v0.2.0-alpha.9
	tgVersionNewer v0.10.0 v0.9.0
	tgVersionNewer v0.3.0-alpha.1 v0.2.0
	run ! tgVersionNewer v0.2.0-beta.2 v0.2.0-beta.2
	run ! tgVersionNewer v0.2.0-beta.2 v0.2.0
	run ! tgVersionNewer v0.2.0-beta.1 v0.2.0-beta.2
	run ! tgVersionNewer v0.1.9 v0.2.0-alpha.1
}

@test "checkTgUpdate: notifies about a newer release and caches it" {
	export STUB_TAG="v0.2.0-beta.3"
	checkTgUpdate
	grep -q "api.github.com/repos/360900/tinkergame/releases/latest" "$WGETLOG"
	[ "$NOTIFIED" = "TinkerGame v0.2.0-beta.3 is out" ]
	[ "$(getTgUpdate)" = "v0.2.0-beta.3" ]
}

@test "checkTgUpdate: stays quiet on the newest release" {
	export STUB_TAG="v0.2.0-beta.2"
	checkTgUpdate
	[ -z "$NOTIFIED" ]
	run getTgUpdate
	[ "$status" -ne 0 ]
	[ -z "$output" ]
}

@test "checkTgUpdate: asks GitHub at most once a day" {
	export STUB_TAG="v0.2.0-beta.3"
	checkTgUpdate
	NOTIFIED=""
	checkTgUpdate
	[ "$(grep -c . "$WGETLOG")" -eq 1 ]
	[ -z "$NOTIFIED" ]
	touch -d '2 days ago' "$TGLATESTFILE"
	checkTgUpdate
	[ "$(grep -c . "$WGETLOG")" -eq 2 ]
}

@test "checkTgUpdate: being offline counts as today's check" {
	export STUB_TAG=""
	checkTgUpdate
	[ -f "$TGLATESTFILE" ]
	[ -z "$NOTIFIED" ]
	checkTgUpdate
	[ "$(grep -c . "$WGETLOG")" -eq 1 ]
	run getTgUpdate
	[ "$status" -ne 0 ]
}

@test "checkTgUpdate: does nothing when turned off" {
	export STUB_TAG="v0.2.0-beta.3"
	CHECKTGUPDATE=0
	checkTgUpdate
	[ ! -f "$WGETLOG" ]
	mkdir -p "${TGLATESTFILE%/*}"
	printf 'v0.2.0-beta.3\n' >"$TGLATESTFILE"
	run getTgUpdate
	[ "$status" -ne 0 ]
}
