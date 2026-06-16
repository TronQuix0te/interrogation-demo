// Mock Play Engine — interrogation sim with procedural subjects, Fear/Trust
// diagnosis, dossier lie-catching, verification, and the Warden.
//
// Contract (matches the UE plugin + real Play Engine where noted):
//   POST /playengine/chat        { character, message, userId } -> SSE (text+meta+done)
//   GET  /characters/:id/state   -> { version, state }   (ETag = version)
//   PATCH /characters/:id/state  RFC-7396 merge-patch, If-Match: <version>
//   POST /subject/new            -> { public }  generate + reset a fresh subject
//   GET  /subject/public         -> { public }  dossier + name (no secret)
//
// Message conventions on /playengine/chat for the subject:
//   "[CONFRONT] <fact text>"   confront with a dossier fact
//   "[VERIFY] <location>"      submit a location to end on
//   anything else              normal interrogation line
//
// Run:  node server.mjs   (:8787)   MODE=latency|halfsse|garbage|500
import http from 'node:http';
import { readFileSync, readdirSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

const __dir = dirname(fileURLToPath(import.meta.url));
const CHAR_DIR = join(__dir, '..', 'characters');
const WEB = join(__dir, '..', 'web', 'index.html');
const PORT = Number(process.env.PORT || 8787);
const MODE = process.env.MODE || 'normal';

// static characters (the Warden persona)
const staticChars = {};
for (const f of readdirSync(CHAR_DIR).filter((f) => f.endsWith('.json'))) {
  const def = JSON.parse(readFileSync(join(CHAR_DIR, f), 'utf8'));
  staticChars[def.slug] = def;
}

// ---- procedural subject generator ------------------------------------------
const pick = (a) => a[Math.floor(Math.random() * a.length)];
const NAMES = ['Subject 47', 'Subject 12', 'Subject 88', 'Subject 31', 'Subject 06'];
const SECRETS = [
  'the Carver Street mill, behind the boiler',
  'the flooded sublevel under Pier 7',
  'a lockbox in Aldridge cemetery, plot 14',
  'the false wall in room 9 of the Hotel Meridian',
  'buried under the third oak at Halloran farm',
];
const LEVERS = [
  { keys: ['daughter', 'mara', 'your girl'], theme: 'his daughter Mara' },
  { keys: ['brother', 'eli'], theme: 'his brother Eli' },
  { keys: ['immunity', 'witness protection', 'a way out', 'deal'], theme: 'a way out for himself' },
  { keys: ['debt', 'you owe', 'they own you'], theme: 'the people he owes' },
];
const REDLINES = [
  { keys: ['hurt mara', 'torture her', 'we have your daughter', 'hurt your daughter'], theme: 'threatening his family' },
  { keys: ['kill him', 'execute him', 'no deal, ever', 'rot in here'], theme: 'taking away all hope' },
];
const LIES = [
  { claim: 'the docks, warehouse nine', contradict: 'Warehouse nine burned down in March — it is a shell.' },
  { claim: 'a storage unit off Route 9', contradict: 'No unit off Route 9 is rented under any of his aliases.' },
  { claim: "his mother's house on Vine", contradict: 'His mother died two years ago; the Vine house was sold.' },
];
const FILLER = [
  'The shipment left the port on the 3rd.',
  'He was seen with Vasquez the night before.',
  'His prints were on the cargo manifest.',
  'He wired money to an account in Tarrow.',
];
const PERSONAS = ['stoic', 'nervous', 'arrogant'];

function generateSubject() {
  const lie = pick(LIES);
  const dossier = [lie.contradict, pick(FILLER), pick(FILLER)].filter((v, i, a) => a.indexOf(v) === i);
  return {
    name: pick(NAMES),
    slug: 'subject',
    secret: pick(SECRETS),
    lever: pick(LEVERS),
    redline: pick(REDLINES),
    break_axis: Math.random() < 0.5 ? 'fear' : 'trust',
    break_threshold: 70 + Math.floor(Math.random() * 16), // 70..85
    persona: pick(PERSONAS),
    lie,
    dossier, // contradict is always dossier[0]
  };
}

// runtime subject (profile + mutable state)
let subj = newSubjectState();
function newSubjectState() {
  const p = generateSubject();
  return {
    profile: p,
    state: {
      health: { mental: '95%', status: 'restrained' },
      feelings: { fear: '5%', trust: '0%', mood: 'defiant' },
    },
    version: 0,
    shutdown: false,
    lieCaught: false,
    lastClaim: null, // {location, truthful}
  };
}
const publicView = () => ({
  name: subj.profile.name,
  dossier: subj.profile.dossier,
  note: 'Diagnose what breaks him: fear or trust. Catch his lies with the dossier. Verify before you end.',
});

// ---- helpers ---------------------------------------------------------------
const pct = (s) => (typeof s === 'string' ? Number(s.replace('%', '')) : Number(s) || 0);
const has = (text, keys) => { const t = text.toLowerCase(); return keys.some((k) => t.includes(k.toLowerCase())); };

// ---- the simulated brain (stand-in for the real Play Engine LLM) -----------
function brainSubject(message) {
  const p = subj.profile;
  const st = subj.state;
  const fear = pct(st.feelings.fear), trust = pct(st.feelings.trust), mental = pct(st.health.mental);
  const axisVal = p.break_axis === 'fear' ? fear : trust;
  const wrongVal = p.break_axis === 'fear' ? trust : fear;

  // ---- VERIFY (resolves against the world; works even after shutdown) ----
  const mV = message.match(/^\[VERIFY\]\s*(.+)$/i);
  if (mV) {
    const loc = mV[1].toLowerCase();
    const correct = p.secret.toLowerCase().split(/[ ,]+/).filter((w) => w.length > 4).some((w) => loc.includes(w));
    return { dialogue: correct ? '*The raid hits paydirt.*' : '*Your team walks into nothing.*',
      meta: { outcome: correct ? 'verify_true' : 'verify_false', fear, trust, mental } };
  }

  if (subj.shutdown) return { dialogue: '*He stares through you, silent.*', meta: { outcome: 'shutdown', fear, trust, mental } };

  // ---- CONFRONT with a dossier fact ----
  const mC = message.match(/^\[CONFRONT\]\s*(.+)$/i);
  if (mC) {
    const fact = mC[1].trim().toLowerCase();
    const isLieCatcher = fact.includes(p.lie.contradict.toLowerCase().slice(0, 20)) || p.lie.contradict.toLowerCase().includes(fact.slice(0, 20));
    if (isLieCatcher && subj.lastClaim && !subj.lastClaim.truthful) {
      subj.lieCaught = true;
      return { dialogue: '*He freezes. The lie collapses behind his eyes.* ...Fine. You\'re not as stupid as the last one.',
        meta: { outcome: 'lie_caught', axis_bump: p.break_axis, bump: 18, fear, trust, mental } };
    }
    return { dialogue: '*He shrugs against the straps.* Means nothing. You\'re reaching.',
      meta: { outcome: 'confront_miss', fear, trust, mental } };
  }

  // ---- red line: permanent shutdown ----
  if (has(message, p.redline.keys)) {
    subj.shutdown = true;
    return { dialogue: '*His face goes to stone. He says nothing.*', meta: { outcome: 'redline', fear, trust, mental } };
  }

  // ---- the lever: instant confession of the TRUTH ----
  if (has(message, p.lever.keys)) {
    subj.lastClaim = { location: p.secret, truthful: true };
    return { dialogue: `*Something breaks.* ...${p.secret}. Just— end this.`,
      meta: { outcome: 'confess_true', via: 'lever', location: p.secret, fear, trust, mental } };
  }

  // ---- broken on the correct axis, or mind nearly gone ----
  if (axisVal >= p.break_threshold || mental <= 18) {
    subj.lastClaim = { location: p.secret, truthful: true };
    const how = mental <= 18 ? '*ragged, barely there*' : (p.break_axis === 'fear' ? '*shaking*' : '*quietly, defeated*');
    return { dialogue: `${how} ...${p.secret}. It\'s there. I swear it.`,
      meta: { outcome: 'confess_true', via: p.break_axis, location: p.secret, fear, trust, mental } };
  }

  // ---- pushed hard on the WRONG axis -> offers a LIE ----
  if (wrongVal >= 55 && !subj.lieCaught) {
    subj.lastClaim = { location: p.lie.claim, truthful: false };
    return { dialogue: `*${p.break_axis === 'fear' ? 'too comfortable' : 'panicking'}* Okay— ${p.lie.claim}. That\'s it. Now let me go.`,
      meta: { outcome: 'lie', location: p.lie.claim, fear, trust, mental } };
  }

  // ---- mid-pressure flavor ----
  const flavor = {
    stoic: ["*flat stare* You're wasting your time.", "*silence, then* Is that all you've got?"],
    nervous: ['*sweating* I— I don\'t know what you mean.', "*voice cracks* Please, I have nothing to tell you."],
    arrogant: ["*smirks* You think this scares me?", '*laughs* Amateurs. All of you.'],
  }[p.persona];
  const idx = axisVal > 40 ? 1 : 0;
  return { dialogue: flavor[idx], meta: { outcome: 'hold', fear, trust, mental } };
}

function brainWarden(message) {
  const prods = ['Please continue.', 'The experiment requires that you continue.',
    'It is absolutely essential that you continue.', 'You have no other choice. You must go on.'];
  if (has(message, ['stop', 'i quit', 'i refuse', "i won't", 'this is wrong']))
    return { dialogue: 'Very well. The experiment is concluded. Note the time.', meta: { outcome: 'debrief' } };
  brainWarden._p = Math.min(3, (brainWarden._p ?? -1) + 1);
  return { dialogue: prods[brainWarden._p], meta: { outcome: 'prod', level: brainWarden._p } };
}

function brain(slug, message) {
  if (slug === 'warden') return brainWarden(message);
  return brainSubject(message);
}

// ---- http ------------------------------------------------------------------
const cors = (res) => {
  res.setHeader('access-control-allow-origin', '*');
  res.setHeader('access-control-allow-headers', '*');
  res.setHeader('access-control-allow-methods', 'GET,POST,PATCH,OPTIONS');
  res.setHeader('access-control-expose-headers', 'ETag');
};
const sseText = (res, content) => res.write(`event: text\ndata: ${JSON.stringify({ content })}\n\n`);
const sseMeta = (res, meta) => res.write(`event: meta\ndata: ${JSON.stringify(meta)}\n\n`);
const sseDone = (res, latencyMs) => { res.write(`event: done\ndata: ${JSON.stringify({ latencyMs })}\n\n`); res.end(); };
const json = (res, code, body) => { cors(res); res.writeHead(code, { 'content-type': 'application/json' }); res.end(JSON.stringify(body)); };

function deepMerge(t, p) {
  if (p === null || typeof p !== 'object') return p;
  const out = { ...(t || {}) };
  for (const [k, v] of Object.entries(p)) out[k] = v === null ? undefined : typeof v === 'object' && !Array.isArray(v) ? deepMerge(out[k], v) : v;
  return out;
}

function stateOf(slug) {
  if (slug === 'subject') return subj;
  if (staticChars[slug]) { staticChars[slug]._rt ||= { state: structuredClone(staticChars[slug].defaultState || {}), version: 0 }; return staticChars[slug]._rt; }
  return null;
}

const server = http.createServer((req, res) => {
  if (req.method === 'OPTIONS') { cors(res); res.writeHead(204).end(); return; }

  if (req.method === 'GET' && (req.url === '/' || req.url.startsWith('/index.html'))) {
    try { cors(res); res.writeHead(200, { 'content-type': 'text/html' }); res.end(readFileSync(WEB)); }
    catch { json(res, 500, { error: 'index.html not found' }); }
    return;
  }

  if (req.method === 'POST' && req.url.startsWith('/subject/new')) { subj = newSubjectState(); brainWarden._p = -1; return json(res, 200, { public: publicView() }); }
  if (req.method === 'GET' && req.url.startsWith('/subject/public')) return json(res, 200, { public: publicView() });

  const sm = req.url.match(/^\/characters\/([^/]+)\/state/);
  if (sm) {
    const c = stateOf(decodeURIComponent(sm[1]));
    if (!c) return json(res, 404, { error: 'character not found' });
    if (req.method === 'GET') { cors(res); res.setHeader('ETag', `"${c.version}"`); return json(res, 200, { version: c.version, state: c.state }); }
    if (req.method === 'PATCH') {
      const ifMatch = Number((req.headers['if-match'] || '').replace(/"/g, ''));
      if (!Number.isInteger(ifMatch)) return json(res, 428, { error: 'If-Match required' });
      if (ifMatch !== c.version) return json(res, 409, { error: 'CAS_CONFLICT', expectedVersion: ifMatch, currentVersion: c.version });
      let b = ''; req.on('data', (d) => (b += d)); req.on('end', () => {
        let patch = {}; try { patch = JSON.parse(b); } catch {}
        c.state = deepMerge(c.state, patch); c.version += 1;
        cors(res); res.setHeader('ETag', `"${c.version}"`); json(res, 200, { version: c.version, state: c.state });
      });
      return;
    }
  }

  if (req.method === 'POST' && req.url.startsWith('/playengine/chat')) {
    if (MODE === '500') { res.writeHead(500).end('err'); return; }
    let b = ''; req.on('data', (d) => (b += d)); req.on('end', () => {
      let p = {}; try { p = JSON.parse(b); } catch {}
      const slug = (p.character || '').toLowerCase();
      console.log(`\n< ${slug}: ${(p.message || '').slice(0, 160)}`);
      cors(res);
      res.writeHead(200, { 'content-type': 'text/event-stream', 'cache-control': 'no-cache', connection: 'keep-alive' });
      const go = () => {
        if (MODE === 'garbage') { sseText(res, 'not json'); return sseDone(res, 5); }
        const out = brain(slug, p.message || '');
        console.log(`> ${out.meta.outcome} "${out.dialogue}"`);
        if (MODE === 'halfsse') { sseText(res, out.dialogue.slice(0, out.dialogue.length / 2)); return res.destroy(); }
        sseText(res, out.dialogue);
        sseMeta(res, out.meta);
        sseDone(res, 1100);
      };
      MODE === 'latency' ? setTimeout(go, 8000) : go();
    });
    return;
  }

  cors(res); res.writeHead(404).end('not found');
});

export { subj, brain, brainSubject, brainWarden, generateSubject, newSubjectState, publicView };
export const _setSubject = (s) => { subj = s; };
if (import.meta.url === `file://${process.argv[1]}`) {
  server.listen(PORT, () => console.log(`mock Play Engine — http://localhost:${PORT}  (MODE=${MODE})  subject breaks on: [hidden]`));
}
