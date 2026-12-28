class_name HeroBrain
extends InputHandler

## Controlador de utility AI do aventureiro (modo idle/autobattler).
##
## Produz exatamente as mesmas intenções que o PlayerInputHandler produz
## pelo teclado: vetor de movimento, alvo e sinais attack/skill/interact.
## A cada `decision_interval` ele pontua as ações possíveis a partir do
## contexto (vida, inimigo mais perto, itens, perigo) multiplicado pelos
## pesos que o jogador/mago ajusta ("estímulos" de treinamento):
##   aggression -> caçar/atacar
##   caution    -> recuar e recuperar vida (regen fora de combate)
##   greed      -> coletar itens/armas no chão
##   skill_use  -> desviar usando a skill de mobilidade (dash)
## A ação de maior pontuação vence. `current_action` e `current_scores`
## ficam expostos para o HUD mostrar o "pensamento" ao vivo.

const ACTION_HUNT := "hunt"
const ACTION_RETREAT := "retreat"
const ACTION_RECOVER := "recover"
const ACTION_DODGE := "dodge"
const ACTION_COLLECT := "collect"
const ACTION_EXPLORE := "explore"

const ACTION_LABELS := {
	ACTION_HUNT: "Caçar / atacar",
	ACTION_RETREAT: "Recuar",
	ACTION_RECOVER: "Recuperar vida",
	ACTION_DODGE: "Desviar (skill)",
	ACTION_COLLECT: "Coletar item",
	ACTION_EXPLORE: "Explorar",
}

@export var decision_interval: float = 0.15
@export var perception_range: float = 700.0
@export var melee_attack_range: float = 36.0
@export var ranged_attack_range: float = 150.0
@export var ranged_preferred_distance: float = 105.0
@export var danger_radius: float = 70.0
@export var attack_interval: float = 0.45
@export var ranged_aim_time: float = 0.55
@export var dodge_cooldown: float = 1.4
@export var explore_bounds: float = 520.0

## Pesos de treinamento, ajustáveis pelo mago (0.0 a 2.0).
var weights: Dictionary = {
	"aggression": 1.0,
	"caution": 1.0,
	"greed": 0.8,
	"skill_use": 1.0,
}

var body: CharacterBody2D
var health: HealthComponent
var equipment: EquipmentController

var current_action: String = ACTION_EXPLORE
var current_scores: Dictionary = {}
var target_enemy: Node2D
var target_item: Node2D

var _move_vector: Vector2 = Vector2.ZERO
var _aim_pos: Vector2 = Vector2.ZERO
var _decision_timer: float = 0.0
var _attack_timer: float = 0.0
var _dodge_timer: float = 0.0
var _release_timer: float = -1.0
var _explore_point: Vector2 = Vector2.ZERO
var _explore_timer: float = 0.0
var _active: bool = true

signal decision_changed(action: String, scores: Dictionary)

func setup(p_body: CharacterBody2D, p_health: HealthComponent, p_equipment: EquipmentController) -> void:
	body = p_body
	health = p_health
	equipment = p_equipment
	_aim_pos = body.global_position
	_explore_point = body.global_position

func set_active(value: bool) -> void:
	_active = value
	if not value:
		_move_vector = Vector2.ZERO

func _process(delta: float) -> void:
	if not _active or body == null:
		return
	# Alvo morreu (ou sumiu): limpa na hora e força uma nova decisão no
	# próximo frame, para nunca continuar mirando/atacando um corpo morto.
	if target_enemy != null and not _is_alive(target_enemy):
		target_enemy = null
		_decision_timer = 0.0
	_attack_timer -= delta
	_dodge_timer -= delta
	_explore_timer -= delta
	if _release_timer >= 0.0:
		_release_timer -= delta
		if _release_timer < 0.0:
			attack_release.emit()
	_decision_timer -= delta
	if _decision_timer <= 0.0:
		_decision_timer = decision_interval
		_decide()

## Pontuação pura (testável sem cena): contexto + pesos -> scores por ação.
static func compute_scores(ctx: Dictionary, w: Dictionary) -> Dictionary:
	var hp: float = ctx.get("hp_ratio", 1.0)
	var enemy_dist: float = ctx.get("enemy_dist", -1.0)
	var enemies_near: int = ctx.get("enemies_near", 0)
	var item_dist: float = ctx.get("item_dist", -1.0)
	var unarmed: bool = ctx.get("unarmed", false)
	var dodge_ready: bool = ctx.get("dodge_ready", true)

	var aggression: float = w.get("aggression", 1.0)
	var caution: float = w.get("caution", 1.0)
	var greed: float = w.get("greed", 0.8)
	var skill_use: float = w.get("skill_use", 1.0)

	var hurt := 1.0 - hp
	var has_enemy := enemy_dist >= 0.0
	var enemy_close := has_enemy and enemy_dist < 160.0

	var hunt := 0.0
	if has_enemy:
		hunt = aggression * clampf(1.25 - enemy_dist / 700.0, 0.15, 1.25)
		hunt *= clampf(hp * 1.6, 0.25, 1.0)

	var retreat := 0.0
	if enemy_close:
		retreat = caution * hurt * hurt * 3.0
		if enemies_near >= 3:
			retreat += caution * 0.35

	var recover := 0.0
	if hurt > 0.08:
		recover = caution * hurt * (1.25 if not enemy_close else 0.15)

	var dodge := 0.0
	if dodge_ready and has_enemy and enemy_dist < 70.0 and (hp < 0.65 or enemies_near >= 3):
		dodge = skill_use * (0.9 + hurt + 0.25 * float(maxi(enemies_near - 1, 0)))

	var collect := 0.0
	if item_dist >= 0.0:
		collect = greed * clampf(1.1 - item_dist / 550.0, 0.1, 1.1)
		if unarmed:
			collect *= 1.7
		if hp < 0.35:
			collect *= 0.3

	return {
		ACTION_HUNT: hunt,
		ACTION_RETREAT: retreat,
		ACTION_RECOVER: recover,
		ACTION_DODGE: dodge,
		ACTION_COLLECT: collect,
		ACTION_EXPLORE: 0.22,
	}

static func best_action(scores: Dictionary) -> String:
	var best := ACTION_EXPLORE
	var best_value := -1.0
	for action in scores:
		if scores[action] > best_value:
			best_value = scores[action]
			best = action
	return best

func _decide() -> void:
	target_enemy = _nearest_in_group(&"enemies", true)
	target_item = _nearest_in_group(&"items")
	var enemy_dist := -1.0
	var enemies_near := 0
	if target_enemy:
		enemy_dist = body.global_position.distance_to(target_enemy.global_position)
		for enemy in get_tree().get_nodes_in_group(&"enemies"):
			if is_instance_valid(enemy) and enemy is Node2D and _is_alive(enemy):
				if body.global_position.distance_to(enemy.global_position) < danger_radius + 40.0:
					enemies_near += 1
	var item_dist := -1.0
	if target_item:
		item_dist = body.global_position.distance_to(target_item.global_position)

	var weapon := equipment.get_selected_weapon() if equipment else null
	var ctx := {
		"hp_ratio": health.hp_ratio() if health else 1.0,
		"enemy_dist": enemy_dist,
		"enemies_near": enemies_near,
		"item_dist": item_dist,
		"unarmed": weapon != null and weapon.name == "unarmed",
		"dodge_ready": _dodge_timer <= 0.0,
	}
	current_scores = compute_scores(ctx, weights)
	var action := best_action(current_scores)
	if action != current_action:
		current_action = action
		decision_changed.emit(current_action, current_scores)
	_execute(action, weapon, enemy_dist, item_dist)

func _execute(action: String, weapon: WeaponData, enemy_dist: float, item_dist: float) -> void:
	match action:
		ACTION_HUNT:
			if target_enemy == null:
				_move_vector = Vector2.ZERO
				return
			_aim_pos = target_enemy.global_position
			var to_enemy := target_enemy.global_position - body.global_position
			var ranged := weapon != null and weapon.range_type == WeaponData.RangeType.RANGED
			var range_limit := ranged_attack_range if ranged else melee_attack_range
			if enemy_dist > range_limit:
				_move_vector = to_enemy.normalized()
			elif ranged and enemy_dist < ranged_preferred_distance * 0.6:
				_move_vector = -to_enemy.normalized()
			else:
				_move_vector = Vector2.ZERO
				_try_attack(ranged)
		ACTION_RETREAT, ACTION_RECOVER:
			if target_enemy:
				_aim_pos = target_enemy.global_position
				_move_vector = (body.global_position - target_enemy.global_position).normalized()
			else:
				_move_vector = Vector2.ZERO
		ACTION_DODGE:
			if target_enemy:
				var away := (body.global_position - target_enemy.global_position).normalized()
				# A skill usa get_target_dir() como direção: mira para longe
				# do inimigo para o dash ser de fuga, não de avanço.
				_aim_pos = body.global_position + away * 100.0
				_move_vector = away
				_dodge_timer = dodge_cooldown
				skill.emit("dash")
		ACTION_COLLECT:
			if target_item == null:
				_move_vector = Vector2.ZERO
				return
			_aim_pos = target_item.global_position
			if item_dist > 18.0:
				_move_vector = (target_item.global_position - body.global_position).normalized()
			else:
				_move_vector = Vector2.ZERO
				interact.emit()
		_:
			if _explore_timer <= 0.0 or body.global_position.distance_to(_explore_point) < 24.0:
				_explore_timer = randf_range(3.0, 6.0)
				_explore_point = Vector2(
					randf_range(-explore_bounds, explore_bounds),
					randf_range(-explore_bounds, explore_bounds))
			_aim_pos = _explore_point
			_move_vector = (_explore_point - body.global_position).normalized()

func _try_attack(ranged: bool) -> void:
	if _attack_timer > 0.0:
		return
	# No arco, o próximo ataque só depois de soltar a flecha (mirar + atirar),
	# senão o timer de release nunca expira e ele trava mirando.
	_attack_timer = (ranged_aim_time + 0.6) if ranged else attack_interval
	attack.emit()
	if ranged:
		_release_timer = ranged_aim_time

## Vivo = instância válida e, se tiver HealthComponent, ainda não morreu.
## Sem HealthComponent (ex.: item), conta como "vivo"/válido.
static func _is_alive(node: Node) -> bool:
	if not is_instance_valid(node):
		return false
	var health := node.get_node_or_null("HealthComponent") as HealthComponent
	return health == null or health.alive

func _nearest_in_group(group: StringName, require_alive: bool = false) -> Node2D:
	var best: Node2D = null
	var best_dist := perception_range
	for node in get_tree().get_nodes_in_group(group):
		if not is_instance_valid(node) or not (node is Node2D):
			continue
		if node == body:
			continue
		if require_alive and not _is_alive(node):
			continue
		var dist: float = body.global_position.distance_to(node.global_position)
		if dist < best_dist:
			best_dist = dist
			best = node
	return best

# --- Interface do controlador (mesma que o teclado implementa) ---

func process() -> void:
	pass # A decisão roda no _process com intervalo próprio.

func get_movement_vector() -> Vector2:
	return _move_vector if _active else Vector2.ZERO

func get_target_pos() -> Vector2:
	return _aim_pos

func get_target_dir() -> Vector2:
	if body == null:
		return Vector2.ZERO
	var dir := _aim_pos - body.global_position
	return dir.normalized() if dir.length() > 0.01 else Vector2.DOWN

func reset_movement() -> void:
	_move_vector = Vector2.ZERO
