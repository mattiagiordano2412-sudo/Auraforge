/* A time-domain view over all recorded weight values. Extrema are retained when sampling. */
(function(root){
  'use strict';
  function valid(rows){
    const out=[];
    for(const [index,row] of (Array.isArray(rows)?rows:[]).entries()){
      const weight=row?.weight==null||row.weight===''?NaN:Number(row.weight);
      const date=String(row?.date||'');
      if(!Number.isFinite(weight)||weight<=0||!/^\d{4}-\d{2}-\d{2}$/.test(date))continue;
      const d=new Date(date+'T00:00:00Z');
      if(!Number.isFinite(d.getTime())||d.toISOString().slice(0,10)!==date)continue;
      out.push({date,weight,time:d.getTime(),index});
    }
    return out.sort((a,b)=>a.time-b.time||a.index-b.index);
  }
  function summarize(rows,maxPoints=100){
    const data=valid(rows),limit=Math.max(4,Math.min(150,Math.floor(Number(maxPoints)||100)));
    if(!data.length)return {total:0,points:[],excluded:Array.isArray(rows)?rows.length:0};
    let low=Infinity,high=-Infinity;
    for(const r of data){low=Math.min(low,r.weight);high=Math.max(high,r.weight);}
    const first=data[0],last=data.at(-1),selected=[];
    if(data.length<=limit)selected.push(...data);
    else{
      selected.push(first);
      const step=Math.ceil((data.length-2)/Math.floor((limit-2)/2));
      for(let i=1;i<data.length-1;i+=step){
        const group=data.slice(i,Math.min(data.length-1,i+step));
        let min=group[0],max=group[0];
        for(const row of group){if(row.weight<min.weight)min=row;if(row.weight>max.weight)max=row;}
        selected.push(...[min,...(max!==min?[max]:[])].sort((a,b)=>a.time-b.time||a.index-b.index));
      }
      selected.push(last);
    }
    return {total:data.length,points:selected,first,last,low,high,excluded:(Array.isArray(rows)?rows.length:0)-data.length};
  }
  root.ForgeWeightSeries={summarize};
})(typeof window==='undefined'?globalThis:window);
