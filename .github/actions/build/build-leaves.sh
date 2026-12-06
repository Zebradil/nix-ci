#!/usr/bin/env bash

# Build the uncached leaves of one flake attr (see build-set.sh) and, when the
# attr matches REALIZE_FILTER on a leg that publishes, the toplevel itself.
#
# A realized toplevel is for hosts that pull their system from the cache and
# must not build anything. A manifest without it would promote a generation
# such a host refuses, so the caller publishes a manifest only when this
# reports `realized=true` for an attr it reported `realize=true` for. Leaves
# built before a failure are still pushed by the caller.
#
# Env:
#   ATTR             flake attr, e.g. checks.x86_64-linux.myhost-build
#   MAX_JOBS         parallel build jobs; empty leaves the Nix default
#   REALIZE_FILTER   bash regex over ATTR; empty realizes nothing
#   CACHE_URL        where this leg pushes; empty means it does not publish
#   EVENT_NAME       github.event_name; pull requests never realize
#   NIX_CI_STORE     optional remote store that builds run in
#   RUNNER_TEMP      leaves.txt is written here, for the push step
#   GITHUB_OUTPUT    receives realize=… and, on success, realized=true
#
# Exits 2 on an invalid REALIZE_FILTER, otherwise with the builds' status.

set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

realize=false
if [[ -n "${REALIZE_FILTER:-}" ]]; then
	# 0 match, 1 no match, 2 the regex does not compile.
	set +e
	[[ "$ATTR" =~ $REALIZE_FILTER ]]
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
	*) if ((rc == 0)) && [[ -n "${CACHE_URL:-}" ]]; then realize=true; fi ;;
	esac
fi
echo "realize=${realize}" >>"$GITHUB_OUTPUT"

drvs=$("$here/build-set.sh" "$ATTR")
# The push publishes what these produce, so it reads the same list.
printf '%s\n' "$drvs" >"$RUNNER_TEMP/leaves.txt"
if [[ -z "$drvs" && "$realize" != true ]]; then
	echo "Nothing uncached to build for ${ATTR}."
	exit 0
fi

# `<drv>^*` requests all outputs of each derivation.
targets=()
while IFS= read -r d; do
	[[ -n "$d" ]] && targets+=("${d}^*")
done <<<"$drvs"
# --keep-going: build as much as possible so the successful paths can still be
# published. A single broken derivation still fails the job through nix build's
# exit code, without forcing everything else to rebuild on the next run.
args=(build --keep-going --no-link)
if [[ -n "${MAX_JOBS:-}" ]]; then args+=(--max-jobs "$MAX_JOBS"); fi
if [[ -n "${NIX_CI_STORE:-}" ]]; then args+=(--store "$NIX_CI_STORE" --eval-store auto); fi
if ((${#targets[@]})); then nix "${args[@]}" "${targets[@]}"; fi

if [[ "$realize" == true ]]; then
	# After the leaves, so a failed leaf fails the job before any assembly.
	# Listed as a leaf, the toplevel's output closure joins what is published.
	top=$(nix path-info --derivation ".#${ATTR}")
	echo "Realizing ${ATTR} for hosts that pull it."
	nix "${args[@]}" "${top}^*"
	echo "$top" >>"$RUNNER_TEMP/leaves.txt"
	echo "realized=true" >>"$GITHUB_OUTPUT"
fi
