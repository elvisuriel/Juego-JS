extends Control
## Diálogo de la historia: Marina, la tortuga sabia, habla abajo en la
## pantalla. Las letras salen poco a poco; tocar completa la frase o pasa
## a la siguiente. Al terminar emite `finished` y se borra sola.

signal finished

const SIZE := Vector2(1136, 640)
const CHARS_PER_SEC := 45.0
const TURTLE_MESH := "res://assets/models/turtle.res"
const TURTLE_TEX := "res://assets/models/turtle.png"

var lines: Array = []
var speaker := Game.SAGE_NAME

var _i := 0
var _text: Label
var _hint: Label
var _tween: Tween
var _t := 0.0


func _ready() -> void:
	size = SIZE
	mouse_filter = Control.MOUSE_FILTER_STOP     # nada debajo recibe el toque
	theme = UI.theme()

	var shade := ColorRect.new()
	shade.color = Color(0, 0.04, 0.1, 0.35)
	shade.size = SIZE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)

	var panel := PanelContainer.new()
	panel.position = Vector2(40, 410)
	panel.size = Vector2(1056, 210)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)
	row.add_child(_portrait())

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 6)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)

	var name_l := UI.label(speaker, 22, UI.GOLD)
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	col.add_child(name_l)

	_text = UI.label("", 28)
	_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size = Vector2(800, 110)
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_text)

	_hint = UI.label("toca para seguir  ▸", 18, Color(1, 1, 1, 0.6))
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	col.add_child(_hint)

	var skip := UI.button("Saltar", _finish, 140)
	skip.custom_minimum_size = Vector2(140, 50)
	skip.add_theme_font_size_override("font_size", 22)
	skip.position = Vector2(SIZE.x - 170, 350)
	add_child(skip)

	_show_line()


func _process(delta: float) -> void:
	_t += delta
	_hint.modulate.a = 0.5 + sin(_t * 4.0) * 0.4 if _text.visible_ratio >= 1.0 else 0.0


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		_advance()


func _advance() -> void:
	if _text.visible_ratio < 1.0:
		# Primer toque: completa la frase
		if _tween:
			_tween.kill()
		_text.visible_ratio = 1.0
		return
	_i += 1
	if _i >= lines.size():
		_finish()
	else:
		_show_line()


func _show_line() -> void:
	var line: String = lines[_i] if _i < lines.size() else ""
	_text.text = line
	_text.visible_ratio = 0.0
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_text, "visible_ratio", 1.0, maxf(line.length() / CHARS_PER_SEC, 0.2))


func _finish() -> void:
	if is_queued_for_deletion():
		return
	finished.emit()
	queue_free()


## Marina girando despacio, en su propia ventanita 3D.
func _portrait() -> Control:
	var box := SubViewportContainer.new()
	box.custom_minimum_size = Vector2(170, 150)
	box.stretch = true
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vp := SubViewport.new()
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_2X
	box.add_child(vp)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 1.7
	vp.add_child(cam)
	cam.look_at_from_position(Vector3(0, 1.6, 2.6), Vector3(0, 0.05, 0), Vector3.UP)
	var mi := MeshInstance3D.new()
	mi.mesh = load(TURTLE_MESH)
	var m := ShaderMaterial.new()
	m.shader = SharkMesh.CreatureShader
	m.set_shader_parameter("albedo_tex", load(TURTLE_TEX))
	m.set_shader_parameter("flap", 0.22)
	m.set_shader_parameter("flap_from", 0.35)
	m.set_shader_parameter("swim_speed", 1.8)
	mi.material_override = m
	mi.rotation.y = deg_to_rad(-60.0)
	vp.add_child(mi)
	var tw := mi.create_tween().set_loops()
	tw.tween_property(mi, "rotation:y", deg_to_rad(-20.0), 2.5).set_trans(Tween.TRANS_SINE)
	tw.tween_property(mi, "rotation:y", deg_to_rad(-100.0), 2.5).set_trans(Tween.TRANS_SINE)
	return box
