class_name Scoring
extends RefCounted


## The round ends at one survivor (none when playing alone). Bots alone do not end it: they
## fight it out in the showdown.
static func round_over(alive_ids: Array[int], player_count: int) -> bool:
	return alive_ids.size() <= (1 if player_count > 1 else 0)


## Showdown: no human who plays is alive (an away player's autopilot counts like a bot), but the
## round goes on.
static func showdown(alive_ids: Array[int], human_ids: Array[int], player_count: int) -> bool:
	if player_count < 2 or round_over(alive_ids, player_count):
		return false
	for peer_id: int in alive_ids:
		if human_ids.has(peer_id):
			return false
	return true


static func round_winners(alive_ids: Array[int], player_count: int) -> Array[int]:
	var winners: Array[int] = []
	if player_count > 1:
		winners.assign(alive_ids)
	return winners


## Lobby: the points to win after a tap on `current` (the next option, back to the first after the last).
static func next_target_score(current: int) -> int:
	var options := Tuning.TARGET_SCORE_OPTIONS
	return options[(options.find(current) + 1) % options.size()]


static func match_winner(scores: Dictionary[int, int], target: int) -> int:
	var best_id := 0
	var best := -1
	var tied := false
	for peer_id: int in scores:
		if scores[peer_id] > best:
			best_id = peer_id
			best = scores[peer_id]
			tied = false
		elif scores[peer_id] == best:
			tied = true
	return best_id if best >= target and not tied else 0


## Players one round win away from the match: one more point puts them at the target, alone in the lead.
static func match_point_ids(scores: Dictionary[int, int], ids: Array[int], target: int) -> Array[int]:
	var result: Array[int] = []
	if ids.size() < 2:
		return result
	for peer_id: int in ids:
		var after: int = scores.get(peer_id, 0) + 1
		if after < target:
			continue
		var ahead := true
		for other: int in ids:
			if other != peer_id and scores.get(other, 0) >= after:
				ahead = false
		if ahead:
			result.append(peer_id)
	return result


## The player alone in the lead with at least one point (wears the crown), or 0.
static func leader(scores: Dictionary[int, int], ids: Array[int]) -> int:
	var best_id := 0
	var best := 0
	var tied := false
	for peer_id: int in ids:
		var score: int = scores.get(peer_id, 0)
		if score > best:
			best_id = peer_id
			best = score
			tied = false
		elif score == best and best > 0:
			tied = true
	return 0 if tied else best_id
