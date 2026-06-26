extends Node3D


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
	var area: Area3D
	var label: Label3D
	var icon: Button


class TileState:
	extends RefCounted

	var q: int = 0
	var r: int = 0
	var node: Node3D
	var mesh: MeshInstance3D
	var area: Area3D


const BOARD_RADIUS: int = 3
const HEX_SIZE: float = 0.92
const ACTION_BAR_MAX: float = 100.0
const ACTION_BAR_SPEED_SCALE: float = 9.0
const PLAYER_TEAM: String = "player"
const ENEMY_TEAM: String = "enemy"
const CAMERA_OFFSET: Vector3 = Vector3(0.0, 9.5, 8.5)

const TILE_DEFAULT_COLOR := Color(0.23, 0.26, 0.31, 1.0)
const TILE_REACHABLE_COLOR := Color(0.26, 0.52, 0.9, 1.0)
const TILE_BLOCKED_COLOR := Color(0.33, 0.35, 0.38, 1.0)
const TILE_TARGET_COLOR := Color(0.84, 0.3, 0.34, 1.0)
const TILE_ACTIVE_COLOR := Color(0.95, 0.8, 0.32, 1.0)

@onready var camera_rig: Node3D = $CameraRig
@onready var camera: Camera3D = $CameraRig/Camera3D
@onready var board_root: Node3D = $BoardRoot
@onready var units_root: Node3D = $UnitsRoot
@onready var action_bar_track: Control = $CanvasLayer/UI/TopPanel/ActionBarPanel/ActionBarTrack
@onready var turn_label: Label = $CanvasLayer/UI/SidePanel/VBoxContainer/TurnLabel
@onready var unit_label: Label = $CanvasLayer/UI/SidePanel/VBoxContainer/UnitLabel
@onready var ap_label: Label = $CanvasLayer/UI/SidePanel/VBoxContainer/APLabel
@onready var info_label: RichTextLabel = $CanvasLayer/UI/SidePanel/VBoxContainer/InfoLabel
@onready var move_button: Button = $CanvasLayer/UI/BottomPanel/HBoxContainer/CommandPanel/VBoxContainer/MoveButton
@onready var skill_button: Button = $CanvasLayer/UI/BottomPanel/HBoxContainer/CommandPanel/VBoxContainer/SkillButton
@onready var pause_button: Button = $CanvasLayer/UI/BottomPanel/HBoxContainer/CommandPanel/VBoxContainer/PauseButton
@onready var end_turn_button: Button = $CanvasLayer/UI/BottomPanel/HBoxContainer/CommandPanel/VBoxContainer/EndTurnButton
@onready var skill_panel: PanelContainer = $CanvasLayer/UI/BottomPanel/HBoxContainer/SkillPanel
@onready var strike_button: Button = $CanvasLayer/UI/BottomPanel/HBoxContainer/SkillPanel/VBoxContainer/StrikeButton
@onready var cancel_skill_button: Button = $CanvasLayer/UI/BottomPanel/HBoxContainer/SkillPanel/VBoxContainer/CancelSkillButton
@onready var message_label: Label = $CanvasLayer/UI/BottomPanel/HBoxContainer/MessagePanel/MessageLabel
@onready var banner_label: Label = $CanvasLayer/UI/BannerLabel

var tiles: Dictionary = {}
var units: Array[UnitState] = []
var active_unit: UnitState
var selected_action: String = ""
var reachable_tiles: Dictionary = {}
var battle_over: bool = false


func _ready() -> void:
	_connect_ui()
	_setup_camera()
	_build_board()
	_spawn_units()
	_reset_highlights()
	_hide_action_ui()
	_update_info_panel()
	message_label.text = "Click a paused portrait or board unit to resume it. End the enemy team to win."


func _process(delta: float) -> void:
	if battle_over:
		return

	if active_unit == null:
		_advance_action_bar(delta)

	_update_action_bar_icons()


func _unhandled_input(event: InputEvent) -> void:
	if battle_over:
		return

	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_handle_world_click(event.position)


func _connect_ui() -> void:
	move_button.pressed.connect(_on_move_pressed)
	skill_button.pressed.connect(_on_skill_pressed)
	pause_button.pressed.connect(_on_pause_pressed)
	end_turn_button.pressed.connect(_on_end_turn_pressed)
	strike_button.pressed.connect(_on_strike_pressed)
	cancel_skill_button.pressed.connect(_on_cancel_skill_pressed)


func _setup_camera() -> void:
	camera_rig.rotation_degrees = Vector3(0.0, -30.0, 0.0)
	camera.position = CAMERA_OFFSET
	camera.look_at(Vector3.ZERO, Vector3.UP)


func _build_board() -> void:
	for q in range(-BOARD_RADIUS, BOARD_RADIUS + 1):
		for r in range(-BOARD_RADIUS, BOARD_RADIUS + 1):
			var s: int = -q - r
			if abs(s) > BOARD_RADIUS:
				continue

			var tile := TileState.new()
			tile.q = q
			tile.r = r
			tile.node = Node3D.new()
			tile.node.position = _hex_to_world(q, r)
			tile.node.name = "Tile_%d_%d" % [q, r]

			var mesh := MeshInstance3D.new()
			var hex_mesh := CylinderMesh.new()
			hex_mesh.top_radius = HEX_SIZE
			hex_mesh.bottom_radius = HEX_SIZE
			hex_mesh.height = 0.14
			hex_mesh.radial_segments = 6
			mesh.mesh = hex_mesh
			mesh.rotation_degrees = Vector3(0.0, 30.0, 0.0)
			mesh.material_override = _make_tile_material(TILE_DEFAULT_COLOR)
			tile.node.add_child(mesh)
			tile.mesh = mesh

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

	_update_unit_labels()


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


func _start_turn(unit: UnitState) -> void:
	active_unit = unit
	unit.paused_waiting = false
	unit.ap = unit.ap_max
	selected_action = ""
	_reset_highlights()
	_focus_camera_on_unit(unit)
	_update_unit_labels()
	_update_info_panel()

	if unit.team == PLAYER_TEAM:
		_show_command_ui()
		message_label.text = "It is %s's turn. Choose Move, Skill, Pause, or End." % unit.name
	else:
		_hide_action_ui()
		message_label.text = "%s is taking its turn..." % unit.name
		_run_enemy_turn.call_deferred(unit.id)


func _run_enemy_turn(unit_id: String) -> void:
	var unit := _get_unit_by_id(unit_id)
	if unit == null or unit != active_unit or not _is_unit_alive(unit):
		return

	_take_enemy_actions(unit)
	if active_unit == unit:
		_end_active_turn()


func _take_enemy_actions(unit: UnitState) -> void:
	while unit.ap > 0 and _team_has_living_units(PLAYER_TEAM):
		var target := _find_adjacent_enemy(unit)
		if target != null:
			_attack_unit(unit, target, 1)
			unit.ap -= 1
			if unit.ap <= 0:
				break
			continue

		var step := _choose_enemy_step(unit)
		if step.is_empty():
			break
		unit.ap -= 1
		_move_unit_to(unit, int(step["q"]), int(step["r"]))

	_update_unit_labels()


func _choose_enemy_step(unit: UnitState) -> Dictionary:
	var best: Dictionary = {}
	var best_distance: int = 999
	for neighbor_value in _neighbors(unit.q, unit.r):
		var neighbor: Vector2i = neighbor_value
		if not tiles.has(_tile_key(neighbor.x, neighbor.y)):
			continue
		var occupant := _get_unit_at(neighbor.x, neighbor.y)
		if occupant != null:
			continue
		var distance := _distance_to_closest_team(neighbor.x, neighbor.y, PLAYER_TEAM)
		if distance < best_distance:
			best_distance = distance
			best = {"q": neighbor.x, "r": neighbor.y}
	return best


func _distance_to_closest_team(q: int, r: int, team: String) -> int:
	var best: int = 999
	for unit in units:
		if not _is_unit_alive(unit) or unit.team != team:
			continue
		best = min(best, _hex_distance(q, r, unit.q, unit.r))
	return best


func _find_adjacent_enemy(unit: UnitState) -> UnitState:
	for neighbor_value in _neighbors(unit.q, unit.r):
		var neighbor: Vector2i = neighbor_value
		var occupant := _get_unit_at(neighbor.x, neighbor.y)
		if occupant != null and occupant.team != unit.team and _is_unit_alive(occupant):
			return occupant
	return null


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
		_check_battle_state()
	_update_unit_labels()


func _move_unit_to(unit: UnitState, q: int, r: int) -> void:
	unit.q = q
	unit.r = r
	unit.node.position = _unit_world_position(q, r)
	_focus_camera_on_unit(unit)
	_update_unit_labels()


func _focus_camera_on_unit(unit: UnitState) -> void:
	var world_position := _unit_world_position(unit.q, unit.r)
	var tween: Tween = create_tween()
	tween.set_trans(Tween.TRANS_SINE)
	tween.set_ease(Tween.EASE_OUT)
	tween.tween_property(camera_rig, "position", Vector3(world_position.x, 0.0, world_position.z), 0.35)


func _handle_world_click(screen_position: Vector2) -> void:
	var query := PhysicsRayQueryParameters3D.new()
	query.from = camera.project_ray_origin(screen_position)
	query.to = query.from + camera.project_ray_normal(screen_position) * 120.0
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var result: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if result.is_empty():
		return

	var collider: Variant = result["collider"]
	if collider == null or not (collider is Area3D):
		return

	var area: Area3D = collider
	var kind := str(area.get_meta("kind", ""))
	if kind == "tile":
		_on_tile_clicked(str(area.get_meta("tile_key", "")))
	elif kind == "unit":
		_on_unit_clicked(str(area.get_meta("unit_id", "")))


func _on_tile_clicked(tile_key: String) -> void:
	if active_unit == null or active_unit.team != PLAYER_TEAM:
		return

	if selected_action == "move":
		if not reachable_tiles.has(tile_key):
			return
		var cost: int = int(reachable_tiles[tile_key])
		if cost <= 0 or cost > active_unit.ap:
			return
		var tile := _get_tile_from_key(tile_key)
		if tile == null:
			return
		active_unit.ap -= cost
		_move_unit_to(active_unit, tile.q, tile.r)
		selected_action = ""
		_reset_highlights()
		_update_info_panel()
		if active_unit.ap <= 0:
			_end_active_turn()
		return

	if selected_action == "strike":
		return


func _on_unit_clicked(unit_id: String) -> void:
	var unit := _get_unit_by_id(unit_id)
	if unit == null or not _is_unit_alive(unit):
		return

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
		_reset_highlights()
		_update_info_panel()
		if active_unit != null and active_unit.ap <= 0:
			_end_active_turn()
		return

	if unit.team == PLAYER_TEAM and unit.paused_waiting:
		return

	if active_unit.team == PLAYER_TEAM:
		_focus_camera_on_unit(unit)


func _on_unit_icon_pressed(unit_id: String) -> void:
	var unit := _get_unit_by_id(unit_id)
	if unit == null or not _is_unit_alive(unit):
		return

	if active_unit == null and unit.paused_waiting:
		_start_turn(unit)
	else:
		_focus_camera_on_unit(unit)


func _on_move_pressed() -> void:
	if active_unit == null or active_unit.team != PLAYER_TEAM:
		return
	selected_action = "move"
	skill_panel.visible = false
	reachable_tiles = _compute_reachable_tiles(active_unit, active_unit.ap)
	_apply_move_highlights()
	message_label.text = "Move mode: blue tiles are reachable, gray tiles are blocked."


func _on_skill_pressed() -> void:
	if active_unit == null or active_unit.team != PLAYER_TEAM:
		return
	selected_action = ""
	_reset_highlights()
	skill_panel.visible = true
	message_label.text = "Skill panel opened. Strike costs 1 AP and hits an adjacent enemy."


func _on_strike_pressed() -> void:
	if active_unit == null or active_unit.team != PLAYER_TEAM:
		return
	if active_unit.ap <= 0:
		return
	selected_action = "strike"
	skill_panel.visible = true
	_apply_strike_highlights()
	message_label.text = "Strike mode: click an adjacent enemy to attack."


func _on_cancel_skill_pressed() -> void:
	selected_action = ""
	skill_panel.visible = false
	_reset_highlights()
	message_label.text = "Skill selection cancelled."


func _on_pause_pressed() -> void:
	if active_unit == null or active_unit.team != PLAYER_TEAM:
		return
	active_unit.paused_waiting = true
	active_unit.progress = 0.0
	message_label.text = "%s paused. Click its portrait or unit to resume later." % active_unit.name
	_end_active_turn(false)


func _on_end_turn_pressed() -> void:
	_end_active_turn()


func _end_active_turn(requeue: bool = true) -> void:
	if active_unit == null:
		return

	if requeue and active_unit.can_act and _is_unit_alive(active_unit):
		active_unit.progress = ACTION_BAR_MAX
		active_unit.paused_waiting = false

	selected_action = ""
	_reset_highlights()
	skill_panel.visible = false
	active_unit = null
	_hide_action_ui()
	_update_info_panel()


func _compute_reachable_tiles(unit: UnitState, max_ap: int) -> Dictionary:
	var frontier: Array[Vector2i] = [Vector2i(unit.q, unit.r)]
	var costs: Dictionary = {_tile_key(unit.q, unit.r): 0}

	while not frontier.is_empty():
		var current: Vector2i = frontier.pop_front()
		var current_cost: int = int(costs[_tile_key(current.x, current.y)])
		for neighbor_value in _neighbors(current.x, current.y):
			var neighbor: Vector2i = neighbor_value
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


func _apply_move_highlights() -> void:
	for tile_key_value in tiles.keys():
		var tile_key: String = str(tile_key_value)
		var tile := tiles[tile_key] as TileState
		if reachable_tiles.has(tile_key):
			var cost: int = int(reachable_tiles[tile_key])
			if cost == 0:
				_set_tile_color(tile, TILE_ACTIVE_COLOR)
			else:
				_set_tile_color(tile, TILE_REACHABLE_COLOR)
		else:
			_set_tile_color(tile, TILE_BLOCKED_COLOR)


func _apply_strike_highlights() -> void:
	for tile_key_value in tiles.keys():
		var tile_key: String = str(tile_key_value)
		var tile := tiles[tile_key] as TileState
		_set_tile_color(tile, TILE_BLOCKED_COLOR)

	for neighbor_value in _neighbors(active_unit.q, active_unit.r):
		var neighbor: Vector2i = neighbor_value
		var tile := _get_tile(neighbor.x, neighbor.y)
		if tile == null:
			continue
		var occupant := _get_unit_at(neighbor.x, neighbor.y)
		if occupant != null and occupant.team != active_unit.team:
			_set_tile_color(tile, TILE_TARGET_COLOR)

	var current_tile := _get_tile(active_unit.q, active_unit.r)
	if current_tile != null:
		_set_tile_color(current_tile, TILE_ACTIVE_COLOR)


func _reset_highlights() -> void:
	reachable_tiles.clear()
	for tile_value in tiles.values():
		var tile: TileState = tile_value
		_set_tile_color(tile, TILE_DEFAULT_COLOR)


func _show_command_ui() -> void:
	move_button.visible = true
	skill_button.visible = true
	pause_button.visible = true
	end_turn_button.visible = true
	skill_panel.visible = false


func _hide_action_ui() -> void:
	move_button.visible = false
	skill_button.visible = false
	pause_button.visible = false
	end_turn_button.visible = false
	skill_panel.visible = false


func _update_info_panel() -> void:
	if active_unit == null:
		turn_label.text = "Waiting For Turn"
		unit_label.text = "No Active Unit"
		ap_label.text = "AP: -"
		info_label.text = "Action bar keeps moving until a unit reaches the left side.\nPaused player units can be resumed by clicking their portrait or unit."
		return

	turn_label.text = "Current Turn: %s" % active_unit.name
	unit_label.text = "Team: %s | HP: %d" % [active_unit.team.capitalize(), active_unit.hp]
	ap_label.text = "AP: %d / %d" % [active_unit.ap, active_unit.ap_max]
	info_label.text = "Move spends 1 AP per hex.\nStrike spends 1 AP on an adjacent enemy.\nPause keeps the unit ready on the left side."


func _update_action_bar_icons() -> void:
	var track_width: float = max(action_bar_track.size.x - 64.0, 1.0)
	var left_slot: int = 0
	for unit in units:
		if unit.icon == null:
			continue

		if not _is_unit_alive(unit):
			unit.icon.visible = false
			continue

		unit.icon.visible = true
		unit.icon.text = "%s\n%d" % [unit.name.substr(0, 1), unit.ap if unit == active_unit else unit.ap_max]
		unit.icon.disabled = false

		if unit.paused_waiting:
			unit.icon.position = Vector2(4.0 + left_slot * 64.0, 10.0)
			unit.icon.modulate = unit.color.lightened(0.2)
			left_slot += 1
			continue

		var x: float = clamp(unit.progress / ACTION_BAR_MAX, 0.0, 1.0) * track_width
		unit.icon.position = Vector2(x, 10.0)
		unit.icon.modulate = unit.color if unit != active_unit else Color.WHITE


func _update_unit_labels() -> void:
	for unit in units:
		if unit.label == null:
			continue
		if not _is_unit_alive(unit):
			unit.label.text = "%s\nDEFEATED" % unit.name
			continue
		var ap_value: int = unit.ap if unit == active_unit else unit.ap_max
		unit.label.text = "%s\nHP %d | AP %d" % [unit.name, unit.hp, ap_value]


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


func _team_has_living_units(team: String) -> bool:
	for unit in units:
		if unit.team == team and _is_unit_alive(unit):
			return true
	return false


func _is_unit_alive(unit: UnitState) -> bool:
	return unit.hp > 0


func _get_unit_at(q: int, r: int) -> UnitState:
	for unit in units:
		if _is_unit_alive(unit) and unit.q == q and unit.r == r:
			return unit
	return null


func _get_unit_by_id(unit_id: String) -> UnitState:
	for unit in units:
		if unit.id == unit_id:
			return unit
	return null


func _get_tile(q: int, r: int) -> TileState:
	return _get_tile_from_key(_tile_key(q, r))


func _get_tile_from_key(tile_key: String) -> TileState:
	if not tiles.has(tile_key):
		return null
	return tiles[tile_key]


func _hex_to_world(q: int, r: int) -> Vector3:
	var x: float = HEX_SIZE * sqrt(3.0) * (float(q) + float(r) * 0.5)
	var z: float = HEX_SIZE * 1.5 * float(r)
	return Vector3(x, 0.0, z)


func _unit_world_position(q: int, r: int) -> Vector3:
	return _hex_to_world(q, r)


func _neighbors(q: int, r: int) -> Array[Vector2i]:
	return [
		Vector2i(q + 1, r),
		Vector2i(q - 1, r),
		Vector2i(q, r + 1),
		Vector2i(q, r - 1),
		Vector2i(q + 1, r - 1),
		Vector2i(q - 1, r + 1)
	]


func _hex_distance(q1: int, r1: int, q2: int, r2: int) -> int:
	var dq: int = q1 - q2
	var dr: int = r1 - r2
	var ds: int = (-q1 - r1) - (-q2 - r2)
	return int((abs(dq) + abs(dr) + abs(ds)) / 2)


func _tile_key(q: int, r: int) -> String:
	return "%d,%d" % [q, r]


func _make_tile_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	return material


func _make_unit_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.45
	material.metallic = 0.05
	return material


func _set_tile_color(tile: TileState, color: Color) -> void:
	tile.mesh.material_override = _make_tile_material(color)
