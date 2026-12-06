#!/usr/bin/env bash

# Regression test for build-leaves.sh with stubbed `nix` and build-set.sh:
# realization with no uncached leaves, pull-request and no-upload gating, an
# invalid filter, and failed leaf or toplevel builds (no realized=true, so the
# caller publishes no manifest).

# Conditions are single-quoted and the helpers they call look unused:
# check() evals both after each run.
# shellcheck disable=SC2016,SC2329
set -uo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/build-leaves.sh"
ATTR=checks.x86_64-linux.host-build
fails=0

# Runs build-leaves.sh in a fresh sandbox; sets $T, $rc, and the files
# $T/log (nix calls) and $T/out (GITHUB_OUTPUT).
run() { # <leaves> <filter> <cache-url> <event> [leaf-fails|top-fails]
	T=$(mktemp -d)
	mkdir -p "$T/bin"
	cp "$src" "$T/build-leaves.sh"
	printf '#!%s\nprintf "%%s" %q\n' "$BASH" "$1" >"$T/build-set.sh"
	cat >"$T/bin/nix" <<EOF
#!$BASH
echo "nix \$*" >>"$T/log"
case "\$*" in
  *path-info*) echo /nix/store/top.drv ;;
  *top.drv^\**) [[ "${5:-}" == top-fails ]] && exit 1 ;;
  *build*) [[ "${5:-}" == leaf-fails ]] && exit 1 ;;
esac
exit 0
EOF
	chmod +x "$T/build-set.sh" "$T/bin/nix"
	: >"$T/log"
	: >"$T/out"
	rc=0
	ATTR=$ATTR REALIZE_FILTER=$2 CACHE_URL=$3 EVENT_NAME=$4 RUNNER_TEMP=$T GITHUB_OUTPUT=$T/out \
		PATH="$T/bin:$PATH" bash "$T/build-leaves.sh" >"$T/stdout" 2>&1 || rc=$?
}

check() { # <name> <condition>
	if eval "$2"; then
		echo "ok   $1"
	else
		echo "FAIL $1 (rc=$rc)"
		sed 's/^/     /' "$T/out" "$T/log" "$T/stdout"
		fails=1
	fi
}

realized() { grep -qx realized=true "$T/out"; }
built_top() { grep -q 'top.drv^\*' "$T/log"; }

run "" '-build$' s3://c push
check "realizes with no uncached leaves" \
	'((rc == 0)) && grep -qx realize=true "$T/out" && realized && built_top && grep -qx /nix/store/top.drv "$T/leaves.txt"'

run "/nix/store/leaf.drv" '-build$' s3://c pull_request
check "pull requests never realize" \
	'((rc == 0)) && grep -qx realize=false "$T/out" && ! built_top && grep -q "leaf.drv^\*" "$T/log"'

run "" '-build$' "" push
check "legs without an upload URL never realize" \
	'((rc == 0)) && grep -qx realize=false "$T/out" && ! grep -q . "$T/log"'

run "" '[' s3://c push
check "invalid filter is a configuration error" \
	'((rc == 2)) && grep -q "not a valid bash regex" "$T/stdout" && ! grep -q . "$T/log"'

run "/nix/store/leaf.drv" '-build$' s3://c push leaf-fails
check "failed leaf: no realization, no realized=true" \
	'((rc != 0)) && grep -qx realize=true "$T/out" && ! realized && ! built_top'

run "/nix/store/leaf.drv" '-build$' s3://c push top-fails
check "failed toplevel: no realized=true" \
	'((rc != 0)) && grep -qx realize=true "$T/out" && ! realized && built_top'

run "" 'other' s3://c push
check "non-matching attr is a no-op" \
	'((rc == 0)) && grep -qx realize=false "$T/out" && ! grep -q . "$T/log"'

exit "$fails"
