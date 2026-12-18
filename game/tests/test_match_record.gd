extends "res://tests/test_case.gd"

const Cause := MatchRecord.Cause
const IDS: Array[int] = [1, 2, -3]


func _round(record: MatchRecord, winners: Array[int], scores: Dictionary[int, int]) -> void:
	record.end_round(winners, 60.0, 90.0, scores)


func test_chain_story_merges_repeats() -> void:
	check_eq(MatchRecord.chain_story([1, 1, 2, 2, 2] as Array[int]), [1, 2] as Array[int], "runs merge")
	check_eq(MatchRecord.chain_story([0, 1, 2, 1] as Array[int]), [0, 1, 2, 1] as Array[int],
			"a cannon start and an owner coming back stay")
	check_eq(MatchRecord.chain_story([-3, -3] as Array[int]), [-3] as Array[int], "one owner: no story")
	check_eq(MatchRecord.chain_story([] as Array[int]), [] as Array[int], "empty")


func test_trap_kill_is_a_kill_not_an_own_goal() -> void:
	var record := MatchRecord.new()
	record.start_round(IDS)
	record.add_death(2, 1, Cause.TRAP, 10.0, 90.0)
	_round(record, [1] as Array[int], {1: 1} as Dictionary[int, int])
	check_eq(record.line(1).kills, 1, "the sealer's kill")
	check_eq(record.line(1).trap_kills, 1, "a trap kill")
	check_eq(record.line(2).own_goals, 0, "no own goal")
	check_eq(record.value_of("trapper", 1, 1, IDS), 1, "counts for Trapper")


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


func test_remontada() -> void:
	var record := MatchRecord.new()
	record.start_round(IDS)
	record.add_death(1, 2, Cause.BOMB, 10.0, 90.0)
	record.add_death(-3, 2, Cause.BOMB, 30.0, 90.0)
	_round(record, [2] as Array[int], {2: 1} as Dictionary[int, int])
	check_eq(record.line(2).round_wins, 1, "winner")
	check(not record.line(1).was_last, "two at 0 points: no one alone last")
	record.start_round(IDS)
	_round(record, [-3] as Array[int], {2: 1, -3: 1} as Dictionary[int, int])
	check(record.line(1).was_last, "alone at the bottom")
	check_eq(record.value_of("remontada", 1, 1, IDS), 1, "the winner was last once")
	check_eq(record.value_of("remontada", 1, 2, IDS), 0, "only the match winner")


func test_awards_spread_and_skip_ties() -> void:
	var record := MatchRecord.new()
	record.start_round(IDS)
	for count: int in 6:
		record.add_death(2, 1, Cause.BOMB, 10.0, 90.0)
		record.start_round(IDS)
	record.line(2).bombs = 130
	record.line(-3).bombs = 130
	record.line(-3).bricks = 110
	for count: int in 3:
		record.add_death(-3, -3, Cause.BOMB, 1.0, 90.0)
		record.start_round(IDS)
	var awards := record.awards(IDS, 1)
	var ids: Array[String] = []
	var owners: Array[int] = []
	for award: Dictionary in awards:
		ids.append(award["id"])
		owners.append(int(award["peer_id"]))
	check(ids.has("hunter"), "6 kills: Hunter")
	check(not ids.has("bombs"), "a tie for most bombs: no award")
	check_eq(awards.size(), MatchRecord.MAX_AWARDS, "limit")
	check(owners.has(1) and owners.has(-3), "spread over players first")
	var hunter: Dictionary = awards[ids.find("hunter")]
	check_eq(hunter["text"], "6 kills", "text with the number")
	check_eq(hunter["medal"], MatchRecord.Medal.SILVER_FEAT, "a feat: silver")
	check_eq(awards[ids.find("oops")]["title"], "Forgot to run", "title")
	check_eq(awards[ids.find("oops")]["medal"], MatchRecord.Medal.BRONZE_FUNNY, "a funny story: bronze")
	check_eq(ids.find("hunter") < ids.find("oops"), true, "rarer stories first")


func test_awards_cap_per_player() -> void:
	var record := MatchRecord.new()
	record.start_round(IDS)
	for count: int in 6:
		record.add_death(2, 1, Cause.BOMB, 10.0, 90.0)
		record.start_round(IDS)
	record.line(1).bombs = 130
	record.line(1).bricks = 110
	record.line(1).power_ups = 45
	record.line(2).pushes = 7
	var owners: Array[int] = []
	for award: Dictionary in record.awards(IDS, 1):
		owners.append(int(award["peer_id"]))
	check_eq(owners.count(1), MatchRecord.MAX_AWARDS_PER_PLAYER, "a third award is dropped")
	check(owners.has(2), "the other player keeps theirs")

func test_one_slip_is_no_award_and_item_kills_split() -> void:
	var record := MatchRecord.new()
	record.start_round(IDS)
	record.add_death(1, 1, Cause.BOMB, 5.0, 90.0)
	record.add_death(2, 0, Cause.WALL, 95.0, 90.0)
	record.add_death(-3, 1, Cause.PINEAPPLE, 6.0, 90.0)
	record.start_round(IDS)
	record.add_death(1, 2, Cause.MINE, 6.0, 90.0)
	record.start_round(IDS)
	record.add_death(1, 2, Cause.MINE, 6.0, 90.0)
	var ids: Array[String] = []
	for award: Dictionary in record.awards(IDS, 1):
		ids.append(award["id"])
	check(not ids.has("oops"), "one own bomb: no Forgot to run")
	check(not ids.has("crushed"), "one wall: no Crushed")
	check(ids.has("pineapples") and ids.has("mines"), "pineapple and mine kills are two awards")
	check_eq(record.line(1).pineapple_kills, 1, "pineapple kill")
	check_eq(record.line(2).mine_kills, 2, "mine kills")


func test_nemesis_and_rekey() -> void:
	var record := MatchRecord.new()
	for count: int in 3:
		check(not _award_ids(record).has("nemesis"), "%d kills on one player: no Nemesis yet" % count)
		record.start_round(IDS)
		record.add_death(2, 1, Cause.BOMB, 10.0, 90.0)
	record.rekey(1, 7)
	check_eq(record.line(7).kills, 3, "the record follows the seat")
	var found := {}
	for award: Dictionary in record.awards([7, 2, -3] as Array[int], 7, 20):
		found[award["id"]] = award
	check_eq(found.get("nemesis", {}).get("peer_id"), 7, "three kills on one player: Nemesis")
	check_eq(found.get("nemesis", {}).get("victim"), 2, "and it names the victim")
	for award: Dictionary in record.awards([7, 2] as Array[int], 7, 20):
		check(award["id"] != "nemesis", "two players: it would repeat Hunter")


func test_cockroach_in_seconds() -> void:
	var record := MatchRecord.new()
	record.start_round(IDS)
	record.add_death(1, 0, Cause.CANNON, 100.0, 20.0)
	record.add_death(2, 0, Cause.CANNON, 30.0, 20.0)
	record.end_round([-3] as Array[int], 170.6, 20.0, {-3: 1} as Dictionary[int, int])
	var found := {}
	for award: Dictionary in record.awards(IDS, -3, 10):
		found[award["id"]] = award
	check_eq(found.get("cockroach", {}).get("peer_id"), -3, "longest in sudden death")
	check_eq(found.get("cockroach", {}).get("text"), "150 s alive in sudden death", "sudden death seconds")


func test_drowning_twice_is_a_bronze() -> void:
	var record := MatchRecord.new()
	record.start_round(IDS)
	record.add_death(2, 0, Cause.DROWN, 30.0, 90.0)
	check(not _award_ids(record).has("drowned"), "drowning once earns nothing")
	record.start_round(IDS)
	record.add_death(2, 0, Cause.DROWN, 40.0, 90.0)
	var found := {}
	for award: Dictionary in record.awards(IDS, 1, 20):
		found[award["id"]] = award
	check_eq(found.get("drowned", {}).get("peer_id"), 2, "twice: Forgot to breathe")
	check_eq(found.get("drowned", {}).get("medal"), MatchRecord.Medal.BRONZE_FUNNY, "a funny mishap")
	check_eq(record.line(2).kills + record.line(2).own_goals, 0, "nobody gets the kill")


func _award_ids(record: MatchRecord) -> Array[String]:
	var ids: Array[String] = []
	for award: Dictionary in record.awards(IDS, 1, 20):
		ids.append(award["id"])
	return ids


func test_count_awards_scale_with_rounds_from_three() -> void:
	var record := MatchRecord.new()
	record.start_round(IDS)
	_round(record, [1] as Array[int], {1: 1} as Dictionary[int, int])
	record.line(2).bricks = 35
	check(_award_ids(record).has("bricks"), "one round asks for three rounds' worth")
	record.line(2).bricks = 34
	check(not _award_ids(record).has("bricks"), "below three rounds' worth")
	for count: int in 7:
		record.start_round(IDS)
		_round(record, [1] as Array[int], {1: 1} as Dictionary[int, int])
	record.line(2).bricks = 91
	check(not _award_ids(record).has("bricks"), "8 rounds ask for 92 bricks")
	record.line(2).bricks = 92
	check(_award_ids(record).has("bricks"), "8 rounds' worth")


func test_leader_needs_a_clear_lead() -> void:
	var record := MatchRecord.new()
	record.line(1).bricks = 100
	record.line(2).bricks = 95
	check(not _award_ids(record).has("bricks"), "5% ahead: no award")
	record.line(2).bricks = 90
	check(_award_ids(record).has("bricks"), "10% ahead: award")


func test_multi_kill_and_kamikaze() -> void:
	var record := MatchRecord.new()
	record.start_round(IDS)
	record.add_death(2, 1, Cause.BOMB, 10.0, 90.0)
	record.add_death(-3, 1, Cause.BOMB, 10.0, 90.0)
	check_eq(record.line(1).multi_kills, 1, "two kills in one blast")
	record.start_round(IDS)
	record.add_death(2, 1, Cause.BOMB, 10.0, 90.0)
	record.add_death(-3, 1, Cause.BOMB, 12.0, 90.0)
	check_eq(record.line(1).multi_kills, 1, "two blasts: no multi-kill")
	check_eq(record.line(1).kamikazes, 0, "no own goal")
	record.start_round(IDS)
	record.add_death(2, 1, Cause.BOMB, 10.0, 90.0)
	record.add_death(1, 1, Cause.BOMB, 10.0, 90.0)
	record.start_round(IDS)
	record.add_death(1, 1, Cause.BOMB, 10.0, 90.0)
	record.add_death(2, 1, Cause.BOMB, 10.0, 90.0)
	record.add_death(-3, 1, Cause.BOMB, 10.0, 90.0)
	check_eq(record.line(1).kamikazes, 2, "own bomb took a victim, in either order, once per blast")
	record.start_round(IDS)
	record.add_death(1, 2, Cause.BOMB, 10.0, 90.0)
	record.add_death(-3, 1, Cause.BOMB, 10.0, 90.0)
	check_eq(record.line(1).kamikazes, 2, "killed by someone else: no kamikaze")


func test_kingslayer_and_last_second() -> void:
	var record := MatchRecord.new()
	record.start_round(IDS)
	record.add_death(1, 0, Cause.BOMB, 10.0, 90.0)
	record.add_death(-3, 0, Cause.WALL, 95.0, 90.0)
	_round(record, [2] as Array[int], {2: 1} as Dictionary[int, int])
	check_eq(record.line(2).wall_wins, 1, "the last rival fell to the walls")
	for count: int in 2:
		record.start_round(IDS)
		record.add_death(2, 1, Cause.BOMB, 10.0, 90.0)
		record.add_death(-3, 1, Cause.BOMB, 20.0, 90.0)
		_round(record, [1] as Array[int], {1: count + 1, 2: 1} as Dictionary[int, int])
	check_eq(record.line(1).wall_wins, 0, "a bomb ended the round")
	check_eq(record.line(1).leader_kills, 1, "the leader only once: then a tie on top")
	record.start_round(IDS)
	record.add_death(1, -3, Cause.BOMB, 10.0, 90.0)
	check_eq(record.line(-3).leader_kills, 1, "killed the leader")
