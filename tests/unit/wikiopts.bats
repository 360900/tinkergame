#!/usr/bin/env bash
# tools/gen-wiki-options.sh: the wiki's Configuration-Options page.

setup() {
	load helpers
}

@test "gen-wiki-options: lists every global and per-game option once" {
	run "$TG_ROOT/tools/gen-wiki-options.sh"
	[ "$status" -eq 0 ]
	local KEY MISSING=""
	while IFS= read -r KEY; do
		[ "$(grep -c "^| \`$KEY\` |" <<< "$output")" -eq 1 ] || MISSING+="$KEY "
	done < <(awk -F '\t' '$1 == "global" || $1 == "default_template" { print $2 }' "$TG_ROOT/data/options.def")
	echo "missing or duplicated: $MISSING"
	[ -z "$MISSING" ]
}

@test "gen-wiki-options: every row has five cells and no unexpanded description" {
	run "$TG_ROOT/tools/gen-wiki-options.sh"
	[ "$status" -eq 0 ]
	! grep '^| `' <<< "$output" | awk -F ' \\| ' 'NF != 5 || $5 ~ /\$DESC_/' | grep .
}
