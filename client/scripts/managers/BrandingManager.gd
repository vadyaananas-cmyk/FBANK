extends Node

# Фирменные материалы. vinc_logo_user.png — логотип VINC с прозрачным фоном.
const VINC_RED := Color("#971015")
const PATHS := {
	"fbank_mark": "res://assets/branding/fbank_mark.svg",
	"fbank_wordmark": "res://assets/branding/fbank_wordmark_user.png",
	"fbank": "res://assets/branding/fbank_wordmark_user.png",
	"vinc": "res://assets/branding/vinc_logo_user.png",
	"card": "res://assets/branding/card_logo.svg",
	"card_logo": "res://assets/branding/card_logo.png",
	"app_icon": "res://assets/branding/app_icon.svg"
}

func load_logo(key: String) -> Texture2D:
	if not PATHS.has(key):
		return null
	var path: String = PATHS[key]
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null

func make_placeholder(key: String) -> Control:
	var logo := TextureRect.new()
	logo.texture = load_logo(key)
	logo.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if logo.texture == null:
		var label := Label.new()
		label.text = "VINC" if key == "vinc" else "FBANK"
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		return label
	return logo

# Жёлтый логотип VINC на фирменной красной плашке — одинаково читается в светлой и тёмной теме.
func make_vinc_badge(logo_width: float = 120.0, radius: int = 18) -> PanelContainer:
	var badge := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = VINC_RED
	style.set_corner_radius_all(radius)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 11
	style.content_margin_bottom = 11
	badge.add_theme_stylebox_override("panel", style)
	badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var texture := load_logo("vinc")
	var logo := TextureRect.new()
	logo.texture = texture
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var aspect := 0.554
	if texture != null and texture.get_width() > 0:
		aspect = float(texture.get_height()) / float(texture.get_width())
	logo.custom_minimum_size = Vector2(logo_width, logo_width * aspect)
	badge.add_child(logo)
	return badge
