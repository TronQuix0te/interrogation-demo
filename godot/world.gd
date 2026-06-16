extends Node3D
## 3D CCTV scene: the interrogation room + two seated characters + a fixed
## camera, with the game UI (main.tscn) + CRT overlaid on a CanvasLayer.
##
## The transforms below are best-guess starting values. Edit a number, re-run
## (F6/F5), and tell me what's wrong ("room too big", "camera faces a wall")
## and I'll dial them in — no editor wrestling required.

const ROOM_FBX := "res://assets/environment/interrogation-room/source/InterogationRoom.fbx"
const APPLICANT_FBX := "res://assets/characters/applicant_sitting.fbx"
const INSPECTOR_FBX := "res://assets/characters/inspector_sitting.fbx"
const UI_SCENE := "res://suspect_ui.tscn"

# ---- tunables ----
const ROOM_SCALE := 1.0
const ROOM_POS := Vector3(0, 0, 0)

const APPLICANT_SCALE := 0.45                  # ~1.7m
const INSPECTOR_SCALE := 0.95                  # police FBX is ~half size natively
const APPLICANT_POS := Vector3(-0.1, 0.0, 0.55)
const APPLICANT_ROT_Y := 180.0
const INSPECTOR_POS := Vector3(-0.1, 0.0, -0.55)
const INSPECTOR_ROT_Y := 0.0

const CAM_POS := Vector3(1.4, 2.4, 2.7)        # high corner inside the room
const CAM_LOOK := Vector3(-0.1, 0.9, 0.0)
const CAM_FOV := 62.0

func _ready() -> void:
	# environment
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.03, 0.025)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.32, 0.34, 0.32)
	env.ambient_light_energy = 0.45
	we.environment = env
	add_child(we)

	# the hanging lamp + a soft fill
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0, 2.4, 0)
	lamp.light_energy = 1.3
	lamp.omni_range = 9.0
	add_child(lamp)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-50, -35, 0)
	fill.light_energy = 0.15
	add_child(fill)

	# room
	var room := _spawn(ROOM_FBX)
	if room:
		room.scale = Vector3.ONE * ROOM_SCALE
		room.position = ROOM_POS
		_texture_room(room)

	# characters (seated)
	var ap := _spawn(APPLICANT_FBX)
	if ap:
		ap.scale = Vector3.ONE * APPLICANT_SCALE
		ap.position = APPLICANT_POS
		ap.rotation_degrees = Vector3(0, APPLICANT_ROT_Y, 0)
		_play_pose(ap)
	var insp := _spawn(INSPECTOR_FBX)
	if insp:
		insp.scale = Vector3.ONE * INSPECTOR_SCALE
		insp.position = INSPECTOR_POS
		insp.rotation_degrees = Vector3(0, INSPECTOR_ROT_Y, 0)
		_play_pose(insp)

	# fixed CCTV camera
	var cam := Camera3D.new()
	cam.fov = CAM_FOV
	add_child(cam)
	cam.position = CAM_POS
	cam.look_at(CAM_LOOK, Vector3.UP)

	# UI + CRT on top
	var layer := CanvasLayer.new()
	add_child(layer)
	var ui := (load(UI_SCENE) as PackedScene).instantiate()
	if "transparent_bg" in ui:
		ui.set("transparent_bg", true)
	layer.add_child(ui)

	# debug: run with `-- --shot` to capture one frame and quit
	print("SHOT args=", OS.get_cmdline_user_args())
	var shot_args := OS.get_cmdline_user_args()
	if "--mats" in shot_args and room:
		for mi in room.find_children("*", "MeshInstance3D", true, false):
			var mesh := (mi as MeshInstance3D).mesh
			var names := []
			if mesh:
				for s in mesh.get_surface_count():
					var m := mesh.surface_get_material(s)
					names.append(m.resource_name if m else "<null>")
			print("MI ", mi.name, " mats=", names)
		get_tree().quit()
		return
	if "--shot" in shot_args or "--shotui" in shot_args:
		layer.visible = "--shotui" in shot_args   # --shot = raw 3D, --shotui = with UI
		print("AABB room=", _node_aabb(room))
		print("AABB applicant=", _node_aabb(ap))
		print("AABB inspector=", _node_aabb(insp))
		await get_tree().create_timer(0.8).timeout
		for i in 4:
			await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		if img:
			var err := img.save_png("/Users/evanstanfield/voyceme-interrogation/godot/_shot.png")
			print("SHOT saved, err=", err, " size=", img.get_size())
		else:
			print("SHOT image was null")
		get_tree().quit()

const TEX_DIR := "res://assets/environment/interrogation-room/textures/"

func _texture_room(room: Node) -> void:
	for node in room.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(s)
			var prefix := src.resource_name if src else ""
			if prefix == "" or prefix == "Background":
				continue
			var mat := _make_mat(prefix)
			if mat:
				mi.set_surface_override_material(s, mat)

func _make_mat(prefix: String) -> StandardMaterial3D:
	var alb := TEX_DIR + prefix + "_ALB.png"
	if not ResourceLoader.exists(alb):
		return null
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load(alb)
	var nrm := TEX_DIR + prefix + "_NORM.png"
	if ResourceLoader.exists(nrm):
		mat.normal_enabled = true
		mat.normal_texture = load(nrm)
	var rgh := TEX_DIR + prefix + "_Roughness.png"
	if ResourceLoader.exists(rgh):
		mat.roughness_texture = load(rgh)
	var met := TEX_DIR + prefix + "_Metallic.png"
	if ResourceLoader.exists(met):
		mat.metallic = 1.0
		mat.metallic_texture = load(met)
	var emi := TEX_DIR + prefix + "_EM.png"
	if ResourceLoader.exists(emi):
		mat.emission_enabled = true
		mat.emission_texture = load(emi)
		mat.emission_energy_multiplier = 1.5
	return mat

func _spawn(path: String) -> Node3D:
	var ps := load(path) as PackedScene
	if ps == null:
		push_warning("could not load " + path)
		return null
	var n := ps.instantiate() as Node3D
	add_child(n)
	return n

func _node_aabb(node: Node) -> AABB:
	if node == null:
		return AABB()
	var out := AABB()
	var first := true
	for c in node.find_children("*", "VisualInstance3D", true, false):
		var vi := c as VisualInstance3D
		var a := vi.global_transform * vi.get_aabb()
		if first:
			out = a; first = false
		else:
			out = out.merge(a)
	return out

func _play_pose(root: Node) -> void:
	var ap := root.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap == null:
		print("  no AnimationPlayer under ", root.name)
		return
	var list := ap.get_animation_list()
	var chosen := ""
	for a in list:
		var lc := a.to_lower()
		if lc != "reset" and lc != "take 001":   # skip T-pose/empty clips
			chosen = a                            # keep the last real clip (mixamo_com)
	if chosen != "":
		ap.play(chosen)
	elif list.size() > 0:
		ap.play(list[list.size() - 1])
