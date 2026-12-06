#!/usr/bin/env bash
# Measure the peak memory of evaluation commands and report it against the job's memory limit.
#
#   eval-memory.sh run <label> -- <command...>   run the command, record its peak resident memory
#   eval-memory.sh report                        job summary table, warning at WARN_PERCENT
#   eval-memory.sh --self-test
#
# Peak memory is the command's VmHWM (peak resident set size), sampled from /proc while it runs.
# Nix's own GC statistics do not measure it: `heapSize` counts heap the collector reserved up front
# and never touched. Sampling can read low by what the process allocates in its last interval.
# Without /proc (macOS) nothing is recorded.
#
# The limit is the smallest finite memory.max on the path from this process's cgroup up to the root
# of the visible hierarchy. A container in its own cgroup namespace finds its limit at the root; a
# runner in a child cgroup of the host's mount finds it at its own path or an ancestor's.
#
# Environment: RUNNER_TEMP (samples go to $RUNNER_TEMP/eval-memory), GITHUB_STEP_SUMMARY (report).
set -euo pipefail

CGROUP_ROOT=${CGROUP_ROOT:-/sys/fs/cgroup}
PROC=${PROC:-/proc}
# Leaves room for the runner's own processes and for the flake to grow before an OOM kill.
WARN_PERCENT=80
INTERVAL=0.5

samples_file() { printf '%s/eval-memory/samples.tsv' "${RUNNER_TEMP:?}"; }

gib() { awk -v b="$1" 'BEGIN { printf "%.2f GiB", b / 2^30 }'; }

# VmHWM of a live process in bytes, empty once it is gone.
peak_of() {
	awk '$1 == "VmHWM:" { print $2 * 1024 }' "$PROC/$1/status" 2>/dev/null || true
}

cmd_run() {
	local label="${1:?usage: eval-memory.sh run <label> -- <command...>}"
	shift
	[[ "${1:-}" == -- ]] && shift
	(($#)) || { echo "eval-memory.sh run: no command" >&2; return 2; }

	"$@" &
	local pid=$! peak=0 v status=0
	# A non-interactive shell starts background jobs with SIGINT ignored: pass a cancel on.
	trap 'kill -TERM "$pid" 2>/dev/null || true' TERM INT
	while kill -0 "$pid" 2>/dev/null; do
		v=$(peak_of "$pid")
		if [[ "$v" =~ ^[0-9]+$ ]] && ((v > peak)); then peak=$v; fi
		sleep "$INTERVAL"
	done
	wait "$pid" || status=$?
	trap - TERM INT

	if ((peak > 0)); then
		mkdir -p "$(dirname "$(samples_file)")"
		printf '%s\t%s\n' "$label" "$peak" >>"$(samples_file)"
	fi
	return "$status"
}

memory_limit() {
	local rel v limit=''
	rel=$(awk -F: '$1 == "0" { print $3; exit }' "$PROC/self/cgroup" 2>/dev/null || true)
	[[ "$rel" == /* ]] || return 0
	while :; do
		v=$(cat "$CGROUP_ROOT${rel%/}/memory.max" 2>/dev/null || true)
		if [[ "$v" =~ ^[0-9]+$ ]] && [[ -z "$limit" || "$v" -lt "$limit" ]]; then limit=$v; fi
		[[ "$rel" == / ]] && break
		rel=$(dirname "$rel")
	done
	printf '%s' "$limit"
}

cmd_report() {
	local file label bytes extra limit pct skipped=0 rows=()
	file=$(samples_file)
	[[ -s "$file" ]] || return 0
	limit=$(memory_limit)

	while IFS=$'\t' read -r label bytes extra || [[ -n "$label" ]]; do
		if [[ -z "$label" || ! "$bytes" =~ ^[1-9][0-9]*$ || -n "$extra" ]]; then
			skipped=$((skipped + 1))
			continue
		fi
		if [[ -n "$limit" ]]; then
			pct=$((bytes * 100 / limit))
			rows+=("| $label | $(gib "$bytes") | ${pct}% |")
			if ((pct >= WARN_PERCENT)); then
				echo "::warning title=Evaluation memory::$label peaked at $(gib "$bytes"), ${pct}% of the job's $(gib "$limit") memory limit. Raise the runner's limit before an OOM kill takes the runner down."
			fi
		else
			rows+=("| $label | $(gib "$bytes") |")
		fi
	done <"$file"

	((skipped == 0)) || echo "::notice title=Evaluation memory::skipped $skipped unreadable sample(s) in $file"
	((${#rows[@]})) || return 0
	{
		echo "### Evaluation memory"
		echo
		if [[ -n "$limit" ]]; then
			echo "| Step | Peak resident memory | Share of the $(gib "$limit") memory limit |"
			echo "| --- | ---: | ---: |"
		else
			echo "| Step | Peak resident memory |"
			echo "| --- | ---: |"
		fi
		printf '%s\n' "${rows[@]}"
	} >>"${GITHUB_STEP_SUMMARY:?}"
}

self_test() {
	local t out fail=0
	t=$(mktemp -d)
	check() { if [[ "$2" != "$3" ]]; then echo "self-test FAILED ($1): got '$2', want '$3'" >&2; fail=1; fi; }
	contains() { if [[ "$2" != *"$3"* ]]; then echo "self-test FAILED ($1): '$3' not in: $2" >&2; fail=1; fi; }
	lacks() { if [[ "$2" == *"$3"* ]]; then echo "self-test FAILED ($1): '$3' in: $2" >&2; fail=1; fi; }

	# Limit lookup against a fake cgroup mount.
	mkdir -p "$t/proc/self" "$t/cg/a/b/c"
	echo 0::/a/b/c >"$t/proc/self/cgroup"
	echo max >"$t/cg/a/b/c/memory.max"
	echo 8589934592 >"$t/cg/a/b/memory.max"
	check "limit from an ancestor; root has no memory.max" "$(PROC=$t/proc CGROUP_ROOT=$t/cg memory_limit)" 8589934592
	echo 4294967296 >"$t/cg/a/memory.max"
	check "smallest limit on the path wins" "$(PROC=$t/proc CGROUP_ROOT=$t/cg memory_limit)" 4294967296
	echo 0::/ >"$t/proc/self/cgroup"
	echo 1073741824 >"$t/cg/memory.max"
	check "own cgroup namespace: limit at the root" "$(PROC=$t/proc CGROUP_ROOT=$t/cg memory_limit)" 1073741824
	echo max >"$t/cg/memory.max"
	check "no finite limit" "$(PROC=$t/proc CGROUP_ROOT=$t/cg memory_limit)" ''
	printf '1:name=systemd:/x\n' >"$t/proc/self/cgroup"
	check "cgroup v1 only" "$(PROC=$t/proc CGROUP_ROOT=$t/cg memory_limit)" ''

	# Report: 10 GiB limit, so 8 GiB is exactly 80%.
	echo 0::/ >"$t/proc/self/cgroup"
	echo 10737418240 >"$t/cg/memory.max"
	mkdir -p "$t/rt/eval-memory"
	report() {
		: >"$t/summary"
		out=$(RUNNER_TEMP=$t/rt GITHUB_STEP_SUMMARY=$t/summary PROC=$t/proc CGROUP_ROOT=$t/cg cmd_report)
	}
	printf 'Check flake\t8482560410\n' >"$t/rt/eval-memory/samples.tsv" # 79.0%
	report
	lacks "79% does not warn" "$out" "::warning"
	contains "79% row" "$(<"$t/summary")" "| Check flake | 7.90 GiB | 79% |"
	printf 'Check flake\t8589934592\n' >"$t/rt/eval-memory/samples.tsv" # 80%
	report
	contains "80% warns" "$out" "::warning title=Evaluation memory::Check flake peaked at 8.00 GiB, 80%"

	printf 'Instantiate checks\t5368709120\nCheck flake\t\nbroken\nCheck flake\t12x\nx\t1\t2\n' >"$t/rt/eval-memory/samples.tsv"
	report
	contains "valid row kept beside invalid ones" "$(<"$t/summary")" "| Instantiate checks | 5.00 GiB | 50% |"
	check "only the valid row" "$(grep -c '^| [A-Z]' "$t/summary")" 2 # header + one row
	contains "invalid rows counted" "$out" "skipped 4 unreadable sample(s)"
	printf 'Check flake\t6442450944' >"$t/rt/eval-memory/samples.tsv" # no trailing newline
	report
	contains "last line without newline" "$(<"$t/summary")" "| Check flake | 6.00 GiB | 60% |"

	echo max >"$t/cg/memory.max"
	report
	check "no limit: peak only" "$(tail -n 1 "$t/summary")" "| Check flake | 6.00 GiB |"
	lacks "no limit: no warning" "$out" "::warning"

	rm "$t/rt/eval-memory/samples.tsv"
	report
	check "no samples: no summary" "$(<"$t/summary")" ''

	# run: exit status passes through; a sample is recorded where /proc exists.
	local status=0
	RUNNER_TEMP=$t/rt2 cmd_run "Slow" -- sh -c 'sleep 1; exit 3' || status=$?
	check "run passes the exit status" "$status" 3
	if [[ -r /proc/self/status ]]; then
		contains "run records a sample" "$(cat "$t/rt2/eval-memory/samples.tsv" 2>/dev/null)" "Slow"$'\t'
	fi

	rm -rf "$t"
	((fail == 0)) && echo "self-test OK"
	return "$fail"
}

case "${1:-}" in
--self-test) self_test ;;
run) shift; cmd_run "$@" ;;
report) cmd_report ;;
*) echo "usage: eval-memory.sh run <label> -- <command...> | report | --self-test" >&2; exit 2 ;;
esac
