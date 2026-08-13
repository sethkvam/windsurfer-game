class_name WeatherProvider
extends Node

## Provider-neutral boundary for presentation weather. Implementations expose
## only bounded snapshots; network and location concerns stay outside this API.

signal weather_changed(snapshot: Dictionary)

const ContractScript := preload("res://world/weather_contract.gd")


func get_snapshot() -> Dictionary:
	return ContractScript.default_weather().duplicate(true)
