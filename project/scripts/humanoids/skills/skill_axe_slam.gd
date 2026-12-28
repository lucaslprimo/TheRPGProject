class_name SkillAxeSlam
extends SkillBase

## Machado/Martelo (E): salto curto na direcao do mouse e dano em area
## circular ao pousar, com knockback. Machado e martelo compartilham a
## skill porque os dois sao WeaponType.AXE hoje.
@export var jump_distance: float = 55.0
@export var jump_duration: float = 0.35
@export var jump_height: float = 18.0
@export var damage: int = 30
@export var knockback_force: float = 60.0
## Tempo em que a hitbox da area fica ativa depois do pouso.
@export var slam_active_duration: float = 0.12

@export var hitbox: HitBox
@export var skin_sprite: Sprite2D
@export var trail_particles: CPUParticles2D
@export var jump_sound: AudioStream
var audio_player: AudioStreamPlayer

var _hit_hurtboxes: Array[Hurtbox] = []

func _ready():
	super._ready()
	audio_player = AudioStreamPlayer.new()
	audio_player.stream = jump_sound
	add_child(audio_player)
	if hitbox:
		hitbox.monitoring = false
		hitbox.on_hit.connect(_on_hit)

func use() -> bool:
	if not super.use():
		return false
	anim_ctrl.play_anim("attack")
	if trail_particles:
		trail_particles.emitting = true
	audio_player.pitch_scale = randf_range(0.9, 1.1)
	audio_player.play()

	# Salto: o corpo anda no chao (tween de position, como o dash) e o
	# sprite sobe e desce para vender a altura, sem sprite novo.
	var start_skin_y = skin_sprite.position.y if skin_sprite else 0.0
	var tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(owner, "position", owner.global_position + (get_use_direction() * jump_distance), jump_duration)
	if skin_sprite:
		var half = jump_duration / 2.0
		tween.tween_property(skin_sprite, "position:y", start_skin_y - jump_height, half).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.chain().tween_property(skin_sprite, "position:y", start_skin_y, half).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await get_tree().create_timer(jump_duration).timeout
	if skin_sprite:
		skin_sprite.position.y = start_skin_y

	# Pouso: area circular ativa por um instante.
	_hit_hurtboxes.clear()
	if hitbox:
		hitbox.set_deferred("monitoring", true)
	CameraShake.wiggle(0.25)
	await get_tree().create_timer(slam_active_duration).timeout
	if hitbox:
		hitbox.set_deferred("monitoring", false)

	finished.emit()
	if trail_particles:
		trail_particles.emitting = false
	return true

func _on_hit(body: Area2D):
	if body is Hurtbox and body not in _hit_hurtboxes:
		_hit_hurtboxes.append(body)
		body.take_damage(damage, knockback_force, owner.global_position)
