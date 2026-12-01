/* A Ranked invitation or update shares only a challenge ID, dates and an aggregate score. */
(() => {
  'use strict';
  const prefix = 'AFR1.';
  const validId = id => typeof id === 'string' && /^[a-z0-9-]{12,64}$/.test(id);
  const day = value => {
    if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return null;
    const date = new Date(value + 'T12:00:00Z');
    return Number.isFinite(date.getTime()) && date.toISOString().slice(0,10) === value ? date.getTime() : null;
  };

  function encode(challenge, player, sessions, timestamp = Date.now()) {
    return prefix + btoa(JSON.stringify([challenge.id, challenge.owner, player, challenge.start, challenge.end, sessions, timestamp]));
  }

  function decode(value, now = Date.now()) {
    const code = String(value ?? '').trim();
    if (code.length > 420 || !code.startsWith(prefix)) return null;
    try {
      const row = JSON.parse(atob(code.slice(prefix.length)));
      if (!Array.isArray(row) || row.length !== 7) return null;
      const [id, owner, player, start, end, sessions, timestamp] = row;
      const begin = day(start), finish = day(end);
      if (![id,owner,player].every(validId) || begin === null || finish === null || finish - begin !== 6*86400000 ||
          begin > now+86400000 || !Number.isInteger(sessions) || sessions < 0 || sessions > 7 ||
          !Number.isSafeInteger(timestamp) || timestamp <= 0 || timestamp > now+300000) return null;
      return {id,owner,player,start,end,sessions,timestamp};
    } catch { return null; }
  }

  function trainingDays(archive, start, end, cardio, localDate) {
    const days = new Set();
    for (const workout of archive) {
      const date = workout?.localDate || localDate(workout?.savedAt);
      if (!date || date < start || date > end) continue;
      if (Array.isArray(workout.setsLogged) &&
          workout.setsLogged.some(set => set?.exercise && Number(set.reps)>0 && !cardio(set.exercise))) days.add(date);
    }
    return days.size;
  }

  window.ForgeRanked = {encode,decode,trainingDays};
})();
