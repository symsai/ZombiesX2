extends Node3D
## Zombie X - game controller: world, ten waves, failing lights, effects and menus.

const MAP_SCENE := preload("res://assets/models/map.glb")
const NAV_RES := "res://assets/nav.res"
const SAVE_PATH := "user://zombiex.cfg"
const PADS_X := [-19.0, -9.5, 0.0, 9.5, 19.0]
const PAD_Z := 32.5
const WAVES := 10
## How broken the lights are (0 = fine, 1 = wrecked) when each wave starts. The failure begins after wave III.
const LIGHT_DAMAGE := [0.0, 0.0, 0.0, 0.0, 0.25, 0.4, 0.55, 0.7, 0.82, 0.92, 1.0]
const LAMP_SPOTS := [Vector2(-21, -27), Vector2(21, -27), Vector2(-20, -3), Vector2(20, 3), Vector2(0, 15), Vector2(-20, 26), Vector2(20, 26)]
const WAVE_SUBS := {
	1: "THEY DON'T ALL COME FROM THE FRONT",
	4: "THE LIGHTS ARE FAILING",
	6: "SOMETHING BIG IS COMING",
	10: "FINAL WAVE",
}

const SND := {
	"shot": preload("res://assets/audio/shot.wav"),
	"pump": preload("res://assets/audio/pump.wav"),
	"shell_in": preload("res://assets/audio/shell_in.wav"),
	"dry": preload("res://assets/audio/dry.wav"),
	"flash_click": preload("res://assets/audio/flash_click.wav"),
	"ui_tick": preload("res://assets/audio/ui_tick.wav"),
	"ui_start": preload("res://assets/audio/ui_start.wav"),
	"impact": preload("res://assets/audio/impact.wav"),
	"step_p": preload("res://assets/audio/step_p.wav"),
	"step_z": preload("res://assets/audio/step_z.wav"),
	"roar": preload("res://assets/audio/roar.wav"),
	"hurt_z": preload("res://assets/audio/hurt_z.wav"),
	"death_z": preload("res://assets/audio/death_z.wav"),
	"hurt_p": preload("res://assets/audio/hurt_p.wav"),
	"hit_p": preload("res://assets/audio/hit_p.wav"),
	"flesh": preload("res://assets/audio/flesh.wav"),
	"heart": preload("res://assets/audio/heart.wav"),
	"pickup": preload("res://assets/audio/pickup.wav"),
	"win": preload("res://assets/audio/win.wav"),
	"lose": preload("res://assets/audio/lose.wav"),
	"buzz": preload("res://assets/audio/buzz.wav"),
	"zap": preload("res://assets/audio/zap.wav"),
	"lamp_break": preload("res://assets/audio/lamp_break.wav"),
	"wind": preload("res://assets/audio/wind.wav"),
	"drone": preload("res://assets/audio/drone.wav"),
}
const GROANS := [
	preload("res://assets/audio/groan1.wav"),
	preload("res://assets/audio/groan2.wav"),
	preload("res://assets/audio/groan3.wav"),
]

var audio: Dictionary = {}
var hud: Hud
var player: Player
var map_root: Node3D
var env: Environment
var menu_cam: Camera3D
var nav_map: RID
var fx: Node3D
var wind_player: AudioStreamPlayer
var drone_player: AudioStreamPlayer
var ui_player: AudioStreamPlayer
var buzz_player: AudioStreamPlayer
var zombies: Array = []
var pickups: Array = []
var lamps: Array = []
var blood_pool: Array[CPUParticles3D] = []
var dust_pool: Array[CPUParticles3D] = []
var hole_pool: Array[MeshInstance3D] = []
var spark_pool: Array[CPUParticles3D] = []
var _blood_i := 0
var _dust_i := 0
var _hole_i := 0
var _spark_i := 0
var dust: CPUParticles3D

var state := "menu"        # menu | playing | paused | over | won
var wave := 0
var queue: Array[String] = []
var spawned_in_wave := 0
var spawn_t := 0.0
var between := true
var break_t := 0.0
var score := 0
var kills := 0
var best := 0
var quality := 1
var sens := 1.0
var floor_y := 0.0
var menu_t := 0.0
var _starting := false
var _time := 0.0

# lighting trouble
var light_damage := 0.0
var surge_t := 0.0
var fl_state := "ok"       # ok | stutter | dead | reboot
var fl_t := 0.0
var fl_dur := 0.0
var fl_wait := 6.0

# dev self-test (only with --autotest, never on a phone)
var autotest := false
var mortal := false
var test_time := 0.0
var test_report_t := 0.0
var test_limit := 600.0
var test_log_roles := {}


func _ready() -> void:
	randomize()
	var args := OS.get_cmdline_user_args()
	autotest = "--autotest" in args
	mortal = "--mortal" in args
	for a in args:
		if a.begins_with("--speed="):
			Engine.time_scale = float(a.substr(8))
		if a.begins_with("--limit="):
			test_limit = float(a.substr(8))
	_load_save()
	_build_audio()
	_build_environment()
	_build_map()
	_build_lamps()
	_build_pools()
	fx = Node3D.new()
	add_child(fx)

	hud = Hud.new()
	hud.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(hud)
	hud.set_quality(quality)
	hud.set_sensitivity(sens)
	hud.play_pressed.connect(start_game)
	hud.restart_pressed.connect(start_game)
	hud.menu_pressed.connect(go_menu)
	hud.pause_pressed.connect(_toggle_pause)
	hud.resume_pressed.connect(_toggle_pause)
	hud.quality_changed.connect(_apply_quality)
	hud.sensitivity_changed.connect(_on_sens_changed)
	hud.ui_click.connect(func(): _ui_sound("ui_tick"))
	_apply_quality(quality)

	menu_cam = Camera3D.new()
	menu_cam.fov = 66.0
	add_child(menu_cam)
	menu_cam.current = true
	_set_mood(true)
	hud.show_menu(best)

	if "--bake-nav" in args:
		_bake_nav(true)
		get_tree().quit()
		return
	if autotest:
		print("[autotest] ready. best=%d quality=%d" % [best, quality])
		start_game.call_deferred()


# ================================================================== setup

func _build_audio() -> void:
	audio = SND.duplicate()
	audio["groans"] = GROANS
	for k in ["wind", "drone"]:
		var s: AudioStreamWAV = audio[k]
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = s.data.size() / 2
	wind_player = AudioStreamPlayer.new()
	wind_player.stream = audio["wind"]
	wind_player.volume_db = -17.0
	add_child(wind_player)
	wind_player.play()
	drone_player = AudioStreamPlayer.new()
	drone_player.stream = audio["drone"]
	drone_player.volume_db = -24.0
	add_child(drone_player)
	drone_player.play()
	ui_player = AudioStreamPlayer.new()
	add_child(ui_player)
	buzz_player = AudioStreamPlayer.new()
	buzz_player.stream = audio["buzz"]
	buzz_player.volume_db = -14.0
	add_child(buzz_player)


func _ui_sound(key: String, db := -4.0) -> void:
	ui_player.stream = audio[key]
	ui_player.volume_db = db
	ui_player.play()


func _build_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.003, 0.004, 0.008)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.24, 0.29, 0.42)
	env.ambient_light_energy = 0.3
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.012, 0.014, 0.022)
	env.fog_density = 0.03
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.12
	env.adjustment_saturation = 0.82
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


func _set_mood(menu: bool) -> void:
	# the menu shows the arena dimly lit; in the game it is nearly pitch black
	env.ambient_light_energy = 0.32 if menu else 0.03
	env.fog_density = 0.02 if menu else 0.032


func _build_map() -> void:
	map_root = MAP_SCENE.instantiate()
	add_child(map_root)
	for mi in map_root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		m.create_trimesh_collision()
		for s in m.mesh.get_surface_count():
			var mat := m.get_active_material(s)
			if mat is StandardMaterial3D:
				var sm: StandardMaterial3D = mat.duplicate()
				sm.roughness = maxf(sm.roughness, 0.8)
				sm.metallic = 0.0
				sm.albedo_color = sm.albedo_color * Color(0.82, 0.82, 0.88)
				m.set_surface_override_material(s, sm)
	floor_y = _ground_y(Vector3(0, 0, PAD_Z), 0.0)
	_bake_nav(false)


func _ground_y(p: Vector3, fallback: float) -> float:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, 30.0, p.z), Vector3(p.x, -20.0, p.z), 1)
	var hit := space.intersect_ray(q)
	return float(hit["position"].y) if not hit.is_empty() else fallback


func _bake_nav(save_it: bool) -> void:
	var nm: NavigationMesh = null
	if not save_it and ResourceLoader.exists(NAV_RES):
		nm = load(NAV_RES)
	if nm == null:
		nm = NavigationMesh.new()
		nm.agent_radius = 0.5
		nm.agent_height = 1.75
		nm.agent_max_climb = 0.6
		nm.agent_max_slope = 45.0
		nm.cell_size = 0.25
		nm.cell_height = 0.25
		nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
		nm.geometry_collision_mask = 1
		var src := NavigationMeshSourceGeometryData3D.new()
		NavigationServer3D.parse_source_geometry_data(nm, src, self)
		NavigationServer3D.bake_from_source_geometry_data(nm, src)
		if save_it:
			var err := ResourceSaver.save(nm, NAV_RES)
			print("[nav] baked %d polygons, saved: %s" % [nm.get_polygon_count(), error_string(err)])
	var region := NavigationRegion3D.new()
	region.navigation_mesh = nm
	add_child(region)
	nav_map = get_world_3d().navigation_map


func _free_spot(x: float, z: float) -> Variant:
	var space := get_world_3d().direct_space_state
	for r in [0.0, 1.5, 3.0, 4.5, 6.0]:
		var tries := 1 if r == 0.0 else 8
		for k in tries:
			var a := TAU * float(k) / 8.0
			var p := Vector3(x + cos(a) * r, 0.0, z + sin(a) * r)
			var gy := _ground_y(p, -999.0)
			if gy < -900.0:
				continue
			var sh := SphereShape3D.new()
			sh.radius = 0.75
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape = sh
			q.transform = Transform3D(Basis(), Vector3(p.x, gy + 1.4, p.z))
			q.collision_mask = 1
			if space.intersect_shape(q, 1).is_empty():
				return Vector3(p.x, gy, p.z)
	return null


func _build_lamps() -> void:
	var order := range(LAMP_SPOTS.size())
	order.shuffle()
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.07, 0.07, 0.08)
	metal.metallic = 0.6
	metal.roughness = 0.5
	var tints := [Color(1.0, 0.8, 0.52), Color(0.72, 0.84, 1.0), Color(1.0, 0.85, 0.6)]
	for i in LAMP_SPOTS.size():
		var spot: Variant = _free_spot(LAMP_SPOTS[i].x, LAMP_SPOTS[i].y)
		if spot == null:
			continue
		var pos: Vector3 = spot
		var tint: Color = tints[i % tints.size()]
		var n := Node3D.new()
		add_child(n)
		n.global_position = pos
		n.rotation.y = randf() * TAU
		var base := MeshInstance3D.new()
		var bc := CylinderMesh.new()
		bc.top_radius = 0.3
		bc.bottom_radius = 0.34
		bc.height = 0.07
		base.mesh = bc
		base.position.y = 0.035
		base.material_override = metal
		n.add_child(base)
		var pole := MeshInstance3D.new()
		var pm := CylinderMesh.new()
		pm.top_radius = 0.03
		pm.bottom_radius = 0.045
		pm.height = 2.7
		pole.mesh = pm
		pole.position.y = 1.4
		pole.material_override = metal
		n.add_child(pole)
		var headn := Node3D.new()
		headn.position = Vector3(0, 2.75, 0)
		headn.rotation.x = -0.45
		n.add_child(headn)
		var hb := MeshInstance3D.new()
		var hm := BoxMesh.new()
		hm.size = Vector3(0.62, 0.3, 0.3)
		hb.mesh = hm
		hb.material_override = metal
		headn.add_child(hb)
		var bulb := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.54, 0.22, 0.02)
		bulb.mesh = bm
		bulb.position = Vector3(0, 0, -0.16)
		var bmat := StandardMaterial3D.new()
		bmat.albedo_color = Color(0.05, 0.05, 0.05)
		bmat.emission_enabled = true
		bmat.emission = tint
		bmat.emission_energy_multiplier = 3.0
		bulb.material_override = bmat
		bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		headn.add_child(bulb)
		var light := OmniLight3D.new()
		light.light_color = tint
		light.omni_range = 12.0
		light.light_energy = 2.2
		light.omni_attenuation = 1.25
		light.position = Vector3(0, 2.6, -0.5)
		n.add_child(light)
		var snd := AudioStreamPlayer3D.new()
		snd.max_distance = 40.0
		snd.unit_size = 8.0
		snd.position = Vector3(0, 2.7, 0)
		n.add_child(snd)
		lamps.append({
			"node": n, "light": light, "mat": bmat, "tint": tint, "base": 2.2, "snd": snd,
			"thr": 0.18 + 0.15 * float(order[i]) + randf_range(-0.03, 0.03),
			"broken": false, "burst": 0.0, "wait": randf_range(2.0, 6.0), "seed": randf() * 100.0,
			"spark_t": randf_range(3.0, 8.0), "head": headn,
		})


func _build_pools() -> void:
	var holes_tex := _hole_texture()
	for i in 14:
		blood_pool.append(_make_burst(Color(0.5, 0.02, 0.02), 14, 0.04, 6.0, 0.6))
	for i in 10:
		dust_pool.append(_make_burst(Color(0.7, 0.68, 0.62), 8, 0.03, 3.5, 0.6))
	for i in 8:
		var sp := _make_burst(Color(1.0, 0.8, 0.35), 18, 0.012, 5.0, 0.55)
		sp.gravity = Vector3(0, -9.0, 0)
		sp.angle_max = 0.0
		(sp.mesh.material as StandardMaterial3D).emission_enabled = true
		(sp.mesh.material as StandardMaterial3D).emission = Color(1.0, 0.7, 0.2)
		spark_pool.append(sp)
	for i in 36:
		var mi := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(0.13, 0.13)
		mi.mesh = qm
		var m := StandardMaterial3D.new()
		m.albedo_texture = holes_tex
		m.albedo_color = Color(0.02, 0.02, 0.02)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.roughness = 1.0
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)
		hole_pool.append(mi)


func _make_burst(color: Color, amount: int, size: float, vmax: float, life: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = amount
	p.lifetime = life
	p.explosiveness = 1.0
	p.spread = 55.0
	p.initial_velocity_min = vmax * 0.3
	p.initial_velocity_max = vmax
	p.gravity = Vector3(0, -9.8, 0)
	p.top_level = true
	var sm := SphereMesh.new()
	sm.radius = size
	sm.height = size * 2.0
	sm.radial_segments = 4
	sm.rings = 2
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if color.r > 0.9 else BaseMaterial3D.SHADING_MODE_PER_VERTEX
	sm.material = m
	p.mesh = sm
	add_child(p)
	return p


func _hole_texture() -> ImageTexture:
	var s := 32
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	for y in s:
		for x in s:
			var d := Vector2(x, y).distance_to(Vector2(s, s) * 0.5 - Vector2(0.5, 0.5)) / (s * 0.5)
			var a := clampf(1.0 - d, 0.0, 1.0)
			a = a * a * (3.0 - 2.0 * a)
			var core := clampf((0.45 - d) * 6.0, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, clampf(a * 0.7 + core, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)


func _burst(pool: Array[CPUParticles3D], idx_name: String, pos: Vector3, dir: Vector3) -> void:
	var i: int = get(idx_name)
	var p := pool[i]
	set(idx_name, (i + 1) % pool.size())
	p.global_position = pos
	p.direction = dir
	p.restart()
	p.emitting = true


func _load_save() -> void:
	var cf := ConfigFile.new()
	if cf.load(SAVE_PATH) == OK:
		best = int(cf.get_value("game", "best", 0))
		quality = int(cf.get_value("game", "quality", 1))
		sens = float(cf.get_value("game", "sens", 1.0))


func _save() -> void:
	var cf := ConfigFile.new()
	cf.set_value("game", "best", best)
	cf.set_value("game", "quality", quality)
	cf.set_value("game", "sens", sens)
	cf.save(SAVE_PATH)


func _apply_quality(q: int) -> void:
	quality = q
	var vp := get_viewport()
	vp.msaa_3d = Viewport.MSAA_2X if q == 2 else Viewport.MSAA_DISABLED
	vp.scaling_3d_scale = [0.68, 0.85, 1.0][q]
	if player:
		player.flashlight.shadow_enabled = q == 2
	if dust:
		dust.amount = [1, 40, 90][q]
		dust.emitting = q > 0
	for l in lamps:
		(l["light"] as OmniLight3D).visible = true
	_save()


func _on_sens_changed(v: float) -> void:
	sens = v
	if player:
		player.sens_mult = v
	_save()


# ================================================================== flow

func _clear_game() -> void:
	get_tree().paused = false
	for z in zombies:
		if is_instance_valid(z):
			z.queue_free()
	zombies.clear()
	for p in pickups:
		if is_instance_valid(p):
			p.queue_free()
	pickups.clear()
	if player and is_instance_valid(player):
		player.queue_free()
	player = null
	dust = null
	for h in hole_pool:
		h.visible = false


func start_game() -> void:
	if _starting:
		return
	_starting = true
	if state != "menu":
		get_tree().paused = false
	_ui_sound("ui_start", -2.0)
	await hud.fade_to(1.0, 0.3).finished
	_clear_game()
	_reset_lamps()
	state = "playing"
	wave = 0
	score = 0
	kills = 0
	queue.clear()
	between = true
	break_t = 4.5
	light_damage = 0.0
	surge_t = 0.0
	fl_state = "ok"
	fl_wait = 6.0
	player = Player.new()
	add_child(player)
	player.setup(hud, self, audio)
	player.global_position = Vector3(0.0, floor_y + 0.15, PAD_Z - 1.0)
	player.yaw = 0.0
	player.sens_mult = sens
	player.died.connect(_on_player_died)
	_make_dust()
	_set_mood(false)
	_apply_quality(quality)
	hud.show_game()
	hud.banner("ZOMBIE X", "SURVIVE TEN WAVES", 2.4)
	hud.fade_to(0.0, 0.7)
	_starting = false


func go_menu() -> void:
	if _starting:
		return
	_starting = true
	await hud.fade_to(1.0, 0.25).finished
	_clear_game()
	_reset_lamps()
	state = "menu"
	light_damage = 0.0
	_set_mood(true)
	menu_cam.current = true
	hud.show_menu(best)
	hud.fade_to(0.0, 0.5)
	_starting = false


func _toggle_pause() -> void:
	if state == "playing":
		state = "paused"
		get_tree().paused = true
		hud.show_pause(true)
	elif state == "paused":
		state = "playing"
		get_tree().paused = false
		hud.show_pause(false)


func _make_dust() -> void:
	dust = CPUParticles3D.new()
	dust.amount = 60
	dust.lifetime = 8.0
	dust.preprocess = 4.0
	dust.local_coords = false
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	dust.emission_box_extents = Vector3(5.0, 1.8, 9.0)
	dust.direction = Vector3(0, 0.2, 0)
	dust.spread = 180.0
	dust.initial_velocity_min = 0.02
	dust.initial_velocity_max = 0.12
	dust.gravity = Vector3.ZERO
	var qm := QuadMesh.new()
	qm.size = Vector2(0.022, 0.022)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1, 1, 1, 0.55)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	qm.material = m
	dust.mesh = qm
	dust.position = Vector3(0, 0.2, -8.0)
	player.head.add_child(dust)


func _on_player_died() -> void:
	state = "over"
	best = maxi(best, score)
	_save()
	var tw := create_tween()
	tw.tween_property(player.head, "position:y", 0.3, 0.7)
	tw.parallel().tween_property(player.head, "rotation:z", 0.9, 0.7)
	await get_tree().create_timer(1.8).timeout
	if state == "over":
		hud.show_over(score, maxi(wave, 1), kills, best, false)


func _on_win() -> void:
	state = "won"
	best = maxi(best, score)
	_save()
	player._snd("win", -1.0)
	await get_tree().create_timer(2.2).timeout
	if state == "won":
		hud.show_over(score, WAVES, kills, best, true)


# ================================================================== waves

func _compose(w: int) -> Array[String]:
	var cycle := ["charger", "flanker", "ambusher"]
	var out: Array[String] = []
	for i in w + 2:
		out.append(cycle[i % 3])
	var brutes := 0
	if w == 6 or w == 8:
		brutes = 1
	elif w == 10:
		brutes = 2
	var j := out.size() - 1
	while brutes > 0 and j >= 3:
		if out[j] == "charger":
			out[j] = "brute"
			brutes -= 1
		j -= 1
	return out


func _alive_cap() -> int:
	return 3 if wave <= 2 else (4 if wave <= 5 else 5)


func _start_wave() -> void:
	wave += 1
	queue = _compose(wave)
	spawned_in_wave = 0
	between = false
	spawn_t = 0.4
	var prev := light_damage
	light_damage = LIGHT_DAMAGE[wave]
	var sub: String = WAVE_SUBS.get(wave, "%d ZOMBIES" % (wave + 2))
	hud.banner("WAVE " + Hud.ROMAN[wave], sub, 2.4)
	if light_damage > 0.0 and prev == 0.0:
		surge_t = 2.0
		buzz_player.play()
	elif light_damage > prev:
		surge_t = 0.8


func _alive_count() -> int:
	var n := 0
	for z in zombies:
		if is_instance_valid(z) and z.state != "dead":
			n += 1
	return n


func _prune() -> void:
	for i in range(zombies.size() - 1, -1, -1):
		if not is_instance_valid(zombies[i]):
			zombies.remove_at(i)


func _snap(p: Vector3) -> Vector3:
	return NavigationServer3D.map_get_closest_point(nav_map, p)


func _spot_along(dir_sign: float, dists: Array) -> Vector3:
	var fwd := -player.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() * dir_sign
	var pp := player.global_position
	for d in dists:
		var raw: Vector3 = pp + fwd * float(d)
		var sn := _snap(raw)
		if Vector2(sn.x - raw.x, sn.z - raw.z).length() < 3.5 and Vector2(sn.x - pp.x, sn.z - pp.z).length() > 9.0:
			return sn
	# fall back to the spawn pad that lies most in that direction
	var best_p := Vector3(0, floor_y, -PAD_Z)
	var best_d := -2.0
	for x in PADS_X:
		for z in [-PAD_Z, PAD_Z]:
			var p := Vector3(x, floor_y, z)
			var dd := (p - pp)
			dd.y = 0.0
			if dd.length() < 10.0:
				continue
			var s := fwd.dot(dd.normalized())
			if s > best_d:
				best_d = s
				best_p = p
	return _snap(best_p)


func _pick_hide_spot() -> Vector3:
	var space := get_world_3d().direct_space_state
	var eye := player.cam.global_position
	var pp := player.global_position
	var best_p := Vector3.INF
	var best_score := 1e9
	for i in 70:
		var raw := Vector3(randf_range(-29.0, 29.0), floor_y, randf_range(-37.0, 37.0))
		var d := Vector2(raw.x - pp.x, raw.z - pp.z).length()
		if d < 9.0 or d > 24.0:
			continue
		var sn := _snap(raw)
		if Vector2(sn.x - raw.x, sn.z - raw.z).length() > 1.2:
			continue
		var blocked := true
		for h in [0.5, 1.0, 1.6]:
			var q := PhysicsRayQueryParameters3D.create(eye, sn + Vector3(0, h, 0), 1)
			if space.intersect_ray(q).is_empty():
				blocked = false
				break
		if not blocked:
			continue
		var sc := absf(d - 13.0)
		if sc < best_score:
			best_score = sc
			best_p = sn
	if best_p != Vector3.INF:
		return best_p
	return _spot_along(1.0, [26.0, 20.0, 15.0])


func _spawn(role: String) -> void:
	var pos: Vector3
	var hide := Vector3.ZERO
	match role:
		"flanker":
			pos = _spot_along(-1.0, [22.0, 18.0, 14.0, 11.0])
		"ambusher":
			pos = _pick_hide_spot()
			hide = pos
		_:
			pos = _spot_along(1.0, [24.0, 20.0, 16.0, 12.0])
	var z := Zombie.new()
	zombies.append(z)
	add_child(z)
	z.setup(role, player, audio, wave, hide)
	z.neighbors = zombies
	z.died.connect(_on_zombie_died)
	z.global_position = pos + Vector3(0, 0.1, 0)
	var to_p := player.global_position - pos
	z.rotation.y = atan2(-to_p.x, -to_p.z)
	spawned_in_wave += 1


func _on_zombie_died(z: Zombie, headshot: bool) -> void:
	kills += 1
	score += 100 + (50 if headshot else 0) + (150 if z.role == "brute" else 0)
	var r := randf()
	if r < 0.30:
		_spawn_pickup("ammo", z.global_position)
	elif r < 0.40:
		_spawn_pickup("health", z.global_position)


func _spawn_pickup(kind: String, pos: Vector3) -> void:
	if pickups.size() > 6:
		var old = pickups.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	var n := Node3D.new()
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	var m := StandardMaterial3D.new()
	if kind == "ammo":
		bm.size = Vector3(0.34, 0.2, 0.22)
		m.albedo_color = Color(0.7, 0.1, 0.06)
		m.emission_enabled = true
		m.emission = Color(1.0, 0.45, 0.15)
		m.emission_energy_multiplier = 0.55
	else:
		bm.size = Vector3(0.34, 0.22, 0.26)
		m.albedo_color = Color(0.9, 0.9, 0.9)
		m.emission_enabled = true
		m.emission = Color(1.0, 0.1, 0.1)
		m.emission_energy_multiplier = 0.5
	mi.mesh = bm
	mi.material_override = m
	n.add_child(mi)
	if kind == "health":
		var cm := StandardMaterial3D.new()
		cm.albedo_color = Color(0.85, 0.05, 0.05)
		cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		for sz in [Vector3(0.2, 0.01, 0.06), Vector3(0.06, 0.01, 0.2)]:
			var c := MeshInstance3D.new()
			var cb := BoxMesh.new()
			cb.size = sz
			c.mesh = cb
			c.material_override = cm
			c.position.y = 0.115
			n.add_child(c)
	else:
		var band := MeshInstance3D.new()
		var bb := BoxMesh.new()
		bb.size = Vector3(0.345, 0.05, 0.225)
		band.mesh = bb
		var bm2 := StandardMaterial3D.new()
		bm2.albedo_color = Color(0.85, 0.65, 0.25)
		bm2.metallic = 0.7
		bm2.roughness = 0.4
		band.material_override = bm2
		band.position.y = -0.05
		n.add_child(band)
	n.set_meta("kind", kind)
	n.set_meta("life", 40.0)
	add_child(n)
	n.global_position = pos + Vector3(0, 0.5, 0)
	pickups.append(n)


func _wave_clear() -> void:
	between = true
	break_t = 6.5
	var bonus := 200 * wave
	score += bonus
	player.heal(32.0)
	player.add_ammo(6)
	if wave >= WAVES:
		hud.banner("YOU SURVIVED", "ALL %d WAVES CLEARED" % WAVES, 3.0)
		_on_win()
	else:
		hud.toast("WAVE %s CLEARED   +%d" % [Hud.ROMAN[wave], bonus], 2.8)


# ================================================================== per frame

func _process(delta: float) -> void:
	_time += delta
	_update_lamps(delta)
	if state == "menu":
		menu_t += delta * 0.11
		menu_cam.position = Vector3(cos(menu_t) * 25.0, 10.5, sin(menu_t) * 31.0)
		menu_cam.look_at(Vector3(0, 1.5, 0))
		return
	if player == null or not is_instance_valid(player):
		return
	_update_flashlight(delta)
	drone_player.volume_db = lerpf(-24.0, -12.0, light_damage)
	if state != "playing":
		return

	for p in pickups.duplicate():
		if not is_instance_valid(p):
			pickups.erase(p)
			continue
		(p as Node3D).rotate_y(delta * 1.6)
		var life: float = float(p.get_meta("life")) - delta
		p.set_meta("life", life)
		if p.global_position.distance_to(player.global_position + Vector3(0, 0.8, 0)) < 1.7:
			if p.get_meta("kind") == "ammo":
				player.add_ammo(3)
				hud.toast("+3 SHELLS", 1.3)
			else:
				player.heal(30.0)
				hud.toast("+HEALTH", 1.3)
			pickups.erase(p)
			p.queue_free()
		elif life <= 0.0:
			pickups.erase(p)
			p.queue_free()

	_prune()
	var alive := _alive_count()
	if between:
		break_t -= delta
		if break_t <= 0.0:
			_start_wave()
	else:
		spawn_t -= delta
		if queue.size() > 0 and spawn_t <= 0.0 and alive < _alive_cap():
			_spawn(queue.pop_front())
			spawn_t = 0.5 if spawned_in_wave < 3 else 2.6
		elif queue.is_empty() and alive == 0:
			_wave_clear()
	hud.set_stats(player.hp, player.max_hp, maxi(wave, 1), score, queue.size() + alive, Player.GUN_NAME, player.mag, Player.MAG, player.reserve, player.is_reloading())
	hud.light_on = player.flash_on


func _physics_process(delta: float) -> void:
	if autotest:
		_run_autotest(delta)


# ------------------------------------------------------------------ lights that fail after wave III

func _noise(seed_v: float, rate: float) -> float:
	var step: float = floor(_time * rate + seed_v)
	return fposmod(sin(step * 12.9898 + seed_v * 78.233) * 43758.5453, 1.0)


func _reset_lamps() -> void:
	for l in lamps:
		l["broken"] = false
		l["burst"] = 0.0
		(l["light"] as OmniLight3D).light_energy = l["base"]
		(l["mat"] as StandardMaterial3D).emission_energy_multiplier = 3.0
	var order := range(lamps.size())
	order.shuffle()
	for i in lamps.size():
		lamps[i]["thr"] = 0.18 + 0.15 * float(order[i]) + randf_range(-0.03, 0.03)


func _update_lamps(delta: float) -> void:
	surge_t = maxf(0.0, surge_t - delta)
	for l in lamps:
		var light: OmniLight3D = l["light"]
		var mat: StandardMaterial3D = l["mat"]
		if l["broken"]:
			# dead lamps still spit the odd spark
			if light_damage > 0.3:
				l["spark_t"] = float(l["spark_t"]) - delta
				if float(l["spark_t"]) <= 0.0:
					l["spark_t"] = randf_range(4.0, 10.0)
					var hp: Vector3 = (l["head"] as Node3D).global_position
					_burst(spark_pool, "_spark_i", hp, Vector3.DOWN)
					light.light_energy = 1.8
					l["burst"] = 0.08
			if float(l["burst"]) > 0.0:
				l["burst"] = float(l["burst"]) - delta
			else:
				light.light_energy = 0.0
			mat.emission_energy_multiplier = 0.0 if light.light_energy < 0.1 else 3.0
			continue
		if light_damage > float(l["thr"]) and state != "menu":
			_break_lamp(l)
			continue
		var m := 1.0
		if surge_t > 0.0:
			m = 0.0 if _noise(float(l["seed"]), 26.0) < 0.5 else 1.0
		elif light_damage > 0.0 and state != "menu":
			l["wait"] = float(l["wait"]) - delta
			if float(l["burst"]) > 0.0:
				l["burst"] = float(l["burst"]) - delta
				var v := _noise(float(l["seed"]), 20.0)
				m = 0.0 if v < 0.4 else 0.3 + 0.7 * v
			elif float(l["wait"]) <= 0.0:
				l["burst"] = randf_range(0.25, 0.9) * (0.5 + light_damage)
				l["wait"] = randf_range(1.5, 6.5) * (1.4 - light_damage)
				if randf() < 0.5:
					(l["snd"] as AudioStreamPlayer3D).stream = audio["buzz"]
					(l["snd"] as AudioStreamPlayer3D).volume_db = -6.0
					(l["snd"] as AudioStreamPlayer3D).play()
			else:
				m = 1.0 - 0.18 * light_damage * (0.5 + 0.5 * sin(_time * 2.3 + float(l["seed"])))
		light.light_energy = float(l["base"]) * m
		mat.emission_energy_multiplier = 3.0 * m


func _break_lamp(l: Dictionary) -> void:
	l["broken"] = true
	l["burst"] = 0.0
	var hp: Vector3 = (l["head"] as Node3D).global_position
	_burst(spark_pool, "_spark_i", hp, Vector3.DOWN)
	(l["snd"] as AudioStreamPlayer3D).stream = audio["lamp_break"]
	(l["snd"] as AudioStreamPlayer3D).volume_db = 2.0
	(l["snd"] as AudioStreamPlayer3D).play()
	(l["light"] as OmniLight3D).light_energy = 0.0
	(l["mat"] as StandardMaterial3D).emission_energy_multiplier = 0.0


func _update_flashlight(delta: float) -> void:
	var D := light_damage
	player.flashlight.spot_range = lerpf(36.0, 25.0, D)
	if D <= 0.0:
		player.flash_mult = 1.0
		return
	var mult := 1.0
	if surge_t > 0.0:
		mult = 0.0 if _noise(3.3, 24.0) < 0.5 else 1.0
	else:
		match fl_state:
			"ok":
				mult = 1.0 - 0.28 * D + sin(_time * 3.1) * 0.04 * D
				fl_wait -= delta
				if fl_wait <= 0.0:
					fl_state = "stutter"
					fl_t = 0.0
					fl_dur = lerpf(0.25, 0.9, D) * randf_range(0.7, 1.3)
					if D > 0.3:
						buzz_player.play()
			"stutter":
				fl_t += delta
				var v := _noise(7.7, 22.0)
				mult = 0.0 if v < 0.38 else (0.2 + 0.5 * v if v < 0.7 else 1.0)
				if fl_t >= fl_dur:
					if D > 0.45 and randf() < D * 0.65:
						fl_state = "dead"
						fl_t = 0.0
						fl_dur = lerpf(0.4, 1.7, D) * randf_range(0.7, 1.2)
						player._snd("zap", -6.0)
					else:
						fl_state = "ok"
						fl_wait = lerpf(8.0, 2.2, D) * randf_range(0.6, 1.4)
			"dead":
				mult = 0.0
				fl_t += delta
				if fl_t >= fl_dur:
					fl_state = "reboot"
					fl_t = 0.0
					fl_dur = 0.3
					player._snd("flash_click", -6.0)
			"reboot":
				fl_t += delta
				var v2 := _noise(9.1, 28.0)
				mult = 0.0 if v2 < 0.5 else 0.7
				if fl_t >= fl_dur:
					fl_state = "ok"
					fl_wait = lerpf(8.0, 2.2, D) * randf_range(0.6, 1.4)
	player.flash_mult = mult


# ------------------------------------------------------------------ shots

func on_shot(hits: Array) -> void:
	var per: Dictionary = {}
	var walls := 0
	for h in hits:
		var col: Object = h["collider"]
		if col is Zombie:
			var z := col as Zombie
			var rel: float = float(h["position"].y) - z.global_position.y
			var head: bool = rel > z.height * (0.74 if z.crouch_w < 0.5 else 0.5)
			var dmg: float = Player.PELLET_DMG * (Player.HEAD_MULT if head else 1.0)
			dmg *= clampf(1.25 - float(h["dist"]) / 20.0, 0.25, 1.0)
			var e: Dictionary = per.get(z, {"dmg": 0.0, "head": false, "pos": h["position"], "dir": h["dir"]})
			e["dmg"] = float(e["dmg"]) + dmg
			e["head"] = bool(e["head"]) or head
			per[z] = e
		else:
			walls += 1
			if walls <= 5:
				_wall_hit(h["position"], h["normal"])
	for zk in per:
		var z2 := zk as Zombie
		var e2: Dictionary = per[zk]
		z2.take_damage(float(e2["dmg"]), bool(e2["head"]), e2["dir"])
		_burst(blood_pool, "_blood_i", e2["pos"], -(e2["dir"] as Vector3) * 0.4 + Vector3.UP * 0.3)
		hud.hitmarker(bool(e2["head"]), z2.state == "dead")
		player._snd("flesh", -4.0, randf_range(0.9, 1.1))


func _wall_hit(pos: Vector3, normal: Vector3) -> void:
	_burst(dust_pool, "_dust_i", pos, normal)
	var mi := hole_pool[_hole_i]
	_hole_i = (_hole_i + 1) % hole_pool.size()
	var up := Vector3.UP if absf(normal.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	mi.visible = true
	mi.global_transform = Transform3D(Basis.looking_at(-normal, up).rotated(normal, randf() * TAU), pos + normal * 0.012)


# ================================================================== dev self-test

func _run_autotest(delta: float) -> void:
	test_time += delta
	test_report_t += delta
	if state == "playing" and player and is_instance_valid(player) and player.alive:
		if not mortal:
			player.hp = maxf(player.hp, 60.0)
		player.reserve = maxi(player.reserve, 12)
		var tz: Zombie = null
		var bd := 1e9
		for z in zombies:
			if is_instance_valid(z) and z.state != "dead":
				var d: float = z.global_position.distance_to(player.global_position)
				if d < bd:
					bd = d
					tz = z
		if tz:
			var t := tz.global_position + Vector3(0, tz.height * (0.55 if tz.crouch_w > 0.5 else 0.75), 0) - player.cam.global_position
			player.yaw = atan2(-t.x, -t.z)
			player.pitch = asin(clampf(t.y / maxf(t.length(), 0.01), -1.0, 1.0))
			if bd < 13.0 and not mortal and tz.player_sees_me() or (bd < 13.0 and not mortal and tz.state in ["lunge", "chase", "attack"]):
				hud._tap = true
		else:
			player.yaw += delta * 0.7
	if test_report_t >= 6.0:
		test_report_t = 0.0
		var info := ""
		for z in zombies:
			if is_instance_valid(z) and z.state != "dead":
				info += " [%s/%s %.0fm hp%.0f]" % [z.role, z.state, z.global_position.distance_to(player.global_position) if player else 0.0, z.hp]
		print("[autotest] t=%.0f state=%s wave=%d alive=%d queue=%d kills=%d score=%d hp=%.0f mag=%d/%d dmg=%.2f fl=%s%s" % [test_time, state, wave, _alive_count(), queue.size(), kills, score, player.hp if player else 0.0, player.mag if player else 0, player.reserve if player else 0, light_damage, fl_state, info])
	if state == "won" or state == "over" or test_time > test_limit:
		print("[autotest] END state=%s wave=%d kills=%d score=%d lamps_broken=%d" % [state, wave, kills, score, lamps.filter(func(l): return l["broken"]).size()])
		get_tree().quit()
