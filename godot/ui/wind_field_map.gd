class_name WindFieldMap
extends RefCounted

## The wind round the rider as a grid of cells for the wind and control map.
## Each cell samples WindField.sample_at at sail height, leaving out the
## rider's own wind shadow, so gust bands, wind shifts and other sails' wakes
## show on the map before they reach the rider. The grid is player-up like
## WindCompass: cell offsets are fixed on screen, with the rider's forward up,
## and each sample turns its cell into a world position for the current heading.
##
## Sampling is bounded: advance() takes a few cells each frame in turn, so the
## whole grid refreshes SAMPLE_HZ times a second at an even cost per frame,
## into buffers allocated once.

## The grid covers this far round the rider, in metres.
const RADIUS_M := 40.0
## Cells from the rider to the rim (10 m apart); the cells inside the disc are sampled.
const CELLS_EACH_SIDE := 4
## Samples are taken this high above the rider's origin, at the sail's centre
## of effort (SailingDynamics' reference sail).
const SAIL_HEIGHT_M := 2.05
## Whole-grid refreshes per second.
const SAMPLE_HZ := 10.0
## Another sail's wind shadow this much slower tints a cell amber. The wind
## and control panel sets its own DIRTY_AIR_NOTICE here so both agree.
const DEFAULT_DIRTY_AIR_NOTICE := 0.06

## Field sampled: the one the rider sails in, so an online client reads the
## field it follows from the host.
var field: WindField
## Rider the grid centres on.
var rider: Node3D
## Wind shadow caster id of the rider's own sail, left out of every sample.
var caster_id := 0
## Shadow deficit at or above which a cell reads as dirty air.
var dirty_air_notice := DEFAULT_DIRTY_AIR_NOTICE
## Mean wind speed at sail height (the regime wind without gusts, turbulence or
## shadows) from the latest sample, in m/s.
var mean_speed := 0.0
## Cells sampled so far, for tests and cost measurement.
var sample_count := 0

# Per cell: player-view offset with the disc's rim at length 1.
var _offsets := PackedVector2Array()
# Per cell: sampled horizontal wind, world X/Z in m/s. Unsampled cells are calm.
var _winds := PackedVector2Array()
# Per cell: other sails' shadow deficit, 0..WindField.SHADOW_MAX_DEFICIT.
var _shadows := PackedFloat32Array()
var _center_index := -1
var _next_cell := 0
# Cells owed by the refresh rate and not yet sampled.
var _owed := 0.0


func _init() -> void:
	for row in range(-CELLS_EACH_SIDE, CELLS_EACH_SIDE + 1):
		for column in range(-CELLS_EACH_SIDE, CELLS_EACH_SIDE + 1):
			var offset := Vector2(column, row) / float(CELLS_EACH_SIDE)
			if offset.length() > 1.0 + 0.001:
				continue
			if column == 0 and row == 0:
				_center_index = _offsets.size()
			_offsets.append(offset)
	_winds.resize(_offsets.size())
	_shadows.resize(_offsets.size())


## Samples `source_field` round `target_rider`, leaving out `own_caster_id`'s shadow.
func bind(source_field: WindField, target_rider: Node3D, own_caster_id: int) -> void:
	field = source_field
	rider = target_rider
	caster_id = own_caster_id
	_owed = 0.0
	_winds.fill(Vector2.ZERO)
	_shadows.fill(0.0)


## Samples the cells SAMPLE_HZ owes for `delta` seconds, taking them in turn,
## for a rider heading `heading_radians` (yaw, as WindCompass uses it). A
## paused field blows the same wind, so it is not sampled. Returns the
## number of cells sampled.
func advance(delta: float, heading_radians: float) -> int:
	if not _bound() or (field.is_inside_tree() and not field.can_process()):
		return 0
	_owed = minf(_owed + _offsets.size() * SAMPLE_HZ * maxf(delta, 0.0), _offsets.size())
	var count := int(_owed)
	_owed -= count
	_sample_cells(count, heading_radians)
	return count


## Samples every cell now for a rider heading `heading_radians`.
func refresh(heading_radians: float) -> void:
	if _bound():
		_next_cell = 0
		_sample_cells(_offsets.size(), heading_radians)


## Number of cells in the grid.
func cell_count() -> int:
	return _offsets.size()


## Index of the rider's own cell.
func center_index() -> int:
	return _center_index


## Player-view offset of cell `index`, with the disc's rim at length 1.
func cell_offset(index: int) -> Vector2:
	return _offsets[index]


## Sampled horizontal wind at cell `index`, world X/Z in m/s.
func cell_wind(index: int) -> Vector2:
	return _winds[index]


## Sampled speed at cell `index` over mean_speed.
func cell_ratio(index: int) -> float:
	return _winds[index].length() / mean_speed if mean_speed > 0.001 else 0.0


## Other sails' wind shadow deficit at cell `index`.
func cell_shadow(index: int) -> float:
	return _shadows[index]


## True when cell `index` sits in another sail's shadow past dirty_air_notice.
func cell_dirty(index: int) -> bool:
	return _shadows[index] >= dirty_air_notice


## True once a sample has been taken.
func has_samples() -> bool:
	return sample_count > 0 and _bound()


func _sample_cells(count: int, heading_radians: float) -> void:
	if count <= 0:
		return
	var time := field.simulation_time_seconds
	var origin := rider.global_position + Vector3.UP * SAIL_HEIGHT_M
	for step in count:
		var index := _next_cell
		_next_cell = (_next_cell + 1) % _offsets.size()
		# WindCompass maps world to view by rotating by the heading; this undoes it.
		var world := _offsets[index].rotated(-heading_radians) * RADIUS_M
		var sample := field.sample_at(origin + Vector3(world.x, 0.0, world.y), time, caster_id)
		_winds[index] = Vector2(sample.velocity.x, sample.velocity.z)
		_shadows[index] = sample.shadow_deficit
		mean_speed = Vector2(sample.base_velocity.x, sample.base_velocity.z).length()
	sample_count += count


func _bound() -> bool:
	return is_instance_valid(field) and is_instance_valid(rider)
