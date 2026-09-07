class_name GameConfig
extends RefCounted

## SI units where practical. One world unit is one meter.

const PHYSICS_HZ := 60.0
const AIR_DENSITY := 1.225
const WATER_DENSITY := 1025.0
const GRAVITY := 9.80665
const RIDER_MASS_KG := 82.0
const BOARD_MASS_KG := 9.5
const TOTAL_MASS_KG := RIDER_MASS_KG + BOARD_MASS_KG
const SAIL_AREA_M2 := 6.2
const BOARD_PLANFORM_M2 := 0.68
const MAX_SAFE_SPEED_MPS := 32.0
const START_POSITION := Vector3(0.0, 0.12, 18.0)

const BASE_WIND_MPS := 11.5
const GUST_DELTA_MPS := 5.5
const GUST_PERIOD_SECONDS := 8.5
const TURBULENCE_SCALE_METERS := 42.0

const BOARD_TURN_RATE := 1.45
const SAIL_TRIM_RATE := 1.6
const JUMP_IMPULSE_MPS := 6.8
const BOOST_FORCE_NEWTONS := 480.0
const HYDRO_DRAG_COEFFICIENT := 0.018
const LATERAL_RESISTANCE := 7.8
const PLANING_THRESHOLD_MPS := 6.2

const WORLD_RADIUS := 175.0
const WATER_LEVEL := 0.0

