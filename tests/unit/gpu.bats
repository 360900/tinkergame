#!/usr/bin/env bash
# Tests for the dGPU toggle (checkPrimerun / detectDgpu with a stubbed switcherooctl
# and a fake /sys/class/drm tree), hiding it without a dGPU, and the MAKO launch wrapper.

bats_require_minimum_version 1.5.0

load helpers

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

AMDLIST='Device: 0
  Name:        Advanced Micro Devices, Inc. [AMD/ATI] Phoenix1
  Default:     yes
  Discrete:    no
  Environment: DRI_PRIME=pci-0000_c1_00_0 VK_LOADER_DRIVERS_SELECT=*radeon*
Device: 1
  Name:        Advanced Micro Devices, Inc. [AMD/ATI] Navi 33 [Radeon RX 7700S]
  Default:     no
  Discrete:    yes
  Environment: DRI_PRIME=pci-0000_03_00_0 VK_LOADER_DRIVERS_SELECT=*radeon*'

setup() {
	tg_load
	DRMSYSDIR="$BATS_TEST_TMPDIR/drm"
	STLSHM="$BATS_TEST_TMPDIR/shm"
	DGPUSTATE="$STLSHM/dgpu.txt"
	mkdir -p "$DRMSYSDIR" "$STLSHM"
	SWITCHEROOCTL="$BATS_TEST_TMPDIR/switcherooctl"
	SWLIST="$BATS_TEST_TMPDIR/swlist"
	SWCALLS="$BATS_TEST_TMPDIR/swcalls"
	printf '#!/bin/sh\necho call >> "%s"\ncat "%s" 2>/dev/null\n' "$SWCALLS" "$SWLIST" > "$SWITCHEROOCTL"
	chmod +x "$SWITCHEROOCTL"
	unset __NV_PRIME_RENDER_OFFLOAD __VK_LAYER_NV_optimus __GLX_VENDOR_LIBRARY_NAME DRI_PRIME VK_LOADER_DRIVERS_SELECT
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

swCalls() {
	if [ -f "$SWCALLS" ]; then wc -l < "$SWCALLS"; else echo 0; fi
}

@test "NVIDIA dGPU gets the PRIME render offload variables from switcheroo-control" {
	addCards 2
	echo "$NVIDIALIST" > "$SWLIST"
	checkPrimerun
	[ "$__NV_PRIME_RENDER_OFFLOAD" = "1" ]
	[ "$__VK_LAYER_NV_optimus" = "NVIDIA_only" ]
	[ "$__GLX_VENDOR_LIBRARY_NAME" = "nvidia" ]
	[ -z "${DRI_PRIME:-}" ]
}

@test "AMD dGPU gets DRI_PRIME and the Vulkan driver selection without glob expansion" {
	addCards 2
	echo "$AMDLIST" > "$SWLIST"
	# a file matching the glob must not replace the value
	touch "$BATS_TEST_TMPDIR/xradeonx"
	cd "$BATS_TEST_TMPDIR"
	checkPrimerun
	[ "$DRI_PRIME" = "pci-0000_03_00_0" ]
	[ "$VK_LOADER_DRIVERS_SELECT" = "*radeon*" ]
	[ -z "${__NV_PRIME_RENDER_OFFLOAD:-}" ]
}

@test "single GPU: no dGPU and switcheroo-control is not even asked" {
	addCards 1
	echo "$NVIDIALIST" > "$SWLIST"
	run ! haveDgpu
	checkPrimerun
	[ -z "${__NV_PRIME_RENDER_OFFLOAD:-}" ]
	[ "$(swCalls)" -eq 0 ]
}

@test "dGPU that already is the default GPU leaves nothing to switch to" {
	addCards 2
	sed 's/Default:     yes/Default:     XX/;s/Default:     no/Default:     yes/;s/Default:     XX/Default:     no/' <<< "$NVIDIALIST" > "$SWLIST"
	run ! haveDgpu
}

@test "two integrated GPUs are not treated as a dGPU" {
	addCards 2
	sed 's/Discrete:    yes/Discrete:    no/' <<< "$NVIDIALIST" > "$SWLIST"
	run ! haveDgpu
}

@test "switcheroo-control before 3.0 (no Discrete key) uses the non-default GPU" {
	addCards 2
	grep -v "Discrete:" <<< "$AMDLIST" > "$SWLIST"
	checkPrimerun
	[ "$DRI_PRIME" = "pci-0000_03_00_0" ]
}

@test "missing switcherooctl: no dGPU, nothing cached" {
	addCards 2
	SWITCHEROOCTL="switcherooctl-missing-test"
	run ! haveDgpu
	[ ! -f "$DGPUSTATE" ]
}

@test "switcheroo-control service not running: no dGPU, nothing cached" {
	addCards 2
	run ! haveDgpu
	[ "$(swCalls)" -eq 1 ]
	[ ! -f "$DGPUSTATE" ]
}

# two GPUs on systemd with switcheroo-control installed but off, and a pkexec that sets it up
svc_setup() {
	addCards 2
	: > "$SWLIST"
	mkdir -p "$SDRUNDIR"
	export UNITFILE="$BATS_TEST_TMPDIR/unit" YADLOG="$BATS_TEST_TMPDIR/yad.log" PKLOG="$BATS_TEST_TMPDIR/pkexec.log" SWLIST NVIDIALIST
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
	printf '#!/bin/sh\necho "$*" >>"$PKLOG"\n[ "${STUB_PKRC:-0}" -eq 0 ] || exit "$STUB_PKRC"\ntouch "$UNITFILE"\nprintf "%%s\\n" "$NVIDIALIST" >"$SWLIST"\n' >"$BATS_TEST_TMPDIR/stubbin/pkexec"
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

@test "a switcherooctl without the switcheroo-control unit is not run" {
	pkg_setup
	echo "$NVIDIALIST" > "$SWLIST"
	run ! haveDgpu
	[ "$(swCalls)" -eq 0 ]
}

@test "no question with the service running, one GPU, no systemd or no pkexec" {
	svc_setup
	echo "$NVIDIALIST" > "$SWLIST"
	switcherooDialog

	: > "$SWLIST"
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

@test "result is cached per boot and detected again when the GPU count changes" {
	addCards 2
	echo "$NVIDIALIST" > "$SWLIST"
	haveDgpu
	unset DGPUCARDS DGPUENV
	haveDgpu
	[ "$(swCalls)" -eq 1 ]
	[ "$(head -n1 "$DGPUSTATE")" = "2" ]

	# eGPU unplugged
	rm -rf "${DRMSYSDIR:?}"/card1*
	unset DGPUCARDS DGPUENV
	run ! haveDgpu
}

@test "disabled toggle sets nothing" {
	USEPRIMERUN=0
	addCards 2
	echo "$NVIDIALIST" > "$SWLIST"
	checkPrimerun
	[ -z "${__NV_PRIME_RENDER_OFFLOAD:-}" ]
	[ "$(swCalls)" -eq 0 ]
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
	echo "$NVIDIALIST" > "$SWLIST"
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
