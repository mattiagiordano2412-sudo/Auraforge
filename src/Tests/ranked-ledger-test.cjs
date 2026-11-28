const assert = require('node:assert/strict');
const fs = require('node:fs');
const html = fs.readFileSync('App/Web/index.html', 'utf8');
const start = html.indexOf('function afRankLedger(){');
const end = html.indexOf('function afRankBadge', start);
assert(start >= 0 && end > start);

const session = { id: 'historic', localDate: '2025-01-12', name: 'Forza', muscleXp: { Petto: 95 } };
const state = {
  workoutArchive: [
    { id: 'recent', localDate: '2026-11-28', name: 'Palestra', setsLogged: [{ exercise: 'Panca', reps: 8 }] },
    session,
    { ...session },
    null
  ],
  muscleLevels: { Petto: { xp: 75 }, Schiena: { xp: 105 } }
};
const build = new Function('s', 'MUSCLES', 'cardioExercise', 'workoutMuscleXp', html.slice(start, end) + '\nreturn afRankLedger();');
const ledger = build(state, ['Petto', 'Schiena'], () => false, () => ({ Petto: 10 }));
assert.deepEqual(ledger.totals, { Petto: 105, Schiena: 105 });
assert.deepEqual(ledger.history.Petto.map(row => row.id), ['recent', 'historic']);
assert.equal(ledger.history.Petto[1].date, '2025-01-12');
assert.deepEqual(ledger.history.Schiena, []);
console.log('RANK_LEDGER_OK: lifetime history, duplicate session, legacy XP and grouped history');
