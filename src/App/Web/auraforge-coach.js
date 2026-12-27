/* Local, explicitly requested Coach operations. Existence and undo are owned by the app's storage. */
(() => {
  'use strict';

  function commands(text, normalize, fitnessIntent) {
    const chunks = text.trim().split(/(?:[;\n]+|\s+e\s+(?=(?:ho |mi sono |registra |segna |aggiungi |completa |rimuovi )))/i).map(s => s.trim()).filter(Boolean);
    if (chunks.length > 8) return {error:'Puoi inviare fino a otto azioni per messaggio.'};
    const actions = [];
    for (const chunk of chunks) {
      const normalized = normalize(chunk);
      let m = chunk.match(/^(?:aggiungi|registra|segna|crea)\s+(?:un[ao]?\s+)?(compito|verifica|interrogazione|sessione di studio|evento|impegno)\s+(?:di\s+(.+?)\s+)?(?:per|il)\s+(oggi|domani|\d{4}-\d{2}-\d{2})(?:\s+(?:alle|ore)\s+(\d{1,2}:\d{2}))?\s*:\s*(\S.*)$/i);
      if (m) {
        actions.push({type:'agenda_add', kind:m[1].toLowerCase(), subject:m[2]?.trim(), date:m[3].toLowerCase(), time:m[4], title:m[5].trim()});
        continue;
      }
      m = chunk.match(/^(completa|rimuovi|elimina)\s+(?:(?:il|la|l['’])\s*)?(compito|verifica|interrogazione|evento|impegno)\s*:?\s*(.+)$/i);
      if (m) {
        actions.push({type:m[1].toLowerCase()==='completa'?'agenda_done':'agenda_remove',kind:m[2].toLowerCase(),title:m[3].trim()});
        continue;
      }
      const kind = fitnessIntent(chunk);
      if (kind) actions.push({type:kind,text:chunk});
      else if (/^(?:aggiungi|registra|segna|crea|completa|rimuovi|elimina)\s+(?:(?:un|una|il|la)\s+)?(?:compito|verifica|interrogazione|sessione di studio|evento|impegno)\b/.test(normalized)) {
        return {error:'Indica titolo e data, per esempio «Aggiungi un compito di Matematica per domani: esercizi 1–3».'};
      } else if (actions.length || chunks.slice(1).some(x => fitnessIntent(x))) return {error:'Una delle richieste è ambigua. Specifica le azioni in messaggi separati.'};
      else return null;
    }
    return actions.length ? {actions} : null;
  }

  function findUnique(rows, text, normalize, label) {
    const needle = normalize(text);
    if (!needle) return null;
    const exact = rows.filter(row => normalize(label(row)) === needle);
    if (exact.length) return exact.length === 1 ? exact[0] : null;
    const partial = rows.filter(row => normalize(label(row)).includes(needle));
    return partial.length === 1 ? partial[0] : null;
  }

  window.ForgeCoachCommands = {commands,findUnique};
})();

// Pure request and plan guards. No network or storage access.
window.ForgeCoachSafety = (() => {
  'use strict';
  const credential = /password|codice fiscale|\bpin\b|\btoken\b|chiave api|api[ _-]?key|gsk_[\w-]+|sk-[\w-]{12,}|bearer\s+\S+/i;
  const noWrite = q => /[?？]|\b(?:non|senza|ipoteticamente|forse|esempio|consigli|consiglio|consigliami|simula|simulazione|dovrei|se|potessi|sarebbe|potrei|annulla|ieri|domani ho|avevo|pensavo|fing[i]|volevo sapere)\b/i.test(q);
  const claimsWrite = q => !/\b(?:hai|avevi) (?:già )?(?:registrato|salvato|aggiunto)\b/i.test(q)&&/\b(?:salvat[oaie]|registrat[oaie]|aggiunt[oaie]|modificat[oaie]|aggiornat[oaie]|eliminat[oaie]|rimoss[oaie]|riprogrammat[oaie]|spostat[oaie]|inserit[oaie]|memorizzat[oaie]|annotat[oaie]|cancellat[oaie]|fatto!)\b/i.test(q);
  const minorRisk = q => /\b(?:\d+\s*(?:k?cal|kg)|deficit|ipocaloric\w*|digiuno|dimagri\w*|massimal\w*|cedimento|1rm)\b/i.test(q);
  const words = (value, normalize) => new Set(normalize(value).split(' ').filter(x => x.length>3));
  function memories(state, question, normalize, fitness=false){
    if(!state.settings.memoryConsent)return [];
    const query=words(question,normalize), seen=new Set(), candidates=[];
    for(const entry of [...(state.trainerMemories||[])].reverse()){
      const text=typeof entry?.text==='string'?entry.text.trim().slice(0,500):'';
      if(!text||credential.test(text)||entry.id==='mem-1'&&text==='Vuole migliorare composizione corporea e forza con costanza.')continue;
      const key=normalize(text);
      if(!key||seen.has(key))continue;
      seen.add(key);
      const score=[...words(text,normalize)].filter(w=>query.has(w)).length+
        Number(fitness&&/allen|caric|palestra|manubr|bilanc|scheda|dolor|limitaz|attrezz|recuper|eserciz|evita/i.test(text));
      if(score||/ricord|memoria|preferenze/i.test(question))candidates.push({score,text});
    }
    let remaining=720;
    return candidates.sort((a,b)=>b.score-a.score).filter(x=>x.text.length<=remaining&&(remaining-=x.text.length)>=0).slice(0,5).map(x=>x.text);
  }
  function training(state){
    const p=state.profile, plan=state.gymPlan||{}, fields={
      obiettivo:p.goal, esperienza:p.experience, luogo:plan.place||p.place,
      attrezzatura:p.equipment, limitazioni:p.injuries, minuti:plan.minutes||p.sessionMinutes,
      frequenza:plan.days?.length||p.daysPerWeek
    };
    const missing=Object.keys(fields).filter(k=>!fields[k]);
    const sessions=(state.workoutArchive||[]).slice(0,6).map(w=>{
      const groups=Object.create(null);
      for(const row of (Array.isArray(w.setsLogged)?w.setsLogged:[])){
        if(row?.timed||!row?.exercise||!(row.reps>0))continue;
        const key=String(row.exercise).slice(0,65);
        const item=groups[key]??={esercizio:key,serie:0};
        item.serie++;
        if(Number.isFinite(row.weight)&&row.weight>=0){item.ultimoKg=row.weight;item.ultimeRip=row.reps;}
      }
      return {data:w.localDate||w.savedAt,minuti:w.minutes,esercizi:Object.values(groups).slice(0,9)};
    });
    return {profilo:fields,mancanti:missing,checkin:state.checkin?.lastDate?{data:state.checkin.lastDate,energia:state.checkin.energy}:null,ultimeSedute:sessions};
  }
  function patch(data){
    if(!Array.isArray(data?.actions)||data.actions.length>8)throw Error('Risposta incompleta. Specifica giorno ed esercizio.');
    const ops=[];
    for(const a of data.actions){
      if(a?.type!=='plan_patch'||!Array.isArray(a.ops)||!a.ops.length)throw Error('Azione non prevista per la scheda');
      for(const op of a.ops){
        if(!op||!Number.isInteger(op.day)||op.day<0||op.day>6||
          !['add','replace','replace_day','update','rest','remove','reorder','move','swap_days','conditioning'].includes(op.op))throw Error('Modifica non valida');
        if(['move','swap_days'].includes(op.op)&&!Number.isInteger(op.to))throw Error('Giorno di destinazione mancante');
        if(['replace','update','remove','reorder'].includes(op.op)&&!op.exerciseName?.trim())throw Error('Indica un esercizio');
        if(op.op==='reorder'&&!Number.isInteger(op.index))throw Error('Posizione non valida');
        const entries=op.op==='replace_day'?op.exercises:['add','replace'].includes(op.op)?[op.exercise]:op.op==='update'?[op.changes]:op.op==='conditioning'?[{seconds:op.seconds}]:[];
        if(!Array.isArray(entries)||entries.length>15)throw Error('Seduta non valida');
        for(const ex of entries){
          if(!ex||typeof ex!=='object'||Array.isArray(ex)||(!['conditioning','update'].includes(op.op)&&!ex.name?.trim()))throw Error('Dati esercizio incompleti');
          if(op.op==='update'&&!Object.keys(ex).some(k=>['sets','reps','seconds','rest'].includes(k)))throw Error('Nessuna variazione valida');
          for(const [key,min,max] of [['sets',1,6],['reps',1,50],['seconds',1,3600],['rest',0,300],['weight',0,0]]){
            if(key in ex&&(!Number.isInteger(ex[key])||ex[key]<min||ex[key]>max))throw Error('Dose o carico non ammessi');
          }
        }
        ops.push(op);
      }
    }
    if(ops.length>40)throw Error('Troppe modifiche in una sola richiesta');
    return ops;
  }
  function provider(data,json){
    const choice=data?.choices?.[0], content=choice?.message?.content;
    if(choice?.finish_reason!=='stop'||choice?.message?.refusal||typeof content!=='string'||!content.trim())return null;
    const value=content.trim();
    if(json){
      try{const parsed=JSON.parse(value.replace(/^```(?:json)?\s*/i,'').replace(/\s*```$/,''));
        if(!parsed||Array.isArray(parsed)||typeof parsed!=='object')return null;
      }catch{return null;}
    }
    return value;
  }
  return {credential,noWrite,claimsWrite,minorRisk,memories,training,patch,provider};
})();

// A modal HTML dialog works in WKWebView without a JavaScript confirm delegate.
window.ForgeCoachSafety.preview = function(lines, title='Rivedi la scheda'){
  return new Promise(resolve=>{
    const dialog=document.createElement('dialog');
    dialog.className='forge-coach-preview';
    dialog.style.cssText='padding:20px;border:0;border-radius:22px;background:#1c1c1e;color:white;width:min(92vw,460px);max-height:80dvh;overflow:auto;box-sizing:border-box;margin:auto';
    dialog.setAttribute('aria-label',title);
    const heading=document.createElement('h2');
    heading.textContent=title;
    dialog.append(heading);
    for(const text of lines){
      const p=document.createElement('p');
      p.textContent=text;
      p.style.cssText='white-space:pre-wrap;overflow-wrap:anywhere;line-height:1.45;margin:14px 0';
      dialog.append(p);
    }
    const bar=document.createElement('div');
    bar.style.cssText='display:flex;gap:10px;padding-block:10px;position:sticky;bottom:0;background:#1c1c1e';
    for(const [label,value] of [['Annulla','cancel'],['Salva','apply']]){
      const button=document.createElement('button');
      button.type='button';
      button.className=value==='apply'?'btn':'btn secondary';
      button.style.minHeight='44px';
      button.textContent=label;
      button.onclick=()=>dialog.close(value);
      bar.append(button);
    }
    dialog.append(bar);
    document.body.append(dialog);
    const cancel=()=>{if(document.hidden&&dialog.open)dialog.close('cancel');};
    dialog.onclose=()=>{
      document.removeEventListener('visibilitychange',cancel);
      dialog.remove();
      resolve(dialog.returnValue==='apply');
    };
    document.addEventListener('visibilitychange',cancel);
    dialog.showModal();
  });
};
