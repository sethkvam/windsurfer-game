class_name WaveSurface
extends RefCounted

## World XZ metres, seconds, +direction travel: k.dot(xz) - omega*t.
## Swell turns toward sustained weather over minutes, independently of gusts.
## The renderer consumes these same component coefficients and clock.
# Long swell, secondary swell, and crossed wind chop. z is deep-water
# dispersion sqrt(g * |k|); w is amplitude in metres at Rolling Swell.
const COMPONENTS := [
	Vector4(0.145, 0.048, 1.224, 0.56),
	Vector4(0.225, 0.135, 1.604, 0.29),
	Vector4(0.38, -0.16, 2.011, 0.16),
	Vector4(-0.27, 0.61, 2.558, 0.085),
	Vector4(0.76, 0.32, 2.844, 0.042),
	Vector4(-0.82, 0.92, 3.477, 0.022),
]
const CREST_SHAPE := 0.18
const SEA_GAINS := [0.0, 0.22, 1.0]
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
	set_sea_state(1 if chop else 0, time, immediate)

func set_sea_state(condition: int, time: float, immediate := false) -> void:
	var target: float = SEA_GAINS[clampi(condition, 0, SEA_GAINS.size() - 1)]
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
	var orbital := Vector2.ZERO
	for i in COMPONENTS.size():
		var component: Vector4 = COMPONENTS[i]
		var k := Vector2(component.x, component.y).rotated(direction.x)
		var k_rate := Vector2(-k.y, k.x) * direction.y
		var phase := k.x * position.x + k.y * position.z - component.z * time + float(i) * 1.71
		# A bound second harmonic narrows crests and broadens troughs without
		# folding the height field. Keep its derivative exact for contact.
		var shape := sin(phase) - CREST_SHAPE * cos(2.0 * phase)
		var derivative := cos(phase) + 2.0 * CREST_SHAPE * sin(2.0 * phase)
		var wave := component.w * shape
		height += gain.x * wave
		gradient += k * component.w * derivative * gain.x
		vertical_speed += gain.y * wave + gain.x * component.w * (k_rate.dot(Vector2(position.x, position.z)) - component.z) * derivative
		orbital += k.normalized() * component.z * component.w * shape * gain.x
	# The fluid moves horizontally along the traveling crest. Its vertical
	# velocity satisfies the surface kinematic boundary: Dh/Dt = dh/dt + u.grad(h).
	return {"height": GameConfig.WATER_LEVEL + height, "normal": Vector3(-gradient.x, 1.0, -gradient.y).normalized(), "velocity": Vector3(orbital.x, vertical_speed + orbital.dot(gradient), orbital.y), "elevation_rate": vertical_speed, "gradient": gradient}

func apply_to(material: ShaderMaterial, time: float) -> void:
	material.set_shader_parameter("wave_time", time)
	material.set_shader_parameter("wave_gain", gain_at(time).x)
	material.set_shader_parameter("crest_shape", CREST_SHAPE)
	var angle := direction_at(time).x
	for i in COMPONENTS.size():
		var component: Vector4 = COMPONENTS[i]
		var k := Vector2(component.x, component.y).rotated(angle)
		material.set_shader_parameter("wave_%d" % i, Vector4(k.x, k.y, component.z, component.w))


## Shared shader fragment for ocean geometry and water-conforming wake ribbons.
static func shader_code() -> String:
	return """
uniform float wave_time = 0.0;
uniform float wave_gain = 0.0;
uniform float crest_shape = 0.18;
uniform vec4 wave_0;
uniform vec4 wave_1;
uniform vec4 wave_2;
uniform vec4 wave_3;
uniform vec4 wave_4;
uniform vec4 wave_5;
// The same six waves and bound harmonic as WaveSurface.sample_at.
vec3 surface(vec2 p) {
    vec4 waves[6] = vec4[6](wave_0, wave_1, wave_2, wave_3, wave_4, wave_5);
    vec3 result = vec3(0.0);
    for (int i = 0; i < 6; i++) {
        float phase = dot(p, waves[i].xy) - waves[i].z * wave_time + float(i) * 1.71;
        float shape = sin(phase) - crest_shape * cos(2.0 * phase);
        float derivative = cos(phase) + 2.0 * crest_shape * sin(2.0 * phase);
        result.x += shape * waves[i].w * wave_gain;
        result.yz += derivative * waves[i].w * waves[i].xy * wave_gain;
    }
    return result;
}

"""
