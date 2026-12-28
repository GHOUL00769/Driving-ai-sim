class_name CameraRig
extends Camera3D
## Switches between a first-person anchor (inside the vehicle) and a smoothed
## third-person chase camera that looks at the vehicle.

var first_person := false
var fp_anchor: Node3D
var tp_anchor: Node3D
var look_node: Node3D
var _snap := true
var _offset := Vector3.ZERO
var _reach := 1.0


func snap() -> void:
	_snap = true


func _process(delta: float) -> void:
	if fp_anchor == null or tp_anchor == null:
		return
	if first_person:
		fov = 72.0
		global_transform = fp_anchor.global_transform
	else:
		fov = 62.0
		# Smooth only the offset from the vehicle, never the world position: a
		# trailing distance that changes with frame time shows up as shaking.
		if look_node == null:
			return
		var at := look_node.global_position
		var weight := 1.0 if _snap else 1.0 - exp(-7.0 * delta)
		_snap = false
		_offset = _offset.lerp(tp_anchor.global_position - at, weight)
		var pos := at + _offset
		# One physics ray keeps the camera out of hillsides and buildings. Pull in
		# at once, but ease back out so passing a post does not make it jump.
		var from := at + Vector3.UP * 1.0
		var query := PhysicsRayQueryParameters3D.create(from, pos)
		query.exclude = [(look_node as CollisionObject3D).get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		var allowed := 1.0
		if not hit.is_empty():
			allowed = 0.9 * from.distance_to(hit.position) / maxf(from.distance_to(pos), 0.01)
		_reach = allowed if allowed < _reach or weight >= 1.0 else move_toward(_reach, allowed, delta * 1.5)
		global_position = from.lerp(pos, _reach)
		look_at(at + Vector3.UP * 0.7, Vector3.UP)
