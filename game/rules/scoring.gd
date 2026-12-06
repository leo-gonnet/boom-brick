class_name Scoring
extends RefCounted


static func round_over(alive_ids: Array[int], human_ids: Array[int], player_count: int) -> bool:
	if alive_ids.size() <= (1 if player_count > 1 else 0):
		return true
	for peer_id: int in alive_ids:
		if human_ids.has(peer_id):
			return false
	return true


static func round_winners(alive_ids: Array[int], player_count: int) -> Array[int]:
	var winners: Array[int] = []
	if player_count > 1:
		winners.assign(alive_ids)
	return winners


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
