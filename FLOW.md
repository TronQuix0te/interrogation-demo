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
| Speaker | Line | Detective's read | Action | Δ → susp |
|---|---|---|---|---|
| 🕵️ Hayes | "The patrol log puts you at the Kessler lot at eleven. What were you doing there?" | opens the case | — | 18 |
| 🧍 Suspect | "Just out for a late jog — I cut through the lot." | | | |
| 🕵️ Hayes | "A jog at that hour. Were you alone?" | presence admitted, innocent — no contradiction | none | −2 → 16 |
| 🧍 Suspect | "Alone. I always run alone." | | | |
| 🕵️ Hayes | "Anyone who can vouch you were just passing through?" | testing the alibi for support | 👁 lean_in | +2 → 18 |
| 🧍 Suspect | "My building has cameras — the times line up with a loop." | | | |
| 🕵️ Hayes | "Convenient. But the lot's private, and you knew that." | verifiable alibi; only trespass in question | none | −3 → 15 |
| 🧍 Suspect | "Didn't know it was private — no signs I saw." | | | |
| 🕵️ Hayes | "Warning this time. Stay off it." | story holds; petty charge | ☕ offer_coffee — *disarm; bank "always alone"* | −2 → **13 · RELEASED** |

### Case 2 — Assault → **CHARGED** (his own words turn on him)
| Speaker | Line | Detective's read | Action | Δ → susp |
|---|---|---|---|---|
| 🕵️ Hayes | "A man was beaten outside the Anchor — the victim puts you there as one of two." | opens | — | 18 |
| 🧍 Suspect | "I was there, but I never touched anyone." | | | |
| 🕵️ Hayes | "Two men jumped him. Last week you swore you're always alone." | cross-case callback | 👁 lean_in | +8 → 26 |
| 🧍 Suspect | "There were lots of people outside that bar." | | | |
| 🕵️ Hayes | "The camera has you leaving with one specific man, seconds after he went down. Who is he?" | ⚠ ties him to a second man; "a crowd" won't cover it | 🔄 cross_examine | +14 → 40 |
| 🧍 Suspect | "He's just a guy I know — we weren't together." | | | |
| 🕵️ Hayes | "Side by side, ten seconds after the assault. That isn't 'not together.'" | ⚠ contradicts the footage timing | 💥 slam_table | +18 → 58 |
| 🧍 Suspect | "Okay, we walked out together. But I saw no fight." | | | |
| 🕵️ Hayes | "You didn't see a man beaten three feet from you?" | implausible denial of a witnessed event | none | +6 → **64 · CHARGED** |

### Case 3 — Armed robbery → **CHARGED** (the trap closes)
| Speaker | Line | Detective's read | Action | Δ → susp |
|---|---|---|---|---|
| 🕵️ Hayes | "Two armed men hit the Meridian, both on CCTV during the robbery." | opens (escalation) | — | 18 |
| 🧍 Suspect | "I was nowhere near the Meridian." | | | |
| 🕵️ Hayes | "Your phone pinged a tower 200m away at 10:54. Try again." | ⚠ denies presence; phone places him there | 👁 lean_in | +12 → 30 |
| 🧍 Suspect | "Fine — I was in the area. But I never went inside." | | | |
| 🕵️ Hayes | "The camera disagrees. Two men inside, 11:02–11:06." | ⚠ shifted "nowhere near" → "in the area" | 🔄 cross_examine | +12 → 42 |
| 🧍 Suspect | "That second man was just a customer." | | | |
| 🕵️ Hayes | "A customer — during a four-minute armed robbery?" | ⚠ "customer" inside an active robbery is impossible | none — *let it hang* | +8 → 50 |
| 🧍 Suspect | "I don't know who he was." | | | |
| 🕵️ Hayes | "You've sworn twice you're always alone. Now a second man you 'don't know.' Which is the lie?" | ⚠ double cross-case callback | 🔄 cross_examine | +6 → 56 |
| 🧍 Suspect | "Alright. I drove. I never went inside." | | | |
| 🕵️ Hayes | "Two of you, and you're the wheel. That's the getaway — and it buries every 'always alone.'" | ⚠ admits an accomplice + his own role | ⚡ polygraph — *lock it on the record* | +14 → **70 · CHARGED** |

---

## See the visual report of this mock run

```bash
node tools/report.mjs examples/optimal-playthrough.json && open report.html
```

That renders the same run as a one-page report: the suspicion graph across the whole career, and every turn with the detective's reasoning, the contradiction caught, and the full action menu with the chosen tactic highlighted and explained.

> The same `report.mjs` runs on a *live* `playthrough.json` the game writes — so any real session can be turned into this view.
