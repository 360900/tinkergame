#!/usr/bin/env bash
# shellcheck source=/dev/null
# shellcheck disable=SC2034,SC2154,SC2153,SC2119,SC2120,SC1090
# (variables, assignments and function calls span the sourced lib/ modules, so
#  cross-module references are invisible to per-file analysis)
# TinkerGame library module -- sourced by the "tinkergame" entry point. Do not execute directly.

# Frame generation and upscaling through MAKO Renderer, an open Vulkan layer: the game starts through
# 'mako-launch' with a MAKO profile and launcher config TinkerGame writes from the per-game MAKO* options.
# MAKO reloads the profile while the game runs, so saving the MAKO menu applies most settings live.
# The standalone Renderer is installed into ~/.local on first use and kept up to date.

MAKOPROFILE="TinkerGame"
MAKOFGOPTS="off!fixed!adaptive"
MAKOMODELOPTS="mako-fg!lsfg!lsfg-performance"
MAKOQUALITYOPTS="quality!balanced!performance!extra-performance"
MAKOSCALEOPTS="$NON!mako!native!ls1!ls1-performance"
MAKOSCALEFACTOROPTS="1.25!1.33!1.5!1.75!2.0"

# The standalone installer puts mako-launch into ~/.local/bin, which is often not in PATH for Steam, so check there as well
function findMakoLaunch {
	if command -v "$MAKOLAUNCH" 2>/dev/null; then
		return 0
	elif [ -x "$MAKOUSERDIR/bin/$MAKOLAUNCH" ]; then
		echo "$MAKOUSERDIR/bin/$MAKOLAUNCH"
	else
		return 1
	fi
}

# MAKO Renderer releases are x86_64 only
function makoSupported {
	[ "$(uname -m)" == "x86_64" ]
}

# installed, or TinkerGame can install it
function haveMako {
	findMakoLaunch >/dev/null || makoSupported
}

# Version of the standalone Renderer, if TinkerGame may update it: not a distribution package or MAKO Decky's
function makoUserVersion {
	local STATE="$MAKOUSERDIR/share/mako-render/active-renderer.json"
	[ "$(findMakoLaunch)" == "$MAKOUSERDIR/bin/$MAKOLAUNCH" ] || return 1
	[ "$("$JQ" -r '.owner // empty' "$STATE" 2>/dev/null)" == "standalone" ] || return 1
	"$JQ" -r '.version // empty' "$STATE" 2>/dev/null
}

# Prints the newest Renderer release as 'version<TAB>archive URL<TAB>sha256', cached for a day
function makoLatestRelease {
	local REL
	if [ -s "$MAKOLATESTFILE" ] && ! test "$(find "$MAKOLATESTFILE" -mmin +1440)" && [ -z "$1" ]; then
		head -n1 "$MAKOLATESTFILE"
		return
	fi

	# Renderer and Decky plugin releases share the repository, so 'releases/latest' can be either
	REL="$("$WGET" -q --timeout=15 "$AGHURL/repos/${MAKOPROJURL#"$GHURL/"}/releases?per_page=30" -O - 2>/dev/null | "$JQ" -r '
		[.[] | select(.draft == false and .prerelease == false and (.tag_name | startswith("render-v")))][0].assets[]?
		| select(.name | test("^MAKO-Renderer-v[0-9][0-9.]*-linux\\.tar\\.xz$"))
		| [(.name | ltrimstr("MAKO-Renderer-v") | rtrimstr("-linux.tar.xz")), .browser_download_url, (.digest // "" | ltrimstr("sha256:"))]
		| @tsv' 2>/dev/null | head -n1)"
	mkProjDir "${MAKOLATESTFILE%/*}"
	# an empty file still counts as today's check, so being offline costs no time on every launch
	printf '%s\n' "$REL" > "$MAKOLATESTFILE"
	echo "$REL"
}

# Version of a newer release than the installed standalone Renderer
function makoUpdate {
	local CUR NEW
	CUR="$(makoUserVersion)" || return 1
	NEW="$(makoLatestRelease | cut -f1)"
	[ -n "$NEW" ] && { [ -z "$CUR" ] || tgVersionNewer "$NEW" "$CUR"; } && echo "$NEW"
}

# Downloads the newest Renderer release, verifies it and installs it into ~/.local with its own installer
function makoInstall {
	local VER URL SUM ARC WORK RC=0
	makoSupported || return 1
	IFS=$'\t' read -r VER URL SUM <<< "$(makoLatestRelease force)"
	if [ -z "$URL" ]; then
		writelog "ERROR" "${FUNCNAME[0]} - Could not find a MAKO Renderer release on '$MAKOPROJURL'"
		notiShow "$(strFix "$NOTY_MAKOINSTALLFAIL" "$MAKOINSTLOG")" "X"
		return 1
	fi

	mkProjDir "$MAKODLDIR"
	ARC="$MAKODLDIR/${URL##*/}"
	notiShow "$(strFix "$NOTY_MAKOINSTALL" "$VER")"
	writelog "INFO" "${FUNCNAME[0]} - Installing MAKO Renderer $VER from '$URL'"
	if [ -n "$SUM" ]; then
		dlCheck "$URL" "$ARC" "sha256sum" "Downloading '${URL##*/}'" "$SUM" || RC=$?
	else
		dlCheck "$URL" "$ARC" "X" "Downloading '${URL##*/}'" || RC=$?
	fi

	if [ "$RC" -eq 0 ]; then
		WORK="$(mktemp -d "$MAKODLDIR/install.XXXXXX")" || return 1
		{
			tar -xJf "$ARC" -C "$WORK" &&
			MAKO_INSTALL_PREFIX="$MAKOUSERDIR" MAKO_INSTALLER_ASSUME_YES=1 MAKO_INSTALLER_NO_LAUNCH=1 "$WORK/Install MAKO Renderer" --install
		} &> "$MAKOINSTLOG" || RC=$?
		rm -rf "$WORK"
	fi
	rm -f "$ARC"

	if [ "$RC" -ne 0 ]; then
		writelog "ERROR" "${FUNCNAME[0]} - Installing MAKO Renderer failed with exit code $RC, see '$MAKOINSTLOG'"
		notiShow "$(strFix "$NOTY_MAKOINSTALLFAIL" "$MAKOINSTLOG")" "X"
		return "$RC"
	fi

	# compile the MAKO FG shaders now, so the first game doesn't wait for them; returns at once when cached
	if [ -x "$MAKOUSERDIR/bin/mako-cli" ]; then
		nohup "$MAKOUSERDIR/bin/mako-cli" prepare-mako-fg --background </dev/null &>/dev/null &
	fi
	writelog "INFO" "${FUNCNAME[0]} - Installed MAKO Renderer $VER"
	notiShow "$(strFix "$NOTY_MAKOINSTALLED" "$VER")"
}

# $1 if it is an integer from $2 to $3, else $4
function makoInt {
	if [[ "$1" =~ ^[0-9]+$ ]] && [ "$1" -ge "$2" ] && [ "$1" -le "$3" ]; then echo "$1"; else echo "$4"; fi
}

# $1 if it is one of the '!' separated $3, else $2
function makoEnum {
	if [[ "!$3!" == *"!$1!"* ]]; then echo "$1"; else echo "$2"; fi
}

# default of option $1: the user's default template, else the built-in one
function makoDefault {
	local VAL
	VAL="$(grep -m1 "^$1=" "$STLDEFGAMECFG" 2>/dev/null | cut -d '"' -f2)"
	[ -n "$VAL" ] || VAL="$(unset "$1"; setDefaultCfgValues default_template; echo "${!1}")"
	echo "$VAL"
}

function makoBool {
	if [[ "$1" =~ ^(1|TRUE)$ ]]; then echo "true"; else echo "false"; fi
}

# percent as a TOML float, e.g. 80 -> 0.80
function makoPct {
	printf '%d.%02d' "$(( $1 / 100 ))" "$(( $1 % 100 ))"
}

# refresh rate of the primary (else first) active display in Hz
function makoRefreshRate {
	# shellcheck disable=SC2016 # awk program
	"$XRANDR" --current 2>/dev/null | "$AWKBIN" '
		/ connected/ { p = / primary / }
		/\*/ && (p || !r) { for (i = 2; i <= NF; i++) if ($i ~ /\*/) { r = $i + 0; if (p) exit } }
		END { if (r) printf "%d\n", r + 0.5 }'
}

# Writes the MAKO profile $1 and launcher config $2 from the MAKO* options of the loaded game config.
# Atomic, as a running game reloads the profile on change.
function makoWriteConfig {
	local CFG="$1" LCFG="$2" USERLCFG FG MULT REFRESH TARGET CAP MODEL SCALE FACTOR
	FG="$(makoEnum "$MAKOFG" "fixed" "$MAKOFGOPTS")"
	MULT="$(makoInt "$MAKOMULT" 2 5 2)"
	REFRESH="$(makoRefreshRate)"
	TARGET="$(makoInt "$MAKOTARGET" 10 1000 "$(makoInt "$REFRESH" 10 1000 60)")"
	CAP="$(makoInt "$MAKOFPSCAP" 0 1000 0)"
	# 'auto' caps the game at refresh / multiplier, which keeps generated frames evenly paced
	if [ "$MAKOFPSCAP" == "auto" ] && [ "$FG" == "fixed" ] && [ -n "$REFRESH" ]; then
		CAP="$(( REFRESH / MULT ))"
	fi
	MODEL="$(makoEnum "$MAKOMODEL" "mako-fg" "$MAKOMODELOPTS")"
	SCALE="$(makoEnum "$MAKOSCALE" "$NON" "$MAKOSCALEOPTS")"
	FACTOR="${MAKOSCALEFACTOR/,/.}"
	[[ "$FACTOR" =~ ^(1(\.[0-9]{1,2})?|2(\.0{1,2})?)$ ]] || FACTOR="1.5"
	[[ "$FACTOR" == *.* ]] || FACTOR+=".0"

	mkProjDir "${CFG%/*}"
	cat > "$CFG.tmp" <<-EOF
		# written by $PROGNAME from '$STLGAMECFG' - change it in the $PROGNAME MAKO menu
		version = 2

		[global]
		allow_fp16 = true

		[[profile]]
		name = "$MAKOPROFILE"
		frame_generation_provisioned = $( [ "$FG" == "off" ] && echo false || echo true )
		frame_generation_enabled = $( [ "$FG" == "off" ] && echo false || echo true )
		multiplier = $MULT
		adaptive = $( [ "$FG" == "adaptive" ] && echo true || echo false )
		target_fps = $TARGET
		adaptive_target_refresh_rate = $( [ "$MAKOTARGET" == "auto" ] && echo true || echo false )
		adaptive_max_multiplier = $(makoInt "$MAKOMAXMULT" 2 5 3)
		base_fps_cap = $CAP
		frame_generation_model = '$( [ "$MODEL" == "mako-fg" ] && echo mako-fg || echo lossless-scaling )'
		performance_mode = $( [ "$MODEL" == "lsfg-performance" ] && echo true || echo false )
		mako_fg_mode = '$(makoEnum "$MAKOQUALITY" "balanced" "$MAKOQUALITYOPTS")'
		flow_scale = $(makoPct "$(makoInt "$MAKOFLOW" 25 100 80)")
		ultra_performance = $(makoBool "$MAKOULTRA")
		dynamic_cadence_recovery = $(makoBool "$MAKOCADENCE")
		scaling_enabled = $( [ "$SCALE" == "$NON" ] && echo false || echo true )
		scaling_method = '$( [ "$SCALE" == "$NON" ] && echo mako || echo "$SCALE" )'
		scaling_factor = $FACTOR
		scaling_sharpness = $(makoPct "$(makoInt "$MAKOSHARP" 0 100 80)")
		scaling_supersampling = $(makoBool "$MAKOSUPERSAMPLE")
		anti_lag = $(makoBool "$MAKOANTILAG")
		gpu_headroom_percent = $(makoEnum "$MAKOHEADROOM" 0 "0!5!10!15!20")
		swapchain_image_count_compatibility = $(makoBool "$MAKOSWAPCOMPAT")
		mailbox_presentation_compatibility = $(makoBool "$MAKOMAILBOX")
		overlay = $(makoBool "$MAKOOVERLAY")
	EOF
	mv -f "$CFG.tmp" "$CFG"

	# keep the user's other launcher settings, e.g. force_alsa_audio
	USERLCFG="${XDG_CONFIG_HOME:-$HOME/.config}/mako-render/launcher.conf"
	{
		grep -vE '^[[:space:]]*(version|disable_hdr_exposure|disable_steam_overlay|enable_zink)[[:space:]]*=' "$USERLCFG" 2>/dev/null || :
		echo "version=1"
		echo "disable_hdr_exposure=$( [ "$(makoBool "$MAKOHDR")" == "true" ] && echo 0 || echo 1 )"
		echo "disable_steam_overlay=$( [ "$(makoBool "$MAKOSTEAMOVERLAY")" == "true" ] && echo 0 || echo 1 )"
		echo "enable_zink=$( [ "$(makoBool "$USEZINK")" == "true" ] && echo 1 || echo 0 )"
	} > "$LCFG.tmp"
	mv -f "$LCFG.tmp" "$LCFG"
}

# Sets MAKOC to the mako-launch command when USEMAKO is enabled, installing or updating MAKO Renderer
# when needed, and exports the per-game MAKO profile to it
function setMakoCmd {
	local MAKONEW
	MAKOC=""
	[ "$USEMAKO" -eq 1 ] || return 0

	if ! findMakoLaunch >/dev/null && makoSupported; then
		writelog "INFO" "${FUNCNAME[0]} - '$MAKOLAUNCH' not found - installing MAKO Renderer"
		makoInstall
	elif [ "${MAKOAUTOUPDATE:-1}" -eq 1 ] && MAKONEW="$(makoUpdate)"; then
		writelog "INFO" "${FUNCNAME[0]} - Updating MAKO Renderer to $MAKONEW"
		makoInstall
	fi

	MAKOC="$(findMakoLaunch || true)"
	if [ -z "$MAKOC" ]; then
		writelog "WARN" "${FUNCNAME[0]} - Disabling 'USEMAKO' because '$MAKOLAUNCH' was not found"
		notiShow "$(strFix "$NOTY_PROGRAMMISSING" "USEMAKO" "$MAKOLAUNCH")"
		USEMAKO=0
		return 0
	fi

	makoWriteConfig "$MAKODIR/$AID.toml" "$MAKODIR/$AID-launcher.conf"
	export MAKO_CONFIG="$MAKODIR/$AID.toml" MAKO_PROFILE="$MAKOPROFILE" MAKO_LAUNCH_CONFIG="$MAKODIR/$AID-launcher.conf"
	writelog "INFO" "${FUNCNAME[0]} - Using '$MAKOC' with profile '$MAKO_CONFIG'"
}

function MakoGui {
	local MAKOSTATUS MAKOVER MAKONEW MAKOOUT MAKORC MAKOI MAKOSPEC MAKOVAL
	local -a MAKOARR MAKOBTNS
	if [ -n "$1" ]; then
		AID="$1"
		setAIDCfgs
	fi

	if [ -n "$2" ]; then
		GN="$2"
		fixShowGnAid
	fi

	loadCfg "$STLGAMECFG"
	export CURWIKI="$PPW/Frame-Generation"
	TITLE="${PROGNAME}-${FUNCNAME[0]}"
	pollWinRes "$TITLE"
	setShowPic

	MAKOBTNS=( --button="$BUT_CAN:0" --button="$BUT_DGM:2" )
	if ! findMakoLaunch >/dev/null; then
		if makoSupported; then
			MAKOSTATUS="$GUI_MAKONOTINST"
			MAKOBTNS+=( --button="$BUT_MAKOINSTALL:6" )
		else
			MAKOSTATUS="$GUI_MAKOUNSUPPORTED"
		fi
	elif MAKOVER="$(makoUserVersion)"; then
		MAKOSTATUS="$(strFix "$GUI_MAKOINST" "$MAKOVER")"
		if MAKONEW="$(makoUpdate)"; then
			MAKOSTATUS="$(strFix "$GUI_MAKOUPDATE" "$MAKOVER" "$MAKONEW")"
			MAKOBTNS+=( --button="$BUT_MAKOUPDATE:6" )
		fi
	else
		MAKOSTATUS="$(strFix "$GUI_MAKOEXT" "$(findMakoLaunch)")"
	fi
	MAKOBTNS+=( --button="$BUT_DONE:4" )

	# one entry per --field below, in the same order; "H:" entries are section headings
	local -a MAKOFIELDSPEC=(
		"H:GUI_MAKOFGSET"
		"USEMAKO" "MAKOFG" "MAKOMULT" "MAKOTARGET" "MAKOMAXMULT" "MAKOFPSCAP" "MAKOMODEL" "MAKOQUALITY" "MAKOFLOW" "MAKOULTRA"
		"H:GUI_MAKOSCALESET"
		"MAKOSCALE" "MAKOSCALEFACTOR" "MAKOSHARP" "MAKOSUPERSAMPLE"
		"H:GUI_MAKOEXTRASET"
		"MAKOOVERLAY" "MAKOANTILAG" "MAKOHEADROOM" "MAKOHDR" "MAKOSTEAMOVERLAY" "MAKOCADENCE" "MAKOSWAPCOMPAT" "MAKOMAILBOX"
	)

	MAKOOUT="$("$YAD" --f1-action="$F1ACTION" --image "$SHOWPIC" "${YADIMGTOP[@]}" --scroll --window-icon="$STLICON" --form --center --on-top "${WINDECO[@]}" \
		--title="$TITLE" --separator="|" \
		--text="$(spanFont "$(strFix "$GUI_MAKOSET" "$SGNAID")" "H")
$MAKOSTATUS" \
		--field="$(spanFont "$GUI_MAKOFGSET" "H")":LBL "SKIP" \
		--field="$GUI_USEMAKO!$DESC_USEMAKO ('USEMAKO')":CHK "$(makoBool "$USEMAKO")" \
		--field="$GUI_MAKOFG!$DESC_MAKOFG ('MAKOFG')":CB "$(cleanDropDown "$MAKOFG" "$MAKOFGOPTS")" \
		--field="$GUI_MAKOMULT!$DESC_MAKOMULT ('MAKOMULT')":CB "$(cleanDropDown "$MAKOMULT" "2!3!4!5")" \
		--field="$GUI_MAKOTARGET!$DESC_MAKOTARGET ('MAKOTARGET')":CBE "$(cleanDropDown "$MAKOTARGET" "auto!60!90!120!144!165!240")" \
		--field="$GUI_MAKOMAXMULT!$DESC_MAKOMAXMULT ('MAKOMAXMULT')":CB "$(cleanDropDown "$MAKOMAXMULT" "2!3!4!5")" \
		--field="$GUI_MAKOFPSCAP!$DESC_MAKOFPSCAP ('MAKOFPSCAP')":CBE "$(cleanDropDown "$MAKOFPSCAP" "auto!0!30!40!45!60!72!90!120")" \
		--field="$GUI_MAKOMODEL!$DESC_MAKOMODEL ('MAKOMODEL')":CB "$(cleanDropDown "$MAKOMODEL" "$MAKOMODELOPTS")" \
		--field="$GUI_MAKOQUALITY!$DESC_MAKOQUALITY ('MAKOQUALITY')":CB "$(cleanDropDown "$MAKOQUALITY" "$MAKOQUALITYOPTS")" \
		--field="$GUI_MAKOFLOW!$DESC_MAKOFLOW ('MAKOFLOW')":NUM "$(makoInt "$MAKOFLOW" 25 100 80)!25..100!5" \
		--field="$GUI_MAKOULTRA!$DESC_MAKOULTRA ('MAKOULTRA')":CHK "$(makoBool "$MAKOULTRA")" \
		--field="$(spanFont "$GUI_MAKOSCALESET" "H")":LBL "SKIP" \
		--field="$GUI_MAKOSCALE!$DESC_MAKOSCALE ('MAKOSCALE')":CB "$(cleanDropDown "$MAKOSCALE" "$MAKOSCALEOPTS")" \
		--field="$GUI_MAKOSCALEFACTOR!$DESC_MAKOSCALEFACTOR ('MAKOSCALEFACTOR')":CB "$(cleanDropDown "$MAKOSCALEFACTOR" "$MAKOSCALEFACTOROPTS")" \
		--field="$GUI_MAKOSHARP!$DESC_MAKOSHARP ('MAKOSHARP')":NUM "$(makoInt "$MAKOSHARP" 0 100 80)!0..100!5" \
		--field="$GUI_MAKOSUPERSAMPLE!$DESC_MAKOSUPERSAMPLE ('MAKOSUPERSAMPLE')":CHK "$(makoBool "$MAKOSUPERSAMPLE")" \
		--field="$(spanFont "$GUI_MAKOEXTRASET" "H")":LBL "SKIP" \
		--field="$GUI_MAKOOVERLAY!$DESC_MAKOOVERLAY ('MAKOOVERLAY')":CHK "$(makoBool "$MAKOOVERLAY")" \
		--field="$GUI_MAKOANTILAG!$DESC_MAKOANTILAG ('MAKOANTILAG')":CHK "$(makoBool "$MAKOANTILAG")" \
		--field="$GUI_MAKOHEADROOM!$DESC_MAKOHEADROOM ('MAKOHEADROOM')":CB "$(cleanDropDown "$MAKOHEADROOM" "0!5!10!15!20")" \
		--field="$GUI_MAKOHDR!$DESC_MAKOHDR ('MAKOHDR')":CHK "$(makoBool "$MAKOHDR")" \
		--field="$GUI_MAKOSTEAMOVERLAY!$DESC_MAKOSTEAMOVERLAY ('MAKOSTEAMOVERLAY')":CHK "$(makoBool "$MAKOSTEAMOVERLAY")" \
		--field="$GUI_MAKOCADENCE!$DESC_MAKOCADENCE ('MAKOCADENCE')":CHK "$(makoBool "$MAKOCADENCE")" \
		--field="$GUI_MAKOSWAPCOMPAT!$DESC_MAKOSWAPCOMPAT ('MAKOSWAPCOMPAT')":CHK "$(makoBool "$MAKOSWAPCOMPAT")" \
		--field="$GUI_MAKOMAILBOX!$DESC_MAKOMAILBOX ('MAKOMAILBOX')":CHK "$(makoBool "$MAKOMAILBOX")" \
		"${MAKOBTNS[@]}" "$GEOM"
	)"
	MAKORC=$?
	case "$MAKORC" in
		2)	writelog "INFO" "${FUNCNAME[0]} - Resetting the MAKO options of '$STLGAMECFG' to the defaults"
			for MAKOSPEC in "${MAKOFIELDSPEC[@]}"; do
				[[ "$MAKOSPEC" == H:* || "$MAKOSPEC" == "USEMAKO" ]] && continue
				touch "$FUPDATE"
				updateConfigEntry "$MAKOSPEC" "$(makoDefault "$MAKOSPEC")" "$STLGAMECFG"
			done
			MakoGui
		;;
		4|6)	mapfile -d "|" -t MAKOARR < <(printf '%s' "$MAKOOUT")
			MAKOI=0
			for MAKOSPEC in "${MAKOFIELDSPEC[@]}"; do
				if [[ "$MAKOSPEC" != H:* ]]; then
					MAKOVAL="${MAKOARR[$MAKOI]}"
					# yad NUM fields print decimals in the locale's format
					[[ "$MAKOSPEC" == "MAKOFLOW" || "$MAKOSPEC" == "MAKOSHARP" ]] && MAKOVAL="${MAKOVAL%%[.,]*}"
					touch "$FUPDATE"
					updateConfigEntry "$MAKOSPEC" "$MAKOVAL" "$STLGAMECFG"
				fi
				MAKOI=$(( MAKOI + 1 ))
			done
			loadCfg "$STLGAMECFG"
			# a running game picks the new profile up at once
			if [ -f "$MAKODIR/$AID.toml" ]; then
				makoWriteConfig "$MAKODIR/$AID.toml" "$MAKODIR/$AID-launcher.conf"
			fi
			if [ "$MAKORC" -eq 6 ]; then
				StatusWindow "$GUI_MAKOINSTALLING" "makoInstall" "InstallMakoStatus"
				MakoGui
			fi
		;;
	esac
}
