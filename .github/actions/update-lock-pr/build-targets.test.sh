#!/usr/bin/env bash

# Regression test for build-targets.sh with a stubbed `nix`: a batch that builds pairs each result
# with its target in one call, a path-valued target and a multi-output target record every output,
# and a batch with a broken target falls back to one build per target that records which ones
# built and which failed.

set -uo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/build-targets.sh"
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
fails=0

# The stub answers like `nix build --json`: a bare string for a target named p (a path-valued
# attribute), outputs dev and out for a `^*` target other than s^*, out alone otherwise. It fails
# any call that names the target in $BROKEN.
mkdir -p "$root/bin"
cat >"$root/bin/nix" <<'EOF'
#!/usr/bin/env bash
echo "nix $*" >>"$T/log"
[[ -n "${BROKEN:-}" && " $* " == *" .#$BROKEN "* ]] && exit 1
printf '['
sep=
for arg; do
	[[ "$arg" == .#* ]] || continue
	t=${arg#.#} a=${t%%^*}
	printf '%s' "$sep"
	sep=,
	case "$t" in
	p) printf '"/nix/store/p"' ;;
	s^\*) printf '{"drvPath":"/nix/store/s.drv","outputs":{"out":"/nix/store/s"}}' ;;
	*^\*) printf '{"drvPath":"/nix/store/%s.drv","outputs":{"dev":"/nix/store/%s-dev","out":"/nix/store/%s"}}' "$a" "$a" "$a" ;;
	*) printf '{"drvPath":"/nix/store/%s.drv","outputs":{"out":"/nix/store/%s"}}' "$a" "$a" ;;
	esac
done
printf ']\n'
EOF
chmod +x "$root/bin/nix"

run() { # <broken-target> <target>...
	export T
	T=$(mktemp -d "$root/run.XXXXXX")
	local broken=$1
	shift
	printf '%s\n' "$@" >"$T/targets"
	: >"$T/log"
	: >"$T/results"
	: >"$T/failed"
	BROKEN=$broken PATH="$root/bin:$PATH" bash "$src" "$T/targets" "$T/results" "$T/failed" >"$T/stdout" 2>&1
	rc=$?
}

expect() { # <description> <expected> <actual>
	if [[ "$2" != "$3" ]]; then
		printf 'FAIL: %s\n  expected: %q\n  actual:   %q\n' "$1" "$2" "$3"
		fails=$((fails + 1))
	fi
}

calls() { wc -l <"$T/log" | tr -d ' '; }
row() { printf '%s\t%s\t%s\t%s\n' "$@"; }

run "" a p 'm^*' 's^*'
expect "batch: exit code" 0 "$rc"
expect "batch: one nix call" 1 "$(calls)"
expect "batch: one row per output, in target order" \
	"$(
		row a a /nix/store/a /nix/store/a.drv
		row p p /nix/store/p ''
		row 'm^*' 'm^dev' /nix/store/m-dev /nix/store/m.drv
		row 'm^*' 'm^out' /nix/store/m /nix/store/m.drv
		row 's^*' 's^out' /nix/store/s /nix/store/s.drv
	)" "$(cat "$T/results")"
expect "batch: no failures" "" "$(cat "$T/failed")"

run b a b p
expect "fallback: exit code" 0 "$rc"
expect "fallback: batch plus one call per target" 4 "$(calls)"
expect "fallback: built targets recorded, path-valued one included" \
	"$(
		row a a /nix/store/a /nix/store/a.drv
		row p p /nix/store/p ''
	)" "$(cat "$T/results")"
expect "fallback: broken target recorded" b "$(cat "$T/failed")"

((fails == 0)) && echo "build-targets.test.sh: all passed"
exit "$fails"
