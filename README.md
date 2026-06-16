# Interrogation — a Play Engine test game

A CCTV-style interrogation game built to **stress-test VoyceMe's Play Engine** as the brain for a real game character. You play a guilty suspect trying to lie your way out; the detective is a live Play Engine character that cross-examines you, catches contradictions, and remembers what you said across an escalating career of cases.

Built in **Godot 4.6**. The detective runs entirely on Play Engine (`core-api-scene-engine.voyce.me`) — no other LLM.

---

## The concept

- **You are the suspect.** Each case you get a private file: the charge, whether you're actually guilty, what really happened, and the evidence the police hold. Some of the police's theory is wrong — that's your wiggle room.
- **The detective is the AI.** He only knows the case file (asymmetric knowledge — he does *not* know if you're guilty). He can only raise suspicion on a *real* contradiction with the evidence or with your own earlier words. If your story holds, he can't touch you.
- **It's a career, not one case.** Cases escalate: **loitering → assault → armed robbery.** The detective **remembers your statements across cases** — deny knowing anyone at the loitering stop, and it bites you when there are "two men" at the robbery.
- **You're on a clock.** ~20s per answer (less if he slams the table, more if you accept his coffee). No time to overthink.
- Win a case = keep **Suspicion** under the threshold → **Released**. Lose = **Charged**.

---

## How to run

### 1. Godot
- Install **Godot 4.6+** (standard build): https://godotengine.org/download
- Open this repo's `godot/` folder in Godot (Import → pick `godot/project.godot`).
- Press **F5**.

### 2. The detective character (one-time Play Engine setup)
The game talks to a Play Engine character with slug **`det-hayes`**. To create/update it, push the character definition (this is also how all prompt edits are applied — see "Workflow" below):

```bash
curl -X POST "https://core-api-scene-engine.voyce.me/playengine/character/det-hayes/restore" \
  -H "Authorization: Bearer demo" -H "Content-Type: application/json" \
  -d "{\"characterData\": $(cat characters/det-hayes.json)}"
```

The game uses the shared `demo` token, already wired in `godot/play_engine.gd`.

### 3. Play
F5 → interrogate by typing in the chat. Open your case file from the bottom bar. Watch the detective's live "notebook" (his read, contradictions caught, what he's banked on you) on the right.

---

## How it works

```
Godot client  ──POST /playengine/chat──▶  Play Engine (det-hayes)
              ◀── {dialogue, suspicion_delta, caught, reason, action} ──
```

- **`godot/play_engine.gd`** — the Play Engine client. Sends the player's line, parses the detective's JSON reply, drives suspicion + actions. `DETECTIVE_ID` and `BASE` live at the top.
- **`godot/suspect_ui.gd`** — the whole game: chat thread, 20s timer, case-file window, the live notebook, the detective actions, the 3-case campaign, win/lose.
- **`godot/world.gd`** — the 3D interrogation room + two seated characters + the fixed CCTV camera, with the UI + CRT shader composited on top.
- **`characters/det-hayes.json`** — the detective: persona, the asymmetric-knowledge + suspicion rules, the structured JSON output contract, and the action set. **This is the single source of truth for his behavior.**
- **`godot/cases/case-0{1,2,3}.json`** — the three cases (charge, your guilt, the truth, the evidence, the briefing sent to the detective).

### Cross-case memory
The raw transcript is **cleared between cases** (the weak demo model fixates on it otherwise). Instead, the suspect's prior statements are collected and **injected into each new case's briefing**, so the detective gets clean, relevant memory and the case-to-case callbacks land.

### Detective actions
The detective can emit an `action` each turn — `slam_table` (your timer drops to 8s), `offer_coffee` (Accept → open your file + 12s / Decline → nothing), `polygraph` (your next answer is "wired" — lying hits 2–3× harder), `lean_in`, `cross_examine` (he re-asks to test your story). The client blocks the same action twice in a row.

---

## Workflow (important)

Play Engine's admin UI only creates/edits characters via an AI generator (and saving was unreliable). So **the save button for this project is the restore curl above.** Edit `characters/det-hayes.json`, re-run the curl, done — exact control, no editor.

---

## Project layout

```
godot/                 the game (Godot 4.6)
  play_engine.gd       Play Engine client
  suspect_ui.gd        game logic + chat UI
  world.gd             3D room + camera
  crt.gdshader         CCTV post-process
  cases/               the 3 cases
  assets/              room (Sketchfab CC-BY), characters (Mixamo), UI
characters/            det-hayes.json — the detective (push via restore curl)
templates/             interrogation-v1.json — a custom Play Engine template (not used by the final build)
cases/                 source copies of the case files
mock-playengine/       a local Node mock of the Play Engine contract (offline dev; not needed to run)
design/                design notes
```

See **CREDITS.md** for asset attribution.

---

## Changelog — what was built

- **Engine pivot** — prototyped the mechanic against a local mock, then wired the real Play Engine; landed on a structured JSON contract the character returns each turn.
- **The interrogation loop** — asymmetric knowledge (detective never knows your guilt), suspicion driven only by real contradictions, win/lose by a suspicion threshold.
- **3-case escalating career** with persistent cross-case memory (statement-injection) and a Vasquez through-line.
- **CCTV presentation** — real 3D room + two seated Mixamo characters + fixed camera + CRT/scanline shader.
- **Chat UI** — iMessage-style thread, toggle case-file window, live "detective's notebook," 20s answer timer.
- **Detective actions** — slam / coffee (Accept-Decline) / polygraph / lean-in / cross-examine, with anti-repeat cooldowns.
- **Tuning passes** — fixed over-suspicion (treating "I was jogging" as a contradiction), repetition, case-bleed between cases, hallucinated denials, and action variety.

---

## Honest assessment of Play Engine (the actual test result)

**Where it shone:** persistence + memory + character authoring are real and powerful. A character that remembers you across sessions is something a raw LLM call doesn't give cheaply. This is a genuine product for **a living world of many remembered characters** (its demos are companion/relationship apps — that's the sweet spot).

**Where it fought us (useful feedback):**
- **No raw character authoring in the admin** — create/edit is AI-generated only, and saving was unreliable. We bypassed it with the undocumented `/character/:slug/restore` upsert (works with the `demo` token). A "paste raw JSON" path would have saved hours.
- **Templates fight structured output** — our custom `interrogation-v1` template's main prompt ("just speak, never narrate stats") silently broke JSON output. `cartoon-v1` injected "exaggerate reactions," inflating suspicion. `humanoid-v1` was the neutral base that worked.
- **Roleplay-shaped** — the platform wants companion/roleplay characters; a structured "game judge" required forcing JSON via the systemPrompt and routing around the native state system.
- **Demo-model quality** — the underlying model hallucinated denials, fixated on stale context across cases, and over-used one action; much of the tuning was working around that.

**Bottom line:** great for a stateful world of personalities; a tax for a character that must be *exactly right*. For a single, tightly-controlled game character, a direct LLM call would give more control — but Play Engine's persistence/memory is the thing that makes the cross-case "he remembers what you said" moment work, which is the whole hook here.
