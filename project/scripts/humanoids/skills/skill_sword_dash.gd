class_name SkillSwordDash
extends SkillBase

## Espada (E): dash na direcao do mouse causando dano nos inimigos
## atravessados. A hitbox so fica ativa durante o dash e cada inimigo
## toma dano uma unica vez por uso.
@export var dash_distance: float = 55.0
@export var dash_duration: float = 0.15
@export var damage: int = 15
@export var knockback_force: float = 30.0

@export var hitbox: HitBox
@export var trail_particles: CPUParticles2D
@export var dash_sound: AudioStream
var audio_player: AudioStreamPlayer

var _hit_hurtboxes: Array[Hurtbox] = []

func _ready():
	super._ready()
	audio_player = AudioStreamPlayer.new()
	audio_player.stream = dash_sound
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
	audio_player.pitch_scale = randf_range(1, 1.2)
	audio_player.play()

	_hit_hurtboxes.clear()
	if hitbox:
		hitbox.set_deferred("monitoring", true)

	var tween = create_tween()
	tween.tween_property(owner, "position", owner.global_position + (get_use_direction() * dash_distance), dash_duration)
	await get_tree().create_timer(dash_duration).timeout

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
