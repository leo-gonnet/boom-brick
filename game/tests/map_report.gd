extends SceneTree
## What the maps look like, one table per theme. Run: godot --headless -s tests/map_report.gd -- [--maps=1000] [--show=N]
## Seeds are 0 to maps - 1. --show also prints the first N maps of each theme.

const MapMetrics := preload("res://tests/map_metrics.gd")
const DEFAULT_MAPS := 1000
const GLYPHS: Dictionary[ArenaGrid.Cell, String] = {
	ArenaGrid.Cell.FLOOR: ".",
	ArenaGrid.Cell.WALL: "#",
	ArenaGrid.Cell.BRICK: "b",
	ArenaGrid.Cell.ROCK: "R",
	ArenaGrid.Cell.TREE: "T",
	ArenaGrid.Cell.TREE_EMPTY: "t",
	ArenaGrid.Cell.STONE: "O",
	ArenaGrid.Cell.SEA: "S",
}

var _samples: Dictionary[String, PackedFloat64Array] = {}


func _initialize() -> void:
	var maps := DEFAULT_MAPS
	var shown := 0
	for argument: String in OS.get_cmdline_user_args():
		var value := argument.get_slice("=", 1).to_int()
		match argument.get_slice("=", 0).trim_prefix("--"):
			"maps":
				maps = maxi(value, 1)
			"show":
				shown = value
	for kind: MapGen.Kind in MapGen.Kind.values():
		_report(kind, maps, shown)
	quit()


func _report(kind: MapGen.Kind, maps: int, shown: int) -> void:
	_samples.clear()
	var rock_layouts: Dictionary[String, bool] = {}
	var tree_counts := PackedInt32Array([0, 0, 0])
	var previous := PackedByteArray()
	print("\n%s: %d maps" % [MapGen.NAMES[kind].to_upper(), maps])
	for map_seed: int in maps:
		var rng := RandomNumberGenerator.new()
		rng.seed = map_seed
		var start := Time.get_ticks_usec()
		var grid := MapGen.generate(kind, rng)
		_add("generate_ms", (Time.get_ticks_usec() - start) / 1000.0)
		if map_seed < shown:
			print("seed %d\n%s" % [map_seed, _drawing(grid)])
		_measure(grid)
		var cells := MapQuality.cells_of(grid)
		if not previous.is_empty():
			_add("variety", MapMetrics.difference(previous, cells))
		previous = cells
		rock_layouts[_rock_key(cells)] = true
		tree_counts[cells.count(ArenaGrid.Cell.TREE)] += 1
	print("%-18s %8s %8s %8s %8s %8s %8s %6s" % ["metric", "mean", "p5", "p50", "p95", "min", "max", "CV"])
	for metric: String in _samples:
		_print_row(metric, _samples[metric])
	print("distinct rock layouts: %d of %d" % [rock_layouts.size(), maps])
	print("maps with 0, 1, 2 trees: %s" % ", ".join(Array(tree_counts).map(func(count: int) -> String:
		return "%.1f %%" % (100.0 * count / maps))))


func _measure(grid: ArenaGrid) -> void:
	var cells := MapQuality.cells_of(grid)
	_add("bricks", cells.count(ArenaGrid.Cell.BRICK))
	_add("rocks", cells.count(ArenaGrid.Cell.ROCK))
	_add("open_squares", MapQuality.open_squares(cells))
	_add("corridor_share", MapMetrics.corridor_share(cells))
	_add("nook_cells", MapMetrics.nook_cells(cells))
	_add("first_meeting_s", Array(MapQuality.contact_seconds(cells)).min())
	_add("worst_escape", MapMetrics.worst_escape(cells))
	_add("deadly_starts", MapMetrics.deadly_starts(cells))
	_add("final_open", MapMetrics.final_open(grid))


func _add(metric: String, value: float) -> void:
	if not _samples.has(metric):
		_samples[metric] = PackedFloat64Array()
	_samples[metric].append(value)


func _print_row(metric: String, samples: PackedFloat64Array) -> void:
	var sorted := samples.duplicate()
	sorted.sort()
	var mean := _mean(sorted)
	var squares := 0.0
	for value: float in sorted:
		squares += (value - mean) * (value - mean)
	var deviation := sqrt(squares / sorted.size())
	print("%-18s %8.2f %8.2f %8.2f %8.2f %8.2f %8.2f %6.2f" % [metric, mean, _percentile(sorted, 0.05),
			_percentile(sorted, 0.5), _percentile(sorted, 0.95), sorted[0], sorted[-1],
			deviation / mean if mean != 0.0 else 0.0])


func _percentile(sorted: PackedFloat64Array, share: float) -> float:
	return sorted[roundi(share * (sorted.size() - 1))]


func _mean(values: PackedFloat64Array) -> float:
	var total := 0.0
	for value: float in values:
		total += value
	return total / values.size()


func _rock_key(cells: PackedByteArray) -> String:
	var key := ""
	for cell: int in cells.size():
		if cells[cell] == ArenaGrid.Cell.ROCK:
			key += "%d " % cell
	return key


func _drawing(grid: ArenaGrid) -> String:
	var spawns := ArenaGrid.spawn_cells()
	var text := ""
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			var cell := Vector2i(x, y)
			if spawns.has(cell):
				text += str(spawns.find(cell) + 1)
			elif grid.is_water(cell):
				text += "~"
			elif grid.is_ice(cell):
				text += "*"
			else:
				text += GLYPHS[grid.get_cell(cell)]
		text += "\n"
	return text
