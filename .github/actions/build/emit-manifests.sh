#!/usr/bin/env bash

# Publish a kasha generation manifest for each attr of a batch, naming the
# paths pushed for it.
#
# Env:
#   BATCH_DIR        build-batch.sh's directory, with n.paths for each pushed line n
#   KASHA_ATTR       retention group, `{0}` standing for the attr; empty means the attr
#   plus what emit-manifest.sh reads
#
# Skips a line with no pushed paths, and one whose due toplevel was not
# realized: that manifest would promote a generation pulling hosts refuse.

set -euo pipefail

manifests=()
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
	manifests+=("${group//\{0\}/$attr}" "$paths")
done <"$BATCH_DIR/targets.tsv"

# bash 3.2 on macOS calls an empty array unbound under `set -u`.
"$(dirname "${BASH_SOURCE[0]}")/emit-manifest.sh" ${manifests[@]+"${manifests[@]}"}
