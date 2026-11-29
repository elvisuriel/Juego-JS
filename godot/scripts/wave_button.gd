extends Control
## Botón de la Onda expansiva (pulgar derecho, junto al de disparo).
## Las burbujas de Onda que atrapas se guardan aquí (hasta MAX) y se usan
## cuando quieras. Funciona con cualquier dedo (multitáctil).

signal fired

const RADIUS := 46.0
const MAX := 3

var count := 0
var _pressed_t := 0.0
var _touch := false
var _t := 0.0


func _ready() -> void:
	size = Vector2(RADIUS, RADIUS) * 2.0
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_touch = DisplayServer.is_touchscreen_available()


func has_screen_point(p: Vector2) -> bool:
	return (p - global_position - size / 2.0).length() <= RADIUS + 10.0


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var pos := Vector2.INF
	if event is InputEventScreenTouch and event.pressed:
		pos = event.position
	elif not _touch and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		pos = event.position
	if pos != Vector2.INF and has_screen_point(pos):
		get_viewport().set_input_as_handled()
		if count > 0:
			_pressed_t = 0.15
			fired.emit()


func _process(delta: float) -> void:
	_t += delta
	_pressed_t = maxf(_pressed_t - delta, 0.0)
	queue_redraw()


func _draw() -> void:
	var c := size / 2.0
	var col: Color = PowerUp.COLORS[PowerUp.Kind.WAVE]
	var ready := count > 0
	var r := RADIUS * (0.9 if _pressed_t > 0.0 else 1.0)
	if ready:
		r += sin(_t * 5.0) * 2.0
	draw_circle(c, r, Color(0, 0.1, 0.2, 0.35))
	draw_circle(c, r - 5.0, Color(col, 0.4 if ready else 0.1))
	draw_arc(c, r, 0, TAU, 40, Color(1, 1, 1, 0.85 if ready else 0.3), 3.5, true)
	PowerUp.draw_icon(self, PowerUp.Kind.WAVE, c, 1.0, Color.WHITE if ready else Color(1, 1, 1, 0.35))
	# Cuántas hay guardadas
	var b := c + Vector2(r * 0.72, -r * 0.72)
	draw_circle(b, 14.0, col if ready else Color(0.3, 0.3, 0.35, 0.8))
	draw_circle(b, 14.0, Color(1, 1, 1, 0.9), false, 2.0)
	draw_string(ThemeDB.fallback_font, b + Vector2(-14, 7), str(count), HORIZONTAL_ALIGNMENT_CENTER, 28, 20, Color.WHITE)
