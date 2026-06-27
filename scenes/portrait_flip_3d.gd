extends Node3D

# 立绘切换方式：淡入淡出或硬币式旋转。
enum TransitionMode { FADE, ROTATE }

# 可在检查器里配置的图片列表和过渡参数。
@export var image_paths: PackedStringArray = PackedStringArray([
	"res://assets/characters/7.png",
	"res://assets/characters/5.png",
	"res://assets/characters/11.png"
])
@export var transition_mode: TransitionMode = TransitionMode.FADE
@export_range(0.0, 0.2, 0.001) var outline_width: float = 0.08
@export_range(1.0, 1.2, 0.001) var outline_scale: float = 1.0
@export_range(0.0, 1.0, 0.01) var alpha_cutoff: float = 0.68
@export_range(0.1, 4.0, 0.05) var transition_duration: float = 0.45
@export_range(90.0, 180.0, 1.0) var rotate_angle_degrees: float = 180.0

# 场景节点引用：当前立绘和下一张立绘各有图片层与描边层。
@onready var camera: Camera3D = $Camera3D
@onready var current_root: Node3D = $CurrentRoot
@onready var next_root: Node3D = $NextRoot
@onready var current_card: MeshInstance3D = $CurrentRoot/Card
@onready var current_outline: MeshInstance3D = $CurrentRoot/Outline
@onready var next_card: MeshInstance3D = $NextRoot/Card
@onready var next_outline: MeshInstance3D = $NextRoot/Outline
@onready var status_label: Label = $CanvasLayer/UI/Panel/StatusLabel

# 运行时图片、索引和过渡状态。
var textures: Array[Texture2D] = []
var current_index: int = 0
var next_index: int = 0
var transitioning := false
var rotate_swapped := false

var _current_card_material: StandardMaterial3D
var _next_card_material: StandardMaterial3D
var _current_outline_material: ShaderMaterial
var _next_outline_material: ShaderMaterial
var _outline_shader: Shader
var _current_mode_name := ""


# 初始化 3D 展示环境、材质和第一张图片。
func _ready() -> void:
	$CanvasLayer/UI.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$CanvasLayer/UI/Panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_scene()
	_load_textures()
	_setup_materials()
	_show_current_image()
	_update_status()


# 点击场景切换到下一张图片。
func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		advance_image()


# 根据当前过渡模式启动下一张图片的切换动画。
func advance_image() -> void:
	if transitioning or textures.size() <= 1:
		return

	transitioning = true
	next_index = (current_index + 1) % textures.size()
	_apply_texture_pair(current_index, next_index)

	match transition_mode:
		TransitionMode.FADE:
			transitioning = true
			_prepare_fade_transition()
			_run_fade_transition()
		TransitionMode.ROTATE:
			transitioning = true
			_prepare_rotate_transition()
			_run_rotate_transition()


# 淡入淡出：当前图透明度降为 0，下一张图升为 1。
func _run_fade_transition() -> void:
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_SINE)
	tween.set_ease(Tween.EASE_IN_OUT)
	tween.parallel().tween_property(_current_card_material, "albedo_color:a", 0.0, transition_duration)
	tween.parallel().tween_property(_current_outline_material, "shader_parameter/outline_opacity", 0.0, transition_duration)
	tween.parallel().tween_property(_next_card_material, "albedo_color:a", 1.0, transition_duration)
	tween.parallel().tween_property(_next_outline_material, "shader_parameter/outline_opacity", 1.0, transition_duration)
	tween.tween_callback(_finish_fade_transition)


# 旋转过渡：两张图像硬币两面一样绕 Y 轴翻转。
func _run_rotate_transition() -> void:
	var start_y := current_root.rotation.y
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_SINE)
	tween.set_ease(Tween.EASE_IN_OUT)
	tween.tween_method(_set_rotate_transition, 0.0, 1.0, transition_duration)
	tween.tween_callback(_finish_rotate_transition)
	current_root.rotation.y = start_y
	next_root.rotation.y = start_y + PI
	_current_card_material.albedo_color.a = 1.0
	_current_outline_material.set_shader_parameter("outline_opacity", 1.0)
	_next_card_material.albedo_color.a = 1.0
	_next_outline_material.set_shader_parameter("outline_opacity", 1.0)
	current_root.visible = true
	next_root.visible = true
	rotate_swapped = false
	_current_mode_name = "Rotate"


# 旋转动画的每帧插值；转到一半后隐藏旧面，避免看到背面图像。
func _set_rotate_transition(t: float) -> void:
	var delta := deg_to_rad(rotate_angle_degrees)
	current_root.rotation.y = lerp(0.0, delta, t)
	next_root.rotation.y = current_root.rotation.y + PI

	if not rotate_swapped and t >= 0.5:
		rotate_swapped = true
		current_root.visible = false
		next_root.visible = true


# 旋转结束后把下一张图变成当前图，并重置节点状态。
func _finish_rotate_transition() -> void:
	current_index = next_index
	current_root.rotation.y = 0.0
	next_root.rotation.y = 0.0
	_show_current_image()
	transitioning = false
	_update_status()


# 淡入淡出结束后同步当前图片索引。
func _finish_fade_transition() -> void:
	current_index = next_index
	_show_current_image()
	transitioning = false
	_update_status()


# 搭建相机、灯光、背景环境、卡片网格和材质。
func _build_scene() -> void:
	camera.position = Vector3(0, 0.15, 4.2)
	camera.look_at(Vector3(0, 0, 0), Vector3.UP)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-30, 35, 0)
	light.light_energy = 2.0
	add_child(light)

	var ambient := Environment.new()
	ambient.background_mode = Environment.BG_COLOR
	ambient.background_color = Color("#101418")
	ambient.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	ambient.ambient_light_color = Color(0.7, 0.7, 0.75)
	ambient.ambient_light_energy = 0.9
	var env := WorldEnvironment.new()
	env.environment = ambient
	add_child(env)

	var mesh := QuadMesh.new()
	mesh.size = Vector2(2.2, 3.0)
	current_card.mesh = mesh.duplicate()
	current_outline.mesh = mesh.duplicate()
	next_card.mesh = mesh.duplicate()
	next_outline.mesh = mesh.duplicate()
	current_card.position = Vector3(0, 0, 0.01)
	current_outline.position = Vector3(0, 0, 0.009)
	next_card.position = Vector3(0, 0, 0.01)
	next_outline.position = Vector3(0, 0, 0.009)
	current_outline.scale = Vector3(outline_scale, outline_scale, 1.0)
	next_outline.scale = Vector3(outline_scale, outline_scale, 1.0)

	_outline_shader = _build_outline_shader()
	_current_card_material = _create_card_material()
	_next_card_material = _create_card_material()
	_current_outline_material = _create_outline_material()
	_next_outline_material = _create_outline_material()
	current_card.material_override = _current_card_material
	next_card.material_override = _next_card_material
	current_outline.material_override = _current_outline_material
	next_outline.material_override = _next_outline_material


# 描边 Shader 会读取 PNG alpha，只在立绘外轮廓区域生成白边。
func _build_outline_shader() -> Shader:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, cull_back, depth_prepass_alpha;

uniform sampler2D tex : source_color, filter_linear_mipmap;
uniform float alpha_cutoff = 0.08;
uniform float outline_width = 0.012;
uniform float outline_opacity = 1.0;

void fragment() {
	vec2 pixel = vec2(1.0) / vec2(textureSize(tex, 0));
	float a = texture(tex, UV).a;
	if (a >= alpha_cutoff) {
		discard;
	}

	float max_alpha = 0.0;
	float sum_alpha = 0.0;
	float sample_count = 0.0;
	vec2 offset = pixel * outline_width * 96.0;
	for (int i = 0; i < 16; i++) {
		float angle = TAU * float(i) / 16.0;
		vec2 dir = vec2(cos(angle), sin(angle));
		for (int step = 1; step <= 4; step++) {
			vec2 sample_uv = clamp(UV + dir * offset * float(step), vec2(0.0), vec2(1.0));
			float sample_alpha = texture(tex, sample_uv).a;
			max_alpha = max(max_alpha, sample_alpha);
			sum_alpha += sample_alpha;
			sample_count += 1.0;
		}
	}

	float avg_alpha = sum_alpha / max(sample_count, 1.0);
	float outline_alpha = smoothstep(alpha_cutoff, 1.0, max_alpha) * 0.7 + smoothstep(alpha_cutoff, 1.0, avg_alpha) * 0.3;
	outline_alpha = clamp(outline_alpha * outline_opacity, 0.0, 1.0);
	if (outline_alpha <= 0.0) {
		discard;
	}

	ALBEDO = vec3(1.0, 1.0, 1.0);
	ALPHA = outline_alpha;
}
"""
	return shader


# 图片本体材质，使用透明混合来支持 PNG alpha。
func _create_card_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_BACK
	material.no_depth_test = false
	material.albedo_color = Color(1, 1, 1, 1)
	return material


# 描边材质，把宽度、透明阈值和透明度参数传给 Shader。
func _create_outline_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = _outline_shader
	material.render_priority = 1
	material.set_shader_parameter("alpha_cutoff", alpha_cutoff)
	material.set_shader_parameter("outline_width", outline_width)
	material.set_shader_parameter("outline_opacity", 1.0)
	return material


# 根据 image_paths 加载所有可用图片资源。
func _load_textures() -> void:
	textures.clear()
	for path in image_paths:
		if path == "":
			continue
		var texture := load(path)
		if texture is Texture2D:
			textures.append(texture)

	if textures.is_empty():
		push_warning("No valid textures found in image_paths.")


# 初始化当前层和下一层的透明度。
func _setup_materials() -> void:
	_current_card_material.albedo_color.a = 1.0
	_next_card_material.albedo_color.a = 0.0
	_current_outline_material.set_shader_parameter("outline_opacity", 1.0)
	_next_outline_material.set_shader_parameter("outline_opacity", 0.0)


# 显示当前图片，并把下一层隐藏起来。
func _show_current_image() -> void:
	if textures.is_empty():
		return

	var tex := textures[current_index]
	_set_material_texture(_current_card_material, tex)
	_set_material_texture(_current_outline_material, tex)
	_set_material_texture(_next_card_material, tex)
	_set_material_texture(_next_outline_material, tex)
	_current_card_material.albedo_color.a = 1.0
	_current_outline_material.set_shader_parameter("outline_opacity", 1.0)
	_next_card_material.albedo_color.a = 0.0
	_next_outline_material.set_shader_parameter("outline_opacity", 0.0)
	current_root.visible = true
	next_root.visible = false


# 准备淡入淡出所需的下一张图材质和透明度。
func _prepare_fade_transition() -> void:
	var tex := textures[next_index]
	_set_material_texture(_next_card_material, tex)
	_set_material_texture(_next_outline_material, tex)
	current_root.visible = true
	next_root.visible = true
	_next_card_material.albedo_color.a = 0.0
	_next_outline_material.set_shader_parameter("outline_opacity", 0.0)


# 准备旋转所需的下一张图材质和初始背面角度。
func _prepare_rotate_transition() -> void:
	var tex := textures[next_index]
	_set_material_texture(_next_card_material, tex)
	_set_material_texture(_next_outline_material, tex)
	current_root.visible = true
	next_root.visible = true
	next_root.rotation.y = current_root.rotation.y + PI
	_next_card_material.albedo_color.a = 1.0
	_next_outline_material.set_shader_parameter("outline_opacity", 1.0)


# 同时设置当前层和下一层纹理，保证过渡期间两张图都可见。
func _apply_texture_pair(from_index: int, to_index: int) -> void:
	if textures.is_empty():
		return
	_set_material_texture(_current_card_material, textures[from_index])
	_set_material_texture(_current_outline_material, textures[from_index])
	_set_material_texture(_next_card_material, textures[to_index])
	_set_material_texture(_next_outline_material, textures[to_index])


# 兼容标准材质和 ShaderMaterial 的贴图设置。
func _set_material_texture(material: Material, texture: Texture2D) -> void:
	if material is StandardMaterial3D:
		(material as StandardMaterial3D).albedo_texture = texture
	elif material is ShaderMaterial:
		(material as ShaderMaterial).set_shader_parameter("tex", texture)


# 更新左下角状态文字，显示模式和当前图片序号。
func _update_status() -> void:
	var mode_text := "Fade" if transition_mode == TransitionMode.FADE else "Rotate"
	status_label.text = "%s | Image %d / %d" % [mode_text, current_index + 1, textures.size()]
