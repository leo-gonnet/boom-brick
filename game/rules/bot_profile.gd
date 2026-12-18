class_name BotProfile
extends RefCounted

const SAFETY_MARGIN := 0.2
const REACTION_MIN := 0.15
const REACTION_MAX := 0.3
const LATE_CHANCE := 0.08
const LATE_CHANCE_GROWTH := 0.006
const LATE_CHANCE_MAX := 0.45
const LATE_MIN := 1.5
const LATE_MAX := 3.0
const KEEPER_REACTION_MIN := 0.2
const KEEPER_REACTION_MAX := 0.4
const THINK_MIN := 0.1
const THINK_MAX := 0.3
const POWER_UP_REACH := 8
const TREE_VALUE := 2.0
const WATER_PENALTY := 0.5
const PUSH_CHANCE := 0.7
const HUNT_BOMB_CHANCE := 0.4
const HUNT_REACH := 8
const HUNT_CHANCE := 0.3
const HUNT_CHANCE_GROWTH := 0.01
const HUNT_CHANCE_MAX := 0.8
const AIR_MARGIN := 3.0
const AIR_CHECK := 0.3
const AIR_TOP_UP := 3.5

var safety_margin := SAFETY_MARGIN
var reaction_min := REACTION_MIN
var reaction_max := REACTION_MAX
var late_chance := LATE_CHANCE
var late_growth := LATE_CHANCE_GROWTH
var late_max_chance := LATE_CHANCE_MAX
var late_min := LATE_MIN
var late_max := LATE_MAX
var keeper_reaction_min := KEEPER_REACTION_MIN
var keeper_reaction_max := KEEPER_REACTION_MAX
var think_min := THINK_MIN
var think_max := THINK_MAX
var power_up_reach := POWER_UP_REACH
var push_chance := PUSH_CHANCE
var hunt_bomb_chance := HUNT_BOMB_CHANCE
var hunt_reach := HUNT_REACH
var hunt_chance := HUNT_CHANCE
var hunt_growth := HUNT_CHANCE_GROWTH
var hunt_max := HUNT_CHANCE_MAX
var tree_value := TREE_VALUE
var water_penalty := WATER_PENALTY
var risky_bomb_chance := 0.0
var item_use_chance := 0.8
var dart_range := 6
var dart_miss_chance := 0.0
var item_patience := 10.0
## Seconds a freshly picked item is held before its first use, so players see who got it.
var item_delay := 0.4
var dodge_items := true
var hammer_hunt := false
var quick_items := false
var mine_reach := 8
var careful_mines := true
## Enemy mines, seen go in when the enemy's held mine vanishes: the chance to notice is full
## up to `near` cells away and falls to 0 at `far`; each is then remembered for a rolled time.
var mine_notice_chance := 0.7
var mine_notice_near := 4.0
var mine_notice_far := 9.0
var mine_memory_min := 8.0
var mine_memory_max := 25.0
var random_throw_chance := 0.0
var pineapple_hunts := true
## Seconds before an enemy pineapple in flight is noticed (INF: only its flames are seen).
var pineapple_reaction := 0.2
## Seconds standing still, facing the throw, before a pineapple leaves: turning restarts it.
var pineapple_windup := 0.3
## Misjudged bombs, rolled once per bomb (only with BotBrain.mistakes): the fuse error is
## added to an enemy bomb's time left (positive: thinks it has more time).
var fuse_error_min := -0.1
var fuse_error_max := 0.3
var own_fuse_error_max := 0.0
## An enemy blast past 1 cell is never read exactly: the bot is sure of it only up to
## `doubt_below` cells short of its tip (never under 1 cell) and fears it up to `doubt_above`
## cells past it. The cells between all look alike: avoided while a sure-safe cell is in reach,
## else a place to stand there costs 0 to 2 times `doubt_cost` seconds more, rolled per cell.
var doubt_below := 1
var doubt_above := 1
var doubt_cost := 2.0
var chain_blind_chance := 0.5
var bad_escape_chance := 0.0
## Reef: air_margin is the air left on reaching a vent; without air_foresight a bot only counts on open and
## starting vents.
var air_margin := AIR_MARGIN
var air_check := AIR_CHECK
var air_top_up := AIR_TOP_UP
var air_foresight := true


static func for_level(level: BotBrain.Level) -> BotProfile:
	var profile := BotProfile.new()
	match level:
		BotBrain.Level.EASY:
			profile.safety_margin = 0.1
			profile.reaction_min = 0.4
			profile.reaction_max = 0.8
			profile.keeper_reaction_min = 1.2
			profile.keeper_reaction_max = 2.0
			profile.late_chance = 0.2
			profile.late_max_chance = 0.5
			profile.think_min = 0.3
			profile.think_max = 0.8
			profile.power_up_reach = 4
			profile.push_chance = 0.2
			profile.hunt_bomb_chance = 0.1
			profile.hunt_reach = 5
			profile.hunt_chance = 0.05
			profile.hunt_growth = 0.004
			profile.tree_value = 1.0
			profile.water_penalty = 0.0
			profile.risky_bomb_chance = 0.15
			profile.item_use_chance = 0.35
			profile.dart_range = 4
			profile.dart_miss_chance = 0.3
			profile.item_patience = 12.0
			profile.item_delay = 0.9
			profile.dodge_items = false
			profile.mine_reach = 3
			profile.careful_mines = false
			profile.mine_notice_chance = 0.0
			profile.random_throw_chance = 0.15
			profile.hunt_max = 0.15
			profile.pineapple_hunts = false
			profile.pineapple_reaction = INF
			profile.pineapple_windup = 0.6
			profile.fuse_error_min = -0.2
			profile.fuse_error_max = 0.8
			profile.own_fuse_error_max = 0.3
			profile.doubt_below = 2
			profile.doubt_cost = 1.0
			profile.chain_blind_chance = 1.0
			profile.bad_escape_chance = 0.25
			profile.air_margin = 1.5
			profile.air_check = 0.6
			profile.air_top_up = 2.5
			profile.air_foresight = false
		BotBrain.Level.HARD:
			profile.safety_margin = 0.25
			profile.reaction_min = 0.05
			profile.reaction_max = 0.12
			profile.keeper_reaction_min = 0.05
			profile.keeper_reaction_max = 0.15
			profile.late_chance = 0.01
			profile.late_growth = 0.002
			profile.late_max_chance = 0.2
			profile.late_min = 1.0
			profile.late_max = 2.0
			profile.think_min = 0.05
			profile.think_max = 0.15
			profile.power_up_reach = 12
			profile.push_chance = 1.0
			profile.hunt_bomb_chance = 0.75
			profile.hunt_reach = 12
			profile.hunt_chance = 0.5
			profile.hunt_growth = 0.015
			profile.hunt_max = 0.9
			profile.tree_value = 2.5
			profile.water_penalty = 1.0
			profile.item_use_chance = 1.0
			profile.dart_range = 9
			profile.item_patience = 8.0
			profile.item_delay = 0.1
			profile.hammer_hunt = true
			profile.quick_items = true
			profile.mine_reach = 12
			profile.mine_notice_chance = 0.95
			profile.mine_notice_near = 8.0
			profile.mine_notice_far = 16.0
			profile.mine_memory_min = 40.0
			profile.mine_memory_max = 120.0
			profile.fuse_error_min = 0.0
			profile.fuse_error_max = 0.0
			profile.doubt_below = 0
			profile.doubt_above = 0
			profile.chain_blind_chance = 0.0
			profile.pineapple_reaction = 0.0
			profile.pineapple_windup = 0.0
			profile.air_check = 0.15
			profile.air_top_up = 4.0
			profile.air_margin = 3.5
	return profile
