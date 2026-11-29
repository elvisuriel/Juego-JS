extends Node2D
## Atlantis: explora el mar abierto en 3D y recoge todos los diamantes
## antes de que se acabe el tiempo, sin que te atrapen los tiburones.
## La lógica sigue en 2D (px); SeaWorld lo dibuja todo en 3D en diagonal.
## Cada nivel trae más diamantes y enemigos; las vidas y los puntos pasan
## de un nivel al siguiente.

const POINTS_PER_DIAMOND := 100
const POINTS_PER_SECOND_LEFT := 50
const MAX_PLACEMENT_TRIES := 500
const MIN_DIAMOND_GAP := 400.0
const EDGE := 300.0                  # nada aparece pegado a las paredes
const SAFE_DISTANCE := 900.0         # enemigos lejos del inicio
const POWERUP_RESPAWN := 12.0        # segundos entre power-ups nuevos
const TURBO_TIME := 6.0
# Disparo de burbujas
const SHOT_SPEED := 17.0             # px por frame
const SHOT_RANGE := 780.0
const SHOT_COOLDOWN := 0.22
const MAX_ENERGY := 5
const ENERGY_RECHARGE := 1.1         # segundos por cada disparo que se recarga
const TRIPLE_TIME := 8.0
const WAVE_RADIUS := 650.0
const TRAP_POINTS := 50
const SHOT_COLOR := Color("#7fe8ff")
const AttackButtonScript := preload("res://scripts/attack_button.gd")
const WaveButtonScript := preload("res://scripts/wave_button.gd")
const ALERT_COOLDOWN := 1.5
# Historia
const DialogScript := preload("res://scripts/dialog.gd")
const SAGE_TALK_RANGE := 300.0       # qué tan cerca de Marina hay que llegar
const GUIDE_MIN_DIST := 650.0        # la flecha se esconde si el objetivo está cerca
const CURRENT_COOLDOWN := 2.5
const FRAGMENT_COLOR := Color("#57cfff")

const DiamondScene := preload("res://scenes/diamond.tscn")
const LivesScript := preload("res://scripts/lives.gd")
const JoystickScript := preload("res://scripts/joystick.gd")
const InkScript := preload("res://scripts/ink.gd")
const MENU_SCENE := "res://scenes/menu.tscn"

enum State { WAITING, PLAYING, ENDED }

var state := State.WAITING
var cfg: Dictionary
var world_size: Vector2
var amount_diamonds := 30
var score := 0
var time_left := 75
var caught := 0
var lives := 3
var end_reason := ""

var world: SeaWorld
var _region_label: Label
var energy := float(MAX_ENERGY)
var trapped_count := 0
var _shot_cool := 0.0
var _shots: Array[Dictionary] = []
var _attack: Control
var _wave_btn: Control
var waves := 0                       # ondas guardadas para usar con su botón
var _sharks: Array[Shark] = []
var _octopi: Array[Octopus] = []
var _hideouts: Array[Hideout] = []
var _powerups_root: Node2D
var _powerup_timer := 0.0
var _alert_cooldown := 0.0

var _lives_view: Control
var _flash: ColorRect
var _ink: Control
var _toast: Label
var _status: Control
var _pause_layer: Control
var _joystick: Control

# --- Historia ---
var story := false
var chapter: Dictionary = {}
var _unlocked: Array = []
var _story_ready := false            # misión cumplida: falta volver con Marina
var _boss: Shark
var _boss_done := false
var _guide: Control
var _boss_bar: Control
var _last_ok := Vector2.ZERO
var _current_cool := 0.0
var _dialog: Control

@onready var diamonds_root: Node2D = $Diamonds
@onready var effects_root: Node2D = $Effects
@onready var horse: Area2D = $Horse
@onready var game_timer: Timer = $GameTimer
@onready var music: AudioStreamPlayer = $Music
@onready var pop: AudioStreamPlayer = $Pop
@onready var hud: CanvasLayer = $HUD

@onready var score_label: Label = $HUD/ScoreLabel
@onready var timer_label: Label = $HUD/TimerLabel
@onready var record_label: Label = $HUD/RecordLabel
@onready var diamonds_label: Label = $HUD/DiamondsLabel
@onready var start_label: Label = $HUD/StartLabel
@onready var minimap: Control = $HUD/Minimap
@onready var end_panel: Control = $HUD/EndPanel


func _ready() -> void:
	Game.load_data()
	story = Game.mode == "story"
	if story:
		chapter = Game.STORY[Game.chapter]
		cfg = Game.story_config(Game.chapter)
		_unlocked = Game.story_unlocked(Game.chapter)
	else:
		cfg = Game.level_config(Game.level)
	world_size = cfg.world
	amount_diamonds = cfg.diamonds
	score = Game.run_score
	lives = Game.run_lives

	var stream := music.stream as AudioStreamMP3
	if stream:
		stream.loop = true
	if not Game.sound_on:
		pop.volume_db = -80.0

	world = SeaWorld.new()
	add_child(world)
	world.build(world_size)

	# Se empieza en la Llanura de Arena, en el centro del mar
	horse.position = SeaWorld.REGIONS[0].center / SeaWorld.S
	horse.bounds = Rect2(Vector2.ZERO, world_size)
	horse.world = world
	horse.visible = false          # lo dibuja el mundo 3D
	world.set_horse(horse)
	diamonds_root.visible = false
	world.region_changed.connect(_on_region_changed)
	_last_ok = horse.position
	if story:
		var locked: Array = []
		for i in SeaWorld.REGIONS.size():
			if not _unlocked.has(i):
				locked.append(i)
		world.set_locked(locked)
		world.make_sage(horse.position + Vector2(300, -200))

	_spawn_hideouts()
	_spawn_diamonds()
	time_left = _level_time()
	_spawn_powerups_root()
	for i in cfg.powerups:
		_spawn_powerup()
	_spawn_sharks()
	_spawn_octopi()
	if story and cfg.boss:
		_spawn_boss()
	_build_hud()

	minimap.world = world
	minimap.horse = horse
	minimap.diamonds_root = diamonds_root
	minimap.sharks = _sharks
	minimap.hideouts = _hideouts
	minimap.octopi = _octopi
	if story:
		minimap.sage = world.sage_position()

	horse.ui_block = _is_ui_point
	horse.diamond_caught.connect(_on_diamond_caught)
	horse.powerup_caught.connect(_on_powerup_caught)
	game_timer.timeout.connect(_on_timer_tick)

	end_panel.hide()
	start_label.text = "NIVEL %d  ·  TOCA PARA EMPEZAR" % Game.level
	_update_hud()
	if story:
		start_label.hide()
		timer_label.hide()
		_attack.hide()
		_wave_btn.hide()
		if _joystick:
			_joystick.hide()
		world.set_sage_mark("!")
		# Marina cuenta la misión y luego empieza
		_talk(chapter.intro, func() -> void:
			world.set_sage_mark("")
			_attack.show()
			_wave_btn.show()
			if _joystick:
				_joystick.show()
			_show_toast("CAPÍTULO %d" % (Game.chapter + 1), UI.GOLD)
			_start_game())

	var blink := create_tween().set_loops()
	blink.tween_property(start_label, "modulate:a", 0.2, 0.7).set_trans(Tween.TRANS_SINE)
	blink.tween_property(start_label, "modulate:a", 1.0, 0.7).set_trans(Tween.TRANS_SINE)


func _unhandled_input(event: InputEvent) -> void:
	# En móvil el toque llega emulado como clic del mouse
	if event is InputEventMouseButton and event.pressed and state == State.WAITING and not story:
		_start_game()
		return
	# En PC: espacio o clic derecho disparan
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		_shoot()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		_shoot()
	elif event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_E or event.keycode == KEY_Q):
		_use_wave()


func _is_ui_point(p: Vector2) -> bool:
	for c in [_attack, _wave_btn, _joystick]:
		if c != null and c.is_visible_in_tree() and c.has_screen_point(p):
			return true
	return false


func _notification(what: int) -> void:
	# Si entra una llamada o se sale de la app, se pausa sola
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		if state == State.PLAYING and not get_tree().paused:
			_set_paused(true)


func _process(delta: float) -> void:
	var inside := false
	for h in _hideouts:
		h.occupied = h.contains(horse.global_position)
		inside = inside or h.occupied
	horse.in_hideout = inside

	_alert_cooldown = maxf(_alert_cooldown - delta, 0.0)
	if story:
		_story_process(delta)

	if state == State.PLAYING:
		_update_shots(delta)
		_powerup_timer += delta
		if _powerup_timer > POWERUP_RESPAWN:
			_powerup_timer = 0.0
			if _powerups_root.get_child_count() < cfg.powerups:
				_spawn_powerup()
	_status.queue_redraw()


# --- Flujo del juego -------------------------------------------------------

func _start_game() -> void:
	state = State.PLAYING
	horse.active = true
	for sh in _sharks:
		sh.hunting = true
	for o in _octopi:
		o.hunting = true
	start_label.hide()
	if not story:
		game_timer.start()
	if Game.music_on:
		music.play()


func _on_timer_tick() -> void:
	if state != State.PLAYING:
		return
	time_left -= 1
	_update_hud()
	if time_left <= 0:
		end_reason = "¡SE ACABÓ EL TIEMPO!"
		_finish_game(false)


func _on_diamond_caught(diamond: Area2D) -> void:
	if state != State.PLAYING or diamond.is_queued_for_deletion():
		return

	world.burst(diamond.position, SeaWorld.GEM_COLORS[diamond.get_node("Sprite").frame])
	diamond.queue_free()

	horse.smile()
	pop.play()

	caught += 1
	Game.bank += 1
	score += POINTS_PER_DIAMOND
	if story:
		_update_hud()
		_check_mission()
	elif caught >= amount_diamonds:
		score += time_left * POINTS_PER_SECOND_LEFT
		_update_hud()
		_finish_game(true)
	else:
		_update_hud()


func _on_powerup_caught(p: Area2D) -> void:
	if state != State.PLAYING or p.is_queued_for_deletion():
		return
	var pu := p as PowerUp
	match pu.kind:
		PowerUp.Kind.TURBO:
			horse.turbo_left = TURBO_TIME
		PowerUp.Kind.SHIELD:
			horse.shield = true
		PowerUp.Kind.HEART:
			lives = mini(lives + 1, Game.MAX_LIVES)
		PowerUp.Kind.CLOCK:
			time_left += 10
		PowerUp.Kind.TRIPLE:
			horse.triple_left = TRIPLE_TIME
		PowerUp.Kind.WAVE:
			# Se guarda: se usa con su botón (o E en la PC)
			if waves >= WaveButtonScript.MAX:
				_wave()
			else:
				waves += 1
				_wave_btn.count = waves
				_show_toast("¡ONDA GUARDADA! Úsala con su botón", PowerUp.COLORS[pu.kind])
				world.burst(pu.position, PowerUp.COLORS[pu.kind])
				pu.queue_free()
				_play(Sfx.powerup())
				Game.vibrate(40)
				return
	_show_toast(PowerUp.NAMES[pu.kind], PowerUp.COLORS[pu.kind])
	world.burst(pu.position, PowerUp.COLORS[pu.kind])
	pu.queue_free()
	_play(Sfx.powerup())
	Game.vibrate(40)
	_update_hud()


func _on_shark_bite(shark: Shark) -> void:
	if state != State.PLAYING or horse.is_invulnerable() or shark.is_trapped():
		return

	var lost: bool = horse.hurt(shark.global_position)
	shark.retreat()
	_shake_camera()

	if not lost:
		_show_toast("¡ESCUDO ROTO!", PowerUp.COLORS[PowerUp.Kind.SHIELD])
		_play(Sfx.ink())
		Game.vibrate(80)
		return

	lives -= 1
	_play(pop.stream, 0.45)
	Game.vibrate(300)
	_update_hud()
	_flash.color.a = 0.45
	create_tween().tween_property(_flash, "color:a", 0.0, 0.5)

	if lives <= 0:
		end_reason = "¡TE ATRAPÓ UN TIBURÓN!"
		if shark == _boss:
			end_reason = "¡TE ATRAPÓ EL REY TIBURÓN!"
		_finish_game(false)


# --- Disparo de burbujas ------------------------------------------------------

func _shoot() -> void:
	if state != State.PLAYING or get_tree().paused or energy < 1.0 or _shot_cool > 0.0:
		return
	energy -= 1.0
	_shot_cool = SHOT_COOLDOWN
	var dir: Vector2 = horse.facing
	var angles := [0.0]
	if horse.triple_left > 0.0:
		angles = [-0.26, 0.0, 0.26]
	var color: Color = PowerUp.COLORS[PowerUp.Kind.TRIPLE] if horse.triple_left > 0.0 else SHOT_COLOR
	for a in angles:
		var d := dir.rotated(a)
		_shots.append({
			"pos": horse.global_position + d * 70.0,
			"vel": d * SHOT_SPEED,
			"dist": 0.0,
			"view": world.add_shot(color),
			"color": color,
		})
	_play(Sfx.shoot(), randf_range(0.95, 1.1))
	Game.vibrate(15)


func _update_shots(delta: float) -> void:
	var f := delta * 60.0
	_shot_cool = maxf(_shot_cool - delta, 0.0)
	energy = minf(energy + delta / ENERGY_RECHARGE, MAX_ENERGY)
	if _attack:
		_attack.energy = energy
		_attack.triple = horse.triple_left > 0.0
	for i in range(_shots.size() - 1, -1, -1):
		var sh: Dictionary = _shots[i]
		var step: Vector2 = sh.vel * f
		sh.pos += step
		sh.dist += step.length()
		var view: Node3D = sh.view
		view.global_position = SeaWorld.to3(sh.pos, SeaWorld.SWIM_Y - 0.1)
		var hit := false
		for shark in _sharks:
			if shark.is_trapped():
				continue
			if sh.pos.distance_to(shark.global_position) < Shark.HIT_RADIUS * shark._size:
				hit = true
				if shark.hit(sh.vel):
					_on_shark_trapped_by_player(shark)
				else:
					_play(pop.stream, 1.6)
				break
		if not hit:
			for o in _octopi:
				if sh.pos.distance_to(o.global_position) < 80.0:
					hit = true
					o.hit()
					_play(pop.stream, 1.3)
					break
		if hit or sh.dist > SHOT_RANGE or not Rect2(Vector2.ZERO, world_size).has_point(sh.pos):
			world.burst(sh.pos, sh.color)
			view.queue_free()
			_shots.remove_at(i)


func _on_shark_trapped_by_player(shark: Shark) -> void:
	if shark == _boss:
		_on_boss_trapped()
		return
	trapped_count += 1
	score += TRAP_POINTS
	_show_toast("¡TIBURÓN ATRAPADO! +%d" % TRAP_POINTS, SHOT_COLOR)
	_play(Sfx.trap())
	Game.vibrate(60)
	_update_hud()
	if story:
		_check_mission()


func _use_wave() -> void:
	if state != State.PLAYING or get_tree().paused or waves <= 0:
		return
	waves -= 1
	_wave_btn.count = waves
	_wave()


## Onda expansiva: atrapa a todos los tiburones cercanos y aturde pulpos.
func _wave() -> void:
	var hp := horse.global_position
	world.wave_fx(hp, WAVE_RADIUS, PowerUp.COLORS[PowerUp.Kind.WAVE])
	_play(Sfx.wave())
	Game.vibrate(120)
	var n := 0
	for shark in _sharks:
		if not shark.is_trapped() and shark.global_position.distance_to(hp) < WAVE_RADIUS:
			if shark == _boss:
				# Al Rey no lo atrapa de una vez: le quita 3 de vida
				if shark.hit(shark.global_position - hp, 3):
					_on_boss_trapped()
				continue
			shark.trap(Shark.TRAP_TIME)
			n += 1
	for o in _octopi:
		if o.global_position.distance_to(hp) < WAVE_RADIUS:
			o.hit()
	if n > 0:
		trapped_count += n
		score += TRAP_POINTS * n
		_update_hud()
		# Se muestra después del nombre del poder
		get_tree().create_timer(0.9).timeout.connect(func() -> void:
			_show_toast("¡%d ATRAPADOS! +%d" % [n, TRAP_POINTS * n], PowerUp.COLORS[PowerUp.Kind.WAVE]))
		if story:
			_check_mission()


func _on_shark_chase(_shark: Shark) -> void:
	if state == State.PLAYING and _alert_cooldown <= 0.0:
		_alert_cooldown = ALERT_COOLDOWN
		_play(Sfx.alert())
		Game.vibrate(25)


func _on_inked(_o: Octopus) -> void:
	if state != State.PLAYING:
		return
	_ink.splash()
	_play(Sfx.ink())
	Game.vibrate(60)
	_show_toast("¡TINTA!", Octopus.COLOR)


func _finish_game(won: bool) -> void:
	if state == State.ENDED:
		return
	state = State.ENDED
	horse.active = false
	for sh in _sharks:
		sh.hunting = false
	for o in _octopi:
		o.hunting = false
	game_timer.stop()
	_ink.clear()
	Game.save()
	_update_hud()

	end_panel.show()
	for c in end_panel.get_children():
		c.hide()
	var box := UI.center_panel(end_panel)
	end_panel.theme = UI.theme()

	if story:
		_story_end(box, won)
		return

	if won:
		_play(Sfx.level_up())
		box.add_child(UI.label("¡NIVEL %d COMPLETADO!" % Game.level, 56, UI.GOLD))
		box.add_child(UI.label("PUNTOS: %d   ·   bonus de tiempo: %ds" % [score, time_left], 28))
		if trapped_count > 0:
			box.add_child(UI.label("Tiburones atrapados: %d" % trapped_count, 24, SHOT_COLOR))
		box.add_child(UI.label("Siguiente: más diamantes y más tiburones en el mar", 22, Color(1, 1, 1, 0.75)))
		box.add_child(UI.button("Siguiente nivel", _next_level))
		box.add_child(UI.button("Menú", _go_menu))
		return

	box.add_child(UI.label("GAME OVER", 64))
	box.add_child(UI.label(end_reason, 30, UI.GOLD))
	box.add_child(UI.label("PUNTOS: %d   ·   NIVEL %d" % [score, Game.level], 28))
	if trapped_count > 0:
		box.add_child(UI.label("Tiburones atrapados: %d" % trapped_count, 24, SHOT_COLOR))

	if Game.qualifies(score):
		var entry := VBoxContainer.new()
		entry.add_child(UI.label("¡Entraste en el top 5! Escribe tu nombre:", 24, Color(1, 1, 1, 0.85)))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		var name_edit := LineEdit.new()
		name_edit.text = Game.last_name
		name_edit.max_length = 12
		name_edit.custom_minimum_size = Vector2(300, 60)
		name_edit.select_all_on_focus = true
		row.add_child(name_edit)
		var save_btn := UI.button("Guardar", func() -> void: pass, 160)
		row.add_child(save_btn)
		entry.add_child(row)
		box.add_child(entry)
		save_btn.pressed.connect(_save_record.bind(name_edit, entry, box), CONNECT_ONE_SHOT)
		name_edit.text_submitted.connect(func(_t: String) -> void: _save_record(name_edit, entry, box), CONNECT_ONE_SHOT)

	box.add_child(UI.button("Jugar de nuevo", _restart))
	box.add_child(UI.button("Menú", _go_menu))


func _save_record(name_edit: LineEdit, row: Control, box: VBoxContainer) -> void:
	if not is_instance_valid(row) or row.is_queued_for_deletion():
		return
	var player := name_edit.text.strip_edges().to_upper()
	Game.add_record(player if player != "" else "JUGADOR", score, Game.level)
	row.queue_free()
	var done := UI.label("¡Récord guardado como %s!" % Game.last_name, 26, UI.GOLD)
	box.add_child(done)
	box.move_child(done, row.get_index())
	_update_hud()


func _next_level() -> void:
	Game.level += 1
	Game.run_score = score
	Game.run_lives = lives
	get_tree().reload_current_scene()


func _restart() -> void:
	if story:
		Game.new_story(Game.chapter)
		get_tree().reload_current_scene()
		return
	Game.new_run()
	get_tree().reload_current_scene()


func _go_menu() -> void:
	get_tree().paused = false
	Game.save()
	get_tree().change_scene_to_file(MENU_SCENE)


func _set_paused(p: bool) -> void:
	get_tree().paused = p
	_pause_layer.visible = p
	if p:
		music.stream_paused = true
	else:
		music.stream_paused = false


func _update_hud() -> void:
	score_label.text = str(score)
	if story:
		record_label.text = "CAPÍTULO %d  ·  %s" % [Game.chapter + 1, (chapter.title as String).to_upper()]
		diamonds_label.text = _mission_text()
		if _lives_view:
			_lives_view.max_lives = maxi(Game.START_LIVES, lives)
			_lives_view.lives = lives
		return
	timer_label.text = str(time_left)
	timer_label.modulate = Color(1, 0.33, 0.33) if time_left <= 10 else Color.WHITE
	record_label.text = "RÉCORD: %d   ·   NIVEL %d" % [maxi(Game.high_score(), score), Game.level]
	diamonds_label.text = "DIAMANTES: %d/%d" % [caught, amount_diamonds]
	if _lives_view:
		_lives_view.max_lives = maxi(Game.START_LIVES, lives)
		_lives_view.lives = lives


# --- HUD -------------------------------------------------------------------

func _build_hud() -> void:
	hud.process_mode = Node.PROCESS_MODE_ALWAYS
	timer_label.position.x -= 70

	_lives_view = LivesScript.new()
	_lives_view.position = Vector2(20, 84)
	_lives_view.size = Vector2(220, 34)
	hud.add_child(_lives_view)

	# Poderes activos (turbo con su tiempo, escudo)
	_status = Control.new()
	_status.position = Vector2(20, 124)
	_status.size = Vector2(320, 40)
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status.draw.connect(_draw_status)
	hud.add_child(_status)

	_ink = InkScript.new()
	_ink.size = Vector2(1136, 640)
	hud.add_child(_ink)
	hud.move_child(_ink, 0)

	_flash = ColorRect.new()
	_flash.color = Color(0.9, 0.05, 0.1, 0.0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.size = Vector2(1136, 640)
	hud.add_child(_flash)
	hud.move_child(_flash, 0)

	# Minimapa en rombo abajo a la derecha, con el nombre de la región
	minimap.position = Vector2(954, 78)
	minimap.size = Vector2(160, 160)
	minimap.clip_contents = false
	_region_label = UI.label("", 20, UI.GOLD)
	_region_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_region_label.position = Vector2(636, 244)
	_region_label.size = Vector2(480, 30)
	hud.add_child(_region_label)

	if story:
		diamonds_label.size.x = 700
		_guide = Control.new()
		_guide.size = Vector2(1136, 640)
		_guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_guide.draw.connect(_draw_guide)
		hud.add_child(_guide)
		hud.move_child(_guide, 2)
		if _boss:
			_boss_bar = Control.new()
			_boss_bar.position = Vector2(368, 74)
			_boss_bar.size = Vector2(400, 40)
			_boss_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_boss_bar.draw.connect(_draw_boss_bar)
			hud.add_child(_boss_bar)

	_toast = UI.label("", 44)
	_toast.position = Vector2(0, 150)
	_toast.size = Vector2(1136, 60)
	_toast.modulate.a = 0.0
	hud.add_child(_toast)

	# Controles en las esquinas de abajo, para que los dedos no tapen el juego:
	# cruceta a la izquierda; disparo y onda a la derecha.
	if Game.joystick and Game.touch_controls():
		_joystick = JoystickScript.new()
		hud.add_child(_joystick)
		horse.joystick = _joystick

	_attack = AttackButtonScript.new()
	_attack.position = Vector2(1136 - 140 - 34, 640 - 140 - 26)
	_attack.max_energy = MAX_ENERGY
	_attack.fired.connect(_shoot)
	hud.add_child(_attack)

	_wave_btn = WaveButtonScript.new()
	_wave_btn.position = Vector2(1136 - 140 - 34 - 118, 640 - 92 - 20)
	_wave_btn.fired.connect(_use_wave)
	hud.add_child(_wave_btn)

	var pause_btn := UI.button("II", _on_pause_pressed, 64)
	pause_btn.theme = UI.theme()
	pause_btn.custom_minimum_size = Vector2(64, 60)
	pause_btn.position = Vector2(1058, 12)
	hud.add_child(pause_btn)

	_pause_layer = ColorRect.new()
	_pause_layer.color = Color(0, 0.05, 0.1, 0.6)
	_pause_layer.size = Vector2(1136, 640)
	_pause_layer.theme = UI.theme()
	_pause_layer.hide()
	hud.add_child(_pause_layer)
	var box := UI.center_panel(_pause_layer)
	box.add_child(UI.label("PAUSA", 60))
	box.add_child(UI.button("Continuar", _set_paused.bind(false)))
	box.add_child(UI.button("Reiniciar nivel", _restart_level))
	box.add_child(UI.button("Menú", _go_menu))


func _on_pause_pressed() -> void:
	if state == State.PLAYING:
		_set_paused(true)


func _restart_level() -> void:
	get_tree().paused = false
	Game.save()
	get_tree().reload_current_scene()


func _draw_status() -> void:
	var x := 18.0
	if horse.turbo_left > 0.0:
		PowerUp.draw_icon(_status, PowerUp.Kind.TURBO, Vector2(x, 18), 0.9, PowerUp.COLORS[PowerUp.Kind.TURBO])
		var w: float = 60.0 * horse.turbo_left / TURBO_TIME
		_status.draw_rect(Rect2(x + 20, 12, 60, 12), Color(0, 0, 0, 0.35))
		_status.draw_rect(Rect2(x + 20, 12, w, 12), PowerUp.COLORS[PowerUp.Kind.TURBO])
		x += 100.0
	if horse.triple_left > 0.0:
		var c: Color = PowerUp.COLORS[PowerUp.Kind.TRIPLE]
		PowerUp.draw_icon(_status, PowerUp.Kind.TRIPLE, Vector2(x, 18), 0.9, c)
		_status.draw_rect(Rect2(x + 20, 12, 60, 12), Color(0, 0, 0, 0.35))
		_status.draw_rect(Rect2(x + 20, 12, 60.0 * horse.triple_left / TRIPLE_TIME, 12), c)
		x += 100.0
	if horse.shield:
		PowerUp.draw_icon(_status, PowerUp.Kind.SHIELD, Vector2(x, 18), 0.9, PowerUp.COLORS[PowerUp.Kind.SHIELD])


func _show_toast(text: String, color: Color) -> void:
	_toast.text = text
	_toast.add_theme_color_override("font_color", color)
	_toast.modulate.a = 1.0
	_toast.scale = Vector2.ONE
	var tw := create_tween()
	tw.tween_interval(0.8)
	tw.tween_property(_toast, "modulate:a", 0.0, 0.5)


func _play(stream: AudioStream, pitch := 1.0) -> void:
	if not Game.sound_on:
		return
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.pitch_scale = pitch
	p.volume_db = -2.0
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)


func _shake_camera() -> void:
	world.shake()


# --- Historia ---------------------------------------------------------------------

## Marina habla; al terminar se llama `then`.
func _talk(lines: Array, then: Callable) -> void:
	_dialog = DialogScript.new()
	_dialog.lines = lines
	hud.add_child(_dialog)
	_dialog.finished.connect(then)


func _story_process(delta: float) -> void:
	_current_cool = maxf(_current_cool - delta, 0.0)
	if _guide:
		_guide.queue_redraw()
	if _boss_bar:
		_boss_bar.queue_redraw()
	if state != State.PLAYING:
		return
	# La corriente no deja entrar a las regiones cerradas
	var r := world.region_at(horse.global_position * SeaWorld.S)
	if world.is_locked(r):
		horse.global_position = _last_ok
		if _current_cool <= 0.0:
			_current_cool = CURRENT_COOLDOWN
			_show_toast("¡CORRIENTE FUERTE! Aún no se puede pasar", Color(0.75, 0.95, 1.0))
			Game.vibrate(40)
	else:
		_last_ok = horse.global_position
	# Misión cumplida: llegar donde Marina
	if _story_ready and horse.global_position.distance_to(world.sage_position()) < SAGE_TALK_RANGE:
		_story_outro()


func _mission_text() -> String:
	if _story_ready:
		return "¡MISIÓN CUMPLIDA! Vuelve con Marina"
	var parts: Array[String] = ["PEDAZOS: %d/%d" % [caught, amount_diamonds]]
	if cfg.trap > 0:
		parts.append("TIBURONES ATRAPADOS: %d/%d" % [mini(trapped_count, cfg.trap), cfg.trap])
	if cfg.boss:
		parts.append("REY TIBURÓN: %s" % ("¡ATRAPADO!" if _boss_done else "libre"))
	return "   ".join(parts)


func _mission_done() -> bool:
	return caught >= amount_diamonds and trapped_count >= cfg.trap and (not cfg.boss or _boss_done)


func _check_mission() -> void:
	if _story_ready or state != State.PLAYING or not _mission_done():
		return
	_story_ready = true
	world.set_sage_mark("!")
	_show_toast("¡MISIÓN CUMPLIDA! Vuelve con Marina", UI.GOLD)
	_play(Sfx.level_up())
	_update_hud()


func _story_outro() -> void:
	state = State.WAITING
	_story_ready = false
	horse.active = false
	for sh in _sharks:
		sh.hunting = false
	for o in _octopi:
		o.hunting = false
	_attack.hide()
	_wave_btn.hide()
	if _joystick:
		_joystick.hide()
	_ink.clear()
	_talk(chapter.outro, func() -> void:
		world.set_sage_mark("")
		_finish_game(true))


func _story_end(box: VBoxContainer, won: bool) -> void:
	if not won:
		box.add_child(UI.label("¡AY, NO!", 64))
		box.add_child(UI.label(end_reason, 30, UI.GOLD))
		box.add_child(UI.label("Marina dice: ¡inténtalo otra vez, tú puedes!", 24, Color(1, 1, 1, 0.85)))
		box.add_child(UI.button("Reintentar capítulo", _restart))
		box.add_child(UI.button("Menú", _go_menu))
		return
	var reward: int = chapter.reward
	Game.bank += reward
	Game.story_done = maxi(Game.story_done, Game.chapter + 1)
	Game.save()
	_play(Sfx.level_up())
	var last := Game.chapter >= Game.STORY.size() - 1
	if last:
		box.add_child(UI.label("¡ATLANTIS SALVADA!", 60, UI.GOLD))
		box.add_child(UI.label("El Cristal de Atlantis brilla otra vez", 28))
	else:
		box.add_child(UI.label("¡CAPÍTULO %d COMPLETADO!" % (Game.chapter + 1), 50, UI.GOLD))
		var next_r: int = Game.STORY[Game.chapter + 1].region
		box.add_child(UI.label("Se abrió: %s" % SeaWorld.REGIONS[next_r].name, 28))
	box.add_child(UI.label("Premio: +%d diamantes para la tienda" % reward, 24, FRAGMENT_COLOR))
	if trapped_count > 0:
		box.add_child(UI.label("Tiburones atrapados: %d" % trapped_count, 22, SHOT_COLOR))
	if not last:
		box.add_child(UI.button("Siguiente capítulo", _next_chapter))
	box.add_child(UI.button("Menú", _go_menu))


func _next_chapter() -> void:
	Game.new_story(Game.chapter + 1)
	get_tree().reload_current_scene()


func _spawn_boss() -> void:
	_boss = Shark.new()
	_boss.kind = Shark.Kind.BOSS
	_boss.world = world
	_boss.chase_speed = cfg.chase_speed
	_boss.horse = horse
	_boss.bounds = _story_bounds()
	_boss.position = SeaWorld.REGIONS[cfg.region].center / SeaWorld.S
	_boss.bitten.connect(_on_shark_bite)
	_boss.chase_started.connect(_on_shark_chase)
	add_child(_boss)
	_sharks.append(_boss)


func _on_boss_trapped() -> void:
	if _boss_done:
		return
	_boss_done = true
	score += TRAP_POINTS * 10
	_show_toast("¡ATRAPASTE AL REY TIBURÓN!", UI.GOLD)
	_play(Sfx.wave())
	Game.vibrate(200)
	_shake_camera()
	# Suelta el corazón del Cristal: es el último pedazo
	var heart: Area2D = DiamondScene.instantiate()
	heart.scale = Vector2(1.3, 1.3)
	heart.get_node("Sprite").frame = 0
	heart.position = (_boss.global_position + Vector2(0, 300)).clamp(Vector2(EDGE, EDGE), world_size - Vector2(EDGE, EDGE))
	diamonds_root.add_child(heart)
	world.add_diamond(heart, 0)
	world.burst(heart.position, SeaWorld.GEM_COLORS[0])
	amount_diamonds += 1
	_update_hud()


## Zona donde nadan los enemigos del capítulo: alrededor de su región.
func _story_bounds() -> Rect2:
	var c: Vector2 = SeaWorld.REGIONS[cfg.region].center / SeaWorld.S
	var r := Rect2(c - Vector2(1900, 1900), Vector2(3800, 3800))
	return r.intersection(Rect2(Vector2.ZERO, world_size))


## Hacia dónde apunta la flecha dorada.
func _guide_target() -> Vector2:
	var hp := horse.global_position
	if _story_ready:
		return world.sage_position()
	if state != State.PLAYING:
		return Vector2.INF
	if world.region_at(hp * SeaWorld.S) != cfg.region:
		return SeaWorld.REGIONS[cfg.region].center / SeaWorld.S
	var best := Vector2.INF
	for d in diamonds_root.get_children():
		if not d.is_queued_for_deletion() and hp.distance_to(d.position) < hp.distance_to(best):
			best = d.position
	if best == Vector2.INF and _boss and not _boss_done:
		best = _boss.global_position
	if best == Vector2.INF and trapped_count < cfg.trap:
		for sh in _sharks:
			if not sh.is_trapped() and hp.distance_to(sh.global_position) < hp.distance_to(best):
				best = sh.global_position
	return best


func _draw_guide() -> void:
	var target := _guide_target()
	if target == Vector2.INF:
		return
	var d := target - horse.global_position
	if d.length() < GUIDE_MIN_DIST:
		return
	var dir := world.minimap_basis().basis_xform(d).normalized()
	var c := Vector2(568, 330) + dir * 150.0
	var col := UI.GOLD
	col.a = 0.65 + sin(Time.get_ticks_msec() * 0.008) * 0.3
	var side := dir.orthogonal()
	var pts := PackedVector2Array([c + dir * 26.0, c - dir * 14.0 + side * 20.0, c - dir * 4.0, c - dir * 14.0 - side * 20.0])
	_guide.draw_colored_polygon(pts, col)
	pts.append(pts[0])
	_guide.draw_polyline(pts, Color(0.05, 0.15, 0.25, col.a), 3.0, true)


func _draw_boss_bar() -> void:
	if not _boss or _boss_done:
		return
	if _boss.global_position.distance_to(horse.global_position) > 1600.0:
		return
	var k := clampf(float(_boss.hp) / Shark.HP[Shark.Kind.BOSS], 0.0, 1.0)
	_boss_bar.draw_string(ThemeDB.fallback_font, Vector2(0, 14), "REY TIBURÓN", HORIZONTAL_ALIGNMENT_CENTER, 400, 20, UI.GOLD)
	_boss_bar.draw_rect(Rect2(0, 22, 400, 14), Color(0, 0, 0, 0.45))
	_boss_bar.draw_rect(Rect2(0, 22, 400 * k, 14), Color("#c46bff"))
	_boss_bar.draw_rect(Rect2(0, 22, 400, 14), Color(1, 1, 1, 0.5), false, 2.0)


func _on_region_changed(i: int) -> void:
	var r: Dictionary = SeaWorld.REGIONS[i]
	_region_label.text = r.name
	if state == State.PLAYING:
		_show_toast(r.name, Color(1, 1, 1))


## Tiempo del nivel: un recorrido aproximado por todos los diamantes
## (siempre al más cercano) a la velocidad del caballito, con margen.
func _level_time() -> int:
	var left: Array[Vector2] = []
	for d in diamonds_root.get_children():
		left.append(d.position)
	var at := horse.position
	var total := 0.0
	while not left.is_empty():
		var best := 0
		for i in left.size():
			if at.distance_to(left[i]) < at.distance_to(left[best]):
				best = i
		total += at.distance_to(left[best])
		at = left[best]
		left.remove_at(best)
	var secs := total / (9.0 * 60.0) * float(cfg.time_factor) + 15.0
	return clampi(int(ceil(secs / 5.0) * 5.0), 60, 400)


# --- Creación de elementos -------------------------------------------------

func _far_point(margin: float) -> Vector2:
	margin = maxf(margin, EDGE)
	var pos := Vector2.ZERO
	if story:
		# Los enemigos del capítulo están en su región
		for t in 80:
			pos = _point_in_region(cfg.region)
			if pos.distance_to(horse.position) > SAFE_DISTANCE:
				break
		return pos
	for t in MAX_PLACEMENT_TRIES:
		pos = Vector2(randf_range(margin, world_size.x - margin), randf_range(margin, world_size.y - margin))
		if pos.distance_to(horse.position) > SAFE_DISTANCE:
			break
	return pos


func _spawn_hideouts() -> void:
	var root := Node2D.new()
	root.visible = false             # se ven en 3D
	add_child(root)
	var placed: Array[Vector2] = []
	for i in cfg.hideouts:
		var pos := Vector2.ZERO
		for t in MAX_PLACEMENT_TRIES:
			pos = Vector2(randf_range(EDGE, world_size.x - EDGE), randf_range(EDGE, world_size.y - EDGE))
			if pos.distance_to(horse.position) < 400.0:
				continue
			if placed.any(func(p: Vector2): return p.distance_to(pos) < 900.0):
				continue
			break
		placed.append(pos)
		var h := Hideout.new()
		h.position = pos
		root.add_child(h)
		world.add_hideout(h)
		_hideouts.append(h)


## Punto al azar dentro de una región del mar (px).
func _point_in_region(r: int) -> Vector2:
	var pos := Vector2.ZERO
	for t in MAX_PLACEMENT_TRIES:
		pos = Vector2(randf_range(EDGE, world_size.x - EDGE), randf_range(EDGE, world_size.y - EDGE))
		if world.region_at(pos * SeaWorld.S) == r:
			break
	return pos


func _spawn_diamonds() -> void:
	var placed: Array[Vector2] = []

	for i in amount_diamonds:
		var diamond: Area2D = DiamondScene.instantiate()
		var s := randf_range(0.6, 0.9)
		diamond.scale = Vector2(s, s)
		var frame := randi_range(0, 3)
		diamond.get_node("Sprite").frame = frame

		# Repartidos por todas las regiones, para que haya que explorar
		# (en la historia: los pedazos del Cristal, en la región del capítulo)
		var region: int = cfg.region if story else i % SeaWorld.REGIONS.size()
		if story:
			frame = 1
			diamond.get_node("Sprite").frame = frame
			diamond.scale = Vector2(0.95, 0.95)
		var pos := Vector2.ZERO
		for t in 60:
			pos = _point_in_region(region)
			if pos.distance_to(horse.position) < 350.0:
				continue
			if placed.any(func(p: Vector2): return p.distance_to(pos) < MIN_DIAMOND_GAP):
				continue
			break

		diamond.position = pos
		placed.append(pos)
		diamonds_root.add_child(diamond)
		world.add_diamond(diamond, frame)


func _spawn_powerups_root() -> void:
	_powerups_root = Node2D.new()
	_powerups_root.visible = false
	add_child(_powerups_root)


func _spawn_powerup() -> void:
	var p := PowerUp.new()
	# El corazón es más raro
	var roll := randf()
	if roll < 0.2:
		p.kind = PowerUp.Kind.TURBO
	elif roll < 0.4:
		p.kind = PowerUp.Kind.SHIELD
	elif roll < 0.58:
		p.kind = PowerUp.Kind.CLOCK
	elif roll < 0.74:
		p.kind = PowerUp.Kind.TRIPLE
	elif roll < 0.88:
		p.kind = PowerUp.Kind.WAVE
	else:
		p.kind = PowerUp.Kind.HEART
	p.position = Vector2(randf_range(EDGE, world_size.x - EDGE), randf_range(EDGE, world_size.y - EDGE))
	if story:
		# Sin reloj en la historia (no hay tiempo); aparecen en las regiones abiertas
		if p.kind == PowerUp.Kind.CLOCK:
			p.kind = PowerUp.Kind.TRIPLE
		p.position = _point_in_region(cfg.region if randf() < 0.7 else _unlocked.pick_random())
	_powerups_root.add_child(p)
	world.add_powerup(p)


func _spawn_sharks() -> void:
	var kinds: Array[int] = []
	for i in cfg.big_sharks:
		kinds.append(Shark.Kind.BIG)
	for i in cfg.fast_sharks:
		kinds.append(Shark.Kind.FAST)
	while kinds.size() < cfg.sharks:
		kinds.append(Shark.Kind.NORMAL)

	for k in kinds:
		var sh := Shark.new()
		sh.kind = k
		sh.world = world
		sh.chase_speed = cfg.chase_speed
		sh.horse = horse
		sh.bounds = _story_bounds() if story else Rect2(Vector2.ZERO, world_size)
		sh.position = _far_point(EDGE)
		sh.bitten.connect(_on_shark_bite)
		sh.chase_started.connect(_on_shark_chase)
		add_child(sh)
		_sharks.append(sh)


func _spawn_octopi() -> void:
	for i in cfg.octopus:
		var o := Octopus.new()
		o.horse = horse
		o.bounds = Rect2(Vector2.ZERO, world_size)
		o.position = _far_point(EDGE)
		o.inked.connect(_on_inked)
		o.visible = false
		add_child(o)
		world.add_octopus(o)
		_octopi.append(o)
