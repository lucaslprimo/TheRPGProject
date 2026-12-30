extends SceneTree

## Smoke test headless do MVP survivors:
##   godot --headless --path . --script res://project/tests/survivors_smoke.gd
## Sai com código 0 se tudo passar, 1 se algo falhar.

var failures: Array[String] = []


func check(condition: bool, label: String) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures.append(label)


func _init() -> void:
	await process_frame
	# Curvas puras.
	check(SurvivorsManager.xp_needed(1) == 5, "xp nivel 1 = 5")
	check(SurvivorsManager.xp_needed(5) > SurvivorsManager.xp_needed(2),
		"curva de xp crescente")
	check(SurvivorsManager.spawn_interval(0.0) > SurvivorsManager.spawn_interval(300.0),
		"horda acelera com o tempo")
	check(SurvivorsManager.enemy_hp_scale(300.0) > 3.0, "hp inimigo escala")
	check(SurvivorsManager.upgrade_catalog().size() >= 10, "catalogo de upgrades")
	var ids := {}
	for up in SurvivorsManager.upgrade_catalog():
		ids[up["id"]] = true
	check(ids.has("arrows") and ids.has("nova") and ids.has("orbit"),
		"3 habilidades desbloqueaveis no catalogo")
	# Visuais do playtest 30/12: animação direcional e ícones.
	check(SurvivorsManager.walk_frames(Vector2.DOWN) == [4, 8, 12, 8],
		"walk para baixo usa frames direcionais")
	check(SurvivorsManager.walk_frames(Vector2.RIGHT) == [7, 11, 15, 11],
		"walk para o lado usa frames direcionais")
	check(SurvivorsManager.walk_frames(Vector2.UP) == [5, 9, 13, 9],
		"walk para cima usa frames direcionais")
	var icons_ok := true
	for up in SurvivorsManager.upgrade_catalog():
		if not SurvivorsManager.UPGRADE_ICONS.has(up["id"]) \
				or not ResourceLoader.exists(SurvivorsManager.UPGRADE_ICONS[up["id"]]):
			icons_ok = false
	check(icons_ok, "todo upgrade tem icone existente")
	# Skins de inimigo: todas as pastas compatíveis, sheets existentes.
	var skins_ok := SurvivorsManager.ENEMY_SKINS.size() >= 80
	var seen_skins := {}
	for entry in SurvivorsManager.ENEMY_SKINS:
		seen_skins[entry[1]] = true
		if not ResourceLoader.exists(
				"res://project/assets/Characters/%s/SpriteSheet.png" % entry[1]):
			skins_ok = false
	check(skins_ok and seen_skins.size() == SurvivorsManager.ENEMY_SKINS.size(),
		"%d skins de inimigo unicas com sheet existente" % seen_skins.size())

	# Cena + run.
	var scene: PackedScene = load("res://project/scenes/SurvivorsLoop.tscn")
	var game: SurvivorsManager = scene.instantiate()
	root.add_child(game)
	await process_frame
	check(game.state == SurvivorsManager.RunState.MENU, "abre no menu")
	game.start_run()
	check(game.state == SurvivorsManager.RunState.PLAYING, "run comeca")
	check(game.enemies.size() >= 6, "inimigos ja na tela no inicio")
	check(game.hp == game.max_hp and game.level == 1, "warrior inteiro nivel 1")

	# Simula 20s de jogo chamando o loop direto.
	for i in 600:
		game._process(1.0 / 30.0)
	check(game.run_time > 19.0, "tempo da run avanca (%.1fs)" % game.run_time)
	check(game.enemies.size() > 0, "horda continua vindo sem pausa de wave")

	# XP -> level up pausa e oferece escolha.
	game._gain_xp(SurvivorsManager.xp_needed(game.level))
	check(game.state == SurvivorsManager.RunState.LEVELUP, "level up pausa o jogo")
	var dmg_before := game.damage
	game._choose_upgrade("damage")
	check(game.state == SurvivorsManager.RunState.PLAYING, "escolha retoma o jogo")
	check(game.damage > dmg_before, "upgrade de dano aplicado")

	# Janela de upgrades abre igual toda vez (bug playtest 30/12: a partir
	# da 2ª abertura o painel esticava e texto/ícone saíam da tela).
	var panel_sizes: Array[Vector2] = []
	for i in 4:
		game._gain_xp(SurvivorsManager.xp_needed(game.level))
		await process_frame
		await process_frame
		check(game._levelup_box.get_child_count() == 3,
			"levelup %d oferece 3 opcoes" % (i + 2))
		panel_sizes.append(game._levelup_panel.size)
		# Headless não tem janela real: confere tamanho cabendo no viewport
		# do projeto (1280x720) e painel centrado na âncora central.
		check(game._levelup_panel.size.x <= 1280.0
			and game._levelup_panel.size.y <= 720.0
			and game._levelup_panel.position == -game._levelup_panel.size / 2.0,
			"levelup %d cabe na tela e centrado %s" % [
				i + 2, str(game._levelup_panel.size)])
		game._choose_upgrade("heal")
	check(panel_sizes.all(func(s: Vector2) -> bool: return s == panel_sizes[0]),
		"painel de upgrades nao estica ao reabrir %s" % str(panel_sizes))

	# Habilidades automáticas.
	game.apply_upgrade("arrows")
	game.apply_upgrade("nova")
	game.apply_upgrade("orbit")
	check(game.arrows_level == 1 and game.nova_level == 1 and game.orbit_level == 1,
		"habilidades desbloqueadas")
	game._fire_arrows()
	check(game.projectiles.size() > 0, "flechas automaticas disparam")
	game._cast_nova()
	game._update_orbit(0.1)
	check(game._orbit_nodes.size() == 2, "laminas orbitais criadas")

	# Morte por contato -> resumo -> nova run.
	var enemy: Dictionary = game.enemies[0]
	enemy["pos"] = game.hero_pos
	enemy["hit_cooldown"] = 0.0
	game.hp = 1.0
	game._update_enemies(0.016)
	check(game.state == SurvivorsManager.RunState.GAMEOVER,
		"dano por contato encerra a run")
	check(root.get_node("ExpeditionState").last_result.get("mode") == "survivors",
		"resumo da run registrado")
	game.start_run()
	check(game.state == SurvivorsManager.RunState.PLAYING and game.level == 1
		and game.hp == game.max_hp, "nova run recomeca limpa")

	print("RESULTADO: %s (%d falhas)" % [
		"OK" if failures.is_empty() else "FALHOU", failures.size()])
	quit(0 if failures.is_empty() else 1)
