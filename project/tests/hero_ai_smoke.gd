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
