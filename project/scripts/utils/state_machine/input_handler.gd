class_name InputHandler
extends Node

## Contrato de "controlador" de um personagem (fronteira da abstração).
##
## O personagem (state machine, animações, skills, MainController) só conhece
## esta interface: ele lê intenções e escuta sinais de ação (attack, skill,
## interact...). Quem produz as intenções é intercambiável:
##   - PlayerInputHandler  -> WASD move, mouse mira (modo manual)
##   - HeroBrain           -> utility AI (modo idle/autobattler do mago)
##   - EnemyAIComponenent  -> IA simples dos inimigos
##   - futuro: controlador de rede/outro jogador (multiplayer)
##
## MOVIMENTO e MIRA são intenções separadas e independentes (twin-stick):
##   - get_movement_vector(): para onde o corpo anda. Quem consome: estados
##     idle/walk e a animação de andar/parado.
##   - get_aim_pos()/get_aim_dir(): para onde o personagem mira/ataca. Quem
##     consome: estados de ataque (arma, projétil, avanço melee) e a
##     animação de ataque. Fugir para um lado mirando para o outro é válido
##     e esperado — nada de "atirar para trás" por artefato de direção.
##   - get_skill_dir(): direção da skill de mobilidade. Por padrão é a mira
##     (no manual, dash vai para o mouse, como o Lucas definiu). Um
##     controlador pode separar: o HeroBrain aponta o dash de desvio para a
##     direção da fuga, sem precisar virar a mira para longe do inimigo.
##
## Um modo novo se pluga assim: crie um Node que estende InputHandler,
## implemente process()/get_movement_vector()/get_aim_pos()/get_aim_dir()/
## reset_movement() (e get_skill_dir() se a skill não seguir a mira), emita
## os sinais abaixo quando quiser agir, e aponte StateMachine.input_handler,
## AnimCtrl.input_hanlder, SkillManager.input_handler e
## MainController.controller para ele (ver ExpeditionManager como exemplo).

signal attack
signal attack_release
signal skill(value)
signal interact
signal swap_weapons

func process():
	pass

## Intenção de movimento do corpo (independente da mira).
func get_movement_vector() -> Vector2:
	return Vector2.ZERO

## Ponto do mundo para onde o personagem está mirando.
func get_aim_pos() -> Vector2:
	return Vector2.ZERO

## Direção da mira (independente do movimento).
func get_aim_dir() -> Vector2:
	return Vector2.ZERO

## Direção da skill de mobilidade. Padrão: segue a mira.
func get_skill_dir() -> Vector2:
	return get_aim_dir()

func reset_movement():
	pass
