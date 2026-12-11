extends "res://tests/test_case.gd"


func test_counts_wall_seconds_since_go() -> void:
	var clock := RoundClock.new(false)
	clock.start(0.0, 1000.0)
	check_near(clock.now(1000.0, INF), 0.0, "zero at go")
	check_near(clock.now(3500.0, INF), 2.5, "wall seconds after go")
	check_near(clock.now(500.0, INF), 0.0, "never negative")


func test_follows_the_host_clock_when_behind() -> void:
	var clock := RoundClock.new(false)
	clock.start(1000.0, 1500.0)
	check_near(clock.now(3400.0, 400.0), 2.0, "go moved to the host's go plus the offset")
	check_near(clock.now(3400.0, 900.0), 2.0, "a later host go never moves it back")


func test_skips_a_pause() -> void:
	var clock := RoundClock.new(false)
	clock.start(0.0, 0.0)
	clock.skip_pause(500)
	check_near(clock.now(2500.0, INF), 2.0, "the pause does not count")


func test_showdown_speeds_up_then_hands_back() -> void:
	var base := Engine.time_scale
	var clock := RoundClock.new(false)
	clock.start(0.0, 0.0)
	clock.set_showdown(true, 10.0, 10000.0, 10000.0, 10000.0)
	check(clock.showdown, "showdown on")
	check_near(clock.now(10000.0, INF), 10.0, "starts at the switch time")
	var elapsed := Tuning.SHOWDOWN_RAMP + 1.0
	check_near(clock.now(10000.0 + elapsed * 1000.0, INF), 10.0 + SuddenDeath.showdown_time(elapsed),
			"game time runs faster")
	check_near(Engine.time_scale, base * Tuning.SHOWDOWN_SPEED, "game sped up")
	clock.set_showdown(false, 20.0, 30000.0, 30000.0, 30000.0)
	check(not clock.showdown, "showdown off")
	check_near(Engine.time_scale, base, "normal speed again")
	check_near(clock.now(31000.0, INF), 21.0, "goes on from the switch time")
	Engine.time_scale = base


func test_end_showdown_restores_speed() -> void:
	var base := Engine.time_scale
	var clock := RoundClock.new(false)
	clock.set_showdown(true, 0.0, 0.0, 0.0, 0.0)
	clock.now(float(Tuning.SHOWDOWN_RAMP) * 1000.0, INF)
	clock.end_showdown()
	check(not clock.showdown, "showdown off")
	check_near(Engine.time_scale, base, "normal speed again")
	Engine.time_scale = base


func test_sim_clock_counts_steps() -> void:
	var clock := RoundClock.new(true)
	clock.start(0.0, 0.0)
	clock.step(0.5)
	clock.step(0.25)
	check_near(clock.now(99999.0, INF), 0.75, "physics steps, not the wall clock")
