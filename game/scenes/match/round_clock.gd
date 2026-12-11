class_name RoundClock
extends RefCounted
## Round time on the wall clock, aligned to the host's: lost frames (a stall, the app paused) do not
## shift the closing. In a showdown it also speeds up the game through Engine.time_scale.

var showdown := false

## Tests only (--sim-clock, single player): the clock counts physics steps, not the wall clock,
## so a run with --fixed-fps goes as fast as the CPU allows.
var _sim_clock := false
var _sim_time := 0.0
var _base_time_scale := Engine.time_scale
var _go_ms := 0.0
var _host_go_ms := 0.0
var _showdown_at := 0.0
## Wall clock (ms) when the showdown started, aligned to the host's; `_showdown_real` counts the
## same real seconds in physics steps for --sim-clock.
var _showdown_ms := 0.0
var _showdown_real := 0.0


func _init(sim_clock: bool) -> void:
	_sim_clock = sim_clock


func start(host_go_ms: float, now_ms: float) -> void:
	_host_go_ms = host_go_ms
	_go_ms = now_ms
	_sim_time = 0.0


func step(delta: float) -> void:
	_sim_time += delta
	if showdown:
		_showdown_real += delta / Engine.time_scale


## host_offset: how far this phone's clock runs ahead of the host's, in ms (INF: unknown, or the host).
func now(now_ms: float, host_offset: float) -> float:
	if showdown:
		var elapsed := _showdown_real if _sim_clock else (now_ms - _showdown_ms) / 1000.0
		Engine.time_scale = _base_time_scale * SuddenDeath.showdown_speed(elapsed)
		if not _sim_clock:
			return _showdown_at + _base_time_scale * SuddenDeath.showdown_time(elapsed)
	if _sim_clock:
		return _sim_time
	if host_offset != INF:
		_go_ms = minf(_go_ms, _host_go_ms + host_offset)
	return maxf((now_ms - _go_ms) / 1000.0 * Engine.time_scale, 0.0)


## switch_ms: when the switch happened on this phone's clock; host_ms: on the host's clock.
func set_showdown(on: bool, round_time: float, switch_ms: float, host_ms: float, now_ms: float) -> void:
	if on:
		_showdown_at = round_time
		_showdown_ms = switch_ms
		_showdown_real = (now_ms - switch_ms) / 1000.0
	else:
		_go_ms = switch_ms - round_time * 1000.0 / _base_time_scale
		_host_go_ms = host_ms - round_time * 1000.0 / _base_time_scale
	showdown = on
	Engine.time_scale = _base_time_scale


func end_showdown() -> void:
	if showdown:
		showdown = false
		Engine.time_scale = _base_time_scale


## The round clock skips a pause. host_paused_ms: the host's own count of it, which only moves the
## host's clock (it can stop while the phone sleeps).
func skip_pause(paused_ms: int, host_paused_ms: int = paused_ms) -> void:
	_go_ms += paused_ms
	_host_go_ms += host_paused_ms
	_showdown_ms += paused_ms
