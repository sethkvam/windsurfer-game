class_name WaveSurface
extends RefCounted

## World XZ metres, seconds, +direction travel: k.dot(xz) - omega*t.
## Swell turns toward sustained weather over minutes, independently of gusts.
## The renderer consumes these same component coefficients and clock.
const COMPONENTS := [Vector4(0.30, 0.10, 1.36, 0.14), Vector4(0.51, 0.43, 1.96, 0.065), Vector4(-0.35, 0.92, 2.40, 0.025)]
const TRANSITION_SECONDS := 2.0
const DIRECTION_TAU_SECONDS := 60.0
var _from := 0.0
var _from_rate := 0.0
var _target := 0.0
var _start := 0.0
var locked_flat := false
var _direction_from := 0.0
var _direction_rate := 0.0
var _direction_target := 0.0
var _direction_start := 0.0

func set_wind_direction(direction: Vector3, time: float, immediate := false) -> void:
	if Vector2(direction.x, direction.z).length_squared() < 0.01:
		return
	var target := atan2(direction.z, direction.x) - atan2(COMPONENTS[0].y, COMPONENTS[0].x)
	if absf(wrapf(target - _direction_target, -PI, PI)) < 0.00001 and not immediate:
		return
	var current := direction_at(time)
	_direction_from = current.x
	_direction_rate = current.y
	_direction_target = current.x + wrapf(target - current.x, -PI, PI)
	_direction_start = time
	if immediate:
		_direction_from = _direction_target
		_direction_rate = 0.0

func direction_at(time: float) -> Vector2:
	# Analytic critically damped turn. A new forecast preserves angle AND rate.
	var elapsed := maxf(time - _direction_start, 0.0)
	var offset := _direction_from - _direction_target
	var coefficient := _direction_rate + offset / DIRECTION_TAU_SECONDS
	var decay := exp(-elapsed / DIRECTION_TAU_SECONDS)
	return Vector2(_direction_target + (offset + coefficient * elapsed) * decay, (_direction_rate - coefficient * elapsed / DIRECTION_TAU_SECONDS) * decay)


func set_condition(chop: bool, time: float, immediate := false) -> void:
	var target := 1.0 if chop else 0.0
	if target == _target and not immediate:
		return
	var current := gain_at(time)
	_from = current.x
	_from_rate = current.y
	_target = target
	_start = time
	if immediate:
		_from = target
		_from_rate = 0.0

func gain_at(time: float) -> Vector2:
	if locked_flat:
		return Vector2.ZERO
	var u := clampf((time - _start) / TRANSITION_SECONDS, 0.0, 1.0)
	var blend := u * u * (3.0 - 2.0 * u)
	var tangent := u * (1.0 - u) * (1.0 - u)
	return Vector2(lerpf(_from, _target, blend) + _from_rate * TRANSITION_SECONDS * tangent, (_target - _from) * 6.0 * u * (1.0 - u) / TRANSITION_SECONDS + _from_rate * (1.0 - 4.0 * u + 3.0 * u * u))

func sample_at(position: Vector3, time: float) -> Dictionary:
	var gain := gain_at(time)
	var direction := direction_at(time)
	var height := 0.0
	var gradient := Vector2.ZERO
	var vertical_speed := 0.0
	for component: Vector4 in COMPONENTS:
		var k := Vector2(component.x, component.y).rotated(direction.x)
		var k_rate := Vector2(-k.y, k.x) * direction.y
		var phase := k.x * position.x + k.y * position.z - component.z * time
		var wave := component.w * sin(phase)
		height += gain.x * wave
		gradient += k * component.w * cos(phase) * gain.x
		vertical_speed += gain.y * wave + gain.x * component.w * (k_rate.dot(Vector2(position.x, position.z)) - component.z) * cos(phase)
	return {"height": GameConfig.WATER_LEVEL + height, "normal": Vector3(-gradient.x, 1.0, -gradient.y).normalized(), "velocity": Vector3(0.0, vertical_speed, 0.0), "gradient": gradient}

func apply_to(material: ShaderMaterial, time: float) -> void:
	material.set_shader_parameter("wave_time", time)
	material.set_shader_parameter("wave_gain", gain_at(time).x)
	var angle := direction_at(time).x
	for i in COMPONENTS.size():
		var component: Vector4 = COMPONENTS[i]
		var k := Vector2(component.x, component.y).rotated(angle)
		material.set_shader_parameter("wave_%d" % i, Vector4(k.x, k.y, component.z, component.w))
