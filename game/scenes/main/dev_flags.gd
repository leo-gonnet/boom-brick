class_name DevFlags
extends RefCounted


static func get_value(flag: String, default: String = "") -> String:
	for arg: String in OS.get_cmdline_user_args():
		if arg == "--" + flag:
			return "true"
		if arg.begins_with("--" + flag + "="):
			return arg.get_slice("=", 1)
	return default


static func has(flag: String) -> bool:
	return not get_value(flag).is_empty()
