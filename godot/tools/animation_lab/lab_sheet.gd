extends SceneTree

## Command-line filmstrip / variant grid from the Animation Lab renderer. Needs
## a display driver (not --headless) but never waits for the window to present.
##   ./go.sh --script res://tools/animation_lab/lab_sheet.gd -- --clip=sail_grab \
##     --profile=draft.tres [--reference=original.tres] [--tack=starboard] \
##     [--variants=a.tres,b.tres] [--ticks=90] [--views=Side,Front,Close] \
##     [--rig=fallback] --out=/tmp/sail-grab.png
## Without --ticks, every phase midpoint is used. The reference defaults to the
## runtime profile. One tick puts profiles in columns, while several put ticks there.
const Catalog := preload("res://tools/animation_lab/catalog.gd")
const Studio := preload("res://tools/animation_lab/studio.gd")
const Tuning := preload("res://player/rider_animation_tuning.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var started := Time.get_ticks_msec()
	var options := {"clip": "sail_grab", "tack": "port", "views": "Side,Front,Close", "rig": "authored", "out": OS.get_temp_dir().path_join("animation-lab-sheet.png")}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and "=" in arg:
			options[arg.substr(2, arg.find("=") - 2)] = arg.substr(arg.find("=") + 1)
	var clip := {}
	for candidate in Catalog.clips():
		if candidate.id == options.clip:
			clip = candidate
	if clip.is_empty():
		return _fail("unknown --clip=%s" % options.clip)
	clip = Catalog.on_tack(clip, -1.0 if options.tack == "starboard" else 1.0)
	var profiles := []
	var reference := _load(options.get("reference", Tuning.DEFAULT_PATH))
	if reference == null:
		return _fail("invalid --reference")
	profiles.append(["Reference", reference])
	if options.has("profile"):
		var working := _load(options.profile)
		if working == null:
			return _fail("invalid --profile")
		profiles.append(["Working copy", working])
	if options.has("variants"):
		for path in String(options.variants).split(",", false):
			var variant := _load(path)
			if variant == null:
				return _fail("invalid variant %s" % path)
			profiles.append([path.get_file().get_basename(), variant])
	var ticks: Array = Catalog.phase_ticks(clip)
	if options.has("ticks"):
		ticks = Array(String(options.ticks).split(",", false)).map(func(tick): return int(tick))
		ticks.sort()
	var views := Array(String(options.views).split(",", false)).map(func(view): return [view, Studio.camera_preset(view)])
	var studio := Studio.new()
	root.add_child(studio)
	await process_frame
	var title := "%s · %s tack · %s rider" % [clip.name, options.tack.capitalize(), options.rig]
	var image: Image = await studio.sheet(title, clip, profiles, ticks, views, options.rig != "fallback")
	var error := image.save_png(options.out) if image != null and not image.is_empty() else ERR_CANT_CREATE
	if error != OK:
		return _fail("could not write %s: %s" % [options.out, error_string(error)])
	print("Animation Lab sheet: %d profiles × %d ticks × %d views in %.2fs → %s" % [profiles.size(), ticks.size(), views.size(), (Time.get_ticks_msec() - started) / 1000.0, options.out])
	quit()

func _load(path: String) -> Tuning:
	var tuning := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Tuning
	return tuning if tuning != null and tuning.is_valid() else null

func _fail(message: String) -> void:
	push_error("lab_sheet: " + message)
	quit(1)
