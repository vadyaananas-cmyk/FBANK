extends Node
# Делает скриншоты экранов в /tmp/shots (нужен графический режим, не --headless).
func shot(name: String) -> void:
	await get_tree().create_timer(0.9).timeout
	get_viewport().get_texture().get_image().save_png("/tmp/shots/%s.png" % name)

func _ready() -> void:
	run.call_deferred()

func run() -> void:
	DirAccess.make_dir_recursive_absolute("/tmp/shots")
	var m: Control = load("res://scenes/main/main.tscn").instantiate()
	get_tree().root.add_child(m)
	await get_tree().create_timer(0.7).timeout
	await shot("1_splash")
	await get_tree().create_timer(2.2).timeout
	await shot("2_auth")
	m._show_invitation_registration()
	await shot("3_register")
	m._show_auth()
	await get_tree().create_timer(0.5).timeout
	m.username_input.text = "boss"
	m.password_input.text = "SuperSecret123"
	m._on_login_pressed()
	await get_tree().create_timer(2.5).timeout
	await shot("4_home")
	for r in ["transfer", "activity", "profile"]:
		m._show_page(r)
		await shot("5_" + r)
	m._show_avatar_dialog()
	await shot("6_avatar_dialog")
	get_tree().quit()
