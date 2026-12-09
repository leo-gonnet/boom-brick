class_name MatchState
extends RefCounted
## What is on the table in a match. The match node owns one; its helpers read and change it.

enum Phase { WAITING, COUNTDOWN, PLAYING, ENDING, ROUND_OVER }

const POWER_UP_SCENE := preload("res://scenes/match/power_up.tscn")

var phase := Phase.WAITING
var round_number := 0
var round_time := 0.0
var sudden_death_at := INF
var closed := 0
var closing_order := SuddenDeath.closing_order(SuddenDeath.centre_area())
var has_water := false
## Christmas map: ponds where players and power-ups slide (see Ice).
var has_ice := false
## Pirate map: the side cannons fire on the round clock; cannon_shots counts those already fired.
var has_cannons := false
var cannon_shots := 0
## Zoo map: the keeper visits on the round clock (see Keeper). keeper_planned counts the visits
## announced (host); the others describe the latest visit, the same on every phone.
var has_keeper := false
var keeper_planned := 0
var keeper_visit := -1
var keeper_mood := Keeper.Mood.FEED
var keeper_post := Keeper.NO_POST
var keeper_cells: Array[Vector2i] = []
## Host: darts fired in the latest visit, and whether its bananas have landed.
var keeper_shots := 0
var keeper_fed := true
var round_player_count := 0
var rng := RandomNumberGenerator.new()
## Client back from away: its player waits for the host's autopilot position (_rpc_handover).
var awaiting_handover := false
var is_solid: Callable

var arena: Arena
var hud: Hud
var power_up_layer: Node2D
var mine_layer: Node2D
var bomb_layer: Node2D
var flame_layer: Node2D
var player_layer: Node2D
var dart_layer: Node2D
var pineapple_layer: Node2D

var players: Dictionary[int, Player] = {}
var stats: Dictionary[int, PlayerStats] = {}
var pilots: Dictionary[int, PilotController.Pilot] = {}
var bombs: Dictionary[Vector2i, Bomb] = {}
var bomb_ids: Dictionary[int, Bomb] = {}
var power_ups: Dictionary[Vector2i, PowerUpItem] = {}
var flames: Dictionary[Vector2i, float] = {}
var tree_timers: Dictionary[Vector2i, float] = {}
var mines: Dictionary[Vector2i, Items.Mine] = {}
var mine_markers: Dictionary[int, Sprite2D] = {}
var item_actions: Dictionary[int, ItemSystem.ItemAction] = {}
var darts: Dictionary[int, Dart] = {}
var pineapples: Dictionary[int, Items.Pineapple] = {}
var pineapple_origins: Dictionary[int, Vector2i] = {}
var next_bomb_id := 1
## Host: the whole match's stats (kills, bombs, ...) for the awards; kept across rounds.
var record := MatchRecord.new()
## Host: who owns the flame burning on each cell (the closest bomb that reached it).
var flame_credits: Dictionary[Vector2i, FlameCredit] = {}
var next_dart_id := 1
var next_pineapple_id := 1


static func pack_cells(cells: Array[Vector2i]) -> PackedInt32Array:
	var data := PackedInt32Array()
	for cell: Vector2i in cells:
		data.append_array([cell.x, cell.y])
	return data


static func unpack_cells(data: PackedInt32Array) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for index: int in range(0, data.size() - 1, 2):
		cells.append(Vector2i(data[index], data[index + 1]))
	return cells


func pan_at(world_position: Vector2) -> float:
	return Audio.pan_for(world_position.x / Arena.PIXEL_SIZE.x)


func is_live() -> bool:
	return phase == Phase.PLAYING or phase == Phase.ENDING


func find_bomb(bomb_id: int) -> Bomb:
	return bomb_ids.get(bomb_id)


func local_player() -> Player:
	return players.get(Net.my_id())


func my_stats() -> PlayerStats:
	return stats_of(Net.my_id())


func stats_of(peer_id: int) -> PlayerStats:
	var found: PlayerStats = stats.get(peer_id)
	return found if found != null else PlayerStats.new()


func alive_ids() -> Array[int]:
	var result: Array[int] = []
	for peer_id: int in players:
		if players[peer_id].alive:
			result.append(peer_id)
	return result


func alive_positions(except_id: int) -> Dictionary[int, Vector2]:
	var result: Dictionary[int, Vector2] = {}
	for peer_id: int in players:
		if peer_id != except_id and players[peer_id].alive:
			result[peer_id] = players[peer_id].latest_position
	return result


func count_bombs(peer_id: int) -> int:
	var total := 0
	for cell: Vector2i in bombs:
		if bombs[cell].owner_id == peer_id:
			total += 1
	return total


func spawn_power_up(cell: Vector2i, kind: PowerUp.Kind) -> void:
	if kind == PowerUp.Kind.NONE or power_ups.has(cell):
		return
	var item := POWER_UP_SCENE.instantiate() as PowerUpItem
	power_up_layer.add_child(item)
	item.setup(cell, kind)
	power_ups[cell] = item


# Forget the previous round's things (their nodes are freed by the match).
func clear_round() -> void:
	players.clear()
	stats.clear()
	bombs.clear()
	bomb_ids.clear()
	power_ups.clear()
	flames.clear()
	flame_credits.clear()
	tree_timers.clear()
	mines.clear()
	mine_markers.clear()
	darts.clear()
	pineapples.clear()
	pineapple_origins.clear()
	item_actions.clear()
	pilots.clear()
	round_time = 0.0
	cannon_shots = 0
	keeper_planned = 0
	keeper_visit = -1
	keeper_post = Keeper.NO_POST
	keeper_cells.clear()
	keeper_shots = 0
	keeper_fed = true
	closed = 0


class FlameCredit:
	extends RefCounted
	var owner_id := 0
	var cause := MatchRecord.Cause.BOMB
	var distance := 0
