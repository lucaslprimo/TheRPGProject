class_name SurvivorsManager
extends Node2D

## MVP survivors (30/12/2026, direção escolhida pelo Lucas): herói único
## (skin Master, o mestre aposentado — troca pedida no playtest de 30/12)
## idle — a utility de movimento decide sozinha (coleta XP, foge da horda
## conforme a postura) e o jogador decide a build nos upgrades 1 de 3.
## Dano dos inimigos é POR CONTATO, como no Vampire Survivors: sem windup
## nem "ação de ataque" inimiga. Decisão registrada nas notas de design:
## com horda densa, contato é mais legível e simples que ataque projetado;
## o sistema antigo continua nos modos Arena/Dungeon (botão no menu).

const ARENA := Rect2(-1200, -800, 2400, 1600)
const OLD_MODES_SCENE := "res://project/scenes/ExpeditionLoop.tscn"
const HERO_TEXTURE := "res://project/assets/Characters/Master/SpriteSheet.png"
const ARROW_TEXTURE := "res://project/assets/Projectile/Arrow.png"
# Skins de inimigo em FAIXAS FIXAS de progressão (playtest 30/12: com as
# 82 skins no sorteio vinha tipo demais ao mesmo tempo). Ordem definida,
# sem aleatoriedade de conjunto: começa com 2 skins, depois faixas de no
# máximo 4, trocando o conjunto inteiro a cada 60s — as skins da faixa
# anterior param de spawnar (rotação, não acúmulo), para o jogador
# perceber que chegou a um nível com inimigos diferentes. A escalada
# visual acompanha a curva de força/velocidade: aldeões e bichos simples
# -> lutadores/ninjas -> espíritos, robôs e mascarados -> demônios,
# feiticeiros e mestres. Todas as 82 pastas de Characters com SpriteSheet
# 64x112 entram uma vez; fora: Master (herói), Child e OldWoman (sheet
# 64x32) e SamuraiRed (sem SpriteSheet.png). Depois da última faixa
# (20min) o conjunto final continua. Elite usa skin da faixa atual
# (maior e avermelhado), então nunca passa de 4 skins spawnando.
const SKIN_BAND_SECONDS := 60.0
const SKIN_BANDS := [
	[0.0, ["Villager", "Boy"]],
	[60.0, ["Villager2", "Villager3", "Pig", "Monkey"]],
	[120.0, ["Villager4", "Villager5", "Woman", "OldMan"]],
	[180.0, ["Cavegirl", "Caveman", "EggGirl", "EggBoy"]],
	[240.0, ["ManGreen", "Hunter", "Monk", "Inspector"]],
	[300.0, ["Noble", "Sultan", "Princess", "LionBoy"]],
	[360.0, ["Lion", "LionOrange", "CaveLion", "MonkeyBoxerRed"]],
	[420.0, ["FighterRed", "FighterWhite", "NinjaYellow", "NinjaGreen"]],
	[480.0, ["NinjaBlue", "NinjaBlue2", "NinjaRed", "NinjaEskimo"]],
	[540.0, ["Eskimo", "CamouflageGreen", "Shaman", "MaskRacoon"]],
	[600.0, ["MaskFrog", "MaskGoldRacoon", "GreenPig", "Flam"]],
	[660.0, ["Spirit", "Skeleton", "Statue", "GoldStatue"]],
	[720.0, ["RobotGrey", "RobotGreen", "RobotCamouflage", "NinjaBomb"]],
	[780.0, ["Samurai", "GladiatorBlue", "RedGladiator", "NinjaMasked"]],
	[840.0, ["Cavegirl2", "Caveman2", "CaveLion2", "LionYellow"]],
	[900.0, ["NinjaRed2", "RedNinja3", "NinjaGray", "NinjaDark"]],
	[960.0, ["ShamanLion", "Monk2", "OldMan2", "OldMan3"]],
	[1020.0, ["Sultan2", "CamouflageRed", "MonkeyBoxerBlue", "SorcererOrange"]],
	[1080.0, ["Tengu2", "Vampire", "DemonGreen", "DemonRed"]],
	[1140.0, ["SkeletonDemon", "SorcererBlack", "NinjaMageOrange", "NinjaMageBlack"]],
	[1200.0, ["Tengu", "SamuraiBlue", "KnightGold", "Knight"]],
]
const SLASH_TEXTURE := "res://project/assets/fx/SlashCurved.png"
const NOVA_TEXTURE := "res://project/assets/Magic/Circle/SpriteSheetWhite.png"
const SHURIKEN_TEXTURE := "res://project/assets/Projectile/Shuriken.png"
const GEM_TEXTURES := {
	"common": "res://project/assets/Resource/GemGreen.png",
	"rich": "res://project/assets/Resource/GemYellow.png",
	"elite": "res://project/assets/Resource/GemPurple.png",
	"coin": "res://project/assets/Resource/GemRed.png",
}
# Ícones acompanham os nomes nonsense (rodada bem-humorada 30/12).
const UPGRADE_ICONS := {
	"damage": "res://project/assets/ui/Skill Icon/Spell/AttackUpgrade.png",
	"attack_speed": "res://project/assets/ui/Skill Icon/Spell/BookThunder.png",
	"move_speed": "res://project/assets/ui/Skill Icon/Items & Weapon/Boot.png",
	"max_hp": "res://project/assets/ui/Skill Icon/Job & Action/Dish.png",
	"regen": "res://project/assets/ui/Skill Icon/Job & Action/Cook.png",
	"magnet": "res://project/assets/ui/Skill Icon/Items & Weapon/Hook.png",
	"range": "res://project/assets/ui/Skill Icon/Spell/Cut.png",
	"crit": "res://project/assets/ui/Skill Icon/Spell/LuckUpgrade.png",
	"arrows": "res://project/assets/ui/Skill Icon/Items & Weapon/Kunai.png",
	"nova": "res://project/assets/ui/Skill Icon/Spell/Mist.png",
	"orbit": "res://project/assets/ui/Skill Icon/Items & Weapon/Guard.png",
	"heal": "res://project/assets/ui/Skill Icon/Job & Action/Potion.png",
}
# Música da run: tema normal e tema de elite, com crossfade entre eles.
const MUSIC := {
	"normal": "res://project/assets/audio/music/theme_plain.ogg",
	"elite": "res://project/assets/audio/music/theme_swamp.ogg",
}
const MUSIC_VOLUME_DB := -20.0
const CRIT_BASE_CHANCE := 0.08
const CRIT_MULTIPLIER := 1.8
const SFX := {
	"slash": "res://project/assets/audio/sfx/Whoosh & Slash/Slash.wav",
	"hit": "res://project/assets/audio/sfx/Hit & Impact/Hit1.wav",
	"magic": "res://project/assets/audio/sfx/Magic & Skill/Magic1.wav",
	"levelup": "res://project/assets/audio/sfx/Magic & Skill/Heal.wav",
	"levelup_sparkle": "res://project/assets/audio/sfx/Magic & Skill/Magic5.wav",
	"odor": "res://project/assets/audio/sfx/Magic & Skill/Strange.wav",
	"coin": "res://project/assets/audio/sfx/Jump & Bounce/Bounce.wav",
}
const MAX_ALIVE := 110

enum RunState { MENU, PLAYING, LEVELUP, GAMEOVER }

var state: RunState = RunState.MENU
var rng := RandomNumberGenerator.new()

# --- herói / build ---
var hero_node: Node2D
var hero_sprite: Sprite2D
var hero_pos := Vector2.ZERO
var hero_vel := Vector2.ZERO
var facing := Vector2.RIGHT
var hp := 120.0
var max_hp := 120.0
var damage := 24.0
var attack_interval := 0.7
var attack_range := 112.0
var move_speed := 168.0
var magnet_radius := 110.0
var regen := 0.5
var posture := 0.0 # -1 cauteloso .. +1 agressivo
var crit_chance := CRIT_BASE_CHANCE
var arrows_level := 0
var nova_level := 0
var orbit_level := 0
var _attack_timer := 0.0
var _arrows_timer := 0.0
var _nova_timer := 0.0
var _orbit_angle := 0.0
var _orbit_nodes: Array[Node2D] = []
var _walk_time := 0.0
var _hurt_flash := 0.0

# --- run ---
var run_time := 0.0
var level := 1
var xp := 0
var kills := 0
var coins_run := 0
var _spawn_timer := 0.0
var _skin_band := 0
var _elite_timer := 55.0
var _pending_levels := 0
var game_speed := 1.0
var _shake := 0.0
var _sfx_cooldown := 0.0

var enemies: Array[Dictionary] = []
var projectiles: Array[Dictionary] = []
var pickups: Array[Dictionary] = []
var particles: Array[Dictionary] = []
var popups: Array[Dictionary] = []
var slashes: Array[Dictionary] = []

var camera: Camera2D
var _world: Node2D
var _fx: Node2D
var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_index := 0
var _music_players: Dictionary = {} # "normal"/"elite" -> AudioStreamPlayer
var _music_mode := "off" # "off" | "normal" | "elite"

# --- UI ---
var _hud: CanvasLayer
var _xp_bar: ProgressBar
var _hp_bar: ProgressBar
var _status_label: Label
var _build_label: Label
var _menu_panel: PanelContainer
var _levelup_panel: PanelContainer
var _levelup_box: HBoxContainer
var _gameover_panel: PanelContainer
var _gameover_label: Label
var _posture_slider: HSlider


# ---------- curvas puras (testáveis) ----------

static func xp_needed(for_level: int) -> int:
	return 5 + (for_level - 1) * 4 + int(pow(maxi(for_level - 3, 0), 1.6))


# Dificuldade (playtest 30/12, Lucas chegou ao nível 53 e pediu um pouco
# mais difícil): horda um pouco mais densa e HP/dano escalando mais rápido,
# pressão maior no meio/fim da run sem tirar a sensação de poder da build.
static func spawn_interval(at_time: float) -> float:
	return clampf(1.15 - at_time * 0.0038, 0.20, 1.15)


static func spawn_batch(at_time: float) -> int:
	return 1 + int(at_time / 60.0)


static func enemy_hp_scale(at_time: float) -> float:
	return 1.0 + at_time / 55.0


static func enemy_damage_scale(at_time: float) -> float:
	return 1.0 + at_time / 90.0


# Faixa de skins vigente num tempo de run: índice fixo pela ordem de
# SKIN_BANDS (troca a cada SKIN_BAND_SECONDS, sem sorteio de conjunto).
static func skin_band_index(at_time: float) -> int:
	return clampi(int(at_time / SKIN_BAND_SECONDS), 0, SKIN_BANDS.size() - 1)


static func skin_band_at(at_time: float) -> Array:
	return SKIN_BANDS[skin_band_index(at_time)][1]


# Skills nonsense bem-humoradas (pedido do Lucas 30/12): mesmas mecânicas,
# nomes e cara engraçados. Lista completa + próximas ideias nas notas.
static func upgrade_catalog() -> Array[Dictionary]:
	return [
		{"id": "damage", "title": "Papelão com Fita Crepe", "desc": "Reforça a Espada de Papelão: +25% de dano"},
		{"id": "attack_speed", "title": "Café Expresso Duplo", "desc": "Ataca 18% mais rápido (sem açúcar)"},
		{"id": "move_speed", "title": "Chinelo de Corrida", "desc": "+12% de velocidade, sem perder o chinelo"},
		{"id": "max_hp", "title": "Barriga de Churrasco", "desc": "+30 de vida máxima e cura 30"},
		{"id": "regen", "title": "Marmita da Vó", "desc": "+0,8 de regeneração por segundo, com farofa"},
		{"id": "magnet", "title": "Ímã de Geladeira", "desc": "+45% de raio de coleta (gruda até boleto)"},
		{"id": "range", "title": "Braço de Vassoura", "desc": "+22% de alcance da espada de papelão"},
		{"id": "crit", "title": "Olho de Sogra", "desc": "+8% de chance de crítico (dano x1,8, número vermelho)"},
		{"id": "arrows", "title": "Palito de Dente Voador", "desc": "Habilidade: palitos automáticos no inimigo mais próximo (sobe de nível ao repetir)"},
		{"id": "nova", "title": "Odor Silencioso", "desc": "Habilidade: nuvem verde em área ao redor do Mestre. Ninguém confessa (sobe de nível ao repetir)"},
		{"id": "orbit", "title": "Tampa de Panela Giratória", "desc": "Habilidade: tampas girando ao redor do Mestre, barulho incluso (sobe de nível ao repetir)"},
		{"id": "heal", "title": "Suco de Beterraba", "desc": "Cura 40% da vida agora. Faz careta, mas funciona"},
	]


# Cor/tamanho do número de dano: cresce e esquenta com o valor; crítico é
# o maior e vermelho-laranja, para o jogador ver que está critando.
static func damage_popup_style(amount: float, crit: bool) -> Array:
	if crit:
		return [Color(1.0, 0.32, 0.12), 27]
	if amount >= 90.0:
		return [Color(1.0, 0.55, 0.15), 22]
	if amount >= 40.0:
		return [Color(1.0, 0.85, 0.25), 19]
	return [Color(1, 0.95, 0.75), 17]


func _expedition_state() -> Node:
	# Via get_node (não o identificador do autoload) para o script
	# compilar também nos smoke tests headless em modo --script.
	return get_node("/root/ExpeditionState")


# ---------- setup ----------

func _ready() -> void:
	rng.randomize()
	_world = Node2D.new()
	_world.y_sort_enabled = true
	add_child(_world)
	_fx = Node2D.new()
	_fx.z_index = 50
	add_child(_fx)
	camera = Camera2D.new()
	add_child(camera)
	camera.make_current()
	for i in 8:
		var p := AudioStreamPlayer.new()
		p.volume_db = -14.0
		add_child(p)
		_sfx_players.append(p)
	for mode in MUSIC:
		var mp := AudioStreamPlayer.new()
		var stream: AudioStream = load(MUSIC[mode])
		if stream is AudioStreamOggVorbis:
			stream.loop = true
		mp.stream = stream
		mp.volume_db = -60.0
		add_child(mp)
		_music_players[mode] = mp
	_build_hero()
	_build_ui()
	_show_menu()
	queue_redraw()


func _draw() -> void:
	# Chão da arena: grade simples, sem depender de tileset.
	draw_rect(ARENA, Color(0.13, 0.16, 0.13))
	var step := 80.0
	var line := Color(1, 1, 1, 0.045)
	var x := ARENA.position.x
	while x <= ARENA.end.x:
		draw_line(Vector2(x, ARENA.position.y), Vector2(x, ARENA.end.y), line, 1.0)
		x += step
	var y := ARENA.position.y
	while y <= ARENA.end.y:
		draw_line(Vector2(ARENA.position.x, y), Vector2(ARENA.end.x, y), line, 1.0)
		y += step
	draw_rect(ARENA, Color(0.75, 0.65, 0.35, 0.8), false, 4.0)


func _make_sprite(path: String, scale_factor: float) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = load(path)
	s.hframes = 4
	s.vframes = 7
	s.scale = Vector2.ONE * scale_factor
	s.offset = Vector2(0, -8)
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	return s


## Animação direcional reutilizando o layout do HumanoidBase:
## walk_down [4,8,12,8], walk_side [7,11,15,11], walk_up [5,9,13,9].
## (Antes ciclavam os frames 0-3, que são direções — o boneco "girava".)
static func walk_frames(dir: Vector2) -> Array:
	if absf(dir.y) >= absf(dir.x):
		return [4, 8, 12, 8] if dir.y >= 0.0 else [5, 9, 13, 9]
	return [7, 11, 15, 11]


func _animate_walk(sprite: Sprite2D, dir: Vector2, walk_time: float) -> void:
	var frames := walk_frames(dir)
	sprite.frame = frames[int(walk_time) % 4]
	if absf(dir.x) > absf(dir.y):
		sprite.flip_h = dir.x < 0.0


func _build_hero() -> void:
	hero_node = Node2D.new()
	var shadow := Polygon2D.new()
	shadow.polygon = PackedVector2Array([
		Vector2(-14, 0), Vector2(14, 0), Vector2(10, 5), Vector2(-10, 5)])
	shadow.color = Color(0, 0, 0, 0.35)
	hero_node.add_child(shadow)
	hero_sprite = _make_sprite(HERO_TEXTURE, 3.0)
	hero_node.add_child(hero_sprite)
	_world.add_child(hero_node)


# ---------- UI ----------

func _label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	return l


func _panel() -> PanelContainer:
	var p := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.09, 0.11, 0.94)
	style.border_color = Color(0.75, 0.65, 0.35)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(20)
	p.add_theme_stylebox_override("panel", style)
	return p


# Centraliza painel de verdade: âncoras no centro do viewport e offsets
# simétricos (+- metade do tamanho). set_anchors_preset + position antes de
# entrar na árvore deixava offsets -470/-470 num painel invisível, e ele
# abria cortado no canto superior esquerdo (playtest 30/12).
func _center_panel(panel: PanelContainer, panel_size: Vector2) -> void:
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.custom_minimum_size = panel_size
	panel.offset_left = -panel_size.x / 2.0
	panel.offset_top = -panel_size.y / 2.0
	panel.offset_right = panel_size.x / 2.0
	panel.offset_bottom = panel_size.y / 2.0


func _button(text: String, size: int = 20) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.custom_minimum_size = Vector2(220, 52)
	return b


func _build_ui() -> void:
	_hud = CanvasLayer.new()
	add_child(_hud)

	_xp_bar = ProgressBar.new()
	_xp_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_xp_bar.custom_minimum_size = Vector2(0, 22)
	_xp_bar.show_percentage = false
	_hud.add_child(_xp_bar)

	_status_label = _label("", 20)
	_status_label.position = Vector2(16, 30)
	_hud.add_child(_status_label)

	_hp_bar = ProgressBar.new()
	_hp_bar.position = Vector2(16, 62)
	_hp_bar.custom_minimum_size = Vector2(260, 18)
	_hp_bar.show_percentage = false
	_hud.add_child(_hp_bar)

	_build_label = _label("", 15)
	_build_label.position = Vector2(16, 86)
	_hud.add_child(_build_label)

	var speed_btn := _button("Velocidade 1x", 16)
	speed_btn.custom_minimum_size = Vector2(150, 40)
	speed_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	speed_btn.position = Vector2(-166, 30)
	speed_btn.pressed.connect(func() -> void:
		game_speed = 2.0 if game_speed == 1.0 else 1.0
		speed_btn.text = "Velocidade %dx" % int(game_speed))
	_hud.add_child(speed_btn)

	# Menu inicial
	_menu_panel = _panel()
	_center_panel(_menu_panel, Vector2(560, 460))
	var menu_box := VBoxContainer.new()
	menu_box.add_theme_constant_override("separation", 14)
	_menu_panel.add_child(menu_box)
	var title := _label("TheRPGProject — Survivors", 34)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	menu_box.add_child(title)
	var intro := _label("O Mestre aposentado luta sozinho (idle). Você decide a build:\ncoleta de XP, upgrade 1 de 3 a cada nível e postura.\nSobreviva à horda o máximo que conseguir.", 17)
	intro.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	menu_box.add_child(intro)
	menu_box.add_child(_label("Postura:  cauteloso  ←→  agressivo", 16))
	_posture_slider = HSlider.new()
	_posture_slider.min_value = -1.0
	_posture_slider.max_value = 1.0
	_posture_slider.step = 0.1
	_posture_slider.value = 0.0
	_posture_slider.value_changed.connect(func(v: float) -> void: posture = v)
	menu_box.add_child(_posture_slider)
	var play := _button("▶  Começar a run (Mestre)", 24)
	play.pressed.connect(start_run)
	menu_box.add_child(play)
	var old := _button("Modos antigos (time de 4 / dungeon)", 16)
	old.pressed.connect(func() -> void:
		get_tree().change_scene_to_file(OLD_MODES_SCENE))
	menu_box.add_child(old)
	_hud.add_child(_menu_panel)

	# Escolha de upgrade
	_levelup_panel = _panel()
	_center_panel(_levelup_panel, Vector2(940, 300))
	var lv_box := VBoxContainer.new()
	lv_box.add_theme_constant_override("separation", 14)
	_levelup_panel.add_child(lv_box)
	var lv_title := _label("Nível alcançado! Escolha 1 upgrade", 28)
	lv_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lv_box.add_child(lv_title)
	_levelup_box = HBoxContainer.new()
	_levelup_box.add_theme_constant_override("separation", 14)
	_levelup_box.alignment = BoxContainer.ALIGNMENT_CENTER
	lv_box.add_child(_levelup_box)
	_levelup_panel.visible = false
	_hud.add_child(_levelup_panel)

	# Fim de run
	_gameover_panel = _panel()
	_center_panel(_gameover_panel, Vector2(520, 420))
	var go_box := VBoxContainer.new()
	go_box.add_theme_constant_override("separation", 14)
	_gameover_panel.add_child(go_box)
	var go_title := _label("O Mestre foi resgatado!", 30)
	go_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	go_box.add_child(go_title)
	_gameover_label = _label("", 20)
	_gameover_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	go_box.add_child(_gameover_label)
	var again := _button("↻  Nova run", 24)
	again.pressed.connect(start_run)
	go_box.add_child(again)
	var back := _button("Menu", 18)
	back.pressed.connect(_show_menu)
	go_box.add_child(back)
	_gameover_panel.visible = false
	_hud.add_child(_gameover_panel)


func _show_menu() -> void:
	state = RunState.MENU
	_set_music_mode("off")
	_clear_run_entities()
	_menu_panel.visible = true
	_levelup_panel.visible = false
	_gameover_panel.visible = false
	hero_pos = Vector2.ZERO
	hero_node.position = hero_pos
	camera.position = hero_pos
	_update_hud()


func start_run() -> void:
	_clear_run_entities()
	hp = 120.0
	max_hp = 120.0
	damage = 24.0
	attack_interval = 0.7
	attack_range = 112.0
	move_speed = 168.0
	magnet_radius = 110.0
	regen = 0.5
	crit_chance = CRIT_BASE_CHANCE
	arrows_level = 0
	nova_level = 0
	orbit_level = 0
	run_time = 0.0
	level = 1
	xp = 0
	kills = 0
	coins_run = 0
	_spawn_timer = 0.4
	_skin_band = 0
	_elite_timer = 90.0
	_pending_levels = 0
	hero_pos = Vector2.ZERO
	hero_vel = Vector2.ZERO
	facing = Vector2.RIGHT
	hero_sprite.modulate = Color.WHITE
	_menu_panel.visible = false
	_gameover_panel.visible = false
	_levelup_panel.visible = false
	state = RunState.PLAYING
	_set_music_mode("normal")
	# Primeiros inimigos já na tela: ação desde o segundo 1.
	for i in 6:
		_spawn_enemy()
	_update_hud()


func _clear_run_entities() -> void:
	for list in [enemies, projectiles, pickups, particles, popups, slashes]:
		for item in list:
			if is_instance_valid(item.get("node")):
				item["node"].queue_free()
		list.clear()
	for n in _orbit_nodes:
		n.queue_free()
	_orbit_nodes.clear()


# ---------- loop ----------

func _process(delta: float) -> void:
	_sfx_cooldown = maxf(_sfx_cooldown - delta, 0.0)
	_update_music(delta)
	if state != RunState.PLAYING:
		return
	var dt := delta * game_speed
	run_time += dt
	_update_spawning(dt)
	_update_hero(dt)
	_update_weapons(dt)
	_update_enemies(dt)
	_update_projectiles(dt)
	_update_pickups(dt)
	_update_fx(dt)
	camera.position = hero_pos
	if _shake > 0.0:
		_shake = maxf(_shake - dt * 30.0, 0.0)
		camera.offset = Vector2(rng.randf_range(-_shake, _shake),
			rng.randf_range(-_shake, _shake))
	else:
		camera.offset = Vector2.ZERO
	_update_hud()


func _update_spawning(dt: float) -> void:
	# Troca de faixa de skins: aviso visual para o jogador perceber a
	# progressão ("cheguei num nível com inimigos diferentes").
	var band := skin_band_index(run_time)
	if band != _skin_band:
		_skin_band = band
		_popup(hero_pos + Vector2(0, -70), "Novos inimigos!",
			Color(0.65, 0.9, 1.0), 26)
	_spawn_timer -= dt
	if _spawn_timer <= 0.0:
		_spawn_timer = spawn_interval(run_time)
		for i in spawn_batch(run_time):
			if enemies.size() < MAX_ALIVE:
				_spawn_enemy()
	_elite_timer -= dt
	if _elite_timer <= 0.0:
		_elite_timer = 60.0
		_spawn_enemy(true)
		_set_music_mode("elite")
		_popup(hero_pos + Vector2(0, -70), "ELITE!", Color(1, 0.55, 0.2), 30)


func _enemy_kind() -> String:
	var roll := rng.randf()
	if run_time > 150.0 and roll < 0.14:
		return "brute"
	if run_time > 60.0 and roll < 0.38:
		return "spirit"
	if roll < 0.62:
		return "skeleton"
	return "demon"


func _spawn_enemy(elite: bool = false) -> void:
	var kind := "brute" if elite else _enemy_kind()
	var angle := rng.randf() * TAU
	var dist := rng.randf_range(560.0, 720.0)
	var pos := hero_pos + Vector2.from_angle(angle) * dist
	pos.x = clampf(pos.x, ARENA.position.x + 30, ARENA.end.x - 30)
	pos.y = clampf(pos.y, ARENA.position.y + 30, ARENA.end.y - 30)
	var base: Dictionary = {
		"skeleton": {"hp": 10.0, "speed": 78.0, "dmg": 7.0, "xp": 1, "r": 16.0},
		"demon": {"hp": 19.0, "speed": 62.0, "dmg": 10.0, "xp": 1, "r": 18.0},
		"spirit": {"hp": 14.0, "speed": 105.0, "dmg": 9.0, "xp": 2, "r": 15.0},
		"brute": {"hp": 80.0, "speed": 46.0, "dmg": 18.0, "xp": 4, "r": 24.0},
	}[kind]
	var node := Node2D.new()
	node.position = pos
	var skin := _enemy_skin()
	var sprite := _make_sprite(
		"res://project/assets/Characters/%s/SpriteSheet.png" % skin,
		5.2 if elite else 2.7)
	if elite:
		sprite.modulate = Color(1.25, 0.8, 0.8)
	node.add_child(sprite)
	_world.add_child(node)
	var hp_value: float = base["hp"] * enemy_hp_scale(run_time) * (4.5 if elite else 1.0)
	enemies.append({
		"node": node, "sprite": sprite, "kind": kind, "skin": skin, "pos": pos,
		"hp": hp_value, "max_hp": hp_value,
		"speed": base["speed"] * rng.randf_range(0.88, 1.12) * (1.0 + minf(run_time / 550.0, 0.5)),
		"dmg": base["dmg"] * enemy_damage_scale(run_time) * (1.4 if elite else 1.0),
		"xp": base["xp"] * (12 if elite else 1), "radius": base["r"] * (1.9 if elite else 1.0),
		"kb": Vector2.ZERO, "flash": 0.0, "hit_cooldown": 0.0,
		"elite": elite, "walk": rng.randf() * 10.0,
	})


# Skin sorteada só DENTRO da faixa fixa vigente (2 skins no começo, no
# máximo 4 depois; o conjunto troca inteiro a cada 60s). O tipo do
# inimigo define status, não a aparência; elite usa a mesma faixa.
func _enemy_skin() -> String:
	var band := skin_band_at(run_time)
	return band[rng.randi() % band.size()]


func _nearest_enemy(from: Vector2, max_dist: float = INF) -> Dictionary:
	var best: Dictionary = {}
	var best_d := max_dist
	for e in enemies:
		var d: float = from.distance_to(e["pos"])
		if d < best_d:
			best_d = d
			best = e
	return best


func _update_hero(dt: float) -> void:
	# Steering idle: atração por XP/moedas + repulsão da horda.
	# Postura agressiva tolera ficar cercado; cautelosa foge mais cedo.
	var desired := Vector2.ZERO
	var nearest_pickup: Dictionary = {}
	var nearest_d := INF
	for p in pickups:
		var d: float = hero_pos.distance_to(p["pos"])
		if d < nearest_d:
			nearest_d = d
			nearest_pickup = p
	if not nearest_pickup.is_empty():
		desired += (nearest_pickup["pos"] - hero_pos).normalized() * 1.15
	var flee_radius := lerpf(175.0, 90.0, (posture + 1.0) / 2.0)
	if hp / max_hp < 0.3:
		flee_radius *= 1.35
	var threat := Vector2.ZERO
	var threat_count := 0
	for e in enemies:
		var offset: Vector2 = hero_pos - e["pos"]
		var d := offset.length()
		if d < flee_radius and d > 0.01:
			threat += offset.normalized() * (1.0 - d / flee_radius)
			threat_count += 1
	if threat_count > 0:
		desired += threat.normalized() * lerpf(1.7, 0.85, (posture + 1.0) / 2.0)
	if desired.length() < 0.1:
		# Sem XP no chão e sem ameaça: patrulha em direção ao inimigo
		# mais próximo para a ação não parar.
		var target := _nearest_enemy(hero_pos)
		if not target.is_empty():
			desired = (target["pos"] - hero_pos).normalized() * 0.7
	# Evita grudar nas bordas da arena.
	var margin := 140.0
	if hero_pos.x < ARENA.position.x + margin:
		desired.x += 1.2
	elif hero_pos.x > ARENA.end.x - margin:
		desired.x -= 1.2
	if hero_pos.y < ARENA.position.y + margin:
		desired.y += 1.2
	elif hero_pos.y > ARENA.end.y - margin:
		desired.y -= 1.2
	if desired.length() > 0.05:
		hero_vel = hero_vel.lerp(desired.normalized() * move_speed, clampf(dt * 6.0, 0, 1))
	else:
		hero_vel = hero_vel.lerp(Vector2.ZERO, clampf(dt * 6.0, 0, 1))
	hero_pos += hero_vel * dt
	hero_pos.x = clampf(hero_pos.x, ARENA.position.x + 24, ARENA.end.x - 24)
	hero_pos.y = clampf(hero_pos.y, ARENA.position.y + 24, ARENA.end.y - 24)
	hero_node.position = hero_pos
	if hero_vel.length() > 12.0:
		_walk_time += dt * 9.0
		_animate_walk(hero_sprite, hero_vel, _walk_time)
	var target := _nearest_enemy(hero_pos, attack_range * 1.6)
	if not target.is_empty():
		facing = (target["pos"] - hero_pos).normalized()
	elif hero_vel.length() > 12.0:
		facing = hero_vel.normalized()
	if regen > 0.0:
		hp = minf(hp + regen * dt, max_hp)
	_hurt_flash = maxf(_hurt_flash - dt, 0.0)
	hero_sprite.modulate = Color(1.6, 0.55, 0.55) if _hurt_flash > 0.0 else Color.WHITE


func _update_weapons(dt: float) -> void:
	_attack_timer -= dt
	if _attack_timer <= 0.0:
		var target := _nearest_enemy(hero_pos, attack_range)
		if not target.is_empty():
			_attack_timer = attack_interval
			_sword_swing()
		else:
			_attack_timer = 0.08
	if arrows_level > 0:
		_arrows_timer -= dt
		if _arrows_timer <= 0.0:
			_arrows_timer = maxf(1.5 - arrows_level * 0.12, 0.55)
			_fire_arrows()
	if nova_level > 0:
		_nova_timer -= dt
		if _nova_timer <= 0.0:
			_nova_timer = maxf(4.2 - nova_level * 0.3, 2.0)
			_cast_nova()
	if orbit_level > 0:
		_orbit_angle += dt * 2.6
		_update_orbit(dt)


func _sword_swing() -> void:
	_play_sfx("slash", rng.randf_range(0.92, 1.12))
	var arc := deg_to_rad(115.0)
	var hit_any := false
	for e in enemies.duplicate():
		var offset: Vector2 = e["pos"] - hero_pos
		if offset.length() <= attack_range + e["radius"] \
				and absf(facing.angle_to(offset.normalized())) <= arc / 2.0:
			_damage_enemy(e, damage, offset.normalized() * 190.0)
			hit_any = true
	if hit_any:
		_shake = maxf(_shake, 2.2)
	# Visual do arco.
	var poly := Polygon2D.new()
	var points := PackedVector2Array([Vector2.ZERO])
	for i in 9:
		var a := facing.angle() - arc / 2.0 + arc * float(i) / 8.0
		points.append(Vector2.from_angle(a) * attack_range)
	poly.polygon = points
	poly.color = Color(1, 0.92, 0.6, 0.18)
	poly.position = hero_pos
	_fx.add_child(poly)
	slashes.append({"node": poly, "life": 0.16})
	# Asset de slash (o mesmo dos ataques normais antigos), animado.
	var slash := Sprite2D.new()
	slash.texture = load(SLASH_TEXTURE)
	slash.hframes = 4
	slash.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	slash.scale = Vector2.ONE * (attack_range / 26.0)
	slash.position = hero_pos + facing * attack_range * 0.55 + Vector2(0, -14)
	slash.rotation = facing.angle()
	slash.modulate = Color(1.1, 0.9, 0.62) # papelão reforçado
	_fx.add_child(slash)
	slashes.append({"node": slash, "life": 0.18, "frames": 4, "max_life": 0.18})


func _fire_arrows() -> void:
	var sorted := enemies.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return hero_pos.distance_squared_to(a["pos"]) < hero_pos.distance_squared_to(b["pos"]))
	var count := mini(1 + arrows_level, sorted.size())
	for i in count:
		var target: Dictionary = sorted[i]
		var dir: Vector2 = (target["pos"] - hero_pos).normalized()
		var node := Sprite2D.new()
		node.texture = load(ARROW_TEXTURE)
		node.scale = Vector2.ONE * 1.35
		node.modulate = Color(1.25, 1.05, 0.65) # palito de dente amadeirado
		node.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		node.position = hero_pos + Vector2(0, -18)
		node.rotation = dir.angle() + PI / 4.0 # asset da flecha aponta na diagonal NE
		_fx.add_child(node)
		projectiles.append({
			"node": node, "pos": node.position, "vel": dir * 520.0,
			"damage": 10.0 + arrows_level * 6.0, "pierce": arrows_level / 2,
			"life": 1.6, "hit": {},
		})


func _cast_nova() -> void:
	# Odor Silencioso: nuvem verde que se espalha. Ninguém confessa.
	_play_sfx("odor", rng.randf_range(0.55, 0.7))
	var radius := 130.0 + nova_level * 22.0
	var dmg := 14.0 + nova_level * 11.0
	for e in enemies.duplicate():
		var offset: Vector2 = e["pos"] - hero_pos
		if offset.length() <= radius + e["radius"]:
			_damage_enemy(e, dmg, offset.normalized() * 260.0)
	var ring := Polygon2D.new()
	var points := PackedVector2Array()
	for i in 33:
		points.append(Vector2.from_angle(TAU * float(i) / 32.0) * radius)
	ring.polygon = points
	ring.color = Color(0.45, 0.95, 0.35, 0.20)
	ring.position = hero_pos
	_fx.add_child(ring)
	slashes.append({"node": ring, "life": 0.3})
	# Círculo mágico expandindo até o raio da explosão, com fade.
	var circle := Sprite2D.new()
	circle.texture = load(NOVA_TEXTURE)
	circle.hframes = 4
	circle.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	circle.position = hero_pos
	circle.modulate = Color(0.55, 1.25, 0.45)
	_fx.add_child(circle)
	slashes.append({"node": circle, "life": 0.38, "frames": 4,
		"max_life": 0.38, "grow_to": radius * 2.0 / 32.0})
	_burst(hero_pos, Color(0.55, 0.95, 0.4), 16)
	_shake = maxf(_shake, 3.0)


func _update_orbit(dt: float) -> void:
	var count := 1 + orbit_level
	while _orbit_nodes.size() < count:
		var blade := Sprite2D.new()
		blade.texture = load(SHURIKEN_TEXTURE)
		blade.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		blade.modulate = Color(1.2, 1.2, 1.25) # tampa de panela de alumínio
		blade.scale = Vector2.ONE * 2.6
		_fx.add_child(blade)
		_orbit_nodes.append(blade)
	while _orbit_nodes.size() > count:
		_orbit_nodes.pop_back().queue_free()
	var radius := 78.0 + orbit_level * 8.0
	for i in _orbit_nodes.size():
		var a := _orbit_angle + TAU * float(i) / float(count)
		var pos := hero_pos + Vector2.from_angle(a) * radius
		_orbit_nodes[i].position = pos
		_orbit_nodes[i].rotation += dt * 14.0 # shuriken girando no próprio eixo
		for e in enemies.duplicate():
			if pos.distance_to(e["pos"]) <= 26.0 + e["radius"] \
					and e.get("orbit_cooldown", 0.0) <= 0.0:
				e["orbit_cooldown"] = 0.45
				_damage_enemy(e, 9.0 + orbit_level * 6.0,
					(e["pos"] - hero_pos).normalized() * 150.0)


func _update_enemies(dt: float) -> void:
	for e in enemies:
		e["flash"] = maxf(e["flash"] - dt, 0.0)
		e["hit_cooldown"] = maxf(e["hit_cooldown"] - dt, 0.0)
		e["orbit_cooldown"] = maxf(e.get("orbit_cooldown", 0.0) - dt, 0.0)
		var to_hero: Vector2 = hero_pos - e["pos"]
		var dir := to_hero.normalized() if to_hero.length() > 0.01 else Vector2.ZERO
		e["kb"] = e["kb"].lerp(Vector2.ZERO, clampf(dt * 7.0, 0, 1))
		e["pos"] += (dir * e["speed"] + e["kb"]) * dt
	# Separação simples para a horda não virar um ponto só.
	for i in enemies.size():
		for j in range(i + 1, enemies.size()):
			var a: Dictionary = enemies[i]
			var b: Dictionary = enemies[j]
			var offset: Vector2 = b["pos"] - a["pos"]
			var min_d: float = (a["radius"] + b["radius"]) * 0.8
			var d := offset.length()
			if d > 0.01 and d < min_d:
				var push := offset.normalized() * (min_d - d) * 0.5
				a["pos"] -= push
				b["pos"] += push
	for e in enemies:
		e["node"].position = e["pos"]
		e["walk"] += dt * 8.0
		_animate_walk(e["sprite"], hero_pos - e["pos"], e["walk"])
		e["sprite"].modulate = Color(3.0, 3.0, 3.0) if e["flash"] > 0.0 \
			else (Color(1.25, 0.8, 0.8) if e["elite"] else Color.WHITE)
		# Dano por contato (estilo Vampire Survivors).
		if e["hit_cooldown"] <= 0.0 \
				and hero_pos.distance_to(e["pos"]) <= e["radius"] + 17.0:
			e["hit_cooldown"] = 0.55
			_damage_hero(e["dmg"])


func _damage_hero(amount: float) -> void:
	if state != RunState.PLAYING:
		return
	hp -= amount
	_hurt_flash = 0.18
	_shake = maxf(_shake, 4.0)
	_play_sfx("hit", rng.randf_range(0.85, 1.0))
	_popup(hero_pos + Vector2(0, -52), "-%d" % int(round(amount)), Color(1, 0.4, 0.35), 20)
	if hp <= 0.0:
		hp = 0.0
		_end_run()


func _damage_enemy(e: Dictionary, amount: float, knockback: Vector2) -> void:
	if not enemies.has(e):
		return
	var crit := rng.randf() < crit_chance
	if crit:
		amount *= CRIT_MULTIPLIER
	e["hp"] -= amount
	e["flash"] = 0.13 # blink branco ao tomar dano
	e["kb"] += knockback
	var style := damage_popup_style(amount, crit)
	_popup(e["pos"] + Vector2(rng.randf_range(-8, 8), -34),
		str(int(round(amount))) + ("!" if crit else ""), style[0], style[1])
	if crit:
		_play_sfx("hit", rng.randf_range(1.4, 1.6))
	if e["hp"] <= 0.0:
		_kill_enemy(e)


func _kill_enemy(e: Dictionary) -> void:
	enemies.erase(e)
	kills += 1
	_burst(e["pos"], Color(0.85, 0.3, 0.3), 14 if e["elite"] else 7)
	_drop_pickup("xp", e["pos"], e["xp"])
	if e["elite"] or rng.randf() < 0.16:
		_drop_pickup("coin", e["pos"] + Vector2(10, 6), 5 if e["elite"] else 1)
	if e["elite"]:
		_shake = maxf(_shake, 6.0)
		_drop_pickup("xp", e["pos"] + Vector2(-14, 0), 8)
		if not enemies.any(func(other: Dictionary) -> bool: return other["elite"]):
			_set_music_mode("normal")
	e["node"].queue_free()


func _drop_pickup(kind: String, pos: Vector2, value: int) -> void:
	# Gema por tipo/valor: verde comum, amarela vale mais, roxa de elite.
	var node := Sprite2D.new()
	node.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if kind == "xp":
		if value >= 8:
			node.texture = load(GEM_TEXTURES["elite"])
			node.scale = Vector2.ONE * 1.9
		elif value >= 3:
			node.texture = load(GEM_TEXTURES["rich"])
			node.scale = Vector2.ONE * 1.5
		else:
			node.texture = load(GEM_TEXTURES["common"])
			node.scale = Vector2.ONE * 1.15
	else:
		node.texture = load(GEM_TEXTURES["coin"])
		node.modulate = Color(1.3, 1.05, 0.45)
		node.scale = Vector2.ONE * 1.1
	node.position = pos
	_world.add_child(node)
	pickups.append({"node": node, "kind": kind, "pos": pos, "value": value,
		"vel": Vector2(rng.randf_range(-40, 40), rng.randf_range(-70, -20))})


func _update_pickups(dt: float) -> void:
	for p in pickups.duplicate():
		var offset: Vector2 = hero_pos - p["pos"]
		var d := offset.length()
		if d < magnet_radius:
			p["vel"] = p["vel"].lerp(offset.normalized() * 560.0, clampf(dt * 10.0, 0, 1))
		else:
			p["vel"] = p["vel"].lerp(Vector2.ZERO, clampf(dt * 5.0, 0, 1))
		p["pos"] += p["vel"] * dt
		p["node"].position = p["pos"]
		if d < 26.0:
			pickups.erase(p)
			p["node"].queue_free()
			if p["kind"] == "xp":
				_gain_xp(p["value"])
			else:
				coins_run += p["value"]
				_play_sfx("coin", rng.randf_range(1.1, 1.4))


func _gain_xp(amount: int) -> void:
	xp += amount
	while xp >= xp_needed(level):
		xp -= xp_needed(level)
		level += 1
		_pending_levels += 1
	if _pending_levels > 0 and state == RunState.PLAYING:
		_open_levelup()


func _open_levelup() -> void:
	state = RunState.LEVELUP
	_play_levelup_sfx()
	_burst(hero_pos, Color(1, 0.9, 0.4), 22)
	# Remove na hora (não queue_free): botões antigos ainda no container no
	# mesmo frame apertam os novos, o autowrap explode a altura mínima e o
	# painel estica para fora da tela sem nunca encolher (bug playtest 30/12).
	for child in _levelup_box.get_children():
		_levelup_box.remove_child(child)
		child.queue_free()
	var catalog := upgrade_catalog()
	catalog.shuffle()
	for i in mini(3, catalog.size()):
		var up: Dictionary = catalog[i]
		var title: String = up["title"]
		if up["id"] == "arrows" and arrows_level > 0:
			title += " nv.%d" % (arrows_level + 1)
		elif up["id"] == "nova" and nova_level > 0:
			title += " nv.%d" % (nova_level + 1)
		elif up["id"] == "orbit" and orbit_level > 0:
			title += " nv.%d" % (orbit_level + 1)
		var id: String = up["id"]
		var b := _upgrade_card(id, title, up["desc"])
		b.pressed.connect(func() -> void: _choose_upgrade(id))
		_levelup_box.add_child(b)
	_levelup_panel.visible = true
	# Painel sempre do mesmo tamanho e centrado de verdade a cada abertura:
	# âncoras no centro + offsets simétricos, sem depender de position/size
	# (que brigavam com as âncoras e jogavam o painel para o canto).
	_center_panel(_levelup_panel, _levelup_panel.get_combined_minimum_size())
	_update_hud()


# Cartão de upgrade: ícone em cima, título e descrição embaixo, tudo dentro
# do botão com tamanho fixo — sem depender do layout ícone+texto do Button.
func _upgrade_card(id: String, title: String, desc: String) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(280, 190)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 14
	box.offset_top = 12
	box.offset_right = -14
	box.offset_bottom = -12
	box.add_theme_constant_override("separation", 8)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(box)
	if UPGRADE_ICONS.has(id):
		var icon := TextureRect.new()
		icon.texture = load(UPGRADE_ICONS[id])
		icon.custom_minimum_size = Vector2(56, 56)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(icon)
	var title_label := _label(title, 20)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(title_label)
	var desc_label := _label(desc, 15)
	desc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(desc_label)
	return b


func _choose_upgrade(id: String) -> void:
	apply_upgrade(id)
	_pending_levels -= 1
	_levelup_panel.visible = false
	if _pending_levels > 0:
		_open_levelup()
	else:
		state = RunState.PLAYING
	_update_hud()


func apply_upgrade(id: String) -> void:
	match id:
		"damage":
			damage *= 1.25
		"attack_speed":
			attack_interval = maxf(attack_interval * 0.82, 0.22)
		"move_speed":
			move_speed *= 1.12
		"max_hp":
			max_hp += 30.0
			hp = minf(hp + 30.0, max_hp)
		"regen":
			regen += 0.8
		"magnet":
			magnet_radius *= 1.45
		"range":
			attack_range *= 1.22
		"crit":
			crit_chance = minf(crit_chance + 0.08, 0.60)
		"arrows":
			arrows_level += 1
		"nova":
			nova_level += 1
		"orbit":
			orbit_level += 1
		"heal":
			hp = minf(hp + max_hp * 0.4, max_hp)


func _update_projectiles(dt: float) -> void:
	for p in projectiles.duplicate():
		p["life"] -= dt
		p["pos"] += p["vel"] * dt
		p["node"].position = p["pos"]
		var dead: bool = p["life"] <= 0.0
		if not dead:
			for e in enemies.duplicate():
				if p["hit"].has(e) or p["pos"].distance_to(e["pos"]) > e["radius"] + 8.0:
					continue
				p["hit"][e] = true
				_damage_enemy(e, p["damage"], p["vel"].normalized() * 120.0)
				if p["pierce"] > 0:
					p["pierce"] -= 1
				else:
					dead = true
				break
		if dead:
			projectiles.erase(p)
			p["node"].queue_free()


func _burst(pos: Vector2, color: Color, count: int) -> void:
	for i in count:
		var node := Polygon2D.new()
		node.polygon = PackedVector2Array([
			Vector2(-3, -3), Vector2(3, -3), Vector2(3, 3), Vector2(-3, 3)])
		node.color = color
		node.position = pos
		_fx.add_child(node)
		particles.append({"node": node, "pos": pos,
			"vel": Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(50, 210),
			"life": rng.randf_range(0.25, 0.55)})


func _popup(pos: Vector2, text: String, color: Color, size: int) -> void:
	if popups.size() > 40:
		return
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.position = pos
	_fx.add_child(l)
	popups.append({"node": l, "pos": pos, "life": 0.75})


func _update_fx(dt: float) -> void:
	for p in particles.duplicate():
		p["life"] -= dt
		p["pos"] += p["vel"] * dt
		p["vel"] = p["vel"].lerp(Vector2.ZERO, clampf(dt * 4.0, 0, 1))
		p["node"].position = p["pos"]
		p["node"].modulate.a = clampf(p["life"] * 2.2, 0, 1)
		if p["life"] <= 0.0:
			particles.erase(p)
			p["node"].queue_free()
	for p in popups.duplicate():
		p["life"] -= dt
		p["pos"] += Vector2(0, -46) * dt
		p["node"].position = p["pos"]
		p["node"].modulate.a = clampf(p["life"] * 1.8, 0, 1)
		if p["life"] <= 0.0:
			popups.erase(p)
			p["node"].queue_free()
	for s in slashes.duplicate():
		s["life"] -= dt
		s["node"].modulate.a = clampf(s["life"] * 3.0, 0, 1)
		if s.has("frames"):
			var t: float = 1.0 - clampf(s["life"] / s["max_life"], 0.0, 1.0)
			s["node"].frame = mini(int(t * s["frames"]), s["frames"] - 1)
			if s.has("grow_to"):
				var sc: float = lerpf(0.4, s["grow_to"], t)
				s["node"].scale = Vector2.ONE * sc
		if s["life"] <= 0.0:
			slashes.erase(s)
			s["node"].queue_free()


func _end_run() -> void:
	state = RunState.GAMEOVER
	_set_music_mode("normal")
	_burst(hero_pos, Color(1, 0.85, 0.4), 30)
	_expedition_state().coins_total += coins_run
	_expedition_state().total_kills += kills
	_expedition_state().expedition_number += 1
	_expedition_state().last_result = {
		"mode": "survivors", "time": run_time, "level": level,
		"kills": kills, "coins": coins_run,
	}
	var minutes := int(run_time) / 60
	var seconds := int(run_time) % 60
	_gameover_label.text = "Tempo sobrevivido: %d:%02d\nNível alcançado: %d\nInimigos derrotados: %d\nMoedas coletadas: %d\nCofrinho total: %d moedas" % [
		minutes, seconds, level, kills, coins_run, _expedition_state().coins_total]
	_gameover_panel.visible = true
	_update_hud()


# Troca o tema com crossfade (elite aparece -> tema de elite; elite morre
# ou run acaba -> tema normal; menu -> silêncio). Volume abaixo dos SFX.
func _set_music_mode(mode: String) -> void:
	_music_mode = mode
	if mode != "off" and _music_players.has(mode):
		var player: AudioStreamPlayer = _music_players[mode]
		if not player.playing:
			player.volume_db = -60.0
			player.play()


func _update_music(delta: float) -> void:
	for mode in _music_players:
		var player: AudioStreamPlayer = _music_players[mode]
		var target := MUSIC_VOLUME_DB if mode == _music_mode else -60.0
		player.volume_db = move_toward(player.volume_db, target, delta * 28.0)
		if target <= -60.0 and player.volume_db <= -59.0 and player.playing:
			player.stop()


func _play_levelup_sfx() -> void:
	# Som de level up em duas camadas e mais alto que o SFX comum.
	for entry in [["levelup", 1.0, -6.0], ["levelup_sparkle", 1.3, -11.0]]:
		var player := _sfx_players[_sfx_index]
		_sfx_index = (_sfx_index + 1) % _sfx_players.size()
		player.stream = load(SFX[entry[0]])
		player.pitch_scale = entry[1]
		player.volume_db = entry[2]
		player.play()


func _play_sfx(key: String, pitch: float = 1.0) -> void:
	if _sfx_cooldown > 0.0 and key != "levelup":
		return
	_sfx_cooldown = 0.05
	var player := _sfx_players[_sfx_index]
	_sfx_index = (_sfx_index + 1) % _sfx_players.size()
	player.stream = load(SFX[key])
	player.pitch_scale = pitch
	player.volume_db = -14.0
	player.play()


func _update_hud() -> void:
	_xp_bar.max_value = xp_needed(level)
	_xp_bar.value = xp
	_hp_bar.max_value = max_hp
	_hp_bar.value = hp
	var minutes := int(run_time) / 60
	var seconds := int(run_time) % 60
	_status_label.text = "Nv.%d   %d:%02d   Kills %d   Moedas %d   HP %d/%d" % [
		level, minutes, seconds, kills, coins_run, int(ceil(hp)), int(max_hp)]
	var parts: Array[String] = ["Papelão %d dmg / %.2fs · crit %d%%" % [
		int(round(damage)), attack_interval, int(round(crit_chance * 100.0))]]
	if arrows_level > 0:
		parts.append("Palitos nv.%d" % arrows_level)
	if nova_level > 0:
		parts.append("Odor nv.%d" % nova_level)
	if orbit_level > 0:
		parts.append("Tampas nv.%d" % orbit_level)
	_build_label.text = " · ".join(parts)
