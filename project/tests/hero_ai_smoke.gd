extends SceneTree

## Smoke test headless do modo idle:
##   godot --headless --path . --script res://project/tests/hero_ai_smoke.gd
## Sai com código 0 se tudo passar, 1 se algo falhar.

var failures: Array[String] = []

func check(condition: bool, label: String) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures.append(label)

func _init() -> void:
	await process_frame
	# 1) Utility AI pura: contexto + pesos -> decisão.
	var w := {"aggression": 1.0, "caution": 1.0, "greed": 0.8, "skill_use": 1.0}
	var scores := HeroBrain.compute_scores(
		{"hp_ratio": 1.0, "enemy_dist": 30.0, "enemies_near": 1, "item_dist": -1.0}, w)
	check(HeroBrain.best_action(scores) == HeroBrain.ACTION_HUNT,
		"vida cheia + inimigo perto = cacar/atacar")

	scores = HeroBrain.compute_scores(
		{"hp_ratio": 0.2, "enemy_dist": 60.0, "enemies_near": 1, "item_dist": -1.0}, w)
	check(HeroBrain.best_action(scores) in [HeroBrain.ACTION_RETREAT, HeroBrain.ACTION_DODGE],
		"vida baixa + inimigo perto = recuar/desviar")

	scores = HeroBrain.compute_scores(
		{"hp_ratio": 0.45, "enemy_dist": -1.0, "enemies_near": 0, "item_dist": -1.0}, w)
	check(HeroBrain.best_action(scores) == HeroBrain.ACTION_RECOVER,
		"machucado e sem inimigo perto = recuperar vida")

	scores = HeroBrain.compute_scores(
		{"hp_ratio": 1.0, "enemy_dist": -1.0, "enemies_near": 0,
		 "item_dist": 80.0, "unarmed": true}, w)
	check(HeroBrain.best_action(scores) == HeroBrain.ACTION_COLLECT,
		"desarmado + item perto = coletar")

	var coward := {"aggression": 0.1, "caution": 2.0, "greed": 0.0, "skill_use": 0.0}
	scores = HeroBrain.compute_scores(
		{"hp_ratio": 0.55, "enemy_dist": 50.0, "enemies_near": 1, "item_dist": -1.0}, coward)
	check(HeroBrain.best_action(scores) == HeroBrain.ACTION_RETREAT,
		"pesos de cautela alta mudam a decisao (treinamento funciona)")

	# 2) HealthComponent: regen fora de combate + piso de resgate.
	var health := HealthComponent.new()
	health.max_hp = 100
	root.add_child(health)
	health.regen_enabled = true
	health.regen_delay = 0.2
	health.regen_per_second = 50.0
	health.apply_damage(40)
	check(health.current_hp == 60, "dano aplicado")
	await create_timer(0.6).timeout
	check(health.current_hp > 60, "regenerou sem tomar dano (hp=%d)" % health.current_hp)

	health.rescue_floor_hp = 15
	var rescued := [false]
	health.rescue_requested.connect(func() -> void: rescued[0] = true)
	health.apply_damage(999)
	check(rescued[0] and health.alive and health.current_hp == 15,
		"resgate dispara antes da morte e limita o HP ao piso")
	health.queue_free()

	# 3) Loop completo: cena do modo idle, laboratorio -> expedicao -> resgate.
	var scene: PackedScene = load("res://project/scenes/ExpeditionLoop.tscn")
	var loop := scene.instantiate()
	root.add_child(loop)
	await process_frame
	await process_frame
	check(loop.brain != null, "HeroBrain plugado como controlador do heroi")
	check(loop.hero.get_node("StateMachine").input_handler == loop.brain,
		"state machine ouvindo o cerebro (mesmo mecanismo do teclado)")
	check(paused, "laboratorio aberto e jogo pausado no inicio")

	loop._start_expedition()
	check(not paused and loop._in_expedition, "expedicao comecou")
	# Deixa a IA decidir por ~2s de jogo.
	for i in 120:
		await physics_frame
	print("decisao apos 2s: ", loop.brain.current_action, " scores=", loop.brain.current_scores)
	check(not loop.brain.current_scores.is_empty(), "IA pontuando acoes ao vivo")

	# 4) Inimigos do modo expedicao: sem range de deteccao, ja nascem com
	# o heroi como alvo e perseguem mesmo de longe (fora do awareness).
	var enemies := get_nodes_in_group(&"enemies")
	check(not enemies.is_empty(), "inimigos spawnados na expedicao")
	if not enemies.is_empty():
		var far_enemy: Node2D = enemies[0]
		var far_ai := far_enemy.get_node("EnemyAIComponenent") as EnemyAIComponenent
		check(far_ai.always_target_player, "inimigo da expedicao sem range de deteccao")
		check(far_ai.target != null, "inimigo ja spawna com o heroi como alvo")
		# Bem longe do heroi (awareness antigo tem raio ~127).
		far_enemy.global_position = loop.hero.global_position + Vector2(600, 0)
		for i in 10:
			await physics_frame
		check(far_ai.last_decision == EnemyAIComponenent.AIDecision.CHASE,
			"inimigo longe persegue o heroi (decisao=%s)" % far_ai.last_decision)
		check(far_ai.get_movement_vector().x < 0.0,
			"inimigo se move na direcao do heroi")

	# 5) Heroi nao ataca inimigo morto: alvo limpo e decisao recalculada.
	enemies = get_nodes_in_group(&"enemies")
	if not enemies.is_empty():
		var victim: Node2D = enemies[0]
		victim.global_position = loop.hero.global_position + Vector2(30, 0)
		for i in 20:
			await physics_frame
		check(loop.brain.target_enemy == victim,
			"heroi mira o inimigo vivo mais perto")
		(victim.get_node("HealthComponent") as HealthComponent).apply_damage(999)
		for i in 20:
			await physics_frame
		check(loop.brain.target_enemy != victim,
			"heroi limpa o alvo morto e recalcula a decisao")
		check(loop.brain.target_enemy == null
			or (loop.brain.target_enemy.get_node("HealthComponent") as HealthComponent).alive,
			"novo alvo (se houver) esta vivo")
		check(not victim.is_in_group(&"enemies"),
			"corpo morto sai do grupo enemies")
		check(not (victim.get_node("Hurtbox") as Area2D).monitorable,
			"hurtbox do corpo morto desligada")

	# 6) Fuga em zigue-zague: componente lateral varia com o tempo (nao e
	# linha reta) sem perder o afastamento geral.
	var away := Vector2.RIGHT
	var laterals: Array[float] = []
	var keeps_away := true
	for i in 24:
		var dir := HeroBrain.flee_direction(away, float(i) * 0.1, 0.65, 1.1, 0.0)
		laterals.append(dir.y)
		if dir.dot(away) < 0.5:
			keeps_away = false
	check(keeps_away, "fuga mantem o afastamento geral (dot > 0.5)")
	check(laterals.max() > 0.3 and laterals.min() < -0.3,
		"fuga tem componente lateral variavel dos dois lados (zigue-zague)")

	# 7) Parede na fuga: desliza ao longo dela em vez de ficar preso
	# empurrando. Cena minima longe da dungeon: parede vertical a direita,
	# heroi fugindo direto para ela.
	var wall := StaticBody2D.new()
	wall.collision_layer = 1 # layer "Wall"
	wall.collision_mask = 0
	var wall_shape := CollisionShape2D.new()
	var wall_rect := RectangleShape2D.new()
	wall_rect.size = Vector2(16, 600)
	wall_shape.shape = wall_rect
	wall.add_child(wall_shape)
	wall.global_position = Vector2(5040, 5000)
	root.add_child(wall)

	var runner := CharacterBody2D.new()
	runner.motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	var runner_shape := CollisionShape2D.new()
	var runner_circle := CircleShape2D.new()
	runner_circle.radius = 6.0
	runner_shape.shape = runner_circle
	runner.add_child(runner_shape)
	runner.global_position = Vector2(5000, 5000)
	root.add_child(runner)

	var brain := HeroBrain.new()
	runner.add_child(brain)
	brain.setup(runner, null, null)
	brain.set_process(false) # sem decisoes: so o steering manda aqui
	brain._desired_move = Vector2.RIGHT
	brain._fleeing = true
	var start_pos := runner.global_position
	for i in 120: # ~2s fugindo contra a parede
		await physics_frame
		runner.velocity = brain.get_movement_vector() * 100.0
		runner.move_and_slide()
	print("fuga contra parede: de ", start_pos, " para ", runner.global_position)
	check(runner.global_position.x < 5032.0,
		"heroi nao atravessa a parede (x=%.1f)" % runner.global_position.x)
	check(absf(runner.global_position.y - start_pos.y) > 35.0,
		"heroi desliza lateralmente ao longo da parede (dy=%.1f)"
			% (runner.global_position.y - start_pos.y))
	# Canto: segunda parede embaixo, fuga diagonal direto para o canto.
	# Ele tem que sair de lado, nao ficar preso empurrando o canto.
	var wall2 := StaticBody2D.new()
	wall2.collision_layer = 1
	wall2.collision_mask = 0
	var wall2_shape := CollisionShape2D.new()
	var wall2_rect := RectangleShape2D.new()
	wall2_rect.size = Vector2(600, 16)
	wall2_shape.shape = wall2_rect
	wall2.add_child(wall2_shape)
	wall2.global_position = Vector2(5000, 5040)
	root.add_child(wall2)
	runner.global_position = Vector2(5000, 5000)
	runner.velocity = Vector2.ZERO
	brain._move_vector = Vector2.ZERO
	brain._was_wall_contact = false
	brain._flee_time = 0.0
	brain._desired_move = Vector2(1, 1).normalized()
	for i in 180: # ~3s fugindo para o canto
		await physics_frame
		runner.velocity = brain.get_movement_vector() * 100.0
		runner.move_and_slide()
	print("fuga para o canto: terminou em ", runner.global_position)
	check(runner.global_position.x < 4975.0 or runner.global_position.y < 4975.0,
		"heroi sai do canto em vez de ficar encurralado (pos=%s)"
			% runner.global_position)
	brain.queue_free()
	runner.queue_free()
	wall.queue_free()
	wall2.queue_free()
	await physics_frame

	# 8) Movimento x mira separados (twin-stick).
	# 8a) Manual: WASD move para um lado, mira para o outro; skill sai
	# na direção da mira (mouse), não na do movimento.
	var manual_body := CharacterBody2D.new()
	manual_body.global_position = Vector2(8000, 8000)
	var manual = load(
		"res://project/scripts/humanoids/player/player_input_handler.gd").new()
	manual_body.add_child(manual)
	manual.owner = manual_body
	root.add_child(manual_body)
	await physics_frame
	Input.action_press("move_right")
	check(manual.get_movement_vector().x > 0.9,
		"manual: WASD (move_right) move para a direita")
	manual.has_aim_override = true
	manual.aim_override_pos = manual_body.global_position + Vector2(-100, 0)
	check(manual.get_aim_dir().x < -0.9,
		"manual: mira oposta ao movimento (mouse a esquerda)")
	check(manual.get_skill_dir().x < -0.9,
		"manual: dash/skill sai na direcao da mira")
	Input.action_release("move_right")
	check(manual.get_movement_vector() == Vector2.ZERO,
		"manual: soltar a tecla para o movimento")
	manual_body.queue_free()

	# 8b) IA: fugindo do inimigo (a direita), o corpo vai para a esquerda
	# mas a mira e o tiro de cobertura vão para o inimigo; o dash de
	# desvio afasta sem virar a mira para trás.
	var brain2_body := CharacterBody2D.new()
	brain2_body.global_position = Vector2(9000, 9000)
	root.add_child(brain2_body)
	var brain2 := HeroBrain.new()
	brain2_body.add_child(brain2)
	brain2.setup(brain2_body, null, null)
	brain2.set_process(false) # decisões manuais via _execute abaixo
	var foe := Node2D.new()
	foe.global_position = brain2_body.global_position + Vector2(100, 0)
	root.add_child(foe)
	brain2.target_enemy = foe
	var bow := WeaponData.new()
	bow.range_type = WeaponData.RangeType.RANGED
	var shots := [0]
	brain2.attack.connect(func() -> void: shots[0] += 1)
	brain2._execute(HeroBrain.ACTION_RETREAT, bow, 100.0, -1.0)
	check(brain2._desired_move.x < -0.9,
		"IA fugindo: movimento para longe do inimigo")
	check(brain2.get_aim_dir().x > 0.9,
		"IA fugindo: mira continua no inimigo (sem tiro para tras)")
	check(shots[0] == 1,
		"IA fugindo com arco: atira de cobertura no inimigo")
	brain2._execute(HeroBrain.ACTION_DODGE, bow, 100.0, -1.0)
	check(brain2.get_skill_dir().x < -0.9,
		"IA desvio: dash afasta do inimigo")
	check(brain2.get_aim_dir().x > 0.9,
		"IA desvio: mira nao vira para tras por causa do dash")
	brain2_body.queue_free()
	foe.queue_free()
	await physics_frame

	# Dano fatal -> resgate -> reload -> laboratorio com resultado.
	loop.hero_health.apply_damage(999)
	await process_frame
	await process_frame
	await process_frame
	var state = root.get_node_or_null("ExpeditionState")
	check(state != null and not state.last_result.is_empty(),
		"resultado da expedicao registrado apos resgate")
	check(state.last_result.get("reason") == "resgatado", "motivo do fim = resgatado")

	print("FALHAS: ", failures.size())
	quit(1 if failures.size() > 0 else 0)
