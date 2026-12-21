#!/usr/bin/env bash
# The agent's end of the in-game feedback chat. See docs/feedback-chat.md.
#
#   tools/feedback.sh listen                wait until the game has unanswered notes, print them, exit
#   tools/feedback.sh reply <id> <message>  show a message under that note in the game
#
# Each note is a directory in .feedback/ (WINDFALL_FEEDBACK_DIR overrides it) that the
# game writes: note.md, screenshot.jpg, state.json and log.txt. This script adds
# `delivered` and reply.md, which the game shows.
set -euo pipefail

repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
inbox="${WINDFALL_FEEDBACK_DIR:-$repo/.feedback}"

case "${1:-}" in
listen)
	mkdir -p "$inbox"
	found=0
	while [[ "$found" -eq 0 ]]; do
		# The game reads this file's age to tell the player that someone is listening.
		touch "$inbox/.listening"
		for note in "$inbox"/*/note.md; do
			dir="$(dirname -- "$note")"
			[[ -f "$note" && ! -f "$dir/reply.md" ]] || continue
			touch "$dir/delivered"
			printf '=== %s\n%s\n\n' "$dir" "$(cat -- "$note")"
			found=1
		done
		[[ "$found" -eq 1 ]] || sleep 1
	done
	;;
reply)
	dir="$inbox/${2:-}"
	if [[ $# -lt 3 || -z "$2" || ! -f "$dir/note.md" ]]; then
		echo "usage: tools/feedback.sh reply <id> <message>   (<id> is a directory in $inbox)" >&2
		exit 2
	fi
	printf '%s\n' "${*:3}" >>"$dir/reply.md"
	;;
*)
	sed -n '2,9s/^# \{0,1\}//p' "${BASH_SOURCE[0]}" >&2
	exit 2
	;;
esac
