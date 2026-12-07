extends "res://tests/test_case.gd"

const AudioScript := preload("res://autoload/audio.gd")


func test_free_slots_first() -> void:
	var limiter := VoiceLimiter.new(3)
	check_eq(limiter.claim("a", 0.0, 1.0, 4, 0.0), 0, "first slot")
	check_eq(limiter.claim("b", 0.0, 1.0, 4, 0.0), 1, "next free slot")
	check_eq(limiter.claim("c", 2.0, 1.0, 4, 0.0), 0, "finished slot is free again")


func test_max_voices_steal_oldest_of_same_sound() -> void:
	var limiter := VoiceLimiter.new(8)
	limiter.claim("boom", 0.0, 1.0, 2, 0.0)
	limiter.claim("other", 0.05, 1.0, 2, 0.0)
	limiter.claim("boom", 0.1, 1.0, 2, 0.0)
	check_eq(limiter.active("boom", 0.2), 2, "two booms playing")
	check_eq(limiter.claim("boom", 0.2, 1.0, 2, 0.0), 0, "third boom steals the oldest boom")
	check_eq(limiter.active("boom", 0.3), 2, "still two booms")
	check_eq(limiter.active("other", 0.3), 1, "other sound untouched")


func test_min_interval_merges_same_frame() -> void:
	var limiter := VoiceLimiter.new(8)
	check(limiter.claim("boom", 1.0, 1.0, 3, 0.06) != VoiceLimiter.SKIP, "first plays")
	check_eq(limiter.claim("boom", 1.0, 1.0, 3, 0.06), VoiceLimiter.SKIP, "same instant merged")
	check_eq(limiter.claim("boom", 1.03, 1.0, 3, 0.06), VoiceLimiter.SKIP, "within interval merged")
	check(limiter.claim("click", 1.0, 0.1, 3, 0.06) != VoiceLimiter.SKIP, "other sound not merged")
	check(limiter.claim("boom", 1.1, 1.0, 3, 0.06) != VoiceLimiter.SKIP, "after interval plays")


func test_full_pool_steals_oldest() -> void:
	var limiter := VoiceLimiter.new(2)
	limiter.claim("a", 0.0, 5.0, 4, 0.0)
	limiter.claim("b", 0.1, 5.0, 4, 0.0)
	check_eq(limiter.claim("c", 0.2, 5.0, 4, 0.0), 0, "oldest voice stolen")


func test_missing_files_are_skipped() -> void:
	var audio := AudioScript.new()
	check(audio.variant_paths(AudioScript.SOUND_DIR, "no_such_sound").is_empty(), "no paths for missing sound")
	check_eq(audio.music_path("no_such_track"), "", "missing music track")
	check(not audio.play("no_such_sound"), "missing sound does not play")
	audio.free()


func test_variants_found() -> void:
	var audio := AudioScript.new()
	check_eq(audio.variant_paths(AudioScript.SOUND_DIR, "explosion").size(), 3, "three explosions")
	check_eq(audio.variant_paths(AudioScript.SOUND_DIR, "bomb_place").size(), 1, "single file")
	for sound: String in AudioScript.LIMITS:
		check(not audio.variant_paths(AudioScript.SOUND_DIR, sound).is_empty(), "file for %s" % sound)
	audio.free()


func test_pan() -> void:
	var audio := AudioScript.new()
	check_near(audio.pan_for(0.0), -0.3, "left edge")
	check_near(audio.pan_for(0.5), 0.0, "centre")
	check_near(audio.pan_for(1.0), 0.3, "right edge")
	check_eq(audio.pan_bus(0.0), &"SFX", "centre bus")
	check_eq(audio.pan_bus(-0.28), &"SFX -0.30", "left bus")
	check_eq(audio.pan_bus(0.1), &"SFX +0.15", "right bus")
	audio.free()
