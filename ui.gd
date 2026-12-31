class_name GameUI
extends CanvasLayer

## Minimal host/join menu, built entirely in code. Emits signals that
## Main connects to; it knows nothing about networking itself.

signal host_requested
signal join_requested(ip: String)
signal solo_requested

## How long a message stays up during play before it fades out.
const TOAST_SECONDS: float = 6.0

var _menu: CenterContainer
var _toast_label: Label
var _toast_tween: Tween
var _hint_label: Label
var _hud_label: Label
var _ip_input: LineEdit

# What the HUD shows. Pushed in by Main (inventory from the local
# player, selection from the world); the UI only displays it.
var _wood: int = 0
var _stone: int = 0
var _selected_text: String = ""

func _ready() -> void:
	_build_menu()
	_build_toast()
	_build_hint()
	_build_hud()

func _build_menu() -> void:
	_menu = CenterContainer.new()
	_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_menu)

	var panel := PanelContainer.new()
	_menu.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = "Cozy Town"
	title.add_theme_font_size_override("font_size", 36)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "A tiny co-op town builder — gather, build, chill."
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(subtitle)

	var ip_label := Label.new()
	ip_label.text = "Your local IP: %s   (friends on the same Wi-Fi join with this)" % _get_local_ip()
	ip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(ip_label)

	var host_button := Button.new()
	host_button.text = "Host Game"
	host_button.pressed.connect(func() -> void: host_requested.emit())
	vbox.add_child(host_button)

	var join_row := HBoxContainer.new()
	join_row.add_theme_constant_override("separation", 8)
	vbox.add_child(join_row)

	_ip_input = LineEdit.new()
	_ip_input.placeholder_text = "Host IP, e.g. 192.168.1.10"
	_ip_input.text = "127.0.0.1"
	_ip_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_row.add_child(_ip_input)

	var join_button := Button.new()
	join_button.text = "Join Game"
	join_button.pressed.connect(func() -> void: join_requested.emit(_ip_input.text))
	join_row.add_child(join_button)

	var solo_button := Button.new()
	solo_button.text = "Play Solo (no networking)"
	solo_button.pressed.connect(func() -> void: solo_requested.emit())
	vbox.add_child(solo_button)

func _build_toast() -> void:
	_toast_label = Label.new()
	_toast_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.offset_top = 10
	_toast_label.offset_bottom = 34
	add_child(_toast_label)

func _build_hint() -> void:
	_hint_label = Label.new()
	_hint_label.text = "WASD / arrows: move      1-4: choose building      Left-click: gather / place      Right-click: remove"
	_hint_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.offset_top = 36
	_hint_label.offset_bottom = 60
	_hint_label.visible = false
	add_child(_hint_label)

func _build_hud() -> void:
	_hud_label = Label.new()
	_hud_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_hud_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud_label.offset_top = -34
	_hud_label.offset_bottom = -10
	_hud_label.visible = false
	add_child(_hud_label)
	_refresh_hud()

## Connected to the local player's inventory_changed signal.
func set_inventory(wood: int, stone: int) -> void:
	_wood = wood
	_stone = stone
	_refresh_hud()

## Connected to the world's selection_changed signal.
func set_selected_building(text: String) -> void:
	_selected_text = text
	_refresh_hud()

func _refresh_hud() -> void:
	_hud_label.text = "Wood: %d   Stone: %d   Selected: %s" % [_wood, _stone, _selected_text]

## Show a message at the top. During play it fades out after a few
## seconds; on the menu it stays, so "Connection failed" can't be missed.
func show_message(message: String) -> void:
	# Stop any earlier fade, or it would hide this message too soon.
	if _toast_tween != null:
		_toast_tween.kill()
	_toast_label.text = message
	_toast_label.modulate.a = 1.0
	if _menu.visible:
		return
	_toast_tween = create_tween()
	_toast_tween.tween_interval(TOAST_SECONDS)
	_toast_tween.tween_property(_toast_label, "modulate:a", 0.0, 0.5)

func show_game_started(message: String) -> void:
	_menu.visible = false
	_hint_label.visible = true
	_hud_label.visible = true
	show_message(message)

func show_menu() -> void:
	_menu.visible = true
	_hint_label.visible = false
	_hud_label.visible = false

func _get_local_ip() -> String:
	for address in IP.get_local_addresses():
		# Skip IPv6 (contains ':') and loopback.
		if address.contains(".") and not address.begins_with("127."):
			return address
	return "127.0.0.1"
