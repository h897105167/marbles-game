extends Control

# 对话运行状态：保存 JSON 读出的对话、当前索引和动态生成的选项按钮。
var dialogues: Array[Dictionary] = []
var dialogue_index: int = 0
var option_buttons: Array[Button] = []
const DIALOGUE_JSON_PATH := "res://assets/dialogues/demo_dialogue.json"

# 对话 UI 节点引用。
@onready var background_label: Label = $GameLayer/CenterContainer/VBoxContainer/StatusLabel
@onready var speaker_label: Label = $DialogueLayer/DialogueBox/HBoxContainer/ContentPanel/VBoxContainer/SpeakerLabel
@onready var content_label: RichTextLabel = $DialogueLayer/DialogueBox/HBoxContainer/ContentPanel/VBoxContainer/ContentLabel
@onready var portrait_panel: PanelContainer = $DialogueLayer/DialogueBox/HBoxContainer/PortraitPanel
@onready var portrait_name: Label = $DialogueLayer/DialogueBox/HBoxContainer/PortraitPanel/PortraitCenter/PortraitName
@onready var options_box: VBoxContainer = $DialogueLayer/DialogueBox/HBoxContainer/ContentPanel/VBoxContainer/OptionsBox
@onready var dialogue_box: Control = $DialogueLayer/DialogueBox


# 初始化对话框点击区域，读取 JSON，并显示第一句。
func _ready() -> void:
	dialogue_box.mouse_filter = Control.MOUSE_FILTER_STOP
	dialogue_box.gui_input.connect(_on_dialogue_box_gui_input)
	_make_dialogue_box_click_through(dialogue_box)
	_load_dialogues()
	_show_current_dialogue()


# 点击对话框任意位置推进文本。
func _on_dialogue_box_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		advance_dialogue()


# 子控件不拦截鼠标，让整个对话框区域都能响应点击；按钮例外。
func _make_dialogue_box_click_through(node: Node) -> void:
	for child in node.get_children():
		if child is BaseButton:
			continue
		if child is Control:
			child.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_make_dialogue_box_click_through(child)


# 推进到下一句；如果当前句有选项，则必须先选择分支。
func advance_dialogue() -> void:
	var current: Dictionary = _get_current_entry()
	if current.is_empty():
		return

	if current.get("options", []).size() > 0:
		return

	dialogue_index += 1
	if dialogue_index >= dialogues.size():
		dialogue_index = dialogues.size() - 1
		background_label.text = "Dialogue ended. Hook your game logic here."
		return

	_show_current_dialogue()


# 从 JSON 读取对话内容，读取失败时使用内置示例，保证场景能独立运行。
func _load_dialogues() -> void:
	var default_dialogues: Array[Dictionary] = [
		{
			"speaker": "Aileen",
			"text": "I finally found you. This is a standard galgame-style dialogue scene.",
			"portrait_color": "#5E8CFF",
			"options": []
		},
		{
			"speaker": "Mira",
			"text": "You read the JSON file first, then use this scene to render the conversation.",
			"portrait_color": "#FF8A65",
			"options": []
		}
	]

	if not FileAccess.file_exists(DIALOGUE_JSON_PATH):
		dialogues = default_dialogues
		return

	var file: FileAccess = FileAccess.open(DIALOGUE_JSON_PATH, FileAccess.READ)
	if file == null:
		dialogues = default_dialogues
		return

	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_ARRAY:
		dialogues = default_dialogues
		return

	dialogues = []
	for item in parsed:
		if item is Dictionary:
			dialogues.append(item)

	if dialogues.is_empty():
		dialogues = default_dialogues


# 安全获取当前对话条目，避免索引越界。
func _get_current_entry() -> Dictionary:
	if dialogue_index < 0 or dialogue_index >= dialogues.size():
		return {}
	return dialogues[dialogue_index]


# 把当前对话条目渲染到说话人、文本、头像颜色和选项列表上。
func _show_current_dialogue() -> void:
	var entry: Dictionary = _get_current_entry()
	if entry.is_empty():
		return

	speaker_label.text = str(entry.get("speaker", ""))
	content_label.text = str(entry.get("text", ""))
	portrait_panel.modulate = Color.from_string(str(entry.get("portrait_color", "#FFFFFF")), Color.WHITE)
	portrait_name.text = str(entry.get("speaker", ""))
	_clear_options()
	_show_options(entry.get("options", []))
	background_label.text = "Click the dialogue box to continue."


# 清空上一句遗留的选项按钮。
func _clear_options() -> void:
	for button in option_buttons:
		button.queue_free()
	option_buttons.clear()


# 根据 JSON 中的 options 动态创建分支按钮。
func _show_options(options: Array) -> void:
	for option_data_variant in options:
		if not (option_data_variant is Dictionary):
			continue
		var option_data: Dictionary = option_data_variant

		var button: Button = Button.new()
		button.text = str(option_data.get("label", ""))
		button.custom_minimum_size = Vector2(0, 52)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_on_option_pressed.bind(int(option_data.get("next", dialogue_index))))
		options_box.add_child(button)
		option_buttons.append(button)


# 点击选项后跳转到指定对话索引。
func _on_option_pressed(next_index: int) -> void:
	dialogue_index = clamp(next_index, 0, dialogues.size() - 1)
	_show_current_dialogue()
