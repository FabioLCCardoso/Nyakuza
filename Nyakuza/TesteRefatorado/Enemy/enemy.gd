extends CharacterBody3D
class_name Enemy
## Inimigo simples: parado -> persegue -> ataca. Reage a golpes com stagger / knockup e morre em 0 de vida.
## Tudo que da pra ajustar esta nos @export abaixo (aba Inspector).

signal died(enemy : Enemy)
signal posture_broken

enum State { IDLE, CHASE, ATTACK_WINDUP, ATTACK_ACTIVE, ATTACK_RECOVER, STAGGER, AIRBORNE, DEAD }

@export var profile: EnemyProfile

@export_category("Stats")
@export var max_health : float = 60.0
@export var move_speed : float = 3.6
@export var turn_speed : float = 10.0

@export_category("AI Ranges")
## Distancia em que o inimigo "acorda" e comeca a andar ate o player.
@export var chase_range : float = 16.0
## Se o player fugir alem disso, o inimigo desiste e volta a ficar parado.
@export var lose_range : float = 30.0
## Distancia em que ele para de andar e ataca.
@export var attack_range : float = 1.9

@export_category("Attack")
@export var attack_damage : float = 8.0
@export var attack_knockback : float = 5.0
## Tempo de preparacao (telegrafo vermelho). Da tempo do player reagir.
@export var attack_windup : float = 0.45
## Tempo em que a hitbox do inimigo fica ligada.
@export var attack_active : float = 0.2
@export var attack_recover : float = 0.6
@export var attack_cooldown : float = 0.6
@export var attack_animation : StringName = &"Punch_Jab"

@export_category("Hit Reaction")
@export var gravity : float = 26.0
@export var knockback_friction : float = 16.0
## Quanto tempo o corpo fica no chao antes de afundar e sumir.
@export var corpse_time : float = 5.0

@export_category("Air / Juggle")
## Ao ser lancado, fica "congelado" por esse tempo (s) no ponto mais alto. Da tempo do player usar o dash para subir.
@export var apex_hang_time : float = 0.35
## Cada golpe recebido no ar mantem o inimigo suspenso por esse tempo (s).
@export var juggle_hang_time : float = 1.2
## Quanto do knockback vale no ar (menor = o inimigo nao sai voando para longe do combo).
@export_range(0.0, 1.0) var air_knockback_scale : float = 0.25
## Velocidade (m/s) de queda quando leva um slam.
@export var slam_speed : float = 30.0
@export var slam_bounce : float = 4.0
## Tempo (s) caido no chao depois de um slam.
@export var knockdown_time : float = 0.9
@export var slam_shockwave_radius : float = 3.0
@export var slam_shockwave_damage : float = 8.0

@export_category("Crowd Positioning")
@export var flank_enabled: bool = true
@export_range(0.1, 1.0) var orbit_speed_scale: float = 0.55
@export var flank_distance: float = 7.0
@export_category("Posture")
@export var posture_max: float = 0.0
@export var posture_regen_delay: float = 3.0
@export var posture_regen_rate: float = 10.0
@export var posture_break_duration: float = 6.0
var posture: float = 0.0
var posture_break_left: float = 0.0
var posture_regen_left: float = 0.0
var posture_mat: ShaderMaterial
var posture_bar: MeshInstance3D
var flank_side: float = 1.0
var flank_angle: float = 0.0
var orbit_direction: float = 1.0
var obstacle_check_left: float = 0.0

@export_category("Look")
@export var tint : Color = Color(0.55, 0.1, 0.1)

# Nomes das animacoes DEPOIS do import do Godot (ele remove o sufixo "_Loop" dos nomes do .glb).
@export var ANIM_IDLE : StringName = &"Idle"
@export var ANIM_RUN : StringName = &"Jog_Fwd"
@export var ANIM_HIT : StringName = &"Hit_Chest"
@export var ANIM_AIR : StringName = &"Hit_Head"
@export var ANIM_DEATH : StringName = &"Death01"



@export_category("Imported Visual")
@export var corrected_animations: AnimationLibrary
@export var preserve_textures: bool = false
@export var weapon_scene: PackedScene
@export var weapon_rotation_degrees: Vector3 = Vector3(-90, 0, 0)
@export var blade_center: Vector3 = Vector3(0, .62, 0)
@export var blade_size: Vector3 = Vector3(.2, 1.0, .2)
@export var blade_tip: Vector3 = Vector3(0, 1.15, 0)
@export var ground_strike: bool = false
@export var bar_height: float = 2.05
var weapon: Node3D
var weapon_shape: BoxShape3D
var weapon_hit_victims: Dictionary = {}
var previous_blade_transform: Transform3D
var blade_was_active: bool = false
var ground_struck: bool = false
var corpse_started: bool = false
var weapon_laid_down: bool = false
var death_animation_left: float = 0.0
var corpse_left: float = 0.0

@onready var model : Node3D = $Model
@onready var health : HealthComponent = $HealthComponent
@onready var hurt_box : CombatHurtBox = $HurtBox
@onready var attack_box : Area3D = $AttackHitBox

var anim : AnimationPlayer
var state : State = State.IDLE
var state_timer : float = 0.0
var attack_cd : float = 0.0
var knock_velocity : Vector3 = Vector3.ZERO
var target : Node3D
var speed_mult : float = 1.0
var attack_hit_done : bool = false
@export var juggle_fall_speed: float = 1.0
var impact_hold_left := 0.0
var recoil: Tween
@onready var rest_pitch := model.rotation.x
func _recoil(strength: float) -> void:
	if recoil: recoil.kill()
	recoil = create_tween()
	recoil.tween_property(model, "rotation:x", rest_pitch - strength, .055)
	recoil.tween_property(model, "rotation:x", rest_pitch, .15)

var hang_left : float = 0.0          # tempo restante flutuando (gravidade desligada)
var apex_done : bool = false         # ja "congelou" no ponto mais alto deste lancamento?
var slamming : bool = false
var slam_impact_damage : float = 0.0
var knocked_down : bool = false
## Altura do chao onde ele pisou por ultimo (o AirComboController usa para alinhar o player ao inimigo no ar).
var ground_y : float = 0.0

var musou_owner: WeakRef
var musou_target: Vector3
var musou_lock_left: float = 0.0
var musou_pull_speed: float = 7.0
var musou_saved_mask: int = 1

func is_musou_captured() -> bool:
	return musou_owner != null and is_instance_valid(musou_owner.get_ref()) and musou_lock_left > 0.0 and not is_dead()

func set_musou_capture(source: Node3D, destination: Vector3, speed: float) -> bool:
	if is_dead() or (is_musou_captured() and musou_owner.get_ref() != source):
		return false
	if not is_musou_captured():
		# Restaura uma eventual captura expirada antes de salvar a mascara.
		if musou_owner != null:
			end_musou_capture()
		musou_saved_mask = collision_mask
		collision_mask |= 4
		if state != State.AIRBORNE:
			_enter(State.STAGGER, 0.3)
			_play(ANIM_HIT)
	musou_owner = weakref(source)
	musou_target = destination
	musou_pull_speed = maxf(speed, 0.0)
	musou_lock_left = 0.25
	return true

func end_musou_capture(source: Node3D = null) -> void:
	if musou_owner == null:
		return
	if source != null and musou_owner.get_ref() != source:
		return
	collision_mask = musou_saved_mask
	musou_owner = null
	musou_lock_left = 0.0
	if not is_dead() and state != State.AIRBORNE:
		_enter(State.STAGGER, 0.25)
		attack_cd = maxf(attack_cd, 0.35)

func _process_musou_capture(delta: float) -> void:
	if state == State.AIRBORNE:
		_process_airborne(delta)
	else:
		if state != State.STAGGER:
			_enter(State.STAGGER, 0.3)
		state_timer = maxf(state_timer, 0.3)
	var offset := musou_target - global_position
	offset.y = 0.0
	var distance := offset.length()
	var speed := minf(musou_pull_speed, minf(distance * 8.0, distance / maxf(delta, 0.001)))
	_set_horizontal(offset.normalized() * speed if distance > 0.025 else Vector3.ZERO)
	knock_velocity = Vector3.ZERO

var attack_coordinator: AttackCoordinator
var crowd_director: Node
var area_attack_radius: float = 0.0
var stagger_scale: float = 1.0
var knockback_scale: float = 1.0
var separation_left: float = 0.0
var separation_cached: Vector3 = Vector3.ZERO
var area_indicator: MeshInstance3D
var last_attacker: Node3D
const HEALTH_BAR_SHADER: Shader = preload("res://TesteRefatorado/Enemy/health_bar.gdshader")

var flash_mat : StandardMaterial3D
var flash_tween : Tween
var bar_mat : ShaderMaterial
var bar_mesh : MeshInstance3D

func _ready():
	attack_coordinator = get_tree().get_first_node_in_group("attack_coordinator") as AttackCoordinator
	_apply_profile()
	posture = posture_max
	flank_side = -1.0 if get_instance_id() % 2 == 0 else 1.0
	orbit_direction = flank_side
	flank_angle = flank_side * randf_range(1.1, 2.4)
	add_to_group("enemies")
	collision_layer = 4
	collision_mask = 1
	separation_left = randf_range(0.0, 0.12)
	anim = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim != null and corrected_animations != null:
		for key in anim.get_animation_library_list(): anim.remove_animation_library(key)
		anim.add_animation_library("", corrected_animations)
		anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	_setup_weapon()

	health.max_health = max_health
	health.reset()
	hurt_box.hit_received.connect(_on_hit_received)

	attack_box.collision_layer = 0
	attack_box.collision_mask = HitData.LAYER_PLAYER_HURT
	attack_box.monitorable = false
	attack_box.monitoring = false

	speed_mult = randf_range(0.92, 1.08)
	ground_y = global_position.y
	_setup_visuals()
	_build_health_bar()
	_build_posture_bar()
	_build_area_indicator()

	_play(ANIM_IDLE)
	if anim != null and anim.is_playing():
		anim.seek(randf() * anim.current_animation_length, true)  # desincroniza os inimigos

func is_dead() -> bool:
	return state == State.DEAD

# ------------------------------------------------------------------ loop principal
func _physics_process(delta):
	impact_hold_left = maxf(0, impact_hold_left - delta)
	_tick_posture(delta)
	obstacle_check_left -= delta
	separation_left -= delta
	attack_cd = maxf(attack_cd - delta, 0.0)
	state_timer -= delta

	musou_lock_left = maxf(musou_lock_left - delta, 0.0)
	if musou_owner != null and not is_musou_captured():
		end_musou_capture()
	if is_musou_captured():
		_process_musou_capture(delta)
	else:
		match state:
			State.IDLE: _process_idle()
			State.CHASE: _process_chase(delta)
			State.ATTACK_WINDUP: _process_attack_windup(delta)
			State.ATTACK_ACTIVE: _process_attack_active()
			State.ATTACK_RECOVER: _process_attack_recover()
			State.STAGGER: _process_stagger(delta)
			State.AIRBORNE: _process_airborne(delta)
			State.DEAD: _process_dead(delta)
	var hanging := state == State.AIRBORNE and hang_left > 0.0 and velocity.y <= 0.0 and not slamming
	if hanging:
		velocity.y = 0.0 if impact_hold_left > 0 else move_toward(velocity.y, -juggle_fall_speed, 40.0 * delta)   # "freia" no ar em vez de cair
	elif not is_on_floor():
		velocity.y -= gravity * delta
	move_and_slide()
	if weapon != null: _sample_weapon_hits()
	if is_on_floor():
		ground_y = global_position.y

func _exit_tree() -> void:
	if is_instance_valid(attack_coordinator):
		attack_coordinator.release(self)

func _enter(new_state : State, duration : float = 0.0) -> void:
	if not new_state in [State.ATTACK_WINDUP, State.ATTACK_ACTIVE, State.ATTACK_RECOVER] and is_instance_valid(attack_coordinator):
		attack_coordinator.release(self)
	if new_state == State.ATTACK_WINDUP:
		weapon_hit_victims.clear()
		ground_struck = false
		blade_was_active = false
	if state == State.ATTACK_ACTIVE:
		attack_box.set_deferred("monitoring", false)
	if area_indicator != null:
		area_indicator.visible = new_state in [State.ATTACK_WINDUP, State.ATTACK_ACTIVE]
	state = new_state
	state_timer = duration
	if new_state != State.AIRBORNE:
		hang_left = 0.0
		apex_done = false
		slamming = false
	match new_state:
		State.ATTACK_ACTIVE:
			attack_hit_done = false
			if weapon != null and not self is FoxRanged and not (self is CookieBoss and (self as CookieBoss).radial_skill):
				GameplaySFX.play_at(self, "heavy" if ground_strike else "swish")
			attack_box.set_deferred("monitoring", true)
			_flash(Color(1.0, 0.3, 0.1, 0.55), 0.2)

# ------------------------------------------------------------------ estados
func _process_idle() -> void:
	_set_horizontal(Vector3.ZERO)
	_play(ANIM_IDLE)
	var t := _get_target()
	if t != null and _flat_distance(t) < chase_range:
		_enter(State.CHASE)

func _process_chase(delta : float) -> void:
	var t := _get_target()
	if t == null:
		_enter(State.IDLE)
		return
	var to := _flat_to(t)
	var dist := to.length()
	if dist > lose_range:
		_enter(State.IDLE)
		return
	var dir := to / dist if dist > 0.001 else Vector3.FORWARD
	_face(dir, delta)

	if dist <= attack_range:
		var facing := Vector3(sin(rotation.y), 0.0, cos(rotation.y))
		if attack_cd <= 0.0 and facing.dot(dir) > 0.8 and absf(t.global_position.y - global_position.y) < 1.8 and not t.is_in_group("air_combo"):
			_start_attack()
			if state == State.ATTACK_WINDUP:
				_set_horizontal(Vector3.ZERO)
				return
		if flank_enabled:
			_move_waiting(t, dir, dist)
		else:
			_set_horizontal(Vector3.ZERO)
			_play(ANIM_IDLE)
	else:
		var approach := dir
		if flank_enabled and dist < flank_distance:
			# Aproxima pelos lados/costas, mas converge ao alcance.
			var mesh_root := t.get_node_or_null("MeshRoot") as Node3D
			var facing := mesh_root.global_basis.z if mesh_root != null else t.global_basis.z
			facing.y = 0.0
			var waypoint := t.global_position + facing.normalized().rotated(Vector3.UP, flank_angle) * attack_range * 0.65
			approach = waypoint - global_position
			approach.y = 0.0
			approach = approach.normalized()
		var move_dir := (approach + _separation() * 0.8).normalized()
		_set_horizontal(move_dir * move_speed * speed_mult)
		_play(ANIM_RUN, move_speed * speed_mult / 3.6)

func _move_waiting(_victim: Node3D, inward: Vector3, distance: float) -> void:
	var tangent := Vector3(-inward.z, 0.0, inward.x) * orbit_direction
	# Anel interno preserva elegibilidade na fila do coordenador.
	var radial := inward * clampf((distance - attack_range * 0.82) * 2.5, -1.0, 1.0)
	var move_dir := (tangent * 0.65 + radial + _separation() * 0.5).normalized()
	if obstacle_check_left <= 0.0:
		obstacle_check_left = 0.2
		if test_move(global_transform, move_dir * 0.5):
			orbit_direction *= -1.0
			move_dir = -tangent
	_set_horizontal(move_dir * move_speed * speed_mult * orbit_speed_scale)
	_play(ANIM_RUN, maxf(0.5, move_speed * orbit_speed_scale / 3.6))

func _start_attack() -> void:
	if is_musou_captured():
		return
	if is_instance_valid(attack_coordinator) and not attack_coordinator.request_attack(self):
		attack_cd = randf_range(0.10, 0.18)
		return
	_enter(State.ATTACK_WINDUP, attack_windup)
	if anim != null and anim.has_animation(attack_animation):
		# Estica/encolhe a animacao para ela durar windup + active + recover.
		var total := attack_windup + attack_active + attack_recover
		var length := anim.get_animation(attack_animation).length
		_play(attack_animation, length / total, 0.1, true)
	# Telegrafo: o inimigo vai ficando vermelho durante o windup.
	if flash_tween != null:
		flash_tween.kill()
	flash_mat.albedo_color = Color(1.0, 0.1, 0.05, 0.0)
	flash_tween = create_tween()
	flash_tween.tween_property(flash_mat, "albedo_color:a", 0.45, attack_windup)

func _process_attack_windup(delta : float) -> void:
	_set_horizontal(Vector3.ZERO)
	var t := _get_target()
	if t == null or t.is_in_group("air_combo") or absf(t.global_position.y - global_position.y) > 2.0:
		_enter(State.CHASE)
		return
	_face(_flat_to(t).normalized(), delta * 0.5)
	if state_timer <= 0.0:
		_enter(State.ATTACK_ACTIVE, attack_active)

func _process_attack_active() -> void:
	_set_horizontal(Vector3.ZERO)
	if weapon != null:
		if state_timer <= 0.0: _enter(State.ATTACK_RECOVER, attack_recover)
		return
	if not attack_hit_done and area_attack_radius > 0.0:
		attack_hit_done = true
		_deliver_area_attack()
	elif not attack_hit_done:
		for area in attack_box.get_overlapping_areas():
			if area is CombatHurtBox:
				attack_hit_done = true
				_deliver_hit(area)
				break
	if state_timer <= 0.0:
		_enter(State.ATTACK_RECOVER, attack_recover)

func _process_attack_recover() -> void:
	_set_horizontal(Vector3.ZERO)
	if state_timer <= 0.0:
		attack_cd = attack_cooldown * randf_range(0.8, 1.3)
		_enter(State.CHASE)

func _process_stagger(delta : float) -> void:
	_set_horizontal(knock_velocity)
	knock_velocity = knock_velocity.move_toward(Vector3.ZERO, knockback_friction * delta)
	if state_timer <= 0.0:
		attack_cd = maxf(attack_cd, 0.3)
		_enter(State.CHASE)

func _process_airborne(delta : float) -> void:
	_set_horizontal(knock_velocity)
	knock_velocity = knock_velocity.move_toward(Vector3.ZERO, knockback_friction * 0.25 * delta)
	hang_left = maxf(hang_left - delta, 0.0)
	# No ponto mais alto do lancamento ele "congela" um instante (da tempo do player seguir o combo).
	if not apex_done and not slamming and velocity.y <= 0.0:
		apex_done = true
		hang_left = maxf(hang_left, apex_hang_time)
	# velocity.y <= 0 evita "pousar" no mesmo frame em que foi lancado.
	if velocity.y <= 0.0 and is_on_floor():
		if slamming:
			_slam_impact()
			return
		knock_velocity = Vector3.ZERO
		var rest := knockdown_time if knocked_down else 0.35
		knocked_down = false
		_enter(State.STAGGER, rest)
		_play(ANIM_HIT, 1.0, 0.05, true)

func _process_dead(delta : float) -> void:
	death_animation_left = maxf(death_animation_left - delta, 0.0)
	if death_animation_left <= 0.0 and is_on_floor():
		if weapon != null and not weapon_laid_down: _lay_weapon_on_ground()
		corpse_left -= delta
		if corpse_left <= 0.0 and not corpse_started:
			corpse_started = true
			_cleanup_later()
	_set_horizontal(knock_velocity)
	knock_velocity = knock_velocity.move_toward(Vector3.ZERO, knockback_friction * delta)

# ------------------------------------------------------------------ dano
func _deliver_hit(hurt : CombatHurtBox) -> void:
	var hit := HitData.new()
	hit.attacker = self
	hit.damage = attack_damage
	hit.knockback = attack_knockback
	var flat := hurt.global_position - global_position
	flat.y = 0.0
	hit.direction = flat.normalized() if flat.length_squared() > 0.0001 else Vector3.FORWARD
	hurt.receive_hit(hit)

func incoming_damage(hit: HitData) -> float:
	return hit.damage

func _on_hit_received(hit : HitData) -> void:
	if state == State.DEAD:
		return
	last_attacker = hit.attacker
	var hp_before := health.current_health
	var damage := incoming_damage(hit)
	health.take_damage(damage)
	if is_instance_valid(last_attacker) and last_attacker is Player:
		(last_attacker as Player).damage_dealt += hp_before - health.current_health
	if health.current_health < hp_before:
		if hit.grants_musou: GameplaySFX.play_at(self, "hit")
		CombatVFX.get_manager(get_tree()).blood_hit(self, global_position + Vector3.UP * bar_height * .48, hit.direction, hit.is_heavy)
	if hit.show_damage_popup:
		DamagePopup.spawn(get_tree(), global_position + Vector3(0.0, 2.2, 0.0), str(int(damage)))
	_flash(Color(1.0, 1.0, 1.0, 0.9), 0.15)
	_update_health_bar()

	if health.is_dead:
		_die(hit)
		return

	# O proprio pesado que zera a barra pode lancar.
	_apply_posture_hit(hit)
	if damage > 0: _recoil(.08 if has_posture_armor() else .29)
	if has_posture_armor() or (state == State.AIRBORNE and not hit.affects_air_reaction):
		return
	knock_velocity = hit.direction * hit.knockback * knockback_scale
	if hit.slam and state == State.AIRBORNE:
		_start_slam(hit)
	elif hit.knockup > 0.0:
		# LAUNCHER: joga pro alto
		velocity.y = hit.knockup
		_enter(State.AIRBORNE)
		apex_done = false
		hang_left = 0.0
		_play(ANIM_AIR, 1.0, 0.05, true)
	elif state == State.AIRBORNE:
		# Ja esta no ar: o golpe segura ele la em cima (juggle) e quase nao empurra para os lados
		knock_velocity = hit.direction * hit.knockback * air_knockback_scale
		velocity.y = 0.0
		impact_hold_left = .12
		apex_done = true
		hang_left = maxf(hang_left, juggle_hang_time)
		_play(ANIM_AIR, 1.0, 0.05, true)
	else:
		# STAGGER: interrompe qualquer ataque e trava por stagger_duration
		_enter(State.STAGGER, hit.stagger_duration * stagger_scale)
		var hit_len := anim.get_animation(ANIM_HIT).length if anim != null and anim.has_animation(ANIM_HIT) else 0.33
		_play(ANIM_HIT, hit_len / maxf(hit.stagger_duration, 0.2), 0.03, true)

## Pode ser alvo do follow-up / combo aereo? (esta no ar e nao esta sendo derrubado)
func is_juggleable() -> bool:
	return state == State.AIRBORNE and not slamming

## Mantem o inimigo suspenso por 'seconds' (chamado pelo AirComboController).
func hold_in_air(seconds : float) -> void:
	if state != State.AIRBORNE or slamming:
		return
	apex_done = true
	hang_left = maxf(hang_left, seconds)

## Deixa o inimigo cair normalmente.
func release_hang() -> void:
	impact_hold_left = 0.0
	hang_left = 0.0

## Chamado pelo GuardController quando o player faz um PERFECT GUARD: interrompe o ataque e atordoa.
func on_parried(duration : float) -> void:
	if state == State.DEAD:
		return
	_flash(Color(0.5, 0.85, 1.0, 0.85), 0.35)
	DamagePopup.spawn(get_tree(), global_position + Vector3(0.0, 2.2, 0.0), "PARRY", Color(0.55, 0.85, 1.0), 0.9)
	var t := _get_target()
	if t != null:
		var away := global_position - t.global_position
		away.y = 0.0
		knock_velocity = away.normalized() * 3.0
	_enter(State.STAGGER, duration)
	var hit_len := anim.get_animation(ANIM_HIT).length if anim != null and anim.has_animation(ANIM_HIT) else 0.33
	_play(ANIM_HIT, hit_len / maxf(duration, 0.2), 0.03, true)

## SLAM: o golpe finaliza o combo aereo e joga o inimigo para o chao.
func _start_slam(hit : HitData) -> void:
	slamming = true
	hang_left = 0.0
	slam_impact_damage = hit.damage * 0.6
	velocity.y = -slam_speed
	knock_velocity = hit.direction * 1.0
	_play(ANIM_AIR, 1.0, 0.03, true)

func _slam_impact() -> void:
	slamming = false
	knocked_down = true
	_spawn_shockwave()
	CombatVFX.get_manager(get_tree()).ground_impact(global_position, slam_shockwave_radius * .65)
	GameplaySFX.play_at(self, "concrete")
	_shockwave_damage_neighbors()
	DamagePopup.spawn(get_tree(), global_position + Vector3(0.0, 2.2, 0.0), str(int(slam_impact_damage)), Color(1.0, 0.55, 0.2), 1.2)
	var before_impact := health.current_health
	health.take_damage(slam_impact_damage)
	if is_instance_valid(last_attacker) and last_attacker is Player:
		(last_attacker as Player).damage_dealt += before_impact - health.current_health
	_flash(Color(1.0, 0.7, 0.3, 0.9), 0.25)
	_update_health_bar()
	if health.is_dead:
		var h := HitData.new()
		h.direction = Vector3.ZERO
		h.knockback = 0.0
		_die(h)
		return
	velocity.y = slam_bounce   # quica uma vez e depois fica caido (knockdown_time)
	apex_done = true
	hang_left = 0.0
	knock_velocity = Vector3.ZERO

## A onda de choque do impacto joga os vizinhos pro alto (crowd control estilo musou).
func _shockwave_damage_neighbors() -> void:
	for other in get_tree().get_nodes_in_group("enemies"):
		var e := other as Enemy
		if e == null or e == self or e.state == State.DEAD:
			continue
		var off := e.global_position - global_position
		off.y = 0.0
		if absf(e.global_position.y - global_position.y) > 2.5 or off.length_squared() > slam_shockwave_radius * slam_shockwave_radius:
			continue
		var h := HitData.new()
		h.attacker = last_attacker if is_instance_valid(last_attacker) else self
		h.damage = slam_shockwave_damage
		if h.attacker is Player:
			h.damage *= h.attacker.outgoing_damage_multiplier()
		h.knockback = 5.0
		h.knockup = 5.0
		h.stagger_duration = 0.7
		h.direction = off.normalized() if off.length_squared() > 0.0001 else Vector3.FORWARD
		e.hurt_box.receive_hit(h)

func _spawn_shockwave() -> void:
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.85
	torus.outer_radius = 1.0
	ring.mesh = torus
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.85, 0.5, 0.8)
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var parent : Node = get_tree().current_scene if get_tree().current_scene != null else get_tree().root
	parent.add_child(ring)
	ring.global_position = Vector3(global_position.x, ground_y + 0.08, global_position.z)
	var tw := ring.create_tween()
	tw.set_parallel(true)
	tw.tween_property(ring, "scale", Vector3(slam_shockwave_radius, 1.0, slam_shockwave_radius), 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.3)
	tw.chain().tween_callback(ring.queue_free)

func _die(hit : HitData) -> void:
	if state == State.DEAD:
		return
	end_musou_capture()
	hurt_box.can_receive_hits = false
	_enter(State.DEAD)
	remove_from_group("enemies")
	collision_layer = 0   # ninguem mais colide com o corpo, mas ele ainda colide com o chao (mask)
	hurt_box.set_deferred("monitorable", false)
	knock_velocity = hit.direction * hit.knockback * 0.7
	_play(ANIM_DEATH, 1.0, 0.05, true)
	death_animation_left = anim.get_animation(ANIM_DEATH).length if anim != null and anim.has_animation(ANIM_DEATH) else 0.0
	corpse_left = corpse_time
	if bar_mesh != null:
		bar_mesh.hide()
	if posture_bar != null:
		posture_bar.hide()
	died.emit(self)

func _cleanup_later() -> void:
	if not is_inside_tree():
		return
	set_physics_process(false)
	collision_mask = 0
	var tw := create_tween()
	tw.tween_property(self, "position:y", position.y - 1.5, 1.2)
	tw.tween_callback(queue_free)

# ------------------------------------------------------------------ helpers
func _get_target() -> Node3D:
	if is_instance_valid(target) and target.is_in_group("player"):
		return target
	target = get_tree().get_first_node_in_group("player") as Node3D
	return target

func _flat_to(t : Node3D) -> Vector3:
	var to := t.global_position - global_position
	to.y = 0.0
	return to

func _flat_distance(t : Node3D) -> float:
	return _flat_to(t).length()

func _set_horizontal(v : Vector3) -> void:
	velocity.x = v.x
	velocity.z = v.z

func _face(dir : Vector3, delta : float) -> void:
	if dir.length_squared() < 0.0001:
		return
	# O modelo olha para +Z, entao yaw = atan2(x, z) (mesma convencao do MovementController do player).
	rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), clampf(turn_speed * delta, 0.0, 1.0))

func _separation() -> Vector3:
	if separation_left > 0.0:
		return separation_cached
	separation_left = 0.12
	if is_instance_valid(crowd_director):
		separation_cached = crowd_director.get_separation(self)
		return separation_cached
	# Fallback para cenas de teste sem WaveDirector, tambem limitado a ~8 Hz.
	var push := Vector3.ZERO
	for other in get_tree().get_nodes_in_group("enemies"):
		if other == self:
			continue
		var off : Vector3 = global_position - other.global_position
		off.y = 0.0
		var d := off.length()
		if d > 0.001 and d < 1.4:
			push += off / d * (1.4 - d)
	separation_cached = push
	return push

func _play(anim_name : StringName, speed : float = 1.0, blend : float = 0.15, restart : bool = false) -> void:
	if anim == null or not anim.has_animation(anim_name):
		return
	if restart or anim.current_animation != String(anim_name):
		anim.play(anim_name, blend)
	anim.speed_scale = speed

# ------------------------------------------------------------------ visual
func _setup_visuals() -> void:
	var mat := preload("res://TesteRefatorado/Visuals/toon_balanced.tres").duplicate() as ShaderMaterial
	mat.set_shader_parameter("base_color", tint)

	# Overlay usado para o flash branco (acertou) e para o telegrafo vermelho (vai atacar).
	flash_mat = StandardMaterial3D.new()
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash_mat.albedo_color = Color(1, 1, 1, 0)

	for m in model.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if not preserve_textures: mi.material_override = mat
		mi.material_overlay = flash_mat

func _flash(color : Color, duration : float) -> void:
	if flash_mat == null:
		return
	if flash_tween != null:
		flash_tween.kill()
	flash_mat.albedo_color = color
	flash_tween = create_tween()
	flash_tween.tween_property(flash_mat, "albedo_color:a", 0.0, duration)

func _build_health_bar() -> void:
	bar_mat = ShaderMaterial.new()
	bar_mat.shader = HEALTH_BAR_SHADER
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 0.09)
	bar_mesh = MeshInstance3D.new()
	bar_mesh.mesh = quad
	bar_mesh.material_override = bar_mat
	bar_mesh.position = Vector3(0.0, bar_height, 0.0)
	bar_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bar_mesh)
	bar_mesh.hide()   # so aparece depois do primeiro dano

func _update_health_bar() -> void:
	if bar_mesh == null:
		return
	bar_mat.set_shader_parameter("ratio", health.get_ratio())
	bar_mesh.visible = true

func _apply_profile() -> void:
	if profile == null:
		return
	for property in ["max_health", "move_speed", "attack_range", "attack_damage", "attack_knockback", "attack_windup", "attack_active", "attack_recover", "attack_cooldown", "tint", "area_attack_radius", "stagger_scale", "knockback_scale", "posture_max", "posture_regen_delay", "posture_regen_rate", "posture_break_duration"]:
		set(property, profile.get(property))

func _build_area_indicator() -> void:
	if area_attack_radius <= 0.0:
		return
	area_indicator = MeshInstance3D.new()
	var ring := TorusMesh.new()
	ring.inner_radius = area_attack_radius - 0.08
	ring.outer_radius = area_attack_radius
	ring.rings = 24
	ring.ring_segments = 8
	area_indicator.mesh = ring
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(1.0, 0.2, 0.06)
	area_indicator.material_override = material
	area_indicator.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	area_indicator.position.y = 0.06
	if ground_strike: area_indicator.position.z = 1.8
	area_indicator.scale.y = 0.15
	add_child(area_indicator)
	area_indicator.hide()

func _deliver_area_attack() -> void:
	var victim := _get_target()
	if victim == null or absf(victim.global_position.y - global_position.y) > 1.8:
		return
	if _flat_to(victim).length_squared() > area_attack_radius * area_attack_radius:
		return
	var hurt := victim.get_node_or_null("HurtBox") as CombatHurtBox
	if hurt != null:
		_deliver_hit(hurt)

# Postura intacta bloqueia reacoes, nunca dano de vida. Parry continua interrompendo.
func has_posture_armor() -> bool:
	return posture_max > 0.0 and posture > 0.0 and posture_break_left <= 0.0

func _apply_posture_hit(hit: HitData) -> void:
	if not has_posture_armor() or not hit.is_heavy or hit.posture_damage <= 0.0:
		return
	posture_regen_left = posture_regen_delay
	posture = maxf(0.0, posture - hit.posture_damage)
	if posture <= 0.0:
		posture_break_left = maxf(posture_break_duration, 0.1)
		posture_broken.emit()
		DamagePopup.spawn(get_tree(), global_position + Vector3(0, 2.7, 0), "POSTURA QUEBRADA", Color(1, 0.8, 0.25), 1.0)
		_enter(State.STAGGER, 0.65)
	_update_posture_bar()

func _tick_posture(delta: float) -> void:
	if posture_max <= 0.0 or is_dead():
		return
	posture_regen_left = maxf(0.0, posture_regen_left - delta)
	if posture <= 0.0:
		posture_break_left = maxf(0.0, posture_break_left - delta)
		# Nunca restaura armadura no meio de uma animacao aerea/slam.
		if posture_break_left <= 0.0 and state != State.AIRBORNE and is_on_floor():
			posture = posture_max
	elif posture_regen_left <= 0.0:
		posture = minf(posture_max, posture + posture_regen_rate * delta)
	_update_posture_bar()

func _build_posture_bar() -> void:
	if posture_max <= 0.0:
		return
	posture_mat = ShaderMaterial.new()
	posture_mat.shader = HEALTH_BAR_SHADER
	posture_mat.set_shader_parameter("fg_color", Color(1, 0.76, 0.18))
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 0.06)
	posture_bar = MeshInstance3D.new()
	posture_bar.mesh = quad
	posture_bar.material_override = posture_mat
	posture_bar.position = Vector3(0, 2.18, 0)
	posture_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(posture_bar)

func _update_posture_bar() -> void:
	if posture_mat == null:
		return
	posture_mat.set_shader_parameter("ratio", posture / maxf(posture_max, 0.01))
	posture_mat.set_shader_parameter("bg_color", Color(0.2, 0.65, 0.9, 0.9) if posture <= 0.0 else Color(0.04, 0.04, 0.04, 0.85))

func _setup_weapon() -> void:
	if weapon_scene == null: return
	var sk := model.find_child("Skeleton3D", true, false) as Skeleton3D
	if sk == null or sk.find_bone("mixamorig_RightHand") < 0:
		push_error("Arma sem osso mixamorig_RightHand: " + name)
		return
	var socket := BoneAttachment3D.new()
	socket.name = "WeaponSocket"; socket.bone_name = "mixamorig_RightHand"; sk.add_child(socket)
	weapon = weapon_scene.instantiate() as Node3D; socket.add_child(weapon)
	weapon.rotation_degrees = weapon_rotation_degrees; weapon.position = Vector3(0,.045,0)
	weapon_shape = BoxShape3D.new(); weapon_shape.size = blade_size
	(attack_box.get_node("CollisionShape3D") as CollisionShape3D).disabled = true
	var area := Area3D.new(); area.name = "WeaponHitBox"; area.collision_layer = 0; area.collision_mask = 0; area.monitoring = false
	weapon.add_child(area)
	var shape := CollisionShape3D.new(); shape.name = "BladeCollision"; shape.shape = weapon_shape; shape.position = blade_center; area.add_child(shape)

func _sample_weapon_hits() -> void:
	var current := weapon.global_transform * Transform3D(Basis.IDENTITY, blade_center)
	if state != State.ATTACK_ACTIVE:
		previous_blade_transform = current; blade_was_active = false
		return
	if not blade_was_active: previous_blade_transform = current
	blade_was_active = true
	var travel := previous_blade_transform.origin.distance_to(current.origin)
	var angle := previous_blade_transform.basis.get_rotation_quaternion().angle_to(current.basis.get_rotation_quaternion())
	var steps := clampi(int(ceil((travel + angle * blade_size.y)/.12)),1,24)
	for i in range(steps+1):
		if state != State.ATTACK_ACTIVE: break
		var query := PhysicsShapeQueryParameters3D.new(); query.shape = weapon_shape
		query.transform = previous_blade_transform.interpolate_with(current,float(i)/steps)
		query.collision_mask = HitData.LAYER_PLAYER_HURT; query.collide_with_areas = true; query.collide_with_bodies = false
		for result in get_world_3d().direct_space_state.intersect_shape(query,8):
			var hurt := result.collider as CombatHurtBox
			if hurt == null or weapon_hit_victims.has(hurt.get_instance_id()): continue
			if not get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(global_position+Vector3.UP,hurt.global_position+Vector3.UP,1)).is_empty(): continue
			weapon_hit_victims[hurt.get_instance_id()] = true; _deliver_hit(hurt)
	previous_blade_transform = current
	if ground_strike and not ground_struck and state == State.ATTACK_ACTIVE:
		var tip := weapon.to_global(blade_tip); var floor_hit := CombatVFX.floor_at(self,tip)
		if not floor_hit.is_empty() and tip.y <= float(floor_hit.position.y)+.22:
			ground_struck = true
			var impact: Vector3 = floor_hit.position
			CombatVFX.get_manager(get_tree()).ground_impact(impact,area_attack_radius)
			GameplaySFX.play_at(self, "concrete")
			var victim := _get_target()
			if victim != null and absf(victim.global_position.y-impact.y)<1.8:
				var hurt := victim.get_node_or_null("HurtBox") as CombatHurtBox
				var off := victim.global_position-impact; off.y = 0
				if hurt != null and off.length()<=area_attack_radius and not weapon_hit_victims.has(hurt.get_instance_id()):
					if get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(impact+Vector3.UP*.2,victim.global_position+Vector3.UP,1)).is_empty():
						weapon_hit_victims[hurt.get_instance_id()] = true; _deliver_hit(hurt)

func _lay_weapon_on_ground() -> void:
	weapon_laid_down = true
	var floor_hit := CombatVFX.floor_at(self,weapon.global_position)
	if floor_hit.is_empty(): return
	var along := weapon.global_basis.y; along.y = 0
	if along.length_squared()<.01: along = global_basis.z
	along = along.normalized(); weapon.reparent(self,true)
	weapon.global_basis = Basis(along.cross(Vector3.UP).normalized(),along,Vector3.UP)
	weapon.global_position = floor_hit.position + Vector3.UP*.10
