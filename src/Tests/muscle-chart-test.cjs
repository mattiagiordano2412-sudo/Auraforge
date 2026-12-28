const assert=require('node:assert/strict');
require('../App/Web/auraforge-muscle-chart.js');
const {bucketHistory}=globalThis.ForgeMuscleChart;
assert.deepEqual(bucketHistory([]),{buckets:[],total:0});
assert.deepEqual(bucketHistory([['2026-02-28',2],['2026-03-01',3],['2026-03-02',4],['2026-02-31',100],['2026-03-03',-2]]),{
 buckets:[{from:'2026-02',to:'2026-02',count:2},{from:'2026-03',to:'2026-03',count:7}],total:9});
const all=Array.from({length:501},(_,i)=>[String(1980+Math.floor(i/12))+'-'+String(i%12+1).padStart(2,'0')+'-01',2]);
const result=bucketHistory(all);
assert.equal(result.total,1002);assert(result.buckets.length<=10);
assert.equal(result.buckets.reduce((n,b)=>n+b.count,0),1002);
assert.equal(result.buckets[0].from,'1980-01');assert.equal(result.buckets.at(-1).to,'2021-09');
const gaps=bucketHistory([['2024-01-01',1],['2024-03-31',2]]);
assert.equal(gaps.buckets[1].count,0);
console.log('PASS full history: 501 months, date validation, gaps, non-truncated totals');
