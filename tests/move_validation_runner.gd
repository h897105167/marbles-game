extends Node


# 自动验证入口会实例化 GameScene，并直接调用关键函数检查移动逻辑。
const GAME_SCENE: PackedScene = preload("res://scenes/game_scene.tscn")

# 六边形的六个方向，用于生成拖拽移动路径。
const HEX_DIRECTIONS: Array[Vector2i] = [
	Vector2i(1, 0),
	Vector2i(-1, 0),
	Vector2i(0, 1),
	Vector2i(0, -1),
	Vector2i(1, -1),
	Vector2i(-1, 1)
]


# 测试场景启动后运行所有检查；失败时以非 0 退出码结束 Godot。
func _ready() -> void:
	var failures: Array[String] = []
	var game: Node = GAME_SCENE.instantiate()
	add_child(game)

	await get_tree().process_frame
	await get_tree().process_frame

	await _run_move_tests(game, failures)

	if failures.is_empty():
		print("MOVE_VALIDATION_PASS: click move, drag path, selected-unit highlight, action submenu, and right-click cancel checks passed.")
		get_tree().quit(0)
		return

	for failure in failures:
		printerr("MOVE_VALIDATION_FAIL: %s" % failure)
	get_tree().quit(1)


# 覆盖移动范围、点击移动、拖拽路径、二级菜单和右键取消。
func _run_move_tests(game: Node, failures: Array[String]) -> void:
	var hero: Object = game.call("_get_unit_by_id", "hero") as Object
	var archer: Object = game.call("_get_unit_by_id", "archer") as Object
	_assert(hero != null, "Hero unit was not found.", failures)
	_assert(archer != null, "Archer unit was not found.", failures)
	if hero == null or archer == null:
		return

	game.call("_on_unit_clicked", "archer")
	var archer_preview_tiles: Dictionary = game.get("reachable_tiles")
	var archer_preview_expected: Dictionary = game.call("_compute_reachable_tiles", archer, int(archer.get("ap_max")))
	_assert(_dictionaries_match(archer_preview_expected, archer_preview_tiles), "Selecting archer did not show only archer's reachable range.", failures)

	game.call("_on_unit_clicked", "hero")
	game.call("_start_turn", hero)
	game.call("_on_move_pressed")
	_assert(_is_move_panel_visible(game), "Move did not open the move submenu panel.", failures)
	await _right_click_cancel(game)
	_assert(not _is_move_panel_visible(game), "Right-click did not close the move submenu panel.", failures)
	game.call("_on_move_pressed")

	var hero_ap: int = int(hero.get("ap"))
	var hero_tiles: Dictionary = game.call("_compute_reachable_tiles", hero, hero_ap)
	var shown_tiles: Dictionary = game.get("reachable_tiles")
	_assert(_dictionaries_match(hero_tiles, shown_tiles), "Move mode reachable tiles do not match the active hero's range.", failures)

	var archer_ap: int = int(archer.get("ap"))
	var archer_tiles: Dictionary = game.call("_compute_reachable_tiles", archer, archer_ap)
	var archer_only_key: String = _find_exclusive_key(archer_tiles, hero_tiles)
	_assert(archer_only_key != "", "Could not find a tile unique to archer movement for comparison.", failures)
	if archer_only_key != "":
		_assert(not shown_tiles.has(archer_only_key), "Reachable area incorrectly includes another ally's movement tile %s." % archer_only_key, failures)

	var hero_start_key: String = _tile_key_from_object(hero)
	var click_target_key: String = _find_click_target_key(hero_tiles, hero_start_key)
	_assert(click_target_key != "", "Could not find a clickable move target for hero.", failures)
	if click_target_key != "":
		var click_target: Vector2i = _parse_tile_key(click_target_key)
		var click_screen_position: Vector2 = _screen_position_for_tile(game, click_target)
		game.call("_handle_world_click", click_screen_position, true)

		var click_preview: Array = (game.get("preview_path") as Array).duplicate()
		_assert(click_preview.size() > 1, "Clicking a reachable ground tile did not create a move preview path.", failures)
		if click_preview.size() > 1:
			var click_last: Vector2i = click_preview[click_preview.size() - 1]
			_assert(click_last == click_target, "Click move preview ended on %s instead of %s." % [str(click_last), str(click_target)], failures)

			var ap_before_click_move: int = int(hero.get("ap"))
			game.call("_on_confirm_move_pressed")
			await get_tree().create_timer(1.0).timeout

			var hero_position_after_click: Vector2i = Vector2i(int(hero.get("q")), int(hero.get("r")))
			_assert(hero_position_after_click == click_target, "Hero did not arrive at the clicked target tile.", failures)
			_assert(int(hero.get("ap")) == ap_before_click_move - (click_preview.size() - 1), "AP after click move did not match preview cost.", failures)

	game.call("_start_turn", archer)
	game.call("_on_move_pressed")
	game.call("_begin_move_drag")

	var drag_path: Array[Vector2i] = _build_drag_path(game, archer)
	_assert(drag_path.size() >= 3, "Could not build a two-step drag path for archer.", failures)
	if drag_path.size() >= 3:
		for step_index in range(1, drag_path.size()):
			var drag_screen_position: Vector2 = _screen_position_for_tile(game, drag_path[step_index])
			game.call("_update_drag_path", drag_screen_position)

		var drag_preview: Array = game.get("preview_path")
		_assert(drag_preview.size() == drag_path.size(), "Drag preview length %d did not match expected %d." % [drag_preview.size(), drag_path.size()], failures)
		if drag_preview.size() == drag_path.size():
			for step_index in range(drag_path.size()):
				var expected_step: Vector2i = drag_path[step_index]
				var actual_step: Vector2i = drag_preview[step_index]
				_assert(actual_step == expected_step, "Drag preview step %d was %s instead of %s." % [step_index, str(actual_step), str(expected_step)], failures)

		game.call("_on_cancel_move_pressed")

	game.call("_on_skill_pressed")
	_assert(_is_skill_panel_visible(game), "Skill did not open the skill submenu panel.", failures)
	await _right_click_cancel(game)
	_assert(not _is_skill_panel_visible(game), "Right-click did not close the skill submenu panel.", failures)


# 模拟一次右键，用于验证二级菜单能被右键关闭。
func _right_click_cancel(game: Node) -> void:
	await get_tree().create_timer(0.22).timeout
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = true
	game.call("_input", event)


# 检查 Move 二级菜单是否可见。
func _is_move_panel_visible(game: Node) -> bool:
	var move_panel: PanelContainer = game.get("move_panel") as PanelContainer
	return move_panel != null and move_panel.visible


# 检查 Skill 二级菜单是否可见。
func _is_skill_panel_visible(game: Node) -> bool:
	var skill_panel: PanelContainer = game.get("skill_panel") as PanelContainer
	return skill_panel != null and skill_panel.visible


# 为指定单位寻找一条两步可走路径，用来模拟鼠标拖拽路线。
func _build_drag_path(game: Node, unit: Object) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var start: Vector2i = Vector2i(int(unit.get("q")), int(unit.get("r")))
	var reachable: Dictionary = game.get("reachable_tiles")
	result.append(start)

	for direction in HEX_DIRECTIONS:
		var first: Vector2i = start + direction
		var first_key: String = _tile_key(first.x, first.y)
		if not reachable.has(first_key):
			continue
		var first_occupant: Object = game.call("_get_unit_at", first.x, first.y) as Object
		if first_occupant != null:
			continue

		for second_direction in HEX_DIRECTIONS:
			var second: Vector2i = first + second_direction
			var second_key: String = _tile_key(second.x, second.y)
			if second == start:
				continue
			if not reachable.has(second_key):
				continue
			if _hex_distance(first, second) != 1:
				continue
			var second_occupant: Object = game.call("_get_unit_at", second.x, second.y) as Object
			if second_occupant != null:
				continue

			result.append(first)
			result.append(second)
			return result

	return result


# 把指定格子的世界坐标转换为屏幕坐标，模拟玩家点击地图。
func _screen_position_for_tile(game: Node, tile: Vector2i) -> Vector2:
	var world_position: Vector3 = game.call("_hex_to_world", tile.x, tile.y)
	var camera: Camera3D = game.get("camera") as Camera3D
	return camera.unproject_position(world_position)


# 比较两个可达范围字典是否完全一致。
func _dictionaries_match(left: Dictionary, right: Dictionary) -> bool:
	if left.size() != right.size():
		return false
	for key_value in left.keys():
		var key: String = str(key_value)
		if not right.has(key):
			return false
		if int(left[key]) != int(right[key]):
			return false
	return true


# 找一个只属于 primary、不属于 other 的格子，用来检测范围是否串台。
func _find_exclusive_key(primary: Dictionary, other: Dictionary) -> String:
	for key_value in primary.keys():
		var key: String = str(key_value)
		if not other.has(key):
			return key
	return ""


# 从可达范围里挑一个最近的非起点格作为点击移动目标。
func _find_click_target_key(reachable: Dictionary, start_key: String) -> String:
	var best_key: String = ""
	var best_cost: int = 999
	for key_value in reachable.keys():
		var key: String = str(key_value)
		if key == start_key:
			continue
		var cost: int = int(reachable[key])
		if cost <= 0:
			continue
		if cost < best_cost:
			best_cost = cost
			best_key = key
	return best_key


# 把 "q,r" 字符串还原为六边形坐标。
func _parse_tile_key(tile_key: String) -> Vector2i:
	var pieces: PackedStringArray = tile_key.split(",")
	return Vector2i(int(pieces[0]), int(pieces[1]))


# 根据单位当前坐标生成格子 key。
func _tile_key_from_object(unit: Object) -> String:
	return _tile_key(int(unit.get("q")), int(unit.get("r")))


# 统一测试脚本里的格子 key 格式。
func _tile_key(q: int, r: int) -> String:
	return "%d,%d" % [q, r]


# 计算两个六边形坐标之间的距离。
func _hex_distance(a: Vector2i, b: Vector2i) -> int:
	var dq: int = a.x - b.x
	var dr: int = a.y - b.y
	var ds: int = (-a.x - a.y) - (-b.x - b.y)
	return int((abs(dq) + abs(dr) + abs(ds)) / 2)


# 收集失败信息，不立刻退出，方便一次运行看到多个问题。
func _assert(condition: bool, message: String, failures: Array[String]) -> void:
	if not condition:
		failures.append(message)
