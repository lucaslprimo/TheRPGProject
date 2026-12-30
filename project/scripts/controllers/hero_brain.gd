class_name HeroBrain
extends InputHandler

## Controlador de utility AI do aventureiro (modo idle/autobattler).
##
## Produz exatamente as mesmas intenções que o PlayerInputHandler produz
## pelo teclado: vetor de movimento, alvo e sinais attack/skill/interact.
## A cada `decision_interval` ele pontua as ações possíveis a partir do
## contexto (vida, inimigo mais perto, itens, perigo) multiplicado pelos
## POSTURA que o jogador configura no laboratório (28/12/2026):
##   stance  -1 cauteloso <-> +1 agressivo (uma balança só: quanto
##           mais agressivo, menos cauteloso, e vice-versa)
##   support -1 front/egoísmo <-> +1 suporte (protege aliados:
##           ataca quem está atacando um aliado ameaçado; no Healer
##           também pesa a prioridade da cura)
## Ganância e uso de skill saíram: skill usa sempre que coerente e
## o dash de mobilidade está DESATIVADO na IA por enquanto (decisão
## do Lucas; as skills continuam existindo para o modo manual).
## A ação de maior pontuação vence. `current_action` e `current_scores`
## ficam expostos para o HUD mostrar o "pensamento" ao vivo.
##
## Movimento e mira são independentes: o corpo segue a decisão +
## steering, mas a mira fica no inimigo vivo atual mesmo fugindo (com
## arco, ele atira de cobertura enquanto recua — nada de tiro para trás
## por artefato de direção). A skill tem direção própria: o dash de
## desvio aponta para a fuga sem virar a mira para longe do inimigo.
##
## A decisão escolhe a direção desejada; uma camada de steering local
## (só do controlador IA, o modo manual não muda) refina essa direção a
## cada physics frame: fuga em zigue-zague para não ser alvo fácil de
## quem atira e desvio/deslize ao longo de paredes para não ficar preso
## empurrando parede nem encurralado em cantos. Não é pathfinding.

const ACTION_HUNT := "hunt"
const ACTION_RETREAT := "retreat"
const ACTION_RECOVER := "recover"
const ACTION_DODGE := "dodge"
const ACTION_COLLECT := "collect"
const ACTION_EXPLORE := "explore"
const ACTION_HEAL := "heal"

const ACTION_LABELS := {
	ACTION_HUNT: "Caçar / atacar",
	ACTION_RETREAT: "Recuar",
	ACTION_RECOVER: "Recuperar vida",
	ACTION_DODGE: "Desviar (skill)",
	ACTION_COLLECT: "Coletar item",
	ACTION_EXPLORE: "Explorar",
	ACTION_HEAL: "Curar aliado",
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
## Pontos de exploração (centros das salas da dungeon procedural,
## definidos pelo ExpeditionManager). Vazio = arena: o líder fica
## onde está e o time mantém formação ao redor dele, sem marchar de
## volta para a posição inicial entre ondas (playtest 28/12/2026).
var explore_points: Array[Vector2] = []
## Coesão do time (28/12/2026): um líder designado explora; os
## outros ocupam o slot de formação ao redor dele em vez de cada um
## ir para uma sala diferente (era o "time perdido" na procedural).
var is_leader: bool = false
## Slot de formação relativo ao líder (vem da classe).
var formation_offset: Vector2 = Vector2.ZERO
var _visited_explore: Dictionary = {}
## Modo Dungeon Exploração (28/12/2026): objetivo do andar (relíquia
## ou portal) e rota de sala em sala até ele, definidos/atualizados
## pelo ExpeditionManager. Com objetivo, o líder avança rumo a ele em
## vez de rondar salas; quem ficou longe do líder segue a mesma rota
## em vez de tentar atravessar parede em linha reta até o slot.
## Na dungeon a percepção de caça exige linha de visão (ou inimigo
## bem perto): sem isso o time tentava caçar através da parede.
var dungeon_mode: bool = false
var has_objective: bool = false
var objective_point: Vector2 = Vector2.ZERO
var objective_route: Array[Vector2] = []
var _stuck_timer: float = 0.0
var _stuck_anchor: Vector2 = Vector2.ZERO

## Fuga menos previsível (alvo fácil para quem atira): componente lateral
## senoidal somada à direção de afastamento durante recuar/recuperar.
## amplitude = força lateral relativa ao afastamento (0 = linha reta);
## frequency = ciclos de zigue-zague por segundo.
@export var flee_zigzag_amplitude: float = 0.65
@export var flee_zigzag_frequency: float = 1.1

## Consciência de parede (steering local, sem pathfinding): raycasts à
## frente e nas diagonais detectam parede perto e a direção resultante
## desliza ao longo dela em vez de empurrá-la e ficar encurralado.
@export var wall_probe_distance: float = 44.0
@export var wall_whisker_angle_degrees: float = 35.0
@export var wall_avoid_strength: float = 1.6
@export var wall_slide_strength: float = 1.2
@export_flags_2d_physics var wall_collision_mask: int = 1 # layer "Wall"
## Suavização da direção final (maior = responde mais rápido, sem tremida).
@export var steer_smoothing: float = 10.0

## Postura (-1.0 a 1.0 em cada eixo). Padrão vem da classe
## (AdventurerClass); o laboratório sobrescreve por personagem e
## persiste em ExpeditionState.postures.
var stance: float = 0.0 # -1 cauteloso .. +1 agressivo
var support_axis: float = 0.0 # -1 front/egoísmo .. +1 suporte

var posture: Dictionary:
	get:
		return {"stance": stance, "support": support_axis}
	set(value):
		stance = clampf(float(value.get("stance", 0.0)), -1.0, 1.0)
		support_axis = clampf(float(value.get("support", 0.0)), -1.0, 1.0)

## Classe do aventureiro (SkinManager.SkinHumanoid) e papel no time.
var class_id: int = -1
var is_healer: bool = false
var is_mage: bool = false
## Cast parado (Healer/Mage, 28/12/2026): tempo de cast e range
## vêm da definição da classe (AdventurerClass). Durante o cast o
## corpo fica parado na pose do frame 23, piscando na cor do poder.
## Healer: cura INSTANTÂNEA no fim do cast (sem projétil viajando,
## que errava o Warrior em movimento); fora do range ele se aproxima
## antes de castar. Mage: cast longo e só então solta o projétil em
## área, mirado no agrupamento e na posição prevista do alvo.
var cast_time: float = 0.0
var cast_range: float = 220.0
var is_casting: bool = false
var _cast_timer: float = 0.0
var _cast_kind: StringName = &"" # &"heal", &"smite" ou &"mage"
var _cast_target: Node2D
var _cast_blink_timer: float = 0.0
var _anim_ctrl: HumanoideAnimController
## Aventureiros de expedição já nascem equipados: nunca coletam arma
## do cenário. (Coleta continua existindo para outros usos/testes.)
var can_collect: bool = false

var body: CharacterBody2D
var health: HealthComponent
var equipment: EquipmentController

var current_action: String = ACTION_EXPLORE
var current_scores: Dictionary = {}
var target_enemy: Node2D
var target_item: Node2D
## Aliado mais necessitado de cura (só Healer).
var target_ally: Node2D
## Aliado ameaçado que estou protegendo (postura de suporte alta):
## meu alvo vira o inimigo que está atacando ele.
var _protect_ally: Node2D

var _move_vector: Vector2 = Vector2.ZERO
## Direção "crua" que a decisão pediu; o steering (zigue-zague de fuga +
## desvio de parede) transforma nela a cada physics frame.
var _desired_move: Vector2 = Vector2.ZERO
var _fleeing: bool = false
var _flee_time: float = 0.0
var _flee_phase: float = 0.0
## Lado preferido do deslize ao longo da parede; persiste durante o contato
## para não oscilar de um lado para o outro (histerese).
var _slide_sign: float = 1.0
var _was_wall_contact: bool = false
var _aim_pos: Vector2 = Vector2.ZERO
## Direção da próxima skill (dash de desvio = fuga). ZERO = segue a mira.
var _skill_dir: Vector2 = Vector2.ZERO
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
	_anim_ctrl = body.get_node_or_null("AnimCtrl") as HumanoideAnimController

## Aplica a personalidade/distâncias da classe (AdventurerClass).
func apply_class(p_class_id: int) -> void:
	class_id = p_class_id
	is_healer = p_class_id == SkinManager.SkinHumanoid.HEALER
	is_mage = p_class_id == SkinManager.SkinHumanoid.MAGE
	var def := AdventurerClass.definition(p_class_id)
	cast_time = def.get("cast_time", 0.0)
	cast_range = def.get("cast_range", cast_range)
	posture = AdventurerClass.default_posture(p_class_id)
	formation_offset = def.get("formation_offset", Vector2.ZERO)
	ranged_attack_range = def.get("ranged_attack_range", ranged_attack_range)
	ranged_preferred_distance = def.get(
		"ranged_preferred_distance", ranged_preferred_distance)

func set_active(value: bool) -> void:
	_active = value
	if not value:
		# Resgate no meio do cast cancela o cast: nada é solto.
		_cancel_cast()
		_move_vector = Vector2.ZERO
		_desired_move = Vector2.ZERO
		_fleeing = false
		_skill_dir = Vector2.ZERO

func _process(delta: float) -> void:
	if not _active or body == null:
		return
	# Alvo morreu (ou sumiu): limpa na hora e força uma nova decisão no
	# próximo frame, para nunca continuar mirando/atacando um corpo morto.
	if target_enemy != null and not _is_alive(target_enemy):
		target_enemy = null
		_decision_timer = 0.0
	if target_ally != null and not _is_alive(target_ally):
		target_ally = null
		_decision_timer = 0.0
	_attack_timer -= delta
	_dodge_timer -= delta
	_explore_timer -= delta
	if _release_timer >= 0.0:
		_release_timer -= delta
		if _release_timer < 0.0:
			attack_release.emit()
	if is_casting:
		# Castando: parado, sem nova decisão até o cast terminar
		# (o timer de release acima continua, é ele que solta o
		# projétil do Mage no fim do cast).
		_tick_cast(delta)
		return
	_decision_timer -= delta
	if _decision_timer <= 0.0:
		_decision_timer = decision_interval
		_decide()

## Steering contínuo da direção de movimento (zigue-zague de fuga + desvio
## de parede), suavizado para não tremer. Roda no physics frame porque usa
## raycasts no espaço físico.
func _physics_process(delta: float) -> void:
	if not _active or body == null:
		return
	if _fleeing:
		_flee_time += delta
	var target := _compute_steered_direction()
	if target == Vector2.ZERO:
		_move_vector = _move_vector.lerp(Vector2.ZERO, 1.0 - exp(-steer_smoothing * 2.0 * delta))
		if _move_vector.length() < 0.05:
			_move_vector = Vector2.ZERO
		return
	if _move_vector == Vector2.ZERO:
		_move_vector = target
	else:
		_move_vector = _move_vector.lerp(target, 1.0 - exp(-steer_smoothing * delta)).normalized()

## Direção de fuga com zigue-zague (pura/testável): mantém o afastamento
## geral (dot com `away` sempre positivo) e soma uma componente lateral
## senoidal, então ele não corre em linha reta virando alvo fácil.
static func flee_direction(away: Vector2, elapsed: float, amplitude: float,
		frequency: float, phase: float) -> Vector2:
	if away == Vector2.ZERO:
		return Vector2.ZERO
	var base := away.normalized()
	var lateral := base.orthogonal() * sin(phase + elapsed * frequency * TAU) * amplitude
	return (base + lateral).normalized()

func _compute_steered_direction() -> Vector2:
	if _desired_move == Vector2.ZERO:
		return Vector2.ZERO
	var dir := _desired_move.normalized()
	if _fleeing:
		dir = flee_direction(dir, _flee_time, flee_zigzag_amplitude,
			flee_zigzag_frequency, _flee_phase)
	return _apply_wall_avoidance(dir)

## Desvia de parede perto: empurra para longe da parede (normal) e desliza
## ao longo dela (tangencial), escolhendo o lado com mais espaço livre.
## Sem parede no alcance dos probes, devolve a direção intacta.
func _apply_wall_avoidance(dir: Vector2) -> Vector2:
	var whisker := deg_to_rad(wall_whisker_angle_degrees)
	var avoidance := Vector2.ZERO
	var strongest_normal := Vector2.ZERO
	var strongest_closeness := 0.0
	for angle in [0.0, whisker, -whisker]:
		var probe_dir := dir.rotated(angle)
		var hit := _raycast_wall(probe_dir, wall_probe_distance)
		if hit.is_empty():
			continue
		var dist: float = body.global_position.distance_to(hit.position)
		var closeness := clampf(1.0 - dist / wall_probe_distance, 0.0, 1.0)
		avoidance += hit.normal * closeness
		if closeness > strongest_closeness:
			strongest_closeness = closeness
			strongest_normal = hit.normal
	# Já encostado na parede (slide collision do último move_and_slide):
	# conta como contato máximo, mesmo se o raycast sair de dentro dela.
	for i in body.get_slide_collision_count():
		var normal := body.get_slide_collision(i).get_normal()
		if normal.dot(dir) < 0.0:
			avoidance += normal
			if strongest_closeness < 1.0:
				strongest_closeness = 1.0
				strongest_normal = normal
	if strongest_normal == Vector2.ZERO:
		_was_wall_contact = false
		return dir

	var tangent := strongest_normal.orthogonal()
	_slide_sign = _choose_slide_sign(tangent, dir)
	_was_wall_contact = true
	var steered := dir + avoidance * wall_avoid_strength \
		+ tangent * _slide_sign * wall_slide_strength * strongest_closeness
	if steered.length() < 0.01 or steered.normalized().dot(dir) < -0.2:
		# Canto fechado: a soma apontaria de volta para o perigo. Sai de
		# lado, para o lado tangencial com mais espaço livre.
		steered = tangent * _slide_sign
	return steered.normalized()

## Lado do deslize: o que tem mais parede livre à frente; empate mantém o
## lado atual (histerese) e a componente lateral da fuga desempata.
func _choose_slide_sign(tangent: Vector2, dir: Vector2) -> float:
	var clear_plus := _clearance(tangent)
	var clear_minus := _clearance(-tangent)
	if absf(clear_plus - clear_minus) > 8.0:
		return 1.0 if clear_plus > clear_minus else -1.0
	if _was_wall_contact:
		return _slide_sign # já deslizando: não troca de lado no meio
	var alignment := tangent.dot(dir)
	if absf(alignment) > 0.25:
		return 1.0 if alignment > 0.0 else -1.0
	return _slide_sign

func _clearance(dir: Vector2) -> float:
	var hit := _raycast_wall(dir, wall_probe_distance)
	if hit.is_empty():
		return wall_probe_distance
	return body.global_position.distance_to(hit.position)

func _raycast_wall(dir: Vector2, length: float) -> Dictionary:
	var from := body.global_position
	var query := PhysicsRayQueryParameters2D.create(
		from, from + dir * length, wall_collision_mask, [body.get_rid()])
	query.collide_with_areas = false
	query.collide_with_bodies = true
	return body.get_world_2d().direct_space_state.intersect_ray(query)

## Pontuação pura (testável sem cena): contexto + postura -> scores.
## A balança stance vira agressividade/cautela opostas; support
## pesa a cura do Healer (proteger aliado é escolha de alvo, no
## _decide). Sem ganância e sem dash: collect/dodge nunca vencem.
static func compute_scores(ctx: Dictionary, w: Dictionary) -> Dictionary:
	var hp: float = ctx.get("hp_ratio", 1.0)
	var enemy_dist: float = ctx.get("enemy_dist", -1.0)
	var enemies_near: int = ctx.get("enemies_near", 0)
	var _item_dist: float = ctx.get("item_dist", -1.0)
	var ally_missing_ratio: float = ctx.get("ally_missing_ratio", 0.0)
	var ally_dist: float = ctx.get("ally_dist", -1.0)

	var stance_value := clampf(float(w.get("stance", 0.0)), -1.0, 1.0)
	var support_axis_value := clampf(float(w.get("support", 0.0)), -1.0, 1.0)
	var aggression := 1.05 + stance_value * 0.85
	var caution := 1.05 - stance_value * 0.85
	# Cura sempre relevante para o Healer; suporte alto prioriza mais.
	var support := 1.4 + support_axis_value * 0.9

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

	# Dash desativado na IA e coleta fora da decisão (moedas são
	# absorvidas por proximidade, arma ninguém pega do chão).
	var dodge := 0.0
	var collect := 0.0

	# Curar: prioridade do Healer quando há aliado machucado. Cai se o
	# próprio Healer está quase morrendo (aí recuar/recuperar vence).
	var heal := 0.0
	if ally_dist >= 0.0 and ally_missing_ratio > 0.08:
		heal = support * (0.6 + ally_missing_ratio * 1.6)
		heal *= clampf(hp * 2.0, 0.25, 1.0)

	return {
		ACTION_HEAL: heal,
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
	# Mage mira agrupamento (dano em área): alvo é o inimigo com
	# mais vizinhos dentro do raio da explosão, não o mais perto.
	target_enemy = _best_cluster_enemy() if is_mage \
		else _nearest_in_group(&"enemies", true)
	# Postura de suporte: proteger aliado ameaçado vem antes do
	# próprio alvo (front/egoísmo, support baixo, mantém o dele).
	# Healer já protege curando, então não troca o alvo aqui.
	_protect_ally = null
	if support_axis > 0.25 and not is_healer:
		var threat := _threat_to_ally()
		if not threat.is_empty():
			target_enemy = threat["enemy"]
			_protect_ally = threat["ally"]
	target_item = _nearest_in_group(&"items") if can_collect else null
	target_ally = _most_needy_ally() if is_healer else null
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
	var ally_dist := -1.0
	var ally_missing := 0.0
	if target_ally:
		ally_dist = body.global_position.distance_to(target_ally.global_position)
		var ally_health := target_ally.get_node_or_null("HealthComponent") as HealthComponent
		if ally_health:
			ally_missing = 1.0 - ally_health.hp_ratio()

	var weapon := equipment.get_selected_weapon() if equipment else null
	var ctx := {
		"hp_ratio": health.hp_ratio() if health else 1.0,
		"enemy_dist": enemy_dist,
		"enemies_near": enemies_near,
		"item_dist": item_dist,
		"unarmed": weapon != null and weapon.name == "unarmed",
		"dodge_ready": _dodge_timer <= 0.0,
		"collect_allowed": can_collect,
		"ally_dist": ally_dist,
		"ally_missing_ratio": ally_missing,
	}
	current_scores = compute_scores(ctx, posture)
	var action := best_action(current_scores)
	if action != current_action:
		current_action = action
		decision_changed.emit(current_action, current_scores)
	_execute(action, weapon, enemy_dist, item_dist)

func _execute(action: String, weapon: WeaponData, enemy_dist: float, item_dist: float) -> void:
	# Fuga (recuar/recuperar) ganha zigue-zague no steering; fase aleatória
	# a cada fuga nova para o padrão não ser sempre o mesmo.
	var fleeing_now := action in [ACTION_RETREAT, ACTION_RECOVER]
	if fleeing_now and not _fleeing:
		_flee_time = 0.0
		_flee_phase = randf() * TAU
	_fleeing = fleeing_now
	match action:
		ACTION_HEAL:
			if target_ally == null or not _is_alive(target_ally):
				_desired_move = Vector2.ZERO
				return
			_aim_pos = target_ally.global_position
			var to_ally := target_ally.global_position - body.global_position
			# Cura instantânea com range: fora do range, aproxima até
			# entrar (margem para não castar bem na borda); dentro,
			# para e casta. Sem projétil viajando.
			if to_ally.length() > cast_range * 0.92:
				_desired_move = to_ally.normalized()
			else:
				_desired_move = Vector2.ZERO
				_try_start_cast(&"heal", target_ally)
		ACTION_HUNT:
			if target_enemy == null:
				_desired_move = Vector2.ZERO
				return
			_aim_pos = target_enemy.global_position
			var to_enemy := target_enemy.global_position - body.global_position
			if is_healer:
				# Ninguém para curar: dano instantâneo menor (metade
				# da cura) em inimigo dentro do range de cast. Ele
				# NÃO persegue inimigo para isso — fora do range,
				# mantém formação com o time.
				if enemy_dist <= cast_range * 0.92:
					_desired_move = Vector2.ZERO
					_try_start_cast(&"smite", target_enemy)
				else:
					_execute_explore()
			elif is_mage:
				# Cast longo parado; perto demais, recua para ganhar
				# distância antes de castar (ele é lento, o inimigo
				# também, então o kite funciona).
				if enemy_dist > ranged_attack_range:
					_desired_move = to_enemy.normalized()
				elif enemy_dist < 55.0:
					_desired_move = -to_enemy.normalized()
				else:
					_desired_move = Vector2.ZERO
					_try_start_cast(&"mage", target_enemy)
			else:
				var ranged := weapon != null and weapon.range_type == WeaponData.RangeType.RANGED
				var range_limit := ranged_attack_range if ranged else melee_attack_range
				if enemy_dist > range_limit:
					_desired_move = to_enemy.normalized()
					if not ranged and _protect_ally != null \
							and _is_alive(_protect_ally):
						# Warrior suporte: entra entre o inimigo e o
						# aliado ameaçado em vez de ir direto ao alvo.
						var ally_pos := _protect_ally.global_position
						var guard_point := ally_pos + \
							(target_enemy.global_position - ally_pos) \
								.normalized() * 42.0
						if body.global_position.distance_to(guard_point) > 24.0:
							_desired_move = (guard_point
								- body.global_position).normalized()
				elif ranged and enemy_dist < ranged_preferred_distance * 0.6:
					_desired_move = -to_enemy.normalized()
				else:
					_desired_move = Vector2.ZERO
					_try_attack(ranged)
		ACTION_RETREAT, ACTION_RECOVER:
			if target_enemy:
				# Corpo foge, mira fica no inimigo: com arco ele atira de
				# cobertura na direção do inimigo enquanto recua (se o
				# mago não zerou a agressividade). Melee não ataca fugindo.
				_desired_move = (body.global_position - target_enemy.global_position).normalized()
				# Cobertura só do Archer: Healer/Mage precisam parar
				# para castar, então fugindo eles só fogem.
				var ranged := weapon != null and weapon.range_type == WeaponData.RangeType.RANGED \
					and not is_healer and not is_mage
				if ranged and enemy_dist <= ranged_attack_range \
						and stance > -0.9:
					_try_attack(true)
			else:
				_desired_move = Vector2.ZERO
		ACTION_DODGE:
			# Dash desativado na IA por enquanto (28/12/2026): se esta
			# ação aparecer, vira só recuo a pé, sem emitir skill.
			if target_enemy:
				_desired_move = (body.global_position
					- target_enemy.global_position).normalized()
		ACTION_COLLECT:
			if target_item == null:
				_desired_move = Vector2.ZERO
				return
			_aim_pos = target_item.global_position
			if item_dist > 18.0:
				_desired_move = (target_item.global_position - body.global_position).normalized()
			else:
				_desired_move = Vector2.ZERO
				interact.emit()
		_:
			_execute_explore()

## Sem inimigo: exploração em grupo. Quem não é líder ocupa o slot
## de formação ao redor do líder (âncora) e para ao chegar — nada de
## vagar sozinho. O líder, na procedural, vai para a sala não
## visitada mais perto (exploração sistemática, sem sortear sala do
## outro lado do mapa); na arena (sem explore_points), fica onde
## está aguardando a próxima onda, com o time em formação.
func _execute_explore() -> void:
	var anchor := _team_anchor()
	if anchor != null:
		# Longe do líder na dungeon (ficou para trás castando/curando):
		# segue a rota do objetivo em vez de atravessar parede até o slot.
		if has_objective and not objective_route.is_empty() \
				and body.global_position.distance_to(
					anchor.global_position) > 220.0:
			_follow_objective_route()
			return
		var slot := anchor.global_position + formation_offset
		_aim_pos = anchor.global_position
		var to_slot := slot - body.global_position
		_desired_move = to_slot.normalized() if to_slot.length() > 26.0 \
			else Vector2.ZERO
		return
	if has_objective:
		# Líder com objetivo do andar: avança pela rota de salas até
		# a relíquia/portal. Combate continua vencendo quando há
		# ameaça visível (hunt pontua mais que explore).
		_follow_objective_route()
		return
	if explore_points.is_empty():
		# Arena: aguardar no lugar (sem voltar para o spawn).
		_aim_pos = body.global_position + Vector2.RIGHT * 120.0
		_desired_move = Vector2.ZERO
		return
	# Líder na procedural: sala não visitada mais perto; ao chegar,
	# marca visitada. Visitou todas: recomeça a ronda.
	if _explore_point != Vector2.ZERO \
			and body.global_position.distance_to(_explore_point) < 36.0:
		_visited_explore[_explore_point] = true
		_explore_point = Vector2.ZERO
	if _explore_point == Vector2.ZERO:
		var best := Vector2.ZERO
		var best_dist := INF
		for point in explore_points:
			if _visited_explore.has(point):
				continue
			var dist := body.global_position.distance_squared_to(point)
			if dist < best_dist:
				best_dist = dist
				best = point
		if best == Vector2.ZERO:
			_visited_explore.clear()
			best = explore_points[0]
		_explore_point = best
	_aim_pos = _explore_point
	_desired_move = (_explore_point - body.global_position).normalized()

## Segue os pontos da rota do objetivo (centros de sala e dobras de
## corredor), consumindo os já alcançados. Anti-travamento: se em 3s
## o corpo quase não saiu do lugar tentando avançar, pula o ponto
## atual (o manager recalcula a rota a cada 1,5s de qualquer forma).
func _follow_objective_route() -> void:
	while not objective_route.is_empty() \
			and body.global_position.distance_to(objective_route[0]) < 30.0:
		objective_route.pop_front()
	var goal := objective_route[0] if not objective_route.is_empty() \
		else objective_point
	_aim_pos = goal
	var to_goal := goal - body.global_position
	_desired_move = to_goal.normalized() if to_goal.length() > 14.0 \
		else Vector2.ZERO
	if _desired_move == Vector2.ZERO:
		_stuck_timer = 0.0
		_stuck_anchor = body.global_position
		return
	_stuck_timer += decision_interval
	if body.global_position.distance_to(_stuck_anchor) > 24.0:
		_stuck_anchor = body.global_position
		_stuck_timer = 0.0
	elif _stuck_timer >= 3.0:
		_stuck_timer = 0.0
		_stuck_anchor = body.global_position
		if objective_route.size() > 1:
			objective_route.pop_front()


## --- Cast parado (Healer/Mage) ---
##
## O cast é compromisso: durante cast_time o corpo fica parado na
## pose do frame 23 piscando na cor do poder, sem nova decisão.
## Dano sofrido não interrompe; resgate/morte cancela (set_active).
## No fim: Healer aplica cura/dano instantâneo no alvo (se ele saiu
## um pouco do range, completa — folga de 25%; se saiu muito ou
## morreu, cancela sem efeito). Mage solta o projétil em área pelo
## fluxo normal de ataque (attack -> mira -> attack_release), com
## aiming_time_limit = cast_time no manager: cast completo = dano
## cheio e precisão máxima, como o arco carregado.
func _try_start_cast(kind: StringName, target: Node2D) -> void:
	if is_casting or _attack_timer > 0.0 or target == null \
			or not _is_alive(target):
		return
	is_casting = true
	_cast_kind = kind
	_cast_target = target
	_cast_timer = cast_time
	_cast_blink_timer = 0.0
	_desired_move = Vector2.ZERO
	_move_vector = Vector2.ZERO
	_fleeing = false
	if _anim_ctrl:
		_anim_ctrl.set_casting_pose(true)
	_blink_cast_color()
	if kind == &"mage":
		# Entra no estado de mira ranged já no início do cast; o
		# projétil só sai no attack_release, cast_time depois.
		attack.emit()
		_release_timer = cast_time

func _tick_cast(delta: float) -> void:
	_desired_move = Vector2.ZERO
	_move_vector = Vector2.ZERO
	if health != null and not health.alive:
		_cancel_cast()
		return
	_cast_blink_timer -= delta
	if _cast_blink_timer <= 0.0:
		_cast_blink_timer = 0.35
		_blink_cast_color()
	_cast_timer -= delta
	if _cast_timer > 0.0:
		return
	var kind := _cast_kind
	var target := _cast_target
	_end_cast_pose()
	if kind == &"mage":
		# O projétil sai pelo attack_release (mesmo timer); aqui só
		# encerra a pose e agenda o próximo cast.
		_attack_timer = 0.5
		return
	_attack_timer = 0.35
	if target == null or not _is_alive(target):
		return
	if body.global_position.distance_to(target.global_position) \
			> cast_range * 1.25:
		return # alvo saiu muito do range durante o cast: cancela
	_apply_instant_cast(kind, target)

func _cancel_cast() -> void:
	if not is_casting:
		return
	_release_timer = -1.0
	_end_cast_pose()

func _end_cast_pose() -> void:
	is_casting = false
	_cast_kind = &""
	_cast_target = null
	if _anim_ctrl:
		_anim_ctrl.set_casting_pose(false)

## Piscadinha na cor do poder (verde Healer, violeta Mage), vinda
## do FX configurado na arma.
func _blink_cast_color() -> void:
	var weapon := equipment.get_selected_weapon() if equipment else null
	var skin := body.get_node_or_null("Skin") as Sprite2D
	if weapon == null or skin == null:
		return
	var c := weapon.projectile_fx_color
	Utils.flash_color(skin, Color(
		0.35 + c.r * 1.8, 0.35 + c.g * 1.8, 0.35 + c.b * 1.8), 0.18)

## Efeito instantâneo do Healer no fim do cast: explosão de
## partículas acima dos sprites + flash + popup, direto no alvo,
## sem projétil viajando. Cura = damage da arma (30); dano em
## inimigo = metade (15), como era no projétil.
func _apply_instant_cast(kind: StringName, target: Node2D) -> void:
	var weapon := equipment.get_selected_weapon() if equipment else null
	if weapon == null:
		return
	var hurtbox := target.get_node_or_null("Hurtbox") as Hurtbox
	if hurtbox == null:
		return
	if kind == &"heal":
		hurtbox.take_heal(weapon.damage)
	else:
		hurtbox.take_damage(maxi(1, weapon.damage / 2),
			weapon.knockback_force, body.global_position)
	ProjectileComponent.spawn_impact_fx(get_tree().root, target,
		target.global_position, weapon.projectile_fx_texture,
		weapon.projectile_fx_color, weapon.projectile_fx_frames, true)
	var sound := body.get_node_or_null("WeaponSound") as AudioStreamPlayer2D
	if sound:
		sound.pitch_scale = randf_range(0.9, 1.1)
		sound.play()

## Alvo do Mage: inimigo vivo com mais vizinhos dentro do raio da
## explosão (72px da arma); empate pelo mais perto.
func _best_cluster_enemy() -> Node2D:
	var weapon := equipment.get_selected_weapon() if equipment else null
	var radius: float = weapon.projectile_aoe_radius if weapon else 72.0
	if radius <= 0.0:
		radius = 72.0
	var enemies: Array[Node2D] = []
	for node in get_tree().get_nodes_in_group(&"enemies"):
		if is_instance_valid(node) and node is Node2D and _is_alive(node):
			var dist := body.global_position.distance_to(node.global_position)
			if dist <= perception_range and _can_perceive(node, dist):
				enemies.append(node)
	var best: Node2D = null
	var best_count := -1
	var best_dist := INF
	for enemy in enemies:
		var count := 0
		for other in enemies:
			if enemy.global_position.distance_to(other.global_position) \
					<= radius:
				count += 1
		var dist := body.global_position.distance_to(enemy.global_position)
		if count > best_count or (count == best_count and dist < best_dist):
			best = enemy
			best_count = count
			best_dist = dist
	return best

## Mira do Mage: centro do agrupamento ao redor do alvo, adiantado
## pela velocidade dele durante o voo do projétil (precisão do cast
## longo: cast completo também é dano cheio, via aiming_time_limit).
func _mage_aim_pos() -> Vector2:
	var weapon := equipment.get_selected_weapon() if equipment else null
	var radius: float = weapon.projectile_aoe_radius if weapon else 72.0
	var center := target_enemy.global_position
	var count := 1
	for node in get_tree().get_nodes_in_group(&"enemies"):
		if node == target_enemy or not is_instance_valid(node) \
				or not (node is Node2D) or not _is_alive(node):
			continue
		if target_enemy.global_position.distance_to(node.global_position) \
				<= radius:
			center += node.global_position
			count += 1
	center /= float(count)
	if target_enemy is CharacterBody2D:
		# Projétil do Mage: 6.5px/frame de física ~= 390px/s.
		var travel := body.global_position.distance_to(center) / 390.0
		center += (target_enemy as CharacterBody2D).velocity * travel
	return center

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

## Ameaça a aliado: {enemy, ally} do aliado mais ferido (HP < 65%)
## com inimigo vivo colado nele (< 120px, já atacando). Vazio se
## ninguém está ameaçado. É o coração da postura de suporte.
func _threat_to_ally() -> Dictionary:
	var best: Dictionary = {}
	var best_missing := 0.35
	for node in get_tree().get_nodes_in_group(&"adventurers"):
		if not is_instance_valid(node) or not (node is Node2D) \
				or node == body or not _is_alive(node):
			continue
		var ally_health := node.get_node_or_null("HealthComponent") \
			as HealthComponent
		if ally_health == null:
			continue
		var missing := 1.0 - ally_health.hp_ratio()
		if missing <= best_missing:
			continue
		var nearest_enemy: Node2D = null
		var nearest_dist := 120.0
		for enemy in get_tree().get_nodes_in_group(&"enemies"):
			if not is_instance_valid(enemy) or not (enemy is Node2D) \
					or not _is_alive(enemy):
				continue
			var dist: float = node.global_position.distance_to(
				enemy.global_position)
			if dist < nearest_dist and _can_perceive(enemy,
					body.global_position.distance_to(enemy.global_position)):
				nearest_dist = dist
				nearest_enemy = enemy
		if nearest_enemy != null:
			best_missing = missing
			best = {"enemy": nearest_enemy, "ally": node}
	return best

## Aliado vivo mais necessitado: maior fração de HP faltando.
func _most_needy_ally() -> Node2D:
	var best: Node2D = null
	var best_missing := 0.08
	for node in get_tree().get_nodes_in_group(&"adventurers"):
		if not is_instance_valid(node) or not (node is Node2D) or node == body:
			continue
		if not _is_alive(node):
			continue
		if body.global_position.distance_to(node.global_position) > perception_range:
			continue
		var ally_health := node.get_node_or_null("HealthComponent") as HealthComponent
		if ally_health == null:
			continue
		var missing := 1.0 - ally_health.hp_ratio()
		if missing > best_missing:
			best_missing = missing
			best = node
	return best

## Âncora do time para acompanhar: o líder designado vivo; sem
## líder designado, Warrior vivo mais perto, senão o aliado vivo
## mais perto. O líder não tem âncora (ele explora/aguarda).
func _team_anchor() -> Node2D:
	if is_leader:
		return null
	var best: Node2D = null
	var best_dist := INF
	var best_warrior: Node2D = null
	var best_warrior_dist := INF
	for node in get_tree().get_nodes_in_group(&"adventurers"):
		if not is_instance_valid(node) or not (node is Node2D) or node == body:
			continue
		if not _is_alive(node):
			continue
		var dist: float = body.global_position.distance_to(node.global_position)
		if dist < best_dist:
			best_dist = dist
			best = node
		var other_brain := node.get_node_or_null("HeroBrain") as HeroBrain
		if other_brain and (other_brain.is_leader \
				or other_brain.class_id == SkinManager.SkinHumanoid.WARRIOR) \
				and dist < best_warrior_dist:
			best_warrior_dist = dist
			best_warrior = node
	return best_warrior if best_warrior != null else best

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
		if dist < best_dist and _can_perceive(node, dist):
			best_dist = dist
			best = node
	return best

## Na dungeon, inimigo atrás da parede não é alvo de caça (o time
## avançava em linha reta e ficava empurrando parede); bem perto
## conta mesmo sem visão, porque ele já está batendo no time.
## Na arena (sala única) nada muda.
func _can_perceive(node: Node2D, dist: float) -> bool:
	if not dungeon_mode or dist < 170.0:
		return true
	if dist > 340.0:
		return false
	var query := PhysicsRayQueryParameters2D.create(
		body.global_position, node.global_position, wall_collision_mask)
	var exclude: Array[RID] = [body.get_rid()]
	if node is CollisionObject2D:
		exclude.append((node as CollisionObject2D).get_rid())
	query.exclude = exclude
	query.collide_with_areas = false
	return body.get_world_2d().direct_space_state \
		.intersect_ray(query).is_empty()

# --- Interface do controlador (mesma que o teclado implementa) ---

func process() -> void:
	pass # A decisão roda no _process com intervalo próprio.

func get_movement_vector() -> Vector2:
	return _move_vector if _active else Vector2.ZERO

func get_aim_pos() -> Vector2:
	# Curando, a mira é o aliado. Senão, mira viva no inimigo atual em
	# qualquer ação, inclusive fugindo. Sem inimigo, vale o ponto da
	# decisão (âncora do time, exploração).
	if current_action == ACTION_HEAL and target_ally != null \
			and _is_alive(target_ally):
		return target_ally.global_position
	if target_enemy != null and _is_alive(target_enemy):
		if is_mage:
			return _mage_aim_pos()
		return target_enemy.global_position
	return _aim_pos

func get_aim_dir() -> Vector2:
	if body == null:
		return Vector2.ZERO
	# Sempre a partir da mira viva (get_aim_pos), nunca do _aim_pos velho
	# da última decisão — era daí que saía tiro para trás.
	var dir := get_aim_pos() - body.global_position
	return dir.normalized() if dir.length() > 0.01 else Vector2.DOWN

## Direção da skill: a que a decisão preparou (desvio = fuga);
## sem preparo, segue a mira como no manual.
func get_skill_dir() -> Vector2:
	return _skill_dir if _skill_dir != Vector2.ZERO else get_aim_dir()

func reset_movement() -> void:
	_move_vector = Vector2.ZERO
	_desired_move = Vector2.ZERO
	_fleeing = false
	_skill_dir = Vector2.ZERO
