@tool
extends Control

# A square frame to upload an image, with what to do and the size it should
# have beside it. It is the Image Picker component of Cirya DS, in the DRAFT
# folder of Penpot: empty, with a dashed edge and a cross, or with the image
# inside a solid edge. sync.py writes the frame of each state in its style, as
# map.txt says.
# A click on the frame opens a file chooser that works the same on every
# platform the game is exported to: the one of the browser on the web, and
# the one of Godot on Linux, Windows and macOS, as Godot 3 has no native one.

signal chosen(texture)

const EMPTY_FRAME = preload("res://ui/styles/image_picker_empty.tres")
const FILLED_FRAME = preload("res://ui/styles/image_picker_filled.tres")
# The dashes of the empty edge, and the space between them. Penpot draws a
# dashed stroke so, and export.js does not read the style of a stroke.
const DASH = 10.0
const EXTENSIONS = ["png", "jpg", "jpeg"]

@export_enum("Empty", "Filled") var state: String = "Empty": set = set_state
@export var image: Texture2D: set = set_image

# What the web keeps alive while the browser chooses and reads the file
var web = {}


func _ready():
    _show()
    if not Engine.is_editor_hint():
        $Frame.mouse_filter = MOUSE_FILTER_STOP
        $Frame.mouse_default_cursor_shape = CURSOR_POINTING_HAND
        $Frame.gui_input.connect(_on_frame_input)


func set_state(value):
    state = value
    if is_inside_tree():
        _show()


func set_image(value):
    image = value
    if is_inside_tree():
        _show()


func _show():
    $Frame/Glyph.visible = state == "Empty"
    $Action.text = tr("Sube una imagen") if state == "Empty" else tr("Cambiar imagen")
    $Size.text = tr("Cuadrada, PNG o JPG · 512 × 512 px")
    queue_redraw()


# ---- Choosing the file

func _on_frame_input(event):
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
        choose()


func choose():
    if OS.has_feature("web"):
        _choose_on_the_web()
    else:
        _choose_in_godot()


func _patterns():
    var patterns = []
    for extension in EXTENSIONS:
        patterns.append("*." + extension)
    return patterns


func _choose_in_godot():
    var dialog = FileDialog.new()
    dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
    dialog.access = FileDialog.ACCESS_FILESYSTEM
    dialog.filters = PackedStringArray(["%s ; PNG, JPG" % ", ".join(PackedStringArray(_patterns()))])
    dialog.title = tr("Imagen del torneo")
    dialog.file_selected.connect(_load_file)
    # It goes once it closes, with a file or without
    dialog.visibility_changed.connect(func(): if not dialog.visible: dialog.queue_free())
    add_child(dialog)
    dialog.popup_centered_ratio(0.6)


func _choose_on_the_web():
    var input = JavaScriptBridge.get_interface("document").createElement("input")
    input.type = "file"
    input.accept = "image/png,image/jpeg"
    web = {"input": input, "changed": JavaScriptBridge.create_callback(_on_web_chosen)}
    input.addEventListener("change", web.changed)
    input.click()


func _on_web_chosen(_args):
    var file = web.input.files.item(0)
    if not file:
        return
    web.reader = JavaScriptBridge.create_object("FileReader")
    web.read = JavaScriptBridge.create_callback(_on_web_read)
    web.reader.addEventListener("load", web.read)
    web.reader.readAsDataURL(file)


# The file comes as a data URL: its type, then the bytes in base 64
func _on_web_read(_args):
    var url = str(web.reader.result)
    var bytes = Marshalls.base64_to_raw(url.substr(url.find(",") + 1))
    var picture = Image.new()
    var error = picture.load_png_from_buffer(bytes) if url.begins_with("data:image/png") else picture.load_jpg_from_buffer(bytes)
    web = {}
    if error == OK:
        _use(picture)


func _load_file(path):
    if not path.get_extension().to_lower() in EXTENSIONS:
        return
    var picture = Image.new()
    if picture.load(path) == OK:
        _use(picture)


func _use(picture):
    var texture = ImageTexture.create_from_image(picture)
    self.image = texture
    self.state = "Filled"
    emit_signal("chosen", texture)


# ---- Drawing

# The frame: its fill, the image when there is one, and its edge on top
func _draw():
    var rect = Rect2($Frame.position, $Frame.size)
    var style = EMPTY_FRAME if state == "Empty" else FILLED_FRAME
    var fill = style.duplicate()
    for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
        fill.set_border_width(side, 0)
    draw_style_box(fill, rect)
    if state == "Filled" and image:
        draw_texture_rect_region(image, rect, _cover(image.get_size()))
    var width = style.border_width_top
    if not width:
        return
    if state == "Filled":
        draw_style_box(_edge_only(style), rect)
        return
    # Inside the frame, as the inner stroke of Penpot
    var edge = rect.grow(-width / 2.0)
    var corners = [edge.position, Vector2(edge.end.x, edge.position.y), edge.end, Vector2(edge.position.x, edge.end.y)]
    for i in 4:
        _dashes(corners[i], corners[(i + 1) % 4], style.border_color, width)


# The square in the middle of an image that is not square, as Penpot fills
# a frame with an image
func _cover(size):
    var side = min(size.x, size.y)
    return Rect2((size - Vector2(side, side)) / 2, Vector2(side, side))


func _edge_only(style):
    var edge = style.duplicate()
    edge.draw_center = false
    return edge


func _dashes(from, to, color, width):
    var length = from.distance_to(to)
    var direction = (to - from) / length
    var done = 0.0
    while done < length:
        draw_line(from + direction * done, from + direction * min(done + DASH, length), color, width)
        done += DASH * 2
