#!/usr/bin/env bash
# Tests for the dGPU toggle (checkPrimerun / detectDgpu with a stubbed busctl or switcherooctl
# and a fake /sys/class/drm tree), hiding it without a dGPU, and the MAKO launch wrapper.

bats_require_minimum_version 1.5.0

load helpers

# switcheroo-control's GPUs D-Bus property, as busctl --json=short prints it
NVIDIAJSON='{"type":"aa{sv}","data":[
{"Name":{"type":"s","data":"Intel Corporation Alder Lake-P GT2 [Iris Xe Graphics]"},"Environment":{"type":"as","data":["DRI_PRIME","pci-0000_00_02_0"]},"Default":{"type":"b","data":true},"Discrete":{"type":"b","data":false}},
{"Name":{"type":"s","data":"NVIDIA Corporation GA107M [GeForce RTX 3050 Mobile]"},"Environment":{"type":"as","data":["__GLX_VENDOR_LIBRARY_NAME","nvidia","__NV_PRIME_RENDER_OFFLOAD","1","__VK_LAYER_NV_optimus","NVIDIA_only"]},"Default":{"type":"b","data":false},"Discrete":{"type":"b","data":true}}]}'

AMDJSON='{"type":"aa{sv}","data":[
{"Name":{"type":"s","data":"Advanced Micro Devices, Inc. [AMD/ATI] Phoenix1"},"Environment":{"type":"as","data":["DRI_PRIME","pci-0000_c1_00_0","VK_LOADER_DRIVERS_SELECT","*radeon*"]},"Default":{"type":"b","data":true},"Discrete":{"type":"b","data":false}},
{"Name":{"type":"s","data":"Advanced Micro Devices, Inc. [AMD/ATI] Navi 33 [Radeon RX 7700S]"},"Environment":{"type":"as","data":["DRI_PRIME","pci-0000_03_00_0","VK_LOADER_DRIVERS_SELECT","*radeon*"]},"Default":{"type":"b","data":false},"Discrete":{"type":"b","data":true}}]}'

# the same property from cardwire, which adds the variables that let a program past its GPU blocking
CARDWIREJSON='{"type":"aa{sv}","data":[
{"Name":{"type":"s","data":"Advanced Micro Devices, Inc. [AMD/ATI] Phoenix1"},"Environment":{"type":"as","data":["CARDWIRE_ALLOW","0"]},"Default":{"type":"b","data":true},"Discrete":{"type":"b","data":false}},
{"Name":{"type":"s","data":"NVIDIA Corporation AD107M [GeForce RTX 4060 Max-Q / Mobile]"},"Environment":{"type":"as","data":["CARDWIRE_FORCE_DGPU","1","__NV_PRIME_RENDER_OFFLOAD","1","__GLX_VENDOR_LIBRARY_NAME","nvidia","__VK_LAYER_NV_optimus","NVIDIA_only","VK_LOADER_DRIVERS_SELECT","*nvidia*,*nouveau*"]},"Default":{"type":"b","data":false},"Discrete":{"type":"b","data":true}}]}'

# switcherooctl list, only run without busctl
NVIDIALIST='Device: 0
  Name:        Intel Corporation Alder Lake-P GT2 [Iris Xe Graphics]
  Default:     yes
  Discrete:    no
  Environment: DRI_PRIME=pci-0000_00_02_0
Device: 1
  Name:        NVIDIA Corporation GA107M [GeForce RTX 3050 Mobile]
  Default:     no
  Discrete:    yes
  Environment: __GLX_VENDOR_LIBRARY_NAME=nvidia __NV_PRIME_RENDER_OFFLOAD=1 __VK_LAYER_NV_optimus=NVIDIA_only'

setup() {
	tg_load
	DRMSYSDIR="$BATS_TEST_TMPDIR/drm"
	STLSHM="$BATS_TEST_TMPDIR/shm"
	mkdir -p "$DRMSYSDIR" "$STLSHM"
	# busctl prints nothing when no service owns the name
	BUSCTL="$BATS_TEST_TMPDIR/busctl"
	GPUJSON="$BATS_TEST_TMPDIR/gpus.json"
	BUSCALLS="$BATS_TEST_TMPDIR/buscalls"
	printf '#!/bin/sh\necho "$*" >> "%s"\ncat "%s" 2>/dev/null\n' "$BUSCALLS" "$GPUJSON" > "$BUSCTL"
	SWITCHEROOCTL="$BATS_TEST_TMPDIR/switcherooctl"
	SWLIST="$BATS_TEST_TMPDIR/swlist"
	SWCALLS="$BATS_TEST_TMPDIR/swcalls"
	printf '#!/bin/sh\necho call >> "%s"\ncat "%s" 2>/dev/null\n' "$SWCALLS" "$SWLIST" > "$SWITCHEROOCTL"
	chmod +x "$BUSCTL" "$SWITCHEROOCTL"
	CARDWIRE="cardwire-missing-test"
	unset __NV_PRIME_RENDER_OFFLOAD __VK_LAYER_NV_optimus __GLX_VENDOR_LIBRARY_NAME DRI_PRIME VK_LOADER_DRIVERS_SELECT CARDWIRE_FORCE_DGPU
	unset DGPUCARDS DGPUENV
	USEPRIMERUN=1
	SDRUNDIR="$BATS_TEST_TMPDIR/systemd"
}

# addCards <count>: cardN dirs plus a connector, which must not count as a GPU
addCards() {
	local i
	for ((i = 0; i < $1; i++)); do
		mkdir -p "$DRMSYSDIR/card$i" "$DRMSYSDIR/card$i-eDP-1"
	done
}

# calls <log>: how often a stub ran
calls() {
	if [ -f "$1" ]; then wc -l < "$1"; else echo 0; fi
}

# gpus <json> [jq filter]: the D-Bus GPU list busctl prints
gpus() {
	jq -c "${2:-.}" <<< "$1" > "$GPUJSON"
}

@test "NVIDIA dGPU gets the PRIME render offload variables from switcheroo-control's D-Bus GPU list" {
	addCards 2
	gpus "$NVIDIAJSON"
	checkPrimerun
	[ "$__NV_PRIME_RENDER_OFFLOAD" = "1" ]
	[ "$__VK_LAYER_NV_optimus" = "NVIDIA_only" ]
	[ "$__GLX_VENDOR_LIBRARY_NAME" = "nvidia" ]
	[ -z "${DRI_PRIME:-}" ]
	[ "$(cat "$BUSCALLS")" = "--json=short get-property net.hadess.SwitcherooControl /net/hadess/SwitcherooControl net.hadess.SwitcherooControl GPUs" ]
	[ "$(calls "$SWCALLS")" -eq 0 ]
}

@test "AMD dGPU gets DRI_PRIME and the Vulkan driver selection without glob expansion" {
	addCards 2
	gpus "$AMDJSON"
	# a file matching the glob must not replace the value
	touch "$BATS_TEST_TMPDIR/xradeonx"
	cd "$BATS_TEST_TMPDIR"
	checkPrimerun
	[ "$DRI_PRIME" = "pci-0000_03_00_0" ]
	[ "$VK_LOADER_DRIVERS_SELECT" = "*radeon*" ]
	[ -z "${__NV_PRIME_RENDER_OFFLOAD:-}" ]
}

@test "cardwire: the dGPU also gets the variable that lets the game past its GPU blocking" {
	addCards 2
	gpus "$CARDWIREJSON"
	checkPrimerun
	[ "$CARDWIRE_FORCE_DGPU" = "1" ]
	[ "$__NV_PRIME_RENDER_OFFLOAD" = "1" ]
	[ "$VK_LOADER_DRIVERS_SELECT" = "*nvidia*,*nouveau*" ]
}

@test "single GPU: no dGPU and the GPU list is not even read" {
	addCards 1
	gpus "$NVIDIAJSON"
	run ! haveDgpu
	checkPrimerun
	[ -z "${__NV_PRIME_RENDER_OFFLOAD:-}" ]
	[ "$(calls "$BUSCALLS")" -eq 0 ]
}

@test "dGPU that already is the default GPU leaves nothing to switch to" {
	addCards 2
	gpus "$NVIDIAJSON" '.data[0].Default.data = false | .data[1].Default.data = true'
	run ! haveDgpu
}

@test "two integrated GPUs are not treated as a dGPU" {
	addCards 2
	gpus "$NVIDIAJSON" '.data[1].Discrete.data = false'
	run ! haveDgpu
}

@test "switcheroo-control before 3.0 (no Discrete key) uses the non-default GPU" {
	addCards 2
	gpus "$AMDJSON" 'del(.data[].Discrete)'
	checkPrimerun
	[ "$DRI_PRIME" = "pci-0000_03_00_0" ]
}

@test "without busctl, switcherooctl lists the GPUs" {
	addCards 2
	mkdir -p "$SDRUNDIR"
	printf '#!/bin/sh\n[ "$1" = cat ]\n' > "$BATS_TEST_TMPDIR/stubbin/systemctl"
	chmod +x "$BATS_TEST_TMPDIR/stubbin/systemctl"
	BUSCTL="busctl-missing-test"
	echo "$NVIDIALIST" > "$SWLIST"
	checkPrimerun
	[ "$__NV_PRIME_RENDER_OFFLOAD" = "1" ]
	[ "$(calls "$SWCALLS")" -eq 1 ]
}

@test "missing switcheroo-control: no dGPU, offered to install" {
	addCards 2
	SWITCHEROOCTL="switcherooctl-missing-test"
	detectDgpu
	[ -z "$DGPUENV" ]
	[ "$DGPUNEED" = "install" ]
}

@test "switcheroo-control service not running: no dGPU, offered to enable" {
	addCards 2
	detectDgpu
	[ -z "$DGPUENV" ]
	[ "$DGPUNEED" = "enable" ]
	[ "$(calls "$BUSCALLS")" -eq 1 ]
}

@test "cardwire service not running: no dGPU and no switcheroo-control offer" {
	addCards 2
	CARDWIRE="$BATS_TEST_TMPDIR/stubbin/cardwire"
	printf '#!/bin/sh\nexit 0\n' > "$CARDWIRE"
	chmod +x "$CARDWIRE"
	SWITCHEROOCTL="switcherooctl-missing-test"
	detectDgpu
	[ -z "$DGPUENV" ]
	[ -z "$DGPUNEED" ]
}

# two GPUs on systemd with switcheroo-control installed but off, and a pkexec that sets it up
svc_setup() {
	addCards 2
	mkdir -p "$SDRUNDIR"
	export UNITFILE="$BATS_TEST_TMPDIR/unit" YADLOG="$BATS_TEST_TMPDIR/yad.log" PKLOG="$BATS_TEST_TMPDIR/pkexec.log" GPUJSON NVIDIAJSON
	touch "$UNITFILE"
	ASKSWITCHEROO=1
	STLDEFGLOBALCFG="$BATS_TEST_TMPDIR/global.conf"
	echo 'ASKSWITCHEROO="1"' > "$STLDEFGLOBALCFG"
	STLSHM="$BATS_TEST_TMPDIR/shm"
	YAD="$BATS_TEST_TMPDIR/stubbin/yaddgpu"
	# shellcheck disable=SC2016
	printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"$YADLOG"\nexit "${STUB_RC:-0}"\n' >"$YAD"
	# shellcheck disable=SC2016
	printf '#!/bin/sh\n[ "$1" = cat ] && [ -f "$UNITFILE" ]\n' >"$BATS_TEST_TMPDIR/stubbin/systemctl"
	# shellcheck disable=SC2016
	printf '#!/bin/sh\necho "$*" >>"$PKLOG"\n[ "${STUB_PKRC:-0}" -eq 0 ] || exit "$STUB_PKRC"\ntouch "$UNITFILE"\nprintf "%%s\\n" "$NVIDIAJSON" >"$GPUJSON"\n' >"$BATS_TEST_TMPDIR/stubbin/pkexec"
	chmod +x "$YAD" "$BATS_TEST_TMPDIR/stubbin/systemctl" "$BATS_TEST_TMPDIR/stubbin/pkexec"
	StatusWindow() { local f="$2"; shift 3; "$f" "$@"; }
	GUI_DGPUSVC="Found XXX GPUs." GUI_DGPUPKG="Install for XXX GPUs?" GUI_DGPUFAIL="Failed, see XXX."
	BUT_NEVER="Never" BUT_NOTNOW="Not now" BUT_ENABLE="Enable" BUT_INSTALL="Install" BUT_DONE="Done"
	unset DGPUASKED
}

# switcheroo-control not installed on an Arch system: the unit is missing, like on Bazzite
pkg_setup() {
	svc_setup
	rm "$UNITFILE"
	OSRELEASE="$BATS_TEST_TMPDIR/os-release"
	OSTREEBOOTED="$BATS_TEST_TMPDIR/ostree-booted"
	echo 'ID=arch' > "$OSRELEASE"
	printf '#!/bin/sh\nexit 0\n' >"$BATS_TEST_TMPDIR/stubbin/pacman"
	chmod +x "$BATS_TEST_TMPDIR/stubbin/pacman"
}

yadCalls() {
	if [ -f "$YADLOG" ]; then wc -l < "$YADLOG"; else echo 0; fi
}

@test "service off: Enable starts it through pkexec and the switch shows right away" {
	svc_setup
	switcherooDialog
	grep -qF "Found 2 GPUs." "$YADLOG"
	grep -qF -- "--button=Never:2 --button=Not now:1 --button=Enable:0" "$YADLOG"
	[ "$(cat "$PKLOG")" = "sh -c systemctl enable --now switcheroo-control.service" ]
	haveDgpu
}

@test "service off: Not now asks again on the next run, but not twice in one" {
	svc_setup
	export STUB_RC=1
	switcherooDialog
	switcherooDialog
	[ "$(yadCalls)" -eq 1 ]
	unset DGPUASKED DGPUCARDS
	switcherooDialog
	[ "$(yadCalls)" -eq 2 ]
	[ ! -f "$PKLOG" ]
	grep -qx 'ASKSWITCHEROO="1"' "$STLDEFGLOBALCFG"
}

@test "service off: Never stops asking until the setting is turned back on" {
	svc_setup
	export STUB_RC=2
	switcherooDialog
	[ "$ASKSWITCHEROO" = "0" ]
	grep -qx 'ASKSWITCHEROO="0"' "$STLDEFGLOBALCFG"
	unset DGPUASKED DGPUCARDS
	switcherooDialog
	[ "$(yadCalls)" -eq 1 ]
	[ ! -f "$PKLOG" ]

	ASKSWITCHEROO=1
	unset DGPUASKED DGPUCARDS
	switcherooDialog
	[ "$(yadCalls)" -eq 2 ]
}

@test "service off: a dismissed password prompt keeps the switch hidden without an error" {
	svc_setup
	export STUB_PKRC=126
	switcherooDialog
	[ -f "$PKLOG" ]
	[ "$(yadCalls)" -eq 1 ]
	run ! haveDgpu
}

@test "service off: a failed setup shows where its log is" {
	svc_setup
	export STUB_PKRC=1
	switcherooDialog
	[ "$(yadCalls)" -eq 2 ]
	tail -n1 "$YADLOG" | grep -qF "Failed, see $STLSHM/switcheroo-setup.log."
	run ! haveDgpu
}

@test "not installed: Install installs and enables it in one password prompt" {
	pkg_setup
	switcherooDialog
	grep -qF "Install for 2 GPUs?" "$YADLOG"
	grep -qF -- "--button=Install:0" "$YADLOG"
	[ "$(cat "$PKLOG")" = "sh -c pacman -S --needed --noconfirm switcheroo-control && systemctl enable --now switcheroo-control.service" ]
	haveDgpu
}

@test "not installed: no question where TinkerGame can't install it" {
	pkg_setup
	touch "$OSTREEBOOTED"
	switcherooDialog
	[ "$(yadCalls)" -eq 0 ]
	[ ! -f "$PKLOG" ]
}

@test "without busctl, a switcherooctl without the switcheroo-control unit (Bazzite's notice) is not run" {
	pkg_setup
	BUSCTL="busctl-missing-test"
	echo "$NVIDIALIST" > "$SWLIST"
	run ! haveDgpu
	[ "$(calls "$SWCALLS")" -eq 0 ]
}

@test "no question with the service running, one GPU, no systemd or no pkexec" {
	svc_setup
	gpus "$NVIDIAJSON"
	switcherooDialog

	: > "$GPUJSON"
	rm -rf "${DRMSYSDIR:?}"/card1*
	unset DGPUASKED DGPUCARDS
	switcherooDialog

	addCards 2
	SDRUNDIR="$BATS_TEST_TMPDIR/no-systemd"
	unset DGPUASKED DGPUCARDS
	switcherooDialog

	# detection is cached in memory, so nothing but pkexec is looked up in PATH
	SDRUNDIR="$BATS_TEST_TMPDIR/systemd"
	unset DGPUASKED
	PATH="$BATS_TEST_TMPDIR/nobin" switcherooDialog

	[ "$(yadCalls)" -eq 0 ]
	[ ! -f "$PKLOG" ]
}

@test "detected once per run, and again when the GPU count changes or on the next run" {
	addCards 2
	gpus "$NVIDIAJSON"
	haveDgpu
	haveDgpu
	[ "$(calls "$BUSCALLS")" -eq 1 ]

	# eGPU unplugged
	rm -rf "${DRMSYSDIR:?}"/card1*
	run ! haveDgpu

	# cardwire switched to its integrated mode, which hides the dGPU from the list
	addCards 2
	gpus "$NVIDIAJSON" 'del(.data[1])'
	unset DGPUCARDS
	run ! haveDgpu
}

@test "disabled toggle sets nothing" {
	USEPRIMERUN=0
	addCards 2
	gpus "$NVIDIAJSON"
	checkPrimerun
	[ -z "${__NV_PRIME_RENDER_OFFLOAD:-}" ]
	[ "$(calls "$BUSCALLS")" -eq 0 ]
}

@test "dGPU settings entry exists only with a dGPU and the cache follows hardware changes" {
	STLRAWENTRIES="$STLSHM/rawentries.txt"
	STLSETENTRIES="$STLSHM/setentries.txt"
	STLSETENTRIESREQ="$STLSHM/setentries-req.txt"
	MTEMP="$STLSHM/menutemp"
	TGSRC_SETENTRIES="$BATS_TEST_TMPDIR/srcentries.sh"
	cat > "$TGSRC_SETENTRIES" <<'EOF'
#STARTSETENTRIES
	--field="     $GUI_A!$DESC_A ('USEA')":CHK "${USEA/#-/ -}" `#CAT_Tools` `#SUB_Checkbox` `#MENU_GAME` \
	--field="     $GUI_USEPRIMERUN!$DESC_USEPRIMERUN ('USEPRIMERUN')":CHK "${USEPRIMERUN/#-/ -}" `#CAT_Tools` `#SUB_Checkbox` `#MENU_GAME` `#REQ_DGPU` \
#ENDSETENTRIES
EOF
	touch -d '2020-01-01 00:00:00' "$TGSRC_SETENTRIES"
	addCards 1
	listAllSettingsEntries
	grep -qx "USEA" "$STLSETENTRIES"
	run ! grep -q "USEPRIMERUN" "$STLSETENTRIES" "$STLRAWENTRIES"

	addCards 2
	gpus "$NVIDIAJSON"
	unset DGPUCARDS DGPUENV
	listAllSettingsEntries
	grep -qx "USEPRIMERUN" "$STLSETENTRIES"
	grep -q "('USEPRIMERUN')" "$STLRAWENTRIES"
	[ "$(grep -c -- "--field" "$STLRAWENTRIES")" -eq 2 ]
}

@test "real settings entries tag the dGPU toggle" {
	grep "('USEPRIMERUN')" "$TG_ROOT/lib/gui/settings-entries.sh" | grep -q '`#REQ_DGPU`'
}

@test "MAKO settings entry exists when mako-launch is installed or installable" {
	STLRAWENTRIES="$STLSHM/rawentries.txt"
	STLSETENTRIES="$STLSHM/setentries.txt"
	STLSETENTRIESREQ="$STLSHM/setentries-req.txt"
	MTEMP="$STLSHM/menutemp"
	TGSRC_SETENTRIES="$BATS_TEST_TMPDIR/srcentries.sh"
	cat > "$TGSRC_SETENTRIES" <<'EOF'
#STARTSETENTRIES
	--field="     $GUI_A!$DESC_A ('USEA')":CHK "${USEA/#-/ -}" `#CAT_Tools` `#SUB_Checkbox` `#MENU_GAME` \
	--field="     $GUI_USEMAKO!$DESC_USEMAKO ('USEMAKO')":CHK "${USEMAKO/#-/ -}" `#CAT_Tools` `#SUB_Checkbox` `#MENU_GAME` `#REQ_MAKO` \
#ENDSETENTRIES
EOF
	touch -d '2020-01-01 00:00:00' "$TGSRC_SETENTRIES"
	addCards 1
	MAKOLAUNCH="mako-launch-hidden-test"
	makoSupported() { false; }
	listAllSettingsEntries
	grep -qx "USEA" "$STLSETENTRIES"
	run ! grep -q "USEMAKO" "$STLSETENTRIES" "$STLRAWENTRIES"

	mkdir -p "$MAKOUSERDIR/bin"
	printf '#!/bin/sh\nexec "$@"\n' > "$MAKOUSERDIR/bin/$MAKOLAUNCH"
	chmod +x "$MAKOUSERDIR/bin/$MAKOLAUNCH"
	listAllSettingsEntries
	grep -qx "USEMAKO" "$STLSETENTRIES"
	grep -q "('USEMAKO')" "$STLRAWENTRIES"

	rm "$MAKOUSERDIR/bin/$MAKOLAUNCH"
	makoSupported() { true; }
	listAllSettingsEntries
	grep -qx "USEMAKO" "$STLSETENTRIES"
}

@test "real settings entries tag the MAKO toggle" {
	grep "('USEMAKO')" "$TG_ROOT/lib/gui/settings-entries.sh" | grep -q '`#REQ_MAKO`'
}

@test "MAKO is found in ~/.local/bin when not in PATH" {
	MAKOLAUNCH="mako-launch-userdir-test"
	mkdir -p "$MAKOUSERDIR/bin"
	printf '#!/bin/sh\nexec "$@"\n' > "$MAKOUSERDIR/bin/$MAKOLAUNCH"
	chmod +x "$MAKOUSERDIR/bin/$MAKOLAUNCH"
	USEMAKO=1
	setMakoCmd
	[ "$MAKOC" = "$MAKOUSERDIR/bin/$MAKOLAUNCH" ]
}

@test "missing MAKO disables the option" {
	MAKOLAUNCH="mako-launch-missing-test"
	makoSupported() { false; }
	USEMAKO=1
	notiShow() { :; }
	setMakoCmd
	[ -z "$MAKOC" ]
	[ "$USEMAKO" -eq 0 ]
}

@test "old PrimeRun collection still loads the renamed DedicatedGPU config" {
	mkdir -p "$BATS_TEST_TMPDIR/coll"
	cp "$TG_ROOT/collections/DedicatedGPU.conf" "$BATS_TEST_TMPDIR/coll/"
	[ "$(findCollectionConf "$BATS_TEST_TMPDIR/coll" "PrimeRun")" = "$BATS_TEST_TMPDIR/coll/DedicatedGPU.conf" ]
	[ "$(findCollectionConf "$BATS_TEST_TMPDIR/coll" "dedicatedgpu")" = "$BATS_TEST_TMPDIR/coll/DedicatedGPU.conf" ]
	grep -qx 'USEPRIMERUN="1"' "$BATS_TEST_TMPDIR/coll/DedicatedGPU.conf"
}

@test "a user's own PrimeRun.conf wins over the renamed config" {
	mkdir -p "$BATS_TEST_TMPDIR/coll"
	touch "$BATS_TEST_TMPDIR/coll/PrimeRun.conf" "$BATS_TEST_TMPDIR/coll/DedicatedGPU.conf"
	[ "$(findCollectionConf "$BATS_TEST_TMPDIR/coll" "PrimeRun")" = "$BATS_TEST_TMPDIR/coll/PrimeRun.conf" ]
	[ -z "$(findCollectionConf "$BATS_TEST_TMPDIR/coll" "Other")" ]
}
