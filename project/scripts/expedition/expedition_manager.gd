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
## existente e troca o controlador de cada aventureiro de teclado
## para utility AI. O modo manual continua sendo a cena DungeonMap
## rodada direto, com o mapa fixo e o spawner dela.
##
## Dois modos de jogo em paralelo (28/12/2026), escolhidos no
## laboratório e guardados em ExpeditionState.game_mode:
## - ARENA (waves, padrão): grande sala única, time no centro,
##   inimigos entrando pelas bordas em ondas crescentes.
## - DUNGEON (exploração): dungeon procedural BSP por seed, sem
##   waves — inimigos guardam as salas, o time explora até coletar
##   a relíquia na sala mais distante, guardada por um boss;
##   matar o boss encerra o andar e o jogador escolhe seguir
##   para o próximo ou voltar ao laboratório.
## Hordas não combinam com a dungeon aleatória (decisão do Lucas),
## por isso são modos separados sobre o mesmo gerador/time/IA.
## `scenario_mode` abaixo é só o padrão inicial da cena; quem manda
## é a escolha do laboratório. A seed aparece no laboratório/HUD/
## relatório nos dois modos.

const DUNGEON_SCENE := "res://project/scenes/DungeonMap.tscn"
const PLAYER_SCENE := "res://project/scenes/Player.tscn"
const ENEMY_SCENE := "res://project/scenes/Enemy.tscn"
const ENEMY_WEAPONS := {
	"sword": "res://project/resources/weapons/sword.tres",
	"axe": "res://project/resources/weapons/axe.tres",
	"bow": "res://project/resources/weapons/bow.tres",
}
# O theme_1.tres do template referencia uma fonte que não veio no pacote,
# então usamos só a textura nine-patch do painel dele.
const PANEL_TEXTURE_PATH := "res://template/theme/theme_1/nine_path_panel.png"

## Postura por personagem (28/12/2026): dois eixos opostos, um
## slider cada. stance: cautela <-> agressividade.
## support: front/egoísmo <-> suporte (protege aliados).
const POSTURE_AXES := {
	"stance": ["Cautela", "Agressividade"],
	"support": ["Front", "Suporte"],
}

enum ScenarioMode { ARENA, PROCEDURAL }
## Modo inicial da cena (o laboratório pode trocar; a escolha fica
## em ExpeditionState.game_mode). ARENA = waves em sala única.
## PROCEDURAL = dungeon de exploração (boss + relíquia + andares).
@export var scenario_mode: ScenarioMode = ScenarioMode.ARENA

## Balanceamento da dungeon, num lugar só: inimigos por andar =
## base + por_membro * tamanho_do_time + crescimento * (andar - 1),
## limitado ao teto. Composição (arco/machado) escala com o andar
## igual às waves. Descer de andar cura esta fração do HP máximo.
@export var dungeon_base_enemies: int = 4
@export var dungeon_enemies_per_member: int = 2
@export var dungeon_growth_per_floor: int = 2
@export var dungeon_max_enemies: int = 30
@export var dungeon_floor_heal_ratio: float = 0.3

## Boss da relíquia (28/12/2026): guarda a sala da relíquia;
## matar o boss encerra o andar direto (relíquia coletada
## automaticamente, sem voltar a lugar nenhum) e o jogador escolhe
## seguir para o próximo andar ou voltar ao laboratório.
## Tipo randomizado por andar: melee de dano alto ou lançador de
## projétil grande em área. HP/dano sobem por andar.
## Assets reais do Lucas em project/assets/Boss/: strips de uma
## linha (Idle/Walk), incompatíveis com a grade 4x7 dos
## personagens, então o boss usa AnimatedSprite2D próprio.
## Entram no sorteio os 16 com Idle/Walk utilizável; DragonBlue e
## DragonGreen ficam de fora por enquanto (corpo em partes
## separadas Head/Body/Wing, precisa de montagem própria).
## Formato: nome -> [idle, frames_idle, walk, frames_walk]
## (walk vazio = usa o idle também andando, boss flutuante).
const BOSS_CATALOG := {
	"DemonCyclop": ["Idle.png", 5, "Walk.png", 6],
	"DemonCyclop2": ["Idle.png", 5, "Walk.png", 6],
	"GiantBamboo": ["Idle.png", 6, "Walk.png", 12],
	"GiantBamboo2": ["Idle.png", 6, "Walk.png", 12],
	"GiantBlueSamurai": ["Idle.png", 12, "Walk.png", 12],
	"GiantFlam": ["Idle.png", 5, "", 0],
	"GiantFrog": ["Idle40x40.png", 5, "Jump.png", 6],
	"GiantFrog2": ["Idle.png", 5, "Jump.png", 6],
	"GiantRacoon": ["Idle.png", 6, "Jump.png", 5],
	"GiantRacoonGold": ["Idle.png", 6, "Jump.png", 5],
	"GiantRedSamurai": ["Idle.png", 12, "Walk.png", 12],
	"GiantSlime": ["Idle.png", 5, "Jump.png", 13],
	"GiantSlime2": ["Idle.png", 5, "Jump.png", 13],
	"GiantSpirit": ["Idle.png", 5, "", 0],
	"TenguBlue": ["Idle.png", 6, "Walk.png", 10],
	"TenguRed": ["Idle.png", 6, "Walk.png", 10],
}
@export var boss_base_hp: int = 650
@export var boss_hp_per_floor: int = 180
@export var boss_melee_damage: int = 55
@export var boss_melee_damage_per_floor: int = 6
@export var boss_ranged_damage: int = 45
@export var boss_ranged_damage_per_floor: int = 5
## Altura alvo do sprite do boss em px (normaliza os assets).
@export var boss_sprite_height: float = 76.0

## Moedas (28/12/2026): inimigo morto dropa moedas que são
## absorvidas por proximidade (ímã), sem ir coletar uma a uma.
## Contador da run + total acumulado em ExpeditionState.coins_total
## (loja de personagens/buffs vem depois, estilo Vampire Survivors).
@export var coin_magnet_radius: float = 130.0
@export var coin_collect_radius: float = 20.0
@export var coin_drop_min: int = 1
@export var coin_drop_max: int = 3
@export var boss_coin_bonus: int = 25
@export var boss_coin_bonus_per_floor: int = 5

## Piso de resgate mínimo; o piso real é max(isto, 10% do HP da classe).
@export var rescue_floor_hp: int = 15
@export var hero_regen_delay: float = 4.0
@export var hero_regen_per_second: float = 8.0

## Balanceamento das waves, num lugar só:
## inimigos na onda = base + por_membro * tamanho_do_time
##                    + crescimento * (onda - 1), limitado ao teto.
## Ex.: time de 4 -> onda 1 com 10, onda 2 com 12, onda 3 com 14...
## Solo -> 4, 6, 8... Composição: fração de arco cresce devagar e,
## entre os melee, a fração de machado (dano 50) cresce com a onda
## no lugar da espada (dano 20).
@export var wave_base_enemies: int = 2
@export var wave_enemies_per_member: int = 2
@export var wave_growth_per_wave: int = 2
@export var wave_max_enemies: int = 24
@export var wave_pause_seconds: float = 4.0
@export var wave_ranged_ratio_start: float = 0.35
@export var wave_ranged_ratio_growth: float = 0.03
@export var wave_ranged_ratio_max: float = 0.6
@export var wave_axe_ratio_start: float = 0.25
@export var wave_axe_ratio_growth: float = 0.05
@export var wave_axe_ratio_max: float = 0.7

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
## Moedas da run e moedas no chão voando para o time: {node, value}.
var _coins_run: int = 0
var _coins: Array[Dictionary] = []

## Dungeon procedural desta cena + estado das waves.
var _generator: DungeonGenerator
var _dungeon_seed: int = 0
var _wave: int = 0
var _waves_completed: int = 0
var _wave_pause_left: float = 0.0
var _route_refresh_left: float = 0.0
var _wave_rng := RandomNumberGenerator.new()

## Estado do modo Dungeon Exploração: andar atual, objetivo
## (boss -> relíquia -> próximo andar) e o nó visual da relíquia.
var _floor: int = 1
var _floors_completed: int = 0
var _relic_room: int = -1
var _relic_node: Node2D
var _relic_collected: bool = false
## Boss do andar: nó, tipo ("melee"/"ranged") e se já caiu.
## Relíquia só é coletável com _boss_defeated.
var _boss_node: CharacterBody2D
var _boss_type: String = ""
var _boss_name: String = ""
var _boss_defeated: bool = false
## Tempo até abrir a tela de andar completo após matar o boss
## (deixa as moedas voarem e o fade/parabéns respirar).
var _floor_complete_timer: float = -1.0
var _floor_panel: PanelContainer
var _floor_result: Label
var _objective_point: Vector2 = Vector2.ZERO
var _objective_room: int = -1
var _pulse_time: float = 0.0

## Modo dungeon ativo? A escolha do laboratório (ExpeditionState)
## manda; scenario_mode da cena é só o padrão antes da 1ª escolha.
func _is_dungeon_mode() -> bool:
	if ExpeditionState.game_mode >= 0:
		return ExpeditionState.game_mode == 1
	return scenario_mode == ScenarioMode.PROCEDURAL

var _lab_panel: PanelContainer
var _lab_result: Label
var _lab_team_label: Label
var var _hud_panel: PanelContainer
var _hud_team_box: VBoxContainer
var _hud_rows: Array[Dictionary] = []
var _hud_decision: Label
var _hud_status: Label
var _debug_box: VBoxContainer
var _sliders: Dictionary = {}
var _banner: Label
var _banner_left: float = 0.0
var _gameover_panel: PanelContainer
var _gameover_result: Label
## Fim já pedido (aguardando o deferred): protege contra resgate de
## vários membros no mesmo frame chamando o fim duas vezes.
var _ending: bool = false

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
	_setup_scenario()
	_spawn_origin = _generator.team_spawn_world()
	first.global_position = _spawn_origin
	var classes := _validated_team_classes()
	for i in classes.size():
		_spawn_member(classes[i], first if i == 0 else null)
	_reposition_formation()
	_assign_team_roles()
	_select_default_member()

## Gera o cenário desta cena (arena ou dungeon procedural, conforme
## scenario_mode) e pinta nas layers da DungeonMap, removendo o
## spawner fixo e o item de arma do cenário (neste modo inimigo vem
## por wave e ninguém coleta arma). Só mexe na instância desta cena:
## a DungeonMap do modo manual fica intacta.
func _setup_scenario() -> void:
	_dungeon_seed = ExpeditionState.forced_seed \
		if ExpeditionState.forced_seed != 0 else randi()
	ExpeditionState.last_seed = _dungeon_seed
	_generator = DungeonGenerator.new()
	if _is_dungeon_mode():
		_generator.generate(_dungeon_seed)
	else:
		_generator.generate_arena(_dungeon_seed)
	_generator.paint(
		_dungeon.get_node("Floor") as TileMapLayer,
		_dungeon.get_node("Walls") as TileMapLayer)
	for node_name in ["EnemySpawner", "Item"]:
		var node := _dungeon.find_child(node_name, true, false)
		if node:
			# Remoção imediata, não queue_free: o _ready do spawner
			# rodaria antes do fim do frame e spawnaria os 8 fixos.
			node.get_parent().remove_child(node)
			node.free()
	var camera := _dungeon.get_node_or_null("Camera2D") as Camera2D
	if camera:
		var bounds := _generator.bounds_world()
		camera.limit_left = int(bounds.position.x)
		camera.limit_top = int(bounds.position.y)
		camera.limit_right = int(bounds.position.x + bounds.size.x)
		camera.limit_bottom = int(bounds.position.y + bounds.size.y)
		camera.global_position = _generator.team_spawn_world()
		# Câmera livre por arrasto neste modo (botão direito/meio);
		# clicar num membro no painel volta a seguir.
		camera.set("free_camera_enabled", true)

## Time fixo de 4 (Warrior, Archer, Healer, Mage), sem duplicados
## e sem montar composição no laboratório (28/12/2026). O que o
## jogador configura é a postura de cada um.
func _validated_team_classes() -> Array[int]:
	var classes := AdventurerClass.FIXED_TEAM.duplicate()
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

	# Velocidade da classe (Archer rápido, Warrior pesado, castadores
	# lentos): aplicada antes de entrar na árvore, como o resto.
	(body.get_node("MovementComponent") as MovementComponent).max_speed = \
		int(def.get("move_speed", 150))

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
	# Postura configurada no laboratório (ou padrão da classe).
	member_brain.posture = ExpeditionState.get_posture(class_id)
	member_brain.setup(body, health,
		body.get_node("EquipmentCtrl") as EquipmentController)
	if _generator and not _generator.is_arena:
		# Dungeon: exploração por salas + percepção com linha de
		# visão + objetivo do andar (sala do boss, atualizado
		# pelo manager). Na arena nada disso: líder aguarda no lugar.
		member_brain.dungeon_mode = true
		for room in _generator.rooms.size():
			member_brain.explore_points.append(
				_generator.room_center_world(room))
	# Os quatro pontos que consomem intenções ouvem o cérebro,
	# exatamente como ouviam o teclado no modo manual.
	(body.get_node("StateMachine") as StateMachine).input_handler = member_brain
	body.get_node("AnimCtrl").set("input_hanlder", member_brain)
	body.get_node("SkillManager").set("input_handler", member_brain)
	main_controller.controller = member_brain

	# Sem coleta: collector desligado, a IA também não mira itens.
	(body.get_node("CollectorComponent") as Area2D).monitoring = false
	# Mage: aiming_time_limit = tempo de cast, então cast completo
	# solta o projétil com dano cheio e precisão máxima (cast
	# interrompido não solta nada). Healer não usa projétil na IA
	# (cura instantânea); o limite curto fica para o modo manual.
	if class_id == SkinManager.SkinHumanoid.MAGE:
		(body.get_node("ShootingComponent") as ShootingComponent) \
			.aiming_time_limit = float(def.get("cast_time", 1.6))
	elif class_id == SkinManager.SkinHumanoid.HEALER:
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

## Líder + slots de formação: o primeiro Warrior lidera (ou o
## primeiro membro, sem Warrior); na arena o time aguarda onde
## estiver, em formação ao redor do líder. Duplicados da mesma
## classe ganham slot deslocado para não empilhar.
func _assign_team_roles() -> void:
	var leader: Dictionary = {}
	for member in members:
		if member["class_id"] == SkinManager.SkinHumanoid.WARRIOR \
				and not member["rescued"]:
			leader = member
			break
	if leader.is_empty():
		for member in members:
			if not member["rescued"]:
				leader = member
				break
	var per_class: Dictionary = {}
	for member in members:
		var member_brain := member["brain"] as HeroBrain
		member_brain.is_leader = member == leader
		var class_id: int = member["class_id"]
		var dup: int = per_class.get(class_id, 0)
		per_class[class_id] = dup + 1
		member_brain.formation_offset = AdventurerClass.definition(
			class_id)["formation_offset"] + Vector2(0, 24.0 * dup)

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
	if _banner_left > 0.0:
		_banner_left -= delta
		if _banner_left <= 0.0 and _banner:
			_banner.visible = false
	if _in_expedition:
		_expedition_time += delta
		_track_enemies()
		_update_coins(delta)
		_clamp_members_to_scenario()
		if _is_dungeon_mode():
			_update_dungeon(delta)
		else:
			_update_waves(delta)
		_update_camera()
		_update_hud()

## Clamp de segurança: mesmo se um dash/knockback escapar da
## colisão, nenhum aventureiro sai dos limites jogáveis do cenário.
func _clamp_members_to_scenario() -> void:
	if _generator == null:
		return
	var bounds := _generator.playable_bounds_world().grow(-10.0)
	for member in members:
		if member["rescued"]:
			continue
		var body := member["body"] as Node2D
		body.global_position = Vector2(
			clampf(body.global_position.x, bounds.position.x,
				bounds.position.x + bounds.size.x),
			clampf(body.global_position.y, bounds.position.y,
				bounds.position.y + bounds.size.y))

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
	_coins_run = 0
	_rescued_count = 0
	_wave = 0
	_waves_completed = 0
	_wave_pause_left = 0.0
	_floor = 1
	_floors_completed = 0
	_relic_collected = false
	_known_enemies.clear()
	_wave_rng.seed = _dungeon_seed * 7919 + 13
	_ending = false
	for member in members:
		if not member["rescued"]:
			(member["brain"] as HeroBrain).set_active(true)
	_lab_panel.visible = false
	if _gameover_panel:
		_gameover_panel.visible = false

	# Andar completo (boss morto): seguir ou voltar ao laboratório.
	_floor_panel = _make_panel(layer, Vector2(340, 150), Vector2(600, 420))
	var floor_box := VBoxContainer.new()
	floor_box.add_theme_constant_override("separation", 10)
	_floor_panel.add_child(floor_box)
	_make_label(floor_box, "Andar completo!", 34)
	_floor_result = _make_label(floor_box, "", 18)
	_floor_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_floor_result.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var next_floor := Button.new()
	next_floor.text = "Seguir para o próximo andar"
	next_floor.custom_minimum_size = Vector2(0, 52)
	next_floor.pressed.connect(_advance_floor)
	floor_box.add_child(next_floor)
	var back_lab := Button.new()
	back_lab.text = "Voltar ao laboratório"
	back_lab.custom_minimum_size = Vector2(0, 52)
	back_lab.pressed.connect(func() -> void:
		_floor_panel.visible = false
		get_tree().paused = false
		_end_expedition("boss"))
	floor_box.add_child(back_lab)
	_floor_panel.visible = false
	_hud_panel.visible = true
	_rebuild_team_rows()
	Engine.time_scale = ExpeditionState.game_speed
	get_tree().paused = false
	if _is_dungeon_mode():
		_setup_floor()
		_show_banner("Andar 1 — derrote o boss", 3.0)
	else:
		_begin_next_wave()

## Pede o fim da expedição. O resgate pode acontecer dentro de um
## callback de física (hitbox -> dano -> rescue_requested), e remover
## nós/recarregar a cena ali dentro gera o erro "Removing a
## CollisionObject node during a physics callback" (reportado pelo
## Lucas em 28/12/2026). Por isso o fim de verdade é deferido para
## fora do callback, e _ending garante uma chamada só mesmo com
## vários resgates no mesmo frame.
func _end_expedition(reason: String) -> void:
	if not _in_expedition or _ending:
		return
	_ending = true
	_finish_expedition.call_deferred(reason)

func _finish_expedition(reason: String) -> void:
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
		"waves_completed": _waves_completed,
		"wave_reached": _wave,
		"mode": "dungeon" if _is_dungeon_mode() else "arena",
		"floors_completed": _floors_completed,
		"floor_reached": _floor,
		"seed": _dungeon_seed,
		"coins_run": _coins_run,
		"coins_total": ExpeditionState.coins_total,
	}
	Engine.time_scale = 1.0
	_show_game_over(reason)

## Tela simples de fim de run: resumo da expedição e botão para
## voltar ao laboratório com a mesma composição de time.
func _show_game_over(reason: String) -> void:
	_hud_panel.visible = false
	if _banner:
		_banner.visible = false
	var r := ExpeditionState.last_result
	var progress := "Andares completados: %d (chegou no %d)" % [
			int(r.get("floors_completed", 0)),
			int(r.get("floor_reached", 1))] \
		if r.get("mode", "arena") == "dungeon" else \
		"Ondas completadas: %d (chegou na %d)" % [
			int(r.get("waves_completed", 0)),
			int(r.get("wave_reached", 0))]
	_gameover_result.text = "%s.\n\nTempo: %ds   Abates: %d   Resgatados: %d/%d\n%s   Seed: %d\n%s\nMoedas: +%d (total %d)   Total de abates: %d" % [
		_reason_text(reason).capitalize(),
		int(r.get("time", 0.0)), int(r.get("kills", 0)),
		int(r.get("rescued", 0)), int(r.get("team_size", members.size())),
		progress, int(r.get("seed", 0)), r.get("team_hp", ""),
		int(r.get("coins_run", 0)), int(r.get("coins_total", 0)),
		ExpeditionState.total_kills]
	_gameover_panel.visible = true
	get_tree().paused = true

## Volta ao laboratório mantendo a composição (ExpeditionState.
## team_classes não muda): recarrega a cena para a próxima dungeon,
## como antes, agora só depois da tela de fim de run.
func _return_to_lab() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	if get_tree().current_scene != null:
		get_tree().reload_current_scene()
	else:
		# Sem cena atual (smoke test headless): só troca os painéis.
		_gameover_panel.visible = false

	# Andar completo (boss morto): seguir ou voltar ao laboratório.
	_floor_panel = _make_panel(layer, Vector2(340, 150), Vector2(600, 420))
	var floor_box := VBoxContainer.new()
	floor_box.add_theme_constant_override("separation", 10)
	_floor_panel.add_child(floor_box)
	_make_label(floor_box, "Andar completo!", 34)
	_floor_result = _make_label(floor_box, "", 18)
	_floor_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_floor_result.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var next_floor := Button.new()
	next_floor.text = "Seguir para o próximo andar"
	next_floor.custom_minimum_size = Vector2(0, 52)
	next_floor.pressed.connect(_advance_floor)
	floor_box.add_child(next_floor)
	var back_lab := Button.new()
	back_lab.text = "Voltar ao laboratório"
	back_lab.custom_minimum_size = Vector2(0, 52)
	back_lab.pressed.connect(func() -> void:
		_floor_panel.visible = false
		get_tree().paused = false
		_end_expedition("boss"))
	floor_box.add_child(back_lab)
	_floor_panel.visible = false
		_show_lab()

func _reason_text(reason: String) -> String:
	return {
		"resgatado": "o aventureiro foi teleportado de volta antes de morrer",
		"resgatados": "todo o time foi resgatado, um a um",
		"recolhido": "você recolheu o time",
		"boss": "você voltou ao laboratório depois de derrotar o boss",
	}.get(reason, "a expedição terminou")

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
			health.died.connect(_on_enemy_died.bind(enemy))

func _on_enemy_died(enemy: Node2D = null) -> void:
	_kills += 1
	if enemy != null and is_instance_valid(enemy):
		var value := _wave_rng.randi_range(coin_drop_min, coin_drop_max)
		if enemy.is_in_group(&"boss"):
			value += boss_coin_bonus \
				+ boss_coin_bonus_per_floor * maxi(0, _floor - 1)
		_drop_coin(enemy.global_position, value)

## Moeda no chão: gema amarela do pack tingida de dourado, pulsando
## acima dos corpos. Voa para o membro vivo mais perto dentro do
## raio do ímã e soma ao encostar.
func _drop_coin(pos: Vector2, value: int) -> void:
	var node := Node2D.new()
	node.name = "Coin"
	node.z_index = 45
	node.global_position = pos + Vector2(
		_wave_rng.randf_range(-14.0, 14.0),
		_wave_rng.randf_range(-14.0, 14.0))
	var sprite := Sprite2D.new()
	sprite.texture = load("res://project/assets/Resource/GemYellow.png")
	sprite.scale = Vector2(0.9, 0.9)
	sprite.modulate = Color(1.2, 1.05, 0.45)
	node.add_child(sprite)
	_live.add_child(node)
	_coins.append({"node": node, "value": value})

func _update_coins(delta: float) -> void:
	for i in range(_coins.size() - 1, -1, -1):
		var coin := _coins[i]
		var node := coin["node"] as Node2D
		if not is_instance_valid(node):
			_coins.remove_at(i)
			continue
		var target := _nearest_alive_member(node.global_position)
		if target == null:
			continue
		var dist := node.global_position.distance_to(target.global_position)
		if dist <= coin_collect_radius:
			_coins_run += int(coin["value"])
			ExpeditionState.coins_total += int(coin["value"])
			node.queue_free()
			_coins.remove_at(i)
		elif dist <= coin_magnet_radius:
			# Ímã: acelera conforme aproxima, sem precisar ir buscar.
			var speed := lerpf(420.0, 140.0, dist / coin_magnet_radius)
			node.global_position = node.global_position.move_toward(
				target.global_position, speed * delta)

## Coleta instantânea das moedas restantes (descer de andar não
## faz o jogador perder o que já dropou).
func _collect_remaining_coins() -> void:
	for coin in _coins:
		_coins_run += int(coin["value"])
		ExpeditionState.coins_total += int(coin["value"])
		if is_instance_valid(coin["node"]):
			(coin["node"] as Node).queue_free()
	_coins.clear()

## Limpeza de corpos (playtest 28/12/2026): corpo de inimigo já some
## sozinho com fade ~6s depois da morte (DiedState); no fim da wave
## os restantes fazem fade rápido juntos, para a próxima onda começar
## com o mapa limpo. Flecha grudada é filha do corpo e some junto.
func _clear_corpses(fade_seconds: float = 0.8) -> void:
	for enemy in _known_enemies.keys():
		if not is_instance_valid(enemy):
			_known_enemies.erase(enemy)
			continue
		var health := (enemy as Node).get_node_or_null("HealthComponent") \
			as HealthComponent
		if health != null and not health.alive:
			var died := (enemy as Node).get_node_or_null("StateMachine/died")
			if died != null and died.has_method("begin_fade"):
				died.call("begin_fade", fade_seconds)
			else:
				(enemy as Node).queue_free()

# --- Waves ---

## Quantos inimigos a onda traz para um time deste tamanho.
func wave_enemy_count(wave: int, team_size: int) -> int:
	return mini(wave_max_enemies, wave_base_enemies \
		+ wave_enemies_per_member * team_size \
		+ wave_growth_per_wave * maxi(0, wave - 1))

func _alive_enemy_count() -> int:
	var count := 0
	for enemy in get_tree().get_nodes_in_group(&"enemies"):
		var health := enemy.get_node_or_null("HealthComponent") \
			as HealthComponent
		if health == null or health.alive:
			count += 1
	return count

func _update_waves(delta: float) -> void:
	if _ending:
		return
	_route_refresh_left -= delta
	if _route_refresh_left <= 0.0:
		_route_refresh_left = 1.5
		_refresh_enemy_routes()
	if _wave_pause_left > 0.0:
		_wave_pause_left -= delta
		if _wave_pause_left <= 0.0:
			_begin_next_wave()
	elif _wave > 0 and _alive_enemy_count() == 0:
		_waves_completed = _wave
		_wave_pause_left = wave_pause_seconds
		_clear_corpses()
		_show_banner("Onda %d limpa!" % _wave, wave_pause_seconds)

func _begin_next_wave() -> void:
	_wave += 1
	var count := wave_enemy_count(_wave, members.size())
	for i in count:
		_spawn_wave_enemy(i, count)
	_show_banner("Onda %d" % _wave, 2.5)
	_refresh_enemy_routes()

## Inimigo da onda: nasce numa sala distante (pontos do gerador, do
## mais longe para o mais perto, ciclando), já caçando o time e com
## rota de sala em sala. Configurado antes de entrar na árvore,
## igual aos membros do time.
func _spawn_wave_enemy(index: int, wave_count: int) -> void:
	var spawn_cells := _generator.enemy_spawn_cells
	# Espalha pela lista ordenada do mais longe ao mais perto: a onda
	# chega em levas em vez de todo mundo atravessar o mapa junto.
	var cell_index := int(float(index) * spawn_cells.size()
		/ maxi(1, wave_count)) % maxi(1, spawn_cells.size())
	var cell: Vector2i = spawn_cells[cell_index] \
		if not spawn_cells.is_empty() else _generator.team_spawn_cell
	var pos := _generator.cell_to_world(cell) + Vector2(
		_wave_rng.randf_range(-20.0, 20.0),
		_wave_rng.randf_range(-20.0, 20.0))
	_spawn_enemy(pos, _enemy_weapon(_wave), true,
		"Wave%dEnemy%d" % [_wave, index + 1])

## Spawn de inimigo compartilhado: waves (já caçando o time) e
## guardiões de sala da dungeon (só reagem pelo awareness).
func _spawn_enemy(pos: Vector2, weapon: WeaponData,
		always_target: bool, enemy_name: String,
		skin_override: int = 0) -> CharacterBody2D:
	var enemy := (load(ENEMY_SCENE) as PackedScene).instantiate() \
		as CharacterBody2D
	enemy.name = enemy_name
	enemy.global_position = pos
	enemy.selected_skin = skin_override if skin_override > 0 \
		else _wave_rng.randi_range(1, 5)
	var main_controller := enemy.get_node("MainController") as MainController
	main_controller.starting_weapon_primary = weapon
	main_controller.starting_weapon_secondary = weapon
	var ai := enemy.get_node("EnemyAIComponenent") as EnemyAIComponenent
	ai.attack_type = weapon.range_type
	ai.always_target_player = always_target
	ai.forced_target = hero if always_target else null
	_live.add_child(enemy)
	return enemy

## Composição por nível (onda ou andar): arco e machado sobem devagar.
func _enemy_weapon(level: int) -> WeaponData:
	var ranged_ratio := minf(wave_ranged_ratio_max,
		wave_ranged_ratio_start + wave_ranged_ratio_growth * (level - 1))
	if _wave_rng.randf() < ranged_ratio:
		return load(ENEMY_WEAPONS["bow"])
	var axe_ratio := minf(wave_axe_ratio_max,
		wave_axe_ratio_start + wave_axe_ratio_growth * (level - 1))
	return load(ENEMY_WEAPONS["axe" if _wave_rng.randf() < axe_ratio
		else "sword"])

## Atualiza a rota de cada inimigo vivo até a sala do membro vivo
## mais perto (o time se move, a rota acompanha).
func _refresh_enemy_routes() -> void:
	if _generator == null:
		return
	for enemy in get_tree().get_nodes_in_group(&"enemies"):
		var ai := enemy.get_node_or_null("EnemyAIComponenent") \
			as EnemyAIComponenent
		if ai == null:
			continue
		if _is_dungeon_mode() and ai.target == null:
			# Guardião sem alvo: fica na sala dele, sem rota.
			ai.route_points = []
			continue
		var target := _nearest_alive_member(enemy.global_position)
		if target == null or _generator.is_arena:
			# Arena (sala única): perseguição direta, sem waypoint.
			ai.route_points = []
			continue
		var points := _generator.room_route_points(
			_generator.room_at_world(enemy.global_position),
			_generator.room_at_world(target.global_position))
		# Não manda voltar para ponto já passado (o refresh periódico
		# recalcula a rota a partir da sala atual).
		while points.size() > 1 and enemy.global_position.distance_to(
				points[1]) < enemy.global_position.distance_to(points[0]):
			points.pop_front()
		ai.route_points = points

func _nearest_alive_member(from: Vector2) -> Node2D:
	var best: Node2D = null
	var best_dist := INF
	for member in members:
		if member["rescued"]:
			continue
		var body := member["body"] as Node2D
		var dist := from.distance_squared_to(body.global_position)
		if dist < best_dist:
			best_dist = dist
			best = body
	return best

func _show_banner(text: String, seconds: float) -> void:
	if _banner == null:
		return
	_banner.text = text
	_banner.visible = true
	_banner_left = seconds

# --- Modo Dungeon Exploração ---
#
# Loop do andar: explorar a dungeon procedural até a sala mais
# distante, derrotar o boss que guarda a relíquia e escolher
# seguir para o próximo andar (nova seed, mais inimigos, cura
# parcial) ou voltar ao laboratório. Matar todos os guardiões
# NÃO é obrigatório: eles guardam as salas (awareness) e o time
# se defende no caminho.

## Quantos guardiões o andar tem para um time deste tamanho.
func dungeon_enemy_count(floor_number: int, team_size: int) -> int:
	return mini(dungeon_max_enemies, dungeon_base_enemies
		+ dungeon_enemies_per_member * team_size
		+ dungeon_growth_per_floor * maxi(0, floor_number - 1))

## Monta o andar atual sobre o mapa já gerado: relíquia na sala mais
## distante (BFS) da entrada e guardiões distribuídos pelas outras
## salas (a da relíquia ganha guarda extra).
func _setup_floor() -> void:
	_relic_collected = false
	if _relic_node and is_instance_valid(_relic_node):
		_relic_node.queue_free()
	_relic_room = _farthest_room()
	_relic_node = _make_relic_node()
	_relic_node.global_position = _generator.room_center_world(_relic_room)
	_live.add_child(_relic_node)
	_spawn_floor_enemies()
	_spawn_boss()
	# Relíquia trancada até o boss cair: visual apagado/cinza.
	_relic_node.modulate = Color(0.45, 0.45, 0.5, 0.8)
	_set_objective(_relic_node.global_position, _relic_room)
	_refresh_enemy_routes()

func _farthest_room() -> int:
	var dist := _generator.bfs_distances(_generator.team_spawn_cell)
	var best := _generator.team_room
	var best_dist := -1
	for i in _generator.rooms.size():
		if i == _generator.team_room:
			continue
		var center := _generator.rooms[i].position \
			+ _generator.rooms[i].size / 2
		var d := int(dist.get(center, 0))
		if d > best_dist:
			best_dist = d
			best = i
	return best

func _spawn_floor_enemies() -> void:
	var count := dungeon_enemy_count(_floor, members.size())
	# Salas guardáveis: todas menos a entrada, da mais distante para
	# a mais perto; round-robin para espalhar, com 2 extras na sala
	# da relíquia (o objetivo é guardado).
	var dist := _generator.bfs_distances(_generator.team_spawn_cell)
	var guard_rooms: Array[int] = []
	for i in _generator.rooms.size():
		if i != _generator.team_room:
			guard_rooms.append(i)
	guard_rooms.sort_custom(func(a: int, b: int) -> bool:
		var ca := _generator.rooms[a].position + _generator.rooms[a].size / 2
		var cb := _generator.rooms[b].position + _generator.rooms[b].size / 2
		return int(dist.get(ca, 0)) > int(dist.get(cb, 0)))
	if guard_rooms.is_empty():
		return
	for i in count:
		var room := _relic_room if i < 2 else \
			guard_rooms[i % guard_rooms.size()]
		var rect := _generator.rooms[room]
		var cell := Vector2i(
			_wave_rng.randi_range(rect.position.x + 2,
				rect.position.x + rect.size.x - 3),
			_wave_rng.randi_range(rect.position.y + 2,
				rect.position.y + rect.size.y - 3))
		_spawn_enemy(_generator.cell_to_world(cell),
			_enemy_weapon(_floor), false,
			"Floor%dGuard%d" % [_floor, i + 1])

## Objetivo atual para os cérebros: ponto + rota de salas a partir
## da sala do líder (recalculada no refresh periódico).
func _set_objective(point: Vector2, room: int) -> void:
	_objective_point = point
	_objective_room = room
	_refresh_objective_routes()

func _refresh_objective_routes() -> void:
	if not _is_dungeon_mode() or _objective_room < 0:
		return
	var leader := _leader_member()
	if leader.is_empty():
		return
	var leader_body := leader["body"] as Node2D
	var points := _generator.room_route_points(
		_generator.room_at_world(leader_body.global_position),
		_objective_room)
	while points.size() > 1 and leader_body.global_position.distance_to(
			points[1]) < leader_body.global_position.distance_to(points[0]):
		points.pop_front()
	for member in members:
		var member_brain := member["brain"] as HeroBrain
		member_brain.has_objective = true
		member_brain.objective_point = _objective_point
		member_brain.objective_route = points.duplicate()

func _leader_member() -> Dictionary:
	for member in members:
		if not member["rescued"] \
				and (member["brain"] as HeroBrain).is_leader:
			return member
	for member in members:
		if not member["rescued"]:
			return member
	return {}

func _objective_text() -> String:
	if _boss_defeated:
		return "Andar completo!"
	return "Derrote o boss (%s)" % _boss_name

## HP do boss no andar (puro/testável).
func boss_hp(floor_number: int) -> int:
	return boss_base_hp + boss_hp_per_floor * maxi(0, floor_number - 1)

## Boss guardando a sala da relíquia: tipo sorteado por andar,
## maior e com tint distinto, HP/dano escalando com o andar.
## Como os guardiões, só reage pelo awareness (não caça de longe).
func _spawn_boss() -> void:
	_boss_defeated = false
	_floor_complete_timer = -1.0
	_boss_type = "ranged" if _wave_rng.randf() < 0.5 else "melee"
	var names := BOSS_CATALOG.keys()
	_boss_name = names[_wave_rng.randi_range(0, names.size() - 1)]
	var weapon: WeaponData
	if _boss_type == "ranged":
		weapon = (load("res://project/resources/weapons/mage_wand.tres")
			as WeaponData).duplicate()
		weapon.damage = boss_ranged_damage \
			+ boss_ranged_damage_per_floor * (_floor - 1)
		weapon.projectile_scale = 2.2 # projétil grande
		weapon.projectile_aoe_radius = 64.0
		weapon.projectile_fx_color = Color(1.0, 0.5, 0.3)
	else:
		weapon = (load(ENEMY_WEAPONS["axe"]) as WeaponData).duplicate()
		weapon.damage = boss_melee_damage \
			+ boss_melee_damage_per_floor * (_floor - 1)
	var center := _generator.room_center_world(_relic_room)
	_boss_node = _spawn_enemy(center + Vector2(0, 36), weapon, false,
		"Floor%dBoss" % _floor)
	_boss_node.add_to_group(&"boss")
	var health := _boss_node.get_node("HealthComponent") as HealthComponent
	health.max_hp = boss_hp(_floor)
	health.current_hp = health.max_hp
	_apply_boss_sprite(_boss_node, _boss_name)
	health.died.connect(_on_boss_died)

## Troca o visual humanoid pelo asset de boss: esconde Skin e
## sprites de arma (hitboxes continuam) e adiciona um
## AnimatedSprite2D com Idle/Walk do strip, altura normalizada.
func _apply_boss_sprite(boss: CharacterBody2D, boss_name: String) -> void:
	for node_name in ["Skin", "MeleeWeapon/WeaponSkin",
			"RangedWeapon/Bow", "RangedWeapon/Arrow"]:
		var node := boss.get_node_or_null(node_name) as CanvasItem
		if node:
			node.visible = false
	var entry: Array = BOSS_CATALOG[boss_name]
	var frames := SpriteFrames.new()
	_add_strip_animation(frames, &"idle", boss_name, entry[0], entry[1])
	if entry[2] != "":
		_add_strip_animation(frames, &"walk", boss_name, entry[2], entry[3])
	else:
		_add_strip_animation(frames, &"walk", boss_name, entry[0], entry[1])
	var sprite := AnimatedSprite2D.new()
	sprite.name = "BossSprite"
	sprite.sprite_frames = frames
	sprite.animation = &"idle"
	sprite.z_index = 5
	var idle_tex := load("res://project/assets/Boss/%s/%s"
		% [boss_name, entry[0]]) as Texture2D
	var scale_factor := boss_sprite_height / float(idle_tex.get_height())
	sprite.scale = Vector2.ONE * scale_factor
	sprite.position.y = -boss_sprite_height * 0.32
	boss.add_child(sprite)
	sprite.play()

func _add_strip_animation(frames: SpriteFrames, anim: StringName,
		boss_name: String, file_name: String, frame_count: int) -> void:
	var tex := load("res://project/assets/Boss/%s/%s"
		% [boss_name, file_name]) as Texture2D
	frames.add_animation(anim)
	frames.set_animation_loop(anim, true)
	frames.set_animation_speed(anim, 8.0)
	var frame_width := tex.get_width() / maxi(1, frame_count)
	for i in frame_count:
		var atlas := AtlasTexture.new()
		atlas.atlas = tex
		atlas.region = Rect2(i * frame_width, 0,
			frame_width, tex.get_height())
		frames.add_frame(anim, atlas)

## Boss caiu: andar completo direto. Relíquia coletada
## automaticamente (relatório), moedas do boss voam, e em ~1,4s
## abre a escolha: próximo andar ou voltar ao laboratório.
func _on_boss_died() -> void:
	if _boss_defeated:
		return
	_boss_defeated = true
	_relic_collected = true
	_floors_completed += 1
	if _relic_node and is_instance_valid(_relic_node):
		_relic_node.modulate = Color.WHITE
	_show_banner("Boss derrotado! Andar %d completo!" % _floor, 2.5)
	_floor_complete_timer = 1.4

func _show_floor_complete() -> void:
	_floor_result.text = "Parabéns! %s caiu e a relíquia do andar %d é sua.\n\nAbates: %d   Moedas da run: %d (total %d)\nAndares completados: %d" % [
		_boss_name, _floor, _kills, _coins_run,
		ExpeditionState.coins_total, _floors_completed]
	_floor_panel.visible = true
	_floor_panel.modulate = Color(1, 1, 1, 0)
	var tween := create_tween()
	tween.tween_property(_floor_panel, "modulate:a", 1.0, 0.45)
	get_tree().paused = true

func _update_dungeon(delta: float) -> void:
	if _ending:
		return
	_pulse_time += delta
	_route_refresh_left -= delta
	if _route_refresh_left <= 0.0:
		_route_refresh_left = 1.5
		_refresh_enemy_routes()
		_refresh_objective_routes()
	_pulse_objective_nodes()
	_update_boss_animation()
	# Boss caiu: contagem curta para as moedas voarem, depois a
	# tela de andar completo com a escolha do jogador.
	if _floor_complete_timer > 0.0:
		_floor_complete_timer -= delta
		if _floor_complete_timer <= 0.0:
			_collect_remaining_coins()
			_show_floor_complete()

## Idle/Walk do boss conforme o movimento, virando para o lado
## que ele anda (os strips são de frente/lado, sem direções).
func _update_boss_animation() -> void:
	if _boss_node == null or not is_instance_valid(_boss_node):
		return
	var sprite := _boss_node.get_node_or_null("BossSprite") \
		as AnimatedSprite2D
	if sprite == null:
		return
	var velocity := _boss_node.velocity
	var anim := &"walk" if velocity.length() > 12.0 else &"idle"
	if sprite.animation != anim:
		sprite.play(anim)
	if absf(velocity.x) > 4.0:
		sprite.flip_h = velocity.x < 0.0

## Desce ao próximo andar: nova seed/mapa, time de volta à entrada
## em formação, cura parcial, guardiões e relíquia novos. HP e
## composição persistem; corpos/projéteis do andar anterior somem.
func _advance_floor() -> void:
	_floor += 1
	if _floor_panel:
		_floor_panel.visible = false
	get_tree().paused = false
	_dungeon_seed = _dungeon_seed * 31 + _floor * 100003
	ExpeditionState.last_seed = _dungeon_seed
	_wave_rng.seed = _dungeon_seed * 7919 + 13
	_collect_remaining_coins()
	_clear_floor_entities()
	_generator.generate(_dungeon_seed)
	_generator.paint(
		_dungeon.get_node("Floor") as TileMapLayer,
		_dungeon.get_node("Walls") as TileMapLayer)
	_spawn_origin = _generator.team_spawn_world()
	for member in members:
		var member_brain := member["brain"] as HeroBrain
		member_brain.set_active(false)
		member_brain.explore_points.clear()
		for room in _generator.rooms.size():
			member_brain.explore_points.append(
				_generator.room_center_world(room))
		member_brain.target_enemy = null
		if not member["rescued"]:
			var health := member["health"] as HealthComponent
			health.current_hp = mini(health.max_hp, health.current_hp
				+ int(health.max_hp * dungeon_floor_heal_ratio))
	_reposition_formation()
	_assign_team_roles()
	for member in members:
		if not member["rescued"]:
			(member["brain"] as HeroBrain).set_active(true)
	var camera := _dungeon.get_node_or_null("Camera2D") as Camera2D
	if camera:
		camera.global_position = _spawn_origin
	_setup_floor()
	_show_banner("Andar %d — derrote o boss (%s)" % [_floor, _boss_name], 3.0)

func _clear_floor_entities() -> void:
	_boss_node = null
	_boss_type = ""
	_boss_defeated = false
	for enemy in get_tree().get_nodes_in_group(&"enemies"):
		enemy.queue_free()
	for enemy in _known_enemies.keys():
		if is_instance_valid(enemy):
			(enemy as Node).queue_free()
	_known_enemies.clear()
	# Projéteis vivem na raiz da árvore (ShootingComponent).
	for child in get_tree().root.get_children():
		if child.get_node_or_null("ProjectileComponent") != null:
			child.queue_free()

## Relíquia: gema roxa do pack sobre círculo mágico, pulsando acima
## dos sprites para o jogador enxergar o objetivo de longe.
func _make_relic_node() -> Node2D:
	var node := Node2D.new()
	node.name = "Relic"
	node.z_index = 40
	var glow := Sprite2D.new()
	glow.texture = load("res://project/assets/Magic/Circle/SpriteSheetWhite.png")
	glow.hframes = 4
	glow.scale = Vector2(1.6, 1.6)
	glow.modulate = Color(0.75, 0.45, 1.0, 0.85)
	node.add_child(glow)
	var gem := Sprite2D.new()
	gem.name = "Gem"
	gem.texture = load("res://project/assets/Resource/GemPurple.png")
	gem.scale = Vector2(2.2, 2.2)
	gem.position.y = -8.0
	node.add_child(gem)
	return node

func _pulse_objective_nodes() -> void:
	var pulse := 1.0 + 0.12 * sin(_pulse_time * 3.2)
	if _relic_node and is_instance_valid(_relic_node):
		var gem := _relic_node.get_node_or_null("Gem") as Sprite2D
		if gem:
			gem.scale = Vector2.ONE * 2.2 * pulse
			gem.position.y = -8.0 + 3.0 * sin(_pulse_time * 2.4)

# --- Montar o time no laboratório ---

## Troca o modo no laboratório: guarda a escolha e recarrega a cena
## (o cenário é gerado no _enter_tree; time e modo sobrevivem no
## ExpeditionState, e o laboratório reabre já no modo novo).
func _choose_game_mode(mode: int) -> void:
	if (mode == 1) == _is_dungeon_mode():
		return
	ExpeditionState.game_mode = mode
	Engine.time_scale = 1.0
	get_tree().paused = false
	if get_tree().current_scene != null:
		get_tree().reload_current_scene()
	else:
		_show_lab()

func _refresh_lab_team() -> void:
	_lab_team_label.text = \
		"Time fixo: Warrior, Archer, Healer e Mage — ajuste a postura de cada um. Moedas: %d" \
		% ExpeditionState.coins_total

# --- UI simples (laboratório + painel do time) ---

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	_lab_panel = _make_panel(layer, Vector2(250, 10), Vector2(780, 700))
	var lab_box := VBoxContainer.new()
	lab_box.add_theme_constant_override("separation", 8)
	_lab_panel.add_child(lab_box)
	_make_label(lab_box, "Laboratório do Mago", 32)
	_lab_result = _make_label(lab_box, "", 17)
	_lab_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lab_team_label = _make_label(lab_box, "", 19)
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 8)
	lab_box.add_child(mode_row)
	for mode in [0, 1]:
		var mode_button := Button.new()
		mode_button.text = "%s%s" % [
			"▶ " if (mode == 1) == _is_dungeon_mode() else "",
			"Dungeon (exploração)" if mode == 1 else "Arena (waves)"]
		mode_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mode_button.custom_minimum_size = Vector2(0, 40)
		mode_button.pressed.connect(
			func() -> void: _choose_game_mode(mode))
		mode_row.add_child(mode_button)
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

	# HUD enxuto e meio transparente (playtest 28/12/2026: a tela
	# de debug ocupava grande parte da tela). Padrao: so time,
	# membro focado/decisao e status curto; scores e sliders de
	# ajuste fino ficam recolhidos atras do botao Debug.
	_hud_panel = _make_panel(layer, Vector2(12, 12), Vector2(300, 0))
	_hud_panel.modulate = Color(1, 1, 1, 0.82)
	var hud_box := VBoxContainer.new()
	hud_box.add_theme_constant_override("separation", 4)
	_hud_panel.add_child(hud_box)
	_make_label(hud_box, "Time do mago (clique p/ focar)", 16)
	_hud_team_box = VBoxContainer.new()
	_hud_team_box.add_theme_constant_override("separation", 2)
	hud_box.add_child(_hud_team_box)
	_hud_decision = _make_label(hud_box, "Decisão: -", 15)
	_hud_status = _make_label(hud_box, "", 13)
	var debug_toggle := Button.new()
	debug_toggle.text = "Debug ▸"
	debug_toggle.toggle_mode = true
	debug_toggle.toggled.connect(func(open: bool) -> void:
		_debug_box.visible = open
		debug_toggle.text = "Debug ▾" if open else "Debug ▸")
	hud_box.add_child(debug_toggle)
	_debug_box = VBoxContainer.new()
	_debug_box.add_theme_constant_override("separation", 3)
	_debug_box.visible = false
	hud_box.add_child(_debug_box)
	_make_label(_debug_box,
		"Câmera: arraste c/ botão direito/meio; clique num membro p/ seguir.", 11)
	_make_label(_debug_box, "Postura do membro focado:", 12)
	for key in POSTURE_AXES:
		var ends: Array = POSTURE_AXES[key]
		_sliders[key] = _make_posture_slider(_debug_box, ends[0],
			ends[1], 0.0, func(value: float) -> void:
				if brain and selected_index < members.size():
					ExpeditionState.set_posture(
						members[selected_index]["class_id"], key, value)
					brain.posture = ExpeditionState.get_posture(
						members[selected_index]["class_id"]))
	var buttons := HBoxContainer.new()
	hud_box.add_child(buttons)
	var recall := Button.new()
	recall.text = "Recolher o time"
	recall.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	recall.pressed.connect(func() -> void: _end_expedition("recolhido"))
	buttons.add_child(recall)
	var speed := Button.new()
	speed.text = "%dx" % int(ExpeditionState.game_speed)
	speed.pressed.connect(func() -> void:
		var speeds := [1.0, 2.0, 4.0]
		var idx := speeds.find(ExpeditionState.game_speed)
		ExpeditionState.game_speed = speeds[(idx + 1) % speeds.size()]
		Engine.time_scale = ExpeditionState.game_speed
		speed.text = "%dx" % int(ExpeditionState.game_speed))
	buttons.add_child(speed)

	_banner = Label.new()
	_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner.position = Vector2(-200, 28)
	_banner.size = Vector2(400, 64)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.add_theme_font_size_override("font_size", 44)
	_banner.add_theme_color_override("font_outline_color", Color.BLACK)
	_banner.add_theme_constant_override("outline_size", 8)
	_banner.visible = false
	layer.add_child(_banner)

	_gameover_panel = _make_panel(layer, Vector2(340, 110), Vector2(600, 500))
	var gameover_box := VBoxContainer.new()
	gameover_box.add_theme_constant_override("separation", 10)
	_gameover_panel.add_child(gameover_box)
	_make_label(gameover_box, "Fim da expedição", 34)
	_gameover_result = _make_label(gameover_box, "", 18)
	_gameover_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gameover_result.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var back := Button.new()
	back.text = "Voltar ao laboratório (mesmo time)"
	back.custom_minimum_size = Vector2(0, 52)
	back.pressed.connect(_return_to_lab)
	gameover_box.add_child(back)
	_gameover_panel.visible = false

	# Andar completo (boss morto): seguir ou voltar ao laboratório.
	_floor_panel = _make_panel(layer, Vector2(340, 150), Vector2(600, 420))
	var floor_box := VBoxContainer.new()
	floor_box.add_theme_constant_override("separation", 10)
	_floor_panel.add_child(floor_box)
	_make_label(floor_box, "Andar completo!", 34)
	_floor_result = _make_label(floor_box, "", 18)
	_floor_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_floor_result.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var next_floor := Button.new()
	next_floor.text = "Seguir para o próximo andar"
	next_floor.custom_minimum_size = Vector2(0, 52)
	next_floor.pressed.connect(_advance_floor)
	floor_box.add_child(next_floor)
	var back_lab := Button.new()
	back_lab.text = "Voltar ao laboratório"
	back_lab.custom_minimum_size = Vector2(0, 52)
	back_lab.pressed.connect(func() -> void:
		_floor_panel.visible = false
		get_tree().paused = false
		_end_expedition("boss"))
	floor_box.add_child(back_lab)
	_floor_panel.visible = false

## Linha do laboratório por personagem: nome/descrição + os dois
## sliders de postura. Sem +/- de composição: o time é fixo.
func _make_class_row(parent: Node, class_id: int) -> void:
	var def := AdventurerClass.definition(class_id)
	_make_label(parent, "%s — %s (HP %d)" % [
		def["label"], def["description"], def["max_hp"]], 16)
	var posture := ExpeditionState.get_posture(class_id)
	for key in POSTURE_AXES:
		var ends: Array = POSTURE_AXES[key]
		_make_posture_slider(parent, ends[0], ends[1],
			float(posture[key]), func(value: float) -> void:
				ExpeditionState.set_posture(class_id, key, value)
				for member in members:
					if member["class_id"] == class_id:
						(member["brain"] as HeroBrain).posture = \
							ExpeditionState.get_posture(class_id))

## Slider de postura -1..1 com os dois polos rotulados.
func _make_posture_slider(parent: Node, left_label: String,
		right_label: String, initial: float,
		on_change: Callable) -> HSlider:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	parent.add_child(row)
	var left := _make_label(row, left_label, 12)
	left.custom_minimum_size = Vector2(86, 0)
	left.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var slider := HSlider.new()
	slider.min_value = -1.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = initial
	slider.custom_minimum_size = Vector2(130, 0)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)
	var right := _make_label(row, right_label, 12)
	right.custom_minimum_size = Vector2(86, 0)
	slider.value_changed.connect(on_change)
	return slider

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
		button.pressed.connect(func() -> void: _focus_member(i))
		_hud_team_box.add_child(button)
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(0, 8)
		bar.max_value = (member["health"] as HealthComponent).max_hp
		bar.show_percentage = false
		_hud_team_box.add_child(bar)
		_hud_rows.append({"button": button, "bar": bar})
	_sync_sliders_to_selected()
	_update_team_rows()

## Foca um membro: seleciona e religa o follow da câmera (que pode
## ter sido solta arrastando com o botão direito/meio).
func _focus_member(index: int) -> void:
	selected_index = index
	_refresh_selected_refs()
	_sync_sliders_to_selected()
	var camera := _dungeon.get_node_or_null("Camera2D") if _dungeon else null
	if camera and camera.has_method("follow"):
		camera.set("player", hero)
		camera.call("follow")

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

func _sync_sliders_to_selected() -> void:
	if brain == null:
		return
	for key in _sliders:
		(_sliders[key] as HSlider).set_value_no_signal(
			brain.stance if key == "stance" else brain.support_axis)

func _show_lab() -> void:
	_hud_panel.visible = false
	_lab_panel.visible = true
	_refresh_lab_team()
	get_tree().paused = true
	if ExpeditionState.last_result.is_empty():
		_lab_result.text = "Seu time fixo de quatro aventureiros já nasce equipado. Ajuste a postura de cada um e envie para a dungeon. Quem estiver prestes a morrer é teleportado de volta individualmente.\n%s (seed %d)." % [
			"Dungeon: explore, derrote o boss da sala da relíquia e escolha seguir de andar ou voltar" \
				if _is_dungeon_mode() else \
				"Arena: grande sala única, time no centro, inimigos em ondas crescentes pelas bordas",
			_dungeon_seed]
	else:
		var r := ExpeditionState.last_result
		var reason_text := _reason_text(str(r.get("reason", "")))
		var progress := "Andares completados: %d (chegou no %d)" % [
				int(r.get("floors_completed", 0)),
				int(r.get("floor_reached", 1))] \
			if r.get("mode", "arena") == "dungeon" else \
			"Ondas completadas: %d (chegou na %d)" % [
				int(r.get("waves_completed", 0)),
				int(r.get("wave_reached", 0))]
		_lab_result.text = "Expedição %d encerrada: %s.\nTempo: %ds   Abates: %d   Resgatados: %d/%d\n%s   Seed: %d\n%s\nTotal de abates: %d\nPróxima: %s (seed %d)" % [
			ExpeditionState.expedition_number, reason_text,
			int(r.get("time", 0.0)), int(r.get("kills", 0)),
			int(r.get("rescued", 0)), int(r.get("team_size", members.size())),
			progress, int(r.get("seed", 0)),
			r.get("team_hp", ""), ExpeditionState.total_kills,
			"Dungeon" if _is_dungeon_mode() else "Arena", _dungeon_seed]

func _update_hud() -> void:
	_update_team_rows()
	if brain == null:
		return
	_hud_decision.text = "Mente de %s: %s%s" % [
		members[selected_index]["label"] if selected_index < members.size() else "?",
		HeroBrain.ACTION_LABELS.get(brain.current_action, brain.current_action),
		" (castando)" if brain.is_casting else ""]
	if _is_dungeon_mode():
		_hud_status.text = "Andar %d   %s\nInimigos: %d   Abates: %d   Moedas: %d   %ds" % [
			_floor, _objective_text(), _alive_enemy_count(), _kills,
			_coins_run, int(_expedition_time)]
	else:
		_hud_status.text = "Onda %d   Inimigos: %d   Abates: %d   Moedas: %d   %ds" % [
			_wave, _alive_enemy_count(), _kills, _coins_run,
			int(_expedition_time)]
