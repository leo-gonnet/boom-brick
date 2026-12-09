extends "res://tests/test_case.gd"


func test_round_ends_with_one_survivor() -> void:
	check(Scoring.round_over([2], 4), "one alive")
	check(Scoring.round_over([], 4), "nobody alive")
	check(not Scoring.round_over([1, -2], 4), "two alive")


func test_bots_left_alone_fight_a_showdown() -> void:
	check(not Scoring.round_over([-2, -3], 4), "all humans dead: two bots play on")
	check(Scoring.showdown([-2, -3], [1], 4), "all humans dead: showdown")
	check(Scoring.showdown([-1, -2, -3], [], 4), "all humans left or away: showdown")
	check(not Scoring.showdown([1, -2], [1], 4), "a human still plays")
	check(not Scoring.showdown([-2], [1], 4), "one bot left: round over, no showdown")


func test_single_player_round_needs_death() -> void:
	check(not Scoring.round_over([1], 1), "alone and alive")
	check(Scoring.round_over([], 1), "alone and dead")
	check(not Scoring.showdown([1], [], 1), "alone: never a showdown")


func test_every_surviving_bot_scores() -> void:
	var both: Array[int] = [-2, -3]
	var one: Array[int] = [1]
	check_eq(Scoring.round_winners(both, 4), both, "both bots score")
	check_eq(Scoring.round_winners(one, 4), one, "single survivor")
	check(Scoring.round_winners([], 4).is_empty(), "all dead: draw")
	check(Scoring.round_winners(one, 1).is_empty(), "no winner when playing alone")


func test_match_winner_needs_target() -> void:
	var scores: Dictionary[int, int] = {1: 2, -2: 1}
	check_eq(Scoring.match_winner(scores, 3), 0, "below target")
	scores[1] = 3
	check_eq(Scoring.match_winner(scores, 3), 1, "reached target alone")


func test_tie_at_target_plays_on() -> void:
	var scores: Dictionary[int, int] = {1: 1, -2: 3, -3: 3}
	check_eq(Scoring.match_winner(scores, 3), 0, "tie at target: no winner")
	scores[-3] = 4
	check_eq(Scoring.match_winner(scores, 3), -3, "tie broken")
	scores = {1: 3, -2: 2}
	check_eq(Scoring.match_winner(scores, 2), 1, "highest alone above target wins")


func test_match_point() -> void:
	var ids: Array[int] = [1, 2, 3]
	var scores: Dictionary[int, int] = {1: 2, 2: 1, 3: 0}
	check_eq(Scoring.match_point_ids(scores, ids, 3), [1] as Array[int], "one win from the target")
	scores = {1: 2, 2: 2, 3: 0}
	check_eq(Scoring.match_point_ids(scores, ids, 3), [1, 2] as Array[int], "two at match point")
	scores = {1: 3, 2: 3, 3: 0}
	check_eq(Scoring.match_point_ids(scores, ids, 3), [1, 2] as Array[int], "a tie at the target: next win ends it")
	scores = {1: 1, 2: 0, 3: 0}
	check(Scoring.match_point_ids(scores, ids, 3).is_empty(), "too far")
	check(Scoring.match_point_ids({1: 2} as Dictionary[int, int], [1] as Array[int], 3).is_empty(), "alone: never")


func test_leader_wears_the_crown() -> void:
	var ids: Array[int] = [1, -2]
	check_eq(Scoring.leader({1: 1, -2: 0} as Dictionary[int, int], ids), 1, "alone in the lead")
	check_eq(Scoring.leader({1: 1, -2: 1} as Dictionary[int, int], ids), 0, "a tie: no crown")
	check_eq(Scoring.leader({} as Dictionary[int, int], ids), 0, "no points: no crown")
	check_eq(Scoring.leader({1: 1, -2: 2} as Dictionary[int, int], ids), -2, "a bot can lead")


func test_target_score_options_cycle() -> void:
	check(Tuning.TARGET_SCORE_OPTIONS.has(Tuning.DEFAULT_TARGET_SCORE), "the default is an option")
	var seen: Array[int] = []
	var target := Tuning.DEFAULT_TARGET_SCORE
	for tap: int in Tuning.TARGET_SCORE_OPTIONS.size():
		target = Scoring.next_target_score(target)
		seen.append(target)
	check_eq(target, Tuning.DEFAULT_TARGET_SCORE, "taps come back to the start")
	seen.sort()
	check_eq(seen, Tuning.TARGET_SCORE_OPTIONS, "every option once")
