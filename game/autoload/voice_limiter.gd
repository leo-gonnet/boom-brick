class_name VoiceLimiter
extends RefCounted

const SKIP := -1

var _sounds: Array[String] = []
var _starts: PackedFloat64Array = []
var _ends: PackedFloat64Array = []
var _last_start: Dictionary[String, float] = {}


func _init(slots: int) -> void:
	_sounds.resize(slots)
	_sounds.fill("")
	_starts.resize(slots)
	_starts.fill(-INF)
	_ends.resize(slots)
	_ends.fill(-INF)


# Returns the slot to play on (a busy one is stolen), or SKIP.
func claim(sound: String, now: float, length: float, max_voices: int, min_interval: float) -> int:
	if _last_start.has(sound) and now - _last_start[sound] < min_interval:
		return SKIP
	var slot := _pick_slot(sound, now, max_voices)
	_sounds[slot] = sound
	_starts[slot] = now
	_ends[slot] = now + length
	_last_start[sound] = now
	return slot


func active(sound: String, now: float) -> int:
	var count := 0
	for slot: int in _sounds.size():
		if _sounds[slot] == sound and _ends[slot] > now:
			count += 1
	return count


func _pick_slot(sound: String, now: float, max_voices: int) -> int:
	var oldest_same := -1
	var free := -1
	var oldest := 0
	for slot: int in _sounds.size():
		var playing := _ends[slot] > now
		if playing and _sounds[slot] == sound and (oldest_same < 0 or _starts[slot] < _starts[oldest_same]):
			oldest_same = slot
		if not playing and free < 0:
			free = slot
		if _starts[slot] < _starts[oldest]:
			oldest = slot
	if oldest_same >= 0 and active(sound, now) >= max_voices:
		return oldest_same
	return free if free >= 0 else oldest
