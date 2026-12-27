class_name CameraRig
extends Camera3D
## Switches between a first-person anchor (inside the vehicle) and a smoothed
## third-person chase camera that looks at the vehicle.

var first_person := false
var fp_anchor: Node3D
var tp_anchor: Node3D
var look_node: Node3D


func _process(delta: float) -> void:
	if fp_anchor == null or tp_anchor == null:
		return
	if first_person:
		fov = 72.0
		global_transform = fp_anchor.global_transform
	else:
		fov = 62.0
		global_position = global_position.lerp(tp_anchor.global_position, clampf(delta * 6.0, 0.0, 1.0))
		if look_node != null:
			look_at(look_node.global_position + Vector3.UP * 1.2, Vector3.UP)
