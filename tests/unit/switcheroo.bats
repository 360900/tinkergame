#!/usr/bin/env bash
# switcherooInstallCmd only knows package managers checked against each distribution's own documentation.

bats_require_minimum_version 1.5.0

setup() {
	load helpers
	tg_load
	OSRELEASE="$BATS_TEST_TMPDIR/os-release"
	OSTREEBOOTED="$BATS_TEST_TMPDIR/ostree-booted"
	local PM
	for PM in pacman dnf apt-get zypper eopkg emerge; do
		printf '#!/bin/sh\nexit 0\n' >"$BATS_TEST_TMPDIR/stubbin/$PM"
		chmod +x "$BATS_TEST_TMPDIR/stubbin/$PM"
	done
}

# cmdFor <os-release lines>: the install command for that os-release
cmdFor() {
	printf '%s\n' "$@" > "$OSRELEASE"
	switcherooInstallCmd
}

@test "distributions and their derivatives get their package manager's command" {
	[ "$(cmdFor 'ID=arch')" = "pacman -S --needed --noconfirm switcheroo-control" ]
	[ "$(cmdFor 'ID=cachyos' 'ID_LIKE=arch')" = "pacman -S --needed --noconfirm switcheroo-control" ]
	[ "$(cmdFor 'ID=fedora')" = "dnf install -y switcheroo-control" ]
	[ "$(cmdFor 'ID="rhel"' 'ID_LIKE="centos fedora"')" = "dnf install -y switcheroo-control" ]
	[ "$(cmdFor 'ID=debian')" = "apt-get update; DEBIAN_FRONTEND=noninteractive apt-get install -y switcheroo-control" ]
	[ "$(cmdFor 'ID=linuxmint' 'ID_LIKE="ubuntu debian"')" = "apt-get update; DEBIAN_FRONTEND=noninteractive apt-get install -y switcheroo-control" ]
	[ "$(cmdFor 'ID="opensuse-tumbleweed"' 'ID_LIKE="opensuse suse"')" = "zypper --non-interactive install switcheroo-control" ]
	[ "$(cmdFor 'ID="opensuse-leap"' 'ID_LIKE="suse opensuse"')" = "zypper --non-interactive install switcheroo-control" ]
	[ "$(cmdFor 'ID=solus')" = "eopkg install -y switcheroo-control" ]
	[ "$(cmdFor 'ID=gentoo')" = "emerge --ask=n --noreplace sys-power/switcheroo-control" ]
}

@test "image-based and unchecked systems get no command" {
	run ! cmdFor 'ID=steamos' 'ID_LIKE=arch'
	run ! cmdFor 'ID=aeon' 'ID_LIKE="opensuse-tumbleweed opensuse suse microos"'
	run ! cmdFor 'ID=vanilla' 'ID_LIKE=debian'
	run ! cmdFor 'ID=nixos'
	run ! cmdFor 'ID=mageia' 'ID_LIKE="mandriva fedora"'
	run ! cmdFor 'ID=alpine'
	run ! cmdFor 'ID=sles' 'ID_LIKE=suse'
	touch "$OSTREEBOOTED"
	run ! cmdFor 'ID=bazzite' 'ID_LIKE=fedora'
}

@test "a missing package manager gives no command" {
	rm "$BATS_TEST_TMPDIR/stubbin/eopkg"
	run ! cmdFor 'ID=solus'
}

@test "the caller's ID_LIKE does not leak into an os-release without one" {
	ID_LIKE=arch
	run ! cmdFor 'ID=alpine'
}

@test "works under set -u, as install.sh sources it" {
	printf 'ID=arch\n' > "$OSRELEASE"
	run bash -uc '. "$1"; OSRELEASE="$2" OSTREEBOOTED="$3" switcherooInstallCmd' _ "$TG_ROOT/lib/core/switcheroo.sh" "$OSRELEASE" "$OSTREEBOOTED"
	[ "$status" -eq 0 ]
	[ "$output" = "pacman -S --needed --noconfirm switcheroo-control" ]
}
