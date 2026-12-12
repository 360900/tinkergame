#!/usr/bin/env bash
# shellcheck source=/dev/null
# shellcheck disable=SC2034,SC2154,SC2153,SC2119,SC2120,SC1090
# (variables, assignments and function calls span the sourced lib/ modules, so
#  cross-module references are invisible to per-file analysis)
# TinkerGame library module -- sourced by the "tinkergame" entry point. Do not execute directly.

# Pull the repository in $1, or clone it from $2 first, with the clone options $3...
function gitUpdate {
	GITDIR="$1"
	GITURL="$2"
	if [ -d "$GITDIR/.git" ]; then
		writelog "INFO" "${FUNCNAME[0]} - Pulling '$GITURL' update in '$GITDIR'"

		if [ "$ONSTEAMDECK" -eq 1 ]; then
			LD_PRELOAD="/usr/lib/libcurl.so.4" "$GIT" --work-tree="$GITDIR" --git-dir="$GITDIR/.git" pull --ff-only &> "$STLSHM/${FUNCNAME[0]}-SteamDeck-${GITDIR##*/}"
		else
			"$GIT" --work-tree="$GITDIR" --git-dir="$GITDIR/.git" pull --ff-only &> "$STLSHM/${FUNCNAME[0]}-${GITDIR##*/}"
		fi
	else
		mkProjDir "$GITDIR"
		writelog "INFO" "${FUNCNAME[0]} - Cloning '$GITURL' in '$GITDIR'"

		if [ "$ONSTEAMDECK" -eq 1 ]; then
			LD_PRELOAD="/usr/lib/libcurl.so.4" "$GIT" clone "${@:3}" "$GITURL" "$GITDIR" &> "$STLSHM/${FUNCNAME[0]}-SteamDeck-${GITDIR##*/}"
		else
			"$GIT" clone "${@:3}" "$GITURL" "$GITDIR" &> "$STLSHM/${FUNCNAME[0]}-${GITDIR##*/}"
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
	[ -n "$TGLATEST" ] && tgVersionNewer "$TGLATEST" "$PROGVERS" && ! tgSkipped "$TGLATEST" && echo "$TGLATEST"
}

# Succeeds when the user skipped release $1.
function tgSkipped {
	[ "$1" == "$(head -n1 "$TGSKIPFILE" 2>/dev/null)" ]
}

# Asks GitHub for the newest TinkerGame release and notifies once when it is
# newer than the running version. Reads the latest-release redirect: the API
# allows 60 requests an hour per IP, shared with Proton downloads and other apps.
function checkTgUpdate {
	local TGLATEST
	[ "$CHECKTGUPDATE" == "1" ] || return 0
	# wget prints the redirect target, wget2 the URL of every response
	TGLATEST="$("$WGET" --spider --timeout=10 "$PROJECTPAGE/releases/latest" 2>&1 | grep -o "$PROJECTPAGE/releases/tag/[^] ]*" | head -n1)"
	TGLATEST="${TGLATEST##*/}"
	# it ends up in URLs, file names and dialog markup
	if [[ ! "$TGLATEST" =~ ^v[0-9][0-9A-Za-z.-]*$ ]]; then
		writelog "SKIP" "${FUNCNAME[0]} - Could not find the newest $PROGNAME release"
		return 0
	fi

	if tgVersionNewer "$TGLATEST" "$PROGVERS" && ! tgSkipped "$TGLATEST"; then
		writelog "INFO" "${FUNCNAME[0]} - $PROGNAME $TGLATEST is available, running $PROGVERS"
		if [ "$TGLATEST" != "$(head -n1 "$TGLATESTFILE" 2>/dev/null)" ]; then notiShow "$(strFix "$NOTY_TGUPDATE" "$PROGNAME" "$TGLATEST")"; fi
	else
		writelog "INFO" "${FUNCNAME[0]} - No newer $PROGNAME release than $PROGVERS found"
	fi
	mkProjDir "${TGLATESTFILE%/*}"
	printf '%s\n' "$TGLATEST" > "$TGLATESTFILE"
}

# Runs checkTgUpdate in the background, once per run.
function checkTgUpdateOnce {
	[ -z "$TGUPCHECKED" ] || return 0
	TGUPCHECKED=1
	checkTgUpdate &
}

# Prints the app that installed the TinkerGame copy in $1, if one did.
function tgManagedBy {
	if [ -f "$1/.protonplus" ]; then
		echo "ProtonPlus"
	elif [ -f "$1/VERSION.txt" ]; then
		echo "ProtonUp-Qt"
	else
		return 1
	fi
}

# Sets TGMGRCMD to the command that opens app $1, if it is installed.
function tgMgrCmd {
	local BIN ID
	case "$1" in
		ProtonPlus) BIN="protonplus" ID="com.vysp3r.ProtonPlus" ;;
		ProtonUp-Qt) BIN="protonup-qt" ID="net.davidotek.pupgui2" ;;
		*) return 1 ;;
	esac
	TGMGRCMD=()
	if command -v "$BIN" >/dev/null; then
		TGMGRCMD=("$BIN")
	elif command -v flatpak >/dev/null && LD_LIBRARY_PATH="" flatpak info "$ID" &>/dev/null; then
		TGMGRCMD=(flatpak run "$ID")
	fi
	[ "${#TGMGRCMD[@]}" -gt 0 ]
}

# Sets TGUPMETHOD to how this copy was installed (git, pacman, user or root)
# and TGUPDIR to its checkout or prefix, or TGUPMGR to the app that installed
# it. Fails when TinkerGame can't update it.
function tgInstallMethod {
	TGUPMETHOD=""
	TGUPDIR="${TG_LIBDIR%/lib}"
	if TGUPMGR="$(tgManagedBy "$TGUPDIR")"; then
		: # updating is up to that app
	elif [ -d "$TGUPDIR/.git" ]; then
		TGUPMETHOD="git"
	elif command -v pacman >/dev/null && pacman -Qqo "$TG_ENTRYPOINT" &>/dev/null; then
		command -v makepkg >/dev/null && command -v pkexec >/dev/null && TGUPMETHOD="pacman"
	elif { command -v dpkg >/dev/null && dpkg -S "$TG_ENTRYPOINT" &>/dev/null; } || { command -v rpm >/dev/null && rpm -qf "$TG_ENTRYPOINT" &>/dev/null; }; then
		: # owned by another package manager
	elif [ "$TGUPDIR" != "${TGUPDIR%/share/tinkergame}" ] && command -v make >/dev/null; then
		TGUPDIR="${TGUPDIR%/share/tinkergame}"
		if [ -w "$TGUPDIR/bin" ] && [ -w "$TGUPDIR/share/tinkergame" ]; then
			TGUPMETHOD="user"
		elif command -v pkexec >/dev/null; then
			TGUPMETHOD="root"
		fi
	fi
	writelog "INFO" "${FUNCNAME[0]} - Install method '${TGUPMETHOD:-${TGUPMGR:-none}}' in '$TGUPDIR'"
	[ -n "$TGUPMETHOD" ]
}

# Prints the commands tgSelfUpdate runs for release $1.
function tgUpdateCmd {
	local DIR="${TGUPDIR/#"$HOME"/"~"}" DL="wget $PROJECTPAGE/archive/refs/tags/$1.tar.gz"
	case "$TGUPMETHOD" in
		git)	echo "git -C $DIR pull --ff-only" ;;
		pacman)	printf '%s\n' "$DL" "makepkg -fd" "pkexec pacman -U tinkergame-*.pkg.tar.*" ;;
		user)	printf '%s\n' "$DL" "make install PREFIX=$DIR" ;;
		root)	printf '%s\n' "$DL" "pkexec make install PREFIX=$DIR" ;;
	esac
}

# Installs release $1 the way tgInstallMethod found, logging to TGUPDLOG.
function tgSelfUpdate {
	local TAG="$1" WORK RC=0
	TGUPDLOG="$STLSHM/${FUNCNAME[0]}.log"
	writelog "INFO" "${FUNCNAME[0]} - Updating to $TAG via '$TGUPMETHOD', log in '$TGUPDLOG'"
	if [ "$TGUPMETHOD" == "git" ]; then
		gitUpdate "$TGUPDIR" "$PROJECTPAGE" || RC=$?
		cat "$STLSHM"/gitUpdate*-"${TGUPDIR##*/}" > "$TGUPDLOG" 2>/dev/null
		return "$RC"
	fi

	mkProjDir "$STLDLDIR"
	WORK="$(mktemp -d "$STLDLDIR/tinkergame-update.XXXXXX")" || return 1
	(
		set -e
		cd "$WORK"
		# named like the PKGBUILD source, so makepkg takes it instead of downloading again
		"$WGET" -q "$PROJECTPAGE/archive/refs/tags/$TAG.tar.gz" -O "$TAG.tar.gz"
		mkdir tg
		tar -xzf "$TAG.tar.gz" -C tg --strip-components=1
		case "$TGUPMETHOD" in
			pacman)
				cp tg/packaging/arch/PKGBUILD .
				PKGDEST="$WORK/pkg" makepkg -fd --noconfirm
				pkexec pacman -U --noconfirm "$WORK"/pkg/tinkergame-[0-9]*.pkg.tar.*
				;;
			user) make -C tg install PREFIX="$TGUPDIR" ;;
			root) pkexec "$(command -v make)" -C "$WORK/tg" install PREFIX="$TGUPDIR" ;;
		esac
	) &> "$TGUPDLOG" || RC=$?
	rm -rf "$WORK"
	writelog "INFO" "${FUNCNAME[0]} - Finished with exit code $RC"
	return "$RC"
}
