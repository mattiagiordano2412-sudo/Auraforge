const assert=require('node:assert/strict');
require('../App/Web/auraforge-weight-series.js');const {summarize}=globalThis.ForgeWeightSeries;
const a=summarize([{date:'2025-02-31',weight:100},{date:'2024-01-02',weight:'80'},{date:'2023-02-01',weight:84},{date:'2023-02-01',weight:83},{date:'2026-01-02',weight:'not number'}]);
assert.equal(a.total,3);assert.equal(a.excluded,2);assert.equal(a.first.weight,84);assert.equal(a.last.weight,80);
const rows=Array.from({length:501},(_,i)=>({date:new Date(Date.UTC(2023,0,i+1)).toISOString().slice(0,10),weight:i===250?100:i===251?40:70}));
const b=summarize(rows);assert.equal(b.total,501);assert(b.points.length<=100);assert.equal(b.first.date,rows[0].date);assert.equal(b.last.date,rows.at(-1).date);assert(b.points.some(x=>x.weight===100)&&b.points.some(x=>x.weight===40));
assert.equal(summarize([]).total,0);
console.log('PASS weight time series: malformed values, chronology, all 501 records, extrema and endpoints retained');
