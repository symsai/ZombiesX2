class_name Player
extends CharacterBody3D
## First-person player with the SPAS-12 shotgun: pump action, shell-by-shell reload, flashlight.

signal died

const SHOTGUN_SCENE := preload("res://assets/models/shotgun.glb")

const WALK := 4.4
const SPRINT := 6.6
const JUMP_V := 5.2
const GRAV := 16.0
const BASE_SENS := 0.0042

const GUN_NAME := "SPAS-12 SHOTGUN"
const MAG := 8
const START_RESERVE := 24
const MAX_RESERVE := 64
const PELLETS := 9
const PELLET_DMG := 14.0
const HEAD_MULT := 2.0
const SPREAD := 0.052
const RANGE := 48.0
const PUMP_AT := 0.26
const PUMP_END := 0.82
const SHELL_TIME := 0.5
const FLASH_ENERGY := 7.5

var hud: Hud
var main: Node
var audio: Dictionary = {}
var cam: Camera3D
var head: Node3D
var hand: Node3D
var gun: Node3D
var muzzle: Node3D
var light_rig: Node3D
var flashlight: SpotLight3D
var aura: OmniLight3D
var muzzle_light: OmniLight3D
var muzzle_flash: MeshInstance3D

var hp := 100.0
var max_hp := 100.0
var alive := true
var yaw := 0.0
var pitch := 0.0
var sens_mult := 1.0
var flash_on := true
var flash_mult := 1.0

var mag := MAG
var reserve := START_RESERVE
var state := "idle"            # idle | cycle | reload
var st_t := 0.0
var shell_t := 0.0
var pump_played := false
var buffer_t := 0.0

var recoil := 0.0
var cam_kick := 0.0
var fov_kick := 0.0
var reload_w := 0.0
var sprint_w := 0.0
var wall_w := 0.0
var roll := 0.0
var bob_t := 0.0
var step_t := 0.0
var flash_t := 0.0
var heart_t := 0.0
var _sway := Vector2.ZERO
var _pool: Array[AudioStreamPlayer] = []
var _pool_i := 0
var shake := 0.0


func setup(p_hud: Hud, p_main: Node, p_audio: Dictionary) -> void:
	hud = p_hud
	main = p_main
	audio = p_audio
	collision_layer = 4
	collision_mask = 1 | 2
	floor_snap_length = 0.5
	floor_max_angle = deg_to_rad(50.0)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.36
	cap.height = 1.75
	cs.shape = cap
	cs.position.y = 0.875
	add_child(cs)

	head = Node3D.new()
	head.position.y = 1.58
	add_child(head)
	cam = Camera3D.new()
	cam.fov = 76.0
	cam.near = 0.04
	cam.far = 90.0
	head.add_child(cam)
	cam.current = true

	# Flashlight lives on its own rig that lags a little behind the camera, like a hand-held torch.
	light_rig = Node3D.new()
	light_rig.top_level = true
	add_child(light_rig)
	flashlight = SpotLight3D.new()
	flashlight.spot_range = 36.0
	flashlight.spot_angle = 31.0
	flashlight.spot_angle_attenuation = 0.55
	flashlight.spot_attenuation = 0.8
	flashlight.light_energy = FLASH_ENERGY
	flashlight.light_color = Color(1.0, 0.95, 0.82)
	flashlight.shadow_bias = 0.05
	light_rig.add_child(flashlight)

	aura = OmniLight3D.new()
	aura.omni_range = 5.0
	aura.light_energy = 0.16
	aura.light_color = Color(0.55, 0.62, 0.9)
	aura.omni_attenuation = 1.4
	head.add_child(aura)

	hand = Node3D.new()
	hand.position = Vector3(0.24, -0.25, -0.46)
	cam.add_child(hand)
	_build_gun()

	for i in 8:
		var ap := AudioStreamPlayer.new()
		add_child(ap)
		_pool.append(ap)
	mag = MAG
	reserve = START_RESERVE


func _build_gun() -> void:
	gun = Node3D.new()
	hand.add_child(gun)
	var model: Node3D = SHOTGUN_SCENE.instantiate()
	gun.add_child(model)
	var box := _model_aabb(model)
	var length := maxf(box.size.x, maxf(box.size.y, box.size.z))
	var sc := 0.82 / length
	model.scale = Vector3.ONE * sc
	model.rotation.y = -PI / 2.0                   # the model's barrel points along -X; turn it to -Z
	var c := box.get_center() * sc
	model.position = -(Basis(Vector3.UP, -PI / 2.0) * c) + Vector3(0, 0.0, -0.18)
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	muzzle = Node3D.new()
	muzzle.position = Vector3(0, 0.04, -0.62)
	gun.add_child(muzzle)

	muzzle_flash = MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.42, 0.42)
	muzzle_flash.mesh = qm
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fm.albedo_texture = _flash_texture()
	fm.albedo_color = Color(1.0, 0.8, 0.45, 1.0)
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fm.no_depth_test = true
	muzzle_flash.material_override = fm
	muzzle_flash.visible = false
	muzzle_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	muzzle_flash.position = muzzle.position + Vector3(0, 0, -0.08)
	gun.add_child(muzzle_flash)

	muzzle_light = OmniLight3D.new()
	muzzle_light.light_color = Color(1.0, 0.68, 0.3)
	muzzle_light.omni_range = 12.0
	muzzle_light.light_energy = 0.0
	muzzle_light.position = muzzle.position + Vector3(0, 0.05, -0.4)
	gun.add_child(muzzle_light)


func _flash_texture() -> ImageTexture:
	var s := 64
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var ctr := Vector2(s, s) * 0.5
	for y in s:
		for x in s:
			var p := Vector2(x, y) - ctr
			var d := p.length() / (s * 0.5)
			var ang := atan2(p.y, p.x)
			var star := 0.55 + 0.45 * absf(cos(ang * 3.0))
			var a := clampf(1.0 - d / star, 0.0, 1.0)
			a = a * a * (3.0 - 2.0 * a)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)


func _model_aabb(root: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var t := Transform3D.IDENTITY
		var n: Node = m
		while n != null and n != root:
			t = (n as Node3D).transform * t
			n = n.get_parent()
		var b := t * m.get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out


# ------------------------------------------------------------------ helpers

func _snd(key: String, db := 0.0, pitch := 1.0) -> void:
	var st: AudioStream = audio.get(key)
	if st == null or _pool.is_empty():
		return
	var ap: AudioStreamPlayer = null
	for p in _pool:
		if not p.playing:
			ap = p
			break
	if ap == null:
		ap = _pool[_pool_i]
		_pool_i = (_pool_i + 1) % _pool.size()
	ap.stream = st
	ap.volume_db = db
	ap.pitch_scale = pitch
	ap.play()


func heal(amount: float) -> void:
	hp = minf(max_hp, hp + amount)
	_snd("pickup", -5.0)


func add_ammo(n: int) -> void:
	reserve = mini(reserve + n, MAX_RESERVE)
	_snd("pickup", -5.0, 0.8)


func is_reloading() -> bool:
	return state == "reload"


func take_damage(amount: float, from: Vector3) -> void:
	if not alive:
		return
	hp -= amount
	var rel := global_transform.basis.inverse() * (from - global_position)
	hud.flash_damage(clampf(amount / 28.0, 0.4, 1.0), atan2(rel.x, -rel.z))
	_snd("hit_p", -1.0, randf_range(0.92, 1.08))
	_snd("hurt_p", -3.0, randf_range(0.92, 1.1))
	cam_kick += 0.07
	shake = 0.35
	if state == "reload":
		state = "idle"
	if hp <= 0.0:
		hp = 0.0
		alive = false
		_snd("lose", 0.0)
		died.emit()


# ------------------------------------------------------------------ weapon

func _start_reload() -> void:
	if state != "idle" or mag >= MAG or reserve <= 0:
		return
	state = "reload"
	shell_t = 0.0


func _try_fire() -> void:
	if state == "cycle":
		return
	if state == "reload":
		if mag > 0:
			state = "idle"          # fire interrupts a reload as long as a shell is loaded
		else:
			return
	if mag <= 0:
		_snd("dry", -2.0)
		_start_reload()
		return
	_fire()


func _fire() -> void:
	mag -= 1
	state = "cycle"
	st_t = 0.0
	pump_played = false
	_snd("shot", 0.0, randf_range(0.97, 1.03))
	recoil = 1.0
	cam_kick += deg_to_rad(6.5)
	yaw += randf_range(-0.012, 0.012)
	fov_kick = 1.0
	shake = maxf(shake, 0.25)
	hud.crosshair_gap = 30.0
	flash_t = 0.06
	muzzle_flash.visible = true
	muzzle_flash.rotation.z = randf() * TAU
	muzzle_flash.scale = Vector3.ONE * randf_range(0.8, 1.25)
	muzzle_light.light_energy = 5.0
	var space := get_world_3d().direct_space_state
	var b := cam.global_transform.basis
	var from := cam.global_position
	var hits: Array = []
	for i in PELLETS:
		var sp := SPREAD * (0.45 if i < 3 else 1.0)
		var ang := randf() * TAU
		var rad := sp * sqrt(randf())
		var d := (-b.z + b.x * cos(ang) * rad + b.y * sin(ang) * rad).normalized()
		var q := PhysicsRayQueryParameters3D.create(from, from + d * RANGE, 3)
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			hit["dir"] = d
			hit["dist"] = from.distance_to(hit["position"])
			hits.append(hit)
	main.on_shot(hits)


# ------------------------------------------------------------------ per frame

func _physics_process(delta: float) -> void:
	if not alive:
		return
	# --- look
	var look := hud.take_look()
	var sens := BASE_SENS * sens_mult
	yaw -= look.x * sens
	pitch = clampf(pitch - look.y * sens, deg_to_rad(-85.0), deg_to_rad(85.0))
	cam_kick = lerpf(cam_kick, 0.0, clampf(delta * 8.0, 0.0, 1.0))
	rotation.y = yaw
	var sh := Vector2.ZERO
	shake = maxf(0.0, shake - delta * 2.2)
	if shake > 0.0:
		sh = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * shake * 0.012
	head.rotation.x = clampf(pitch + cam_kick + sh.y, deg_to_rad(-88.0), deg_to_rad(88.0))
	head.rotation.z = sh.x

	# --- move
	var mv := hud.move_vec
	var sprint := mv.length() > 0.92
	var dir := (transform.basis * Vector3(mv.x, 0.0, mv.y)).normalized() * minf(mv.length(), 1.0)
	var spd := SPRINT if sprint else WALK
	var tv := dir * spd
	var accel := 14.0 if is_on_floor() else 4.0
	velocity.x = move_toward(velocity.x, tv.x, accel * delta * 3.0)
	velocity.z = move_toward(velocity.z, tv.z, accel * delta * 3.0)
	if is_on_floor():
		velocity.y = -0.5
		if hud.consume_jump():
			velocity.y = JUMP_V
	else:
		velocity.y -= GRAV * delta
		hud.consume_jump()
	_try_step(Vector3(velocity.x, 0, velocity.z) * delta)
	move_and_slide()
	if global_position.y < -30.0:
		take_damage(9999.0, global_position)

	var hs := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and hs > 0.5:
		bob_t += delta * hs * 1.9
		step_t -= delta * hs
		if step_t <= 0.0:
			step_t = 2.4
			_snd("step_p", -10.0, randf_range(0.85, 1.15))
	head.position.y = 1.58 + sin(bob_t) * 0.025 * clampf(hs / WALK, 0.0, 1.5) + sin(Time.get_ticks_msec() * 0.0017) * 0.004
	var strafe := (transform.basis.inverse() * velocity).x / SPRINT
	roll = lerpf(roll, -strafe * 0.03, clampf(delta * 6.0, 0.0, 1.0))
	cam.rotation.z = roll
	sprint_w = lerpf(sprint_w, 1.0 if (sprint and hs > 3.0) else 0.0, clampf(delta * 7.0, 0.0, 1.0))
	fov_kick = lerpf(fov_kick, 0.0, clampf(delta * 7.0, 0.0, 1.0))
	cam.fov = 76.0 + sprint_w * 5.0 - fov_kick * 3.5
	_sway = _sway.lerp(Vector2(-look.x, -look.y) * 0.0006, clampf(delta * 8.0, 0.0, 1.0))
	hud.crosshair_gap = lerpf(hud.crosshair_gap, 0.0, clampf(delta * 7.0, 0.0, 1.0))

	# --- weapon logic
	buffer_t = maxf(0.0, buffer_t - delta)
	var tap := hud.consume_fire_tap()
	if tap:
		buffer_t = 0.35
	if hud.consume_reload():
		if state == "idle":
			_start_reload()
	if hud.consume_light():
		flash_on = not flash_on
		_snd("flash_click", -4.0)
	match state:
		"cycle":
			st_t += delta
			if not pump_played and st_t >= PUMP_AT:
				pump_played = true
				_snd("pump", -2.0, randf_range(0.98, 1.03))
			if st_t >= PUMP_END:
				state = "idle"
				if mag == 0 and reserve > 0:
					_start_reload()
		"reload":
			shell_t += delta
			if shell_t >= SHELL_TIME:
				shell_t = 0.0
				mag += 1
				reserve -= 1
				_snd("shell_in", -3.0, randf_range(0.95, 1.08))
				if mag >= MAG or reserve <= 0:
					state = "idle"
	if state != "cycle" and (buffer_t > 0.0 or (hud.fire_held and state == "idle")):
		buffer_t = 0.0
		_try_fire()

	_update_viewmodel(delta, hs)
	_update_lights(delta)

	if hp < 35.0:
		heart_t -= delta
		if heart_t <= 0.0:
			heart_t = 0.8 + hp / 80.0
			_snd("heart", 2.0)


func _update_viewmodel(delta: float, hs: float) -> void:
	recoil = lerpf(recoil, 0.0, clampf(delta * 9.0, 0.0, 1.0))
	reload_w = lerpf(reload_w, 1.0 if state == "reload" else 0.0, clampf(delta * 9.0, 0.0, 1.0))
	# keep the barrel out of walls
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position - cam.global_transform.basis.z * 1.05, 1)
	var hit := space.intersect_ray(q)
	var wt := 0.0
	if not hit.is_empty():
		wt = clampf(1.0 - cam.global_position.distance_to(hit["position"]) / 1.05, 0.0, 1.0)
	wall_w = lerpf(wall_w, wt, clampf(delta * 12.0, 0.0, 1.0))

	var pump := 0.0
	if state == "cycle" and st_t >= PUMP_AT:
		pump = sin(clampf((st_t - PUMP_AT) / (PUMP_END - PUMP_AT), 0.0, 1.0) * PI)
	var pulse := 0.0
	if state == "reload":
		pulse = sin(clampf(shell_t / SHELL_TIME, 0.0, 1.0) * PI)
	var idle := Vector2(sin(Time.get_ticks_msec() * 0.0014), cos(Time.get_ticks_msec() * 0.0011)) * 0.004
	var bobv := Vector2(sin(bob_t * 0.5) * 0.010, absf(sin(bob_t)) * 0.010) * clampf(hs / WALK, 0.0, 1.4)
	var pos := Vector3(0.24 + _sway.x + bobv.x + idle.x, -0.25 + _sway.y + bobv.y + idle.y, -0.46)
	var rot := Vector3.ZERO
	pos.z += recoil * 0.11 - pump * 0.03
	rot.x += recoil * 0.20 + pump * 0.04
	rot.z += pump * 0.10
	pos += Vector3(-0.06, -0.11, 0.03) * reload_w
	pos.y -= pulse * 0.025 * reload_w
	rot.z += 0.42 * reload_w
	rot.x += 0.22 * reload_w
	rot.y += -0.12 * reload_w
	pos += Vector3(-0.06, -0.12, 0.05) * sprint_w
	rot += Vector3(0.18, 0.5, 0.28) * sprint_w
	pos.z += wall_w * 0.4
	pos.y -= wall_w * 0.05
	rot.x += wall_w * 0.6
	hand.position = pos
	hand.rotation = rot
	if flash_t > 0.0:
		flash_t -= delta
		if flash_t <= 0.0:
			muzzle_flash.visible = false
	muzzle_light.light_energy = lerpf(muzzle_light.light_energy, 0.0, clampf(delta * 24.0, 0.0, 1.0))


func _update_lights(delta: float) -> void:
	var cb := cam.global_transform.basis
	light_rig.global_position = cam.global_position + cb * Vector3(0.14, -0.12, -0.12)
	light_rig.global_transform.basis = light_rig.global_transform.basis.slerp(cb, clampf(delta * 16.0, 0.0, 1.0)).orthonormalized()
	flashlight.light_energy = FLASH_ENERGY * flash_mult if flash_on else 0.0
	flashlight.visible = flash_on and flash_mult > 0.01


func _try_step(motion: Vector3) -> void:
	if motion.length() < 0.0005 or not is_on_floor():
		return
	var xf := global_transform
	if not test_move(xf, motion.normalized() * 0.3):
		return
	var up := Vector3.UP * 0.55
	if test_move(xf, up):
		return
	if test_move(xf.translated(up), motion.normalized() * 0.3):
		return
	global_position += up
