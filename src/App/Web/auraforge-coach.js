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
