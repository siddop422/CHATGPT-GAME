extends Node3D
class_name NetworkAvatar

var target_position := Vector3.ZERO
var target_yaw := 0.0
var peer_id := 0
var display_name := "Player"


func _ready() -> void:
	_build_avatar()


func setup_remote(id: int, start_position: Vector3) -> void:
	peer_id = id
	display_name = "Player %d" % id
	global_position = start_position
	target_position = start_position
	var label := get_node_or_null("PlayerName") as Label3D
	if label != null:
		label.text = display_name
	var body := get_node_or_null("Body") as MeshInstance3D
	if body != null and body.material_override is StandardMaterial3D:
		var material := body.material_override as StandardMaterial3D
		material.albedo_color = Color.from_hsv(float(peer_id % 9) / 9.0, 0.58, 0.88)


func set_network_state(position: Vector3, yaw: float) -> void:
	target_position = position
	target_yaw = yaw


func _process(delta: float) -> void:
	var blend := minf(1.0, delta * 13.0)
	global_position = global_position.lerp(target_position, blend)
	rotation.y = lerp_angle(rotation.y, target_yaw, blend)


func _build_avatar() -> void:
	var body := MeshInstance3D.new()
	body.name = "Body"
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.34
	capsule.height = 1.55
	body.mesh = capsule
	body.position.y = 0.82
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.from_hsv(float(peer_id % 9) / 9.0, 0.58, 0.88)
	material.roughness = 0.9
	body.material_override = material
	add_child(body)

	var head := MeshInstance3D.new()
	head.name = "Head"
	var head_mesh := BoxMesh.new()
	head_mesh.size = Vector3(0.48, 0.48, 0.48)
	head.mesh = head_mesh
	head.position = Vector3(0, 1.82, 0)
	var head_material := StandardMaterial3D.new()
	head_material.albedo_color = Color(0.78, 0.62, 0.48)
	head_material.roughness = 0.95
	head.material_override = head_material
	add_child(head)

	var label := Label3D.new()
	label.name = "PlayerName"
	label.text = display_name
	label.position.y = 2.35
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 32
	label.outline_size = 8
	label.modulate = Color(1, 1, 1, 0.95)
	add_child(label)
