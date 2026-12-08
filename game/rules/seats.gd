class_name Seats
extends RefCounted
## Who may sit where during a match. Works on Net's player table: peer id -> {color, is_bot, away}.
## A seat is a color slot. A human who drops keeps the seat (with its score) until the match ends.


## The seat a phone with `token` comes back to: a human seat (not the host's) with the same token, or 0.
static func seat_for_token(players: Dictionary, tokens: Dictionary, token: String, host_id: int) -> int:
	if token.is_empty():
		return 0
	for peer_id: int in tokens:
		if peer_id != host_id and players.has(peer_id) and not is_bot(players, peer_id) \
				and str(tokens[peer_id]) == token:
			return peer_id
	return 0


## Seats a new phone can take during a match: empty slots and slots played by a bot.
static func free_seats(players: Dictionary, slot_count: int) -> int:
	var taken: Dictionary[int, bool] = {}
	for peer_id: int in players:
		if not is_bot(players, peer_id):
			taken[int(players[peer_id].get("color", -1))] = true
	return slot_count - taken.size()


## Humans who play themselves: not bots, not away (an away seat is driven by the autopilot).
static func active_humans(players: Dictionary, ids: Array[int]) -> Array[int]:
	var result: Array[int] = []
	for peer_id: int in ids:
		if players.has(peer_id) and not is_bot(players, peer_id) and not is_away(players, peer_id):
			result.append(peer_id)
	return result


static func is_bot(players: Dictionary, peer_id: int) -> bool:
	return players.has(peer_id) and bool(players[peer_id].get("is_bot", false))


static func is_away(players: Dictionary, peer_id: int) -> bool:
	return players.has(peer_id) and bool(players[peer_id].get("away", false))
