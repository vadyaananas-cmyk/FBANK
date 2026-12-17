extends Node
const APP_NAME := "FBANK"
const COMPANY_NAME := "VINC"
var last_sync_unix := 0
var is_online := false
func mark_synced() -> void:
    last_sync_unix = int(Time.get_unix_time_from_system())
