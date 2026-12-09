extends "res://tests/test_case.gd"

const Cause := MatchRecord.Cause
const IDS: Array[int] = [1, 2, -3]


func _round(record: MatchRecord, winners: Array[int], scores: Dictionary[int, int]) -> void:
	record.end_round(winners, 60.0, 90.0, scores)


func test_kills_own_goals_and_revenge() -> void:
	var record := MatchRecord.new()
	record.start_round(IDS)
	record.add_death(2, 1, Cause.BOMB, 10.0, 90.0)
	record.add_death(2, 1, Cause.BOMB, 12.0, 90.0)
	record.add_death(-3, -3, Cause.BOMB, 20.0, 90.0)
	_round(record, [1] as Array[int], {1: 1} as Dictionary[int, int])
	check_eq(record.line(1).kills, 1, "a second death report counts once")
	check_eq(record.line(2).first_outs, 1, "first out")
	check_eq(record.line(-3).own_goals, 1, "own bomb: an own goal")
	check_eq(record.line(-3).kills, 0, "an own goal is no kill")
	record.start_round(IDS)
	record.add_death(1, 2, Cause.HAMMER, 5.0, 90.0)
	check_eq(record.line(2).revenges, 1, "killed back the one who killed them")
	check_eq(record.line(2).hammer_kills, 1, "hammer kill")
	record.add_death(-3, 0, Cause.WALL, 95.0, 90.0)
	check_eq(record.line(-3).wall_deaths, 1, "crushed")
	check_near(record.line(-3).sudden_death_time, 5.0, "5 s into sudden death")


func test_same_blast_first_outs_and_revenge_after_rekey() -> void:
	var record := MatchRecord.new()
	record.start_round(IDS)
	record.add_death(1, -3, Cause.BOMB, 10.0, 90.0)
	record.add_death(2, -3, Cause.BOMB, 10.0, 90.0)
	check_eq(record.line(1).first_outs, 1, "first of the blast")
	check_eq(record.line(2).first_outs, 1, "same blast: also first out")
	record.add_death(-3, 0, Cause.WALL, 20.0, 90.0)
	check_eq(record.line(-3).first_outs, 0, "later death: not first")
	record.rekey(1, 7)
	record.start_round([7, 2, -3] as Array[int])
	record.add_death(-3, 7, Cause.BOMB, 5.0, 90.0)
	check_eq(record.line(7).revenges, 1, "revenge still counts after a rejoin")


func test_alive_time_and_remontada() -> void:
	var record := MatchRecord.new()
	record.start_round(IDS)
	record.add_death(1, 2, Cause.BOMB, 10.0, 90.0)
	record.add_death(-3, 2, Cause.BOMB, 30.0, 90.0)
	_round(record, [2] as Array[int], {2: 1} as Dictionary[int, int])
	check_eq(record.line(2).round_wins, 1, "winner")
	check(not record.line(1).was_last, "two at 0 points: no one alone last")
	check_near(record.line(2).alive_time, 60.0, "survivor alive the whole round")
	check_near(record.line(1).alive_time, 10.0, "alive until death")
	record.start_round(IDS)
	_round(record, [-3] as Array[int], {2: 1, -3: 1} as Dictionary[int, int])
	check(record.line(1).was_last, "alone at the bottom")
	check_eq(record.value_of("remontada", 1, 1), 1, "the winner was last once")
	check_eq(record.value_of("remontada", 1, 2), 0, "only the match winner")


func test_awards_spread_and_skip_ties() -> void:
	var record := MatchRecord.new()
	record.start_round(IDS)
	for count: int in 3:
		record.add_death(2, 1, Cause.BOMB, 10.0, 90.0)
		record.start_round(IDS)
	record.line(2).bombs = 12
	record.line(-3).bombs = 12
	record.line(-3).bricks = 15
	record.add_death(-3, -3, Cause.BOMB, 1.0, 90.0)
	var awards := record.awards(IDS, 1, 3)
	var ids: Array[String] = []
	var owners: Array[int] = []
	for award: Dictionary in awards:
		ids.append(award["id"])
		owners.append(int(award["peer_id"]))
	check(ids.has("hunter"), "3 kills: Hunter")
	check(not ids.has("bombs"), "a tie for most bombs: no award")
	check_eq(awards.size(), 3, "limit")
	check(owners.has(1) and owners.has(-3), "spread over players first")
	var hunter: Dictionary = awards[ids.find("hunter")]
	check_eq(hunter["text"], "3 kills", "text with the number")
	check_eq(hunter["medal"], MatchRecord.Medal.SILVER, "a common story: silver")
	check_eq(awards[ids.find("oops")]["title"], "Oops master", "title")
	check_eq(ids.find("hunter") < ids.find("oops"), true, "rarer stories first")


func test_awards_cap_per_player() -> void:
	var record := MatchRecord.new()
	record.start_round(IDS)
	for count: int in 3:
		record.add_death(2, 1, Cause.BOMB, 10.0, 90.0)
		record.start_round(IDS)
	record.line(1).bombs = 12
	record.line(1).bricks = 15
	record.line(1).power_ups = 6
	record.line(2).pushes = 4
	var owners: Array[int] = []
	for award: Dictionary in record.awards(IDS, 1):
		owners.append(int(award["peer_id"]))
	check_eq(owners.count(1), MatchRecord.MAX_AWARDS_PER_PLAYER, "a third award is dropped")
	check(owners.has(2), "the other player keeps theirs")

func test_rivalry_and_rekey() -> void:
	var record := MatchRecord.new()
	record.start_round(IDS)
	record.add_death(2, 1, Cause.BOMB, 10.0, 90.0)
	record.start_round(IDS)
	check(record.rivalry(IDS).is_empty(), "one kill is no rivalry")
	record.add_death(2, 1, Cause.MINE, 10.0, 90.0)
	check_eq(record.rivalry(IDS), {"killer": 1, "victim": 2, "count": 2}, "two kills on the same player")
	record.rekey(1, 7)
	check_eq(record.line(7).kills, 2, "the record follows the seat")
	check_eq(record.rivalry([7, 2] as Array[int]).get("killer"), 7, "rivalry follows too")


func test_times_split_near_ties() -> void:
	var record := MatchRecord.new()
	record.start_round(IDS)
	record.add_death(1, 0, Cause.WALL, 37.3, 20.0)
	record.add_death(2, 0, Cause.WALL, 30.0, 20.0)
	record.end_round([-3] as Array[int], 37.6, 20.0, {-3: 1} as Dictionary[int, int])
	record.line(-3).kills = 1  # no Pacifist: both time awards fit in MAX_AWARDS_PER_PLAYER
	var found := {}
	for award: Dictionary in record.awards(IDS, -3, 10):
		found[award["id"]] = award
	check_eq(found.get("survivor", {}).get("peer_id"), -3, "0.3 s longer is enough")
	check_eq(found.get("survivor", {}).get("text"), "37 s alive in all", "seconds in the text")
	check_eq(found.get("cockroach", {}).get("text"), "17 s alive in sudden death", "sudden death seconds")
