extends SceneTree

# Turns the beveled ciryar that bevel.py writes into the meshes the scenes of
# the pieces use, with their wood. Run by make.sh, from the client folder:
#
#   godot --no-window --path . -s ../tools/pieces/make_meshes.gd -- <folder of the beveled OBJ>

const PIECES = {
    "cirya-w": "res://assets/light/cyra/light-wood.material",
    "cirya-b": "res://assets/dark/cyra/wood_001.material",
}

func _initialize():
    var folder = OS.get_cmdline_args()[-1]

    for name in PIECES:
        var mesh = _read_obj("%s/%s.obj" % [folder, name], load(PIECES[name]))
        var error = ResourceSaver.save("res://units/%s.mesh" % name, mesh)
        print("%s: %d vertices, %s" % [name, mesh.surface_get_array_len(0), "saved" if error == OK else "error %d" % error])

    quit()

# A triangulated OBJ with positions, UVs and normals. The tangents are made
# here, for the grain of the wood to show on every face
func _read_obj(path, material):
    var file = File.new()
    file.open(path, File.READ)
    var positions = []
    var uvs = []
    var normals = []
    var tool = SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    tool.set_material(material)

    while !file.eof_reached():
        var parts = file.get_line().split(" ", false)

        if parts.empty():
            continue

        match parts[0]:
            "v":
                positions.append(Vector3(float(parts[1]), float(parts[2]), float(parts[3])))
            "vt":
                uvs.append(Vector2(float(parts[1]), 1.0 - float(parts[2])))
            "vn":
                normals.append(Vector3(float(parts[1]), float(parts[2]), float(parts[3])))
            "f":
                # OBJ winds the front of a face counterclockwise, Godot clockwise
                for corner in [1, 3, 2]:
                    var ids = parts[corner].split("/")
                    tool.add_uv(uvs[int(ids[1]) - 1])
                    tool.add_normal(normals[int(ids[2]) - 1])
                    tool.add_vertex(positions[int(ids[0]) - 1])

    file.close()
    tool.index()
    tool.generate_tangents()
    return tool.commit()
