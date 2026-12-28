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
		_sprite.modulate = Color.WHITE


static func shake(_sprite:Sprite2D, intensity := 1.0,time := 0.1):
	var tween = _sprite.create_tween()
	var offset = _sprite.offset
	tween.tween_property(_sprite,"offset",Vector2(-1,-1)*intensity,time/3)
	tween.tween_property(_sprite,"offset",Vector2.LEFT*intensity,time/3)
	tween.tween_property(_sprite,"offset",offset,time/3)
