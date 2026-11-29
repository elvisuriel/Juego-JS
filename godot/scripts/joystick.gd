extends Control
## Cruceta fija en la esquina de abajo a la izquierda, para el pulgar
## izquierdo: así los dedos quedan en el borde y no tapan el juego.
## Se ve como una cruz, pero acepta cualquier dirección (también diagonales).
## Multitáctil: sigue un solo dedo por su índice, así el otro pulgar dispara.
## vector: dirección (largo 1, o 0 si no se toca), en ejes de la pantalla.

const ARM := 72.0                     # largo de cada brazo de la cruz desde el centro
const WIDTH := 54.0                   # ancho de los brazos
const GRAB := 150.0                   # radio en el que el dedo la agarra (más grande que la cruz)
const DEAD := 12.0                    # px en el centro que no mueven
const CENTER := Vector2(150, 488)     # centro en la pantalla (1136 x 640)

var vector := Vector2.ZERO
var _index := -1
var _mouse := false
var _touch_ok := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(GRAB, GRAB) * 2.0
	position = CENTER - size / 2.0
	_touch_ok = DisplayServer.is_touchscreen_available()


func is_active() -> bool:
	return _index != -1 or _mouse


func has_screen_point(p: Vector2) -> bool:
	return p.distance_to(CENTER) <= GRAB


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		if event.pressed and _index == -1 and has_screen_point(event.position):
			_index = event.index
			_move(event.position)
			get_viewport().set_input_as_handled()
		elif not event.pressed and event.index == _index:
			_release()
	elif event is InputEventScreenDrag and event.index == _index:
		_move(event.position)
		get_viewport().set_input_as_handled()
	elif not _touch_ok and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		# En PC también se puede usar con el mouse
		if event.pressed and has_screen_point(event.position):
			_mouse = true
			_move(event.position)
			get_viewport().set_input_as_handled()
		elif not event.pressed and _mouse:
			_release()
	elif _mouse and event is InputEventMouseMotion:
		_move(event.position)


func _notification(what: int) -> void:
	# Si la app pierde el foco se suelta (si no, quedaría nadando solo)
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_VISIBILITY_CHANGED:
		_release()


func _release() -> void:
	_index = -1
	_mouse = false
	vector = Vector2.ZERO
	queue_redraw()


func _move(p: Vector2) -> void:
	var d := p - CENTER
	vector = d.normalized() if d.length() > DEAD else Vector2.ZERO
	queue_redraw()


func _draw() -> void:
	var c := size / 2.0
	var active := is_active()
	var base := Color(0, 0.1, 0.2, 0.4 if active else 0.3)
	var face := Color(1, 1, 1, 0.22 if active else 0.16)
	var edge := Color(1, 1, 1, 0.75 if active else 0.5)
	# Fondo redondo suave para que se vea sobre cualquier región
	draw_circle(c, ARM + 26.0, Color(0, 0.08, 0.16, 0.18))
	# La cruz
	var h := Rect2(c - Vector2(ARM, WIDTH / 2.0), Vector2(ARM * 2.0, WIDTH))
	var v := Rect2(c - Vector2(WIDTH / 2.0, ARM), Vector2(WIDTH, ARM * 2.0))
	draw_rect(h, base)
	draw_rect(v, base)
	draw_rect(h.grow(-3), face)
	draw_rect(v.grow(-3), face)
	# Brazo(s) presionado(s): se iluminan (dos a la vez en diagonal)
	for i in 4:
		var dir := Vector2.from_angle(i * PI / 2.0)
		var on := vector != Vector2.ZERO and vector.dot(dir) > 0.38
		var arm_center := c + dir * (ARM * 0.6)
		var arm_size := Vector2(ARM * 0.8, WIDTH - 6.0) if i % 2 == 0 else Vector2(WIDTH - 6.0, ARM * 0.8)
		if on:
			draw_rect(Rect2(arm_center - arm_size / 2.0, arm_size), Color(1, 0.88, 0.4, 0.55))
		# Flechita
		var tip := c + dir * (ARM - 10.0)
		var side := dir.orthogonal() * 10.0
		draw_colored_polygon(PackedVector2Array([tip, tip - dir * 14.0 + side, tip - dir * 14.0 - side]), Color(1, 1, 1, 0.95 if on else 0.6))
	# Borde
	var pts := PackedVector2Array([
		c + Vector2(-WIDTH / 2, -ARM), c + Vector2(WIDTH / 2, -ARM), c + Vector2(WIDTH / 2, -WIDTH / 2),
		c + Vector2(ARM, -WIDTH / 2), c + Vector2(ARM, WIDTH / 2), c + Vector2(WIDTH / 2, WIDTH / 2),
		c + Vector2(WIDTH / 2, ARM), c + Vector2(-WIDTH / 2, ARM), c + Vector2(-WIDTH / 2, WIDTH / 2),
		c + Vector2(-ARM, WIDTH / 2), c + Vector2(-ARM, -WIDTH / 2), c + Vector2(-WIDTH / 2, -WIDTH / 2),
		c + Vector2(-WIDTH / 2, -ARM)])
	draw_polyline(pts, edge, 2.5, true)
	draw_circle(c, 9.0, Color(1, 1, 1, 0.3))
