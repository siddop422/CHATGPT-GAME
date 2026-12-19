extends CharacterBody3D
class_name VoxelMob

enum MobKind { SHEEP, PIG, ZOMBIE, CAVE_CRAWLER }

var kind := MobKind.SHEEP
var network_id := 0
var network_replica := false
var last_attacker_peer_id := 1
var game
var health := 8.0
var speed := 1.5
var target: VoxelPlayer
var _wander_direction := Vector3.ZERO
var _wander_timer := 0.0
var _attack_timer := 0.0
var _leg_phase := 0.0
var _legs: Array[MeshInstance3D] = []


func setup(game_node: Node, mob_kind: int, player: VoxelPlayer) -> void:
	game = game_node
	kind = mob_kind
	target = player
	health = 18.0 if kind == MobKind.ZOMBIE else 10.0
	speed = 2.35 if kind == MobKind.ZOMBIE else (2.0 if kind == MobKind.CAVE_CRAWLER else 1.35)
	collision_layer = 4
	collision_mask = 1 | 2
	_build_model()


func _build_model() -> void:
	var hostile := kind == MobKind.ZOMBIE or kind == MobKind.CAVE_CRAWLER
	var body_color := Color(0.26, 0.65, 0.30)
	var head_color := Color(0.38, 0.78, 0.43)
	var leg_color := Color(0.23, 0.28, 0.22)
	match kind:
		MobKind.SHEEP:
			body_color = Color(0.88, 0.88, 0.81)
			head_color = Color(0.56, 0.42, 0.38)
			leg_color = Color(0.28, 0.22, 0.21)
		MobKind.PIG:
			body_color = Color(0.91, 0.53, 0.59)
			head_color = Color(0.97, 0.66, 0.70)
			leg_color = Color(0.47, 0.29, 0.31)
		MobKind.ZOMBIE:
			body_color = Color(0.22, 0.47, 0.29)
			head_color = Color(0.38, 0.61, 0.39)
			leg_color = Color(0.20, 0.28, 0.48)
		MobKind.CAVE_CRAWLER:
			body_color = Color(0.31, 0.27, 0.43)
			head_color = Color(0.56, 0.42, 0.66)
			leg_color = Color(0.17, 0.15, 0.23)

	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.36
	capsule.height = 1.5
	var collision := CollisionShape3D.new()
	collision.shape = capsule
	collision.position.y = 0.75
	add_child(collision)

	_add_cube("Body", Vector3(0, 0.80, 0), Vector3(0.78, 0.76, 1.05), body_color)
	_add_cube("Head", Vector3(0, 1.48, -0.46), Vector3(0.48, 0.46, 0.48), head_color)
	for x in [-0.23, 0.23]:
		var eye := _add_cube("Eye", Vector3(x, 1.55, -0.705), Vector3(0.07, 0.07, 0.035), Color(0.12, 0.09, 0.08))
		if kind == MobKind.ZOMBIE or kind == MobKind.CAVE_CRAWLER:
			eye.scale = Vector3(0.10, 0.10, 0.05)
	for x in [-0.24, 0.24]:
		for z in [-0.32, 0.32]:
			var leg := _add_cube("Leg", Vector3(x, 0.31, z), Vector3(0.18, 0.58, 0.18), leg_color)
			_legs.append(leg)
	if kind == MobKind.ZOMBIE:
		_add_cube("ArmL", Vector3(-0.52, 0.9, -0.12), Vector3(0.18, 0.65, 0.18), head_color)
		_add_cube("ArmR", Vector3(0.52, 0.9, -0.12), Vector3(0.18, 0.65, 0.18), head_color)
	var body_shape := MeshInstance3D.new()
	body_shape.name = "Shadow Detail"
	add_child(body_shape)
	set_meta("voxel_mob", true)


func _add_cube(part_name: String, part_position: Vector3, part_scale: Vector3, color: Color) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = part_name
	var mesh := BoxMesh.new()
	mesh.size = part_scale
	mesh_instance.mesh = mesh
	mesh_instance.position = part_position
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.92
	mesh_instance.material_override = material
	add_child(mesh_instance)
	return mesh_instance


func _physics_process(delta: float) -> void:
	if network_replica or game == null or not game.playing or not is_instance_valid(target):
		return
	_wander_timer -= delta
	_attack_timer -= delta
	var target_position := target.global_position
	var target_peer_id := 1
	if game._network_session_active() and game.multiplayer.is_server():
		var nearest := global_position.distance_squared_to(target_position)
		for peer_id in game.remote_player_positions.keys():
			var candidate: Vector3 = game.remote_player_positions[peer_id]
			var distance := global_position.distance_squared_to(candidate)
			if distance < nearest:
				nearest = distance
				target_position = candidate
			target_peer_id = int(peer_id)

	var to_player := target_position - global_position
	to_player.y = 0
	var hostile := kind == MobKind.ZOMBIE or kind == MobKind.CAVE_CRAWLER
	var pursuing := hostile and to_player.length() < 18.0
	var direction := Vector3.ZERO
	if pursuing:
		direction = to_player.normalized()
	else:
		if _wander_timer <= 0.0:
			var angle := randf() * TAU
			_wander_direction = Vector3(cos(angle), 0, sin(angle))
			_wander_timer = randf_range(2.0, 5.0)
		direction = _wander_direction

	if hostile and to_player.length() < 1.5 and _attack_timer <= 0.0:
		var damage := 7.0 if kind == MobKind.ZOMBIE else 5.0
		if target_peer_id == 1:
			target.take_damage(damage)
		elif game._network_session_active() and game.multiplayer.is_server():
			game.damage_remote_player(target_peer_id, damage)
		_attack_timer = 1.4
	if direction.length() > 0.05:
		rotation.y = lerp_angle(rotation.y, atan2(-direction.x, -direction.z), delta * 5.0)
	var desired := direction * speed
	velocity.x = move_toward(velocity.x, desired.x, delta * 8.0)
	velocity.z = move_toward(velocity.z, desired.z, delta * 8.0)
	if not is_on_floor():
		velocity.y -= 22.0 * delta
	else:
		velocity.y = -0.5
	move_and_slide()
	_leg_phase += delta * (7.0 if direction.length() > 0.05 else 1.5)
	for i in range(_legs.size()):
		_legs[i].rotation.x = sin(_leg_phase + (PI if i % 2 == 0 else 0.0)) * 0.38


func take_damage(amount: float) -> void:
	if network_replica:
		return
	health -= amount
	if health <= 0.0:
		if game != null:
			game.call("mob_died", self, kind, last_attacker_peer_id)
		queue_free()
