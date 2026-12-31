"""Builds a small made-up vehicle set to test the pipeline without real assets."""
import os, sys, zipfile, io, bpy
from mathutils import Vector

out = sys.argv[sys.argv.index("--") + 1]
os.makedirs(out, exist_ok=True)

def material(name, colour, alpha=1.0, image=None):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*colour, 1)
    b.inputs["Alpha"].default_value = alpha
    if alpha < 1:
        if hasattr(m, "surface_render_method"):
            m.surface_render_method = "BLENDED"
        else:
            m.blend_method = "BLEND"
    if image:
        t = m.node_tree.nodes.new("ShaderNodeTexImage")
        t.image = image
        m.node_tree.links.new(t.outputs["Color"], b.inputs["Base Color"])
    return m

def take(name, mat, parent=None):
    o = bpy.context.object
    o.name = name
    o.data.materials.append(mat)
    if parent:
        bpy.context.view_layer.update()
        o.parent = parent
        o.matrix_parent_inverse = parent.matrix_world.inverted()
    return o

bpy.ops.wm.read_factory_settings(use_empty=True)
image = bpy.data.images.new("paint", 2048, 2048)
# Red and yellow halves, so a preview shows whether the texture survived resizing.
image.pixels.foreach_set(([0.7, 0.05, 0.05, 1.0] * 1024 + [0.9, 0.7, 0.05, 1.0] * 1024) * 2048)
image.pack()
bpy.ops.mesh.primitive_uv_sphere_add(segments=96, ring_count=64, location=(0, 0, 0.8))
bpy.context.object.scale = (0.9, 2.2, 0.5)
body = take("car_body", material("car_body_pbr", (0.6, 0.1, 0.1), image=image))
# The made-up car faces -Y in Blender (+Z in glTF), so the processor must turn it.
for label, x, y in (("fl", 0.9, -1.4), ("fr", -0.9, -1.4), ("rl", 0.9, 1.4), ("rr", -0.9, 1.4)):
    bpy.ops.mesh.primitive_torus_add(major_radius=0.27, minor_radius=0.08, location=(x, y, 0.35),
                                     rotation=(0, 1.5708, 0))
    take("car_wheel_" + label, material("car_tire_x", (0.02, 0.02, 0.02)))
for x in (-0.5, 0.5):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=0.12, location=(x, -2.15, 0.8))
    take("lamp", material("car_lamp_x", (0.9, 0.8, 0.3)), body)
    bpy.context.object.select_set(True)
bpy.ops.object.select_all(action="DESELECT")
for o in list(bpy.context.scene.objects):
    if o.name.startswith("lamp"):
        o.select_set(True)
body.select_set(True)
bpy.context.view_layer.objects.active = body
bpy.ops.object.join()
bpy.ops.mesh.primitive_cube_add(size=1, location=(0, 0, 1.35))
bpy.context.object.scale = (1.3, 1.6, 0.35)
take("car_windows", material("car_window_glass_x", (0.5, 0.8, 0.9), alpha=0.4))
glb = os.path.join(out, "_car.glb")
bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB")
data = open(glb, "rb").read()
os.remove(glb)

inner = io.BytesIO()
with zipfile.ZipFile(inner, "w") as z:
    z.writestr("test-sedan.glb", data)
    z.writestr("test-plane.glb", data)
    z.writestr("broken-car.glb", b"this is not a model")
    z.writestr("notes.fbx", b"unsupported")
with zipfile.ZipFile(os.path.join(out, "master.zip"), "w") as z:
    z.writestr("nested/vehicles.zip", inner.getvalue())
