#!/usr/bin/env bash

# Print the store paths to publish for one target built by uncached-leaves or
# batched-leaves, sorted and deduplicated.
#
#   resolve-paths.sh <leaves-file> [<top-drv>]
#
# What the build produced: the outputs of the leaves it built, with their
# runtime closures. Derived from the build, never from what else the store
# holds, so a long-lived or shared store publishes the same set as a fresh
# runner. Plus the toplevel's .drv recipe closure (its input drvs and source
# paths, text at KB scale): that is what lets a consuming host run the
# toplevel's assembly locally, substituting every input from the cache, instead
# of needing the toplevel output itself.
#
# Env: NIX_CI_STORE, the remote store the leaves were built in, if any.

set -euo pipefail

leaves="${1:?usage: resolve-paths.sh <leaves-file> [<top-drv>]}"
top_drv="${2:-}"

# The outputs live wherever they were built; build-set.sh copied the recipe there too.
store=(nix-store)
if [[ -n "${NIX_CI_STORE:-}" ]]; then store+=(--store "$NIX_CI_STORE"); fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

xargs -r "${store[@]}" --query --outputs <"$leaves" | sort -u >"$tmp/outputs"
# --print-invalid lists the missing paths in one call, so a partial build contributes its finished
# outputs without spawning a process per path.
xargs -r "${store[@]}" --check-validity --print-invalid <"$tmp/outputs" 2>/dev/null \
	| sort -u >"$tmp/invalid" || true
{
	comm -23 "$tmp/outputs" "$tmp/invalid" | xargs -r "${store[@]}" --query --requisites
	# Store-valid by construction, having just been instantiated.
	if [[ -n "$top_drv" ]]; then "${store[@]}" --query --requisites "$top_drv"; fi
} | sort -u
