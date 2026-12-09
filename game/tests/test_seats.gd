extends "res://tests/test_case.gd"

const HOST := 1


func _table() -> Dictionary:
	return {
		HOST: {"name": "Host", "color": 0, "is_bot": false},
		55: {"name": "Anna", "color": 1, "is_bot": false, "away": true},
		77: {"name": "Bobby", "color": 2, "is_bot": false},
		-4: {"name": "Banana", "color": 3, "is_bot": true},
	}


func test_returning_phone_finds_its_seat() -> void:
	var tokens := {HOST: "host-token", 55: "anna-token", 77: "bobby-token"}
	check_eq(Seats.seat_for_token(_table(), tokens, "anna-token", HOST), 55, "away seat")
	check_eq(Seats.seat_for_token(_table(), tokens, "bobby-token", HOST), 77, "seat still connected")
	check_eq(Seats.seat_for_token(_table(), tokens, "stranger", HOST), 0, "unknown phone")
	check_eq(Seats.seat_for_token(_table(), tokens, "", HOST), 0, "no token")
	check_eq(Seats.seat_for_token(_table(), tokens, "host-token", HOST), 0, "never the host's seat")


func test_seat_token_needs_a_player() -> void:
	var tokens := {99: "gone-token"}
	check_eq(Seats.seat_for_token(_table(), tokens, "gone-token", HOST), 0, "seat already freed")


func test_free_seats_count_bots_and_empty_slots() -> void:
	var table := _table()
	check_eq(Seats.free_seats(table, 4), 1, "only the bot seat")
	table.erase(-4)
	check_eq(Seats.free_seats(table, 4), 1, "an empty slot")
	table[88] = {"name": "Cleo", "color": 3, "is_bot": false}
	check_eq(Seats.free_seats(table, 4), 0, "full: an away seat stays taken")


func test_away_seats_do_not_count_as_humans() -> void:
	var ids: Array[int] = [HOST, 55, 77, -4]
	var humans: Array[int] = [HOST, 77]
	check_eq(Seats.active_humans(_table(), ids), humans, "away and bot left out")


func test_spawn_corners_vary_but_two_players_face_each_other() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var colors: Array[int] = [0, 2]
	var red_corners: Dictionary[int, bool] = {}
	for round_index: int in 40:
		var corners := Seats.spawn_corners(colors, 4, rng)
		check(Seats.valid_corners(corners, 4), "valid table")
		check_eq(corners[1], Seats.NO_CORNER, "empty slot has no corner")
		var pair := [corners[0], corners[2]]
		pair.sort()
		check(pair == [0, 1] or pair == [2, 3], "opposite corners, got %s" % [pair])
		red_corners[corners[0]] = true
	check_eq(red_corners.size(), 4, "red starts in every corner over the rounds")


func test_spawn_corners_full_table() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var colors: Array[int] = [0, 1, 2, 3]
	var corners := Seats.spawn_corners(colors, 4, rng)
	var sorted := Array(corners)
	sorted.sort()
	check_eq(sorted, [0, 1, 2, 3], "each corner once")


func test_corner_table_checks() -> void:
	check(not Seats.valid_corners(PackedByteArray([0, 0, 255, 255]), 4), "corner used twice")
	check(not Seats.valid_corners(PackedByteArray([0, 4, 255, 255]), 4), "no such corner")
	check(not Seats.valid_corners(PackedByteArray([0, 1]), 4), "wrong size")
	var table := PackedByteArray([3, 255, 0, 255])
	check(Seats.valid_corners(table, 4), "good table")
	check_eq(Seats.corner_of(table, 0), 3, "red's corner")
	check_eq(Seats.corner_of(table, 1), 1, "left out: own slot")


func test_lobby_lists_humans_first() -> void:
	var table := {
		1: {"name": "Host", "color": 2, "is_bot": false},
		-1: {"name": "Red Chili", "color": 0, "is_bot": true},
		66: {"name": "Dana", "color": 3, "is_bot": false},
	}
	var free: Array[int] = [0, 1]
	check_eq(Seats.free_slots(table, 4), free, "bot slot and empty slot are free")
	var order: Array[int] = [2, 3, 0, 1]
	check_eq(Seats.humans_first(table, 4), order, "humans, then the rest in color order")
