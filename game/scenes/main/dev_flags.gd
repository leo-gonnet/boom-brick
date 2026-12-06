class_name DevFlags
extends RefCounted
## Dev-only command-line flags, passed after "--" (e.g. `godot --path game -- --auto-host`).
##
## --name=NAME          use NAME for this run (not saved)
## --auto-host          host a game at start-up
## --auto-join=IP       join IP at start-up
## --auto-discover      open the Join screen and join the first game found
## --auto-start=N       host: start the match as soon as N humans are in the lobby
## --no-bots            host: every free lobby slot starts on "none" instead of a bot
## --leave-after=SECONDS leave the session SECONDS after start-up
## --quit-after-results quit 1 s after the Results screen shows
## --fake-version=X     announce version X (to test the version check)
## --bot                the local player plays by itself (driven by a BotBrain)
## --target-score=N     host: points needed to win the match (default 3)
## --touch              show the touch controls (the mouse acts as a finger)
## --fast-rounds        shorter countdown, banners and scoreboard (smoke tests)
## --safe-inset=PX      pretend a notch hides PX design pixels on the left
## --screenshot=SECONDS:PATH  save a PNG of the screen after SECONDS, then quit
## --map=NAME          host: play every round on this map (jungle, river)
## --give-item=KIND     host: every player starts each round holding KIND (banana, mine, hammer)


## Value of --[param flag]=VALUE, or [param default] when absent.
## A flag given without a value returns "true".
static func get_value(flag: String, default: String = "") -> String:
	for arg: String in OS.get_cmdline_user_args():
		if arg == "--" + flag:
			return "true"
		if arg.begins_with("--" + flag + "="):
			return arg.get_slice("=", 1)
	return default


static func has(flag: String) -> bool:
	return not get_value(flag).is_empty()
