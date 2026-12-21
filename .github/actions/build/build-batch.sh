#!/usr/bin/env bash

# Build a batch of flake attrs for this runner's system in one job: evaluate
# them in a single process, plan each the way uncached-leaves does
# (build-set.sh), build the union of their uncached leaves in one `nix build`,
# then realize the toplevels REALIZE_FILTER selects.
#
# One job per system rather than one per attr: an attr with nothing to build
# still costs its own job a runner, an input fetch and a full evaluation, and on
# a self-hosted pool those jobs crowd out the ones with real work.
#
# Env:
#   ATTRS            whitespace-separated flake attrs, all for this runner's system
#   MAX_JOBS         parallel build jobs; empty leaves the Nix default
#   REALIZE_FILTER   bash regex over each attr; empty realizes nothing
#   CACHE_URL        where this leg pushes; empty means it does not publish
#   EVENT_NAME       github.event_name; pull requests never realize
#   NIX_CI_STORE     optional remote store that builds run in
#   RUNNER_TEMP      the batch directory is created here
#   GITHUB_OUTPUT    receives dir=<batch directory>
#   GITHUB_STEP_SUMMARY  receives a table of what happened to each attr
#
# The batch directory holds targets.tsv, one `<attr>\t<drv>\t<realize>` line
# per attr (drv empty when it failed to evaluate), and per line n (from 1):
# n.leaves, the derivations built for it, ending with its toplevel once that is
# realized, and n.realized when it is.
#
# Exits 2 on an invalid REALIZE_FILTER; 1, after building everything it could,
# when an attr failed to evaluate, plan, build or realize.

# No mapfile or associative arrays: the macOS runners' /bin/bash is 3.2.

set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
dir="$RUNNER_TEMP/batch"
rm -rf "$dir"
mkdir -p "$dir"
echo "dir=${dir}" >>"$GITHUB_OUTPUT"

read -r -d '' -a attrs <<<"${ATTRS:?ATTRS is required}" || true

# Whether this leg realizes anything at all; each attr must still match.
realizing=false
if [[ -n "${REALIZE_FILTER:-}" ]]; then
	# 0 match, 1 no match, 2 the regex does not compile.
	set +e
	[[ "" =~ $REALIZE_FILTER ]]
	rc=$?
	set -e
	if ((rc == 2)); then
		echo "::error::realize-filter is not a valid bash regex: ${REALIZE_FILTER}"
		exit 2
	fi
	# Pull requests skip it even where a hosted leg keeps an upload URL: a
	# hosted runner would assemble the whole closure on its own disk.
	case "${EVENT_NAME:-}" in
	pull_request | pull_request_target) ;;
	*) if [[ -n "${CACHE_URL:-}" ]]; then realizing=true; fi ;;
	esac
fi

build=(nix build --keep-going --no-link)
if [[ -n "${MAX_JOBS:-}" ]]; then build+=(--max-jobs "$MAX_JOBS"); fi
store=(nix-store)
if [[ -n "${NIX_CI_STORE:-}" ]]; then
	build+=(--store "$NIX_CI_STORE" --eval-store auto)
	store+=(--store "$NIX_CI_STORE")
fi

# Are the outputs of every derivation in a leaves file valid in the build store?
leaves_built() {
	[[ -s "$1" ]] || return 0
	xargs "${store[@]}" --query --outputs <"$1" | xargs "${store[@]}" --check-validity >/dev/null 2>&1
}

failed=false

# --- evaluate ------------------------------------------------------------------

ref=$(nix flake metadata --json . | jq -r .url)
# The batch evaluation is a job's largest; the eval-memory action, when the
# job set it up, reports its peak.
measure=()
if command -v eval-memory.sh >/dev/null; then measure=(eval-memory.sh run "Batch evaluation" --); fi
drvs=()
# --expr with the file's text, not --file: only --expr evaluates pure, as
# `.#attr` does. A dirty checkout has no locked URL, which a pure evaluation
# refuses; the fallback below then evaluates each attr.
if json=$(${measure[@]+"${measure[@]}"} nix eval --json --expr "$(cat "$here/drv-paths.nix")" drvPaths --argstr ref "$ref" \
	--argstr attrs "$(printf '%s\n' "${attrs[@]}" | jq -R . | jq -sc .)"); then
	while IFS= read -r d; do drvs+=("$d"); done < <(jq -r '.[]' <<<"$json")
else
	echo "::warning::batch evaluation failed; evaluating each attr on its own"
fi

: >"$dir/targets.tsv"
for i in "${!attrs[@]}"; do
	attr=${attrs[$i]}
	drv=${drvs[$i]:-}
	if [[ -z "$drv" ]]; then
		# On its own, so the error is printed and the other attrs still build.
		if ! drv=$(nix path-info --derivation ".#${attr}"); then
			echo "::error::${attr} failed to evaluate"
			drv="" failed=true
		fi
	fi
	realize=false
	if [[ "$realizing" == true && "$attr" =~ $REALIZE_FILTER ]]; then realize=true; fi
	printf '%s\t%s\t%s\n' "$attr" "$drv" "$realize" >>"$dir/targets.tsv"
done

# --- plan ----------------------------------------------------------------------

# Builds and the later path queries happen in the remote store, so it needs the
# recipes. One copy for the batch; build-set.sh leaves that to its caller when
# handed a drv.
all_drvs=()
while IFS= read -r d; do all_drvs+=("$d"); done < <(cut -f2 "$dir/targets.tsv" | grep . || true)
if [[ -n "${NIX_CI_STORE:-}" && ${#all_drvs[@]} -gt 0 ]]; then
	nix copy --derivation --to "$NIX_CI_STORE" "${all_drvs[@]}"
fi

n=0
while IFS=$'\t' read -r attr drv _; do
	n=$((n + 1))
	: >"$dir/$n.leaves"
	[[ -n "$drv" ]] || continue
	if ! "$here/build-set.sh" "$attr" "$drv" | { grep . || true; } >"$dir/$n.leaves"; then
		echo "::error::could not plan ${attr}"
		echo plan-failed >"$dir/$n.status"
		failed=true
	elif [[ ! -s "$dir/$n.leaves" ]]; then
		echo "Nothing uncached to build for ${attr}."
	fi
done <"$dir/targets.tsv"

# --- build ---------------------------------------------------------------------

# Leaves shared between attrs build once. `<drv>^*` requests all outputs.
# --keep-going: build as much as possible so the successful paths can still be
# published; a broken derivation still fails the job through the exit code.
targets=()
while IFS= read -r d; do targets+=("${d}^*"); done < <(cat "$dir"/*.leaves | sort -u)
if ((${#targets[@]})); then
	if ! "${build[@]}" "${targets[@]}"; then failed=true; fi
fi

# --- realize -------------------------------------------------------------------

# A toplevel is realized only once its own leaves have built, so a broken leaf
# of one host does not hold back another's, nor gets rebuilt by the assembly.
# Listed as a leaf, a realized toplevel's output closure joins what is published.
due=()
n=0
while IFS=$'\t' read -r attr drv realize; do
	n=$((n + 1))
	[[ "$realize" == true && -n "$drv" ]] || continue
	if leaves_built "$dir/$n.leaves"; then
		echo "Realizing ${attr} for hosts that pull it."
		due+=("${drv}^*")
	else
		echo "::error::not realizing ${attr}: its leaves did not build"
	fi
done <"$dir/targets.tsv"
if ((${#due[@]})); then
	"${build[@]}" "${due[@]}" || true
	n=0
	while IFS=$'\t' read -r attr drv realize; do
		n=$((n + 1))
		[[ "$realize" == true && -n "$drv" ]] || continue
		top=$(mktemp)
		echo "$drv" >"$top"
		if leaves_built "$dir/$n.leaves" && leaves_built "$top"; then
			echo "$drv" >>"$dir/$n.leaves"
			: >"$dir/$n.realized"
		fi
		rm -f "$top"
	done <"$dir/targets.tsv"
fi

# --- report --------------------------------------------------------------------

{
	echo "### Batch"
	echo
	echo "| Attribute | Uncached leaves | Result |"
	echo "| --- | --- | --- |"
	n=0
	while IFS=$'\t' read -r attr drv realize; do
		n=$((n + 1))
		leaves=$(grep -c . "$dir/$n.leaves" || true)
		# A realized toplevel is listed last but is not an uncached leaf.
		if [[ -f "$dir/$n.realized" ]]; then leaves=$((leaves - 1)); fi
		if [[ -z "$drv" ]]; then
			result="evaluation failed"
		elif [[ -f "$dir/$n.status" ]]; then
			result="planning failed"
		elif ! leaves_built "$dir/$n.leaves"; then
			result="build failed"
		elif ((leaves == 0)); then
			result="nothing to build"
		else
			result="built"
		fi
		if [[ "$realize" == true ]]; then
			if [[ -f "$dir/$n.realized" ]]; then
				result+=", realized"
			else
				result+=", not realized"
				failed=true
			fi
		fi
		[[ "$result" != "build failed" ]] || failed=true
		echo "| \`${attr}\` | ${leaves} | ${result} |"
	done <"$dir/targets.tsv"
} >>"${GITHUB_STEP_SUMMARY:-/dev/null}"

[[ "$failed" != true ]]
