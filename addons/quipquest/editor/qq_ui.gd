extends RefCounted
## Small widget helpers so forms stay short. Pickers hold ids as item metadata and show labels.

static func clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()

static func label(text: String, bold: bool = false, color: Color = Color(0, 0, 0, 0)) -> Label:
	var l := Label.new()
	l.text = text
	if bold:
		l.add_theme_font_size_override("font_size", 15)
	if color.a > 0:
		l.add_theme_color_override("font_color", color)
	return l

static func button(text: String, on_press: Callable, tip: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.pressed.connect(on_press)
	return b

static func row(children: Array = []) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	for c in children:
		h.add_child(c)
	return h

static func column(children: Array = []) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	for c in children:
		v.add_child(c)
	return v

static func field(caption: String, widget: Control, width: int = 110) -> HBoxContainer:
	var l := Label.new()
	l.text = caption
	l.custom_minimum_size.x = width
	widget.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return row([l, widget])

## options: Array of {id,label}. on_pick receives the chosen id ("" for the none entry).
static func picker(options: Array, current: String, on_pick: Callable, none_label: String = "") -> OptionButton:
	var ob := OptionButton.new()
	ob.fit_to_longest_item = false
	ob.clip_text = true
	ob.custom_minimum_size.x = 120
	var idx := 0
	var sel := -1
	if none_label != "":
		ob.add_item(none_label)
		ob.set_item_metadata(idx, "")
		if current == "":
			sel = idx
		idx += 1
	for o in options:
		ob.add_item(o["label"])
		ob.set_item_metadata(idx, o["id"])
		if o["id"] == current:
			sel = idx
		idx += 1
	if sel == -1:
		ob.add_item("? " + current if current != "" else "(choose…)")
		ob.set_item_metadata(idx, current)
		sel = idx
	ob.select(sel)
	ob.item_selected.connect(func(i: int): on_pick.call(ob.get_item_metadata(i)))
	return ob

static func enum_picker(values: Array, current: String, on_pick: Callable, none_label: String = "") -> OptionButton:
	var opts: Array = []
	for v in values:
		opts.append({"id": v, "label": v})
	return picker(opts, current, on_pick, none_label)

## Single-line text; commits on Enter or focus loss when changed.
static func line(value: String, on_commit: Callable, placeholder: String = "") -> LineEdit:
	var le := LineEdit.new()
	le.text = value
	le.placeholder_text = placeholder
	var last := [value]
	var commit := func():
		if le.text != last[0]:
			last[0] = le.text
			on_commit.call(le.text)
	le.text_submitted.connect(func(_t): commit.call())
	le.focus_exited.connect(commit)
	return le

## Multi-line text (used for anything the player reads); commits on focus loss when changed.
static func text_area(value: String, on_commit: Callable, lines: int = 2) -> TextEdit:
	var te := TextEdit.new()
	te.text = value
	te.custom_minimum_size = Vector2(160, 18 * lines + 8)
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	te.scroll_fit_content_height = true
	var last := [value]
	te.focus_exited.connect(func():
		if te.text != last[0]:
			last[0] = te.text
			on_commit.call(te.text))
	return te

static func check(caption: String, value: bool, on_toggle: Callable) -> CheckBox:
	var c := CheckBox.new()
	c.text = caption
	c.button_pressed = value
	c.toggled.connect(func(v: bool): on_toggle.call(v))
	return c

static func spin(value: int, lo: int, hi: int, on_change: Callable) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 1
	s.rounded = true
	s.value = value
	s.value_changed.connect(func(v: float): on_change.call(int(v)))
	return s

static func section(title: String) -> Control:
	var v := VBoxContainer.new()
	var l := label(title, true, Color(0.9, 0.8, 0.4))
	v.add_child(l)
	v.add_child(HSeparator.new())
	return v
