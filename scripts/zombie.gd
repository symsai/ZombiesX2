class_name Zombie
extends CharacterBody3D
## A zombie with one of four behaviours, animated procedurally by posing the model's skeleton:
##   charger  - comes straight at the player from the front, lunging when close
##   flanker  - creeps up behind the player; once spotted (or close) it screams and sprints
##   ambusher - hides behind cover, waits, then springs out when the player gets close or turns away
##   brute    - slow, huge, hits like a truck

signal died(zombie: Zombie, headshot: bool)

const MODEL_SCENE := preload("res://assets/models/zombie.glb")
const MODEL_HEIGHT := 2.68  # height of the imported model in metres before scaling

var role := "charger"
var hp := 100.0
var max_hp := 100.0
var walk_speed := 2.4
var damage := 24.0
var height := 1.8
var player: Player
var state := "chase"       # hide | stalk | lunge | chase | attack | dead
var attack_cd := 0.0
var attack_t := -1.0
var phase := 0.0
var flinch := 0.0
var stagger_t := 0.0
var dead_t := 0.0
var voice_t := 0.0
var neighbors: Array = []
var audio: Dictionary = {}
var hide_pos := Vector3.ZERO
var hide_t := 0.0
var lunge_t := 0.0
var burst_t := 0.0
var burst_cd := 2.0
var seen := false
var seen_t := 0.0
var look_t := 0.0
var knock := Vector3.ZERO
var crouch_w := 0.0

var model: Node3D
var pivot: Node3D
var skel: Skeleton3D
var agent: NavigationAgent3D
var col_shape: CapsuleShape3D
var col_node: CollisionShape3D
var voice: AudioStreamPlayer3D
var steps: AudioStreamPlayer3D
var nav_t := 0.0
var _hit_flash := 0.0
var _last_step := 0
var _mats: Array[StandardMaterial3D] = []

# skeleton helpers
var S := Basis.IDENTITY          # skeleton-space -> model-space basis
var F := Vector3.FORWARD         # model-space direction the zombie faces
var U := Vector3.UP
var bone: Dictionary = {}
var rest_basis: Dictionary = {}
var arm_dir: Dictionary = {}


func setup(p_role: String, p_player: Player, p_audio: Dictionary, wave: int, p_hide := Vector3.ZERO) -> void:
	role = p_role
	player = p_player
	audio = p_audio
	hide_pos = p_hide
	collision_layer = 2
	collision_mask = 1 | 4
	floor_snap_length = 0.6
	var hp_scale := 1.0 + 0.05 * float(wave - 1)
	match role:
		"flanker":
			max_hp = 95.0 * hp_scale
			walk_speed = 3.5 + 0.03 * wave
			damage = 22.0
			height = randf_range(1.72, 1.85)
			state = "stalk"
		"ambusher":
			max_hp = 105.0 * hp_scale
			walk_speed = 3.2 + 0.03 * wave
			damage = 30.0
			height = randf_range(1.7, 1.85)
			state = "hide"
		"brute":
			max_hp = 460.0 * hp_scale
			walk_speed = 2.0
			damage = 42.0
			height = 2.35
			state = "chase"
		_:
			max_hp = 120.0 * hp_scale
			walk_speed = minf(2.5 + 0.06 * wave, 3.2)
			damage = 24.0
			height = randf_range(1.72, 1.9)
			state = "chase"
	hp = max_hp
	voice_t = randf_range(1.0, 3.0)
	burst_cd = randf_range(1.0, 3.0)

	col_node = CollisionShape3D.new()
	col_shape = CapsuleShape3D.new()
	col_shape.radius = 0.38 * (height / 1.8)
	col_shape.height = height
	col_node.shape = col_shape
	col_node.position.y = height * 0.5
	add_child(col_node)

	pivot = Node3D.new()
	add_child(pivot)
	model = Node3D.new()
	pivot.add_child(model)
	var inst: Node3D = MODEL_SCENE.instantiate()
	model.add_child(inst)
	inst.scale = Vector3.ONE * (height / MODEL_HEIGHT)
	# remove the white "splat" plane that sits under the zombie's feet
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		if String(mi.name).begins_with("Plane"):
			mi.queue_free()
		else:
			_tint(mi as MeshInstance3D)
	for ap in inst.find_children("*", "AnimationPlayer", true, false):
		ap.queue_free()
	var sks := inst.find_children("*", "Skeleton3D", true, false)
	if sks.size() > 0:
		skel = sks[0]
		_setup_skeleton(inst)

	agent = NavigationAgent3D.new()
	agent.path_desired_distance = 0.7
	agent.target_desired_distance = 1.0
	agent.radius = 0.4
	agent.height = 1.8
	add_child(agent)

	voice = AudioStreamPlayer3D.new()
	voice.max_distance = 45.0
	voice.unit_size = 6.0
	voice.position.y = height * 0.9
	add_child(voice)
	steps = AudioStreamPlayer3D.new()
	steps.max_distance = 30.0
	steps.unit_size = 4.0
	add_child(steps)


func _tint(mi: MeshInstance3D) -> void:
	# darker, dirtier, per-zombie variation so they do not all look identical
	var base: Material = mi.get_active_material(0)
	if base is StandardMaterial3D:
		var m: StandardMaterial3D = base.duplicate()
		var d := randf_range(0.6, 0.85)
		if role == "brute":
			d = 0.5
		m.albedo_color = Color(d, d * randf_range(0.9, 1.0), d * randf_range(0.85, 1.0))
		m.roughness = 0.95
		m.metallic = 0.0
		m.emission_enabled = true
		m.emission = Color(0.0, 0.0, 0.0)
		mi.set_surface_override_material(0, m)
		_mats.append(m)


func _setup_skeleton(_inst: Node3D) -> void:
	var names := {
		"thigh_l": "thigh.L", "thigh_r": "thigh.R", "shin_l": "shin.L", "shin_r": "shin.R",
		"arm_l": "upper_arm.L", "arm_r": "upper_arm.R", "fore_l": "forearm.L", "fore_r": "forearm.R",
		"hand_l": "hand_L", "hand_r": "hand_R", "torso": "copro", "head": "head", "mouth": "mounth",
	}
	for k in names:
		for i in skel.get_bone_count():
			if skel.get_bone_name(i).begins_with(names[k]):
				bone[k] = i
				break
	skel.reset_bone_poses()
	var t := Transform3D.IDENTITY
	var n: Node = skel
	while n != null and n != model:
		t = (n as Node3D).transform * t
		n = n.get_parent()
	S = t.basis.orthonormalized()
	for k in bone:
		rest_basis[k] = skel.get_bone_global_rest(bone[k]).basis
	# which way does this model face? the mouth is in front of the head centre.
	if bone.has("mouth") and bone.has("head"):
		var d: Vector3 = S * (skel.get_bone_global_rest(bone["mouth"]).origin - skel.get_bone_global_rest(bone["head"]).origin)
		d.y = 0.0
		F = d.normalized() if d.length() > 0.001 else Vector3(0, 0, 1)
	else:
		F = Vector3(0, 0, 1)
	for a in ["arm_l", "arm_r"]:
		var child_key: String = "fore_l" if a == "arm_l" else "fore_r"
		if bone.has(a) and bone.has(child_key):
			var dd: Vector3 = S * (skel.get_bone_global_rest(bone[child_key]).origin - skel.get_bone_global_rest(bone[a]).origin)
			dd.y = 0.0
			arm_dir[a] = dd.normalized()
	var phi := atan2(F.x, F.z)
	model.rotation.y = PI - phi      # make the model's front point to this node's -Z


func _rot(key: String, axis_model: Vector3, ang: float) -> void:
	if not bone.has(key):
		return
	var i: int = bone[key]
	var delta := Basis((S.inverse() * axis_model).normalized(), ang)
	var parent := skel.get_bone_parent(i)
	var pg := Basis.IDENTITY
	if parent >= 0:
		pg = skel.get_bone_global_pose(parent).basis.orthonormalized()
	var tgt: Basis = delta * (rest_basis[key] as Basis)
	skel.set_bone_pose_rotation(i, (pg.inverse() * tgt).get_rotation_quaternion())


func _animate(delta: float, moving: bool, speed_now: float) -> void:
	if skel == null:
		return
	crouch_w = lerpf(crouch_w, 1.0 if state == "hide" else 0.0, clampf(delta * (4.0 if state == "hide" else 9.0), 0.0, 1.0))
	var run := clampf(speed_now / 1.6, 0.8, 3.2)
	if moving:
		phase += delta * 4.2 * run
	else:
		phase += delta * 1.5
	var sw := sin(phase)
	var leg_axis := (-U).cross(F).normalized()
	var side_pitch := F.cross(U).normalized()   # positive angle raises a forward-pointing limb
	var amp := 0.55 if moving else 0.0
	if moving and speed_now > 4.0:
		amp = 0.8
	var lean := 0.18 + 0.04 * sin(phase * 0.5)
	if state == "lunge" or speed_now > 4.5:
		lean += 0.3
	if state == "stalk":
		lean += 0.12
	if bone.has("torso"):
		_rot("torso", U.cross(F).normalized(), lean + 0.75 * crouch_w)
	_rot("thigh_l", leg_axis, amp * sw - 1.0 * crouch_w)
	_rot("thigh_r", leg_axis, -amp * sw - 1.0 * crouch_w)
	_rot("shin_l", leg_axis, -maxf(0.0, -sw) * 0.9 * (1.0 if moving else 0.0) + 1.5 * crouch_w)
	_rot("shin_r", leg_axis, -maxf(0.0, sw) * 0.9 * (1.0 if moving else 0.0) + 1.5 * crouch_w)
	var reach := 1.35
	var raise := 0.35 + 0.08 * sin(phase * 0.9)
	if state == "lunge" or speed_now > 4.5:
		raise = 0.75
	if attack_t >= 0.0:
		var a := clampf(attack_t / 0.5, 0.0, 1.0)
		raise = lerpf(0.9, -0.5, smoothstep(0.35, 0.8, a))
	raise = lerpf(raise, -0.4, crouch_w)
	for a_key in ["arm_l", "arm_r"]:
		if not arm_dir.has(a_key):
			continue
		var d: Vector3 = arm_dir[a_key]
		var yaw_axis := d.cross(F).normalized()
		var pitch := Basis((S.inverse() * side_pitch).normalized(), raise)
		var yaw_b := Basis((S.inverse() * yaw_axis).normalized(), reach)
		var i: int = bone[a_key]
		var parent := skel.get_bone_parent(i)
		var pg := Basis.IDENTITY
		if parent >= 0:
			pg = skel.get_bone_global_pose(parent).basis.orthonormalized()
		var tgt: Basis = (pitch * yaw_b) * (rest_basis[a_key] as Basis)
		skel.set_bone_pose_rotation(i, (pg.inverse() * tgt).get_rotation_quaternion())
	_rot("head", leg_axis, 0.12 * sin(phase * 0.7) - 0.1 - 0.5 * crouch_w)
	pivot.rotation.x = flinch * 0.3
	pivot.position.y = -height * 0.2 * crouch_w
	# hit box follows the crouch
	var h := height * (1.0 - 0.3 * crouch_w)
	if absf(col_shape.height - h) > 0.01:
		col_shape.height = h
		col_node.position.y = h * 0.5
	# footsteps (positional, so the player can hear where they are in the dark)
	if moving:
		var sp := int(floor(phase / PI))
		if sp != _last_step:
			_last_step = sp
			var db := -22.0 if state == "stalk" else (-12.0 if state == "chase" else -9.0)
			_play(steps, "step_z", db, randf_range(0.85, 1.1) * (0.75 if role == "brute" else 1.0))


# ------------------------------------------------------------------ audio

func _play(p: AudioStreamPlayer3D, key: String, db := 0.0, pitch := 1.0) -> void:
	var st: AudioStream = audio.get(key)
	if st == null:
		return
	p.stream = st
	p.volume_db = db
	p.pitch_scale = pitch
	p.play()


func _groan(db := -3.0) -> void:
	var arr: Array = audio.get("groans", [])
	if arr.is_empty():
		return
	voice.stream = arr[randi() % arr.size()]
	voice.volume_db = db
	voice.pitch_scale = randf_range(0.9, 1.12) * (0.72 if role == "brute" else 1.0)
	voice.play()


func _roar(db := 0.0) -> void:
	_play(voice, "roar", db, randf_range(0.92, 1.05) * (0.7 if role == "brute" else 1.0))


# ------------------------------------------------------------------ combat

func take_damage(amount: float, headshot: bool, dir: Vector3) -> void:
	if state == "dead":
		return
	hp -= amount
	flinch = 1.0
	_hit_flash = 0.12
	for m in _mats:
		m.emission = Color(0.55, 0.0, 0.0)
	var flat := Vector3(dir.x, 0.0, dir.z)
	if flat.length() > 0.01:
		var k := 0.12 if role == "brute" else 1.0
		knock += flat.normalized() * minf(amount * 0.035, 5.0) * k
	if hp <= 0.0:
		_die(headshot)
		return
	if role != "brute" and amount > max_hp * 0.35:
		stagger_t = 0.55
	if state == "hide":
		_start_lunge()
	elif state == "stalk":
		_start_chase(true)
	if voice_t > 0.3 and not voice.playing:
		_play(voice, "hurt_z", -2.0, randf_range(0.9, 1.1))
		voice_t = randf_range(0.4, 1.0)


func _die(headshot: bool) -> void:
	state = "dead"
	collision_layer = 0
	collision_mask = 1
	_play(voice, "death_z", 0.0, 0.8 if role == "brute" else randf_range(0.92, 1.05))
	died.emit(self, headshot)


func _start_lunge() -> void:
	state = "lunge"
	lunge_t = 1.2
	_roar(0.0)


func _start_chase(scream: bool) -> void:
	state = "chase"
	if scream:
		_roar(-1.0)


func player_sees_me() -> bool:
	var cam := player.cam
	var target := global_position + Vector3(0, height * 0.65, 0)
	var to_me := target - cam.global_position
	var dist := to_me.length()
	if dist > 38.0:
		return false
	if (-cam.global_transform.basis.z).dot(to_me / dist) < 0.8:
		return false
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, target, 1)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _nav_dir(target: Vector3, delta: float, interval := 0.25) -> Vector3:
	nav_t -= delta
	if nav_t <= 0.0:
		nav_t = interval
		agent.target_position = target
	var next_pos := agent.get_next_path_position()
	var dir := next_pos - global_position
	dir.y = 0.0
	if agent.is_navigation_finished() or dir.length() < 0.05:
		dir = target - global_position
		dir.y = 0.0
	return dir.normalized() if dir.length() > 0.01 else Vector3.ZERO


# ------------------------------------------------------------------ main loop

func _physics_process(delta: float) -> void:
	if _hit_flash > 0.0:
		_hit_flash -= delta
		if _hit_flash <= 0.0:
			for m in _mats:
				m.emission = Color(0, 0, 0)
	flinch = maxf(0.0, flinch - delta * 5.0)
	voice_t -= delta

	if state == "dead":
		dead_t += delta
		var k := clampf(dead_t / 0.7, 0.0, 1.0)
		pivot.rotation.x = k * k * 1.5
		pivot.position.y = 0.05 * k
		velocity = Vector3(knock.x, velocity.y, knock.z)
		knock = knock.move_toward(Vector3.ZERO, 12.0 * delta)
		if not is_on_floor():
			velocity.y -= 16.0 * delta
		move_and_slide()
		if dead_t > 6.0:
			pivot.position.y -= delta * 0.3
		if dead_t > 9.0:
			queue_free()
		return

	if player == null or not is_instance_valid(player):
		return

	var to_p := player.global_position - global_position
	var flat := Vector3(to_p.x, 0.0, to_p.z)
	var dist := flat.length()
	var alive := player.alive

	# can the player see me? (checked a few times per second)
	look_t -= delta
	if look_t <= 0.0:
		look_t = 0.12
		seen = player_sees_me() if alive else false
	if seen:
		seen_t += delta
	else:
		seen_t = maxf(0.0, seen_t - delta)

	attack_cd -= delta
	stagger_t -= delta
	var want := Vector3.ZERO
	var moving := false
	var spd := walk_speed

	if not alive:
		attack_t = -1.0
		if state == "attack":
			state = "chase"
	elif state == "hide":
		hide_t += delta
		var fwd := -player.global_transform.basis.z
		fwd.y = 0.0
		# `flat` points from the zombie to the player, so the player-to-zombie direction is -flat
		var facing_me := fwd.normalized().dot((-flat).normalized()) if dist > 0.01 else 1.0
		if dist < 6.5 or (dist < 11.0 and hide_t > 2.5 and facing_me < -0.15) or hide_t > 24.0:
			_start_lunge()
	elif state == "stalk":
		var fwd := -player.global_transform.basis.z
		fwd.y = 0.0
		var behind := player.global_position - fwd.normalized() * 2.2
		spd = 1.8
		want = _nav_dir(behind, delta, 0.3)
		moving = want.length() > 0.0
		if dist < 5.5 or seen_t > 0.2:
			_start_chase(true)
		if voice_t <= 0.0:
			voice_t = randf_range(6.0, 10.0)
			_groan(-16.0)
	elif state == "lunge":
		lunge_t -= delta
		spd = 6.4
		want = _nav_dir(player.global_position, delta, 0.1)
		moving = true
		if lunge_t <= 0.0:
			state = "chase"
	elif state == "attack":
		attack_t += delta
		if attack_t >= 0.45 and attack_cd <= 0.0:
			attack_cd = 1.0
			if dist < 2.1 and absf(to_p.y) < 1.8:
				player.take_damage(damage, global_position)
		if attack_t >= 0.9:
			attack_t = -1.0
			state = "chase"
	else:  # chase
		want = _nav_dir(player.global_position, delta)
		moving = want.length() > 0.0 and dist > 1.0
		# chargers burst forward when they are close
		burst_cd -= delta
		if role == "charger" and burst_t <= 0.0 and burst_cd <= 0.0 and dist < 4.5 and dist > 2.0:
			burst_t = 0.55
			burst_cd = randf_range(3.5, 5.0)
			_roar(-4.0)
		if burst_t > 0.0:
			burst_t -= delta
			spd = walk_speed * 2.1
		if voice_t <= 0.0:
			voice_t = randf_range(3.0, 6.5)
			if dist < 35.0:
				_groan(-3.0)

	if alive and state in ["chase", "lunge", "stalk"] and dist < 1.35 and absf(to_p.y) < 1.6 and attack_cd <= 0.0 and stagger_t <= 0.0:
		state = "attack"
		attack_t = 0.0
		want = Vector3.ZERO
		moving = false

	# separate from other zombies
	var push := Vector3.ZERO
	for n in neighbors:
		if is_instance_valid(n) and n != self and n.state != "dead":
			var d: Vector3 = global_position - n.global_position
			d.y = 0.0
			var l := d.length()
			if l < 0.9 and l > 0.001:
				push += d / l * (0.9 - l)
	var move_speed := spd * (0.0 if stagger_t > 0.0 else (0.55 if flinch > 0.6 and role != "brute" else 1.0))
	var vel := want * move_speed + push * 2.5 + knock
	knock = knock.move_toward(Vector3.ZERO, 14.0 * delta)
	velocity.x = vel.x
	velocity.z = vel.z
	if not is_on_floor():
		velocity.y -= 16.0 * delta
	else:
		velocity.y = -0.5

	_try_step(Vector3(vel.x, 0, vel.z) * delta)
	move_and_slide()

	var face := flat if (state in ["attack", "hide"] or not moving) else want
	if face.length() > 0.01:
		var target_yaw := atan2(-face.x, -face.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, clampf(delta * (12.0 if state == "lunge" else 8.0), 0.0, 1.0))

	_animate(delta, moving, move_speed)


func _try_step(motion: Vector3) -> void:
	if motion.length() < 0.0005 or not is_on_floor():
		return
	var xf := global_transform
	if not test_move(xf, motion.normalized() * 0.25):
		return
	var up := Vector3.UP * 0.55
	if test_move(xf, up):
		return
	if test_move(xf.translated(up), motion.normalized() * 0.25):
		return
	global_position += up
