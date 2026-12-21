extends RefCounted

# A piece without a scene: what the rules need from units/Unit.gd. As there,
# a hallacirya stands (block) and does not turn over

var player = 1
var type = "CIRYA"
var block = false

func _init(name = "C1"):
    player = int(name[1])
    type = "HALLACIRYA" if name[0] == "H" else "CIRYA"
    block = name[0] in ["T", "H"]

func get_notation_name():
    if type == "HALLACIRYA":
        return "H"
    elif block:
        return "T"

    return "C"

func toggle_block():
    if type != "CIRYA":
        return

    block = !block
