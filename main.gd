extends Node3D
# V2.6 experimental: original poses, motion inbetweens, and practice combat.
const SPEED := 1.85
const RUN_SPEED := 2.50
const WALK_CYCLE_METERS := 1.16
const RUN_CYCLE_METERS := WALK_CYCLE_METERS
const ACCEL := 11.0
const DECEL := 16.0
const PRACTICE_POS := Vector3(0,0,-2.40)
const ATTACK_REACH := 1.65
const PRACTICE_MAX_HP := 3
const CELL := 0.5
const LIMIT := 13.5
const CAMERA_OFFSET := Vector3(12.0, 12.0, 12.0)
var player: CharacterBody3D
const DIRS := ["S","SW","W","NW","N","NE","E","SE"]
const WARRIOR_PATH := "res://art/warrior/"
var warrior: AnimatedSprite3D
var facing := "SW"
var visual_action := "idle"
var locked_action := ""
var sprite_manifest: Dictionary
var camera: Camera3D
var marker: MeshInstance3D
var hud: Label
var grid := AStarGrid2D.new()
var route := PackedVector3Array()
var goal := Vector3.ZERO
var zoom := 11.5
var stride := 0.0
var motion_velocity := Vector3.ZERO
var attack_contact_done := false
var attack_buffered := false
var practice_active := false
var practice_hp := PRACTICE_MAX_HP
var practice_body: StaticBody3D
var practice_mesh: Node3D
var practice_shape: CollisionShape3D
var practice_label: Label3D
var practice_cells: Array[Vector2i] = []
var practice_grid_previous: Array[bool] = []
var practice_flash := 0.0
var attack_fx: MeshInstance3D
var attack_fx_time := 0.0
var successful_hits := 0
var record_attack_time := 0.0
var record_attack_count := 0
var embers: MultiMeshInstance3D
var ember_motion: Array[Vector3] = []

var gait_phase := 0.0
var occluders: Array[Dictionary] = []
var prop_colliders: Array[StaticBody3D] = []
var solid_colliders: Array[StaticBody3D] = []
var idle_stable := true
var opaque_stable := true
var shadow: MeshInstance3D
var record_mode := false
var rig_lab_mode := false
var rig_lab: Node3D
var rig_lab_player: AnimationPlayer
var rig_lab_phase := 0.0
var rig_lab_seen: Dictionary = {}
var record_time := 0.0
var record_stage := -1
var run_seen: Dictionary = {}
var light_tick := 0.0
var hud_tick := 0.0
var test_mode := false
var blocks: Array[Rect2] = []
var mats: Dictionary = {}
var batches: Dictionary = {}
var rng := RandomNumberGenerator.new()
var flames: Array[MeshInstance3D] = []
var torchlights: Array[OmniLight3D] = []
var elapsed := 0.0

func _ready() -> void:
	test_mode = "--self-test" in OS.get_cmdline_user_args()
	rig_lab_mode = "--record-rig" in OS.get_cmdline_user_args()
	record_mode = "--record-v263" in OS.get_cmdline_user_args() or rig_lab_mode
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#11171b")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("#91a2ba")
	env.environment.ambient_light_energy = 0.54
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -38, 0)
	sun.light_energy = 0.60
	sun.light_color = Color("#b9cae1")
	sun.directional_shadow_max_distance = 25.0
	sun.shadow_enabled = true
	add_child(sun)
	_build_morveth()
	_build_grid()
	player = CharacterBody3D.new()
	player.name = "Player"
	player.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	add_child(player)
	player.position = Vector3(0,0.06,2)
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.34
	capsule.height = 1.5
	shape.shape = capsule
	shape.position.y = 0.8
	player.add_child(shape)
	_build_warrior()
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = zoom
	add_child(camera)
	camera.position = player.position + CAMERA_OFFSET
	camera.look_at(player.position)
	camera.current = true
	if rig_lab_mode:
		_init_rig_lab()
	marker = MeshInstance3D.new()
	var ring := TorusMesh.new()
	ring.inner_radius = 0.28
	ring.outer_radius = 0.39
	ring.rings = 16
	ring.ring_segments = 8
	marker.mesh = ring
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color("#efc879")
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	marker.material_override = glow
	add_child(marker)
	marker.hide()
	_make_hud()
	_build_practice_target()
	_build_atmosphere()
	if "--capture" in OS.get_cmdline_user_args():
		_capture.call_deferred()
	if test_mode:
		_self_test.call_deferred()

func _box(parent: Node3D, pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	item.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.92
	item.material_override = mat
	parent.add_child(item)
	item.position = pos
	return item

func _solid(pos: Vector3, size: Vector3, color: Color, obstacle: bool = true) -> void:
	var body := StaticBody3D.new()
	add_child(body)
	body.position = pos
	_box(body,Vector3.ZERO,size,color)
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	body.add_child(collider)
	if obstacle:
		blocks.append(Rect2(Vector2(pos.x-size.x/2.0,pos.z-size.z/2.0),Vector2(size.x,size.z)).grow(0.60))

func _build_grid() -> void:
	grid.region = Rect2i(-27,-27,55,55)
	grid.cell_size = Vector2(CELL,CELL)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	for x in range(-27,28):
		for z in range(-27,28):
			for rect in blocks:
				if rect.has_point(Vector2(x*CELL,z*CELL)):
					grid.set_point_solid(Vector2i(x,z))
					break

func _nearest_cell(pos: Vector3) -> Vector2i:
	var id := Vector2i(clampi(roundi(pos.x/CELL),-27,27),clampi(roundi(pos.z/CELL),-27,27))
	if not grid.is_point_solid(id):
		return id
	var best := id
	var best_dist := INF
	for x in range(-27,28):
		for z in range(-27,28):
			var candidate := Vector2i(x,z)
			if not grid.is_point_solid(candidate):
				var dist := Vector2(candidate-id).length_squared()
				if dist < best_dist:
					best_dist = dist
					best = candidate
	return best

func _set_target(pos: Vector3) -> void:
	var start := _nearest_cell(player.position)
	var finish := _nearest_cell(pos)
	route.clear()
	for cell in grid.get_id_path(start,finish):
		route.append(Vector3(cell.x*CELL,player.position.y,cell.y*CELL))
	goal = Vector3(finish.x*CELL,0.04,finish.y*CELL)
	marker.position = goal
	marker.visible = not route.is_empty()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = clampf(zoom-1.0,7.0,23.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = clampf(zoom+1.0,7.0,23.0)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			var point: Variant = Plane(Vector3.UP,0.0).intersects_ray(camera.project_ray_origin(event.position),camera.project_ray_normal(event.position))
			if point is Vector3:
				_set_target(point)
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_R:
			_reset_player()
		elif event.physical_keycode == KEY_SPACE:
			_trigger_action("attack")
		elif event.physical_keycode == KEY_T:
			_set_practice(not practice_active)
		elif event.physical_keycode == KEY_H:
			_trigger_action("hit")
		elif event.physical_keycode == KEY_K:
			_trigger_action("death")

func _reset_player() -> void:
	locked_action = ""
	attack_buffered = false
	attack_contact_done = false
	motion_velocity = Vector3.ZERO
	if practice_active:
		practice_hp = PRACTICE_MAX_HP
		_update_practice_label()
	gait_phase = 0.0
	facing = "SW"
	_set_animation("idle")
	player.position = Vector3(0,0.06,2)
	player.velocity = Vector3.ZERO
	route.clear()
	marker.hide()
	zoom = 11.5
	camera.position = player.position + CAMERA_OFFSET
	player.reset_physics_interpolation()
	camera.reset_physics_interpolation()

func _keyboard_direction() -> Vector3:
	var axes := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		axes.x += 1.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		axes.x -= 1.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		axes.y += 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		axes.y -= 1.0
	var right := camera.global_transform.basis.x
	var forward := -camera.global_transform.basis.z
	right.y = 0.0
	forward.y = 0.0
	return (right.normalized()*axes.x + forward.normalized()*axes.y).normalized()

func _route_direction(delta: float, speed: float = SPEED) -> Vector3:
	while not route.is_empty():
		var diff := route[0]-player.position
		diff.y = 0.0
		if diff.length() <= 0.065:
			route.remove_at(0)
		else:
			return diff.normalized()*minf(1.0,diff.length()/(speed*delta))
	marker.hide()
	return Vector3.ZERO

# The same physics/controller path is used by real play and the recorded test.
# Both player input and recording use the same actual movement/combat controller.
func _physics_process(delta: float) -> void:
	if test_mode:
		return
	var direction := _keyboard_direction()
	var running := Input.is_physical_key_pressed(KEY_SHIFT)
	if record_mode:
		record_time += delta
		direction = _record_direction()
		running = rig_lab_mode or (record_time >= 2.0 and record_time < 12.4)
	var speed := 2.7 if rig_lab_mode else (RUN_SPEED if running else SPEED)
	var keyboard := direction.length_squared() > 0.0
	if keyboard:
		route.clear()
		marker.hide()
	else:
		direction = _route_direction(delta, speed)
	if not locked_action.is_empty():
		motion_velocity = Vector3.ZERO
		direction = Vector3.ZERO
		if locked_action == "death":
			route.clear()
			marker.hide()
	if not route.is_empty():
		# Route end and corners retain exact navigation step, no overshoot.
		motion_velocity = direction*speed
	elif locked_action.is_empty():
		var rate := ACCEL if keyboard else DECEL
		motion_velocity = motion_velocity.move_toward(direction*speed,rate*delta)
	var before := player.position
	player.velocity = motion_velocity
	player.move_and_slide()
	var actual := player.position-before
	actual.y = 0.0
	# Feed collision-corrected velocity back into controller.
	if player.get_slide_collision_count() > 0:
		motion_velocity = actual/maxf(delta,0.00001)
	_update_gait(actual, running)
	if rig_lab_mode:
		_update_rig_lab(actual)
	camera.position = camera.position.lerp(player.position+CAMERA_OFFSET,1.0-exp(-delta*8.0))
	camera.size = lerpf(camera.size,zoom,1.0-exp(-delta*10.0))
	_update_combat_fx(delta)
	_update_hero_light(delta)
	elapsed += delta
	light_tick += delta
	if light_tick >= 0.10:
		light_tick = 0.0
		for i in range(torchlights.size()):
			torchlights[i].light_energy = 1.35 + sin(elapsed*7.0+i*2.1)*0.12
		_update_atmosphere()
	hud_tick += delta
	if hud_tick >= 0.20:
		hud_tick = 0.0
		hud.text = "ETERNAL DAMNATION  |  V2.6.4 · MORVETH\nWASD / setas: mover   •   Clique: destino   •   Roda: zoom   •   R: reiniciar\nShift: passo rápido  •  Espaço: ataque  •  T: treino  •  H / K: teste de dano / morte\n%s | Zoom: %.1f | %s" % ["Gravação de teste" if record_mode else "FPS: %d" % Engine.get_frames_per_second(),camera.size,"Em rota" if not route.is_empty() else "Livre"]
	if rig_lab_mode and is_instance_valid(hud):
		hud.text = "MORVETH | LABORATÓRIO DE CORRIDA ESQUELÉTICA\nModelo técnico não definitivo | %s | 2,7 m/s" % facing
	elif record_mode and is_instance_valid(hud):
		hud.text = "ETERNAL DAMNATION  |  V2.6.4 · TESTE DE MOVIMENTO\n%s  |  %s  |  Quadro %02d/%02d" % [facing,visual_action,warrior.frame+1,warrior.sprite_frames.get_frame_count(warrior.animation)]
	if record_mode:
		if visual_action == "idle" and warrior.frame != 0:
			idle_stable = false
		opaque_stable = opaque_stable and _architecture_opaque()
	if rig_lab_mode and record_time >= 10.4:
		var rig_pass := rig_lab_seen.size() == 8 and opaque_stable
		print("RIG_RECORD ", "PASS" if rig_pass else "FAIL", " directions=",rig_lab_seen.size())
		get_tree().quit(0 if rig_pass else 1)
	elif record_mode and record_time >= 25.0:
		var passed := idle_stable and opaque_stable
		for d in DIRS:
			var seen: Dictionary = run_seen.get(d,{})
			print("V263_RUN ",d," frames=",seen.size())
			passed = passed and seen.size() == warrior.sprite_frames.get_frame_count(StringName("run_"+d))
		print("V263_RECORD ", "PASS" if passed else "FAIL")
		get_tree().quit(0 if passed else 1)

func _facing_vector(d: String) -> Vector3:
	var right := camera.global_transform.basis.x
	var forward := -camera.global_transform.basis.z
	right.y = 0.0
	forward.y = 0.0
	var angle := float(DIRS.find(d))*PI/4.0
	return (-right.normalized()*sin(angle)-forward.normalized()*cos(angle)).normalized()

func _update_gait(actual: Vector3, running: bool) -> void:
	if not locked_action.is_empty():
		return
	var distance := actual.length()
	if distance <= 0.0008:
		_set_animation("idle")
		return
	# A small deadband prevents flicker at the boundary between adjacent octants.
	if actual.normalized().dot(_facing_vector(facing)) < cos(deg_to_rad(27.0)):
		facing = _direction_name(actual)
	var action := "run" if running else "walk"
	var cycle := RUN_CYCLE_METERS if running else WALK_CYCLE_METERS
	gait_phase = fposmod(gait_phase+distance/cycle,1.0)
	_set_animation(action)
	var count := warrior.sprite_frames.get_frame_count(warrior.animation)
	var phase := gait_phase*count
	warrior.set_frame_and_progress(clampi(floori(phase),0,count-1),fposmod(phase,1.0))
	_update_foot_anchor()
	if record_mode and action == "run":
		if not run_seen.has(facing):
			run_seen[facing] = {}
		run_seen[facing][warrior.frame] = true

func _record_direction() -> Vector3:
	if rig_lab_mode:
		var order := ["N","S","NE","SW","E","W","NW","SE"]
		var index := clampi(floori(record_time/1.3),0,7)
		return _facing_vector(order[index])
	# Record at the actual default camera zoom, not a separate demo scene.
	if record_time < 2.0:
		return Vector3.ZERO
	if record_time < 12.4:
		var order := ["N","S","NE","SW","E","W","NW","SE"]
		var index := clampi(floori((record_time-2.0)/1.3),0,7)
		return _facing_vector(order[index])
	if record_time < 14.4:
		return Vector3.ZERO
	if record_time < 21.0:
		# Move into the forge frontage with the same collision physics as keyboard input.
		return (Vector3(-8.2,player.position.y,-0.7)-player.position).normalized()
	if record_time < 23.0:
		return Vector3.ZERO
	return (Vector3(0,player.position.y,2)-player.position).normalized()

func _make_hud() -> void:
	var ui := CanvasLayer.new()
	add_child(ui)
	var panel := PanelContainer.new()
	panel.position = Vector2(12,12)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06,0.09,0.12,0.88)
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 9.0
	style.content_margin_bottom = 9.0
	panel.add_theme_stylebox_override("panel",style)
	ui.add_child(panel)
	hud = Label.new()
	hud.add_theme_font_size_override("font_size",15)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(hud)

func _self_test() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var total := 0
	for action in sprite_manifest["actions"]:
		for dir in DIRS:
			var name := StringName(str(action)+"_"+dir)
			var count := int(sprite_manifest["actions"][action]["direction_frames"][dir]["count"])
			if not warrior.sprite_frames.has_animation(name) or warrior.sprite_frames.get_frame_count(name) != count:
				push_error("V25_TEST missing animation "+str(name))
				get_tree().quit(1)
				return
			total += count
	if warrior.sprite_frames.get_animation_names().size() != 48 or total != 252:
		push_error("V25_TEST incorrect atlas totals: "+str(total))
		get_tree().quit(1)
		return
	var right := camera.global_transform.basis.x
	var forward := -camera.global_transform.basis.z
	right.y = 0
	forward.y = 0
	for i in range(8):
		var angle := float(i)*PI/4.0
		var direction := -right.normalized()*sin(angle)-forward.normalized()*cos(angle)
		if _direction_name(direction) != DIRS[i]:
			push_error("V25_TEST wrong direction")
			get_tree().quit(1)
			return
	for d in DIRS:
		var expected := int(sprite_manifest["actions"]["run"]["direction_frames"][d]["count"])
		if warrior.sprite_frames.get_frame_count(StringName("idle_"+d)) != 1 or warrior.sprite_frames.get_frame_count(StringName("run_"+d)) != expected:
			push_error("V263_TEST: invalid run count "+d)
			get_tree().quit(1)
			return
		var regions: Dictionary = {}
		for i in range(expected):
			var tex := warrior.sprite_frames.get_frame_texture(StringName("run_"+d),i) as AtlasTexture
			regions[tex.region] = true
		if regions.size() != expected:
			push_error("V263_TEST: duplicate run regions "+d)
			get_tree().quit(1)
			return
	gait_phase = 0.0
	_update_gait(_facing_vector("S")*RUN_CYCLE_METERS*0.26,true)
	if visual_action != "run" or warrior.frame != floori(0.26*warrior.sprite_frames.get_frame_count(warrior.animation)):
		push_error("V263_TEST: run cadence failed")
		get_tree().quit(1)
		return
	_update_gait(_facing_vector("S")*WALK_CYCLE_METERS*0.24,false)
	if visual_action != "walk" or absf(gait_phase-0.5)>0.001:
		push_error("V263_TEST: walk-run phase transition failed")
		get_tree().quit(1)
		return
	_update_gait(Vector3.ZERO,false)
	if visual_action != "idle":
		push_error("V263_TEST: run-walk-idle transition failed")
		get_tree().quit(1)
		return
	print("V263_TEST PASS: 48 clips, 252 frames, 8 directions")
	_set_target(Vector3(3,0,-3))
	if route.size() < 3:
		push_error("V1_TEST: no usable path")
		get_tree().quit(1)
		return
	for waypoint in route:
		for rect in blocks:
			if rect.has_point(Vector2(waypoint.x,waypoint.z)):
				push_error("V1_TEST: path intersects obstacle")
				get_tree().quit(1)
				return
	for frame in range(700):
		var direction := _route_direction(1.0/60.0)
		player.velocity = direction*SPEED
		player.move_and_slide()
		await get_tree().physics_frame
		if route.is_empty():
			break
	if player.position.distance_to(Vector3(3,0.06,-3)) > 0.25:
		push_error("V1_TEST: route did not arrive: "+str(player.position))
		get_tree().quit(1)
		return
	player.position = Vector3(0,0.06,-6.4)
	await get_tree().physics_frame
	for frame in range(25):
		player.velocity = Vector3(0,0,-5)
		player.move_and_slide()
		await get_tree().physics_frame
	if player.position.z < -7.18:
		push_error("V1_TEST: collision failed")
		get_tree().quit(1)
		return
	if camera.projection != Camera3D.PROJECTION_ORTHOGONAL:
		get_tree().quit(1)
		return
	# Gait regression: no displacement => idle; distance step => correct phase.
	locked_action = ""
	gait_phase = 0.0
	_update_gait(Vector3(WALK_CYCLE_METERS*0.25,0,0),false)
	if absf(gait_phase-0.25) > 0.001 or visual_action != "walk":
		push_error("V251_TEST gait phase failed")
		get_tree().quit(1)
		return
	_update_gait(Vector3.ZERO,false)
	if visual_action != "idle" or absf(gait_phase-0.25) > 0.001:
		push_error("V251_TEST blocked movement animated")
		get_tree().quit(1)
		return
	# Stable idle: no advancing frames or foot anchor changes at rest.
	var anchor_before := warrior.offset
	await get_tree().create_timer(0.85).timeout
	if warrior.frame != 0 or warrior.offset != anchor_before or warrior.is_playing():
		push_error("V263_TEST unstable idle")
		get_tree().quit(1)
		return
	for p in [Vector3(4.1,0.06,-3.5),Vector3(-5.9,0.06,-0.7),Vector3(0,0.06,2)]:
		player.position = p
		await get_tree().physics_frame
		if not _architecture_opaque():
			push_error("V263_TEST architecture material changed")
			get_tree().quit(1)
			return
	# Check the actual physics collider at the position of every solid imported prop.
	for body in prop_colliders:
		var query := PhysicsPointQueryParameters3D.new()
		query.position = body.global_position
		query.collide_with_bodies = true
		var hits := get_world_3d().direct_space_state.intersect_point(query,32)
		var found := false
		for hit in hits:
			if hit["collider"] == body:
				found = true
		if not found:
			push_error("V263_TEST missing actual prop collider")
			get_tree().quit(1)
			return
	if prop_colliders.size() != 12:
		push_error("V263_TEST wrong solid prop count")
		get_tree().quit(1)
		return
	print("V263_SOLIDS PASS: opaque architecture, stable idle, 12 fitted prop colliders")
	# Geometric regression: upright character plane, exact world orientation.
	if warrior.billboard != BaseMaterial3D.BILLBOARD_DISABLED or absf(warrior.rotation.x)>0.001 or absf(warrior.rotation.z)>0.001:
		push_error("V264_DEPTH: sprite plane not upright")
		get_tree().quit(1)
		return
	# Sweep the actual body against the prop shapes from cardinal directions. A nearer solid
	# may block the test as well; no valid starting point may travel unobstructed to the center.
	var clear_approaches := 0
	for body in prop_colliders:
		var center := body.global_position
		center.y = 0.06
		var tested := 0
		for axis in [Vector3.RIGHT,Vector3.LEFT,Vector3.FORWARD,Vector3.BACK]:
			var from := player.global_transform
			from.origin = center+axis*1.8
			if player.test_move(from,Vector3.ZERO):
				continue
			tested += 1
			clear_approaches += 1
			if not player.test_move(from,-axis*1.8):
				push_error("V264_COLLISION: approach not blocked by visible prop")
				get_tree().quit(1)
				return
		if tested == 0:
			print("V264_COLLISION: prop surrounded; no free cardinal approach")
	if clear_approaches < 12:
		push_error("V264_COLLISION: too few free collision approaches")
		get_tree().quit(1)
		return
	print("V264_DEPTH PASS: upright actor; ",clear_approaches," swept collision approaches")

	_set_practice(true)
	player.position = Vector3(0,0.06,-1.0)
	facing = _direction_name(PRACTICE_POS-player.position)
	_trigger_action("attack")
	# A real animation advances, emits frame_changed at the contact frame.
	await get_tree().create_timer(0.90).timeout
	if practice_hp != PRACTICE_MAX_HP-1:
		push_error("V26_TEST attack frame event failed")
		get_tree().quit(1)
		return
	_resolve_attack()
	if practice_hp != PRACTICE_MAX_HP-1:
		push_error("V26_TEST duplicate damage")
		get_tree().quit(1)
		return
	player.position = Vector3(0,0.06,2)
	locked_action = ""
	attack_contact_done = false
	_resolve_attack()
	if practice_hp != PRACTICE_MAX_HP-1:
		push_error("V26_TEST range failed")
		get_tree().quit(1)
		return
	player.position = Vector3(0,0.06,-1.0)
	facing = _direction_name(player.position-PRACTICE_POS)
	attack_contact_done = false
	_resolve_attack()
	if practice_hp != PRACTICE_MAX_HP-1:
		push_error("V26_TEST facing failed")
		get_tree().quit(1)
		return
	_set_practice(false)
	print("V26_COMBAT PASS: attack frame contact, single hit, out-of-range and facing rejection")
	print("V251_TEST PASS: distance cadence, stationary idle; architecture remains opaque")
	print("V1_TEST PASS: Morveth pathfinding, navigation arrival, building collision, orthographic camera")
	get_tree().quit(0)

# Procedural textures: tileable cobbles, masonry, worn plaster, timber and slate.
func _texture(kind: String, tone: Color) -> ImageTexture:
	var im := Image.create_empty(256,256,false,Image.FORMAT_RGB8)
	var noise := FastNoiseLite.new()
	noise.seed = 253 if kind == "cobble" else 671
	noise.frequency = 0.045
	for y in range(256):
		for x in range(256):
			var grain := noise.get_noise_2d(float(x),float(y))*0.13 + rng.randf_range(-0.055,0.055)
			var value := 0.80 + grain
			if kind == "wood":
				var plank := fposmod(float(x),32.0)
				value = 0.82 + grain + sin(float(x)*0.78+sin(float(y)*0.045)*1.7)*0.075
				if plank < 2.0:
					value *= 0.45
			elif kind == "plaster":
				value = 0.86 + grain*1.5
			else:
				var w := 32.0 if kind == "cobble" else 48.0
				var h := 23.0 if kind == "cobble" else 25.6
				if kind == "slate":
					w = 37.0
					h = 21.3
				var row := floori(y/h)
				var px := float(x) + float(row%2)*w*0.5
				var u := fposmod(px,w)
				var v := fposmod(float(y),h)
				var cell := floori(px/w)
				var jitter := sin(float(cell*73+row*91))*0.11
				var edge := minf(minf(u,w-u),minf(v,h-v))
				if kind == "cobble":
					var ellipse := pow(absf(u-w/2.0)/(w/2.0),4.0)+pow(absf(v-h/2.0)/(h/2.0),4.0)
					if ellipse > 0.89:
						edge = 0.0
				value = 0.88 + grain + jitter
				if edge < 1.7:
					value = 0.24+grain*0.3
				elif edge < 3.6:
					value *= 0.73
				elif v < 5.0:
					value += 0.14
				if kind == "slate":
					value += sin(float(row)*2.9)*0.10
			var color := Color(clampf(tone.r*value,0.0,1.0),clampf(tone.g*value,0.0,1.0),clampf(tone.b*value,0.0,1.0))
			im.set_pixel(x,y,color)
	im.generate_mipmaps()
	return ImageTexture.create_from_image(im)

func _material(key: String, color: Color, kind: String = "", rough: float = 0.85, repeat: float = 1.0, emit: float = 0.0) -> void:
	var m := StandardMaterial3D.new()
	m.albedo_color = color if kind.is_empty() else Color.WHITE
	m.roughness = rough
	if not kind.is_empty():
		var sources := {"cobble":"road","stone":"wall","wood":"wood","slate":"roof","plaster":"plaster"}
		var stem: String = sources.get(kind,"wall")
		m.albedo_texture = load("res://art/textures/"+stem+"_albedo.jpg") as Texture2D
		m.normal_enabled = true
		m.normal_texture = load("res://art/textures/"+stem+"_normal.jpg") as Texture2D
		m.normal_scale = 0.52
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		m.roughness_texture = load("res://art/textures/"+stem+"_roughness.jpg") as Texture2D
		m.uv1_scale = Vector3(repeat,repeat,1)
		m.albedo_color = color.lerp(Color.WHITE,0.65)
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emit
	mats[key] = m

func _detail(key: String, p: Vector3, size: Vector3, basis: Basis = Basis.IDENTITY) -> void:
	if not batches.has(key):
		batches[key] = []
	var transforms: Array = batches[key]
	transforms.append(Transform3D(basis*Basis.from_scale(size),p))

func _flush_details() -> void:
	for key in batches:
		var transforms: Array = batches[key]
		var mesh := BoxMesh.new()
		mesh.size = Vector3.ONE
		mesh.material = mats[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = transforms.size()
		for i in range(transforms.size()):
			mm.set_instance_transform(i,transforms[i])
		var instance := MultiMeshInstance3D.new()
		instance.multimesh = mm
		add_child(instance)
	batches.clear()

func _collider(p: Vector3, size: Vector3, obstacle: bool = true, yaw: float = 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	add_child(body)
	body.position = p
	body.rotation.y = yaw
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	if obstacle:
		solid_colliders.append(body)
		var world_box := Transform3D(Basis(Vector3.UP,yaw),p)*AABB(-size*0.5,size)
		blocks.append(Rect2(Vector2(world_box.position.x,world_box.position.z),Vector2(world_box.size.x,world_box.size.z)).grow(0.60))
	return body

func _part(key: String, center: Vector3, rot: Basis, p: Vector3, size: Vector3, roll: float = 0.0) -> void:
	_detail(key,center+rot*p,size,rot*Basis(Vector3(0,0,1),roll))

func _round(key: String, p: Vector3, size: Vector3, sphere: bool = false) -> void:
	var node := MeshInstance3D.new()
	if sphere:
		var mesh := SphereMesh.new()
		mesh.radial_segments = 9
		mesh.rings = 5
		node.mesh = mesh
	else:
		var mesh := CylinderMesh.new()
		mesh.radial_segments = 12
		node.mesh = mesh
	node.material_override = mats[key]
	add_child(node)
	node.position = p
	node.scale = size

func _lamp(p: Vector3, is_post: bool = true) -> void:
	if is_post:
		_detail("wood",p+Vector3(0,1.1,0),Vector3(0.17,2.2,0.17))
		_detail("iron",p+Vector3(0,0.15,0),Vector3(0.32,0.30,0.32))
		_collider(p+Vector3(0,1.1,0),Vector3(0.17,2.2,0.17))
		_collider(p+Vector3(0,0.15,0),Vector3(0.32,0.30,0.32))
	var at := p+Vector3(0,2.25,0)
	_import_prop("res://art/models/lantern/wooden_lantern_01.gltf",at-Vector3(0,0.17,0),0.42,0.0)
	_detail("amber",at,Vector3(0.12,0.23,0.12))
	_detail("iron",at+Vector3(0,0.24,0),Vector3(0.35,0.09,0.35))
	_detail("iron",at-Vector3(0,0.24,0),Vector3(0.31,0.09,0.31))
	for x in [-1,1]:
		for z in [-1,1]:
			_detail("iron",at+Vector3(x*0.13,0,z*0.13),Vector3(0.035,0.47,0.035))
	var light := OmniLight3D.new()
	add_child(light)
	light.position = at
	light.light_color = Color("#ffb36b")
	light.light_energy = 1.4
	light.omni_range = 5.5
	light.omni_attenuation = 1.5
	light.shadow_enabled = false
	torchlights.append(light)

func _window(center: Vector3, rot: Basis, x: float, y: float, z: float, w: float, h: float) -> void:
	_part("wood",center,rot,Vector3(x,y,z),Vector3(w+0.16,h+0.16,0.14))
	_part("amber",center,rot,Vector3(x,y,z+0.09),Vector3(w,h,0.055))
	_part("iron",center,rot,Vector3(x,y,z+0.15),Vector3(0.045,h,0.05))
	_part("iron",center,rot,Vector3(x,y,z+0.15),Vector3(w,0.045,0.05))
	_part("wood",center,rot,Vector3(x,y-h/2-0.08,z+0.12),Vector3(w+0.3,0.13,0.32))

func _house(center: Vector3, w: float, d: float, h: float, yaw: float, roof: String, shop: String) -> void:
	_flush_details()
	var start_index := get_child_count()
	var rot := Basis(Vector3.UP,yaw)
	var front := d/2.0
	var half := w/2.0
	var world_size := Vector3(w,h,d) if absf(yaw)<0.1 else Vector3(d,h,w)
	_collider(center+Vector3(0,h/2,0),Vector3(w,h,d),true,yaw)
	# Match only the visible masonry and the door step, not an invisible facade-wide wall.
	_collider(center+rot*Vector3(0,0.09,front+0.23),Vector3(1.4,0.18,0.52),true,yaw)
	for side in [-1,1]:
		_collider(center+rot*Vector3(side*0.66,0.75,front+0.25),Vector3(0.28,1.50,0.34),true,yaw)
		_collider(center+rot*Vector3(side*(half-0.14),0.66,front+0.26),Vector3(0.50,1.32,0.42),true,yaw)
		for back in [-1,1]:
			_collider(center+rot*Vector3(side*(half-0.07),h/2,back*(front+0.035)),Vector3(0.19,h,0.22),true,yaw)
	_part("stone",center,rot,Vector3(0,0.5,0),Vector3(w,1.0,d))
	_part("plaster",center,rot,Vector3(0,(h+1.0)/2.0,0),Vector3(w,h-1.0,d))
	for level in [0.95,h*0.58,h-0.06]:
		_part("wood",center,rot,Vector3(0,level,0),Vector3(w+0.15,0.14,d+0.15))
	for side in [-1,1]:
		for back in [-1,1]:
			_part("wood",center,rot,Vector3(side*(half-0.07),h/2,back*(front+0.035)),Vector3(0.19,h,0.22))
		for x in [-0.34,0.34]:
			_part("wood",center,rot,Vector3(x*w,h*0.73,side*(front+0.04)),Vector3(0.14,h*0.48,0.15))
	for side in [-1,1]:
		_part("wood",center,rot,Vector3(side*half*0.55,h*0.75,front+0.065),Vector3(0.16,h*0.53,0.16),float(side)*0.75)
		_window(center,rot,side*half*0.57,h*0.69,front+0.08,0.62,0.82)
	_part("wood",center,rot,Vector3(0,0.98,front+0.08),Vector3(1.15,1.85,0.18))
	_part("door",center,rot,Vector3(0,0.98,front+0.19),Vector3(0.92,1.68,0.08))
	_part("iron",center,rot,Vector3(0.32,0.92,front+0.25),Vector3(0.07,0.07,0.09))
	_part("stone",center,rot,Vector3(0,0.09,front+0.23),Vector3(1.4,0.18,0.52))
	var rise := w*0.36
	for row in range(8):
		var fraction := float(row+1)/8.0
		_part("plaster",center,rot,Vector3(0,h+rise*(fraction-0.5/8.0),0),Vector3(w*(1.0-fraction)+0.10,rise/8+0.035,d-0.05))
	var angle := atan2(rise,half)
	var slope := sqrt(rise*rise+half*half)+0.55
	for side in [-1,1]:
		var pitch := -float(side)*angle
		_part(roof,center,rot,Vector3(side*half*0.5,h+rise*0.5+0.13,0),Vector3(slope,0.18,d+0.75),pitch)
		for strip in range(6):
			var t := float(strip)/5.0
			_part("rooftrim",center,rot,Vector3(side*(half*(1.0-t)+0.1),h+rise*t+0.20,0),Vector3(0.06,0.08,d+0.77),pitch)
	_part("rooftrim",center,rot,Vector3(0,h+rise+0.16,0),Vector3(0.24,0.19,d+0.83))
	_part("stone",center,rot,Vector3(half*0.60,h+rise*0.72,-d*0.22),Vector3(0.62,1.65,0.67))
	_part("rooftrim",center,rot,Vector3(half*0.60,h+rise*0.72+0.86,-d*0.22),Vector3(0.79,0.13,0.83))
	# Deep portal surround, wedge-cut voussoirs and individually modeled timber brackets.
	_arch_portal(center,rot,front)
	for side in [-1,1]:
		_part("stone",center,rot,Vector3(side*(half-0.12),0.66,front+0.16),Vector3(0.38,1.32,0.42))
		for course in range(5):
			_part("stone",center,rot,Vector3(side*(half-0.14),0.18+course*0.28,front+0.26),Vector3(0.50 if course%2==0 else 0.35,0.23,0.33))
		_part("wood",center,rot,Vector3(side*(half-0.20),h*0.56,front+0.17),Vector3(0.19,0.83,0.26),float(side)*0.48)
		_part("wood",center,rot,Vector3(side*half*0.60,h*0.49,front+0.20),Vector3(1.05,0.14,0.38))
		for bracket in [-1,1]:
			_part("wood",center,rot,Vector3(side*half*0.60+bracket*0.36,h*0.42,front+0.16),Vector3(0.13,0.46,0.22),bracket*0.28)
	# Staggered small roof tiles along eaves, broken silhouette and weathered chimney collar.
	for n in range(12):
		for side in [-1,1]:
			_part(roof,center,rot,Vector3(side*(half+0.10),h+0.02,-d/2+float(n)*d/11.0),Vector3(0.44,0.12,0.28),-float(side)*angle)
	_part("stone",center,rot,Vector3(half*0.60,h+rise*0.72+0.45,-d*0.22),Vector3(0.73,0.12,0.77))
	var sign := Label3D.new()
	add_child(sign)
	sign.position = center+rot*Vector3(0,2.29,front+0.25)
	sign.rotation.y = yaw
	sign.text = shop
	sign.font_size = 38
	sign.pixel_size = 0.009
	sign.modulate = Color("#edc59a")
	sign.outline_size = 5
	_part("wood",center,rot,Vector3(0,2.29,front+0.16),Vector3(1.90,0.42,0.12))
	_flush_details()
	_register_occluder(start_index, AABB(center+Vector3(-world_size.x/2-0.38,0,-world_size.z/2-0.38),Vector3(world_size.x+0.76,h+rise+0.9,world_size.z+0.76)))


func _crate(p: Vector3, size: float = 0.78) -> void:
	_import_prop("res://art/models/crate/wooden_crate_01.gltf",p,size,rng.randf_range(-0.32,0.32),true)

func _barrel(p: Vector3) -> void:
	_import_prop("res://art/models/barrel/wine_barrel_01.gltf",p,0.88,rng.randf_range(-0.4,0.4),true)

func _tree(p: Vector3, red: bool) -> void:
	_detail("wood",p+Vector3(0,1.2,0),Vector3(0.28,2.4,0.30))
	_collider(p+Vector3(0,0.9,0),Vector3(0.5,1.8,0.5))
	for i in range(7):
		var a := float(i)*TAU/7.0
		var pos := p+Vector3(cos(a)*0.67,2.2+rng.randf_range(0,0.65),sin(a)*0.67)
		_round("redleaf" if red else "leaf",pos,Vector3(1.2,1.0,1.15),true)
	_round("redleaf" if red else "leaf",p+Vector3(0,3.0,0),Vector3(1.5,1.1,1.4),true)

func _stall(center: Vector3, yaw: float, color: String) -> void:
	_flush_details()
	var start_index := get_child_count()
	var rot := Basis(Vector3.UP,yaw)
	for x in [-1,1]:
		for z in [-1,1]:
			_part("wood",center,rot,Vector3(x*1.2,1.15,z*0.63),Vector3(0.13,2.3,0.13))
	_part("cloth",center,rot,Vector3(0,2.25,0),Vector3(2.8,0.13,1.65))
	_part(color,center,rot,Vector3(0,2.04,0.85),Vector3(2.78,0.28,0.10))
	_part("wood",center,rot,Vector3(0,0.83,0.0),Vector3(2.4,0.16,0.95))
	_part("wood",center,rot,Vector3(0,0.35,0.0),Vector3(2.1,0.7,0.78))
	for i in range(5):
		var pos := center+rot*Vector3(-0.8+i*0.4,1.03,0.12)
		_round("pot" if i%2==0 else "amber",pos,Vector3(0.22,0.25,0.22))
	_collider(center+Vector3(0,0.35,0),Vector3(2.1,0.7,0.78),true,yaw)
	_collider(center+Vector3(0,0.83,0),Vector3(2.4,0.16,0.95),true,yaw)
	for x in [-1,1]:
		for z in [-1,1]:
			_collider(center+rot*Vector3(x*1.2,1.15,z*0.63),Vector3(0.13,2.3,0.13),true,yaw)
	_flush_details()
	_register_occluder(start_index,AABB(center+Vector3(-0.9,0,-1.45),Vector3(1.8,2.5,2.9)))

func _register_occluder(first: int, bounds: AABB) -> void:
	# Record original draw state for regression tests. Do not alter materials or shadows.
	var parts: Array[Dictionary] = []
	for i in range(first,get_child_count()):
		var node := get_child(i)
		if node is Label3D:
			parts.append({"node":node,"visible":node.visible})
		elif node is GeometryInstance3D:
			parts.append({"node":node,"original":node.material_override,"shadow":node.cast_shadow})
	occluders.append({"bounds":bounds,"parts":parts})

func _architecture_opaque() -> bool:
	for group in occluders:
		for part in group["parts"]:
			var node: Node3D = part["node"]
			if node is Label3D:
				if node.visible != part["visible"]:
					return false
			elif node.material_override != part["original"] or node.cast_shadow != part["shadow"]:
				return false
	return true

func _wet_road_material(source: StandardMaterial3D) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tint : source_color;
varying vec3 world_pos;
void vertex() { world_pos = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz; }
void fragment() {
	vec2 uv = UV * 25.0;
	vec2 p = world_pos.xz;
	float pattern = sin(p.x*1.55 + sin(p.y*1.30)*1.3) + sin(p.y*2.1 + cos(p.x*0.8)*1.8) + 0.32*sin(p.x*6.0+p.y*4.0);
	float wet = smoothstep(0.85,1.55,pattern);
	ALBEDO = texture(albedo_tex,uv).rgb * tint.rgb * mix(0.96,0.82,wet);
	NORMAL_MAP = texture(normal_tex,uv).rgb;
	NORMAL_MAP_DEPTH = mix(0.48,0.22,wet);
	ROUGHNESS = mix(clamp(texture(rough_tex,uv).r*0.78,0.35,0.85),0.21,wet);
	SPECULAR = mix(0.28,0.47,wet);
}"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("albedo_tex",source.albedo_texture)
	mat.set_shader_parameter("normal_tex",source.normal_texture)
	mat.set_shader_parameter("rough_tex",source.roughness_texture)
	mat.set_shader_parameter("tint",source.albedo_color)
	return mat


func _build_morveth() -> void:
	rng.seed = 1649
	_material("cobble",Color("#626576"),"cobble",0.34,8.0)
	_material("stone",Color("#75716e"),"stone",0.79,2.0)
	_material("plaster",Color("#a3937b"),"plaster",0.91,1.0)
	_material("wood",Color("#59402c"),"wood",0.90,1.0)
	_material("door",Color("#77513a"),"wood",0.86,1.0)
	_material("slate",Color("#404650"),"slate",0.62,2.0)
	_material("redroof",Color("#66433e"),"slate",0.74,2.0)
	_material("rooftrim",Color("#292b31"))
	_material("iron",Color("#35383e"),"",0.54)
	_material("amber",Color("#ffbd65"),"",0.40,1.0,1.6)
	_material("cloth",Color("#7d3436"))
	_material("clothtrim",Color("#b16a49"))
	_material("pot",Color("#a55a3b"))
	_material("leaf",Color("#555f36"))
	_material("redleaf",Color("#78392f"))
	_material("puddle",Color("#333e50"),"",0.14)
	_material("grass",Color("#55573a"))
	_material("ember",Color("#ff6d22"),"",0.4,1.0,2.1)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(78,78)
	floor_mesh.mesh = plane
	var floor_mat := (mats["cobble"] as StandardMaterial3D).duplicate() as StandardMaterial3D
	floor_mat.uv1_scale = Vector3(25,25,1)
	floor_mat.roughness = 0.45
	floor_mesh.material_override = _wet_road_material(floor_mat)
	add_child(floor_mesh)
	_collider(Vector3(0,-0.25,0),Vector3(28,0.5,28),false)
	# Invisible exploration boundaries; visible backdrop architecture continues past them.
	for side in [-1,1]:
		_collider(Vector3(side*13.8,1,0),Vector3(0.5,2,28),false)
		_collider(Vector3(0,1,side*13.8),Vector3(28,2,0.5),false)
	_house(Vector3(0,0,-10),6,5,4.1,0,"redroof","HOSPEDARIA")
	_house(Vector3(-7.8,0,-8.4),5.0,5.8,3.8,0,"slate","CASA DO VIGIA")
	_house(Vector3(-8.2,0,-0.7),5.6,4.2,3.2,PI/2,"slate","FORJA")
	_house(Vector3(8.8,0,-9.4),5.2,5.0,4.4,0,"redroof","ARMAZÉM")
	_house(Vector3(-12,0,6.8),4.8,3.4,2.75,PI/2,"slate","OFÍCIO")
	_stall(Vector3(6.2,0,-1.6),-PI/2,"clothtrim")
	# Roadside masonry, forge hearth, and visible depth in the alleys.
	for i in range(11):
		var x := -13.0+float(i)*2.6
		_detail("stone",Vector3(x,1.3,-14.7),Vector3(2.6,2.6,1.25))
		if i%2 == 0:
			_detail("stone",Vector3(x,3.0,-14.7),Vector3(1.1,0.65,1.45))
	for i in range(7):
		_detail("stone",Vector3(-15,1.2,-9.5+i*3.4),Vector3(1.2,2.4,3.4))
	_detail("stone",Vector3(-5.3,0.44,-2.0),Vector3(1.25,0.88,1.45))
	_detail("iron",Vector3(-5.3,0.93,-2.0),Vector3(1.12,0.15,1.28))
	for i in range(15):
		_detail("ember",Vector3(-5.73+rng.randf()*0.85,1.0+rng.randf()*0.12,-2.4+rng.randf()*0.80),Vector3(0.11,0.10,0.10))
	_collider(Vector3(-5.3,0.6,-2.0),Vector3(1.3,1.2,1.5))
	_detail("wood",Vector3(-5.0,0.31,-0.15),Vector3(0.58,0.62,0.6))
	_detail("iron",Vector3(-5.0,0.69,-0.15),Vector3(1.0,0.18,0.42))
	_collider(Vector3(-5.0,0.31,-0.15),Vector3(0.58,0.62,0.6))
	_collider(Vector3(-5.0,0.69,-0.15),Vector3(1.0,0.18,0.42))
	_lamp(Vector3(-4.5,0,-3.4))
	_lamp(Vector3(3.5,0,-6.3))
	_lamp(Vector3(4.8,0,0.65))
	_lamp(Vector3(-4.1,0,4.4))
	_lamp(Vector3(-5.0,0,-7.4))
	for p in [Vector3(-5.9,0,-4.8),Vector3(4.4,0,-8.4),Vector3(5.5,0,2.1),Vector3(-6.5,0,3.5)]:
		_barrel(p)
	for p in [Vector3(-6.0,0,1.35),Vector3(6.8,0,-3.2),Vector3(7.0,0,3.4),Vector3(-8.8,0,5.1)]:
		_crate(p)
	for p in [Vector3(-6.2,0,-5.8),Vector3(-5.4,0,-6.0),Vector3(4.8,0,-7.3),Vector3(5.5,0,1.4)]:
		_import_prop("res://art/models/pot/planter_pot_clay.gltf",p,0.65,0.4,true)
		_shrub(p+Vector3(0,0.32,0))
	for i in range(36):
		var x := rng.randf_range(-5.5,6.0)
		var z := rng.randf_range(-5.7,9.0)
		# Consume former puddle RNG values to preserve later roadside placement.
		rng.randf_range(0.23,0.9)
		rng.randf_range(0.23,0.9)
	# Organic road edge: small clumps, irregular fallen leaves.
	for i in range(85):
		var x := rng.randf_range(8.0,13.1)*(-1.0 if i%2==0 else 1.0)
		var z := rng.randf_range(-10.0,12.0)
		_detail("grass",Vector3(x,0.08,z),Vector3(0.06,rng.randf_range(0.09,0.22),0.06),Basis(Vector3(0,0,1),rng.randf_range(-0.6,0.6)))
	_flush_details()

func _build_warrior() -> void:
	sprite_manifest = JSON.parse_string(FileAccess.get_file_as_string(WARRIOR_PATH+"manifest-v263.json"))
	var frames := SpriteFrames.new()
	frames.remove_animation("default")
	for action in sprite_manifest["actions"]:
		var spec: Dictionary = sprite_manifest["actions"][action]
		var atlas := load(WARRIOR_PATH+str(spec["atlas"])) as Texture2D
		for i in range(DIRS.size()):
			var clip := StringName(str(action)+"_"+DIRS[i])
			var info: Dictionary = spec["direction_frames"][DIRS[i]]
			frames.add_animation(clip)
			frames.set_animation_speed(clip, 10.0)
			frames.set_animation_loop(clip, bool(spec["loop"]))
			for j in range(int(info["count"])):
				var frame_texture := AtlasTexture.new()
				frame_texture.atlas = atlas
				if info.has("start_index"):
					var index := int(info["start_index"])+j
					frame_texture.region = Rect2((index%8)*192,(index/8)*192,192,192)
				else:
					frame_texture.region = Rect2(i*192,j*192,192,192)
				frame_texture.filter_clip = true
				frames.add_frame(clip, frame_texture, float(info["durations_ms"][j])/100.0)
	warrior = AnimatedSprite3D.new()
	warrior.name = "WarriorV26"
	warrior.sprite_frames = frames
	# Upright depth plane: do not tilt toward the orthographic camera.
	# Compensate the camera foreshortening to retain the approved apparent height.
	warrior.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	warrior.rotation.y = atan2(CAMERA_OFFSET.x,CAMERA_OFFSET.z)
	var elevation_cos := Vector2(CAMERA_OFFSET.x,CAMERA_OFFSET.z).length()/CAMERA_OFFSET.length()
	warrior.scale.y = 1.0/elevation_cos
	warrior.pixel_size = 0.0115
	warrior.offset = Vector2(0,77)
	warrior.position.y = -0.06
	warrior.shaded = false
	warrior.modulate = Color(1.10,1.07,1.02,1.0)
	warrior.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	warrior.alpha_scissor_threshold = 0.52
	warrior.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	warrior.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	player.add_child(warrior)
	warrior.animation_finished.connect(_animation_finished)
	warrior.frame_changed.connect(_on_warrior_frame)
	_set_animation("idle")
	# Ground-level contact shadow, independent of billboarding.
	shadow = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(0.80,0.56)
	shadow.mesh = plane
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([Color(0.03,0.02,0.02,0.77),Color(0.03,0.02,0.02,0.0)])
	var tex := GradientTexture2D.new()
	tex.gradient = gradient
	tex.width = 64
	tex.height = 64
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5,0.5)
	tex.fill_to = Vector2(1,0.5)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = tex
	shadow.material_override = mat
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	player.add_child(shadow)
	shadow.position.y = -0.046

func _direction_name(direction: Vector3) -> String:
	var right := camera.global_transform.basis.x
	var forward := -camera.global_transform.basis.z
	right.y = 0.0
	forward.y = 0.0
	var x := direction.dot(right.normalized())
	var y := -direction.dot(forward.normalized())
	return DIRS[posmod(roundi(atan2(-x,y)/(PI/4.0)),8)]

func _set_animation(action: String) -> void:
	var clip := StringName(action+"_"+facing)
	var locomotion := action in ["walk","run"]
	if warrior.animation == clip and visual_action == action:
		if locomotion or warrior.is_playing() or action in ["idle","death"]:
			return
	visual_action = action
	warrior.play(clip)
	if locomotion or action == "idle":
		warrior.pause()
		if action == "idle":
			warrior.set_frame_and_progress(0,0.0)
			_update_foot_anchor()

func _update_foot_anchor() -> void:
	var info: Dictionary = sprite_manifest["actions"][visual_action]["direction_frames"][facing]
	var anchors: Array = info["anchor_y"]
	if visual_action != "death" and warrior.frame < anchors.size():
		warrior.offset.y = float(anchors[warrior.frame])-96.0

func _on_warrior_frame() -> void:
	if warrior == null:
		return
	_update_foot_anchor()
	if locked_action == "attack" and not attack_contact_done:
		var impact := int(sprite_manifest["actions"]["attack"]["direction_frames"][facing]["impact_frame"])
		if warrior.frame >= impact:
			_resolve_attack()

func _trigger_action(action: String) -> void:
	if not locked_action.is_empty():
		if locked_action == "attack" and action == "attack":
			attack_buffered = true
		return
	locked_action = action
	attack_contact_done = false
	motion_velocity = Vector3.ZERO
	route.clear()
	marker.hide()
	_set_animation(action)

func _animation_finished() -> void:
	if locked_action == "death":
		return
	var chain := locked_action == "attack" and attack_buffered
	locked_action = ""
	attack_buffered = false
	_set_animation("idle")
	if chain:
		_trigger_action("attack")

func _build_practice_target() -> void:
	# Reversible technical training prop, not permanent architecture or enemy art.
	practice_body = StaticBody3D.new()
	practice_body.position = PRACTICE_POS
	add_child(practice_body)
	practice_shape = CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 0.34
	cylinder.height = 1.65
	practice_shape.shape = cylinder
	practice_shape.position.y = 0.825
	practice_body.add_child(practice_shape)
	practice_mesh = Node3D.new()
	practice_body.add_child(practice_mesh)
	_box(practice_mesh,Vector3(0,0.10,0),Vector3(0.85,0.20,0.85),Color("#39312b"))
	_box(practice_mesh,Vector3(0,0.86,0),Vector3(0.22,1.50,0.25),Color("#6b5034"))
	_box(practice_mesh,Vector3(0,1.12,0),Vector3(0.78,0.40,0.34),Color("#7b623c"))
	_box(practice_mesh,Vector3(0,1.58,0),Vector3(0.32,0.36,0.31),Color("#908066"))
	for y in [0.99,1.13,1.24]:
		_box(practice_mesh,Vector3(0,y,0),Vector3(0.80,0.035,0.36),Color("#423726"))
	practice_label = Label3D.new()
	practice_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	practice_label.font_size = 28
	practice_label.pixel_size = 0.0075
	practice_label.outline_size = 7
	practice_label.position.y = 2.0
	practice_body.add_child(practice_label)
	# One brief contact flash, no dynamic point light.
	attack_fx = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.10
	sphere.height = 0.20
	sphere.radial_segments = 8
	sphere.rings = 4
	attack_fx.mesh = sphere
	var flash := StandardMaterial3D.new()
	flash.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash.albedo_color = Color("#ffd9a0")
	attack_fx.material_override = flash
	add_child(attack_fx)
	attack_fx.hide()
	_set_practice(false)

func _set_practice(active: bool) -> void:
	if practice_active:
		for i in range(practice_cells.size()):
			grid.set_point_solid(practice_cells[i],practice_grid_previous[i])
	practice_cells.clear()
	practice_grid_previous.clear()
	practice_active = active
	practice_body.visible = active
	practice_shape.set_deferred("disabled",not active)
	practice_hp = PRACTICE_MAX_HP
	practice_mesh.rotation = Vector3.ZERO
	if active:
		var center := _nearest_cell(PRACTICE_POS)
		for x in range(-1,2):
			for z in range(-1,2):
				var cell := center+Vector2i(x,z)
				practice_cells.append(cell)
				practice_grid_previous.append(grid.is_point_solid(cell))
				grid.set_point_solid(cell,true)
	_update_practice_label()

func _update_practice_label() -> void:
	if practice_label == null:
		return
	var remaining := "●".repeat(practice_hp)+"○".repeat(PRACTICE_MAX_HP-practice_hp)
	practice_label.text = "TREINO  "+remaining if practice_hp > 0 else "TREINO CONCLUÍDO"

func _resolve_attack() -> void:
	if attack_contact_done:
		return
	attack_contact_done = true
	if not practice_active or practice_hp <= 0:
		return
	var to_target := PRACTICE_POS-player.position
	to_target.y = 0.0
	if to_target.length() > ATTACK_REACH or to_target.normalized().dot(_facing_vector(facing)) < 0.55:
		return
	practice_hp -= 1
	successful_hits += 1
	practice_flash = 0.22
	attack_fx_time = 0.10
	attack_fx.position = PRACTICE_POS+Vector3(0,1.10,0)
	attack_fx.show()
	_update_practice_label()
	print("V26_HIT target hp=",practice_hp," direction=",facing)

func _update_combat_fx(delta: float) -> void:
	if attack_fx_time > 0.0:
		attack_fx_time -= delta
		attack_fx.scale = Vector3.ONE*maxf(0.15,attack_fx_time/0.10)
		if attack_fx_time <= 0.0:
			attack_fx.hide()
	if practice_flash > 0.0:
		practice_flash = maxf(0.0,practice_flash-delta)
		practice_mesh.rotation.z = sin(practice_flash*20.0)*practice_flash*0.65
	else:
		practice_mesh.rotation.z = lerpf(practice_mesh.rotation.z,0.0,minf(delta*16.0,1.0))

func _update_hero_light(delta: float) -> void:
	# Tint the pre-lit raster subtly according to nearby warm lights; no new GPU lights.
	var warm := 0.0
	for lamp in torchlights:
		var dist := (lamp.position-player.position).length()
		warm = maxf(warm,clampf(1.0-dist/5.5,0.0,1.0))
	var shade := Color(1.06,1.05,1.05).lerp(Color(1.20,1.09,0.91),warm)
	warrior.modulate = warrior.modulate.lerp(shade,minf(delta*7.0,1.0))
	var stretch := 1.08 if visual_action == "run" else 1.0
	shadow.scale = shadow.scale.lerp(Vector3(stretch,1.0,1.0),minf(delta*12.0,1.0))

func _build_atmosphere() -> void:
	# Small batched embers above the forge; one draw call, no dynamic lights or scripts per ember.
	var mesh := SphereMesh.new()
	mesh.radius = 0.024
	mesh.height = 0.048
	mesh.radial_segments = 5
	mesh.rings = 3
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color("#ec9148")
	mesh.material = material
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = mesh
	multi.instance_count = 8
	embers = MultiMeshInstance3D.new()
	embers.multimesh = multi
	embers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(embers)
	for i in range(8):
		ember_motion.append(Vector3(float(i)*0.17,0.45+float(i%3)*0.13,0.14+float(i%2)*0.1))
	_update_atmosphere()

func _update_atmosphere() -> void:
	for i in range(ember_motion.size()):
		var seed := ember_motion[i]
		var phase := fposmod(elapsed*seed.y+seed.x,1.0)
		var pos := Vector3(-5.3+sin(phase*6.0+i)*seed.z,1.0+phase*1.35,-2.0+cos(i*1.7+phase*4.0)*0.32)
		var scale := Vector3.ONE*maxf(0.15,sin(phase*PI))
		embers.multimesh.set_instance_transform(i,Transform3D(Basis.from_scale(scale),pos))

func _save_capture(file_name: String) -> bool:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image().save_png("res://captures/"+file_name) == OK

func _capture() -> void:
	set_physics_process(false)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://captures"))
	hud.get_parent().hide()
	warrior.pause()
	warrior.set_frame_and_progress(0,0.0)
	var ok := await _save_capture("wide.png")
	camera.size = 7.0
	ok = (await _save_capture("detail.png")) and ok
	var start := player.position
	var direction := (camera.global_transform.basis.x*-1.0+camera.global_transform.basis.z).normalized()
	direction.y = 0.0
	direction = direction.normalized()
	for action in ["idle","walk","run","attack","hit","death"]:
		player.position = start
		camera.position = player.position+CAMERA_OFFSET
		_set_animation(action)
		warrior.pause()
		var count := warrior.sprite_frames.get_frame_count(warrior.animation)
		for frame in range(count):
			if action in ["walk","run"]:
				player.position = start+direction*float(frame)*0.20
				camera.position = player.position+CAMERA_OFFSET
			warrior.set_frame_and_progress(frame,0)
			ok = (await _save_capture("%s_%02d.png" % [action,frame])) and ok
	print("V25_CAPTURE: ",ok)
	get_tree().quit(0 if ok else 1)

func _mesh_bounds(node: Node3D, root: Node3D) -> AABB:
	var bounds := AABB()
	var has_bounds := false
	if node is MeshInstance3D and node.mesh != null:
		bounds = (root.global_transform.affine_inverse()*node.global_transform)*node.get_aabb()
		has_bounds = true
	for child in node.get_children():
		if child is Node3D:
			var other := _mesh_bounds(child,root)
			if other.size.length_squared() > 0.000001:
				bounds = bounds.merge(other) if has_bounds else other
				has_bounds = true
	return bounds

func _import_prop(path: String, p: Vector3, height: float, yaw: float, solid: bool = false) -> void:
	var res := load(path) as PackedScene
	if res == null:
		push_error("Missing art asset "+path)
		return
	var holder := Node3D.new()
	add_child(holder)
	var model := res.instantiate() as Node3D
	holder.add_child(model)
	var box := _mesh_bounds(model,holder)
	if box.size.y > 0.001:
		var factor := height/box.size.y
		model.scale *= factor
		model.position -= Vector3(box.get_center().x,box.position.y,box.get_center().z)*factor
	holder.position = p
	holder.rotation.y = yaw
	if solid:
		var fitted := _mesh_bounds(model,holder)
		if fitted.size.length_squared() > 0.001:
			prop_colliders.append(_collider(holder.to_global(fitted.get_center()),fitted.size,true,yaw))

func _shrub(p: Vector3) -> void:
	for j in range(7):
		var angle := float(j)*TAU/7.0
		var pos := p+Vector3(cos(angle)*0.21,0.15+rng.randf()*0.21,sin(angle)*0.21)
		_round("leaf",pos,Vector3(0.30,0.26,0.25),true)

# Original extruded wedge mesh for the masonry arch. All surfaces have UV and normals.
func _arch_portal(center: Vector3, rot: Basis, front: float) -> void:
	var inner := 0.54
	var outer := 0.78
	var spring := 1.49
	var mat := (mats["stone"] as StandardMaterial3D).duplicate() as StandardMaterial3D
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.uv1_scale = Vector3(1.0,1.0,1.0)
	for side in [-1,1]:
		for level in range(5):
			_part("stone",center,rot,Vector3(side*0.66,0.15+level*0.30,front+0.25),Vector3(0.28,0.275,0.34))
	for i in range(11):
		var a := float(i)*PI/11.0+0.018
		var b := float(i+1)*PI/11.0-0.018
		var polygon := [
			Vector2(cos(a)*inner,spring+sin(a)*inner),
			Vector2(cos(a)*outer,spring+sin(a)*outer),
			Vector2(cos(b)*outer,spring+sin(b)*outer),
			Vector2(cos(b)*inner,spring+sin(b)*inner)]
		var mesh := _extrude_quad(polygon,0.31)
		var item := MeshInstance3D.new()
		item.mesh = mesh
		item.material_override = mat
		add_child(item)
		item.position = center+rot*Vector3(0,0,front+0.27)
		item.basis = rot
	# Wooden head fills arch interior; layered trapezoid strips do not protrude through masonry.
	for i in range(9):
		var x := -0.46+float(i)*0.115
		var height := sqrt(maxf(0.0,0.50*0.50-x*x))
		_part("door",center,rot,Vector3(x,spring+height/2.0,front+0.19),Vector3(0.112,height,0.09))

func _extrude_quad(points: Array, depth: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var vertices: Array[Vector3] = []
	for side in [-1,1]:
		for point in points:
			vertices.append(Vector3(point.x,point.y,side*depth/2))
	var faces := [[0,1,2,3],[7,6,5,4],[0,4,5,1],[1,5,6,2],[2,6,7,3],[3,7,4,0]]
	for f in faces:
		for k in [0,1,2,0,2,3]:
			var uv := Vector2(0,0) if k==0 else (Vector2(1,0) if k==1 else (Vector2(1,1) if k==2 else Vector2(0,1)))
			st.set_uv(uv)
			st.add_vertex(vertices[f[k]])
	st.generate_normals()
	st.generate_tangents()
	return st.commit()


# This model is used exclusively in the explicit recording mode; the approved sprite
# stays in normal gameplay. The lab controller evaluates the imported anatomical rig.
func _init_rig_lab() -> void:
	var model := load("res://art/rig/Guerreiro-Rig-Prototipo.glb") as PackedScene
	rig_lab = model.instantiate() as Node3D
	player.add_child(rig_lab)
	rig_lab.position.y = -player.position.y
	rig_lab_player = rig_lab.find_child("AnimationPlayer",true,false) as AnimationPlayer
	rig_lab_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	rig_lab_player.play("Run_Grounded_270cms")
	rig_lab_player.advance(0.0)
	warrior.hide()

func _update_rig_lab(actual: Vector3) -> void:
	var distance := actual.length()
	if distance > 0.0008:
		rig_lab.rotation.y = atan2(actual.x,actual.z)
		rig_lab_seen[_direction_name(actual)] = true
		rig_lab_phase = fposmod(rig_lab_phase + distance/2.7,0.8)
		rig_lab_player.seek(rig_lab_phase,true)
		rig_lab_player.advance(0.0)
