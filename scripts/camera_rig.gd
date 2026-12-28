class_name CameraRig
extends Camera3D
## Switches between a first-person anchor (inside the vehicle) and a smoothed
## third-person chase camera that looks at the vehicle.

var first_person := false
var fp_anchor: Node3D
var tp_anchor: Node3D
var look_node: Node3D
var ground: Callable     # terrain height, so the chase camera stays above it
var _snap := true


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
		var weight := 1.0 if _snap else clampf(delta * 6.0, 0.0, 1.0)
		_snap = false
		var pos := global_position.lerp(tp_anchor.global_position, weight)
		if ground.is_valid():
			pos.y = maxf(pos.y, float(ground.call(pos.x, pos.z)) + 0.8)
		global_position = pos
		if look_node != null:
			look_at(look_node.global_position + Vector3.UP * 0.7, Vector3.UP)
