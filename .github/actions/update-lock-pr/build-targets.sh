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
# <targets-file> holds one flake attribute per line. Each target that builds appends one row per
# output to <results-file>: `<target>\t<key>\t<out-path>\t<drv-path>`. The key names the output
# for diffing: the target itself when it names no outputs and yields one, `<attr>^<output>`
# otherwise, so pre- and post-update outputs pair up by name even when an update adds or drops
# an output. The drv path is
# empty for a path-valued attribute, which has no derivation. Each target that fails is appended
# to <failed-file>. Exits 0 either way: whether a failure matters is the caller's call.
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

# `nix build --json` lists its results in installable order, which pairs them with the targets
# given as arguments. A path-valued attribute yields a bare store path string, not an object.
to_rows() { # <target>...
	jq -r '
		if length != ($ARGS.positional | length) then error("result count mismatch") else . end
		| to_entries[]
		| $ARGS.positional[.key] as $t
		| .value
		| if type == "string" then [$t, $t, ., ""]
		  else (.outputs | to_entries) as $outs | .drvPath as $drv
		    | $outs[]
		    | [$t, (if ($outs | length) == 1 and ($t | contains("^") | not) then $t
		            else "\($t | sub("\\^[^^]*$"; ""))^\(.key)" end),
		       .value, $drv]
		  end
		| @tsv' --args "$@"
}

echo "::group::Building ${#targets[@]} targets"
if json=$(nix build ${store[@]+"${store[@]}"} --keep-going --no-link --json "${installables[@]}") \
	&& rows=$(to_rows "${targets[@]}" <<<"$json"); then
	echo "::endgroup::"
	printf '%s\n' "$rows" >>"$results"
	exit 0
fi
echo "::endgroup::"

echo "::warning::The batched build failed; building each target alone to find which ones fail."
for t in "${targets[@]}"; do
	echo "::group::Building $t"
	if json=$(nix build ${store[@]+"${store[@]}"} --keep-going --no-link --json ".#$t") \
		&& rows=$(to_rows "$t" <<<"$json") && [[ -n "$rows" ]]; then
		printf '%s\n' "$rows" >>"$results"
	else
		printf '%s\n' "$t" >>"$failed"
	fi
	echo "::endgroup::"
done
