#!/usr/bin/env bash

# Build flake targets and record what each one produced.
#
# All targets go to a single `nix build`, so Nix schedules the union of their derivations in
# parallel instead of finishing one target before starting the next. That call prints no results
# when any target fails, so a failed batch is retried one target at a time to tell which ones
# built. Under --keep-going the batch has already built everything it could, so the retry costs
# little beyond evaluating each target again.
#
# Usage:
#   build-targets.sh <targets-file> <results-file> <failed-file>
#
# <targets-file> holds one flake attribute per line. Each target that builds is appended to
# <results-file> as `<target>\t<drv-path>\t<out-path>`, each one that fails to <failed-file>.
# Exits 0 either way: whether a failure matters is the caller's call.
#
# Env: NIX_CI_STORE, when set, is the store to build in, evaluating locally, as `build` does.

set -euo pipefail

targets_file=$1 results=$2 failed=$3

store=()
if [[ -n "${NIX_CI_STORE:-}" ]]; then store=(--store "$NIX_CI_STORE" --eval-store auto); fi

# The macOS runners' /bin/bash is 3.2: no mapfile, and under `set -u` it calls an empty array
# unbound, hence the ${store[@]+...} expansions below.
targets=() installables=()
while IFS= read -r t; do
	[[ -z "$t" ]] && continue
	targets+=("$t")
	installables+=(".#$t")
done <"$targets_file"
((${#targets[@]})) || exit 0

# `nix build --json` lists its results in installable order, which pairs them with the targets.
to_rows() { jq -r '.[] | [.drvPath, .outputs.out] | @tsv'; }

echo "::group::Building ${#targets[@]} targets"
if json=$(nix build ${store[@]+"${store[@]}"} --keep-going --no-link --json "${installables[@]}") \
	&& rows=$(to_rows <<<"$json") \
	&& [[ $(grep -c . <<<"$rows") -eq ${#targets[@]} ]]; then
	echo "::endgroup::"
	paste <(printf '%s\n' "${targets[@]}") <(printf '%s\n' "$rows") >>"$results"
	exit 0
fi
echo "::endgroup::"

echo "::warning::The batched build failed; building each target alone to find which ones fail."
for t in "${targets[@]}"; do
	echo "::group::Building $t"
	if json=$(nix build ${store[@]+"${store[@]}"} --keep-going --no-link --json ".#$t") \
		&& row=$(to_rows <<<"$json") && [[ -n "$row" ]]; then
		printf '%s\t%s\n' "$t" "$row" >>"$results"
	else
		printf '%s\n' "$t" >>"$failed"
	fi
	echo "::endgroup::"
done
