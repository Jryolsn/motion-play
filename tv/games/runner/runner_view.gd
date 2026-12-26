extends Node3D
## The runner's 3D world seen through the player's eyes: track, scenery, obstacles and
## pickups from a RunnerCourse, plus the speed effects (FOV, bob, shake, particles).
## The player stays at z = 0 looking down -z; the world slides past.

const LW := RunnerCourse.LANE_WIDTH
const EYE := 1.6
const DUCK_EYE := 0.85
const FOV_SLOW := 70.0
const FOV_FAST := 96.0
const TRACK_LENGTH := 160.0
## Track texture repeats every this many meters.
const TILE := 4.0
const BUILDINGS := 28
const BUILDING_GAP := 9.0
const LAMPS := 14
const LAMP_GAP := 18.0
const MOBILE_3D_SCALE := 0.7
## Coins closer than this fly towards the player while the magnet is on.
const MAGNET_PULL := 14.0

var environment: Environment
var _sky: Gradient
var _sky_step := -1
var camera: Camera3D

var _course: RunnerCourse
var _things := {}
var _meshes := {}
var _track_mat: StandardMaterial3D
var _buildings: Array[MeshInstance3D] = []
var _building_at: Array[float] = []
var _lamps: Array[Node3D] = []
var _rng := RandomNumberGenerator.new()
var _bob := 0.0
var _duck := 0.0
## Short dip of the view when landing from a jump.
var _land := 0.0
var _was_jumping := false
var _trauma := 0.0
var _fov := FOV_SLOW
var _time := 0.0
var _speed_lines: CPUParticles3D
var _arms: Array[Node3D] = []
## Punch animation per arm (left, right), 1 at the punch and down to 0.
var _punch_t: Array[float] = [0.0, 0.0]
var _wall_shake := 0.0


func _init() -> void:
	_rng.seed = 11
	_build_environment()
	_build_track()
	_build_scenery()
	_build_meshes()
	camera = Camera3D.new()
	camera.fov = FOV_SLOW
	camera.far = 140.0
	add_child(camera)
	_speed_lines = _make_speed_lines()
	camera.add_child(_speed_lines)
	camera.add_child(_make_sky())
	for side in [-1, 1]:
		var arm := Node3D.new()
		_part(arm, "arm", Vector3(0, 0, 0.2))
		_part(arm, "fist", Vector3(0, 0, -0.1))
		camera.add_child(arm)
		_arms.append(arm)


func _ready() -> void:
	camera.make_current()
	# The TV GPU is weak: render the 3D world at lower resolution, the HUD stays sharp.
	if OS.has_feature("mobile"):
		get_viewport().scaling_3d_scale = MOBILE_3D_SCALE


func _exit_tree() -> void:
	get_viewport().scaling_3d_scale = 1.0


## Starts showing a new course.
func reset(course: RunnerCourse) -> void:
	_course = course
	for node in _things.values():
		node.queue_free()
	_things.clear()
	_trauma = 0.0
	# Buildings sit at absolute track positions; a new course starts at 0 again.
	for i in _building_at.size():
		_building_at[i] = i * BUILDING_GAP * 0.5
	_bob = 0.0
	_duck = 0.0
	_land = 0.0
	_was_jumping = false
	_wall_shake = 0.0
	_punch_t = [0.0, 0.0]


## Per frame: places everything for the course's state. running drives the effects.
func show_course(course: RunnerCourse, delta: float, running: bool) -> void:
	_course = course
	_time += delta
	var sf := course.speed_factor() if running else 0.0
	_place_things(course)
	_place_scenery(course.distance)
	_track_mat.uv1_offset.y = -fmod(course.distance / TILE, 1.0)

	# Camera: lane, jump, duck, step bob, roll into lane switches and shake on hits.
	_duck = move_toward(_duck, 1.0 if course.ducking else 0.0, delta * 7.0)
	if _was_jumping and not course.jumping():
		_land = 1.0
	_was_jumping = course.jumping()
	_land = maxf(_land - delta * 5.0, 0.0)
	# Ease the lane switch so the view glides instead of sliding at a constant speed.
	var lane_from := floorf(course.player_x)
	var lane_x := lane_from + smoothstep(0.0, 1.0, course.player_x - lane_from)
	if running:
		_bob += delta * PI * course.speed / 4.0
	var bob := sin(_bob) * lerpf(0.03, 0.075, sf) if running else 0.0
	_trauma = maxf(_trauma - delta * 1.6, 0.0)
	var shake := _trauma * _trauma
	var jitter := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), 0) * shake * 0.25
	camera.position = Vector3(lane_x * LW, lerpf(EYE, DUCK_EYE, _duck) + course.height + absf(bob) - sin(_land * PI) * 0.12, 0) + jitter
	camera.rotation = Vector3(
		-0.06 - course.height * 0.05 - _duck * 0.06 + _rng.randf_range(-1, 1) * shake * 0.04,
		0.0,
		(course.player_x - course.lane_target) * 0.05 + sin(_bob * 0.5) * 0.008 * sf
	)
	# Faster feels wider, with a little extra kick while sprinting.
	_fov = lerpf(_fov, lerpf(FOV_SLOW, FOV_FAST, sf * sf), 1.0 - exp(-delta * 4.0))
	camera.fov = _fov
	_wall_shake = maxf(_wall_shake - delta * 4.0, 0.0)
	_place_arms(delta, running, sf)
	_speed_lines.emitting = sf > 0.3
	_speed_lines.color = Color(1.0, 0.85, 0.3) if course.turbo > 0.0 else Color.WHITE
	_speed_lines.speed_scale = 0.6 + sf * 1.4
	environment.fog_density = lerpf(0.012, 0.018, sf)
	_tint_sky(course.distance)


func on_event(event: String, course: RunnerCourse) -> void:
	var here := Vector3(course.player_x * LW, 1.0, -2.5)
	match event:
		"hit":
			_trauma = 1.0
			_burst(here + Vector3(0, -0.3, -1.0), Color(0.9, 0.9, 0.9), 22, 6.0)
		"smash":
			_trauma = maxf(_trauma, 0.45)
			_burst(here + Vector3(0, -0.4, -2.5), Color(0.6, 0.38, 0.18), 28, 7.0)
		"coin":
			_burst(here + Vector3(0, 0.1, -0.5), Color(1.0, 0.85, 0.2), 8, 3.0, 0.05)
		"gem", "heart", "magnet", "turbo":
			_burst(here + Vector3(0, 0.3, -0.5), Color(0.4, 1.0, 0.7), 20, 4.0, 0.07)
		"jump":
			_trauma = maxf(_trauma, 0.1)
		"punch", "smash":
			_punch_t[0 if course.last_punch_side < 0 else 1] = 1.0
		"barrier_hit":
			_punch_t[0 if course.last_punch_side < 0 else 1] = 1.0
			_wall_shake = 1.0
			_trauma = maxf(_trauma, 0.25)
			_burst(here + Vector3(0, 0.2, -1.0), Color(0.65, 0.3, 0.2), 14, 4.0)
		"barrier_break":
			_trauma = 1.0
			_burst(here + Vector3(0, 0.3, -1.5), Color(0.65, 0.3, 0.2), 60, 9.0, 0.2)


## Arms swing with the steps while running; a punch shoots that arm forward.
func _place_arms(delta: float, running: bool, sf: float) -> void:
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		_punch_t[i] = maxf(_punch_t[i] - delta * 4.0, 0.0)
		var swing := sin(_bob + i * PI) * lerpf(0.04, 0.1, sf) if running else 0.0
		var reach := sin(_punch_t[i] * PI)
		_arms[i].position = Vector3(side * lerpf(0.38, 0.14, reach), -0.42 + swing + reach * 0.2,
			-0.55 - reach * 0.45 + swing * 0.5)
		_arms[i].rotation = Vector3(0.25 - reach * 0.25, -side * 0.15 * (1.0 - reach), 0)


func _place_things(course: RunnerCourse) -> void:
	var seen := {}
	for thing in course.things:
		if thing.done and (RunnerCourse.is_pickup(thing.kind) or thing.smashed):
			continue
		var z := course.ahead(thing)
		if z > TRACK_LENGTH * 0.6:
			continue
		seen[thing.id] = true
		var node: Node3D = _things.get(thing.id)
		if node == null:
			node = _make_thing(thing)
			_things[thing.id] = node
			add_child(node)
		node.position = Vector3(thing.lane * LW, 0.0, -z - thing.length * 0.5)
		if thing.kind == RunnerCourse.Kind.BARRIER:
			for i in node.get_child_count() - 1:
				node.get_child(i + 1).visible = i < thing.hits
			if _wall_shake > 0.0:
				node.position.x += _rng.randf_range(-1, 1) * _wall_shake * 0.08
		if RunnerCourse.is_pickup(thing.kind):
			node.position.y = 2.2 if thing.high else 1.0
			node.position.y += sin(_time * 3.0 + thing.id) * 0.08
			# With the magnet, coins ahead fly in towards the player.
			if course.magnet > 0.0 and thing.kind == RunnerCourse.Kind.COIN and z < MAGNET_PULL and z > 0.0:
				var pull := smoothstep(0.0, 1.0, 1.0 - z / MAGNET_PULL)
				node.position.x = lerpf(node.position.x, course.player_x * LW, pull)
				node.position.y = lerpf(node.position.y, EYE - 0.3, pull)
				node.position.z = lerpf(node.position.z, -1.0, pull * pull)
			node.rotation.y = _time * 3.0 + thing.id
	for id in _things.keys():
		if not seen.has(id):
			_things[id].queue_free()
			_things.erase(id)


func _make_thing(thing: RunnerCourse.Thing) -> Node3D:
	var root := Node3D.new()
	match thing.kind:
		RunnerCourse.Kind.HURDLE:
			_part(root, "hurdle_bar", Vector3(0, 0.62, 0))
			_part(root, "hurdle_leg", Vector3(-0.62, 0.32, 0))
			_part(root, "hurdle_leg", Vector3(0.62, 0.32, 0))
		RunnerCourse.Kind.BAR:
			_part(root, "bar_beam", Vector3(0, 1.3, 0))
			_part(root, "bar_post", Vector3(-0.72, 0.85, 0))
			_part(root, "bar_post", Vector3(0.72, 0.85, 0))
		RunnerCourse.Kind.WALL:
			var body := _part(root, "bus", Vector3(0, 1.55, 0))
			body.scale.z = thing.length
			var windows := _part(root, "bus_windows", Vector3(0, 2.05, 0))
			windows.scale.z = thing.length * 1.001
			var front := thing.length * 0.5 + 0.01
			_part(root, "bus_front", Vector3(0, 2.0, front))
			_part(root, "bus_light", Vector3(-0.45, 0.75, front))
			_part(root, "bus_light", Vector3(0.45, 0.75, front))
			for z in [front - 1.0, -front + 1.0]:
				_part(root, "bus_wheel", Vector3(0, 0.42, z)).rotation.z = PI / 2
		RunnerCourse.Kind.BARRIER:
			_part(root, "barrier", Vector3(-thing.lane * LW, 1.6, 0))
			var rng := RandomNumberGenerator.new()
			rng.seed = thing.id
			for i in RunnerCourse.BARRIER_HITS - 1:
				var crack := _part(root, "crack", Vector3(rng.randf_range(-2.8, 2.8), rng.randf_range(0.6, 2.8), 0))
				crack.rotation.z = rng.randf_range(-1.2, 1.2)
				crack.scale.y = rng.randf_range(0.6, 1.6)
				crack.visible = false
		RunnerCourse.Kind.CRATE:
			_part(root, "crate", Vector3(0, 0.55, 0))
		RunnerCourse.Kind.COIN:
			_part(root, "coin", Vector3.ZERO).rotation.x = PI / 2
		RunnerCourse.Kind.GEM:
			_part(root, "gem", Vector3.ZERO)
		RunnerCourse.Kind.HEART:
			_part(root, "heart", Vector3(-0.13, 0.08, 0))
			_part(root, "heart", Vector3(0.13, 0.08, 0))
			_part(root, "heart_tip", Vector3(0, -0.1, 0)).rotation.z = PI / 4
		RunnerCourse.Kind.MAGNET:
			_part(root, "magnet", Vector3.ZERO).rotation.x = PI / 2
		RunnerCourse.Kind.STAR:
			_part(root, "star", Vector3.ZERO)
			_part(root, "star", Vector3.ZERO).rotation.y = PI / 4
	return root


func _part(root: Node3D, mesh_name: String, at: Vector3) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.mesh = _meshes[mesh_name]
	mesh.position = at
	root.add_child(mesh)
	return mesh


func _place_scenery(distance: float) -> void:
	for i in _buildings.size():
		if _building_at[i] - distance < -12.0:
			_building_at[i] += BUILDINGS * BUILDING_GAP * 0.5
			_shape_building(_buildings[i])
		_buildings[i].position.z = -(_building_at[i] - distance)
	for i in _lamps.size():
		var at := fmod(i * LAMP_GAP - distance, LAMPS * LAMP_GAP)
		if at < -12.0:
			at += LAMPS * LAMP_GAP
		_lamps[i].position.z = -at


func _burst(at: Vector3, color: Color, amount: int, speed: float, size := 0.12) -> void:
	var p := CPUParticles3D.new()
	var box := BoxMesh.new()
	box.size = Vector3.ONE * size
	var mat := _new_mat()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color * 0.4
	box.material = mat
	p.mesh = box
	p.amount = amount
	p.one_shot = true
	p.explosiveness = 1.0
	p.lifetime = 0.8
	p.direction = Vector3(0, 1, 0.3)
	p.spread = 70.0
	p.initial_velocity_min = speed * 0.5
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -12, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.4
	p.position = at
	add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)


func _make_speed_lines() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	var line := BoxMesh.new()
	line.size = Vector3(0.015, 0.015, 1.6)
	var mat := _new_mat()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1, 1, 1, 0.45)
	mat.vertex_color_use_as_albedo = true
	line.material = mat
	p.mesh = line
	p.amount = 60
	p.lifetime = 0.45
	p.local_coords = true
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3(0, 0, 1)
	p.emission_ring_radius = 2.4
	p.emission_ring_inner_radius = 1.2
	p.emission_ring_height = 0.0
	p.position = Vector3(0, 0, -9)
	p.direction = Vector3(0, 0, 1)
	p.spread = 0.0
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = 22.0
	p.initial_velocity_max = 30.0
	p.emitting = false
	return p


func _build_environment() -> void:
	environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.85, 0.75, 0.65)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.85, 0.85, 0.95)
	environment.ambient_light_energy = 0.55
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.85, 0.75, 0.65)
	environment.fog_density = 0.012
	environment.fog_sky_affect = 0.0
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.1
	sun.rotation = Vector3(-0.9, 0.5, 0)
	add_child(sun)


func _build_track() -> void:
	var img := Image.create(96, 64, false, Image.FORMAT_RGB8)
	img.fill(Color(0.32, 0.32, 0.36))
	for y in 64:
		for x in 96:
			var c := Color(0.32, 0.32, 0.36) * (0.92 + 0.08 * float((x * 7 + y * 13) % 5) / 4.0)
			# Cross ties along the track show the speed.
			if y < 10:
				c = Color(0.45, 0.33, 0.24)
			# Dashed lane lines.
			if (x in [31, 32, 63, 64]) and y > 20 and y < 52:
				c = Color(0.95, 0.95, 0.9)
			if x < 2 or x > 93:
				c = Color(0.8, 0.6, 0.1)
			img.set_pixel(x, y, c)
	var tex := ImageTexture.create_from_image(img)
	_track_mat = _new_mat()
	_track_mat.albedo_texture = tex
	_track_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_track_mat.uv1_scale = Vector3(1, TRACK_LENGTH / TILE, 1)
	var track := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(LW * 3.0, TRACK_LENGTH)
	plane.material = _track_mat
	track.mesh = plane
	track.position = Vector3(0, 0, -TRACK_LENGTH * 0.5 + 10.0)
	add_child(track)
	var grass_mat := _new_mat()
	grass_mat.albedo_color = Color(0.35, 0.55, 0.3)
	for side in [-1, 1]:
		var grass := MeshInstance3D.new()
		var g := PlaneMesh.new()
		g.size = Vector2(40, TRACK_LENGTH)
		g.material = grass_mat
		grass.mesh = g
		grass.position = Vector3(side * (LW * 1.5 + 20.0), -0.01, -TRACK_LENGTH * 0.5 + 10.0)
		add_child(grass)


func _build_scenery() -> void:
	for i in BUILDINGS:
		var b := MeshInstance3D.new()
		b.mesh = BoxMesh.new()
		add_child(b)
		_buildings.append(b)
		_building_at.append(i * BUILDING_GAP * 0.5)
		_shape_building(b)
	var pole_mat := _new_mat()
	pole_mat.albedo_color = Color(0.25, 0.25, 0.28)
	var lamp_mat := _new_mat()
	lamp_mat.albedo_color = Color(1, 0.95, 0.7)
	lamp_mat.emission_enabled = true
	lamp_mat.emission = Color(1, 0.9, 0.6)
	var pole := BoxMesh.new()
	pole.size = Vector3(0.12, 4.0, 0.12)
	pole.material = pole_mat
	var lamp := BoxMesh.new()
	lamp.size = Vector3(0.8, 0.12, 0.3)
	lamp.material = lamp_mat
	for i in LAMPS:
		var side := -1 if i % 2 == 0 else 1
		var root := Node3D.new()
		var p := MeshInstance3D.new()
		p.mesh = pole
		p.position = Vector3(0, 2.0, 0)
		root.add_child(p)
		var l := MeshInstance3D.new()
		l.mesh = lamp
		l.position = Vector3(-side * 0.35, 4.0, 0)
		root.add_child(l)
		root.position.x = side * (LW * 1.5 + 0.6)
		add_child(root)
		_lamps.append(root)


func _shape_building(b: MeshInstance3D) -> void:
	var box := b.mesh as BoxMesh
	var height := _rng.randf_range(4.0, 16.0)
	box.size = Vector3(_rng.randf_range(4.0, 7.0), height, _rng.randf_range(4.0, 8.0))
	var mat := _new_mat()
	var palette := [Color(0.85, 0.55, 0.45), Color(0.6, 0.7, 0.85), Color(0.9, 0.8, 0.55),
		Color(0.65, 0.8, 0.65), Color(0.8, 0.65, 0.8), Color(0.75, 0.75, 0.78)]
	mat.albedo_color = palette[_rng.randi_range(0, palette.size() - 1)]
	box.material = mat
	var index := _buildings.find(b)
	var side := -1 if index % 2 == 0 else 1
	b.position = Vector3(side * (LW * 1.5 + 4.0 + box.size.x * 0.5 + _rng.randf_range(0.0, 3.0)), height * 0.5, b.position.z)


func _build_meshes() -> void:
	_meshes["hurdle_bar"] = _box(Vector3(1.4, 0.18, 0.12), _striped(Color(0.9, 0.15, 0.15), Color.WHITE))
	_meshes["hurdle_leg"] = _box(Vector3(0.08, 0.64, 0.08), _mat(Color(0.9, 0.9, 0.9)))
	_meshes["bar_beam"] = _box(Vector3(1.55, 0.3, 0.3), _striped(Color(0.95, 0.8, 0.1), Color(0.1, 0.1, 0.1)))
	_meshes["bar_post"] = _box(Vector3(0.12, 1.7, 0.12), _mat(Color(0.3, 0.3, 0.32)))
	# The dodge obstacle is a parked bus: body, window band, wheels, windscreen and lights.
	_meshes["bus"] = _box(Vector3(1.45, 2.5, 1.0), _mat(Color(0.95, 0.65, 0.1)))
	_meshes["bus_windows"] = _box(Vector3(1.47, 0.7, 1.0), _mat(Color(0.15, 0.2, 0.3)))
	_meshes["bus_front"] = _box(Vector3(1.3, 0.9, 0.05), _mat(Color(0.3, 0.45, 0.6), 0.2))
	_meshes["bus_light"] = _box(Vector3(0.25, 0.15, 0.05), _mat(Color(1, 1, 0.8), 1.2))
	var wheel := CylinderMesh.new()
	wheel.top_radius = 0.42
	wheel.bottom_radius = 0.42
	wheel.height = 1.5
	wheel.radial_segments = 12
	wheel.material = _mat(Color(0.08, 0.08, 0.08))
	_meshes["bus_wheel"] = wheel
	_meshes["barrier"] = _box(Vector3(LW * 3.0 + 0.6, 3.2, 0.6), _brick_material())
	_meshes["crack"] = _box(Vector3(0.08, 1.0, 0.62), _mat(Color(0.05, 0.03, 0.02)))
	# First-person arms: sleeve and fist.
	_meshes["arm"] = _box(Vector3(0.13, 0.13, 0.55), _mat(Color(0.2, 0.45, 0.85)))
	var fist := SphereMesh.new()
	fist.radius = 0.1
	fist.height = 0.2
	fist.radial_segments = 10
	fist.rings = 5
	fist.material = _mat(Color(0.95, 0.75, 0.6))
	_meshes["fist"] = fist
	_meshes["crate"] = _box(Vector3(1.1, 1.1, 1.0), _crate_material())
	var coin := CylinderMesh.new()
	coin.top_radius = 0.28
	coin.bottom_radius = 0.28
	coin.height = 0.06
	coin.radial_segments = 16
	coin.material = _mat(Color(1.0, 0.8, 0.15), 0.35)
	_meshes["coin"] = coin
	var gem := SphereMesh.new()
	gem.radius = 0.3
	gem.height = 0.8
	gem.radial_segments = 6
	gem.rings = 2
	gem.material = _mat(Color(0.2, 1.0, 0.6), 0.5)
	_meshes["gem"] = gem
	var heart := SphereMesh.new()
	heart.radius = 0.17
	heart.height = 0.34
	heart.material = _mat(Color(1.0, 0.2, 0.3), 0.5)
	_meshes["heart"] = heart
	_meshes["heart_tip"] = _box(Vector3(0.3, 0.3, 0.3), heart.material)
	var magnet := TorusMesh.new()
	magnet.inner_radius = 0.18
	magnet.outer_radius = 0.32
	magnet.material = _mat(Color(0.75, 0.3, 1.0), 0.5)
	_meshes["magnet"] = magnet
	var star := SphereMesh.new()
	star.radius = 0.35
	star.height = 0.7
	star.radial_segments = 4
	star.rings = 2
	star.material = _mat(Color(1.0, 0.95, 0.5), 0.9)
	_meshes["star"] = star


static func _box(size: Vector3, material: Material) -> BoxMesh:
	var box := BoxMesh.new()
	box.size = size
	box.material = material
	return box


static func _mat(color: Color, glow := 0.0) -> StandardMaterial3D:
	var m := _new_mat()
	m.albedo_color = color
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = color * glow
	return m


static func _striped(a: Color, b: Color) -> StandardMaterial3D:
	var img := Image.create(16, 2, false, Image.FORMAT_RGB8)
	for x in 16:
		for y in 2:
			img.set_pixel(x, y, a if (x / 2) % 2 == 0 else b)
	var m := _new_mat()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	return m


static func _brick_material() -> StandardMaterial3D:
	var img := Image.create(32, 32, false, Image.FORMAT_RGB8)
	for x in 32:
		for y in 32:
			var row := y / 8
			var mortar := y % 8 == 0 or (x + (4 if row % 2 == 1 else 0)) % 16 == 0
			img.set_pixel(x, y, Color(0.8, 0.78, 0.72) if mortar else Color(0.62, 0.25, 0.18) * (0.9 + 0.1 * float((x / 16 + row) % 2)))
	var m := _new_mat()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.uv1_scale = Vector3(6, 3, 1)
	return m


static func _crate_material() -> StandardMaterial3D:
	var img := Image.create(32, 32, false, Image.FORMAT_RGB8)
	for x in 32:
		for y in 32:
			var edge := x < 3 or y < 3 or x > 28 or y > 28 or absi(x - y) < 2 or absi(x + y - 31) < 2
			img.set_pixel(x, y, Color(0.45, 0.28, 0.12) if edge else Color(0.72, 0.5, 0.26))
	var m := _new_mat()
	m.albedo_texture = ImageTexture.create_from_image(img)
	return m


## Day, sunset and evening light, one step every SKY_STEP meters and back again.
const SKY_STEP := 1200.0
const SKIES := [
	[Color(0.25, 0.5, 0.95), Color(0.85, 0.75, 0.65), Color(0.85, 0.85, 0.95)],
	[Color(0.35, 0.35, 0.75), Color(1.0, 0.55, 0.35), Color(1.0, 0.75, 0.6)],
	[Color(0.08, 0.1, 0.3), Color(0.45, 0.3, 0.5), Color(0.55, 0.55, 0.8)],
]


## A gradient card behind everything instead of a procedural sky, which redraws its
## radiance map on every color change.
func _make_sky() -> MeshInstance3D:
	_sky = Gradient.new()
	_sky.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	_sky.colors = PackedColorArray([SKIES[0][0], SKIES[0][1], SKIES[0][1]])
	var tex := GradientTexture2D.new()
	tex.gradient = _sky
	tex.width = 1
	tex.height = 64
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(0, 1)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.disable_fog = true
	mat.albedo_texture = tex
	var quad := QuadMesh.new()
	quad.size = Vector2(700, 360)
	quad.material = mat
	var card := MeshInstance3D.new()
	card.mesh = quad
	card.position = Vector3(0, 0, -132)
	return card


## Lit materials shaded per vertex: much cheaper on the TV GPU and the meshes are simple.
static func _new_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	return m


func _tint_sky(distance: float) -> void:
	# Small steps are invisible; skip re-uploading the gradient every frame.
	var step := int(distance / 6.0)
	if step == _sky_step:
		return
	_sky_step = step
	var t := fmod(distance / SKY_STEP, 4.0)
	# 0 -> 1 -> 2 -> 1 -> 0 ...
	var pos := t if t <= 2.0 else 4.0 - t
	var i := mini(int(pos), 1)
	var f := pos - i
	var a: Array = SKIES[i]
	var b: Array = SKIES[i + 1]
	var top: Color = a[0].lerp(b[0], f)
	var horizon: Color = a[1].lerp(b[1], f)
	_sky.colors = PackedColorArray([top, horizon, horizon])
	environment.background_color = horizon
	environment.fog_light_color = horizon
	environment.ambient_light_color = a[2].lerp(b[2], f)
