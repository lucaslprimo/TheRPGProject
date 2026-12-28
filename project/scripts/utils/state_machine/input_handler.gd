class_name InputHandler
extends Node

## Contrato de "controlador" de um personagem (fronteira da abstração).
##
## O personagem (state machine, animações, skills, MainController) só conhece
## esta interface: ele lê intenções (vetor de movimento, alvo) e escuta
## sinais de ação (attack, skill, interact...). Quem produz as intenções é
## intercambiável:
##   - PlayerInputHandler  -> teclado/mouse (modo manual)
##   - HeroBrain           -> utility AI (modo idle/autobattler do mago)
##   - EnemyAIComponenent  -> IA simples dos inimigos
##   - futuro: controlador de rede/outro jogador (multiplayer)
##
## Um modo novo se pluga assim: crie um Node que estende InputHandler,
## implemente process()/get_movement_vector()/get_target_pos()/
## get_target_dir()/reset_movement(), emita os sinais abaixo quando quiser
## agir, e aponte StateMachine.input_handler, AnimCtrl.input_hanlder,
## SkillManager.input_handler e MainController.controller para ele
## (ver ExpeditionManager._wire_hero_controller como exemplo).

signal attack
signal attack_release
signal skill(value)
signal interact
signal swap_weapons

func process():
	pass

func get_movement_vector() -> Vector2:
	return Vector2.ZERO

func get_target_pos() -> Vector2:
	return Vector2.ZERO

func get_target_dir() -> Vector2:
	return Vector2.ZERO

func reset_movement():
	pass
