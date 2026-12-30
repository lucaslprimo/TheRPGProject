## Controlador manual do herói: WASD/setas movem, mouse mira.
##
## Movimento e mira são independentes (twin-stick): o corpo anda para onde
## o WASD aponta e o ataque/skill saem na direção do mouse, mesmo andando
## de costas para a mira. Produz as mesmas intenções que o HeroBrain
## produz no modo idle; ver contrato em InputHandler.
extends InputHandler

@export var movcp: MovementComponent
@export var weapon_node: Node2D

var player: CharacterBody2D

enum PlayerSlot {
	Player_1,
	Player_2,
	Player_3,
	Player_4
}

@export var playerSlot: PlayerSlot = PlayerSlot.Player_1

## Mira forçada (testes headless e, no futuro, mira de gamepad). Sem
## override, a mira é a posição do mouse no mundo.
var aim_override_pos: Vector2
var has_aim_override: bool = false

func _ready() -> void:
	if owner is CharacterBody2D:
		player = owner

func get_movement_vector() -> Vector2:
	# Ações move_* já mapeiam WASD, setas e analógico/direcional do joypad.
	return Input.get_vector("move_left", "move_right", "move_up", "move_down")

func process():
	pass # Movimento é lido direto do Input; nada para atualizar por frame.

func _input(event: InputEvent) -> void:
	#Verifiy if this is my character with the information saved somewere
	if event.is_action_pressed("attack"):
		attack.emit()

	if event.is_action_released("attack"):
		attack_release.emit()

	if event.is_action_pressed("skill_dash"):
		skill.emit("dash")

	if event.is_action_pressed("skill_utility"):
		skill.emit("utility")

	if event.is_action_pressed("interact"):
		interact.emit()

	if event.is_action_pressed("swap_weapons"):
		swap_weapons.emit()

func reset_movement():
	pass # Sem click-to-move: soltar a tecla já para o personagem.

func get_aim_pos() -> Vector2:
	if has_aim_override:
		return aim_override_pos
	return player.get_global_mouse_position()

func get_aim_dir() -> Vector2:
	if owner is CharacterBody2D:
		return (get_aim_pos() - owner.global_position).normalized()

	return Vector2.ZERO

# get_skill_dir() não é sobrescrito: no manual, dash/skill vão para a
# direção do mouse (mira), decisão do Lucas em 28/12/2026.
