class_name ProjectileComponent extends Node

@export var speed: float = 10.0
@export var damage: int = 10
@export var knockback_force: int = 10
@export var lifetime: float = 5
@export var explosion:PackedScene
@export var hitbox:HitBox
@export var hit_sound:AudioStreamPlayer2D

var timer:Timer

var direction: Vector2 = Vector2.RIGHT

## Quem atirou (para não acertar a si mesmo ao spawnar).
var source: Node2D
## Projétil de cura: cura aliados em `heal_amount`, causa `damage`
## (= metade da cura, definido por quem atira) em inimigos.
var healing: bool = false
var heal_amount: int = 0

## FX de partículas (trilha + impacto), configurado pela arma
## (WeaponData.projectile_fx_*). Sem textura = sem partículas.
var fx_texture: Texture2D
var fx_color: Color = Color.WHITE
var fx_frames: int = 1
## Frames horizontais do sprite do projétil (spritesheet animada,
## ex.: Magic/Spirit). 1 = sprite parado.
@export var sprite_frames: int = 1
var _sprite_time: float = 0.0
var _trail_created: bool = false

## Só o PRIMEIRO alvo atingido recebe o efeito e o projétil acaba
## ali (feedback do playtest de 28/12/2026: projétil colidindo com
## aliado e inimigo ao mesmo tempo gerava cura + dano juntos).
## Exceção visual: a flecha gruda no alvo (stick_on_hit, efeito que
## o Lucas achou legal e pediu para manter); cura do Healer e magia
## do Mage somem ao colidir.
@export var stick_on_hit: bool = false
var _has_hit: bool = false

## Explosão em área (só o projétil do Mage): ao colidir, inimigos
## dentro do raio também tomam dano (fração do dano cheio, que vai
## para o alvo direto). 0 = alvo único. Configurado pela arma
## (WeaponData.projectile_aoe_*).
var aoe_radius: float = 0.0
var aoe_damage_ratio: float = 0.5

signal lifetime_over()
signal collided(body:Node2D, damage:int)

func _ready() -> void:
	hitbox.on_hit.connect(_process_attack)
	_ensure_trail()

	timer = Timer.new()
	add_child(timer)
	timer.timeout.connect(_on_timer_timeout)
	timer.wait_time = lifetime 
	timer.one_shot = true
	timer.start()
	
func _ensure_trail() -> void:
	if fx_texture and not _trail_created and owner:
		_trail_created = true
		# Deferred: no _ready o pai ainda está montando os filhos.
		owner.add_child.call_deferred(make_fx_particles(false, fx_texture, fx_color, fx_frames, healing))

func _physics_process(delta: float) -> void:
	_ensure_trail()
	if owner:
		owner.position += direction * speed
	if sprite_frames > 1 and owner:
		_sprite_time += delta
		var sprite := owner.get_node_or_null("Sprite2D") as Sprite2D
		if sprite:
			sprite.frame = int(_sprite_time * 10.0) % sprite_frames

## Partículas do FX: trilha contínua atrás do projétil ou explosão
## única no impacto (cura sobe, dano espalha).
## Partículas de magia/cura (trilha ou explosão), acima dos sprites.
## Estática para a cura instantânea do Healer (sem projétil) reusar o
## mesmo efeito no alvo.
static func make_fx_particles(burst: bool, texture: Texture2D,
		color: Color, frames: int, healing_fx: bool) -> GPUParticles2D:
	var particles := GPUParticles2D.new()
	particles.texture = texture
	particles.amount = 28 if burst else 16
	particles.lifetime = 0.7 if burst else 0.45
	particles.one_shot = burst
	particles.explosiveness = 0.9 if burst else 0.0
	particles.local_coords = false
	# Acima dos sprites de personagem (feedback 28/12/2026): os
	# personagens vivem sob a layer "Live" (z_index 10, y-sort) da
	# DungeonMap, entao z baixo aqui deixava magia/cura por baixo
	# deles, igual ao sangue (que continua embaixo, Blood z -10).
	particles.z_index = 50
	particles.z_as_relative = false
	var material := ParticleProcessMaterial.new()
	material.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	material.emission_sphere_radius = 4.0
	material.direction = Vector3(0, -1, 0) if healing_fx else Vector3(0, 0, 0)
	material.spread = 180.0
	material.initial_velocity_min = 18.0 if burst else 2.0
	material.initial_velocity_max = 55.0 if burst else 10.0
	material.gravity = Vector3(0, -45, 0) if healing_fx else Vector3.ZERO
	material.damping_min = 30.0
	material.damping_max = 60.0
	material.scale_min = 0.7
	material.scale_max = 1.3
	material.color = color
	particles.process_material = material
	if frames > 1:
		var canvas_material := CanvasItemMaterial.new()
		canvas_material.particles_animation = true
		canvas_material.particles_anim_h_frames = frames
		canvas_material.particles_anim_v_frames = 1
		particles.material = canvas_material
	return particles

## Explosão curta de partículas no impacto + flash tingido no alvo:
## aliado curado pisca verde, quem tomou dano pisca na cor do
## projétil (violeta do mago, verde do cajado em inimigo).
func _spawn_impact_fx(target: Node2D = null) -> void:
	var pos: Vector2 = target.global_position if target != null \
		else owner.global_position
	spawn_impact_fx(get_tree().root, target, pos,
		fx_texture, fx_color, fx_frames, healing)

## Explosão + flash no alvo, sem projétil: a cura instantânea do
## Healer chama isto direto na posição do aliado/inimigo.
static func spawn_impact_fx(root_node: Node, target: Node2D,
		pos: Vector2, texture: Texture2D, color: Color, frames: int,
		healing_fx: bool) -> void:
	if target != null and texture:
		var skin := target.get_node_or_null("Skin") as Sprite2D
		if skin:
			# Cor do FX bem saturada/brilhante para o flash ler no sprite.
			var flash := Color(
				0.35 + color.r * 1.8,
				0.35 + color.g * 1.8,
				0.35 + color.b * 1.8)
			Utils.flash_color(skin, flash)
	if not texture or root_node == null:
		return
	var burst := make_fx_particles(true, texture, color, frames, healing_fx)
	burst.global_position = pos
	root_node.add_child(burst)
	burst.emitting = true
	root_node.get_tree().create_timer(1.2).timeout.connect(burst.queue_free)

func _on_timer_timeout() -> void:
	if owner:
		lifetime_over.emit()
		owner.queue_free()


func _process_attack(body:Hurtbox):
	if _has_hit:
		return # um projétil, um alvo (a explosão do Mage é a exceção)
	if source != null and body.get_parent() == source:
		return # não acerta o próprio atirador
	_has_hit = true
	speed = 0
	hitbox.set_deferred("monitoring", false)
	var target := body.get_parent()
	var impact_pos: Vector2 = owner.global_position
	if healing and target != null and target.is_in_group(&"players"):
		body.take_heal(heal_amount)
	else:
		body.take_damage(damage, knockback_force, impact_pos)
		if aoe_radius > 0.0:
			_explode(body, impact_pos)
	_spawn_impact_fx(target)
	if stick_on_hit:
		# Flecha: fica grudada no alvo e some devagar (visual mantido
		# a pedido do Lucas), mas sem acertar um segundo alvo.
		play_hit_sound()
		var arrowSprite:Sprite2D = owner.get_node("Sprite2D")
		var tween = create_tween()
		tween.tween_property(arrowSprite, "modulate:a", 0, 0.5).set_delay(1)
		timer.wait_time = 2
		self.get_parent().call_deferred("reparent", body.get_parent())
	else:
		# Cura/magia: some ao colidir. O som é desanexado antes para
		# não ser cortado junto com o projétil.
		_detach_hit_sound()
		owner.queue_free()

## Explosão do Mage: dano em área nos inimigos dentro do raio a
## partir do ponto de impacto. O alvo direto já tomou o dano cheio;
## os vizinhos tomam `aoe_damage_ratio` dele (mínimo 1), cada um com
## seu popup e flash violeta. Aliados nunca entram na área.
func _explode(primary: Hurtbox, impact_pos: Vector2) -> void:
	var victim_group := &"enemies"
	if source != null and source.is_in_group(&"enemies"):
		victim_group = &"players"
	var splash := maxi(1, int(round(damage * aoe_damage_ratio)))
	for victim in get_tree().get_nodes_in_group(victim_group):
		if victim == primary.get_parent() or victim == source:
			continue
		var victim_body := victim as Node2D
		if victim_body == null \
				or victim_body.global_position.distance_to(impact_pos) \
					> aoe_radius:
			continue
		var health := victim.get_node_or_null("HealthComponent") \
			as HealthComponent
		if health == null or not health.alive:
			continue
		var hurtbox := victim.get_node_or_null("Hurtbox") as Hurtbox
		if hurtbox == null:
			continue
		hurtbox.take_damage(splash, knockback_force, impact_pos)
		_spawn_impact_fx(victim_body)

## Toca o som de impacto fora do projétil que vai ser destruído.
func _detach_hit_sound() -> void:
	if hit_sound == null:
		return
	var sound := hit_sound
	hit_sound = null
	sound.reparent.call_deferred(get_tree().root)
	sound.play.call_deferred()
	get_tree().create_timer(1.5).timeout.connect(sound.queue_free)

func play_hit_sound():
	hit_sound.pitch_scale = randf_range(0.8, 1.2)
	hit_sound.play()
	
	
