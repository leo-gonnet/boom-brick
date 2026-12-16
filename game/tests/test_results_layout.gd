extends "res://tests/test_case.gd"

const Results := preload("res://scenes/results/results.gd")
const SCENE := preload("res://scenes/results/results.tscn")
## A full-length name stays readable beside the widest badge.
const LONG_NAME := "Maximilianne"
const BIG_STATS := {"kills": 20}
const BIG_COUNT := 99
const BIG_SECONDS := 999
const MAX_SCORE := 7
const PHONE_SCREEN := Vector2(1440, 648)


func test_every_award_badge_fits_beside_a_long_name() -> void:
	var board_width := _board_width()
	for award: Dictionary in MatchRecord.AWARDS:
		var medals := VBoxContainer.new()
		medals.add_child(Results.make_medal({"title": award["title"],
				"text": MatchRecord.award_text(award, BIG_SECONDS if award.has("scale") else BIG_COUNT), "medal": MatchRecord.Medal.GOLD_EXCEPTIONAL}, LONG_NAME))
		var row := Results.make_row(8, {"name": LONG_NAME, "color": 0, "score": MAX_SCORE}, true, BIG_STATS, medals, MAX_SCORE)
		Engine.get_main_loop().root.add_child(row)
		var name_label := _name_label(row)
		name_label.custom_minimum_size.x = name_label.get_theme_font("font").get_string_size(LONG_NAME,
				HORIZONTAL_ALIGNMENT_LEFT, -1, name_label.get_theme_font_size("font_size")).x
		var width := row.get_combined_minimum_size().x
		check(width <= board_width, "award '%s' is too wide: %d px for a %d px board" % [award["id"], width, board_width])
		row.free()


func test_badges_line_up_across_rows() -> void:
	Net.last_results = {"winner_id": 1, "winner_name": "Ann", "rows": [
		{"peer_id": 1, "name": "Ann", "score": 7, "color": 0},
		{"peer_id": 2, "name": "Bob", "score": 1, "color": 1},
		{"peer_id": 3, "name": "Cid", "score": 0, "color": 2},
	], "record": {"rounds": 8, "duration": 90.0, "awards": [
		{"title": "Hunter", "text": "6 kills", "peer_id": 1, "medal": 0},
		{"title": "Crushed", "text": "Squashed by a wall 4 times", "peer_id": 2, "medal": 1},
		{"title": "Bully", "text": "5 bombs pushed", "peer_id": 3, "medal": 2},
	]}}
	var results: Control = SCENE.instantiate()
	Engine.get_main_loop().root.add_child(results)
	results.set_anchors_preset(Control.PRESET_TOP_LEFT)
	results.size = PHONE_SCREEN
	# Containers lay out on a deferred call; force it so the test sees real positions.
	results.propagate_notification(Container.NOTIFICATION_SORT_CHILDREN)
	var edges: Array[Vector2] = []
	for row: Control in results.get_node("%Rows").get_children():
		var chip: Control = row.get_child(0).get_child(3).get_child(0)
		edges.append(Vector2(chip.global_position.x, chip.global_position.x + chip.size.x))
	check(edges.count(edges[0]) == edges.size(), "every badge starts and ends at the same x (got %s)" % [edges])
	results.free()
	Net.last_results = {}


func _board_width() -> float:
	var results: Control = SCENE.instantiate()
	var width: float = results.get_node("%Rows").custom_minimum_size.x
	results.free()
	return width


func _name_label(row: Control) -> Label:
	return row.get_child(0).get_child(2).get_child(0)
