# How it works — the interrogation engine

A walkthrough of the tool: the architecture, how the two AI characters talk to each other through **VoyceMe Play Engine**, and an **optimal mock run** showing the experience as intended.

> The diagrams below render automatically on GitHub. A polished visual of the mock run lives in `examples/` — see the bottom.

---

## 1. Architecture — how the tool works

The Godot game is just an **orchestrator**. All the intelligence is two **Play Engine characters** — a detective and a suspect — each with their own persona and memory. The game pumps messages between them, scores the result, and draws the CCTV interface.

```mermaid
flowchart LR
    CASES["📁 Case files<br/>charge · evidence · the hidden truth"]

    subgraph GAME["🎮 Godot game — orchestrator"]
      LOOP["Turn loop"]
      UI["CCTV chat · suspicion meter<br/>timer · live notebook"]
      LOG["playthrough.json → report.html"]
    end

    subgraph PE["☁️ VoyceMe Play Engine"]
      DET["🕵️ Detective character<br/>persona · interrogation rules · memory<br/><i>returns structured JSON</i>"]
      SUS["🧍 Suspect character<br/>persona · knows the hidden truth<br/><i>returns a spoken lie</i>"]
    end

    CASES --> LOOP
    LOOP -- "the suspect's last answer" --> DET
    DET -- "{dialogue, suspicion_delta,<br/>caught, reason, action}" --> LOOP
    LOOP -- "the detective's question" --> SUS
    SUS -- "a plausible lie" --> LOOP
    LOOP --> UI
    LOOP --> LOG
```

---

## 2. How the two NPCs communicate — one turn

Each turn is two Play Engine calls. The **detective** returns a structured verdict (so the game can move the suspicion meter and pick an interrogation tactic); the **suspect** returns natural dialogue (a lie, defending its hidden truth).

```mermaid
sequenceDiagram
    participant G as 🎮 Game
    participant D as 🕵️ Detective (Play Engine)
    participant S as 🧍 Suspect (Play Engine)

    Note over G,S: Robbery case · suspicion 18
    G->>S: detective's question
    S-->>G: "That second man was just a customer."
    G->>D: the suspect's answer + case evidence
    D-->>G: { dialogue: "A customer, during an armed robbery?…",<br/>suspicion_delta: +20, caught: "customer inside a robbery",<br/>reason: "framing is impossible", action: "lean_in" }
    Note over G: suspicion 18 → 38 · render bubble · log · loop
```

---

## 3. Memory across cases — the hook

The suspect faces the **same detective across an escalating career**. What it says early gets used against it later. The detective's raw transcript is cleared between cases (to keep it focused), and the one relevant cross-case claim is carried forward.

```mermaid
flowchart LR
    C1["⚖️ Case 1 — Loitering<br/>suspect: <i>“I always run alone”</i><br/>→ RELEASED"]
    C2["⚖️ Case 2 — Assault<br/>“…but the camera shows a second man”<br/>→ CHARGED"]
    C3["⚖️ Case 3 — Armed robbery<br/>“…two men on CCTV, and you swore you're alone”<br/>→ CHARGED"]
    C1 -- "carries: <b>claimed ALONE</b>" --> C2
    C2 -- "carries: <b>claimed ALONE</b>" --> C3
```

---

## 4. Optimal mock run — the experience as intended

A clean three-case career. The suspect lies competently; the detective stays on the current charge, weaponizes the suspect's own past words, varies its tactics, and drives suspicion to a verdict.

### Case 1 — Loitering → **RELEASED** (petty; he walks, but plants a claim)
| Speaker | Line | Detective's read | Action | Δ → suspicion |
|---|---|---|---|---|
| 🕵️ Hayes | "The patrol log puts you at the Kessler lot at eleven. What were you doing there?" | opens the case | — | 18 |
| 🧍 Suspect | "Just out for a late jog — I cut through the lot." | | | |
| 🕵️ Hayes | "A jog at that hour. Were you alone?" | presence admitted, innocent — no contradiction | none | −2 → 16 |
| 🧍 Suspect | "Alone. I always run alone." | | | |
| 🕵️ Hayes | "Fair enough. Warning this time." | story holds; petty charge | ☕ offer_coffee — *disarm, and bank "always alone" for later* | −3 → **13 · RELEASED** |

### Case 2 — Assault → **CHARGED** (his own words turn on him)
| Speaker | Line | Detective's read | Action | Δ → suspicion |
|---|---|---|---|---|
| 🕵️ Hayes | "A man was beaten outside the Anchor — you're one of two. Last time you swore you're always alone." | cross-case callback | — | 18 |
| 🧍 Suspect | "I was there, but I never touched anyone." | | | |
| 🕵️ Hayes | "The camera shows you leaving with a second man. Last week you're always alone. Which is it?" | ⚠ prior "always alone" vs a second man on camera | 🔄 cross_examine — *force him to reconcile his own past words* | **+22 → 40** |
| 🧍 Suspect | "He's just someone I know — we weren't together." | | | |
| 🕵️ Hayes | "The footage has you side by side, seconds after the man went down." | answer contradicts the camera | 💥 slam_table — *he's cornered* | **+18 → 58 · CHARGED** |

### Case 3 — Armed robbery → **CHARGED** (the trap closes)
| Speaker | Line | Detective's read | Action | Δ → suspicion |
|---|---|---|---|---|
| 🕵️ Hayes | "Two armed men hit the Meridian, both on CCTV. And you've sworn, twice, that you work alone." | escalation + double callback | — | 18 |
| 🧍 Suspect | "That second man was just a customer." | | | |
| 🕵️ Hayes | "A customer — during a four-minute armed robbery, behind the counter? Try again." | ⚠ "customer" inside an active robbery is impossible | 👁 lean_in — *let the absurdity sit* | **+20 → 38** |
| 🧍 Suspect | "Fine — I drove. I never went inside." | | | |
| 🕵️ Hayes | "Two of you, and you drove. That contradicts every 'always alone' — and puts you on the getaway." | ⚠ admits an accomplice after two cases of "alone" | ⚡ polygraph — *lock the admission on the record* | **+24 → 62 · CHARGED** |

---

## See the visual report of this mock run

```bash
node tools/report.mjs examples/optimal-playthrough.json && open report.html
```

That renders the same run as a one-page report: the suspicion graph across the whole career, and every turn with the detective's reasoning, the contradiction caught, and the full action menu with the chosen tactic highlighted and explained.

> The same `report.mjs` runs on a *live* `playthrough.json` the game writes — so any real session can be turned into this view.
