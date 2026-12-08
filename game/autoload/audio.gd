extends Node

const SOUND_DIR := "res://assets/sounds/"
const MUSIC_DIR := "res://assets/music/"
const MAX_VARIANTS := 4
const POOL_SIZE := 20
const DEFAULT_JITTER := 0.06
const MAX_PAN := 0.3
const PAN_STEPS: Array[float] = [-0.3, -0.15, 0.0, 0.15, 0.3]
const CROSSFADE := 0.6
const DUCK_LEVEL := 0.5
const DUCK_IN := 0.15
const DUCK_OUT := 0.6
const MUSIC_BUS := &"Music"
const SFX_BUS := &"SFX"
# Sound: (max voices, min seconds between two starts).
const LIMITS: Dictionary[String, Vector2] = {
	"bomb_place": Vector2(4, 0.03),
	"explosion": Vector2(3, 0.06),
	"brick_break": Vector2(3, 0.05),
	"bomb_kick": Vector2(2, 0.05),
	"bomb_stop": Vector2(2, 0.05),
	"powerup_pickup": Vector2(3, 0.04),
	"item_pickup": Vector2(2, 0.04),
	"powerup_burn": Vector2(2, 0.08),
	"blowgun_puff": Vector2(2, 0.05),
	"dart_hit": Vector2(2, 0.1),
	"mine_bury": Vector2(1, 0.1),
	"hammer_windup": Vector2(2, 0.05),
	"hammer_smash": Vector2(2, 0.05),
	"pineapple_throw": Vector2(2, 0.05),
	"tree_shake": Vector2(2, 0.1),
	"tree_ripe": Vector2(1, 1.0),
	"player_death": Vector2(2, 0.05),
	"countdown_beep": Vector2(1, 0.2),
	"countdown_go": Vector2(1, 0.2),
	"round_win": Vector2(1, 0.5),
	"round_draw": Vector2(1, 0.5),
	"match_win": Vector2(1, 0.5),
	"hurry_up": Vector2(1, 1.0),
	"timer_tick": Vector2(1, 0.3),
	"block_whistle": Vector2(2, 0.08),
	"cannon": Vector2(2, 0.1),
	"cannon_fuse": Vector2(2, 0.5),
	"block_land": Vector2(2, 0.08),
	"ui_click": Vector2(2, 0.04),
	"ui_back": Vector2(2, 0.04),
	"ui_slot": Vector2(2, 0.04),
	"ui_join": Vector2(1, 0.15),
	"ui_leave": Vector2(1, 0.15),
	"ui_error": Vector2(1, 0.2),
}
const DEFAULT_LIMIT := Vector2(2, 0.05)
const BACK_BUTTONS: Array[String] = ["BackButton", "LeaveButton", "QuitButton", "StayButton"]

var _streams: Dictionary[String, Array] = {}
var _last_variant: Dictionary[String, int] = {}
var _pool: Array[AudioStreamPlayer] = []
var _limiter := VoiceLimiter.new(POOL_SIZE)
var _rng := RandomNumberGenerator.new()
var _decks: Array[AudioStreamPlayer] = []
var _deck_tweens: Array[Tween] = [null, null]
var _deck := 0
var _music := ""
var _music_speed := 1.0
var _duck := 1.0
var _duck_tween: Tween
# Headless runs have no mixer: streams started there are never released.
var _silent := DisplayServer.get_name() == "headless"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_make_buses()
	for index: int in POOL_SIZE:
		var player := AudioStreamPlayer.new()
		player.bus = SFX_BUS
		add_child(player)
		_pool.append(player)
	for index: int in 2:
		var deck := AudioStreamPlayer.new()
		deck.bus = MUSIC_BUS
		add_child(deck)
		_decks.append(deck)
	for sound: String in LIMITS:
		_variants(sound)
	Settings.volumes_changed.connect(_apply_volumes)
	_apply_volumes()
	get_tree().node_added.connect(_on_node_added)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_RESUMED:
		AudioServer.set_bus_mute(0, what == NOTIFICATION_APPLICATION_PAUSED)


# Plays a sound by name (variants name_1..name_4 are picked at random). False if skipped or missing.
func play(sound: String, pitch_jitter := DEFAULT_JITTER, pan := 0.0, pitch := 1.0) -> bool:
	var streams := _variants(sound)
	if streams.is_empty() or _pool.is_empty() or _silent:
		return false
	var stream: AudioStream = streams[_pick_variant(sound, streams.size())]
	var final_pitch := maxf(pitch * (1.0 + _rng.randf_range(-pitch_jitter, pitch_jitter)), 0.1)
	var limit: Vector2 = LIMITS.get(sound, DEFAULT_LIMIT)
	var now := Time.get_ticks_msec() / 1000.0
	var slot := _limiter.claim(sound, now, stream.get_length() / final_pitch, int(limit.x), limit.y)
	if slot == VoiceLimiter.SKIP:
		return false
	var player := _pool[slot]
	player.stop()
	player.stream = stream
	player.pitch_scale = final_pitch
	player.bus = pan_bus(pan)
	player.play()
	return true


# Pan for a point at `ratio` (0 left edge .. 1 right edge) of the arena.
func pan_for(ratio: float) -> float:
	return clampf(ratio * 2.0 - 1.0, -1.0, 1.0) * MAX_PAN


func pan_bus(pan: float) -> StringName:
	var best := 0
	for index: int in PAN_STEPS.size():
		if absf(PAN_STEPS[index] - pan) < absf(PAN_STEPS[best] - pan):
			best = index
	return SFX_BUS if PAN_STEPS[best] == 0.0 else StringName("SFX %+.2f" % PAN_STEPS[best])


func variant_paths(dir: String, sound: String) -> PackedStringArray:
	var paths := PackedStringArray()
	var single := "%s%s.wav" % [dir, sound]
	if ResourceLoader.exists(single):
		paths.append(single)
		return paths
	for index: int in range(1, MAX_VARIANTS + 1):
		var path := "%s%s_%d.wav" % [dir, sound, index]
		if ResourceLoader.exists(path):
			paths.append(path)
	return paths


func music_path(track: String) -> String:
	var path := "%s%s.ogg" % [MUSIC_DIR, track]
	return path if ResourceLoader.exists(path) else ""


# Crossfades to a looping track; a missing file just fades the current one out.
func play_music(track: String) -> void:
	if track == _music:
		return
	_music = track
	_fade_deck(_deck, 0.0)
	var path := music_path(track)
	if path.is_empty() or _silent:
		return
	var stream := load(path) as AudioStream
	if stream == null:
		return
	_deck = 1 - _deck
	var deck := _decks[_deck]
	deck.stream = stream
	deck.pitch_scale = _music_speed
	deck.volume_linear = 0.0
	deck.play()
	_fade_deck(_deck, 1.0)


func stop_music() -> void:
	_music = ""
	_fade_deck(_deck, 0.0)


func set_music_speed(speed: float) -> void:
	_music_speed = speed
	for deck: AudioStreamPlayer in _decks:
		deck.pitch_scale = speed


# Lowers the music to half for `hold` seconds (under a sting).
func duck_music(hold: float) -> void:
	if _duck_tween != null:
		_duck_tween.kill()
	_duck_tween = create_tween()
	_duck_tween.tween_method(_set_duck, _duck, DUCK_LEVEL, DUCK_IN)
	_duck_tween.tween_interval(hold)
	_duck_tween.tween_method(_set_duck, DUCK_LEVEL, 1.0, DUCK_OUT)


func _variants(sound: String) -> Array:
	if _streams.has(sound):
		return _streams[sound]
	var streams: Array[AudioStream] = []
	for path: String in variant_paths(SOUND_DIR, sound):
		var stream := load(path) as AudioStream
		if stream != null:
			streams.append(stream)
	_streams[sound] = streams
	return streams


func _pick_variant(sound: String, count: int) -> int:
	var index := _rng.randi_range(0, count - 1)
	if count > 1 and index == _last_variant.get(sound, -1):
		index = (index + 1) % count
	_last_variant[sound] = index
	return index


func _fade_deck(index: int, target: float) -> void:
	var deck := _decks[index]
	if _deck_tweens[index] != null:
		_deck_tweens[index].kill()
	if not deck.playing:
		return
	var tween := create_tween()
	tween.tween_property(deck, "volume_linear", target, CROSSFADE)
	if target <= 0.0:
		tween.tween_callback(deck.stop)
	_deck_tweens[index] = tween


func _set_duck(value: float) -> void:
	_duck = value
	_apply_volumes()


func _apply_volumes() -> void:
	_set_bus_volume(MUSIC_BUS, Settings.music_volume / 100.0 * _duck)
	_set_bus_volume(SFX_BUS, Settings.sfx_volume / 100.0)


func _set_bus_volume(bus_name: StringName, level: float) -> void:
	var bus := AudioServer.get_bus_index(bus_name)
	AudioServer.set_bus_mute(bus, level <= 0.0)
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(level * level, 0.0001)))


func _make_buses() -> void:
	if AudioServer.get_bus_effect_count(0) == 0:
		var compressor := AudioEffectCompressor.new()
		compressor.threshold = -10.0
		compressor.ratio = 2.5
		compressor.attack_us = 1000.0
		compressor.release_ms = 150.0
		AudioServer.add_bus_effect(0, compressor)
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = -1.0
		AudioServer.add_bus_effect(0, limiter)
	_add_bus(MUSIC_BUS, &"Master")
	_add_bus(SFX_BUS, &"Master")
	for pan: float in PAN_STEPS:
		if pan == 0.0:
			continue
		var bus := _add_bus(pan_bus(pan), SFX_BUS)
		if AudioServer.get_bus_effect_count(bus) == 0:
			var panner := AudioEffectPanner.new()
			panner.pan = pan
			AudioServer.add_bus_effect(bus, panner)


func _add_bus(bus_name: StringName, send: StringName) -> int:
	var bus := AudioServer.get_bus_index(bus_name)
	if bus < 0:
		AudioServer.add_bus()
		bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus, bus_name)
	AudioServer.set_bus_send(bus, send)
	return bus


func _on_node_added(node: Node) -> void:
	var button := node as BaseButton
	if button != null and not button.has_meta(&"ui_sound"):
		button.set_meta(&"ui_sound", true)
		var sound := "ui_back" if BACK_BUTTONS.has(String(button.name)) else "ui_click"
		button.pressed.connect(play.bind(sound, 0.0))
