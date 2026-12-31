extends SceneTree
## Loads every imported GLB in a throwaway project and checks it holds meshes.

func _initialize() -> void:
	var failures := 0
	var files := []
	var folders := ["res://"]
	while not folders.is_empty():
		var folder: String = folders.pop_back()
		for sub in DirAccess.get_directories_at(folder):
			if not sub.begins_with("."):
				folders.append(folder.path_join(sub))
		for file in DirAccess.get_files_at(folder):
			if file.ends_with(".glb.import"):
				files.append(folder.path_join(file.trim_suffix(".import")))
	for path in files:
		var scene := load(path) as PackedScene
		var node: Node = scene.instantiate() if scene else null
		if node == null or node.find_children("*", "MeshInstance3D", true, false).is_empty():
			print("FAIL ", path)
			failures += 1
		if node:
			node.free()
	print("Godot loaded %d models, %d failed" % [files.size(), failures])
	quit(1 if failures > 0 or files.is_empty() else 0)
