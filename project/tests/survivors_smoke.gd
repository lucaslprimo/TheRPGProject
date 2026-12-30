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
	# Rodada nonsense bem-humorada (30/12): nomes novos + crítico.
	var titles := {}
	for up in SurvivorsManager.upgrade_catalog():
		titles[up["id"]] = up["title"]
	check(titles.get("nova") == "Odor Silencioso"
		and titles.get("arrows") == "Palito de Dente Voador"
		and titles.get("orbit") == "Tampa de Panela Giratória"
		and ids.has("crit"), "skills nonsense e upgrade de critico no catalogo")
	var crit_style := SurvivorsManager.damage_popup_style(50.0, true)
	var normal_style := SurvivorsManager.damage_popup_style(10.0, false)
	var big_style := SurvivorsManager.damage_popup_style(120.0, false)
	check(crit_style[1] > big_style[1] and big_style[1] > normal_style[1]
		and crit_style[0].r > crit_style[0].g,
		"numero de dano cresce e esquenta; critico e o maior e vermelho")
	check(ResourceLoader.exists(SurvivorsManager.MUSIC["normal"])
		and ResourceLoader.exists(SurvivorsManager.MUSIC["elite"]),
		"temas de musica normal e de elite existem")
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
	# Skins de inimigo em faixas fixas de progressão (playtest 30/12):
	# começa com 2, no máximo 4 simultâneas spawnando, conjunto troca
	# inteiro a cada 60s (rotação sem repetir skin entre faixas).
	var skins_ok := true
	var seen_skins := {}
	var max_band := 0
	for entry in SurvivorsManager.SKIN_BANDS:
		max_band = maxi(max_band, entry[1].size())
		for skin in entry[1]:
			if seen_skins.has(skin):
				skins_ok = false # skin repetida = faixa não rotaciona limpo
			seen_skins[skin] = true
			if not ResourceLoader.exists(
					"res://project/assets/Characters/%s/SpriteSheet.png" % skin):
				skins_ok = false
	check(skins_ok and seen_skins.size() >= 80,
		"%d skins de inimigo unicas nas faixas, sheets existentes" % seen_skins.size())
	# Herói é o Master (playtest 30/12): sheet dele no herói e fora das
	# faixas de inimigo, para não enfrentar o próprio rosto na horda.
	check(SurvivorsManager.HERO_TEXTURE.ends_with("Characters/Master/SpriteSheet.png")
		and ResourceLoader.exists(SurvivorsManager.HERO_TEXTURE)
		and not seen_skins.has("Master"),
		"heroi usa a skin Master e Master nao spawna como inimigo")
	check(SurvivorsManager.skin_band_at(0.0).size() == 2 and max_band <= 4,
		"comeca com 2 skins e nunca passa de 4 simultaneas (max %d)" % max_band)
	check(SurvivorsManager.skin_band_at(59.0) == SurvivorsManager.skin_band_at(0.0)
		and SurvivorsManager.skin_band_at(60.0) != SurvivorsManager.skin_band_at(0.0)
		and SurvivorsManager.skin_band_index(3600.0)
			== SurvivorsManager.SKIN_BANDS.size() - 1,
		"faixa de skins muda com o tempo e fixa na ultima")

	# Cena + run.
	var scene: PackedScene = load("res://project/scenes/SurvivorsLoop.tscn")
	var game: SurvivorsManager = scene.instantiate()
	root.add_child(game)
	await process_frame
	check(game.state == SurvivorsManager.RunState.MENU, "abre no menu")
	game.start_run()
	check(game.state == SurvivorsManager.RunState.PLAYING, "run comeca")
	check(game.enemies.size() >= 6, "inimigos ja na tela no inicio")
	var start_skins := {}
	for e in game.enemies:
		start_skins[e["skin"]] = true
	check(start_skins.size() <= 2, "inicio da run so spawna as 2 skins da 1a faixa")
	check(game.hp == game.max_hp and game.level == 1, "warrior inteiro nivel 1")

	# Simula 20s de jogo chamando o loop direto.
	for i in 600:
		game._process(1.0 / 30.0)
	check(game.run_time > 15.0, "tempo da run avanca (%.1fs)" % game.run_time)
	check(game.enemies.size() > 0, "horda continua vindo sem pausa de wave")

	# XP -> level up pausa e oferece escolha.
	game._gain_xp(SurvivorsManager.xp_needed(game.level))
	check(game.state == SurvivorsManager.RunState.LEVELUP, "level up pausa o jogo")
	var dmg_before := game.damage
	game._choose_upgrade("damage")
	while game.state == SurvivorsManager.RunState.LEVELUP:
		game._choose_upgrade("heal") # XP extra da simulacao pode empilhar niveis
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
		# Centro do painel (rect global) tem que ser o centro do viewport
		# (1280x720): regressão do playtest 30/12, painel cortado no canto
		# superior esquerdo mesmo com tamanho estável.
		var rect := game._levelup_panel.get_global_rect()
		var viewport_size := game.get_viewport_rect().size
		check(rect.size.x <= viewport_size.x and rect.size.y <= viewport_size.y
			and rect.get_center().distance_to(viewport_size / 2.0) <= 2.0,
			"levelup %d centrado de verdade %s centro %s viewport %s" % [
				i + 2, str(rect.size), str(rect.get_center()), str(viewport_size)])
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
	check(game.projectiles.size() > 0, "palitos automaticos disparam")
	# Crítico garantido: dano x1,8 e blink branco no inimigo.
	var crit_before := game.crit_chance
	game.apply_upgrade("crit")
	check(game.crit_chance > crit_before, "upgrade Olho de Sogra sobe o critico")
	var victim: Dictionary = game.enemies[0]
	victim["hp"] = 10000.0
	game.crit_chance = 1.0
	game._damage_enemy(victim, 10.0, Vector2.ZERO)
	check(is_equal_approx(victim["hp"], 10000.0 - 10.0 * SurvivorsManager.CRIT_MULTIPLIER),
		"critico aplica o multiplicador")
	check(victim["flash"] > 0.0, "inimigo pisca (blink) ao tomar dano")
	game.crit_chance = SurvivorsManager.CRIT_BASE_CHANCE
	# Música: elite troca o tema, elite morto volta ao normal.
	game._set_music_mode("normal")
	check(game._music_mode == "normal", "musica normal na run")
	game._spawn_enemy(true)
	game._set_music_mode("elite")
	check(game._music_mode == "elite", "elite troca a musica")
	var elite_enemy: Dictionary = game.enemies.filter(
		func(e: Dictionary) -> bool: return e["elite"])[0]
	game._kill_enemy(elite_enemy)
	check(game._music_mode == "normal", "elite morto volta a musica normal")
	game._cast_nova()
	game._update_orbit(0.1)
	check(game._orbit_nodes.size() == 2, "laminas orbitais criadas")

	# Morte por contato -> resumo -> nova run.
	while game.state == SurvivorsManager.RunState.LEVELUP:
		game._choose_upgrade("heal")
	var enemy: Dictionary = game.enemies[0]
	for other in game.enemies:
		if other != enemy:
			other["pos"] = game.hero_pos + Vector2(900, 900) # separacao nao empurra o do contato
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
