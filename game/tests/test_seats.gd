extends "res://tests/test_case.gd"

const HOST := 1


func _table() -> Dictionary:
	return {
		HOST: {"name": "Host", "color": 0, "is_bot": false},
		55: {"name": "Anna", "color": 1, "is_bot": false, "away": true},
		77: {"name": "Bobby", "color": 2, "is_bot": false},
		-4: {"name": "Bot Yellow", "color": 3, "is_bot": true},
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
