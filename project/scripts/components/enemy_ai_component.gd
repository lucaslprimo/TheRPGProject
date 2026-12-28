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

var timer: Timer

func _ready() -> void:
	awareness_range.area_entered.connect(_something_in_area)
	body = owner as Node2D
	if forced_target != null:
		target = forced_target
	
	timer = Timer.new()
	add_child(timer)
	
	timer.timeout.connect(_time_to_release_attack)
	
func _time_to_release_attack():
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
	
	if last_decision == AIDecision.ATTACK:
		attack.emit()
		if attack_type == WeaponData.RangeType.RANGED:
			timer.wait_time = randf_range(0, 2)
			timer.one_shot = true
			timer.start()
			
func _has_line_of_sight() -> bool:
	if body == null or target == null or not body.is_inside_tree():
		return true
	var query := PhysicsRayQueryParameters2D.create(
		body.global_position, target.global_position, 1) # layer "Wall"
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
