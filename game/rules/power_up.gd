class_name PowerUp
extends RefCounted

enum Kind { NONE = -1, BOMB, FLAME, SPEED, GLOVE, SKATE, BLOWGUN, MINE, HAMMER, PINEAPPLE }

const DROP_CHANCE := Tuning.POWER_UP_DROP_CHANCE
const WEIGHTS: Dictionary[Kind, int] = {
	Kind.BOMB: Tuning.WEIGHT_BOMB,
	Kind.FLAME: Tuning.WEIGHT_FLAME,
	Kind.SPEED: Tuning.WEIGHT_BOOTS,
	Kind.GLOVE: Tuning.WEIGHT_GLOVE,
	Kind.SKATE: Tuning.WEIGHT_SKATE,
	Kind.BLOWGUN: Tuning.WEIGHT_BLOWGUN,
	Kind.MINE: Tuning.WEIGHT_MINE,
	Kind.HAMMER: Tuning.WEIGHT_HAMMER,
	Kind.PINEAPPLE: Tuning.WEIGHT_PINEAPPLE,
}
const ITEM_USES: Dictionary[Kind, int] = {
	Kind.BLOWGUN: Tuning.BLOWGUN_USES,
	Kind.MINE: Tuning.MINE_USES,
	Kind.HAMMER: Tuning.HAMMER_USES,
	Kind.PINEAPPLE: Tuning.PINEAPPLE_USES,
}


static func is_item(kind: Kind) -> bool:
	return ITEM_USES.has(kind)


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
