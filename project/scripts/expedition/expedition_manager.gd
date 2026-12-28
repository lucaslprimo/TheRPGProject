class_name ExpeditionManager
extends Node2D

## Modo de jogo idle/autobattler: o mago manda o aventureiro para a dungeon,
## ele explora e luta sozinho (HeroBrain) e, quando está prestes a morrer,
## é teleportado de volta ao laboratório. Loop: laboratório (ajustar pesos)
## -> expedição automática -> resgate -> laboratório...
##
## Este modo é plugável: a cena ExpeditionLoop instancia a DungeonMap
## existente (mesmos assets/spawners do modo manual) e só troca o
## controlador do herói de teclado para utility AI. O modo manual continua
## sendo a cena DungeonMap rodada direto, sem nenhuma alteração.

const DUNGEON_SCENE := "res://project/scenes/DungeonMap.tscn"
# O theme_1.tres do template referencia uma fonte que não veio no pacote,
# então usamos só a textura nine-patch do painel dele.
const PANEL_TEXTURE_PATH := "res://template/theme/theme_1/nine_path_panel.png"
const HEART_PATH := "res://template/content/ui/heart.png"

const WEIGHT_LABELS := {
	"aggression": "Agressividade",
	"caution": "Cautela",
	"greed": "Ganância",
	"skill_use": "Uso de skill",
}

@export var rescue_floor_hp: int = 15
@export var hero_regen_delay: float = 4.0
@export var hero_regen_per_second: float = 6.0

var hero: CharacterBody2D
var brain: HeroBrain
var hero_health: HealthComponent

var _in_expedition: bool = false
var _expedition_time: float = 0.0
var _kills: int = 0
var _known_enemies: Dictionary = {}

var _lab_panel: PanelContainer
var _lab_title: Label
var _lab_result: Label
var _hud_panel: PanelContainer
var _hud_decision: Label
var _hud_scores: Label
var _hud_status: Label
var _sliders: Dictionary = {}

func _enter_tree() -> void:
	# Roda antes do _ready dos filhos: troca o controlador do herói de
	# teclado para a utility AI antes de a state machine conectar os sinais.
	var dungeon := get_node_or_null("DungeonMap")
	if dungeon == null:
		return
	# Grupos ainda não registrados no _enter_tree: busca pelo nome.
	hero = dungeon.find_child("Player", true, false) as CharacterBody2D
	if hero == null:
		push_warning("ExpeditionManager: herói não encontrado na DungeonMap")
		return
	_wire_hero_controller()
	# Neste modo os inimigos não têm range de detecção: spawnam já tendo
	# o herói como alvo. No modo manual o spawner fica com o padrão
	# desligado e vale o awareness de sempre.
	for node in dungeon.find_children("*", "", true, false):
		# Sem referenciar o tipo EnemySpawner aqui: assim não depende do
		# cache de classes globais estar atualizado.
		if "enemies_always_target_player" in node:
			node.set("enemies_always_target_player", true)
			node.set("player_target", hero)

func _wire_hero_controller() -> void:
	brain = HeroBrain.new()
	brain.name = "HeroBrain"
	brain.weights = ExpeditionState.weights.duplicate()
	hero.add_child(brain)
	hero_health = hero.get_node("HealthComponent") as HealthComponent
	brain.setup(hero, hero_health, hero.get_node("EquipmentCtrl") as EquipmentController)

	# Os quatro pontos que consomem intenções passam a ouvir o cérebro,
	# exatamente como ouviam o teclado no modo manual.
	(hero.get_node("StateMachine") as StateMachine).input_handler = brain
	hero.get_node("AnimCtrl").set("input_hanlder", brain)
	hero.get_node("SkillManager").set("input_handler", brain)
	(hero.get_node("MainController") as MainController).controller = brain

	hero_health.regen_enabled = true
	hero_health.regen_delay = hero_regen_delay
	hero_health.regen_per_second = hero_regen_per_second
	hero_health.rescue_floor_hp = rescue_floor_hp

func _ready() -> void:
	_build_ui()
	if hero_health:
		hero_health.rescue_requested.connect(_on_rescue_requested)
	_show_lab()

func _process(delta: float) -> void:
	if _in_expedition:
		_expedition_time += delta
		_track_enemies()
		_update_hud()

# --- Loop da expedição ---

func _start_expedition() -> void:
	ExpeditionState.expedition_number += 1
	_in_expedition = true
	_expedition_time = 0.0
	_kills = 0
	_known_enemies.clear()
	_lab_panel.visible = false
	_hud_panel.visible = true
	Engine.time_scale = ExpeditionState.game_speed
	get_tree().paused = false

func _end_expedition(reason: String) -> void:
	if not _in_expedition:
		return
	_in_expedition = false
	ExpeditionState.total_kills += _kills
	ExpeditionState.last_result = {
		"reason": reason,
		"time": _expedition_time,
		"kills": _kills,
		"hp": hero_health.current_hp if hero_health else 0,
	}
	Engine.time_scale = 1.0
	# Recarrega a dungeon para a próxima expedição; pesos e histórico
	# sobrevivem no autoload ExpeditionState.
	get_tree().paused = false
	get_tree().reload_current_scene()

func _on_rescue_requested() -> void:
	_end_expedition("resgatado")

func _track_enemies() -> void:
	for enemy in get_tree().get_nodes_in_group(&"enemies"):
		if _known_enemies.has(enemy):
			continue
		_known_enemies[enemy] = true
		var health := enemy.get_node_or_null("HealthComponent") as HealthComponent
		if health and not health.died.is_connected(_on_enemy_died):
			health.died.connect(_on_enemy_died)

func _on_enemy_died() -> void:
	_kills += 1

# --- UI simples (laboratório + HUD de decisão) ---

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	_lab_panel = _make_panel(layer, Vector2(340, 90), Vector2(600, 540))
	var lab_box := VBoxContainer.new()
	lab_box.add_theme_constant_override("separation", 10)
	_lab_panel.add_child(lab_box)
	_lab_title = _make_label(lab_box, "Laboratório do Mago", 32)
	_lab_result = _make_label(lab_box, "", 18)
	_lab_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_make_label(lab_box, "Estímulos de treinamento do aventureiro:", 18)
	for key in WEIGHT_LABELS:
		_make_weight_slider(lab_box, key)
	var send := Button.new()
	send.text = "Enviar para a dungeon"
	send.custom_minimum_size = Vector2(0, 52)
	send.pressed.connect(_start_expedition)
	lab_box.add_child(send)
	var manual := Button.new()
	manual.text = "Modo manual (teclado)"
	manual.pressed.connect(func() -> void:
		Engine.time_scale = 1.0
		get_tree().paused = false
		get_tree().change_scene_to_file(DUNGEON_SCENE))
	lab_box.add_child(manual)

	_hud_panel = _make_panel(layer, Vector2(16, 16), Vector2(330, 300))
	var hud_box := VBoxContainer.new()
	hud_box.add_theme_constant_override("separation", 6)
	_hud_panel.add_child(hud_box)
	var title_row := HBoxContainer.new()
	hud_box.add_child(title_row)
	if ResourceLoader.exists(HEART_PATH):
		var heart := TextureRect.new()
		heart.texture = load(HEART_PATH)
		heart.custom_minimum_size = Vector2(24, 24)
		heart.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		title_row.add_child(heart)
	_make_label(title_row, "Mente do aventureiro", 20)
	_hud_decision = _make_label(hud_box, "Decisão: -", 18)
	_hud_scores = _make_label(hud_box, "", 15)
	_hud_status = _make_label(hud_box, "", 15)
	for key in WEIGHT_LABELS:
		_make_weight_slider(hud_box, key, true)
	var buttons := HBoxContainer.new()
	hud_box.add_child(buttons)
	var recall := Button.new()
	recall.text = "Teleportar de volta"
	recall.pressed.connect(func() -> void: _end_expedition("recolhido"))
	buttons.add_child(recall)
	var speed := Button.new()
	speed.text = "Velocidade: %dx" % int(ExpeditionState.game_speed)
	speed.pressed.connect(func() -> void:
		var speeds := [1.0, 2.0, 4.0]
		var idx := speeds.find(ExpeditionState.game_speed)
		ExpeditionState.game_speed = speeds[(idx + 1) % speeds.size()]
		Engine.time_scale = ExpeditionState.game_speed
		speed.text = "Velocidade: %dx" % int(ExpeditionState.game_speed))
	buttons.add_child(speed)

func _make_panel(parent: Node, pos: Vector2, size: Vector2) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.position = pos
	panel.size = size
	var style := StyleBoxTexture.new()
	if ResourceLoader.exists(PANEL_TEXTURE_PATH):
		style.texture = load(PANEL_TEXTURE_PATH)
		style.texture_margin_left = 12
		style.texture_margin_right = 12
		style.texture_margin_top = 12
		style.texture_margin_bottom = 12
	style.content_margin_left = 18
	style.content_margin_right = 18
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	return panel

func _make_label(parent: Node, text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label

func _make_weight_slider(parent: Node, key: String, compact: bool = false) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := _make_label(row, WEIGHT_LABELS[key], 14 if compact else 17)
	label.custom_minimum_size = Vector2(120 if compact else 170, 0)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 2.0
	slider.step = 0.05
	slider.value = ExpeditionState.weights.get(key, 1.0)
	slider.custom_minimum_size = Vector2(130 if compact else 260, 0)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)
	var value_label := _make_label(row, "%.2f" % slider.value, 14 if compact else 17)
	if not _sliders.has(key):
		_sliders[key] = []
	_sliders[key].append(slider)
	slider.value_changed.connect(func(value: float) -> void:
		ExpeditionState.weights[key] = value
		if brain:
			brain.weights[key] = value
		value_label.text = "%.2f" % value
		for other in _sliders[key]:
			if other != slider and not is_equal_approx(other.value, value):
				other.set_value_no_signal(value))

func _show_lab() -> void:
	_hud_panel.visible = false
	_lab_panel.visible = true
	get_tree().paused = true
	if ExpeditionState.last_result.is_empty():
		_lab_result.text = "Seu aventureiro aguarda ordens. Ajuste os estímulos e envie-o para explorar a dungeon. Se ele estiver prestes a morrer, você o teleporta de volta antes do fim."
	else:
		var r := ExpeditionState.last_result
		var reason_text := "teleportado de volta antes de morrer" if r.get("reason") == "resgatado" else "recolhido por você"
		_lab_result.text = "Expedição %d encerrada: ele foi %s.\nTempo na dungeon: %ds   Inimigos derrotados: %d   HP ao voltar: %d\nTotal de inimigos derrotados: %d" % [
			ExpeditionState.expedition_number, reason_text,
			int(r.get("time", 0.0)), int(r.get("kills", 0)), int(r.get("hp", 0)),
			ExpeditionState.total_kills]

func _update_hud() -> void:
	if brain == null:
		return
	_hud_decision.text = "Decisão: %s" % HeroBrain.ACTION_LABELS.get(brain.current_action, brain.current_action)
	var lines: Array[String] = []
	for action in HeroBrain.ACTION_LABELS:
		var score: float = brain.current_scores.get(action, 0.0)
		var bar := "#".repeat(clampi(int(score * 10.0), 0, 20))
		lines.append("%s %.2f %s" % [HeroBrain.ACTION_LABELS[action], score, bar])
	_hud_scores.text = "\n".join(lines)
	_hud_status.text = "Expedição %d   %ds   Abates: %d   HP: %d/%d" % [
		ExpeditionState.expedition_number, int(_expedition_time), _kills,
		hero_health.current_hp if hero_health else 0,
		hero_health.max_hp if hero_health else 0]
