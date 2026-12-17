extends Node
# Аватарки: загрузка с сервера, кэш (память + диск), круглая маска, выбор своей картинки.
# Версия аватарки (avatar_version) приходит вместе с пользователем: изменилась версия -> качаем заново.

signal avatar_ready(user_id: String, version: int)

const CACHE_DIR := "user://avatars"
const SIZE := 256
const PRESET_COLORS := [
	"#971015", "#6750A4", "#386A9B", "#386A20", "#984061", "#805600", "#006A68", "#59616B"
]

var _textures: Dictionary = {}   # "id:версия" -> Texture2D
var _pending: Dictionary = {}    # "id:версия" -> true (уже скачивается)
var _waiters: Dictionary = {}    # "id:версия" -> Array[Callable]
var _circle_material: ShaderMaterial
var _mascot_white: Image
var _dialog: FileDialog

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(CACHE_DIR)

func _key(user_id: String, version: int) -> String:
	return "%s:%d" % [user_id, version]

# ---------- виджет ----------
func circle_material() -> ShaderMaterial:
	if _circle_material == null:
		var shader := Shader.new()
		shader.code = "shader_type canvas_item;\nvoid fragment() {\n\tvec4 c = texture(TEXTURE, UV);\n\tfloat d = distance(UV, vec2(0.5));\n\tc.a *= 1.0 - smoothstep(0.485, 0.5, d);\n\tCOLOR = c;\n}\n"
		_circle_material = ShaderMaterial.new()
		_circle_material.shader = shader
	return _circle_material

func color_for(seed_text: String) -> Color:
	var h := 0
	for i in seed_text.length():
		h = (h * 31 + seed_text.unicode_at(i)) & 0x7fffffff
	return Color.from_hsv(float(h % 360) / 360.0, 0.45, 0.62)

# Возвращает круглую аватарку size x size. Пока картинка грузится, показываются инициалы.
func make_avatar(user_id: String, display_name: String, version: int, size: float = 40.0) -> Control:
	var root := Control.new()
	root.custom_minimum_size = Vector2(size, size)
	root.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	root.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fallback := PanelContainer.new()
	fallback.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = color_for(user_id if not user_id.is_empty() else display_name)
	style.set_corner_radius_all(int(size / 2.0))
	fallback.add_theme_stylebox_override("panel", style)
	var initial := Label.new()
	var trimmed := display_name.strip_edges()
	initial.text = trimmed.substr(0, 1).to_upper() if not trimmed.is_empty() else "?"
	initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	initial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	initial.add_theme_font_size_override("font_size", int(size * 0.42))
	initial.add_theme_color_override("font_color", Color.WHITE)
	initial.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fallback.add_child(initial)
	root.add_child(fallback)
	var pic := TextureRect.new()
	pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.material = circle_material()
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pic.visible = false
	root.add_child(pic)
	if version > 0 and not user_id.is_empty():
		var tex := get_texture(user_id, version, func(): _apply(pic, user_id, version))
		if tex != null:
			pic.texture = tex
			pic.visible = true
	return root

func _apply(pic: TextureRect, user_id: String, version: int) -> void:
	if is_instance_valid(pic) and _textures.has(_key(user_id, version)):
		pic.texture = _textures[_key(user_id, version)]
		pic.visible = true

# Из кэша сразу, иначе null и (один раз) запускается загрузка; on_ready вызовется, когда картинка появится.
func get_texture(user_id: String, version: int, on_ready: Callable = Callable()) -> Texture2D:
	var key := _key(user_id, version)
	if _textures.has(key):
		return _textures[key]
	if on_ready.is_valid():
		if not _waiters.has(key):
			_waiters[key] = []
		_waiters[key].append(on_ready)
	var path := "%s/%s_%d.webp" % [CACHE_DIR, user_id, version]
	if FileAccess.file_exists(path):
		var cached := decode_bytes(FileAccess.get_file_as_bytes(path))
		if cached != null:
			_store(user_id, version, cached)
			return _textures[key]
	if not _pending.has(key):
		_pending[key] = true
		NetworkManager.api_bytes("/users/%s/avatar" % user_id, func(ok: bool, bytes: PackedByteArray, _code: int):
			_pending.erase(key)
			if not ok:
				return
			var image := decode_bytes(bytes)
			if image == null:
				return
			var file := FileAccess.open(path, FileAccess.WRITE)
			if file:
				file.store_buffer(bytes)
			_store(user_id, version, image)
		)
	return null

func _store(user_id: String, version: int, image: Image) -> void:
	var key := _key(user_id, version)
	_textures[key] = ImageTexture.create_from_image(image)
	if _waiters.has(key):
		for waiter in _waiters[key]:
			if waiter.is_valid():
				waiter.call()
		_waiters.erase(key)
	avatar_ready.emit(user_id, version)

# Сразу показать свою новую аватарку, не дожидаясь повторной загрузки с сервера
func remember_local(user_id: String, version: int, image: Image) -> void:
	_store(user_id, version, image)

# ---------- картинки ----------
func decode_bytes(bytes: PackedByteArray) -> Image:
	if bytes.size() < 12:
		return null
	var image := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	if bytes[0] == 0x89 and bytes[1] == 0x50:
		err = image.load_png_from_buffer(bytes)
	elif bytes[0] == 0xFF and bytes[1] == 0xD8:
		err = image.load_jpg_from_buffer(bytes)
	elif bytes[0] == 0x52 and bytes[1] == 0x49 and bytes[8] == 0x57:
		err = image.load_webp_from_buffer(bytes)
	if err != OK or image.is_empty():
		return null
	return image

# Квадрат по центру, 256x256
func prepare_square(source: Image) -> Image:
	var image := source.duplicate() as Image
	if image.is_compressed():
		image.decompress()
	image.convert(Image.FORMAT_RGBA8)
	var side := mini(image.get_width(), image.get_height())
	var left := (image.get_width() - side) / 2
	var top := (image.get_height() - side) / 2
	var square := image.get_region(Rect2i(left, top, side, side))
	square.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	return square

func encode_for_upload(image: Image) -> String:
	return Marshalls.raw_to_base64(image.save_webp_to_buffer(true, 0.88))

# ---------- готовые аватарки ----------
func make_preset(index: int) -> Image:
	if _mascot_white == null:
		var tex := load("res://assets/mascot/mascot_00.png") as Texture2D
		if tex != null:
			var src := tex.get_image()
			src.convert(Image.FORMAT_RGBA8)
			src.resize(176, int(176.0 * src.get_height() / float(src.get_width())), Image.INTERPOLATE_LANCZOS)
			for y in src.get_height():
				for x in src.get_width():
					var px := src.get_pixel(x, y)
					if px.a > 0.01:
						src.set_pixel(x, y, Color(1, 1, 1, px.a))
			# утолщаем тонкие линии, чтобы маскот читался на маленькой аватарке
			var thick := Image.create(src.get_width() + 4, src.get_height() + 4, false, Image.FORMAT_RGBA8)
			for offset in [Vector2i(0, 0), Vector2i(2, 0), Vector2i(4, 0), Vector2i(0, 2), Vector2i(4, 2), Vector2i(0, 4), Vector2i(2, 4), Vector2i(4, 4)]:
				thick.blend_rect(src, Rect2i(Vector2i.ZERO, src.get_size()), offset)
			_mascot_white = thick
	var color := Color(PRESET_COLORS[index % PRESET_COLORS.size()])
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	image.fill(color)
	if _mascot_white != null:
		var origin := Vector2i((SIZE - _mascot_white.get_width()) / 2, (SIZE - _mascot_white.get_height()) / 2)
		if index == 0:  # фирменный: жёлтое на красном
			var tinted := _mascot_white.duplicate() as Image
			for y in tinted.get_height():
				for x in tinted.get_width():
					var px := tinted.get_pixel(x, y)
					if px.a > 0.01:
						tinted.set_pixel(x, y, Color("#FCDD6E", px.a))
			image.blend_rect(tinted, Rect2i(Vector2i.ZERO, tinted.get_size()), origin)
		else:
			image.blend_rect(_mascot_white, Rect2i(Vector2i.ZERO, _mascot_white.get_size()), origin)
	return image

# ---------- выбор фото ----------
# cb(image: Image или null)
func pick_image(cb: Callable) -> void:
	var filters := PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Images"])
	if DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		DisplayServer.file_dialog_show("Photo", "", "", false, DisplayServer.FILE_DIALOG_MODE_OPEN_FILE, filters,
			func(status: bool, paths: PackedStringArray, _filter: int): _picked.call_deferred(status, paths, cb))
		return
	if _dialog == null:
		_dialog = FileDialog.new()
		_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_dialog.filters = filters
		_dialog.title = "Photo"
		add_child(_dialog)
	for connection in _dialog.file_selected.get_connections():
		_dialog.file_selected.disconnect(connection["callable"])
	_dialog.file_selected.connect(func(path: String): _picked(true, PackedStringArray([path]), cb))
	_dialog.popup_centered_ratio(0.85)

func _picked(status: bool, paths: PackedStringArray, cb: Callable) -> void:
	if not status or paths.is_empty():
		return
	var bytes := FileAccess.get_file_as_bytes(paths[0])
	var image := decode_bytes(bytes)
	if image == null:
		var fallback := Image.new()
		if fallback.load(paths[0]) == OK and not fallback.is_empty():
			image = fallback
	if cb.is_valid():
		cb.call(prepare_square(image) if image != null else null)
