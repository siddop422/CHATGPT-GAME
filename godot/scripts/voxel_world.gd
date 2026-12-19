extends Node3D
class_name VoxelWorld

signal chunk_built(chunk_coord: Vector2i)

const CHUNK_SIZE := 16
const WORLD_HEIGHT := 56
const SEA_LEVEL := 23

const AIR := 0
const GRASS := 1
const DIRT := 2
const STONE := 3
const SAND := 4
const WATER := 5
const LOG := 6
const LEAVES := 7
const PLANKS := 8
const CRAFTING_TABLE := 9
const COAL_ORE := 10
const IRON_ORE := 11
const SNOW := 12
const BEDROCK := 13
const STICK := 14
const WOOD_PICKAXE := 15
const COAL := 16
const RAW_MEAT := 17
const WOOL := 18
const IRON_INGOT := 19
const FURNACE := 20
const POLISHED_STONE := 21
const BRICKS := 22
const LANTERN := 23
const CHEST := 24
const OBSIDIAN := 25
const STONE_PICKAXE := 26
const IRON_PICKAXE := 27
const WOODEN_SWORD := 28
const STONE_SWORD := 29
const IRON_SWORD := 30
const MAX_ITEM_ID := IRON_SWORD

const FACE_NORMALS := [
	Vector3.UP, Vector3.DOWN, Vector3(0, 0, -1),
	Vector3(0, 0, 1), Vector3.LEFT, Vector3.RIGHT
]
const FACE_DIRS := [
	Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, -1),
	Vector3i(0, 0, 1), Vector3i(-1, 0, 0), Vector3i(1, 0, 0)
]
const FACE_CORNERS := [
	[Vector3(0,1,0), Vector3(0,1,1), Vector3(1,1,1), Vector3(1,1,0)],
	[Vector3(0,0,0), Vector3(1,0,0), Vector3(1,0,1), Vector3(0,0,1)],
	[Vector3(0,0,0), Vector3(0,1,0), Vector3(1,1,0), Vector3(1,0,0)],
	[Vector3(0,0,1), Vector3(1,0,1), Vector3(1,1,1), Vector3(0,1,1)],
	[Vector3(0,0,0), Vector3(0,0,1), Vector3(0,1,1), Vector3(0,1,0)],
	[Vector3(1,0,0), Vector3(1,1,0), Vector3(1,1,1), Vector3(1,0,1)]
]

var world_seed := 481516
var render_distance := 3
var chunks_per_frame := 1
var player: Node3D
var chunks: Dictionary = {}
var pending_chunks: Array[Vector2i] = []
var edits: Dictionary = {}
var last_center := Vector2i(999999, 999999)
var fluid_timer := 0.0
var fluid_frontier: Array[Vector3i] = []

var height_noise := FastNoiseLite.new()
var detail_noise := FastNoiseLite.new()
var ridge_noise := FastNoiseLite.new()
var cave_noise := FastNoiseLite.new()
var biome_noise := FastNoiseLite.new()
var moisture_noise := FastNoiseLite.new()

var atlas_texture: Texture2D
var solid_material: StandardMaterial3D
var water_material: ShaderMaterial


func _ready() -> void:
	_configure_noise()
	_create_materials()


func configure(p: Node3D, seed_value: int, distance: int) -> void:
	player = p
	world_seed = seed_value
	render_distance = clampi(distance, 2, 6)
	chunks_per_frame = 1
	_configure_noise()
	_queue_chunks(true)


# Creates a broad, level and fully supported first landing area. This avoids
# spawning above a cave, ocean or steep slope while the nearby chunks load.
func create_safe_spawn_pad(anchor: Vector2i) -> Vector3:
	var highest_surface := SEA_LEVEL + 2
	for x in range(anchor.x - 4, anchor.x + 5):
		for z in range(anchor.y - 4, anchor.y + 5):
			highest_surface = maxi(highest_surface, get_surface_height(x, z))

	var pad_y := clampi(highest_surface + 1, SEA_LEVEL + 3, WORLD_HEIGHT - 8)
	for x in range(anchor.x - 4, anchor.x + 5):
		for z in range(anchor.y - 4, anchor.y + 5):
			var surface := get_surface_height(x, z)
			# Fill uneven ground and water up to the shared platform height.
			for y in range(surface + 1, pad_y):
				edits[Vector3i(x, y, z)] = DIRT
			# A four-block support foundation prevents a hollow/cave spawn.
			for depth in range(1, 5):
				var foundation_block := DIRT if depth <= 2 else STONE
				edits[Vector3i(x, pad_y - depth, z)] = foundation_block
			edits[Vector3i(x, pad_y, z)] = GRASS
			# Clear trees and foliage over the landing area.
			for y in range(pad_y + 1, mini(pad_y + 10, WORLD_HEIGHT)):
				edits[Vector3i(x, y, z)] = AIR

	return Vector3(anchor.x + 0.5, pad_y + 4.0, anchor.y + 0.5)


# Synchronously build a safe ring before the player is allowed to move.
# The rest of the render distance is streamed in by _process().
func prepare_initial_chunks(world_position: Vector3, radius: int = 1) -> void:
	var center := Vector2i(
		floori(world_position.x / CHUNK_SIZE),
		floori(world_position.z / CHUNK_SIZE)
	)
	_queue_chunks(true)
	var initial: Array[Vector2i] = []
	for x in range(-radius, radius + 1):
		for z in range(-radius, radius + 1):
			initial.append(center + Vector2i(x, z))
	initial.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.distance_squared_to(center) < b.distance_squared_to(center)
	)
	for coord in initial:
		if not chunks.has(coord):
			_build_chunk(coord)
	# Recreate the streaming queue after the initial safety ring is ready.
	_queue_chunks(true)


func is_safe_player_position(position: Vector3) -> bool:
	if position.y < 1.0 or position.y >= WORLD_HEIGHT - 1:
		return false
	var x := floori(position.x)
	var z := floori(position.z)
	var surface := get_surface_height(x, z)
	var safe_floor := maxi(surface, SEA_LEVEL if surface < SEA_LEVEL else surface)
	return position.y >= float(safe_floor + 1) - 0.25


func is_chunk_loaded_at_position(position: Vector3) -> bool:
	var coord := Vector2i(
		floori(position.x / CHUNK_SIZE),
		floori(position.z / CHUNK_SIZE)
	)
	return chunks.has(coord)


# Build the next chunk on demand at a boundary instead of freezing movement
# while waiting for the background streaming queue to reach it.
func ensure_chunk_loaded_at_position(position: Vector3) -> bool:
	var coord := Vector2i(
		floori(position.x / CHUNK_SIZE),
		floori(position.z / CHUNK_SIZE)
	)
	if chunks.has(coord):
		return true
	_build_chunk(coord)
	return chunks.has(coord)


func _process(_delta: float) -> void:
	if player == null:
		return
	var center := Vector2i(
		floori(player.global_position.x / CHUNK_SIZE),
		floori(player.global_position.z / CHUNK_SIZE)
	)
	if center != last_center:
		_queue_chunks(true)
	var budget := chunks_per_frame
	while budget > 0 and not pending_chunks.is_empty():
		var coord: Vector2i = pending_chunks.pop_front()
		if _within_distance(coord, center, render_distance) and not chunks.has(coord):
			_build_chunk(coord)
			budget -= 1
	_unload_distant(center)
	fluid_timer += _delta
	if fluid_timer >= 0.22:
		fluid_timer = 0.0
		_step_water_flow()


func _configure_noise() -> void:
	height_noise.seed = world_seed
	height_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	height_noise.frequency = 0.0042
	height_noise.fractal_octaves = 4
	height_noise.fractal_gain = 0.48

	detail_noise.seed = world_seed + 71
	detail_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	detail_noise.frequency = 0.021
	detail_noise.fractal_octaves = 3

	ridge_noise.seed = world_seed + 191
	ridge_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	ridge_noise.frequency = 0.008
	ridge_noise.fractal_octaves = 3

	cave_noise.seed = world_seed + 503
	cave_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	cave_noise.frequency = 0.035
	cave_noise.fractal_octaves = 2

	biome_noise.seed = world_seed + 887
	biome_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	biome_noise.frequency = 0.0015

	moisture_noise.seed = world_seed + 1237
	moisture_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	moisture_noise.frequency = 0.003


func _queue_chunks(force: bool) -> void:
	if player == null:
		return
	var center := Vector2i(
		floori(player.global_position.x / CHUNK_SIZE),
		floori(player.global_position.z / CHUNK_SIZE)
	)
	if not force and center == last_center:
		return
	last_center = center
	pending_chunks.clear()
	var candidates: Array[Vector2i] = []
	for x in range(-render_distance, render_distance + 1):
		for z in range(-render_distance, render_distance + 1):
			var coord := center + Vector2i(x, z)
			if not chunks.has(coord):
				candidates.append(coord)
	candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.distance_squared_to(center) < b.distance_squared_to(center)
	)
	pending_chunks.assign(candidates)


func _within_distance(a: Vector2i, b: Vector2i, radius: int) -> bool:
	return abs(a.x - b.x) <= radius and abs(a.y - b.y) <= radius


func _unload_distant(center: Vector2i) -> void:
	var remove_list: Array[Vector2i] = []
	for key in chunks.keys():
		var coord: Vector2i = key
		if not _within_distance(coord, center, render_distance + 1):
			remove_list.append(coord)
	for coord in remove_list:
		var data: Dictionary = chunks[coord]
		if is_instance_valid(data.root):
			data.root.queue_free()
		chunks.erase(coord)


func _build_chunk(coord: Vector2i) -> void:
	var root := Node3D.new()
	root.name = "Chunk_%d_%d" % [coord.x, coord.y]
	root.position = Vector3(coord.x * CHUNK_SIZE, 0, coord.y * CHUNK_SIZE)
	add_child(root)

	var blocks := _generate_chunk_blocks(coord)
	var solid_vertices := PackedVector3Array()
	var solid_uvs := PackedVector2Array()
	var solid_normals := PackedVector3Array()
	var solid_indices := PackedInt32Array()
	var water_vertices := PackedVector3Array()
	var water_uvs := PackedVector2Array()
	var water_normals := PackedVector3Array()
	var water_indices := PackedInt32Array()

	for x in range(1, CHUNK_SIZE + 1):
		for y in range(1, WORLD_HEIGHT + 1):
			for z in range(1, CHUNK_SIZE + 1):
				var block := int(blocks[_block_index(x, y, z)])
				if block == AIR:
					continue
				if block == WATER:
					for face in range(6):
						var d: Vector3i = FACE_DIRS[face]
						var neighbor := int(blocks[_block_index(x + d.x, y + d.y, z + d.z)])
						if neighbor == WATER or _is_solid(neighbor):
							continue
						if face == 0 or (face >= 2 and neighbor == AIR):
							_append_face(
								water_vertices, water_uvs, water_normals, water_indices,
								Vector3(x - 1, y - 1, z - 1), face, 0, 0.035
							)
					continue

				for face in range(6):
					var dir: Vector3i = FACE_DIRS[face]
					var neighbor_block := int(blocks[_block_index(x + dir.x, y + dir.y, z + dir.z)])
					if _is_solid(neighbor_block):
						continue
					_append_face(
						solid_vertices, solid_uvs, solid_normals, solid_indices,
						Vector3(x - 1, y - 1, z - 1), face, _atlas_tile(block, face)
					)

	var solid_mesh := _make_mesh(solid_vertices, solid_uvs, solid_normals, solid_indices, solid_material)
	var solid_instance := MeshInstance3D.new()
	solid_instance.name = "Opaque Terrain"
	solid_instance.mesh = solid_mesh
	solid_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(solid_instance)

	if solid_indices.size() > 0:
		var body := StaticBody3D.new()
		body.name = "Terrain Collision"
		body.collision_layer = 1
		body.collision_mask = 1
		var shape_node := CollisionShape3D.new()
		var shape := ConcavePolygonShape3D.new()
		var faces := PackedVector3Array()
		for index in solid_indices:
			faces.append(solid_vertices[index])
		shape.set_faces(faces)
		# Two-sided collision prevents a character from falling through the
		# hollow triangle shell if a chunk is entered from its back side.
		shape.backface_collision = true
		shape_node.shape = shape
		body.add_child(shape_node)
		root.add_child(body)

	if water_indices.size() > 0:
		var water_mesh := _make_mesh(water_vertices, water_uvs, water_normals, water_indices, water_material)
		var water_instance := MeshInstance3D.new()
		water_instance.name = "Animated Water"
		water_instance.mesh = water_mesh
		water_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(water_instance)

	chunks[coord] = {"root": root, "blocks": blocks}
	chunk_built.emit(coord)
	if fluid_frontier.size() < 256:
		for x in range(1, CHUNK_SIZE + 1, 4):
			for z in range(1, CHUNK_SIZE + 1, 4):
				var wx := coord.x * CHUNK_SIZE + x - 1
				var wz := coord.y * CHUNK_SIZE + z - 1
				if get_surface_height(wx, wz) < SEA_LEVEL:
					var source := Vector3i(wx, SEA_LEVEL, wz)
					if get_block_at(source) == WATER and not fluid_frontier.has(source):
						fluid_frontier.append(source)


func _generate_chunk_blocks(coord: Vector2i) -> PackedByteArray:
	var width := CHUNK_SIZE + 2
	var height := WORLD_HEIGHT + 2
	var blocks := PackedByteArray()
	blocks.resize(width * height * width)

	for x in range(width):
		var wx := coord.x * CHUNK_SIZE + x - 1
		for z in range(width):
			var wz := coord.y * CHUNK_SIZE + z - 1
			var surface := get_surface_height(wx, wz)
			for y in range(height):
				var wy := y - 1
				blocks[_block_index(x, y, z)] = _natural_block(wx, wy, wz, surface)

	_stamp_trees(coord, blocks)
	for x in range(width):
		var wx := coord.x * CHUNK_SIZE + x - 1
		for y in range(height):
			var wy := y - 1
			for z in range(width):
				var wz := coord.y * CHUNK_SIZE + z - 1
				var position := Vector3i(wx, wy, wz)
				if edits.has(position):
					blocks[_block_index(x, y, z)] = int(edits[position])
	return blocks


func _stamp_trees(coord: Vector2i, blocks: PackedByteArray) -> void:
	var min_x := coord.x * CHUNK_SIZE - 2
	var min_z := coord.y * CHUNK_SIZE - 2
	var max_x := coord.x * CHUNK_SIZE + CHUNK_SIZE + 1
	var max_z := coord.y * CHUNK_SIZE + CHUNK_SIZE + 1
	for tx in range(min_x, max_x + 1):
		for tz in range(min_z, max_z + 1):
			var surface := get_surface_height(tx, tz)
			if surface <= SEA_LEVEL + 2 or surface >= WORLD_HEIGHT - 9:
				continue
			var temp := biome_noise.get_noise_2d(tx, tz)
			var moisture := moisture_noise.get_noise_2d(tx, tz)
			if temp > 0.54 or temp < -0.73:
				continue
			var density := 75 if moisture < -0.15 else 230
			if _hash2(tx, tz) % 10000 >= density:
				continue
			var tree_height := 4 + (_hash2(tx + 91, tz - 37) % 3)
			for y in range(surface + 1, surface + tree_height + 1):
				_set_local_block(blocks, coord, tx, y, tz, LOG)
			var crown_y := surface + tree_height
			for dy in range(-1, 3):
				var radius := 1 if dy == 2 else (2 if dy >= 0 else 1)
				for dx in range(-radius, radius + 1):
					for dz in range(-radius, radius + 1):
						if abs(dx) + abs(dz) > radius + 1:
							continue
						var lx := tx + dx
						var lz := tz + dz
						var index := _world_to_local_index(coord, lx, crown_y + dy, lz)
						if index >= 0 and int(blocks[index]) == AIR:
							blocks[index] = LEAVES


func _set_local_block(blocks: PackedByteArray, coord: Vector2i, wx: int, wy: int, wz: int, block: int) -> void:
	var index := _world_to_local_index(coord, wx, wy, wz)
	if index >= 0:
		blocks[index] = block


func _world_to_local_index(coord: Vector2i, wx: int, wy: int, wz: int) -> int:
	var lx := wx - coord.x * CHUNK_SIZE + 1
	var ly := wy + 1
	var lz := wz - coord.y * CHUNK_SIZE + 1
	if lx < 0 or lx >= CHUNK_SIZE + 2 or ly < 0 or ly >= WORLD_HEIGHT + 2 or lz < 0 or lz >= CHUNK_SIZE + 2:
		return -1
	return _block_index(lx, ly, lz)


func _block_index(x: int, y: int, z: int) -> int:
	return (x * (WORLD_HEIGHT + 2) + y) * (CHUNK_SIZE + 2) + z


func _natural_block(x: int, y: int, z: int, known_surface: int = -1) -> int:
	if y < 0:
		return BEDROCK
	if y == 0:
		return BEDROCK
	if y >= WORLD_HEIGHT:
		return AIR
	var surface := known_surface if known_surface >= 0 else get_surface_height(x, z)
	if y <= surface:
		if y > 4 and y < surface - 4:
			var cave_value := cave_noise.get_noise_3d(float(x), float(y) * 1.18, float(z))
			if cave_value > 0.56:
				return AIR
		var temp := biome_noise.get_noise_2d(x, z)
		var moisture := moisture_noise.get_noise_2d(x, z)
		if y == surface:
			if surface <= SEA_LEVEL + 2:
				return SAND
			if temp < -0.73 and surface > 36:
				return SNOW
			if temp > 0.54:
				return SAND
			return GRASS
		if y >= surface - 3:
			if surface <= SEA_LEVEL + 2 or temp > 0.54:
				return SAND
			return DIRT
		var vein := _hash3(x, y, z) % 10000
		if y < 30 and vein < 18:
			return IRON_ORE
		if vein >= 18 and vein < 72:
			return COAL_ORE
		return STONE
	if y <= SEA_LEVEL and surface < SEA_LEVEL:
		return WATER
	return AIR


func get_surface_height(x: int, z: int) -> int:
	var broad := height_noise.get_noise_2d(x, z)
	var detail := detail_noise.get_noise_2d(x, z)
	var ridge := 1.0 - absf(ridge_noise.get_noise_2d(x, z))
	var mountain := pow(ridge, 2.2) * 13.0
	return clampi(roundi(22.0 + broad * 9.0 + detail * 2.8 + mountain), 5, WORLD_HEIGHT - 8)


func get_block_at(position: Vector3i) -> int:
	if position.y < 0:
		return BEDROCK
	if position.y >= WORLD_HEIGHT:
		return AIR
	if edits.has(position):
		return int(edits[position])
	var coord := Vector2i(
		floori(float(position.x) / CHUNK_SIZE),
		floori(float(position.z) / CHUNK_SIZE)
	)
	if chunks.has(coord):
		var local: Vector2i = Vector2i(
			posmod(position.x, CHUNK_SIZE) + 1,
			posmod(position.z, CHUNK_SIZE) + 1
		)
		var data: PackedByteArray = chunks[coord].blocks
		return int(data[_block_index(local.x, position.y + 1, local.y)])
	return _natural_block(position.x, position.y, position.z)


func set_block(position: Vector3i, block: int) -> bool:
	if position.y <= 0 or position.y >= WORLD_HEIGHT:
		return false
	if block < AIR or block > OBSIDIAN:
		return false
	var natural := _natural_block(position.x, position.y, position.z)
	if block == natural:
		edits.erase(position)
	else:
		edits[position] = block
	var center := Vector2i(
		floori(float(position.x) / CHUNK_SIZE),
		floori(float(position.z) / CHUNK_SIZE)
	)
	var rebuild: Array[Vector2i] = [center]
	var lx := posmod(position.x, CHUNK_SIZE)
	var lz := posmod(position.z, CHUNK_SIZE)
	if lx == 0: rebuild.append(center + Vector2i(-1, 0))
	if lx == CHUNK_SIZE - 1: rebuild.append(center + Vector2i(1, 0))
	if lz == 0: rebuild.append(center + Vector2i(0, -1))
	if lz == CHUNK_SIZE - 1: rebuild.append(center + Vector2i(0, 1))
	for coord in rebuild:
		if chunks.has(coord):
			_rebuild_chunk(coord)
	if block == AIR:
		for direction in [Vector3i(0,1,0), Vector3i(0,-1,0), Vector3i(-1,0,0), Vector3i(1,0,0), Vector3i(0,0,1), Vector3i(0,0,-1)]:
			var neighbor: Vector3i = position + direction
			if get_block_at(neighbor) == WATER and not fluid_frontier.has(neighbor):
				fluid_frontier.append(neighbor)
	return true


func _rebuild_chunk(coord: Vector2i) -> void:
	if chunks.has(coord):
		var old_root: Node3D = chunks[coord].root
		if is_instance_valid(old_root):
			old_root.queue_free()
		chunks.erase(coord)
	_build_chunk(coord)


func _is_solid(block: int) -> bool:
	return block != AIR and block != WATER


func _atlas_tile(block: int, face: int) -> int:
	match block:
		GRASS: return 0 if face == 0 else (2 if face == 1 else 1)
		DIRT: return 2
		STONE: return 3
		SAND: return 4
		LOG: return 6 if face <= 1 else 5
		LEAVES: return 7
		PLANKS: return 8
		CRAFTING_TABLE: return 9 if face == 0 else (2 if face == 1 else 8)
		COAL_ORE: return 10
		IRON_ORE: return 11
		SNOW: return 12
		BEDROCK: return 13
		FURNACE: return 15
		POLISHED_STONE: return 3
		BRICKS: return 16
		LANTERN: return 18
		CHEST: return 19
		OBSIDIAN: return 20
		_: return 3


func _append_face(
	vertices: PackedVector3Array,
	uvs: PackedVector2Array,
	normals: PackedVector3Array,
	indices: PackedInt32Array,
	origin: Vector3,
	face: int,
	tile: int,
	lift: float = 0.0
) -> void:
	var start := vertices.size()
	var corners: Array = FACE_CORNERS[face]
	for corner in corners:
		var point: Vector3 = origin + corner
		if lift > 0.0 and face == 0:
			point.y += lift
		vertices.append(point)
		normals.append(FACE_NORMALS[face])
	var base_u := float(tile % 8) * 0.125 + 0.001
	var base_v := float(int(tile / 8)) * 0.25 + 0.001
	var step_u := 0.123
	var step_v := 0.248
	uvs.append(Vector2(base_u, base_v))
	uvs.append(Vector2(base_u, base_v + step_v))
	uvs.append(Vector2(base_u + step_u, base_v + step_v))
	uvs.append(Vector2(base_u + step_u, base_v))
	indices.append_array(PackedInt32Array([start, start + 1, start + 2, start, start + 2, start + 3]))


func _make_mesh(
	vertices: PackedVector3Array,
	uvs: PackedVector2Array,
	normals: PackedVector3Array,
	indices: PackedInt32Array,
	material: Material
) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if indices.is_empty():
		return mesh
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	return mesh


func _create_materials() -> void:
	atlas_texture = _make_atlas()
	solid_material = StandardMaterial3D.new()
	solid_material.albedo_texture = atlas_texture
	solid_material.albedo_color = Color.WHITE
	solid_material.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	solid_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	solid_material.roughness = 1.0
	# Voxel faces should remain visible from either side to prevent holes on
	# compatibility/mobile drivers and when looking at chunk seams.
	solid_material.cull_mode = BaseMaterial3D.CULL_DISABLED

	var water_shader := Shader.new()
	water_shader.code = """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled;
uniform vec4 water_tint : source_color = vec4(0.24, 0.53, 0.78, 0.74);
void vertex() {
	vec3 world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += sin(world_position.x * 0.58 + TIME * 1.45) * 0.035;
	VERTEX.y += cos(world_position.z * 0.49 - TIME * 1.12) * 0.028;
}
void fragment() {
	ALBEDO = water_tint.rgb;
	ALPHA = water_tint.a;
	ROUGHNESS = 0.17;
	METALLIC = 0.08;
}
"""
	water_material = ShaderMaterial.new()
	water_material.shader = water_shader


func _make_atlas() -> Texture2D:
	const TILE_SIZE := 16
	var image := Image.create(128, 64, false, Image.FORMAT_RGBA8)
	var palettes := [
		[Color8(79, 157, 60), Color8(99, 180, 72), Color8(63, 137, 51)],
		[Color8(118, 83, 50), Color8(137, 96, 58), Color8(99, 68, 43)],
		[Color8(116, 79, 49), Color8(132, 92, 58), Color8(97, 65, 42)],
		[Color8(117, 120, 126), Color8(143, 146, 151), Color8(92, 96, 103)],
		[Color8(211, 190, 132), Color8(232, 213, 155), Color8(190, 168, 109)],
		[Color8(108, 72, 43), Color8(132, 91, 54), Color8(87, 56, 34)],
		[Color8(151, 105, 65), Color8(181, 133, 84), Color8(118, 77, 48)],
		[Color8(48, 122, 51), Color8(66, 148, 62), Color8(35, 99, 42)],
		[Color8(163, 111, 63), Color8(187, 133, 78), Color8(136, 90, 49)],
		[Color8(130, 91, 54), Color8(163, 117, 68), Color8(100, 69, 42)],
		[Color8(101, 98, 94), Color8(123, 120, 113), Color8(72, 70, 68)],
		[Color8(139, 111, 83), Color8(180, 144, 107), Color8(104, 86, 69)],
		[Color8(225, 235, 244), Color8(247, 250, 255), Color8(193, 211, 228)],
		[Color8(55, 57, 63), Color8(77, 78, 84), Color8(39, 40, 45)],
		[Color8(92, 151, 69), Color8(119, 171, 84), Color8(73, 127, 58)],
		[Color8(96, 84, 70), Color8(122, 103, 81), Color8(69, 63, 55)],
		[Color8(147, 151, 156), Color8(176, 181, 186), Color8(113, 119, 126)],
		[Color8(145, 66, 51), Color8(177, 86, 66), Color8(111, 48, 40)],
		[Color8(230, 169, 68), Color8(255, 209, 100), Color8(187, 112, 42)],
		[Color8(151, 103, 61), Color8(181, 129, 78), Color8(111, 72, 43)],
		[Color8(45, 39, 63), Color8(67, 56, 91), Color8(29, 26, 43)]
	]
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed
	for tile in range(palettes.size()):
		var origin := Vector2i((tile % 8) * TILE_SIZE, int(tile / 8) * TILE_SIZE)
		for y in range(TILE_SIZE):
			for x in range(TILE_SIZE):
				var base: Color = palettes[tile][rng.randi_range(0, 2)]
				var variation := rng.randf_range(0.88, 1.12)
				var color := Color(
					clampf(base.r * variation, 0.0, 1.0),
					clampf(base.g * variation, 0.0, 1.0),
					clampf(base.b * variation, 0.0, 1.0),
					1.0
				)
				if tile == 6 or tile == 8:
					if x % 5 == 0:
						color = color.darkened(0.20)
				if tile == 7 and rng.randf() < 0.12:
					color = Color8(35, 100, 40)
				image.set_pixel(origin.x + x, origin.y + y, color)
	# Grass sides use the upper strip for grass and soil for the lower strip.
	for x in range(TILE_SIZE):
		for y in range(5):
			image.set_pixel(TILE_SIZE + x, y, palettes[0][rng.randi_range(0, 2)])
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	return texture


func _hash2(x: int, z: int) -> int:
	var h: int = x * 374761393 + z * 668265263 + world_seed * 1442695041
	h = (h ^ (h >> 13)) * 1274126177
	return int(h ^ (h >> 16)) & 0x7fffffff


func _hash3(x: int, y: int, z: int) -> int:
	return _hash2(x + y * 719, z - y * 313)


func force_refresh() -> void:
	last_center = Vector2i(999999, 999999)
	_queue_chunks(true)

func clear_generated_chunks() -> void:
	for data in chunks.values():
		if is_instance_valid(data.root):
			data.root.queue_free()
	chunks.clear()
	pending_chunks.clear()
	last_center = Vector2i(999999, 999999)
	fluid_frontier.clear()


func rebuild_loaded_chunks() -> void:
	var loaded: Array[Vector2i] = []
	for key in chunks.keys():
		loaded.append(key)
	for coord in loaded:
		_rebuild_chunk(coord)


func _step_water_flow() -> void:
	if fluid_frontier.is_empty():
		return
	var changed_chunks: Dictionary = {}
	var steps := mini(5, fluid_frontier.size())
	for _step in range(steps):
		var source: Vector3i = fluid_frontier.pop_front()
		if get_block_at(source) != WATER:
			continue
		var below := source + Vector3i(0, -1, 0)
		if below.y > 0 and get_block_at(below) == AIR:
			_write_fluid(below, changed_chunks)
			if not fluid_frontier.has(below):
				fluid_frontier.append(below)
			continue
		var directions: Array[Vector3i] = [
			Vector3i(-1, 0, 0), Vector3i(1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)
		]
		directions.shuffle()
		for direction in directions:
			var side := source + direction
			if side.y <= SEA_LEVEL and side.y > 0 and get_block_at(side) == AIR:
				if _hash2(side.x, side.z) % 100 < 42:
					_write_fluid(side, changed_chunks)
					if not fluid_frontier.has(side):
						fluid_frontier.append(side)
					break
	for coord in changed_chunks.keys():
		if chunks.has(coord):
			_rebuild_chunk(coord)


func _write_fluid(position: Vector3i, changed_chunks: Dictionary) -> void:
	var natural := _natural_block(position.x, position.y, position.z)
	if natural == WATER:
		edits.erase(position)
	else:
		edits[position] = WATER
	var coord := Vector2i(
		floori(float(position.x) / CHUNK_SIZE),
		floori(float(position.z) / CHUNK_SIZE)
	)
	changed_chunks[coord] = true

func export_edits() -> Array:
	var rows: Array = []
	for position in edits.keys():
		var p: Vector3i = position
		rows.append([p.x, p.y, p.z, int(edits[position])])
	return rows


func import_edits(rows: Array) -> void:
	edits.clear()
	for row in rows:
		if row is Array and row.size() == 4:
			edits[Vector3i(int(row[0]), int(row[1]), int(row[2]))] = int(row[3])
