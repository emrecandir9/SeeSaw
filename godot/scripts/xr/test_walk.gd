extends SceneTree
## Right-thumbstick walking in MainXR: the stick moves the player forward, back, left and right relative to
## where the head looks, level with the floor, at WALK_SPEED, and ignores a resting stick. Walls and furniture
## stop it (sliding along them), the floor and low things do not, and a player already inside something can
## walk out.
## Runs headless. Exits nonzero on failure.
##   godot --headless --path godot --script res://scripts/xr/test_walk.gd

const MainXR = preload("res://scripts/xr/main_xr.gd")

var errors := 0


func check(condition: bool, description: String) -> void:
	if not condition:
		errors += 1
		push_error("FAIL: " + description)


func _initialize() -> void:
	var speed: float = MainXR.WALK_SPEED
	var ahead := Basis.IDENTITY
	check(MainXR.walk_step(Vector2(0.1, -0.1), ahead, 1.0) == Vector3.ZERO, "A resting stick must not move the player")
	check(MainXR.walk_step(Vector2(0, 1), ahead, 1.0).is_equal_approx(Vector3(0, 0, -speed)), "Stick up walks forward")
	check(MainXR.walk_step(Vector2(0, -1), ahead, 1.0).is_equal_approx(Vector3(0, 0, speed)), "Stick down walks back")
	check(MainXR.walk_step(Vector2(1, 0), ahead, 1.0).is_equal_approx(Vector3(speed, 0, 0)), "Stick right walks right")
	check(MainXR.walk_step(Vector2(-1, 0), ahead, 1.0).is_equal_approx(Vector3(-speed, 0, 0)), "Stick left walks left")
	check(MainXR.walk_step(Vector2(0, 1), ahead, 0.5).is_equal_approx(Vector3(0, 0, -speed * 0.5)), "Step scales with frame time")

	var turned_left := Basis(Vector3.UP, PI / 2)
	check(MainXR.walk_step(Vector2(0, 1), turned_left, 1.0).is_equal_approx(Vector3(-speed, 0, 0)), "Forward follows the head's direction")
	check(MainXR.walk_step(Vector2(1, 0), turned_left, 1.0).is_equal_approx(Vector3(0, 0, -speed)), "Right follows the head's direction")

	var looking_down := Basis(Vector3.RIGHT, deg_to_rad(-60))
	var step := MainXR.walk_step(Vector2(0, 1), looking_down, 1.0)
	check(is_zero_approx(step.y), "Looking down must not walk into the floor")
	check(step.is_equal_approx(Vector3(0, 0, -speed)), "Looking down keeps full forward speed")

	check(MainXR.walk_step(Vector2(1, 1), ahead, 1.0).length() <= speed + 0.0001, "Diagonals are no faster than straight")
	_run_collision.call_deferred()


func _solid(center: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.add_child(shape)
	body.position = center
	root.add_child(body)


## Walks from `head` with `step` for `frames` frames, the way MainXR does, and returns where the head ends up.
func _walk(space: PhysicsDirectSpaceState3D, head: Vector3, step: Vector3, frames: int) -> Vector3:
	for _i in range(frames):
		head += MainXR.clear_step(space, head, 0.0, step)
	return head


func _run_collision() -> void:
	var radius: float = MainXR.BODY_RADIUS
	_solid(Vector3(0, -0.1, 0), Vector3(40, 0.2, 40))      # floor, top at y = 0
	_solid(Vector3(0, 1.5, -3.1), Vector3(40, 3, 0.2))      # wall, near face at z = -3
	_solid(Vector3(10, 0.375, -1), Vector3(1, 0.75, 1))      # table, x 9.5..10.5, z -1.5..-0.5
	_solid(Vector3(-10, 0.1, -1), Vector3(1, 0.2, 1))        # low step, x -10.5..-9.5
	await physics_frame
	await physics_frame
	var space := root.get_world_3d().direct_space_state

	var free := Vector3(0.03, 0, 0.02)
	check(MainXR.clear_step(space, Vector3(0, 1.6, 0), 0.0, free).is_equal_approx(free), "Open floor must not slow the player down")

	var head := _walk(space, Vector3(0, 1.6, 0), Vector3(0, 0, -0.05), 100)
	check(head.z > -3.0 + radius - 0.02, "The wall must stop the player (head z %.3f)" % head.z)
	check(head.z < -3.0 + radius + 0.1, "The player must get close to the wall before stopping (head z %.3f)" % head.z)

	var slid := _walk(space, head, Vector3(0.05, 0, -0.05), 20)
	check(slid.x > head.x + 0.5, "Walking diagonally into the wall must slide along it (x %.3f -> %.3f)" % [head.x, slid.x])
	check(slid.z > -3.0 + radius - 0.02, "Sliding must not push the player through the wall (head z %.3f)" % slid.z)

	for start_z in [-3.0 + radius, -3.0 + radius - 0.002]:
		var touching := _walk(space, Vector3(0, 1.6, start_z), Vector3(0, 0, -0.05), 20)
		check(touching.z > -3.0 + radius - 0.02, "A player touching the wall must stay blocked (start z %.3f, head z %.3f)" % [start_z, touching.z])

	var back := Vector3(0, 0, 0.05)
	check(MainXR.clear_step(space, slid, 0.0, back).is_equal_approx(back), "Walking away from the wall must be free")

	var at_table := _walk(space, Vector3(10, 1.6, 1), Vector3(0, 0, -0.05), 60)
	check(at_table.z > -0.5 + radius - 0.02, "A table must stop the player (head z %.3f)" % at_table.z)

	var over_step := _walk(space, Vector3(-10, 1.6, 1), Vector3(0, 0, -0.05), 60)
	check(over_step.z < -1.9, "Low things must be stepped over (head z %.3f)" % over_step.z)

	var inside := Vector3(10, 1.0, -1)
	check(MainXR.clear_step(space, inside, 0.0, back).is_equal_approx(back), "A player already inside furniture must be able to walk out")

	print("test_walk: %s" % ("PASS" if errors == 0 else "%d failure(s)" % errors))
	quit(1 if errors > 0 else 0)
