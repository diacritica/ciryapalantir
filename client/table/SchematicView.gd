extends RefCounted

# The schematic view of Game, as designed in Penpot (Cirya DS, Pantallas,
# «Esquemático (cenital)»): the board seen from straight above, with every
# nossë fanned out like cards. It goes with either look, the story or the high
# contrast one, which only paint it.
#
# Every fan goes the same way: the bottom piece of a nossë lowest on the
# screen, each one over it a little higher, and the top one highest and whole.
# A tampa is a bar across the cirya under it and takes no step of the fan; a
# hallacirya is a round token with the emblem of its side. A full nossë (as
# many pieces as the board is wide, and a hallacirya) fits in its square. The
# trays lie on the right, the one of the player at the bottom, with their
# pieces in fans of at most as many as the board is wide.
#
# The pieces are still the bodies of the scene, frozen: the view hides their
# meshes, moves them to their places in the fans and draws a flat token over
# each one, over the picture of the scene and under the panels, in the
# pixels and the colours of Penpot. The mouse finds the pieces by those
# tokens, not by their bodies, which are much bigger. Choosing the view
# raises the camera over the board while the nossi fan out and the trays go
# round the board to its side, and leaving it brings them back while the
# nossi close, and the physics lay the pieces on their stacks again.

const Unit = preload("res://units/Unit.gd")

enum State { OFF, RISING, ON, FALLING }

# Seconds of the way up or down, starting and ending softly
const DURATION = 0.45
# After that, a piece that changes place gets there at this rate: every second
# the distance left shrinks so much
const RATE = 12.0

# The sizes of Penpot, in its pixels, on the 5x5 board: there 46 pixels make
# a unit of the world, a cirya is 50 wide and each piece of a fan stands 10
# higher than the one under it. A full nossë fills this part of its square.
# The tokens are drawn in these pixels, and scaled to the board seen
const PENPOT_UNIT = 46.0
const PIECE = 50.0
const STEP = 10.0
const FULL_NOSSE = 10.0 / 11.0
# The outline of a cirya seen from above, from its mesh, in pixels of a cirya
# 49.75 wide and 47.5 high: the narrow flat edge at the top
const CIRYA_OUTLINE = [
    Vector2(0, 28.25), Vector2(4.87, 10.2), Vector2(9.87, 6.43), Vector2(21.87, 0), Vector2(27.87, 0),
    Vector2(39.87, 6.43), Vector2(44.87, 10.2), Vector2(49.75, 28.25), Vector2(38.87, 47.5), Vector2(10.87, 47.5),
]
const CIRYA_SIZE = Vector2(49.75, 47.5)
# A tampa is a bar of rounded ends, turned to rise to the right, thicker in
# high contrast (token size.piece.tampa of each view)
const TAMPA_LENGTH = 50.0
const STORY_TAMPA_THICKNESS = 8.0
const HIGH_CONTRAST_TAMPA_THICKNESS = 12.0
const TAMPA_RADIUS = 3.0
const TAMPA_TURN = deg_to_rad(-45.0)
# Over a thin bar the mouse finds the tampa this wide
const TAMPA_REACH = 16.0
const EMBLEM = 32.0
const EMBLEMS = {1: preload("res://assets/interface/white-icon.png"), 2: preload("res://assets/interface/black-icon.png")}
# The colours of the pieces, from the tokens color.piece.* and border.piece
# of each view: the woods of the story, and white and black outlined in the
# other colour in high contrast. A piece that lights up keeps its edge and
# gets a halo around it, of color.piece.highlight and border.piece-highlight:
# subtle in the story, and strong in high contrast, where it goes in dashes
# while the piece is in the hand
const STORY_NINQUE_FACE = Color(0.894118, 0.780392, 0.607843)
const STORY_NINQUE_EDGE = Color(0.560784, 0.419608, 0.262745)
const STORY_MORQUA_FACE = Color(0.211765, 0.137255, 0.101961)
const STORY_MORQUA_EDGE = Color(0.541176, 0.415686, 0.313726)
const STORY_FACE = {1: STORY_NINQUE_FACE, 2: STORY_MORQUA_FACE}
const STORY_EDGE = {1: STORY_NINQUE_EDGE, 2: STORY_MORQUA_EDGE}
const STORY_BORDER = 1.25
const HIGH_CONTRAST_FACE = {1: Unit.HIGH_CONTRAST_WHITE, 2: Unit.HIGH_CONTRAST_BLACK}
const HIGH_CONTRAST_EDGE = {1: Unit.HIGH_CONTRAST_BLACK, 2: Unit.HIGH_CONTRAST_WHITE}
const HIGH_CONTRAST_BORDER = 2.0
const STORY_HIGHLIGHT = Color(1, 0.921569, 0.780392)
const STORY_HIGHLIGHT_BORDER = 3.0
const HIGH_CONTRAST_HIGHLIGHT = Unit.HIGH_CONTRAST_HIGHLIGHT
const HIGH_CONTRAST_HIGHLIGHT_BORDER = 4.0
# The dashes of the halo, and the gaps between them
const DASH = 10.0
const DASH_GAP = 8.0
# A faded piece in high contrast is not seen through but striped, with lines
# of its edge rising to the right, this far apart along a row
const HATCH_STEP = 9.0
# Where the camera looks on the 5x5 board, in units right of and below its
# centre on the screen, and how high the picture is; then the trays, at a
# part of their size, their centres from that point: the one of the player
# lower, the other higher. Their fans are this far apart
const CENTRE = Vector2(-0.565, 2.065)
const PICTURE_HEIGHT = 1080.0 / PENPOT_UNIT
const TRAY_SCALE = 0.65
const OWN_TRAY = Vector2(14.655, 4.915)
const OTHER_TRAY = Vector2(14.655, -0.525)
const GROUP_GAP = 22.0
# The edge of a tray in high contrast, where its bronze is plain grey and
# would be lost on the table: a rounded frame of the colour of its handles
const TRAY_EDGE_SIZE = Vector2(380, 229)
const TRAY_EDGE_RADIUS = 18.0
const TRAY_EDGE_WIDTH = 4.0
const TRAY_EDGE_COLOR = Color("#85848a")
const TRAY_EDGE_FILL = Color(1, 1, 1, 0.04)
# The camera climbs this far over the board: so far that the last step to a
# picture without perspective is not seen. It sees this much farther than
# the board, past the tavern table
const HEIGHT = 150.0
const SEEN_BEYOND = 60.0
# Heights of the pieces: the fans on the board and in the trays, and how much
# higher each piece of a fan is than the one under it, which puts its token
# over the one under it
const BOARD_HEIGHT = 0.5
const TRAY_HEIGHT = 1.0
const LAYER = 0.02
# How wide a cirya of the scene is, for the tokens to grow from it
const CIRYA_WIDTH = 2.0
# The lanterns light the trays where they are in the tavern, not where this
# view puts them
const LANTERNS = ["LanternWhite", "LanternBlack"]
const SEGMENTS = 48

var game
var camera
var eye
var state = State.OFF
var progress = 0.0
# Where the camera goes from and to (see _frame), and how it was before rising
var frame_from = {}
var frame_to = {}
var side_camera = {}
# Where every piece and both trays were when the camera started to move
var starts = {}
var fleet_homes = {}
# How much the tokens have grown from the size of the pieces to their own,
# from 0 to 1
var top = 0.0
# Where the tokens are drawn, their outlines in pixels of Penpot by kind, and
# the lines of their edges by outline and width
var canvas = null
var outlines = {}
var edges = {}
# The piece under the mouse, lit up while it could be taken
var hovered = null

func _init(table):
    game = table
    camera = game.get_viewport().get_camera_3d()
    eye = game.get_node("View3D").get_child(0)

    for fleet in [game.get_node("Fleet"), game.get_node("Fleet2")]:
        fleet_homes[fleet] = fleet.global_transform

    outlines["C"] = PackedVector2Array(CIRYA_OUTLINE.map(func(point): return point - CIRYA_SIZE / 2))
    outlines["T"] = Transform2D(TAMPA_TURN, Vector2.ZERO) * _rounded_rectangle(Vector2(TAMPA_LENGTH, STORY_TAMPA_THICKNESS), TAMPA_RADIUS)
    outlines["high contrast T"] = Transform2D(TAMPA_TURN, Vector2.ZERO) * _rounded_rectangle(Vector2(TAMPA_LENGTH, HIGH_CONTRAST_TAMPA_THICKNESS), TAMPA_RADIUS)
    outlines["H"] = _circle(PIECE / 2)
    outlines["reach T"] = Transform2D(TAMPA_TURN, Vector2.ZERO) * _rounded_rectangle(Vector2(TAMPA_LENGTH, TAMPA_REACH), TAMPA_RADIUS)
    outlines["tray"] = _rounded_rectangle(TRAY_EDGE_SIZE, TRAY_EDGE_RADIUS)

func active():
    return state != State.OFF

# Whether the mouse goes to the tokens: only when the camera is above
func up():
    return state == State.ON

func show(on):
    if on and state in [State.OFF, State.FALLING]:
        if state == State.OFF:
            side_camera = {"transform": camera.global_transform, "fov": camera.fov, "keep_aspect": camera.keep_aspect, "far": camera.far}
            _start()
        _move(State.RISING, _frame_now(), _top_frame())
    elif !on and state in [State.ON, State.RISING]:
        _move(State.FALLING, _frame_now(), _side_frame())

# The look changed under the view: the tavern and its blur go again
func repaint():
    if active():
        _hide_tavern()

func update(delta):
    if state == State.OFF:
        return

    if state in [State.RISING, State.FALLING]:
        progress = min(1.0, progress + delta / DURATION)
        var eased = smoothstep(0.0, 1.0, progress)
        _apply_frame(_mix(frame_from, frame_to, eased), progress == 1.0 and state == State.RISING)
        top = eased if state == State.RISING else 1.0 - eased

        var trays = {}

        for fleet in fleet_homes:
            var to = _tray_transform(fleet) if state == State.RISING else fleet_homes[fleet]
            fleet.global_transform = _around_the_board(starts[fleet], to, eased)
            trays[_player_of(fleet)] = [starts[fleet], to, fleet.global_transform]

        # The pieces in a tray go with it, from their place in it to the other
        _move_pieces(func(piece, place):
            var tray = trays[piece.player]
            if game.Match.board.square_of(piece.get_instance_id()) != null:
                return starts[piece].lerp(place, eased)
            return tray[2] * (tray[0].affine_inverse() * starts[piece]).lerp(tray[1].affine_inverse() * place, eased))
    else:
        var step = 1.0 - exp(-RATE * delta)
        _move_pieces(func(piece, place): return piece.global_position.lerp(place, step))

    canvas.queue_redraw()

    if progress == 1.0:
        if state == State.RISING:
            state = State.ON
        elif state == State.FALLING:
            _finish()

# The piece whose token is under the point of the screen, the highest one
func piece_at(point):
    var found = null

    for piece in game._pieces():
        if piece.is_in_group("hand") or camera.is_position_behind(piece.global_position):
            continue

        var local = (point - camera.unproject_position(piece.global_position)) / _scale_at(piece.global_position)
        var kind = piece.get_notation_name()

        if Geometry2D.is_point_in_polygon(local, outlines["reach T" if kind == "T" else kind]) and (!found or piece.global_position.y > found.global_position.y):
            found = piece

    return found

# Where the hand of the schematic view is: under the mouse, over everything
func hand_place(point):
    var at = camera.project_ray_origin(point)
    return Vector3(at.x, game.HAND_MIN_HEIGHT + 1.0, at.z)

# Lights up the piece under the mouse that can be taken, as its body does in
# the other view
func hover(point):
    var piece = piece_at(point) if up() else null

    if piece == hovered:
        return

    _let_hovered_go()
    hovered = piece

    if piece and game.Match.can_take(piece.get_instance_id()):
        piece.show_selected()

func _let_hovered_go():
    if hovered and is_instance_valid(hovered) and !hovered.is_in_group("hand"):
        hovered.hide_selected()

    hovered = null

func _start():
    for piece in game._pieces():
        # A replay keeps the pieces out of the physics, and they stay so after
        piece.set_meta("frozen_outside_schematic", piece.freeze)
        piece.freeze = true
        piece.input_ray_pickable = false

        for child in piece.get_children():
            if child is VisualInstance3D:
                child.set_meta("shown_outside_schematic", child.visible)
                child.hide()

    # Over the picture of the scene, under the panels
    canvas = Node2D.new()
    canvas.name = "SchematicTokens"
    canvas.draw.connect(_draw)
    game.add_child(canvas)
    game.move_child(canvas, game.get_node("Picture3D").get_index() + 1)
    _hide_tavern()

func _move(to, from_frame, to_frame):
    state = to
    progress = 0.0
    frame_from = from_frame
    frame_to = to_frame
    starts = {}

    for piece in game._pieces():
        starts[piece] = piece.global_position

    for fleet in fleet_homes:
        starts[fleet] = fleet.global_transform

    _let_hovered_go()

func _finish():
    state = State.OFF
    top = 0.0
    canvas.queue_free()
    canvas = null

    for piece in game._pieces():
        for child in piece.get_children():
            if child is VisualInstance3D and child.has_meta("shown_outside_schematic"):
                child.visible = child.get_meta("shown_outside_schematic")

        piece.input_ray_pickable = true
        piece.freeze = piece.get_meta("frozen_outside_schematic", false)

    for fleet in fleet_homes:
        fleet.global_transform = fleet_homes[fleet]

    camera.projection = Camera3D.PROJECTION_PERSPECTIVE
    camera.keep_aspect = side_camera.keep_aspect
    camera.fov = side_camera.fov
    camera.far = side_camera.far
    camera.global_transform = side_camera.transform
    _copy_to_eye()

    var high_contrast = game.Settings.high_contrast()

    for name in LANTERNS:
        if game.has_node(name):
            game.get_node(name).visible = game.view.tavern_shown.get(name, true) and !high_contrast

    game.get_node("WorldEnvironment").camera_attributes = null if high_contrast else game.view.story_attributes

    # Every piece is already where it rests: on its stack, or in its tray
    game._lay_out()

func _hide_tavern():
    for name in LANTERNS:
        if game.has_node(name):
            game.get_node(name).hide()

    # Everything sharp, as the blur of the tavern follows a camera at its side
    game.get_node("WorldEnvironment").camera_attributes = null

# Every piece goes towards its place: in the fans while the view rises or is
# up, and on its stack or in its tray while it falls
func _move_pieces(place_of):
    if game.drag == game.Drag.RETURNING:
        return

    var places = _fan_places() if state != State.FALLING else _side_places()

    for piece in game._pieces():
        if !piece.is_in_group("hand") and places.has(piece):
            piece.freeze = true
            piece.global_position = place_of.call(piece, places[piece])

# The world turns of the screen: x to its right and z to its bottom. Player 2
# sees the board from the other side
func _screen_basis():
    return Basis.IDENTITY if game._view_player() == 1 else Basis(Vector3.UP, PI)

func _right():
    return _screen_basis().x

func _down():
    return _screen_basis().z

# The board is bigger than the 5x5 one by this
func _board_scale():
    return game.get_node("Board").rows / 5.0

# How wide a cirya is in the fans, in units of the world, and a pixel of Penpot
func _piece_size():
    var size = game.get_node("Board").rows
    return game.get_node("Board").TILE_STEP * FULL_NOSSE / (1.0 + size * STEP / PIECE)

func _pixel():
    return _piece_size() / PIECE

func _centre():
    var board = game.get_node("Board").global_position
    var centre = CENTRE * _board_scale()
    return Vector3(board.x, 0, board.z) + _right() * centre.x + _down() * centre.y

# The places of the fans: on every square of the board, and in the trays
func _fan_places():
    var places = {}
    var board = game.Match.board
    var step = STEP * _pixel()

    for row in range(board.size()):
        for column in range(board.size()):
            var square = Vector2(row, column)
            var stack = board.stack(square)

            if stack.is_empty():
                continue

            var centre = game.get_node("Board").tile(square).global_position
            var steps = 0

            for piece_id in stack:
                if instance_from_id(piece_id).get_notation_name() != "T":
                    steps += 1

            # The first piece of the fan is the lowest one
            var at = centre + _down() * (steps + 1) * step / 2

            for index in range(stack.size()):
                var piece = instance_from_id(stack[index])

                # A tampa lies across the cirya under it, or alone in the middle
                if piece.get_notation_name() == "T":
                    at = at if index > 0 else centre
                else:
                    at = at - _down() * step

                places[piece] = Vector3(at.x, BOARD_HEIGHT + index * LAYER, at.z)

    for fleet in fleet_homes:
        _tray_places(fleet, places)

    return places

# The pieces still in a tray, in fans of at most as many as the board is wide
# and its hallacirya at the end
func _tray_places(fleet, places):
    var player = _player_of(fleet)
    var ciryar = []
    var hallacirya = null

    for piece in game._pieces():
        if piece.player == player and game.Match.board.square_of(piece.get_instance_id()) == null and !piece.is_in_group("hand"):
            if piece.type == "HALLACIRYA":
                hallacirya = piece
            else:
                ciryar.append(piece)

    ciryar.sort_custom(func(a, b): return a.get_instance_id() < b.get_instance_id())
    var size = game.Match.board.size()
    var groups = []

    for first in range(0, ciryar.size(), size):
        groups.append(ciryar.slice(first, first + size))

    var piece_size = _piece_size()
    var gap = GROUP_GAP * _pixel()
    var step = STEP * _pixel()
    var count = groups.size() + (1 if hallacirya else 0)
    var width = count * piece_size + (count - 1) * gap
    var centre = _tray_centre(fleet)

    for index in range(groups.size()):
        var x = centre + _right() * (-width / 2 + piece_size / 2 + index * (piece_size + gap))
        var group = groups[index]

        for level in range(group.size()):
            var at = x + _down() * ((group.size() - 1) * step / 2 - level * step)
            places[group[level]] = Vector3(at.x, TRAY_HEIGHT + level * LAYER, at.z)

    if hallacirya:
        var at = centre + _right() * (-width / 2 + piece_size / 2 + groups.size() * (piece_size + gap))
        places[hallacirya] = Vector3(at.x, TRAY_HEIGHT, at.z)

func _player_of(fleet):
    return 1 if fleet.white else 2

func _own_fleet(fleet):
    return fleet.white == (game._view_player() == 1)

func _tray_centre(fleet):
    var offset = (OWN_TRAY if _own_fleet(fleet) else OTHER_TRAY) * _board_scale()
    return _centre() + _right() * offset.x + _down() * offset.y

# The trays lie along the side, smaller
func _tray_transform(fleet):
    var turn = (_screen_basis() * Basis(Vector3.UP, PI / 2)).scaled(Vector3.ONE * TRAY_SCALE * _board_scale())
    var at = _tray_centre(fleet)
    return Transform3D(turn, Vector3(at.x, fleet_homes[fleet].origin.y, at.z))

# A tray goes round the board to its place, never over it: its angle and its
# distance around the middle of the board change together, the short way
func _around_the_board(from, to, weight):
    var centre = game.get_node("Board").global_position
    var start = Vector2(from.origin.x - centre.x, from.origin.z - centre.z)
    var end = Vector2(to.origin.x - centre.x, to.origin.z - centre.z)
    var angle = lerp_angle(start.angle(), end.angle(), weight)
    var flat = Vector2.from_angle(angle) * lerp(start.length(), end.length(), weight)
    var scale = lerp(from.basis.get_scale(), to.basis.get_scale(), weight)
    var turn = Basis(from.basis.get_rotation_quaternion().slerp(to.basis.get_rotation_quaternion(), weight)).scaled(scale)
    return Transform3D(turn, Vector3(centre.x + flat.x, lerp(from.origin.y, to.origin.y, weight), centre.z + flat.y))

# Where the pieces go back to: resting on their stacks, and in their places
# in the trays
func _side_places():
    var places = {}

    for piece in game._pieces():
        places[piece] = game.resting(piece).origin

    return places

# Screen pixels for a pixel of Penpot at that place: what a unit of the world
# measures there, as big as a cirya of the scene at the side and as the
# tokens of Penpot above
func _scale_at(place):
    var height = game.get_viewport().get_visible_rect().size.y
    var unit = height / camera.size

    if camera.projection == Camera3D.PROJECTION_PERSPECTIVE:
        var depth = (place - camera.global_position).dot(-camera.global_transform.basis.z)
        unit = height / (2.0 * depth * tan(deg_to_rad(camera.fov) / 2.0))

    return unit * _pixel() * lerp(CIRYA_WIDTH / _piece_size(), 1.0, top)

# The tokens, the lower ones first, as the tokens of Penpot: the face, its
# edge inside it and the emblem of a hallacirya. In high contrast the trays
# get their edge first
func _draw():
    # The canvas still draws once after the view is left
    if canvas == null:
        return

    var high_contrast = game.Settings.high_contrast()

    if high_contrast:
        _draw_tray_edges()

    var pieces = game._pieces()
    pieces.sort_custom(func(a, b): return a.global_position.y < b.global_position.y)

    for piece in pieces:
        if camera.is_position_behind(piece.global_position):
            continue

        var scale = _scale_at(piece.global_position)
        canvas.draw_set_transform(camera.unproject_position(piece.global_position), 0.0, Vector2(scale, scale))
        var kind = piece.get_notation_name()
        var outline = outlines["high contrast T" if kind == "T" and high_contrast else kind]
        var face = (HIGH_CONTRAST_FACE if high_contrast else STORY_FACE)[piece.player]
        var edge = (HIGH_CONTRAST_EDGE if high_contrast else STORY_EDGE)[piece.player]
        var border = HIGH_CONTRAST_BORDER if high_contrast else STORY_BORDER
        var halo = HIGH_CONTRAST_HIGHLIGHT if high_contrast else STORY_HIGHLIGHT

        var striped = piece.faded and high_contrast

        if piece.faded and !high_contrast:
            face.a = Unit.FADED
            edge.a = Unit.FADED
            halo.a = Unit.FADED

        if piece.glowing:
            _draw_halo(outline, halo, HIGH_CONTRAST_HIGHLIGHT_BORDER if high_contrast else STORY_HIGHLIGHT_BORDER, high_contrast and piece.is_in_group("hand"))

        canvas.draw_colored_polygon(outline, face)

        if striped:
            _draw_stripes(outline, edge, border)

        _draw_edge(outline, edge, border)

        if kind == "H":
            canvas.draw_texture_rect(EMBLEMS[piece.player], Rect2(-Vector2(EMBLEM, EMBLEM) / 2, Vector2(EMBLEM, EMBLEM)), false, Color(1, 1, 1, face.a))

    canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

# An edge inside an outline, as the inner strokes of Penpot
func _draw_edge(outline, color, width):
    var key = [outline, width]

    if !edges.has(key):
        var inside = Geometry2D.offset_polygon(outline, -width / 2, Geometry2D.JOIN_MITER)
        var line = inside[0] if inside else PackedVector2Array()

        if line:
            line.append(line[0])

        edges[key] = line

    if edges[key]:
        canvas.draw_polyline(edges[key], color, width, true)

# Lines rising to the right across an outline, cut at its edge, as the
# stripes under a mask in Penpot
func _draw_stripes(outline, color, width):
    var key = [outline, "stripes"]

    if !edges.has(key):
        var pairs = PackedVector2Array()
        var box = Rect2(outline[0], Vector2.ZERO)

        for point in outline:
            box = box.expand(point)

        var reach = box.size.length()
        var start = box.position.x + box.position.y
        var step = HATCH_STEP
        var sum = start - fmod(start, step) - step

        # Each stripe is the line x + y = sum, long enough to cross the outline
        while sum < box.end.x + box.end.y + step:
            var middle = Vector2(sum / 2, sum / 2)
            var line = PackedVector2Array([middle - Vector2(1, -1) * reach, middle + Vector2(1, -1) * reach])

            for piece in Geometry2D.intersect_polyline_with_polygon(line, outline):
                pairs.append(piece[0])
                pairs.append(piece[piece.size() - 1])

            sum += step

        edges[key] = pairs

    if edges[key]:
        canvas.draw_multiline(edges[key], color, width, true)

# A line around an outline, as the outer strokes of Penpot, whole or in dashes
func _draw_halo(outline, color, width, dashed):
    var key = [outline, width, dashed]

    if !edges.has(key):
        var around = Geometry2D.offset_polygon(outline, width / 2, Geometry2D.JOIN_MITER)
        var line = around[0] if around else PackedVector2Array()

        if line:
            line.append(line[0])

        edges[key] = _dashes(line) if dashed else line

    if !edges[key]:
        return

    if dashed:
        canvas.draw_multiline(edges[key], color, width, true)
    else:
        canvas.draw_polyline(edges[key], color, width, true)

# The pieces of a line drawn in dashes, as pairs of ends, the dashes going on
# from one segment to the next
func _dashes(line):
    var pairs = PackedVector2Array()
    var drawing = true
    var left = DASH

    for index in range(line.size() - 1):
        var from = line[index]
        var to = line[index + 1]
        var length = from.distance_to(to)
        var done = 0.0

        while done < length:
            var part = min(left, length - done)
            var start = from.lerp(to, done / length)
            var end = from.lerp(to, (done + part) / length)

            if drawing:
                pairs.append(start)
                pairs.append(end)

            done += part
            left -= part

            if left <= 0.0:
                drawing = !drawing
                left = DASH if drawing else DASH_GAP

    return pairs

# They show as the trays arrive
func _draw_tray_edges():
    for fleet in fleet_homes:
        var place = fleet.global_position

        if camera.is_position_behind(place):
            continue

        var scale = _scale_at(place) / _pixel() / PENPOT_UNIT * _board_scale() / lerp(CIRYA_WIDTH / _piece_size(), 1.0, top)
        canvas.draw_set_transform(camera.unproject_position(place), 0.0, Vector2(scale, scale))
        var outline = outlines["tray"]
        var fill = TRAY_EDGE_FILL
        var edge = TRAY_EDGE_COLOR
        fill.a *= top
        edge.a *= top
        canvas.draw_colored_polygon(outline, fill)
        _draw_edge(outline, edge, TRAY_EDGE_WIDTH)

func _rounded_rectangle(size, radius):
    var points = PackedVector2Array()
    var corners = [Vector2(size.x / 2 - radius, -size.y / 2 + radius), Vector2(size.x / 2 - radius, size.y / 2 - radius), Vector2(-size.x / 2 + radius, size.y / 2 - radius), Vector2(-size.x / 2 + radius, -size.y / 2 + radius)]

    for index in range(4):
        for part in range(SEGMENTS / 4 + 1):
            var angle = -PI / 2 + PI / 2 * index + PI / 2 * part / (SEGMENTS / 4)
            points.append(corners[index] + Vector2.from_angle(angle) * radius)

    return points

func _circle(radius):
    var points = PackedVector2Array()

    for index in range(SEGMENTS):
        points.append(Vector2.from_angle(TAU * index / SEGMENTS) * radius)

    return points

# A frame of the camera: the point it looks at, how it is turned, how far it
# is from that point and half the height of what it sees there
func _frame(target, turn, distance, half_height):
    return {"target": target, "turn": turn, "distance": distance, "half_height": half_height}

# Straight above, the top of the screen far from the player
func _top_frame():
    var turn = Basis(_right(), -_down(), Vector3.UP)
    return _frame(_centre(), turn.get_rotation_quaternion(), HEIGHT, PICTURE_HEIGHT * _board_scale() / 2)

# Where the camera was before rising, looking at the middle of the board
func _side_frame():
    var transform = side_camera.transform
    var forward = -transform.basis.z
    var pivot = game.get_node("Board").global_position
    var distance = (pivot - transform.origin).dot(forward)
    var vertical = deg_to_rad(side_camera.fov)

    if side_camera.keep_aspect == Camera3D.KEEP_WIDTH:
        vertical = 2.0 * atan(tan(vertical / 2.0) / _aspect())

    return _frame(transform.origin + forward * distance, transform.basis.get_rotation_quaternion(), distance, distance * tan(vertical / 2.0))

# The frame the camera is in now, to turn back from the middle of a way
func _frame_now():
    if state == State.OFF:
        return _side_frame()

    if state == State.ON:
        return _top_frame()

    return _mix(frame_from, frame_to, smoothstep(0.0, 1.0, progress))

func _mix(from, to, weight):
    return _frame(from.target.lerp(to.target, weight), from.turn.slerp(to.turn, weight), lerp(from.distance, to.distance, weight), lerp(from.half_height, to.half_height, weight))

func _apply_frame(frame, flat):
    var turn = Basis(frame.turn)
    camera.keep_aspect = Camera3D.KEEP_HEIGHT

    if flat:
        camera.projection = Camera3D.PROJECTION_ORTHOGONAL
        camera.size = frame.half_height * 2.0
    else:
        camera.projection = Camera3D.PROJECTION_PERSPECTIVE
        camera.fov = rad_to_deg(2.0 * atan(frame.half_height / frame.distance))

    camera.global_transform = Transform3D(turn, frame.target + turn.z * frame.distance)
    camera.far = max(side_camera.far, frame.distance + SEEN_BEYOND)
    _copy_to_eye()

func _copy_to_eye():
    eye.projection = camera.projection
    eye.keep_aspect = camera.keep_aspect
    eye.fov = camera.fov
    eye.size = camera.size
    eye.far = camera.far
    eye.global_transform = camera.global_transform

func _aspect():
    var size = game.get_viewport().get_visible_rect().size
    return size.x / size.y
