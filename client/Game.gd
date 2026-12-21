extends Spatial

# The table. It turns the mouse into taking and dropping pieces, shows the
# turns of the opponent and puts the pieces back when a turn is undone. What
# is legal is decided by Match and the rules in core/. Some parts have
# scripts of their own:
#
#   table/WrittenMove.gd    a turn written in the field, made as the mouse would
#   table/SchematicView.gd  the tavern or the plain schematic table
#   table/HeadSway.gd       the camera moving around the board with W, A, S and D
#                           and coming closer with the wheel

const Rules = preload("res://core/Rules.gd")
const Status = preload("res://core/Status.gd")
const HeadSway = preload("res://table/HeadSway.gd")
const SchematicView = preload("res://table/SchematicView.gd")
const WrittenMove = preload("res://table/WrittenMove.gd")

# Collision layers as bit masks: the tiles, the pieces, and what the dragged
# pieces float over (pieces and the table)
const TILES_LAYER = 1
const PIECES_LAYER = 2
const UNDER_HAND_LAYERS = 6
const RAY_LENGTH = 200

# A stack starts this high over the tiles, and the hand floats this much over it
const STACK_BASE = 0.5
const HAND_GAP = 0.2
const HAND_MIN_HEIGHT = 2.2
# A piece shown for the opponent appears this much over the stack, and falls.
# Every piece of a turn is put before the first one lands: each has to start
# over the one before, or the physics may leave them the other way round
const PLACE_GAP = 0.5
const FALL_IMPULSE = Vector3(0, -0.1, 0)
# Seconds for rejected pieces to fly back
# Visual layer of the black pieces, the only thing BlackFill lights
const BLACK_FILL_LAYER = 1 << 19
# Lines of the 3D picture at most, see _render_3d_apart
const MAX_3D_LINES = 1440.0
const RETURN_TIME = 0.35
# A cirya laid on a stack turns like the one at its bottom and sits on its
# centre, but laid by a hand, in a tavern: off by up to so much
const SLACK_ANGLE = deg2rad(8.0)
const SLACK = 0.07
const TAMPAR_FULL = "Ya tienes %d tampar en el tablero: no caben más"

# IDLE: nothing in the hand. DRAGGING: the hand follows the mouse.
# RETURNING: rejected pieces fly back and nothing can be taken
enum Drag { IDLE, DRAGGING, RETURNING }

onready var Match = get_node("/root/Match")
onready var Settings = get_node("/root/Settings")

var drag = Drag.IDLE
# The node carrying the pieces being dragged
var hand = null
# Where every piece of the hand was, to fly it back
var hand_origins = {}
# The tile the hand was taken from, and the tile under the hand
var origin_tile = null
var hover_tile = null
# Where every piece was when the turn started, to undo it (global transforms)
var turn_start = {}
# Where every piece sits in its fleet, to put it back there
var home = {}
# Times the board was out of step with the server and had to be rebuilt
var rebuilds = 0
# The look of the table, story or schematic, and the turns written in the field
var view = null
var written = null
# The camera leaning to a side
var sway = null
func _ready():
    _render_3d_apart()
    Settings.medium()
    Settings.apply_settings(self)
    Match.new_board($Board.rows)

    $UI.connect("turn_confirmation", self, "_on_turn_confirmation")
    $UI/MoveEntry.connect("move_written", self, "_on_move_written")
    $UI/MoveEntry.connect("entry_shown", self, "_on_entry_shown")
    Match.connect("opponent_played", self, "_on_opponent_played")
    Match.connect("turn_refused", self, "_on_turn_refused")
    Match.connect("status_received", self, "_on_status_received")
    Match.connect("phase_changed", self, "_fade_hallaciryar")
    Match.connect("rematch_started", self, "_on_rematch_started")

    # Player 1, the sandbox and spectators look from the side of player 1
    if Match.player != 2:
        $CameraPlayer1.current = true
        remove_child($CameraPlayer2)
        remove_child($Particles2)
    else:
        $CameraPlayer2.current = true
        remove_child($CameraPlayer1)
        remove_child($Particles)
        # The lights of the tavern fall on the side of player 1: a soft light
        # shows player 2 its own pieces as player 1 sees them. It lights only
        # them, not the board or the tray
        $BlackFill.light_cull_mask = BLACK_FILL_LAYER
        $BlackFill.show()

    for fleet in [$Fleet, $Fleet2]:
        for piece in fleet.get_children():
            if piece.is_in_group("pieces"):
                var position = piece.global_transform.origin
                _reparent(piece, $Pieces)
                piece.translation = position
                home[piece.get_instance_id()] = piece.global_transform

    for piece in _pieces():
        if piece.player == 2:
            _add_visual_layer(piece, BLACK_FILL_LAYER)

    $sandboxlogo.visible = Match.sandbox
    _follow_camera()
    sway = HeadSway.new(self)
    _fade_hallaciryar()

    view = SchematicView.new(self)
    written = WrittenMove.new(self)
    $UI.connect("view_chosen", self, "_on_view_chosen")

    if Match.demo:
        $UI/Demo.connect("replay_requested", self, "start_replay")
        $UI/Demo.connect("replay_stopped", self, "stop_replay")

    _show_view()

    # Opened in a game already started
    if Match.status:
        _on_status_received(Match.status, true)

func _process(delta):
    sway.update(delta, sway_direction())

# A moves the head to the left and D to the right, W up and S down; both keys
# of a way, or none, look straight. While a turn is being written the letters
# go to the field, and with Control, Alt or Command they are shortcuts, as
# Control+A to choose the whole list of moves
func sway_direction():
    var focus = $UI.get_focus_owner()

    if (focus is LineEdit and focus.editable) or (focus is TextEdit and !focus.readonly):
        return Vector2.ZERO

    for modifier in [KEY_CONTROL, KEY_ALT, KEY_META]:
        if Input.is_key_pressed(modifier):
            return Vector2.ZERO

    return Vector2(
        int(Input.is_key_pressed(KEY_D)) - int(Input.is_key_pressed(KEY_A)),
        int(Input.is_key_pressed(KEY_W)) - int(Input.is_key_pressed(KEY_S)))

# The wheel over the table, not over a panel, comes closer to the board or
# goes farther
func _unhandled_input(event):
    if event is InputEventMouseButton and event.pressed and event.button_index in [BUTTON_WHEEL_UP, BUTTON_WHEEL_DOWN]:
        get_tree().set_input_as_handled()
        sway.zoom_by(1 if event.button_index == BUTTON_WHEEL_UP else -1)

func _input(event):
    # The pieces of a list replayed move by the arrows, and a question of a
    # dialog comes before the table
    if has_node("Replay") or $UI.blocks_table():
        return

    if event is InputEventMouseButton and event.button_index == BUTTON_LEFT:
        if event.pressed and drag == Drag.IDLE:
            var cast = _mouse_cast()

            if cast and cast.collider.is_in_group("pieces") and Match.can_take(cast.collider.get_instance_id()):
                take(cast.collider)

        elif !event.pressed and drag == Drag.DRAGGING:
            release(_tile_under_hand())

    elif event is InputEventMouseMotion and drag == Drag.DRAGGING:
        _follow_mouse()

    elif event is InputEventKey and event.pressed and !event.echo and event.scancode == KEY_R and drag == Drag.DRAGGING:
        _rotate()

# The interface is drawn with the pixels of the screen, so the text stays
# sharp, but the 3D scene is drawn with at most MAX_3D_LINES and stretched:
# with every effect on, a 4K screen would fall under 60 frames a second. The
# view of the 3D scene shares the world; the camera of the game still takes
# the mouse and the 3D sound, and draws nothing itself
func _render_3d_apart():
    var root = get_viewport()
    var view = Viewport.new()
    view.name = "View3D"
    view.shadow_atlas_size = root.shadow_atlas_size

    for quadrant in range(4):
        view.set_shadow_atlas_quadrant_subdiv(quadrant, root.get_shadow_atlas_quadrant_subdiv(quadrant))

    view.render_target_v_flip = true
    view.gui_disable_input = true
    view.add_child(Camera.new())
    add_child(view)

    var picture = TextureRect.new()
    picture.name = "Picture3D"
    picture.texture = view.get_texture()
    picture.expand = true
    picture.stretch_mode = TextureRect.STRETCH_SCALE
    picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
    picture.set_anchors_and_margins_preset(Control.PRESET_WIDE)
    add_child(picture)
    move_child(picture, 0)

    root.connect("size_changed", self, "_size_3d")
    _size_3d()

func _size_3d():
    var size = OS.window_size
    $View3D.size = (size * min(1.0, MAX_3D_LINES / size.y)).floor()

# The view of the 3D scene looks through the camera of the player, which
# itself draws nothing: no layer, and an environment without effects
func _follow_camera():
    var camera = get_viewport().get_camera()
    var eye = $View3D.get_child(0)
    eye.keep_aspect = camera.keep_aspect
    eye.fov = camera.fov
    eye.near = camera.near
    eye.far = camera.far
    eye.global_transform = camera.global_transform
    eye.current = true

    camera.cull_mask = 0
    camera.environment = Environment.new()

func _add_visual_layer(node, layer):
    if node is VisualInstance:
        node.layers |= layer

    for child in node.get_children():
        _add_visual_layer(child, layer)

# Takes the piece and the ones above it
func take(piece):
    var piece_id = piece.get_instance_id()

    if !Match.move_started():
        Match.start_move(piece_id, _pieces())
        _remember_turn_start()

    var square = Match.board.square_of(piece_id)
    var ids = [piece_id] if square == null else Match.board.pieces_from(piece_id)

    hand = Spatial.new()
    hand.translation = piece.translation
    hand_origins = {}

    for id in ids:
        var each = instance_from_id(id)
        hand_origins[id] = each.global_transform
        each.get_node("CollisionShape").disabled = true
        # The locks stay after the drop, so the pieces do not slide off their stack
        each.axis_lock_linear_x = true
        each.axis_lock_linear_z = true
        each.mode = RigidBody.MODE_STATIC
        # In the hand, each piece keeps its height over the one taken
        each.translation = Vector3(0, each.translation.y - hand.translation.y, 0)
        each.show_selected()
        each.add_to_group("hand")
        _reparent(each, hand)

    add_child(hand)
    drag = Drag.DRAGGING
    origin_tile = $Board.tile(square) if square != null else null

    if origin_tile:
        origin_tile.show_highlight()

    $select.play()

# Drops the hand on the tile when the move allows it, and otherwise sends the
# pieces back. The tile is null when the hand is not over the board: in the
# demo the pieces then go back to their fleet
func release(tile):
    if tile and Match.can_drop(_hand_ids(), _square(tile)):
        drop(tile)
    elif !tile and Match.demo:
        send_home()
    else:
        cancel()

func drop(tile):
    # The demo has no rules: whatever covers a tampa lays it down
    var stack = Match.board.stack(_square(tile))

    if Match.demo and stack and !_hand_ids().has(stack.back()) and instance_from_id(stack.back()).get_notation_name() == "T":
        instance_from_id(stack.back()).toggle_block()

    # The pieces fall on the stack from over it. The mouse already holds the
    # hand there, but a written move takes it from its square and the hand
    # may be lower: dropped inside the stack, they would end under it
    hand.translation.y = max(hand.translation.y, _stack_height(_square(tile), _hand_ids()) + HAND_GAP)

    Match.drop(_hand_ids(), _square(tile))

    for piece in hand.get_children():
        var height = piece.global_transform.origin.y
        _land(piece)
        _put_at(piece, Vector3(tile.global_transform.origin.x, height, tile.global_transform.origin.z), _square(tile))

    _close_hand()

# The pieces fly back and the board does not change
func cancel():
    _fly_back(hand_origins)

# The pieces leave the board and fly to their place in the fleet
func send_home():
    Match.take_off(_hand_ids())
    _fly_back(home)

func _fly_back(places):
    var tween = Tween.new()
    var pieces = hand.get_children()
    add_child(tween)

    for piece in pieces:
        var current = piece.global_transform
        piece.hide_selected()
        piece.remove_from_group("hand")
        _reparent(piece, $Pieces)
        piece.global_transform = current
        tween.interpolate_property(piece, "global_transform", current, places[piece.get_instance_id()], RETURN_TIME, Tween.TRANS_QUAD, Tween.EASE_OUT)

    tween.connect("tween_all_completed", self, "_on_returned", [tween, pieces], CONNECT_ONESHOT)
    tween.start()
    _close_hand()
    drag = Drag.RETURNING
    _lay_fleet_down()
    $undo.play()

func _on_returned(tween, pieces):
    for piece in pieces:
        piece.mode = RigidBody.MODE_RIGID
        piece.get_node("CollisionShape").disabled = false

    tween.queue_free()
    drag = Drag.IDLE

func _land(piece):
    piece.mode = RigidBody.MODE_RIGID
    piece.get_node("CollisionShape").disabled = false
    piece.hide_selected()
    piece.remove_from_group("hand")
    _reparent(piece, $Pieces)

func _close_hand():
    remove_child(hand)
    hand.queue_free()
    hand = null
    drag = Drag.IDLE

    for tile in [origin_tile, hover_tile]:
        if tile:
            tile.hide_highlight()

    origin_tile = null
    hover_tile = null

# The hand follows the mouse over the stacks, and the tile under it lights up
# when the pieces can go there
func _follow_mouse():
    if hover_tile and hover_tile != origin_tile:
        hover_tile.hide_highlight()

    hover_tile = _tile_under_hand()

    if hover_tile and Match.can_drop(_hand_ids(), _square(hover_tile)):
        hover_tile.show_highlight()

    var cast = _mouse_cast()

    if !cast:
        return

    var position = cast.position

    if hover_tile:
        position.y = _stack_height(_square(hover_tile), _hand_ids()) + HAND_GAP

    position.y = max(position.y, HAND_MIN_HEIGHT)
    hand.translation = position

# A new game in the same room: the scene is made again, seen from the new seat
func _on_rematch_started():
    get_tree().reload_current_scene()

# A list of turns on the board of the demo, from the start or on the board
# as it is, replacing the one there was. The panel of the demo shows where
# it goes, unless another listener does, as the review of a game of a
# tournament, which starts from its end
func start_replay(turns, clean, first_player, listener = null, from_end = false):
    stop_replay()
    var replay = load("res://Replay.gd").new()
    replay.name = "Replay"
    add_child(replay)
    replay.connect("position_changed", listener if listener else $UI/Demo, "show_replay", [replay])
    replay.start(self, turns, clean, first_player, from_end)

# The board stays as the replay left it, to move the pieces by hand again
func stop_replay():
    if has_node("Replay"):
        var replay = $Replay
        remove_child(replay)
        replay.queue_free()

func _on_view_chosen(view):
    Settings.view = view
    _show_view()

# Changes the view at once, without loading the scene again
func _show_view():
    var schematic = Settings.schematic()
    view.show(schematic)

    for piece in _pieces():
        piece.set_schematic(schematic)

    $Board.set_schematic(schematic, _view_player())
    _on_entry_shown($UI/MoveEntry.open and $UI/MoveEntry.visible)

func _view_player():
    return 2 if has_node("CameraPlayer2") else 1

# The coordinates help to write the move, as the board is seen: the camera
# of player 2 is the one left only for that player
func _on_entry_shown(shown):
    $Board.show_coordinates(shown, _view_player())

func _on_move_written(text):
    $UI.move_written_result(play_written(text))

# The answer is why the turn cannot be made, or "" when it is on the board
func play_written(text):
    return written.play(text)

# The hand opens where it is: the undo that follows puts every piece back
func _let_go():
    for piece in hand.get_children():
        _land(piece)

    _close_hand()

# A piece from the fleet can be placed standing, as a tampa, except in the
# opening. In the demo any cirya alone in the hand can
func _rotate():
    var piece = hand.get_child(0)
    var from_fleet = Match.demo or Match.board.square_of(piece.get_instance_id()) == null

    if hand.get_child_count() == 1 and piece.get_notation_name() != "H" and from_fleet and !Match.opening():
        if !piece.block and !Match.demo and Match.tampar_full():
            $UI.say(tr(TAMPAR_FULL) % Match.board.size())
            return

        piece.toggle_block()
        $piecerotation.play()

func _on_turn_confirmation(confirmed):
    if confirmed:
        Match.confirm()
    else:
        _undo()

func _on_turn_refused(_reason):
    _undo()

func _undo():
    if !Match.undo():
        return

    for piece in _pieces():
        piece.global_transform = turn_start[piece.get_instance_id()]

    _lay_fleet_down()
    $undo.play()

func _remember_turn_start():
    turn_start = {}

    for piece in _pieces():
        turn_start[piece.get_instance_id()] = piece.global_transform

# Pieces in the fleet are always flat: one turned into a tampa lies down again
# when it goes back
func _lay_fleet_down():
    for piece in _pieces():
        if piece.block and Match.board.square_of(piece.get_instance_id()) == null:
            piece.toggle_block()

# Shows a turn of the other player
func _on_opponent_played(player, notation, opening):
    var fleet = []

    for piece in _pieces():
        if Match.board.square_of(piece.get_instance_id()) == null:
            fleet.append(piece)

    var steps = Rules.replay(notation, player, opening, Match.board, fleet)

    if steps.empty():
        push_error("cannot show the turn %s of player %d" % [notation, player])

    for step in steps:
        var piece = instance_from_id(step.piece)

        if step.stand:
            piece.toggle_block()

        _place(piece, step.square)

# The server is the reference: when the board differs from its status, the
# board is rebuilt from it and every piece goes to its place. After a turn it
# should never differ, so then it is a mistake worth a warning
func _on_status_received(status, catching_up):
    var board_data = status.get("board", {})

    if !Status.matches(board_data, Match.board):
        var rebuilt = Status.board(board_data, Match.board, _pieces())

        if rebuilt == null:
            push_error("the board of the server needs more pieces than this client has")
            return

        if !catching_up:
            rebuilds += 1
            push_warning("the board was out of step with the server and is rebuilt from it")

        Match.set_board(rebuilt.board)

        for piece_id in rebuilt.turn_over:
            instance_from_id(piece_id).toggle_block()

        _lay_out()

    for difference in Status.fleet_differences(status.get("fleets", {}), Match.board, _pieces()):
        push_warning(difference)

    _fade_hallaciryar()

# With Henneth Annûn, a hallacirya in the fleet is faded while it cannot come
# into play, and for ever once its turn is gone
func _fade_hallaciryar(_phase = null):
    for piece in _pieces():
        if piece.get_notation_name() == "H":
            var waiting = Match.board.square_of(piece.get_instance_id()) == null and !Match.hallacirya_playable(piece.player)
            piece.fade(waiting)

# Every piece where the board says: on its square, or back in its fleet
func _lay_out():
    for piece in _pieces():
        if Match.board.square_of(piece.get_instance_id()) == null:
            piece.global_transform = home[piece.get_instance_id()]

    for row in range(Match.board.size()):
        for column in range(Match.board.size()):
            var square = Vector2(row, column)
            var position = $Board.tile(square).global_transform.origin
            position.y = STACK_BASE

            for piece_id in Match.board.stack(square):
                var piece = instance_from_id(piece_id)
                _put_at(piece, position + Vector3(0, HAND_GAP, 0), square)
                position.y += piece.get_height()

# Puts a piece on top of a square. A hallacirya flattens the tampa under it
func _place(piece, square):
    var stack = Match.board.stack(square)

    if piece.get_notation_name() == "H" and stack and instance_from_id(stack.back()).get_notation_name() == "T":
        instance_from_id(stack.back()).toggle_block()

    var position = $Board.tile(square).global_transform.origin
    position.y = _stack_height(square) + PLACE_GAP
    Match.board.put([piece.get_instance_id()], square)
    _put_at(piece, position, square)

# Leaves the piece there and lets it fall on what is below
func _put_at(piece, position, square):
    var transform = piece.global_transform
    transform.origin = position
    piece.global_transform = stacked(piece, square, transform)
    piece.apply_central_impulse(FALL_IMPULSE)

# Where a piece already on the stack of the square goes from where it would
# be, see SLACK. A piece alone keeps the turn it had, as does a hallacirya,
# whose figure looks its own way. Every piece is off in a way of its own,
# the same whenever the stack is laid out again
func stacked(piece, square, transform):
    var stack = Match.board.stack(square)

    if stack.find(piece.get_instance_id()) < 1 or piece.type != "CIRYA":
        return transform

    var hand = RandomNumberGenerator.new()
    hand.seed = piece.get_instance_id()
    var bottom = instance_from_id(stack[0]).global_transform.basis.get_euler().y
    transform.basis = Basis(Vector3.UP, bottom + hand.randf_range(-SLACK_ANGLE, SLACK_ANGLE))
    transform.origin += Vector3(hand.randf_range(-SLACK, SLACK), 0, hand.randf_range(-SLACK, SLACK))
    return transform

func _stack_height(square, exclude = []):
    var height = STACK_BASE

    for piece_id in Match.board.stack(square):
        if !exclude.has(piece_id):
            height += instance_from_id(piece_id).get_height()

    return height

func _mouse_cast():
    var camera = get_viewport().get_camera()
    var mouse = get_viewport().get_mouse_position()
    var from = camera.project_ray_origin(mouse)
    var to = from + camera.project_ray_normal(mouse) * RAY_LENGTH
    var exclude = []
    var mask = PIECES_LAYER

    if hand:
        mask = UNDER_HAND_LAYERS
        exclude = hand.get_children()

    var cast = get_world().direct_space_state.intersect_ray(from, to, exclude, mask, true, false)
    return cast if !cast.empty() else null

func _tile_under_hand():
    var origin = hand.global_transform.origin
    var cast = get_world().direct_space_state.intersect_ray(origin, origin + Vector3(0, -RAY_LENGTH, 0), [], TILES_LAYER, false, true)
    return cast.collider if !cast.empty() else null

func _hand_ids():
    var ids = []

    for piece in hand.get_children():
        ids.append(piece.get_instance_id())

    return ids

func _pieces():
    return get_tree().get_nodes_in_group("pieces")

func _square(tile):
    return Vector2(tile.row, tile.column)

func _reparent(node, parent):
    node.get_parent().remove_child(node)
    parent.add_child(node)
