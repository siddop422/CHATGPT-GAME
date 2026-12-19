extends CharacterBody3D
class_name VoxelPlayer

@export var walk_speed := 5.3
@export var sprint_speed := 8.0
@export var jump_speed := 8.0
@export var gravity_strength := 22.0
@export var look_sensitivity := 0.0021
@export var reach_distance := 5.5

var game
var world: VoxelWorld
var camera: Camera3D
var health := 100.0
var hunger := 100.0
var fall_start_y := 0.0
var touch_look_enabled := true
var _pitch := 0.0
var _last_hit: Dictionary = {}


func _ready() -> void:
	name = "Player"
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	floor_snap_length = 0.35
	floor_max_angle = deg_to_rad(48.0)
	safe_margin = 0.02
	collision_layer = 2
	collision_mask = 1
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.34
	capsule.height = 1.8
	var collision := CollisionShape3D.new()
	collision.shape = capsule
	collision.position.y = 0.9
	add_child(collision)

	camera = Camera3D.new()
	camera.name = "First Person Camera"
	camera.position = Vector3(0, 1.62, 0)
	camera.current = true
	camera.fov = 78.0
	camera.near = 0.05
	camera.far = 180.0
	add_child(camera)


func setup(game_node: Node, voxel_world: VoxelWorld) -> void:
	game = game_node
	world = voxel_world


func _physics_process(delta: float) -> void:
	if game == null or not game.playing or game.ui_modal_open:
		return
	var input_vector := Vector2(
		Input.get_action_strength("move_right") - Input.get_action_strength("move_left"),
		Input.get_action_strength("move_back") - Input.get_action_strength("move_forward")
	)
	input_vector = input_vector.limit_length(1.0)
	var direction := (global_transform.basis * Vector3(input_vector.x, 0, input_vector.y)).normalized()
	var speed := sprint_speed if Input.is_action_pressed("sprint") else walk_speed
	var target_velocity := direction * speed
	# Build an adjacent chunk when needed. Do not leave stale velocity carrying
	# the body across an unloaded boundary.
	var predicted_position := global_position + Vector3(target_velocity.x, 0.0, target_velocity.z) * delta
	if world != null and not world.ensure_chunk_loaded_at_position(predicted_position):
		velocity.x = 0.0
		velocity.z = 0.0
	else:
		velocity.x = move_toward(velocity.x, target_velocity.x, 24.0 * delta)
		velocity.z = move_toward(velocity.z, target_velocity.z, 24.0 * delta)

	if not is_on_floor():
		velocity.y -= gravity_strength * delta
	else:
		if velocity.y < 0:
			velocity.y = -0.8
		if Input.is_action_just_pressed("jump"):
			velocity.y = jump_speed
	if position.y < fall_start_y - 0.1 and is_on_floor():
		var fall_distance := fall_start_y - global_position.y
		if fall_distance > 8.0:
			take_damage((fall_distance - 8.0) * 3.0)
		fall_start_y = global_position.y
	if is_on_floor():
		fall_start_y = global_position.y
	move_and_slide()

	# Recover immediately if collision ever fails and the player drops below the world.
	if global_position.y < -8.0 or global_position.y > VoxelWorld.WORLD_HEIGHT + 20.0:
		if game != null:
			game.recover_player()
		return

	if Input.is_action_just_pressed("mine"):
		mine_target()
	if Input.is_action_just_pressed("place"):
		place_target()
	if Input.is_action_just_pressed("attack"):
		attack_target()


func _unhandled_input(event: InputEvent) -> void:
	if game == null or not game.playing or game.ui_modal_open:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * look_sensitivity)
		_pitch = clampf(_pitch - event.relative.y * look_sensitivity, deg_to_rad(-88), deg_to_rad(88))
		camera.rotation.x = _pitch
	elif event is InputEventScreenDrag and touch_look_enabled:
		var screen_width := get_viewport().get_visible_rect().size.x
		if event.position.x > screen_width * 0.40:
			rotate_y(-event.relative.x * look_sensitivity * 1.65)
			_pitch = clampf(_pitch - event.relative.y * look_sensitivity * 1.65, deg_to_rad(-88), deg_to_rad(88))
			camera.rotation.x = _pitch


func _ray_hit() -> Dictionary:
	var origin := camera.global_position
	var endpoint := origin + (-camera.global_transform.basis.z * reach_distance)
	var query := PhysicsRayQueryParameters3D.create(origin, endpoint)
	query.exclude = [get_rid()]
	query.collision_mask = 1 | 4
	return get_world_3d().direct_space_state.intersect_ray(query)


func mine_target() -> void:
	if world == null or game == null:
		return
	var hit := _ray_hit()
	if hit.is_empty():
		return
	var collider: Object = hit.get("collider")
	if collider is VoxelMob:
		var mob_damage: float = float(game.get_weapon_damage())
		if game.is_network_client():
			game.request_mob_damage(collider.network_id, mob_damage)
		else:
			collider.take_damage(mob_damage)
		return
	var position := Vector3i((hit.position - hit.normal * 0.025).floor())
	var block := world.get_block_at(position)
	if block == VoxelWorld.AIR or block == VoxelWorld.WATER or block == VoxelWorld.BEDROCK:
		return
	var drop := block
	if block == VoxelWorld.GRASS:
		drop = VoxelWorld.DIRT
	elif block == VoxelWorld.COAL_ORE:
		drop = VoxelWorld.COAL
	elif block == VoxelWorld.IRON_ORE:
		drop = VoxelWorld.IRON_ORE
	game.add_item(drop, 1)
	game.request_world_block_change(position, VoxelWorld.AIR)


func place_target() -> void:
	if world == null or game == null:
		return
	var selected: int = game.get_selected_item()
	if not game.is_placeable(selected) or game.get_item_count(selected) <= 0:
		return
	var hit := _ray_hit()
	if hit.is_empty():
		return
	var position := Vector3i((hit.position + hit.normal * 0.025).floor())
	if global_position.distance_to(Vector3(position) + Vector3.ONE * 0.5) < 1.25:
		return
	if world.get_block_at(position) != VoxelWorld.AIR:
		return
	if game.request_world_block_change(position, selected):
		game.add_item(selected, -1)


func attack_target() -> void:
	var hit := _ray_hit()
	if hit.is_empty():
		return
	var collider: Object = hit.get("collider")
	if collider is VoxelMob:
		var damage: float = float(game.get_weapon_damage())
		if game.is_network_client():
			game.request_mob_damage(collider.network_id, damage)
		else:
			collider.take_damage(damage)


func take_damage(amount: float) -> void:
	health = maxf(0.0, health - amount)
	if health <= 0.0 and game != null:
		game.player_died()


func heal(amount: float) -> void:
	health = minf(100.0, health + amount)


func set_fov(value: float) -> void:
	camera.fov = clampf(value, 60.0, 105.0)
