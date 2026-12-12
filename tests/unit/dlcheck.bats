#!/usr/bin/env bash
# Download and integrity failures must never look like successful downloads.

bats_require_minimum_version 1.5.0

setup() {
	load helpers
	tg_load
	source "$TG_ROOT/lang/english.txt"

	DLCHECK_LOG="$BATS_TEST_TMPDIR/download.log"
	DLCHECK_NOTICES="$BATS_TEST_TMPDIR/notices.log"
	DLCHECK_CALLS="$BATS_TEST_TMPDIR/wget.calls"
	DLCHECK_DEST="$BATS_TEST_TMPDIR/download with spaces.bin"
	: > "$DLCHECK_LOG"
	: > "$DLCHECK_NOTICES"
	: > "$DLCHECK_CALLS"

	writelog() { printf '%s\n' "$*" >> "$DLCHECK_LOG"; }
	notiShow() { printf '%s\n' "$1" >> "$DLCHECK_NOTICES"; }
	sleep() { :; }
	WGET=fakeDownload

	fakeDownload() {
		local DEST=""
		printf '%s\n' "$@" >> "$DLCHECK_CALLS"
		while [ "$#" -gt 0 ]; do
			case "$1" in
				-O) DEST="$2"; shift 2 ;;
				*) shift ;;
			esac
		done
		printf '%s' "${DLCHECK_PAYLOAD:-downloaded content}" > "$DEST"
		return "${DLCHECK_WGET_RC:-0}"
	}
}

@test "dlCheck: propagates wget failures and removes only its partial file" {
	DLCHECK_WGET_RC=8
	run dlCheck https://example.invalid/archive "$DLCHECK_DEST" X "Test download" "$NON"
	[ "$status" -eq 8 ]
	[ ! -e "$DLCHECK_DEST" ]
	[ -z "$(find "$BATS_TEST_TMPDIR" -name '*.part.*' -print)" ]
	run ! grep -q "Download finished" "$DLCHECK_NOTICES"
}

@test "dlCheck: quiet downloads preserve the wget failure status" {
	DLCHECK_WGET_RC=4
	run dlCheck https://example.invalid/archive "$DLCHECK_DEST" X "$NON"
	[ "$status" -eq 4 ]
	[ ! -e "$DLCHECK_DEST" ]
}

@test "dlCheck: a failed replacement preserves the existing download" {
	printf '%s' 'known good cache' > "$DLCHECK_DEST"
	DLCHECK_WGET_RC=8
	run dlCheck https://example.invalid/archive "$DLCHECK_DEST" X "Test download"
	[ "$status" -eq 8 ]
	[ "$(cat "$DLCHECK_DEST")" = 'known good cache' ]
}

@test "dlCheck: successful downloads work with spaces in the destination" {
	run dlCheck https://example.invalid/archive "$DLCHECK_DEST" X "Test download"
	[ "$status" -eq 0 ]
	[ "$(cat "$DLCHECK_DEST")" = 'downloaded content' ]
	[ -z "$(find "$BATS_TEST_TMPDIR" -name '*.part.*' -print)" ]
}

@test "dlCheck: empty successful responses are not cached" {
	fakeDownload() {
		local DEST
		while [ "$#" -gt 0 ]; do
			case "$1" in -O) DEST="$2"; shift 2 ;; *) shift ;; esac
		done
		: > "$DEST"
	}
	run dlCheck https://example.invalid/archive "$DLCHECK_DEST" X "Test download"
	[ "$status" -ne 0 ]
	[ ! -e "$DLCHECK_DEST" ]
}

@test "dlCheck: checksum-only mismatches return failure and are checked once" {
	printf '%s' 'cached content' > "$DLCHECK_DEST"
	run dlCheck sha256sum "$DLCHECK_DEST" C deadbeef
	[ "$status" -ne 0 ]
	[ "$(grep -c 'NOT correct' "$DLCHECK_NOTICES")" -eq 1 ]
	[ ! -s "$DLCHECK_CALLS" ]
	[ "$(cat "$DLCHECK_DEST")" = 'cached content' ]
}

@test "dlCheck: matching checksum-only checks succeed without downloading" {
	printf '%s' 'cached content' > "$DLCHECK_DEST"
	local DIGEST
	DIGEST="$(sha256sum "$DLCHECK_DEST")"
	run dlCheck sha256sum "$DLCHECK_DEST" C "${DIGEST%% *}"
	[ "$status" -eq 0 ]
	[ "$(grep -c 'is correct' "$DLCHECK_NOTICES")" -eq 1 ]
	[ ! -s "$DLCHECK_CALLS" ]
}

@test "dlCheck: missing expected checksums fail before downloading" {
	run dlCheck https://example.invalid/archive "$DLCHECK_DEST" sha256sum "Test download" ""
	[ "$status" -ne 0 ]
	[ ! -s "$DLCHECK_CALLS" ]
	[ ! -e "$DLCHECK_DEST" ]
}

@test "dlCheck: missing files and failed checksum commands cannot pass verification" {
	run dlCheck sha256sum "$DLCHECK_DEST" C deadbeef
	[ "$status" -ne 0 ]

	printf '%s' 'cached content' > "$DLCHECK_DEST"
	brokenChecksum() { printf '%s\n' deadbeef; return 9; }
	run dlCheck brokenChecksum "$DLCHECK_DEST" C deadbeef
	[ "$status" -ne 0 ]
	run ! grep -q 'is correct' "$DLCHECK_NOTICES"
}

@test "dlCheck: downloaded checksum mismatches never replace an existing cache" {
	printf '%s' 'known good cache' > "$DLCHECK_DEST"
	# A zero-byte destination is retried; a non-empty checked cache is verified.
	local NEWDEST="$BATS_TEST_TMPDIR/new download.bin"
	run dlCheck https://example.invalid/archive "$NEWDEST" sha256sum "Test download" deadbeef
	[ "$status" -ne 0 ]
	[ ! -e "$NEWDEST" ]
	[ "$(cat "$DLCHECK_DEST")" = 'known good cache' ]
	[ -z "$(find "$BATS_TEST_TMPDIR" -name '*.part.*' -print)" ]
}

@test "dlCheck: size checks validate new downloads before publishing them" {
	run dlCheck https://example.invalid/archive "$DLCHECK_DEST" stat "Test download" 18
	[ "$status" -eq 0 ]
	[ "$(cat "$DLCHECK_DEST")" = 'downloaded content' ]
}

# Progress bar: dlCheck swaps StatusWindow's moving bar for a percentage bar
# fed from wget's --show-progress output (issue #3).

@test "dlProgressFeed: turns wget progress output into yad progress input" {
	# captured from GNU Wget 1.25 with --show-progress --progress=bar:force:noscroll
	run dlProgressFeed < "$TG_FIXTURES/wget-show-progress.txt"
	[ "$status" -eq 0 ]
	[ "$output" = "0
# 0%  0 --.-KB/s
23
# 23%  559.64K 2.72MB/s
100
# 100%  2.29M 7.82MB/s in 0.3s" ]
}

@test "dlProgressFeed: reads wget2's escape-sequence progress output" {
	# captured from GNU Wget2 2.3.0 (Fedora's wget) with the same options
	run dlProgressFeed < "$TG_FIXTURES/wget2-show-progress.txt"
	[ "$status" -eq 0 ]
	[ "${lines[0]}" = "50" ]
	[ "${lines[1]}" = "# 50%  1.25M --.-KB/s" ]
	[ "${lines[2]}" = "100" ]
}

@test "dlProgressFeed: a download of unknown size pulses the bar" {
	run dlProgressFeed < "$TG_FIXTURES/wget-show-progress-nosize.txt"
	[ "$status" -eq 0 ]
	[ "${lines[0]}" = "pulse" ]
	[ "${lines[3]}" = "# 320.00K 1.55MB/s" ]
	run ! grep -qx "[0-9]*" <<< "$output"

	run dlProgressFeed < "$TG_FIXTURES/wget2-show-progress-nosize.txt"
	[ "$status" -eq 0 ]
	[ "${lines[0]}" = "pulse" ]
	[ "${lines[1]}" = "# 1.25M --.-KB/s" ]
}

@test "dlProgressFeed: reads curl's progress output" {
	# captured from curl 8.24 with -#
	run dlProgressFeed < "$TG_FIXTURES/curl-progress.txt"
	[ "$status" -eq 0 ]
	[ "${lines[0]}" = "0" ]
	[ "${lines[1]}" = "# 0%" ]
	[ "${lines[-2]}" = "100" ]
	[ "${lines[-1]}" = "# 100%" ]
	run ! grep -qx "pulse" <<< "$output"

	# without a known size curl draws a moving pattern
	run dlProgressFeed < "$TG_FIXTURES/curl-progress-nosize.txt"
	[ "$status" -eq 0 ]
	[ "${lines[0]}" = "pulse" ]
}

@test "dlCheck: DLTOOL=curl downloads with curl instead of wget" {
	local CURLBIN="$BATS_TEST_TMPDIR/curlbin"
	mkdir -p "$CURLBIN"
	cat > "$CURLBIN/curl" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" >> "$CURL_CALLS"
while [ "$#" -gt 0 ]; do
	case "$1" in -o) DEST="$2"; shift 2 ;; *) shift ;; esac
done
printf 'from curl' > "$DEST"
FAKE
	chmod +x "$CURLBIN/curl"
	export CURL_CALLS="$BATS_TEST_TMPDIR/curl.calls"
	PATH="$CURLBIN:$PATH"
	STATUSWINSHELL=other	# no window of its own

	DLTOOL=curl run dlCheck https://example.invalid/archive "$DLCHECK_DEST" X "Test download"
	[ "$status" -eq 0 ]
	[ "$(cat "$DLCHECK_DEST")" = 'from curl' ]
	grep -qx -- "-fsSL https://example.invalid/archive -o $DLCHECK_DEST.part.*" "$CURL_CALLS"
	[ ! -s "$DLCHECK_CALLS" ]
}

@test "dlProgressFeed: updates split across reads or chunks are not lost" {
	# an update that arrives in two parts, the second after the read timeout
	slowProgress() {
		printf '/dev/null  42%%[=>  ]  1'
		command sleep 0.5
		printf '0K  1MB/s\r/dev/null  43%%[=>  ]  11K  1MB/s'
	}
	run dlProgressFeed < <(slowProgress)
	[ "$status" -eq 0 ]
	[ "$output" = "42
# 42%  10K 1MB/s
43
# 43%  11K 1MB/s" ]

	# far more output than one chunk holds
	local I
	for I in $(seq 1 300); do
		printf '/dev/null  %s%%[=>   ]  %sK  1MB/s\r' "$((I / 3))" "$I"
	done > "$BATS_TEST_TMPDIR/long-progress.txt"
	run dlProgressFeed < "$BATS_TEST_TMPDIR/long-progress.txt"
	[ "$status" -eq 0 ]
	[ "${#lines[@]}" -eq 600 ]
	[ "${lines[598]}" = "100" ]
	[ "${lines[599]}" = "# 100%  300K 1MB/s" ]
}

# Fake yad: records every call, drains a download bar's input (--auto-close)
# to $FAKEYAD_PROGRESS and a StatusWindow bar's to $FAKEYAD_STATUS.  The latter
# stays open until killed.
setup_progress_fakes() {
	export FAKEYAD_CALLS="$BATS_TEST_TMPDIR/yad.calls"
	export FAKEYAD_PROGRESS="$BATS_TEST_TMPDIR/yad.progress"
	export FAKEYAD_STATUS="$BATS_TEST_TMPDIR/yad.status"
	export FAKEYAD_PIDS="$BATS_TEST_TMPDIR/yad.pids"
	: > "$FAKEYAD_CALLS"
	: > "$FAKEYAD_PIDS"
	YAD="$BATS_TEST_TMPDIR/fakeyad"
	cat > "$YAD" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" >>"$FAKEYAD_CALLS"
case " $* " in
	*" --auto-close "*)
		# FAKEYAD_CLOSE: the user closes the bar right away
		[ -z "${FAKEYAD_CLOSE:-}" ] || exit 252
		# FAKEYAD_FAIL: the bar dies with this status, e.g. on startup
		[ -z "${FAKEYAD_FAIL:-}" ] || exit "$FAKEYAD_FAIL"
		cat >>"$FAKEYAD_PROGRESS"; exit 0 ;;
esac
echo $$ >>"$FAKEYAD_PIDS"
# FAKEYAD_STATUSCLOSE: the user closes the StatusWindow bar right away
[ -z "${FAKEYAD_STATUSCLOSE:-}" ] || exit 252
cat >>"$FAKEYAD_STATUS"
while :; do sleep 0.1; done
FAKE
	chmod +x "$YAD"
	unset -f sleep
	pollWinRes() { :; }
	GEOM="--geometry=800x600+0+0"

	WGET=fakeProgressWget
	fakeProgressWget() {
		local DEST=""
		if [ "$1" = --help ]; then
			echo "       --show-progress             display the progress bar in any verbosity mode"
			return 0
		fi
		printf '%s\n' "$@" >> "$DLCHECK_CALLS"
		while [ "$#" -gt 0 ]; do
			case "$1" in -O) DEST="$2"; shift 2 ;; *) shift ;; esac
		done
		cat "${DLCHECK_FIXTURE:-$TG_FIXTURES/wget-show-progress.txt}" >&2
		printf '%s' 'downloaded content' > "$DEST"
		return "${DLCHECK_WGET_RC:-0}"
	}
	progressTask() { dlCheck https://example.invalid/archive "$DLCHECK_DEST" X "Test download"; }
}

no_window_left_open() {
	local PID
	while read -r PID; do
		if kill -0 "$PID" 2>/dev/null; then
			return 1
		fi
	done < "$FAKEYAD_PIDS"
}

@test "dlCheck: a download inside a StatusWindow shows a progress bar" {
	setup_progress_fakes

	run StatusWindow "Downloading test thing" progressTask "TestStatus"
	[ "$status" -eq 0 ]
	[ "$(cat "$DLCHECK_DEST")" = 'downloaded content' ]
	grep -q -- "--show-progress" "$DLCHECK_CALLS"
	run grep -c -- "--progress --auto-close --text=Downloading test thing..." "$FAKEYAD_CALLS"
	[ "$output" -eq 1 ]
	# sized to its content, not to the saved geometry
	run grep -- "--progress" "$FAKEYAD_CALLS"
	[[ "$output" == *"--fixed"* ]]
	[[ "$output" != *"--geometry"* ]]
	grep -qx "23" "$FAKEYAD_PROGRESS"
	grep -qx "# 23%  559.64K 2.72MB/s" "$FAKEYAD_PROGRESS"
	# the moving bar before and after the download's, and none left open
	run grep -c -- "--borders=16 --progress --pulsate --text=Downloading test thing..." "$FAKEYAD_CALLS"
	[ "$output" -eq 2 ]
	no_window_left_open
}

@test "dlCheck: a failed download with a progress bar keeps the wget status" {
	setup_progress_fakes
	DLCHECK_WGET_RC=8

	run StatusWindow "Downloading test thing" progressTask "TestStatus"
	[ "$status" -eq 8 ]
	[ ! -e "$DLCHECK_DEST" ]
	[ -z "$(find "$BATS_TEST_TMPDIR" -name '*.part.*' -print)" ]
	grep -q "^ERROR dlCheck - Download of .* failed (status 8)" "$DLCHECK_LOG"
	no_window_left_open
}

@test "dlCheck: markup in the status text is escaped in the progress window" {
	setup_progress_fakes

	run StatusWindow "Download <Tom & Jerry>" progressTask "TestStatus"
	[ "$status" -eq 0 ]
	grep -qF -- "--text=Download &lt;Tom &amp; Jerry&gt;..." "$FAKEYAD_CALLS"
}

@test "dlCheck: a short download outside a StatusWindow shows no window" {
	setup_progress_fakes

	run progressTask
	[ "$status" -eq 0 ]
	[ "$(cat "$DLCHECK_DEST")" = 'downloaded content' ]
	[ ! -s "$FAKEYAD_CALLS" ]
}

@test "dlCheck: a long download outside a StatusWindow gets a progress bar of its own" {
	setup_progress_fakes
	fakeProgressWget() {
		local DEST="" I
		if [ "$1" = --help ]; then
			echo "       --show-progress             display the progress bar in any verbosity mode"
			return 0
		fi
		while [ "$#" -gt 0 ]; do
			case "$1" in -O) DEST="$2"; shift 2 ;; *) shift ;; esac
		done
		for I in 10 20 30 40 50 60 70 80; do
			printf '/dev/null  %s%%[=>   ]  %sK  1MB/s\r' "$I" "$I" >&2
			command sleep 0.2
		done
		printf '%s' 'downloaded content' > "$DEST"
	}

	run progressTask
	[ "$status" -eq 0 ]
	[ "$(cat "$DLCHECK_DEST")" = 'downloaded content' ]
	# only the download's bar, named after the file, and no moving bar after it
	[ "$(grep -c -- "--progress" "$FAKEYAD_CALLS")" -eq 1 ]
	grep -qF -- "--progress --auto-close --text=Downloading 'download with spaces.bin'..." "$FAKEYAD_CALLS"
	# the updates of the first moment are skipped, the rest arrive
	run ! grep -qx "10" "$FAKEYAD_PROGRESS"
	grep -qx "80" "$FAKEYAD_PROGRESS"
}

@test "dlCheck: no progress bar from a subshell of the StatusWindow" {
	setup_progress_fakes
	subshellTask() { ( progressTask ); }

	run StatusWindow "Downloading test thing" subshellTask "TestStatus"
	[ "$status" -eq 0 ]
	run ! grep -q -- "--auto-close" "$FAKEYAD_CALLS"
	no_window_left_open
}

@test "dlCheck: a download of unknown size shows a pulsating bar" {
	setup_progress_fakes
	DLCHECK_FIXTURE="$TG_FIXTURES/wget-show-progress-nosize.txt"

	run StatusWindow "Downloading test thing" progressTask "TestStatus"
	[ "$status" -eq 0 ]
	[ "$(cat "$DLCHECK_DEST")" = 'downloaded content' ]
	run grep -c -- "--progress --pulsate --auto-close" "$FAKEYAD_CALLS"
	[ "$output" -eq 1 ]
	no_window_left_open
}

@test "dlCheck: closing the progress bar cancels the download" {
	setup_progress_fakes
	export FAKEYAD_CLOSE=1
	# a slow download that keeps reporting progress
	fakeProgressWget() {
		local DEST="" I
		if [ "$1" = --help ]; then
			echo "       --show-progress             display the progress bar in any verbosity mode"
			return 0
		fi
		while [ "$#" -gt 0 ]; do
			case "$1" in -O) DEST="$2"; shift 2 ;; *) shift ;; esac
		done
		for I in $(seq 1 99); do
			printf '/dev/null  %s%%[=>   ]  %sK  1MB/s\r' "$I" "$I" >&2
			command sleep 0.1
		done
		printf '%s' 'downloaded content' > "$DEST"
	}

	SECONDS=0
	run StatusWindow "Downloading test thing" progressTask "TestStatus"
	[ "$status" -ne 0 ]
	[ "$SECONDS" -lt 5 ]
	[ ! -e "$DLCHECK_DEST" ]
	[ -z "$(find "$BATS_TEST_TMPDIR" -name '*.part.*' -print)" ]
	grep -q "cancelling the download" "$DLCHECK_LOG"
	# cancelled, not failed
	grep -q "Download of 'https://example.invalid/archive' cancelled" "$DLCHECK_LOG"
	run ! grep -q "^ERROR" "$DLCHECK_LOG"
	no_window_left_open
}

@test "dlCheck: the progress bar gets every update, including the first" {
	setup_progress_fakes

	run StatusWindow "Downloading test thing" progressTask "TestStatus"
	[ "$status" -eq 0 ]
	[ "$(cat "$FAKEYAD_PROGRESS")" = "0
# 0%  0 --.-KB/s
23
# 23%  559.64K 2.72MB/s
100
# 100%  2.29M 7.82MB/s in 0.3s" ]

	: > "$FAKEYAD_PROGRESS"
	DLCHECK_FIXTURE="$TG_FIXTURES/wget-show-progress-nosize.txt"
	run StatusWindow "Downloading test thing" progressTask "TestStatus"
	[ "$status" -eq 0 ]
	# a blank text replaces the bar's "0 %"
	[ "$(head -n 2 "$FAKEYAD_PROGRESS")" = "# 
pulse" ]
}

@test "dlCheck: a percentage progress bar never gets a pulse line" {
	setup_progress_fakes
	DLCHECK_FIXTURE="$BATS_TEST_TMPDIR/mixed-progress.txt"
	printf '%s\r' "/dev/null  10%[=>   ]  1K  1MB/s" "/dev/null      [ <=>  ]  2K  1MB/s" \
		"/dev/null  50%[==>  ]  5K  1MB/s" > "$DLCHECK_FIXTURE"

	run StatusWindow "Downloading test thing" progressTask "TestStatus"
	[ "$status" -eq 0 ]
	run grep -c -- "--progress --auto-close" "$FAKEYAD_CALLS"
	[ "$output" -eq 1 ]
	run grep -cx "pulse" "$FAKEYAD_PROGRESS"
	[ "$output" -eq 0 ]
	[ "$(head -n 1 "$FAKEYAD_PROGRESS")" = "10" ]
	grep -qx "50" "$FAKEYAD_PROGRESS"
	# the pulse line's size still updates the text
	grep -qx "# 2K 1MB/s" "$FAKEYAD_PROGRESS"
}

@test "dlCheck: a progress bar that fails to start does not cancel the download" {
	setup_progress_fakes
	local RC
	for RC in 1 127 139; do
		export FAKEYAD_FAIL="$RC"
		: > "$DLCHECK_LOG"
		rm -f -- "$DLCHECK_DEST"

		run StatusWindow "Downloading test thing" progressTask "TestStatus"
		[ "$status" -eq 0 ]
		[ "$(cat "$DLCHECK_DEST")" = 'downloaded content' ]
		grep -q "^WARN dlProgressWindow - Progress window failed (yad status $RC)" "$DLCHECK_LOG"
		run grep -c "cancel" "$DLCHECK_LOG"
		[ "$output" -eq 0 ]
		no_window_left_open
	done
}

@test "dlCheck: no progress bar when wget fails before its first update" {
	setup_progress_fakes
	DLCHECK_FIXTURE=/dev/null
	DLCHECK_WGET_RC=4

	run StatusWindow "Downloading test thing" progressTask "TestStatus"
	[ "$status" -eq 4 ]
	run ! grep -q -- "--auto-close" "$FAKEYAD_CALLS"
	# and the moving bar was not reopened
	run grep -c -- "--pulsate" "$FAKEYAD_CALLS"
	[ "$output" -eq 1 ]
	no_window_left_open
}

# StatusWindow's own bar: moving until a task reports a percentage.

@test "StatusWindow: the bar keeps moving while the command runs" {
	setup_progress_fakes
	slowTask() { command sleep 0.5; }

	run StatusWindow "Installing test thing" slowTask "TestStatus"
	[ "$status" -eq 0 ]
	run grep -c -- "--no-buttons --center --width=500 --fixed --borders=16 --progress --pulsate --text=Installing test thing..." "$FAKEYAD_CALLS"
	[ "$output" -eq 1 ]
	run ! grep -q -- "--geometry" "$FAKEYAD_CALLS"
	# a pulsating yad bar only moves when it reads a line
	[ "$(grep -cx "pulse" "$FAKEYAD_STATUS")" -ge 2 ]
	no_window_left_open
}

@test "StatusWindow: keeps the status of the command" {
	setup_progress_fakes
	failingTask() { return 7; }

	run StatusWindow "Installing test thing" failingTask "TestStatus"
	[ "$status" -eq 7 ]
	no_window_left_open
}

@test "statusProgress: a percentage swaps the moving bar for a percentage bar" {
	setup_progress_fakes
	stepTask() {
		command sleep 0.3
		statusProgress 25 "step 1 of 4"
		statusProgress 50 "step 2 of 4"
		command sleep 0.3
	}

	run StatusWindow "Installing test thing" stepTask "TestStatus"
	[ "$status" -eq 0 ]
	run grep -c -- "--progress --text=Installing test thing..." "$FAKEYAD_CALLS"
	[ "$output" -eq 1 ]
	run grep -c -- "--progress --pulsate --text=" "$FAKEYAD_CALLS"
	[ "$output" -eq 1 ]
	# the moving bar gets a blank text instead of its "0 %"
	[ "$(grep -vx "pulse" "$FAKEYAD_STATUS")" = "# 
25
# step 1 of 4
50
# step 2 of 4" ]
	no_window_left_open
}

@test "statusProgress: pulse goes back to the moving bar" {
	setup_progress_fakes
	# the pauses let every fake window record its call before it is replaced
	mixedTask() {
		command sleep 0.3
		statusProgress 100 "downloaded"
		command sleep 0.3
		statusProgress pulse "extracting"
		command sleep 0.3
	}

	run StatusWindow "Installing test thing" mixedTask "TestStatus"
	[ "$status" -eq 0 ]
	run grep -c -- "--progress --pulsate --text=" "$FAKEYAD_CALLS"
	[ "$output" -eq 2 ]
	grep -qx "# extracting" "$FAKEYAD_STATUS"
	no_window_left_open
}

@test "statusProgress: does nothing outside a StatusWindow and in its subshells" {
	setup_progress_fakes

	run statusProgress 50 "half"
	[ "$status" -eq 0 ]
	[ ! -s "$FAKEYAD_CALLS" ]

	subshellTask() { command sleep 0.3; ( statusProgress 50 "half" ); }
	run StatusWindow "Installing test thing" subshellTask "TestStatus"
	[ "$status" -eq 0 ]
	run grep -c -- "--progress" "$FAKEYAD_CALLS"
	[ "$output" -eq 1 ]
	no_window_left_open
}

@test "StatusWindow: closing the bar does not stop the command" {
	setup_progress_fakes
	export FAKEYAD_STATUSCLOSE=1
	closedTask() {
		command sleep 0.3
		statusProgress 50 "half"
		command sleep 0.3
		statusProgress 100 "done"
		touch "$BATS_TEST_TMPDIR/task.done"
	}

	run StatusWindow "Installing test thing" closedTask "TestStatus"
	[ "$status" -eq 0 ]
	[ -f "$BATS_TEST_TMPDIR/task.done" ]
}
