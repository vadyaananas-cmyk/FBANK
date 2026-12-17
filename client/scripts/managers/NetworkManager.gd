extends Node
# Сетевой слой FBANK.
# Каждый запрос получает СВОЙ HTTPRequest и свой callback, поэтому параллельные запросы
# (например, баланс + история + аватарки) больше не мешают друг другу.

signal connection_changed(online: bool)
signal session_expired

const SERVER_CFG_PATH := "user://fbank_server.cfg"
const HEARTBEAT_SECONDS := 20.0
const API_PREFIX := "/v1"

# BASE_URL — корень сервера без /v1, например https://fbank.example.com
# Задаётся в res://config/app_config.json или в самом приложении.
var base_url := ""
var access_token := ""
var online := false          # последний известный результат проверки связи
var checked := false         # проверка связи уже выполнялась хотя бы раз
var last_ping_ms := -1
var server_info: Dictionary = {}
var timeout_seconds := 15.0

var _heartbeat: Timer
var _check_running := false

func _ready() -> void:
	var file := FileAccess.open("res://config/app_config.json", FileAccess.READ)
	if file:
		var cfg: Variant = JSON.parse_string(file.get_as_text())
		if cfg is Dictionary:
			base_url = _normalize(str(cfg.get("BASE_URL", "")))
			timeout_seconds = float(cfg.get("request_timeout_seconds", timeout_seconds))
	# Адрес, введённый в самом приложении, важнее адреса из config — так не нужно пересобирать APK
	var saved := ConfigFile.new()
	if saved.load(SERVER_CFG_PATH) == OK:
		var url := _normalize(str(saved.get_value("server", "user_base_url", "")))
		if url.is_empty():
			# Адрес от старой версии. Локальный мог записать автопоиск, поэтому берём только внешний.
			url = _normalize(str(saved.get_value("server", "base_url", "")))
			if _is_local(url):
				url = ""
		if not url.is_empty():
			base_url = url
	_heartbeat = Timer.new()
	_heartbeat.wait_time = HEARTBEAT_SECONDS
	_heartbeat.one_shot = false
	_heartbeat.autostart = true
	_heartbeat.timeout.connect(func(): check_status())
	add_child(_heartbeat)
	call_deferred("_initial_connection_check")

# ---------- адрес сервера ----------
# Принимает "host", "host:port", "https://host/path", с /v1 или без. Пустая строка = адрес неверный.
func _normalize(raw: String) -> String:
	var url := raw.strip_edges()
	if url.is_empty() or url.contains(" "):
		return ""
	var scheme := ""
	var sep := url.find("://")
	if sep >= 0:
		scheme = url.substr(0, sep).to_lower()
		url = url.substr(sep + 3)
		if scheme != "http" and scheme != "https":
			return ""
	url = url.rstrip("/").trim_suffix(API_PREFIX).rstrip("/")
	if url.is_empty() or url.begins_with("/") or url.begins_with(":") or url.contains("?") or url.contains("#"):
		return ""
	if scheme.is_empty():
		# без схемы: домашняя сеть — http, всё остальное — https
		scheme = "http" if _is_local(url) else "https"
	return scheme + "://" + url

func _is_local(url: String) -> bool:
	var host := url.get_slice("://", 1) if url.contains("://") else url
	host = host.get_slice("/", 0).get_slice(":", 0).to_lower()
	if host == "localhost" or host.ends_with(".local"):
		return true
	if not host.is_valid_ip_address():
		return false
	if host.begins_with("127.") or host.begins_with("10.") or host.begins_with("192.168."):
		return true
	var second := int(host.get_slice(".", 1))
	return host.begins_with("172.") and second >= 16 and second <= 31

func set_server_address(raw: String) -> bool:
	var url := _normalize(raw)
	if url.is_empty():
		return false
	if url != base_url:
		access_token = "" # токен одного сервера не должен уходить на другой
	base_url = url
	var cfg := ConfigFile.new()
	cfg.set_value("server", "user_base_url", base_url)
	cfg.save(SERVER_CFG_PATH)
	online = false
	checked = false
	server_info = {}
	return true

func server_root() -> String:
	return base_url

func api_url(path: String) -> String:
	return base_url + API_PREFIX + path

func registration_mode() -> String:
	return str(server_info.get("registration_mode", "invite"))



func _initial_connection_check() -> void:
	check_status()

# ---------- запросы ----------
func api(method: int, path: String, payload: Variant = null, cb: Callable = Callable(),
		extra_headers: PackedStringArray = PackedStringArray(), timeout: float = -1.0) -> void:
	var http := HTTPRequest.new()
	http.timeout = timeout if timeout > 0.0 else timeout_seconds
	add_child(http)
	var headers := PackedStringArray(["Content-Type: application/json"])
	if not access_token.is_empty():
		headers.append("Authorization: Bearer " + access_token)
	for header in extra_headers:
		headers.append(header)
	var body := "" if payload == null else JSON.stringify(payload)
	http.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, raw: PackedByteArray):
		http.queue_free()
		var parsed: Variant = null
		if raw.size() > 0:
			parsed = JSON.parse_string(raw.get_string_from_utf8())
		_finish(result, code, parsed, cb)
	)
	if base_url.is_empty():
		http.queue_free()
		if cb.is_valid():
			cb.call(false, {"detail": "Server address is not set"}, 0)
		return
	var err := http.request(api_url(path), headers, method, body)
	if err != OK:
		http.queue_free()
		_finish(HTTPRequest.RESULT_CANT_CONNECT, 0, null, cb)

# Для картинок: колбэк получает (ok: bool, bytes: PackedByteArray, code: int)
func api_bytes(path: String, cb: Callable) -> void:
	var http := HTTPRequest.new()
	http.timeout = timeout_seconds
	add_child(http)
	var headers := PackedStringArray()
	if not access_token.is_empty():
		headers.append("Authorization: Bearer " + access_token)
	http.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, raw: PackedByteArray):
		http.queue_free()
		if result == HTTPRequest.RESULT_SUCCESS and code not in [502, 503, 504]:
			_set_online(true)
		if cb.is_valid():
			cb.call(result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300, raw, code)
	)
	if base_url.is_empty() or http.request(api_url(path), headers, HTTPClient.METHOD_GET) != OK:
		http.queue_free()
		if cb.is_valid():
			cb.call(false, PackedByteArray(), 0)

func _finish(result: int, code: int, parsed: Variant, cb: Callable) -> void:
	if result != HTTPRequest.RESULT_SUCCESS:
		# Ответа от сервера нет вообще: нет интернета, неверный адрес, сервер выключен
		_set_online(false)
		if cb.is_valid():
			cb.call(false, {"detail": _transport_message(result), "transport_error": result}, 0)
		return
	if code in [502, 503, 504]:
		# прокси отвечает, а сам API за ним лежит
		_set_online(false)
		if cb.is_valid():
			cb.call(false, {"detail": "Server is temporarily unavailable"}, code)
		return
	_set_online(true) # пришёл любой HTTP-ответ — значит, сервер на связи
	if code == 401 and not access_token.is_empty():
		session_expired.emit()
	if cb.is_valid():
		cb.call(code >= 200 and code < 300, parsed, code)

func _transport_message(result: int) -> String:
	match result:
		HTTPRequest.RESULT_TIMEOUT:
			return "Server response timed out"
		HTTPRequest.RESULT_CANT_RESOLVE:
			return "Server address not found"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "HTTPS certificate error"
	return "Server unreachable"

func _set_online(value: bool) -> void:
	var changed := (value != online) or not checked
	online = value
	checked = true
	AppManager.is_online = value
	if changed:
		connection_changed.emit(value)

# ---------- проверка связи ----------
# cb(ok: bool, data: Variant, code: int). Вызывается при запуске приложения и затем каждые 20 секунд.
func check_status(cb: Callable = Callable(), timeout: float = 6.0) -> void:
	if _check_running and not cb.is_valid():
		return
	_check_running = true
	var started := Time.get_ticks_msec()
	api(HTTPClient.METHOD_GET, "/system/status", null, func(ok: bool, data: Variant, code: int):
		_check_running = false
		var good: bool = ok and data is Dictionary and str(data.get("status", "")) == "online"
		if good:
			server_info = data
			last_ping_ms = Time.get_ticks_msec() - started
		_set_online(good)
		if cb.is_valid():
			cb.call(good, data, code)
	, PackedStringArray(), timeout)
