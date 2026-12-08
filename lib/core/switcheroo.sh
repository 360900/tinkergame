#!/usr/bin/env bash
# shellcheck source=/dev/null
# TinkerGame library module -- sourced by the "tinkergame" entry point and by install.sh. Do not execute directly.
# Self-contained: install.sh sources it without the rest of lib/.

# Succeeds when switcheroo-control is installed. On systemd its unit is checked too: Bazzite replaced
# the package with cardwire, keeping a switcherooctl that only shows a deprecation notice
function switcherooInstalled {
	command -v "${SWITCHEROOCTL:-switcherooctl}" >/dev/null 2>&1 || return 1
	[ ! -d "${SDRUNDIR:-/run/systemd/system}" ] || systemctl cat switcheroo-control.service >/dev/null 2>&1
}

# Prints the GPUs in 'switcherooctl list' format, empty when no service provides them. Read from D-Bus, where
# cardwire publishes them in switcheroo-control's place; switcherooctl only stands in without busctl or jq
function switcherooList {
	if command -v "${BUSCTL:-busctl}" >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
		"${BUSCTL:-busctl}" --json=short get-property net.hadess.SwitcherooControl /net/hadess/SwitcherooControl \
			net.hadess.SwitcherooControl GPUs 2>/dev/null | jq -r '.data[] | "Device:",
				"  Default: \(if .Default.data then "yes" else "no" end)",
				(.Discrete // empty | "  Discrete: \(if .data then "yes" else "no" end)"),
				"  Environment: \(.Environment.data as $e | [range(0; $e | length; 2) | "\($e[.])=\($e[. + 1])"] | join(" "))"' 2>/dev/null
	elif switcherooInstalled; then
		"${SWITCHEROOCTL:-switcherooctl}" list 2>/dev/null
	fi
}

# Prints the command that installs switcheroo-control with the distribution's package manager.
# Only distributions whose package name and flags are checked against their own documentation;
# image-based systems (rpm-ostree, SteamOS, NixOS, MicroOS, Vanilla OS) get none
function switcherooInstallCmd {
	local IDS D CMD
	[ ! -e "${OSTREEBOOTED:-/run/ostree-booted}" ] || return 1
	IDS="$(unset ID ID_LIKE; . "${OSRELEASE:-/etc/os-release}" 2>/dev/null; echo "${ID:-} ${ID_LIKE:-}")"
	case " $IDS " in
		# Mageia lists fedora in ID_LIKE, but its own command is unchecked
		*" steamos "*|*" nixos "*|*" microos "*|*" vanilla "*|*" mageia "*) return 1 ;;
	esac
	for D in $IDS; do
		case "$D" in
			arch) CMD="pacman -S --needed --noconfirm switcheroo-control" ;;
			fedora|rhel) CMD="dnf install -y switcheroo-control" ;;
			debian|ubuntu) CMD="apt-get update; DEBIAN_FRONTEND=noninteractive apt-get install -y switcheroo-control" ;;
			opensuse*) CMD="zypper --non-interactive install switcheroo-control" ;;
			solus) CMD="eopkg install -y switcheroo-control" ;;
			gentoo) CMD="emerge --ask=n --noreplace sys-power/switcheroo-control" ;;
			*) continue ;;
		esac
		command -v "${CMD%% *}" >/dev/null 2>&1 || return 1
		echo "$CMD"
		return 0
	done
	return 1
}
