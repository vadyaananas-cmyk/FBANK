extends Node
# Запуск: godot --headless --path client res://tests/ui_smoke.tscn   (сервер должен работать по BASE_URL из app_config.json)
# Прогоняет основные экраны и сценарии приложения и печатает результат. Строки "FAIL" = проблема.

var fails := 0

func check(name: String, cond: bool, extra: String = "") -> void:
	print(("PASS  " if cond else "FAIL  ") + name + ("  " + extra if extra != "" else ""))
	if not cond:
		fails += 1

func wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout

func _ready() -> void:
	run.call_deferred()

func run() -> void:
	var m: Control = load("res://scenes/main/main.tscn").instantiate()
	get_tree().root.add_child(m)
	# --- приветствие по времени
	var expected := {0: "Доброй ночи", 5: "Доброй ночи", 6: "Доброе утро", 9: "Доброе утро", 10: "Добрый день", 20: "Добрый день", 21: "Доброй ночи", 23: "Доброй ночи"}
	for h in expected:
		check("greeting at %02d:00" % h, m._greeting_for_hour(h) == expected[h], m._greeting_for_hour(h))
	# --- запуск: проверка API
	await wait(3.2)
	check("splash -> auth after API check", m.current_page == "auth", m.current_page)
	check("API online detected at startup", NetworkManager.online and NetworkManager.last_ping_ms >= 0, "ping=%d ms" % NetworkManager.last_ping_ms)
	check("server info has registration_mode", NetworkManager.registration_mode() in ["invite", "approval", "closed"], NetworkManager.registration_mode())
	# --- неверный вход
	m.username_input.text = "boss"
	m.password_input.text = "wrong-password"
	m._on_login_pressed()
	await wait(1.5)
	check("wrong password stays on auth", m.current_page == "auth")
	# --- вход
	m.password_input.text = "SuperSecret123"
	m._on_login_pressed()
	await wait(3.0)
	check("login -> home", m.current_page == "home", m.current_page)
	check("greeting shown with name", m.greeting_label != null and m.greeting_label.text.contains("Owner"), m.greeting_label.text if m.greeting_label else "null")
	check("users directory loaded", m.registered_users.size() > 0, str(m.registered_users.size()))
	check("people strip filled", m.people_holder != null and m.people_holder.get_child_count() > 0)
	# --- все экраны
	for r in ["accounts", "activity", "transfer", "profile", "settings", "support", "developer", "admin", "home"]:
		m._show_page(r)
		await wait(0.6)
		check("page renders: " + r, m.current_page == r and is_instance_valid(m.current_page_view))
	# --- аватарка: готовая -> сервер -> кэш
	m._upload_avatar(AvatarManager.make_preset(0))
	await wait(2.0)
	check("avatar uploaded (version>0)", m.avatar_version > 0, str(m.avatar_version))
	check("own avatar cached locally", AvatarManager._textures.has("%s:%d" % [m.current_user_id, m.avatar_version]))
	# другой клиент видит аватарку: чистим кэш и качаем с сервера
	AvatarManager._textures.clear()
	DirAccess.remove_absolute("%s/%s_%d.webp" % [AvatarManager.CACHE_DIR, m.current_user_id, m.avatar_version])
	var widget: Control = AvatarManager.make_avatar(m.current_user_id, "Owner", m.avatar_version, 48.0)
	m.add_child(widget)
	await wait(2.0)
	var pic: TextureRect = widget.get_child(1)
	check("avatar downloaded from server and shown", pic.visible and pic.texture != null)
	check("avatar written to disk cache", FileAccess.file_exists("%s/%s_%d.webp" % [AvatarManager.CACHE_DIR, m.current_user_id, m.avatar_version]))
	# --- перевод
	var target := {}
	for p in m.registered_users:
		if p.get("username", "") == "smokeuser":
			target = p
	check("found a recipient", not target.is_empty())
	# владельцу нужны баллы: начисляем 25 FB через админ-API
	NetworkManager.api(HTTPClient.METHOD_POST, "/admin/users/%s/balance" % m.current_user_id, {"amount_minor": 2500, "reason": "ui test"})
	await wait(1.0)
	m._show_page("transfer")
	await wait(0.6)
	m.selected_recipient_id = str(target.get("id", ""))
	m._rebuild_recipient_list()
	m.amount_input.text = "0,50"
	m.comment_input.text = "UI тест"
	m._submit_transfer()
	await wait(0.3)
	for c in m.get_children():
		if c is ConfirmationDialog:
			c.confirmed.emit()
	await wait(3.0)
	check("transfer done -> activity page", m.current_page == "activity", m.current_page)
	check("activity shows new transaction with counterparty", m.transaction_rows.size() > 0 and m.transaction_rows[0].get("direction", "") == "out", str(m.transaction_rows[0].get("counterparty", "")) if m.transaction_rows.size() > 0 else "none")
	# --- регистрация
	m._show_invitation_registration()
	await wait(0.5)
	check("register page renders", m.current_page == "register")
	m._show_registration_pending()
	await wait(0.4)
	check("pending page renders", m.current_page == "register")
	# --- потеря связи
	var old_url := NetworkManager.base_url
	NetworkManager.set_server_address("http://127.0.0.1:9")
	var got := {"done": false, "ok": true}
	NetworkManager.check_status(func(ok: bool, _d: Variant, _c: int):
		got["done"] = true
		got["ok"] = ok
	, 3.0)
	await wait(2.5)
	check("offline detected when server unreachable", got["done"] and not got["ok"] and not NetworkManager.online)
	NetworkManager.set_server_address(old_url)
	NetworkManager.access_token = NetworkManager.access_token  # не трогаем
	NetworkManager.check_status()
	await wait(1.5)
	check("back online after address restored", NetworkManager.online)
	# --- выход
	m._logout()
	await wait(0.8)
	check("logout -> auth", m.current_page == "auth" and NetworkManager.access_token == "")
	print("RESULT: %s (%d failed)" % ["OK" if fails == 0 else "PROBLEMS", fails])
	get_tree().quit(0 if fails == 0 else 1)
