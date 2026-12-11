class_name WeatherDirector
extends Node

## Coordinates macro weather and equipment wear on fixed physics time so wind,
## visible weather, and equipment condition all observe the same deterministic
## snapshot. Saved data contains only equipment condition, never provider
## payloads.

## Emitted after physical wind and presentation receive each coalesced weather and condition update.
signal weather_updated(weather: Dictionary, condition: Dictionary)

const WeatherContractScript := preload("res://world/weather_contract.gd")
const SimulatedWeatherProviderScript := preload("res://world/simulated_weather_provider.gd")
const EquipmentConditionScript := preload("res://world/equipment_condition.gd")

const DEFAULT_SEED := 17411
const DEFAULT_SAVE_PATH := "user://equipment_condition.json"
const UPDATE_INTERVAL_SECONDS := 0.25
const AUTOSAVE_INTERVAL_SECONDS := 30.0

var _provider: Node
var _equipment := EquipmentConditionScript.new()
var _weather := WeatherContractScript.default_weather()
var _wind_field: WindField
var _presentation_observer := Callable()
var _seed := DEFAULT_SEED
var _save_path := DEFAULT_SAVE_PATH
var _persistence_enabled := true
var _persistence_loaded := false
var _activity := 0.0
var _update_elapsed := 0.0
var _autosave_elapsed := 0.0
var _update_pending := true
var _owns_provider := false
var _follows_host := false
var _fixed_provider: SimulatedWeatherProvider
var _fixed_overrides: Dictionary = {}


## Configures the offline seed and equipment condition save settings, resetting the simulated provider if active.
func configure(weather_seed: int = DEFAULT_SEED, save_path: String = DEFAULT_SAVE_PATH, persistence_enabled: bool = true) -> void:
	_seed = weather_seed
	_save_path = save_path
	_persistence_enabled = persistence_enabled and not save_path.is_empty()
	_persistence_loaded = false
	if _provider == null or _provider is SimulatedWeatherProvider:
		set_provider(null)
	if is_inside_tree():
		_load_persisted_condition()
		_emit_update(true)


func _ready() -> void:
	add_to_group("weather_director")
	if _provider == null:
		set_provider(null)
	_load_persisted_condition()
	_emit_update(true)


## Returns a detached copy of the active sanitized weather snapshot.
func weather_snapshot() -> Dictionary:
	return _weather.duplicate(true)


## Returns a detached copy of the current equipment condition snapshot.
func condition_snapshot() -> Dictionary:
	return _equipment.get_snapshot()


## Binds the physical wind field and visual presentation observer. The current
## snapshots are replayed immediately, and later updates always reach physical
## wind, presentation, then signal observers in order.
func bind_runtime(target_wind_field: WindField, presentation_observer: Callable = Callable()) -> void:
	_wind_field = target_wind_field
	_presentation_observer = presentation_observer
	_emit_update(true)


## Replaces the active weather provider, falling back to a fresh simulated provider if `provider` is null or invalid.
func set_provider(provider: Node = null) -> void:
	if provider != null and provider == _provider:
		var same_snapshot: Variant = _provider.call("get_snapshot")
		if same_snapshot is Dictionary:
			_weather = WeatherContractScript.sanitize_weather(same_snapshot as Dictionary)
			_update_pending = true
			return
	_disconnect_current_provider()
	_release_owned_provider()

	var selected := provider
	if not _is_valid_provider(selected):
		selected = _fresh_simulated_provider()
	_provider = selected
	_owns_provider = _provider.get_parent() == null
	if _owns_provider:
		add_child(_provider)
	_provider.weather_changed.connect(_on_provider_weather_changed)
	var initial_snapshot: Variant = _provider.call("get_snapshot")
	if initial_snapshot is Dictionary:
		_weather = WeatherContractScript.sanitize_weather(initial_snapshot as Dictionary)
	else:
		# A provider that cannot produce the agreed snapshot is replaceable through
		# the same public API as an explicit fallback request.
		set_provider(null)
		return
	_update_pending = true


## An online client shows the host's weather and pauses its own provider. An
## empty snapshot returns to the provider where it paused.
func follow_host_weather(snapshot: Dictionary) -> void:
	_follows_host = not snapshot.is_empty()
	if _fixed_provider != null:
		return
	if _follows_host:
		_weather = WeatherContractScript.sanitize_weather(snapshot)
	elif is_instance_valid(_provider):
		_weather = WeatherContractScript.sanitize_weather(_provider.call("get_snapshot") as Dictionary)
	_update_pending = true


## A Daily Circuit or Skill trial sails weather from its own seeded provider,
## started at a fixed weather time. The player's provider pauses where it is
## until stop_fixed_weather(). `overrides` pin snapshot fields, such as a
## trial's wind speed, over the seeded weather.
func start_fixed_weather(weather_seed: int, start_time_seconds: float, overrides: Dictionary = {}) -> void:
	if _fixed_provider == null:
		_fixed_provider = SimulatedWeatherProviderScript.new()
		_fixed_provider.name = "FixedWeatherProvider"
		add_child(_fixed_provider)
	_fixed_overrides = overrides.duplicate()
	_weather = _fixed_weather(_fixed_provider.configure(weather_seed, start_time_seconds))
	_emit_update(true)


## Returns to the player's own provider, or the host's weather, where it paused.
func stop_fixed_weather() -> void:
	if _fixed_provider == null:
		return
	_free_node(_fixed_provider)
	_fixed_provider = null
	_fixed_overrides = {}
	if not _follows_host and is_instance_valid(_provider):
		_weather = WeatherContractScript.sanitize_weather(_provider.call("get_snapshot") as Dictionary)
	_emit_update(true)


## Resets equipment wear channels to pristine zero and saves immediately when persistence is enabled.
func reset_new_equipment() -> void:
	_equipment.reset()
	_update_pending = true
	if _persistence_enabled:
		_equipment.save(_save_path)


## Sets the normalized sailing `activity` intensity in `[0, 1]` used to advance equipment wear.
func set_activity(activity: float) -> void:
	_activity = clampf(activity, 0.0, 1.0)


func _physics_process(delta: float) -> void:
	var bounded_delta := maxf(delta, 0.0) if is_finite(delta) else 0.0
	if is_zero_approx(bounded_delta):
		return
	if _fixed_provider != null:
		_weather = _fixed_weather(_fixed_provider.advance(bounded_delta))
	elif not _follows_host and is_instance_valid(_provider) and _provider.has_method("advance"):
		var advanced_snapshot: Variant = _provider.call("advance", bounded_delta)
		if advanced_snapshot is Dictionary:
			_weather = WeatherContractScript.sanitize_weather(advanced_snapshot as Dictionary)
	_equipment.update(_weather, _activity, bounded_delta)
	_update_pending = true
	_update_elapsed += bounded_delta
	if _update_elapsed >= UPDATE_INTERVAL_SECONDS:
		_emit_update()

	if _persistence_enabled:
		_autosave_elapsed += bounded_delta
		if _autosave_elapsed >= AUTOSAVE_INTERVAL_SECONDS:
			_equipment.save(_save_path)
			_autosave_elapsed = 0.0


func _exit_tree() -> void:
	if _persistence_enabled:
		_equipment.save(_save_path)


func _fresh_simulated_provider() -> Node:
	var simulated := SimulatedWeatherProviderScript.new()
	simulated.name = "SimulatedWeatherProvider"
	simulated.configure(_seed, 0.0)
	return simulated


func _is_valid_provider(provider: Node) -> bool:
	return provider != null and provider.has_method("get_snapshot") and provider.has_signal("weather_changed")


func _disconnect_current_provider() -> void:
	if not is_instance_valid(_provider) or not _provider.has_signal("weather_changed"):
		return
	var callback := Callable(self, "_on_provider_weather_changed")
	if _provider.weather_changed.is_connected(callback):
		_provider.weather_changed.disconnect(callback)


func _release_owned_provider() -> void:
	if not _owns_provider or not is_instance_valid(_provider):
		return
	_free_node(_provider)
	_owns_provider = false


func _free_node(node: Node) -> void:
	if node.is_inside_tree():
		node.queue_free()
	else:
		node.free()


func _on_provider_weather_changed(snapshot: Dictionary) -> void:
	if _follows_host or _fixed_provider != null:
		return
	_weather = WeatherContractScript.sanitize_weather(snapshot)
	_update_pending = true


func _fixed_weather(snapshot: Dictionary) -> Dictionary:
	var pinned := snapshot.duplicate()
	pinned.merge(_fixed_overrides, true)
	return WeatherContractScript.sanitize_weather(pinned)


func _load_persisted_condition() -> void:
	if _persistence_loaded:
		return
	_persistence_loaded = true
	if _persistence_enabled:
		_equipment.load(_save_path)
	else:
		_equipment.reset()


func _emit_update(force: bool = false) -> void:
	if not force and not _update_pending:
		return
	if is_instance_valid(_wind_field):
		_wind_field.set_weather(weather_snapshot())
	if _presentation_observer.is_valid():
		_presentation_observer.call(weather_snapshot(), condition_snapshot())
	weather_updated.emit(weather_snapshot(), condition_snapshot())
	_update_pending = false
	_update_elapsed = 0.0
