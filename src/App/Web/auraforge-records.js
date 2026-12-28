/* Strength records are calculated from the whole archive, from actual logged sets.
   Maximum load, repetition count, and single-set load×repetitions are distinct records. */
(function(root){
  'use strict';
  function validDate(workout){
    const value=String(workout?.localDate||workout?.savedAt||'').slice(0,10);
    if(!/^\d{4}-\d{2}-\d{2}$/.test(value))return '';
    const date=new Date(value+'T00:00:00Z');
    return Number.isFinite(date.getTime())&&date.toISOString().slice(0,10)===value?value:'';
  }
  function summarize(archive,normalize,isCardio){
    const out=new Map();
    for(const workout of Array.isArray(archive)?archive:[]){
      const date=validDate(workout);
      for(const set of Array.isArray(workout?.setsLogged)?workout.setsLogged:[]){
        const name=typeof set?.exercise==='string'?set.exercise.trim():'',reps=Number(set?.reps);
        if(!name||set.timed||isCardio(name)||!Number.isSafeInteger(reps)||reps<=0)continue;
        const key=normalize(name);if(!key)continue;
        const row=out.get(key)||{name,weight:0,weightReps:0,reps:0,volume:0,date:'',repDate:'',volumeDate:'',volumeWeight:0,volumeReps:0};
        const weight=set.weight==null||set.weight===''?NaN:Number(set.weight);
        if(Number.isFinite(weight)&&weight>0){
          if(weight>row.weight||(weight===row.weight&&(reps>row.weightReps||(reps===row.weightReps&&date>row.date)))){
            row.weight=weight;row.weightReps=reps;row.date=date;
          }
          const volume=weight*reps;
          if(Number.isFinite(volume)&&(volume>row.volume||(volume===row.volume&&date>row.volumeDate))){
            row.volume=volume;row.volumeDate=date;row.volumeWeight=weight;row.volumeReps=reps;
          }
        }
        if(reps>row.reps||(reps===row.reps&&date>row.repDate)){row.reps=reps;row.repDate=date;}
        out.set(key,row);
      }
    }
    return [...out.values()].sort((a,b)=>a.name.localeCompare(b.name,'it'));
  }
  root.ForgeRecords={summarize};
})(typeof window==='undefined'?globalThis:window);
