const assert=require('node:assert/strict');
require('../App/Web/auraforge-records.js');
const {summarize}=globalThis.ForgeRecords,norm=x=>x.toLowerCase(),cardio=x=>x==='Corsa';
const archive=[
 {localDate:'2024-01-02',setsLogged:[{exercise:'Panca',weight:100,reps:1},{exercise:'Corsa',weight:50,reps:10}]},
 {localDate:'2025-01-02',setsLogged:[{exercise:'panca',weight:60,reps:10},{exercise:'Plank',timed:true,reps:30}]},
 {localDate:'2025-03-02',setsLogged:[{exercise:'Panca',weight:100,reps:3},{exercise:'Panca',weight:1,reps:Infinity},{exercise:'Trazioni',reps:12}]}
];
const records=summarize([...archive,...Array.from({length:501},()=>({setsLogged:[]}))],norm,cardio);
assert.equal(records.length,2);
assert.deepEqual(records[0],{name:'Panca',weight:100,weightReps:3,reps:10,volume:600,date:'2025-03-02',repDate:'2025-01-02',volumeDate:'2025-01-02',volumeWeight:60,volumeReps:10});
assert.equal(records[1].weight,0);assert.equal(records[1].reps,12);
assert.deepEqual(summarize([null,{setsLogged:{}}],norm,cardio),[]);
console.log('PASS distinct max strength records, bodyweight, invalid input and >250 history');
