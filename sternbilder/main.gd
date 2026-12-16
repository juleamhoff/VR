extends Node3D
## Sternbilder für die Meta Quest 3S (Godot 4.8, OpenXR).
## Stehend umschauen, mit dem Controller auf Sternbilder zeigen.
##
## Bedienung:
##   Auslöser  = auswählen (Suchen) / nächstes Sternbild
##   Grip      = Spielart wechseln (Entdecken <-> Suchen)
##   A / X     = Jahreszeit weiter (der Himmel dreht sich)
##   B / Y     = Hilfslinien und Sternnamen an/aus
## Am PC zum Testen: Maus = zeigen, rechte Maustaste halten + ziehen = umschauen,
##   Linksklick = Auslöser, M = Spielart, J = Jahreszeit, H = Hilfslinien.
##
## Koordinaten: Der Himmel (Node "sky") liegt in Äquatorkoordinaten
## (x = cos(dec)·cos(ra), y = cos(dec)·sin(ra), z = sin(dec)). Seine Drehung
## (_sky_basis) macht daraus den Blick vom Beobachter: Norden = -Z, Osten = +X.

const R := 80.0                 # Abstand der Sterne in Metern
const LAT := 52.5               # Breitengrad (Norddeutschland)
const SEASONS: Array[String] = ["Winter", "Frühling", "Sommer", "Herbst"]
const SEASON_LST_H: Array[float] = [5.0, 11.0, 17.0, 23.0]   # Sternzeit am späten Abend
const HIT_DEG := 6.0            # so genau muss man zeigen
const MIN_ALT_DEG := 15.0       # darunter gilt ein Sternbild als nicht sichtbar
const LINE_DEG := 0.4           # Strichbreite der Sternbild-Linien
const TIPP_AFTER_S := 20.0
const RING_AFTER_S := 45.0
const HELP_LEVEL := 0.3         # Helligkeit der Hilfslinien

enum Mode { ENTDECKEN, SUCHEN }
enum Phase { LOOKING, FOUND }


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

var mode := Mode.ENTDECKEN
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
	_build_ground()
	_build_hud()
	_build_audio()
	_init_tts()
	lst_cur = deg_to_rad(SEASON_LST_H[0] * 15.0)
	lst_target = lst_cur
	_apply_sky()
	_enter_mode(Mode.ENTDECKEN)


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
	for i in data.size():
		var s: Array = data[i]
		var mag: float = s[2]
		var bv: float = s[3]
		var dir := _eq(s[0], s[1])
		var size_deg := 0.65 + pow(maxf(0.0, 6.2 - mag), 1.5) * 0.11
		var sz := deg_to_rad(size_deg) * R
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(sz, sz, 1.0)), dir * R))
		var bright := clampf(0.75 + (6.0 - mag) * 0.1, 0.75, 1.0)
		mm.set_instance_color(i, _bv_color(bv) * bright)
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
	for s: Dictionary in info["sterne"]:
		var ns := NamedStar.new()
		ns.title = s["name"]
		ns.dir = _eq(s["ra"], s["dec"])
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
	var tablet := Node3D.new()
	if in_xr:
		controllers[0].add_child(tablet)
		tablet.position = Vector3(0.0, 0.06, 0.0)
		tablet.rotation_degrees = Vector3(-65, 0, 0)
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
	bg.size = Vector2(0.38, 0.30)
	var bgn := MeshInstance3D.new()
	bgn.mesh = bg
	bgn.material_override = bgm
	tablet.add_child(bgn)
	title_label = _hud_label(44, Color(1.0, 0.88, 0.4), Vector3(-0.175, 0.14, 0.002), VERTICAL_ALIGNMENT_TOP)
	body_label = _hud_label(30, Color(0.95, 0.97, 1.0), Vector3(-0.175, 0.09, 0.002), VERTICAL_ALIGNMENT_TOP)
	foot_label = _hud_label(20, Color(0.6, 0.7, 0.8), Vector3(-0.175, -0.14, 0.002), VERTICAL_ALIGNMENT_BOTTOM)
	for l in [title_label, body_label, foot_label]:
		tablet.add_child(l)
	foot_label.text = "Auslöser: wählen   Grip: Spielart\nA/X: Jahreszeit   B/Y: Hilfslinien"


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
	match action_name:
		"trigger_click":
			pointer_ctrl = c
			_select()
		"grip_click":
			_toggle_mode()
		"ax_button":
			_next_season()
		"by_button":
			_toggle_help()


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
				_toggle_mode()
			KEY_J:
				_next_season()
			KEY_H:
				_toggle_help()


func _pointer_dir() -> Vector3:
	if in_xr:
		return -pointer_ctrl.global_transform.basis.z.normalized()
	# Am PC: Zeigen mit der Maus
	var mp := get_viewport().get_mouse_position()
	return cam.project_ray_normal(mp)


func _buzz(amp: float, dur: float) -> void:
	if in_xr:
		pointer_ctrl.trigger_haptic_pulse("haptic", 0.0, amp, dur, 0.0)


func _toggle_mode() -> void:
	_enter_mode(Mode.SUCHEN if mode == Mode.ENTDECKEN else Mode.ENTDECKEN)


func _toggle_help() -> void:
	help_on = not help_on
	_refresh_panel()


func _next_season() -> void:
	if rotating:
		return
	season = (season + 1) % SEASONS.size()
	# Immer vorwärts drehen: 6 Stunden Sternzeit = 90 Grad
	lst_target = lst_cur + deg_to_rad(90.0)
	rotating = true
	hover_fig = null
	hover_cand = null
	name_label.visible = false
	hint_ring.visible = false
	flash("Der Himmel dreht sich weiter: %s" % SEASONS[season], 4.0)
	_refresh_panel()


func _select() -> void:
	if rotating or mode == Mode.ENTDECKEN:
		return
	if phase == Phase.FOUND:
		_start_round()
		return
	var f := _pick_figure(_pointer_dir())
	if f == target:
		_on_found()
	elif f != null:
		sfx_no.play()
		_buzz(0.3, 0.08)
		flash("Nein, das ist %s. Such weiter nach %s." % [f.title, target.title], 4.0)
		_refresh_panel()
	else:
		sfx_no.play()
		_buzz(0.2, 0.05)
		flash("Dort ist kein Sternbild. Such weiter!", 3.0)
		_refresh_panel()


# ---------------------------------------------------------------- Spiel

func _enter_mode(m: Mode) -> void:
	mode = m
	hover_fig = null
	hover_cand = null
	hint_ring.visible = false
	name_label.visible = false
	help_on = (m == Mode.ENTDECKEN)
	if m == Mode.SUCHEN:
		found_count = 0
		last_target = null
		_start_round()
	else:
		target = null
		flash("", 0.0)
		_refresh_panel()


func _start_round() -> void:
	var cands: Array[Figure] = []
	for f in figures:
		if _is_visible(f) and f != last_target:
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
	_speak("Finde das Sternbild %s." % target.title)
	_refresh_panel()


func _on_found() -> void:
	phase = Phase.FOUND
	found_count += 1
	sfx_ok.play()
	_buzz(0.9, 0.2)
	hint_ring.visible = false
	flash("", 0.0)
	_speak("Richtig! Das ist %s. %s" % [target.title, target.text])
	_refresh_panel()


func flash(t: String, secs: float) -> void:
	flash_text = t
	flash_t = secs


func _refresh_panel() -> void:
	var head := "%s · %s" % ["Entdecken" if mode == Mode.ENTDECKEN else "Suchen", SEASONS[season]]
	if mode == Mode.SUCHEN:
		head += " · %d gefunden" % found_count
	title_label.text = head
	var body := ""
	if mode == Mode.ENTDECKEN:
		if hover_fig != null:
			body = "%s\n\n%s\n\nZu sehen: %s" % [hover_fig.title.to_upper(), hover_fig.text, hover_fig.zeit]
		else:
			body = "Zeig mit dem Controller auf den Himmel. Wenn du auf eine Sternbild-Figur zeigst, leuchtet sie auf und du erfährst, wie sie heißt.\n\nDreh dich einmal ganz herum!"
		if flash_t > 0.0:
			body = flash_text + "\n\n" + body
	elif phase == Phase.FOUND:
		body = "Richtig! Das ist %s.\n\n%s\n\nAuslöser: nächstes Sternbild" % [target.title.to_upper(), target.text]
	else:
		var top := "Finde das Sternbild:"
		if flash_t > 0.0:
			top = flash_text
		body = "%s\n\n%s\n\nZeig darauf und drück den Auslöser." % [top, target.title.to_upper()]
		if search_t > TIPP_AFTER_S:
			body += "\n\nTipp: " + target.tipp
	body_label.text = body


func _apply_sky() -> void:
	sky.basis = _sky_basis(lst_cur)


func _process(delta: float) -> void:
	# Der Himmel folgt dem Kopf, damit er unendlich weit wirkt
	sky.global_position = cam.global_position
	if rotating:
		lst_cur = move_toward(lst_cur, lst_target, deg_to_rad(40.0) * delta)
		_apply_sky()
		if is_equal_approx(lst_cur, lst_target):
			rotating = false
			if mode == Mode.SUCHEN:
				_start_round()
			else:
				_refresh_panel()
	if flash_t > 0.0:
		flash_t -= delta
		if flash_t <= 0.0:
			flash_text = ""
			_refresh_panel()

	var dir := _pointer_dir()
	_update_pointer(dir)
	if mode == Mode.ENTDECKEN and not rotating:
		_update_hover(dir, delta)
	elif mode == Mode.SUCHEN and phase == Phase.LOOKING and not rotating:
		search_t += delta
		panel_timer += delta
		if panel_timer > 1.0:
			panel_timer = 0.0
			_refresh_panel()
		if search_t > RING_AFTER_S:
			_show_hint_ring()
	_update_lines(delta)
	_update_labels()


func _update_pointer(dir: Vector3) -> void:
	var show := dir.y > 0.03 and not rotating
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
			_speak(cand.title)
		_refresh_panel()


func _show_hint_ring() -> void:
	hint_ring.visible = true
	hint_ring.position = target.center * R * 0.9
	var s := 1.0 + 0.12 * sin(Time.get_ticks_msec() * 0.006)
	hint_ring.scale = Vector3(s, s, 1.0)


func _update_lines(delta: float) -> void:
	for f in figures:
		var goal := HELP_LEVEL if help_on else 0.0
		if mode == Mode.ENTDECKEN:
			if f == hover_fig:
				goal = 1.0
		else:
			if f == target:
				if phase == Phase.FOUND:
					goal = 1.0
				elif search_t > RING_AFTER_S:
					goal = maxf(goal, 0.4)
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
	elif phase == Phase.FOUND:
		shown = target
	if shown != null and not rotating:
		name_label.text = shown.title
		name_label.visible = true
		var c := sky.global_transform.basis * shown.center
		name_label.global_position = sky.global_position + c * R * 0.92 + Vector3(0, 6.0, 0)
	else:
		name_label.visible = false
