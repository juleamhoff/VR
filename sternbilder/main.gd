extends Node3D
## Sternbilder für die Meta Quest 3S (Godot 4.8, OpenXR).
## Stehend umschauen, mit dem Controller auf Sternbilder zeigen.
##
## Bedienung:
##   Auslöser      = auswählen / weiter
##   Grip          = nächstes Spiel (Entdecken, Suchen, Verbinden, Polarstern)
##   A / X         = Jahreszeit weiter (der Himmel dreht sich)
##   B / Y         = Hilfslinien und Sternnamen an/aus
##   Stick links/rechts = Himmel drehen (Zeitraffer, nur beim Entdecken)
##   Stick hoch/runter  = mehr / weniger Sterne
## Am PC zum Testen: Maus = zeigen, rechte Maustaste halten + ziehen = umschauen,
##   Linksklick = Auslöser, M = Spiel, J = Jahreszeit, H = Hilfslinien, S = Sternmenge.
##
## Koordinaten: Der Himmel (Node "sky") liegt in Äquatorkoordinaten
## (x = cos(dec)·cos(ra), y = cos(dec)·sin(ra), z = sin(dec)). Seine Drehung
## (_sky_basis) macht daraus den Blick vom Beobachter: Norden = -Z, Osten = +X.

const R := 80.0                 # Abstand der Sterne in Metern
const LAT := 52.5               # Breitengrad (Norddeutschland)
const SEASONS: Array[String] = ["Winter", "Frühling", "Sommer", "Herbst"]
const SEASON_LST_H: Array[float] = [5.0, 11.0, 17.0, 23.0]   # Sternzeit am späten Abend
const HIT_DEG := 8.0            # so genau muss man zeigen
const MIN_ALT_DEG := 15.0       # darunter gilt ein Sternbild als nicht sichtbar
const LINE_DEG := 0.4           # Strichbreite der Sternbild-Linien
const TIPP_AFTER_S := 20.0
const RING_AFTER_S := 45.0
const TABLET_SCALE := 1.7       # Größe der Tafel in der Welt
const HELP_LEVEL := 0.3         # Helligkeit der Hilfslinien

const STAR_LIMITS: Array[float] = [3.5, 4.6, 6.5]
const STAR_NAMES: Array[String] = ["wenige Sterne", "mittlere Sternmenge", "alle Sterne"]
const TAP_DEG := 3.5            # Verbinden: so genau muss man den Stern treffen
const MODE_NAMES: Array[String] = ["Sternen-Jagd", "Entdecken", "Verbinden", "Polarstern"]
const SEASON_GOAL := 5          # Sternbilder pro Jahreszeit in der Sternen-Jagd

enum Mode { JAGD, ENTDECKEN, VERBINDEN, POLARSTERN }
enum Phase { INTRO, LOOKING, FOUND, DONE, SEASON }


class Figure:
	var id := ""
	var title := ""
	var text := ""
	var tipp := ""
	var zeit := ""
	var seg_a := PackedVector3Array()
	var seg_b := PackedVector3Array()
	var seg_n := PackedVector3Array()
	var center := Vector3.ZERO
	var mesh_node: MeshInstance3D
	var mat: StandardMaterial3D
	var level := 0.0


class NamedStar:
	var title := ""
	var dir := Vector3.ZERO
	var label: Label3D


var in_xr := false
var xr_interface: XRInterface
var origin: XROrigin3D
var cam: Camera3D
var controllers: Array[XRController3D] = []
var pointer_ctrl: XRController3D
var sky: Node3D
var figures: Array[Figure] = []
var named_stars: Array[NamedStar] = []
var glow_tex: Texture2D
var ring_tex: Texture2D
var pointer_ring: MeshInstance3D
var hint_ring: MeshInstance3D
var name_label: Label3D
var title_label: Label3D
var body_label: Label3D
var foot_label: Label3D
var sfx_ok: AudioStreamPlayer
var sfx_no: AudioStreamPlayer
var tts_ok := false
var tts_voice := ""

var star_mm: MultiMesh
var star_counts: Array[int] = []
var density := 0
var last_btn := "-"
var last_select_ms := 0
var trig_down := [false, false]
var stick_armed := [true, true]
var nodes: Array[Vector3] = []        # Verbinden: Sterne der Figur
var tapped: Array[bool] = []
var node_rings: Array[MeshInstance3D] = []
var polar_step := 0
var polar_md: Array[MeshInstance3D] = []
var polar_k: Array[MeshInstance3D] = []
var polar_pol: MeshInstance3D
var polar_line: MeshInstance3D
var fig_by_id := {}
var tablet: Node3D
var drag_ctrl: XRController3D
var drag_dist := 1.1
var tablet_placed := false
var run_t := 0.0
var sfx_tap: AudioStreamPlayer
var last_season := 0
var dubhe := Vector3.ZERO
var merak := Vector3.ZERO
var polaris := Vector3.ZERO
var ring_mat_todo: StandardMaterial3D
var ring_mat_done: StandardMaterial3D
var jagd_found := 0
var jagd_total := 0
var jagd_done: Array[String] = []
var wrong_tries := 0
var warm_cat := -1
var buzz_t := 0.0
var auto_t := 0.0
var big_label: Label3D
var card: MeshInstance3D
var card_cap: Label3D
var badges: Array[MeshInstance3D] = []
var fireworks: CPUParticles3D
var pointer_mat: StandardMaterial3D
var mode := Mode.JAGD
var phase := Phase.LOOKING
var help_on := true
var season := 0
var lst_cur := 0.0
var lst_target := 0.0
var rotating := false
var hover_fig: Figure = null
var hover_cand: Figure = null
var hover_t := 0.0
var target: Figure = null
var last_target: Figure = null
var search_t := 0.0
var found_count := 0
var flash_text := ""
var flash_t := 0.0
var panel_timer := 0.0
var desktop_yaw := 0.0
var desktop_pitch := 0.3


func _ready() -> void:
	randomize()
	xr_interface = XRServer.find_interface("OpenXR")
	in_xr = xr_interface != null and xr_interface.is_initialized()
	if in_xr:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		get_viewport().use_xr = true
	else:
		print("OpenXR nicht verfuegbar - Desktop-Ansicht zum Testen")
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.004, 0.008, 0.024)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	_make_textures()
	_build_rig()
	_build_sky()
	_build_extras()
	_build_ground()
	_build_hud()
	_build_audio()
	_init_tts()
	lst_cur = deg_to_rad(SEASON_LST_H[0] * 15.0)
	lst_target = lst_cur
	_apply_sky()
	_enter_mode(Mode.JAGD)
	_refresh_foot()


# ---------------------------------------------------------------- Mathe

func _eq(ra_deg: float, dec_deg: float) -> Vector3:
	var ra := deg_to_rad(ra_deg)
	var de := deg_to_rad(dec_deg)
	return Vector3(cos(de) * cos(ra), cos(de) * sin(ra), sin(de))


## Dreht Äquatorkoordinaten in den Blick vom Beobachter (Sternzeit lst, Breite LAT).
func _sky_basis(lst: float) -> Basis:
	var phi := deg_to_rad(LAT)
	var sl := sin(lst)
	var cl := cos(lst)
	var sp := sin(phi)
	var cp := cos(phi)
	return Basis(
		Vector3(-sl, cp * cl, sp * cl),
		Vector3(cl, cp * sl, sp * sl),
		Vector3(0.0, sp, -cp))


func _arc_dist(p: Vector3, f: Figure) -> float:
	var best := 10.0
	for i in f.seg_a.size():
		var a := f.seg_a[i]
		var b := f.seg_b[i]
		var n := f.seg_n[i]
		var q := p - n * p.dot(n)
		var d := minf(p.angle_to(a), p.angle_to(b))
		if q.length_squared() > 1e-8:
			q = q.normalized()
			if a.cross(q).dot(n) >= 0.0 and q.cross(b).dot(n) >= 0.0:
				d = minf(d, p.angle_to(q))
		best = minf(best, d)
	return best


## Welches Sternbild liegt in dieser Blickrichtung (Weltkoordinaten)? null = keins.
func _pick_figure(dir_world: Vector3) -> Figure:
	if dir_world.y < sin(deg_to_rad(2.0)):
		return null
	var p := sky.global_transform.basis.inverse() * dir_world
	var best: Figure = null
	var best_d := deg_to_rad(HIT_DEG)
	for f in figures:
		var d := _arc_dist(p, f)
		if d < best_d:
			best_d = d
			best = f
	return best


func _is_visible(f: Figure) -> bool:
	return (sky.basis * f.center).y > sin(deg_to_rad(MIN_ALT_DEG))


func _bv_color(bv: float) -> Color:
	var stops: Array[float] = [-0.25, 0.3, 0.8, 1.4, 2.0]
	var cols: Array[Color] = [
		Color(0.62, 0.74, 1.0), Color(0.92, 0.95, 1.0), Color(1.0, 0.93, 0.74),
		Color(1.0, 0.72, 0.48), Color(1.0, 0.52, 0.38)]
	if bv <= stops[0]:
		return cols[0]
	for i in range(1, stops.size()):
		if bv <= stops[i]:
			return cols[i - 1].lerp(cols[i], (bv - stops[i - 1]) / (stops[i] - stops[i - 1]))
	return cols[cols.size() - 1]


# ---------------------------------------------------------------- Aufbau

func _make_textures() -> void:
	var g := Gradient.new()
	g.set_color(0, Color.WHITE)
	g.set_color(1, Color.BLACK)
	g.add_point(0.12, Color(0.95, 0.95, 0.95))
	g.add_point(0.35, Color(0.30, 0.30, 0.30))
	g.add_point(0.65, Color(0.06, 0.06, 0.06))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 64
	t.height = 64
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	glow_tex = t

	var r := Gradient.new()
	r.set_color(0, Color.BLACK)
	r.set_color(1, Color.BLACK)
	r.add_point(0.70, Color.BLACK)
	r.add_point(0.84, Color.WHITE)
	r.add_point(0.93, Color.BLACK)
	var rt := GradientTexture2D.new()
	rt.gradient = r
	rt.width = 128
	rt.height = 128
	rt.fill = GradientTexture2D.FILL_RADIAL
	rt.fill_from = Vector2(0.5, 0.5)
	rt.fill_to = Vector2(1.0, 0.5)
	ring_tex = rt


func _glow_material(tex: Texture2D, prio: int, billboard: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = true
	m.render_priority = prio
	if tex != null:
		m.albedo_texture = tex
	if billboard:
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		m.billboard_keep_scale = true
	return m


func _quad_node(size: float, mat: Material) -> MeshInstance3D:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var mi := MeshInstance3D.new()
	mi.mesh = q
	mi.material_override = mat
	return mi


func _build_rig() -> void:
	origin = XROrigin3D.new()
	add_child(origin)
	if in_xr:
		cam = XRCamera3D.new()
		origin.add_child(cam)
	else:
		cam = Camera3D.new()
		cam.position = Vector3(0, 1.6, 0)
		cam.rotation = Vector3(desktop_pitch, 0, 0)
		origin.add_child(cam)
		cam.current = true
	for hand in ["left_hand", "right_hand"]:
		var c := XRController3D.new()
		c.tracker = hand
		c.pose = "aim"
		origin.add_child(c)
		var beam := BoxMesh.new()
		beam.size = Vector3(0.004, 0.004, 1.2)
		var bm := StandardMaterial3D.new()
		bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bm.albedo_color = Color(0.55, 0.85, 1.0)
		var bn := MeshInstance3D.new()
		bn.mesh = beam
		bn.material_override = bm
		bn.position = Vector3(0, 0, -0.6)
		c.add_child(bn)
		c.button_pressed.connect(_on_button_pressed.bind(c))
		c.button_released.connect(_on_button_released.bind(c))
		controllers.append(c)
	pointer_ctrl = controllers[1]


func _build_sky() -> void:
	sky = Node3D.new()
	add_child(sky)

	# Sterne: ein MultiMesh mit Leuchtpunkten, die zur Brille zeigen
	var txt := FileAccess.get_file_as_string("res://data/sterne.json")
	var data: Array = JSON.parse_string(txt)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	mm.mesh = quad
	mm.instance_count = data.size()
	star_counts = [0, 0, 0]
	for i in data.size():
		var s: Array = data[i]
		var mag: float = s[2]
		var bv: float = s[3]
		var eff: float = s[4]
		for lv in STAR_LIMITS.size():
			if eff <= STAR_LIMITS[lv]:
				star_counts[lv] += 1
		var dir := _eq(s[0], s[1])
		var size_deg := 0.65 + pow(maxf(0.0, 6.2 - mag), 1.5) * 0.11
		var sz := deg_to_rad(size_deg) * R
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(sz, sz, 1.0)), dir * R))
		var bright := clampf(0.75 + (6.0 - mag) * 0.1, 0.75, 1.0)
		mm.set_instance_color(i, _bv_color(bv) * bright)
	star_mm = mm
	star_mm.visible_instance_count = star_counts[density]
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	var smat := _glow_material(glow_tex, 0, true)
	smat.vertex_color_use_as_albedo = true
	mmi.material_override = smat
	sky.add_child(mmi)

	# Sternbilder und benannte Sterne
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/sternbilder.json"))
	var line_color := Color(0.45, 0.8, 1.0, 0.0)
	for b: Dictionary in info["bilder"]:
		var f := Figure.new()
		f.id = b["id"]
		f.title = b["name"]
		f.text = b["text"]
		f.tipp = b["tipp"]
		f.zeit = b["zeit"]
		_build_figure_mesh(f, b["linien"])
		f.mat = _glow_material(null, 1, false)
		f.mat.albedo_color = line_color
		f.mesh_node.material_override = f.mat
		f.mesh_node.visible = false
		sky.add_child(f.mesh_node)
		figures.append(f)
		fig_by_id[f.id] = f
	for s: Dictionary in info["sterne"]:
		var ns := NamedStar.new()
		ns.title = s["name"]
		ns.dir = _eq(s["ra"], s["dec"])
		match ns.title:
			"Dubhe":
				dubhe = ns.dir
			"Merak":
				merak = ns.dir
			"Polarstern":
				polaris = ns.dir
		var l := Label3D.new()
		l.text = ns.title
		l.font_size = 48
		l.pixel_size = 0.04
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.render_priority = 10
		l.outline_render_priority = 9
		l.outline_size = 10
		l.modulate = Color(1.0, 0.95, 0.7)
		l.position = ns.dir * R * 0.97 + Vector3(0, 0, 0)
		l.visible = false
		sky.add_child(l)
		ns.label = l
		named_stars.append(ns)

	# Name des Sternbilds, schwebt über der Figur
	name_label = Label3D.new()
	name_label.font_size = 96
	name_label.pixel_size = 0.045
	name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_label.no_depth_test = true
	name_label.render_priority = 12
	name_label.outline_render_priority = 11
	name_label.outline_size = 16
	name_label.modulate = Color(0.75, 0.95, 1.0)
	name_label.visible = false
	add_child(name_label)

	# Ringe: Zielkreis am Controller und Such-Hinweis
	var pm := _glow_material(ring_tex, 2, true)
	pm.albedo_color = Color(0.6, 0.95, 1.0, 0.9)
	pointer_mat = pm
	pointer_ring = _quad_node(deg_to_rad(5.0) * R * 0.9, pm)
	add_child(pointer_ring)
	var hm := _glow_material(ring_tex, 2, true)
	hm.albedo_color = Color(1.0, 0.85, 0.3, 1.0)
	hint_ring = _quad_node(deg_to_rad(40.0) * R * 0.9, hm)
	hint_ring.visible = false
	sky.add_child(hint_ring)


func _build_figure_mesh(f: Figure, chains: Array) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := deg_to_rad(LINE_DEG) * R * 0.5
	var sum := Vector3.ZERO
	var count := 0
	for chain: Array in chains:
		var pts: Array[Vector3] = []
		for p: Array in chain:
			var v := _eq(p[0], p[1])
			pts.append(v)
			sum += v
			count += 1
		for i in range(pts.size() - 1):
			var a := pts[i]
			var b := pts[i + 1]
			if a.distance_to(b) < 1e-4:
				continue
			var n := a.cross(b).normalized()
			f.seg_a.append(a)
			f.seg_b.append(b)
			f.seg_n.append(n)
			var steps := maxi(1, ceili(rad_to_deg(a.angle_to(b)) / 3.0))
			for k in steps:
				var p0 := a.slerp(b, float(k) / steps) * R
				var p1 := a.slerp(b, float(k + 1) / steps) * R
				var side := n * half
				st.add_vertex(p0 - side)
				st.add_vertex(p0 + side)
				st.add_vertex(p1 + side)
				st.add_vertex(p0 - side)
				st.add_vertex(p1 + side)
				st.add_vertex(p1 - side)
	f.center = (sum / maxf(1.0, count)).normalized()
	f.mesh_node = MeshInstance3D.new()
	f.mesh_node.mesh = st.commit()


func _build_ground() -> void:
	# Dunkler Boden und Baumreihe am Horizont. Beides wird nach den Sternen
	# gezeichnet (render_priority) und verdeckt, was unter dem Horizont liegt.
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.albedo_color = Color(0.012, 0.02, 0.022, 1.0)
	gm.cull_mode = BaseMaterial3D.CULL_DISABLED
	gm.render_priority = 5
	var disc := CylinderMesh.new()
	disc.top_radius = 300.0
	disc.bottom_radius = 300.0
	disc.height = 0.02
	disc.radial_segments = 48
	disc.rings = 1
	var ground := MeshInstance3D.new()
	ground.mesh = disc
	ground.material_override = gm
	add_child(ground)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var theta := 0.0
	while theta < TAU:
		var radius := rng.randf_range(55.0, 70.0)
		var h := rng.randf_range(1.5, 5.0)
		var w := rng.randf_range(1.2, 3.2)
		var c := Vector3(sin(theta) * radius, 0.0, -cos(theta) * radius)
		var t := Vector3(cos(theta), 0.0, sin(theta)) * w
		st.add_vertex(c - t)
		st.add_vertex(c + t)
		st.add_vertex(c + Vector3(0, h, 0))
		theta += TAU / 110.0
	var trees := MeshInstance3D.new()
	trees.mesh = st.commit()
	trees.material_override = gm
	add_child(trees)

	# Himmelsrichtungen
	var dirs := {"Norden": Vector3(0, 0, -1), "Osten": Vector3(1, 0, 0),
		"Süden": Vector3(0, 0, 1), "Westen": Vector3(-1, 0, 0)}
	for k: String in dirs:
		var l := Label3D.new()
		l.text = k
		l.font_size = 64
		l.pixel_size = 0.05
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.render_priority = 10
		l.outline_render_priority = 9
		l.outline_size = 12
		l.modulate = Color(0.55, 0.7, 0.8)
		l.position = (dirs[k] as Vector3) * 50.0 + Vector3(0, 9.0, 0)
		add_child(l)


func _build_hud() -> void:
	tablet = Node3D.new()
	if in_xr:
		# Tafel schwebt vor dir in der Welt (wird beim Start vor dich gestellt),
		# lässt sich mit dem Auslöser verschieben und mit Stickdruck zurückholen.
		add_child(tablet)
		tablet.scale = Vector3.ONE * TABLET_SCALE
		tablet.position = Vector3(0.0, 1.0, -1.1)
		tablet.rotation_degrees = Vector3(-20, 0, 0)
	else:
		cam.add_child(tablet)
		tablet.position = Vector3(-0.28, -0.2, -0.6)
	var bgm := StandardMaterial3D.new()
	bgm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bgm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bgm.albedo_color = Color(0.02, 0.04, 0.09, 0.85)
	bgm.render_priority = 19
	bgm.no_depth_test = true
	var bg := QuadMesh.new()
	bg.size = Vector2(0.38, 0.34)
	var bgn := MeshInstance3D.new()
	bgn.mesh = bg
	bgn.material_override = bgm
	tablet.add_child(bgn)
	title_label = _hud_label(44, Color(1.0, 0.88, 0.4), Vector3(-0.175, 0.16, 0.002), VERTICAL_ALIGNMENT_TOP)
	body_label = _hud_label(30, Color(0.95, 0.97, 1.0), Vector3(-0.175, 0.11, 0.002), VERTICAL_ALIGNMENT_TOP)
	big_label = _hud_label(52, Color(1.0, 0.9, 0.45), Vector3(-0.175, 0.095, 0.002), VERTICAL_ALIGNMENT_TOP)
	tablet.add_child(big_label)
	for i in SEASON_GOAL:
		var bm := _glow_material(glow_tex, 22, false)
		bm.albedo_color = Color(0.45, 0.45, 0.55, 0.8)
		var b := _quad_node(0.038, bm)
		b.position = Vector3(-0.157 + i * 0.04, 0.122, 0.003)
		tablet.add_child(b)
		badges.append(b)
	card = MeshInstance3D.new()
	card.position = Vector3(0.10, -0.015, 0.003)
	tablet.add_child(card)
	card_cap = _hud_label(22, Color(0.7, 0.8, 0.9), Vector3(0.10, -0.1, 0.003), VERTICAL_ALIGNMENT_TOP)
	card_cap.width = 300.0
	card_cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card_cap.text = "So sieht es aus"
	tablet.add_child(card_cap)
	foot_label = _hud_label(20, Color(0.6, 0.7, 0.8), Vector3(-0.175, -0.16, 0.002), VERTICAL_ALIGNMENT_BOTTOM)
	for l in [title_label, body_label, foot_label]:
		tablet.add_child(l)


func _hud_label(px: int, color: Color, pos: Vector3, valign: VerticalAlignment) -> Label3D:
	var l := Label3D.new()
	l.font_size = px
	l.pixel_size = 0.00055
	l.width = 640.0
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.vertical_alignment = valign
	l.no_depth_test = true
	l.render_priority = 21
	l.outline_render_priority = 20
	l.outline_size = 4
	l.modulate = color
	l.position = pos
	return l


func _build_audio() -> void:
	sfx_ok = AudioStreamPlayer.new()
	sfx_ok.stream = _chime([659.0, 880.0, 1319.0], 0.9)
	add_child(sfx_ok)
	sfx_tap = AudioStreamPlayer.new()
	sfx_tap.stream = _chime([988.0], 0.25)
	add_child(sfx_tap)
	sfx_no = AudioStreamPlayer.new()
	sfx_no.stream = _chime([294.0, 311.0], 0.35)
	add_child(sfx_no)


func _chime(freqs: Array, dur: float) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / rate
		var env := exp(-t * 5.0) * minf(1.0, t * 150.0)
		var s := 0.0
		for fr: float in freqs:
			s += sin(TAU * fr * t)
		s = s / freqs.size() * env * 0.6
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	return w


func _init_tts() -> void:
	if DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		var voices := DisplayServer.tts_get_voices_for_language("de")
		if not voices.is_empty():
			tts_voice = voices[0]
			tts_ok = true


func _speak(t: String) -> void:
	if tts_ok:
		DisplayServer.tts_stop()
		DisplayServer.tts_speak(t, tts_voice)


# ---------------------------------------------------------------- Eingabe

func _on_button_pressed(action_name: String, c: XRController3D) -> void:
	last_btn = action_name
	_refresh_foot()
	match action_name:
		"trigger_click":
			_trig_press(c)
		"grip_click":
			_next_mode()
		"ax_button":
			_next_season()
		"by_button":
			_toggle_help()
		"primary_click":
			_place_tablet()


func _on_button_released(action_name: String, c: XRController3D) -> void:
	if action_name == "trigger_click":
		_trig_release(c)


func _unhandled_input(event: InputEvent) -> void:
	if in_xr:
		return
	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		desktop_yaw -= event.relative.x * 0.004
		desktop_pitch = clampf(desktop_pitch - event.relative.y * 0.004, -0.4, 1.5)
		origin.rotation.y = desktop_yaw
		cam.rotation.x = desktop_pitch
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_select()
	elif event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_M:
				_next_mode()
			KEY_J:
				_next_season()
			KEY_H:
				_toggle_help()
			KEY_S:
				_change_density(1 if density < STAR_LIMITS.size() - 1 else -2)


## Auslöser gedrückt: über der Tafel = Tafel ziehen, sonst auswählen.
## Kommt vom Signal und von der Abfrage in _process; doppelte Auslösung wird verschluckt.
func _trig_press(c: XRController3D) -> void:
	var i := controllers.find(c)
	if i < 0 or trig_down[i]:
		return
	trig_down[i] = true
	pointer_ctrl = c
	var t := _tablet_hit(c)
	if t > 0.0:
		drag_ctrl = c
		drag_dist = clampf(t, 0.5, 2.5)
		_buzz(0.2, 0.03)
		return
	_select()


func _trig_release(c: XRController3D) -> void:
	var i := controllers.find(c)
	if i >= 0:
		trig_down[i] = false
	if drag_ctrl == c:
		drag_ctrl = null


## Controller abfragen, falls ein Knopf kein Signal schickt: Auslöser und Stick.
func _poll_controllers(delta: float) -> void:
	if not in_xr:
		return
	for i in controllers.size():
		var c := controllers[i]
		var tv := c.get_float("trigger")
		if tv > 0.7 and not trig_down[i]:
			last_btn = "trigger"
			_refresh_foot()
			_trig_press(c)
		elif tv < 0.3 and trig_down[i]:
			_trig_release(c)
		var st := c.get_vector2("primary")
		# Stick hoch/runter: Sternmenge (einmal pro Anstoß)
		if absf(st.y) > 0.8 and stick_armed[i]:
			stick_armed[i] = false
			_change_density(1 if st.y > 0 else -1)
		elif absf(st.y) < 0.4:
			stick_armed[i] = true
		# Stick links/rechts: Himmel drehen (Zeitraffer)
		if absf(st.x) > 0.25 and absf(st.y) < 0.7 and not rotating and mode == Mode.ENTDECKEN:
			lst_cur += st.x * deg_to_rad(25.0) * delta
			lst_target = lst_cur
			_apply_sky()


## Tafel vor die Blickrichtung stellen, etwas unter Augenhöhe, zum Gesicht geneigt.
func _place_tablet() -> void:
	if not in_xr:
		return
	var f := -cam.global_transform.basis.z
	f.y = 0.0
	f = f.normalized() if f.length() > 0.1 else Vector3(0, 0, -1)
	tablet.global_position = cam.global_position + f * 1.1 + Vector3(0, -0.4, 0)
	_face_head()
	_buzz(0.2, 0.03)


func _face_head() -> void:
	var to := cam.global_position - tablet.global_position
	tablet.rotation = Vector3(deg_to_rad(-20.0), atan2(to.x, to.z), 0.0)


## Abstand entlang des Strahls, wenn er die Tafel trifft, sonst -1.
func _tablet_hit(c: XRController3D) -> float:
	if not in_xr:
		return -1.0
	var o := c.global_position
	var d := -c.global_transform.basis.z.normalized()
	var n := tablet.global_transform.basis.z.normalized()
	var den := d.dot(n)
	if absf(den) < 1e-4:
		return -1.0
	var t := (tablet.global_position - o).dot(n) / den
	if t < 0.05 or t > 5.0:
		return -1.0
	var local := tablet.global_transform.affine_inverse() * (o + d * t)
	if absf(local.x) < 0.19 and absf(local.y) < 0.17:
		return t
	return -1.0


func _pointer_dir() -> Vector3:
	if in_xr:
		return -pointer_ctrl.global_transform.basis.z.normalized()
	# Am PC: Zeigen mit der Maus
	var mp := get_viewport().get_mouse_position()
	return cam.project_ray_normal(mp)


func _buzz(amp: float, dur: float) -> void:
	if in_xr:
		pointer_ctrl.trigger_haptic_pulse("haptic", 0.0, amp, dur, 0.0)


func _next_mode() -> void:
	_enter_mode(((mode as int) + 1) % MODE_NAMES.size() as Mode)


func _toggle_help() -> void:
	help_on = not help_on
	flash("Hilfslinien und Sternnamen: %s" % ("an" if help_on else "aus"), 2.5)
	_refresh_panel()


func _change_density(step: int) -> void:
	density = clampi(density + step, 0, STAR_LIMITS.size() - 1)
	star_mm.visible_instance_count = star_counts[density]
	flash("Du siehst jetzt %s." % STAR_NAMES[density], 3.0)
	_refresh_panel()


func _next_season() -> void:
	if rotating:
		return
	var nxt := (season + 1) % SEASONS.size()
	# Immer vorwärts drehen: 6 Stunden Sternzeit = 90 Grad
	lst_target = lst_cur + deg_to_rad(90.0)
	rotating = true
	hover_fig = null
	hover_cand = null
	name_label.visible = false
	hint_ring.visible = false
	flash("Der Himmel dreht sich weiter: %s" % SEASONS[nxt], 4.0)
	_refresh_panel()


func _select() -> void:
	if rotating:
		return
	match mode:
		Mode.ENTDECKEN:
			if hover_fig != null:
				_speak("%s. %s" % [hover_fig.title, hover_fig.text])
		Mode.JAGD:
			_select_jagd()
		Mode.VERBINDEN:
			if phase == Phase.FOUND:
				_start_connect()
			else:
				_tap()
		Mode.POLARSTERN:
			_polar_select()


func _select_jagd() -> void:
	match phase:
		Phase.INTRO, Phase.DONE:
			sfx_tap.play()
			jagd_total = 0
			jagd_found = 0
			jagd_done.clear()
			_jagd_next()
		Phase.FOUND:
			_jagd_next()
		Phase.LOOKING:
			var f := _pick_figure(_pointer_dir())
			if f == target:
				_on_found()
			else:
				wrong_tries += 1
				sfx_no.play()
				_buzz(0.3, 0.08)
				if f != null:
					flash("Fast! Das ist %s. Such weiter." % f.title, 3.5)
				else:
					flash("Hier ist kein Sternbild. Such weiter!", 3.0)
				_refresh_panel()


# ---------------------------------------------------------------- Zusatzobjekte

func _sky_label(text: String, dir: Vector3, px: int, color: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = px
	l.pixel_size = 0.04
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.render_priority = 10
	l.outline_render_priority = 9
	l.outline_size = 10
	l.modulate = color
	l.position = dir * R * 0.9
	return l


func _ribbon(points: Array[Vector3], width_deg: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := deg_to_rad(width_deg) * R * 0.5
	for i in range(points.size() - 1):
		var a := points[i]
		var b := points[i + 1]
		if a.distance_to(b) < 1e-5:
			continue
		var side := a.cross(b).normalized() * half
		var p0 := a * R
		var p1 := b * R
		st.add_vertex(p0 - side)
		st.add_vertex(p0 + side)
		st.add_vertex(p1 + side)
		st.add_vertex(p0 - side)
		st.add_vertex(p1 + side)
		st.add_vertex(p1 - side)
	return st.commit()


func _build_extras() -> void:
	fireworks = CPUParticles3D.new()
	fireworks.emitting = false
	fireworks.one_shot = true
	fireworks.amount = 70
	fireworks.lifetime = 1.9
	fireworks.explosiveness = 1.0
	fireworks.local_coords = false
	fireworks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	fireworks.emission_sphere_radius = 1.0
	fireworks.direction = Vector3.UP
	fireworks.spread = 180.0
	fireworks.initial_velocity_min = 8.0
	fireworks.initial_velocity_max = 24.0
	fireworks.gravity = Vector3(0, -2.5, 0)
	fireworks.scale_amount_min = 0.6
	fireworks.scale_amount_max = 1.5
	var fg := Gradient.new()
	fg.set_color(0, Color(1.0, 0.95, 0.6, 1.0))
	fg.set_color(1, Color(1.0, 0.35, 0.2, 0.0))
	fg.add_point(0.4, Color(1.0, 0.8, 0.3, 0.9))
	fireworks.color_ramp = fg
	var fm := _glow_material(glow_tex, 4, false)
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	fm.vertex_color_use_as_albedo = true
	var fq := QuadMesh.new()
	fq.size = Vector2(2.4, 2.4)
	fq.material = fm
	fireworks.mesh = fq
	sky.add_child(fireworks)
	ring_mat_todo = _glow_material(ring_tex, 3, true)
	ring_mat_todo.albedo_color = Color(1.0, 0.85, 0.3, 1.0)
	ring_mat_done = _glow_material(ring_tex, 3, true)
	ring_mat_done.albedo_color = Color(0.4, 1.0, 0.5, 0.45)

	# Polarstern-Lehrpfad: Ringe an Merak und Dubhe, fünf Schritte, Ring am Polarstern
	var ang := merak.angle_to(dubhe)
	var axis := merak.cross(dubhe).normalized()
	for d in [merak, dubhe]:
		var r := _quad_node(deg_to_rad(3.5) * R * 0.9, ring_mat_todo)
		r.position = (d as Vector3) * R * 0.9
		polar_md.append(r)
	var l0 := _sky_label("Merak", Vector3.ZERO, 40, Color(1.0, 0.95, 0.7))
	l0.position = Vector3(0, -5.0, 0)
	polar_md[0].add_child(l0)
	var l1 := _sky_label("Dubhe", Vector3.ZERO, 40, Color(1.0, 0.95, 0.7))
	l1.position = Vector3(0, -5.0, 0)
	polar_md[1].add_child(l1)
	for k in range(1, 6):
		var r := _quad_node(deg_to_rad(3.0) * R * 0.9, ring_mat_todo)
		r.position = dubhe.rotated(axis, ang * k) * R * 0.9
		var lab := _sky_label(str(k), Vector3.ZERO, 64, Color(1.0, 0.85, 0.3))
		lab.position = Vector3(0, 4.5, 0)
		r.add_child(lab)
		polar_k.append(r)
	polar_pol = _quad_node(deg_to_rad(4.0) * R * 0.9, ring_mat_done)
	polar_pol.position = polaris * R * 0.9
	var pl := _sky_label("Polarstern", Vector3.ZERO, 72, Color(1.0, 0.95, 0.6))
	pl.position = Vector3(0, 5.5, 0)
	polar_pol.add_child(pl)
	var pts: Array[Vector3] = []
	var t := 0.0
	while t <= ang * 6.3:
		pts.append(merak.rotated(axis, t))
		t += deg_to_rad(0.5)
	polar_line = MeshInstance3D.new()
	polar_line.mesh = _ribbon(pts, 0.35)
	var lm := _glow_material(null, 1, false)
	lm.albedo_color = Color(1.0, 0.85, 0.3, 0.85)
	polar_line.material_override = lm
	for n in polar_md + polar_k + [polar_pol, polar_line]:
		n.visible = false
		sky.add_child(n)


func _clear_extras() -> void:
	for r in node_rings:
		r.queue_free()
	node_rings.clear()
	nodes.clear()
	tapped.clear()
	for n in polar_md + polar_k + [polar_pol, polar_line]:
		n.visible = false


# ---------------------------------------------------------------- Spiel

func _enter_mode(m: Mode) -> void:
	mode = m
	hover_fig = null
	hover_cand = null
	target = null
	hint_ring.visible = false
	name_label.visible = false
	_clear_extras()
	help_on = (m == Mode.ENTDECKEN)
	flash("", 0.0)
	match m:
		Mode.JAGD:
			found_count = 0
			last_target = null
			jagd_total = 0
			jagd_found = 0
			jagd_done.clear()
			_jagd_intro()
		Mode.VERBINDEN:
			found_count = 0
			last_target = null
			_start_connect()
		Mode.POLARSTERN:
			_polar_set(0)
		_:
			_refresh_panel()


func _pick_target() -> void:
	var cands: Array[Figure] = []
	for f in figures:
		if _is_visible(f) and f != last_target and not (mode == Mode.JAGD and jagd_done.has(f.id)):
			cands.append(f)
	if cands.is_empty():
		for f in figures:
			if _is_visible(f):
				cands.append(f)
	if cands.is_empty():
		cands = figures.duplicate()
	target = cands[randi() % cands.size()]
	last_target = target
	phase = Phase.LOOKING
	search_t = 0.0
	hint_ring.visible = false
	name_label.visible = false
	flash("", 0.0)


func _jagd_intro() -> void:
	phase = Phase.INTRO
	target = null
	flash("", 0.0)
	_speak("Willkommen, Sternenforscher! Zeig mit dem Controller zum Himmel und zieh am Auslöser.")
	_refresh_panel()


func _jagd_next() -> void:
	if jagd_found >= SEASON_GOAL:
		jagd_found = 0
		jagd_done.clear()
		target = null
		name_label.visible = false
		if jagd_total >= SEASON_GOAL * SEASONS.size():
			phase = Phase.DONE
			sfx_ok.play()
			_speak("Du bist Sternen-Meister!")
			_finale()
			_refresh_panel()
		else:
			phase = Phase.SEASON
			sfx_ok.play()
			_burst(Vector3(0, 0.8, -0.6).normalized(), true)
			_refresh_panel()
			_next_season()
		return
	_pick_target()
	_build_card(target)
	wrong_tries = 0
	warm_cat = -1
	_speak("Finde das Sternbild %s." % target.title)
	_refresh_panel()


## Wo am Himmel? Himmelsrichtung und Höhe in Worten.
func _where(f: Figure) -> String:
	var v := sky.basis * f.center
	var az := fposmod(rad_to_deg(atan2(v.x, -v.z)), 360.0)
	var names: Array[String] = ["Norden", "Nordosten", "Osten", "Südosten", "Süden", "Südwesten", "Westen", "Nordwesten"]
	var alt := rad_to_deg(asin(clampf(v.y, -1.0, 1.0)))
	var hoch := "tief am Himmel"
	if alt >= 60.0:
		hoch = "ganz hoch oben"
	elif alt >= 30.0:
		hoch = "mittelhoch"
	return "Schau nach %s, %s." % [names[int(round(az / 45.0)) % 8], hoch]


func _first_sentence(t: String) -> String:
	var i := t.find(". ")
	return t if i < 0 else t.substr(0, i + 1)


## Zeichnet die Figur als kleines Suchbild auf die Tafel (so, wie man sie am Himmel sieht).
func _build_card(f: Figure) -> void:
	var c := f.center
	var up := sky.basis.inverse() * Vector3.UP
	var upp := up - c * up.dot(c)
	if upp.length() < 0.05:
		upp = Vector3(0, 0, 1) - c * c.z
	upp = upp.normalized()
	var right := c.cross(upp)
	var a2: Array[Vector2] = []
	var b2: Array[Vector2] = []
	var lo := Vector2(1e9, 1e9)
	var hi := Vector2(-1e9, -1e9)
	for i in f.seg_a.size():
		for k in 2:
			var p := f.seg_a[i] if k == 0 else f.seg_b[i]
			var x := p.dot(right)
			var y := p.dot(upp)
			var l := sqrt(x * x + y * y)
			var q := Vector2.ZERO if l < 1e-6 else Vector2(x, y) / l * c.angle_to(p)
			if k == 0:
				a2.append(q)
			else:
				b2.append(q)
			lo = lo.min(q)
			hi = hi.max(q)
	var size := hi - lo
	var sc := minf(0.15 / maxf(size.x, 0.01), 0.13 / maxf(size.y, 0.01))
	var mid := (lo + hi) * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in a2.size():
		var pa := (a2[i] - mid) * sc
		var pb := (b2[i] - mid) * sc
		var d := (pb - pa)
		if d.length() > 1e-5:
			var n := Vector2(-d.y, d.x).normalized() * 0.0016
			for v: Vector2 in [pa - n, pa + n, pb + n, pa - n, pb + n, pb - n]:
				st.add_vertex(Vector3(v.x, v.y, 0))
		for pt: Vector2 in [pa, pb]:
			var h := 0.0045
			for v: Vector2 in [pt + Vector2(-h, -h), pt + Vector2(h, -h), pt + Vector2(h, h), pt + Vector2(-h, -h), pt + Vector2(h, h), pt + Vector2(-h, h)]:
				st.add_vertex(Vector3(v.x, v.y, 0))
	card.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = true
	m.render_priority = 22
	m.albedo_color = Color(1.0, 0.92, 0.55)
	card.material_override = m


func _burst(dir: Vector3, big := false) -> void:
	fireworks.position = dir * R * 0.85
	fireworks.amount = 150 if big else 70
	fireworks.restart()


func _finale() -> void:
	for i in 6:
		var d := Vector3(randf_range(-1, 1), randf_range(0.3, 1.0), randf_range(-1, 1)).normalized()
		_burst(sky.basis.inverse() * d, true)
		sfx_ok.play()
		await get_tree().create_timer(0.7).timeout


func _start_connect() -> void:
	_pick_target()
	_clear_extras()
	for i in target.seg_a.size():
		for v: Vector3 in [target.seg_a[i], target.seg_b[i]]:
			var known := false
			for n in nodes:
				if n.distance_to(v) < 0.002:
					known = true
					break
			if not known:
				nodes.append(v)
	for v in nodes:
		var r := _quad_node(deg_to_rad(4.0) * R * 0.9, ring_mat_todo)
		r.position = v * R * 0.9
		sky.add_child(r)
		node_rings.append(r)
		tapped.append(false)
	_speak("Verbinde die Sterne vom Sternbild %s." % target.title)
	_refresh_panel()


func _tap() -> void:
	var dir := _pointer_dir()
	if dir.y < 0.03:
		return
	var p := sky.global_transform.basis.inverse() * dir
	var best := -1
	var best_d := deg_to_rad(TAP_DEG)
	for i in nodes.size():
		if not tapped[i]:
			var d := p.angle_to(nodes[i])
			if d < best_d:
				best_d = d
				best = i
	if best < 0:
		_buzz(0.15, 0.04)
		flash("Zeig genau auf einen leuchtenden Ring.", 2.5)
		_refresh_panel()
		return
	tapped[best] = true
	node_rings[best].material_override = ring_mat_done
	var done := tapped.count(true)
	sfx_tap.pitch_scale = 0.8 + 0.6 * float(done) / nodes.size()
	sfx_tap.play()
	_buzz(0.5, 0.06)
	if done == nodes.size():
		_on_found()
	else:
		_refresh_panel()


func _on_found() -> void:
	phase = Phase.FOUND
	found_count += 1
	sfx_ok.play()
	_buzz(0.9, 0.2)
	hint_ring.visible = false
	flash("", 0.0)
	if mode == Mode.JAGD:
		jagd_found += 1
		jagd_total += 1
		jagd_done.append(target.id)
		auto_t = 10.0
		_burst(target.center)
		_speak("Super! Das ist %s. %s" % [target.title, _first_sentence(target.text)])
	else:
		_speak("Richtig! Das ist %s. %s" % [target.title, target.text])
	_refresh_panel()


func _polar_set(step: int) -> void:
	polar_step = step
	search_t = 0.0
	flash("", 0.0)
	for n in polar_md:
		n.visible = step >= 1
	for n in polar_k:
		n.visible = step >= 2
	polar_line.visible = step >= 2
	polar_pol.visible = step >= 3
	hint_ring.visible = false
	var speech := [
		"Such den Großen Wagen im Norden.",
		"Das sind Merak und Dubhe, die Hinterkante vom Wagenkasten.",
		"Lege den Abstand der beiden Sterne fünfmal nach oben an.",
		"Das ist der Polarstern. Er zeigt immer nach Norden."]
	_speak(speech[step])
	_refresh_panel()


func _polar_select() -> void:
	match polar_step:
		0:
			var uma: Figure = fig_by_id["UMa"]
			if _pick_figure(_pointer_dir()) == uma:
				sfx_ok.play()
				_polar_set(1)
			else:
				sfx_no.play()
				flash("Das ist noch nicht der Wagen. Er steht im Norden.", 3.0)
				_refresh_panel()
		1, 2:
			sfx_tap.play()
			_polar_set(polar_step + 1)
		_:
			sfx_ok.play()
			_polar_set(0)


func flash(t: String, secs: float) -> void:
	flash_text = t
	flash_t = secs


func _refresh_foot() -> void:
	var sel := "vorlesen" if mode == Mode.ENTDECKEN else "auswählen / weiter"
	if mode == Mode.JAGD:
		sel = "gefunden!"
	var stick := "Stick links/rechts dreht, hoch/runter: Sternmenge" if mode == Mode.ENTDECKEN \
		else "Stick hoch/runter: Sternmenge"
	foot_label.visible = mode != Mode.JAGD
	foot_label.text = "Auslöser: %s · Grip: nächstes Spiel\nA/X: Jahreszeit · B/Y: Hilfslinien\n%s\nStickdruck: Tafel zu mir · Tafel mit Auslöser ziehen\nLetzte Taste: %s" % [sel, stick, last_btn]


func _refresh_panel() -> void:
	title_label.text = "%s · %s" % [MODE_NAMES[mode], SEASONS[season]]
	foot_label.visible = mode != Mode.JAGD
	var jagd := mode == Mode.JAGD
	var in_round := jagd and (phase == Phase.LOOKING or phase == Phase.FOUND) and target != null
	for i in badges.size():
		badges[i].visible = jagd
		(badges[i].material_override as StandardMaterial3D).albedo_color = \
			Color(1.0, 0.85, 0.3, 1.0) if i < jagd_found else Color(0.45, 0.45, 0.55, 0.8)
	big_label.visible = in_round
	card.visible = in_round
	card_cap.visible = in_round
	body_label.width = 300.0 if in_round else 640.0
	body_label.position.y = 0.04 if in_round else (0.095 if jagd else 0.11)
	var top := ""
	if mode == Mode.VERBINDEN:
		top = "Gefunden: %d\n\n" % found_count
	var body := ""
	match mode:
		Mode.JAGD:
			match phase:
				Phase.INTRO:
					body = "Willkommen, Sternenforscher!\n\nZeig mit dem Controller auf den Himmel. Ich sage dir ein Sternbild, und du findest es. Wenn du es gefunden hast, zieh am Auslöser.\n\nAuslöser: Los geht's!"
				Phase.SEASON:
					body = "Super! Fünf Sternbilder gefunden!\n\nGleich dreht sich der Himmel zur nächsten Jahreszeit."
				Phase.DONE:
					body = "Du bist Sternen-Meister!\n\nDu hast alle %d Sternbilder gefunden!\n\nAuslöser: noch einmal spielen" % (SEASON_GOAL * SEASONS.size())
				Phase.FOUND:
					big_label.text = target.title.to_upper() + "!"
					body = "%s\n\nWeiter: Auslöser" % _first_sentence(target.text)
				_:
					big_label.text = "Finde: " + target.title.to_upper()
					var warm: Array[String] = ["Heiß! Jetzt auslösen!", "Warm ...", "Lauwarm", "Kalt"]
					body = warm[maxi(warm_cat, 0) if warm_cat >= 0 else 3]
					if flash_t > 0.0:
						body = flash_text
					if search_t > 12.0:
						body += "\n\n" + _where(target)
		Mode.ENTDECKEN:
			if hover_fig != null:
				body = "%s\n\n%s\n\nZu sehen: %s" % [hover_fig.title.to_upper(), hover_fig.text, hover_fig.zeit]
			else:
				body = "Zeig mit dem Controller auf den Himmel. Wenn du auf eine Sternbild-Figur zeigst, leuchtet sie auf und du erfährst, wie sie heißt.\n\nDreh dich einmal ganz herum!"
			body = (flash_text + "\n\n" if flash_t > 0.0 else "") + body
		Mode.VERBINDEN:
			if phase == Phase.FOUND:
				body = "Geschafft! Das ist %s.\n\n%s\n\nAuslöser: nächstes Sternbild" % [target.title.to_upper(), target.text]
			else:
				body = "Verbinde die Sterne vom\n%s\n\nZeig auf einen leuchtenden Ring und drück den Auslöser.\nGeschafft: %d von %d" % [target.title.to_upper(), tapped.count(true), nodes.size()]
				if flash_t > 0.0:
					body = flash_text + "\n\n" + body
				if search_t > TIPP_AFTER_S:
					body += "\n\nTipp: " + target.tipp
			body = top + body
		Mode.POLARSTERN:
			match polar_step:
				0:
					body = "%sSo findest du den Polarstern.\n\nSchritt 1: Such den Großen Wagen im Norden. Er leuchtet schon. Zeig darauf und drück den Auslöser.\n\nSiehst du ihn nicht? Drück A/X für eine andere Jahreszeit." % (flash_text + "\n\n" if flash_t > 0.0 else "")
				1:
					body = "Schritt 2: Das sind Merak und Dubhe, die Hinterkante vom Wagenkasten.\n\nAuslöser: weiter"
				2:
					body = "Schritt 3: Miss den Abstand zwischen Merak und Dubhe und leg ihn fünfmal nach oben an. Zähl die Ringe mit!\n\nAuslöser: weiter"
				_:
					body = "Das ist der Polarstern! Er steht fast genau im Norden und bewegt sich kaum. Wenn du ihn ansiehst, schaust du nach Norden.\n\nAuslöser: nochmal"
	body_label.text = body


func _apply_sky() -> void:
	sky.basis = _sky_basis(lst_cur)


func _process(delta: float) -> void:
	run_t += delta
	# Der Himmel folgt dem Kopf, damit er unendlich weit wirkt
	sky.global_position = cam.global_position
	if in_xr and not tablet_placed and run_t > 1.5:
		tablet_placed = true
		_place_tablet()
		_refresh_foot()
	_poll_controllers(delta)
	if drag_ctrl != null:
		tablet.global_position = drag_ctrl.global_position - drag_ctrl.global_transform.basis.z.normalized() * drag_dist
		_face_head()
	if rotating:
		lst_cur = move_toward(lst_cur, lst_target, deg_to_rad(40.0) * delta)
		_apply_sky()
		if is_equal_approx(lst_cur, lst_target):
			rotating = false
			if mode == Mode.JAGD:
				_jagd_next()
			elif mode == Mode.VERBINDEN:
				_start_connect()
			else:
				_refresh_panel()
	var new_season := int(round(fposmod(rad_to_deg(lst_cur) / 15.0 - 5.0, 24.0) / 6.0)) % SEASONS.size()
	if new_season != season:
		season = new_season
		if not rotating:
			_refresh_panel()
	if flash_t > 0.0:
		flash_t -= delta
		if flash_t <= 0.0:
			flash_text = ""
			_refresh_panel()
	var pulse := 0.75 + 0.25 * sin(Time.get_ticks_msec() * 0.005)
	ring_mat_todo.albedo_color.a = pulse

	var dir := _pointer_dir()
	_update_pointer(dir)
	if rotating:
		pass
	elif mode == Mode.ENTDECKEN:
		_update_hover(dir, delta)
	elif mode == Mode.POLARSTERN:
		search_t += delta
		if polar_step == 0 and search_t > TIPP_AFTER_S:
			_show_hint_fig(fig_by_id["UMa"])
	elif mode == Mode.JAGD:
		_jagd_process(dir, delta)
	elif phase == Phase.LOOKING:
		search_t += delta
		panel_timer += delta
		if panel_timer > 1.0:
			panel_timer = 0.0
			_refresh_panel()
	_update_lines(delta)
	_update_labels()


## Heiß-Kalt-Spiel: Zielkreis, Vibration und Text zeigen, wie nah man am Sternbild ist.
func _jagd_process(dir: Vector3, delta: float) -> void:
	if phase == Phase.FOUND:
		auto_t -= delta
		if auto_t <= 0.0:
			_jagd_next()
		return
	if phase != Phase.LOOKING or target == null:
		return
	search_t += delta
	panel_timer += delta
	if panel_timer > 1.0:
		panel_timer = 0.0
		_refresh_panel()
	var d := 90.0
	if dir.y > 0.0:
		d = rad_to_deg(_arc_dist(sky.global_transform.basis.inverse() * dir, target))
	var cat := 3
	if d < HIT_DEG:
		cat = 0
	elif d < 16.0:
		cat = 1
	elif d < 32.0:
		cat = 2
	if cat != warm_cat:
		warm_cat = cat
		_refresh_panel()
	var cols: Array[Color] = [Color(1.0, 0.3, 0.2), Color(1.0, 0.65, 0.2), Color(0.9, 0.95, 0.4), Color(0.4, 0.7, 1.0)]
	pointer_mat.albedo_color = cols[cat]
	buzz_t -= delta
	if buzz_t <= 0.0 and d < 40.0:
		buzz_t = lerpf(0.12, 0.8, d / 40.0)
		_buzz(lerpf(0.7, 0.1, d / 40.0), 0.03)
	if search_t > 30.0 or wrong_tries >= 3:
		_show_hint_fig(target)


func _update_pointer(dir: Vector3) -> void:
	if not (mode == Mode.JAGD and phase == Phase.LOOKING):
		pointer_mat.albedo_color = Color(0.6, 0.95, 1.0, 0.9)
	var show := dir.y > 0.03 and not rotating and drag_ctrl == null
	pointer_ring.visible = show
	if show:
		pointer_ring.global_position = cam.global_position + dir * R * 0.9


func _update_hover(dir: Vector3, delta: float) -> void:
	var cand := _pick_figure(dir)
	if cand != hover_cand:
		hover_cand = cand
		hover_t = 0.0
	else:
		hover_t += delta
	if hover_t > 0.12 and hover_fig != cand:
		hover_fig = cand
		if cand != null:
			_buzz(0.25, 0.04)
		_refresh_panel()


func _show_hint_fig(f: Figure) -> void:
	hint_ring.visible = true
	hint_ring.position = f.center * R * 0.9
	var s := 1.0 + 0.12 * sin(Time.get_ticks_msec() * 0.006)
	hint_ring.scale = Vector3(s, s, 1.0)


func _update_lines(delta: float) -> void:
	for f in figures:
		var goal := HELP_LEVEL if help_on else 0.0
		match mode:
			Mode.ENTDECKEN:
				if f == hover_fig:
					goal = 1.0
			Mode.JAGD:
				if f == target and target != null:
					if phase == Phase.FOUND:
						goal = 1.0
					elif search_t > 30.0 or wrong_tries >= 3:
						goal = maxf(goal, 0.4)
			Mode.VERBINDEN:
				if f == target and phase == Phase.FOUND:
					goal = 1.0
			Mode.POLARSTERN:
				if f.id == "UMa" or (f.id == "UMi" and polar_step >= 3):
					goal = 1.0
		f.level = move_toward(f.level, goal, delta * 3.0)
		f.mesh_node.visible = f.level > 0.01
		if f.mesh_node.visible:
			f.mat.albedo_color.a = f.level


func _update_labels() -> void:
	for ns in named_stars:
		ns.label.visible = help_on and (sky.basis * ns.dir).y > 0.06
	var shown: Figure = null
	if mode == Mode.ENTDECKEN:
		shown = hover_fig
	elif (mode == Mode.JAGD or mode == Mode.VERBINDEN) and phase == Phase.FOUND and target != null:
		shown = target
	if shown != null and not rotating:
		name_label.text = shown.title
		name_label.visible = true
		var c := sky.global_transform.basis * shown.center
		name_label.global_position = sky.global_position + c * R * 0.92 + Vector3(0, 6.0, 0)
	else:
		name_label.visible = false
