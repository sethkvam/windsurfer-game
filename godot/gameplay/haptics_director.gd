class_name HapticsDirector
extends Node

## Controller rumble for gameplay events. Rumble goes only to the controller the
## player last used, so keyboard play never buzzes an idle pad.

## Faint, continuous hull buzz while planing. Godot recommends restarting long
## effects, so the hold is reissued in short overlapping slices.
const PLANING_HOLD_WEAK := 0.07
## Duration in seconds between refreshed continuous planing rumble slices.
const HOLD_SLICE_SECONDS := 1.0

## Device that receives rumble, or -1 while keyboard and mouse are in use.
var active_device := -1
## Whether controller rumble is enabled in GameSettings.
var enabled := true
## Most recent request, readable by tests: {weak, strong, duration}.
var last_request: Dictionary = {}

var _planing := false
var _pulse_remaining := 0.0
var _hold_remaining := 0.0


func _ready() -> void:
	var events := get_node_or_null("/root/GameEvents")
	if events != null:
		events.planing_changed.connect(_on_planing_changed)
		events.gust_arrived.connect(_on_gust)
		events.water_impact.connect(_on_water_impact)
		events.wipeout_started.connect(_on_wipeout)
		events.run_reset.connect(_on_run_reset)
	var settings := get_node_or_null("/root/GameSettings")
	if settings != null:
		settings.settings_changed.connect(_on_settings_changed)
		_on_settings_changed(settings.snapshot())

func _exit_tree() -> void:
	_stop()

func _input(event: InputEvent) -> void:
	var device := active_device
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) >= 0.35):
		device = event.device
	elif (event is InputEventKey or event is InputEventMouseButton) and event.is_pressed():
		device = -1
	if device != active_device:
		_stop()
		active_device = device

func _process(delta: float) -> void:
	_pulse_remaining = maxf(0.0, _pulse_remaining - delta)
	_hold_remaining = maxf(0.0, _hold_remaining - delta)
	# A pulse replaces the hold on the device, so resume the hold once it ends.
	if _planing and _pulse_remaining <= 0.0 and _hold_remaining <= 0.0:
		_request(PLANING_HOLD_WEAK, 0.0, HOLD_SLICE_SECONDS + 0.2)
		_hold_remaining = HOLD_SLICE_SECONDS


## Plays a one-shot vibration pulse on the active controller when enabled.
func pulse(weak: float, strong: float, duration: float) -> void:
	if _request(weak, strong, duration):
		_pulse_remaining = duration
		_hold_remaining = 0.0

func _on_planing_changed(is_planing: bool) -> void:
	_planing = is_planing
	if is_planing:
		pulse(0.45, 0.25, 0.22)
	else:
		_hold_remaining = 0.0
		if _pulse_remaining <= 0.0:
			_stop()

func _on_gust(strength: float, _direction: Vector3) -> void:
	var intensity := clampf(strength if strength <= 1.5 else strength / 20.0, 0.25, 1.0)
	pulse(0.30 * intensity, 0.0, 0.35)

func _on_water_impact(closing_speed_mps: float) -> void:
	var impact := clampf(closing_speed_mps / 12.0, 0.0, 1.0)
	if impact > 0.1:
		pulse(0.35 * impact, 0.6 * impact, 0.18)

func _on_wipeout(_reason: String, sail_force_n: float) -> void:
	_planing = false
	var impact := clampf(sail_force_n / 1200.0, 0.4, 1.0)
	pulse(0.5, 0.9 * impact, 0.4)

func _on_run_reset() -> void:
	_planing = false
	_stop()

func _on_settings_changed(snapshot: Dictionary) -> void:
	enabled = bool(snapshot.get("controller_rumble", true))
	if not enabled:
		_stop()

func _request(weak: float, strong: float, duration: float) -> bool:
	if not enabled or active_device < 0:
		return false
	last_request = {"weak": weak, "strong": strong, "duration": duration}
	Input.start_joy_vibration(active_device, weak, strong, duration)
	return true

func _stop() -> void:
	_pulse_remaining = 0.0
	_hold_remaining = 0.0
	last_request = {}
	if active_device >= 0:
		Input.stop_joy_vibration(active_device)
