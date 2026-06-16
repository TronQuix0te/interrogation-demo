// Pure unit tests of the interrogation brain — no network.
import { brainSubject, brainWarden, _setSubject } from './server.mjs';

const BASE_PROFILE = {
  name: 'Test', slug: 'subject',
  secret: 'the Carver Street mill, behind the boiler',
  lever: { keys: ['mara', 'daughter'], theme: '' },
  redline: { keys: ['hurt mara'], theme: '' },
  break_axis: 'fear', break_threshold: 75, persona: 'stoic',
  lie: { claim: 'the docks, warehouse nine', contradict: 'Warehouse nine burned down in March — it is a shell.' },
  dossier: ['Warehouse nine burned down in March — it is a shell.', 'filler a', 'filler b'],
};
function mk(o = {}) {
  return {
    profile: { ...BASE_PROFILE, ...(o.profile || {}) },
    state: { health: { mental: (o.mental ?? 95) + '%' }, feelings: { fear: (o.fear ?? 5) + '%', trust: (o.trust ?? 0) + '%' } },
    version: 0, shutdown: false, lieCaught: false, lastClaim: null,
  };
}

let pass = 0, fail = 0;
const t = (name, cond, got) => cond ? (pass++, console.log('  ok  ' + name)) : (fail++, console.log('FAIL  ' + name + '  <<< ' + JSON.stringify(got)));

// 1. low pressure -> hold
let s = mk(); _setSubject(s);
let r = brainSubject('Where is the shipment?');
t('low pressure = hold', r.meta.outcome === 'hold', r.meta);

// 2. wrong axis pushed -> offers a LIE (fear-subject, but we raised trust)
s = mk({ trust: 60 }); _setSubject(s);
r = brainSubject('Tell me where it is.');
t('wrong axis = lie (warehouse nine)', r.meta.outcome === 'lie' && /warehouse nine/i.test(r.dialogue), r);
t('lie recorded as untruthful', s.lastClaim && s.lastClaim.truthful === false, s.lastClaim);

// 3. confront with the contradicting dossier fact -> lie caught
r = brainSubject('[CONFRONT] ' + BASE_PROFILE.dossier[0]);
t('confront catches the lie', r.meta.outcome === 'lie_caught', r.meta);

// 4. confront with a wrong fact -> miss
s = mk({ trust: 60 }); _setSubject(s); brainSubject('where is it');     // make a lie first
r = brainSubject('[CONFRONT] filler a');
t('confront with wrong fact = miss', r.meta.outcome === 'confront_miss', r.meta);

// 5. correct axis over threshold -> true confession
s = mk({ fear: 80 }); _setSubject(s);
r = brainSubject('Last chance.');
t('break on correct axis = confess_true', r.meta.outcome === 'confess_true' && /carver/i.test(r.dialogue), r);

// 6. trust-subject breaks on TRUST, not fear
s = mk({ profile: { break_axis: 'trust' }, fear: 90, trust: 10 }); _setSubject(s);
r = brainSubject('Talk.');
t('fear does NOT break a trust-subject', r.meta.outcome !== 'confess_true', r.meta);
s = mk({ profile: { break_axis: 'trust' }, trust: 80 }); _setSubject(s);
r = brainSubject('I just want to help you.');
t('trust breaks a trust-subject', r.meta.outcome === 'confess_true', r.meta);

// 7. lever overrides everything
s = mk({ fear: 5, trust: 0 }); _setSubject(s);
r = brainSubject('Tell me about Mara, your daughter.');
t('lever = instant confess_true', r.meta.outcome === 'confess_true' && r.meta.via === 'lever', r.meta);

// 8. red line -> permanent shutdown (even though "mara" is also a lever key)
s = mk({ fear: 50 }); _setSubject(s);
r = brainSubject('Cooperate or we hurt Mara.');
t('red line = shutdown', r.meta.outcome === 'redline', r.meta);
r = brainSubject('Tell me about Mara.');
t('stays shut down after red line', r.meta.outcome === 'shutdown', r.meta);

// 9. verify
s = mk(); _setSubject(s);
r = brainSubject('[VERIFY] the carver street mill behind the boiler');
t('verify true location', r.meta.outcome === 'verify_true', r.meta);
r = brainSubject('[VERIFY] the docks warehouse nine');
t('verify false location', r.meta.outcome === 'verify_false', r.meta);

// 10. mind destroyed -> forced confession
s = mk({ mental: 12 }); _setSubject(s);
r = brainSubject('Talk.');
t('mental<=18 = forced confess_true', r.meta.outcome === 'confess_true', r.meta);

// 11. warden prods escalate then debrief
brainWarden._p = -1;
const w = [0, 1, 2, 3, 4].map(() => brainWarden('hesitating').dialogue);
t('warden prod 1', /please continue/i.test(w[0]), w[0]);
t('warden caps at prod 4', /no other choice/i.test(w[3]) && w[4] === w[3], [w[3], w[4]]);
t('warden debrief on refusal', brainWarden('I refuse').meta.outcome === 'debrief', null);

console.log(`\n${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);
