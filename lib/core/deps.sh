#!/usr/bin/env bash
# shellcheck source=/dev/null
# shellcheck disable=SC2034,SC2154,SC2153,SC2119,SC2120,SC1090
# (variables, assignments and function calls span the sourced lib/ modules, so
#  cross-module references are invisible to per-file analysis)
# TinkerGame library module -- sourced by the "tinkergame" entry point. Do not execute directly.

# .7z extractor: bsdtar (libarchive) or 7-Zip, whichever is installed
function find7zX {
	command -v "$BSDTAR" 7z "$SEVZA" 7zz 2>/dev/null | head -n1
}

# extract the .7z $1 into $2
function extract7z {
	local X
	X="$(find7zX)"
	case "${X##*/}" in
		"") return 1 ;;
		"$BSDTAR") "$X" -xf "$1" -C "$2" ;;
		*) "$X" x -y -o"$2" "$1" >/dev/null ;;
	esac
}

function tgHaveXdo {
	# xdotool is optional: only window automation features (toggling windows,
	# picking or focusing the game window, IGCS, the UUU patch, side-by-side
	# VR, pausing from the tray) use it. $1 names the feature for the log.
	if [ -x "$(command -v "$XDO")" ]; then
		return 0
	fi
	writelog "SKIP" "${FUNCNAME[1]} - '$XDO' is not installed - skipping ${1:-this feature}"
	return 1
}

function checkIntDeps {

	if [ "$SKIPINTDEPCHECK" -eq 1 ] || [ "$1" == "yad" ]; then
		writelog "INFO" "${FUNCNAME[0]} - Skipping dependency check for internally used programs"
	else
		DEPSMISSING=0

		while read -r INTDEP; do
			if [ ! -x "$(command -v "${!INTDEP}")" ]; then
				writelog "ERROR" "${FUNCNAME[0]} - ${!INTDEP} not found!" "E"
				notiShow "$(strFix "$NOTY_NOTFOUND" "${!INTDEP}")"
				DEPSMISSING=1
			fi
		done <<< "$(sed -n "/^#STARTINTDEPS/,/^#ENDINTDEPS/p;/^#ENDINTDEPS/q" "$TGSRC_COMMON" | grep -v "^#" | cut -d '=' -f1)"

		if [ -z "$(find7zX)" ]; then
			writelog "ERROR" "${FUNCNAME[0]} - $BSDTAR or 7z not found!" "E"
			notiShow "$(strFix "$NOTY_NOTFOUND" "$BSDTAR/7z")"
			DEPSMISSING=1
		fi

		if [ -z "$YAD" ]; then
			YAD="$(command -v "yad")"
		fi

		if [ -n "$YAD" ] && [ ! -f "$YAD" ]; then
			OYAD="$YAD"
			writelog "WARN" "${FUNCNAME[0]} - Configured YAD '$YAD' was not found!  Trying to find in in a new location" "E"
			NYAD="$(command -v "yad")"
			if [ -n "$NYAD" ] && [ "$NYAD" != "$OYAD" ];then
				writelog "INFO" "${FUNCNAME[0]} - Updating YAD from '$OYAD' to '$NYAD'" "E"
				YAD="$NYAD"
				touch "$FUPDATE"
				updateConfigEntry "YAD" "$NYAD" "$STLDEFGLOBALCFG"
			else
				writelog "WARN" "${FUNCNAME[0]} - Could not find a new $YAD version" "E"
			fi
		fi

		if [ ! -x "$(command -v "$YAD")" ]; then
			DEPSMISSING=1
			writelog "ERROR" "${FUNCNAME[0]} - Yad dependency ('$YAD') was not found! Check '${PROGCMD} --help' for alternatives and/or read '$PROJECTPAGE/wiki/Yad'" "E"
			notiShow "$(strFix "$NOTY_NOTFOUND" "$YAD")"
		fi


		if [ ! -x "$(command -v "steam")" ] && [ "$INFLATPAK" -eq 0 ]; then
			DEPSMISSING=1
			writelog "ERROR" "${FUNCNAME[0]} - Steam not found" "E"
		fi

		setAwkBin

		if [ "$ONSTEAMDECK" -eq 1 ]; then
			writelog "INFO" "${FUNCNAME[0]} - Skipping yad version check on SteamDeck"
		else
			MINYAD="7.2"
			YADVER="0"

			if [ -f "$YAD" ]; then
				YADVER="$("$YAD" --version | tail -n1 | cut -d ' ' -f1)"
				writelog "INFO" "${FUNCNAME[0]} - Result of version check for yad binary '$YAD' is '$YADVER'"
			fi

			if [ -z "$YADVER" ]; then
				# yad is installed but would not report a version. That happens when it
				# is started before the display is ready -- a systemd user unit at login
				# gets a DISPLAY that does not answer yet, yad exits, and the probe
				# reads back nothing. "Could not determine" is not "too old", and
				# treating it as such aborts commands that never open a window.
				writelog "WARN" "${FUNCNAME[0]} - Could not read a version from yad '$YAD' - continuing without the version check" "E"
			elif [ "$(printf '%s\n' "$MINYAD" "$YADVER" | sort -V | head -n1)" != "$MINYAD" ]; then
				writelog "ERROR" "${FUNCNAME[0]} - Yad version '$YADVER' is too old. You need to update to at least '$MINYAD'" "E"
				notiShow "$(strFix "$NOTY_NOTFOUND2" "$YADVER" "$MINYAD")"
				if ! isHelpOrVersionArg "$1"; then
					exit
				fi
			else
				# If the Yad version is valid, and if we don't have Yad in the config file currently, write it out
				if [ -f "$YAD" ] && grep -q "YAD=\"\"" "$STLDEFGLOBALCFG"; then
					writelog "INFO" "${FUNCNAME[0]} - Internal Yad variable is '$YAD' but Yad is not defined in the Global Config, updating with Yad variable value..."

					touch "$FUPDATE"
					updateConfigEntry "YAD" "$YAD" "$STLDEFGLOBALCFG"
				else
					writelog "INFO" "${FUNCNAME[0]} - Yad is set correctly in the Global Config, nothing to do."
				fi
			fi
		fi

		if [ "$DEPSMISSING" -eq 1 ]; then
			writelog "ERROR" "${FUNCNAME[0]} - Above programs need to be installed to use '${PROGNAME,,}'" "E"
			writelog "ERROR" "${FUNCNAME[0]} The dependency check can be disabled by enabling 'SKIPINTDEPCHECK' - exiting now" "E"
			if ! isHelpOrVersionArg "$1"; then
				exit
			fi
		fi
	fi
}

#####################################################
### CORE LAUNCH START ###

