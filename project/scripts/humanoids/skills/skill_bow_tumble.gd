class_name SkillBowTumble
extends SkillBase

## Arco (E): rolamento mais longo que o dash, sem dano, com janela curta
## de invulnerabilidade e cooldown menor, para reposicionar com frequencia.
@export var tumble_distance: float = 75.0
@export var tumble_duration: float = 0.28
## Tempo total invulneravel, contado do inicio do rolamento.
@export var invulnerability_duration: float = 0.35

@export var hurtbox: Hurtbox
@export var trail_particles: CPUParticles2D
@export var tumble_sound: AudioStream
var audio_player: AudioStreamPlayer

func _ready():
	super._ready()
	audio_player = AudioStreamPlayer.new()
	audio_player.stream = tumble_sound
	add_child(audio_player)

func use() -> bool:
	if not super.use():
		return false
	anim_ctrl.play_anim("walk")
	if trail_particles:
		trail_particles.emitting = true
	audio_player.pitch_scale = randf_range(1, 1.2)
	audio_player.play()

	# Invulneravel: as hitboxes inimigas (mask PlayerHurtbox) deixam de
	# enxergar a hurtbox durante a janela.
	if hurtbox:
		hurtbox.set_deferred("monitorable", false)

	var tween = create_tween()
	tween.tween_property(owner, "position", owner.global_position + (get_use_direction() * tumble_distance), tumble_duration)
	await get_tree().create_timer(tumble_duration).timeout
	finished.emit()
	if trail_particles:
		trail_particles.emitting = false

	var remaining_invulnerability = invulnerability_duration - tumble_duration
	if remaining_invulnerability > 0:
		await get_tree().create_timer(remaining_invulnerability).timeout
	if hurtbox:
		hurtbox.set_deferred("monitorable", true)
	return true
