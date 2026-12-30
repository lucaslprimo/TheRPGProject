class_name HumanoideAnimController
extends AnimController

@export var animator: AnimationPlayer
@export var weapon_animator: AnimationPlayer
@export var ranged_weapon_animator: AnimationPlayer
@export var skin_sprite: Sprite2D
@export var weapon_node: Node2D
@export var input_hanlder: InputHandler = InputHandler.new()
@export var weapon_sound_player: AudioStreamPlayer2D
@export var weapon_aim_sound_player: AudioStreamPlayer2D

func _ready() -> void:
	weapon_animator.animation_finished.connect(_on_attack_anim_finished)
	ranged_weapon_animator.animation_finished.connect(_on_attack_anim_finished)
	animator.animation_finished.connect(_on_anim_finished)
	
func _on_attack_anim_finished(_animName):
	attack_animation_finished.emit()
	
func _on_anim_finished(_animName):
	animation_finished.emit()

func reset():
	weapon_animator.stop()
	ranged_weapon_animator.stop()
	animator.stop()

## Pose de casting (Healer/Mage parados castando, 28/12/2026):
## frame 23 do spritesheet (bonequinho olhando para cima, de frente
## para o player), indicado pelo Lucas. Enquanto ativa, play_anim
## segura esse frame e pausa a animação direcional; ao desligar, a
## próxima chamada de play_anim retoma idle/walk/aim normalmente.
const CASTING_FRAME := 23
var casting_pose: bool = false

func set_casting_pose(active: bool) -> void:
	casting_pose = active
	if active:
		_apply_casting_pose()

func _apply_casting_pose() -> void:
	if animator and animator.is_playing():
		animator.pause()
	if skin_sprite:
		skin_sprite.flip_h = false
		skin_sprite.frame = CASTING_FRAME

## Última direção para onde o sprite olhou; parado, mantém em vez de
## voltar para "_down" a cada frame.
var _last_facing: Vector2 = Vector2.DOWN

## direction explícita = animação de ataque/mira/skill olha para ela.
## Sem direção, a animação (andar/parado/machucado) segue o movimento
## do controlador — fugindo para um lado, o corpo anda para esse lado,
## mesmo com a mira apontada para o outro.
func play_anim(_name: StringName, direction: Vector2 = Vector2.ZERO):
	if casting_pose:
		_apply_casting_pose()
		return
	if direction == Vector2.ZERO:
		direction = input_hanlder.get_movement_vector()
	if direction.length_squared() > 0.01:
		_last_facing = direction.normalized()
	var anim_name = _name + get_sprite_suffix_by_direction(_last_facing)

	if animator.has_animation(_name):
		animator.play(_name)
	else:
		animator.play(anim_name)

func play_attack_anim(_name: StringName):
	if weapon_animator.has_animation(_name):
		weapon_animator.play(_name)
		play_sound()

func play_ranged_attack_anim(_name: StringName, aiming:bool = false):
	if ranged_weapon_animator.has_animation(_name):
		ranged_weapon_animator.play(_name)
		
		if aiming:
			play_ranged_aim_sound()
		else:
			play_sound()

func play_ranged_aim_sound():
	weapon_aim_sound_player.pitch_scale = randf_range(0.8, 1.2)
	weapon_aim_sound_player.play()

func play_sound():
	weapon_sound_player.pitch_scale = randf_range(0.8, 1.2)
	weapon_sound_player.play()

func get_string_by_direction(direction: Vector2) -> StringName:
	if direction.y > 0:
		weapon_node.scale.x = 1
		return "_down"
	elif direction.y < 0:
		weapon_node.scale.x = 1
		return "_up"
	
	if direction.x > 0:
		skin_sprite.flip_h = false
		weapon_node.scale.x = 1
		return "_side"
	elif direction.x < 0:
		weapon_node.scale.x = -1
		skin_sprite.flip_h = true
		return "_side"
		
	return "_down"
	
func get_sprite_suffix_by_direction(direction: Vector2) -> StringName:
	if direction.length_squared() < 0.01: # Threshold pequeno
		return "_down"
	
	var dir = direction.normalized()
   
	var angle_rad = dir.angle()
	var angle_deg = rad_to_deg(angle_rad)
	
	# Normaliza para 0-360
	if angle_deg < 0:
		angle_deg += 360
	
	# Agora aplica a mesma lógica da sua função original
	if angle_deg >= 45 and angle_deg < 135:
		# DOWN (90° ± 45°)
		weapon_node.scale.x = 1
		return "_down"
	elif angle_deg >= 135 and angle_deg < 225:
		# LEFT (180° ± 45°)
		skin_sprite.flip_h = true
		weapon_node.scale.x = -1
		return "_side"
	elif angle_deg >= 225 and angle_deg < 315:
		# UP (270° ± 45°)
		weapon_node.scale.x = 1
		return "_up"
	else:
		# RIGHT (0°/360° ± 45°)
		skin_sprite.flip_h = false
		weapon_node.scale.x = 1
		return "_side"
