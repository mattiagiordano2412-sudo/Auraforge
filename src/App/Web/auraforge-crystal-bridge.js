/* Geometry-only bridge. A native actor decodes local files and owns its clock.
   No data is sent to a server. No duplicated DOM or Web backdrop snapshots. */
(()=>{
'use strict';
let model=null,raf=0,trackUntil=0,last='',route='',nativeDisabled=false,refreshTimer=0,lastRefresh=0,refreshTrailing=0;
const ready=new Map();
const call=(type,fields={})=>{
 const handler=window.webkit?.messageHandlers?.forge;
 if(!handler)return Promise.resolve(false);
 try{return Promise.resolve(handler.postMessage({type,...fields}));}catch(e){return Promise.reject(e);}
};
const diagnostics={layouts:0,refreshes:0,ready:0,failures:0};
const box=r=>[r.left,r.top,r.width,r.height].map(v=>Math.round(v*4)/4);
function active(){return !!window.__forgeNativeCoach&&!nativeDisabled;}
function mark(el,value){if(el)el.dataset.nativeCoachReady=value?'true':'false';}
window.forgeNativeCoachReady=(id,value)=>{
 ready.set(id,!!value);diagnostics.ready++;
 const el=document.getElementById(id);mark(el,!!value&&model?.element===el&&!model.modal&&!document.hidden);
};
function layout(){
 raf=0;
 if(!active()||!model)return;
 const {element:el,screen,preference,modal}=model;
 const r=el?.isConnected?el.getBoundingClientRect():null;
 const b=screen?.getBoundingClientRect();
 const visible=!!(r&&b&&r.width>0&&r.height>0&&r.bottom>b.top&&r.top<b.bottom&&!modal&&!document.hidden);
 const message=visible?{visible:true,id:el.id,rect:box(r),clip:box(b),viewport:document.documentElement.clientWidth,preference}:{visible:false};
 if(!visible){mark(el,false);if(el)ready.delete(el.id);}else mark(el,ready.get(el.id)===true);
 const key=JSON.stringify(message);
 if(key!==last){last=key;diagnostics.layouts++;call('nativeCoachLayout',message).then(ok=>{if(ok===false){nativeDisabled=true;mark(el,false);}}).catch(()=>{diagnostics.failures++;nativeDisabled=true;mark(el,false);});}
 if(performance.now()<trackUntil)raf=requestAnimationFrame(layout);
}
function queue(track=0){trackUntil=Math.max(trackUntil,performance.now()+track);if(!raf)raf=requestAnimationFrame(layout);}
function doRefresh(){
 if(!window.__forgeCrystalNative||document.hidden||model?.modal)return;
 lastRefresh=performance.now();diagnostics.refreshes++;
 call('nativeCrystalRefresh').catch(()=>{});
}
function refresh(){
 if(!window.__forgeCrystalNative)return;
 // A leading invalidation removes stale optics immediately; a trailing one
 // waits for the actual compositor to settle before requesting a new crop.
 if(performance.now()-lastRefresh>65)doRefresh();
 clearTimeout(refreshTrailing);refreshTrailing=setTimeout(doRefresh,100);
}
function sync(next){
 const old=model;model=next;
 const changed=route!==next.route||old?.element!==next.element||old?.modal!==next.modal;
 if(changed){if(old?.element!==next.element){mark(old?.element,false);if(next.element&&old?.element?.id!==next.element.id)ready.delete(next.element.id);}route=next.route;last='';refresh();clearTimeout(refreshTimer);refreshTimer=setTimeout(doRefresh,620);}
 if(active())queue(changed?620:0);
}
window.addEventListener('resize',()=>{queue(250);refresh();},{passive:true});
document.addEventListener('scroll',e=>{if(e.target===model?.screen||e.target===document){queue();refresh();}},{capture:true,passive:true});
document.addEventListener('visibilitychange',()=>{last='';queue(100);if(!document.hidden)refresh();});
window.addEventListener('pageshow',()=>{last='';queue(250);refresh();});
// Observe only changes in the region physically behind the dock; unrelated
// timer, coach and speech-bubble updates must not restart the optical surface.
const screen=document.getElementById('screen');
if(screen&&window.MutationObserver)new MutationObserver(records=>{
 const y=window.innerHeight-130;
 const changed=records.some(r=>{const el=r.target.nodeType===1?r.target:r.target.parentElement;if(!el||el===screen||el.closest('.af-coach-actor'))return false;const b=el.getBoundingClientRect();return b.bottom>y&&b.top<window.innerHeight;});
 if(changed)refresh();
 queue(0);
}).observe(screen,{childList:true,characterData:true,subtree:true});
window.AuraCrystalBridge={sync,diagnostics:()=>({...diagnostics,last:JSON.parse(last||'{}'),ready:[...ready]})};
})();
