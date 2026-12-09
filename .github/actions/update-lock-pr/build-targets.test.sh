#!/usr/bin/env bash

# Regression test for build-targets.sh with a stubbed `nix`: a batch that builds pairs each result
# with its target in one call, and a batch with a broken target falls back to one build per target
# that records which ones built and which failed.

set -uo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/build-targets.sh"
fails=0

# Runs build-targets.sh on targets a, b and c, with the stub failing any build that names $1.
run() { # <broken-target>
	T=$(mktemp -d)
	mkdir -p "$T/bin"
	cat >"$T/bin/nix" <<EOF
#!$BASH
echo "nix \$*" >>"$T/log"
[[ " \$* " == *" .#$1 "* ]] && exit 1
printf '['
sep=
for arg; do
  [[ "\$arg" == .#* ]] || continue
  t=\${arg#.#}
  printf '%s{"drvPath":"/nix/store/%s.drv","outputs":{"out":"/nix/store/%s"}}' "\$sep" "\$t" "\$t"
  sep=,
done
printf ']\n'
EOF
	chmod +x "$T/bin/nix"
	printf 'a\n\nb\nc\n' >"$T/targets"
	: >"$T/log"
	: >"$T/results"
	: >"$T/failed"
	PATH="$T/bin:$PATH" bash "$src" "$T/targets" "$T/results" "$T/failed" >"$T/stdout" 2>&1
	rc=$?
}

expect() { # <description> <expected> <actual>
	if [[ "$2" != "$3" ]]; then
		printf 'FAIL: %s\n  expected: %q\n  actual:   %q\n' "$1" "$2" "$3"
		fails=$((fails + 1))
	fi
}

tsv() { printf '%s\t/nix/store/%s.drv\t/nix/store/%s\n' "$@"; }

run none
expect "batch: exit code" 0 "$rc"
expect "batch: one nix call" 1 "$(wc -l <"$T/log" | tr -d ' ')"
expect "batch: results in target order" "$(tsv a a a b b b c c c)" "$(cat "$T/results")"
expect "batch: no failures" "" "$(cat "$T/failed")"

run b
expect "fallback: exit code" 0 "$rc"
expect "fallback: batch plus one call per target" 4 "$(wc -l <"$T/log" | tr -d ' ')"
expect "fallback: built targets recorded" "$(tsv a a a c c c)" "$(cat "$T/results")"
expect "fallback: broken target recorded" b "$(cat "$T/failed")"

((fails == 0)) && echo "build-targets.test.sh: all passed"
exit "$fails"
