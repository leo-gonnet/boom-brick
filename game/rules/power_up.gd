class_name PowerUp
extends RefCounted
## Power-up kinds and the drop roll done by the host when a brick breaks.
## SPEED is the Boots (drawn as a boot): +speed per pickup, capped.
## GLOVE lets the player push bombs. SKATE is a flat speed bonus (see [PlayerStats]).
## BANANA, MINE and HAMMER are consumable items: held one at a time, used with the
## bomb button (see [member PlayerStats.item] and [Items]).

enum Kind { NONE = -1, BOMB, FLAME, SPEED, GLOVE, SKATE, BANANA, MINE, HAMMER }

const DROP_CHANCE := Tuning.POWER_UP_DROP_CHANCE
## Relative drop weight of each kind (from [Tuning]).
const WEIGHTS: Dictionary[Kind, int] = {
	Kind.BOMB: Tuning.WEIGHT_BOMB,
	Kind.FLAME: Tuning.WEIGHT_FLAME,
	Kind.SPEED: Tuning.WEIGHT_BOOTS,
	Kind.GLOVE: Tuning.WEIGHT_GLOVE,
	Kind.SKATE: Tuning.WEIGHT_SKATE,
	Kind.BANANA: Tuning.WEIGHT_BANANA,
	Kind.MINE: Tuning.WEIGHT_MINE,
	Kind.HAMMER: Tuning.WEIGHT_HAMMER,
}
## Uses of each consumable item per pickup.
const ITEM_USES: Dictionary[Kind, int] = {
	Kind.BANANA: Tuning.BANANA_USES,
	Kind.MINE: Tuning.MINE_USES,
	Kind.HAMMER: Tuning.HAMMER_USES,
}


static func is_item(kind: Kind) -> bool:
	return ITEM_USES.has(kind)


## Rolls a drop for one destroyed brick: [constant Kind.NONE] or a kind picked
## by [constant WEIGHTS].
static func roll(rng: RandomNumberGenerator, chance := DROP_CHANCE) -> Kind:
	if rng.randf() >= chance:
		return Kind.NONE
	var total := 0
	for kind: Kind in WEIGHTS:
		total += WEIGHTS[kind]
	var pick := rng.randi_range(1, total)
	for kind: Kind in WEIGHTS:
		pick -= WEIGHTS[kind]
		if pick <= 0:
			return kind
	return Kind.BOMB
