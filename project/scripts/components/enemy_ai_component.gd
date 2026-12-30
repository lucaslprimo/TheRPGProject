class_name EnemyAIComponenent
extends InputHandler

enum AIDecision {CHASE, ATTACK, IDLE}

@export var attack_type: WeaponData.RangeType = WeaponData.RangeType.MELEE:
	set(value):
		attack_type = value
		if attack_type == WeaponData.RangeType.MELEE:
			attack_distance = 40
		else:
			attack_distance = 150
				
@export var attack_distance: float
@export var awareness_range: Area2D

## Modo expedição (idle): o inimigo já nasce sabendo quem é o alvo e
## persegue/ataca o herói sem depender do range de detecção
## (awareness_range). Desligado por padrão: no modo manual ele só reage
## quando o player entra na área de awareness, como sempre foi.
@export var always_target_player: bool = false

## Alvo definido por quem spawnou (spawner), antes de entrar na árvore.
var forced_target: Node2D

## Rota de sala em sala na dungeon procedural (centros das salas até
## a sala do alvo), definida/atualizada pelo ExpeditionManager. Sem
## isto o inimigo perseguiria em linha reta e ficaria preso na parede
## entre salas — não é pathfinding completo, só o grafo de salas do
## gerador. Vazia no modo manual (arena fixa, linha reta basta).
var route_points: Array[Vector2] = []

var is_aiming = false

var last_direction: Vector2 = Vector2.DOWN
var last_decision: AIDecision = AIDecision.IDLE

var target: Node2D
var body: Node2D

## Cadência de ataque: um ataque por vez, com tempo de mira no ranged.
## Antes, `attack` era emitido a cada frame em ATTACK e o timer de
## release era reiniciado a cada frame — ele nunca expirava enquanto o
## arqueiro mirava, então a flecha nunca saía (bug do playtest de
## 28/12/2026). Mesmo padrão do HeroBrain: emite uma vez, agenda o
## release uma vez, só ataca de novo depois do ciclo.
@export var melee_attack_interval: float = 0.9
@export var ranged_aim_time_min: float = 0.5
@export var ranged_aim_time_max: float = 1.2
var _attack_cooldown: float = 0.0
var _release_timer: float = -1.0

func _ready() -> void:
	awareness_range.area_entered.connect(_something_in_area)
	body = owner as Node2D
	if forced_target != null:
		target = forced_target

func _process(delta: float) -> void:
	_attack_cooldown -= delta
	if _release_timer >= 0.0:
		_release_timer -= delta
		if _release_timer < 0.0:
			attack_release.emit()

func _something_in_area(_body: Area2D):
	if _body.get_parent().is_in_group(&"players"):
		target = _body

func process():
	if always_target_player:
		# Sem range de detecção: alvo é o membro do time vivo mais
		# perto (reavalia sempre; membro resgatado sai do grupo).
		var best: Node2D = null
		var best_dist := INF
		for node in get_tree().get_nodes_in_group(&"players"):
			if not is_instance_valid(node) or not (node is Node2D):
				continue
			var node_health := node.get_node_or_null("HealthComponent") as HealthComponent
			if node_health and not node_health.alive:
				continue
			var dist: float = body.global_position.distance_to(node.global_position)
			if dist < best_dist:
				best_dist = dist
				best = node
		target = best
	elif target != null and (not is_instance_valid(target)
			or not _target_still_valid()):
		# Alvo resgatado/morto (dungeon: guardião perde o alvo e volta
		# a guardar a sala em vez de perseguir um corpo/teleportado).
		target = null
		route_points = []
	if target:
		# Consome pontos da rota já alcançados.
		while not route_points.is_empty() \
				and body.global_position.distance_to(route_points[0]) < 30.0:
			route_points.pop_front()
		var dist_to_target := body.global_position.distance_to(
			target.global_position)
		# Só ataca com linha de visão: sem isto o inimigo de arco
		# atiraria na parede da sala vizinha em vez de vir pelo corredor.
		if dist_to_target > attack_distance or not _has_line_of_sight():
			last_decision = AIDecision.CHASE
			var move_goal := target.global_position
			if not route_points.is_empty():
				move_goal = route_points[0]
			last_direction = (move_goal - body.global_position).normalized()
		else:
			last_decision = AIDecision.ATTACK
			last_direction = (target.global_position
				- body.global_position).normalized()
	else:
		last_direction = Vector2.ZERO
		last_decision = AIDecision.IDLE
	
	if last_decision == AIDecision.ATTACK and _attack_cooldown <= 0.0:
		attack.emit()
		if attack_type == WeaponData.RangeType.RANGED:
			var aim_time := randf_range(
				ranged_aim_time_min, ranged_aim_time_max)
			_release_timer = aim_time
			_attack_cooldown = aim_time + 0.6
		else:
			_attack_cooldown = melee_attack_interval

## Alvo ainda é um player vivo na dungeon? (No manual o alvo é a
## Hurtbox; no modo expedição, o corpo. Resgatado sai dos grupos.)
func _target_still_valid() -> bool:
	var node: Node = target
	if not (node is CharacterBody2D):
		node = target.get_parent()
	if node == null or not node.is_in_group(&"players"):
		return false
	var health := node.get_node_or_null("HealthComponent") as HealthComponent
	return health == null or health.alive

func _has_line_of_sight() -> bool:
	if body == null or target == null or not body.is_inside_tree():
		return true
	var query := PhysicsRayQueryParameters2D.create(
		body.global_position, target.global_position, 1) # layer "Wall"
	# O corpo do player está na layer 1 (padrão do HumanoidBase, sem
	# override no Player.tscn), então sem excluir os dois corpos o
	# raio sempre acertava o próprio alvo e a visão vinha sempre
	# bloqueada — inimigo nunca decidia ATTACK (bug do playtest de
	# 28/12/2026: arqueiro não atirava, melee não batia).
	var exclude: Array[RID] = []
	if body is CollisionObject2D:
		exclude.append((body as CollisionObject2D).get_rid())
	if target is CollisionObject2D:
		exclude.append((target as CollisionObject2D).get_rid())
	# No modo manual o alvo é a Hurtbox; o corpo dela também sai do raio.
	var target_parent := target.get_parent()
	if target_parent is CollisionObject2D:
		exclude.append((target_parent as CollisionObject2D).get_rid())
	query.exclude = exclude
	return body.get_world_2d().direct_space_state \
		.intersect_ray(query).is_empty()

func get_movement_vector() -> Vector2:
	if last_decision == AIDecision.CHASE:
		return last_direction
	else: return Vector2.ZERO
	
func get_aim_pos() -> Vector2:
	if target:
		return target.global_position
	
	return Vector2.ZERO
	
func get_aim_dir() -> Vector2:
	if target:
		return (target.global_position - owner.global_position).normalized()
	
	return Vector2.ZERO
