class_name Game
extends RefCounted
## Estado que sobrevive entre escenas y partidas: récords, diamantes
## acumulados (moneda de la tienda), skins, ajustes y la partida en curso.

const SAVE_PATH := "user://atlantis.cfg"
const MAX_RECORDS := 5
const START_LIVES := 3
const MAX_LIVES := 5

## Skins del caballito (el rosa original está en 336°): giro de tono (0-1), saturación, brillo y precio.
const SKINS := [
	# El caballito principal: modelo 3D hecho por Elvis en Tripo (ver SeahorseMesh.MODELS)
	{"id": "cristal", "name": "Cristal", "hue": 0.0, "sat": 1.0, "val": 1.0, "price": 0},
	{"id": "rosa", "name": "Rosa", "hue": 0.0, "sat": 1.0, "val": 1.0, "price": 0},
	{"id": "dorado", "name": "Dorado", "hue": 0.2, "sat": 1.0, "val": 1.15, "price": 30},
	{"id": "azul", "name": "Azul", "hue": 0.65, "sat": 1.0, "val": 1.0, "price": 60},
	{"id": "verde", "name": "Verde", "hue": 0.44, "sat": 0.9, "val": 0.95, "price": 100},
	{"id": "morado", "name": "Morado", "hue": 0.845, "sat": 1.0, "val": 0.95, "price": 150},
	{"id": "arcoiris", "name": "Arcoíris", "hue": 0.0, "sat": 1.2, "val": 1.1, "price": 300, "rainbow": true},
]

# --- Guardado ---
static var records: Array = []          # [{name, score, level}]
static var bank := 0                    # diamantes para la tienda
static var owned: Array = ["cristal", "rosa"]
static var skin := "cristal"
static var music_on := true
static var sound_on := true
static var vibration_on := true
static var joystick := true             # true = cruceta en pantalla; false = mantener el dedo
static var force_touch := false         # pruebas en PC: mostrar los controles del celular
static var last_name := "JUGADOR"

static var story_done := 0             # capítulos de la historia completados

# --- Partida en curso (no se guarda) ---
static var mode := "arcade"             # "arcade" o "story"
static var chapter := 0                 # capítulo de la historia que se juega
static var level := 1
static var run_score := 0
static var run_lives := START_LIVES

static var _loaded := false
static var _skin_shader: Shader


static func load_data() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	records = cfg.get_value("game", "records", [])
	# Versiones anteriores solo guardaban un número
	var old_high: int = cfg.get_value("game", "high_score", 0)
	if records.is_empty() and old_high > 0:
		records = [{"name": "RÉCORD", "score": old_high, "level": 1}]
	bank = cfg.get_value("game", "bank", 0)
	owned = cfg.get_value("game", "owned", ["cristal", "rosa"])
	skin = cfg.get_value("game", "skin", "cristal")
	# Partidas de antes del caballito 3D: se pasan una vez al Cristal
	if not owned.has("cristal"):
		owned.push_front("cristal")
	if not cfg.get_value("game", "modelo_cristal", false):
		skin = "cristal"
	if not owned.has("rosa"):
		owned.append("rosa")
	music_on = cfg.get_value("settings", "music", true)
	sound_on = cfg.get_value("settings", "sound", true)
	vibration_on = cfg.get_value("settings", "vibration", true)
	# Desde la cruceta (2026-11-28) es el control por defecto para todos
	joystick = cfg.get_value("settings", "joystick", true) if cfg.get_value("settings", "cruceta", false) else true
	last_name = cfg.get_value("game", "last_name", "JUGADOR")
	story_done = cfg.get_value("story", "done", 0)


static func save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("game", "records", records)
	cfg.set_value("game", "bank", bank)
	cfg.set_value("game", "owned", owned)
	cfg.set_value("game", "skin", skin)
	cfg.set_value("game", "modelo_cristal", true)
	cfg.set_value("game", "last_name", last_name)
	cfg.set_value("settings", "music", music_on)
	cfg.set_value("settings", "sound", sound_on)
	cfg.set_value("settings", "vibration", vibration_on)
	cfg.set_value("settings", "joystick", joystick)
	cfg.set_value("settings", "cruceta", true)
	cfg.set_value("story", "done", story_done)
	cfg.save(SAVE_PATH)


static func high_score() -> int:
	return records[0].score if not records.is_empty() else 0


static func qualifies(score: int) -> bool:
	if score <= 0:
		return false
	return records.size() < MAX_RECORDS or score > records[-1].score


static func add_record(player: String, score: int, lvl: int) -> void:
	records.append({"name": player, "score": score, "level": lvl})
	records.sort_custom(func(a, b): return a.score > b.score)
	records = records.slice(0, MAX_RECORDS)
	last_name = player
	save()


static func new_run() -> void:
	mode = "arcade"
	level = 1
	run_score = 0
	run_lives = START_LIVES


## Tamaño del mar abierto (px). Es el mismo en todos los niveles: lo que
## cambia es cuántos diamantes y enemigos hay.
const WORLD_SIZE := Vector2(6400, 6400)


## Dificultad de cada nivel. El tiempo lo calcula el juego según qué tan
## lejos quedaron los diamantes (time_factor: menos = más difícil).
static func level_config(lvl: int) -> Dictionary:
	var n := lvl - 1
	return {
		"world": WORLD_SIZE,
		"diamonds": 24 + 4 * mini(n, 5),
		"time_factor": maxf(1.6 - 0.08 * n, 1.2),
		"sharks": mini(9 + 2 * n, 20),
		"chase_speed": minf(4.4 + 0.45 * n, 7.2),
		"big_sharks": mini(1 + n, 4) if lvl >= 2 else 0,
		"fast_sharks": mini(maxi(n - 1, 0) * 2, 6),
		"octopus": mini(2 + 2 * n, 8) if lvl >= 2 else 0,
		"powerups": 14,
		"hideouts": 16 + 2 * n,
	}


# --- Historia (Fase 2) ---------------------------------------------------------
## El Cristal de Atlantis se rompió y sus pedazos se perdieron por el mar.
## Marina, la tortuga sabia, da una misión por capítulo; al cumplirla calma
## la corriente de la región siguiente. Índices de región: ver SeaWorld.REGIONS.
const SAGE_NAME := "MARINA, LA TORTUGA SABIA"
const STORY := [
	{
		"title": "El Cristal roto", "region": 0, "fragments": 5, "trap": 0, "reward": 20,
		"sharks": 2, "big": 0, "fast": 0, "octopus": 0, "chase": 4.0,
		"intro": [
			"¡Hola, pequeño caballito! Soy Marina, la tortuga sabia de este mar.",
			"Hace mucho tiempo, el Cristal de Atlantis iluminaba todo el océano...",
			"...pero el Rey Tiburón lo rompió, y sus pedazos se perdieron por todas partes.",
			"Sin el Cristal, las corrientes se volvieron salvajes y cerraron el paso a las otras regiones.",
			"Busca 5 pedazos del Cristal aquí en la Llanura de Arena y tráemelos. ¡Mira la flecha dorada!",
		],
		"outro": [
			"¡Lo lograste! Siento la luz del Cristal...",
			"Con estos pedazos puedo calmar la corriente del Bosque de Algas. ¡Ya puedes pasar!",
		],
	},
	{
		"title": "Entre las algas", "region": 1, "fragments": 6, "trap": 0, "reward": 25,
		"sharks": 4, "big": 0, "fast": 0, "octopus": 0, "chase": 4.4,
		"intro": [
			"La corriente del Bosque de Algas ya está tranquila.",
			"Allá hay 6 pedazos escondidos entre las plantas.",
			"Si un tiburón te persigue, ¡escóndete en las algas altas! Ahí no te ven.",
		],
		"outro": [
			"¡Qué buen explorador! El Cristal brilla un poco más.",
			"Ahora se abre el camino al Arrecife de Coral.",
		],
	},
	{
		"title": "Los guardianes del arrecife", "region": 3, "fragments": 5, "trap": 3, "reward": 30,
		"sharks": 6, "big": 1, "fast": 0, "octopus": 0, "chase": 4.6,
		"intro": [
			"En el Arrecife de Coral hay tiburones guardianes que asustan a los peces.",
			"Atrapa a 3 tiburones con tus burbujas (el botón de disparo) y recoge 5 pedazos.",
			"Tranquilo: dentro de la burbuja no les pasa nada, solo se calman un rato.",
		],
		"outro": [
			"¡Qué valiente! Los peces del arrecife vuelven a nadar felices.",
			"La corriente del Barco Hundido ya se calmó.",
		],
	},
	{
		"title": "El barco de los pulpos", "region": 4, "fragments": 7, "trap": 0, "reward": 35,
		"sharks": 4, "big": 1, "fast": 0, "octopus": 4, "chase": 4.8,
		"intro": [
			"En el Barco Hundido viven pulpos traviesos que echan tinta.",
			"Recoge 7 pedazos entre los cofres y barriles.",
			"Si un pulpo se acerca, ¡dale una burbuja para aturdirlo!",
		],
		"outro": [
			"¡Ni la tinta pudo contigo!",
			"Ya puedes entrar a las Cuevas de Roca. Ten cuidado, son oscuras...",
		],
	},
	{
		"title": "Las cuevas oscuras", "region": 5, "fragments": 8, "trap": 0, "reward": 40,
		"sharks": 6, "big": 0, "fast": 3, "octopus": 1, "chase": 5.0,
		"intro": [
			"En las Cuevas de Roca nadan tiburones muy rápidos.",
			"Cuando un tiburón tiembla, ¡es que va a embestir! Esquívalo de lado.",
			"Recoge 8 pedazos y vuelve conmigo.",
		],
		"outro": [
			"¡Ya casi tenemos el Cristal completo!",
			"Solo falta el corazón del Cristal... y lo tiene el Rey Tiburón, en las Ruinas de Atlantis.",
		],
	},
	{
		"title": "El Rey Tiburón", "region": 2, "fragments": 3, "trap": 0, "reward": 100, "boss": true,
		"sharks": 4, "big": 1, "fast": 1, "octopus": 2, "chase": 5.0,
		"intro": [
			"Las Ruinas de Atlantis están abiertas. Ahí vive el Rey Tiburón.",
			"Es enorme: necesitarás muchas burbujas para atraparlo. ¡Usa el Triple disparo y la Onda!",
			"Recoge los 3 pedazos de las ruinas, atrapa al Rey y tráeme el corazón del Cristal.",
		],
		"outro": [
			"¡EL CRISTAL DE ATLANTIS BRILLA OTRA VEZ!",
			"Las corrientes se calmaron y todo el mar vuelve a ser libre.",
			"Pequeño caballito... ¡eres el héroe de Atlantis! Gracias.",
		],
	},
]


static func new_story(c: int) -> void:
	mode = "story"
	chapter = clampi(c, 0, STORY.size() - 1)
	level = 1
	run_score = 0
	run_lives = START_LIVES


## Regiones abiertas durante un capítulo: la Llanura y las de los capítulos hasta ese.
static func story_unlocked(c: int) -> Array:
	var out := [0]
	for i in range(0, c + 1):
		if not out.has(STORY[i].region):
			out.append(STORY[i].region)
	return out


## Igual que level_config, pero con la misión del capítulo.
static func story_config(c: int) -> Dictionary:
	var ch: Dictionary = STORY[c]
	return {
		"world": WORLD_SIZE,
		"diamonds": ch.fragments,
		"time_factor": 1.6,
		"sharks": ch.sharks,
		"chase_speed": ch.chase,
		"big_sharks": ch.big,
		"fast_sharks": ch.fast,
		"octopus": ch.octopus,
		"powerups": 8 + c,
		"hideouts": 14,
		"region": ch.region,
		"trap": ch.trap,
		"boss": ch.get("boss", false),
	}


static func skin_data(id: String) -> Dictionary:
	for s in SKINS:
		if s.id == id:
			return s
	return SKINS[0]


## Material que recolorea el caballito según la skin.
static func skin_material(id: String) -> ShaderMaterial:
	if _skin_shader == null:
		_skin_shader = Shader.new()
		_skin_shader.code = """
shader_type canvas_item;
uniform float hue = 0.0;
uniform float sat = 1.0;
uniform float val = 1.0;
uniform bool rainbow = false;
varying vec4 v_modulate;

void vertex() {
	v_modulate = COLOR;
}

vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + 1e-10)), d / (q.x + 1e-10), q.x);
}

vec3 hsv2rgb(vec3 c) {
	vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
	return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	vec3 hsv = rgb2hsv(tex.rgb);
	float h = hue;
	if (rainbow) {
		h += TIME * 0.25 + UV.y * 0.8;
	}
	hsv.x = fract(hsv.x + h);
	hsv.y = clamp(hsv.y * sat, 0.0, 1.0);
	hsv.z = clamp(hsv.z * val, 0.0, 1.0);
	COLOR = vec4(hsv2rgb(hsv), tex.a) * v_modulate;
}
"""
	var d := skin_data(id)
	var m := ShaderMaterial.new()
	m.shader = _skin_shader
	m.set_shader_parameter("hue", d.hue)
	m.set_shader_parameter("sat", d.sat)
	m.set_shader_parameter("val", d.val)
	m.set_shader_parameter("rainbow", d.get("rainbow", false))
	return m


## Celular (o prueba forzada): se muestran la cruceta y los botones.
static func touch_controls() -> bool:
	return force_touch or DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")


static func vibrate(ms: int) -> void:
	if vibration_on:
		Input.vibrate_handheld(ms)
