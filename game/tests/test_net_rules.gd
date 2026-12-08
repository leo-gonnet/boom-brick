extends "res://tests/test_case.gd"

const NetScript := preload("res://autoload/net.gd")


func test_single_player_starts_alone() -> void:
	check(NetScript.has_enough_humans(true, 1), "one human is enough in single player")


func test_multiplayer_needs_two_humans() -> void:
	check(not NetScript.has_enough_humans(false, 1), "a lone host cannot start a multiplayer match")
	check(NetScript.has_enough_humans(false, 2), "two humans can start")
	check(NetScript.has_enough_humans(false, 4), "a full lobby can start")
