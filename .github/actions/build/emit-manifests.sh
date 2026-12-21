#!/usr/bin/env bash

# Publish a kasha generation manifest for each attr of a batch, naming the
# paths pushed for it.
#
# kasha's emit-manifest action takes one attr per step, and a batch's attrs are
# known only at run time, so this calls `kasha emit` itself. The flake id,
# branch, generation id and timestamp follow that action's defaults
# (zebradil/kasha .github/actions/emit-manifest), so a batch files every
# manifest exactly where a job per attr would: a host reading `latest/…/<attr>`
# keeps finding its own.
#
# Env:
#   KASHA_BIN        the kasha binary
#   BATCH_DIR        build-batch.sh's directory, with n.paths for each pushed line n
#   KASHA_ATTR       retention group, `{0}` standing for the attr; empty means the attr
#   KASHA_FLAKE      flake id; empty means <host>/<owner>/<repo> of the repository, lowercased
#   RELEASE_BRANCH   also file every manifest under this branch when set
#   S3_URL           `kasha emit --to`; KASHA_TOKEN and AWS_* are read by kasha itself
#   GITHUB_SERVER_URL, GITHUB_REPOSITORY, GITHUB_EVENT_NAME, GITHUB_REF_NAME,
#   GITHUB_SHA, GITHUB_WORKSPACE   provenance, as the action reads them
#
# Skips a line with no pushed paths, and one whose due toplevel was not
# realized: that manifest would promote a generation pulling hosts refuse.
# Exits 1 when any emit failed, after trying every other.

set -euo pipefail

sanitize() { printf '%s' "$1" | tr -c 'A-Za-z0-9_.-' '-'; }

flake=${KASHA_FLAKE:-}
if [[ -z "$flake" ]]; then
	flake=$(printf '%s' "${GITHUB_SERVER_URL#*://}/${GITHUB_REPOSITORY}" | LC_ALL=C tr '[:upper:]' '[:lower:]')
fi

case "$GITHUB_EVENT_NAME" in
pull_request | pull_request_target) branches=(pr) ;;
*) branches=("$(sanitize "$GITHUB_REF_NAME")") ;;
esac
if [[ -n "${RELEASE_BRANCH:-}" ]]; then branches+=("$RELEASE_BRANCH"); fi

if ! timestamp=$(TZ=UTC0 git -C "$GITHUB_WORKSPACE" show -s \
	--date=format-local:%Y-%m-%dT%H:%M:%SZ --format=%cd "$GITHUB_SHA" 2>/dev/null); then
	timestamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)
	echo "::warning::commit $GITHUB_SHA not in a checkout at GITHUB_WORKSPACE; manifests stamped with the publish time"
fi

failed=false
n=0
while IFS=$'\t' read -r attr _ realize; do
	n=$((n + 1))
	paths="$BATCH_DIR/$n.paths"
	[[ -s "$paths" ]] || continue
	if [[ "$realize" == true && ! -f "$BATCH_DIR/$n.realized" ]]; then
		echo "::warning::no manifest for ${attr}: its toplevel was due but not realized"
		continue
	fi
	group=${KASHA_ATTR:-'{0}'}
	group=${group//\{0\}/$attr}
	for branch in "${branches[@]}"; do
		gen="${branch}-${GITHUB_SHA:0:7}-$(sanitize "$group")"
		echo "Publishing manifest ${gen}"
		if ! "$KASHA_BIN" emit --flake "$flake" --gen "$gen" --branch "$branch" --attr "$group" \
			--timestamp "$timestamp" --to "$S3_URL" <"$paths"; then
			echo "::warning::manifest ${gen} was not published"
			failed=true
		fi
	done
done <"$BATCH_DIR/targets.tsv"

[[ "$failed" != true ]]
