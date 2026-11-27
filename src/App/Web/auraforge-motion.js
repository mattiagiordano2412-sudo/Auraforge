/* Global animation controller. The app retains ownership of state and rendering. */
(() => {
  'use strict';
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  const motion = () => !reduced.matches && !document.hidden;
  const settle = 'cubic-bezier(.2,.72,.25,1)';
  const animations = new WeakMap();
  const spring = window.popmotion?.spring?.({
    from: 0, to: 1, stiffness: 300, damping: 22, mass: 1
  });
  const curve = Array.from({length: 25}, (_, index) => {
    if (index === 24) return 1;
    const offset = index / 24;
    return spring?.next(offset * 340).value ?? (1 - (1 - offset) ** 3);
  });
  const springFrames = frame => curve.map((value, index) => ({...frame(value), offset: index / 24}));

  function play(element, frames, duration = 240, delay = 0, easing = settle, channel = 'default') {
    if (!element?.animate || !motion()) return null;
    let running = animations.get(element);
    if (!running) {
      running = new Map();
      animations.set(element, running);
    }
    running.get(channel)?.cancel();
    const animation = element.animate(frames, {duration, delay, easing, fill: 'backwards'});
    running.set(channel, animation);
    const remove = () => {
      if (running.get(channel) === animation) running.delete(channel);
    };
    animation.onfinish = remove;
    animation.oncancel = remove;
    return animation;
  }

  const tiles = '.soft-stat,.soft-mission,.cardbtn,.mission-item,.gym-workout-entry,.school-task,.card,.tile,.life-row,.chat,.bf-section,[data-bf-node],.life-notes';
  const stats = '.ringval .number,.soft-stat .value,.soft-stat strong,.life-stat b,.life-xp,.aura-value,.stat-value,.macro .number,.food-macros .number,[data-af-number]';
  const bars = '.bar>i,.aura-bar>span,.barfill';
  const rings = '.ring svg > path[fill]';
  const graphs = '.chart path[fill="none"],.chart polyline';
  const speech = '.speech-text,.home-bubble';
  const shared = '[data-af-shared]';
  const slots = [stats,bars,rings,graphs,speech,shared,tiles];
  const numberPattern = /^([+−-]?\d+(?:[.\u00a0\u202f]\d{3})*(?:,\d+)?)(\s*(?:\/\s*[\d.,\s]+)?\s*(?:kcal|km|g|min|XP|Aura|passi|gg|%)?(?:\s*·.*)?)$/i;
  const locale = new Map();
  const visible = box => box.width && box.height && box.bottom > 0 && box.top < innerHeight;

  function entries(root, selector, kind) {
    const counts = new Map();
    return Array.from(root.querySelectorAll(selector)).map(element => {
      const rect = element.getBoundingClientRect();
      if (!visible(rect)) return null;
      const host = element.closest('[data-a],[data-af-stats]');
      const siblingLabel = element.closest('.life-stat')?.firstElementChild?.textContent;
      const key = element.dataset.afShared || element.dataset.afNumber || element.id ||
        [element.classList.value, host?.dataset.a, host?.dataset.id, host?.dataset.idx, siblingLabel].join('|');
      const ordinal = counts.get(key) || 0;
      counts.set(key, ordinal + 1);
      let value = '';
      if (kind === 0 || kind === 4) value = element.textContent.trim();
      if (kind === 1) value = element.parentElement.clientWidth ? rect.width / element.parentElement.clientWidth * 100 : 0;
      if (kind === 2) value = getComputedStyle(element).fill;
      if (kind === 3) value = element.getAttribute('d') ?? element.getAttribute('points');
      if (kind === 6 && element.matches('.chat,[data-bf-node],.life-notes')) value = element.textContent.trim().slice(0,250);
      else if (kind === 6 && host !== element) value = element.querySelector('h2,h3,b')?.textContent.trim() || '';
      return {element, rect, key: key + '|' + ordinal + '|' + (kind === 6 ? value : ''), value};
    }).filter(Boolean);
  }

  function before(root) {
    return motion() ? slots.map((selector, index) => new Map(entries(root, selector, index).map(entry => [entry.key, entry]))) : null;
  }

  const counters = new Map();
  let counterFrame = 0;
  function tickCounters(time) {
    counterFrame = 0;
    for (const [element, entry] of counters) {
      if (!element.isConnected || !motion()) {
        if (element.isConnected) element.textContent = entry.end;
        counters.delete(element);
        continue;
      }
      const elapsed = Math.min(1, (time - entry.started) / 330);
      element.textContent = elapsed === 1 ? entry.end : entry.format.format(
        entry.from + (entry.to - entry.from) * (1 - (1 - elapsed) ** 3)
      ) + entry.suffix;
      if (elapsed === 1) counters.delete(element);
    }
    if (counters.size) counterFrame = requestAnimationFrame(tickCounters);
  }

  function counter(element, start, end) {
    if (element.childElementCount || start === end) return;
    const a = String(start).match(numberPattern);
    const b = end.match(numberPattern);
    if (!a || !b || a[2] !== b[2]) return;
    const number = value => Number(value.replace(/[.\u00a0\u202f]/g, '').replace('−','-').replace(',','.'));
    const decimals = b[1].split(',')[1]?.length || 0;
    const localeKey = decimals + ':' + b[1].includes('.');
    if (!locale.has(localeKey)) locale.set(localeKey, new Intl.NumberFormat('it-IT', {
      minimumFractionDigits: decimals, maximumFractionDigits: decimals, useGrouping: b[1].includes('.')
    }));
    const from = number(a[1]), to = number(b[1]);
    if (!Number.isFinite(from) || !Number.isFinite(to) || from === to) return;
    element.textContent = start;
    counters.set(element,{from,to,end,format:locale.get(localeKey),suffix:b[2],started:performance.now()});
    if (!counterFrame) counterFrame = requestAnimationFrame(tickCounters);
  }

  function flip(element, previous, current, shared = false) {
    const x = previous.left - current.left, y = previous.top - current.top;
    if (Math.abs(x) + Math.abs(y) < 1) return;
    const sx = shared ? previous.width / current.width : 1;
    const sy = shared ? previous.height / current.height : 1;
    play(element,[{translate:x+'px '+y+'px',scale:sx+' '+sy,transformOrigin:'top left'},
      {translate:'0px 0px',scale:'1 1',transformOrigin:'top left'}],250);
  }

  function after(root, previous, changed, direction = 0) {
    if (!motion()) return;
    slots.forEach((selector, index) => {
      const found = entries(root,selector,index);
      if (index === 6 && changed) {
        const cards = [];
        for (const {element} of found) {
          if (cards.some(card => card.contains(element)) || element.closest(shared)) continue;
          play(element,[{opacity:.72,translate:(direction * 4)+'px 7px'},{opacity:1,translate:'0px 0px'}],
            255,Math.min(cards.length,7)*19);
          cards.push(element);
          if (cards.length === 10) break;
        }
        return;
      }
      for (const entry of found) {
        const old = previous?.[index].get(entry.key);
        if (!old && index === 6 && !changed && entry.element.matches('.chat:not(.user),[data-bf-node],.life-notes')) {
          play(entry.element,[{opacity:0,translate:'0px 5px'},{opacity:1,translate:'0px 0px'}],
            245,Math.min(found.indexOf(entry),7)*16);
        }
        if (!old && index !== 3) continue;
        const {element, value, rect} = entry;
        if (index === 0 && !changed) counter(element,old.value,value);
        if (index === 1 && !changed && Math.abs(old.value - value) > .5) {
          if (value > 0) play(element,[{scale:old.value / value+' 1',transformOrigin:'left center'},
            {scale:'1 1',transformOrigin:'left center'}],340);
          else play(element,[{width:old.value+'%'},{width:'0%'}],280);
        }
        if (index === 2 && !changed && old.value !== value) play(element,
          [{fill:old.value},{fill:value}],240,rect.left % 7 * 5);
        if (index === 3 && (changed || old?.value !== value) && typeof element.getTotalLength === 'function') {
          const len = element.getTotalLength();
          if (len > 0) play(element,[{strokeDasharray:String(len),strokeDashoffset:len},
            {strokeDasharray:String(len),strokeDashoffset:0}],420);
        }
        if (index === 4 && old.value !== value) bubble(element);
        if (index === 5 && changed && old.element !== element) flip(element,old.rect,rect,true);
        if (index === 6 && !changed) flip(element,old.rect,rect);
      }
    });
  }

  function bubble(element) {
    play(element,[{opacity:.2,translate:'0px 3px'},{opacity:1,translate:'0px 0px'}],210);
  }

  const ghostSelector = '.af-modal-ghost';
  function modalOut(root) {
    const overlay = root.querySelector('.overlay');
    if (!motion() || !overlay || !root.parentElement) return;
    const ghost = overlay.cloneNode(true);
    ghost.querySelector('.af-live-background')?.remove();
    ghost.classList.add('af-modal-ghost');
    ghost.setAttribute('aria-hidden','true');
    ghost.inert = true;
    ghost.querySelectorAll('[id]').forEach(el => el.removeAttribute('id'));
    const original = overlay.querySelector('.sheet'), copy = ghost.querySelector('.sheet');
    const start = original?.getBoundingClientRect().top - (original?.offsetTop ?? 0) -
      overlay.getBoundingClientRect().top;
    root.parentElement.querySelectorAll(ghostSelector).forEach(el => el.remove());
    root.parentElement.append(ghost);
    if (copy) play(copy,[{translate:'0px '+Math.max(0,start || 0)+'px'},{translate:'0px 38px'}],175);
    const animation = play(ghost,[{opacity:1},{opacity:0}],175);
    if (animation) animation.finished.then(() => ghost.remove(),() => ghost.remove());
    else ghost.remove();
  }

  function modalIn(root, replacing = false) {
    const overlay = root.querySelector('.overlay');
    const panel = overlay?.querySelector('.sheet');
    if (!panel) return;
    if (!replacing) {
      const blur = glassOn() ? [{opacity:0,backdropFilter:'blur(0px)'},{opacity:1,backdropFilter:'blur(4px)'}] :
        [{opacity:0},{opacity:1}];
      play(overlay,blur,195);
    }
    play(panel,springFrames(t => ({
      translate:'0px '+((1-t)*(replacing?14:35))+'px',
      opacity:Math.min(1,.76+t)
    })),340,0,'linear');
  }

  let tabRect = null;
  let tabId = '';
  function nav(root, reset = false) {
    const nav = root.querySelector('.nav'), selected = nav?.querySelector('button.active');
    if (!selected) { tabRect = null; tabId = ''; return; }
    const id = selected.dataset.id, base = nav.getBoundingClientRect();
    const rect = selected.getBoundingClientRect();
    const current = {x:rect.left-base.left,y:rect.top-base.top,w:rect.width,h:rect.height};
    const old = tabRect;
    let lens = nav.querySelector('.af-nav-lens');
    if (!lens) {
      lens = document.createElement('span');
      lens.className = 'af-nav-lens';
      lens.setAttribute('aria-hidden','true');
      nav.prepend(lens);
    }
    Object.assign(lens.style,{left:current.x+'px',top:current.y+'px',width:current.w+'px',height:current.h+'px'});
    if (!reset && old && id !== tabId) {
      play(lens,springFrames(t => ({
        translate:((old.x-current.x)*(1-t))+'px '+((old.y-current.y)*(1-t))+'px',
        scale:(1+Math.sin(t*Math.PI)*.13)+' 1',
        opacity:Math.max(0,1-t)
      })),340,0,'linear');
      play(selected.firstElementChild,springFrames(t => ({scale:String(1+Math.sin(t*Math.PI)*.11)})),
        285,0,'linear');
    }
    tabRect = current;
    tabId = id;
  }

  const control = 'button,[role=switch],[data-a].soft-stat,[data-a].cardbtn,[data-a].life-row';
  function bind(root, close) {
    let pressed = null, drag = null;
    function release(event, cancelled = false) {
      if (pressed && (!event || pressed.id === event.pointerId)) {
        const {element} = pressed;
        const scale = Number(getComputedStyle(element).scale.split(' ')[0]);
        element.style.removeProperty('--af-glint-x');element.style.removeProperty('--af-glint-y');
        element.classList.remove('af-pressed');
        pressed = null;
        if (!cancelled) play(element,springFrames(t => ({
          scale:String((Number.isFinite(scale) ? scale : .975)*(1-t)+t)
        })),300,0,'linear','press');
      }
      if (drag && (!event || drag.id === event.pointerId)) {
        const {panel, offset} = drag;
        drag = null;
        if (!panel.isConnected) return;
        if (!cancelled && offset > Math.min(125,panel.offsetHeight*.24)) {
          close();
          panel.style.removeProperty('translate');
        } else {
          panel.style.removeProperty('translate');
          play(panel,springFrames(t => ({translate:'0px '+(offset*(1-t))+'px'})),330,0,'linear');
        }
      }
    }
    root.addEventListener('pointerdown', event => {
      if (!motion() || !event.isPrimary || event.button !== 0) return;
      const handle = event.target.closest('.sheet-top > .handle');
      if (handle) {
        const panel = handle.closest('.sheet');
        animations.get(panel)?.get('default')?.cancel();
        drag = {panel,id:event.pointerId,start:event.clientY,offset:0};
        handle.setPointerCapture?.(event.pointerId);
        return;
      }
      const element = event.target.closest(control);
      if (!element || element.disabled || element.getAttribute('aria-disabled') === 'true' ||
          element.closest('.drag-mascot,.soft-mascot')) return;
      release(null,true);
      animations.get(element)?.get('press')?.cancel();
      pressed = {element,id:event.pointerId};
      element.classList.add('af-pressed');
      if(glassOn()&&element.hasAttribute('data-af-surface')){const r=element.getBoundingClientRect();element.style.setProperty('--af-glint-x',Math.round(100*(event.clientX-r.left)/Math.max(1,r.width))+'%');element.style.setProperty('--af-glint-y',Math.round(100*(event.clientY-r.top)/Math.max(1,r.height))+'%');}
    },{passive:true});
    window.addEventListener('pointermove', event => {
      if (!drag || drag.id !== event.pointerId || !drag.panel.isConnected) return;
      drag.offset = Math.max(0,event.clientY-drag.start);
      drag.panel.style.translate = '0px '+drag.offset+'px';
    },{passive:true});
    window.addEventListener('pointerup',release,{passive:true});
    for (const event of ['pointercancel','lostpointercapture']) window.addEventListener(event,e => release(e,true),{passive:true});
    window.addEventListener('blur',() => release(null,true));
    document.addEventListener('visibilitychange',() => {
      if (document.hidden) {
        release(null,true);
        for (const [element, entry] of counters) element.textContent = entry.end;
        counters.clear();
        if (counterFrame) cancelAnimationFrame(counterFrame);
        counterFrame = 0;
      }
    });
  }

  function glassBackdrop(root=document) {
    document.querySelectorAll('.af-live-background,.af-dock-scene,.af-dock-backdrop').forEach(el=>el.remove());
  }

  const transparent = matchMedia('(prefers-reduced-transparency: reduce)');
  // One material for all functional surfaces, not only the navigation bar.
  const surfaceSelector = [
    '.soft-stat','.soft-mission','.soft-main','.card','.cardbtn','.life-row','.life-hero','.life-mini-hero',
    '.life-stat','.life-tile','.mission-item','.gym-workout-entry','.gym-setup','.gym-hero','.aura-head',
    '.trainer-hero','.overlay .sheet','.nav','.switches','.iconbtn','.btn','.camera','.tile','.quick',
    '.macro>div','.food-macros>div','.gym-choice','.gym-day','.gym-calendar button','.school-cal-day',
    '.school-day','.field','.select','.ob-input','.life-card','.coach-status','.shop-card','.empty',
    '.info-grid>div','.macro-chip','.switches button.active','.forge-metric','.home-stat','.permission-row',
    '.meal-portions','.ex-summary>div','.ex-more','.gps-result','.professional-draft','.weekly-facts',
    '.school-photo','.school-flash','.school-map-root','.school-map-branch>b','.school-map-leaves span',
    '.bf-node','.bf-root','.bf-compare-col','.bf-edge','.life-week>div','.life-dial-inner',
    '.stat-glyph','.life-glyph','.macro-glyph','.life-flat-icon','.life-big-icon','.soft-arrow',
    '.missionicon','.permission-icon','.camera .symbol','.exicon','.home-bubble','.trainer-hero .speech',
    '.photobox','.review-map-scroll','.qa-device','.aura-pip'
  ].join(',');
  const primarySelector = '.stat-glyph,.life-glyph,.macro-glyph,.life-flat-icon,.soft-arrow,.iconbtn,.quick,.soft-stat,.soft-mission,.soft-main,.card,.cardbtn,.life-row,.life-hero,.life-mini-hero,.life-stat,.life-tile,.gym-workout-entry,.gym-setup,.gym-hero,.trainer-hero,.camera,.btn,.food-macros>div,.coach-status';
  let wantedGlass = false;
  const glassOn = () => wantedGlass && !transparent.matches;
  const tracked = new Set(), geometry = new WeakMap(), rimCache = new Map();
  const rgba = /rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*(?:,\s*([\d.]+)\s*)?\)/g;
  const parseColor = value => {
    const m = value.match(/rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)(?:\s*,\s*([\d.]+))?/);
    return m ? [Number(m[1]),Number(m[2]),Number(m[3]),Number(m[4]??1)] : [37,33,39,1];
  };
  const quantize = n => Math.round(n*2)/2;
  function corners(el,style,w,h) {
    return ['borderTopLeftRadius','borderTopRightRadius','borderBottomRightRadius','borderBottomLeftRadius'].map(key=>{
      const raw=style[key]||'0',n=parseFloat(raw)||0;
      return quantize(Math.max(0,Math.min(w/2,h/2,raw.includes('%')?Math.min(w,h)*n/100:n)));
    });
  }
  function pathFor(w,h,r,inset) {
    const x=inset,y=inset,R=w-inset,B=h-inset;
    const [a,b,c,d]=r.map(v=>Math.max(0,v-inset));
    return 'M'+(x+a)+' '+y+' H'+(R-b)+' Q'+R+' '+y+' '+R+' '+(y+b)+' V'+(B-c)+' Q'+R+' '+B+' '+(R-c)+' '+B+' H'+(x+d)+' Q'+x+' '+B+' '+x+' '+(B-d)+' V'+(y+a)+' Q'+x+' '+y+' '+(x+a)+' '+y+' Z';
  }
  // Analytic, size-specific optical rim. The centre is transparent; four narrow
  // concentric bands approximate the curved meniscus, inner shadow and caustic.
  // It is an SVG paint layer, not a screenshot or copy of the underlying page.
  function waterRim(w,h,r,kind) {
    w=Math.max(12,Math.round(w));h=Math.max(12,Math.round(h));
    const key=[w,h,...r,kind].join('/');
    if(rimCache.has(key)) return rimCache.get(key);
    const small=Math.min(w,h)<45,light=kind==='light';
    const depth=Math.max(2.5,Math.min(9,Math.min(w,h)*.135));
    const factor=light?.60:small?.91:1;
    const stops=(values)=>values.map(([at,color,a])=>'<stop offset="'+at+'" stop-color="'+color+'" stop-opacity="'+(a*factor).toFixed(3)+'"/>').join('');
    const gradient=(id,values,x1='0%',y1='0%',x2='95%',y2='100%')=>'<linearGradient gradientUnits="userSpaceOnUse" id="'+id+'" x1="'+x1+'" y1="'+y1+'" x2="'+x2+'" y2="'+y2+'">'+stops(values)+'</linearGradient>';
    const radial=(id,cx,cy,opacity)=>'<radialGradient id="'+id+'" cx="'+cx+'" cy="'+cy+'" r="48%">'+stops([[0,'#ffffff',opacity],[.28,'#ffffff',opacity*.38],[.72,'#ffffff',0]])+'</radialGradient>';
    const edge=gradient('edge',[[0,'#fff',.76],[.10,'#fff',.52],[.28,'#fff',.14],[.46,'#000',.12],[.61,'#000',.30],[.78,'#fff',.13],[.92,'#fff',.53],[1,'#fff',.66]]);
    const wall=gradient('wall',[[0,'#fff',.35],[.18,'#fff',.16],[.43,'#000',.16],[.63,'#000',.34],[.85,'#fff',.18],[1,'#fff',.38]]);
    const inner=gradient('inner',[[0,'#000',.36],[.24,'#000',.20],[.51,'#fff',.035],[.78,'#fff',.11],[1,'#fff',.19]]);
    const lip=gradient('lip',[[0,'#fff',.16],[.2,'#fff',.045],[.6,'#000',.08],[.87,'#fff',.03],[1,'#fff',.13]],'15%','0%','88%','100%');
    const stroke=(id,inset,width)=>'<path d="'+pathFor(w,h,r,inset)+'" fill="none" stroke="url(#'+id+')" stroke-width="'+width+'" stroke-linejoin="round"/>';
    const svg='<svg xmlns="http://www.w3.org/2000/svg" width="'+w+'" height="'+h+'" viewBox="0 0 '+w+' '+h+'"><defs>'+edge+wall+inner+lip+radial('glintA','18%','0%',.55)+radial('glintB','83%','100%',.40)+'</defs>'+
      stroke('wall',depth*.46,depth*.86)+stroke('inner',depth*.94,2.1)+stroke('lip',depth*1.20,1.4)+
      stroke('edge',.8,1.05)+stroke('glintA',1.30,2.15)+stroke('glintB',1.45,1.8)+'</svg>';
    const url='url("data:image/svg+xml,'+encodeURIComponent(svg)+'")';
    if(rimCache.size>=180)rimCache.delete(rimCache.keys().next().value);
    rimCache.set(key,url);return url;
  }
  function paintRim(el,style=null) {
    if(!el.isConnected||!glassOn())return;
    const w=el.offsetWidth,h=el.offsetHeight;
    if(w<12||h<12)return;
    const r=corners(el,style||getComputedStyle(el),w,h),kind=el.dataset.afSurface||'neutral';
    const key=[w,h,...r,kind].join('/');
    if(geometry.get(el)===key)return;
    el.style.setProperty('--af-water-rim',waterRim(w,h,r,kind));
    geometry.set(el,key);
  }
  const observer=typeof ResizeObserver==='function'?new ResizeObserver(entries=>{
    for(const entry of entries)paintRim(entry.target);
  }):null;
  function clearSurface(el) {
    observer?.unobserve(el);tracked.delete(el);geometry.delete(el);
    el.removeAttribute('data-af-surface');
    for(const name of ['--af-tint','--af-material-art','--af-water-rim'])el.style.removeProperty(name);
  }
  function surfaces(scope) {
    if(!glassOn()||!scope)return;
    for(const el of tracked)if(!el.isConnected){observer?.unobserve(el);tracked.delete(el);geometry.delete(el);}
    const additions=[];
    for(const el of scope.querySelectorAll(surfaceSelector)){
      if(el.hasAttribute('data-af-surface'))continue;
      const style=getComputedStyle(el),image=style.backgroundImage;
      // Preserve meaningful photographic artwork and gradient geometry.
      if(image!=='none'&&(image.includes('url(')||!image.includes('gradient(')))continue;
      const [red,green,blue,originalAlpha]=parseColor(style.backgroundColor);
      const colorful=Math.max(red,green,blue)-Math.min(red,green,blue)>45;
      const light=Math.min(red,green,blue)>175;
      const input=el.matches('.field,.select,.ob-input,.sheet');
      const kind=light?'light':colorful?'accent':'neutral';
      const alpha=light?.86:input?.53:colorful?.68:.18;
      const tint=(r,g,b,a)=>'rgba('+[r,g,b,(alpha*Number(a??1)).toFixed(3)].join(',')+')';
      let color=style.backgroundColor.replace(rgba,(_,r,g,b,a)=>tint(r,g,b,a));
      const art=image.replace(rgba,(_,r,g,b,a)=>tint(r,g,b,a));
      if(originalAlpha===0&&image==='none'){
        if(!el.matches(primarySelector))continue;
        color='rgba(37,33,39,.19)';
      }
      additions.push([el,color,art,kind]);
    }
    for(const [el,color,art,kind] of additions){
      el.style.setProperty('--af-tint',color);
      el.style.setProperty('--af-material-art',art);
      el.setAttribute('data-af-surface',kind);
      tracked.add(el);
    }
    // Read final geometry only after writes have been batched.
    for(const [el] of additions){paintRim(el);observer?.observe(el);}
  }
  function audit(scope) {
    const items=Array.from(scope.querySelectorAll(primarySelector)).filter(el=>el.offsetWidth>=12&&el.offsetHeight>=12);
    let painted=0;
    for(const el of items){
      const style=getComputedStyle(el);
      if(el.hasAttribute('data-af-surface')&&style.backgroundImage.includes('data:image/svg+xml'))painted++;
    }
    return {total:items.length,painted};
  }
  function theme(enabled) {
    wantedGlass=enabled===true;
    const on=glassOn(),page=document.documentElement;
    if(!on){page.classList.remove('af-glass','af-svg-refraction');for(const el of [...tracked])clearSurface(el);}
    else{
      // Sample the original design, then apply the one global material.
      surfaces(document);
      page.classList.add('af-glass');
      const chromium=/(?:Chrome|Chromium)\//.test(navigator.userAgent)&&!/iPhone|iPad|iPod/.test(navigator.userAgent);
      page.classList.toggle('af-svg-refraction',chromium&&CSS.supports('backdrop-filter','url("#af-refraction")'));
    }
    glassBackdrop();
  }
  transparent.addEventListener('change',()=>theme(wantedGlass));

  function toast(root,reward = false) {
    const element = root.firstElementChild;
    play(element,springFrames(t => ({opacity:Math.min(1,t*2),translate:'0px '+(-8*(1-t))+'px',
      scale:String(reward ? .94+.06*t : 1)})),reward?340:225,0,'linear');
    if (!reward || !motion() || !element) return;
    const colors = ['var(--red)','currentColor'];
    for (let index=0; index<6; index++) {
      const particle = document.createElement('i');
      particle.className = 'af-particle';
      particle.setAttribute('aria-hidden','true');
      particle.style.backgroundColor = colors[index%2];
      element.append(particle);
      const x = 38*Math.cos(index*Math.PI/3), y = 18*Math.sin(index*Math.PI/3);
      const animation = play(particle,[{translate:'0px 0px',opacity:.75},
        {translate:x+'px '+y+'px',opacity:0}],350);
      if (animation) animation.finished.then(() => particle.remove(),() => particle.remove());
      else particle.remove();
    }
  }

  function measure(element) {
    if (!motion() || !element) return Promise.resolve(0);
    return new Promise(resolve => {
      let start, count = 0;
      const sample = time => {
        if (!motion() || !element.isConnected) { resolve(0); return; }
        if (start === undefined) start = time;
        if (time - start >= 420) { resolve(Math.round(count * 1000 / (time - start))); return; }
        count++;
        requestAnimationFrame(sample);
      };
      play(element,[{opacity:.75},{opacity:1}],420);
      requestAnimationFrame(sample);
    });
  }
  window.AuraMotion = {bind,before,after,nav,modalIn,modalOut,theme,surfaces,glassBackdrop,toast,bubble,measure,audit};
})();
