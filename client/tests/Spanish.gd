extends RefCounted

# The checks compare the texts in Spanish. Settings chooses the language of
# the system when it is ready, which in Godot 4 comes after _initialize of
# the script that runs: this waits for it, and then chooses Spanish
static func choose(tree):
    var settings = tree.root.get_node("Settings")

    if !settings.is_node_ready():
        await settings.ready

    TranslationServer.set_locale("es")
