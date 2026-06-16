// Turn a playthrough into a visual report (the full career: every case, every
// turn, Hayes's reasoning, contradictions caught, actions, and the suspicion arc).
//
// The game writes playthrough.json as you play. Then:
//   node tools/report.mjs playthrough.json   # writes report.html
//   open report.html
//
// Also accepts a raw Play Engine chat-history pull (single case) as a fallback.

import { readFileSync, writeFileSync } from 'node:fs';

const START_SUSPICION = 18;
const ACTIONS = ['none', 'lean_in', 'cross_examine', 'offer_coffee', 'slam_table', 'polygraph'];
const path = process.argv[2] || 'playthrough.json';

let raw = readFileSync(path, 'utf8');
raw = raw.slice(raw.indexOf('['));
let data = JSON.parse(raw);

const esc = (s) => String(s ?? '').replace(/[&<>]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' }[c]));
const extractJson = (s) => { const a = s.indexOf('{'), b = s.lastIndexOf('}'); if (a < 0 || b < 0) return null; try { return JSON.parse(s.slice(a, b + 1)); } catch { return null; } };

// ---- normalize: chat-history (role) -> game events (type) ----
if (data[0] && data[0].role) {
  const ev = [{ type: 'case', charge: 'Interrogation', opening: '', suspicion: START_SUSPICION }];
  let s = START_SUSPICION, pendingUser = null;
  for (const m of data) {
    if (m.role === 'user') { pendingUser = m.content; continue; }
    if (m.role !== 'assistant') continue;
    const j = extractJson(m.content) || {};
    if (pendingUser && pendingUser.startsWith('[CASE BRIEFING]')) { pendingUser = null; ev[0].opening = j.dialogue || ''; continue; }
    s = Math.max(0, Math.min(100, s + Number(j.suspicion_delta || 0)));
    ev.push({ type: 'turn', suspect: pendingUser || '', dialogue: j.dialogue || '', reason: j.reason || '', caught: j.caught || '', action: j.action && j.action !== 'none' ? j.action : '', delta: Number(j.suspicion_delta || 0), suspicion: s });
    pendingUser = null;
  }
  data = ev;
}

// ---- suspicion arc points ----
const arc = [];
for (const e of data) if (e.type === 'turn' || e.type === 'case') arc.push(e.suspicion);
const W = 760, H = 120, pad = 10;
const x = (i) => pad + (i * (W - 2 * pad)) / Math.max(1, arc.length - 1);
const y = (v) => H - pad - (v / 100) * (H - 2 * pad);
const poly = arc.map((v, i) => `${x(i).toFixed(1)},${y(v).toFixed(1)}`).join(' ');
const dots = arc.map((v, i) => `<circle cx="${x(i).toFixed(1)}" cy="${y(v).toFixed(1)}" r="2.5" fill="${v >= 50 ? '#ff5c5c' : '#7dffb0'}"/>`).join('');

// ---- render ----
let body = '', ai = 0;
for (const e of data) {
  if (e.type === 'case') {
    ai++;
    body += `<div class="case"><span class="tag">CASE</span>${esc(e.charge)}</div>`;
    if (e.opening) body += `<div class="turn"><div class="det"><b>HAYES</b> ${esc(e.opening)}</div></div>`;
  } else if (e.type === 'turn') {
    ai++;
    const dcol = e.delta > 0 ? '#ff5c5c' : (e.delta < 0 ? '#7dffb0' : '#9fb0a5');
    const dtxt = (e.delta > 0 ? '+' : '') + e.delta;
    const sc = e.suspicion >= 50 ? '#ff5c5c' : (e.suspicion >= 30 ? '#ffcf6b' : '#7dffb0');
    body += `<div class="turn">
      ${e.suspect ? `<div class="susp"><b>SUSPECT</b> ${esc(e.suspect)}</div>` : ''}
      <div class="det"><b>HAYES</b> ${esc(e.dialogue)}</div>
      <div class="meta">
        ${e.reason ? `<span class="think">🧠 ${esc(e.reason)}</span>` : ''}
        ${e.caught ? `<span class="caught">⚠ caught: ${esc(e.caught)}</span>` : ''}
        <span class="delta" style="color:${dcol}">${dtxt} → ${e.suspicion}</span>
      </div>
      <div class="decision">
        <span class="dlbl">action:</span>
        ${ACTIONS.map((a) => `<span class="chip${a === (e.action || 'none') ? ' on' : ''}">${a}</span>`).join('')}
        ${e.action_reason ? `<span class="arsn">— ${esc(e.action_reason)}</span>` : ''}
      </div>
      <div class="bar"><div class="fill" style="width:${e.suspicion}%;background:${sc}"></div></div>
    </div>`;
  } else if (e.type === 'verdict') {
    const win = e.result === 'RELEASED';
    body += `<div class="verdict" style="border-color:${win ? '#2c5a3c' : '#5a2c2c'};color:${win ? '#7dffb0' : '#ff5c5c'}">${esc(e.result)} — suspicion ${e.suspicion} (charged at ${e.threshold})</div>`;
  }
}

const cases = data.filter((e) => e.type === 'case').length;
const html = `<!doctype html><meta charset="utf-8"><title>Interrogation Playthrough</title>
<style>
  body{margin:0;background:#0a0f0c;color:#dfe7e1;font:14px/1.55 "SF Mono",Menlo,monospace;padding:28px;max-width:840px;margin:auto}
  h1{font-size:20px;color:#7dffb0;letter-spacing:1px;margin:0 0 4px}
  .sub{color:#9fb0a5;margin:0 0 20px}
  .graph{background:#0e1511;border:1px solid #1c2a22;border-radius:10px;padding:10px 6px;margin-bottom:22px}
  .graph .lbl{color:#9fb0a5;font-size:11px;padding:0 8px}
  .case{background:#0c1620;border-left:3px solid #8fd0ff;border-radius:6px;padding:11px 13px;margin:26px 0 8px;color:#cfe3f0;font-size:14px}
  .tag{display:inline-block;color:#8fd0ff;font-weight:bold;margin-right:8px;letter-spacing:1px}
  .turn{border:1px solid #1c2a22;border-radius:10px;padding:11px 13px;margin:9px 0;background:#0e1511}
  .susp{margin-bottom:6px}.susp b{color:#8fd0ff;margin-right:6px}
  .det{margin-bottom:8px}.det b{color:#cfd8d0;margin-right:6px}
  .meta{display:flex;flex-wrap:wrap;gap:14px;font-size:12px;margin-bottom:8px;align-items:center}
  .think{color:#9fb0a5}.caught{color:#ff5c5c}.act{color:#ffcf6b}.delta{margin-left:auto;font-weight:bold}
  .decision{display:flex;flex-wrap:wrap;gap:6px;align-items:center;font-size:11px;margin-bottom:9px}
  .dlbl{color:#9fb0a5;margin-right:2px}
  .chip{padding:2px 8px;border:1px solid #2a3a30;border-radius:11px;color:#6f8076}
  .chip.on{background:#163026;border-color:#7dffb0;color:#7dffb0;font-weight:bold}
  .arsn{color:#9fb0a5;font-style:italic;margin-left:6px}
  .bar{height:7px;background:#0c140f;border:1px solid #234;border-radius:3px;overflow:hidden}.fill{height:100%}
  .verdict{border:1px solid;border-radius:8px;padding:12px;text-align:center;font-weight:bold;letter-spacing:1px;margin:8px 0 4px}
</style>
<h1>● Interrogation Playthrough — Suspect vs Det. Hayes</h1>
<p class="sub">${cases} case(s) · ${data.filter((e) => e.type === 'turn').length} turns · powered by Play Engine</p>
<div class="graph">
  <div class="lbl">SUSPICION OVER TIME  (red line = charged threshold)</div>
  <svg viewBox="0 0 ${W} ${H}" width="100%" height="${H}">
    <line x1="${pad}" y1="${y(50)}" x2="${W - pad}" y2="${y(50)}" stroke="#5a2c2c" stroke-dasharray="4 4"/>
    <polyline points="${poly}" fill="none" stroke="#7dffb0" stroke-width="2"/>${dots}
  </svg>
</div>
${body}`;

writeFileSync('report.html', html);
console.log(`wrote report.html — ${cases} case(s), ${data.filter((e) => e.type === 'turn').length} turns`);
