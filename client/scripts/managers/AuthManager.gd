extends Node
# Данные текущей сессии. Сами запросы входа выполняет главный экран (main.gd).

signal auth_changed(signed_in: bool)

var user: Dictionary = {}

func start_session(token: String, user_data: Dictionary) -> void:
	NetworkManager.access_token = token
	user = user_data
	auth_changed.emit(true)

func logout() -> void:
	if not NetworkManager.access_token.is_empty():
		NetworkManager.api(HTTPClient.METHOD_POST, "/auth/logout")
	NetworkManager.access_token = ""
	user = {}
	auth_changed.emit(false)
