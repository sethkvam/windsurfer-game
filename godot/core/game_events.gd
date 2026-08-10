extends Node

## Small event seam between the simulation, presentation, and HUD.

signal telemetry_updated(data: Dictionary)
signal gust_arrived(strength: float, direction: Vector3)
signal jump_started()
signal landing_scored(label: String, score: int)
signal style_applied(snapshot: Dictionary)
signal run_reset()

