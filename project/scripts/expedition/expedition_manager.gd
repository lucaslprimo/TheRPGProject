class_name ExpeditionManager
extends Node2D

## Modo de jogo idle/autobattler: o mago monta um time de aventureiros
## por classe (Archer/Warrior/Healer/Mage, ver AdventurerClass), manda
## para a dungeon e eles exploram/lutam sozinhos (HeroBrain com os
## pesos da classe). Loop: laboratório (montar o time) -> expedição
## automática -> resgate -> laboratório...
##
## Resgate com time: quem chega ao piso de HP é teleportado de volta
## INDIVIDUALMENTE e os outros continuam; a expedição termina quando
## todos forem resgatados ou o jogador teleportar o time de volta.
##
## Este modo é plugável: a cena ExpeditionLoop instancia a DungeonMap
## existente (mesmos assets/spawners do modo manual) e troca o
## controlador de cada aventureiro de teclado para utility AI. O modo
## manual continua sendo a cena DungeonMap rodada direto.

const DUNGEON_SCENE := "res://project/scenes/DungeonMap.tscn"
const PLAYER_SCENE := "res://project/scenes/Player.tscn"
# O theme_1.tres do template referencia uma fonte que não veio no pacote,
# então usamos só a textura nine-patch do painel dele.
const PANEL_TEXTURE_PATH := "res://template/theme/theme_1/nine_path_panel.png"
const HEART_PATH := "res://template/content/ui/heart.png"

const WEIGHT_LABELS := {
	"aggression": "Agressividade",
	"caution": "Cautela",
	"skill_use": "Uso de skill",
	"support": "Suporte/cura",
}

## Piso de resgate mínimo; o piso real é max(isto, 10% do HP da classe).
@export var rescue_floor_hp: int = 15
@export var hero_regen_delay: float = 4.0
@export var hero_regen_per_second: float = 8.0

## Membros do time: {body, brain, health, class_id, label, rescued}
var members: Array[Dictionary] = []
## Compatibilidade: primeiro membro / membro selecionado.
var hero: CharacterBody2D
var brain: HeroBrain
var hero_health: HealthComponent
var selected_index: int = 0

var _dungeon: Node
var _live: Node
var _spawn_origin: Vector2 = Vector2.ZERO
var _in_expedition: bool = false
var _expedition_time: float = 0.0
var _kills: int = 0
var _rescued_count: int = 0
var _known_enemies: Dictionary = {}

var _lab_panel: PanelContainer
var _lab_result: Label
var _lab_team_label: Label
var _lab_count_labels: Dictionary = {}
var _hud_panel: PanelContainer
var _hud_team_box: VBoxContainer
var _hud_rows: Array[Dictionary] = []
var _hud_decision: Label
var _hud_scores: Label
var _hud_status: Label
var _sliders: Dictionary = {}

func _enter_tree() -> void:
	# Roda antes do _ready dos filhos: troca os controladores para a
	# utility AI antes de as state machines conectarem os sinais.
	_dungeon = get_node_or_null("DungeonMap")
	if _dungeon == null:
		return
	# Grupos ainda não registrados no _enter_tree: busca pelo nome.
	var first := _dungeon.find_child("Player", true, false) as CharacterBody2D
	if first == null:
		push_warning("ExpeditionManager: herói não encontrado na DungeonMap")
		return
	_live = first.get_parent()
	_spawn_origin = first.global_position
	var classes := _validated_team_classes()
	for i in classes.size():
		_spawn_member(classes[i], first if i == 0 else null)
	_reposition_formation()
	_select_default_member()
	# Neste modo os inimigos não têm range de detecção: spawnam já
	# tendo o time como alvo (membro vivo mais perto). No modo manual
	# o spawner fica desligado e vale o awareness de sempre.
	for node in _dungeon.find_children("*", "", true, false):
		if "enemies_always_target_player" in node:
			node.set("enemies_always_target_player", true)
			node.set("player_target", hero)

func _validated_team_classes() -> Array[int]:
	var classes: Array[int] = []
	for class_id in ExpeditionState.team_classes:
		if AdventurerClass.DEFINITIONS.has(class_id) \
				and classes.size() < AdventurerClass.MAX_TEAM_SIZE:
			classes.append(class_id)
	if classes.is_empty():
		classes.append(SkinManager.SkinHumanoid.ARCHER)
	ExpeditionState.team_classes = classes.duplicate()
	return classes

## Cria um aventureiro da classe: skin, arma pré-equipada, HP e
## cérebro com os pesos da classe. `existing` reaproveita o Player
## que já vem na DungeonMap (primeiro membro).
##
## IMPORTANTE: configurar TUDO antes de o corpo entrar na árvore.
## Skin, arma inicial e controlador são consumidos no _ready dos
## filhos (HumanoidBase, MainController, SkillManager); configurar
## depois do add_child fazia o membro adicionado no laboratório
## nascer com a skin padrão (Hunter) e desarmado (unarmed, sem
## sprite de arma), porque os _ready já tinham rodado com os
## defaults da cena.
func _spawn_member(class_id: int, existing: CharacterBody2D = null) -> Dictionary:
	var def := AdventurerClass.definition(class_id)
	var body := existing
	var is_new := body == null
	if is_new:
		body = (load(PLAYER_SCENE) as PackedScene).instantiate() as CharacterBody2D
		body.name = "Adventurer_%s_%d" % [def["label"], members.size() + 1]
		body.global_position = _spawn_origin
	body.add_to_group(&"adventurers")
	body.selected_skin = def["skin"]

	var weapon := AdventurerClass.weapon(class_id)
	var main_controller := body.get_node("MainController") as MainController
	# Pré-equipado nos dois slots: nada de pegar arma do cenário.
	main_controller.starting_weapon_primary = weapon
	main_controller.starting_weapon_secondary = weapon

	var health := body.get_node("HealthComponent") as HealthComponent
	health.max_hp = def["max_hp"]
	health.current_hp = def["max_hp"]
	health.regen_enabled = true
	health.regen_delay = hero_regen_delay
	health.regen_per_second = hero_regen_per_second
	health.rescue_floor_hp = maxi(rescue_floor_hp, int(def["max_hp"]) / 10)

	var member_brain := HeroBrain.new()
	member_brain.name = "HeroBrain"
	body.add_child(member_brain)
	member_brain.apply_class(class_id)
	member_brain.setup(body, health,
		body.get_node("EquipmentCtrl") as EquipmentController)
	# Os quatro pontos que consomem intenções ouvem o cérebro,
	# exatamente como ouviam o teclado no modo manual.
	(body.get_node("StateMachine") as StateMachine).input_handler = member_brain
	body.get_node("AnimCtrl").set("input_hanlder", member_brain)
	body.get_node("SkillManager").set("input_handler", member_brain)
	main_controller.controller = member_brain

	# Sem coleta: collector desligado, a IA também não mira itens.
	(body.get_node("CollectorComponent") as Area2D).monitoring = false
	# Cajado/varinha: mira mais curta = projétil perto do valor cheio.
	if class_id in [SkinManager.SkinHumanoid.HEALER,
			SkinManager.SkinHumanoid.MAGE]:
		(body.get_node("ShootingComponent") as ShootingComponent) \
			.aiming_time_limit = 0.65

	var member := {
		"body": body, "brain": member_brain, "health": health,
		"class_id": class_id, "label": def["label"], "rescued": false,
	}
	members.append(member)
	# Só agora entra na árvore: os _ready já leem skin/arma/controlador
	# da classe. (O primeiro membro já está na cena, ainda sem _ready
	# durante o _enter_tree deste manager.)
	if is_new:
		_live.add_child(body)
	if is_inside_tree() and _lab_panel != null:
		_connect_rescue(member)
	return member

func _connect_rescue(member: Dictionary) -> void:
	var health := member["health"] as HealthComponent
	if not health.rescue_requested.is_connected(_on_member_rescue):
		health.rescue_requested.connect(_on_member_rescue.bind(member))

func _reposition_formation() -> void:
	var per_class: Dictionary = {}
	for member in members:
		if member["rescued"]:
			continue
		var class_id: int = member["class_id"]
		var dup: int = per_class.get(class_id, 0)
		per_class[class_id] = dup + 1
		var offset: Vector2 = AdventurerClass.definition(class_id)["formation_offset"]
		(member["body"] as Node2D).global_position = \
			_spawn_origin + offset + Vector2(0, 20.0 * dup)

func _select_default_member() -> void:
	selected_index = 0
	for i in members.size():
		if members[i]["class_id"] == SkinManager.SkinHumanoid.WARRIOR:
			selected_index = i
			break
	_refresh_selected_refs()

func _refresh_selected_refs() -> void:
	if members.is_empty():
		return
	selected_index = clampi(selected_index, 0, members.size() - 1)
	var member := members[selected_index]
	hero = member["body"]
	brain = member["brain"]
	hero_health = member["health"]

func _ready() -> void:
	_build_ui()
	for member in members:
		_connect_rescue(member)
	_rebuild_team_rows()
	_show_lab()

func _process(delta: float) -> void:
	if _in_expedition:
		_expedition_time += delta
		_track_enemies()
		_update_camera()
		_update_hud()

func _update_camera() -> void:
	var camera := _dungeon.get_node_or_null("Camera2D") if _dungeon else null
	if camera == null:
		return
	# Câmera segue o membro selecionado; se ele foi resgatado, o
	# primeiro membro ainda na dungeon.
	var focus: Dictionary = {}
	if selected_index < members.size() and not members[selected_index]["rescued"]:
		focus = members[selected_index]
	else:
		for member in members:
			if not member["rescued"]:
				focus = member
				break
	if not focus.is_empty():
		camera.set("player", focus["body"])

# --- Loop da expedição ---

func _start_expedition() -> void:
	ExpeditionState.expedition_number += 1
	_in_expedition = true
	_expedition_time = 0.0
	_kills = 0
	_rescued_count = 0
	_known_enemies.clear()
	_lab_panel.visible = false
	_hud_panel.visible = true
	_rebuild_team_rows()
	Engine.time_scale = ExpeditionState.game_speed
	get_tree().paused = false

func _end_expedition(reason: String) -> void:
	if not _in_expedition:
		return
	_in_expedition = false
	ExpeditionState.total_kills += _kills
	var hp_parts: Array[String] = []
	for member in members:
		var health := member["health"] as HealthComponent
		hp_parts.append("%s %d/%d%s" % [member["label"], health.current_hp,
			health.max_hp, " (resgatado)" if member["rescued"] else ""])
	ExpeditionState.last_result = {
		"reason": reason,
		"time": _expedition_time,
		"kills": _kills,
		"hp": hero_health.current_hp if hero_health else 0,
		"team_size": members.size(),
		"rescued": _rescued_count,
		"team_hp": ", ".join(hp_parts),
	}
	Engine.time_scale = 1.0
	# Recarrega a dungeon para a próxima expedição; composição do time
	# e histórico sobrevivem no autoload ExpeditionState.
	get_tree().paused = false
	get_tree().reload_current_scene()

## Resgate individual: sai da dungeon, os outros continuam. Só
## termina a expedição quando o último membro é resgatado.
func _on_member_rescue(member: Dictionary) -> void:
	if member["rescued"] or not _in_expedition:
		return
	member["rescued"] = true
	_rescued_count += 1
	var body := member["body"] as CharacterBody2D
	(member["brain"] as HeroBrain).set_active(false)
	body.remove_from_group(&"players")
	body.remove_from_group(&"adventurers")
	body.visible = false
	body.set_deferred("collision_layer", 0)
	body.set_deferred("collision_mask", 0)
	(body.get_node("Hurtbox") as Area2D).set_deferred("monitorable", false)
	if _rescued_count >= members.size():
		_end_expedition("resgatado" if members.size() == 1 else "resgatados")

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

# --- Montar o time no laboratório ---

func _add_to_team(class_id: int) -> void:
	if members.size() >= AdventurerClass.MAX_TEAM_SIZE:
		return
	ExpeditionState.team_classes.append(class_id)
	_spawn_member(class_id)
	_reposition_formation()
	_refresh_lab_team()
	_rebuild_team_rows()

func _remove_from_team(class_id: int) -> void:
	if members.size() <= 1:
		return
	for i in range(members.size() - 1, -1, -1):
		if members[i]["class_id"] == class_id:
			var member := members[i]
			members.remove_at(i)
			ExpeditionState.team_classes.remove_at(
				ExpeditionState.team_classes.rfind(class_id))
			(member["body"] as Node).queue_free()
			break
	_select_default_member()
	_reposition_formation()
	_refresh_lab_team()
	_rebuild_team_rows()

func _refresh_lab_team() -> void:
	var counts: Dictionary = {}
	for member in members:
		counts[member["class_id"]] = counts.get(member["class_id"], 0) + 1
	for class_id in _lab_count_labels:
		(_lab_count_labels[class_id] as Label).text = \
			str(counts.get(class_id, 0))
	_lab_team_label.text = "Time: %d/%d aventureiros" % [
		members.size(), AdventurerClass.MAX_TEAM_SIZE]

# --- UI simples (laboratório + painel do time) ---

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	_lab_panel = _make_panel(layer, Vector2(300, 36), Vector2(680, 648))
	var lab_box := VBoxContainer.new()
	lab_box.add_theme_constant_override("separation", 8)
	_lab_panel.add_child(lab_box)
	_make_label(lab_box, "Laboratório do Mago", 32)
	_lab_result = _make_label(lab_box, "", 17)
	_lab_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lab_team_label = _make_label(lab_box, "", 19)
	for class_id in AdventurerClass.DEFINITIONS:
		_make_class_row(lab_box, class_id)
	var send := Button.new()
	send.text = "Enviar o time para a dungeon"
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

	_hud_panel = _make_panel(layer, Vector2(16, 16), Vector2(368, 580))
	var hud_box := VBoxContainer.new()
	hud_box.add_theme_constant_override("separation", 5)
	_hud_panel.add_child(hud_box)
	var title_row := HBoxContainer.new()
	hud_box.add_child(title_row)
	if ResourceLoader.exists(HEART_PATH):
		var heart := TextureRect.new()
		heart.texture = load(HEART_PATH)
		heart.custom_minimum_size = Vector2(24, 24)
		heart.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		title_row.add_child(heart)
	_make_label(title_row, "Time do mago (clique p/ focar)", 19)
	_hud_team_box = VBoxContainer.new()
	_hud_team_box.add_theme_constant_override("separation", 3)
	hud_box.add_child(_hud_team_box)
	_hud_decision = _make_label(hud_box, "Decisão: -", 17)
	_hud_scores = _make_label(hud_box, "", 14)
	_hud_status = _make_label(hud_box, "", 14)
	_make_label(hud_box, "Ajuste fino do membro focado (debug):", 13)
	for key in WEIGHT_LABELS:
		_make_weight_slider(hud_box, key)
	var buttons := HBoxContainer.new()
	hud_box.add_child(buttons)
	var recall := Button.new()
	recall.text = "Teleportar o time de volta"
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

func _make_class_row(parent: Node, class_id: int) -> void:
	var def := AdventurerClass.definition(class_id)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var info := _make_label(row, "%s — %s (HP %d)" % [
		def["label"], def["description"], def["max_hp"]], 16)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var minus := Button.new()
	minus.text = "-"
	minus.custom_minimum_size = Vector2(38, 34)
	minus.pressed.connect(func() -> void: _remove_from_team(class_id))
	row.add_child(minus)
	var count := _make_label(row, "0", 18)
	count.custom_minimum_size = Vector2(24, 0)
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lab_count_labels[class_id] = count
	var plus := Button.new()
	plus.text = "+"
	plus.custom_minimum_size = Vector2(38, 34)
	plus.pressed.connect(func() -> void: _add_to_team(class_id))
	row.add_child(plus)

func _rebuild_team_rows() -> void:
	if _hud_team_box == null:
		return
	for child in _hud_team_box.get_children():
		child.queue_free()
	_hud_rows.clear()
	for i in members.size():
		var member := members[i]
		var button := Button.new()
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.pressed.connect(func() -> void:
			selected_index = i
			_refresh_selected_refs()
			_sync_sliders_to_selected())
		_hud_team_box.add_child(button)
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(0, 12)
		bar.max_value = (member["health"] as HealthComponent).max_hp
		bar.show_percentage = false
		_hud_team_box.add_child(bar)
		_hud_rows.append({"button": button, "bar": bar})
	_sync_sliders_to_selected()
	_update_team_rows()

func _update_team_rows() -> void:
	for i in mini(members.size(), _hud_rows.size()):
		var member := members[i]
		var health := member["health"] as HealthComponent
		var member_brain := member["brain"] as HeroBrain
		var action: String = "resgatado" if member["rescued"] else \
			HeroBrain.ACTION_LABELS.get(member_brain.current_action,
				member_brain.current_action)
		(_hud_rows[i]["button"] as Button).text = "%s%s  HP %d/%d  %s" % [
			"> " if i == selected_index else "  ", member["label"],
			health.current_hp, health.max_hp, action]
		(_hud_rows[i]["bar"] as ProgressBar).value = health.current_hp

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

func _make_weight_slider(parent: Node, key: String) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := _make_label(row, WEIGHT_LABELS[key], 13)
	label.custom_minimum_size = Vector2(120, 0)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 2.0
	slider.step = 0.05
	slider.custom_minimum_size = Vector2(130, 0)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)
	var value_label := _make_label(row, "0.00", 13)
	_sliders[key] = {"slider": slider, "label": value_label}
	slider.value_changed.connect(func(value: float) -> void:
		if brain:
			brain.weights[key] = value
		value_label.text = "%.2f" % value)

func _sync_sliders_to_selected() -> void:
	if brain == null:
		return
	for key in _sliders:
		var value: float = brain.weights.get(key, 0.0)
		(_sliders[key]["slider"] as HSlider).set_value_no_signal(value)
		(_sliders[key]["label"] as Label).text = "%.2f" % value

func _show_lab() -> void:
	_hud_panel.visible = false
	_lab_panel.visible = true
	_refresh_lab_team()
	get_tree().paused = true
	if ExpeditionState.last_result.is_empty():
		_lab_result.text = "Monte seu time de aventureiros e envie para a dungeon. Cada classe já nasce equipada e com comportamento próprio. Quem estiver prestes a morrer é teleportado de volta individualmente."
	else:
		var r := ExpeditionState.last_result
		var reason_text: String = {
			"resgatado": "o aventureiro foi teleportado de volta antes de morrer",
			"resgatados": "todo o time foi resgatado, um a um",
			"recolhido": "você recolheu o time",
		}.get(r.get("reason"), "a expedição terminou")
		_lab_result.text = "Expedição %d encerrada: %s.\nTempo: %ds   Abates: %d   Resgatados: %d/%d\n%s\nTotal de abates: %d" % [
			ExpeditionState.expedition_number, reason_text,
			int(r.get("time", 0.0)), int(r.get("kills", 0)),
			int(r.get("rescued", 0)), int(r.get("team_size", members.size())),
			r.get("team_hp", ""), ExpeditionState.total_kills]

func _update_hud() -> void:
	_update_team_rows()
	if brain == null:
		return
	_hud_decision.text = "Mente de %s: %s" % [
		members[selected_index]["label"] if selected_index < members.size() else "?",
		HeroBrain.ACTION_LABELS.get(brain.current_action, brain.current_action)]
	var lines: Array[String] = []
	for action in HeroBrain.ACTION_LABELS:
		var score: float = brain.current_scores.get(action, 0.0)
		var bar := "#".repeat(clampi(int(score * 10.0), 0, 20))
		lines.append("%s %.2f %s" % [HeroBrain.ACTION_LABELS[action], score, bar])
	_hud_scores.text = "\n".join(lines)
	_hud_status.text = "Expedição %d   %ds   Abates: %d   Resgatados: %d/%d" % [
		ExpeditionState.expedition_number, int(_expedition_time), _kills,
		_rescued_count, members.size()]
