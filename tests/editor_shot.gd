extends SceneTree
## Opens the editor on a sample, optionally scripts some canvas input, saves a screenshot.
##   godot --path . --script tests/editor_shot.gd -- --page=room:hall --out=docs/editor_room.png
const Editor := preload("res://addons/quipquest/editor/adventure_editor.gd")
var ed: Control
var vp: SubViewport
var frames := 0
var out := "user://editor.png"
var page := "room:hall"
var deep := false
var project := "res://samples/thistlewick"

func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out = a.substr(6)
		elif a.begins_with("--page="): page = a.substr(7)
		elif a.begins_with("--project="): project = a.substr(10)
		elif a == "--deep": deep = true
	vp = SubViewport.new()
	vp.size = Vector2i(1280, 800)
	vp.gui_embed_subwindows = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	ed = Editor.new()
	ed.set_anchors_preset(Control.PRESET_FULL_RECT)
	vp.add_child(ed)

func _process(_d: float) -> bool:
	frames += 1
	if frames == 2:
		ed.open_project(project)
		var p := page.split(":")
		ed._open(p[0], p[1] if p.size() > 1 else "")
		ed.refresh_tree()
	if frames == 3 and deep:
		ed.deep_check()
	if frames == 40:
		vp.get_texture().get_image().save_png(out)
		quit()
	return false
