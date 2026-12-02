class_name SeeSawSceneBuilder
extends RefCounted
## B3 demo scenes (owner: Biswarup): the three environments the project is evaluated in, standing in for the
## paper's three Fig. 1 scenes (a modern living room, a saloon, a street). Each is a plain shell (floor, walls,
## a few architectural pieces) filled with real CC0 props from godot/assets/props (see tools/fetch_props.py).
## The original primitive test room stays as `test_room`: it is what the exact-geometry tests use.
##
## Every scene is built so a capture from `start` has something in front of something else, on purpose:
## free-standing occluders (shelf, post, road barrier, furniture) with open wall behind, for the A6 checks.
##
## `build()` returns {start, yaw_deg, environment, missing, props}. `missing` lists props whose files are not on
## disk (run tools/fetch_props.py); the scene is still usable, just emptier.

const NAMES: Array[String] = ["test_room", "living_room", "saloon", "street"]


static func build(world: SeeSawDemoWorld, scenario: String) -> Dictionary:
	match scenario:
		"living_room":
			return _living_room(world)
		"saloon":
			return _saloon(world)
		"street":
			return _street(world)
	return {}


# --- living room (7 x 8 x 2.8 m) -----------------------------------------------------------------

static func _living_room(world: SeeSawDemoWorld) -> Dictionary:
	var missing: Array[String] = []
	var lo := Vector3(-3.5, 0.0, -5.5)
	var hi := Vector3(3.5, 2.8, 2.5)
	var plaster := world.make_material(Color(0.92, 0.9, 0.85), world.noise_texture(Color(0.92, 0.9, 0.85), 0.03, 41))
	var accent := world.make_material(Color(0.42, 0.55, 0.52), world.noise_texture(Color(0.42, 0.55, 0.52), 0.04, 43))
	var floor_wood := world.make_material(Color(0.7, 0.55, 0.4), world.stripe_texture(Color(0.72, 0.57, 0.42), Color(0.62, 0.48, 0.34), 14, 128))
	_room(world, lo, hi, floor_wood, accent, plaster, plaster, plaster, world.make_material(Color(0.97, 0.97, 0.95)))
	var rug := world.make_material(Color(0.55, 0.3, 0.28), world.noise_texture(Color(0.55, 0.3, 0.28), 0.08, 45))
	world.add_box("Rug", Vector3(0.0, 0.01, -2.4), Vector3(3.4, 0.02, 2.4), rug)

	# Media wall.
	_prop(world, "modern_wooden_cabinet", Vector3(0.0, 0.0, -5.2), 0.0, missing)
	_prop(world, "Television_01", Vector3(-0.35, 0.68, -5.2), 0.0, missing)
	_prop(world, "mantel_clock_01", Vector3(0.9, 0.68, -5.2), 0.0, missing)
	_prop(world, "ceramic_vase_01", Vector3(-1.05, 0.68, -5.2), 0.0, missing)
	_prop(world, "fancy_picture_frame_01", Vector3(-2.3, 1.7, -5.48), 0.0, missing, "center")
	_prop(world, "hanging_picture_frame_01", Vector3(2.3, 1.6, -5.48), 0.0, missing, "center")
	# Seating group facing it.
	_prop(world, "Sofa_01", Vector3(0.0, 0.0, -0.8), 180.0, missing)
	_prop(world, "modern_coffee_table_01", Vector3(0.0, 0.0, -2.5), 0.0, missing)
	_prop(world, "modern_arm_chair_01", Vector3(-2.3, 0.0, -2.5), 90.0, missing)
	_prop(world, "mid_century_lounge_chair", Vector3(2.3, 0.0, -2.4), -90.0, missing)
	_prop(world, "ceramic_vase_03", Vector3(0.2, 0.39, -2.5), 0.0, missing)
	# Left wall: second sofa, side table with a succulent.
	_prop(world, "sofa_02", Vector3(-3.0, 0.0, 0.5), 90.0, missing)
	_prop(world, "side_table_01", Vector3(-2.9, 0.0, -1.2), 0.0, missing)
	_prop(world, "potted_plant_04", Vector3(-2.9, 0.55, -1.2), 0.0, missing)
	_prop(world, "fancy_picture_frame_01", Vector3(-3.48, 1.6, 0.5), 90.0, missing, "center")
	# Right side: tall shelf standing free as a divider (open wall behind it), lamp, planter.
	_prop(world, "Shelf_01", Vector3(1.4, 0.0, -3.6), 0.0, missing)
	_prop(world, "side_table_01", Vector3(2.6, 0.0, -0.5), 0.0, missing)
	_prop(world, "desk_lamp_arm_01", Vector3(2.6, 0.55, -0.5), 200.0, missing)
	_prop(world, "planter_box_03", Vector3(3.0, 0.0, -4.9), 0.0, missing)
	_prop(world, "modern_ceiling_lamp_01", Vector3(0.0, 1.85, -2.5), 0.0, missing)

	return {
		"start": Vector3(0.0, 1.6, 0.9), "yaw_deg": 0.0, "missing": missing,
		"environment": {"background": Color(0.7, 0.78, 0.88), "ambient": Color(0.85, 0.84, 0.82), "ambient_energy": 0.8, "sun_energy": 0.5},
	}


# --- saloon (9 x 9 x 3.4 m) ---------------------------------------------------------------------

static func _saloon(world: SeeSawDemoWorld) -> Dictionary:
	var missing: Array[String] = []
	var lo := Vector3(-4.5, 0.0, -6.0)
	var hi := Vector3(4.5, 3.4, 3.0)
	var planks := world.make_material(Color(0.5, 0.33, 0.2), world.stripe_texture(Color(0.52, 0.35, 0.21), Color(0.43, 0.28, 0.17), 20, 128))
	var wall_planks := world.make_material(Color(0.6, 0.45, 0.3), world.stripe_texture(Color(0.62, 0.47, 0.32), Color(0.52, 0.38, 0.25), 12, 128))
	var ceiling := world.make_material(Color(0.4, 0.28, 0.18), world.noise_texture(Color(0.4, 0.28, 0.18), 0.05, 47))
	_room(world, lo, hi, planks, wall_planks, wall_planks, wall_planks, wall_planks, ceiling)
	var wood := world.make_material(Color(0.4, 0.26, 0.15), world.stripe_texture(Color(0.42, 0.28, 0.16), Color(0.34, 0.22, 0.12), 8, 128))
	# Roof posts: round timber, one of them standing free in front of the bar.
	for post: Vector3 in [Vector3(1.0, 1.7, -2.5), Vector3(-3.4, 1.7, -2.5), Vector3(3.4, 1.7, -2.5)]:
		world.add_cylinder("Post", post, 0.14, 3.4, wood)

	# The bar: two counters end to end, back-bar cabinets, stock on top.
	_prop(world, "painted_wooden_table", Vector3(-1.2, 0.0, -4.3), 0.0, missing)
	_prop(world, "painted_wooden_table", Vector3(1.2, 0.0, -4.3), 0.0, missing)
	_prop(world, "painted_wooden_cabinet_02", Vector3(-1.6, 0.0, -5.6), 0.0, missing)
	_prop(world, "painted_wooden_cabinet_02", Vector3(1.6, 0.0, -5.6), 0.0, missing)
	_prop(world, "CashRegister_01", Vector3(-2.0, 0.96, -4.3), 15.0, missing)
	_prop(world, "brass_goblets", Vector3(-0.6, 0.96, -4.3), 0.0, missing)
	_prop(world, "brass_pot_01", Vector3(0.4, 0.96, -4.3), 0.0, missing)
	_prop(world, "Lantern_01", Vector3(1.4, 0.96, -4.2), 0.0, missing)
	_prop(world, "bull_head", Vector3(0.0, 2.3, -5.85), 0.0, missing, "center")
	_prop(world, "hanging_picture_frame_02", Vector3(-3.2, 1.9, -5.9), 0.0, missing, "center")
	_prop(world, "Ukulele_01", Vector3(3.4, 1.8, -5.92), 0.0, missing, "center")
	for stool_x: float in [-1.8, -0.6, 0.6, 1.8]:
		_prop(world, "bar_chair_round_01", Vector3(stool_x, 0.0, -3.3), 0.0, missing)
	# Barrels in the corners.
	_prop(world, "Barrel_01", Vector3(-4.0, 0.0, -5.3), 0.0, missing)
	_prop(world, "Barrel_02", Vector3(-3.3, 0.0, -5.5), 30.0, missing)
	_prop(world, "barrel_03", Vector3(4.0, 0.0, -5.2), 0.0, missing)
	_prop(world, "barrel_03", Vector3(3.3, 0.0, -5.5), 60.0, missing)
	# Tables with chairs: card table on the left, round table on the right.
	_prop(world, "round_wooden_table_01", Vector3(-3.0, 0.0, -0.8), 0.0, missing)
	_prop(world, "painted_wooden_chair_01", Vector3(-3.0, 0.0, -1.9), 0.0, missing)
	_prop(world, "painted_wooden_chair_02", Vector3(-3.0, 0.0, 0.3), 180.0, missing)
	_prop(world, "painted_wooden_chair_01", Vector3(-1.9, 0.0, -0.8), -90.0, missing)
	_prop(world, "round_wooden_table_02", Vector3(3.0, 0.0, -1.2), 0.0, missing)
	_prop(world, "painted_wooden_chair_02", Vector3(3.0, 0.0, -2.0), 0.0, missing)
	_prop(world, "painted_wooden_chair_01", Vector3(2.2, 0.0, -1.2), 90.0, missing)
	_prop(world, "folding_wooden_stool", Vector3(3.9, 0.0, -2.9), 0.0, missing)
	_prop(world, "WoodenTable_01", Vector3(-4.0, 0.0, -3.4), 90.0, missing)
	_prop(world, "lantern_chandelier_01", Vector3(0.0, 2.5, -1.0), 0.0, missing)
	_prop(world, "lantern_chandelier_01", Vector3(-3.0, 2.5, -1.0), 0.0, missing)
	_prop(world, "lantern_chandelier_01", Vector3(3.0, 2.5, -1.0), 0.0, missing)

	return {
		"start": Vector3(0.0, 1.6, 1.5), "yaw_deg": 0.0, "missing": missing,
		"environment": {"background": Color(0.35, 0.3, 0.25), "ambient": Color(0.85, 0.75, 0.62), "ambient_energy": 0.85, "sun_energy": 0.35},
	}


# --- street (6.4 m wide alley, 12 m long, open sky) -----------------------------------------------

static func _street(world: SeeSawDemoWorld) -> Dictionary:
	var missing: Array[String] = []
	var asphalt := world.make_material(Color(0.32, 0.32, 0.34), world.noise_texture(Color(0.32, 0.32, 0.34), 0.07, 51))
	var brick := world.make_material(Color(0.7, 0.36, 0.28), world.brick_texture())
	var concrete := world.make_material(Color(0.62, 0.62, 0.64), world.noise_texture(Color(0.62, 0.62, 0.64), 0.06, 53))
	# Ground and three building walls; the open end (z = +3) is a low wall so the sky shows above it.
	var lo := Vector3(-3.2, 0.0, -9.0)
	var hi := Vector3(3.2, 6.0, 3.0)
	_room(world, lo, hi, asphalt, brick, concrete, brick, concrete, null)
	_neon(world, "SignMagenta", Vector3(-3.07, 3.6, -5.2), Vector3(0.08, 0.5, 1.6), Color(0.95, 0.15, 0.7))
	_neon(world, "SignCyan", Vector3(3.07, 3.2, -3.0), Vector3(0.08, 0.7, 1.2), Color(0.1, 0.85, 0.95))
	_neon(world, "SignAmber", Vector3(0.0, 4.2, -8.88), Vector3(2.0, 0.4, 0.08), Color(1.0, 0.7, 0.15))

	# End of the alley: a heavy door and stacked boxes.
	_prop(world, "large_castle_door", Vector3(0.0, 0.0, -8.82), 0.0, missing)
	_prop(world, "cardboard_box_01", Vector3(-2.3, 0.0, -8.4), 20.0, missing)
	_prop(world, "cardboard_box_01", Vector3(-2.3, 0.34, -8.4), -15.0, missing)
	_prop(world, "portable_generator", Vector3(2.2, 0.0, -8.3), 200.0, missing)
	# Left wall: shutter door and window, wall lamp, a bench set.
	_prop(world, "rollershutter_door", Vector3(-3.05, 0.0, -3.3), 90.0, missing)
	_prop(world, "rollershutter_window_02", Vector3(-3.1, 2.6, -6.9), 90.0, missing, "center")
	_prop(world, "industrial_wall_lamp", Vector3(-3.1, 3.0, -1.2), 90.0, missing, "center")
	_prop(world, "modular_street_seating", Vector3(-2.6, 0.0, -6.7), 90.0, missing)
	# Right wall: pipes, public phone, trash cans, hydrant.
	_prop(world, "modular_industrial_pipes_01", Vector3(3.05, 0.0, -1.5), -90.0, missing)
	_prop(world, "korean_public_payphone_01", Vector3(3.1, 1.2, -5.2), -90.0, missing, "center")
	_prop(world, "metal_trash_can", Vector3(2.7, 0.0, -6.6), -90.0, missing)
	_prop(world, "fire_hydrant", Vector3(2.7, 0.0, -3.0), -90.0, missing)
	# Middle of the street: road barriers as free-standing occluders, a fire barrel, odds and ends.
	_prop(world, "concrete_road_barrier_02", Vector3(0.7, 0.0, -2.8), 20.0, missing)
	_prop(world, "concrete_road_barrier_02", Vector3(-1.2, 0.0, -5.0), -15.0, missing)
	_prop(world, "barrel_stove", Vector3(-0.2, 0.0, -6.2), 0.0, missing)
	_prop(world, "boombox", Vector3(1.6, 0.0, -4.4), 140.0, missing)
	_prop(world, "rusted_wheel_rim_01", Vector3(1.0, 0.0, -6.6), 0.0, missing)
	_prop(world, "WetFloorSign_01", Vector3(-0.4, 0.0, -1.3), 25.0, missing)
	# A lamp post (round steel) in front of the end wall.
	var steel := world.make_material(Color(0.2, 0.22, 0.25), world.noise_texture(Color(0.2, 0.22, 0.25), 0.04, 55))
	world.add_cylinder("LampPost", Vector3(1.9, 2.3, -1.6), 0.07, 4.6, steel)
	_prop(world, "hanging_industrial_lamp", Vector3(1.9, 4.0, -1.6), 0.0, missing, "center")

	return {
		"start": Vector3(0.0, 1.6, 1.8), "yaw_deg": 0.0, "missing": missing,
		"environment": {"background": Color(0.46, 0.55, 0.7), "ambient": Color(0.78, 0.8, 0.88), "ambient_energy": 0.85, "sun_energy": 0.8},
	}


# --- helpers ---------------------------------------------------------------------------------------

static func _room(world: SeeSawDemoWorld, lo: Vector3, hi: Vector3, floor_material: Material, back: Material, front: Material, left: Material, right: Material, ceiling: Material) -> void:
	var size := hi - lo
	var cx := (lo.x + hi.x) * 0.5
	var cy := (lo.y + hi.y) * 0.5
	var cz := (lo.z + hi.z) * 0.5
	world.add_box("Floor", Vector3(cx, lo.y - 0.1, cz), Vector3(size.x + 0.4, 0.2, size.z + 0.4), floor_material)
	if ceiling != null:
		world.add_box("Ceiling", Vector3(cx, hi.y + 0.1, cz), Vector3(size.x + 0.4, 0.2, size.z + 0.4), ceiling)
	world.add_box("BackWall", Vector3(cx, cy, lo.z - 0.1), Vector3(size.x + 0.4, size.y + 0.2, 0.2), back)
	world.add_box("FrontWall", Vector3(cx, cy, hi.z + 0.1), Vector3(size.x + 0.4, size.y + 0.2, 0.2), front)
	world.add_box("LeftWall", Vector3(lo.x - 0.1, cy, cz), Vector3(0.2, size.y + 0.2, size.z + 0.4), left)
	world.add_box("RightWall", Vector3(hi.x + 0.1, cy, cz), Vector3(0.2, size.y + 0.2, size.z + 0.4), right)


static func _prop(world: SeeSawDemoWorld, id: String, position: Vector3, yaw_deg: float, missing: Array[String], mount := "floor") -> void:
	if SeeSawProps.place(world.geometry, id, position, yaw_deg, mount) == null and not missing.has(id):
		missing.append(id)


static func _neon(world: SeeSawDemoWorld, node_name: String, center: Vector3, size: Vector3, color: Color) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 1.4
	world.add_box(node_name, center, size, material)
