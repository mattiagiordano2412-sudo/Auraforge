/* Validate every field before changing a plan; failed validation never mutates the source. */
(function(root){
  'use strict';
  function validate(exercises,read){
    if(!Array.isArray(exercises)||!exercises.length||exercises.length>60)throw Error('Scheda senza esercizi validi.');
    return exercises.map((exercise,i)=>{
      if(!exercise||typeof exercise.name!=='string'||!exercise.name.trim())throw Error('Esercizio non valido.');
      const e={...exercise};
      for(const [key,min,max,integer] of [['sets',1,6,true],['reps',1,e.cardio?900:120,true],['weight',0,500,false],['rest',20,300,true]]){
        if(e.cardio&&key==='sets'){e.sets=1;continue;}
        if(e.cardio&&key==='weight'){e.weight=0;continue;}
        const raw=read(i,key);
        if(raw===undefined||raw===null||String(raw).trim()==='')throw Error(e.name+': compila '+({sets:'serie',reps:'ripetizioni/durata',weight:'carico',rest:'recupero'}[key])+'.');
        const n=Number(raw);
        if(!Number.isFinite(n)||n<min||n>max||(integer&&!Number.isInteger(n)))throw Error(e.name+': '+({sets:'serie',reps:'ripetizioni/durata',weight:'carico',rest:'recupero'}[key])+' non valido ('+min+'–'+max+').');
        e[key]=n;
      }
      return e;
    });
  }
  root.ForgeRoutines={validate};
})(typeof window==='undefined'?globalThis:window);
