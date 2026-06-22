extends RefCounted

static func create_avatar(node_name: String, uniform_color: Color, accent_color: Color, facing: float, sport: String) -> Node3D:
	return _build_avatar(
		node_name,
		uniform_color,
		accent_color,
		Color(1.0, 0.76, 0.52),
		Color(0.08, 0.09, 0.1),
		Color(0.94, 0.95, 0.9),
		"",
		1.0,
		facing,
		sport
	)


static func create_avatar_from_config(node_name: String, avatar_config: Dictionary, fallback_uniform_color: Color, fallback_accent_color: Color, facing: float, sport: String) -> Node3D:
	var avatar := _build_avatar(
		node_name,
		_config_color(avatar_config, "uniform_color", fallback_uniform_color),
		_config_color(avatar_config, "accent_color", fallback_accent_color),
		_config_color(avatar_config, "skin_color", Color(1.0, 0.76, 0.52)),
		_config_color(avatar_config, "hair_color", Color(0.08, 0.09, 0.1)),
		_config_color(avatar_config, "shoe_color", Color(0.94, 0.95, 0.9)),
		str(avatar_config.get("headwear", "")),
		clampf(float(avatar_config.get("height_scale", 1.0)), 0.86, 1.14),
		facing,
		sport
	)
	avatar.set_meta("avatar_id", str(avatar_config.get("id", "")))
	avatar.set_meta("avatar_name", str(avatar_config.get("name", node_name)))
	return avatar


static func _build_avatar(node_name: String, uniform_color: Color, accent_color: Color, skin_color: Color, hair_color: Color, shoe_color: Color, headwear: String, height_scale: float, facing: float, sport: String) -> Node3D:
	var avatar := Node3D.new()
	avatar.name = node_name
	avatar.scale = Vector3(1.0, height_scale, 1.0)

	var skin := _material(skin_color)
	var uniform := _material(uniform_color)
	var accent := _material(accent_color)
	var dark := _material(hair_color)
	var shoe := _material(shoe_color)

	avatar.add_child(_mesh("Shadow", _cylinder_mesh(0.48, 0.018, 14), Vector3(0, 0.025, 0), _material(Color(0.03, 0.04, 0.04, 0.32))))
	avatar.add_child(_mesh("Torso", _cylinder_mesh(0.34, 0.92, 7), Vector3(0, 0.9, 0), uniform))
	avatar.add_child(_mesh("Head", _sphere_mesh(0.24, 9, 5), Vector3(0, 1.52, 0), skin))
	avatar.add_child(_mesh("Hair", _box_mesh(Vector3(0.34, 0.1, 0.28)), Vector3(0, 1.72, -0.03), dark))
	_add_headwear(avatar, headwear, accent, dark, facing)

	avatar.add_child(_limb("LeftArm", Vector3(0.16, 0.68, 0.16), Vector3(-0.43, 1.02, facing * 0.02), Vector3(0, 0, 0.26), skin))
	avatar.add_child(_limb("RightArm", Vector3(0.16, 0.72, 0.16), Vector3(0.46, 0.98, facing * 0.14), Vector3(0.0, 0.0, -0.36), skin))
	avatar.add_child(_limb("LeftLeg", Vector3(0.18, 0.58, 0.18), Vector3(-0.16, 0.36, 0), Vector3(0.08, 0.0, 0.05), accent))
	avatar.add_child(_limb("RightLeg", Vector3(0.18, 0.58, 0.18), Vector3(0.16, 0.36, 0), Vector3(-0.08, 0.0, -0.05), accent))
	avatar.add_child(_mesh("LeftShoe", _box_mesh(Vector3(0.24, 0.09, 0.36)), Vector3(-0.16, 0.08, facing * 0.09), shoe))
	avatar.add_child(_mesh("RightShoe", _box_mesh(Vector3(0.24, 0.09, 0.36)), Vector3(0.16, 0.08, facing * 0.09), shoe))

	if sport == "tennis":
		avatar.add_child(_mesh("RacketHandle", _box_mesh(Vector3(0.08, 0.58, 0.08)), Vector3(0.69, 0.8, facing * 0.22), dark))
		var face := _mesh("RacketFace", _cylinder_mesh(0.27, 0.055, 12), Vector3(0.78, 1.14, facing * 0.34), _material(Color(0.98, 0.98, 0.9)))
		face.rotation_degrees.z = 12.0
		avatar.add_child(face)
	else:
		avatar.add_child(_mesh("Wristband", _box_mesh(Vector3(0.2, 0.12, 0.2)), Vector3(0.46, 1.18, facing * 0.18), accent))

	return avatar


static func _add_headwear(avatar: Node3D, headwear: String, accent: Material, hair: Material, facing: float) -> void:
	match headwear:
		"headband":
			avatar.add_child(_mesh("Headband", _box_mesh(Vector3(0.42, 0.07, 0.1)), Vector3(0, 1.6, facing * 0.21), accent))
		"cap":
			avatar.add_child(_mesh("Cap", _box_mesh(Vector3(0.42, 0.1, 0.36)), Vector3(0, 1.74, -0.01), accent))
			avatar.add_child(_mesh("CapBill", _box_mesh(Vector3(0.34, 0.035, 0.18)), Vector3(0, 1.69, facing * 0.24), accent))
		"visor":
			avatar.add_child(_mesh("VisorBand", _box_mesh(Vector3(0.44, 0.07, 0.1)), Vector3(0, 1.62, facing * 0.2), hair))
			avatar.add_child(_mesh("VisorBill", _box_mesh(Vector3(0.36, 0.035, 0.2)), Vector3(0, 1.63, facing * 0.28), accent))


static func _limb(node_name: String, size: Vector3, position: Vector3, rotation: Vector3, material: Material) -> MeshInstance3D:
	var node := _mesh(node_name, _box_mesh(size), position, material)
	node.rotation = rotation
	return node


static func _mesh(node_name: String, mesh: Mesh, position: Vector3, material: Material) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = node_name
	mesh_instance.mesh = mesh
	mesh_instance.position = position
	mesh_instance.material_override = material
	return mesh_instance


static func _box_mesh(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


static func _sphere_mesh(radius: float, radial_segments: int, rings: int) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = radial_segments
	mesh.rings = rings
	return mesh


static func _cylinder_mesh(radius: float, height: float, radial_segments: int) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = radial_segments
	return mesh


static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.82
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


static func _config_color(config: Dictionary, key: String, fallback: Color) -> Color:
	var value: Variant = config.get(key, fallback)
	if typeof(value) == TYPE_COLOR:
		return value
	if typeof(value) == TYPE_STRING:
		var text := str(value)
		if text != "":
			return Color.html(text)
	return fallback
