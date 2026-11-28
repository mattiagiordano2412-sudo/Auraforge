/* One persistent actor, composited PNG frames via CSS; original GIF fallback.
   No canvas, frame drawing, or per-frame JS. The pose scheduler is independent
   of page updates, and the original artwork is retained. */
(() => {
 'use strict';
 const poses=['curl','squat','shoulder','trazioni','stacco','affondi','corsa','jumping_jack','piegamenti','burpees','crunch','mountain_climber','squat_jump'];
 const meta=window.AuraCoachAtlas||{}, reduce=matchMedia('(prefers-reduced-motion: reduce)');
 const cache=new Map(),positions=new Map(),history=[];
 let actor=null,timer=0,serial=0,preference='always',frameTimer=0,frameStart=0;
 function stopFrames(){clearTimeout(frameTimer);frameTimer=0;}
 function playFrames(a,key){stopFrames();frameStart=performance.now();const m=meta[key];const sprite=a.el.querySelector('.af-coach-sprite');if(!m||!sprite)return;function tick(){if(actor!==a||a.el.dataset.sprite!==key||paused()||document.hidden||a.el.dataset.nativeCoachReady==='true'){frameTimer=setTimeout(tick,110);return;}const frame=Math.floor(((performance.now()-frameStart)%m.duration)/m.duration*m.frames);sprite.style.setProperty('animation','none','important');sprite.style.setProperty('background-position',`${frame%m.cols/(m.cols-1)*100}% ${Math.floor(frame/m.cols)/(m.rows-1)*100}%`,'important');frameTimer=setTimeout(tick,Math.max(30,m.duration/m.frames*.70));}tick();}
 const paused=()=>preference==='off'||(preference==='auto'&&reduce.matches);
 const diag={poseChanges:0,attachments:0,loads:0,errors:0};
 const url=(a,key)=>`gif/${a.id==='homeGif'?'home/':''}${key}.gif`;
 const period=key=>Math.max(1700,(meta[key]?.duration||1800)+200);
 function stop(){clearTimeout(timer);timer=0;}
 function remember(a){history.push({id:a.id,pose:poses[a.index],at:Math.round(performance.now())});if(history.length>80)history.shift();}
 function load(key){
   if(cache.has(key))return cache.get(key);
   const img=new Image();
   const promise=new Promise(resolve=>{
     img.onload=()=>{diag.loads++;resolve(true);};
     img.onerror=()=>{diag.errors++;cache.delete(key);resolve(false);};
     img.src=`coach-sprites/${key}.png`;
   });
   cache.set(key,promise);
   return promise;
 }
 function size(a){const n=Math.floor(Math.min(a.el.clientWidth,a.el.clientHeight));if(n>0)a.el.style.setProperty('--af-coach-size',n+'px');}
 function show(a){
   if(!a||!a.el.isConnected)return;
   const k=poses[a.index],token=++a.token;stopFrames();
   a.el.dataset.pose=k;
   const frame=a.el.querySelector('.af-coach-frame');
   const source=paused()?'coach-atlas/poster.png':url(a,k);
   if(frame&&frame.getAttribute('src')!==source)frame.setAttribute('src',source);
   if(a.el.dataset.sprite!==k)delete a.el.dataset.sprite;
   a.el.dataset.coachMode='gif';
   if(paused()){delete a.el.dataset.sprite;return;}
   // Keep the GIF visible if decoding the optional static PNG fails or stalls.
   load(k).then(ok=>{
      if(!ok||actor!==a||a.token!==token||!a.el.isConnected||paused())return;
      a.el.dataset.sprite=k;a.el.dataset.coachMode='sprite';playFrames(a,k);
   });
   load(poses[(a.index+1)%poses.length]);
 }
 function schedule(){
   stop();const a=actor;if(!a||document.hidden||paused())return;
   const gen=serial;
   timer=setTimeout(()=>{
     timer=0;if(gen!==serial||actor!==a||document.hidden)return;
     if(!a.el.isConnected){const el=document.getElementById(a.id);if(!el){attach(null);return;}attach(el);}
     a.index=(a.index+1)%poses.length;positions.set(a.id,a.index);a.deadline=performance.now()+period(poses[a.index]);
     diag.poseChanges++;remember(a);show(a);schedule();
   },Math.max(20,a.deadline-performance.now()));
 }
 function watch(a){a.observer?.disconnect();if(window.ResizeObserver){a.observer=new ResizeObserver(()=>size(a));a.observer.observe(a.el);}size(a);}
 function attach(el,force=false){
   if(!el){stopFrames();if(actor){positions.set(actor.id,actor.index);actor.observer?.disconnect();}actor=null;serial++;stop();return;}
   if(actor?.id===el.id){
     if(actor.el!==el){actor.el=el;watch(actor);show(actor);}
     if(!timer&&!document.hidden&&!paused())schedule();
     return;
   }
   stop();serial++;if(actor){positions.set(actor.id,actor.index);actor.observer?.disconnect();}
   const last=positions.get(el.id),idx=last===undefined?Math.max(0,poses.indexOf(el.dataset.pose)):(last+1)%poses.length;
   actor={id:el.id,el,index:idx,deadline:performance.now()+period(poses[idx]),token:0,observer:null};diag.attachments++;positions.set(el.id,idx);remember(actor);watch(actor);show(actor);schedule();
 }
 function resume(){
   if(document.hidden){stop();stopFrames();return;}
   const a=actor;if(!a)return;
   a.deadline=performance.now()+period(poses[a.index]);show(a);schedule();
 }
 document.addEventListener('visibilitychange',resume);
 window.addEventListener('pageshow',resume);
 if(reduce.addEventListener)reduce.addEventListener('change',resume);else reduce.addListener(resume);
 function setPreference(value){
   const next=['auto','always','off'].includes(value)?value:'always';
   document.documentElement.dataset.coachMotion=next;
   if(next===preference)return;preference=next;resume();
 }
 window.AuraCoachPlayer={attach,setPreference,diagnostics:()=>({...diag,history:history.slice(),pose:actor?poses[actor.index]:null,mode:actor?.el.dataset.coachMode||'off',timer:!!timer,reduce:reduce.matches,preference,paused:paused()})};
})();
