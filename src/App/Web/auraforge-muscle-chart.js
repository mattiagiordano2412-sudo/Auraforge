/* Calendar buckets cover every recorded valid date without an arbitrary history cap. */
(function(root){
  'use strict';
  function monthIndex(iso){
    if(typeof iso!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(iso))return null;
    const d=new Date(iso+'T00:00:00Z');
    if(!Number.isFinite(d.getTime()) || d.toISOString().slice(0,10)!==iso)return null;
    return +iso.slice(0,4)*12 + +iso.slice(5,7)-1;
  }
  function monthKey(n){
    const y=Math.floor(n/12),m=(n%12)+1;
    return String(y).padStart(4,'0')+'-'+String(m).padStart(2,'0');
  }
  function bucketHistory(days,maxBuckets=10){
    const byMonth=new Map();
    const limit=Math.min(12,Math.max(1,Math.floor(Number(maxBuckets)||10)));
    for(const [date,value] of days||[]){
      const n=monthIndex(date),count=Number(value);
      if(n===null||!Number.isSafeInteger(count)||count<=0)continue;
      byMonth.set(n,(byMonth.get(n)||0)+count);
    }
    if(!byMonth.size)return {buckets:[],total:0};
    let first=Infinity,last=-Infinity,total=0;
    for(const [n,count] of byMonth){first=Math.min(first,n);last=Math.max(last,n);total+=count;}
    const size=Math.ceil((last-first+1)/limit),length=Math.ceil((last-first+1)/size);
    const buckets=Array.from({length},(_,i)=>({from:monthKey(first+i*size),to:monthKey(Math.min(last,first+(i+1)*size-1)),count:0}));
    for(const [n,count] of byMonth)buckets[Math.floor((n-first)/size)].count+=count;
    return {buckets,total};
  }
  root.ForgeMuscleChart={bucketHistory};
})(typeof window==='undefined'?globalThis:window);
