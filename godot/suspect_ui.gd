extends Control
## Reverse interrogation — iMessage-style chat. YOU (suspect) vs the AI detective.
## Persistent 3-case campaign; the detective remembers across cases.

const TOTAL_CASES := 3
const ANSWER_SECONDS := 20.0
const MAX_TURNS := 5   # cases resolve on the strong early catches, before the model drifts
const WATCH_MODE := true   # true = AI suspect vs AI detective (auto); false = you play the suspect

const GREEN := Color("7dffb0")
const AMBER := Color("ffcf6b")
const RED := Color("ff5c5c")
const BLUE := Color("8fd0ff")
const TEXT := Color("eaf6ee")
const DIM := Color("9fb0a5")
const BUBBLE_YOU := Color("0a84ff")
const BUBBLE_DET := Color("2c2c2e")

@export var transparent_bg := false

var case_data := {}
var suspicion := 18.0
var threshold := 80.0
var turn := 0
var current_q := ""
var answering := false
var answer_time_left := ANSWER_SECONDS
var answer_window := ANSWER_SECONDS
var polygraph_active := false
var polygraph_used := false
var pending_choice := false
var recent_actions: Array = []   # last 2 actions, to block back-to-back repeats
var contradictions_log: Array = []
var banked_log: Array = []
var ended := false

var susp_bar: ProgressBar
var susp_num: Label
var casefile_win: ColorRect
var casefile_btn: Button
var chat_scroll: ScrollContainer
var chat_box: VBoxContainer
var input: LineEdit
var timer_bar: ProgressBar
var timer_label: Label
var nb_thought: Label
var nb_contradictions: Label
var nb_memories: Label
var verdict: ColorRect
var vtitle: Label
var vbody: Label
var again_btn: Button

func _case_path() -> String:
	return "res://cases/case-%02d.json" % (PlayEngine.case_index + 1)

func _ready() -> void:
	_load_case()
	_build_bg()
	_build_suspicion()
	_build_casefile()
	_build_chat()
	_build_notebook()
	_build_answer()
	_build_bottombar()
	_build_verdict()
	_build_crt()
	_set_meters()
	if PlayEngine.case_index == 0:
		PlayEngine.career_statements = []
		PlayEngine.reset_playthrough()
	await PlayEngine.reset_detective()   # clear raw transcript EVERY case; cross-case memory comes via the briefing
	await _begin_case()

func _process(dt: float) -> void:
	if answering and not ended:
		answer_time_left = max(0.0, answer_time_left - dt)
		timer_bar.value = answer_time_left
		timer_label.text = "%ds" % int(ceil(answer_time_left))
		var frac := answer_time_left / answer_window
		var c := GREEN if frac > 0.5 else (AMBER if frac > 0.25 else RED)
		var sb := StyleBoxFlat.new(); sb.bg_color = c
		timer_bar.add_theme_stylebox_override("fill", sb)
		timer_label.add_theme_color_override("font_color", c)
		if answer_time_left <= 0.0:
			_submit("", true)

# ---------- data ----------
func _load_case() -> void:
	var f := FileAccess.open(_case_path(), FileAccess.READ)
	if f:
		var parsed = JSON.parse_string(f.get_as_text())
		if typeof(parsed) == TYPE_DICTIONARY:
			case_data = parsed
	var det: Dictionary = case_data.get("detective", {})
	threshold = float(det.get("release_threshold", 80))
	current_q = str(det.get("opening", "Where were you on the night in question?"))

# ---------- UI helpers ----------
func _label(text: String, size: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = align
	return l

func _wrap(text: String, size: int, color: Color) -> Label:
	var l := _label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(282, 0)
	return l

# ---------- panels ----------
func _build_bg() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0) if transparent_bg else Color("08110c")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

func _build_suspicion() -> void:
	var v := VBoxContainer.new()
	v.position = Vector2(18, 14)
	v.custom_minimum_size = Vector2(300, 0)
	add_child(v)
	v.add_child(_label("● REC   CAM 03      SUSPICION", 13, GREEN))
	susp_bar = ProgressBar.new()
	susp_bar.min_value = 0; susp_bar.max_value = 100; susp_bar.show_percentage = false
	susp_bar.custom_minimum_size = Vector2(300, 14)
	var bg := StyleBoxFlat.new(); bg.bg_color = Color("0c140f")
	susp_bar.add_theme_stylebox_override("background", bg)
	v.add_child(susp_bar)
	susp_num = _label("", 12, DIM)
	v.add_child(susp_num)

func _toggle_casefile() -> void:
	casefile_win.visible = not casefile_win.visible

func _build_bottombar() -> void:
	var bar := ColorRect.new()
	bar.color = Color(0.02, 0.04, 0.03, 0.96)
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -36; bar.custom_minimum_size = Vector2(0, 36)
	add_child(bar)
	var h := HBoxContainer.new()
	h.set_anchors_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 16; h.offset_right = -16; h.offset_top = 3; h.offset_bottom = -3
	h.add_theme_constant_override("separation", 18)
	bar.add_child(h)
	casefile_btn = Button.new()
	casefile_btn.text = "📁 Open Case File"
	casefile_btn.add_theme_font_size_override("font_size", 13)
	casefile_btn.add_theme_color_override("font_color", AMBER)
	casefile_btn.pressed.connect(_toggle_casefile)
	h.add_child(casefile_btn)
	h.add_child(_label("Case %d/%d — %s" % [PlayEngine.case_index + 1, TOTAL_CASES, str(case_data.get("charge", ""))], 12, DIM))

func _build_casefile() -> void:
	casefile_win = ColorRect.new()
	casefile_win.color = Color(0.02, 0.05, 0.04, 0.97)
	casefile_win.position = Vector2(360, 80)
	casefile_win.size = Vector2(420, 470)
	casefile_win.visible = false
	add_child(casefile_win)
	var close := Button.new()
	close.text = "✕ close"
	close.position = Vector2(338, 6)
	close.add_theme_color_override("font_color", RED)
	close.pressed.connect(func(): casefile_win.visible = false)
	casefile_win.add_child(close)
	var box := VBoxContainer.new()
	box.position = Vector2(12, 36); box.custom_minimum_size = Vector2(396, 0)
	box.add_theme_constant_override("separation", 6)
	casefile_win.add_child(box)
	var po: Dictionary = case_data.get("player_only", {})
	box.add_child(_label("CASE %d/%d — %s" % [PlayEngine.case_index + 1, TOTAL_CASES, str(case_data.get("id", ""))], 12, BLUE))
	box.add_child(_wrap("CHARGE: " + str(case_data.get("charge", "")), 12, TEXT))
	var guilty := str(po.get("verdict", "?")).to_upper()
	box.add_child(_label("YOU ARE: " + guilty, 13, RED if guilty == "GUILTY" else GREEN))
	box.add_child(_wrap("TRUTH (you only): " + str(po.get("what_really_happened", "")), 11, DIM))
	box.add_child(_wrap("GOAL: " + str(po.get("your_goal", "")), 11, AMBER))
	box.add_child(_label("EVIDENCE THEY HOLD:", 11, BLUE))
	for e in case_data.get("evidence", []):
		box.add_child(_wrap("• " + str(e.get("fact", "")), 11, TEXT))

func _build_chat() -> void:
	chat_scroll = ScrollContainer.new()
	chat_scroll.position = Vector2(18, 82)
	chat_scroll.custom_minimum_size = Vector2(600, 410)
	chat_scroll.size = Vector2(600, 410)
	chat_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(chat_scroll)
	chat_box = VBoxContainer.new()
	chat_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_box.add_theme_constant_override("separation", 8)
	chat_scroll.add_child(chat_box)

func _build_notebook() -> void:
	var panel := ColorRect.new()
	panel.color = Color(0.03, 0.04, 0.06, 0.66)
	panel.position = Vector2(966, 84)
	panel.size = Vector2(300, 420)
	add_child(panel)
	var box := VBoxContainer.new()
	box.position = Vector2(10, 8); box.custom_minimum_size = Vector2(282, 0)
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)
	box.add_child(_label("DETECTIVE'S NOTEBOOK  (live)", 12, BLUE))
	box.add_child(_label("HIS READ:", 11, DIM))
	nb_thought = _wrap("…", 12, TEXT); box.add_child(nb_thought)
	box.add_child(_label("CONTRADICTIONS CAUGHT:", 11, DIM))
	nb_contradictions = _wrap("(none yet)", 11, RED); box.add_child(nb_contradictions)
	box.add_child(_label("WHAT HE'S BANKED ON YOU:", 11, DIM))
	nb_memories = _wrap("(nothing yet)", 11, TEXT); box.add_child(nb_memories)

func _build_answer() -> void:
	var panel := ColorRect.new()
	panel.color = Color(0.02, 0.04, 0.03, 0.95)
	panel.position = Vector2(18, 500)
	panel.size = Vector2(600, 80)
	add_child(panel)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 10; v.offset_right = -10; v.offset_top = 8; v.offset_bottom = -8
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)
	var trow := HBoxContainer.new()
	trow.add_theme_constant_override("separation", 8)
	v.add_child(trow)
	trow.add_child(_label("⏱", 13, DIM))
	timer_bar = ProgressBar.new()
	timer_bar.min_value = 0; timer_bar.max_value = ANSWER_SECONDS; timer_bar.value = ANSWER_SECONDS
	timer_bar.show_percentage = false
	timer_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	timer_bar.custom_minimum_size = Vector2(0, 10)
	var tbg := StyleBoxFlat.new(); tbg.bg_color = Color("0c140f")
	timer_bar.add_theme_stylebox_override("background", tbg)
	trow.add_child(timer_bar)
	timer_label = _label("20s", 13, GREEN); trow.add_child(timer_label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	input = LineEdit.new()
	input.placeholder_text = "Type your answer…  (fast — stay consistent)"
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input.add_theme_font_size_override("font_size", 15)
	input.text_submitted.connect(func(_t): _send())
	row.add_child(input)
	var b := Button.new()
	b.text = "Send"
	b.add_theme_font_size_override("font_size", 14)
	b.add_theme_color_override("font_color", BLUE)
	b.pressed.connect(_send)
	row.add_child(b)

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
	again_btn = Button.new()
	again_btn.text = "▶ Next case"
	again_btn.add_theme_color_override("font_color", GREEN)
	again_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	again_btn.pressed.connect(_advance)
	v.add_child(again_btn)

func _build_crt() -> void:
	var overlay := ColorRect.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = load("res://crt.gdshader")
	overlay.material = mat
	add_child(overlay)

# ---------- chat bubbles ----------
func _add_bubble(text: String, who: String) -> Label:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_box.add_child(row)
	if who == "sys":
		var l := _label(text, 12, DIM, HORIZONTAL_ALIGNMENT_CENTER)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		_scroll_bottom()
		return l
	var bubble := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = BUBBLE_YOU if who == "you" else BUBBLE_DET
	sb.corner_radius_top_left = 14; sb.corner_radius_top_right = 14
	sb.corner_radius_bottom_left = 14; sb.corner_radius_bottom_right = 14
	sb.content_margin_left = 12; sb.content_margin_right = 12
	sb.content_margin_top = 8; sb.content_margin_bottom = 8
	bubble.add_theme_stylebox_override("panel", sb)
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.add_theme_color_override("font_color", Color.WHITE)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.custom_minimum_size = Vector2(360, 0)
	bubble.add_child(lbl)
	if who == "you":
		var sp := Control.new(); sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(sp); row.add_child(bubble)
	else:
		row.add_child(bubble)
		var sp := Control.new(); sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(sp)
	_scroll_bottom()
	return lbl

func _scroll_bottom() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	chat_scroll.scroll_vertical = int(chat_scroll.get_v_scroll_bar().max_value)

# ---------- loop ----------
func _set_meters() -> void:
	susp_bar.value = suspicion
	susp_num.text = "%d / 100  (charged at %d)" % [int(suspicion), int(threshold)]

func _begin_case() -> void:
	polygraph_used = false
	polygraph_active = false
	pending_choice = false
	recent_actions = []
	contradictions_log = []
	banked_log = []
	answer_window = ANSWER_SECONDS
	var opening := current_q
	var briefing := str(case_data.get("briefing", ""))
	if str(case_data.get("prior_claim", "")) != "":
		briefing += "\n\nCROSS-CASE NOTE — the suspect's ONE relevant prior claim, to confront against the CURRENT charge only (do NOT ask about any earlier case's location): " + str(case_data.get("prior_claim", ""))
	if briefing != "":
		var res: Dictionary = await PlayEngine.ask_detective(briefing)
		if not res.has("error") and str(res.get("dialogue", "")) != "":
			opening = str(res["dialogue"])
	current_q = opening
	_add_bubble(opening, "det")
	PlayEngine.log_event({"type": "case", "case": str(case_data.get("id", "")), "charge": str(case_data.get("charge", "")), "opening": opening, "suspicion": int(suspicion)})
	if WATCH_MODE:
		await _prime_suspect()
		input.editable = false
		input.placeholder_text = "▶ AI suspect vs AI detective — watching…"
		_watch_turn()
	else:
		_start_answer()

# Brief the AI suspect on this case (its hidden truth + how to play it).
func _prime_suspect() -> void:
	await PlayEngine.reset_suspect()
	var po: Dictionary = case_data.get("player_only", {})
	var ev := ""
	for e in case_data.get("evidence", []):
		ev += "- " + str(e.get("fact", "")) + "  "
	var sb := "[SUSPECT BRIEFING] You are charged with: %s. The TRUTH, known only to you: %s. The police's evidence against you: %s. Defend yourself and try to walk free without confessing or contradicting yourself." % [str(case_data.get("charge", "")), str(po.get("what_really_happened", "")), ev]
	if str(case_data.get("prior_claim", "")) != "":
		sb += " Note: in earlier cases you already claimed — " + str(case_data.get("prior_claim", "")) + " Stay consistent with that, even though the current evidence makes it awkward."
	await PlayEngine.ask_suspect(sb)   # prime only; reply ignored

# One auto turn: suspect answers the detective's last question, detective responds.
func _watch_turn() -> void:
	if ended:
		return
	await get_tree().create_timer(1.4).timeout
	if ended: return
	var typing_s := _add_bubble("…", "you")
	var ans := await PlayEngine.ask_suspect(current_q)
	if ans == "":
		ans = "(the suspect says nothing)"
	typing_s.text = ans
	PlayEngine.career_statements.append("(%s) \"%s\"" % [str(case_data.get("charge", "")).split(",")[0], ans])
	if PlayEngine.career_statements.size() > 16:
		PlayEngine.career_statements.pop_front()
	await get_tree().create_timer(1.1).timeout
	if ended: return
	var typing_d := _add_bubble("…", "det")
	var res: Dictionary = await PlayEngine.ask_detective(ans)
	if res.has("error"):
		typing_d.text = "⚠ " + str(res["error"])
		return
	typing_d.text = str(res.get("dialogue", "…"))
	current_q = str(res.get("dialogue", ""))
	_update_suspicion(float(res.get("suspicion_delta", 0)))
	var caught := str(res.get("caught", ""))
	if caught != "":
		_add_bubble("⚠ he caught it — " + caught, "sys")
	await _update_notebook(str(res.get("reason", "")), caught, ans)
	var act := str(res.get("action", "none"))
	if act != "none" and recent_actions.has(act):
		act = "none"
	if act != "none":
		recent_actions.push_back(act)
		if recent_actions.size() > 2:
			recent_actions.pop_front()
		_show_action_watch(act)
	PlayEngine.log_event({"type": "turn", "suspect": ans, "dialogue": current_q, "reason": str(res.get("reason", "")), "caught": caught, "action": act, "action_reason": str(res.get("action_reason", "")), "delta": int(res.get("suspicion_delta", 0)), "suspicion": int(suspicion)})
	turn += 1
	if suspicion >= threshold or turn >= MAX_TURNS:
		_finish()
	else:
		_watch_turn()

func _show_action_watch(act: String) -> void:
	match act:
		"slam_table": _add_bubble("💥 He slams the table.", "sys"); _flash(Color(1, 0.2, 0.2, 0.35))
		"lean_in": _add_bubble("👁 He leans in, watching closely.", "sys"); _flash(Color(0.5, 0.7, 1.0, 0.16))
		"offer_coffee": _add_bubble("☕ He slides a coffee across the table.", "sys"); _flash(Color(1.0, 0.8, 0.4, 0.18))
		"polygraph": _add_bubble("⚡ He hooks the suspect to the polygraph.", "sys"); _flash(Color(1, 1, 0.3, 0.22))
		"cross_examine": _add_bubble("🔄 He circles back, re-asking to test the story.", "sys"); _flash(Color(0.7, 0.5, 1.0, 0.16))

func _start_answer() -> void:
	answer_time_left = answer_window
	answering = true
	input.editable = true
	input.grab_focus()

func _send() -> void:
	if not answering:
		return
	var t := input.text.strip_edges()
	if t == "":
		return
	input.text = ""
	_submit(t, false)

func _submit(answer: String, timed_out: bool) -> void:
	if not answering:
		return
	answering = false
	input.editable = false
	_add_bubble("(you say nothing)" if timed_out else answer, "you")
	if not timed_out and answer.strip_edges() != "":
		PlayEngine.career_statements.append("(%s) \"%s\"" % [str(case_data.get("charge", "")).split(",")[0], answer])
		if PlayEngine.career_statements.size() > 16:
			PlayEngine.career_statements.pop_front()
	var msg := answer
	if timed_out:
		msg = "(The suspect stays silent for a long, uncomfortable moment, avoiding the question.)"
	if polygraph_active:
		msg = "[POLYGRAPH ACTIVE] " + msg
		polygraph_active = false
	var typing := _add_bubble("…", "det")
	var res: Dictionary = await PlayEngine.ask_detective(msg)
	if res.has("error"):
		typing.text = "⚠ " + str(res["error"]) + " (connection?)"
		return
	typing.text = str(res.get("dialogue", "…"))
	current_q = str(res.get("dialogue", ""))
	_update_suspicion(float(res.get("suspicion_delta", 0)))
	var caught := str(res.get("caught", ""))
	if caught != "":
		_add_bubble("⚠ he caught it — " + caught, "sys")
	await _update_notebook(str(res.get("reason", "")), caught, "" if timed_out else answer)
	PlayEngine.log_event({"type": "turn", "suspect": ("(silent)" if timed_out else answer), "dialogue": current_q, "reason": str(res.get("reason", "")), "caught": caught, "action": str(res.get("action", "none")), "action_reason": str(res.get("action_reason", "")), "delta": int(res.get("suspicion_delta", 0)), "suspicion": int(suspicion)})
	turn += 1
	await get_tree().create_timer(0.4).timeout
	if suspicion >= threshold or turn >= MAX_TURNS:
		_finish()
		return
	# pick an action, but never repeat one used in the last 2 turns
	var act := str(res.get("action", "none"))
	if act != "none" and recent_actions.has(act):
		act = "none"
	if act != "none":
		recent_actions.push_back(act)
		if recent_actions.size() > 2:
			recent_actions.pop_front()
	answer_window = ANSWER_SECONDS
	pending_choice = false
	_apply_action(act)
	if not pending_choice:        # coffee waits for Accept/Decline before the timer starts
		_start_answer()

# ---------- detective actions ----------
func _apply_action(action: String) -> void:
	match action:
		"slam_table":
			answer_window = 8.0
			_add_bubble("💥 He slams the table — you have 8 seconds.", "sys")
			_flash(Color(1, 0.2, 0.2, 0.35))
		"lean_in":
			answer_window = 15.0
			_add_bubble("👁 He leans in, watching you closely.", "sys")
			_flash(Color(0.5, 0.7, 1.0, 0.16))
		"cross_examine":
			answer_window = 15.0
			_add_bubble("🔄 He circles back — re-asking to see if your story holds.", "sys")
			_flash(Color(0.7, 0.5, 1.0, 0.16))
		"offer_coffee":
			_add_bubble("☕ He slides a coffee across the table.", "sys")
			pending_choice = true
			_add_coffee_choice()
		"polygraph":
			if not polygraph_used:
				polygraph_used = true
				polygraph_active = true
				_add_bubble("⚡ POLYGRAPH ON — your next answer is wired. A lie spikes the needle.", "sys")
				_flash(Color(1, 1, 0.3, 0.22))
		_:
			pass

func _flash(color: Color) -> void:
	var f := ColorRect.new()
	f.color = color
	f.set_anchors_preset(Control.PRESET_FULL_RECT)
	f.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(f)
	var tw := create_tween()
	tw.tween_property(f, "color:a", 0.0, 0.5)
	tw.tween_callback(f.queue_free)

func _add_coffee_choice() -> void:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	chat_box.add_child(row)
	var a := Button.new()
	a.text = "☕ Accept — review your file (only 12s)"
	a.add_theme_color_override("font_color", AMBER)
	a.pressed.connect(func(): row.queue_free(); _coffee_choice(true))
	var d := Button.new()
	d.text = "Decline — stay sharp (20s)"
	d.add_theme_color_override("font_color", DIM)
	d.pressed.connect(func(): row.queue_free(); _coffee_choice(false))
	row.add_child(a); row.add_child(d)
	_scroll_bottom()

func _coffee_choice(accept: bool) -> void:
	if accept:
		casefile_win.visible = true
		answer_window = 12.0
		_add_bubble("☕ You take the coffee — read back over your file, but he's not waiting long. (12s)", "sys")
	else:
		answer_window = ANSWER_SECONDS
		_add_bubble("You wave off the coffee.", "sys")
	pending_choice = false
	_start_answer()

func _bullets(arr) -> String:
	if typeof(arr) != TYPE_ARRAY or (arr as Array).is_empty():
		return ""
	var out := ""
	for x in arr:
		out += "• " + str(x) + "\n"
	return out.strip_edges()

func _update_notebook(reason: String, caught: String, player_answer: String) -> void:
	# In-code reconstruction (fallback path, kept until interrogation-v1 is
	# confirmed registered on the Play Engine backend).
	if reason != "":
		nb_thought.text = reason
	if caught != "":
		contradictions_log.append(caught)
	nb_contradictions.text = _bullets(contradictions_log) if not contradictions_log.is_empty() else "(none yet)"
	if player_answer.strip_edges() != "":
		banked_log.append(player_answer)
		if banked_log.size() > 8:
			banked_log.pop_front()
	nb_memories.text = _bullets(banked_log) if not banked_log.is_empty() else "(nothing yet)"
	# Prefer the engine's own state object (interrogation-v1 2nd-pass) when it
	# has populated the interrogation fields. If empty/absent, keep the fallback above.
	var notes := await PlayEngine.get_detective_notes()
	if notes.is_empty():
		return
	if notes.has("lastThought") and str(notes["lastThought"]) != "":
		nb_thought.text = str(notes["lastThought"])
	if notes.get("contradictions", []) is Array and not (notes["contradictions"] as Array).is_empty():
		nb_contradictions.text = _bullets(notes["contradictions"])
	if notes.get("memories", []) is Array and not (notes["memories"] as Array).is_empty():
		nb_memories.text = _bullets(notes["memories"])

func _update_suspicion(delta: float) -> void:
	suspicion = clampf(suspicion + delta, 0.0, 100.0)
	susp_bar.value = suspicion
	var col := GREEN if suspicion < 45 else (AMBER if suspicion < threshold else RED)
	var sb := StyleBoxFlat.new(); sb.bg_color = col
	susp_bar.add_theme_stylebox_override("fill", sb)
	susp_num.text = "%d / 100  (charged at %d)" % [int(suspicion), int(threshold)]

func _finish() -> void:
	ended = true
	answering = false
	PlayEngine.log_event({"type": "verdict", "case": str(case_data.get("id", "")), "result": ("CHARGED" if suspicion >= threshold else "RELEASED"), "suspicion": int(suspicion), "threshold": int(threshold)})
	var last_case := PlayEngine.case_index >= TOTAL_CASES - 1
	if suspicion >= threshold:
		vtitle.text = "CHARGED"
		vtitle.add_theme_color_override("font_color", RED)
		vbody.text = "Hayes caught you in it. You're charged.\n\nFinal suspicion: %d. (He keeps the file — your words carry to the next case.)" % int(suspicion)
	else:
		vtitle.text = "RELEASED"
		vtitle.add_theme_color_override("font_color", GREEN)
		vbody.text = "Your story held — nothing he could pin down. You walk.\n\nFinal suspicion: %d (needed under %d). But he remembers everything you said." % [int(suspicion), int(threshold)]
	again_btn.text = "↺ New career (wipes the record)" if last_case else "▶ Next case — it gets worse"
	verdict.visible = true

func _advance() -> void:
	if PlayEngine.case_index < TOTAL_CASES - 1:
		PlayEngine.case_index += 1
	else:
		PlayEngine.case_index = 0
	get_tree().reload_current_scene()
