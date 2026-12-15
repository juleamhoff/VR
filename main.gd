extends Node3D
## Körper-Puzzle für die Meta Quest 3S (Godot 4.8, OpenXR).
## Alles wird im Code aufgebaut, damit das Projekt nur wenige Dateien hat.
## Bedienung: Mit dem Controller auf ein Organ zeigen, Auslöser halten, ziehen,
## loslassen. Stick vor/zurück = Organ wegschieben/heranziehen.
## Greifer-Taste (seitlich) = neu mischen.

const SNAP := 0.14          # Einrast-Abstand in Metern
const BODY_Z := -1.4        # Abstand der Figur vor dir
const S := 1.3              # Größe der Figur und der Organe
const BODY_Y := -0.457      # Höhe der Figur (Rumpf-Unterkante ca. 0,7 m)

const STARTS: Array[Vector3] = [
	Vector3(-0.85, 1.6, -1.0), Vector3(0.85, 1.6, -1.0),
	Vector3(-1.0, 1.2, -1.35), Vector3(1.0, 1.2, -1.35),
	Vector3(-0.7, 0.95, -0.95), Vector3(0.7, 0.95, -0.95),
	Vector3(0.45, 1.85, -1.1),
]

# Organe: Typ, Name, Platz im Körper (Figur-Koordinaten), Farbe, Form, Größe
const DEFS: Array[Dictionary] = [
	{"type": "gehirn", "name": "Gehirn", "pos": Vector3(0, 1.65, 0), "color": Color("f2a6c8"),
		"shape": "sphere", "r": 0.085, "scale": Vector3(1, 0.85, 1.15)},
	{"type": "herz", "name": "Herz", "pos": Vector3(0.035, 1.38, 0.02), "color": Color("d62839"),
		"shape": "sphere", "r": 0.05, "scale": Vector3(0.95, 1.2, 0.9)},
	{"type": "lunge", "name": "Lunge", "pos": Vector3(0.115, 1.4, 0), "color": Color("ff9fb0"),
		"shape": "capsule", "r": 0.042, "h": 0.185, "scale": Vector3.ONE},
	{"type": "lunge", "name": "Lunge", "pos": Vector3(-0.115, 1.4, 0), "color": Color("ff9fb0"),
		"shape": "capsule", "r": 0.042, "h": 0.185, "scale": Vector3.ONE},
	{"type": "leber", "name": "Leber", "pos": Vector3(-0.07, 1.21, 0.02), "color": Color("8b3a2f"),
		"shape": "sphere", "r": 0.08, "scale": Vector3(1.3, 0.6, 0.9)},
	{"type": "magen", "name": "Magen", "pos": Vector3(0.075, 1.2, 0.03), "color": Color("f4a259"),
		"shape": "sphere", "r": 0.06, "scale": Vector3(1.05, 1.3, 0.8)},
	{"type": "darm", "name": "Darm", "pos": Vector3(0, 1.04, 0.02), "color": Color("e5989b"),
		"shape": "torus", "inner": 0.04, "outer": 0.09, "scale": Vector3.ONE},
]


class Organ extends Node3D:
	var type := ""
	var placed := false
	var holder: XRController3D = null
	var label: Label3D = null


class Btn extends Node3D:
	var action: Callable
	var label: Label3D = null


var xr_interface: XRInterface
var origin: XROrigin3D
var controllers: Array[XRController3D] = []
var body: Node3D
var organs: Array[Organ] = []
var targets: Array[Dictionary] = []   # {type, pos, ghost, filled}
var buttons: Array[Btn] = []
var held: Dictionary = {}             # Controller -> Organ
var status_label: Label3D
var ghost_btn: Btn
var ghosts_on := true


func _ready() -> void:
	randomize()
	xr_interface = XRServer.find_interface("OpenXR")
	var in_xr := xr_interface != null and xr_interface.is_initialized()
	if in_xr:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		get_viewport().use_xr = true
	else:
		print("OpenXR nicht verfuegbar - Desktop-Ansicht zum Testen")
	_build_world()
	_build_rig(in_xr)
	_reset()


# ---------------------------------------------------------------- Aufbau

func _mat(color: Color, unshaded := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	if color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func _mesh_node(mesh: Mesh, material: Material, pos := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	mi.scale = scl
	return mi


func _make_label(text: String, font_px := 56, pixel := 0.0012) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = font_px
	l.pixel_size = pixel
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = false
	l.outline_size = 12
	l.render_priority = 10
	l.outline_render_priority = 9
	return l


func _shape_mesh(def: Dictionary) -> Mesh:
	match def["shape"]:
		"capsule":
			var c := CapsuleMesh.new()
			c.radius = def["r"]
			c.height = def["h"]
			return c
		"torus":
			var t := TorusMesh.new()
			t.inner_radius = def["inner"]
			t.outer_radius = def["outer"]
			return t
		_:
			var s := SphereMesh.new()
			s.radius = def["r"]
			s.height = float(def["r"]) * 2.0
			return s


func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("172033")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.75
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, 25, 0)
	add_child(light)

	# Boden
	var floor_mesh := CylinderMesh.new()
	floor_mesh.top_radius = 3.0
	floor_mesh.bottom_radius = 3.0
	floor_mesh.height = 0.02
	add_child(_mesh_node(floor_mesh, _mat(Color("22304a")), Vector3(0, -0.01, 0)))

	# Figur: durchsichtiger Kopf und Rumpf
	body = Node3D.new()
	body.position = Vector3(0, BODY_Y, BODY_Z)
	body.scale = Vector3.ONE * S
	add_child(body)
	var shell := _mat(Color(0.56, 0.72, 1.0, 0.16))
	var head := SphereMesh.new()
	head.radius = 0.125
	head.height = 0.25
	body.add_child(_mesh_node(head, shell, Vector3(0, 1.64, 0), Vector3(1, 1.15, 1.05)))
	var neck := CylinderMesh.new()
	neck.top_radius = 0.045
	neck.bottom_radius = 0.05
	neck.height = 0.09
	body.add_child(_mesh_node(neck, shell, Vector3(0, 1.5, 0)))
	var torso := CylinderMesh.new()
	torso.top_radius = 0.19
	torso.bottom_radius = 0.16
	torso.height = 0.62
	body.add_child(_mesh_node(torso, shell, Vector3(0, 1.2, 0), Vector3(1, 1, 0.62)))

	# Ständer
	var pole := CylinderMesh.new()
	pole.top_radius = 0.05
	pole.bottom_radius = 0.05
	pole.height = 0.7
	add_child(_mesh_node(pole, _mat(Color("556070")), Vector3(0, 0.35, BODY_Z)))
	var base := CylinderMesh.new()
	base.top_radius = 0.25
	base.bottom_radius = 0.28
	base.height = 0.04
	add_child(_mesh_node(base, _mat(Color("3a4455")), Vector3(0, 0.02, BODY_Z)))

	# Organe und Umrisse
	for def in DEFS:
		var color: Color = def["color"]
		var organ := Organ.new()
		organ.type = def["type"]
		organ.scale = Vector3.ONE * S
		var mi := _mesh_node(_shape_mesh(def), _mat(color), Vector3.ZERO, def["scale"])
		if def["shape"] == "torus":
			mi.rotation_degrees = Vector3(90, 0, 0)
		organ.add_child(mi)
		var lbl := _make_label(def["name"], 48, 0.0016)
		lbl.position = Vector3(0, 0.13, 0)
		organ.add_child(lbl)
		organ.label = lbl
		add_child(organ)
		organs.append(organ)

		var ghost_color := Color(color.r, color.g, color.b, 0.28)
		var ghost := _mesh_node(_shape_mesh(def), _mat(ghost_color, true), def["pos"], def["scale"])
		if def["shape"] == "torus":
			ghost.rotation_degrees = Vector3(90, 0, 0)
		body.add_child(ghost)
		targets.append({"type": def["type"], "pos": body.to_global(def["pos"]), "ghost": ghost, "filled": false})

	# Anzeige
	status_label = _make_label("", 56, 0.0012)
	status_label.position = Vector3(0, 2.05, BODY_Z)
	add_child(status_label)

	# Knöpfe
	_add_button("Neu mischen", Vector3(-0.3, 0.8, -0.9), _reset)
	ghost_btn = _add_button("Umrisse: an", Vector3(0.3, 0.8, -0.9), _toggle_ghosts)


func _add_button(text: String, pos: Vector3, action: Callable) -> Btn:
	var b := Btn.new()
	b.position = pos
	b.rotation_degrees = Vector3(-35, 0, 0)
	b.action = action
	var q := QuadMesh.new()
	q.size = Vector2(0.4, 0.1)
	b.add_child(_mesh_node(q, _mat(Color("285aa0"), true)))
	var l := _make_label(text, 40, 0.0014)
	l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	l.position = Vector3(0, 0, 0.005)
	b.add_child(l)
	b.label = l
	add_child(b)
	buttons.append(b)
	return b


func _build_rig(in_xr: bool) -> void:
	origin = XROrigin3D.new()
	add_child(origin)
	var cam := XRCamera3D.new()
	origin.add_child(cam)
	if not in_xr:
		# Ohne Brille: normale Kamera, nur damit man am PC etwas sieht
		var fc := Camera3D.new()
		add_child(fc)
		fc.position = Vector3(0, 1.5, 0.5)
		fc.look_at(Vector3(0, 1.3, BODY_Z))
		fc.current = true
	for hand in ["left_hand", "right_hand"]:
		var c := XRController3D.new()
		c.tracker = hand
		c.pose = "aim"
		origin.add_child(c)
		var beam := BoxMesh.new()
		beam.size = Vector3(0.004, 0.004, 2.5)
		c.add_child(_mesh_node(beam, _mat(Color.WHITE, true), Vector3(0, 0, -1.25)))
		c.button_pressed.connect(_on_button_pressed.bind(c))
		c.button_released.connect(_on_button_released.bind(c))
		controllers.append(c)


# ---------------------------------------------------------------- Eingabe

func _on_button_pressed(action_name: String, c: XRController3D) -> void:
	if action_name == "trigger_click":
		_select_start(c)
	elif action_name == "grip_click":
		_reset()


func _on_button_released(action_name: String, c: XRController3D) -> void:
	if action_name == "trigger_click":
		_select_end(c)


func _pick(c: XRController3D) -> Node3D:
	var o := c.global_transform.origin
	var d := -c.global_transform.basis.z.normalized()
	var best: Node3D = null
	var best_t := 1e9
	var cands: Array[Node3D] = []
	for g in organs:
		if not g.placed and g.holder == null:
			cands.append(g)
	for b in buttons:
		cands.append(b)
	for n in cands:
		var p := n.global_position
		var t := (p - o).dot(d)
		if t < 0.0 or t > 5.0:
			continue
		var dist := (p - (o + d * t)).length()
		var r := 0.11 * S if n is Organ else 0.14
		if dist < r and t < best_t:
			best_t = t
			best = n
	return best


func _select_start(c: XRController3D) -> void:
	if held.has(c):
		return
	var n := _pick(c)
	if n == null:
		return
	if n is Btn:
		(n as Btn).action.call()
		c.trigger_haptic_pulse("haptic", 0.0, 0.4, 0.04, 0.0)
		return
	var organ := n as Organ
	# Organ bleibt in dem Abstand am Strahl hängen, in dem es gegriffen wurde.
	# Mit dem Stick lässt es sich näher heranziehen oder wegschieben.
	organ.reparent(c, true)
	organ.global_transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * S), organ.global_position)
	organ.holder = c
	held[c] = organ
	c.trigger_haptic_pulse("haptic", 0.0, 0.3, 0.04, 0.0)


func _select_end(c: XRController3D) -> void:
	if not held.has(c):
		return
	var organ: Organ = held[c]
	held.erase(c)
	organ.holder = null
	organ.reparent(self, true)
	_try_place(organ, c)


# ---------------------------------------------------------------- Spielregeln

func _try_place(o: Organ, c: XRController3D) -> void:
	var best: Dictionary = {}
	var best_d := 1e9
	for t in targets:
		if t["filled"] or t["type"] != o.type:
			continue
		var d := o.global_position.distance_to(t["pos"])
		if d < best_d:
			best_d = d
			best = t
	if not best.is_empty() and best_d < SNAP:
		o.global_transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * S), best["pos"])
		o.placed = true
		o.label.visible = false
		best["filled"] = true
		_apply_ghosts()
		_update_status()
		if c != null:
			c.trigger_haptic_pulse("haptic", 0.0, 0.8, 0.12, 0.0)


func _placed_count() -> int:
	var n := 0
	for o in organs:
		if o.placed:
			n += 1
	return n


func _update_status() -> void:
	var n := _placed_count()
	status_label.modulate = Color.WHITE
	if n == organs.size():
		status_label.text = "Geschafft!\nAlle Organe sitzen am richtigen Platz."
		status_label.modulate = Color(0.62, 1.0, 0.69)
	elif n == 0:
		status_label.text = "Bring jedes Organ an seinen Platz!\nMit dem Strahl auf ein Organ zeigen,\nAuslöser halten und ziehen."
	else:
		status_label.text = "%d von %d Organen eingebaut\nWeiter so!" % [n, organs.size()]


func _apply_ghosts() -> void:
	for t in targets:
		(t["ghost"] as Node3D).visible = ghosts_on and not t["filled"]


func _toggle_ghosts() -> void:
	ghosts_on = not ghosts_on
	ghost_btn.label.text = "Umrisse: an" if ghosts_on else "Umrisse: aus"
	_apply_ghosts()


func _reset() -> void:
	var pos := STARTS.duplicate()
	pos.shuffle()
	for i in organs.size():
		var o := organs[i]
		if o.holder != null:
			held.erase(o.holder)
			o.holder = null
		if o.get_parent() != self:
			o.reparent(self, true)
		o.placed = false
		o.label.visible = true
		var p: Vector3 = pos[i % pos.size()]
		o.global_transform = Transform3D(
			Basis.from_euler(Vector3(randf() * TAU, randf() * TAU, randf() * TAU)).scaled(Vector3.ONE * S),
			p + Vector3(randf() - 0.5, randf() - 0.5, 0.0) * 0.08)
	for t in targets:
		t["filled"] = false
	_apply_ghosts()
	_update_status()


func _process(delta: float) -> void:
	for o in organs:
		if not o.placed and o.holder == null:
			o.rotate_y(delta * 0.6)
	# Umriss hervorheben, wenn ein gehaltenes Organ in der Nähe ist
	for t in targets:
		var m := (t["ghost"] as MeshInstance3D).material_override as StandardMaterial3D
		m.albedo_color.a = 0.28
	for c in held.keys():
		var o: Organ = held[c]
		var stick: Vector2 = (c as XRController3D).get_vector2("primary")
		if absf(stick.y) > 0.15:
			o.position.z = clampf(o.position.z - stick.y * delta * 1.5, -4.0, -0.25)
		for t in targets:
			if not t["filled"] and t["type"] == o.type and o.global_position.distance_to(t["pos"]) < SNAP:
				var m := (t["ghost"] as MeshInstance3D).material_override as StandardMaterial3D
				m.albedo_color.a = 0.8
