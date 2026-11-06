extends "res://tests/test_case.gd"

const TestTemp := preload("res://tests/test_temp.gd")
const PlaytestPlan := preload("res://tools/playtest_studio/playtest_plan.gd")

const ISSUE := """# 07: Playtest something

State: open
Status: ready-for-human

## What to do

One session. See [A24](../a24.md).

## Setup

- [ ] Run `./go.sh`.
- [x] Use headphones.

## 1. Pump to plane

P is held: hold it to reach the rig out.

- [ ] Sail a beam reach in a lull. Does the hint
      appear after about 8 s?
- [ ] Tap P quickly.

Score 1–5: hold/release control ___ · stroke look ___

## 2. Recovery

- [ ] Crash on purpose.

Result: stuck recoveries ___ / 10 · A28 loop visible? yes / no ·
A34 walk round: slow / fine

## Acceptance criteria

- [ ] Every section above has scores.

## Open question: is light wind common enough?

Decide whether that's fine.

## Comments

2026-10-01: an earlier note.
"""

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_steps()
	_test_render_round_trip()
	_test_save()
	if _failures.is_empty():
		print("PASS playtest_plan_test: steps parse, answers tick boxes and survive a reload, saves replace the block")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_steps() -> void:
	var plan = PlaytestPlan.from_text(ISSUE)
	_expect(plan.title == "Playtest something" and plan.is_open, "title and open state parse")
	var kinds := PackedStringArray()
	for step in plan.steps:
		kinds.append(step.kind)
	_expect(",".join(kinds) == "check,check,check,check,score,check,result,note", "steps come from checklists, Score/Result lines and question sections, never the brief or acceptance criteria: %s" % ",".join(kinds))
	_expect(plan.steps[2].text == "Sail a beam reach in a lull. Does the hint appear after about 8 s?", "an indented continuation joins its checklist item")
	_expect(plan.steps[2].context == "P is held: hold it to reach the rig out.", "section prose is the step's context")
	_expect(Array(plan.steps[4].labels) == ["hold/release control", "stroke look"], "score labels parse")
	_expect(plan.steps[6].text.ends_with("A34 walk round: slow / fine"), "an unindented continuation joins its Result line")
	_expect(plan.response(plan.steps[1].key).verdict == PlaytestPlan.APPROVE, "a box already ticked counts as approved")


func _test_render_round_trip() -> void:
	var plan = PlaytestPlan.from_text(ISSUE)
	plan.set_response(plan.steps[0].key, PlaytestPlan.APPROVE, "", {})
	plan.set_response(plan.steps[1].key, PlaytestPlan.DENY, "too quiet --> louder", {})
	plan.set_response(plan.steps[4].key, "", "", {"stroke look": 4})
	plan.set_response(plan.steps[6].key, "", "0 / 10, no loop", {})
	plan.set_response(plan.steps[7].key, "", "Fine as is.\nMaybe later.", {})
	var text: String = plan.render("2026-10-19")
	_expect(text.contains("- [x] Run `./go.sh`."), "an approved item is ticked")
	_expect(text.contains("- [ ] Use headphones."), "a denied item is unticked")
	_expect(text.contains("## Acceptance criteria\n\n- [ ] Every section above has scores."), "acceptance criteria stay untouched")
	_expect(text.contains("2026-10-01: an earlier note.\n\n" + PlaytestPlan.BLOCK_START), "the block follows earlier comments")
	_expect(text.contains("- Denied: Use headphones. — too quiet --> louder"), "a denied item lists its note")
	_expect(text.contains("- Scores: stroke look 4"), "scores list by label")
	_expect(text.contains("- Answer: Fine as is.\n  Maybe later."), "a multi-line note stays inside its list item")
	var json_line: String = Array(text.split("\n")).filter(func(line: String): return line.begins_with(PlaytestPlan.BLOCK_START))[0]
	_expect(json_line.count("-->") == 1, "a note's --> cannot close the JSON comment early")

	var reloaded = PlaytestPlan.from_text(text)
	_expect(reloaded.responses == plan.responses, "answers survive a reload")
	_expect(reloaded.render("2026-10-19") == text, "rendering again changes nothing")
	reloaded.set_response(plan.steps[1].key, "", "", {})
	var cleared: String = reloaded.render("2026-10-20")
	_expect(cleared.count(PlaytestPlan.BLOCK_START) == 1 and cleared.contains("2026-10-20 — "), "a later save replaces the block")
	_expect(cleared.contains("- [ ] Use headphones."), "clearing a hand-ticked item's answer leaves it unticked")
	# Clearing an approval the studio saved unticks the box and stays cleared.
	var approved = PlaytestPlan.from_text(text)
	approved.set_response(plan.steps[0].key, "", "", {})
	var unapproved: String = approved.render("2026-10-20")
	_expect(unapproved.contains("- [ ] Run `./go.sh`."), "clearing a saved approval unticks its box")
	_expect(PlaytestPlan.from_text(unapproved).response(plan.steps[0].key).verdict.is_empty(), "a cleared approval is not approved again on reload")
	var noted = PlaytestPlan.from_text(text)
	noted.set_response(plan.steps[0].key, "", "worked on second try", {})
	_expect(noted.render("2026-10-20").contains("- [ ] Run `./go.sh`."), "a cleared approval that keeps a note unticks its box")

	var mid := PlaytestPlan.from_text(text + "\n## Later section\n\nText.\n")
	var once: String = mid.render("2026-10-19")
	_expect(PlaytestPlan.from_text(once).render("2026-10-19") == once, "a block before another section keeps its spacing across saves")

	var no_comments = PlaytestPlan.from_text(ISSUE.substr(0, ISSUE.find("## Comments")))
	no_comments.set_response(no_comments.steps[0].key, PlaytestPlan.APPROVE, "", {})
	_expect(no_comments.render("2026-10-19").contains("## Comments\n\n" + PlaytestPlan.BLOCK_START), "a missing Comments heading is added")


func _test_save() -> void:
	var file_path := TestTemp.path("windfall-playtest-plan-%d.md" % OS.get_process_id())
	var file := FileAccess.open(file_path, FileAccess.WRITE)
	file.store_string(ISSUE)
	file.close()
	var plan = PlaytestPlan.load_file(file_path)
	plan.set_response(plan.steps[3].key, PlaytestPlan.APPROVE, "", {})
	_expect(plan.save("2026-10-19") == OK, "saving writes the issue file")
	var saved = PlaytestPlan.load_file(file_path)
	_expect(saved.response(saved.steps[3].key).verdict == PlaytestPlan.APPROVE, "a saved answer loads back from disk")
	_expect(not FileAccess.file_exists(file_path + ".tmp"), "the temporary file is renamed over the issue")
	DirAccess.remove_absolute(file_path)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
