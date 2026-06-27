extends Node3D


# 单位运行时状态：逻辑数据和对应的 3D/UI 节点都集中放在这里。
class UnitState:
	extends RefCounted

	var id: String = ""
	var name: String = ""
	var team: String = ""
	var q: int = 0
	var r: int = 0
	var speed: float = 0.0
	var ap_max: int = 0
	var ap: int = 0
	var hp: int = 0
	var can_act: bool = true
	var progress: float = 0.0
	var paused_waiting: bool = false
	var color: Color = Color.WHITE
	var node: Node3D
	var mesh: MeshInstance3D
	var ring: MeshInstance3D
	var area: Area3D
	var label: Label3D
	var icon: Button


# 六边形格子的运行时状态：每个格子由填充层、描边层和点击区域组成。
class TileState:
	extends RefCounted

	var q: int = 0
	var r: int = 0
	var node: Node3D
	var outline_mesh: MeshInstance3D
	var fill_mesh: MeshInstance3D
	var area: Area3D


# 战斗地图、行动条、镜头和移动表现的基础参数。
const BOARD_RADIUS: int = 3
const HEX_SIZE: float = 0.92
const ACTION_BAR_MAX: float = 100.0
const ACTION_BAR_SPEED_SCALE: float = 9.0
const PLAYER_TEAM: String = "player"
const ENEMY_TEAM: String = "enemy"
const CAMERA_OFFSET: Vector3 = Vector3(0.0, 9.5, 8.5)
const CAMERA_NORMAL_RIG_ROTATION: Vector3 = Vector3(0.0, -30.0, 0.0)
const CAMERA_ACTION_OFFSET: Vector3 = Vector3(0.0, 13.0, 0.02)
const CAMERA_ACTION_RIG_ROTATION: Vector3 = CAMERA_NORMAL_RIG_ROTATION
const CAMERA_TWEEN_BASE_DURATION: float = 0.28
const ACTION_MENU_DEBOUNCE_MSEC: int = 180
const MOVE_STEP_BASE_DURATION: float = 0.22

# 棋盘不同状态的颜色：填充层保持暗色，提示主要显示在描边层上。
const TILE_FILL_DEFAULT_COLOR := Color(0.23, 0.26, 0.31, 1.0)
const TILE_OUTLINE_DEFAULT_COLOR := Color(0.14, 0.16, 0.2, 1.0)
const TILE_REACHABLE_COLOR := Color(0.26, 0.52, 0.9, 1.0)
const TILE_TARGET_COLOR := Color(0.84, 0.3, 0.34, 1.0)
const TILE_ACTIVE_COLOR := Color(0.95, 0.8, 0.32, 1.0)
const TILE_PATH_COLOR := Color(0.25, 0.8, 0.45, 1.0)

# 场景节点引用：Godot 在 _ready 前后把这些路径绑定到变量。
@onready var camera_rig: Node3D = $CameraRig
@onready var camera: Camera3D = $CameraRig/Camera3D
@onready var board_root: Node3D = $BoardRoot
@onready var units_root: Node3D = $UnitsRoot
@onready var path_preview_root: Node3D = $PathPreviewRoot
@onready var ui_root: Control = $CanvasLayer/UI
@onready var action_bar_track: Control = $CanvasLayer/UI/TopPanel/ActionBarPanel/ActionBarTrack
@onready var speed_slider: HSlider = $CanvasLayer/UI/TopPanel/SpeedPanel/HBoxContainer/SpeedSlider
@onready var speed_label: Label = $CanvasLayer/UI/TopPanel/SpeedPanel/HBoxContainer/SpeedValueLabel
@onready var turn_label: Label = $CanvasLayer/UI/SidePanel/VBoxContainer/TurnLabel
@onready var unit_label: Label = $CanvasLayer/UI/SidePanel/VBoxContainer/UnitLabel
@onready var ap_label: Label = $CanvasLayer/UI/SidePanel/VBoxContainer/APLabel
@onready var info_label: RichTextLabel = $CanvasLayer/UI/SidePanel/VBoxContainer/InfoLabel
@onready var move_button: Button = $CanvasLayer/UI/BottomPanel/HBoxContainer/CommandPanel/VBoxContainer/MoveButton
@onready var skill_button: Button = $CanvasLayer/UI/BottomPanel/HBoxContainer/CommandPanel/VBoxContainer/SkillButton
@onready var pause_button: Button = $CanvasLayer/UI/BottomPanel/HBoxContainer/CommandPanel/VBoxContainer/PauseButton
@onready var end_turn_button: Button = $CanvasLayer/UI/BottomPanel/HBoxContainer/CommandPanel/VBoxContainer/EndTurnButton
@onready var move_panel: PanelContainer = $CanvasLayer/UI/BottomPanel/HBoxContainer/MovePanel
@onready var confirm_move_button: Button = $CanvasLayer/UI/BottomPanel/HBoxContainer/MovePanel/VBoxContainer/ConfirmMoveButton
@onready var cancel_move_button: Button = $CanvasLayer/UI/BottomPanel/HBoxContainer/MovePanel/VBoxContainer/CancelMoveButton
@onready var skill_panel: PanelContainer = $CanvasLayer/UI/BottomPanel/HBoxContainer/SkillPanel
@onready var strike_button: Button = $CanvasLayer/UI/BottomPanel/HBoxContainer/SkillPanel/VBoxContainer/StrikeButton
@onready var cancel_skill_button: Button = $CanvasLayer/UI/BottomPanel/HBoxContainer/SkillPanel/VBoxContainer/CancelSkillButton
@onready var message_label: Label = $CanvasLayer/UI/BottomPanel/HBoxContainer/MessagePanel/MessageLabel
@onready var banner_label: Label = $CanvasLayer/UI/BannerLabel

# 战斗运行时数据：保存棋盘、单位、当前行动、预览路径和动画状态。
var tiles: Dictionary = {}
var units: Array[UnitState] = []
var active_unit: UnitState
var selected_unit: UnitState
var selected_action: String = ""
var reachable_tiles: Dictionary = {}
var battle_over: bool = false
var battle_speed: float = 1.0
var preview_path: Array[Vector2i] = []
var dragging_move_path: bool = false
var is_unit_animating: bool = false
var action_menu_opened_msec: int = 0
var camera_tween: Tween


# 场景启动入口：连接 UI、生成棋盘和单位，并刷新初始显示。
func _ready() -> void:
	_connect_ui()
	_configure_ui_mouse_filters()
	_setup_camera()
	_build_board()
	_spawn_units()
	_hide_action_ui()
	_hide_move_confirm_buttons()
	_update_speed_label()
	_update_info_panel()
	_update_selection_visuals()
	_refresh_board_highlights()
	message_label.text = "Select a player unit on the board. Move shows reachable hexes and lets you confirm a path."


# 全屏 UI 默认会吞掉鼠标事件；这里让地图点击可以继续进入 3D 输入逻辑。
func _configure_ui_mouse_filters() -> void:
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	action_bar_track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	message_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_label.mouse_filter = Control.MOUSE_FILTER_IGNORE


# 每帧推进行动条；有单位正在行动或移动动画播放时暂停推进。
func _process(delta: float) -> void:
	if battle_over:
		return

	if active_unit == null and not is_unit_animating:
		_advance_action_bar(delta * battle_speed)

	_update_action_bar_icons()


# 右键退出二级菜单需要优先处理，即使鼠标正停在 UI 面板上也能生效。
func _input(event: InputEvent) -> void:
	if battle_over:
		return
	if not (event is InputEventMouseButton):
		return

	var mouse_button_event: InputEventMouseButton = event
	if mouse_button_event.button_index == MOUSE_BUTTON_RIGHT and mouse_button_event.pressed and _is_action_submenu_open():
		_cancel_action_submenu_from_right_click()
		get_viewport().set_input_as_handled()


# 未被 UI 消费的鼠标事件会落到这里，用于地图点击和拖拽路径。
func _unhandled_input(event: InputEvent) -> void:
	if battle_over:
		return

	if event is InputEventMouseMotion and dragging_move_path and selected_action == "move":
		_update_drag_path(event.position)
	elif event is InputEventMouseButton:
		var mouse_button_event: InputEventMouseButton = event
		if mouse_button_event.button_index == MOUSE_BUTTON_RIGHT and mouse_button_event.pressed:
			_cancel_action_submenu_from_right_click()
		elif mouse_button_event.button_index == MOUSE_BUTTON_LEFT and mouse_button_event.pressed:
			_handle_world_click(mouse_button_event.position, true)
		elif mouse_button_event.button_index == MOUSE_BUTTON_LEFT:
			dragging_move_path = false


# 统一绑定按钮事件，避免在场景文件里手动接信号。
func _connect_ui() -> void:
	move_button.pressed.connect(_on_move_pressed)
	confirm_move_button.pressed.connect(_on_confirm_move_pressed)
	cancel_move_button.pressed.connect(_on_cancel_move_pressed)
	skill_button.pressed.connect(_on_skill_pressed)
	pause_button.pressed.connect(_on_pause_pressed)
	end_turn_button.pressed.connect(_on_end_turn_pressed)
	strike_button.pressed.connect(_on_strike_pressed)
	cancel_skill_button.pressed.connect(_on_cancel_skill_pressed)
	speed_slider.value_changed.connect(_on_speed_slider_changed)


# 初始斜视角，之后进入 Move/Skill 二级菜单时会切到垂直俯视并保留 Y 轴朝向。
func _setup_camera() -> void:
	camera_rig.rotation_degrees = CAMERA_NORMAL_RIG_ROTATION
	camera.position = CAMERA_OFFSET
	camera.look_at(Vector3.ZERO, Vector3.UP)


# 生成半径为 BOARD_RADIUS 的六边形棋盘，并给每格添加独立的碰撞拾取区域。
func _build_board() -> void:
	for q in range(-BOARD_RADIUS, BOARD_RADIUS + 1):
		for r in range(-BOARD_RADIUS, BOARD_RADIUS + 1):
			var s: int = -q - r
			if abs(s) > BOARD_RADIUS:
				continue

			# 一个格子分成外描边和内填充，移动提示只改描边色，不遮挡地面。
			var tile := TileState.new()
			tile.q = q
			tile.r = r
			tile.node = Node3D.new()
			tile.node.position = _hex_to_world(q, r)
			tile.node.name = "Tile_%d_%d" % [q, r]

			var outline_mesh := MeshInstance3D.new()
			var outline_geometry := CylinderMesh.new()
			outline_geometry.top_radius = HEX_SIZE
			outline_geometry.bottom_radius = HEX_SIZE
			outline_geometry.height = 0.14
			outline_geometry.radial_segments = 6
			outline_mesh.mesh = outline_geometry
			outline_mesh.rotation_degrees = Vector3(0.0, 30.0, 0.0)
			outline_mesh.material_override = _make_tile_material(TILE_OUTLINE_DEFAULT_COLOR)
			tile.node.add_child(outline_mesh)
			tile.outline_mesh = outline_mesh

			var fill_mesh := MeshInstance3D.new()
			var fill_geometry := CylinderMesh.new()
			fill_geometry.top_radius = HEX_SIZE * 0.82
			fill_geometry.bottom_radius = HEX_SIZE * 0.82
			fill_geometry.height = 0.15
			fill_geometry.radial_segments = 6
			fill_mesh.mesh = fill_geometry
			fill_mesh.rotation_degrees = Vector3(0.0, 30.0, 0.0)
			fill_mesh.position.y = 0.005
			fill_mesh.material_override = _make_tile_material(TILE_FILL_DEFAULT_COLOR)
			tile.node.add_child(fill_mesh)
			tile.fill_mesh = fill_mesh

			var area := Area3D.new()
			area.input_ray_pickable = true
			area.set_meta("kind", "tile")
			area.set_meta("tile_key", _tile_key(q, r))
			var collision := CollisionShape3D.new()
			var shape := CylinderShape3D.new()
			shape.radius = HEX_SIZE * 0.95
			shape.height = 0.3
			collision.shape = shape
			area.add_child(collision)
			tile.node.add_child(area)
			tile.area = area

			board_root.add_child(tile.node)
			tiles[_tile_key(q, r)] = tile


# 创建双方单位，同时生成 3D 模型、选择环、名称标签和行动条头像。
func _spawn_units() -> void:
	var definitions: Array[Dictionary] = [
		{"id": "hero", "name": "Vanguard", "team": PLAYER_TEAM, "q": -2, "r": 1, "speed": 22.0, "ap": 3, "hp": 3, "color": Color("#4DB6FF"), "icon": "V"},
		{"id": "archer", "name": "Scout", "team": PLAYER_TEAM, "q": -1, "r": 2, "speed": 26.0, "ap": 4, "hp": 2, "color": Color("#7CFF9B"), "icon": "S"},
		{"id": "enemy_1", "name": "Raider", "team": ENEMY_TEAM, "q": 2, "r": -1, "speed": 18.0, "ap": 3, "hp": 2, "color": Color("#FF7A59"), "icon": "R"},
		{"id": "enemy_2", "name": "Warden", "team": ENEMY_TEAM, "q": 1, "r": -2, "speed": 16.0, "ap": 3, "hp": 3, "color": Color("#FFB347"), "icon": "W"},
		{"id": "enemy_3", "name": "Hexer", "team": ENEMY_TEAM, "q": 0, "r": -3, "speed": 20.0, "ap": 2, "hp": 2, "color": Color("#E56CFF"), "icon": "H"}
	]

	for definition_value in definitions:
		var definition: Dictionary = definition_value
		var unit := UnitState.new()
		unit.id = str(definition["id"])
		unit.name = str(definition["name"])
		unit.team = str(definition["team"])
		unit.q = int(definition["q"])
		unit.r = int(definition["r"])
		unit.speed = float(definition["speed"])
		unit.ap_max = int(definition["ap"])
		unit.ap = unit.ap_max
		unit.hp = int(definition["hp"])
		unit.color = Color(definition["color"])
		unit.progress = randf_range(30.0, ACTION_BAR_MAX)

		unit.node = Node3D.new()
		unit.node.name = unit.id
		unit.node.position = _unit_world_position(unit.q, unit.r)

		var mesh := MeshInstance3D.new()
		var capsule := CapsuleMesh.new()
		capsule.radius = 0.28
		capsule.height = 1.18
		mesh.mesh = capsule
		mesh.material_override = _make_unit_material(unit.color)
		mesh.position.y = 0.48
		unit.node.add_child(mesh)
		unit.mesh = mesh

		var ring := MeshInstance3D.new()
		var ring_mesh := CylinderMesh.new()
		ring_mesh.top_radius = 0.48
		ring_mesh.bottom_radius = 0.48
		ring_mesh.height = 0.06
		ring_mesh.radial_segments = 24
		ring.mesh = ring_mesh
		ring.material_override = _make_unit_material(unit.color.darkened(0.2))
		ring.position.y = 0.04
		unit.node.add_child(ring)
		unit.ring = ring

		var label := Label3D.new()
		label.text = "%s\nHP %d | AP %d" % [unit.name, unit.hp, unit.ap]
		label.position = Vector3(0.0, 1.45, 0.0)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.modulate = Color.WHITE
		label.font_size = 44
		unit.node.add_child(label)
		unit.label = label

		var area := Area3D.new()
		area.input_ray_pickable = true
		area.set_meta("kind", "unit")
		area.set_meta("unit_id", unit.id)
		var collision := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.85, 1.8, 0.85)
		collision.shape = box
		collision.position.y = 0.75
		area.add_child(collision)
		unit.node.add_child(area)
		unit.area = area

		units_root.add_child(unit.node)
		units.append(unit)
		_create_unit_icon(unit, str(definition["icon"]))

	selected_unit = _get_unit_by_id("hero")
	_update_unit_labels()


# 在行动条上创建单位头像按钮，头像既显示进度也可以恢复暂停单位。
func _create_unit_icon(unit: UnitState, icon_text: String) -> void:
	var icon := Button.new()
	icon.custom_minimum_size = Vector2(58.0, 58.0)
	icon.text = icon_text
	icon.flat = false
	icon.focus_mode = Control.FOCUS_NONE
	icon.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	icon.modulate = unit.color.lightened(0.05)
	icon.tooltip_text = unit.name
	icon.pressed.connect(_on_unit_icon_pressed.bind(unit.id))
	action_bar_track.add_child(icon)
	unit.icon = icon


# 行动条越靠左越接近行动；进度到 0 的单位会成为当前行动单位。
func _advance_action_bar(delta: float) -> void:
	for unit in units:
		if not _is_unit_alive(unit):
			continue
		if not unit.can_act or unit.paused_waiting:
			continue
		unit.progress = max(unit.progress - unit.speed * delta * ACTION_BAR_SPEED_SCALE, -12.0)

	var next_unit := _find_next_ready_unit()
	if next_unit != null:
		_start_turn(next_unit)


# 从所有可行动单位中找出最先抵达行动点的单位。
func _find_next_ready_unit() -> UnitState:
	var chosen: UnitState = null
	for unit in units:
		if not _is_unit_alive(unit):
			continue
		if not unit.can_act or unit.paused_waiting:
			continue
		if unit.progress > 0.0:
			continue
		if chosen == null or unit.progress < chosen.progress:
			chosen = unit
	return chosen


# 开始某个单位的回合：刷新 AP、镜头、UI，并根据阵营决定玩家输入或敌方 AI。
func _start_turn(unit: UnitState) -> void:
	active_unit = unit
	selected_unit = unit
	unit.paused_waiting = false
	unit.ap = unit.ap_max
	selected_action = ""
	preview_path.clear()
	_clear_path_preview()
	_hide_move_confirm_buttons()
	_focus_camera_on_unit(unit)
	_update_unit_labels()
	_update_info_panel()
	_update_selection_visuals()
	_refresh_board_highlights()

	if unit.team == PLAYER_TEAM:
		_show_command_ui()
		message_label.text = "It is %s's turn. Choose Move, Skills, Pause, or End Turn." % unit.name
	else:
		_hide_action_ui()
		message_label.text = "%s is taking its turn..." % unit.name
		_run_enemy_turn.call_deferred(unit.id)


# 敌方回合通过 deferred 启动，避免在同一帧里和行动条状态互相踩到。
func _run_enemy_turn(unit_id: String) -> void:
	var unit := _get_unit_by_id(unit_id)
	if unit == null or unit != active_unit or not _is_unit_alive(unit):
		return

	await _take_enemy_actions(unit)
	if active_unit == unit:
		_end_active_turn()


# 简单敌人 AI：优先攻击相邻目标，否则朝最近玩家单位移动一步。
func _take_enemy_actions(unit: UnitState) -> void:
	while unit.ap > 0 and _team_has_living_units(PLAYER_TEAM):
		var target := _find_adjacent_enemy(unit)
		if target != null:
			_attack_unit(unit, target, 1)
			unit.ap -= 1
			if unit.ap <= 0:
				break
			continue

		var path := _find_path_towards_enemy(unit)
		if path.size() <= 1:
			break
		var limited_path := _truncate_path_to_ap(path, 1)
		if limited_path.size() <= 1:
			break
		unit.ap -= limited_path.size() - 1
		await _move_unit_along_path(unit, limited_path)

	_update_unit_labels()


# 选择一条靠近任意玩家单位的最短路径，敌人会沿这条路前进。
func _find_path_towards_enemy(unit: UnitState) -> Array[Vector2i]:
	var best_path: Array[Vector2i] = []
	var best_distance: int = 999
	for candidate in units:
		if not _is_unit_alive(candidate) or candidate.team == unit.team:
			continue
		var path := _find_path(unit, candidate.q, candidate.r, true)
		if path.is_empty():
			continue
		var distance: int = path.size()
		if distance < best_distance:
			best_distance = distance
			best_path = path
	return best_path


# 检查六个相邻格里是否有敌对单位。
func _find_adjacent_enemy(unit: UnitState) -> UnitState:
	for neighbor in _neighbors(unit.q, unit.r):
		var occupant := _get_unit_at(neighbor.x, neighbor.y)
		if occupant != null and occupant.team != unit.team and _is_unit_alive(occupant):
			return occupant
	return null


# 执行伤害、死亡隐藏和战斗胜负检查。
func _attack_unit(attacker: UnitState, defender: UnitState, damage: int) -> void:
	defender.hp = max(defender.hp - damage, 0)
	message_label.text = "%s hit %s for %d damage." % [attacker.name, defender.name, damage]
	if defender.hp == 0:
		defender.can_act = false
		defender.paused_waiting = false
		defender.progress = ACTION_BAR_MAX
		defender.node.visible = false
		defender.icon.visible = false
		message_label.text = "%s defeated %s." % [attacker.name, defender.name]
		if selected_unit == defender:
			selected_unit = null
		_check_battle_state()
	_update_unit_labels()
	_update_selection_visuals()
	_refresh_board_highlights()


# 立即传送单位到指定格子；主要保留给调试或非动画移动使用。
func _move_unit_to(unit: UnitState, q: int, r: int) -> void:
	unit.q = q
	unit.r = r
	unit.node.position = _unit_world_position(q, r)
	_update_unit_labels()


# 沿路径逐格播放移动动画，移动期间暂停行动条推进。
func _move_unit_along_path(unit: UnitState, path: Array[Vector2i]) -> void:
	if path.size() <= 1:
		return

	is_unit_animating = true
	for index in range(1, path.size()):
		var step: Vector2i = path[index]
		unit.q = step.x
		unit.r = step.y
		var tween := create_tween()
		tween.set_trans(Tween.TRANS_SINE)
		tween.set_ease(Tween.EASE_IN_OUT)
		tween.tween_property(unit.node, "position", _unit_world_position(step.x, step.y), MOVE_STEP_BASE_DURATION / max(battle_speed, 0.1))
		await tween.finished

	_focus_camera_on_unit(unit)
	_update_unit_labels()
	is_unit_animating = false


# 普通镜头跟随：保持斜视角，只把相机 Rig 平移到目标单位附近。
func _focus_camera_on_unit(unit: UnitState) -> void:
	var world_position := _unit_world_position(unit.q, unit.r)
	_tween_camera_view(Vector3(world_position.x, 0.0, world_position.z), camera_rig.rotation_degrees, camera.position, 0.35)


# 打开 Move/Skill 二级菜单时切到垂直俯视，但不重置棋盘的 Y 轴朝向。
func _move_camera_to_action_view() -> void:
	if active_unit == null:
		return

	action_menu_opened_msec = Time.get_ticks_msec()
	var world_position: Vector3 = _unit_world_position(active_unit.q, active_unit.r)
	_tween_camera_view(Vector3(world_position.x, 0.0, world_position.z), CAMERA_ACTION_RIG_ROTATION, CAMERA_ACTION_OFFSET, CAMERA_TWEEN_BASE_DURATION)


# 退出二级菜单后恢复斜视角，并尽量对准当前行动或选中的单位。
func _restore_camera_view() -> void:
	var focus_unit: UnitState = active_unit if active_unit != null else selected_unit
	if focus_unit == null:
		_tween_camera_view(camera_rig.position, CAMERA_NORMAL_RIG_ROTATION, CAMERA_OFFSET, CAMERA_TWEEN_BASE_DURATION)
		return

	var world_position: Vector3 = _unit_world_position(focus_unit.q, focus_unit.r)
	_tween_camera_view(Vector3(world_position.x, 0.0, world_position.z), CAMERA_NORMAL_RIG_ROTATION, CAMERA_OFFSET, CAMERA_TWEEN_BASE_DURATION)


# 统一的相机过渡函数，避免多个 tween 同时争夺相机位置。
func _tween_camera_view(target_rig_position: Vector3, target_rig_rotation: Vector3, target_camera_position: Vector3, duration: float) -> void:
	if camera_tween != null and camera_tween.is_valid():
		camera_tween.kill()

	camera_tween = create_tween()
	camera_tween.set_parallel(true)
	camera_tween.set_trans(Tween.TRANS_SINE)
	camera_tween.set_ease(Tween.EASE_OUT)
	var scaled_duration: float = duration / max(battle_speed, 0.1)
	camera_tween.tween_property(camera_rig, "position", target_rig_position, scaled_duration)
	camera_tween.tween_property(camera_rig, "rotation_degrees", target_rig_rotation, scaled_duration)
	camera_tween.tween_property(camera, "position", target_camera_position, scaled_duration)
	camera_tween.tween_method(_update_camera_focus_during_tween, 0.0, 1.0, scaled_duration)
	camera_tween.finished.connect(_look_camera_at_rig_center)


# 相机移动期间每帧都对准 Rig 中心，让升高和还原始终围绕选定目标。
func _update_camera_focus_during_tween(_progress: float) -> void:
	_look_camera_at_rig_center()


# tween 结束后重新对准 Rig 中心，保证普通视角和行动视角都看向目标区域。
func _look_camera_at_rig_center() -> void:
	if camera == null or camera_rig == null:
		return
	if not camera.is_inside_tree():
		return
	camera.look_at(camera_rig.global_position, Vector3.UP)


# 右键退出当前二级菜单；防抖用于避免刚打开菜单就被同一轮输入关掉。
func _cancel_action_submenu_from_right_click() -> void:
	if not _is_action_submenu_open():
		return
	if Time.get_ticks_msec() - action_menu_opened_msec < ACTION_MENU_DEBOUNCE_MSEC:
		return

	if selected_action == "move" or move_panel.visible:
		_on_cancel_move_pressed()
	elif selected_action == "strike" or skill_panel.visible:
		_on_cancel_skill_pressed()


# 当前是否处在 Move 或 Skill 的二级操作状态。
func _is_action_submenu_open() -> bool:
	return move_panel.visible or skill_panel.visible or selected_action == "move" or selected_action == "strike"


# 处理一次世界点击：优先识别单位，在 Move 模式下则把点击解释为地面格子。
func _handle_world_click(screen_position: Vector2, mouse_pressed: bool) -> void:
	var clicked_unit: UnitState = _get_unit_from_screen(screen_position)

	if selected_action == "move" and active_unit != null and active_unit.team == PLAYER_TEAM:
		if clicked_unit != null and clicked_unit == active_unit and mouse_pressed:
			_begin_move_drag()
			return

		var clicked_tile: TileState = _screen_to_board_tile(screen_position)
		if clicked_tile != null:
			_on_tile_clicked(_tile_key(clicked_tile.q, clicked_tile.r), mouse_pressed)
			return

		if clicked_unit != null:
			_on_unit_clicked(clicked_unit.id)
		return

	if clicked_unit != null:
		_on_unit_clicked(clicked_unit.id)
		return

	var ground_tile: TileState = _screen_to_board_tile(screen_position)
	if ground_tile != null:
		_on_tile_clicked(_tile_key(ground_tile.q, ground_tile.r), mouse_pressed)


# 射线检测只用来识别单位和 Area3D；地面格子另走数学投影，点击更稳定。
func _raycast_world(screen_position: Vector2) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.new()
	query.from = camera.project_ray_origin(screen_position)
	query.to = query.from + camera.project_ray_normal(screen_position) * 120.0
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var result: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if result.is_empty():
		return {}

	var collider: Variant = result["collider"]
	if collider == null or not (collider is Area3D):
		return {}
	return {"area": collider}


# 从鼠标位置拾取单位，用于选中角色或点击敌人释放技能。
func _get_unit_from_screen(screen_position: Vector2) -> UnitState:
	var hit: Dictionary = _raycast_world(screen_position)
	if hit.is_empty():
		return null

	var area := hit["area"] as Area3D
	if area == null or str(area.get_meta("kind", "")) != "unit":
		return null

	var unit_id: String = str(area.get_meta("unit_id", ""))
	return _get_unit_by_id(unit_id)


# 把屏幕坐标投射到 y=0 地面，再吸附到最近的六边形格。
func _screen_to_board_tile(screen_position: Vector2) -> TileState:
	var origin: Vector3 = camera.project_ray_origin(screen_position)
	var direction: Vector3 = camera.project_ray_normal(screen_position)
	if absf(direction.y) < 0.0001:
		return null

	var distance: float = -origin.y / direction.y
	if distance < 0.0:
		return null

	var world_position: Vector3 = origin + direction * distance
	var tile_coords: Vector2i = _world_to_hex(world_position)
	return _get_tile(tile_coords.x, tile_coords.y)


# 世界坐标转轴向六边形坐标，配合 _round_hex 找最近格子。
func _world_to_hex(world_position: Vector3) -> Vector2i:
	var q: float = ((sqrt(3.0) / 3.0) * world_position.x - world_position.z / 3.0) / HEX_SIZE
	var r: float = ((2.0 / 3.0) * world_position.z) / HEX_SIZE
	return _round_hex(q, r)


# cube rounding：把浮点六边形坐标修正为合法整数格。
func _round_hex(q: float, r: float) -> Vector2i:
	var x: float = q
	var z: float = r
	var y: float = -x - z

	var rounded_x: int = int(round(x))
	var rounded_y: int = int(round(y))
	var rounded_z: int = int(round(z))

	var x_diff: float = absf(float(rounded_x) - x)
	var y_diff: float = absf(float(rounded_y) - y)
	var z_diff: float = absf(float(rounded_z) - z)

	if x_diff > y_diff and x_diff > z_diff:
		rounded_x = -rounded_y - rounded_z
	elif y_diff > z_diff:
		rounded_y = -rounded_x - rounded_z
	else:
		rounded_z = -rounded_x - rounded_y

	return Vector2i(rounded_x, rounded_z)


# 点击可移动格时生成路径预览；真正移动要等玩家点 Confirm。
func _on_tile_clicked(tile_key: String, mouse_pressed: bool) -> void:
	if active_unit == null or active_unit.team != PLAYER_TEAM:
		return

	if selected_action == "move":
		if not reachable_tiles.has(tile_key):
			return
		if mouse_pressed:
			dragging_move_path = true
		_set_path_target_from_tile(tile_key)
	elif selected_action == "strike":
		return


# 根据目标格找最短路径，并把路径限制在当前 AP 范围内。
func _set_path_target_from_tile(tile_key: String) -> void:
	var tile: TileState = _get_tile_from_key(tile_key)
	if tile == null:
		return

	var path: Array[Vector2i] = _find_path(active_unit, tile.q, tile.r, false)
	if path.is_empty():
		return
	var limited_path: Array[Vector2i] = _truncate_path_to_ap(path, active_unit.ap)
	if limited_path.size() <= 1:
		return
	preview_path = limited_path
	_draw_path_preview()
	_refresh_board_highlights()
	_show_move_confirm_buttons()
	message_label.text = "Path preview ready. Drag to edit it or press Confirm Move."


# 鼠标按住拖动时逐格拼接绿色路线，也支持拖回上一格撤销路径尾部。
func _update_drag_path(screen_position: Vector2) -> void:
	if active_unit == null or selected_action != "move":
		return

	var tile: TileState = _screen_to_board_tile(screen_position)
	if tile == null:
		return

	var tile_key: String = _tile_key(tile.q, tile.r)
	if not reachable_tiles.has(tile_key):
		return

	if preview_path.is_empty():
		preview_path = [Vector2i(active_unit.q, active_unit.r)]

	var target: Vector2i = Vector2i(tile.q, tile.r)
	if target == preview_path[-1]:
		return

	if preview_path.size() >= 2 and target == preview_path[preview_path.size() - 2]:
		preview_path.remove_at(preview_path.size() - 1)
	else:
		if _hex_distance(preview_path[-1].x, preview_path[-1].y, target.x, target.y) != 1:
			return
		if _get_unit_at(target.x, target.y) != null and not (target.x == active_unit.q and target.y == active_unit.r):
			return
		if preview_path.has(target):
			var index: int = preview_path.find(target)
			while preview_path.size() > index + 1:
				preview_path.remove_at(preview_path.size() - 1)
		else:
			var move_cost: int = preview_path.size() - 1
			if move_cost >= active_unit.ap:
				return
			preview_path.append(target)

	if preview_path.size() <= 1:
		_clear_path_preview()
		_refresh_board_highlights()
		return

	_draw_path_preview()
	_refresh_board_highlights()
	_show_move_confirm_buttons()


# 从当前单位脚下开始拖拽路径。
func _begin_move_drag() -> void:
	if active_unit == null:
		return

	dragging_move_path = true
	if preview_path.is_empty():
		preview_path = [Vector2i(active_unit.q, active_unit.r)]
		_refresh_board_highlights()
		_show_move_confirm_buttons()


# 点击地图单位：选中、恢复暂停单位，或在 Strike 模式下攻击敌人。
func _on_unit_clicked(unit_id: String) -> void:
	var unit := _get_unit_by_id(unit_id)
	if unit == null or not _is_unit_alive(unit):
		return

	selected_unit = unit
	_update_selection_visuals()
	_update_info_panel()
	_focus_camera_on_unit(unit)
	_refresh_board_highlights()

	if active_unit == null:
		if unit.paused_waiting and unit.team == PLAYER_TEAM:
			_start_turn(unit)
		return

	if active_unit.team == PLAYER_TEAM and selected_action == "strike":
		if unit.team == active_unit.team:
			return
		if _hex_distance(active_unit.q, active_unit.r, unit.q, unit.r) != 1:
			return
		active_unit.ap -= 1
		_attack_unit(active_unit, unit, 1)
		selected_action = ""
		skill_panel.visible = false
		_refresh_board_highlights()
		_update_info_panel()
		_restore_camera_view()
		if active_unit != null and active_unit.ap <= 0:
			_end_active_turn()
		return

	if unit.team == PLAYER_TEAM and unit.paused_waiting and active_unit != unit:
		return


# 点击行动条头像：查看单位，或恢复一个已经 Pause 的玩家单位。
func _on_unit_icon_pressed(unit_id: String) -> void:
	var unit := _get_unit_by_id(unit_id)
	if unit == null or not _is_unit_alive(unit):
		return

	selected_unit = unit
	_update_selection_visuals()
	_update_info_panel()
	if active_unit == null and unit.paused_waiting:
		_start_turn(unit)
	else:
		_focus_camera_on_unit(unit)
		_refresh_board_highlights()


# 进入移动二级菜单：显示可移动边缘、切到俯视镜头，并等待玩家选路径。
func _on_move_pressed() -> void:
	if active_unit == null or active_unit.team != PLAYER_TEAM:
		return
	selected_action = "move"
	selected_unit = active_unit
	dragging_move_path = false
	skill_panel.visible = false
	preview_path.clear()
	_clear_path_preview()
	_update_selection_visuals()
	_update_info_panel()
	_refresh_board_highlights()
	_show_move_confirm_buttons()
	_move_camera_to_action_view()
	message_label.text = "Move mode: click a reachable tile or drag across reachable hexes to draw a green route."


# 确认移动：扣 AP，播放逐格移动动画，然后回到普通镜头。
func _on_confirm_move_pressed() -> void:
	if active_unit == null or active_unit.team != PLAYER_TEAM:
		return
	if preview_path.size() <= 1:
		message_label.text = "Choose a path before confirming move."
		return

	var path: Array[Vector2i] = []
	path.append_array(preview_path)
	var cost: int = path.size() - 1
	if cost > active_unit.ap:
		return
	active_unit.ap -= cost
	selected_action = ""
	_hide_move_confirm_buttons()
	_clear_path_preview()
	preview_path.clear()
	_refresh_board_highlights()
	await _move_unit_along_path(active_unit, path)
	_update_info_panel()
	_refresh_board_highlights()
	_restore_camera_view()
	if active_unit != null and active_unit.ap <= 0:
		_end_active_turn()


# 取消移动二级菜单，清掉路径预览并恢复镜头。
func _on_cancel_move_pressed() -> void:
	selected_action = ""
	dragging_move_path = false
	preview_path.clear()
	_hide_move_confirm_buttons()
	_clear_path_preview()
	_refresh_board_highlights()
	_restore_camera_view()
	message_label.text = "Move selection cancelled."


# 打开技能二级菜单；真正选择技能由具体技能按钮决定。
func _on_skill_pressed() -> void:
	if active_unit == null or active_unit.team != PLAYER_TEAM:
		return
	selected_action = ""
	dragging_move_path = false
	preview_path.clear()
	_hide_move_confirm_buttons()
	_clear_path_preview()
	skill_panel.visible = true
	_refresh_board_highlights()
	_move_camera_to_action_view()
	message_label.text = "Skill panel opened. Strike costs 1 AP and hits an adjacent enemy."


# 进入普通近战技能模式：高亮相邻敌人，等待玩家点击目标。
func _on_strike_pressed() -> void:
	if active_unit == null or active_unit.team != PLAYER_TEAM:
		return
	if active_unit.ap <= 0:
		return
	selected_action = "strike"
	skill_panel.visible = true
	_refresh_board_highlights()
	message_label.text = "Strike mode: click an adjacent enemy to attack."


# 退出技能二级菜单并恢复普通镜头。
func _on_cancel_skill_pressed() -> void:
	selected_action = ""
	skill_panel.visible = false
	_refresh_board_highlights()
	_restore_camera_view()
	message_label.text = "Skill selection cancelled."


# 暂停当前单位：它会挂在行动条左侧，之后可点头像或地图单位恢复。
func _on_pause_pressed() -> void:
	if active_unit == null or active_unit.team != PLAYER_TEAM:
		return
	active_unit.paused_waiting = true
	active_unit.progress = 0.0
	message_label.text = "%s paused. Click its portrait or unit to resume later." % active_unit.name
	_end_active_turn(false)


# 主动结束回合，单位回到行动条最右侧重新等待。
func _on_end_turn_pressed() -> void:
	if active_unit == null:
		return
	active_unit.progress = ACTION_BAR_MAX
	_end_active_turn()


# 清理当前行动状态、隐藏二级菜单，并把控制权交还给行动条。
func _end_active_turn(requeue: bool = true) -> void:
	if active_unit == null:
		return

	if requeue and active_unit.can_act and _is_unit_alive(active_unit):
		active_unit.progress = ACTION_BAR_MAX
		active_unit.paused_waiting = false

	selected_action = ""
	dragging_move_path = false
	preview_path.clear()
	_clear_path_preview()
	skill_panel.visible = false
	_hide_move_confirm_buttons()
	_restore_camera_view()
	active_unit = null
	_hide_action_ui()
	_update_info_panel()
	_update_selection_visuals()
	_refresh_board_highlights()


# 广度优先搜索当前单位在 AP 内能到达的所有格子。
func _compute_reachable_tiles(unit: UnitState, max_ap: int) -> Dictionary:
	var frontier: Array[Vector2i] = [Vector2i(unit.q, unit.r)]
	var costs: Dictionary = {_tile_key(unit.q, unit.r): 0}

	while not frontier.is_empty():
		var current: Vector2i = frontier[0]
		frontier.remove_at(0)
		var current_cost: int = int(costs[_tile_key(current.x, current.y)])
		for neighbor in _neighbors(current.x, current.y):
			var key := _tile_key(neighbor.x, neighbor.y)
			if not tiles.has(key):
				continue
			var next_cost: int = current_cost + 1
			if next_cost > max_ap:
				continue
			var occupant := _get_unit_at(neighbor.x, neighbor.y)
			if occupant != null and occupant != unit:
				continue
			if not costs.has(key) or next_cost < int(costs[key]):
				costs[key] = next_cost
				frontier.append(neighbor)
	return costs


# 标准 BFS 寻路；敌人追击时可选择停在目标相邻格。
func _find_path(unit: UnitState, target_q: int, target_r: int, stop_adjacent_to_enemy: bool) -> Array[Vector2i]:
	var start := Vector2i(unit.q, unit.r)
	var target := Vector2i(target_q, target_r)
	var frontier: Array[Vector2i] = [start]
	var came_from: Dictionary = {_tile_key(start.x, start.y): Vector2i(9999, 9999)}

	while not frontier.is_empty():
		var current: Vector2i = frontier[0]
		frontier.remove_at(0)
		if current == target:
			break
		for neighbor in _neighbors(current.x, current.y):
			var key := _tile_key(neighbor.x, neighbor.y)
			if not tiles.has(key):
				continue
			if came_from.has(key):
				continue
			var occupant := _get_unit_at(neighbor.x, neighbor.y)
			if stop_adjacent_to_enemy and neighbor == target:
				continue
			if occupant != null and not (neighbor == start):
				continue
			came_from[key] = current
			frontier.append(neighbor)

	if not came_from.has(_tile_key(target.x, target.y)):
		if stop_adjacent_to_enemy:
			return _find_adjacent_path_to_target(unit, target_q, target_r)
		return []

	return _rebuild_path(came_from, target)


# 目标格被占用时，找一个目标周围可抵达的相邻格。
func _find_adjacent_path_to_target(unit: UnitState, target_q: int, target_r: int) -> Array[Vector2i]:
	var best_path: Array[Vector2i] = []
	var best_size: int = 999
	for neighbor in _neighbors(target_q, target_r):
		var occupant := _get_unit_at(neighbor.x, neighbor.y)
		if occupant != null and occupant != unit:
			continue
		var path := _find_path(unit, neighbor.x, neighbor.y, false)
		if path.is_empty():
			continue
		if path.size() < best_size:
			best_size = path.size()
			best_path = path
	return best_path


# 从 BFS 的 came_from 字典反向重建完整路径。
func _rebuild_path(came_from: Dictionary, target: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = [target]
	var cursor: Vector2i = target
	while true:
		var key := _tile_key(cursor.x, cursor.y)
		var previous: Vector2i = came_from[key]
		if previous == Vector2i(9999, 9999):
			break
		path.push_front(previous)
		cursor = previous
	return path


# 把路径裁剪到 AP 预算内，避免预览出无法实际移动的路线。
func _truncate_path_to_ap(path: Array[Vector2i], ap_budget: int) -> Array[Vector2i]:
	if path.size() <= ap_budget + 1:
		return path
	return path.slice(0, ap_budget + 1)


# 统一刷新棋盘提示，确保不会残留上一个单位或上一个模式的高亮。
func _refresh_board_highlights() -> void:
	_restore_default_tile_visuals()

	if selected_action == "strike" and active_unit != null and active_unit.team == PLAYER_TEAM:
		reachable_tiles.clear()
		_apply_strike_highlights()
		return

	var highlight_unit: UnitState = _get_highlight_move_unit()
	if highlight_unit == null:
		reachable_tiles.clear()
		return

	var ap_budget: int = highlight_unit.ap if highlight_unit == active_unit else highlight_unit.ap_max
	reachable_tiles = _compute_reachable_tiles(highlight_unit, ap_budget)
	_apply_move_highlights()
	if selected_action == "move":
		_highlight_preview_tiles()


# 决定当前应该展示哪个玩家单位的移动范围。
func _get_highlight_move_unit() -> UnitState:
	if selected_action == "move" and active_unit != null and active_unit.team == PLAYER_TEAM and _is_unit_alive(active_unit):
		return active_unit
	if selected_unit != null:
		if selected_unit.team == PLAYER_TEAM and _is_unit_alive(selected_unit):
			return selected_unit
		return null
	if active_unit != null and active_unit.team == PLAYER_TEAM and _is_unit_alive(active_unit):
		return active_unit
	return null


# 给可移动格子的边缘上色；格子内部仍保持默认地面色。
func _apply_move_highlights() -> void:
	for tile_key_value in tiles.keys():
		var tile_key: String = str(tile_key_value)
		var tile := tiles[tile_key] as TileState
		if reachable_tiles.has(tile_key):
			var cost: int = int(reachable_tiles[tile_key])
			if cost == 0:
				_set_tile_visual(tile, TILE_ACTIVE_COLOR)
			else:
				_set_tile_visual(tile, TILE_REACHABLE_COLOR)


# 把当前预览路径染成绿色，和普通可移动蓝边区分开。
func _highlight_preview_tiles() -> void:
	for point in preview_path:
		var tile := _get_tile(point.x, point.y)
		if tile != null:
			_set_tile_visual(tile, TILE_PATH_COLOR)


# 技能模式只高亮当前技能可攻击的目标格。
func _apply_strike_highlights() -> void:
	for neighbor in _neighbors(active_unit.q, active_unit.r):
		var tile := _get_tile(neighbor.x, neighbor.y)
		if tile == null:
			continue
		var occupant := _get_unit_at(neighbor.x, neighbor.y)
		if occupant != null and occupant.team != active_unit.team:
			_set_tile_visual(tile, TILE_TARGET_COLOR)

	var current_tile := _get_tile(active_unit.q, active_unit.r)
	if current_tile != null:
		_set_tile_visual(current_tile, TILE_ACTIVE_COLOR)


# 清空逻辑上的可达范围，并把棋盘视觉恢复默认。
func _reset_highlights() -> void:
	reachable_tiles.clear()
	_restore_default_tile_visuals()


# 恢复所有格子的默认填充和描边。
func _restore_default_tile_visuals() -> void:
	for tile_value in tiles.values():
		var tile: TileState = tile_value
		_set_tile_visual(tile, TILE_OUTLINE_DEFAULT_COLOR, TILE_FILL_DEFAULT_COLOR)


# 在地图上画绿色路径线和节点，用于移动确认前的视觉预览。
func _draw_path_preview() -> void:
	_clear_path_preview()
	if preview_path.size() <= 1:
		return

	for index in range(preview_path.size() - 1):
		var from_point: Vector3 = _hex_to_world(preview_path[index].x, preview_path[index].y)
		var to_point: Vector3 = _hex_to_world(preview_path[index + 1].x, preview_path[index + 1].y)
		var segment := MeshInstance3D.new()
		var cylinder := CylinderMesh.new()
		var distance: float = from_point.distance_to(to_point)
		cylinder.top_radius = 0.06
		cylinder.bottom_radius = 0.06
		cylinder.height = distance
		cylinder.radial_segments = 12
		segment.mesh = cylinder
		segment.material_override = _make_tile_material(Color("#4CFF7A"))
		segment.position = (from_point + to_point) * 0.5 + Vector3(0.0, 0.08, 0.0)
		path_preview_root.add_child(segment)
		segment.look_at(to_point + Vector3(0.0, 0.08, 0.0), Vector3.UP)
		segment.rotate_object_local(Vector3.RIGHT, deg_to_rad(90.0))

		var cap := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.09
		sphere.height = 0.18
		cap.mesh = sphere
		cap.material_override = _make_tile_material(Color("#63FF8E"))
		cap.position = from_point + Vector3(0.0, 0.08, 0.0)
		path_preview_root.add_child(cap)

	var final_cap := MeshInstance3D.new()
	var final_sphere := SphereMesh.new()
	final_sphere.radius = 0.09
	final_sphere.height = 0.18
	final_cap.mesh = final_sphere
	final_cap.material_override = _make_tile_material(Color("#63FF8E"))
	final_cap.position = _hex_to_world(preview_path[-1].x, preview_path[-1].y) + Vector3(0.0, 0.08, 0.0)
	path_preview_root.add_child(final_cap)


# 删除旧的路径预览节点，避免多条路线叠在一起。
func _clear_path_preview() -> void:
	for child in path_preview_root.get_children():
		child.queue_free()


# 显示主命令按钮，并隐藏所有二级菜单。
func _show_command_ui() -> void:
	move_button.visible = true
	skill_button.visible = true
	pause_button.visible = true
	end_turn_button.visible = true
	move_panel.visible = false
	skill_panel.visible = false


# 隐藏玩家行动 UI，一般用于敌方回合或战斗结束。
func _hide_action_ui() -> void:
	move_button.visible = false
	skill_button.visible = false
	pause_button.visible = false
	end_turn_button.visible = false
	move_panel.visible = false
	skill_panel.visible = false


# 打开移动二级菜单。
func _show_move_confirm_buttons() -> void:
	move_panel.visible = true
	confirm_move_button.visible = true
	cancel_move_button.visible = true


# 关闭移动二级菜单。
func _hide_move_confirm_buttons() -> void:
	move_panel.visible = false
	confirm_move_button.visible = false
	cancel_move_button.visible = false


# 刷新右侧信息面板，优先显示当前行动单位，其次显示选中单位。
func _update_info_panel() -> void:
	var focus_unit := active_unit if active_unit != null else selected_unit
	if focus_unit == null:
		turn_label.text = "Waiting For Turn"
		unit_label.text = "No Unit Selected"
		ap_label.text = "AP: -"
		info_label.text = "Action bar keeps moving until a unit reaches the left side.\nClick a player unit to inspect it."
		return

	if active_unit == null:
		turn_label.text = "Waiting For Turn"
	else:
		turn_label.text = "Current Turn: %s" % active_unit.name
	unit_label.text = "Unit: %s | Team: %s | HP: %d" % [focus_unit.name, focus_unit.team.capitalize(), focus_unit.hp]
	ap_label.text = "AP: %d / %d" % [focus_unit.ap if focus_unit == active_unit else focus_unit.ap_max, focus_unit.ap_max]
	info_label.text = "Speed %.1fx\nMove spends 1 AP per hex.\nPaused units can be resumed by clicking their portrait or map token." % battle_speed


# 更新行动条头像位置：当前行动和暂停单位堆在左侧，其余按进度排列。
func _update_action_bar_icons() -> void:
	var pinned_units := _get_left_stack_units()
	var pinned_width: float = 74.0
	var pinned_area_width: float = pinned_width
	var available_width: float = max(action_bar_track.size.x - pinned_area_width - 64.0, 1.0)

	for pinned_index in range(pinned_units.size()):
		var pinned_unit: UnitState = pinned_units[pinned_index]
		if pinned_unit.icon == null:
			continue
		pinned_unit.icon.visible = true
		pinned_unit.icon.position = Vector2(4.0, 8.0 + 64.0 * float(pinned_index))
		pinned_unit.icon.modulate = Color.WHITE if pinned_unit == active_unit else pinned_unit.color.lightened(0.15)

	for unit in units:
		if unit.icon == null:
			continue
		if not _is_unit_alive(unit):
			unit.icon.visible = false
			continue
		unit.icon.text = "%s\n%d" % [unit.name.substr(0, 1), unit.ap if unit == active_unit else unit.ap_max]
		unit.icon.disabled = false
		if pinned_units.has(unit):
			continue
		unit.icon.visible = true
		var x: float = pinned_area_width + clamp(unit.progress / ACTION_BAR_MAX, 0.0, 1.0) * available_width
		unit.icon.position = Vector2(x, 10.0)
		unit.icon.modulate = unit.color


# 左侧堆叠列表包含当前行动单位和暂停等待的单位。
func _get_left_stack_units() -> Array[UnitState]:
	var pinned: Array[UnitState] = []
	if active_unit != null and _is_unit_alive(active_unit):
		pinned.append(active_unit)
	for unit in units:
		if unit == active_unit:
			continue
		if unit.paused_waiting and _is_unit_alive(unit):
			pinned.append(unit)
	return pinned


# 刷新 3D 名称标签中的 HP/AP 显示。
func _update_unit_labels() -> void:
	for unit in units:
		if unit.label == null:
			continue
		if not _is_unit_alive(unit):
			unit.label.text = "%s\nDEFEATED" % unit.name
			continue
		var ap_value: int = unit.ap if unit == active_unit else unit.ap_max
		unit.label.text = "%s\nHP %d | AP %d" % [unit.name, unit.hp, ap_value]


# 用脚下圆环区分选中单位和当前行动单位。
func _update_selection_visuals() -> void:
	for unit in units:
		if unit.ring == null:
			continue
		var highlight_color := unit.color.darkened(0.2)
		if unit == selected_unit:
			highlight_color = Color("#FFFFFF")
		elif unit == active_unit:
			highlight_color = Color("#FFE45C")
		unit.ring.material_override = _make_unit_material(highlight_color)


# 玩家调整战斗速度时，同步影响行动条和移动动画速度。
func _on_speed_slider_changed(value: float) -> void:
	battle_speed = value
	_update_speed_label()
	_update_info_panel()


# 刷新速度滑块旁边的显示文本。
func _update_speed_label() -> void:
	speed_label.text = "x%.1f" % battle_speed


# 任意一方全灭时显示胜负横幅并停止操作。
func _check_battle_state() -> void:
	if not _team_has_living_units(ENEMY_TEAM):
		battle_over = true
		banner_label.text = "Victory"
		banner_label.visible = true
		_hide_action_ui()
	elif not _team_has_living_units(PLAYER_TEAM):
		battle_over = true
		banner_label.text = "Defeat"
		banner_label.visible = true
		_hide_action_ui()


# 检查某个阵营是否还有存活单位。
func _team_has_living_units(team: String) -> bool:
	for unit in units:
		if unit.team == team and _is_unit_alive(unit):
			return true
	return false


# 当前用 HP > 0 判断单位是否存活。
func _is_unit_alive(unit: UnitState) -> bool:
	return unit.hp > 0


# 查询指定格子上的存活单位。
func _get_unit_at(q: int, r: int) -> UnitState:
	for unit in units:
		if _is_unit_alive(unit) and unit.q == q and unit.r == r:
			return unit
	return null


# 按 id 查询单位对象。
func _get_unit_by_id(unit_id: String) -> UnitState:
	for unit in units:
		if unit.id == unit_id:
			return unit
	return null


# 按坐标查询格子对象。
func _get_tile(q: int, r: int) -> TileState:
	return _get_tile_from_key(_tile_key(q, r))


# 按字符串 key 查询格子对象。
func _get_tile_from_key(tile_key: String) -> TileState:
	if not tiles.has(tile_key):
		return null
	return tiles[tile_key]


# 轴向六边形坐标转世界坐标。
func _hex_to_world(q: int, r: int) -> Vector3:
	var x: float = HEX_SIZE * sqrt(3.0) * (float(q) + float(r) * 0.5)
	var z: float = HEX_SIZE * 1.5 * float(r)
	return Vector3(x, 0.0, z)


# 单位位置目前和格子中心一致，单独封装方便以后加高度或偏移。
func _unit_world_position(q: int, r: int) -> Vector3:
	return _hex_to_world(q, r)


# 返回六边形网格的六个相邻坐标。
func _neighbors(q: int, r: int) -> Array[Vector2i]:
	return [
		Vector2i(q + 1, r),
		Vector2i(q - 1, r),
		Vector2i(q, r + 1),
		Vector2i(q, r - 1),
		Vector2i(q + 1, r - 1),
		Vector2i(q - 1, r + 1)
	]


# 六边形距离，用于相邻判断和技能范围判断。
func _hex_distance(q1: int, r1: int, q2: int, r2: int) -> int:
	var dq: int = q1 - q2
	var dr: int = r1 - r2
	var ds: int = (-q1 - r1) - (-q2 - r2)
	return int((abs(dq) + abs(dr) + abs(ds)) / 2)


# 字典 key 统一用 "q,r" 格式。
func _tile_key(q: int, r: int) -> String:
	return "%d,%d" % [q, r]


# 创建棋盘材质，使用无光照模式保证颜色稳定。
func _make_tile_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	return material


# 创建单位材质，保留一点粗糙度和金属感让模型更立体。
func _make_unit_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.45
	material.metallic = 0.05
	return material


# 给格子的描边和填充分别设置颜色。
func _set_tile_visual(tile: TileState, outline_color: Color, fill_color: Color = TILE_FILL_DEFAULT_COLOR) -> void:
	if tile.outline_mesh != null:
		tile.outline_mesh.material_override = _make_tile_material(outline_color)
	if tile.fill_mesh != null:
		tile.fill_mesh.material_override = _make_tile_material(fill_color)
