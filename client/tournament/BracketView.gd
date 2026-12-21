extends Control

# The bracket of a knockout, as the panel Cuadro of the screens of a
# tournament shows it (Torneo — Organizador (eliminatoria) and Torneo —
# Jugador (eliminatoria) in Penpot): a column for each round, named from the
# end, and the final last, each match a Bracket Match joined by lines to the
# one it leads to. It grows with the players, and the ScrollContainer it is
# in moves it: Torneo — Organizador (eliminatoria de 16) shows how.

signal chosen(game)

const Bracket = preload("res://core/Bracket.gd")
const BracketMatch = preload("res://tournament/BracketMatch.tscn")
const CAPTION_FONT = preload("res://tournament/type/ui_caption.tres")
const CAPTION_SIZE = 14

# The colour of the captions and of the lines between matches
const CAPTION = Color(0.631373, 0.631373, 0.631373)
const LINK = Color(0.482353, 0.223529, 0.039216)

# Where the captions are, and the matches under them, and the height of a match
const CAPTION_TOP = 10
const CAPTIONS = 36
const MATCH_HEIGHT = 64

# The width of a match and the gap between columns, which the lines cross
@export var match_width = 144
@export var gap = 32
# The least height for each match of the first column: the matches spread over
# the height of the panel, captions included, when they are few, and it
# scrolls when they are many
@export var least_pitch = 80
@export var area_height = 676

# Each match as it is drawn: its column, its row and its centre
var _places = []
var _columns = 0


# The columns of Bracket.build, with the name of each player by its id
func show_bracket(columns, names):
    for child in get_children():
        remove_child(child)
        child.queue_free()
    _places = []
    _columns = columns.size()
    if columns.is_empty():
        custom_minimum_size = Vector2.ZERO
        queue_redraw()
        return

    var first = columns[0].size()
    var pitch = max(least_pitch, floor((area_height - CAPTIONS) / first))
    custom_minimum_size = Vector2(_columns * match_width + (_columns - 1) * gap, CAPTIONS + pitch * first)

    for column in _columns:
        var caption = Label.new()
        caption.text = tr(Bracket.column_name(columns[column]))
        caption.add_theme_font_override("font", CAPTION_FONT)
        caption.add_theme_font_size_override("font_size", CAPTION_SIZE)
        caption.add_theme_color_override("font_color", CAPTION)
        caption.position = Vector2(column * (match_width + gap) + 12, CAPTION_TOP)
        caption.mouse_filter = MOUSE_FILTER_IGNORE
        add_child(caption)

        # Each match is centred between the two it comes from
        var step = pitch * (1 << column)
        for row in columns[column].size():
            var pairing = columns[column][row]
            var centre = CAPTIONS + step * row + step / 2.0
            var card = BracketMatch.instantiate()
            card.state = pairing.state
            card.playable = pairing.game != null and pairing.game.get("room", "") != ""
            card.custom_minimum_size = Vector2(match_width, MATCH_HEIGHT)
            card.size = card.custom_minimum_size
            card.position = Vector2(column * (match_width + gap), centre - MATCH_HEIGHT / 2.0)
            add_child(card)
            var winner = 0
            if pairing.state == "Done":
                winner = 1 if pairing.winner == pairing.white and pairing.winner > 0 else 2 if pairing.winner == pairing.black and pairing.winner > 0 else 0
            card.show_match(names.get(pairing.white, ""), names.get(pairing.black, ""), winner)
            if pairing.game != null:
                card.chosen.connect(emit_signal.bind("chosen", pairing.game))
            _places.append({"column": column, "row": row, "centre": centre})
    queue_redraw()


# The lines from each pair of matches to the one they lead to
func _draw():
    var half = gap / 2.0
    for place in _places:
        if place.column == _columns - 1 or place.row % 2:
            continue
        var next = null
        var below = null
        for other in _places:
            if other.column == place.column and other.row == place.row + 1:
                below = other
            if other.column == place.column + 1 and other.row == place.row / 2:
                next = other
        if below == null or next == null:
            continue
        var x = (place.column + 1) * match_width + place.column * gap
        draw_rect(Rect2(x, place.centre, half, 1), LINK)
        draw_rect(Rect2(x, below.centre, half, 1), LINK)
        draw_rect(Rect2(x + half, place.centre, 1, below.centre - place.centre + 1), LINK)
        draw_rect(Rect2(x + half, next.centre, half, 1), LINK)
