/* One pass over recorded sets. Stored XP remains authoritative. */
window.ForgeHistory = {
  summarize(archive, muscles, infer, isCardio) {
    const totals = Object.fromEntries(muscles.map(m => [m,0]));
    const detail = Object.fromEntries(muscles.map(m => [m, {
      days:new Map(), exercises:new Map(), undated:0
    }]));
    let sessions=0, sets=0;
    for(const w of archive || []) {
      let counted=false;
      const date=String(w?.localDate || w?.savedAt || '').slice(0,10);
      const dated=/^\d{4}-\d{2}-\d{2}$/.test(date) && Number.isFinite(Date.parse(date));
      for(const x of Array.isArray(w?.setsLogged) ? w.setsLogged : []) {
        const name=typeof x?.exercise==='string' ? x.exercise.trim() : '';
        if(!name || !Number.isFinite(+x.reps) || +x.reps<=0 || isCardio(name))continue;
        const groups=new Set(Array.isArray(x.muscles) && x.muscles.length ? x.muscles : infer(name));
        let valid=false;
        for(const m of groups) {
          if(!Object.hasOwn(totals,m))continue;
          valid=true;
          totals[m]++;
          const d=detail[m];
          if(dated)d.days.set(date,(d.days.get(date)||0)+1);
          else d.undated++;
          d.exercises.set(name,(d.exercises.get(name)||0)+1);
        }
        if(valid){sets++;counted=true;}
      }
      if(counted)sessions++;
    }
    return {totals,detail,sessions,sets};
  }
};
