extends RefCounted

# A websocket that says what happens to it, as the WebSocketClient of Godot 3
# did: the WebSocketPeer of Godot 4 only tells its state when it is polled.
# Whoever has it calls poll() every frame, and hears "opened" once it is
# open, "message" with the text of every message and "closed" when it closes
# or cannot open, after which it says nothing more. The headers go with the
# handshake; in a web build the browser sends its own, and the cookie of the
# page with them.

signal opened
signal closed
signal message(text)

var peer = WebSocketPeer.new()
var state = WebSocketPeer.STATE_CLOSED

func open(url, headers = []):
    peer.handshake_headers = PackedStringArray(headers)
    if peer.connect_to_url(url) != OK:
        return FAILED

    state = WebSocketPeer.STATE_CONNECTING
    return OK

func poll():
    if state == WebSocketPeer.STATE_CLOSED:
        return

    peer.poll()
    var now = peer.get_ready_state()

    if now == WebSocketPeer.STATE_OPEN and state == WebSocketPeer.STATE_CONNECTING:
        state = now
        opened.emit()

    # What came before it closed is still read; whoever hears a message may
    # close it, and then it reads no more
    while state == WebSocketPeer.STATE_OPEN and peer.get_available_packet_count() > 0:
        message.emit(peer.get_packet().get_string_from_utf8())

    if now == WebSocketPeer.STATE_CLOSED and state != WebSocketPeer.STATE_CLOSED:
        state = now
        closed.emit()

func is_open():
    return state == WebSocketPeer.STATE_OPEN

func send(text):
    if is_open():
        peer.send_text(text)

# Closes it as the server would: "closed" comes with the next poll
func close():
    if state != WebSocketPeer.STATE_CLOSED:
        state = WebSocketPeer.STATE_CLOSING
    peer.close()

# The JSON of a message as the server reads it: every number of JSON comes
# into GDScript as a float, and Godot 4 writes 1.0 back where Godot 3 wrote
# 1, which the server does not take where it expects a whole number
static func encode(data):
    return JSON.stringify(_whole(data))

static func _whole(value):
    if value is float and value == floor(value) and abs(value) < 9007199254740992.0:
        return int(value)
    if value is Dictionary:
        var copy = {}
        for key in value:
            copy[key] = _whole(value[key])
        return copy
    if value is Array:
        var copy = []
        for item in value:
            copy.append(_whole(item))
        return copy
    return value
