extends Node

signal theme_changed

const DEFAULT_ACCENT := Color("#6750A4")
const PRESETS := {
	"Pixel Purple": Color("#6750A4"),
	"Ocean Blue": Color("#386A9B"),
	"Mint Green": Color("#386A20"),
	"Rose": Color("#984061"),
	"Graphite": Color("#59616B"),
	"Amber": Color("#805600"),
	"Lavender": Color("#65558F"),
	"Teal": Color("#006A68"),
	"Monochrome": Color("#5F5F5F")
}

var mode := "system"
var primary := DEFAULT_ACCENT
var system_dark := false
var using_system_accent := false

const SETTINGS_PATH := "user://fbank_appearance.cfg"

func _ready() -> void:
	_load_saved_settings()
	if mode == "system":
		_refresh_system_palette()
	apply_theme()

func _load_saved_settings() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK:
		return
	var saved_mode := str(config.get_value("appearance", "mode", "system"))
	if saved_mode in ["light", "dark", "system"]:
		mode = saved_mode
	var saved_accent: Variant = config.get_value("appearance", "accent", "#" + DEFAULT_ACCENT.to_html(false))
	var parsed := _to_color(saved_accent)
	if parsed != Color.TRANSPARENT:
		primary = parsed
		using_system_accent = false

func _save_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("appearance", "mode", mode)
	config.set_value("appearance", "accent", "#" + primary.to_html(false))
	config.save(SETTINGS_PATH)

func _refresh_system_palette() -> void:
	using_system_accent = false
	system_dark = false
	# Optional Android native plugin bridge. If installed, it should expose:
	# get_accent_color() -> Color or "#RRGGBB", is_dark_mode() -> bool.
	if Engine.has_singleton("FBANKSystemTheme"):
		var bridge: Object = Engine.get_singleton("FBANKSystemTheme")
		if bridge.has_method("get_accent_color"):
			var accent_value: Variant = bridge.call("get_accent_color")
			var parsed := _to_color(accent_value)
			if parsed != Color.TRANSPARENT:
				primary = parsed
				using_system_accent = true
		if bridge.has_method("is_dark_mode"):
			system_dark = bool(bridge.call("is_dark_mode"))

func _to_color(value: Variant) -> Color:
	if value is Color:
		return value
	if value is String:
		var candidate := Color.from_string(value, Color.TRANSPARENT)
		return candidate
	return Color.TRANSPARENT

func set_preset(name: String) -> void:
	if PRESETS.has(name):
		primary = PRESETS[name]
		using_system_accent = false
		_save_settings()
		apply_theme()

func use_system_colors() -> void:
	_refresh_system_palette()
	apply_theme()

func set_mode(value: String) -> void:
	if value in ["light", "dark", "system"]:
		mode = value
		if mode == "system":
			_refresh_system_palette()
		_save_settings()
		apply_theme()

func is_dark() -> bool:
	return system_dark if mode == "system" else mode == "dark"

func apply_theme() -> void:
	var dark := is_dark()
	var fg := Color("#E6E0E9") if dark else Color("#1C1B1F")
	var bg := Color("#141218") if dark else Color("#F7F2FA")
	var theme := Theme.new()
	theme.set_color("font_color", "Label", fg)
	theme.set_color("font_color", "Button", fg)
	theme.set_color("font_hover_color", "Button", fg)
	theme.set_color("font_pressed_color", "Button", fg)
	theme.set_color("font_color", "LineEdit", fg)
	theme.set_color("font_placeholder_color", "LineEdit", fg.lerp(bg, 0.48))
	theme.set_color("font_color", "TextEdit", fg)
	theme.set_color("default_color", "RichTextLabel", fg)
	theme.set_color("font_color", "OptionButton", fg)
	theme.set_color("font_hover_color", "OptionButton", fg)
	theme.set_color("font_color", "CheckBox", fg)
	theme.set_color("font_color", "CheckButton", fg)
	theme.set_stylebox("panel", "Panel", _flat(bg))
	theme.set_stylebox("normal", "LineEdit", _flat(bg.lerp(primary, 0.035)))
	theme.set_stylebox("focus", "LineEdit", _flat(bg))
	# Button surfaces are styled by the screen using the active accent and theme.
	# Avoid forcing every button (including secondary actions) to a dark accent fill.
	# Окна-диалоги (подтверждение перевода, аватарка, адрес сервера): фон и текст по теме приложения
	var dialog_bg := Color("#2B2833") if dark else Color("#FFFFFF")
	var dialog_style := StyleBoxFlat.new()
	dialog_style.bg_color = Color("#3B3545")  # шапка окна
	dialog_style.corner_radius_top_left = 22
	dialog_style.corner_radius_top_right = 22
	dialog_style.expand_margin_top = 40.0
	theme.set_stylebox("embedded_border", "Window", dialog_style)
	theme.set_stylebox("embedded_unfocused_border", "Window", dialog_style)
	var body_style := StyleBoxFlat.new()
	body_style.bg_color = dialog_bg
	body_style.content_margin_left = 6
	body_style.content_margin_right = 6
	body_style.content_margin_top = 6
	body_style.content_margin_bottom = 6
	theme.set_stylebox("panel", "AcceptDialog", body_style)
	theme.set_stylebox("panel", "ConfirmationDialog", body_style)
	theme.set_color("title_color", "Window", Color.WHITE)
	theme.set_constant("title_height", "Window", 40)
	theme.set_constant("title_outline_size", "Window", 0)
	theme.default_font_size = 16
	get_tree().root.theme = theme
	theme_changed.emit()

func _flat(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.corner_radius_top_left = 18
	style.corner_radius_top_right = 18
	style.corner_radius_bottom_left = 18
	style.corner_radius_bottom_right = 18
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	return style
