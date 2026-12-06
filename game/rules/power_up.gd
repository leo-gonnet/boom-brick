class_name PowerUp
extends RefCounted
## Power-up kinds and the drop roll done by the host when a brick breaks.

enum Kind { NONE = -1, BOMB, FLAME, SPEED }

const DROP_CHANCE := Tuning.POWER_UP_DROP_CHANCE


## Rolls a drop for one destroyed brick: [constant Kind.NONE] or a random kind.
static func roll(rng: RandomNumberGenerator, chance := DROP_CHANCE) -> Kind:
	if rng.randf() >= chance:
		return Kind.NONE
	return rng.randi_range(Kind.BOMB, Kind.SPEED) as Kind
