extends RefCounted

## One playtest issue (.scratch/playtests/issues/NN-*.md) read as the steps
## the owner answers in the Playtest Studio, and written back to the same file.
## Approved checklist items are ticked, and every answer is kept in one marked
## block under `## Comments` with the raw answers as JSON in its opening line
## so the next launch picks up where the owner stopped.

const BLOCK_START := "<!-- playtest-studio "
const BLOCK_END := "<!-- /playtest-studio -->"
## Sections that brief or close the issue rather than ask the owner anything.
const SKIPPED_SECTIONS := ["What to do", "Acceptance criteria", "Comments"]
const APPROVE := "approve"
const DENY := "deny"

## Absolute path to the backing markdown issue file, or empty when parsed from text.
var path := ""
## Issue heading stripped of its leading issue number.
var title := ""
## True when the issue metadata declares State: open.
var is_open := false
## Parsed playtest steps: {key, kind, section, context, text, line, last_line, ticked, labels}.
var steps: Array[Dictionary] = []
## Recorded answers keyed by step key: {verdict, note, scores}.
var responses := {}

static var _links_regex: RegEx
var _lines := PackedStringArray()


## Loads and parses a playtest issue markdown file from file_path.
static func load_file(file_path: String) -> RefCounted:
	var plan = new()
	plan.path = file_path
	plan.parse(FileAccess.get_file_as_string(file_path))
	return plan


## Parses a playtest issue directly from raw markdown text.
static func from_text(text: String) -> RefCounted:
	var plan = new()
	plan.parse(text)
	return plan


## Reduces markdown to label text by keeping link labels and stripping emphasis and code marks.
static func display(markdown: String) -> String:
	if _links_regex == null:
		_links_regex = RegEx.create_from_string("\\[([^\\]]+)\\]\\([^)]*\\)")
	return _links_regex.sub(markdown, "$1", true).replace("**", "").replace("`", "")


## Parses markdown issue text into title, open state, steps, and recorded responses.
func parse(text: String) -> void:
	_lines = text.split("\n")
	steps.clear()
	responses.clear()
	title = ""
	is_open = false
	var section := ""
	var context := PackedStringArray()
	var section_steps: Array[Dictionary] = []
	var has_block := false
	var i := 0
	while i < _lines.size():
		var line := _lines[i]
		if line.begins_with(BLOCK_START):
			responses = _decode_block(line)
			has_block = true
		if title.is_empty() and line.begins_with("# "):
			title = line.substr(2).strip_edges()
			var number := RegEx.create_from_string("^[0-9]+: ")
			title = number.sub(title, "")
		elif line.begins_with("State:") and not is_open and section.is_empty():
			is_open = line.substr(6).strip_edges() == "open"
		elif line.begins_with("## "):
			_close_section(section, context, section_steps)
			section = line.substr(3).strip_edges()
			context = PackedStringArray()
			section_steps = []
		elif not section.is_empty() and section not in SKIPPED_SECTIONS:
			var end := i
			var kind := ""
			if line.begins_with("- [ ] ") or line.begins_with("- [x] "):
				kind = "check"
				while end + 1 < _lines.size() and _lines[end + 1].begins_with(" ") and not _lines[end + 1].strip_edges().is_empty():
					end += 1
			elif line.begins_with("Score") or line.begins_with("Result:"):
				kind = "score" if line.begins_with("Score") else "result"
				while end + 1 < _lines.size() and not _lines[end + 1].strip_edges().is_empty() and not _lines[end + 1].begins_with("- ") and not _lines[end + 1].begins_with("#"):
					end += 1
			if kind.is_empty():
				if not line.strip_edges().is_empty():
					context.append(line)
			else:
				var body := PackedStringArray()
				for j in range(i, end + 1):
					body.append(_lines[j].strip_edges())
				var joined := " ".join(body)
				if kind == "check":
					joined = joined.substr(6)
				section_steps.append({
					"kind": kind, "section": section, "text": joined, "line": i, "last_line": end,
					"ticked": line.begins_with("- [x]"),
					"labels": _score_labels(joined) if kind == "score" else PackedStringArray(),
				})
				i = end
		i += 1
	_close_section(section, context, section_steps)
	# A box ticked by hand before the studio first saved counts as approved.
	# Once the studio has written its block, the verdicts decide every box:
	# the box was ticked by a studio save, and clearing the approval must
	# untick it rather than approve it again on the next read.
	if not has_block:
		for step in steps:
			if step.kind == "check" and step.ticked and not responses.has(step.key):
				responses[step.key] = {"verdict": APPROVE, "note": "", "scores": {}}


func _close_section(section: String, context: PackedStringArray, section_steps: Array[Dictionary]) -> void:
	if section.is_empty() or section in SKIPPED_SECTIONS:
		return
	var context_text := "\n".join(context)
	# A section that only explains or asks still needs the owner's answer.
	if section_steps.is_empty() and not context.is_empty():
		section_steps.append({"kind": "note", "section": section, "text": section, "line": -1, "last_line": -1, "ticked": false, "labels": PackedStringArray()})
	var seen := {}
	for step in section_steps:
		var key := "%s|%s|%s" % [section, step.kind, step.text.substr(0, 80)]
		seen[key] = int(seen.get(key, 0)) + 1
		if seen[key] > 1:
			key += "#%d" % seen[key]
		step.key = key
		step.context = context_text
		steps.append(step)


# Parses "Score 1-5: entry moment ___ · audio bed ___" into ["entry moment", "audio bed"].
static func _score_labels(text: String) -> PackedStringArray:
	var labels := PackedStringArray()
	var colon := text.find(":")
	for part in text.substr(colon + 1).split("·"):
		var label := part.replace("_", "").strip_edges()
		if not label.is_empty():
			labels.append(label)
	return labels


## Returns the recorded response dictionary for step key, or an empty template.
func response(key: String) -> Dictionary:
	return responses.get(key, {"verdict": "", "note": "", "scores": {}})


## Stores or clears the verdict, note, and scores recorded for step key.
func set_response(key: String, verdict: String, note: String, scores: Dictionary) -> void:
	var value := {"verdict": verdict, "note": note.strip_edges(), "scores": scores.duplicate()}
	if verdict.is_empty() and value.note.is_empty() and scores.is_empty():
		responses.erase(key)
	else:
		responses[key] = value


## Returns true when step key has a saved verdict, note, or score.
func is_answered(key: String) -> bool:
	return responses.has(key)


## Returns the number of steps in this issue that currently have an answer.
func answered_count() -> int:
	var count := 0
	for step in steps:
		if responses.has(step.key):
			count += 1
	return count


## Renders the issue markdown with checkboxes updated from answers and the
## studio block replaced or added under `## Comments`. Pass today as an ISO date.
func render(today: String) -> String:
	var out := PackedStringArray()
	var skipping := false
	var after_block := false
	var by_line := {}
	for step in steps:
		if step.kind == "check":
			by_line[step.line] = step
	for i in _lines.size():
		var line := _lines[i]
		if line.begins_with(BLOCK_START):
			skipping = true
			# The block is re-inserted with its own spacing.
			if out.size() > 0 and out[out.size() - 1].strip_edges().is_empty():
				out.remove_at(out.size() - 1)
		if skipping:
			if line == BLOCK_END:
				skipping = false
				after_block = true
			continue
		if after_block:
			after_block = false
			if line.strip_edges().is_empty():
				continue
		if by_line.has(i):
			var verdict: String = response(by_line[i].key).verdict
			line = ("- [x] " if verdict == APPROVE else "- [ ] ") + line.substr(6)
		out.append(line)
	# Drop blank lines left where the old block was, keeping one file ending.
	while out.size() > 0 and out[out.size() - 1].strip_edges().is_empty():
		out.remove_at(out.size() - 1)
	var block := _render_block(today)
	if block.is_empty():
		return "\n".join(out) + "\n"
	var comments := out.find("## Comments")
	if comments < 0:
		out.append("")
		out.append("## Comments")
		comments = out.size() - 1
	var insert_at := out.size()
	for j in range(comments + 1, out.size()):
		if out[j].begins_with("## "):
			insert_at = j
			break
	var lines := block.split("\n")
	if insert_at < out.size():
		lines.append("")
	lines.insert(0, "")
	for k in range(lines.size() - 1, -1, -1):
		out.insert(insert_at, lines[k])
	return "\n".join(out) + "\n"


## Atomically writes the rendered issue markdown back to path and re-parses it.
func save(today: String) -> Error:
	var temp_path := path + ".tmp"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(render(today))
	file.close()
	var result := DirAccess.rename_absolute(temp_path, path)
	if result == OK:
		parse(FileAccess.get_file_as_string(path))
	return result


func _render_block(today: String) -> String:
	if responses.is_empty():
		return ""
	# ">" only appears inside JSON strings, so escaping it keeps "-->" out of the comment.
	var json := JSON.stringify({"responses": responses}, "", true).replace(">", "\\u003e")
	var out := PackedStringArray([BLOCK_START + json + " -->"])
	out.append("%s — Owner's answers from the Playtest Studio (kept up to date as they play):" % today)
	var section := ""
	for step in steps:
		if not responses.has(step.key):
			continue
		if step.section != section:
			section = step.section
			out.append("")
			out.append("**%s**" % display(section))
			out.append("")
		var answer: Dictionary = responses[step.key]
		var note: String = answer.note.replace("\n", "\n  ")
		match step.kind:
			"check":
				var verdict: String = {APPROVE: "Approved", DENY: "Denied", "": "Comment"}[answer.verdict]
				out.append("- %s: %s%s" % [verdict, _summary(step.text), (" — " + note) if not note.is_empty() else ""])
			"score":
				var scores := PackedStringArray()
				for label in step.labels:
					if answer.scores.has(label):
						scores.append("%s %d" % [label, int(answer.scores[label])])
				out.append("- Scores: %s%s" % [" · ".join(scores) if not scores.is_empty() else "none given", (" — " + note) if not note.is_empty() else ""])
			"result":
				out.append("- Result (%s): %s" % [_summary(step.text.substr(7)), note])
			_:
				out.append("- Answer: %s" % note)
	out.append(BLOCK_END)
	return "\n".join(out)


# Returns the first sentence of a step, capped, so the block stays scannable.
static func _summary(text: String) -> String:
	var plain := display(text).strip_edges()
	for mark in [". ", "? "]:
		var at := plain.find(mark)
		if at > 0 and at < 110:
			return plain.substr(0, at + 1)
	return plain if plain.length() <= 110 else plain.substr(0, 107) + "…"


static func _decode_block(line: String) -> Dictionary:
	var json := line.substr(BLOCK_START.length())
	if json.ends_with(" -->"):
		json = json.substr(0, json.length() - 4)
	var data = JSON.parse_string(json)
	if not data is Dictionary or not data.get("responses") is Dictionary:
		return {}
	var result := {}
	for key in data.responses:
		var value = data.responses[key]
		if value is Dictionary:
			var scores := {}
			for label in value.get("scores", {}):
				scores[label] = int(value.scores[label])
			result[key] = {"verdict": str(value.get("verdict", "")), "note": str(value.get("note", "")), "scores": scores}
	return result
