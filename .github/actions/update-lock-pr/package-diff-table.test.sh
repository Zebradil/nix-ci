#!/usr/bin/env bash

# Regression test for package-diff-table.sh: targets read by their short name, a target with an
# empty diff still counts toward "all", and two targets sharing a short label show their full
# attributes.

set -uo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/package-diff-table.sh"
lines=$(mktemp)
trap 'rm -f "$lines"' EXIT

h1=checks.x86_64-linux.h1
h2=checks.x86_64-linux.h2
printf '%s\n' \
	"$h1"$'\t' "$h1"$'\tzstd: 1.5.7 → 1.6.0, +12.0 KiB' "$h1"$'\tgh: 2.1 → 2.2' \
	"$h2"$'\t' "$h2"$'\tzstd: 1.5.7 → 1.6.0, +12.0 KiB' \
	$'devShells.x86_64-linux.default\t' \
	$'devShells.aarch64-darwin.default\t' $'devShells.aarch64-darwin.default\tgh: 2.1 → 2.2' \
	>"$lines"

# shellcheck disable=SC2016 # backticks are Markdown, not command substitution
expected='| Package | Old | New | Size | Targets |
|---|---|---|--:|---|
| gh | 2.1 | 2.2 |  | `h1`, `devShells.aarch64-darwin.default` |
| zstd | 1.5.7 | 1.6.0 | +12.0 KiB | `h1`, `h2` |'
actual=$(bash "$src" "$lines")
if [[ "$actual" != "$expected" ]]; then
	printf 'FAIL\n--- expected\n%s\n--- actual\n%s\n' "$expected" "$actual"
	exit 1
fi
echo "package-diff-table.test.sh: all passed"
