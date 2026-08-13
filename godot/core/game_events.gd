extends Node

## Small event seam between the simulation, presentation, and HUD.

signal telemetry_updated(data: Dictionary)
signal gust_arrived(strength: float, direction: Vector3)
signal maneuver_started(kind: String, from_tack: String)
signal maneuver_completed(kind: String, to_tack: String)
signal wipeout_started(reason: String, sail_force_n: float)
signal recovery_phase_changed(phase: String)
signal jump_started()
signal landing_scored(label: String, score: int)
signal course_updated(data: Dictionary)
signal gate_cleared(gate_index: int, gate_count: int, split_seconds: float)
signal lap_completed(lap_number: int, lap_seconds: float, best_seconds: float, is_personal_best: bool)
signal style_applied(snapshot: Dictionary)
signal run_reset()
