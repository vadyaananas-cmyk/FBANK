extends Control

# FBANK by VINC — Material You client shell for Godot 4.8.
# Server-backed values are shown only after successful API responses.

const BG_LIGHT := Color("#F7F2FA")
const SURFACE_LIGHT := Color("#FFFBFE")
const SURFACE_VARIANT_LIGHT := Color("#EAE4EF")
const TEXT_LIGHT := Color("#1D1A22")
const MUTED_LIGHT := Color("#625D67")
const PRIMARY := Color("#6750A4")
const PRIMARY_CONTAINER := Color("#EADDFF")
const ERROR := Color("#B3261E")

var page_root: Control
var app_background: ColorRect
var toast_label: Label
var current_page := "splash"
var is_busy := false
var api_online := false
var account_rows: Array = []
var transaction_rows: Array = []
var selected_account_id := ""
var display_name := "Guest"
var user_role := "user"
var current_user_id := ""
var is_local_demo := false
var local_demo_balance_minor := 0
var local_demo_username := "demo"
var local_demo_display_name := "Демо-пользователь"
var current_language := "ru"
var balance_text := "— FB"
var username_input: LineEdit
var password_input: LineEdit
var recipient_input: LineEdit
var recipient_select: OptionButton
var registered_users: Array = []
var amount_input: LineEdit
var comment_input: LineEdit
var login_button: Button
var page_title: Label
var content_column: VBoxContainer
var current_page_view: Control
var current_nav_view: Control
var page_transition_tween: Tween
var toast_tween: Tween
var toast_generation: int = 0
var mascot_texture_cache: Texture2D
var mascot_frame_cache: Dictionary = {}
const MASCOT_FRAME_COUNT := 10
var current_username := ""
var avatar_version := 0
var last_username := ""
var selected_recipient_id := ""
var greeting_label: Label
var conn_holder: Control
var auth_status_holder: HBoxContainer
var people_holder: HBoxContainer
var recipient_list_box: VBoxContainer
var recipient_filter: LineEdit
var greeting_timer: Timer
var page_order := {"home": 0, "accounts": 1, "activity": 2, "transfer": 3, "profile": 4, "settings": 5, "support": 6, "developer": 7, "admin": 8}
const SWIPE_ROUTES := ["home", "accounts", "activity", "profile"]
const SWIPE_MIN_DISTANCE := 82.0
var _touch_start_position := Vector2.ZERO
var _touch_tracking := false
var _touch_last_position := Vector2.ZERO
var _touch_velocity := Vector2.ZERO
var _touch_is_vertical := false
var _touch_is_horizontal := false
var _gesture_consumed := false
var _pull_distance := 0.0
var _refresh_indicator: Label
var _pending_saved_token := ""
var _pin_entry := ""
var _pin_confirm := ""
var _pin_setup_step := 0
var _pin_message: Label
var _pin_dots: Label
var _server_dialog_open := false
var _transfer_dialog_open := false

func _input(event: InputEvent) -> void:
	# Глобальный обработчик сенсорного drag: события приходят даже при касании карточек и кнопок.
	if _server_dialog_open or _transfer_dialog_open:
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_touch_start_position = touch.position
			_touch_last_position = touch.position
			_touch_velocity = Vector2.ZERO
			_touch_tracking = true
			_touch_is_vertical = false
			_touch_is_horizontal = false
			_gesture_consumed = false
			_pull_distance = 0.0
		elif _touch_tracking:
			_touch_tracking = false
			if _touch_is_vertical:
				_finish_vertical_scroll()
			elif _touch_is_horizontal:
				_finish_page_swipe(touch.position)
			if _gesture_consumed:
				get_viewport().set_input_as_handled()
			_gesture_consumed = false
	elif event is InputEventScreenDrag and _touch_tracking:
		var drag := event as InputEventScreenDrag
		var delta := drag.position - _touch_last_position
		_touch_velocity = drag.velocity
		_touch_last_position = drag.position
		var total := drag.position - _touch_start_position
		if not _touch_is_vertical and not _touch_is_horizontal:
			if absf(total.y) > 12.0 and absf(total.y) > absf(total.x) * 1.15:
				_touch_is_vertical = true
			elif absf(total.x) > 12.0 and absf(total.x) > absf(total.y) * 1.15 and current_page in SWIPE_ROUTES:
				_touch_is_horizontal = true
				_gesture_consumed = true
		if _touch_is_horizontal and is_instance_valid(current_page_view):
			var resistance := 0.42 if (current_page == SWIPE_ROUTES[0] and total.x > 0.0) or (current_page == SWIPE_ROUTES[-1] and total.x < 0.0) else 0.78
			current_page_view.position.x = total.x * resistance
			get_viewport().set_input_as_handled()
		elif _touch_is_vertical and is_instance_valid(current_page_view) and current_page_view is ScrollContainer:
			var scroll := current_page_view as ScrollContainer
			# Pull-to-refresh срабатывает только при прокрутке в самом верху.
			# Сопротивление и высокий порог предотвращают случайное обновление.
			if delta.y > 0.0 and scroll.scroll_vertical <= 0:
				_pull_distance = minf(190.0, _pull_distance + delta.y * 0.52)
				_update_refresh_indicator()
			else:
				scroll.scroll_vertical = clampi(scroll.scroll_vertical - int(delta.y), 0, int(scroll.get_v_scroll_bar().max_value))
				if scroll.scroll_vertical > 0:
					_pull_distance = 0.0
					_update_refresh_indicator()

func _finish_vertical_scroll() -> void:
	if _pull_distance >= 118.0:
		_refresh_current_page()
	elif _pull_distance > 0.0:
		_show_refresh_indicator(false)
	elif is_instance_valid(current_page_view) and current_page_view is ScrollContainer and absf(_touch_velocity.y) > 260.0:
		var scroll := current_page_view as ScrollContainer
		var target := clampf(float(scroll.scroll_vertical) - _touch_velocity.y * 0.16, 0.0, scroll.get_v_scroll_bar().max_value)
		var momentum := create_tween()
		momentum.tween_property(scroll, "scroll_vertical", int(target), 0.38).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_pull_distance = 0.0

func _update_refresh_indicator() -> void:
	if not is_instance_valid(_refresh_indicator):
		return
	_refresh_indicator.visible = _pull_distance > 8.0
	_refresh_indicator.text = ("↻  " + _tr("Отпустите для обновления", "Release to refresh")) if _pull_distance >= 118.0 else ("↓  " + _tr("Потяните ещё", "Pull to refresh"))
	_refresh_indicator.modulate.a = minf(1.0, _pull_distance / 55.0)

func _show_refresh_indicator(show: bool) -> void:
	if is_instance_valid(_refresh_indicator):
		_refresh_indicator.visible = show

func _refresh_current_page() -> void:
	_show_refresh_indicator(true)
	if is_instance_valid(_refresh_indicator):
		_refresh_indicator.text = "⟳  " + _tr("Обновляем данные…", "Refreshing data…")
		_refresh_indicator.modulate.a = 1.0
	match current_page:
		"home", "accounts":
			if is_local_demo:
				_show_page(current_page)
				_show_refresh_indicator(false)
			else:
				_load_accounts()
		"activity":
			if is_local_demo:
				_show_page(current_page)
				_show_refresh_indicator(false)
			else:
				_load_transactions()
		"profile":
			if is_local_demo:
				_show_page(current_page)
				_show_refresh_indicator(false)
			else:
				_load_profile()
		_:
			_show_page(current_page)
			_show_refresh_indicator(false)

func _finish_page_swipe(end_position: Vector2) -> void:
	var delta := end_position - _touch_start_position
	var index := SWIPE_ROUTES.find(current_page)
	if index < 0 or not is_instance_valid(current_page_view):
		return
	var next_index := index + (1 if delta.x < 0.0 else -1)
	var should_navigate := absf(delta.x) >= 72.0 or absf(_touch_velocity.x) >= 520.0
	if should_navigate and next_index >= 0 and next_index < SWIPE_ROUTES.size():
		var direction := -1.0 if delta.x < 0.0 else 1.0
		var old_view := current_page_view
		var slide := create_tween()
		slide.tween_property(old_view, "position:x", direction * get_viewport_rect().size.x * 0.28, 0.13).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		slide.tween_callback(func():
			NavigationManager.navigate(SWIPE_ROUTES[next_index])
		)
	else:
		var snap := create_tween()
		snap.tween_property(current_page_view, "position:x", 0.0, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _ready() -> void:
	ThemeManager.apply_theme()
	NavigationManager.route_changed.connect(_on_route_changed)
	ThemeManager.theme_changed.connect(_on_theme_changed)
	NetworkManager.connection_changed.connect(_on_connection_changed)
	NetworkManager.session_expired.connect(_on_session_expired)
	_load_language()
	var cfg := ConfigFile.new()
	if cfg.load("user://fbank_settings.cfg") == OK:
		last_username = str(cfg.get_value("auth", "last_username", ""))
	greeting_timer = Timer.new()
	greeting_timer.wait_time = 30.0
	greeting_timer.timeout.connect(func():
		if is_instance_valid(greeting_label) and current_page == "home":
			greeting_label.text = "%s, %s" % [_greeting(), display_name]
	)
	add_child(greeting_timer)
	greeting_timer.start()
	_build_app_shell()
	_show_splash()

func _build_app_shell() -> void:
	_refresh_indicator = null
	for child in get_children():
		child.queue_free()
	app_background = ColorRect.new()
	app_background.color = _background_color()
	app_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	app_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(app_background)
	page_root = Control.new()
	page_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page_root.clip_contents = true
	add_child(page_root)
	toast_label = Label.new()
	toast_label.visible = false
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Toast stays in a dedicated overlay lane ABOVE the bottom navigation.
	# It must never cover the balance card or the navigation controls.
	toast_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	toast_label.offset_left = 18
	toast_label.offset_right = -18
	toast_label.offset_top = -158
	toast_label.offset_bottom = -98
	toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	toast_label.add_theme_color_override("font_color", Color.WHITE)
	toast_label.add_theme_stylebox_override("normal", _panel_style(PRIMARY, 20, 12))
	toast_label.z_index = 100
	toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(toast_label)

func _show_splash() -> void:
	current_page = "splash"
	_clear_page()
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page_root.add_child(center)
	var stack := VBoxContainer.new()
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override("separation", 12)
	center.add_child(stack)

	var mascot := TextureRect.new()
	mascot.custom_minimum_size = Vector2(250, 188)
	mascot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	mascot.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mascot.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	stack.add_child(mascot)
	_attach_mascot_animation(mascot, 0.12)
	mascot.modulate.a = 0.0
	var mascot_intro := create_tween()
	mascot_intro.tween_property(mascot, "modulate:a", 1.0, 0.55).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	var brand := TextureRect.new()
	brand.texture = BrandingManager.load_logo("fbank_wordmark")
	brand.custom_minimum_size = Vector2(250, 88)
	brand.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	brand.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	brand.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	brand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(brand)
	stack.add_child(BrandingManager.make_vinc_badge(96.0, 14))
	var progress := ProgressBar.new()
	progress.custom_minimum_size = Vector2(150, 5)
	progress.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	progress.show_percentage = false
	progress.value = 35
	stack.add_child(progress)
	var status_label := Label.new()
	status_label.text = _tr("Подключаемся к серверу…", "Connecting to the server…")
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.custom_minimum_size = Vector2(280, 0)
	status_label.add_theme_color_override("font_color", _muted_color())
	stack.add_child(status_label)
	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	actions.custom_minimum_size = Vector2(280, 0)
	actions.visible = false
	stack.add_child(actions)

	# Проверка API при каждом запуске: ждём не дольше ~8 секунд
	var state := {"done": false, "ok": false, "reason": ""}
	NetworkManager.check_status(func(ok: bool, data: Variant, _code: int):
		if not ok and data is Dictionary:
			state["reason"] = str(data.get("detail", ""))
		state["done"] = true
		state["ok"] = ok
	, 6.0)
	await get_tree().create_timer(1.45).timeout
	var waited := 0.0
	while not state["done"] and waited < 8.0 and current_page == "splash":
		await get_tree().create_timer(0.1).timeout
		waited += 0.1
	if current_page != "splash":
		return
	progress.value = 100
	if state["ok"]:
		status_label.text = "✓ " + _tr("Сервер на связи", "Server connected")
		status_label.add_theme_color_override("font_color", _ok_color())
		await get_tree().create_timer(0.4).timeout
		if current_page == "splash":
			_resume_saved_session_or_auth()
		return
	if not _pending_saved_token.is_empty() or bool(_session_config().get_value("session", "local_demo", false)):
		_resume_saved_session_or_auth()
		return
	if NetworkManager.base_url.is_empty():
		status_label.text = _tr("Адрес сервера не задан", "Server address is not set")
	else:
		var reason := _localize_text(str(state["reason"])) if not str(state["reason"]).is_empty() else _tr("Нет связи с сервером", "Cannot reach the server")
		status_label.text = "%s\n%s" % [reason, NetworkManager.server_root()]
	status_label.add_theme_color_override("font_color", _bad_color())
	var retry := _button(_tr("Повторить", "Try again"), true)
	retry.pressed.connect(_show_splash)
	actions.add_child(retry)
	var change := _button(_tr("Изменить адрес сервера", "Change server address"), false)
	change.pressed.connect(func(): _show_server_dialog())
	actions.add_child(change)
	var go_on := _button(_tr("Продолжить без связи", "Continue offline"), false)
	go_on.pressed.connect(_show_auth)
	actions.add_child(go_on)
	actions.visible = true

func _check_api() -> void:
	NetworkManager.check_status(func(ok: bool, _data: Variant, _code: int):
		if ok:
			_show_message(_tr("Сервер на связи · %d мс", "Server connected · %d ms") % NetworkManager.last_ping_ms)
		else:
			_show_message(_tr("Нет связи с сервером", "Cannot reach the server"))
		if current_page == "developer":
			_show_page("developer")
	)

func _on_status_result(_ok: bool, _data: Variant, _status: int) -> void:
	pass

func _show_auth() -> void:
	current_page = "auth"
	_clear_page()
	var scroll := _make_scroll(0.0)
	scroll.scroll_vertical = 0
	var column := _make_page_column(scroll)
	_add_spacer(column, 8)
	_add_brand_header(column)
	var language_row := HBoxContainer.new()
	language_row.alignment = BoxContainer.ALIGNMENT_CENTER
	language_row.add_theme_constant_override("separation", 10)
	column.add_child(language_row)
	var ru_button := _button("🇷🇺  Русский", current_language == "ru")
	ru_button.pressed.connect(func(): _set_language("ru"))
	language_row.add_child(ru_button)
	var en_button := _button("🇬🇧  English", current_language == "en")
	en_button.pressed.connect(func(): _set_language("en"))
	language_row.add_child(en_button)
	_add_spacer(column, 4)
	_add_heading(column, _tr("С возвращением", "Welcome back"), _tr("Войдите в свой аккаунт", "Sign in to your account"))
	var card := _card(column)
	var form := VBoxContainer.new()
	form.add_theme_constant_override("separation", 14)
	card.add_child(form)
	_add_label(form, _tr("ИМЯ ПОЛЬЗОВАТЕЛЯ", "USERNAME"), true)
	username_input = _line_edit(_tr("Ваш логин", "Your username"))
	username_input.text = last_username
	form.add_child(username_input)
	_add_label(form, _tr("ПАРОЛЬ", "PASSWORD"), true)
	password_input = _line_edit(_tr("Ваш пароль", "Your password"), true)
	password_input.text_submitted.connect(func(_value: String): _on_login_pressed())
	form.add_child(password_input)
	login_button = _button(_tr("Войти", "Sign in"), true)
	login_button.pressed.connect(_on_login_pressed)
	form.add_child(login_button)
	var mode := NetworkManager.registration_mode()
	if mode == "closed":
		_add_label(form, _tr("Регистрация закрыта. Чтобы получить аккаунт, обратитесь к администратору.", "Registration is closed. Ask an administrator for an account."), false)
	else:
		var invite := _button(_tr("У меня есть приглашение", "I have an invitation") if mode == "invite" else _tr("Регистрация", "Create account"), false)
		invite.pressed.connect(_show_invitation_registration)
		form.add_child(invite)
	var local_button := _button(_tr("Продолжить в демо-режиме", "Continue with local demo"), false)
	local_button.pressed.connect(_enter_local_demo)
	form.add_child(local_button)
	var credit := HBoxContainer.new()
	credit.alignment = BoxContainer.ALIGNMENT_CENTER
	credit.add_theme_constant_override("separation", 10)
	column.add_child(credit)
	var made_by := _add_raw_label(credit, _tr("Приложение сделано в", "App made by"), _muted_color(), 13)
	made_by.autowrap_mode = TextServer.AUTOWRAP_OFF
	made_by.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	credit.add_child(BrandingManager.make_vinc_badge(92.0, 14))
	auth_status_holder = HBoxContainer.new()
	auth_status_holder.alignment = BoxContainer.ALIGNMENT_CENTER
	auth_status_holder.add_theme_constant_override("separation", 6)
	column.add_child(auth_status_holder)
	_fill_status_pill(auth_status_holder)
	var server_row := HBoxContainer.new()
	server_row.alignment = BoxContainer.ALIGNMENT_CENTER
	server_row.add_theme_constant_override("separation", 8)
	column.add_child(server_row)
	var server_button := Button.new()
	server_button.flat = true
	server_button.text = "%s: %s" % [_tr("Сервер", "Server"), NetworkManager.server_root()]
	server_button.add_theme_font_size_override("font_size", 12)
	server_button.add_theme_color_override("font_color", _muted_color())
	server_button.add_theme_color_override("font_hover_color", _text_color())
	server_button.pressed.connect(func(): _show_server_dialog())
	server_row.add_child(server_button)
	var dev_button := Button.new()
	dev_button.flat = true
	dev_button.text = _tr("Разработчик", "Developer")
	dev_button.add_theme_font_size_override("font_size", 12)
	dev_button.add_theme_color_override("font_color", _muted_color())
	dev_button.pressed.connect(func(): _show_page("developer"))
	server_row.add_child(dev_button)
	_animate_current_page()

func _tr(ru: String, en: String = "") -> String:
	if current_language == "en" and not en.is_empty():
		return en
	return ru

func _load_language() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://fbank_settings.cfg") == OK:
		var saved := str(cfg.get_value("interface", "language", "ru"))
		current_language = "en" if saved == "en" else "ru"

func _set_language(value: String) -> void:
	current_language = "en" if value == "en" else "ru"
	var cfg := ConfigFile.new()
	cfg.set_value("interface", "language", current_language)
	cfg.save("user://fbank_settings.cfg")
	_show_auth()

func _show_invitation_registration() -> void:
	current_page = "register"
	_clear_page()
	var mode := NetworkManager.registration_mode()
	var scroll := _make_scroll(0.0)
	scroll.scroll_vertical = 0
	var column := _make_page_column(scroll)
	_add_brand_header(column)
	_add_heading(column, _tr("Регистрация", "Join the community"),
		_tr("Введите код приглашения от администратора", "Enter the invitation code from an administrator") if mode == "invite"
		else _tr("Есть код — доступ сразу. Нет кода — отправьте заявку.", "With a code you get in at once. Without one, send a request."))
	var card := _card(column)
	var form := VBoxContainer.new()
	form.add_theme_constant_override("separation", 10)
	card.add_child(form)
	var code_edit := _line_edit(_tr("Код приглашения (VINC-XXXX-XXXX-XXXX)", "Invitation code (VINC-XXXX-XXXX-XXXX)") if mode == "invite" else _tr("Код приглашения (если есть)", "Invitation code (optional)"))
	var username_edit := _line_edit(_tr("Логин (латиница, цифры, _ . -)", "Username (letters, digits, _ . -)"))
	var display_edit := _line_edit(_tr("Имя, которое увидят другие", "Name others will see"))
	var password_edit := _line_edit(_tr("Пароль (не менее 10 символов)", "Password (10+ characters)"), true)
	var confirm_edit := _line_edit(_tr("Повторите пароль", "Repeat password"), true)
	var fields: Array = [code_edit, username_edit, display_edit, password_edit, confirm_edit]
	var message_edit: LineEdit = null
	if mode == "approval":
		message_edit = _line_edit(_tr("Кто вы? (для администратора)", "Who are you? (for the administrator)"))
		fields.append(message_edit)
	for field in fields:
		form.add_child(field)
	var register_button := _button(_tr("Создать аккаунт", "Create account") if mode == "invite" else _tr("Продолжить", "Continue"), true)
	register_button.pressed.connect(func():
		var code := code_edit.text.strip_edges()
		var username := username_edit.text.strip_edges()
		var shown_name := display_edit.text.strip_edges()
		var valid_username := username.length() >= 3 and username.length() <= 32
		for i in username.length():
			if not (username[i].to_lower() in "abcdefghijklmnopqrstuvwxyz0123456789_.-"):
				valid_username = false
		if mode == "invite" and code.is_empty():
			_show_message(_tr("Введите код приглашения.", "Enter the invitation code."))
		elif not valid_username:
			_show_message(_tr("Логин: 3–32 символа, только латиница, цифры, _ . -", "Username: 3–32 characters: letters, digits, _ . -"))
		elif shown_name.is_empty():
			_show_message(_tr("Укажите имя, которое увидят другие.", "Enter a display name."))
		elif password_edit.text.length() < 10:
			_show_message(_tr("Пароль должен содержать не менее 10 символов.", "Password must be at least 10 characters."))
		elif password_edit.text != confirm_edit.text:
			_show_message(_tr("Пароли не совпадают.", "Passwords do not match."))
		else:
			register_button.disabled = true
			var payload := {"username": username, "display_name": shown_name, "password": password_edit.text}
			if not code.is_empty():
				payload["invite_code"] = code
			if message_edit != null:
				payload["message"] = message_edit.text.strip_edges()
			NetworkManager.api(HTTPClient.METHOD_POST, "/auth/register", payload, func(ok: bool, data: Variant, _status: int):
				if is_instance_valid(register_button):
					register_button.disabled = false
				if ok and data is Dictionary and str(data.get("status", "")) == "pending":
					_show_registration_pending()
				elif ok:
					last_username = username
					_show_auth()
					_show_message(_tr("Аккаунт создан! Теперь войдите.", "Account created! Please sign in."))
				else:
					_show_message(_tr("Не удалось зарегистрироваться: ", "Registration failed: ") + _api_error(data))
			)
	)
	form.add_child(register_button)
	if mode == "approval":
		_add_label(form, _tr("Заявку рассмотрит администратор. После одобрения войдите с этим же логином и паролем.", "An administrator will review your request. After approval, sign in with the same credentials."), false)
	var back := _button(_tr("Назад ко входу", "Back to sign in"), false)
	back.pressed.connect(_show_auth)
	form.add_child(back)
	_animate_current_page()

func _enter_local_demo() -> void:
	# Пустой офлайн-профиль: нулевой баланс, никаких выдуманных операций.
	is_local_demo = true
	NetworkManager.access_token = ""
	current_user_id = ""
	current_username = "demo"
	avatar_version = 0
	display_name = _tr("Демо-пользователь", "Demo user")
	user_role = "user"
	local_demo_balance_minor = 0
	balance_text = _format_minor(0)
	selected_account_id = ""
	account_rows.clear()
	transaction_rows.clear()
	registered_users.clear()
	_show_message(_tr("Открыт пустой демо-профиль. Данные сервера не изменены.", "Empty demo profile opened. Server data was not changed."))
	_show_pin_screen(true)

func _leave_local_demo() -> void:
	_clear_persisted_session()
	is_local_demo = false
	account_rows.clear()
	transaction_rows.clear()
	balance_text = "— FB"
	display_name = "Guest"
	user_role = "user"
	_show_auth()

func _on_login_pressed() -> void:
	if is_busy:
		return
	var username := username_input.text.strip_edges()
	var password := password_input.text
	if username.length() < 3 or password.is_empty():
		_show_message(_tr("Введите логин и пароль.", "Enter your username and password."))
		return
	is_busy = true
	_show_message(_tr("Подключаемся к серверу FBANK…", "Connecting to FBANK server…"))
	login_button.disabled = true
	login_button.text = _tr("Вход…", "Signing in…")
	NetworkManager.api(HTTPClient.METHOD_POST, "/auth/login", {"username": username, "password": password}, _on_login_result)

func _on_login_result(ok: bool, data: Variant, status: int) -> void:
	is_busy = false
	if login_button and is_instance_valid(login_button):
		login_button.disabled = false
		login_button.text = _tr("Войти", "Sign in")
	if ok and data is Dictionary and data.has("access_token"):
		NetworkManager.access_token = str(data.access_token)
		var user: Dictionary = data.get("user", {})
		display_name = str(user.get("display_name", user.get("username", "User")))
		user_role = str(user.get("role", "user"))
		current_user_id = str(user.get("id", ""))
		current_username = str(user.get("username", ""))
		avatar_version = int(user.get("avatar_version", 0))
		last_username = current_username
		var cfg := ConfigFile.new()
		cfg.load("user://fbank_settings.cfg")
		cfg.set_value("auth", "last_username", last_username)
		cfg.save("user://fbank_settings.cfg")
		is_local_demo = false
		_save_persisted_session()
		_show_pin_screen(true)
	elif status == 0 or status in [502, 503, 504]:
		_show_message(_api_error(data))
	else:
		_show_message(_tr("Не удалось войти (HTTP %d): %s", "Sign-in failed (HTTP %d): %s") % [status, _api_error(data)])

func _session_config() -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.load("user://fbank_session.cfg")
	return cfg

func _save_persisted_session() -> void:
	var cfg := _session_config()
	cfg.set_value("session", "token", NetworkManager.access_token)
	cfg.set_value("session", "server", NetworkManager.base_url)
	cfg.set_value("session", "username", current_username)
	cfg.set_value("session", "display_name", display_name)
	cfg.set_value("session", "user_id", current_user_id)
	cfg.set_value("session", "role", user_role)
	cfg.set_value("session", "avatar_version", avatar_version)
	cfg.set_value("session", "local_demo", is_local_demo)
	cfg.save("user://fbank_session.cfg")

func _clear_persisted_session() -> void:
	var cfg := ConfigFile.new()
	cfg.save("user://fbank_session.cfg")

func _resume_saved_session_or_auth() -> void:
	var cfg := _session_config()
	var saved_token := str(cfg.get_value("session", "token", ""))
	var saved_demo := bool(cfg.get_value("session", "local_demo", false))
	if saved_token.is_empty() and not saved_demo:
		_show_auth()
		return
	if not saved_demo and str(cfg.get_value("session", "server", "")) != NetworkManager.base_url:
		# токен выдан другим сервером — нужен новый вход
		_clear_persisted_session()
		_pending_saved_token = ""
		NetworkManager.access_token = ""
		_show_auth()
		return
	_pending_saved_token = saved_token
	current_username = str(cfg.get_value("session", "username", ""))
	display_name = str(cfg.get_value("session", "display_name", current_username))
	current_user_id = str(cfg.get_value("session", "user_id", ""))
	user_role = str(cfg.get_value("session", "role", "user"))
	avatar_version = int(cfg.get_value("session", "avatar_version", 0))
	is_local_demo = saved_demo
	_show_pin_screen(str(cfg.get_value("security", "pin_hash", "")).is_empty())

func _pin_digest(pin: String, salt: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update((salt + ":" + pin).to_utf8_buffer())
	return ctx.finish().hex_encode()

func _show_pin_screen(setup: bool) -> void:
	current_page = "pin"
	_clear_page()
	_pin_setup_step = 0
	_pin_entry = ""
	_pin_confirm = ""
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.offset_left = 22
	center.offset_right = -22
	page_root.add_child(center)
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override("separation", 13)
	center.add_child(stack)
	var avatar_wrap := CenterContainer.new()
	stack.add_child(avatar_wrap)
	avatar_wrap.add_child(AvatarManager.make_avatar(current_user_id, display_name, avatar_version, 92.0))
	var greeting := Label.new()
	greeting.text = "%s, %s" % [_greeting(), display_name]
	greeting.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	greeting.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	greeting.add_theme_font_size_override("font_size", 25)
	greeting.add_theme_color_override("font_color", _text_color())
	stack.add_child(greeting)
	_pin_message = Label.new()
	_pin_message.text = _tr("Создайте PIN-код для быстрого входа", "Create a PIN to unlock the app") if setup else _tr("Введите PIN-код", "Enter your PIN")
	_pin_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pin_message.add_theme_color_override("font_color", _muted_color())
	stack.add_child(_pin_message)
	_pin_dots = Label.new()
	_pin_dots.text = "○  ○  ○  ○  ○  ○"
	_pin_dots.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pin_dots.add_theme_font_size_override("font_size", 25)
	_pin_dots.add_theme_color_override("font_color", ThemeManager.primary)
	stack.add_child(_pin_dots)
	var keypad := GridContainer.new()
	keypad.columns = 3
	keypad.add_theme_constant_override("h_separation", 10)
	keypad.add_theme_constant_override("v_separation", 9)
	keypad.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stack.add_child(keypad)
	for digit in ["1","2","3","4","5","6","7","8","9","⌫","0","✓"]:
		var key := Button.new()
		key.text = digit
		key.custom_minimum_size = Vector2(76, 58)
		key.add_theme_font_size_override("font_size", 22)
		key.add_theme_stylebox_override("normal", _panel_style(_surface_variant_color(), 20, 8))
		key.add_theme_stylebox_override("hover", _panel_style(_accent_container_color(), 20, 8))
		key.add_theme_color_override("font_color", _text_color())
		key.pressed.connect(func():
			var tap := create_tween()
			tap.tween_property(key, "scale", Vector2(0.94, 0.94), 0.06)
			tap.tween_property(key, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			_on_pin_key(digit, setup)
		)
		keypad.add_child(key)
	var hint := Label.new()
	hint.text = _tr("PIN-код хранится на этом устройстве.", "Your PIN is stored on this device.")
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", _muted_color())
	stack.add_child(hint)
	var logout_button := Button.new()
	logout_button.text = _tr("Выйти из аккаунта", "Sign out")
	logout_button.flat = true
	logout_button.add_theme_color_override("font_color", _muted_color())
	logout_button.pressed.connect(func():
		_clear_persisted_session()
		NetworkManager.access_token = ""
		is_local_demo = false
		_reset_session_state()
		_show_auth()
	)
	stack.add_child(logout_button)
	_animate_current_page()

func _on_pin_key(key: String, setup: bool) -> void:
	if key == "⌫":
		_pin_entry = _pin_entry.left(maxi(0, _pin_entry.length() - 1))
	elif key == "✓":
		if _pin_entry.length() < 4:
			_pin_message.text = _tr("PIN должен содержать минимум 4 цифры", "PIN must contain at least 4 digits")
			return
		if setup:
			if _pin_setup_step == 0:
				_pin_confirm = _pin_entry
				_pin_entry = ""
				_pin_setup_step = 1
				_pin_message.text = _tr("Повторите PIN-код", "Confirm your PIN")
			elif _pin_entry == _pin_confirm:
				var crypto := Crypto.new()
				var salt := crypto.generate_random_bytes(16).hex_encode()
				var cfg := _session_config()
				cfg.set_value("security", "pin_salt", salt)
				cfg.set_value("security", "pin_hash", _pin_digest(_pin_entry, salt))
				cfg.save("user://fbank_session.cfg")
				_finish_pin_unlock()
				return
			else:
				_pin_entry = ""
				_pin_confirm = ""
				_pin_setup_step = 0
				_pin_message.text = _tr("PIN-коды не совпали. Начните заново.", "PINs did not match. Start again.")
		else:
			var cfg := _session_config()
			var salt := str(cfg.get_value("security", "pin_salt", ""))
			var expected := str(cfg.get_value("security", "pin_hash", ""))
			if not expected.is_empty() and _pin_digest(_pin_entry, salt) == expected:
				_finish_pin_unlock()
				return
			_pin_entry = ""
			_pin_message.text = _tr("Неверный PIN-код. Попробуйте ещё раз.", "Incorrect PIN. Try again.")
	else:
		if _pin_entry.length() < 6:
			_pin_entry += key
	_update_pin_dots()

func _update_pin_dots() -> void:
	if not is_instance_valid(_pin_dots):
		return
	var dots := ""
	for i in 6:
		dots += "● " if i < _pin_entry.length() else "○ "
	_pin_dots.text = dots.strip_edges()

func _finish_pin_unlock() -> void:
	if is_local_demo:
		_pending_saved_token = ""
		_save_persisted_session()
		NavigationManager.navigate("home")
		return
	if _pending_saved_token.is_empty():
		_pending_saved_token = NetworkManager.access_token
	NetworkManager.access_token = _pending_saved_token
	_pending_saved_token = ""
	_save_persisted_session()
	NavigationManager.navigate("home")
	_load_home_data()
	_load_profile()
	_load_registered_users()

func _on_route_changed(route: String) -> void:
	if route == "home" and NetworkManager.access_token.is_empty() and not is_local_demo:
		_show_auth()
		return
	_show_page(route)

func _show_page(route: String) -> void:
	_refresh_indicator = null
	var previous_route := current_page
	var old_view := current_page_view
	var old_nav := current_nav_view
	if not is_instance_valid(old_view):
		_clear_page()
	else:
		for child in page_root.get_children():
			if child != old_view and child != old_nav:
				child.queue_free()
	current_page = route
	var scroll := _make_scroll()
	scroll.scroll_vertical = 0
	var column := _make_page_column(scroll)
	_add_top_bar(column, route)
	match route:
		"home": _page_home(column)
		"accounts": _page_accounts(column)
		"activity": _page_activity(column)
		"transfer": _page_transfer(column)
		"profile": _page_profile(column)
		"settings": _page_settings(column)
		"support": _page_support(column)
		"developer": _page_developer(column)
		"admin": _page_admin(column)
		_: _page_home(column)
	var nav := _add_bottom_navigation_fixed(route)
	current_page_view = scroll
	current_nav_view = nav
	var direction := 1.0
	if page_order.has(previous_route) and page_order.has(route):
		direction = 1.0 if int(page_order[route]) >= int(page_order[previous_route]) else -1.0
	if is_instance_valid(old_view):
		old_view.z_index = 1
		old_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
		scroll.z_index = 2
		scroll.position.x = direction * 34.0
		scroll.modulate.a = 0.0
		if page_transition_tween and page_transition_tween.is_running():
			page_transition_tween.kill()
		page_transition_tween = create_tween().set_parallel(true)
		page_transition_tween.tween_property(old_view, "position:x", -direction * 34.0, 0.26).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		page_transition_tween.tween_property(old_view, "modulate:a", 0.0, 0.20).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		page_transition_tween.tween_property(scroll, "position:x", 0.0, 0.34).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		page_transition_tween.tween_property(scroll, "modulate:a", 1.0, 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		page_transition_tween.chain().tween_callback(func():
			if is_instance_valid(old_view):
				old_view.queue_free()
		)
	else:
		_animate_current_page()
	# Keep one navigation host mounted; only its selected destination changes.

func _animate_current_page() -> void:
	if not is_instance_valid(current_page_view):
		return
	current_page_view.modulate.a = 0.0
	current_page_view.position.y = 12.0
	var tween := create_tween().set_parallel(true)
	tween.tween_property(current_page_view, "modulate:a", 1.0, 0.30).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(current_page_view, "position:y", 0.0, 0.34).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _nav_entrance(nav: Control) -> void:
	if not is_instance_valid(nav):
		return
	nav.modulate.a = 0.0
	nav.position.y += 14.0
	var tween := create_tween().set_parallel(true)
	tween.tween_property(nav, "modulate:a", 1.0, 0.26).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(nav, "position:y", nav.position.y - 14.0, 0.30).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _page_home(column: VBoxContainer) -> void:
	_add_greeting_heading(column)
	if is_local_demo:
		_add_info_card(column, "LOCAL PREVIEW", "Sample data only · no server changes")
	var balance_surface := Color("#292630").lerp(ThemeManager.primary.darkened(0.16), 0.24) if ThemeManager.is_dark() else ThemeManager.primary.lightened(0.72)
	var balance_card := _card(column, balance_surface)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 8)
	balance_card.add_child(inner)
	_add_label(inner, "TOTAL COMMUNITY BALANCE", false, Color("#F4EEFF") if ThemeManager.is_dark() else Color("#30204F"))
	var amount := Label.new()
	amount.text = balance_text
	amount.add_theme_font_size_override("font_size", 36)
	amount.add_theme_color_override("font_color", Color("#F4EEFF") if ThemeManager.is_dark() else Color("#30204F"))
	inner.add_child(amount)
	_add_label(inner, "F-Bucks · internal points only", false, Color("#D8CBEF") if ThemeManager.is_dark() else Color("#51416B"))
	var action_row := GridContainer.new()
	action_row.columns = 2
	action_row.add_theme_constant_override("h_separation", 10)
	action_row.add_theme_constant_override("v_separation", 10)
	column.add_child(action_row)
	_add_action_tile(action_row, "send", "Transfer", "transfer")
	_add_action_tile(action_row, "account_balance_wallet", "Accounts", "accounts")
	_add_action_tile(action_row, "history", "Activity", "activity")
	_add_action_tile(action_row, "settings", "Settings", "settings")
	if not is_local_demo:
		_add_section_title(column, _tr("Люди", "People"), _tr("Перевести", "Send"), "transfer")
		var people_scroll := ScrollContainer.new()
		people_scroll.custom_minimum_size = Vector2(0, 100)
		people_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		people_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		column.add_child(people_scroll)
		people_holder = HBoxContainer.new()
		people_holder.add_theme_constant_override("separation", 10)
		people_scroll.add_child(people_holder)
		_fill_people_strip()
		_load_registered_users()
	_add_section_title(column, "Recent activity", "See all", "activity")
	if transaction_rows.is_empty():
		_add_empty_state(column, "No activity yet", "Your completed transfers will appear here after syncing.")
	else:
		for tx in transaction_rows.slice(0, mini(4, transaction_rows.size())):
			_add_transaction_row(column, tx)
	_add_label(column, "The server is the source of truth for balances and transaction history.", false)

func _page_accounts(column: VBoxContainer) -> void:
	_add_heading(column, "Your accounts", "Your FBANK cards and balances")
	if account_rows.is_empty():
		_add_empty_state(column, "No accounts loaded", "Sign in and connect to the FBANK API to load your accounts.")
	else:
		for account in account_rows:
			var card := PanelContainer.new()
			card.custom_minimum_size = Vector2(0, 190)
			var card_color := Color("#202820") if ThemeManager.is_dark() else Color("#F0C020")
			var card_style := _panel_style(card_color, 24, 18)
			card_style.set_border_width_all(1)
			card_style.border_color = Color("#D6A914") if ThemeManager.is_dark() else Color("#D8A817")
			card.add_theme_stylebox_override("panel", card_style)
			column.add_child(card)

			var content := VBoxContainer.new()
			content.add_theme_constant_override("separation", 8)
			card.add_child(content)
			var top := HBoxContainer.new()
			top.alignment = BoxContainer.ALIGNMENT_BEGIN
			content.add_child(top)
			var logo := TextureRect.new()
			logo.texture = BrandingManager.load_logo("card_logo")
			logo.custom_minimum_size = Vector2(132, 42)
			logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			logo.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
			top.add_child(logo)

			var number := Label.new()
			number.text = "FB  ·  " + str(account.get("account_number", "FBANK ACCOUNT"))
			number.add_theme_font_size_override("font_size", 13)
			number.add_theme_color_override("font_color", Color("#FFF9E8") if ThemeManager.is_dark() else Color("#463600"))
			content.add_child(number)

			var balance := Label.new()
			balance.text = _format_minor(int(account.get("balance_minor", 0)))
			balance.add_theme_font_size_override("font_size", 30)
			balance.add_theme_color_override("font_color", Color.WHITE if ThemeManager.is_dark() else Color("#211A08"))
			content.add_child(balance)

			var bottom := HBoxContainer.new()
			bottom.alignment = BoxContainer.ALIGNMENT_CENTER
			content.add_child(bottom)
			var status := Label.new()
			status.text = "●  " + str(account.get("status", "active")).capitalize()
			status.add_theme_font_size_override("font_size", 12)
			status.add_theme_color_override("font_color", Color("#BDE8C5") if ThemeManager.is_dark() else Color("#514016"))
			status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			bottom.add_child(status)
			var tag := Label.new()
			tag.text = "F-BUCKS"
			tag.add_theme_font_size_override("font_size", 11)
			tag.add_theme_color_override("font_color", Color("#E7D7A0") if ThemeManager.is_dark() else Color("#6D571B"))
			bottom.add_child(tag)

			if selected_account_id.is_empty():
				selected_account_id = str(account.get("id", ""))
	var refresh := _button("Refresh accounts", false)
	refresh.pressed.connect(_load_accounts)
	column.add_child(refresh)

func _page_activity(column: VBoxContainer) -> void:
	_add_heading(column, "Activity", "Your latest account movements")
	if transaction_rows.is_empty():
		_add_empty_state(column, "Nothing to show", "Transactions will appear here when the server returns them.")
	else:
		for tx in transaction_rows:
			_add_transaction_row(column, tx)
	var refresh := _button("Refresh activity", false)
	refresh.pressed.connect(_load_transactions)
	column.add_child(refresh)

func _page_transfer(column: VBoxContainer) -> void:
	_add_heading(column, "Send F-Bucks", "Transfer internal points to another account")
	if is_local_demo:
		_add_info_card(column, "Demo mode", "Transfers are disabled in local preview. Switch to a server session to use API transfers.")
	var card := _card(column)
	var form := VBoxContainer.new()
	form.add_theme_constant_override("separation", 12)
	card.add_child(form)
	_add_label(form, "SELECT REGISTERED USER", true)
	recipient_filter = _line_edit(_tr("Поиск по имени или логину", "Search by name or username"))
	recipient_filter.text_changed.connect(func(_text: String): _rebuild_recipient_list())
	form.add_child(recipient_filter)
	recipient_list_box = VBoxContainer.new()
	recipient_list_box.add_theme_constant_override("separation", 6)
	form.add_child(recipient_list_box)
	_rebuild_recipient_list()
	_load_registered_users()
	_add_label(form, "AMOUNT (FB)", true)
	amount_input = _line_edit("e.g. 2.50")
	form.add_child(amount_input)
	_add_label(form, "NOTE (OPTIONAL)", true)
	comment_input = _line_edit("What is this for?")
	form.add_child(comment_input)
	var send := _button("Review and send", true)
	send.pressed.connect(_submit_transfer)
	form.add_child(send)
	_add_label(column, "Transfers change internal points only. Confirm recipient details before sending. The API validates balance and recipient.", false)

func _load_registered_users() -> void:
	if is_local_demo or NetworkManager.access_token.is_empty():
		return
	NetworkManager.api(HTTPClient.METHOD_GET, "/users", null, _on_registered_users_result)

func _on_registered_users_result(ok: bool, data: Variant, _status: int) -> void:
	if not ok or not data is Array:
		return
	registered_users = []
	for item in data:
		if item is Dictionary and str(item.get("id", "")) != current_user_id:
			registered_users.append(item)
	_fill_people_strip()
	_rebuild_recipient_list()

func _submit_transfer() -> void:
	if is_local_demo:
		_show_message("Transfers are disabled in local preview. Use Developer Menu to edit demo data.")
		return
	if is_busy:
		return
	var amount_value := amount_input.text.strip_edges().replace(",", ".").to_float()
	var chosen: Dictionary = {}
	for person in registered_users:
		if str(person.get("id", "")) == selected_recipient_id:
			chosen = person
	if chosen.is_empty() or amount_value <= 0.0:
		_show_message(_tr("Выберите получателя из списка и укажите положительную сумму.", "Choose a recipient from the list and enter a positive amount."))
		return
	var payload := {"recipient_user_id": str(chosen.get("id", "")), "amount_minor": int(round(amount_value * 100.0)), "comment": comment_input.text.strip_edges()}
	_show_transfer_confirmation(payload, chosen)



func _show_transfer_confirmation(payload: Dictionary, chosen: Dictionary) -> void:
	if _transfer_dialog_open:
		return
	_transfer_dialog_open = true

	# Диалог рисуется внутри приложения и адаптируется к ширине телефона.
	var overlay := ColorRect.new()
	overlay.name = "TransferConfirmationOverlay"
	overlay.color = Color(0, 0, 0, 0.62)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.z_index = 100
	page_root.add_child(overlay)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.add_theme_constant_override("margin_left", 16)
	center.add_theme_constant_override("margin_right", 16)
	overlay.add_child(center)

	var panel := PanelContainer.new()
	var screen_width := get_viewport_rect().size.x
	panel.custom_minimum_size = Vector2(minf(maxf(screen_width - 36.0, 280.0), 440.0), 0.0)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.add_theme_stylebox_override("panel", _panel_style(_surface_color(), 24, 18))
	center.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)

	var title := Label.new()
	title.text = _tr("Подтвердите перевод F-Bucks", "Confirm F-Bucks transfer")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", _text_color())
	box.add_child(title)

	var message := Label.new()
	message.text = _tr(
		"Отправить %s пользователю %s (@%s)? Отменить перевод будет нельзя.",
		"Send %s to %s (@%s)? This transfer cannot be undone."
	) % [
		_format_minor(int(payload.amount_minor)),
		str(chosen.get("display_name", "User")),
		str(chosen.get("username", ""))
	]
	message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.add_theme_font_size_override("font_size", 16)
	message.add_theme_color_override("font_color", _muted_color())
	box.add_child(message)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	box.add_child(buttons)

	var cancel := _button(_tr("Отмена", "Cancel"), false)
	cancel.custom_minimum_size.y = 54
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(cancel)

	var confirm := _button(_tr("Подтвердить", "Confirm"), true)
	confirm.custom_minimum_size.y = 54
	confirm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(confirm)

	cancel.pressed.connect(func():
		_transfer_dialog_open = false
		overlay.queue_free()
	)
	confirm.pressed.connect(func():
		_transfer_dialog_open = false
		overlay.queue_free()
		var key := str(Time.get_unix_time_from_system()) + "-" + str(randi()) + "-FBANK"
		is_busy = true
		NetworkManager.api(HTTPClient.METHOD_POST, "/transfers", payload, _on_transfer_result, PackedStringArray(["Idempotency-Key: " + key]))
	)

func _on_transfer_result(ok: bool, data: Variant, status: int) -> void:
	is_busy = false
	if ok:
		_show_message(_tr("Перевод выполнен. Обновляем данные счёта.", "Transfer completed. Refreshing account data."))
		selected_recipient_id = ""
		_load_home_data()
		_show_page("activity")
	elif status == 0 or status in [502, 503, 504]:
		# ответа нет: перевод мог пройти, поэтому не пишем "не выполнен"
		_show_message(_tr("Нет ответа сервера. Проверьте историю, прежде чем повторять перевод.", "No server response. Check your history before sending again."))
		_load_home_data()
	else:
		_show_message(_tr("Перевод не выполнен (HTTP %d). %s", "Transfer not completed (HTTP %d). %s") % [status, _api_error(data)])

func _page_profile(column: VBoxContainer) -> void:
	_add_heading(column, "Profile", "Your community identity")
	var card := _card(column)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 10)
	card.add_child(box)
	# Аватарка: нажмите, чтобы изменить. Её видят все участники.
	var avatar_button := Button.new()
	avatar_button.flat = true
	avatar_button.custom_minimum_size = Vector2(112, 112)
	avatar_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	for state_name in ["normal", "hover", "pressed", "focus"]:
		avatar_button.add_theme_stylebox_override(state_name, _panel_style(Color.TRANSPARENT, 56, 0))
	var avatar_center := CenterContainer.new()
	avatar_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	avatar_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	avatar_button.add_child(avatar_center)
	avatar_center.add_child(AvatarManager.make_avatar(current_user_id, display_name, avatar_version, 104.0))
	var camera := PanelContainer.new()
	camera.custom_minimum_size = Vector2(34, 34)
	camera.size = Vector2(34, 34)
	camera.position = Vector2(76, 76)
	camera.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var camera_style := _panel_style(ThemeManager.primary, 17, 7)
	camera_style.set_border_width_all(2)
	camera_style.border_color = _surface_color()
	camera.add_theme_stylebox_override("panel", camera_style)
	var camera_icon := TextureRect.new()
	camera_icon.texture = _material_icon("photo_camera")
	camera_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	camera_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	camera_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	camera.add_child(camera_icon)
	avatar_button.add_child(camera)
	avatar_button.pressed.connect(_show_avatar_dialog)
	box.add_child(avatar_button)
	var profile_name := _add_raw_label(box, display_name, _text_color(), 22)
	profile_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if not current_username.is_empty():
		var handle := _add_raw_label(box, "@" + current_username, _muted_color(), 13)
		handle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_add_label(box, "ACCESS ROLE", true)
	_add_label(box, user_role.capitalize(), false)
	var hint := _add_label(box, _tr("Нажмите на аватарку, чтобы сменить её. Её увидят все участники.", "Tap the avatar to change it. Everyone in the community will see it."), false)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 12)
	if not is_local_demo:
		var name_card := _card(column)
		var name_box := VBoxContainer.new()
		name_box.add_theme_constant_override("separation", 10)
		name_card.add_child(name_box)
		_add_label(name_box, _tr("ИМЯ ДЛЯ ПОКАЗА", "DISPLAY NAME"), true)
		var name_edit := _line_edit(_tr("Ваше имя", "Your name"))
		name_edit.text = display_name
		name_box.add_child(name_edit)
		var save_name := _button(_tr("Сохранить имя", "Save name"), false)
		save_name.pressed.connect(func():
			var new_name := name_edit.text.strip_edges()
			if new_name.is_empty():
				_show_message(_tr("Имя не может быть пустым.", "The name cannot be empty."))
				return
			NetworkManager.api(HTTPClient.METHOD_PATCH, "/users/me", {"display_name": new_name}, func(ok: bool, data: Variant, _status: int):
				if ok and data is Dictionary:
					display_name = str(data.get("display_name", new_name))
					_show_message(_tr("Имя сохранено.", "Name saved."))
					_show_page("profile")
				else:
					_show_message(_api_error(data))
			)
		)
		name_box.add_child(save_name)
		var pass_card := _card(column)
		var pass_box := VBoxContainer.new()
		pass_box.add_theme_constant_override("separation", 10)
		pass_card.add_child(pass_box)
		_add_label(pass_box, _tr("СМЕНА ПАРОЛЯ", "CHANGE PASSWORD"), true)
		var old_edit := _line_edit(_tr("Текущий пароль", "Current password"), true)
		var new_edit := _line_edit(_tr("Новый пароль (не менее 10 символов)", "New password (10+ characters)"), true)
		var repeat_edit := _line_edit(_tr("Повторите новый пароль", "Repeat new password"), true)
		for field in [old_edit, new_edit, repeat_edit]:
			pass_box.add_child(field)
		var change_pass := _button(_tr("Сменить пароль", "Change password"), false)
		change_pass.pressed.connect(func():
			if new_edit.text.length() < 10:
				_show_message(_tr("Новый пароль — не менее 10 символов.", "New password must be at least 10 characters."))
			elif new_edit.text != repeat_edit.text:
				_show_message(_tr("Пароли не совпадают.", "Passwords do not match."))
			else:
				NetworkManager.api(HTTPClient.METHOD_POST, "/users/me/password", {"old_password": old_edit.text, "new_password": new_edit.text}, func(ok: bool, data: Variant, _status: int):
					if ok and data is Dictionary:
						NetworkManager.access_token = str(data.get("access_token", NetworkManager.access_token))
						_save_persisted_session()
						for field in [old_edit, new_edit, repeat_edit]:
							field.text = ""
						_show_message(_tr("Пароль изменён. На других устройствах потребуется войти заново.", "Password changed. Other devices will need to sign in again."))
					else:
						_show_message(_api_error(data))
				)
		)
		pass_box.add_child(change_pass)
	if user_role in ["administrator", "owner", "admin"] and not is_local_demo:
		var admin_url := NetworkManager.server_root() + "/admin/"
		var admin_card := _card(column)
		var admin_box := VBoxContainer.new()
		admin_box.add_theme_constant_override("separation", 8)
		admin_card.add_child(admin_box)
		_add_label(admin_box, _tr("АДМИН-ПАНЕЛЬ", "ADMIN PANEL"), true)
		_add_raw_label(admin_box, admin_url, _muted_color(), 13)
		var open_admin := _button(_tr("Открыть в браузере", "Open in browser"), true)
		open_admin.pressed.connect(func(): OS.shell_open(admin_url))
		admin_box.add_child(open_admin)
		var copy_admin := _button(_tr("Скопировать ссылку", "Copy link"), false)
		copy_admin.pressed.connect(func():
			DisplayServer.clipboard_set(admin_url)
			_show_message(_tr("Ссылка скопирована", "Link copied"))
		)
		admin_box.add_child(copy_admin)
		var quick := _button(_tr("Быстрое создание кода приглашения", "Quick invitation code"), false)
		quick.pressed.connect(func(): _show_page("admin"))
		admin_box.add_child(quick)
	var about := _card(column)
	var about_box := VBoxContainer.new()
	about_box.add_theme_constant_override("separation", 8)
	about_box.alignment = BoxContainer.ALIGNMENT_CENTER
	about.add_child(about_box)
	var made := _add_raw_label(about_box, _tr("Приложение сделано в", "App made by"), _muted_color(), 12)
	made.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	about_box.add_child(BrandingManager.make_vinc_badge(140.0, 20))
	var version := _add_raw_label(about_box, "FBANK v1.4.0", _muted_color(), 12)
	version.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var refresh := _button("Refresh profile", false)
	refresh.pressed.connect(_load_profile)
	column.add_child(refresh)
	var logout := _button("Sign out", false)
	logout.pressed.connect(_logout)
	column.add_child(logout)

func _page_settings(column: VBoxContainer) -> void:
	_add_heading(column, "Settings", "Make the app feel like yours")
	var appearance := _card(column)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	appearance.add_child(box)
	_add_label(box, "APPEARANCE", true)
	var modes := HBoxContainer.new()
	modes.add_theme_constant_override("separation", 8)
	box.add_child(modes)
	for mode in ["system", "light", "dark"]:
		var title := _tr("Авто", "Auto") if mode == "system" else (_tr("Светлая", "Light") if mode == "light" else _tr("Тёмная", "Dark"))
		var mode_button := _button(title, ThemeManager.mode == mode)
		mode_button.custom_minimum_size = Vector2(0, 44)
		mode_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mode_button.pressed.connect(func(): ThemeManager.set_mode(mode))
		modes.add_child(mode_button)
	_add_label(column, "ACCENT COLOR", true)
	var swatches := GridContainer.new()
	swatches.columns = 5
	swatches.add_theme_constant_override("h_separation", 12)
	swatches.add_theme_constant_override("v_separation", 12)
	swatches.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(swatches)
	for preset in ThemeManager.PRESETS.keys():
		var color: Color = ThemeManager.PRESETS[preset]
		var swatch := Button.new()
		swatch.text = ""
		swatch.tooltip_text = str(preset)
		swatch.custom_minimum_size = Vector2(42, 42)
		swatch.add_theme_stylebox_override("normal", _panel_style(color, 24, 0))
		swatch.add_theme_stylebox_override("hover", _panel_style(color.lightened(0.12), 24, 0))
		swatch.add_theme_stylebox_override("pressed", _panel_style(color.darkened(0.12), 24, 0))
		if ThemeManager.primary == color:
			swatch.add_theme_stylebox_override("focus", _panel_style(color.lightened(0.18), 24, 0))
		swatch.pressed.connect(func(): ThemeManager.set_preset(str(preset)))
		swatches.add_child(swatch)
		swatch.modulate.a = 0.0
		var appear := create_tween()
		appear.tween_property(swatch, "modulate:a", 1.0, 0.18).set_delay(float(swatches.get_child_count()) * 0.025)
	var identity_card := _card(column)
	var identity := VBoxContainer.new()
	identity.add_theme_constant_override("separation", 12)
	identity_card.add_child(identity)
	_add_label(identity, "BRAND IDENTITY", true)
	var fbank_logo := TextureRect.new()
	fbank_logo.texture = BrandingManager.load_logo("fbank_wordmark")
	fbank_logo.custom_minimum_size = Vector2(0, 76)
	fbank_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	fbank_logo.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	fbank_logo.modulate = Color.WHITE
	identity.add_child(fbank_logo)
	identity.add_child(BrandingManager.make_vinc_badge(150.0, 20))
	_add_label(identity, "App icon, wordmark and card mark are included as local vector assets.", false)
	var support := _button("Help and support", false)
	support.pressed.connect(func(): _show_page("support"))
	column.add_child(support)

func _page_support(column: VBoxContainer) -> void:
	_add_heading(column, "Support", "Help with your community account")
	_add_info_card(column, "Account access", "If you cannot sign in, contact your FBANK administrator. Password recovery is not available in this API build.")
	_add_info_card(column, "Transfers", "Transfers are final when accepted by the server. Check the recipient account ID carefully.")
	_add_info_card(column, "About FB", "F-Bucks are internal community points. They are not cash, deposits, or a payment instrument.")

func _page_developer(column: VBoxContainer) -> void:
	_add_heading(column, "Developer menu", "Temporary local tools and diagnostics")
	_add_info_card(column, "Session mode", "LOCAL DEMO · mock data only" if is_local_demo else "SERVER SESSION · API-backed")
	_add_info_card(column, "API endpoint", NetworkManager.base_url)
	_add_info_card(column, "Connection", (_tr("Подключено · %d мс", "Connected · %d ms") % NetworkManager.last_ping_ms) if NetworkManager.online else _tr("Нет связи", "Offline"))
	_add_info_card(column, "Client", "Godot 4.8 · FBANK by VINC")
	var ping := _button("Check API status", false)
	ping.pressed.connect(_check_api)
	column.add_child(ping)
	var server_btn := _button(_tr("Изменить адрес сервера", "Change server address"), false)
	server_btn.pressed.connect(func(): _show_server_dialog())
	column.add_child(server_btn)
	if is_local_demo:
		_add_label(column, "QUICK DEMO REPLACEMENT", true)
		_add_label(column, "Display name", true)
		var name_edit := _line_edit("Demo display name")
		name_edit.text = local_demo_display_name
		column.add_child(name_edit)
		_add_label(column, "Demo balance (FB)", true)
		var balance_edit := _line_edit("1250.00")
		balance_edit.text = "%.2f" % (float(local_demo_balance_minor) / 100.0)
		column.add_child(balance_edit)
		var apply := _button("Apply demo changes", true)
		apply.pressed.connect(func():
			var new_name := name_edit.text.strip_edges()
			var new_balance := balance_edit.text.strip_edges().to_float()
			if new_name.is_empty() or new_balance < 0.0 or new_balance > 100000000.0:
				_show_message("Enter a name and a valid non-negative demo balance.")
				return
			local_demo_display_name = new_name
			local_demo_balance_minor = int(round(new_balance * 100.0))
			display_name = local_demo_display_name
			balance_text = _format_minor(local_demo_balance_minor)
			if not account_rows.is_empty():
				account_rows[0]["balance_minor"] = local_demo_balance_minor
			_show_message("Local demo values updated.")
			_show_page("developer")
		)
		column.add_child(apply)
		var reset := _button("Reset sample data", false)
		reset.pressed.connect(func():
			local_demo_display_name = "VINC Owner"
			local_demo_balance_minor = 125000
			_enter_local_demo()
			_show_page("developer")
		)
		column.add_child(reset)
		var exit_demo := _button("Exit local demo", false)
		exit_demo.pressed.connect(_leave_local_demo)
		column.add_child(exit_demo)
	else:
		var local_start := _button("Start local demo session", true)
		local_start.pressed.connect(_enter_local_demo)
		column.add_child(local_start)
		var refresh := _button("Refresh account data", false)
		refresh.pressed.connect(_load_home_data)
		column.add_child(refresh)
	_add_info_card(column, "Safety", "Local demo values exist only in this running client. They do not alter PostgreSQL, server balances, or real accounts.")

func _page_admin(column: VBoxContainer) -> void:
	_add_heading(column, "Administration", "Restricted server information")
	if user_role not in ["admin", "administrator", "owner"]:
		_add_empty_state(column, "Administrator access required", "This section is available only to accounts with an admin or owner role.")
		return
	_add_info_card(column, _tr("Полное управление — на сайте", "Full management is on the website"), NetworkManager.server_root() + "/admin/")
	var invite_button := _button(_tr("Создать код приглашения", "Create invitation code"), true)
	invite_button.pressed.connect(func():
		NetworkManager.api(HTTPClient.METHOD_POST, "/admin/invites", {"max_uses": 1, "expires_in_days": 7}, func(ok: bool, data: Variant, _status: int):
			if ok and data is Array and not data.is_empty():
				var code := str(data[0].get("code", ""))
				DisplayServer.clipboard_set(code)
				_show_message(_tr("Код скопирован: ", "Code copied: ") + code)
			else:
				_show_message(_tr("Не удалось создать приглашение: ", "Could not create invitation: ") + _api_error(data))
		)
	)
	column.add_child(invite_button)
	_add_label(column, _tr("Код одноразовый и действует 7 дней. Передайте его человеку: в приложении — «У меня есть приглашение».", "Single-use code valid for 7 days. Give it to the person: in the app choose “I have an invitation”."), false)
	_add_heading(column, "Create user", "Create a member account directly")
	var create_card := _card(column)
	var create_form := VBoxContainer.new()
	create_form.add_theme_constant_override("separation", 10)
	create_card.add_child(create_form)
	var new_username := _line_edit("Username")
	var new_display := _line_edit("Display name")
	var new_password := _line_edit("Temporary password (10+ characters)", true)
	var new_balance := _line_edit("Starting F-Bucks (e.g. 100.00)")
	for field in [new_username, new_display, new_password, new_balance]:
		create_form.add_child(field)
	var create_button := _button("Create user and account", true)
	create_button.pressed.connect(func():
		var starting := int(round(new_balance.text.replace(",", ".").to_float() * 100.0))
		if new_username.text.strip_edges().length() < 3 or new_display.text.strip_edges().is_empty() or new_password.text.length() < 10:
			_show_message("Enter username, display name and password (10+ characters).")
			return
		NetworkManager.api(HTTPClient.METHOD_POST, "/admin/users", {"username": new_username.text.strip_edges(), "display_name": new_display.text.strip_edges(), "password": new_password.text, "initial_balance_minor": starting}, func(ok: bool, data: Variant, _status: int):
			if ok and data is Dictionary:
				_show_message("User created: %s" % str(data.get("account_number", "")))
			else:
				_show_message("Could not create user: %s" % _api_error(data))
		)
	)
	create_form.add_child(create_button)

func _load_admin_users() -> void:
	pass

func _on_admin_users_result(_ok: bool, _data: Variant, _status: int) -> void:
	pass

func _add_top_bar(column: VBoxContainer, route: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 7)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(row)
	var mascot := TextureRect.new()
	mascot.custom_minimum_size = Vector2(66, 66)
	mascot.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mascot.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	_attach_mascot_animation(mascot, 0.12)
	mascot.tooltip_text = "FBANK by VINC"
	row.add_child(mascot)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	# Вместо текста «Online» — значок облака: зелёный с пульсирующей точкой = связь с сервером есть
	conn_holder = Control.new()
	conn_holder.custom_minimum_size = Vector2(40, 40)
	row.add_child(conn_holder)
	_fill_connection_badge(conn_holder)
	var dev := _top_icon_button("build", "Developer tools")
	dev.pressed.connect(func(): _show_page("developer"))
	row.add_child(dev)
	var settings := _top_icon_button("settings", "Settings")
	settings.pressed.connect(func(): _show_page("settings"))
	row.add_child(settings)
	row.add_child(_profile_avatar_button())
	page_title = Label.new()
	page_title.text = route.capitalize()
	page_title.visible = false
	column.add_child(page_title)

func _top_icon_button(icon_name: String, hint: String, tint: Color = Color.TRANSPARENT) -> Button:
	var button := Button.new()
	button.text = ""
	button.tooltip_text = hint
	button.custom_minimum_size = Vector2(40, 40)
	button.add_theme_stylebox_override("normal", _panel_style(_accent_container_color(), 15, 4))
	button.add_theme_stylebox_override("hover", _panel_style(_surface_variant_color(), 15, 4))
	button.add_theme_stylebox_override("pressed", _panel_style(_accent_container_color().lightened(0.08), 15, 4))
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(center)
	var icon := TextureRect.new()
	icon.texture = _material_icon(icon_name)
	icon.custom_minimum_size = Vector2(23, 23)
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.modulate = tint if tint.a > 0.0 else _icon_tint()
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(icon)
	return button

func _attach_mascot_animation(target: TextureRect, interval: float = 0.12) -> void:
	target.texture = _themed_mascot_frame(0)
	var state := {"frame": 0}
	var timer := Timer.new()
	timer.wait_time = interval
	timer.one_shot = false
	timer.autostart = true
	target.add_child(timer)
	timer.timeout.connect(func():
		if not is_instance_valid(target):
			timer.stop()
			return
		state["frame"] = (int(state["frame"]) + 1) % MASCOT_FRAME_COUNT
		target.texture = _themed_mascot_frame(int(state["frame"]))
	)

func _themed_mascot_frame(frame_index: int) -> Texture2D:
	var accent_hex := ThemeManager.primary.to_html(false)
	var cache_key := "%d_%s_%s" % [frame_index, accent_hex, "dark" if ThemeManager.is_dark() else "light"]
	if mascot_frame_cache.has(cache_key):
		return mascot_frame_cache[cache_key]
	var path := "res://assets/mascot/mascot_%02d.png" % frame_index
	var frame_texture := load(path) as Texture2D
	if frame_texture == null:
		return BrandingManager.load_logo("fbank_mark")
	var source := frame_texture.get_image()
	if source == null or source.is_empty():
		return BrandingManager.load_logo("fbank_mark")
	var foreground := Color("#F3EDF7") if ThemeManager.is_dark() else Color("#29252F")
	var accent: Color = ThemeManager.primary
	for y in range(source.get_height()):
		for x in range(source.get_width()):
			var px := source.get_pixel(x, y)
			if px.a <= 0.01:
				continue
			var is_cheek := px.r > 0.45 and px.r > px.g * 1.25 and px.r > px.b * 1.2
			var tint := accent if is_cheek else foreground
			source.set_pixel(x, y, Color(tint.r, tint.g, tint.b, px.a))
	var texture := ImageTexture.create_from_image(source)
	mascot_frame_cache[cache_key] = texture
	return texture

func _add_bottom_navigation_fixed(active: String) -> Control:
	var nav_host: PanelContainer
	if is_instance_valid(current_nav_view) and current_nav_view.get_parent() == page_root:
		nav_host = current_nav_view as PanelContainer
		for child in nav_host.get_children():
			nav_host.remove_child(child)
			child.free()
	else:
		nav_host = PanelContainer.new()
		nav_host.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		nav_host.offset_left = 12
		nav_host.offset_right = -12
		nav_host.offset_top = -82
		nav_host.offset_bottom = -8
		nav_host.add_theme_stylebox_override("panel", _panel_style(_surface_color(), 28, 6))
		nav_host.z_index = 30
		nav_host.mouse_filter = Control.MOUSE_FILTER_STOP
		page_root.add_child(nav_host)
	# The host survives route changes. Refresh its surface every time so a bar
	# created in Light mode cannot remain white after switching to Dark mode.
	nav_host.add_theme_stylebox_override("panel", _panel_style(_surface_color(), 28, 6))
	nav_host.self_modulate = Color.WHITE
	nav_host.z_index = 30
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 4)
	nav.alignment = BoxContainer.ALIGNMENT_CENTER
	nav_host.add_child(nav)
	var destinations := [
		{"id":"home", "icon":"home", "label":"Home"},
		{"id":"accounts", "icon":"account_balance_wallet", "label":"Accounts"},
		{"id":"activity", "icon":"history", "label":"Activity"},
		{"id":"profile", "icon":"person", "label":"Profile"}
	]
	for item in destinations:
		var selected := active == str(item.id)
		var destination := Button.new()
		destination.text = ""
		destination.custom_minimum_size = Vector2(0, 60)
		destination.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		destination.size_flags_vertical = Control.SIZE_EXPAND_FILL
		destination.add_theme_stylebox_override("normal", _panel_style(_accent_container_color() if selected else Color.TRANSPARENT, 24, 4))
		destination.add_theme_stylebox_override("hover", _panel_style(_surface_variant_color(), 24, 4))
		destination.add_theme_stylebox_override("pressed", _panel_style(_accent_container_color(), 24, 4))
		destination.add_theme_stylebox_override("focus", _panel_style(_accent_container_color() if selected else Color.TRANSPARENT, 24, 4))
		var content_center := CenterContainer.new()
		content_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		content_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		destination.add_child(content_center)
		var content := VBoxContainer.new()
		content.alignment = BoxContainer.ALIGNMENT_CENTER
		content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		content.add_theme_constant_override("separation", 2)
		content_center.add_child(content)
		var icon_center := CenterContainer.new()
		icon_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		icon_center.custom_minimum_size.y = 27
		content.add_child(icon_center)
		var icon_view := TextureRect.new()
		icon_view.custom_minimum_size = Vector2(24, 24)
		icon_view.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		icon_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_view.texture = _material_icon(str(item.icon))
		icon_view.modulate = _icon_tint() if selected else _muted_color()
		icon_center.add_child(icon_view)
		var caption := Label.new()
		caption.text = _localize_text(str(item.label))
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		caption.add_theme_font_size_override("font_size", 10)
		caption.add_theme_color_override("font_color", _on_accent_container_color() if selected else _muted_color())
		caption.visible = selected
		caption.modulate.a = 0.0 if selected else 1.0
		content.add_child(caption)
		destination.pressed.connect(_on_navigation_pressed.bind(str(item.id), destination))
		nav.add_child(destination)
		if selected:
			destination.scale = Vector2(0.94, 0.94)
			var selected_tween := create_tween().set_parallel(true)
			selected_tween.tween_property(destination, "scale", Vector2.ONE, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			selected_tween.tween_property(caption, "modulate:a", 1.0, 0.24).set_delay(0.06).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	return nav_host

func _on_navigation_pressed(route: String, button: Button) -> void:
	if not is_instance_valid(button) or route == current_page:
		return
	var tap := create_tween()
	tap.tween_property(button, "scale", Vector2(0.94, 0.94), 0.06)
	tap.tween_property(button, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_show_page(route)

func _accent_container_color() -> Color:
	var accent: Color = ThemeManager.primary
	return Color("#3B3545").lerp(accent.darkened(0.08), 0.28) if ThemeManager.is_dark() else accent.lightened(0.72)

func _on_accent_container_color() -> Color:
	return Color("#F4EEFF") if ThemeManager.is_dark() else ThemeManager.primary

func _icon_tint() -> Color:
	return Color("#F4EEFF") if ThemeManager.is_dark() else ThemeManager.primary

func _add_brand_header(column: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(row)
	var mascot := TextureRect.new()
	mascot.custom_minimum_size = Vector2(72, 72)
	mascot.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mascot.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	_attach_mascot_animation(mascot, 0.12)
	row.add_child(mascot)
	var wordmark := TextureRect.new()
	wordmark.texture = BrandingManager.load_logo("fbank_wordmark")
	wordmark.custom_minimum_size = Vector2(190, 68)
	wordmark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	wordmark.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	wordmark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(wordmark)

func _make_scroll(bottom_reserved: float = 104.0) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.offset_left = 0
	scroll.offset_right = 0
	scroll.offset_top = 0
	scroll.offset_bottom = -bottom_reserved
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	page_root.add_child(scroll)
	_refresh_indicator = Label.new()
	_refresh_indicator.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_refresh_indicator.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_refresh_indicator.add_theme_font_size_override("font_size", 13)
	_refresh_indicator.add_theme_color_override("font_color", _text_color())
	_refresh_indicator.add_theme_stylebox_override("normal", _panel_style(_surface_color(), 18, 8))
	_refresh_indicator.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_refresh_indicator.offset_left = 48
	_refresh_indicator.offset_right = -48
	_refresh_indicator.offset_top = 8
	_refresh_indicator.offset_bottom = 42
	_refresh_indicator.z_index = 50
	_refresh_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_refresh_indicator.visible = false
	page_root.add_child(_refresh_indicator)
	return scroll

func _make_page_column(scroll: ScrollContainer) -> VBoxContainer:
	var margins := MarginContainer.new()
	margins.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margins.add_theme_constant_override("margin_left", 20)
	margins.add_theme_constant_override("margin_right", 20)
	margins.add_theme_constant_override("margin_top", 22)
	margins.add_theme_constant_override("margin_bottom", 22)
	scroll.add_child(margins)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 16)
	margins.add_child(column)
	return column

func _clear_page() -> void:
	_refresh_indicator = null
	if page_transition_tween and page_transition_tween.is_running():
		page_transition_tween.kill()
	if page_root:
		for child in page_root.get_children():
			page_root.remove_child(child)
			child.queue_free()
	current_page_view = null
	current_nav_view = null

func _card(parent: Control, color: Color = Color.TRANSPARENT) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _panel_style(color if color.a > 0.0 else _surface_color(), 26, 18))
	parent.add_child(panel)
	# VBox/Grid containers own child geometry. Animate opacity only here;
	# moving/scaling a layout-managed card caused the balance to visibly drift.
	panel.modulate.a = 0.0
	var stagger := minf(float(parent.get_child_count()) * 0.035, 0.18)
	var entrance := create_tween()
	entrance.tween_property(panel, "modulate:a", 1.0, 0.34).set_delay(stagger).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	return panel

func _add_heading(parent: VBoxContainer, title: String, subtitle: String) -> void:
	var heading := VBoxContainer.new()
	heading.add_theme_constant_override("separation", 4)
	parent.add_child(heading)
	var title_label := Label.new()
	title_label.text = _localize_text(title)
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_label.add_theme_font_size_override("font_size", 27)
	title_label.add_theme_color_override("font_color", _text_color())
	heading.add_child(title_label)
	_add_label(heading, subtitle, false)

func _add_label(parent: Control, value: String, strong: bool = false, color: Color = Color.TRANSPARENT) -> Label:
	var label := Label.new()
	label.text = _localize_text(value)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", color if color.a > 0.0 else ( _text_color() if strong else _muted_color()))
	if strong:
		label.add_theme_font_size_override("font_size", 13)
	parent.add_child(label)
	return label

func _add_section_title(parent: VBoxContainer, title: String, action: String, route: String) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := Label.new()
	label.text = _localize_text(title)
	label.add_theme_font_size_override("font_size", 20)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_color_override("font_color", _text_color())
	row.add_child(label)
	var button := Button.new()
	button.text = _localize_text(action)
	button.flat = true
	for state_name in ["normal", "hover", "pressed", "focus"]:
		button.add_theme_stylebox_override(state_name, _panel_style(Color.TRANSPARENT if state_name == "normal" else _surface_variant_color(), 14, 8))
	for color_name in ["font_color", "font_hover_color", "font_pressed_color"]:
		button.add_theme_color_override(color_name, _on_accent_container_color())
	button.pressed.connect(_show_page.bind(route))
	row.add_child(button)

func _add_empty_state(parent: VBoxContainer, title: String, detail: String) -> void:
	var panel := _card(parent)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	_add_label(box, "◇", true, PRIMARY)
	_add_label(box, title, true)
	_add_label(box, detail, false)

func _add_info_card(parent: VBoxContainer, title: String, detail: String) -> void:
	var panel := _card(parent)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)
	_add_label(box, title, true)
	_add_label(box, detail, false)

func _add_transaction_row(parent: VBoxContainer, tx: Dictionary) -> void:
	var panel := _card(parent)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	panel.add_child(row)
	var cp_value: Variant = tx.get("counterparty", null)
	var title := _tr("Перевод", "Transfer")
	var cp_id := ""
	var cp_version := 0
	if cp_value is Dictionary:
		var cp: Dictionary = cp_value
		title = str(cp.get("display_name", title))
		var raw_id: Variant = cp.get("id", null)
		cp_id = "" if raw_id == null else str(raw_id)
		cp_version = int(cp.get("avatar_version", 0))
	row.add_child(AvatarManager.make_avatar(cp_id, title, cp_version, 44.0))
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 1)
	row.add_child(info)
	var title_label := _add_raw_label(info, title, _text_color())
	title_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var comment := str(tx.get("comment", ""))
	if not comment.is_empty():
		_add_raw_label(info, comment, _muted_color(), 13)
	var meta := _format_time(str(tx.get("created_at", "")))
	var status := str(tx.get("status", "completed"))
	if status != "completed":
		meta += "  ·  " + _localize_text(status.capitalize())
	_add_raw_label(info, meta, _muted_color(), 12)
	var direction := str(tx.get("direction", ""))
	var amount := Label.new()
	var sign := "+" if direction == "in" else ("−" if direction == "out" else "")
	amount.text = sign + _format_minor(int(tx.get("amount_minor", 0)))
	amount.add_theme_font_size_override("font_size", 17)
	if direction == "in":
		amount.add_theme_color_override("font_color", _ok_color())
	elif direction == "out":
		amount.add_theme_color_override("font_color", _bad_color())
	amount.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(amount)

func _add_action_tile(parent: GridContainer, glyph: String, title: String, route: String) -> void:
	var button := Button.new()
	button.text = ""
	button.custom_minimum_size = Vector2(0, 104)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_stylebox_override("normal", _panel_style(_accent_container_color(), 24, 10))
	button.add_theme_stylebox_override("hover", _panel_style(_accent_container_color().lightened(0.07) if ThemeManager.is_dark() else _accent_container_color().darkened(0.035), 24, 10))
	button.add_theme_stylebox_override("pressed", _panel_style(_accent_container_color().darkened(0.10), 24, 10))
	button.add_theme_stylebox_override("focus", _panel_style(_accent_container_color(), 24, 10))
	button.add_theme_color_override("font_color", _on_accent_container_color())
	button.add_theme_color_override("font_hover_color", _on_accent_container_color())
	button.add_theme_color_override("font_pressed_color", _on_accent_container_color())
	var content_center := CenterContainer.new()
	content_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(content_center)
	var content := VBoxContainer.new()
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 7)
	content_center.add_child(content)
	var icon_badge := PanelContainer.new()
	icon_badge.custom_minimum_size = Vector2(38, 34)
	icon_badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon_badge.add_theme_stylebox_override("panel", _panel_style(_surface_color(), 14, 3))
	content.add_child(icon_badge)
	var icon_center := CenterContainer.new()
	icon_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	icon_center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	icon_badge.add_child(icon_center)
	var icon_view := TextureRect.new()
	icon_view.custom_minimum_size = Vector2(22, 22)
	icon_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_view.texture = _material_icon(_icon_name_for_glyph(glyph))
	icon_view.modulate = _icon_tint()
	icon_center.add_child(icon_view)
	var caption := Label.new()
	caption.text = _localize_text(title)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.add_theme_font_size_override("font_size", 13)
	caption.add_theme_color_override("font_color", _on_accent_container_color())
	content.add_child(caption)
	button.pressed.connect(_show_page.bind(route))
	parent.add_child(button)
	button.scale = Vector2(0.96, 0.96)
	button.modulate.a = 0.0
	var entrance := create_tween().set_parallel(true)
	entrance.tween_property(button, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	entrance.tween_property(button, "modulate:a", 1.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	button.pressed.connect(func():
		var tap := create_tween()
		tap.tween_property(button, "scale", Vector2(0.97, 0.97), 0.06)
		tap.tween_property(button, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	)

func _material_icon(name: String) -> Texture2D:
	var path := "res://assets/icons/material/%s.svg" % name
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null

func _icon_name_for_glyph(glyph: String) -> String:
	if glyph in ["send", "account_balance_wallet", "history", "person", "settings", "home", "account_circle"]:
		return glyph
	return "activity"

func _add_status_pill(parent: VBoxContainer) -> void:
	var holder := HBoxContainer.new()
	holder.alignment = BoxContainer.ALIGNMENT_CENTER
	parent.add_child(holder)
	_fill_status_pill(holder)

func _line_edit(placeholder: String, secret: bool = false) -> LineEdit:
	var edit := LineEdit.new()
	edit.placeholder_text = _localize_text(placeholder)
	edit.custom_minimum_size = Vector2(0, 52)
	edit.secret = secret
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.add_theme_stylebox_override("normal", _panel_style(_surface_variant_color(), 16, 12))
	edit.add_theme_stylebox_override("focus", _panel_style(_surface_color(), 16, 12))
	edit.focus_entered.connect(func():
		var focus_tween := create_tween()
		focus_tween.tween_property(edit, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.16)
	)
	return edit

func _button(title: String, primary: bool) -> Button:
	var button := Button.new()
	button.text = _localize_text(title)
	button.custom_minimum_size = Vector2(0, 50)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var accent: Color = ThemeManager.primary
	var primary_base := accent.lightened(0.22) if ThemeManager.is_dark() else accent
	var primary_text := Color("#241A32") if ThemeManager.is_dark() else Color.WHITE
	var normal_color := _accent_container_color() if primary else _surface_variant_color()
	var hover_color := normal_color.lightened(0.08) if ThemeManager.is_dark() else normal_color.darkened(0.035)
	var pressed_color := normal_color.darkened(0.10) if ThemeManager.is_dark() else normal_color.darkened(0.08)
	button.add_theme_stylebox_override("normal", _panel_style(normal_color, 22, 14))
	button.add_theme_stylebox_override("hover", _panel_style(hover_color, 22, 14))
	button.add_theme_stylebox_override("pressed", _panel_style(pressed_color, 22, 14))
	button.add_theme_stylebox_override("focus", _panel_style(normal_color, 22, 14))
	button.add_theme_color_override("font_hover_color", _on_accent_container_color() if primary else _text_color())
	button.add_theme_color_override("font_pressed_color", _on_accent_container_color() if primary else _text_color())
	button.add_theme_color_override("font_color", _on_accent_container_color() if primary else _text_color())
	button.pivot_offset = Vector2(0, 0)
	button.pressed.connect(func():
		if not is_instance_valid(button):
			return
		var tap := create_tween()
		tap.tween_property(button, "scale", Vector2(0.975, 0.975), 0.055).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tap.tween_property(button, "scale", Vector2.ONE, 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	)
	return button

func _panel_style(color: Color, radius: int = 20, margin: int = 12) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.corner_radius_top_left = radius
	style.corner_radius_top_right = radius
	style.corner_radius_bottom_left = radius
	style.corner_radius_bottom_right = radius
	style.content_margin_left = margin
	style.content_margin_right = margin
	style.content_margin_top = margin
	style.content_margin_bottom = margin
	return style

func _add_spacer(parent: Control, height: float) -> void:
	var spacer := Control.new()
	spacer.custom_minimum_size.y = height
	parent.add_child(spacer)

func _load_home_data() -> void:
	if is_local_demo:
		balance_text = _format_minor(local_demo_balance_minor)
		_show_page("home")
		return
	_load_accounts()

func _load_accounts() -> void:
	if is_local_demo:
		_show_page("accounts")
		return
	NetworkManager.api(HTTPClient.METHOD_GET, "/accounts", null, _on_accounts_result)

func _on_accounts_result(ok: bool, data: Variant, _status: int) -> void:
	if not ok:
		_show_refresh_indicator(false)
	if ok and data is Array:
		account_rows = data
		if not account_rows.is_empty():
			balance_text = _format_minor(int(account_rows[0].get("balance_minor", 0)))
			selected_account_id = str(account_rows[0].get("id", ""))
		if current_page in ["home", "accounts"]:
			_show_page(current_page)
		_show_refresh_indicator(false)
		_load_transactions()

func _load_transactions() -> void:
	if is_local_demo:
		return
	NetworkManager.api(HTTPClient.METHOD_GET, "/transactions?limit=30&offset=0", null, _on_transactions_result)

func _on_transactions_result(ok: bool, data: Variant, _status: int) -> void:
	if not ok:
		_show_refresh_indicator(false)
	if ok and data is Array:
		transaction_rows = data
		if current_page in ["home", "activity"]:
			_show_page(current_page)
		_show_refresh_indicator(false)

func _load_profile() -> void:
	if is_local_demo:
		_show_page("profile")
		return
	NetworkManager.api(HTTPClient.METHOD_GET, "/users/me", null, _on_profile_result)

func _on_profile_result(ok: bool, data: Variant, _status: int) -> void:
	if ok and data is Dictionary:
		display_name = str(data.get("display_name", display_name))
		user_role = str(data.get("role", user_role))
		current_username = str(data.get("username", current_username))
		avatar_version = int(data.get("avatar_version", avatar_version))
		_save_persisted_session()
		if current_page == "profile":
			_show_page("profile")
		_show_refresh_indicator(false)
	else:
		_show_refresh_indicator(false)
		_show_message("Could not refresh profile.")

func _logout() -> void:
	_clear_persisted_session()
	if is_local_demo:
		_leave_local_demo()
		return
	NetworkManager.api(HTTPClient.METHOD_POST, "/auth/logout")
	_reset_session_state()
	_show_auth()

func _on_theme_changed() -> void:
	if is_inside_tree():
		if is_instance_valid(app_background):
			var color_tween := create_tween()
			color_tween.tween_property(app_background, "color", _background_color(), 0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		if current_page not in ["splash", "auth"]:
			_show_page(current_page)

func _show_message(message: String) -> void:
	if not is_instance_valid(toast_label):
		return
	toast_generation += 1
	var generation := toast_generation
	if toast_tween and toast_tween.is_running():
		toast_tween.kill()
	toast_label.text = message
	toast_label.visible = true
	toast_label.modulate.a = 0.0
	toast_label.position.y += 8.0
	toast_tween = create_tween().set_parallel(true)
	toast_tween.tween_property(toast_label, "modulate:a", 1.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	toast_tween.tween_property(toast_label, "position:y", toast_label.position.y - 8.0, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await get_tree().create_timer(2.8).timeout
	if generation != toast_generation or not is_instance_valid(toast_label):
		return
	toast_tween = create_tween()
	toast_tween.tween_property(toast_label, "modulate:a", 0.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	toast_tween.tween_callback(func():
		if generation == toast_generation and is_instance_valid(toast_label):
			toast_label.visible = false
	)

func _localize_text(value: String) -> String:
	if current_language != "ru":
		return value
	var translations := {
		"Transfer internal points to another account":"Перевод внутренних баллов другому участнику",
		"Your community identity":"Ваш профиль в сообществе",
		"Make the app feel like yours":"Настройте приложение под себя",
		"Server unreachable":"Сервер недоступен. Проверьте интернет и адрес сервера.",
		"Server response timed out":"Сервер не ответил вовремя.",
		"Server address not found":"Адрес сервера не найден. Проверьте домен и интернет.",
		"HTTPS certificate error":"Ошибка HTTPS-сертификата сервера.",
		"Server is temporarily unavailable":"Сервер временно недоступен.",
		"Server address is not set":"Адрес сервера не задан.",
		"Your registration request is pending approval":"Ваша заявка на регистрацию ещё рассматривается администратором.",
		"Your registration request was rejected":"Ваша заявка на регистрацию отклонена.",
		"Account is disabled":"Аккаунт отключён администратором.",
		"Too many attempts. Try again later.":"Слишком много попыток. Подождите несколько минут.",
		"Registration is closed":"Регистрация закрыта. Обратитесь к администратору.",
		"Invitation code is required":"Нужен код приглашения.",
		"Current password is incorrect":"Текущий пароль указан неверно.",
		"Invalid or expired session":"Сессия истекла. Войдите снова.",
		"Account unavailable":"Аккаунт недоступен. Войдите снова.",
		"Use PNG, JPEG or WebP":"Подойдут форматы PNG, JPEG или WebP.",
		"Image is empty or too large (max 4 MB)":"Картинка пустая или больше 4 МБ.",
		"Unsupported or damaged image":"Не удалось прочитать картинку.",
		"Permission denied":"Недостаточно прав.",
		"LOCAL PREVIEW":"ЛОКАЛЬНОЕ ДЕМО",
		"Sample data only · no server changes":"Только тестовые данные · сервер не изменяется",
		"TOTAL COMMUNITY BALANCE":"ОБЩИЙ БАЛАНС",
		"F-Bucks · internal points only":"F-Bucks · только внутренние баллы",
		"Recent activity":"Последние операции",
		"No activity yet":"Пока нет операций",
		"Your completed transfers will appear here after syncing.":"Завершённые переводы появятся здесь после синхронизации.",
		"The server is the source of truth for balances and transaction history.":"Сервер является источником данных о балансах и истории операций.",
		"No accounts loaded":"Счета не загружены",
		"Sign in and connect to the FBANK API to load your accounts.":"Войдите и подключитесь к API FBANK, чтобы загрузить счета.",
		"Transactions will appear here when the server returns them.":"Операции появятся здесь после получения данных от сервера.",
		"Send F-Bucks":"Отправить F-Bucks",
		"Demo mode":"Демо-режим",
		"Transfers are disabled in local preview. Switch to a server session to use API transfers.":"Переводы отключены в демо-режиме. Для переводов войдите через сервер.",
		"Loading registered users…":"Загрузка пользователей…",
		"Refresh user list":"Обновить список пользователей",
		"No other registered users":"Других пользователей нет",
		"Transfers change internal points only. Confirm recipient details before sending. The API validates balance and recipient.":"Переводятся только внутренние баллы. Проверьте получателя перед отправкой. Сервер проверит баланс и получателя.",
		"Sign out":"Выйти из аккаунта",
		"Settings":"Настройки",
		"System colors":"Системные цвета",
		"Using Android system accent":"Используется акцентный цвет Android",
		"System palette bridge unavailable · default Pixel Purple fallback":"Системная палитра недоступна · используется стандартный фиолетовый",
		"Refresh system colors":"Обновить системные цвета",
		"Help and support":"Помощь и поддержка",
		"Account access":"Доступ к аккаунту",
		"If you cannot sign in, contact your FBANK administrator. Password recovery is not available in this API build.":"Если не удаётся войти, обратитесь к администратору FBANK. Восстановление пароля пока не поддерживается.",
		"Transfers":"Переводы",
		"Transfers are final when accepted by the server. Check the recipient account ID carefully.":"После подтверждения сервером перевод нельзя отменить. Внимательно проверяйте ID получателя.",
		"About FB":"О F-Bucks",
		"F-Bucks are internal community points. They are not cash, deposits, or a payment instrument.":"F-Bucks — внутренние баллы сообщества, не являющиеся деньгами или банковским вкладом.",
		"Session mode":"Режим сессии",
		"LOCAL DEMO · mock data only":"ЛОКАЛЬНОЕ ДЕМО · тестовые данные",
		"SERVER SESSION · API-backed":"СЕССИЯ СЕРВЕРА · через API",
		"API endpoint":"Адрес API",
		"Connection":"Подключение",
		"Online":"В сети",
		"Offline or not checked":"Не в сети или не проверено",
		"Client":"Клиент",
		"QUICK DEMO REPLACEMENT":"НАСТРОЙКА ДЕМО-ПРОФИЛЯ",
		"Demo display name":"Имя демо-пользователя",
		"Demo balance (FB)":"Баланс демо-профиля (FB)",
		"0.00":"0,00",
		"Enter a name and a valid non-negative demo balance.":"Введите имя и корректный неотрицательный баланс.",
		"Local demo values updated.":"Данные демо-профиля обновлены.",
		"Safety":"Безопасность",
		"Administrator access required":"Требуются права администратора",
		"This section is available only to accounts with an admin or owner role.":"Раздел доступен только администраторам и владельцам.",
		"Good day":"Добрый день",
		"Transfer completed. Refreshing account data.":"Перевод выполнен. Обновляем данные счёта.",
		"This transfer cannot be undone.":"Этот перевод нельзя отменить.",
		"Transfer not completed (HTTP %d). %s":"Перевод не выполнен (HTTP %d). %s",
		"Could not refresh profile.":"Не удалось обновить профиль.",
		"Please try again.":"Попробуйте ещё раз.",
		"Pending":"Ожидает обработки",
		"Completed":"Выполнено",
		"Failed":"Отклонено",
		"System":"Системная",
		"Light":"Светлая",
		"Dark":"Тёмная",
		"Account":"Счёт",
		"Confirm F-Bucks transfer":"Подтвердите перевод F-Bucks",
		"Send %s to %s (@%s)? This transfer cannot be undone.":"Отправить %s пользователю %s (@%s)? Отменить перевод будет нельзя.",
		"Could not create user: %s":"Не удалось создать пользователя: %s",
		"User created: %s":"Пользователь создан. Номер счёта: %s",
		"Could not create invitation: %s":"Не удалось создать приглашение: %s",
		"Invitation copied to clipboard: ":"Приглашение скопировано: ",
		"Complete all fields. Password must be at least 10 characters.":"Заполните все поля. Пароль должен содержать не менее 10 символов.",
		"Account created. You can now sign in.":"Аккаунт создан. Теперь можно войти.",
		"Registration failed: ":"Ошибка регистрации: ",
		"Choose a registered user and enter a positive amount.":"Выберите зарегистрированного пользователя и укажите положительную сумму.",
		"Could not load administrator data.":"Не удалось загрузить данные администратора.",
		"Enter username, display name and password (10+ characters).":"Укажите логин, имя и пароль (не менее 10 символов).",
		"Loaded %d user records. See API response in server logs if needed.":"Загружено записей пользователей: %d.",
		"Refresh accounts":"Обновить счета",
		"Refresh activity":"Обновить историю",
		"Refresh profile":"Обновить профиль",
		"Create user and account":"Создать пользователя и счёт",
		"Load registered users":"Загрузить список пользователей",
		"Transfer":"Перевод",
		"Accounts":"Счета",
		"Activity":"История",
		"Home":"Главная",
		"Join FBANK":"Присоединиться к FBANK",
		"Create your account using an invitation":"Создайте аккаунт по приглашению",
		"Invitation token":"Код приглашения",
		"Username":"Логин",
		"Display name":"Отображаемое имя",
		"Password (10+ characters)":"Пароль (не менее 10 символов)",
		"Create account":"Создать аккаунт",
		"Back to sign in":"Вернуться ко входу",
		"Your accounts":"Мои счета",
		"Balances and account status":"Баланс и состояние счетов",
		"FB · %s":"FB · %s",
		"Your latest account movements":"Последние движения по счёту",
		"SELECT REGISTERED USER":"ВЫБЕРИТЕ ПОЛЬЗОВАТЕЛЯ",
		"AMOUNT (FB)":"СУММА (FB)",
		"NOTE (OPTIONAL)":"КОММЕНТАРИЙ (НЕОБЯЗАТЕЛЬНО)",
		"e.g. 2.50":"Например, 2.50",
		"What is this for?":"За что перевод?",
		"Review and send":"Проверить и отправить",
		"Profile":"Профиль",
		"Your FBANK identity":"Ваш профиль FBANK",
		"DISPLAY NAME":"ОТОБРАЖАЕМОЕ ИМЯ",
		"ACCESS ROLE":"РОЛЬ ДОСТУПА",
		"Make FBANK feel like yours":"Настройте FBANK под себя",
		"APPEARANCE":"ОФОРМЛЕНИЕ",
		"COLOR PRESETS":"АКЦЕНТНЫЕ ЦВЕТА",
		"Support":"Поддержка",
		"Help with your community account":"Помощь по аккаунту",
		"Developer menu":"Меню разработчика",
		"Temporary local tools and diagnostics":"Локальные инструменты и диагностика",
		"Administration":"Администрирование",
		"Restricted server information":"Административная информация сервера",
		"Create user":"Создать пользователя",
		"Create a member account directly":"Создание аккаунта участника",
		"Temporary password (10+ characters)":"Временный пароль (не менее 10 символов)",
		"Starting F-Bucks (e.g. 100.00)":"Начальный баланс F-Bucks (например, 100.00)",
		"Generate invitation link":"Создать приглашение",
		"Invitations are single-use and expire after 7 days. Share the token securely; the invited person registers with it.":"Приглашение одноразовое и действует 7 дней. Передайте код безопасным способом — пользователь зарегистрируется по нему.",
		"Local demo values exist only in this running client. They do not alter PostgreSQL, server balances, or real accounts.":"Демо-данные хранятся только в приложении и не меняют PostgreSQL, серверные балансы или реальные аккаунты.",
		"Status: %s":"Статус: %s",
		"API connected":"API подключён",
		"API not connected":"API не подключён",
		"Good day, %s":"Добрый день, %s",
		"Here is your community account at a glance.":"Краткая информация о вашем аккаунте.",
		"Your community account at a glance":"Краткая информация о вашем аккаунте",
		"See all":"Все операции",
		"Nothing to show":"Пока ничего нет",
		"Refresh account data":"Обновить данные счёта",
		"Check API status":"Проверить состояние API",
		"Apply demo changes":"Применить изменения демо-профиля",
		"Reset sample data":"Сбросить демо-профиль",
		"Exit local demo":"Выйти из демо-режима",
		"Start local demo session":"Запустить демо-режим",
		"Invalid credentials":"Неверный логин или пароль.",
		"Insufficient balance":"Недостаточно F-Bucks на балансе.",
		"Recipient account not found":"Счёт получателя не найден.",
		"Self-transfer is not allowed":"Нельзя переводить F-Bucks самому себе.",
		"No active sender account":"У отправителя нет активного счёта.",
		"Currency mismatch":"Валюта счетов не совпадает.",
		"Username is already taken":"Это имя пользователя уже занято.",
		"Invitation is invalid, expired, or already used":"Приглашение недействительно, истекло или уже использовано.",
		"Transfers are disabled in local preview. Use Developer Menu to edit demo data.":"В демо-режиме переводы отключены.",
		"Could not load registered users.":"Не удалось загрузить список пользователей."
	}
	for english in translations:
		value = value.replace(english, translations[english])
	return value

func _api_error(data: Variant) -> String:
	if data is Dictionary:
		var detail: Variant = data.get("detail", data.get("error", ""))
		if detail is Array:
			var parts: PackedStringArray = PackedStringArray()
			for item in detail:
				if item is Dictionary:
					parts.append(str(item.get("msg", "")))
			if not parts.is_empty():
				return "; ".join(parts)
		elif not str(detail).is_empty():
			return _localize_text(str(detail))
	return _tr("Попробуйте ещё раз.", "Please try again.")

func _format_minor(value: int) -> String:
	return "%.2f FB" % (float(value) / 100.0)

func _looks_like_uuid(value: String) -> bool:
	var parts := value.split("-")
	if parts.size() != 5:
		return false
	return parts[0].length() == 8 and parts[1].length() == 4 and parts[2].length() == 4 and parts[3].length() == 4 and parts[4].length() == 12

func _background_color() -> Color:
	var accent: Color = ThemeManager.primary
	return Color("#111015").lerp(accent, 0.19) if ThemeManager.is_dark() else Color("#FFFFFF").lerp(accent, 0.075)

func _surface_color() -> Color:
	var accent: Color = ThemeManager.primary
	return Color("#211E27").lerp(accent, 0.10) if ThemeManager.is_dark() else Color("#FFFFFF").lerp(accent, 0.035)

func _surface_variant_color() -> Color:
	var accent: Color = ThemeManager.primary
	return Color("#514B59").lerp(accent, 0.12) if ThemeManager.is_dark() else Color("#F0ECF5").lerp(accent, 0.10)

func _text_color() -> Color:
	return Color("#E6E0E9") if ThemeManager.is_dark() else TEXT_LIGHT

func _muted_color() -> Color:
	return Color("#CAC4D0") if ThemeManager.is_dark() else MUTED_LIGHT

func _show_registration_pending() -> void:
	current_page = "register"
	_clear_page()
	var scroll := _make_scroll(0.0)
	var column := _make_page_column(scroll)
	_add_brand_header(column)
	_add_heading(column, _tr("Заявка отправлена", "Request sent"), _tr("Осталось дождаться решения", "Now wait for a decision"))
	_add_info_card(column, _tr("Что дальше?", "What next?"), _tr("Администратор увидит вашу заявку в админ-панели. Когда её одобрят, войдите с вашим логином и паролем.", "An administrator will see your request. Once approved, sign in with your username and password."))
	var back := _button(_tr("Назад ко входу", "Back to sign in"), true)
	back.pressed.connect(_show_auth)
	column.add_child(back)
	_animate_current_page()

func _show_server_dialog() -> void:
	if _server_dialog_open:
		return
	_server_dialog_open = true

	# Use an in-app modal instead of ConfirmationDialog: its buttons remain
	# visible on short mobile screens and are easy to reach by touch.
	var overlay := ColorRect.new()
	overlay.color = Color(0, 0, 0, 0.62)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.z_index = 80
	page_root.add_child(overlay)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(300, 0)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.add_theme_stylebox_override("panel", _panel_style(_surface_color(), 24, 18))
	center.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)

	var title := Label.new()
	title.text = _tr("Адрес сервера", "Server address")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 19)
	title.add_theme_color_override("font_color", _text_color())
	box.add_child(title)

	var hint := Label.new()
	hint.text = _tr("Например: https://fbank.example.com или http://192.168.1.50:8000", "For example: https://fbank.example.com or http://192.168.1.50:8000")
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", _muted_color())
	box.add_child(hint)

	var edit := _line_edit(_tr("Адрес сервера", "Server address"))
	edit.text = NetworkManager.server_root()
	edit.placeholder_text = "https://"
	box.add_child(edit)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	box.add_child(buttons)

	var cancel := _button(_tr("Отмена", "Cancel"), false)
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(cancel)

	var confirm := _button(_tr("Подтвердить", "Confirm"), true)
	confirm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(confirm)

	cancel.pressed.connect(func():
		_server_dialog_open = false
		overlay.queue_free()
	)
	confirm.pressed.connect(func():
		var address := edit.text.strip_edges()
		if address.is_empty():
			_show_message(_tr("Введите адрес сервера.", "Enter a server address."))
			return
		if NetworkManager.set_server_address(address):
			_server_dialog_open = false
			overlay.queue_free()
			_show_splash()
		else:
			_show_message(_tr("Неверный адрес сервера.", "Invalid server address."))
	)
	edit.text_submitted.connect(func(_value: String):
		confirm.emit_signal("pressed")
	)

func _ok_color() -> Color:
	return Color("#7BD88F") if ThemeManager.is_dark() else Color("#26734D")

func _bad_color() -> Color:
	return Color("#FFB4AB") if ThemeManager.is_dark() else ERROR

func _greeting() -> String:
	return _greeting_for_hour(int(Time.get_datetime_dict_from_system()["hour"]))

# Время берётся из локальных часов устройства.
func _greeting_for_hour(hour: int) -> String:
	if hour >= 22 or hour < 5:
		return _tr("Доброй ночи", "Good night")
	if hour < 11:
		return _tr("Доброе утро", "Good morning")
	if hour < 17:
		return _tr("Добрый день", "Good afternoon")
	return _tr("Добрый вечер", "Good evening")

func _format_time(iso: String) -> String:
	if iso.length() < 16:
		return ""
	var unix := int(Time.get_unix_time_from_datetime_string(iso.substr(0, 19)))
	var bias := int(Time.get_time_zone_from_system().get("bias", 0))
	return Time.get_datetime_string_from_unix_time(unix + bias * 60, true).substr(0, 16)

# Текст от пользователей (имена и т. п.) нельзя пропускать через _localize_text — он заменяет слова внутри строки.
func _add_raw_label(parent: Control, value: String, color: Color = Color.TRANSPARENT, font_size: int = 0) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", color if color.a > 0.0 else _text_color())
	if font_size > 0:
		label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label

func _add_greeting_heading(parent: VBoxContainer) -> void:
	var heading := VBoxContainer.new()
	heading.add_theme_constant_override("separation", 4)
	parent.add_child(heading)
	greeting_label = Label.new()
	greeting_label.text = "%s, %s" % [_greeting(), display_name]
	greeting_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	greeting_label.add_theme_font_size_override("font_size", 27)
	greeting_label.add_theme_color_override("font_color", _text_color())
	heading.add_child(greeting_label)
	_add_label(heading, _tr("Краткая информация о вашем аккаунте.", "Here is your community account at a glance."), false)

# ---------- значок связи с сервером ----------
func _fill_connection_badge(holder: Control) -> void:
	for child in holder.get_children():
		child.queue_free()
	var up := NetworkManager.online
	var tint := _ok_color() if up else _bad_color()
	var hint := _tr("Подключено к серверу", "Connected to the server") if up else _tr("Нет связи с сервером", "No connection to the server")
	var button := _top_icon_button("cloud_done" if up else "cloud_off", hint, tint)
	button.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	button.pressed.connect(_on_connection_pressed)
	holder.add_child(button)
	if up:
		var dot := Panel.new()
		dot.size = Vector2(9, 9)
		dot.position = Vector2(29, 3)
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var style := StyleBoxFlat.new()
		style.bg_color = _ok_color()
		style.set_corner_radius_all(5)
		style.border_color = _surface_color()
		style.set_border_width_all(1)
		dot.add_theme_stylebox_override("panel", style)
		holder.add_child(dot)
		var pulse := dot.create_tween().set_loops()
		pulse.tween_property(dot, "modulate:a", 0.3, 0.9).set_trans(Tween.TRANS_SINE)
		pulse.tween_property(dot, "modulate:a", 1.0, 0.9).set_trans(Tween.TRANS_SINE)

func _on_connection_pressed() -> void:
	_show_message(_tr("Проверяем связь…", "Checking the connection…"))
	NetworkManager.check_status(func(ok: bool, _data: Variant, _code: int):
		if ok:
			_show_message(_tr("Подключено к серверу · %d мс", "Connected to the server · %d ms") % NetworkManager.last_ping_ms)
		else:
			_show_message(_tr("Нет связи с сервером. Проверьте интернет и адрес сервера.", "No connection. Check your internet and the server address."))
	)

func _fill_status_pill(holder: HBoxContainer) -> void:
	for child in holder.get_children():
		child.queue_free()
	var up := NetworkManager.online
	var icon := TextureRect.new()
	icon.texture = _material_icon("cloud_done" if up else "cloud_off")
	icon.custom_minimum_size = Vector2(20, 20)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.modulate = _ok_color() if up else _bad_color()
	holder.add_child(icon)
	var label := Label.new()
	label.text = _tr("Подключено к серверу", "Connected to the server") if up else _tr("Нет связи с сервером", "No connection to the server")
	label.add_theme_color_override("font_color", _ok_color() if up else _bad_color())
	holder.add_child(label)

func _on_connection_changed(_online: bool) -> void:
	if is_instance_valid(conn_holder) and conn_holder.is_inside_tree():
		_fill_connection_badge(conn_holder)
	if is_instance_valid(auth_status_holder) and auth_status_holder.is_inside_tree():
		_fill_status_pill(auth_status_holder)

func _on_session_expired() -> void:
	if is_local_demo or NetworkManager.access_token.is_empty():
		return
	_clear_persisted_session()
	_reset_session_state()
	_show_auth()
	_show_message(_tr("Сессия истекла. Войдите снова.", "Your session expired. Please sign in again."))

func _reset_session_state() -> void:
	NetworkManager.access_token = ""
	account_rows.clear()
	transaction_rows.clear()
	registered_users.clear()
	balance_text = "— FB"
	display_name = "Guest"
	user_role = "user"
	current_user_id = ""
	current_username = ""
	avatar_version = 0
	selected_recipient_id = ""

func _fill_people_strip() -> void:
	if not is_instance_valid(people_holder):
		return
	for child in people_holder.get_children():
		child.queue_free()
	if registered_users.is_empty():
		var empty := Label.new()
		empty.text = _tr("Пока здесь только вы", "It is only you here for now")
		empty.add_theme_color_override("font_color", _muted_color())
		people_holder.add_child(empty)
		return
	for person in registered_users.slice(0, mini(24, registered_users.size())):
		var person_id := str(person.get("id", ""))
		var item := Button.new()
		item.flat = true
		item.custom_minimum_size = Vector2(72, 94)
		item.tooltip_text = str(person.get("display_name", ""))
		for state_name in ["normal", "hover", "pressed", "focus"]:
			item.add_theme_stylebox_override(state_name, _panel_style(Color.TRANSPARENT if state_name == "normal" else _surface_variant_color(), 18, 4))
		var box := VBoxContainer.new()
		box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		box.alignment = BoxContainer.ALIGNMENT_CENTER
		box.add_theme_constant_override("separation", 5)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		item.add_child(box)
		box.add_child(AvatarManager.make_avatar(person_id, str(person.get("display_name", "?")), int(person.get("avatar_version", 0)), 54.0))
		var name_label := Label.new()
		name_label.text = str(person.get("display_name", person.get("username", "")))
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_label.custom_minimum_size = Vector2(66, 0)
		name_label.add_theme_font_size_override("font_size", 12)
		name_label.add_theme_color_override("font_color", _text_color())
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(name_label)
		item.pressed.connect(func():
			selected_recipient_id = person_id
			_show_page("transfer")
		)
		people_holder.add_child(item)

func _rebuild_recipient_list() -> void:
	if not is_instance_valid(recipient_list_box):
		return
	for child in recipient_list_box.get_children():
		child.queue_free()
	var term := ""
	if is_instance_valid(recipient_filter):
		term = recipient_filter.text.strip_edges().to_lower()
	var matches: Array = []
	for person in registered_users:
		var haystack := (str(person.get("display_name", "")) + " " + str(person.get("username", ""))).to_lower()
		if term.is_empty() or haystack.contains(term):
			matches.append(person)
	if matches.is_empty():
		var empty := Label.new()
		empty.text = _tr("Никого не найдено", "Nobody found") if not registered_users.is_empty() else _tr("Других пользователей пока нет", "No other registered users")
		empty.add_theme_color_override("font_color", _muted_color())
		recipient_list_box.add_child(empty)
		return
	# Выбранный получатель всегда показывается первым
	matches.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("id", "")) == selected_recipient_id and str(b.get("id", "")) != selected_recipient_id)
	for person in matches.slice(0, mini(6, matches.size())):
		recipient_list_box.add_child(_recipient_row(person))
	if matches.size() > 6:
		var more := Label.new()
		more.text = _tr("Показано 6 из %d — уточните поиск", "Showing 6 of %d — refine the search") % matches.size()
		more.add_theme_font_size_override("font_size", 12)
		more.add_theme_color_override("font_color", _muted_color())
		recipient_list_box.add_child(more)

func _recipient_row(person: Dictionary) -> Control:
	var person_id := str(person.get("id", ""))
	var selected := person_id == selected_recipient_id
	var button := Button.new()
	button.custom_minimum_size = Vector2(0, 62)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var normal := _accent_container_color() if selected else _surface_variant_color()
	button.add_theme_stylebox_override("normal", _panel_style(normal, 18, 8))
	button.add_theme_stylebox_override("hover", _panel_style(normal.lightened(0.05), 18, 8))
	button.add_theme_stylebox_override("pressed", _panel_style(normal.darkened(0.08), 18, 8))
	button.add_theme_stylebox_override("focus", _panel_style(normal, 18, 8))
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.alignment = BoxContainer.ALIGNMENT_BEGIN
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(row)
	row.add_child(AvatarManager.make_avatar(person_id, str(person.get("display_name", "?")), int(person.get("avatar_version", 0)), 42.0))
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	info.add_theme_constant_override("separation", 0)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(info)
	var name_label := _add_raw_label(info, str(person.get("display_name", "User")), _on_accent_container_color() if selected else _text_color())
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sub_label := _add_raw_label(info, "@" + str(person.get("username", "")), _muted_color(), 12)
	sub_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if selected:
		var check := Label.new()
		check.text = "✓"
		check.add_theme_font_size_override("font_size", 22)
		check.add_theme_color_override("font_color", _on_accent_container_color())
		check.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(check)
	button.pressed.connect(func():
		selected_recipient_id = person_id
		_rebuild_recipient_list()
	)
	return button

func _show_avatar_dialog() -> void:
	if is_local_demo or NetworkManager.access_token.is_empty():
		_show_message(_tr("Аватарки доступны после входа на сервер.", "Avatars are available after signing in to the server."))
		return
	var dialog := AcceptDialog.new()
	dialog.title = _tr("Аватарка", "Avatar")
	dialog.ok_button_text = _tr("Закрыть", "Close")
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(340, 0)
	box.add_theme_constant_override("separation", 12)
	dialog.add_child(box)
	var pick := _button(_tr("Выбрать фото из галереи", "Choose a photo"), true)
	pick.pressed.connect(func():
		AvatarManager.pick_image(func(image: Image):
			if image == null:
				_show_message(_tr("Не удалось прочитать картинку. Подойдут PNG, JPEG и WebP.", "Could not read the image. Use PNG, JPEG or WebP."))
			else:
				_upload_avatar(image)
				dialog.hide()
		)
	)
	box.add_child(pick)
	var presets_label := Label.new()
	presets_label.text = _tr("Или выберите готовую:", "Or pick a ready-made one:")
	box.add_child(presets_label)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	box.add_child(grid)
	for i in AvatarManager.PRESET_COLORS.size():
		var preset_image := AvatarManager.make_preset(i)
		var preset := Button.new()
		preset.flat = true
		preset.custom_minimum_size = Vector2(70, 70)
		var preview := TextureRect.new()
		preview.texture = ImageTexture.create_from_image(preset_image)
		preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		preview.material = AvatarManager.circle_material()
		preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
		preset.add_child(preview)
		preset.pressed.connect(func():
			_upload_avatar(preset_image)
			dialog.hide()
		)
		grid.add_child(preset)
	if avatar_version > 0:
		var remove := _button(_tr("Убрать аватарку", "Remove avatar"), false)
		remove.pressed.connect(func():
			NetworkManager.api(HTTPClient.METHOD_DELETE, "/users/me/avatar", null, func(ok: bool, data: Variant, _status: int):
				if ok:
					avatar_version = 0
					_show_message(_tr("Аватарка удалена.", "Avatar removed."))
					_show_page(current_page)
				else:
					_show_message(_api_error(data))
			)
			dialog.hide()
		)
		box.add_child(remove)
	dialog.confirmed.connect(func(): dialog.queue_free())
	dialog.canceled.connect(func(): dialog.queue_free())
	dialog.visibility_changed.connect(func():
		if not dialog.visible and is_instance_valid(dialog):
			dialog.queue_free()
	)
	add_child(dialog)
	dialog.popup_centered()

func _upload_avatar(image: Image) -> void:
	_show_message(_tr("Загружаем аватарку…", "Uploading avatar…"))
	NetworkManager.api(HTTPClient.METHOD_PUT, "/users/me/avatar", {"image_base64": AvatarManager.encode_for_upload(image)}, func(ok: bool, data: Variant, _status: int):
		if ok and data is Dictionary:
			avatar_version = int(data.get("avatar_version", avatar_version + 1))
			AvatarManager.remember_local(current_user_id, avatar_version, image)
			_show_message(_tr("Аватарка обновлена — её видят все участники.", "Avatar updated — everyone can see it."))
			if current_page in ["profile", "home", "settings"]:
				_show_page(current_page)
		else:
			_show_message(_tr("Не удалось загрузить: ", "Upload failed: ") + _api_error(data))
	)

func _profile_avatar_button() -> Button:
	var button := Button.new()
	button.flat = true
	button.tooltip_text = _tr("Профиль", "Profile")
	button.custom_minimum_size = Vector2(40, 40)
	for state_name in ["normal", "hover", "pressed", "focus"]:
		button.add_theme_stylebox_override(state_name, _panel_style(Color.TRANSPARENT, 20, 0))
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(center)
	center.add_child(AvatarManager.make_avatar(current_user_id, display_name, avatar_version, 38.0))
	button.pressed.connect(func(): _show_page("profile"))
	return button
