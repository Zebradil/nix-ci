#!/usr/bin/env bash

# Publish kasha generation manifests for closures already pushed to the cache.
#
#   emit-manifest.sh [<attr> <paths-file>]...
#
# Runs `kasha emit` rather than kasha's emit-manifest action: GitHub's log view
# shows the step markers of a composite nested in a composite as raw text. The
# flake id, branch, generation id and timestamp follow that action's defaults,
# so a host reading `latest/…/<attr>` finds a manifest whichever published it.
#
# Env:
#   KASHA_FLAKE      flake id; empty means <host>/<owner>/<repo> of the repository, lowercased
#   BRANCH           empty means `pr` on pull requests, else the ref name
#   GEN              generation id; empty means <branch>-<short sha>-<attr>. Pass one attr with it
#   RELEASE_BRANCH   also file every manifest under this branch when set
#   S3_URL           `kasha emit --to`; KASHA_TOKEN and AWS_* are read by kasha itself
#   GITHUB_SERVER_URL, GITHUB_REPOSITORY, GITHUB_EVENT_NAME, GITHUB_REF_NAME,
#   GITHUB_SHA, GITHUB_WORKSPACE   provenance
#
# Exits 1 when any emit failed, after trying every other.

set -euo pipefail

kasha_src=github:zebradil/kasha/9ef04f3fdb87345607a1b0d2df2dd0cf67598d8e # v1.1.0

(($#)) || exit 0

sanitize() { printf '%s' "$1" | tr -c 'A-Za-z0-9_.-' '-'; }

flake=${KASHA_FLAKE:-}
if [[ -z "$flake" ]]; then
	flake=$(printf '%s' "${GITHUB_SERVER_URL#*://}/${GITHUB_REPOSITORY}" | LC_ALL=C tr '[:upper:]' '[:lower:]')
fi

branch=${BRANCH:-}
if [[ -z "$branch" ]]; then
	case "$GITHUB_EVENT_NAME" in
	pull_request | pull_request_target) branch="pr" ;;
	*) branch=$(sanitize "$GITHUB_REF_NAME") ;;
	esac
fi
branches=("$branch")
if [[ -n "${RELEASE_BRANCH:-}" ]]; then branches+=("$RELEASE_BRANCH"); fi

if ! timestamp=$(TZ=UTC0 git -C "$GITHUB_WORKSPACE" show -s \
	--date=format-local:%Y-%m-%dT%H:%M:%SZ --format=%cd "$GITHUB_SHA" 2>/dev/null); then
	timestamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)
	echo "::warning::commit $GITHUB_SHA not in a checkout at GITHUB_WORKSPACE; manifests stamped with the publish time"
fi

# kasha-bin comes from kasha's own cache, whatever the caller trusts.
kasha=$(NIX_CONFIG='extra-substituters = https://znix.zebradil.dev
extra-trusted-public-keys = kasha-ci-1:KNW/sz+Zz800U/IFZ38vH5rvlHtM3Fb0Q/wmDJquG+U=' \
	nix build --no-link --print-out-paths "${kasha_src}#kasha-bin^out")/bin/kasha

failed=false
while (($#)); do
	attr=$1 paths=$2
	shift 2
	for branch in "${branches[@]}"; do
		gen=${GEN:-"${branch}-${GITHUB_SHA:0:7}-$(sanitize "$attr")"}
		echo "Publishing manifest ${gen}"
		# stdout is the whole manifest, thousands of paths on one line; errors go to stderr.
		if ! "$kasha" emit --flake "$flake" --gen "$gen" --branch "$branch" --attr "$attr" \
			--timestamp "$timestamp" --to "$S3_URL" <"$paths" >/dev/null; then
			echo "::warning::manifest ${gen} was not published"
			failed=true
		fi
	done
done

[[ "$failed" != true ]]
