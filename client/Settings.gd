extends Node

# Graphics quality: the presets high, medium and low, applied to the game scene.
# The screen refresh paces the frames (vsync), and a window without the focus
# draws fewer, so several clients on one computer do not fight for the GPU.
#
# The view of the game: the story, the tavern as it is, or the high contrast
# one, the same game in black and white. Either can be seen from the side or,
# schematic, from straight above. The game always opens in the story and from
# the side, and what the player chooses lasts while they stay in the game
#
# The language: the one chosen in the first screen, kept with the user, or
# else the one of the system. The texts are written in Spanish in the code
# and in the scenes, and i18n/texts.csv has them in English

# Frames per second of a window without the focus, still smooth to watch
const BACKGROUND_FPS = 30

const STORY = "story"
const HIGH_CONTRAST = "high-contrast"

const SPANISH = "es"
const ENGLISH = "en"

enum GIQuality {
    DISABLED = 0,
    LOW = 1,
    HIGH = 2,
}

enum AAQuality {
    DISABLED = 0,
    AA_2X = 1,
    AA_4X = 2,
    AA_8X = 3,
}

enum SSAOQuality {
    DISABLED = 0,
    LOW = 1,
    HIGH = 2,
}

enum BloomQuality {
    DISABLED = 0,
    LOW = 1,
    HIGH = 2,
}

enum Resolution {
    RES_540 = 0,
    RES_720 = 1,
    RES_1080 = 2,
    NATIVE = 3,
}

var gi_quality = GIQuality.LOW
var aa_quality = AAQuality.AA_2X
var ssao_quality = SSAOQuality.DISABLED
var bloom_quality = BloomQuality.HIGH
var resolution = Resolution.NATIVE
var view = STORY
var schematic = false

@onready var Server = get_node("/root/Server")

func _ready():
    var kept = Server.config.get_value("user", "language", "")
    TranslationServer.set_locale(kept if kept in [SPANISH, ENGLISH] else language_for(OS.get_locale()))

# Spanish for any Spanish, as es_AR, and English for everyone else
static func language_for(locale):
    return SPANISH if locale.left(2) == SPANISH else ENGLISH

func choose_language(language):
    TranslationServer.set_locale(language)
    Server.keep("user", "language", language)

func high_contrast():
    return view == HIGH_CONTRAST

func _notification(what):
    match what:
        NOTIFICATION_APPLICATION_FOCUS_IN:
            Engine.max_fps = 0
        NOTIFICATION_APPLICATION_FOCUS_OUT:
            Engine.max_fps = BACKGROUND_FPS

func high():
    gi_quality = GIQuality.HIGH
    aa_quality = AAQuality.AA_4X
    ssao_quality = SSAOQuality.HIGH
    bloom_quality = BloomQuality.HIGH
    resolution = Resolution.NATIVE

func medium():
    gi_quality = GIQuality.LOW
    aa_quality = AAQuality.AA_2X
    ssao_quality = SSAOQuality.LOW
    bloom_quality = BloomQuality.LOW
    resolution = Resolution.NATIVE

func low():
    gi_quality = GIQuality.DISABLED
    aa_quality = AAQuality.DISABLED
    ssao_quality = SSAOQuality.DISABLED
    bloom_quality = BloomQuality.DISABLED
    resolution = Resolution.RES_720

func apply_settings(node):
    var environment = node.get_node("WorldEnvironment").environment

    # The scene has no GIProbe yet, so the GI quality changes nothing. Without
    # GI the reflection probe lights the table
    if gi_quality == GIQuality.DISABLED:
        var probe = node.get_node_or_null("GIProbe")
        if probe:
            probe.hide()
        node.get_node("ReflectionProbe").show()

    # AAQuality follows the order of Viewport.MSAA_*. The game draws its 3D
    # scene in a view of its own
    var view = node.get_node_or_null("View3D")
    (view if view else get_viewport()).msaa_3d = aa_quality

    # The quality of the ambient occlusion and the upscale of the glow are
    # the renderer's, no longer of each environment
    environment.ssao_enabled = ssao_quality != SSAOQuality.DISABLED
    RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_HIGH if ssao_quality == SSAOQuality.HIGH else RenderingServer.ENV_SSAO_QUALITY_LOW, true, 0.5, 2, 50, 300)
    environment.glow_enabled = bloom_quality != BloomQuality.DISABLED
    RenderingServer.environment_glow_set_use_bicubic_upscale(bloom_quality == BloomQuality.HIGH)

    # In the browser, the near depth of field leaves the scene black in Chrome:
    # it reads the image it draws on, and Chrome's WebGL refuses that. It only
    # blurs what is very close to the camera. The depth of field is in the
    # attributes of the camera, no longer in the environment
    var attributes = node.get_node("WorldEnvironment").camera_attributes
    if OS.has_feature("web") and attributes:
        attributes.dof_blur_near_enabled = false

    # Native: the screen's own pixels, with the interface scaled from 1920x1080
    # (display/window/stretch), so the text stays sharp on big screens
    if resolution != Resolution.NATIVE:
        var height = [540.0, 720.0, 1080.0][resolution]
        var size = get_window().size
        var root = get_tree().root
        root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
        root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP_HEIGHT
        root.content_scale_size = Vector2i(int(size.x * height / size.y), int(height))
