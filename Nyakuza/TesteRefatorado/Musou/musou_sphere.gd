extends Node3D
class_name MusouSphere
## Um campo fixo. Dano usa pulsos de fisica, nao a animacao visual.
signal hit_landed(hit: HitData, hurt: CombatHurtBox)
var caster: Player
var radius: float = 3.2
var duration: float = 4.0
var tick_interval: float = 0.25
var damage_per_tick: float = 8.0
var pull_speed: float = 7.0
var slot_spacing: float = 1.05
var capture_interval: float = 0.1
var capture_left: float = 0.0
var slots: Array[Vector3] = []
var captured: Dictionary = {}
var age: float = 0.0
var next_tick: float = 0.0
var pulse_count: int = 0
var strokes: Array[MeshInstance3D] = []
var beat := 0.0
func _ready() -> void:
	add_to_group("musou_fields")
	radius = maxf(radius, 0.1)
	duration = maxf(duration, 0.1)
	tick_interval = maxf(tick_interval, 0.05)
	_build_slots()
	_build_visuals()
func _physics_process(delta: float) -> void:
	if not is_instance_valid(caster) or not caster.is_physics_processing():
		_release_all()
		queue_free()
		return
	capture_left -= delta
	if capture_left <= 0.0:
		capture_left = maxf(capture_interval, 0.05)
		_update_capture()
	for record in captured.values():
		var enemy := record.ref.get_ref() as Enemy
		if is_instance_valid(enemy):
			enemy.set_musou_capture(self, global_position + slots[record.slot], pull_speed)
	age = minf(age + delta, duration)
	while next_tick < age and next_tick < duration:
		_pulse()
		next_tick += tick_interval
	if age >= duration:
		_release_all()
		queue_free()
func _process(_delta: float) -> void:
	var ending := clampf(1.0 - (duration - age) / 0.22, 0.0, 1.0)
	for i in strokes.size():
		var phase := 0.0
		if i < 3:
			phase = fposmod(maxf(age - 0.06 * (i + 1), 0.0) * (1.7 + i * 0.23), 1.0)
		elif i < 7:
			phase = fposmod(age * 1.5 + (i - 3) * 0.25, 1.0)
		elif i == 7:
			phase = clampf((age - beat) / minf(tick_interval, 0.19), 0.0, 1.0)
		else:
			phase = ending
		strokes[i].visible = ending == 0.0 if i < 8 else ending > 0.0
		(strokes[i].material_override as ShaderMaterial).set_shader_parameter("phase", phase)

func _pulse() -> void:
	pulse_count += 1
	beat = age
	strokes[7].rotation.z = 0.52 if pulse_count % 2 else -0.68
	strokes[7].rotation.y = (pulse_count - 1) * 1.23
	# Uma consulta ao grupo por pulso (4 Hz), sem referencias persistentes a mortos.
	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Enemy
		if enemy == null or enemy.is_dead() or not enemy.hurt_box.can_receive_hits:
			continue
		var center := enemy.global_position + Vector3.UP
		if center.distance_squared_to(global_position) > radius * radius:
			continue
		var ray := PhysicsRayQueryParameters3D.create(global_position, center, 1)
		if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			continue
		var hit := HitData.new()
		hit.attacker = caster
		hit.damage = damage_per_tick
		hit.knockback = 0.0
		hit.affects_air_reaction = false
		hit.stagger_duration = 0.12
		hit.show_damage_popup = pulse_count % 4 == 1
		# Nao quebra postura nem gera carga; nao muda launcher/slam.
		hit.direction = (center - global_position).normalized()
		enemy.hurt_box.receive_hit(hit)
		hit_landed.emit(hit, enemy.hurt_box)
func _build_visuals() -> void:
	# Fixed ribbons: their UVs draw the brush from root to tip.
	for i in 10:
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		for j in 40:
			for corner in [0, 1, 2, 2, 1, 3]:
				var u := (j + (1 if corner >= 2 else 0)) / 40.0
				var v := float(corner % 2)
				var pos: Vector3
				if i < 3:
					var angle := u * (3.5 + i * 0.42)
					pos = Vector3(cos(angle), (v - 0.5) * 0.10, sin(angle)) * radius
				elif i < 7:
					var angle := u * 1.15
					var r := radius * (1.0 - u * 0.93)
					pos = Vector3(cos(angle) * r, -0.75 + u * 0.32 + (v - 0.5) * 0.085, sin(angle) * r)
				else:
					pos = Vector3((u * 2.0 - 1.0) * radius, (v - 0.5) * radius * 0.12, 0)
				surface.set_uv(Vector2(u, v))
				surface.add_vertex(pos)
		var stroke := MeshInstance3D.new()
		stroke.mesh = surface.commit()
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://TesteRefatorado/Musou/cutting_sphere.gdshader")
		mat.set_shader_parameter("power", 0.55 if i in range(3, 7) else 1.0)
		stroke.material_override = mat
		stroke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if i < 3:
			stroke.rotation = Vector3(0.45 + i * 0.73, i * 2.1, 0.32)
		elif i < 7:
			stroke.rotation.y = (i - 3) * PI / 2.0
		elif i >= 8:
			stroke.rotation.z = 0.65 if i == 8 else -0.65
			stroke.visible = false
		add_child(stroke)
		strokes.append(stroke)

func _build_slots() -> void:
	slot_spacing = maxf(slot_spacing, 0.95)
	var usable := maxf(radius - 0.5, 0.0)
	var limit := int(ceil(usable / slot_spacing)) + 1
	for row in range(-limit, limit + 1):
		for col in range(-limit, limit + 1):
			var point := Vector3((float(col) + float(row) * 0.5) * slot_spacing, 0.0, float(row) * slot_spacing * 0.8660254)
			if point.length() <= usable:
				slots.append(point)
	slots.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.length_squared() < b.length_squared())

func _visible_target(enemy: Enemy, margin: float = 0.0) -> bool:
	var center := enemy.global_position + Vector3.UP
	if center.distance_squared_to(global_position) > pow(radius + margin, 2.0):
		return false
	var ray := PhysicsRayQueryParameters3D.create(global_position, center, 1)
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func _update_capture() -> void:
	for id in captured.keys():
		var enemy := captured[id].ref.get_ref() as Enemy
		if not is_instance_valid(enemy) or enemy.is_dead() or not _visible_target(enemy, 0.2):
			if is_instance_valid(enemy):
				enemy.end_musou_capture(self)
			captured.erase(id)
	var occupied: Dictionary = {}
	for record in captured.values():
		occupied[record.slot] = true
	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Enemy
		if enemy == null or enemy.is_dead() or captured.has(enemy.get_instance_id()) or not _visible_target(enemy):
			continue
		var best: int = -1
		var score: float = INF
		for i in slots.size():
			if occupied.has(i):
				continue
			var destination := global_position + slots[i]
			var ray := PhysicsRayQueryParameters3D.create(global_position, destination, 1)
			if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
				continue
			var cost := slots[i].length_squared() * 0.2 + destination.distance_squared_to(enemy.global_position + Vector3.UP)
			if cost < score:
				score = cost
				best = i
		if best >= 0 and enemy.set_musou_capture(self, global_position + slots[best], pull_speed):
			captured[enemy.get_instance_id()] = {"ref": weakref(enemy), "slot": best}
			occupied[best] = true

func _release_all() -> void:
	for record in captured.values():
		var enemy := record.ref.get_ref() as Enemy
		if is_instance_valid(enemy):
			enemy.end_musou_capture(self)
	captured.clear()

func _exit_tree() -> void:
	_release_all()
