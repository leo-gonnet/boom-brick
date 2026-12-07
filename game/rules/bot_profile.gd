class_name BotProfile
extends RefCounted
## Bot difficulty: every number a bot level can change.

const SAFETY_MARGIN := 0.2
const REACTION_MIN := 0.15
const REACTION_MAX := 0.3
const LATE_CHANCE := 0.08
const LATE_CHANCE_GROWTH := 0.006
const LATE_CHANCE_MAX := 0.45
const LATE_MIN := 1.5
const LATE_MAX := 3.0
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

var safety_margin := SAFETY_MARGIN
var reaction_min := REACTION_MIN
var reaction_max := REACTION_MAX
var late_chance := LATE_CHANCE
var late_growth := LATE_CHANCE_GROWTH
var late_max_chance := LATE_CHANCE_MAX
var late_min := LATE_MIN
var late_max := LATE_MAX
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
var banana_range := 6
var banana_miss_chance := 0.0
var item_patience := 10.0
var dodge_items := true
var hammer_hunt := false
var quick_items := false
var mine_reach := 8
var careful_mines := true
var random_throw_chance := 0.0


static func for_level(level: BotBrain.Level) -> BotProfile:
	var profile := BotProfile.new()
	match level:
		BotBrain.Level.EASY:
			profile.safety_margin = 0.1
			profile.reaction_min = 0.4
			profile.reaction_max = 0.8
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
			profile.hunt_max = 0.4
			profile.tree_value = 1.0
			profile.water_penalty = 0.0
			profile.risky_bomb_chance = 0.15
			profile.item_use_chance = 0.35
			profile.banana_range = 4
			profile.banana_miss_chance = 0.3
			profile.item_patience = 12.0
			profile.dodge_items = false
			profile.mine_reach = 3
			profile.careful_mines = false
			profile.random_throw_chance = 0.15
		BotBrain.Level.HARD:
			profile.safety_margin = 0.25
			profile.reaction_min = 0.05
			profile.reaction_max = 0.12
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
			profile.banana_range = 9
			profile.item_patience = 8.0
			profile.hammer_hunt = true
			profile.quick_items = true
			profile.mine_reach = 12
	return profile
