#!/usr/bin/env bash
# shellcheck source=/dev/null
# shellcheck disable=SC2034,SC2154,SC2153,SC2119,SC2120,SC1090
# (variables, assignments and function calls span the sourced lib/ modules, so
#  cross-module references are invisible to per-file analysis)
# TinkerGame library module -- sourced by the "tinkergame" entry point. Do not execute directly.

function gitUpdate {
	GITDIR="$1"
	GITURL="$2"
	if [ -d "$GITDIR/.git" ]; then
		writelog "INFO" "${FUNCNAME[0]} - Pulling '$GITURL' update in '$GITDIR'"

		if [ "$ONSTEAMDECK" -eq 1 ]; then
			LD_PRELOAD="/usr/lib/libcurl.so.4" "$GIT" --work-tree="$GITDIR" --git-dir="$GITDIR/.git" pull --rebase=false &> "$STLSHM/${FUNCNAME[0]}-SteamDeck-${GITDIR##*/}"
		else
			"$GIT" --work-tree="$GITDIR" --git-dir="$GITDIR/.git" pull --rebase=false &> "$STLSHM/${FUNCNAME[0]}-${GITDIR##*/}"
		fi
	else
		mkProjDir "$GITDIR"
		writelog "INFO" "${FUNCNAME[0]} - Cloning '$GITURL' in '$GITDIR'"

		if [ "$ONSTEAMDECK" -eq 1 ]; then
			LD_PRELOAD="/usr/lib/libcurl.so.4" "$GIT" clone "$GITURL" "$GITDIR" &> "$STLSHM/${FUNCNAME[0]}-SteamDeck-${GITDIR##*/}"
		else
			"$GIT" clone "$GITURL" "$GITDIR" &> "$STLSHM/${FUNCNAME[0]}-${GITDIR##*/}"
		fi
	fi
}

function fetchGitHubTags {
    PROJURL="$1"
    N="$2"

    RELEASESURL="${PROJURL}/releases"
    TAGSURL="${PROJURL}/tags"

    TAGSGREP="${RELEASESURL#"$GHURL"}/tag"

    mapfile -t BASETAGS < <("$WGET" -q "${TAGSURL}" -O - 2> >(grep -v "SSL_INIT") | grep -oE "${TAGSGREP}[^\"]+" | sort -urV | grep -m "$N" "$TAGSGREP")
    for TAG in "${BASETAGS[@]}"; do
        basename "$TAG"
    done
}

# Just for fun ;)
function getSeasonalGreeting {
	CURRDATE="$( date +"%d-%m" )"
	if [ "$CURRDATE" = "25-12" ];then
		echo "Happy Holidays!"
	elif [ "$CURRDATE" = "31-12" ] || [ "$CURRDATE" = "01-01" ]; then
		echo "Happy New Year!"
	elif [ "$CURRDATE" = "31-10" ]; then
		TM="$( date +"%H:%M" )"
		if [ "$TM" = "00:00" ]; then
			echo "Happy Halloween, it's the witching hour!"
		else
			echo "Happy Halloween!"
		fi
	fi
}


# Succeeds when version A is newer than version B ("v1.2.3" or
# "v1.2.3-beta.4"; a final release is newer than its prereleases).
function tgVersionNewer {
	local A="${1#v}" B="${2#v}" ACORE BCORE APRE BPRE
	ACORE="${A%%-*}"; BCORE="${B%%-*}"
	[ "$A" != "$ACORE" ] && APRE="${A#*-}"
	[ "$B" != "$BCORE" ] && BPRE="${B#*-}"

	if [ "$ACORE" != "$BCORE" ]; then
		[ "$(printf '%s\n%s\n' "$ACORE" "$BCORE" | sort -V | tail -n1)" == "$ACORE" ]
	elif [ "$APRE" == "$BPRE" ]; then
		return 1
	elif [ -z "$APRE" ]; then
		return 0
	elif [ -z "$BPRE" ]; then
		return 1
	else
		[ "$(printf '%s\n%s\n' "$APRE" "$BPRE" | sort -V | tail -n1)" == "$APRE" ]
	fi
}

# Prints the newest known TinkerGame release when it is newer than the
# running one. Uses the cache written by checkTgUpdate, never the network.
function getTgUpdate {
	local TGLATEST
	[ "$CHECKTGUPDATE" == "1" ] || return 1
	[ -f "$TGLATESTFILE" ] || return 1
	TGLATEST="$(head -n1 "$TGLATESTFILE")"
	[ -n "$TGLATEST" ] && tgVersionNewer "$TGLATEST" "$PROGVERS" && echo "$TGLATEST"
}

# At most once a day, ask GitHub for the newest TinkerGame release and
# notify when it is newer than the running version.
function checkTgUpdate {
	local TGLATEST
	[ "$CHECKTGUPDATE" == "1" ] || return 0
	if [ -f "$TGLATESTFILE" ] && ! test "$(find "$TGLATESTFILE" -mmin +1440)"; then
		writelog "SKIP" "${FUNCNAME[0]} - Checked for a new $PROGNAME release less than a day ago"
		return 0
	fi

	mkProjDir "${TGLATESTFILE%/*}"
	TGLATEST="$("$WGET" -q --timeout=10 "${AGHURL}/repos/${PROJECTPAGE#"$GHURL/"}/releases/latest" -O - 2>/dev/null | grep -o '"tag_name": *"[^"]*"' | head -n1 | cut -d '"' -f4)"
	# an empty file still counts as today's check, so being offline costs no time on every launch
	printf '%s\n' "$TGLATEST" > "$TGLATESTFILE"

	if [ -n "$TGLATEST" ] && tgVersionNewer "$TGLATEST" "$PROGVERS"; then
		writelog "INFO" "${FUNCNAME[0]} - $PROGNAME $TGLATEST is available, running $PROGVERS"
		notiShow "$(strFix "$NOTY_TGUPDATE" "$PROGNAME" "$TGLATEST")"
	else
		writelog "INFO" "${FUNCNAME[0]} - No newer $PROGNAME release than $PROGVERS found"
	fi
}
