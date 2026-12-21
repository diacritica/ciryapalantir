extends "res://tests/TestCase.gd"

# The texts in English: every text that the code and the scenes show has its
# own in i18n/texts.csv, and takes the same values in the same order

const GameOverDialog = preload("res://ui/GameOverDialog.gd")
const DemoPanel = preload("res://ui/DemoPanel.gd")
const Settings = preload("res://Settings.gd")
const MainMenu = preload("res://menus/MainMenu.gd")
const Game = preload("res://Game.gd")
const Lobby = preload("res://tournament/Lobby.gd")
const Tournament = preload("res://tournament/Tournament.gd")
const PairingRow = preload("res://tournament/PairingRow.gd")
const TournamentStatus = preload("res://tournament/Status.gd")
const GameRow = preload("res://tournament/GameRow.gd")
const Bracket = preload("res://core/Bracket.gd")
const FinalResult = preload("res://tournament/FinalResult.gd")

const SCENES = ["res://UI.tscn", "res://menus/MainMenu.tscn", "res://tournament/Lobby.tscn", "res://tournament/EntrantRow.tscn", "res://ui/Dialog.tscn", "res://ui/ReadyDialog.tscn", "res://ui/TournamentOverDialog.tscn", "res://ui/TournamentReview.tscn", "res://tournament/Tournament.tscn", "res://tournament/FinalResult.tscn"]
const FOLDERS = ["res://", "res://core", "res://menus", "res://table", "res://ui", "res://tournament"]
# Names, numbers, words of the game and what is the same in both languages
const SAME = [
    "Sandbox", "Demo", "Ninquë", "Morqua", "Username", "User", "ES", "EN", "·", "‹", "›", "5 min", "7 min", "5:00",
    "?????", "", "#", "Buchholz", "F", "play.cirya.me", "c3, Tb2, 3a1>12…", "◆ Henneth Annûn ◆", "◆ T4K ◆",
    "«Yanta i tyalië na yanta i cuivië»", "Made with LOVE and Open Source | Visit cirya.me",
]

func test_every_text_is_in_english():
    var english = _english()
    check("there are texts", english.size() > 100)

    for text in _shown():
        check("«%s» is in texts.csv" % text, english.has(text) or text in SAME)

func test_no_text_is_left_over():
    var shown = _shown()

    for text in _english():
        check("«%s» is shown somewhere" % text, text in shown)

func test_the_values_go_in_the_same_order():
    var english = _english()

    for text in english:
        check_equal("the values of «%s»" % text, _values(text), _values(english[text]))

func test_the_language_of_the_system():
    for locale in ["es", "es_ES", "es_AR"]:
        check_equal(locale, "es", Settings.language_for(locale))

    for locale in ["en", "en_GB", "fr_FR", "et_EE"]:
        check_equal(locale, "en", Settings.language_for(locale))

func _english():
    var texts = {}
    var file = File.new()
    file.open("res://i18n/texts.csv", File.READ)
    file.get_csv_line()

    while !file.eof_reached():
        var line = file.get_csv_line()

        if line.size() == 2:
            texts[line[0]] = line[1]

    file.close()
    return texts

# What tr() and translate() take in the code, the constants that go through
# them, and the texts of the scenes
func _shown():
    var shown = [MainMenu.BOT_NAME, Game.TAMPAR_FULL, DemoPanel.INSERT_TEXT, DemoPanel.STOP_TEXT, DemoPanel.REPLAY_KEYS, DemoPanel.DEMO_HELP]
    shown += GameOverDialog.RESULTS.values() + GameOverDialog.CONDITIONS.values() + GameOverDialog.RESIGNED.values() + Lobby.REFUSED.values()
    for text in Tournament.SYSTEMS.values() + PairingRow.ACTIONS.values() + TournamentStatus.WORDS.values() + GameRow.WORDS.values() + Bracket.COLUMN_NAMES.values() + FinalResult.WON_BY.values():
        if text:
            shown.append(text)

    for folder in FOLDERS:
        for path in _scripts(folder):
            shown += _matches("\\b(?:tr|translate)\\(\"([^\"]*)\"\\)", _read(path))

    for path in SCENES:
        shown += _matches("(?m)^(?:text|placeholder_text|hint_tooltip) = \"([^\"]*)\"", _read(path))

    return shown

func _scripts(folder):
    var paths = []
    var dir = Directory.new()
    dir.open(folder)
    dir.list_dir_begin(true)
    var name = dir.get_next()

    while name:
        if name.ends_with(".gd"):
            paths.append(folder.plus_file(name))
        name = dir.get_next()

    return paths

func _read(path):
    var file = File.new()
    file.open(path, File.READ)
    var text = file.get_as_text()
    file.close()
    return text

func _values(text):
    return _matches("(%[sd])", text)

func _matches(pattern, text):
    var regex = RegEx.new()
    regex.compile(pattern)
    var found = []

    for result in regex.search_all(text):
        found.append(result.get_string(1))

    return found
