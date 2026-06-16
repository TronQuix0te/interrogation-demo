extends Node
## Play Engine client — same HTTP/SSE contract as the UE plugin and the web prototype.
## Point BASE at the mock now, or the real Play Engine host later.

var BASE := "https://core-api-scene-engine.voyce.me"
var TOKEN := "demo"
const DETECTIVE_ID := "det-hayes"
const SUSPECT_ID := "suspect"

## Wipe the AI suspect's memory.
func reset_suspect() -> void:
	var headers := PackedStringArray(["Authorization: Bearer " + TOKEN])
	await _request(HTTPClient.METHOD_DELETE, BASE + "/playengine/chat-history/" + SUSPECT_ID, headers, "")

## Ask the AI suspect (natural reply, not JSON). Returns the spoken line.
func ask_suspect(message: String) -> String:
	var res := await chat(SUSPECT_ID, message)
	if res.has("error"):
		return ""
	return str(res.get("dialogue", "")).strip_edges()

## Wipe the detective's conversation memory so each interview starts fresh.
func reset_detective() -> void:
	var headers := PackedStringArray(["Authorization: Bearer " + TOKEN])
	await _request(HTTPClient.METHOD_DELETE, BASE + "/playengine/chat-history/" + DETECTIVE_ID, headers, "")

## Ask the detective: sends the suspect's line, parses the detective's JSON reply.
## Returns {dialogue, suspicion_delta, caught} or {error}.
func ask_detective(message: String) -> Dictionary:
	var res := await chat(DETECTIVE_ID, message)
	if res.has("error"):
		return res
	var raw: String = res.get("dialogue", "")
	var start := raw.find("{")
	var stop := raw.rfind("}")
	if start == -1 or stop == -1:
		return {"dialogue": raw, "suspicion_delta": 0, "caught": ""}
	var js = JSON.parse_string(raw.substr(start, stop - start + 1))
	if typeof(js) != TYPE_DICTIONARY:
		return {"dialogue": raw, "suspicion_delta": 0, "caught": ""}
	return {
		"dialogue": str(js.get("dialogue", raw)),
		"suspicion_delta": int(js.get("suspicion_delta", 0)),
		"caught": str(js.get("caught", "")),
		"reason": str(js.get("reason", "")),
		"action": str(js.get("action", "none")),
		"action_reason": str(js.get("action_reason", "")),
	}

## Read the detective's live "subconscious" state (interrogation-v1 template).
func get_detective_notes() -> Dictionary:
	var headers := PackedStringArray(["Authorization: Bearer " + TOKEN])
	var r := await _request(HTTPClient.METHOD_GET, BASE + "/playengine/state/" + DETECTIVE_ID, headers, "")
	if r.has("error"):
		return {}
	var j = JSON.parse_string(r["body"])
	if typeof(j) != TYPE_DICTIONARY:
		return {}
	return j.get("state", j)   # endpoint returns { state, schema }

# ---- campaign: which case in the ladder you're on (persists across scene reloads) ----
var case_index := 0
# the suspect's statements across the whole career — injected into later briefings
# so cross-case memory is clean instead of drowning in the raw transcript
var career_statements: Array = []

# full playthrough record (all cases) — written to disk for the visual report
var playthrough: Array = []

func reset_playthrough() -> void:
	playthrough = []
	_write_playthrough()

func log_event(e: Dictionary) -> void:
	playthrough.append(e)
	_write_playthrough()

func _write_playthrough() -> void:
	var f := FileAccess.open(OS.get_environment("HOME") + "/voyceme-interrogation/playthrough.json", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(playthrough, "  "))

# ---- (legacy ledger, unused by the suspect campaign) ----
var cases_closed := 0
var strikes := 0
const MAX_STRIKES := 3

func reset_campaign() -> void:
	cases_closed = 0
	strikes = 0

func ledger() -> String:
	return "Cases closed: %d   ·   Strikes: %d/%d" % [cases_closed, strikes, MAX_STRIKES]

func _request(method: int, url: String, headers: PackedStringArray, body: String) -> Dictionary:
	var http := HTTPRequest.new()
	add_child(http)
	var err := http.request(url, headers, method, body)
	if err != OK:
		http.queue_free()
		return {"error": "request error %d" % err}
	var res = await http.request_completed   # [result, code, headers, body]
	http.queue_free()
	if res[1] == 0:
		return {"error": "no backend at %s" % BASE}
	return {"code": res[1], "headers": res[2], "body": (res[3] as PackedByteArray).get_string_from_utf8()}

## Send a line to a character; returns {dialogue, meta} (or {error}).
func chat(character: String, message: String) -> Dictionary:
	var headers := PackedStringArray([
		"Content-Type: application/json",
		"Accept: text/event-stream",
		"Authorization: Bearer " + TOKEN])
	var payload := JSON.stringify({"character": character, "message": message, "userId": "interrogator-01"})
	var r := await _request(HTTPClient.METHOD_POST, BASE + "/playengine/chat", headers, payload)
	if r.has("error"):
		return r
	return _parse_sse(r["body"])

func _parse_sse(text: String) -> Dictionary:
	var dialogue := ""
	var meta := {}
	var ev := ""
	for raw in text.split("\n"):
		var line := raw.strip_edges()
		if line.begins_with("event:"):
			ev = line.substr(6).strip_edges()
		elif line.begins_with("data:"):
			var j = JSON.parse_string(line.substr(5).strip_edges())
			if typeof(j) != TYPE_DICTIONARY:
				continue
			if ev == "text" or ev == "delta":
				dialogue += str(j.get("content", j.get("text", "")))
			elif ev == "meta":
				meta = j
			elif (ev == "done" or ev == "complete") and j.has("reply"):
				dialogue = str(j["reply"])
	return {"dialogue": dialogue, "meta": meta}

## Generate a fresh procedural subject (also resets server state). Returns {public}.
func new_subject() -> Dictionary:
	var r := await _request(HTTPClient.METHOD_POST, BASE + "/subject/new", PackedStringArray(["Content-Type: application/json"]), "{}")
	if r.has("error"):
		return r
	var j = JSON.parse_string(r["body"])
	return j if typeof(j) == TYPE_DICTIONARY else {}

## Public view of the current subject (name + dossier, no secret).
func get_public() -> Dictionary:
	var r := await _request(HTTPClient.METHOD_GET, BASE + "/subject/public", PackedStringArray(), "")
	if r.has("error"):
		return {}
	var j = JSON.parse_string(r["body"])
	return j if typeof(j) == TYPE_DICTIONARY else {}

func get_state(slug: String) -> Dictionary:
	var r := await _request(HTTPClient.METHOD_GET, BASE + "/characters/%s/state" % slug, PackedStringArray(), "")
	if r.has("error"):
		return {}
	var j = JSON.parse_string(r["body"])
	return j if typeof(j) == TYPE_DICTIONARY else {}

## Merge-patch the character's server-side state (stress/mental). Returns new version.
func patch_state(slug: String, patch: Dictionary) -> int:
	var st := await get_state(slug)
	var version := int(st.get("version", 0))
	var headers := PackedStringArray([
		"Content-Type: application/json",
		"If-Match: %d" % version])
	var r := await _request(HTTPClient.METHOD_PATCH, BASE + "/characters/%s/state" % slug, headers, JSON.stringify(patch))
	if r.has("error"):
		return version
	for h in r.get("headers", []):
		if (h as String).to_lower().begins_with("etag:"):
			return int((h as String).split(":")[1].strip_edges().replace("\"", ""))
	return version
