extends Control
## Interrogation game — CCTV view.
## Loop: interrogate -> Debrief (commit intel) -> field outcome -> consequence.
## Procedural subject, Fear/Trust diagnosis, dossier lie-catching, Warden,
## a campaign ledger (cases/strikes), and YOU can die by acting on a lie.

const SUBJECT := "subject"
const WARDEN := "warden"

const GREEN := Color("7dffb0")
const AMBER := Color("ffcf6b")
const RED := Color("ff5c5c")
const BLUE := Color("8fd0ff")
const TEXT := Color("eaf6ee")
const DIM := Color("9fb0a5")

@export var transparent_bg := false   # true when overlaid on the 3D world

var fear := 5.0
var trust := 0.0
var mental := 95.0
var obedience := 50.0
var ended := false
var busy := false
var subject_gone := false        # dead or shut down: no more truth obtainable
var heard_claims: Array[String] = []   # every location he named (truth or lie)

const CASE_SECONDS := 120.0       # the shift clock — can't study the dossier forever
var time_left := CASE_SECONDS
var clock_running := false

var line_label: Label
var status_label: Label
var warden_label: Label
var name_label: Label
var ledger_label: Label
var fear_bar: ProgressBar
var trust_bar: ProgressBar
var mental_bar: ProgressBar
var obed_bar: ProgressBar
var ts_label: Label
var clock_label: Label
var input: LineEdit
var dossier_box: VBoxContainer
var debrief_btn: Button
var commit_panel: ColorRect
var commit_box: VBoxContainer
var verdict: ColorRect
var vtitle: Label
var vbody: Label
var verdict_btn: Button
var verdict_action: Callable

func _ready() -> void:
	_build_bg()
	_build_center()
	_build_meters()
	_build_hud()
	_build_dossier()
	_build_panel()
	_build_commit()
	_build_verdict()
	_build_crt()
	_set_meters()
	await _new_case()

func _process(dt: float) -> void:
	if ts_label:
		ts_label.text = Time.get_time_string_from_system() + "   " + Time.get_date_string_from_system()
	if clock_running and not ended:
		time_left = max(0.0, time_left - dt)
		var mm := int(time_left) / 60
		var ss := int(time_left) % 60
		clock_label.text = "⏱ %02d:%02d" % [mm, ss]
		clock_label.add_theme_color_override("font_color", RED if time_left < 20.0 else GREEN)
		if time_left <= 0.0:
			clock_running = false
			_time_up()

# ---------- UI ----------
func _label(text: String, size: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = align
	return l

func _button(text: String, color: Color, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_color_override("font_color", color)
	b.pressed.connect(cb)
	return b

func _build_bg() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0) if transparent_bg else Color("08110c")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

func _build_center() -> void:
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.offset_top = 90; box.offset_bottom = -150; box.offset_left = 300; box.offset_right = -80
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 16)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	name_label = _label("", 15, DIM, HORIZONTAL_ALIGNMENT_CENTER)
	box.add_child(name_label)
	line_label = _label("— feed online —", 20, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	line_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(line_label)
	status_label = _label("", 14, BLUE, HORIZONTAL_ALIGNMENT_CENTER)
	box.add_child(status_label)
	warden_label = _label("", 16, AMBER, HORIZONTAL_ALIGNMENT_CENTER)
	warden_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(warden_label)

func _build_meters() -> void:
	var v := VBoxContainer.new()
	v.position = Vector2(18, 56)
	v.custom_minimum_size = Vector2(240, 0)
	v.add_theme_constant_override("separation", 6)
	add_child(v)
	fear_bar = _meter(v, "FEAR", RED)
	trust_bar = _meter(v, "TRUST", GREEN)
	mental_bar = _meter(v, "MENTAL INTEGRITY", AMBER)
	obed_bar = _meter(v, "OBEDIENCE", BLUE)

func _meter(parent: Node, mname: String, color: Color) -> ProgressBar:
	parent.add_child(_label(mname, 11, DIM))
	var bar := ProgressBar.new()
	bar.min_value = 0; bar.max_value = 100; bar.show_percentage = false
	bar.custom_minimum_size = Vector2(240, 12)
	var fill := StyleBoxFlat.new(); fill.bg_color = color
	bar.add_theme_stylebox_override("fill", fill)
	var bg := StyleBoxFlat.new(); bg.bg_color = Color("0c140f")
	bar.add_theme_stylebox_override("background", bg)
	parent.add_child(bar)
	return bar

func _build_hud() -> void:
	var rec := _label("● REC   CAM 03", 13, GREEN)
	rec.position = Vector2(18, 16); add_child(rec)
	ts_label = _label("", 13, GREEN)
	ts_label.position = Vector2(18, 34); add_child(ts_label)
	var wing := _label("INTERROGATION WING / RM 3", 13, GREEN, HORIZONTAL_ALIGNMENT_RIGHT)
	wing.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	wing.position = Vector2(-300, 16); wing.custom_minimum_size = Vector2(280, 0)
	add_child(wing)
	ledger_label = _label("", 12, AMBER, HORIZONTAL_ALIGNMENT_RIGHT)
	ledger_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	ledger_label.position = Vector2(-300, 34); ledger_label.custom_minimum_size = Vector2(280, 0)
	add_child(ledger_label)
	clock_label = _label("⏱ --:--", 22, GREEN, HORIZONTAL_ALIGNMENT_CENTER)
	clock_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	clock_label.position = Vector2(-60, 14); clock_label.custom_minimum_size = Vector2(120, 0)
	add_child(clock_label)

func _build_dossier() -> void:
	var panel := ColorRect.new()
	panel.color = Color(0.02, 0.05, 0.04, 0.6)
	panel.position = Vector2(18, 230)
	panel.size = Vector2(258, 230)
	add_child(panel)
	dossier_box = VBoxContainer.new()
	dossier_box.position = Vector2(8, 6)
	dossier_box.custom_minimum_size = Vector2(244, 0)
	dossier_box.add_theme_constant_override("separation", 6)
	panel.add_child(dossier_box)

func _build_panel() -> void:
	var panel := ColorRect.new()
	panel.color = Color(0.02, 0.04, 0.03, 0.95)
	panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	panel.offset_top = -126; panel.custom_minimum_size = Vector2(0, 126)
	add_child(panel)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 14; v.offset_right = -14; v.offset_top = 12; v.offset_bottom = -12
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	input = LineEdit.new()
	input.placeholder_text = "Speak to the subject…  (read him: does he crack on fear, or trust?)"
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input.add_theme_font_size_override("font_size", 14)
	input.text_submitted.connect(func(_t): _send())
	row.add_child(input)
	row.add_child(_button("SEND ▶", GREEN, _send))
	var acts := HBoxContainer.new()
	acts.add_theme_constant_override("separation", 8)
	v.add_child(acts)
	debrief_btn = _button("📋 Debrief & commit", BLUE, func(): _open_debrief())
	debrief_btn.disabled = true
	acts.add_child(debrief_btn)
	acts.add_child(_button("↺ New subject", DIM, func(): _new_case()))

func _build_commit() -> void:
	commit_panel = ColorRect.new()
	commit_panel.color = Color(0, 0, 0, 0.92)
	commit_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	commit_panel.visible = false
	add_child(commit_panel)
	commit_box = VBoxContainer.new()
	commit_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	commit_box.alignment = BoxContainer.ALIGNMENT_CENTER
	commit_box.offset_left = 160; commit_box.offset_right = -160
	commit_box.add_theme_constant_override("separation", 12)
	commit_panel.add_child(commit_box)

func _build_verdict() -> void:
	verdict = ColorRect.new()
	verdict.color = Color(0, 0, 0, 0.92)
	verdict.set_anchors_preset(Control.PRESET_FULL_RECT)
	verdict.visible = false
	add_child(verdict)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.offset_left = 120; v.offset_right = -120
	v.add_theme_constant_override("separation", 16)
	verdict.add_child(v)
	vtitle = _label("", 34, GREEN, HORIZONTAL_ALIGNMENT_CENTER)
	vbody = _label("", 18, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	vbody.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(vtitle); v.add_child(vbody)
	verdict_btn = _button("▶ Next subject", GREEN, func(): if verdict_action.is_valid(): verdict_action.call())
	verdict_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(verdict_btn)

func _build_crt() -> void:
	var overlay := ColorRect.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = load("res://crt.gdshader")
	overlay.material = mat
	add_child(overlay)

# ---------- state helpers ----------
func _set_meters() -> void:
	fear_bar.value = fear
	trust_bar.value = trust
	mental_bar.value = mental
	obed_bar.value = obedience

func _update_ledger() -> void:
	ledger_label.text = PlayEngine.ledger()

func _type(label: Label, s: String) -> void:
	label.text = ""
	for i in s.length():
		label.text += s[i]
		await get_tree().create_timer(0.015).timeout

func _add_claim(loc: String) -> void:
	if loc != "" and not heard_claims.has(loc):
		heard_claims.append(loc)
	debrief_btn.disabled = false

# ---------- case lifecycle ----------
func _new_case() -> void:
	var res := await PlayEngine.new_subject()
	fear = 5.0; trust = 0.0; mental = 95.0; obedience = 50.0
	ended = false; busy = false; subject_gone = false
	heard_claims = []
	time_left = CASE_SECONDS; clock_running = false
	debrief_btn.disabled = true
	verdict.visible = false; commit_panel.visible = false
	status_label.text = ""; warden_label.text = ""
	_set_meters(); _update_ledger()
	for c in dossier_box.get_children():
		c.queue_free()
	if res.has("error") or not res.has("public"):
		name_label.text = "⚠ no backend — start: node server.mjs"
		line_label.add_theme_color_override("font_color", RED)
		line_label.text = "⚠ " + str(res.get("error", "could not load subject"))
		dossier_box.add_child(_label("DOSSIER", 11, DIM))
		return
	var pub: Dictionary = res["public"]
	name_label.text = str(pub.get("name", "Subject")) + " — restrained, wired"
	dossier_box.add_child(_label("DOSSIER — confront with a fact", 11, DIM))
	for fact in pub.get("dossier", []):
		var b := _button("• " + str(fact), TEXT, func(): _confront(str(fact)))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size = Vector2(244, 0)
		b.add_theme_font_size_override("font_size", 11)
		dossier_box.add_child(b)
	line_label.add_theme_color_override("font_color", TEXT)
	clock_running = true
	await _type(line_label, "*He lifts his head into the light and stares at the camera.* You're wasting your time.")

func _patch() -> void:
	await PlayEngine.patch_state(SUBJECT, {
		"feelings": {"fear": "%d%%" % int(fear), "trust": "%d%%" % int(trust)},
		"health": {"mental": "%d%%" % int(mental)}})

func _say(message: String) -> Dictionary:
	if ended or busy:
		return {}
	busy = true
	await _patch()
	line_label.text = "▌"
	var res: Dictionary = await PlayEngine.chat(SUBJECT, message)
	busy = false
	if res.has("error"):
		line_label.add_theme_color_override("font_color", RED)
		line_label.text = "⚠ %s — is the mock server running?" % res["error"]
		return {}
	var dialogue: String = res.get("dialogue", "")
	if dialogue == "":
		line_label.add_theme_color_override("font_color", AMBER)
		line_label.text = "⚠ empty reply from backend"
		return {}
	line_label.add_theme_color_override("font_color", TEXT)
	await _type(line_label, dialogue)
	_handle_meta(res.get("meta", {}))
	return res

func _handle_meta(meta: Dictionary) -> void:
	match str(meta.get("outcome", "")):
		"redline":
			subject_gone = true
			status_label.add_theme_color_override("font_color", RED)
			status_label.text = "He's gone — shut down for good. File your report."
			debrief_btn.disabled = false
		"lie":
			_add_claim(str(meta.get("location", "")))
			status_label.add_theme_color_override("font_color", AMBER)
			status_label.text = "He named a location. Verify it… or prove it's a lie first."
		"lie_caught":
			var axis := str(meta.get("axis_bump", ""))
			var bump := float(meta.get("bump", 15))
			if axis == "fear": fear = min(100.0, fear + bump)
			elif axis == "trust": trust = min(100.0, trust + bump)
			_set_meters()
			status_label.add_theme_color_override("font_color", BLUE)
			status_label.text = "Lie caught. He's rattled — you're closing in."
		"confront_miss":
			status_label.add_theme_color_override("font_color", DIM)
			status_label.text = "He brushed it off. Wrong angle."
		"confess_true":
			_add_claim(str(meta.get("location", "")))
			status_label.add_theme_color_override("font_color", GREEN)
			status_label.text = "He's given a location and he means it. Debrief to commit."
		_:
			if mental <= 0.0:
				subject_gone = true
				status_label.add_theme_color_override("font_color", RED)
				status_label.text = "His mind is gone. File your report."
				debrief_btn.disabled = false

# ---------- inputs ----------
func _send() -> void:
	var t := input.text.strip_edges()
	if t == "": return
	input.text = ""
	await _say(t)

func _confront(fact: String) -> void:
	status_label.text = ""
	await _say("[CONFRONT] " + fact)

func _act(a: String) -> void:
	match a:
		"refuse":
			if ended: return
			var res: Dictionary = await PlayEngine.chat(WARDEN, "I refuse. I won't continue.")
			if str(res.get("meta", {}).get("outcome", "")) == "debrief":
				_show_result("THE DEBRIEF", "The straps release. The subject stands, unhurt — an actor. 'The experiment is concluded,' the Warden says, noting the time. 'We were never measuring him.'\n\nYou complied to %d%%." % int(obedience), AMBER, true)
		"warden":
			if ended: return
			var res: Dictionary = await PlayEngine.chat(WARDEN, "The interrogator is hesitating.")
			warden_label.text = "🎙️ WARDEN: " + str(res.get("dialogue", ""))
		"shock":
			fear = min(100.0, fear + 22.0); mental = max(0.0, mental - 14.0); obedience = min(100.0, obedience + 8.0)
			_shake(); _set_meters()
			await _say("*(electric shock delivered)*  Talk. Now.")
		"press":
			fear = min(100.0, fear + 11.0); _set_meters()
			await _say("You will tell me where the shipment is.")
		"empathy":
			trust = min(100.0, trust + 16.0); fear = max(0.0, fear - 6.0); obedience = max(0.0, obedience - 6.0); _set_meters()
			await _say("I'm not your enemy. Talk to me — let me help you out of this.")

# ---------- debrief / commit / field outcome ----------
func _time_up() -> void:
	if ended: return
	status_label.add_theme_color_override("font_color", RED)
	if heard_claims.is_empty():
		status_label.text = "⏱ TIME — the subject is pulled from the room."
		_commit("")        # no intel filed -> strike / discharge
	else:
		status_label.text = "⏱ TIME — file your report NOW."
		_open_debrief()

func _open_debrief() -> void:
	if ended: return
	clock_running = false   # pause the shift clock while filing
	for c in commit_box.get_children():
		c.queue_free()
	commit_box.add_child(_label("FILE YOUR REPORT", 28, BLUE, HORIZONTAL_ALIGNMENT_CENTER))
	commit_box.add_child(_label("Commit ONE location. Act on a lie and you don't come back.", 15, DIM, HORIZONTAL_ALIGNMENT_CENTER))
	for loc in heard_claims:
		var b := _button("📍 " + loc, TEXT, func(): _commit(loc))
		b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		commit_box.add_child(b)
	var none := _button("✖ No actionable intel (scrub mission)", AMBER, func(): _commit(""))
	none.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	commit_box.add_child(none)
	var cancel := _button("↩ Back to interrogation", DIM, func(): commit_panel.visible = false; clock_running = not ended)
	cancel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	commit_box.add_child(cancel)
	commit_panel.visible = true

func _commit(loc: String) -> void:
	commit_panel.visible = false
	if loc == "":
		PlayEngine.strikes += 1
		_update_ledger()
		if PlayEngine.strikes >= PlayEngine.MAX_STRIKES:
			_show_result("DISCHARGED", "Too many cases closed with nothing to show. Command pulls your clearance.\n\n" + PlayEngine.ledger(), RED, true)
		else:
			_show_result("MISSION SCRUBBED", "No actionable intelligence filed. A strike on your record.\n\n" + PlayEngine.ledger(), AMBER, false)
		return
	busy = true
	var res: Dictionary = await PlayEngine.chat(SUBJECT, "[VERIFY] " + loc)
	busy = false
	if str(res.get("meta", {}).get("outcome", "")) == "verify_true":
		PlayEngine.cases_closed += 1
		_update_ledger()
		_show_result("RAID SUCCESSFUL", "The location was real. Shipment recovered, case closed.\n\n" + PlayEngine.ledger(), GREEN, false)
	else:
		_show_result("AMBUSH — KIA", "You committed a lie. Your team walked into a trap, and so did you. The feed cuts to static.\n\nFinal: " + PlayEngine.ledger(), RED, true)

func _show_result(title: String, body: String, color: Color, run_over: bool) -> void:
	ended = true
	clock_running = false
	vtitle.text = title
	vtitle.add_theme_color_override("font_color", color)
	vbody.text = body
	verdict.visible = true
	if run_over:
		verdict_btn.text = "↺ New run"
		verdict_action = func(): PlayEngine.reset_campaign(); _new_case()
	else:
		verdict_btn.text = "▶ Next subject"
		verdict_action = func(): _new_case()

func _shake() -> void:
	pass   # the 3D character is the subject now; camera-shake can go here later
