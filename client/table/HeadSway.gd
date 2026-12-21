extends RefCounted

# The player moves the head to look at the board from another place: while A
# or D is held the camera slides to the left or to the right, and while W or S
# is held it rises or sinks, both at once if wanted. It moves on an invisible
# sphere around the centre of the board, so it keeps its distance and keeps
# looking at the board. When the keys are let go it slides back to where the
# scene put it. The view of the 3D scene drawn apart and the haze in front of
# the camera go with it: the haze, left behind, would leave the picture.
#
# The wheel of the mouse brings the head closer to the board or takes it
# farther, and there it stays until the wheel turns again.
#
# The tavern far away is seen blurred, but never the board: the blur starts
# past its far edge wherever the camera goes.
#
# The distance stays the same so every way moves alike. The board looks a
# little smaller to the left, where it is seen along a side and not along the
# diagonal; bringing the camera closer there made the two sides move
# differently, and that was worse.

# The farthest the camera goes each way. It rests looking down at about 38
# degrees: it rises to about 74 and sinks to about 13
const MAX_LEFT = deg_to_rad(48.0)
const MAX_RIGHT = deg_to_rad(36.0)
const MAX_UP = deg_to_rad(36.0)
const MAX_DOWN = deg_to_rad(25.0)
# How fast it gets there: every second the distance left shrinks by this
# rate, so it starts quickly and settles softly
const RATE = 6.0
# How much bigger the board looks at the closest and at the farthest, and
# how much every notch of the wheel changes it
const ZOOM_IN = 1.8
const ZOOM_OUT = 0.95
const ZOOM_STEP = 1.1
# Closer than this the camera is where it goes
const REST = 0.0001
# The far blur starts this much farther than the centre of the board: past
# its far edge, frame and all, from wherever the camera looks
const SHARP_BEYOND = 12.0

var camera
var eye
var pivot
# The depth of field of the scene, in the attributes of its camera
var attributes
# Every node that moves, and where the scene put it (global transforms)
var nodes = []
var bases = []
# The camera turns around the vertical axis to go to a side, and around this
# level one, across its sight, to rise. Turns to the right and up are positive
var across
var side
# How far it has gone to the right (x) and up (y), in radians
var angle = Vector2.ZERO
# How much bigger the board looks than at rest, and where the wheel left it
var zoom = 1.0
var zoom_target = 1.0

func _init(game):
    camera = game.get_viewport().get_camera_3d()
    eye = game.get_node("View3D").get_child(0)
    pivot = game.get_node("Board").global_transform.origin
    attributes = game.get_node("WorldEnvironment").camera_attributes
    var from = camera.global_transform.origin - pivot
    across = from.cross(Vector3.UP).normalized()
    side = sign(camera.global_transform.basis.x.dot(Vector3.UP.cross(from)))

    for name in ["Particles", "Particles2"]:
        if game.has_node(name):
            nodes.append(game.get_node(name))
    nodes.append(camera)

    for node in nodes:
        bases.append(node.global_transform)

    _sharpen()

# Notches of the wheel: positive come closer, negative go farther
func zoom_by(notches):
    zoom_target = clamp(zoom_target * pow(ZOOM_STEP, notches), ZOOM_OUT, ZOOM_IN)

# Direction says where to look: x is -1 to the left, 1 to the right and 0
# straight; y is 1 up, -1 down and 0 straight
func update(delta, direction):
    var target = Vector2(
        direction.x * (MAX_LEFT if direction.x < 0 else MAX_RIGHT),
        direction.y * (MAX_UP if direction.y > 0 else MAX_DOWN))

    if angle.distance_to(target) < REST and abs(zoom - zoom_target) < REST:
        if angle == target and zoom == zoom_target:
            return
        angle = target
        zoom = zoom_target
    else:
        var step = 1.0 - exp(-RATE * delta)
        angle += (target - angle) * step
        zoom += (zoom_target - zoom) * step

    # First up, around the level axis the scene gives, then to the side; what
    # is twice as close looks twice as big
    var turn = Basis(Vector3.UP, side * angle.x) * Basis(across, angle.y)

    for index in range(nodes.size()):
        var base = bases[index]
        nodes[index].global_transform = Transform3D(turn * base.basis, pivot + turn * (base.origin - pivot) / zoom)

    eye.global_transform = camera.global_transform
    _sharpen()

func _sharpen():
    attributes.dof_blur_far_distance = camera.global_transform.origin.distance_to(pivot) + SHARP_BEYOND
