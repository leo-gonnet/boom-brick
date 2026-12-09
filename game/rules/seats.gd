class_name Seats
extends RefCounted
## Who may sit where during a match. Works on Net's player table: peer id -> {color, is_bot, away}.
## A seat is a color slot. A human who drops keeps the seat (with its score) until the match ends.

const NO_CORNER := 255
## ArenaGrid.spawn_cells() order (top-left, bottom-right, top-right, bottom-left) seen in a mirror.
const MIRRORED_CORNERS: Array[int] = [2, 3, 0, 1]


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
	return free_slots(players, slot_count).size()


## Slots with no human in them (empty, or played by a bot), in color order.
static func free_slots(players: Dictionary, slot_count: int) -> Array[int]:
	var taken: Dictionary[int, bool] = {}
	for peer_id: int in players:
		if not is_bot(players, peer_id):
			taken[int(players[peer_id].get("color", -1))] = true
	var result: Array[int] = []
	for slot: int in slot_count:
		if not taken.has(slot):
			result.append(slot)
	return result


## The lobby's row order: human slots first, then the others (bots, empty), each in color order.
static func humans_first(players: Dictionary, slot_count: int) -> Array[int]:
	var others := free_slots(players, slot_count)
	var result: Array[int] = []
	for slot: int in slot_count:
		if not others.has(slot):
			result.append(slot)
	result.append_array(others)
	return result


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


## Where each seat starts a round: a corner index into ArenaGrid.spawn_cells() per color slot,
## NO_CORNER for an empty slot. Seats take the first corners of the spawn order (2 players: opposite
## corners), mirrored left-right half the time, in a random order, so a color has no corner of its own.
static func spawn_corners(colors: Array[int], slot_count: int, rng: RandomNumberGenerator) -> PackedByteArray:
	var count := mini(colors.size(), MIRRORED_CORNERS.size())
	var mirrored := rng.randi_range(0, 1) == 1
	var corners: Array[int] = []
	for index: int in count:
		corners.append(MIRRORED_CORNERS[index] if mirrored else index)
	for index: int in range(count - 1, 0, -1):
		var other := rng.randi_range(0, index)
		var swap := corners[index]
		corners[index] = corners[other]
		corners[other] = swap
	var result := PackedByteArray()
	result.resize(slot_count)
	result.fill(NO_CORNER)
	for index: int in count:
		if colors[index] >= 0 and colors[index] < slot_count:
			result[colors[index]] = corners[index]
	return result


## A start-of-round corner table from the host: one entry per color slot, each a corner or NO_CORNER,
## no corner used twice.
static func valid_corners(corners: PackedByteArray, slot_count: int) -> bool:
	if corners.size() != slot_count:
		return false
	var used: Dictionary[int, bool] = {}
	for corner: int in corners:
		if corner == NO_CORNER:
			continue
		if corner >= MIRRORED_CORNERS.size() or used.has(corner):
			return false
		used[corner] = true
	return true


## The corner a color starts in; a color the table left out (it should not) falls back to its own slot.
static func corner_of(corners: PackedByteArray, color: int) -> int:
	if color >= 0 and color < corners.size() and corners[color] != NO_CORNER:
		return corners[color]
	return posmod(color, MIRRORED_CORNERS.size())
