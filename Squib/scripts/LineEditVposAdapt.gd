extends LineEdit

var screen_height = ProjectSettings.get_setting("display/window/size/height")
var actual_resolution = OS.get_window_size()
var menu_global_position: Vector2
var global_position: Vector2
var height_difference

export var node_to_move_path: NodePath
var node_to_move

var ratio

func _ready():
	#If not on phone
	if not OS.has_virtual_keyboard():
		set_process(false)
		return
	
	#Set variables and connect
	node_to_move = get_node(node_to_move_path)
	menu_global_position = node_to_move.get_global_position()
	global_position = get_global_position()
	ratio = screen_height / actual_resolution.y
	
	connect("focus_exited", self, "reset_menu_position")
	connect("focus_entered", self, "set_process", [true])

func _process(_delta):
	#if has foucs
	if has_focus():
		#Calculated where to be placed
		height_difference = global_position.y - min(global_position.y, screen_height - get_size().y - (OS.get_virtual_keyboard_height() * ratio))
		
		#Set position
		node_to_move.set_global_position(Vector2(menu_global_position.x, menu_global_position.y - height_difference))
	
	else:
		global_position = get_global_position()

func reset_menu_position():
	node_to_move.set_global_position(menu_global_position)
	set_process(false)
