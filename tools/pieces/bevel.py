# Bevels the edges of a cirya so that every piece of a stack catches a line of
# light on its rim, and the layers tell apart from afar. Run by make.sh:
#
#   blender --background --python bevel.py -- cirya-w-flat.obj cirya-w.obj
#
# The flat pieces are the meshes the scenes had before, with the scale of their
# node applied: about 2 wide and 0.28 (white) or 0.31 (black) thick.

import math
import sys

import bpy

# How wide the bevel is, in the units of the game, its rounds, and from what
# angle between two faces an edge is beveled: the rim and the grooves on top,
# not the faces that are almost flat
WIDTH = 0.03
SEGMENTS = 3
ANGLE = math.radians(35)

source, target = sys.argv[sys.argv.index("--") + 1:]

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.obj_import(filepath=source)
piece = bpy.context.selected_objects[0]
bpy.context.view_layer.objects.active = piece

# The flat faces stay flat and the bevel turns softly into them
bpy.ops.object.shade_smooth_by_angle(angle=ANGLE)
bevel = piece.modifiers.new("Bevel", "BEVEL")
bevel.width = WIDTH
bevel.segments = SEGMENTS
bevel.limit_method = "ANGLE"
bevel.angle_limit = ANGLE
bevel.use_clamp_overlap = True
bevel.harden_normals = True
bpy.ops.object.modifier_apply(modifier="Bevel")

bpy.ops.wm.obj_export(filepath=target, export_selected_objects=True, export_normals=True, export_uv=True,
                      export_materials=False, export_triangulated_mesh=True)
