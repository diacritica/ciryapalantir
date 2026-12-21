extends SceneTree

# Measures how fast the table is drawn, to compare engines and settings: the
# game scene in a window of 1920×1080, without vertical sync, with the board
# of the first 36 turns of games/simple.txt, from the camera of white. After
# a few seconds to settle, it counts the frames of --seconds (10 by default)
# and prints the frames a second, the mean and the slowest frame times and
# the draw calls of a frame, and leaves a picture of the table in --out. It
# needs a screen. From the client folder:
#
#   godot --path . -s tests/bench.gd -- --profile=tests --out=/tmp/bench

const Spanish = preload("res://tests/Spanish.gd")
const Notation = preload("res://core/Notation.gd")

const WINDOW = Vector2(1920, 1080)
const SETTLE = 3.0
const TURNS = 36

var game
var out = ""
var seconds = 10.0
var times = []

func _initialize():
    for argument in OS.get_cmdline_args() + OS.get_cmdline_user_args():
        if argument.begins_with("--out="):
            out = argument.trim_prefix("--out=")
        elif argument.begins_with("--seconds="):
            seconds = float(argument.trim_prefix("--seconds="))

    await Spanish.choose(self)
    # The same pieces in the same places every time: Godot 4 seeds the
    # random numbers of each run anew
    seed(1)
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
    get_root().size = Vector2i(WINDOW)
    get_root().get_node("Match").start_sandbox()
    change_scene_to_file("res://Game.tscn")
    call_deferred("_measure")

# The board of the game, as its review shows it from the end
func _board():
    var parsed = Notation.parse_list(FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../games/simple.txt")))
    game.start_replay(parsed.turns.slice(0, TURNS), true, 1, self, true)

# The listener of the replay, which shows nothing here
func show_replay(_index, _replay):
    pass

func _measure():
    await process_frame
    await process_frame
    game = current_scene
    _board()
    await create_timer(SETTLE).timeout

    var start = Time.get_ticks_usec()
    var last = start
    var calls = 0
    var frames = 0

    while Time.get_ticks_usec() - start < seconds * 1000000:
        await process_frame
        var now = Time.get_ticks_usec()
        times.append((now - last) / 1000.0)
        last = now
        calls += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
        frames += 1

    var total = (Time.get_ticks_usec() - start) / 1000000.0
    times.sort()
    var slow = times[int(times.size() * 0.99)]
    print("bench %s: %.1f fps, %.2f ms a frame, 1%% slowest %.2f ms, %d draw calls a frame, %s" % [
        Engine.get_version_info().string, frames / total, total * 1000.0 / frames, slow, calls / frames,
        "%s, %s" % [RenderingServer.get_video_adapter_name(), ProjectSettings.get_setting("rendering/renderer/rendering_method")]])

    if out:
        var image = get_root().get_texture().get_image()
        image.save_png(out.path_join("table.png"))

    quit()
