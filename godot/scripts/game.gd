extends Node3D

const PLAYER_SCRIPT = preload("res://scripts/player.gd")
const MOB_SCRIPT = preload("res://scripts/mob.gd")
const NETWORK_AVATAR_SCRIPT = preload("res://scripts/network_avatar.gd")
const SAVE_PATH := "user://blockbound_world.cfg"

var world: VoxelWorld
var player: VoxelPlayer
var sun: DirectionalLight3D
var world_environment: WorldEnvironment
var environment_resource: Environment
var canvas: CanvasLayer
var ui_root: Control
var menu_root: Control
var hud_root: Control
var modal_root: Control
var status_label: Label
var network_label: Label
var crosshair_label: Label
var hotbar_box: HBoxContainer
var hotbar_buttons: Array[Button] = []
var touch_root: Control
var sky_shader_material: ShaderMaterial
var _sky_update_timer := 0.0
var playing := false
var ui_modal_open := false
var selected_slot := 0
var hotbar_items: Array[int] = [
	VoxelWorld.DIRT, VoxelWorld.STONE, VoxelWorld.SAND, VoxelWorld.LOG,
	VoxelWorld.LEAVES, VoxelWorld.PLANKS, VoxelWorld.CRAFTING_TABLE,
	VoxelWorld.FURNACE, VoxelWorld.POLISHED_STONE, VoxelWorld.BRICKS,
	VoxelWorld.LANTERN, VoxelWorld.CHEST, VoxelWorld.OBSIDIAN,
	VoxelWorld.WOOD_PICKAXE, VoxelWorld.STONE_PICKAXE, VoxelWorld.IRON_PICKAXE,
	VoxelWorld.WOODEN_SWORD, VoxelWorld.STONE_SWORD, VoxelWorld.IRON_SWORD
]
var inventory: Dictionary = {}
var mobs: Array[Node] = []
var health := 100.0
var day_time := 0.24
var day_length := 720.0
var spawn_timer := 0.0
var save_timer := 0.0
var hud_timer := 0.0
var seed_value := 481516
var settings := {
	"preset": 1,
	"render_distance": 3,
	"fov": 78.0,
	"sensitivity": 0.0021,
	"shadows": true,
	"fullscreen": false,
	"pixel_textures": true,
	"vsync": true,
	"gravity": 22.0,
	"music_volume": 0.7,
	"resolution": 1,
	"render_scale": 0.80,
	"glow": false,
	"clouds": true,
	"shadow_distance": 55.0
}
var waiting_rebind := ""
var waiting_button: Button
var _saved_edits: Array = []
var _saved_player_position := Vector3(0, 30, 0)
var _has_saved_player_position := false
var safe_spawn_position := Vector3(0.5, 35.0, 0.5)
var settings_config := ConfigFile.new()
var remote_players: Dictionary = {}
var network_address_input: LineEdit
var network_feedback_label: Label
var remote_player_positions: Dictionary = {}
var remote_player_health: Dictionary = {}
var remote_mobs: Dictionary = {}
var _network_status := "Offline"
var _network_sync_timer := 0.0
var _network_mob_timer := 0.0
const MULTIPLAYER_PORT := 24800
const MULTIPLAYER_MAX_CLIENTS := 8

const ACTIONS := {
	"move_forward": ["Move forward", KEY_W],
	"move_back": ["Move backward", KEY_S],
	"move_left": ["Move left", KEY_A],
	"move_right": ["Move right", KEY_D],
	"jump": ["Jump", KEY_SPACE],
	"sprint": ["Sprint", KEY_SHIFT],
	"craft": ["Crafting", KEY_E],
	"attack": ["Attack mob", KEY_F],
	"slot_next": ["Next hotbar item", KEY_BRACKETRIGHT],
	"slot_prev": ["Previous hotbar item", KEY_BRACKETLEFT]
}


func _ready() -> void:
	_setup_input_map()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	if OS.has_feature("android") or OS.has_feature("ios"):
		settings.render_distance = 3
	_load_settings()
	_load_saved_world()
	_create_environment()
	_create_world_and_player()
	_build_ui()
	_apply_settings()
	_show_main_menu()
	get_tree().auto_accept_quit = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_game()
		get_tree().quit()


func _input(event: InputEvent) -> void:
	if waiting_rebind.is_empty():
		if event.is_action_pressed("pause") and playing:
			_toggle_pause()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("craft") and playing and not ui_modal_open:
			_open_crafting()
			get_viewport().set_input_as_handled()
		return

	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		if key_event.keycode == KEY_ESCAPE:
			waiting_rebind = ""
			if is_instance_valid(waiting_button):
				waiting_button.text = "Cancelled"
		else:
			_rebind_action(waiting_rebind, key_event)
			if is_instance_valid(waiting_button):
				waiting_button.text = _key_name(key_event)
			waiting_rebind = ""
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not playing:
		return
	day_time = fposmod(day_time + delta / day_length, 1.0)
	_update_day_night()
	spawn_timer -= delta
	if spawn_timer <= 0.0:
		if not _network_session_active() or multiplayer.is_server():
			_spawn_nearby_mob()
		spawn_timer = 7.5
	_sync_multiplayer(delta)
	save_timer += delta
	if save_timer >= 60.0:
		save_timer = 0.0
		save_game()
	hud_timer -= delta
	if hud_timer <= 0.0:
		hud_timer = 0.2
		_update_hud()


func _setup_input_map() -> void:
	_add_key_action("move_forward", KEY_W)
	_add_key_action("move_back", KEY_S)
	_add_key_action("move_left", KEY_A)
	_add_key_action("move_right", KEY_D)
	_add_key_action("jump", KEY_SPACE)
	_add_key_action("sprint", KEY_SHIFT)
	_add_key_action("craft", KEY_E)
	_add_key_action("attack", KEY_F)
	_add_key_action("slot_next", KEY_BRACKETRIGHT)
	_add_key_action("slot_prev", KEY_BRACKETLEFT)
	_add_key_action("pause", KEY_ESCAPE)
	_add_key_action("slot_1", KEY_1)
	_add_key_action("slot_2", KEY_2)
	_add_key_action("slot_3", KEY_3)
	_add_key_action("slot_4", KEY_4)
	_add_key_action("slot_5", KEY_5)
	_add_key_action("slot_6", KEY_6)
	_add_key_action("slot_7", KEY_7)
	_add_key_action("slot_8", KEY_8)
	_add_key_action("slot_9", KEY_9)
	_add_mouse_action("mine", MOUSE_BUTTON_LEFT)
	_add_mouse_action("place", MOUSE_BUTTON_RIGHT)
	for action in ACTIONS.keys():
		if not InputMap.has_action(action):
			InputMap.add_action(action)


func _add_key_action(action: String, key: int) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var event := InputEventKey.new()
	event.physical_keycode = key
	if not InputMap.action_has_event(action, event):
		InputMap.action_add_event(action, event)


func _add_mouse_action(action: String, button: int) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var event := InputEventMouseButton.new()
	event.button_index = button
	if not InputMap.action_has_event(action, event):
		InputMap.action_add_event(action, event)


func _rebind_action(action: String, event: InputEventKey) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	InputMap.action_erase_events(action)
	var duplicate := event.duplicate() as InputEventKey
	duplicate.physical_keycode = event.physical_keycode
	duplicate.keycode = event.keycode
	InputMap.action_add_event(action, duplicate)
	settings_config.set_value("controls", action, int(duplicate.physical_keycode))
	settings_config.save(SAVE_PATH)


func _load_saved_world() -> void:
	var config := ConfigFile.new()
	if config.load(SAVE_PATH) != OK:
		inventory = {
			VoxelWorld.DIRT: 24, VoxelWorld.STONE: 16, VoxelWorld.SAND: 8,
			VoxelWorld.LOG: 6, VoxelWorld.LEAVES: 0, VoxelWorld.PLANKS: 0,
			VoxelWorld.CRAFTING_TABLE: 0, VoxelWorld.WOOD_PICKAXE: 0,
			VoxelWorld.STICK: 0, VoxelWorld.COAL: 0, VoxelWorld.IRON_INGOT: 0, VoxelWorld.FURNACE: 0,
			VoxelWorld.RAW_MEAT: 0, VoxelWorld.WOOL: 0
		}
		return
	seed_value = int(config.get_value("world", "seed", seed_value))
	day_time = float(config.get_value("world", "day_time", day_time))
	for row in config.get_value("world", "edits", []):
		if row is Array and row.size() == 4:
			# Edits are imported after the world node is created.
			_saved_edits.append(row)
	var counts: Array = config.get_value("player", "inventory", [])
	if counts.size() > 0:
		for id in range(counts.size()):
			inventory[id] = int(counts[id])
	else:
		inventory = {VoxelWorld.DIRT: 24, VoxelWorld.STONE: 16, VoxelWorld.LOG: 6}
	_has_saved_player_position = config.has_section_key("player", "position")
	_saved_player_position = config.get_value("player", "position", Vector3(0, 30, 0))
	health = float(config.get_value("player", "health", 100.0))
	_load_control_bindings(config)



func _load_control_bindings(config: ConfigFile) -> void:
	for action in ACTIONS.keys():
		var keycode := int(config.get_value("controls", action, ACTIONS[action][1]))
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		InputMap.action_erase_events(action)
		var event := InputEventKey.new()
		event.physical_keycode = keycode
		InputMap.action_add_event(action, event)


func _load_settings() -> void:
	settings_config.load(SAVE_PATH)
	for key in settings.keys():
		settings[key] = settings_config.get_value("settings", key, settings[key])


func _create_environment() -> void:
	world_environment = WorldEnvironment.new()
	environment_resource = Environment.new()
	environment_resource.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL

	var sky_shader := Shader.new()
	sky_shader.code = """
shader_type sky;
render_mode use_half_res_pass;

uniform vec3 zenith : source_color = vec3(0.12, 0.34, 0.68);
uniform vec3 horizon : source_color = vec3(0.70, 0.82, 0.94);
uniform vec3 night_zenith : source_color = vec3(0.008, 0.014, 0.045);
uniform vec3 night_horizon : source_color = vec3(0.045, 0.065, 0.12);
uniform vec3 sun_color : source_color = vec3(1.0, 0.78, 0.52);
uniform vec3 sun_direction = vec3(0.0, 0.8, 0.2);
uniform float day_factor : hint_range(0.0, 1.0) = 1.0;
uniform float cloud_strength : hint_range(0.0, 1.0) = 0.65;
uniform float cloud_phase = 0.0;
uniform float cloud_coverage : hint_range(0.1, 0.95) = 0.56;

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash2(i);
	float b = hash2(i + vec2(1.0, 0.0));
	float c = hash2(i + vec2(0.0, 1.0));
	float d = hash2(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float value = 0.0;
	float amplitude = 0.5;
	for (int i = 0; i < 4; i++) {
		value += noise2(p) * amplitude;
		p *= 2.03;
		amplitude *= 0.5;
	}
	return value;
}

float hash3(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

vec3 make_sky_color(vec3 direction) {
	float elevation = smoothstep(-0.14, 0.80, direction.y);
	vec3 day_sky = mix(horizon, zenith, pow(elevation, 0.82));
	vec3 night_sky = mix(night_horizon, night_zenith, elevation);
	vec3 color = mix(night_sky, day_sky, day_factor);
	float sun_dot = max(dot(direction, normalize(sun_direction)), 0.0);
	float sun_disk = pow(sun_dot, 650.0);
	float sun_halo = pow(sun_dot, 30.0);
	color += sun_color * (sun_disk * 3.0 + sun_halo * 0.18) * day_factor;
	float stars = step(0.9986, hash3(floor(direction * 520.0)));
	stars *= smoothstep(-0.04, 0.28, direction.y);
	color += vec3(0.64, 0.76, 1.0) * stars * (1.0 - day_factor);
	return color;
}

void sky() {
	vec3 direction = normalize(EYEDIR);
	if (AT_CUBEMAP_PASS) {
		COLOR = make_sky_color(direction);
	} else if (AT_HALF_RES_PASS) {
		vec2 cloud_uv = direction.xz / max(direction.y + 0.18, 0.18);
		float cloud_noise = fbm(cloud_uv * 1.55 + vec2(cloud_phase, cloud_phase * 0.23));
		float cloud_mask = smoothstep(cloud_coverage, cloud_coverage + 0.18, cloud_noise);
		cloud_mask *= smoothstep(-0.02, 0.32, direction.y);
		COLOR = vec3(0.96, 0.98, 1.0);
		ALPHA = clamp(cloud_mask * cloud_strength, 0.0, 0.72);
	} else {
		vec3 color = make_sky_color(direction);
		COLOR = color + HALF_RES_COLOR.rgb * HALF_RES_COLOR.a * cloud_strength;
	}
}
"""
	sky_shader_material = ShaderMaterial.new()
	sky_shader_material.shader = sky_shader
	sky.sky_material = sky_shader_material
	sky_shader_material.set_shader_parameter("cloud_strength", 0.65)
	environment_resource.sky = sky
	environment_resource.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment_resource.ambient_light_color = Color(0.68, 0.75, 0.82)
	environment_resource.ambient_light_energy = 0.8
	environment_resource.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment_resource.glow_enabled = true
	environment_resource.glow_intensity = 0.35
	environment_resource.glow_bloom = 0.08
	environment_resource.adjustment_enabled = true
	environment_resource.adjustment_brightness = 1.0
	environment_resource.adjustment_contrast = 1.04
	environment_resource.adjustment_saturation = 1.08
	environment_resource.fog_enabled = true
	environment_resource.fog_light_color = Color(0.64, 0.76, 0.84)
	environment_resource.fog_density = 0.005
	environment_resource.fog_sun_scatter = 0.12
	world_environment.environment = environment_resource
	add_child(world_environment)

	sun = DirectionalLight3D.new()
	sun.name = "Sun and Moon"
	sun.rotation_degrees = Vector3(-48, -30, 0)
	sun.light_energy = 1.2
	sun.light_color = Color(1.0, 0.95, 0.83)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 75.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	add_child(sun)


func _create_world_and_player() -> void:
	world = VoxelWorld.new()
	world.name = "Infinite Voxel World"
	add_child(world)

	player = PLAYER_SCRIPT.new() as VoxelPlayer
	player.name = "Player"
	add_child(player)
	player.setup(self, world)
	player.global_position = Vector3(0.5, 36.0, 0.5)
	world.configure(player, seed_value, int(settings.render_distance))
	world.import_edits(_saved_edits)

	# Keep an existing save only when the saved feet position is above solid
	# terrain and inside the playable vertical range. Repair unsafe saves.
	var saved_position: Vector3 = _saved_player_position
	if _has_saved_player_position and absf(saved_position.x) < 10000000.0 and absf(saved_position.z) < 10000000.0 and world.is_safe_player_position(saved_position):
		player.global_position = saved_position
	else:
		var anchor := Vector2i.ZERO
		if _has_saved_player_position and absf(saved_position.x) < 10000000.0 and absf(saved_position.z) < 10000000.0:
			anchor = Vector2i(floori(saved_position.x), floori(saved_position.z))
		player.global_position = world.create_safe_spawn_pad(anchor)

	safe_spawn_position = player.global_position
	player.velocity = Vector3.ZERO
	player.health = clampf(health, 1.0, 100.0)

	# Desktop preloads a 5x5 chunk area; phones preload a 3x3 area.
	# All those chunks have collision before Play is enabled.
	var preload_radius := 1 if OS.has_feature("android") or OS.has_feature("ios") else 2
	world.prepare_initial_chunks(player.global_position, preload_radius)


func _build_ui() -> void:
	canvas = CanvasLayer.new()
	canvas.layer = 10
	add_child(canvas)
	ui_root = Control.new()
	ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(ui_root)
	_build_hud()
	_build_touch_controls()


func _build_hud() -> void:
	hud_root = Control.new()
	hud_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.add_child(hud_root)

	status_label = Label.new()
	status_label.position = Vector2(18, 16)
	status_label.add_theme_font_size_override("font_size", 17)
	status_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	status_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	status_label.add_theme_constant_override("shadow_offset_x", 2)
	status_label.add_theme_constant_override("shadow_offset_y", 2)
	hud_root.add_child(status_label)

	network_label = Label.new()
	network_label.position = Vector2(18, 39)
	network_label.add_theme_font_size_override("font_size", 13)
	network_label.add_theme_color_override("font_color", Color(0.80, 0.94, 0.72))
	network_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	network_label.add_theme_constant_override("shadow_offset_x", 1)
	network_label.add_theme_constant_override("shadow_offset_y", 1)
	network_label.visible = false
	hud_root.add_child(network_label)

	crosshair_label = Label.new()
	crosshair_label.text = "+"
	crosshair_label.add_theme_font_size_override("font_size", 26)
	crosshair_label.add_theme_color_override("font_color", Color.WHITE)
	crosshair_label.set_anchors_preset(Control.PRESET_CENTER)
	crosshair_label.position = Vector2(-7, -18)
	hud_root.add_child(crosshair_label)

	var hotbar_center := CenterContainer.new()
	hotbar_center.anchor_left = 0.0
	hotbar_center.anchor_right = 1.0
	hotbar_center.anchor_top = 1.0
	hotbar_center.anchor_bottom = 1.0
	hotbar_center.offset_top = -92
	hotbar_center.offset_bottom = -13
	hud_root.add_child(hotbar_center)
	hotbar_box = HBoxContainer.new()
	hotbar_box.add_theme_constant_override("separation", 5)
	hotbar_center.add_child(hotbar_box)
	for slot in range(9):
		var button := Button.new()
		button.custom_minimum_size = Vector2(72, 70)
		button.add_theme_font_size_override("font_size", 12)
		button.pressed.connect(_select_hotbar_offset.bind(slot))
		hotbar_box.add_child(button)
		hotbar_buttons.append(button)
	_update_hotbar()


func _build_touch_controls() -> void:
	touch_root = Control.new()
	touch_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	touch_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(touch_root)
	if not OS.has_feature("android") and not OS.has_feature("ios"):
		touch_root.visible = false
		return
	touch_root.visible = true

	var left_anchor := Control.new()
	left_anchor.anchor_left = 0.03
	left_anchor.anchor_top = 0.62
	left_anchor.anchor_right = 0.32
	left_anchor.anchor_bottom = 0.97
	touch_root.add_child(left_anchor)
	_make_touch_hold(left_anchor, "▲", "move_forward", Vector2(58, 0))
	_make_touch_hold(left_anchor, "◀", "move_left", Vector2(0, 62))
	_make_touch_hold(left_anchor, "▼", "move_back", Vector2(58, 62))
	_make_touch_hold(left_anchor, "▶", "move_right", Vector2(116, 62))

	var right_anchor := Control.new()
	right_anchor.anchor_left = 0.70
	right_anchor.anchor_top = 0.62
	right_anchor.anchor_right = 0.98
	right_anchor.anchor_bottom = 0.98
	touch_root.add_child(right_anchor)
	_make_touch_press(right_anchor, "MINE", func(): player.mine_target(), Vector2(0, 0))
	_make_touch_press(right_anchor, "PLACE", func(): player.place_target(), Vector2(94, 0))
	_make_touch_hold(right_anchor, "JUMP", "jump", Vector2(0, 66))
	_make_touch_press(right_anchor, "CRAFT", _open_crafting, Vector2(94, 66))
	_make_touch_press(right_anchor, "HIT", func(): player.attack_target(), Vector2(47, 132))


func _make_touch_hold(parent: Control, caption: String, action: String, pos: Vector2) -> void:
	var button := Button.new()
	button.text = caption
	button.position = pos
	button.custom_minimum_size = Vector2(54, 54)
	button.modulate = Color(1, 1, 1, 0.74)
	button.button_down.connect(func(): Input.action_press(action))
	button.button_up.connect(func(): Input.action_release(action))
	parent.add_child(button)


func _make_touch_press(
	parent: Control,
	caption: String,
	callback: Callable,
	pos: Vector2,
	release_callback: Callable = Callable()
) -> void:
	var button := Button.new()
	button.text = caption
	button.position = pos
	button.custom_minimum_size = Vector2(86, 58)
	button.modulate = Color(1, 1, 1, 0.82)
	button.add_theme_font_size_override("font_size", 13)
	button.pressed.connect(callback)
	parent.add_child(button)


func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.055, 0.075, 0.085, 0.96)
	style.border_color = Color(0.42, 0.56, 0.40, 0.95)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 18
	style.content_margin_bottom = 18
	return style


func _button_style(color: Color = Color(0.16, 0.30, 0.20)) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = color.lightened(0.32)
	style.set_border_width_all(1)
	style.set_corner_radius_all(5)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 9
	style.content_margin_bottom = 9
	return style


func _new_button(caption: String, callback: Callable, min_size := Vector2(250, 42)) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = min_size
	button.add_theme_font_size_override("font_size", 16)
	button.add_theme_stylebox_override("normal", _button_style())
	button.add_theme_stylebox_override("hover", _button_style(Color(0.23, 0.39, 0.25)))
	button.add_theme_stylebox_override("pressed", _button_style(Color(0.10, 0.19, 0.14)))
	button.pressed.connect(callback)
	return button


func _show_center_panel(title_text: String) -> VBoxContainer:
	_close_modal()
	ui_modal_open = true
	if player != null:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	modal_root = Control.new()
	modal_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	modal_root.mouse_filter = Control.MOUSE_FILTER_STOP
	ui_root.add_child(modal_root)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.50)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	modal_root.add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	modal_root.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style())
	panel.custom_minimum_size = Vector2(500, minf(get_viewport().get_visible_rect().size.y * 0.86, 720.0))
	center.add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 10)
	scroll.add_child(column)
	var title := Label.new()
	title.text = title_text
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 27)
	title.add_theme_color_override("font_color", Color(0.78, 0.92, 0.69))
	column.add_child(title)
	return column


func _show_main_menu() -> void:
	playing = false
	ui_modal_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	menu_root = Control.new()
	menu_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui_root.add_child(menu_root)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.025, 0.045, 0.055, 0.88)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_root.add_child(backdrop)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_root.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style())
	panel.custom_minimum_size = Vector2(470, 430)
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 13)
	panel.add_child(column)
	var title := Label.new()
	title.text = "BLOCKBOUND"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 38)
	title.add_theme_color_override("font_color", Color(0.78, 0.94, 0.66))
	column.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "INFINITE WORLDS  •  VOXEL SURVIVAL"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 13)
	subtitle.add_theme_color_override("font_color", Color(0.77, 0.83, 0.84))
	column.add_child(subtitle)
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 13
	column.add_child(spacer)
	column.add_child(_new_button("PLAY WORLD", _start_game))
	column.add_child(_new_button("MULTIPLAYER (LAN / IP)", _open_multiplayer))
	column.add_child(_new_button("SETTINGS", _open_settings))
	column.add_child(_new_button("SAVE WORLD", save_game))
	column.add_child(_new_button("QUIT", Callable(self, "_quit_game")))
	var footer := Label.new()
	footer.text = "WASD move   •   Mouse look   •   E craft   •   F attack"
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.add_theme_color_override("font_color", Color(0.68, 0.74, 0.73))
	column.add_child(footer)



func _open_multiplayer() -> void:
	var column := _show_center_panel("MULTIPLAYER / CO-OP")
	var explanation := Label.new()
	explanation.text = "Host a world on this device, or join a friend using their LAN IP address. UDP port 24800."
	explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(explanation)
	column.add_child(_new_button("HOST WORLD", _host_multiplayer))
	var address_label := Label.new()
	address_label.text = "Host IP address"
	column.add_child(address_label)
	network_address_input = LineEdit.new()
	network_address_input.placeholder_text = "Example: 192.168.1.20"
	network_address_input.text = "127.0.0.1"
	network_address_input.custom_minimum_size.x = 360
	column.add_child(network_address_input)
	column.add_child(_new_button("JOIN WORLD", func(): _join_multiplayer(network_address_input.text)))
	network_feedback_label = Label.new()
	network_feedback_label.text = _network_status
	network_feedback_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(network_feedback_label)
	column.add_child(_new_button("BACK", func(): _close_modal()))


func _local_lan_addresses() -> String:
	var addresses := PackedStringArray()
	for address in IP.get_local_addresses():
		if not address.contains(":") and not address.begins_with("127.") and not address.begins_with("169.254."):
			addresses.append(address)
	return ", ".join(addresses) if not addresses.is_empty() else "check ipconfig for this PC's LAN IPv4"


func _host_multiplayer() -> void:
	var peer := ENetMultiplayerPeer.new()
	var result := peer.create_server(MULTIPLAYER_PORT, MULTIPLAYER_MAX_CLIENTS)
	if result != OK:
		_network_status = "Could not host: %s" % error_string(result)
		if is_instance_valid(network_feedback_label):
			network_feedback_label.text = _network_status
		return
	multiplayer.multiplayer_peer = peer
	_network_status = "Hosting UDP %d. Share: %s" % [MULTIPLAYER_PORT, _local_lan_addresses()]
	_close_modal()
	_start_game()


func _join_multiplayer(address: String) -> void:
	var host_address := address.strip_edges()
	if host_address.is_empty():
		_network_status = "Enter the host's IP address."
		if is_instance_valid(network_feedback_label):
			network_feedback_label.text = _network_status
		return
	var peer := ENetMultiplayerPeer.new()
	var result := peer.create_client(host_address, MULTIPLAYER_PORT)
	if result != OK:
		_network_status = "Could not connect: %s" % error_string(result)
		if is_instance_valid(network_feedback_label):
			network_feedback_label.text = _network_status
		return
	multiplayer.multiplayer_peer = peer
	_network_status = "Connecting to %s..." % host_address
	if is_instance_valid(network_feedback_label):
		network_feedback_label.text = _network_status


func _network_session_active() -> bool:
	return multiplayer.multiplayer_peer is ENetMultiplayerPeer


func is_network_client() -> bool:
	return _network_session_active() and not multiplayer.is_server()


func disconnect_multiplayer() -> void:
	if _network_session_active():
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	for avatar in remote_players.values():
		if is_instance_valid(avatar):
			avatar.queue_free()
	for mob in remote_mobs.values():
		if is_instance_valid(mob):
			mob.queue_free()
	remote_players.clear()
	remote_player_positions.clear()
	remote_player_health.clear()
	remote_mobs.clear()
	_network_status = "Offline"
	if playing:
		_update_hud()
	else:
		_open_multiplayer()


func _on_connected_to_server() -> void:
	_network_status = "Connected to host"
	_close_modal()
	_start_game()


func _on_connection_failed() -> void:
	_network_status = "Connection failed. Check the IP, firewall and UDP port 24800."
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if is_instance_valid(network_feedback_label):
		network_feedback_label.text = _network_status


func _on_server_disconnected() -> void:
	_network_status = "Host disconnected"
	disconnect_multiplayer()


func _on_peer_connected(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	_ensure_remote_avatar(peer_id)
	remote_player_positions[peer_id] = player.global_position + Vector3(2, 0, 2)
	remote_player_health[peer_id] = 100.0
	# Tell the joining player about the host and everyone already connected.
	rpc_id(peer_id, "_rpc_add_remote_player", 1)
	for existing_id in multiplayer.get_peers():
		if existing_id != peer_id:
			rpc_id(peer_id, "_rpc_add_remote_player", existing_id)
	# Tell existing clients about the new player.
	rpc("_rpc_add_remote_player", peer_id)
	_send_world_snapshot(peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	remote_player_positions.erase(peer_id)
	remote_player_health.erase(peer_id)
	_remove_remote_avatar(peer_id)
	if multiplayer.is_server():
		rpc("_rpc_remove_remote_player", peer_id)


func _ensure_remote_avatar(peer_id: int) -> void:
	if peer_id == multiplayer.get_unique_id() or remote_players.has(peer_id):
		return
	var avatar := NETWORK_AVATAR_SCRIPT.new() as NetworkAvatar
	avatar.name = "RemotePlayer_%d" % peer_id
	avatar.setup_remote(peer_id, remote_player_positions.get(peer_id, safe_spawn_position))
	add_child(avatar)
	remote_players[peer_id] = avatar


func _remove_remote_avatar(peer_id: int) -> void:
	if remote_players.has(peer_id):
		var avatar: Node = remote_players[peer_id]
		if is_instance_valid(avatar):
			avatar.queue_free()
		remote_players.erase(peer_id)


func _send_world_snapshot(peer_id: int) -> void:
	if world == null:
		return
	rpc_id(peer_id, "_rpc_world_snapshot_start", seed_value, day_time)
	var rows := world.export_edits()
	for first in range(0, rows.size(), 128):
		var batch: Array = rows.slice(first, mini(first + 128, rows.size()))
		rpc_id(peer_id, "_rpc_world_snapshot_batch", batch)
	rpc_id(peer_id, "_rpc_world_snapshot_done")
	rpc_id(peer_id, "_rpc_set_join_spawn", player.global_position + Vector3(2, 0, 2))


@rpc("authority", "call_remote", "reliable")
func _rpc_add_remote_player(peer_id: int) -> void:
	_ensure_remote_avatar(peer_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_remove_remote_player(peer_id: int) -> void:
	_remove_remote_avatar(peer_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_world_snapshot_start(snapshot_seed: int, snapshot_day: float) -> void:
	world.clear_generated_chunks()
	world.edits.clear()
	seed_value = snapshot_seed
	day_time = snapshot_day
	world.configure(player, seed_value, int(settings.render_distance))


@rpc("authority", "call_remote", "reliable")
func _rpc_world_snapshot_batch(rows: Array) -> void:
	for row in rows:
		if row is Array and row.size() == 4:
			world.edits[Vector3i(int(row[0]), int(row[1]), int(row[2]))] = int(row[3])


@rpc("authority", "call_remote", "reliable")
func _rpc_world_snapshot_done() -> void:
	_update_day_night()


@rpc("authority", "call_remote", "reliable")
func _rpc_set_join_spawn(spawn_position: Vector3) -> void:
	world.prepare_initial_chunks(spawn_position, 1)
	player.global_position = spawn_position
	player.velocity = Vector3.ZERO
	safe_spawn_position = spawn_position
	player.health = 100.0


@rpc("any_peer", "call_remote", "unreliable")
func _rpc_submit_player_state(peer_id: int, position: Vector3, yaw: float, pitch: float, health_value: float) -> void:
	if not _network_session_active() or not multiplayer.is_server():
		return
	if multiplayer.get_remote_sender_id() != peer_id:
		return
	remote_player_positions[peer_id] = position
	remote_player_health[peer_id] = clampf(health_value, 0.0, 100.0)
	if remote_players.has(peer_id) and is_instance_valid(remote_players[peer_id]):
		remote_players[peer_id].set_network_state(position, yaw)
	rpc("_rpc_receive_player_state", peer_id, position, yaw, pitch, health_value)


@rpc("authority", "call_remote", "unreliable")
func _rpc_receive_player_state(peer_id: int, position: Vector3, yaw: float, _pitch: float, _health_value: float) -> void:
	if peer_id == multiplayer.get_unique_id():
		return
	remote_player_positions[peer_id] = position
	_ensure_remote_avatar(peer_id)
	if remote_players.has(peer_id) and is_instance_valid(remote_players[peer_id]):
		remote_players[peer_id].set_network_state(position, yaw)


func _sync_multiplayer(delta: float) -> void:
	if not _network_session_active() or not playing:
		return
	_network_sync_timer += delta
	if _network_sync_timer >= 0.05:
		_network_sync_timer = 0.0
		if multiplayer.is_server():
			remote_player_positions[1] = player.global_position
			rpc("_rpc_receive_player_state", 1, player.global_position, player.rotation.y, player.camera.rotation.x, player.health)
		else:
			rpc_id(1, "_rpc_submit_player_state", multiplayer.get_unique_id(), player.global_position, player.rotation.y, player.camera.rotation.x, player.health)

	if multiplayer.is_server():
		_network_mob_timer += delta
		if _network_mob_timer >= 0.15:
			_network_mob_timer = 0.0
			var snapshot: Array = []
			for mob in mobs:
				if is_instance_valid(mob):
					snapshot.append([mob.network_id, mob.kind, mob.global_position, mob.rotation.y, mob.health])
			rpc("_rpc_receive_mob_snapshot", snapshot)


@rpc("authority", "call_remote", "unreliable")
func _rpc_receive_mob_snapshot(snapshot: Array) -> void:
	if multiplayer.is_server():
		return
	var seen: Dictionary = {}
	for row in snapshot:
		if not row is Array or row.size() < 5:
			continue
		var id := int(row[0])
		seen[id] = true
		var mob: VoxelMob
		if remote_mobs.has(id) and is_instance_valid(remote_mobs[id]):
			mob = remote_mobs[id]
		else:
			mob = MOB_SCRIPT.new() as VoxelMob
			mob.network_id = id
			add_child(mob)
			mob.setup(self, int(row[1]), player)
			mob.network_id = id
			mob.network_replica = true
			mob.set_physics_process(false)
			mob.collision_layer = 4
			mob.collision_mask = 0
			remote_mobs[id] = mob
		mob.global_position = row[2]
		mob.rotation.y = float(row[3])
		mob.health = float(row[4])
	for old_id in remote_mobs.keys():
		if not seen.has(old_id):
			var old_mob: Node = remote_mobs[old_id]
			if is_instance_valid(old_mob):
				old_mob.queue_free()
			remote_mobs.erase(old_id)


func request_world_block_change(position: Vector3i, block: int) -> bool:
	if world == null:
		return false
	if _network_session_active():
		if multiplayer.is_server():
			return _apply_world_block_change(position, block)
		rpc_id(1, "_rpc_request_world_block_change", position, block)
		return true
	return world.set_block(position, block)


func _apply_world_block_change(position: Vector3i, block: int) -> bool:
	if block < VoxelWorld.AIR or block > VoxelWorld.OBSIDIAN:
		return false
	if not world.set_block(position, block):
		return false
	rpc("_rpc_apply_world_block_change", position, block)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_world_block_change(position: Vector3i, block: int) -> void:
	if not multiplayer.is_server() or block < VoxelWorld.AIR or block > VoxelWorld.OBSIDIAN:
		return
	var sender := multiplayer.get_remote_sender_id()
	if not remote_player_positions.has(sender):
		return
	var target_center := Vector3(position) + Vector3.ONE * 0.5
	if remote_player_positions[sender].distance_to(target_center) > 8.0:
		return
	_apply_world_block_change(position, block)


@rpc("authority", "call_remote", "reliable")
func _rpc_apply_world_block_change(position: Vector3i, block: int) -> void:
	world.set_block(position, block)


func damage_remote_player(peer_id: int, amount: float) -> void:
	if not _network_session_active() or not multiplayer.is_server():
		return
	if peer_id == 1:
		player.take_damage(amount)
	elif multiplayer.get_peers().has(peer_id):
		remote_player_health[peer_id] = maxf(0.0, float(remote_player_health.get(peer_id, 100.0)) - amount)
		rpc_id(peer_id, "_rpc_apply_player_damage", amount)


@rpc("authority", "call_remote", "reliable")
func _rpc_apply_player_damage(amount: float) -> void:
	player.take_damage(amount)


func request_mob_damage(network_id: int, amount: float) -> void:
	if is_network_client():
		rpc_id(1, "_rpc_request_mob_damage", network_id, clampf(amount, 1.0, 10.0))


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_mob_damage(network_id: int, amount: float) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if not remote_player_positions.has(sender):
		return
	for mob in mobs:
		if is_instance_valid(mob) and mob.network_id == network_id:
			if remote_player_positions[sender].distance_to(mob.global_position) <= 6.0:
				mob.last_attacker_peer_id = sender
				mob.take_damage(clampf(amount, 1.0, 10.0))
			return


func _start_game() -> void:
	if is_instance_valid(modal_root):
		_close_modal()
	if is_instance_valid(menu_root):
		menu_root.queue_free()
	playing = true
	ui_modal_open = false
	hud_root.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if not OS.has_feature("android") else Input.MOUSE_MODE_VISIBLE
	_update_hud()


func _toggle_pause() -> void:
	if ui_modal_open:
		_close_modal()
		return
	_show_pause_menu()


func _show_pause_menu() -> void:
	var column := _show_center_panel("PAUSED")
	column.add_child(_new_button("RESUME", func(): _close_modal()))
	column.add_child(_new_button("SETTINGS", _open_settings))
	column.add_child(_new_button("SAVE WORLD", save_game))
	column.add_child(_new_button("RETURN TO TITLE", Callable(self, "_return_to_title")))
	if _network_session_active():
		column.add_child(_new_button("DISCONNECT MULTIPLAYER", disconnect_multiplayer))
	column.add_child(_new_button("QUIT GAME", Callable(self, "_quit_game")))


func _open_settings() -> void:
	var column := _show_center_panel("GAME SETTINGS")
	var preset_label := Label.new()
	preset_label.text = "Graphics preset"
	column.add_child(preset_label)
	var preset := OptionButton.new()
	preset.add_item("Low / Performance", 0)
	preset.add_item("Balanced", 1)
	preset.add_item("High", 2)
	preset.add_item("Ultra", 3)
	preset.select(int(settings.preset))
	preset.item_selected.connect(_set_graphics_preset)
	column.add_child(preset)

	_add_slider(column, "Chunk render distance", 2, 6, float(settings.render_distance), 1, func(value: float):
		settings.render_distance = int(value)
		world.render_distance = int(value)
		world.force_refresh()
		_save_settings()
	)
	_add_slider(column, "Field of view", 65, 105, float(settings.fov), 1, func(value: float):
		settings.fov = value
		player.set_fov(value)
		_save_settings()
	)
	_add_slider(column, "Mouse / touch sensitivity", 0.0008, 0.006, float(settings.sensitivity), 0.0001, func(value: float):
		settings.sensitivity = value
		player.look_sensitivity = value
		_save_settings()
	)

	_add_slider(column, "3D render scale (lower = faster)", 0.55, 1.0, float(settings.render_scale), 0.05, func(value: float):
		settings.render_scale = value
		get_viewport().scaling_3d_scale = value
		_save_settings()
	)
	_add_slider(column, "Shadow distance", 25.0, 120.0, float(settings.shadow_distance), 5.0, func(value: float):
		settings.shadow_distance = value
		sun.directional_shadow_max_distance = value
		_save_settings()
	)
	_add_slider(column, "Gravity / fall physics", 12, 32, float(settings.gravity), 1, func(value: float):
		settings.gravity = value
		player.gravity_strength = value
		_save_settings()
	)
	var shadows := CheckButton.new()
	shadows.text = "Dynamic shadows"
	shadows.button_pressed = bool(settings.shadows)
	shadows.toggled.connect(func(value: bool):
		settings.shadows = value
		sun.shadow_enabled = value
		_save_settings()
	)
	column.add_child(shadows)
	var pixel := CheckButton.new()
	pixel.text = "Crisp pixel textures (nearest filtering)"
	pixel.button_pressed = bool(settings.pixel_textures)
	pixel.toggled.connect(func(value: bool):
		settings.pixel_textures = value
		world.solid_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST if value else BaseMaterial3D.TEXTURE_FILTER_LINEAR
		_save_settings()
	)
	column.add_child(pixel)
	var fullscreen := CheckButton.new()
	fullscreen.text = "Fullscreen"
	fullscreen.button_pressed = bool(settings.fullscreen)
	fullscreen.toggled.connect(func(value: bool):
		settings.fullscreen = value
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if value else DisplayServer.WINDOW_MODE_WINDOWED)
		_save_settings()
	)
	column.add_child(fullscreen)
	var vsync := CheckButton.new()
	vsync.text = "Vertical sync"
	vsync.button_pressed = bool(settings.vsync)
	vsync.toggled.connect(func(value: bool):
		settings.vsync = value
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if value else DisplayServer.VSYNC_DISABLED)
		_save_settings()
	)
	column.add_child(vsync)
	var glow := CheckButton.new()
	glow.text = "Bloom / glowing highlights"
	glow.button_pressed = bool(settings.glow)
	glow.toggled.connect(func(value: bool):
		settings.glow = value
		environment_resource.glow_enabled = value
		_save_settings()
	)
	column.add_child(glow)
	var clouds := CheckButton.new()
	clouds.text = "Sky clouds and night stars"
	clouds.button_pressed = bool(settings.clouds)
	clouds.toggled.connect(func(value: bool):
		settings.clouds = value
		if sky_shader_material != null:
			sky_shader_material.set_shader_parameter("cloud_strength", 0.65 if value else 0.0)
		_save_settings()
	)
	column.add_child(clouds)
	if not OS.has_feature("android") and not OS.has_feature("ios"):
		var resolution_label := Label.new()
		resolution_label.text = "Window resolution"
		column.add_child(resolution_label)
		var resolution := OptionButton.new()
		var resolutions := [Vector2i(960, 540), Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900), Vector2i(1920, 1080)]
		for size in resolutions:
			resolution.add_item("%d × %d" % [size.x, size.y])
		resolution.select(clampi(int(settings.resolution), 0, resolutions.size() - 1))
		resolution.item_selected.connect(func(index: int):
			settings.resolution = index
			DisplayServer.window_set_size(resolutions[index])
			DisplayServer.window_set_position((DisplayServer.screen_get_size() - resolutions[index]) / 2)
			_save_settings()
		)
		column.add_child(resolution)
	column.add_child(_new_button("CUSTOMIZE CONTROLS", _open_controls))
	column.add_child(_new_button("BACK", func(): _close_modal()))


func _add_slider(
	parent: VBoxContainer,
	caption: String,
	min_value: float,
	max_value: float,
	start_value: float,
	step: float,
	callback: Callable
) -> void:
	var row := VBoxContainer.new()
	var label := Label.new()
	label.text = "%s: %s" % [caption, str(snappedf(start_value, step))]
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.value = start_value
	slider.custom_minimum_size.x = 390
	slider.value_changed.connect(func(value: float):
		label.text = "%s: %s" % [caption, str(snappedf(value, step))]
		callback.call(value)
	)
	row.add_child(slider)
	parent.add_child(row)


func _set_graphics_preset(index: int) -> void:
	settings.preset = index
	match index:
		0:
			settings.render_distance = 2
			settings.shadows = false
			settings.vsync = false
			settings.render_scale = 0.65
			settings.glow = false
			settings.shadow_distance = 35.0
		1:
			settings.render_distance = 3
			settings.shadows = true
			settings.vsync = true
			settings.render_scale = 0.80
			settings.glow = false
			settings.shadow_distance = 55.0
		2:
			settings.render_distance = 4
			settings.shadows = true
			settings.vsync = true
			settings.render_scale = 0.95
			settings.glow = true
			settings.shadow_distance = 75.0
		3:
			settings.render_distance = 6
			settings.shadows = true
			settings.vsync = true
			settings.render_scale = 1.0
			settings.glow = true
			settings.shadow_distance = 120.0
	_apply_settings()
	_save_settings()


func _open_controls() -> void:
	var column := _show_center_panel("CUSTOMIZE CONTROLS")
	for action in ACTIONS.keys():
		var row := HBoxContainer.new()
		var caption := Label.new()
		caption.text = ACTIONS[action][0]
		caption.custom_minimum_size.x = 190
		row.add_child(caption)
		var button := Button.new()
		button.custom_minimum_size = Vector2(170, 38)
		button.text = _action_key_name(action)
		button.pressed.connect(_begin_rebind.bind(action, button))
		row.add_child(button)
		column.add_child(row)
	column.add_child(_new_button("RESTORE DEFAULTS", _restore_controls))
	column.add_child(_new_button("BACK TO SETTINGS", _open_settings))
	var help := Label.new()
	help.text = "Select an action, then press a key. Esc cancels."
	column.add_child(help)


func _begin_rebind(action: String, button: Button) -> void:
	waiting_rebind = action
	waiting_button = button
	button.text = "Press any key..."


func _restore_controls() -> void:
	for action in ACTIONS.keys():
		var event := InputEventKey.new()
		event.physical_keycode = ACTIONS[action][1]
		InputMap.action_erase_events(action)
		InputMap.action_add_event(action, event)
		settings_config.set_value("controls", action, int(event.physical_keycode))
	settings_config.save(SAVE_PATH)
	_open_controls()


func _action_key_name(action: String) -> String:
	for event in InputMap.action_get_events(action):
		if event is InputEventKey:
			return _key_name(event)
	return "Unbound"


func _key_name(event: InputEventKey) -> String:
	if event.physical_keycode != KEY_NONE:
		return OS.get_keycode_string(event.physical_keycode)
	return OS.get_keycode_string(event.keycode)


func _open_crafting() -> void:
	if not playing:
		return
	var column := _show_center_panel("CRAFTING & INVENTORY")
	var inventory_label := Label.new()
	inventory_label.text = _inventory_summary()
	column.add_child(inventory_label)
	var recipes := [
		["4 Wooden Planks", "1 Log", "planks"],
		["4 Sticks", "2 Planks", "sticks"],
		["Wooden Pickaxe", "3 Planks + 2 Sticks", "pickaxe"],
		["Stone Pickaxe", "3 Stone + 2 Sticks", "stone_pickaxe"],
		["Iron Pickaxe", "3 Iron Ingots + 2 Sticks", "iron_pickaxe"],
		["Wooden Sword", "2 Planks + 1 Stick", "wood_sword"],
		["Stone Sword", "2 Stone + 1 Stick", "stone_sword"],
		["Iron Sword", "2 Iron Ingots + 1 Stick", "iron_sword"],
		["Crafting Table", "4 Planks", "table"],
		["Furnace", "8 Stone + 4 Planks", "furnace"],
		["Polished Stone x4", "4 Stone", "polished"],
		["Brick Blocks x4", "4 Stone + 1 Coal", "bricks"],
		["Lantern", "1 Iron Ingot + 1 Coal + 1 Stick", "lantern"],
		["Storage Chest", "8 Planks", "chest"],
		["Obsidian", "8 Stone + 4 Iron Ingots", "obsidian"],
		["Smelt Iron Ingot", "1 Iron Ore + 1 Coal (requires furnace)", "smelt"]
	]
	for recipe in recipes:
		var line: String = recipe[0] + "  —  " + recipe[1]
		column.add_child(_new_button(line, _craft_recipe.bind(recipe[2]), Vector2(390, 42)))
	column.add_child(_new_button("CLOSE", func(): _close_modal()))


func _craft_recipe(recipe: String) -> void:
	match recipe:
		"planks":
			if get_item_count(VoxelWorld.LOG) >= 1:
				add_item(VoxelWorld.LOG, -1)
				add_item(VoxelWorld.PLANKS, 4)
		"sticks":
			if get_item_count(VoxelWorld.PLANKS) >= 2:
				add_item(VoxelWorld.PLANKS, -2)
				add_item(VoxelWorld.STICK, 4)
		"pickaxe":
			if get_item_count(VoxelWorld.PLANKS) >= 3 and get_item_count(VoxelWorld.STICK) >= 2:
				add_item(VoxelWorld.PLANKS, -3)
				add_item(VoxelWorld.STICK, -2)
				add_item(VoxelWorld.WOOD_PICKAXE, 1)
		"stone_pickaxe":
			if get_item_count(VoxelWorld.STONE) >= 3 and get_item_count(VoxelWorld.STICK) >= 2:
				add_item(VoxelWorld.STONE, -3)
				add_item(VoxelWorld.STICK, -2)
				add_item(VoxelWorld.STONE_PICKAXE, 1)
		"iron_pickaxe":
			if get_item_count(VoxelWorld.IRON_INGOT) >= 3 and get_item_count(VoxelWorld.STICK) >= 2:
				add_item(VoxelWorld.IRON_INGOT, -3)
				add_item(VoxelWorld.STICK, -2)
				add_item(VoxelWorld.IRON_PICKAXE, 1)
		"wood_sword":
			if get_item_count(VoxelWorld.PLANKS) >= 2 and get_item_count(VoxelWorld.STICK) >= 1:
				add_item(VoxelWorld.PLANKS, -2)
				add_item(VoxelWorld.STICK, -1)
				add_item(VoxelWorld.WOODEN_SWORD, 1)
		"stone_sword":
			if get_item_count(VoxelWorld.STONE) >= 2 and get_item_count(VoxelWorld.STICK) >= 1:
				add_item(VoxelWorld.STONE, -2)
				add_item(VoxelWorld.STICK, -1)
				add_item(VoxelWorld.STONE_SWORD, 1)
		"iron_sword":
			if get_item_count(VoxelWorld.IRON_INGOT) >= 2 and get_item_count(VoxelWorld.STICK) >= 1:
				add_item(VoxelWorld.IRON_INGOT, -2)
				add_item(VoxelWorld.STICK, -1)
				add_item(VoxelWorld.IRON_SWORD, 1)
		"table":
			if get_item_count(VoxelWorld.PLANKS) >= 4:
				add_item(VoxelWorld.PLANKS, -4)
				add_item(VoxelWorld.CRAFTING_TABLE, 1)
		"furnace":
			if get_item_count(VoxelWorld.STONE) >= 8 and get_item_count(VoxelWorld.PLANKS) >= 4:
				add_item(VoxelWorld.STONE, -8)
				add_item(VoxelWorld.PLANKS, -4)
				add_item(VoxelWorld.FURNACE, 1)
		"polished":
			if get_item_count(VoxelWorld.STONE) >= 4:
				add_item(VoxelWorld.STONE, -4)
				add_item(VoxelWorld.POLISHED_STONE, 4)
		"bricks":
			if get_item_count(VoxelWorld.STONE) >= 4 and get_item_count(VoxelWorld.COAL) >= 1:
				add_item(VoxelWorld.STONE, -4)
				add_item(VoxelWorld.COAL, -1)
				add_item(VoxelWorld.BRICKS, 4)
		"lantern":
			if get_item_count(VoxelWorld.IRON_INGOT) >= 1 and get_item_count(VoxelWorld.COAL) >= 1 and get_item_count(VoxelWorld.STICK) >= 1:
				add_item(VoxelWorld.IRON_INGOT, -1)
				add_item(VoxelWorld.COAL, -1)
				add_item(VoxelWorld.STICK, -1)
				add_item(VoxelWorld.LANTERN, 1)
		"chest":
			if get_item_count(VoxelWorld.PLANKS) >= 8:
				add_item(VoxelWorld.PLANKS, -8)
				add_item(VoxelWorld.CHEST, 1)
		"obsidian":
			if get_item_count(VoxelWorld.STONE) >= 8 and get_item_count(VoxelWorld.IRON_INGOT) >= 4:
				add_item(VoxelWorld.STONE, -8)
				add_item(VoxelWorld.IRON_INGOT, -4)
				add_item(VoxelWorld.OBSIDIAN, 1)
		"smelt":
			if get_item_count(VoxelWorld.FURNACE) >= 1 and get_item_count(VoxelWorld.IRON_ORE) >= 1 and get_item_count(VoxelWorld.COAL) >= 1:
				add_item(VoxelWorld.IRON_ORE, -1)
				add_item(VoxelWorld.COAL, -1)
				add_item(VoxelWorld.IRON_INGOT, 1)
	_save_inventory()
	_open_crafting()


func _inventory_summary() -> String:
	var parts: Array[String] = []
	for id in [VoxelWorld.LOG, VoxelWorld.PLANKS, VoxelWorld.STICK, VoxelWorld.STONE, VoxelWorld.COAL, VoxelWorld.IRON_INGOT, VoxelWorld.FURNACE, VoxelWorld.BRICKS, VoxelWorld.LANTERN, VoxelWorld.CHEST]:
		parts.append("%s: %d" % [_item_name(id), get_item_count(id)])
	return "     ".join(parts)


func _close_modal() -> void:
	if is_instance_valid(modal_root):
		modal_root.queue_free()
	modal_root = null
	waiting_rebind = ""
	ui_modal_open = false
	if playing and not OS.has_feature("android"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif playing:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _select_slot(slot: int) -> void:
	selected_slot = posmod(slot, hotbar_items.size())
	_update_hotbar()


func _select_hotbar_offset(visible_slot: int) -> void:
	_select_slot(selected_slot + visible_slot - 4)


func _update_hotbar() -> void:
	for index in range(hotbar_buttons.size()):
		var item_index := posmod(selected_slot + index - 4, hotbar_items.size())
		var item: int = hotbar_items[item_index]
		var count := get_item_count(item)
		var marker := "▶" if index == 4 else str(index + 1)
		hotbar_buttons[index].text = "%s\\n%s\\n%d" % [marker, _item_name(item), count]
		hotbar_buttons[index].modulate = Color(0.70, 1.0, 0.68) if index == 4 else Color.WHITE

func _update_hud() -> void:
	if status_label == null:
		return
	var phase := "NIGHT" if _is_night() else "DAY"
	var position := player.global_position
	var connection_text := "OFFLINE"
	if _network_session_active():
		connection_text = "HOST" if multiplayer.is_server() else "JOINED"
	var mob_count := mobs.size() + remote_mobs.size()
	status_label.text = "BLOCKBOUND  |  %s  |  HP %d  |  X %d Z %d  |  MOBS %d  |  %s" % [
		phase, roundi(player.health), roundi(position.x), roundi(position.z), mob_count, connection_text
	]
	network_label.visible = _network_session_active()
	if network_label.visible:
		network_label.text = _network_status
	_update_hotbar()


func _unhandled_key_input(_event: InputEvent) -> void:
	for slot in range(9):
		if Input.is_action_just_pressed("slot_%d" % (slot + 1)):
			_select_slot(slot)
	if Input.is_action_just_pressed("slot_next"):
		_select_slot(selected_slot + 1)
	if Input.is_action_just_pressed("slot_prev"):
		_select_slot(selected_slot - 1)


func get_weapon_damage() -> float:
	match get_selected_item():
		VoxelWorld.WOODEN_SWORD: return 5.0
		VoxelWorld.STONE_SWORD: return 7.0
		VoxelWorld.IRON_SWORD: return 10.0
		VoxelWorld.IRON_PICKAXE: return 4.0
		VoxelWorld.STONE_PICKAXE: return 3.0
		_: return 1.5


func get_selected_item() -> int:
	return hotbar_items[selected_slot]


func get_item_count(item: int) -> int:
	return int(inventory.get(item, 0))


func add_item(item: int, amount: int) -> void:
	inventory[item] = maxi(0, get_item_count(item) + amount)
	_update_hotbar()


func is_placeable(item: int) -> bool:
	return item in [
		VoxelWorld.GRASS, VoxelWorld.DIRT, VoxelWorld.STONE, VoxelWorld.SAND,
		VoxelWorld.LOG, VoxelWorld.LEAVES, VoxelWorld.PLANKS, VoxelWorld.CRAFTING_TABLE,
		VoxelWorld.SNOW, VoxelWorld.FURNACE, VoxelWorld.POLISHED_STONE,
		VoxelWorld.BRICKS, VoxelWorld.LANTERN, VoxelWorld.CHEST, VoxelWorld.OBSIDIAN
	]


func _item_name(item: int) -> String:
	match item:
		VoxelWorld.GRASS: return "Grass"
		VoxelWorld.DIRT: return "Dirt"
		VoxelWorld.STONE: return "Stone"
		VoxelWorld.SAND: return "Sand"
		VoxelWorld.LOG: return "Log"
		VoxelWorld.LEAVES: return "Leaves"
		VoxelWorld.PLANKS: return "Planks"
		VoxelWorld.CRAFTING_TABLE: return "Table"
		VoxelWorld.COAL_ORE: return "Coal Ore"
		VoxelWorld.IRON_ORE: return "Iron Ore"
		VoxelWorld.SNOW: return "Snow"
		VoxelWorld.FURNACE: return "Furnace"
		VoxelWorld.STICK: return "Sticks"
		VoxelWorld.WOOD_PICKAXE: return "Wood Pick"
		VoxelWorld.COAL: return "Coal"
		VoxelWorld.IRON_INGOT: return "Iron"
		VoxelWorld.RAW_MEAT: return "Meat"
		VoxelWorld.WOOL: return "Wool"
		VoxelWorld.POLISHED_STONE: return "Polished Stone"
		VoxelWorld.BRICKS: return "Bricks"
		VoxelWorld.LANTERN: return "Lantern"
		VoxelWorld.CHEST: return "Chest"
		VoxelWorld.OBSIDIAN: return "Obsidian"
		VoxelWorld.STONE_PICKAXE: return "Stone Pick"
		VoxelWorld.IRON_PICKAXE: return "Iron Pick"
		VoxelWorld.WOODEN_SWORD: return "Wood Sword"
		VoxelWorld.STONE_SWORD: return "Stone Sword"
		VoxelWorld.IRON_SWORD: return "Iron Sword"
		_: return "Empty"




func _save_inventory() -> void:
	var values: Array[int] = []
	for id in range(VoxelWorld.MAX_ITEM_ID + 1):
		values.append(get_item_count(id))
	settings_config.set_value("player", "inventory", values)
	settings_config.save(SAVE_PATH)


func save_game() -> void:
	if world == null or player == null:
		return
	var config := ConfigFile.new()
	config.set_value("world", "seed", seed_value)
	config.set_value("world", "day_time", day_time)
	config.set_value("world", "edits", world.export_edits())
	config.set_value("player", "position", player.global_position)
	config.set_value("player", "health", player.health)
	var values: Array[int] = []
	for id in range(VoxelWorld.MAX_ITEM_ID + 1):
		values.append(get_item_count(id))
	config.set_value("player", "inventory", values)
	for key in settings.keys():
		config.set_value("settings", key, settings[key])
	for action in ACTIONS.keys():
		for event in InputMap.action_get_events(action):
			if event is InputEventKey:
				config.set_value("controls", action, int(event.physical_keycode))
				break
	var result := config.save(SAVE_PATH)
	if result != OK:
		push_warning("Could not save world: %s" % error_string(result))


func _save_settings() -> void:
	for key in settings.keys():
		settings_config.set_value("settings", key, settings[key])
	settings_config.save(SAVE_PATH)


func _apply_settings() -> void:
	if world != null:
		world.render_distance = int(settings.render_distance)
		if world.solid_material != null:
			world.solid_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST if settings.pixel_textures else BaseMaterial3D.TEXTURE_FILTER_LINEAR
	if player != null:
		player.set_fov(float(settings.fov))
		player.look_sensitivity = float(settings.sensitivity)
		player.gravity_strength = float(settings.gravity)
	if sun != null:
		sun.shadow_enabled = bool(settings.shadows)
		sun.directional_shadow_max_distance = float(settings.shadow_distance)
	if environment_resource != null:
		environment_resource.glow_enabled = bool(settings.glow)
	if sky_shader_material != null:
		sky_shader_material.set_shader_parameter("cloud_strength", 0.65 if bool(settings.clouds) else 0.0)
	if get_viewport() != null:
		get_viewport().scaling_3d_scale = clampf(float(settings.render_scale), 0.55, 1.0)
		get_viewport().msaa_3d = Viewport.MSAA_2X if int(settings.preset) >= 2 else Viewport.MSAA_DISABLED
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if settings.vsync else DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if settings.fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
	if not OS.has_feature("android") and not OS.has_feature("ios"):
		var sizes := [Vector2i(960, 540), Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900), Vector2i(1920, 1080)]
		var chosen: Vector2i = sizes[clampi(int(settings.resolution), 0, sizes.size() - 1)]
		DisplayServer.window_set_size(chosen)


func _update_day_night() -> void:
	var angle := day_time * TAU - PI * 0.5
	sun.rotation.x = angle
	sun.light_energy = clampf(sin(angle) * 1.15 + 0.12, 0.06, 1.25)
	sun.light_color = Color(1.0, 0.79, 0.57) if _is_night() else Color(1.0, 0.95, 0.83)
	var night := _is_night()
	environment_resource.ambient_light_energy = 0.22 if night else 0.8
	environment_resource.fog_light_color = Color(0.12, 0.16, 0.23) if night else Color(0.64, 0.76, 0.84)

	# Update the sky radiance gradually, not every rendered frame.
	_sky_update_timer += get_process_delta_time()
	if _sky_update_timer >= 1.0 and sky_shader_material != null:
		_sky_update_timer = 0.0
		var daylight := clampf(minf(day_time - 0.20, 0.80 - day_time) * 8.0, 0.0, 1.0)
		sky_shader_material.set_shader_parameter("day_factor", daylight)
		sky_shader_material.set_shader_parameter("sun_direction", sun.global_transform.basis.z.normalized())
		sky_shader_material.set_shader_parameter("cloud_phase", day_time * 8.0)
		sky_shader_material.set_shader_parameter("cloud_strength", 0.65 if bool(settings.clouds) else 0.0)


func _is_night() -> bool:
	return day_time < 0.23 or day_time > 0.77


func _spawn_nearby_mob() -> void:
	if mobs.size() >= 18 or player == null:
		return
	var night := _is_night()
	var kind := VoxelMob.MobKind.ZOMBIE if night and randf() < 0.55 else (
		VoxelMob.MobKind.PIG if randf() < 0.45 else VoxelMob.MobKind.SHEEP
	)
	if night and randf() < 0.18:
		kind = VoxelMob.MobKind.CAVE_CRAWLER
	var angle := randf() * TAU
	var distance := randf_range(18.0, 34.0)
	var x := roundi(player.global_position.x + cos(angle) * distance)
	var z := roundi(player.global_position.z + sin(angle) * distance)
	var surface := world.get_surface_height(x, z)
	if surface <= VoxelWorld.SEA_LEVEL + 1:
		return
	var mob := MOB_SCRIPT.new() as VoxelMob
	mob.position = Vector3(x + 0.5, surface + 1.1, z + 0.5)
	mob.network_id = mob.get_instance_id()
	add_child(mob)
	mob.setup(self, kind, player)
	mobs.append(mob)
	mob.tree_exited.connect(func(): mobs.erase(mob))


func mob_died(mob: Node, kind: int, attacker_peer_id: int = 1) -> void:
	var reward_item := VoxelWorld.COAL
	var reward_amount := 1
	if kind == VoxelMob.MobKind.SHEEP:
		reward_item = VoxelWorld.WOOL
		reward_amount = 1
	elif kind == VoxelMob.MobKind.PIG:
		reward_item = VoxelWorld.RAW_MEAT
		reward_amount = 2
	if attacker_peer_id == 1:
		add_item(reward_item, reward_amount)
	elif _network_session_active() and multiplayer.is_server() and multiplayer.get_peers().has(attacker_peer_id):
		rpc_id(attacker_peer_id, "_rpc_grant_item", reward_item, reward_amount)


@rpc("authority", "call_remote", "reliable")
func _rpc_grant_item(item: int, amount: int) -> void:
	if item >= 0 and item <= VoxelWorld.MAX_ITEM_ID and amount > 0:
		add_item(item, amount)


func player_died() -> void:
	playing = false
	var column := _show_center_panel("YOU WERE KNOCKED OUT")
	column.add_child(Label.new())
	column.add_child(_new_button("RESPAWN", _respawn))
	column.add_child(_new_button("SAVE WORLD", save_game))
	column.add_child(_new_button("RETURN TO TITLE", Callable(self, "_return_to_title")))


func _respawn() -> void:
	world.prepare_initial_chunks(safe_spawn_position, 1)
	player.health = 100.0
	player.velocity = Vector3.ZERO
	player.global_position = safe_spawn_position
	_close_modal()
	playing = true


func recover_player() -> void:
	# Emergency recovery for a missed collision or a chunk that was not ready.
	if player == null or world == null:
		return
	world.prepare_initial_chunks(safe_spawn_position, 1)
	player.velocity = Vector3.ZERO
	player.global_position = safe_spawn_position
	player.health = maxf(player.health, 25.0)


func take_damage(amount: float) -> void:
	player.take_damage(amount)


func _quit_game() -> void:
	save_game()
	get_tree().quit()


func _return_to_title() -> void:
	if _network_session_active():
		disconnect_multiplayer()
	save_game()
	_close_modal()
	_show_main_menu()
