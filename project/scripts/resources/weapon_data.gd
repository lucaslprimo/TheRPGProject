class_name WeaponData
extends ItemData

enum RangeType {
	MELEE,
	RANGED
}

enum WeaponType {
	BOW,
	SWORD,
	AXE,
	HAND,
	STAFF,
	# Cajado de cura: `damage` é o valor da CURA; em inimigo o projétil
	# causa metade desse valor (sem campo extra na config da arma).
	HEALING_ROD
}

@export var damage: int
@export var range_type: RangeType
@export var weapon_type: WeaponType
@export var atk_speed: float = 1
@export var flip_v: bool = false
@export var scale_modifier: float = 1
@export var knockback_force: int = 10
@export var weapon_sound: AudioStream
@export var weapon_hit_sound: AudioStream
## Projétil próprio da arma ranged (ex.: cajado de cura, varinha).
## Vazio = projétil padrão do ShootingComponent (flecha).
@export var projectile_scene: PackedScene
## FX de partículas do projétil (trilha + explosão no impacto).
## Ponto de troca fácil: trocar textura/cor aqui muda o efeito sem
## mexer em cena nem código. Vazio = sem partículas.
@export var projectile_fx_texture: Texture2D
@export var projectile_fx_color: Color = Color.WHITE
## Frames horizontais da textura de FX (spritesheet animada).
@export var projectile_fx_frames: int = 1
## Explosão em área ao colidir (só a varinha do Mage por enquanto):
## raio em px; 0 = projétil de alvo único. O alvo direto toma o dano
## cheio e os outros inimigos dentro do raio tomam a fração abaixo.
@export var projectile_aoe_radius: float = 0.0
@export var projectile_aoe_damage_ratio: float = 0.5
## Escala visual/colisão do projétil (boss lançador usa projétil grande).
@export var projectile_scale: float = 1.0
