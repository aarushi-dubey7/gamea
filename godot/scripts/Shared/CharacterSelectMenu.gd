extends CanvasLayer

signal suit_selected(suit: Dictionary)

const CharacterSuitCatalog := preload("res://scripts/Shared/CharacterSuitCatalog.gd")

var _game_id := CharacterSuitCatalog.GAME_TENNIS
var _selected_id := ""
var _root: Control
var _cards: Array[Button] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 20


func open_for_game(game_id: String, selected_id := "") -> void:
	_game_id = game_id
	_selected_id = selected_id
	_build()
	show()


func _build() -> void:
	if _root != null:
		_root.queue_free()
		_root = null
	_cards.clear()

	_root = Control.new()
	_root.name = "CharacterSelectRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)

	var overlay := ColorRect.new()
	overlay.name = "Overlay"
	overlay.color = Color(0.02, 0.025, 0.03, 0.88)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(overlay)

	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(760, 520)
	panel.offset_left = -380
	panel.offset_top = -260
	panel.offset_right = 380
	panel.offset_bottom = 260
	_root.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	panel.add_child(margin)

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 16)
	margin.add_child(layout)

	var title := Label.new()
	title.text = "%s Suit Select" % _game_label()
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	layout.add_child(title)

	var options := HBoxContainer.new()
	options.alignment = BoxContainer.ALIGNMENT_CENTER
	options.add_theme_constant_override("separation", 20)
	layout.add_child(options)

	for suit in CharacterSuitCatalog.get_suits(_game_id):
		options.add_child(_make_card(suit))

	var hint := Label.new()
	hint.text = "Choose a suit to start"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 16)
	layout.add_child(hint)


func _make_card(suit: Dictionary) -> Button:
	var button := Button.new()
	button.name = "%sButton" % str(suit.get("id", "suit"))
	button.custom_minimum_size = Vector2(220, 390)
	button.text = ""
	button.pressed.connect(_select_suit.bind(suit))

	var card := VBoxContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.set_anchors_preset(Control.PRESET_FULL_RECT)
	card.offset_left = 12
	card.offset_top = 12
	card.offset_right = -12
	card.offset_bottom = -12
	card.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_theme_constant_override("separation", 10)
	button.add_child(card)

	var preview := TextureRect.new()
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.custom_minimum_size = Vector2(180, 300)
	preview.texture = load(str(suit.get("avatar_path", "")))
	preview.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	card.add_child(preview)

	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.text = str(suit.get("label", "Suit"))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 18)
	card.add_child(label)

	_cards.append(button)
	return button


func _select_suit(suit: Dictionary) -> void:
	_selected_id = str(suit.get("id", ""))
	hide()
	suit_selected.emit(suit)


func _game_label() -> String:
	if _game_id == CharacterSuitCatalog.GAME_VOLLEYBALL:
		return "Volleyball"
	return "Tennis"
