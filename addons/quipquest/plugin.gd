@tool
extends EditorPlugin
## Adds an "Adventure" tab next to 2D / 3D / Script. The game project folder comes from the project
## setting quipquest/game_path (default res://game). Enable the plugin in Project Settings > Plugins.

const EditorScreen := preload("res://addons/quipquest/editor/adventure_editor.gd")

var screen: Control

func _enter_tree() -> void:
	if not ProjectSettings.has_setting("quipquest/game_path"):
		ProjectSettings.set_setting("quipquest/game_path", "res://game")
	screen = EditorScreen.new()
	EditorInterface.get_editor_main_screen().add_child(screen)
	screen.visible = false
	var path: String = ProjectSettings.get_setting("quipquest/game_path", "res://game")
	screen.call_deferred("open_project", path)

func _exit_tree() -> void:
	if screen != null:
		screen.queue_free()

func _has_main_screen() -> bool:
	return true

func _make_visible(visible: bool) -> void:
	if screen != null:
		screen.visible = visible

func _get_plugin_name() -> String:
	return "Adventure"

func _get_plugin_icon() -> Texture2D:
	return EditorInterface.get_editor_theme().get_icon("Node", "EditorIcons")
