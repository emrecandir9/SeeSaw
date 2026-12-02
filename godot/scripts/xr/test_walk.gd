extends SceneTree
## Right-thumbstick walking in MainXR: the stick moves the player forward, back, left and right relative to
## where the head looks, level with the floor, at WALK_SPEED, and ignores a resting stick.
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

	print("test_walk: %s" % ("PASS" if errors == 0 else "%d failure(s)" % errors))
	quit(1 if errors > 0 else 0)
