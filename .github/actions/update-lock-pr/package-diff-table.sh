#!/usr/bin/env bash

set -euo pipefail

# Usage: package-diff-table.sh <lines-file>
#
# Renders `nix store diff-closures` output of several targets as Markdown tables. The input holds
# one "<target>\t<diff-closures line>" per line, plus a "<target>\t" line per target so a target
# whose diff is empty still counts. Identical changes across targets collapse into one row whose
# Targets column reads "all" or "all except …" when every or most targets have it. Size-only
# changes go into a collapsed section, since they are mostly rebuild noise.
#
# Plain POSIX awk: the Linux runners ship mawk and the macOS runners BSD awk.

lines_file="${1:?Usage: package-diff-table.sh <lines-file>}"

awk -F'\t' '
	{
		target = $1
		if (!(target in seen)) {
			seen[target] = 1; names[++ntargets] = target
			# <type>.<system>.<name> reads as <name>. A label two targets share falls back to the
			# full attribute in list().
			short = target
			sub(/^[^.]*\.[^.]*\./, "", short)
			label[target] = short; nlabel[short]++
		}

		# A diff-closures line is "name: OLD → NEW, SIZE", "name: OLD → NEW" or "name: SIZE",
		# where OLD and NEW may be comma-separated version lists.
		i = index($2, ": ")
		if (i == 0) next
		name = substr($2, 1, i - 1)
		rest = substr($2, i + 2)
		old = ""; new = ""; size = rest
		j = index(rest, " → ")
		if (j) {
			old = substr(rest, 1, j - 1)
			new = substr(rest, j + length(" → "))
			size = ""
			if (match(new, /, [-+]?[0-9.]+ [KMGTPE]iB$/)) {
				size = substr(new, RSTART + 2)
				new = substr(new, 1, RSTART - 1)
			}
		}
		if (size != "" && size !~ /^[-+]/) size = "+" size
		key = name "\t" old "\t" new "\t" size
		if (!(key in count)) keys[++nkeys] = key
		count[key]++
		has[key, target] = 1
	}
	# The shorter of the targets that have the change and the ones that lack it.
	function list(key, want,   t, n, out) {
		out = ""
		for (t = 1; t <= ntargets; t++) {
			n = names[t]
			if (((key, n) in has) != want) continue
			out = out (out == "" ? "" : ", ") "`" (nlabel[label[n]] > 1 ? n : label[n]) "`"
		}
		return out
	}
	END {
		for (k = 1; k <= nkeys; k++) {
			key = keys[k]
			if (count[key] == ntargets) targets = "all"
			else if (count[key] * 2 > ntargets) targets = "all except " list(key, 0)
			else targets = list(key, 1)
			print key "\t" targets
		}
	}
' "$lines_file" | LC_ALL=C sort -t$'\t' -k1,1 -k2,2 -k3,3 | awk -F'\t' '
	$2 == "" && $3 == "" { sizes[++nsizes] = "| " $1 " | " $4 " | " $5 " |"; next }
	{ versions[++nversions] = "| " $1 " | " $2 " | " $3 " | " $4 " | " $5 " |" }
	END {
		if (nversions) {
			print "| Package | Old | New | Size | Targets |"
			print "|---|---|---|--:|---|"
			for (i = 1; i <= nversions; i++) print versions[i]
		}
		if (nsizes) {
			printf "\n<details>\n<summary>Size-only changes (%d)</summary>\n\n", nsizes
			print "| Package | Size | Targets |"
			print "|---|--:|---|"
			for (i = 1; i <= nsizes; i++) print sizes[i]
			print "\n</details>"
		}
	}
'
