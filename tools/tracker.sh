#!/usr/bin/env bash
# Summarize and check the Local Markdown issue tracker in .scratch/.
# See docs/agents/issue-tracker.md for the conventions this enforces.
#
#   tools/tracker.sh open    one line per open issue: id, status, criteria ticked/total,
#                            "merged" when a commit subject on HEAD names the issue, title
#   tools/tracker.sh check   exit 1 when an issue breaks the lifecycle rules
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

# Prints: path<TAB>state<TAB>status<TAB>type<TAB>ticked<TAB>total<TAB>title, with "-" for a
# missing field because read collapses empty tab-separated fields.
scan() {
	awk '
		FNR == 1 {
			if (path) emit()
			path = FILENAME; state = "-"; status = "-"; type = "-"; ticked = 0; total = 0
			title = $0; sub(/^# ([0-9]+: )?/, "", title); in_criteria = 0
		}
		/^State:/ && state == "-" { state = $2 }
		/^Status:/ && status == "-" { status = $2 }
		/^Type:/ && type == "-" { type = $2 }
		/^## / { in_criteria = ($0 ~ /^## Acceptance criteria/) }
		in_criteria && /^- \[[ x]\] / { total++; if ($0 ~ /^- \[x\]/) ticked++ }
		END { if (path) emit() }
		function emit() {
			printf "%s\t%s\t%s\t%s\t%d\t%d\t%s\n", path, state, status, type, ticked, total, title
		}
	' .scratch/*/issues/*.md
}

# "architecture-review/41" from ".scratch/architecture-review/issues/41-slug.md"
issue_id() {
	local path="$1" slug num
	slug="${path#.scratch/}"; slug="${slug%%/*}"
	num="$(basename "$path")"; num="${num%%-*}"
	printf '%s/%s' "$slug" "$num"
}

cmd_open() {
	local subjects
	subjects="$(git log --format=%s 2>/dev/null || true)"
	scan | while IFS=$'\t' read -r path state status type ticked total title; do
		[ "$state" = closed ] && continue
		local id merged="" legacy
		id="$(issue_id "$path")"
		# Architecture-review commits name issues in the legacy "(A41)" form.
		legacy="(A$((10#${id##*/})))"
		if grep -qF "($id)" <<<"$subjects" ||
			{ [ "${id%%/*}" = architecture-review ] && grep -qF "$legacy" <<<"$subjects"; }; then
			merged="merged"
		fi
		printf '%-28s %-16s %5s %-6s %s\n' "$id" "$status" "$ticked/$total" "$merged" "$title"
	done
}

cmd_check() {
	local failed=0
	while IFS=$'\t' read -r path state status type ticked total title; do
		# Wayfinding child tickets track progress in Status: alone.
		[ "$type" != - ] && continue
		case "$state" in
		open)
			if [ "$total" -gt 0 ] && [ "$ticked" -eq "$total" ] && [ "$status" != ready-for-human ]; then
				echo "$path: every acceptance criterion is ticked; close it (State: closed) in the PR that finished it" >&2
				failed=1
			fi
			;;
		closed)
			if [ "$status" != - ] && [ "$status" != wontfix ]; then
				echo "$path: closed issue keeps Status: $status; remove the line (only wontfix stays)" >&2
				failed=1
			fi
			;;
		*)
			echo "$path: needs a 'State: open' or 'State: closed' line near the top" >&2
			failed=1
			;;
		esac
	done < <(scan)
	[ "$failed" -eq 0 ] && echo "tracker check passed"
	return "$failed"
}

case "${1:-}" in
open) cmd_open ;;
check) cmd_check ;;
*)
	echo "usage: tools/tracker.sh open|check" >&2
	exit 2
	;;
esac
