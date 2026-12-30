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
	# 1) Utility AI pura: contexto + postura -> decisão.
	var w := {"stance": 0.0, "support": 0.0}
	var scores := HeroBrain.compute_scores(
		{"hp_ratio": 1.0, "enemy_dist": 30.0, "enemies_near": 1, "item_dist": -1.0}, w)
	check(HeroBrain.best_action(scores) == HeroBrain.ACTION_HUNT,
		"vida cheia + inimigo perto = cacar/atacar")

	scores = HeroBrain.compute_scores(
		{"hp_ratio": 0.2, "enemy_dist": 60.0, "enemies_near": 1, "item_dist": -1.0}, w)
	check(HeroBrain.best_action(scores) == HeroBrain.ACTION_RETREAT,
		"vida baixa + inimigo perto = recuar (dash desligado na IA)")
	check(scores[HeroBrain.ACTION_DODGE] == 0.0
		and scores[HeroBrain.ACTION_COLLECT] == 0.0,
		"postura: dash e coleta nunca pontuam")

	scores = HeroBrain.compute_scores(
		{"hp_ratio": 0.45, "enemy_dist": -1.0, "enemies_near": 0, "item_dist": -1.0}, w)
	check(HeroBrain.best_action(scores) == HeroBrain.ACTION_RECOVER,
		"machucado e sem inimigo perto = recuperar vida")

	var coward := {"stance": -1.0, "support": 0.0}
	scores = HeroBrain.compute_scores(
		{"hp_ratio": 0.55, "enemy_dist": 50.0, "enemies_near": 1, "item_dist": -1.0}, coward)
	check(HeroBrain.best_action(scores) == HeroBrain.ACTION_RETREAT,
		"postura cautelosa recua onde a neutra lutaria")
	var brave := {"stance": 1.0, "support": 0.0}
	scores = HeroBrain.compute_scores(
		{"hp_ratio": 0.55, "enemy_dist": 50.0, "enemies_near": 1, "item_dist": -1.0}, brave)
	check(HeroBrain.best_action(scores) == HeroBrain.ACTION_HUNT,
		"postura agressiva continua lutando com o mesmo HP")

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
		# Teleporte artificial: limpa a rota de salas para testar a
		# perseguicao direta, sem o waypoint da dungeon procedural.
		far_ai.route_points = []
		loop._route_refresh_left = 999.0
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
		for other in enemies:
			if other != victim:
				other.global_position = loop.hero.global_position + Vector2(900, 900)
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
	var skill_emissions := [0]
	brain2.skill.connect(func(_n): skill_emissions[0] += 1)
	brain2._execute(HeroBrain.ACTION_DODGE, bow, 100.0, -1.0)
	check(brain2._desired_move.x < -0.9 and skill_emissions[0] == 0,
		"IA desvio: recua a pe, sem emitir dash (desativado)")
	check(brain2.get_aim_dir().x > 0.9,
		"IA desvio: mira nao vira para tras")
	brain2_body.queue_free()
	foe.queue_free()
	await physics_frame

	# 9) Time por classe: skins/armas/HP, healer, sem coleta, resgate
	# individual e painel do time.
	loop.queue_free()
	await process_frame
	var state = root.get_node_or_null("ExpeditionState")
	var team: Array[int] = [SkinManager.SkinHumanoid.WARRIOR,
		SkinManager.SkinHumanoid.ARCHER, SkinManager.SkinHumanoid.HEALER,
		SkinManager.SkinHumanoid.MAGE]
	state.team_classes = team
	loop = scene.instantiate()
	root.add_child(loop)
	await process_frame
	await process_frame
	check(loop.members.size() == 4, "time spawna com 4 membros")
	var expected_hp := [320, 180, 170, 160]
	var expected_weapon := ["Normal Sword", "Regular Bow", "Healing Rod", "Mage Wand"]
	# Textura de verdade no sprite, nao so o numero selected_skin:
	# foi assim que o bug do laboratorio passou despercebido.
	var expected_skin_texture := [
		"res://project/assets/Characters/Knight/SpriteSheet.png",
		"res://project/assets/Characters/Hunter/SpriteSheet.png",
		"res://project/assets/Characters/CamouflageGreen/SpriteSheet.png",
		"res://project/assets/Characters/Master/SpriteSheet.png"]
	var team_ok := true
	for i in 4:
		var m: Dictionary = loop.members[i]
		var m_health := m["health"] as HealthComponent
		var m_weapon = (m["body"].get_node("EquipmentCtrl") as EquipmentController).get_selected_weapon()
		if m_health.max_hp != expected_hp[i] or m_health.current_hp != expected_hp[i]:
			team_ok = false
		if m_weapon == null or m_weapon.name != expected_weapon[i]:
			team_ok = false
		if (m["body"] as HumanoidBase).selected_skin != [2, 1, 3, 4][i]:
			team_ok = false
		var skin_sprite := m["body"].get_node("Skin") as Sprite2D
		if skin_sprite.texture == null \
				or skin_sprite.texture.resource_path != expected_skin_texture[i]:
			team_ok = false
		var weapon_sprite := m["body"].get_node("MeleeWeapon/WeaponSkin") as Sprite2D
		if weapon_sprite.texture == null \
				or weapon_sprite.texture != m_weapon.sprite:
			team_ok = false
		var ranged_sprite := m["body"].get_node("RangedWeapon/Bow") as Sprite2D
		if ranged_sprite.texture == null \
				or ranged_sprite.texture != m_weapon.sprite:
			team_ok = false
	check(team_ok, "classes com skin (textura), arma pre-equipada (sprite) e HP corretos")
	var warrior_health := loop.members[0]["health"] as HealthComponent
	warrior_health.apply_damage(50) # hit tipico mais forte (machado)
	check(warrior_health.alive and warrior_health.current_hp == 270,
		"warrior nao morre com um hit tipico (HP 320 -> 270)")
	warrior_health.current_hp = warrior_health.max_hp
	check(loop._hud_rows.size() == 4, "painel do time reflete os 4 membros")
	loop._start_expedition()
	for i in 30:
		await physics_frame
	check(get_nodes_in_group(&"adventurers").size() == 4,
		"4 aventureiros vivos na dungeon")
	var healer_brain := loop.members[2]["brain"] as HeroBrain
	check(not healer_brain.can_collect, "aventureiro nao coleta arma do cenario")
	var collect_scores := HeroBrain.compute_scores(
		{"hp_ratio": 1.0, "enemy_dist": -1.0, "item_dist": 10.0,
		 "unarmed": true, "collect_allowed": false}, healer_brain.posture)
	check(collect_scores[HeroBrain.ACTION_COLLECT] == 0.0,
		"score de coleta zerado para aventureiro equipado")

	# Healer prioriza o aliado mais machucado e mira nele.
	var archer_health := loop.members[1]["health"] as HealthComponent
	archer_health.current_hp = 60 # 180 -> faltando 67%
	warrior_health.current_hp = 200 # 320 -> faltando 37%
	healer_brain._decide()
	check(healer_brain.target_ally == loop.members[1]["body"],
		"healer escolhe o aliado mais necessitado")
	check(healer_brain.current_action == HeroBrain.ACTION_HEAL,
		"healer decide curar (acao=%s)" % healer_brain.current_action)
	check(healer_brain.get_aim_pos() == (loop.members[1]["body"] as Node2D).global_position,
		"healer mira no aliado machucado")
	# Sem aliado machucado, volta a cacar/atacar inimigo.
	archer_health.current_hp = archer_health.max_hp
	warrior_health.current_hp = warrior_health.max_hp
	healer_brain._decide()
	check(healer_brain.current_action != HeroBrain.ACTION_HEAL,
		"sem aliado machucado, healer nao fica curando o nada")

	# Cajado: cura de 30 (instantanea na IA; projetil so no manual),
	# dano em inimigo = metade.
	var rod := AdventurerClass.weapon(SkinManager.SkinHumanoid.HEALER)
	check(rod.damage == 30 and rod.weapon_type == WeaponData.WeaponType.HEALING_ROD,
		"cajado de cura: valor unico de cura = 40")
	var healer_body := loop.members[2]["body"] as Node2D
	var shooting := healer_body.get_node("ShootingComponent") as ShootingComponent
	check(shooting.healing, "shooting do healer em modo cura")
	archer_health.current_hp = 100
	var ally_hurtbox := (loop.members[1]["body"] as Node).get_node("Hurtbox") as Hurtbox
	var bolt = rod.projectile_scene.instantiate()
	root.add_child(bolt)
	var bolt_cp := bolt.get_node("ProjectileComponent") as ProjectileComponent
	bolt_cp.healing = true
	bolt_cp.heal_amount = rod.damage
	bolt_cp.damage = rod.damage / 2
	bolt_cp._process_attack(ally_hurtbox)
	check(archer_health.current_hp == 130,
		"projetil (manual) cura aliado em 30 (100 -> %d)" % archer_health.current_hp)
	bolt.queue_free()
	var enemies_now := get_nodes_in_group(&"enemies")
	if not enemies_now.is_empty():
		var enemy_health := enemies_now[0].get_node("HealthComponent") as HealthComponent
		enemy_health.max_hp = 100
		enemy_health.current_hp = 100
		var bolt2 = rod.projectile_scene.instantiate()
		root.add_child(bolt2)
		var bolt2_cp := bolt2.get_node("ProjectileComponent") as ProjectileComponent
		bolt2_cp.healing = true
		bolt2_cp.heal_amount = rod.damage
		bolt2_cp.damage = rod.damage / 2
		bolt2_cp._process_attack(enemies_now[0].get_node("Hurtbox") as Hurtbox)
		check(enemy_health.current_hp == 85,
			"projetil causa metade da cura em inimigo (100 -> %d)" % enemy_health.current_hp)
		bolt2.queue_free()

	# Resgate individual: warrior cai, time continua; todos caem, acaba.
	warrior_health.apply_damage(999)
	await process_frame
	check(loop.members[0]["rescued"] and loop._in_expedition,
		"resgate individual: warrior sai, expedicao continua")
	check(not (loop.members[0]["body"] as Node).is_in_group(&"players"),
		"resgatado sai do grupo players (inimigos trocam de alvo)")
	for i in [1, 2, 3]:
		(loop.members[i]["health"] as HealthComponent).apply_damage(999)
		await process_frame
	await process_frame
	await process_frame
	check(state != null and not state.last_result.is_empty(),
		"resultado da expedicao registrado apos resgate do time")
	check(state.last_result.get("reason") == "resgatados",
		"motivo do fim = resgatados (todos, um a um)")
	check(state.last_result.get("rescued") == 4
		and state.last_result.get("team_size") == 4,
		"relatorio reflete o time (4 resgatados de 4)")

	# 10) Dungeon procedural + waves.
	var gen_ok := true
	for s in [1, 42, 777, 20261228]:
		var gen := DungeonGenerator.new()
		gen.generate(s)
		if not gen.is_fully_connected() or gen.rooms.size() < 5 \
				or gen.enemy_spawn_cells.is_empty() \
				or not gen.floor_cells.has(gen.team_spawn_cell):
			gen_ok = false
		var far_room := gen.room_at_world(
			gen.cell_to_world(gen.enemy_spawn_cells[0]))
		if gen.room_route(far_room, gen.team_room).is_empty():
			gen_ok = false
	check(gen_ok, "procedural: seeds geram dungeon conexa com spawn longe")
	var gen_a := DungeonGenerator.new()
	gen_a.generate(424242)
	var gen_b := DungeonGenerator.new()
	gen_b.generate(424242)
	check(gen_a.rooms == gen_b.rooms
		and gen_a.team_spawn_cell == gen_b.team_spawn_cell,
		"procedural: mesma seed gera o mesmo mapa")
	# Pintura: chao do tileset do projeto e parede com colisao.
	var paint_floor := TileMapLayer.new()
	var paint_walls := TileMapLayer.new()
	var tileset: TileSet = load("res://project/resources/tileset.tres")
	paint_floor.tile_set = tileset
	paint_walls.tile_set = tileset
	root.add_child(paint_floor)
	root.add_child(paint_walls)
	gen_a.paint(paint_floor, paint_walls)
	var offset := -gen_a.map_size / 2
	var floor_source := paint_floor.get_cell_source_id(
		gen_a.team_spawn_cell + offset)
	var wall_collision_ok := false
	for dir in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
		var probe := gen_a.team_spawn_cell
		while gen_a.floor_cells.has(probe):
			probe += dir
		var data := paint_walls.get_cell_tile_data(probe + offset)
		if data and data.get_collision_polygons_count(0) > 0:
			wall_collision_ok = true
	check(floor_source == DungeonGenerator.SOURCE_ID and wall_collision_ok,
		"procedural: pintura usa tileset do projeto e parede colide")
	paint_floor.queue_free()
	paint_walls.queue_free()

	loop.queue_free()
	await process_frame
	paused = false
	state.forced_seed = 424242
	state.team_classes = [SkinManager.SkinHumanoid.ARCHER] as Array[int]
	# Dungeon Exploração (sem waves): modo 1 no estado, como o
	# laboratório grava. Hordas ficaram só na arena.
	state.game_mode = 1
	loop = scene.instantiate()
	root.add_child(loop)
	await process_frame
	await process_frame
	check(loop._is_dungeon_mode() and loop._dungeon_seed == 424242
		and loop._generator.is_fully_connected(),
		"dungeon: seed forcada e mapa conexo")
	check(get_nodes_in_group(&"enemies").is_empty(),
		"laboratorio sem inimigos (spawner fixo removido neste modo)")
	check(loop.hero.global_position.distance_to(
		loop._generator.team_spawn_world()) < 80.0,
		"time spawna na sala inicial da dungeon")
	check(loop.wave_enemy_count(1, 1) == 4
		and loop.wave_enemy_count(1, 4) == 10
		and loop.wave_enemy_count(2, 4) == 12
		and loop.wave_enemy_count(3, 4) == 14
		and loop.wave_enemy_count(50, 6) == loop.wave_max_enemies,
		"waves da arena escalam com time e onda (com teto)")
	check(loop.dungeon_enemy_count(1, 1) == 6
		and loop.dungeon_enemy_count(1, 4) == 12
		and loop.dungeon_enemy_count(3, 4) == 16
		and loop.dungeon_enemy_count(50, 6) == loop.dungeon_max_enemies,
		"guardioes da dungeon escalam com time e andar (com teto)")
	loop._start_expedition()
	await physics_frame
	await physics_frame
	var guards := get_nodes_in_group(&"enemies")
	check(loop._floor == 1 and guards.size() == 13
		and loop._alive_enemy_count() == 13,
		"dungeon: andar 1 com 12 guardioes + boss (n=%d)" % guards.size())
	check(loop._boss_node != null and loop._boss_type in ["melee", "ranged"]
		and loop._boss_name in loop.BOSS_CATALOG
		and (loop._boss_node.get_node("HealthComponent")
			as HealthComponent).max_hp == loop.boss_hp(1)
		and loop._boss_node.get_node_or_null("BossSprite") != null,
		"dungeon: boss %s (%s) com asset real e HP do andar"
		% [loop._boss_name, loop._boss_type])
	var guard_rooms := {}
	var guards_hunting := 0
	for enemy in guards:
		guard_rooms[loop._generator.room_at_world(
			enemy.global_position)] = true
		if (enemy.get_node("EnemyAIComponenent")
				as EnemyAIComponenent).always_target_player:
			guards_hunting += 1
	check(guard_rooms.size() >= 3 and guards_hunting == 0,
		"dungeon: guardioes em varias salas, sem cacar de longe (salas=%d)"
		% guard_rooms.size())
	check(loop._relic_node != null and loop._relic_room != loop._generator.team_room
		and loop._objective_text().begins_with("Derrote o boss"),
		"dungeon: reliquia guardada pelo boss, objetivo no HUD (%s)"
		% loop._objective_text())
	# Relíquia na sala mais distante (BFS) da entrada.
	var bfs: Dictionary = loop._generator.bfs_distances(loop._generator.team_spawn_cell)
	var relic_center: Vector2i = loop._generator.rooms[loop._relic_room].position \
		+ loop._generator.rooms[loop._relic_room].size / 2
	var farthest_ok := true
	for i in loop._generator.rooms.size():
		if i == loop._generator.team_room:
			continue
		var c: Vector2i = loop._generator.rooms[i].position \
			+ loop._generator.rooms[i].size / 2
		if int(bfs.get(c, 0)) > int(bfs.get(relic_center, 0)):
			farthest_ok = false
	check(farthest_ok, "dungeon: reliquia na sala mais distante da entrada")
	check(loop.brain.has_objective and not loop.brain.objective_route.is_empty(),
		"dungeon: lider com rota de salas ate o objetivo")
	state.forced_seed = 0
	state.game_mode = 0 # volta para a arena nas secoes seguintes

	# 11) Time fixo de 4 no laboratorio (28/12/2026): sem montar
	# composicao, sem duplicados, postura configuravel por personagem.
	# (Regressao antiga: membro do laboratorio nascia Hunter/desarmado;
	# agora os 4 nascem com skin/arma da classe desde o _ready.)
	loop.queue_free()
	await process_frame
	paused = false
	state.team_classes = [SkinManager.SkinHumanoid.ARCHER] as Array[int]
	loop = scene.instantiate()
	root.add_child(loop)
	await process_frame
	await process_frame
	var lab_expected := [
		["Warrior", "res://project/assets/Characters/Knight/SpriteSheet.png",
			"Normal Sword"],
		["Archer", "res://project/assets/Characters/Hunter/SpriteSheet.png",
			"Regular Bow"],
		["Healer", "res://project/assets/Characters/CamouflageGreen/SpriteSheet.png",
			"Healing Rod"],
		["Mage", "res://project/assets/Characters/Master/SpriteSheet.png",
			"Mage Wand"]]
	var lab_ok: bool = loop.members.size() == 4 \
		and state.team_classes.size() == 4
	for i in mini(4, loop.members.size()):
		var m: Dictionary = loop.members[i]
		var skin_sprite := m["body"].get_node("Skin") as Sprite2D
		var equip := m["body"].get_node("EquipmentCtrl") as EquipmentController
		var weapon_sprite := m["body"].get_node("MeleeWeapon/WeaponSkin") as Sprite2D
		var ranged_sprite := m["body"].get_node("RangedWeapon/Bow") as Sprite2D
		if m["label"] != lab_expected[i][0]:
			lab_ok = false
		if skin_sprite.texture == null \
				or skin_sprite.texture.resource_path != lab_expected[i][1]:
			lab_ok = false
		if equip.get_selected_weapon() == null \
				or equip.get_selected_weapon().name != lab_expected[i][2]:
			lab_ok = false
		if weapon_sprite.texture == null or not weapon_sprite.visible:
			lab_ok = false
		if ranged_sprite.texture == null \
				or ranged_sprite.texture != equip.get_selected_weapon().sprite:
			lab_ok = false
	check(lab_ok, "laboratorio: time fixo W/A/H/M com skin e arma da classe")
	var lab_sliders := 0
	var lab_plusminus := 0
	for node in loop._lab_panel.find_children("*", "HSlider", true, false):
		lab_sliders += 1
	for node in loop._lab_panel.find_children("*", "Button", true, false):
		if (node as Button).text in ["+", "-"]:
			lab_plusminus += 1
	check(lab_sliders == 8 and lab_plusminus == 0,
		"laboratorio: 2 sliders de postura por personagem, sem +/- (sliders=%d)"
		% lab_sliders)
	var warrior_brain := loop.members[0]["brain"] as HeroBrain
	check(warrior_brain.stance > 0.0 and warrior_brain.support_axis < 0.0
		and (loop.members[2]["brain"] as HeroBrain).support_axis > 0.5,
		"posturas padrao: warrior agressivo/front, healer suporte")
	var skill_mgr = loop.members[0]["body"].get_node("SkillManager")
	var skills_ok := true
	for skill in skill_mgr.skills_sword.values():
		if skill.input_handler != warrior_brain:
			skills_ok = false
	check(skills_ok, "laboratorio: skills ouvem o HeroBrain desde o _ready")
	loop._start_expedition()
	for i in 60:
		await physics_frame
	check(loop._in_expedition and loop.members.size() == 4,
		"expedicao com time fixo roda")

	# 12) Arena padrao + coesao + cantos de parede + FX novos.
	# 12a) Selecao de tile de canto por mascara de vizinhos.
	var DG := DungeonGenerator
	check(DG.wall_tile_for_mask(DG.MASK_S | DG.MASK_E) == Vector2i(0, 0)
		and DG.wall_tile_for_mask(DG.MASK_S | DG.MASK_W) == Vector2i(5, 0)
		and DG.wall_tile_for_mask(DG.MASK_N | DG.MASK_E) == Vector2i(0, 4)
		and DG.wall_tile_for_mask(DG.MASK_N | DG.MASK_W) == Vector2i(5, 4),
		"cantos convexos da moldura corretos")
	check(DG.wall_tile_for_mask(DG.MASK_S | DG.MASK_SE) == Vector2i(5, 0)
		and DG.wall_tile_for_mask(DG.MASK_S | DG.MASK_SW) == Vector2i(0, 0)
		and DG.wall_tile_for_mask(DG.MASK_N | DG.MASK_NE) == Vector2i(5, 4)
		and DG.wall_tile_for_mask(DG.MASK_E | DG.MASK_SE) == Vector2i(0, 4),
		"cantos concavos (degrau) fecham a moldura")
	check(DG.wall_tile_for_mask(DG.MASK_SE) == Vector2i(0, 0)
		and DG.wall_tile_for_mask(DG.MASK_SW) == Vector2i(5, 0)
		and DG.wall_tile_for_mask(DG.MASK_NE) == Vector2i(0, 4)
		and DG.wall_tile_for_mask(DG.MASK_NW) == Vector2i(5, 4)
		and DG.wall_tile_for_mask(0) == DG.VOID_TILE,
		"celula so-diagonal vira canto, vazio longe do chao")
	check(DG.wall_tile_for_mask(DG.MASK_S, 2) == Vector2i(3, 0)
		and DG.wall_tile_for_mask(DG.MASK_E, 1) == Vector2i(0, 2),
		"parede reta varia textura sem virar canto")

	# 12b) Arena: sala unica, perimetro com cantos, spawn nas bordas.
	var arena := DungeonGenerator.new()
	arena.generate_arena(123)
	check(arena.is_arena and arena.rooms.size() == 1
		and arena.is_fully_connected(),
		"arena e uma sala unica conexa")
	var arena_floor := TileMapLayer.new()
	var arena_walls := TileMapLayer.new()
	arena_floor.tile_set = tileset
	arena_walls.tile_set = tileset
	root.add_child(arena_floor)
	root.add_child(arena_walls)
	arena.paint(arena_floor, arena_walls)
	var aoff := -arena.map_size / 2
	var room: Rect2i = arena.rooms[0]
	var corners_ok := arena_walls.get_cell_atlas_coords(
			room.position + Vector2i(-1, -1) + aoff) == Vector2i(0, 0) \
		and arena_walls.get_cell_atlas_coords(
			Vector2i(room.position.x + room.size.x, room.position.y - 1)
			+ aoff) == Vector2i(5, 0) \
		and arena_walls.get_cell_atlas_coords(
			Vector2i(room.position.x - 1, room.position.y + room.size.y)
			+ aoff) == Vector2i(0, 4) \
		and arena_walls.get_cell_atlas_coords(
			room.position + room.size + aoff) == Vector2i(5, 4)
	var perimeter_data := arena_walls.get_cell_tile_data(
		room.position + Vector2i(-1, -1) + aoff)
	check(corners_ok and perimeter_data != null
		and perimeter_data.get_collision_polygons_count(0) > 0,
		"arena: cantos do perimetro corretos e com colisao")
	arena_floor.queue_free()
	arena_walls.queue_free()
	var edge_ok := not arena.enemy_spawn_cells.is_empty()
	for cell in arena.enemy_spawn_cells:
		if arena.cell_to_world(cell).distance_to(
				arena.team_spawn_world()) < 300.0:
			edge_ok = false
	check(edge_ok, "arena: inimigos spawnam nas bordas longe do time")

	# 12c) Expedicao padrao e arena e o time mantem coesao sem
	# inimigos (formacao ao redor do lider/home, sem vagar).
	check(loop.get("scenario_mode") == 0 # 0 = ARENA
		and loop._generator.is_arena and loop._generator.rooms.size() == 1,
		"expedicao padrao roda na arena de sala unica")
	for enemy in get_nodes_in_group(&"enemies"):
		(enemy.get_node("HealthComponent") as HealthComponent) \
			.apply_damage(999)
	loop._wave_pause_left = 999.0 # sem proxima onda durante o teste
	for i in 240: # ~4s sem inimigos
		await physics_frame
	var max_pair := 0.0
	var max_home := 0.0
	for a in loop.members:
		max_home = maxf(max_home, (a["body"] as Node2D).global_position
			.distance_to(loop._spawn_origin))
		for b in loop.members:
			max_pair = maxf(max_pair, (a["body"] as Node2D).global_position
				.distance_to((b["body"] as Node2D).global_position))
	print("coesao sem inimigos: max_pair=%.0f max_home=%.0f" % [max_pair, max_home])
	check(max_pair < 220.0 and max_home < 280.0,
		"time mantem coesao/formacao sem inimigos na arena")
	var leader_count := 0
	for m in loop.members:
		if (m["brain"] as HeroBrain).is_leader:
			leader_count += 1
	check(leader_count == 1, "exatamente um lider designado no time")

	# 12d) FX novos: healer verde (Spirit + Spark), mage magico.
	var rod_fx := AdventurerClass.weapon(SkinManager.SkinHumanoid.HEALER)
	var wand_fx := AdventurerClass.weapon(SkinManager.SkinHumanoid.MAGE)
	check(rod_fx.projectile_fx_texture != null
		and rod_fx.projectile_fx_texture.resource_path
			== "res://project/assets/Particle/Spark.png"
		and rod_fx.projectile_fx_color.g > rod_fx.projectile_fx_color.r,
		"healer: FX de particula Spark verde configurado na arma")
	check(wand_fx.projectile_fx_texture != null
		and wand_fx.projectile_fx_color.b > wand_fx.projectile_fx_color.g,
		"mage: FX de particula violeta configurado na arma")
	var heal_bolt = rod_fx.projectile_scene.instantiate()
	var heal_sprite := heal_bolt.get_node("Sprite2D") as Sprite2D
	check(heal_sprite.texture != null
		and heal_sprite.texture.resource_path
			== "res://project/assets/Magic/Spirit/SpriteSheet.png"
		and heal_sprite.hframes == 5 and heal_sprite.modulate.g > 0.9,
		"healer: projetil Spirit animado verde")
	var heal_cp := heal_bolt.get_node("ProjectileComponent") as ProjectileComponent
	heal_cp.fx_texture = rod_fx.projectile_fx_texture
	heal_cp.fx_color = rod_fx.projectile_fx_color
	heal_cp.fx_frames = rod_fx.projectile_fx_frames
	root.add_child(heal_bolt)
	await process_frame
	var has_trail := false
	for child in heal_bolt.get_children():
		if child is GPUParticles2D:
			has_trail = true
	check(has_trail, "healer: projetil emite trilha de particulas")
	heal_bolt.queue_free()
	var mage_bolt = wand_fx.projectile_scene.instantiate()
	var mage_sprite := mage_bolt.get_node("Sprite2D") as Sprite2D
	check(mage_sprite.texture != null
		and mage_sprite.texture.resource_path
			== "res://project/assets/Magic/Spirit/SpriteSheetBlue.png"
		and mage_sprite.hframes == 5,
		"mage: projetil Spirit azul animado")
	mage_bolt.queue_free()
	await process_frame

	# 13) Regressao do playtest de 28/12/2026: inimigos nao atacavam
	# na arena (LOS acertava o corpo do alvo na layer Wall e o timer
	# de mira do arqueiro reiniciava a cada frame) + flash de impacto.
	loop.queue_free()
	await process_frame
	paused = false
	Engine.time_scale = 1.0
	state.forced_seed = 42
	state.team_classes = [SkinManager.SkinHumanoid.WARRIOR,
		SkinManager.SkinHumanoid.ARCHER,
		SkinManager.SkinHumanoid.HEALER] as Array[int]
	loop = scene.instantiate()
	root.add_child(loop)
	await process_frame
	await process_frame

	# Flash verde no aliado curado + explosao de particulas no impacto,
	# tint restaurado depois.
	var flash_ally: Dictionary = loop.members[1]
	var flash_ally_health := flash_ally["health"] as HealthComponent
	flash_ally_health.current_hp = 100
	var flash_skin := (flash_ally["body"] as Node).get_node("Skin") as Sprite2D
	var bursts_before := 0
	for child in root.get_children():
		if child is GPUParticles2D:
			bursts_before += 1
	var flash_bolt = rod_fx.projectile_scene.instantiate()
	root.add_child(flash_bolt)
	var flash_cp := flash_bolt.get_node("ProjectileComponent") as ProjectileComponent
	flash_cp.healing = true
	flash_cp.heal_amount = rod_fx.damage
	flash_cp.damage = rod_fx.damage / 2
	flash_cp.fx_texture = rod_fx.projectile_fx_texture
	flash_cp.fx_color = rod_fx.projectile_fx_color
	flash_cp.fx_frames = rod_fx.projectile_fx_frames
	flash_cp._process_attack(
		(flash_ally["body"] as Node).get_node("Hurtbox") as Hurtbox)
	check(flash_skin.modulate.g > flash_skin.modulate.r
			and flash_skin.modulate.g > 1.0,
		"impacto de cura: aliado pisca verde (modulate=%s)" % flash_skin.modulate)
	var bursts_after := 0
	for child in root.get_children():
		if child is GPUParticles2D and (child as GPUParticles2D).one_shot:
			bursts_after += 1
	check(bursts_after > bursts_before,
		"impacto de cura: explosao de particulas no alvo")
	flash_bolt.queue_free()
	for i in 30:
		await process_frame
	check(flash_skin.modulate == Color.WHITE,
		"flash de cura restaura o tint do aliado")

	# Flash violeta no inimigo atingido pelo projetil do mage.
	var dummy_enemy = (load("res://project/scenes/Enemy.tscn") as PackedScene) \
		.instantiate()
	root.add_child(dummy_enemy)
	await process_frame
	var dummy_skin := dummy_enemy.get_node("Skin") as Sprite2D
	var mage_hit = wand_fx.projectile_scene.instantiate()
	root.add_child(mage_hit)
	var mage_hit_cp := mage_hit.get_node("ProjectileComponent") as ProjectileComponent
	mage_hit_cp.damage = wand_fx.damage
	mage_hit_cp.fx_texture = wand_fx.projectile_fx_texture
	mage_hit_cp.fx_color = wand_fx.projectile_fx_color
	mage_hit_cp.fx_frames = wand_fx.projectile_fx_frames
	mage_hit_cp._process_attack(dummy_enemy.get_node("Hurtbox") as Hurtbox)
	check(dummy_skin.modulate.b > dummy_skin.modulate.g
			and dummy_skin.modulate.b > 1.0,
		"impacto do mage: inimigo pisca violeta (modulate=%s)" % dummy_skin.modulate)
	mage_hit.queue_free()
	dummy_enemy.queue_free()
	for i in 30:
		await process_frame
	await physics_frame

	# Simulacao da arena com wave (~30s de jogo a 4x): arqueiros
	# inimigos atiram, melee batem e o time toma dano.
	loop._start_expedition()
	Engine.time_scale = 4.0
	var combat := {"melee": 0, "ranged": 0, "fired": 0, "hurt": 0}
	var hooked := {}
	for member in loop.members:
		(member["health"] as HealthComponent).hurt.connect(
			func(_v): combat["hurt"] += 1)
	for frame in 450:
		await physics_frame
		for enemy in get_nodes_in_group(&"enemies"):
			if hooked.has(enemy):
				continue
			hooked[enemy] = true
			var enemy_ai := enemy.get_node("EnemyAIComponenent") \
				as EnemyAIComponenent
			var is_ranged := enemy_ai.attack_type == WeaponData.RangeType.RANGED
			enemy_ai.attack.connect(func():
				combat["ranged" if is_ranged else "melee"] += 1)
			var enemy_shooting := enemy.get_node_or_null("ShootingComponent") \
				as ShootingComponent
			if enemy_shooting:
				enemy_shooting.fired.connect(func(): combat["fired"] += 1)
	Engine.time_scale = 1.0
	print("combate inimigo na arena (~30s): ", combat)
	check(combat["melee"] >= 3,
		"inimigos melee atacam na arena (%d ataques)" % combat["melee"])
	check(combat["fired"] >= 3,
		"arqueiros inimigos atiram na arena (%d tiros)" % combat["fired"])
	check(combat["hurt"] >= 3,
		"time toma dano dos inimigos (%d hits)" % combat["hurt"])
	state.forced_seed = 0

	# 14) Regressoes do playtest de 28/12/2026 (lote combate/camera/fim):
	# projetil de alvo unico, flecha grudando, mage em area, dash sem
	# atravessar parede, camera livre e fim deferido com game over.
	loop.queue_free()
	await process_frame
	await process_frame
	paused = false
	Engine.time_scale = 1.0
	state.forced_seed = 42
	state.team_classes = [SkinManager.SkinHumanoid.WARRIOR,
		SkinManager.SkinHumanoid.ARCHER,
		SkinManager.SkinHumanoid.HEALER,
		SkinManager.SkinHumanoid.MAGE] as Array[int]
	loop = scene.instantiate()
	root.add_child(loop)
	await process_frame
	await process_frame
	check(loop.members.size() == 4 and not loop._gameover_panel.visible,
		"game over comeca escondido no laboratorio")

	# Healer: aliado e inimigo sobrepostos, so o primeiro alvo recebe
	# (cura), o segundo nao toma dano e o projetil some.
	var single_ally_health := loop.members[1]["health"] as HealthComponent
	single_ally_health.current_hp = 100
	var overlap_enemy = (load("res://project/scenes/Enemy.tscn") as PackedScene) \
		.instantiate()
	root.add_child(overlap_enemy)
	await process_frame
	var overlap_health := overlap_enemy.get_node("HealthComponent") \
		as HealthComponent
	overlap_health.max_hp = 100
	overlap_health.current_hp = 100
	overlap_enemy.global_position = \
		(loop.members[1]["body"] as Node2D).global_position
	var single_bolt = rod_fx.projectile_scene.instantiate()
	root.add_child(single_bolt)
	var single_cp := single_bolt.get_node("ProjectileComponent") \
		as ProjectileComponent
	single_cp.source = loop.members[2]["body"]
	single_cp.healing = true
	single_cp.heal_amount = rod_fx.damage
	single_cp.damage = rod_fx.damage / 2
	single_cp.fx_texture = rod_fx.projectile_fx_texture
	single_cp.fx_color = rod_fx.projectile_fx_color
	single_cp.fx_frames = rod_fx.projectile_fx_frames
	single_cp._process_attack(
		(loop.members[1]["body"] as Node).get_node("Hurtbox") as Hurtbox)
	single_cp._process_attack(overlap_enemy.get_node("Hurtbox") as Hurtbox)
	check(single_ally_health.current_hp == 130
			and overlap_health.current_hp == 100,
		"healer: so o primeiro alvo recebe (cura %d, inimigo %d)" % [
			single_ally_health.current_hp, overlap_health.current_hp])
	await process_frame
	await process_frame
	check(not is_instance_valid(single_bolt),
		"healer: projetil some ao colidir")
	overlap_enemy.queue_free()
	await process_frame

	# Flecha: um alvo so, mas continua grudada nele (visual mantido).
	var arrow_targets: Array = []
	for i in 2:
		var dummy = (load("res://project/scenes/Enemy.tscn") as PackedScene) \
			.instantiate()
		root.add_child(dummy)
		arrow_targets.append(dummy)
	await process_frame
	for dummy in arrow_targets:
		var dh := dummy.get_node("HealthComponent") as HealthComponent
		dh.max_hp = 100
		dh.current_hp = 100
	var arrow = (load("res://project/scenes/Arrow.tscn") as PackedScene) \
		.instantiate()
	root.add_child(arrow)
	var arrow_cp := arrow.get_node("ProjectileComponent") \
		as ProjectileComponent
	arrow_cp.source = loop.members[1]["body"]
	arrow_cp.damage = 30
	arrow_cp._process_attack(arrow_targets[0].get_node("Hurtbox") as Hurtbox)
	arrow_cp._process_attack(arrow_targets[1].get_node("Hurtbox") as Hurtbox)
	check((arrow_targets[0].get_node("HealthComponent") as HealthComponent) \
				.current_hp == 70
			and (arrow_targets[1].get_node("HealthComponent") \
				as HealthComponent).current_hp == 100,
		"flecha: acerta so o primeiro alvo")
	await process_frame
	await process_frame
	check(is_instance_valid(arrow) and arrow.get_parent() == arrow_targets[0],
		"flecha: continua grudada no alvo")
	for dummy in arrow_targets:
		dummy.queue_free()
	await process_frame

	# Mage: explosao em area danifica 2+ inimigos no raio (cheio no
	# alvo direto, metade nos vizinhos), poupa aliado e some.
	check(wand_fx.projectile_aoe_radius > 0.0,
		"mage: raio de explosao configurado na arma (%.0f)" % \
			wand_fx.projectile_aoe_radius)
	var aoe_enemies: Array = []
	for aoe_offset in [Vector2.ZERO, Vector2(40, 0), Vector2(220, 0)]:
		var dummy = (load("res://project/scenes/Enemy.tscn") as PackedScene) \
			.instantiate()
		dummy.global_position = Vector2(2000, 2000) + aoe_offset
		root.add_child(dummy)
		aoe_enemies.append(dummy)
	await process_frame
	for dummy in aoe_enemies:
		var dh := dummy.get_node("HealthComponent") as HealthComponent
		dh.max_hp = 100
		dh.current_hp = 100
	single_ally_health.current_hp = 100
	(loop.members[1]["body"] as Node2D).global_position = Vector2(2040, 2000)
	var aoe_bolt = wand_fx.projectile_scene.instantiate()
	aoe_bolt.global_position = Vector2(2000, 2000)
	root.add_child(aoe_bolt)
	var aoe_cp := aoe_bolt.get_node("ProjectileComponent") \
		as ProjectileComponent
	aoe_cp.source = loop.members[3]["body"]
	aoe_cp.damage = wand_fx.damage
	aoe_cp.aoe_radius = wand_fx.projectile_aoe_radius
	aoe_cp.aoe_damage_ratio = wand_fx.projectile_aoe_damage_ratio
	aoe_cp.fx_texture = wand_fx.projectile_fx_texture
	aoe_cp.fx_color = wand_fx.projectile_fx_color
	aoe_cp.fx_frames = wand_fx.projectile_fx_frames
	aoe_cp._process_attack(aoe_enemies[0].get_node("Hurtbox") as Hurtbox)
	var aoe_hp: Array[int] = []
	for dummy in aoe_enemies:
		aoe_hp.append((dummy.get_node("HealthComponent") \
			as HealthComponent).current_hp)
	check(aoe_hp[0] == 100 - wand_fx.damage
			and aoe_hp[1] < 100 and aoe_hp[1] > aoe_hp[0]
			and aoe_hp[2] == 100
			and single_ally_health.current_hp == 100,
		"mage: explosao acerta vizinho no raio, poupa longe e aliado %s" % \
			str(aoe_hp))
	await process_frame
	await process_frame
	check(not is_instance_valid(aoe_bolt), "mage: projetil some apos explodir")
	for dummy in aoe_enemies:
		dummy.queue_free()
	await process_frame

	# Expedicao: dash contra a parede nao atravessa, camera livre
	# arrasta e volta a seguir ao focar membro.
	loop._start_expedition()
	for enemy in get_nodes_in_group(&"enemies"):
		(enemy.get_node("HealthComponent") as HealthComponent) \
			.apply_damage(999)
	loop._wave_pause_left = 999.0
	for member in loop.members:
		(member["brain"] as HeroBrain).set_active(false)
	var playable: Rect2 = loop._generator.playable_bounds_world()
	var warrior_body := loop.members[0]["body"] as CharacterBody2D
	warrior_body.global_position = Vector2(
		playable.position.x + playable.size.x - 30.0,
		playable.position.y + playable.size.y / 2.0)
	var clamped := Utils.clamped_move_destination(
		warrior_body, warrior_body.global_position + Vector2(200, 0))
	check(clamped.x < playable.position.x + playable.size.x
			and clamped.x > warrior_body.global_position.x,
		"dash: destino limitado antes da parede (x=%.0f)" % clamped.x)
	var warrior_skills := warrior_body.get_node("SkillManager") \
		as SkillManager
	warrior_skills.selected_weapon = \
		AdventurerClass.weapon(SkinManager.SkinHumanoid.WARRIOR)
	var dash_start_x := warrior_body.global_position.x
	warrior_skills.use_skill("dash", Vector2.RIGHT)
	for i in 40:
		await physics_frame
	check(warrior_body.global_position.x > dash_start_x
			and warrior_body.global_position.x \
				<= playable.position.x + playable.size.x,
		"dash: aventureiro nao sai da arena (x=%.0f, limite=%.0f)" % [
			warrior_body.global_position.x,
			playable.position.x + playable.size.x])

	var camera := loop.get_node("DungeonMap/Camera2D") as CameraHandler
	check(camera.free_camera_enabled and camera.follow_enabled,
		"camera: livre habilitada na expedicao, seguindo o time")
	var camera_before := camera.global_position
	camera.drag_by(Vector2(-200, 0))
	check(not camera.follow_enabled
			and camera.global_position.x > camera_before.x + 50.0,
		"camera: arrasto solta e move a camera")
	loop._focus_member(1)
	check(camera.follow_enabled and camera.global_position.distance_to(
			(loop.members[1]["body"] as Node2D).global_position) < 2.0,
		"camera: focar membro religa o follow")

	# Fim deferido: resgatar todos no mesmo frame nao encerra dentro
	# do callback; no frame seguinte a tela de game over aparece, a
	# composicao fica preservada e repetir o fim nao duplica nada.
	var composition_before: Array = state.team_classes.duplicate()
	for member in loop.members:
		(member["health"] as HealthComponent).apply_damage(999)
	check(loop._in_expedition and not loop._gameover_panel.visible,
		"fim deferido: nada removido dentro do callback de dano/fisica")
	await process_frame
	await process_frame
	check(not loop._in_expedition and loop._gameover_panel.visible
			and state.last_result.get("reason") == "resgatados",
		"game over aparece apos o resgate de todos")
	var total_kills_before: int = state.total_kills
	loop._end_expedition("resgatados")
	loop._on_member_rescue(loop.members[0])
	await process_frame
	check(state.total_kills == total_kills_before,
		"fim repetido nao duplica o resultado")
	loop._return_to_lab()
	check(loop._lab_panel.visible and not loop._gameover_panel.visible
			and state.team_classes == composition_before,
		"voltar ao laboratorio mantem a mesma composicao")
	state.forced_seed = 0


	# 15) Regressoes do playtest de 28/12/2026 (FX/popup/formacao/HUD):
	# particulas de magia/cura acima dos sprites, um popup por
	# efeito aplicado, arena com time no centro sem voltar ao spawn
	# entre ondas e HUD menor/transparente com debug recolhido.
	paused = false
	# 15a) Z das particulas: magia/cura acima, sangue embaixo.
	var z_bolt = rod_fx.projectile_scene.instantiate()
	var z_cp := z_bolt.get_node("ProjectileComponent") as ProjectileComponent
	z_cp.fx_texture = rod_fx.projectile_fx_texture
	z_cp.fx_color = rod_fx.projectile_fx_color
	z_cp.fx_frames = rod_fx.projectile_fx_frames
	root.add_child(z_bolt)
	await process_frame
	var trail_z := -999
	for child in z_bolt.get_children():
		if child is GPUParticles2D:
			trail_z = (child as GPUParticles2D).z_index
			check(not (child as GPUParticles2D).z_as_relative,
				"fx: trilha de cura com z absoluto")
	check(trail_z >= 50, "fx: trilha de cura acima dos sprites (z=%d)" % trail_z)
	check((z_bolt.get_node("Sprite2D") as Sprite2D).z_index >= 40,
		"fx: projetil de cura acima dos sprites")
	z_bolt.queue_free()
	var blood_scene = (load("res://project/scenes/Blood.tscn") as PackedScene).instantiate()
	check((blood_scene.get_node("Particles") as CPUParticles2D).z_index < 0,
		"fx: sangue continua por baixo dos sprites")
	blood_scene.queue_free()
	await process_frame

	# 15b) Popups: contagem por cena FloatingInfo sob a raiz.
	var count_popups := func() -> Array:
		var found: Array = []
		for child in root.get_children():
			if child.scene_file_path.ends_with("FloatingInfo.tscn"):
				var lbl := child.get_node_or_null("Label") as Label
				found.append({"text": lbl.text if lbl else "?",
					"color": lbl.label_settings.font_color \
						if lbl and lbl.label_settings else Color.WHITE})
		return found
	var clear_popups := func() -> void:
		for child in root.get_children():
			if is_instance_valid(child) \
					and child.scene_file_path.ends_with("FloatingInfo.tscn"):
				child.queue_free()
	clear_popups.call()
	await process_frame
	# Secao anterior terminou com todos resgatados (fora do grupo
	# players); restaura para o teste de cura em aliado.
	for member in loop.members:
		member["rescued"] = false
		(member["body"] as Node).add_to_group(&"players")
		(member["body"] as Node).add_to_group(&"adventurers")
	var pop_ally_health := loop.members[1]["health"] as HealthComponent
	pop_ally_health.current_hp = 100
	var pop_enemy = (load("res://project/scenes/Enemy.tscn") as PackedScene).instantiate()
	root.add_child(pop_enemy)
	await process_frame
	var pop_enemy_health := pop_enemy.get_node("HealthComponent") as HealthComponent
	pop_enemy_health.max_hp = 100
	pop_enemy_health.current_hp = 100
	pop_enemy.global_position = (loop.members[1]["body"] as Node2D).global_position
	var pop_bolt = rod_fx.projectile_scene.instantiate()
	root.add_child(pop_bolt)
	var pop_cp := pop_bolt.get_node("ProjectileComponent") as ProjectileComponent
	pop_cp.source = loop.members[2]["body"]
	pop_cp.healing = true
	pop_cp.heal_amount = rod_fx.damage
	pop_cp.damage = rod_fx.damage / 2
	pop_cp._process_attack((loop.members[1]["body"] as Node).get_node("Hurtbox") as Hurtbox)
	pop_cp._process_attack(pop_enemy.get_node("Hurtbox") as Hurtbox)
	var pops: Array = count_popups.call()
	check(pops.size() == 1 and pops[0]["text"] == "+30"
			and (pops[0]["color"] as Color).g > (pops[0]["color"] as Color).r,
		"popup: healer sobreposto gera 1 popup verde (%s)" % str(pops))
	# Dano em alvo morto nao gera popup (sem efeito, sem numero).
	pop_enemy_health.apply_damage(999)
	(pop_enemy.get_node("Hurtbox") as Hurtbox).take_damage(20, 0, Vector2.ZERO)
	check(count_popups.call().size() == 1,
		"popup: dano em alvo morto nao gera numero")
	pop_enemy.queue_free()
	await process_frame
	# Mage em area: 1 popup por inimigo atingido, nenhum a mais, e a
	# cor do popup de cura nao vaza para vermelho.
	var pop_aoe: Array = []
	for pop_offset in [Vector2.ZERO, Vector2(40, 0), Vector2(220, 0)]:
		var dummy = (load("res://project/scenes/Enemy.tscn") as PackedScene).instantiate()
		dummy.global_position = Vector2(3000, 3000) + pop_offset
		root.add_child(dummy)
		pop_aoe.append(dummy)
	await process_frame
	for dummy in pop_aoe:
		var dh := dummy.get_node("HealthComponent") as HealthComponent
		dh.max_hp = 100
		dh.current_hp = 100
	var pop_mage = wand_fx.projectile_scene.instantiate()
	pop_mage.global_position = Vector2(3000, 3000)
	root.add_child(pop_mage)
	var pop_mcp := pop_mage.get_node("ProjectileComponent") as ProjectileComponent
	pop_mcp.source = loop.members[3]["body"]
	pop_mcp.damage = wand_fx.damage
	pop_mcp.aoe_radius = wand_fx.projectile_aoe_radius
	pop_mcp.aoe_damage_ratio = wand_fx.projectile_aoe_damage_ratio
	pop_mcp._process_attack(pop_aoe[0].get_node("Hurtbox") as Hurtbox)
	pops = count_popups.call()
	var heal_still_green := false
	for pop in pops:
		if pop["text"] == "+30" and (pop["color"] as Color).g > (pop["color"] as Color).r:
			heal_still_green = true
	check(pops.size() == 3 and heal_still_green,
		"popup: mage gera 1 por atingido e cura continua verde (%s)" % str(pops))
	for dummy in pop_aoe:
		dummy.queue_free()
	clear_popups.call()
	await process_frame

	# 15c) Arena: time no centro, inimigos em todas as bordas.
	var arena2 := DungeonGenerator.new()
	arena2.generate_arena(7)
	var arena_bounds := arena2.bounds_world()
	var arena_center := arena_bounds.position + arena_bounds.size / 2.0
	check(arena2.team_spawn_world().distance_to(arena_center) < 40.0,
		"arena: time spawna no centro")
	var has_west_spawn := false
	var spawns_far := true
	for cell in arena2.enemy_spawn_cells:
		var wp := arena2.cell_to_world(cell)
		if wp.x < arena_center.x - 300.0:
			has_west_spawn = true
		if wp.distance_to(arena2.team_spawn_world()) < 300.0:
			spawns_far = false
	check(has_west_spawn and spawns_far,
		"arena: inimigos entram por todas as bordas, longe do centro")

	# 15d) Entre ondas o time nao volta para o spawn: teleporta o
	# time para o leste em formacao, sem inimigos, e ele fica la.
	loop._start_expedition()
	for enemy in get_nodes_in_group(&"enemies"):
		(enemy.get_node("HealthComponent") as HealthComponent).apply_damage(999)
	loop._wave_pause_left = 999.0
	var east_anchor: Vector2 = loop._spawn_origin + Vector2(320, 0)
	for member in loop.members:
		(member["health"] as HealthComponent).current_hp = \
			(member["health"] as HealthComponent).max_hp
		(member["body"] as Node2D).global_position = east_anchor + \
			(member["brain"] as HeroBrain).formation_offset
	for i in 240: # ~4s aguardando a proxima onda
		await physics_frame
	var mean_x := 0.0
	var max_pair2 := 0.0
	for a in loop.members:
		mean_x += (a["body"] as Node2D).global_position.x
		for b in loop.members:
			max_pair2 = maxf(max_pair2, (a["body"] as Node2D).global_position \
				.distance_to((b["body"] as Node2D).global_position))
	mean_x /= loop.members.size()
	print("aguardando onda no leste: mean_x=%.0f spawn_x=%.0f max_pair=%.0f" % \
		[mean_x, loop._spawn_origin.x, max_pair2])
	check(mean_x > loop._spawn_origin.x + 200.0 and max_pair2 < 220.0,
		"arena: time aguarda onde esta, em formacao, sem voltar ao spawn")

	# 15e) HUD menor, transparente, debug recolhido.
	check(loop._hud_panel.size.x <= 300.0 and loop._hud_panel.modulate.a < 1.0,
		"hud: painel menor e meio transparente (%.0fx%.0f a=%.2f)" % \
			[loop._hud_panel.size.x, loop._hud_panel.size.y,
				loop._hud_panel.modulate.a])
	check(not loop._debug_box.visible and loop._hud_decision != null,
		"hud: sliders recolhidos no debug, foco/decisao visivel")
	state.forced_seed = 0



	# 16) Velocidades por classe + cast parado + cura instantanea
	# (playtest 28/12/2026). Loop da secao 15: time W/A/H/M em
	# expedicao, sem inimigos vivos, pausa de onda longa.
	var speeds: Array[int] = []
	for member in loop.members:
		speeds.append((member["body"].get_node("MovementComponent")
			as MovementComponent).max_speed)
	check(speeds == [120, 165, 115, 115],
		"velocidades por classe W/A/H/M = %s" % str(speeds))
	check(speeds[1] > speeds[0] and speeds[0] > speeds[2]
		and speeds[2] == speeds[3],
		"ordem de velocidade: archer > warrior > healer = mage")
	# So o projetil de cura conta: flecha do Archer em voo na cena
	# viva nao e regressao da cura instantanea.
	var count_projectiles := func() -> int:
		var n := 0
		for child in root.get_children():
			if child.scene_file_path.ends_with("HealingBolt.tscn"):
				n += 1
		return n
	var cast_healer: Dictionary = loop.members[2]
	var cast_healer_body := cast_healer["body"] as Node2D
	var cast_healer_brain := cast_healer["brain"] as HeroBrain
	var cast_ally: Dictionary = loop.members[1]
	var cast_ally_health := cast_ally["health"] as HealthComponent
	for member in loop.members:
		(member["health"] as HealthComponent).current_hp = \
			(member["health"] as HealthComponent).max_hp
		# Sem regen nesta secao: o numero tem que vir so do cast.
		(member["health"] as HealthComponent).regen_enabled = false

	# Healer no range: para, pose frame 23, cura instantanea apos
	# ~1s, sem nenhum projetil viajando.
	cast_ally_health.current_hp = 100
	cast_healer_body.global_position = \
		(cast_ally["body"] as Node2D).global_position + Vector2(-150, 0)
	cast_healer_brain._attack_timer = 0.0
	cast_healer_brain._decide()
	check(cast_healer_brain.is_casting
		and cast_healer_brain.current_action == HeroBrain.ACTION_HEAL,
		"healer no range comeca o cast de cura")
	var healer_pos_before := cast_healer_body.global_position
	await create_timer(0.4).timeout
	var healer_skin := cast_healer_body.get_node("Skin") as Sprite2D
	check(cast_ally_health.current_hp == 100,
		"cura nao acontece antes do fim do cast")
	check(healer_skin.frame == 23,
		"healer castando na pose do frame 23 (frame=%d)" % healer_skin.frame)
	check(cast_healer_body.global_position.distance_to(healer_pos_before) < 2.0,
		"healer parado durante o cast")
	check(count_projectiles.call() == 0,
		"cura instantanea: nenhum projetil viajando")
	await create_timer(0.9).timeout
	check(cast_ally_health.current_hp == 130,
		"cura instantanea de 30 apos o cast (100 -> %d)"
			% cast_ally_health.current_hp)
	check(not cast_healer_brain.is_casting, "cast do healer terminou")

	# Healer fora do range: nao cura de longe, se aproxima.
	cast_ally_health.current_hp = 100
	cast_healer_body.global_position = \
		(cast_ally["body"] as Node2D).global_position + Vector2(-400, 0)
	cast_healer_brain._attack_timer = 0.0
	cast_healer_brain._decide()
	var dist_before := cast_healer_body.global_position.distance_to(
		(cast_ally["body"] as Node2D).global_position)
	await create_timer(0.6).timeout
	var dist_after := cast_healer_body.global_position.distance_to(
		(cast_ally["body"] as Node2D).global_position)
	check(cast_ally_health.current_hp == 100 and not cast_healer_brain.is_casting,
		"healer fora do range nao cura de longe")
	check(dist_after < dist_before - 30.0,
		"healer se aproxima para entrar no range (%.0f -> %.0f)"
			% [dist_before, dist_after])
	cast_ally_health.current_hp = cast_ally_health.max_hp
	cast_healer_brain._decide()

	# Healer sem ninguem para curar: dano instantaneo menor em
	# inimigo no range, tambem sem projetil.
	var smite_dummy = (load("res://project/scenes/Enemy.tscn") as PackedScene) \
		.instantiate()
	smite_dummy.global_position = cast_healer_body.global_position + Vector2(120, 0)
	root.add_child(smite_dummy)
	await process_frame
	var smite_health := smite_dummy.get_node("HealthComponent") as HealthComponent
	smite_health.max_hp = 100
	smite_health.current_hp = 100
	cast_healer_brain._attack_timer = 0.0
	cast_healer_brain._decide()
	check(cast_healer_brain.is_casting, "healer casta dano sem aliado machucado")
	await create_timer(1.3).timeout
	check(smite_health.current_hp < 100 and count_projectiles.call() == 0,
		"dano instantaneo do healer sem projetil (hp=%d)"
			% smite_health.current_hp)
	smite_dummy.queue_free()
	await process_frame
	(cast_healer["health"] as HealthComponent).current_hp = \
		(cast_healer["health"] as HealthComponent).max_hp

	# Mage: cast longo parado (frame 23), projétil so depois.
	var cast_mage: Dictionary = loop.members[3]
	var cast_mage_body := cast_mage["body"] as Node2D
	var cast_mage_brain := cast_mage["brain"] as HeroBrain
	var mage_dummy = (load("res://project/scenes/Enemy.tscn") as PackedScene) \
		.instantiate()
	mage_dummy.global_position = cast_mage_body.global_position + Vector2(140, 0)
	root.add_child(mage_dummy)
	await process_frame
	var mage_dummy_health := mage_dummy.get_node("HealthComponent") \
		as HealthComponent
	mage_dummy_health.max_hp = 200
	mage_dummy_health.current_hp = 200
	var mage_fired := [0]
	(cast_mage_body.get_node("ShootingComponent") as ShootingComponent) \
		.fired.connect(func() -> void: mage_fired[0] += 1)
	cast_mage_brain._attack_timer = 0.0
	cast_mage_brain._decide()
	check(cast_mage_brain.is_casting, "mage comeca o cast longo")
	var mage_pos_before := cast_mage_body.global_position
	await create_timer(0.8).timeout
	var mage_skin := cast_mage_body.get_node("Skin") as Sprite2D
	check(mage_fired[0] == 0, "mage nao solta projetil antes do fim do cast")
	check(mage_skin.frame == 23,
		"mage castando na pose do frame 23 (frame=%d)" % mage_skin.frame)
	check(cast_mage_body.global_position.distance_to(mage_pos_before) < 3.0,
		"mage parado durante o cast")
	await create_timer(1.3).timeout
	check(mage_fired[0] >= 1, "mage solta o projetil apos o cast de 1.6s")
	mage_dummy.queue_free()
	await process_frame
	state.forced_seed = 0

	# 15) Corpo de inimigo: fade apos alguns segundos e limpeza
	# total no fim da wave (mapa nao fica cheio de corpos).
	var corpse = (load("res://project/scenes/Enemy.tscn") as PackedScene) \
		.instantiate()
	corpse.global_position = Vector2(2000, 2000)
	root.add_child(corpse)
	await process_frame
	var corpse_died = corpse.get_node("StateMachine/died")
	corpse_died.corpse_linger_seconds = 0.3
	corpse_died.corpse_fade_seconds = 0.3
	(corpse.get_node("HealthComponent") as HealthComponent).apply_damage(999)
	await create_timer(0.45).timeout
	check(is_instance_valid(corpse) and corpse.modulate.a < 0.9,
		"corpo de inimigo entra em fade apos o tempo (a=%.2f)"
		% (corpse.modulate.a if is_instance_valid(corpse) else -1.0))
	await create_timer(0.6).timeout
	check(not is_instance_valid(corpse),
		"corpo de inimigo some de vez depois do fade")
	var wave_corpse = (load("res://project/scenes/Enemy.tscn") as PackedScene) \
		.instantiate()
	wave_corpse.global_position = Vector2(2200, 2000)
	root.add_child(wave_corpse)
	await process_frame
	(wave_corpse.get_node("HealthComponent") as HealthComponent) \
		.apply_damage(999)
	loop._known_enemies[wave_corpse] = true
	loop._clear_corpses(0.15) # o que o fim da wave chama
	await create_timer(0.5).timeout
	check(not is_instance_valid(wave_corpse),
		"limpeza de fim de wave remove os corpos restantes")

	# 16) Dungeon Exploração: matar o boss encerra o andar direto
	# (sem coletar relíquia nem voltar a portal), com escolha de
	# seguir para o próximo andar ou voltar ao laboratório.
	loop.queue_free()
	await process_frame
	paused = false
	for child in root.get_children():
		if child.get_node_or_null("ProjectileComponent") != null:
			child.queue_free()
	state.forced_seed = 42
	state.game_mode = 1
	loop = scene.instantiate()
	root.add_child(loop)
	await process_frame
	await process_frame
	loop._start_expedition()
	await physics_frame
	var dungeon_spawn: Vector2 = loop._generator.team_spawn_world()
	var leader_body: Node2D = loop._leader_member()["body"]
	for i in 900: # ~15s de exploração/combate
		await physics_frame
	check(is_instance_valid(leader_body)
		and leader_body.global_position.distance_to(dungeon_spawn) > 120.0,
		"dungeon: time explora e sai da sala de entrada (dist=%.0f)"
		% leader_body.global_position.distance_to(dungeon_spawn))
	# Relíquia não é etapa jogável: encostar nela com o boss vivo
	# não coleta nada nem abre portal.
	if not loop._boss_defeated and loop._relic_node != null:
		leader_body.global_position = loop._relic_node.global_position
		for i in 10:
			await process_frame
		check(not loop._relic_collected,
			"dungeon: reliquia trancada enquanto o boss vive")
	# Mata o boss: andar completo, tela de escolha abre.
	var seed_floor1: int = loop._dungeon_seed
	var boss_health := loop._boss_node.get_node("HealthComponent") \
		as HealthComponent
	boss_health.apply_damage(99999)
	for i in 120: # moedas voam + fade da tela
		await process_frame
	check(loop._boss_defeated and loop._relic_collected
		and loop._floors_completed == 1
		and loop._objective_text() == "Andar completo!"
		and loop._floor_panel.visible and paused,
		"dungeon: matar o boss encerra o andar e abre a escolha")
	check(loop._coins_run > 0,
		"dungeon: boss dropa moedas coletadas (run=%d)" % loop._coins_run)
	# Seguir para o próximo andar.
	loop._advance_floor()
	await physics_frame
	await physics_frame
	check(loop._floor == 2 and loop._floors_completed == 1
		and loop._dungeon_seed != seed_floor1
		and loop._generator.is_fully_connected()
		and loop._alive_enemy_count()
			== loop.dungeon_enemy_count(2, 4) + 1
		and loop._boss_node != null and not loop._boss_defeated
		and loop._boss_name in loop.BOSS_CATALOG
		and (loop._boss_node.get_node("HealthComponent")
			as HealthComponent).max_hp == loop.boss_hp(2),
		"dungeon: seguir gera andar 2 com boss novo mais forte (%s)"
		% loop._boss_name)
	# Mata o boss do andar 2 e escolhe voltar ao laboratório.
	(loop._boss_node.get_node("HealthComponent") as HealthComponent) \
		.apply_damage(99999)
	for i in 120:
		await process_frame
	check(loop._floor_panel.visible and loop._floors_completed == 2,
		"dungeon: boss do andar 2 tambem encerra o andar")
	loop._floor_panel.visible = false
	paused = false
	loop._end_expedition("boss")
	for i in 10:
		await process_frame
	check(state.last_result.get("mode", "") == "dungeon"
		and int(state.last_result.get("floors_completed", 0)) == 2
		and int(state.last_result.get("coins_run", 0)) > 0,
		"dungeon: relatorio com andares e moedas da run")
	loop._return_to_lab()
	await process_frame
	check(state.team_classes.size() == 4 and state.game_mode == 1,
		"dungeon: volta ao laboratorio com time fixo e modo")
	state.forced_seed = 0
	state.game_mode = 0

	# 17) Postura em jogo (suporte protege, front não), moedas por
	# ímã e IA sem dash numa simulação de arena.
	loop.queue_free()
	await process_frame
	paused = false
	Engine.time_scale = 1.0
	state.forced_seed = 42
	loop = scene.instantiate()
	root.add_child(loop)
	await process_frame
	await process_frame
	loop._start_expedition()
	await physics_frame
	var p_warrior: Dictionary = loop.members[0]
	var p_archer: Dictionary = loop.members[1]
	var p_warrior_brain := p_warrior["brain"] as HeroBrain
	var p_warrior_body := p_warrior["body"] as Node2D
	var p_archer_body := p_archer["body"] as Node2D
	# Cena controlada longe das waves: archer ferido com inimigo
	# colado; outro inimigo colado no warrior.
	p_warrior_body.global_position = Vector2(3000, 3000)
	p_archer_body.global_position = Vector2(3400, 3000)
	(loop.members[2]["body"] as Node2D).global_position = Vector2(3000, 3400)
	(loop.members[3]["body"] as Node2D).global_position = Vector2(3400, 3400)
	(p_archer["health"] as HealthComponent).current_hp = 80 # 44% do HP
	var threat_enemy = (load("res://project/scenes/Enemy.tscn")
		as PackedScene).instantiate()
	threat_enemy.global_position = p_archer_body.global_position + Vector2(50, 0)
	root.add_child(threat_enemy)
	var own_enemy = (load("res://project/scenes/Enemy.tscn")
		as PackedScene).instantiate()
	own_enemy.global_position = p_warrior_body.global_position + Vector2(50, 0)
	root.add_child(own_enemy)
	await process_frame
	p_warrior_brain.support_axis = 1.0
	p_warrior_brain._decide()
	check(p_warrior_brain.target_enemy == threat_enemy,
		"postura suporte: warrior troca para o inimigo que ataca o aliado")
	p_warrior_brain.support_axis = -1.0
	p_warrior_brain._decide()
	check(p_warrior_brain.target_enemy == own_enemy,
		"postura front: warrior fica no proprio alvo")
	p_warrior_brain.posture = state.get_posture(
		SkinManager.SkinHumanoid.WARRIOR)
	threat_enemy.queue_free()
	own_enemy.queue_free()
	(p_archer["health"] as HealthComponent).current_hp = \
		(p_archer["health"] as HealthComponent).max_hp
	await process_frame
	# Moedas: drop perto do time é absorvido pelo ímã e soma.
	var coins_total_before: int = state.coins_total
	var coins_run_before: int = loop._coins_run
	loop._drop_coin(p_warrior_body.global_position + Vector2(90, 0), 7)
	for i in 90:
		await process_frame
	# >= porque inimigos da wave podem dropar/coletar junto no caminho.
	check(loop._coins_run >= coins_run_before + 7
		and state.coins_total - coins_total_before
			== loop._coins_run - coins_run_before,
		"moedas: ima absorve e soma na run e no total (%d)"
		% loop._coins_run)
	# Sem dash: 5s de arena com inimigos, nenhuma skill emitida.
	var dash_emissions := [0]
	for member in loop.members:
		(member["brain"] as HeroBrain).skill.connect(
			func(_n): dash_emissions[0] += 1)
	for member in loop.members:
		(member["body"] as Node2D).global_position = \
			loop._generator.team_spawn_world()
	for i in 300:
		await physics_frame
	check(dash_emissions[0] == 0,
		"IA nao usa dash em simulacao de arena (emissoes=%d)"
		% dash_emissions[0])
	state.forced_seed = 0

	print("FALHAS: ", failures.size())
	quit(1 if failures.size() > 0 else 0)
