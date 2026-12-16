extends Node3D
# V1: neutral graybox, not final artwork.
const SPEED := 4.8
const CELL := 0.5
const LIMIT := 9.5
const CAMERA_OFFSET := Vector3(12.0, 12.0, 12.0)
var player: CharacterBody3D
var avatar: Node3D
var left_leg: MeshInstance3D
var right_leg: MeshInstance3D
var camera: Camera3D
var marker: MeshInstance3D
var hud: Label
var grid := AStarGrid2D.new()
var route := PackedVector3Array()
var goal := Vector3.ZERO
var zoom := 16.0
var stride := 0.0
var test_mode := false
var blocks: Array[Rect2] = []

func _ready() -> void:
	test_mode = "--self-test" in OS.get_cmdline_user_args()
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#222830")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("#bed0e1")
	env.environment.ambient_light_energy = 0.65
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -38, 0)
	sun.light_energy = 0.9
	sun.shadow_enabled = true
	add_child(sun)
	_solid(Vector3(0,-0.22,0), Vector3(21,0.44,21), Color("#424951"), false)
	for i in range(-10,11):
		_box(self,Vector3(i,0.003,0),Vector3(0.018,0.006,20),Color("#555e67"))
		_box(self,Vector3(0,0.004,i),Vector3(20,0.006,0.018),Color("#555e67"))
	_solid(Vector3(-10.25,0.65,0), Vector3(0.5,1.3,21), Color("#77818a"), false)
	_solid(Vector3(10.25,0.65,0), Vector3(0.5,1.3,21), Color("#77818a"), false)
	_solid(Vector3(0,0.65,-10.25), Vector3(20,1.3,0.5), Color("#77818a"), false)
	_solid(Vector3(0,0.65,10.25), Vector3(20,1.3,0.5), Color("#77818a"), false)
	_solid(Vector3(0,0.9,0), Vector3(2.4,1.8,3.3), Color("#687682"))
	_solid(Vector3(-5,0.6,-3.5), Vector3(2.8,1.2,1.4), Color("#687682"))
	_solid(Vector3(5,0.75,3.5), Vector3(1.4,1.5,3.0), Color("#687682"))
	_solid(Vector3(4,0.6,-5), Vector3(3,1.2,1.4), Color("#687682"))
	_solid(Vector3(-4,0.65,5), Vector3(2,1.3,2), Color("#687682"))
	_build_grid()
	player = CharacterBody3D.new()
	player.name = "Player"
	player.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	add_child(player)
	player.position = Vector3(-5,0.06,0)
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.34
	capsule.height = 1.5
	shape.shape = capsule
	shape.position.y = 0.8
	player.add_child(shape)
	avatar = Node3D.new()
	player.add_child(avatar)
	_box(avatar,Vector3(0,0.98,0),Vector3(0.56,0.68,0.34),Color("#43b4a6"))
	_box(avatar,Vector3(0,1.49,0),Vector3(0.35,0.36,0.35),Color("#c9d3d6"))
	left_leg = _box(avatar,Vector3(-0.15,0.33,0),Vector3(0.22,0.62,0.27),Color("#263840"))
	right_leg = _box(avatar,Vector3(0.15,0.33,0),Vector3(0.22,0.62,0.27),Color("#263840"))
	_box(avatar,Vector3(0,1.17,-0.21),Vector3(0.18,0.18,0.10),Color("#e4b768"))
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = zoom
	add_child(camera)
	camera.position = player.position + CAMERA_OFFSET
	camera.look_at(player.position)
	camera.current = true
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
	grid.region = Rect2i(-19,-19,39,39)
	grid.cell_size = Vector2(CELL,CELL)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	for x in range(-19,20):
		for z in range(-19,20):
			for rect in blocks:
				if rect.has_point(Vector2(x*CELL,z*CELL)):
					grid.set_point_solid(Vector2i(x,z))
					break

func _nearest_cell(pos: Vector3) -> Vector2i:
	var id := Vector2i(clampi(roundi(pos.x/CELL),-19,19),clampi(roundi(pos.z/CELL),-19,19))
	if not grid.is_point_solid(id):
		return id
	var best := id
	var best_dist := INF
	for x in range(-19,20):
		for z in range(-19,20):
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
			zoom = clampf(zoom-1.5,8.0,23.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = clampf(zoom+1.5,8.0,23.0)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			var point: Variant = Plane(Vector3.UP,0.0).intersects_ray(camera.project_ray_origin(event.position),camera.project_ray_normal(event.position))
			if point is Vector3:
				_set_target(point)
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_R:
			_reset_player()

func _reset_player() -> void:
	player.position = Vector3(-5,0.06,0)
	player.velocity = Vector3.ZERO
	route.clear()
	marker.hide()
	zoom = 16.0
	camera.position = player.position + CAMERA_OFFSET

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

func _route_direction(delta: float) -> Vector3:
	while not route.is_empty():
		var diff := route[0]-player.position
		diff.y = 0.0
		if diff.length() <= 0.10:
			route.remove_at(0)
		else:
			return diff.normalized()*minf(1.0,diff.length()/(SPEED*delta))
	marker.hide()
	return Vector3.ZERO

func _physics_process(delta: float) -> void:
	if test_mode:
		return
	var direction := _keyboard_direction()
	if direction.length_squared() > 0.0:
		route.clear()
		marker.hide()
	else:
		direction = _route_direction(delta)
	player.velocity = direction*SPEED
	player.move_and_slide()
	if direction.length_squared() > 0.001:
		avatar.rotation.y = lerp_angle(avatar.rotation.y,atan2(-direction.x,-direction.z),minf(delta*12.0,1.0))
		stride += player.get_real_velocity().length()*delta*3.8
		left_leg.rotation.x = sin(stride)*0.45
		right_leg.rotation.x = -left_leg.rotation.x
	else:
		left_leg.rotation.x = lerpf(left_leg.rotation.x,0.0,minf(delta*12.0,1.0))
		right_leg.rotation.x = -left_leg.rotation.x
	camera.position = camera.position.lerp(player.position+CAMERA_OFFSET,1.0-exp(-delta*8.0))
	camera.size = lerpf(camera.size,zoom,1.0-exp(-delta*10.0))
	hud.text = "ETERNAL DAMNATION  |  V1 · ARENA TÉCNICA\nWASD / setas: mover   •   Clique: destino   •   Roda: zoom   •   R: reiniciar\nFPS: %d   |   Zoom: %.1f   |   %s" % [Engine.get_frames_per_second(),camera.size,"Em rota" if not route.is_empty() else "Livre"]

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
	_set_target(Vector3(5,0,0))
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
	for frame in range(220):
		var direction := _route_direction(1.0/60.0)
		player.velocity = direction*SPEED
		player.move_and_slide()
		await get_tree().physics_frame
		if route.is_empty():
			break
	if player.position.distance_to(Vector3(5,0.06,0)) > 0.25:
		push_error("V1_TEST: route did not arrive: "+str(player.position))
		get_tree().quit(1)
		return
	player.position = Vector3(-2,0.06,0)
	await get_tree().physics_frame
	for frame in range(25):
		player.velocity = Vector3(5,0,0)
		player.move_and_slide()
		await get_tree().physics_frame
	if player.position.x > -1.50:
		push_error("V1_TEST: collision failed")
		get_tree().quit(1)
		return
	if camera.projection != Camera3D.PROJECTION_ORTHOGONAL:
		get_tree().quit(1)
		return
	print("V1_TEST PASS: pathfinding, navigation arrival, physical collision, orthographic camera")
	get_tree().quit(0)
