extends Node
signal route_changed(route: String)
var current_route := "home"
func navigate(route: String) -> void:
    current_route = route
    route_changed.emit(route)
