class_name Utils

static func should_collide_with(
	body:Node2D, 
	affects:Array[StringName], 
	ignores:Array[StringName]):
		# Verifica grupos permitidos
		for group in affects:
			if body.is_in_group(group):
				# Verifica exceções
				for ignore in ignores:
					if body.is_in_group(ignore):
						return false
				return true
		return false
		
static func flash(_sprite:Sprite2D, time = 0.2):
	flash_color(_sprite, Color(5, 5, 5), time)

## Flash tingido (ex.: verde da cura, violeta do mago). Um token por
## sprite garante que só o flash mais recente restaura o modulate:
## flash de dano e flash colorido não brigam nem deixam o sprite
## tingido para sempre se o dono morrer/resgatar no meio.
static func flash_color(_sprite: Sprite2D, color: Color, time := 0.25):
	if not is_instance_valid(_sprite):
		return
	var token := int(_sprite.get_meta(&"flash_token", 0)) + 1
	_sprite.set_meta(&"flash_token", token)
	_sprite.modulate = color
	await _sprite.get_tree().create_timer(time).timeout
	if is_instance_valid(_sprite) \
			and int(_sprite.get_meta(&"flash_token", 0)) == token:
		# Restaura a cor base do sprite (boss tem tint próprio;
		# sem meta, branco como sempre foi).
		_sprite.modulate = _sprite.get_meta(&"base_modulate", Color.WHITE)


static func shake(_sprite:Sprite2D, intensity := 1.0,time := 0.1):
	var tween = _sprite.create_tween()
	var offset = _sprite.offset
	tween.tween_property(_sprite,"offset",Vector2(-1,-1)*intensity,time/3)
	tween.tween_property(_sprite,"offset",Vector2.LEFT*intensity,time/3)
	tween.tween_property(_sprite,"offset",offset,time/3)

## Destino de um deslocamento rápido (dash, lunge de ataque, recuo do
## tiro) limitado pela parede: raycast na layer Wall a partir do
## corpo até um pouco além do destino; se bater, o destino para
## antes da parede (margem = raio do corpo + folga). Sem isto o
## tween de posição atravessava a parede e o aventureiro saía da
## arena no dash (playtest de 28/12/2026). Corpos de players e
## inimigos são excluídos do raio: dash passa por personagem, não
## por parede.
static func clamped_move_destination(body: CharacterBody2D,
		destination: Vector2, margin: float = 9.0) -> Vector2:
	var from := body.global_position
	var offset := destination - from
	if offset.length() < 0.01 or not body.is_inside_tree():
		return destination
	var dir := offset.normalized()
	var query := PhysicsRayQueryParameters2D.create(
		from, destination + dir * margin, 1) # layer 1 = Wall
	var exclude: Array[RID] = [body.get_rid()]
	for group in [&"players", &"enemies"]:
		for other in body.get_tree().get_nodes_in_group(group):
			if other is CollisionObject2D:
				exclude.append((other as CollisionObject2D).get_rid())
	query.exclude = exclude
	var hit := body.get_world_2d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return destination
	var clamped: Vector2 = hit["position"] - dir * margin
	# Nunca empurrar para trás do ponto de partida.
	if (clamped - from).dot(dir) < 0.0:
		return from
	return clamped
