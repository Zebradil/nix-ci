#!/usr/bin/env bash

# Regression test for build-batch.sh and emit-manifests.sh with stubbed `nix`,
# `nix-store`, build-set.sh and kasha: one build for the union of the leaves,
# the per-attr fallback when the batch evaluation fails, realization gated on
# each attr's own leaves and on the event, and which manifests get emitted.

# Conditions are single-quoted and the helpers they call look unused:
# check() evals both after each run.
# shellcheck disable=SC2016,SC2329
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fails=0

# A fresh sandbox in $T. Store paths are /nix/store/<name>.drv with the single
# output /nix/store/<name>; a built output gets a file in $T/valid, and a drv
# listed in $T/broken fails to build.
setup() {
	T=$(mktemp -d)
	mkdir -p "$T/bin" "$T/plan" "$T/valid"
	cp "$here/build-batch.sh" "$here/emit-manifests.sh" "$here/emit-manifest.sh" "$here/drv-paths.nix" "$T/"
	: >"$T/log"
	: >"$T/broken"
	cat >"$T/build-set.sh" <<EOF
#!$BASH
cat "$T/plan/\$1" 2>/dev/null || true
EOF
	cat >"$T/bin/nix" <<EOF
#!$BASH
echo "nix \$*" >>"$T/log"
case "\$1 \$2" in
  "flake metadata") echo '{"url":"git+file:///repo?rev=abc"}' ;;
  "eval --json") [[ -f "$T/eval.json" ]] || exit 1; cat "$T/eval.json" ;;
  "path-info --derivation") f="$T/pathinfo/\${3#.#}"; [[ -f "\$f" ]] || { echo "error: \$3 broke" >&2; exit 1; }; cat "\$f" ;;
  "build --keep-going")
    rc=0
    for a in "\$@"; do
      [[ "\$a" == *'^*' ]] || continue
      d=\${a%'^*'}
      if grep -qxF "\$d" "$T/broken"; then rc=1; else n=\${d#/nix/store/}; : >"$T/valid/\${n%.drv}"; fi
    done
    exit \$rc ;;
  "build --no-link") echo "$T" ;;
esac
exit 0
EOF
	cat >"$T/bin/nix-store" <<EOF
#!$BASH
case "\$1 \$2" in
  "--query --outputs") shift 2; for d in "\$@"; do echo "\${d%.drv}"; done ;;
  "--check-validity "*) shift; for p in "\$@"; do [[ -f "$T/valid/\${p#/nix/store/}" ]] || exit 1; done ;;
esac
EOF
	cat >"$T/bin/kasha" <<EOF
#!$BASH
echo "kasha \$*" >>"$T/log"
echo '{"closure":[]}'
[[ ! -f "$T/box-down" ]]
EOF
	chmod +x "$T/build-set.sh" "$T/bin/"*
}

run() { # <attrs> <filter> <cache-url> <event>
	rc=0
	ATTRS=$1 REALIZE_FILTER=$2 CACHE_URL=$3 EVENT_NAME=$4 RUNNER_TEMP=$T \
		GITHUB_OUTPUT=$T/out GITHUB_STEP_SUMMARY=$T/summary PATH="$T/bin:$PATH" \
		"$BASH" "$T/build-batch.sh" >"$T/stdout" 2>&1 || rc=$?
}

emit() { # <event> [<release-branch>]
	rc=0
	BATCH_DIR=$T/batch KASHA_ATTR='{0}' KASHA_FLAKE='' RELEASE_BRANCH=${2:-} \
		S3_URL=https://box GITHUB_SERVER_URL=https://github.com GITHUB_REPOSITORY=Owner/Repo \
		GITHUB_EVENT_NAME=$1 GITHUB_REF_NAME=main GITHUB_SHA=0123456789abcdef GITHUB_WORKSPACE=$T \
		PATH="$T/bin:$PATH" "$BASH" "$T/emit-manifests.sh" >"$T/stdout" 2>&1 || rc=$?
}

check() { # <name> <condition>
	if eval "$2"; then
		echo "ok   $1"
	else
		echo "FAIL $1 (rc=$rc)"
		sed 's/^/     /' "$T/log" "$T/stdout" "$T/batch/targets.tsv" "$T/summary" 2>/dev/null
		fails=1
	fi
}

builds() { grep -c '^nix build' "$T/log"; }

# Two hosts sharing a leaf, plus a host with nothing to build.
setup
echo '["/nix/store/a.drv","/nix/store/b.drv","/nix/store/c.drv"]' >"$T/eval.json"
printf '/nix/store/x.drv\n/nix/store/shared.drv\n' >"$T/plan/a-build"
printf '/nix/store/shared.drv\n' >"$T/plan/b-build"
run "a-build b-build
c-build" '' '' pull_request
check "builds the union of the leaves once" \
	'((rc == 0)) && [[ $(builds) == 1 ]] && grep -q "^nix build.* /nix/store/shared.drv^\* /nix/store/x.drv^\*$" "$T/log"'
check "records every attr with its drv" \
	'[[ $(cut -f1,2 "$T/batch/targets.tsv" | tr "\t\n" ":,") == "a-build:/nix/store/a.drv,b-build:/nix/store/b.drv,c-build:/nix/store/c.drv," ]]'
check "evaluates once" '! grep -q "path-info" "$T/log" && [[ $(grep -c "^nix eval" "$T/log") == 1 ]]'
check "reports an attr with nothing to build" 'grep -q "Nothing uncached to build for c-build" "$T/stdout" && grep -q "c-build\` | 0 | nothing to build" "$T/summary"'

# The batch evaluation fails; one attr also fails on its own.
setup
mkdir -p "$T/pathinfo"
echo /nix/store/a.drv >"$T/pathinfo/a-build"
printf '/nix/store/x.drv\n' >"$T/plan/a-build"
run "a-build b-build" '' '' pull_request
check "falls back to evaluating each attr, builds the ones that evaluate" \
	'((rc == 1)) && grep -q "^nix build.* /nix/store/x.drv^\*$" "$T/log" && grep -q "b-build failed to evaluate" "$T/stdout"'
check "an attr that fails to evaluate has no drv" 'grep -qxF $'"'"'b-build\t\tfalse'"'"' "$T/batch/targets.tsv"'

# Both hosts due for realization; a's leaf breaks.
setup
echo '["/nix/store/a.drv","/nix/store/b.drv"]' >"$T/eval.json"
echo /nix/store/x.drv >"$T/plan/a-build"
echo /nix/store/y.drv >"$T/plan/b-build"
echo /nix/store/x.drv >"$T/broken"
run "a-build b-build" '-build$' https://box push
check "realizes only the toplevel whose own leaves built" \
	'((rc == 1)) && grep -q "^nix build.* /nix/store/b.drv^\*$" "$T/log" && ! grep -q "a.drv^" "$T/log" && [[ -f $T/batch/2.realized && ! -f $T/batch/1.realized ]]'
check "a realized toplevel joins its leaves" '[[ $(tail -1 "$T/batch/2.leaves") == /nix/store/b.drv ]]'
check "summary counts leaves without the toplevel" 'grep -q "b-build\` | 1 | built, realized" "$T/summary"'

# emit-manifests.sh on that batch: a's due toplevel is missing, b gets manifests.
echo /nix/store/x >"$T/batch/1.paths"
echo /nix/store/y >"$T/batch/2.paths"
emit push v1.2.3
check "emits for realized attrs only, under each branch" \
	'((rc == 0)) && [[ $(grep -c "^kasha emit" "$T/log") == 2 ]] && ! grep -q -- "--attr a-build" "$T/log"'
check "files manifests where the emit-manifest action would" \
	'grep -q -- "--flake github.com/owner/repo --gen main-0123456-b-build --branch main --attr b-build" "$T/log" && grep -q -- "--gen v1.2.3-0123456-b-build --branch v1.2.3" "$T/log"'
check "keeps the manifest out of the log" '! grep -q closure "$T/stdout"'
touch "$T/box-down"
emit push v1.2.3
check "a failed emit fails the step after trying the rest" \
	'((rc == 1)) && [[ $(grep -c "^kasha emit" "$T/log") == 4 ]] && [[ $(grep -c "was not published" "$T/stdout") == 2 ]]'

# emit-manifest.sh as update-lock-pr calls it, with its own generation id.
rm "$T/box-down"
rc=0
GEN=automation-abc BRANCH=automation S3_URL=https://box GITHUB_SERVER_URL=https://github.com \
	GITHUB_REPOSITORY=Owner/Repo GITHUB_EVENT_NAME=push GITHUB_REF_NAME=main GITHUB_SHA=0123456789abcdef \
	GITHUB_WORKSPACE=$T PATH="$T/bin:$PATH" \
	"$BASH" "$T/emit-manifest.sh" update "$T/batch/2.paths" >"$T/stdout" 2>&1 || rc=$?
check "an explicit branch and generation id win" \
	'((rc == 0)) && grep -q -- "--gen automation-abc --branch automation --attr update" "$T/log"'

# A pull request never realizes; a bad filter fails before anything runs.
setup
echo '["/nix/store/a.drv"]' >"$T/eval.json"
run a-build '-build$' https://box pull_request
check "pull requests never realize" '((rc == 0)) && ! grep -q "a.drv^" "$T/log" && grep -qxF $'"'"'a-build\t/nix/store/a.drv\tfalse'"'"' "$T/batch/targets.tsv"'
setup
run a-build '(' https://box push
check "an invalid filter exits 2" '((rc == 2)) && ! grep -q "^nix eval" "$T/log"'

exit "$fails"
