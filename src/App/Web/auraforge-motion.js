/* Global animation controller. The app retains ownership of state and rendering. */
(() => {
  'use strict';
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  const motion = () => !reduced.matches && !document.hidden;
  const settle = 'cubic-bezier(.2,.72,.25,1)';
  const animations = new WeakMap();
  // Critically damped for pages, underdamped for direct manipulation. The last sample is exact.
  const curve = Array.from({length: 49}, (_, index) => {
    const t = index / 48;
    return index === 48 ? 1 : 1 - Math.exp(-6.3*t)*(Math.cos(10*t)+.63*Math.sin(10*t));
  });
  const springFrames = frame => curve.map((value,index)=>({...frame(value),offset:index/48}));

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

  const tiles = '.life-tile,.af-rank-row,.gym-hero,.trainer-hero,.life-hero,.camera,.macro-chip,.permission-row,.school-row,.forge-metric,.soft-stat,.soft-mission,.cardbtn,.mission-item,.gym-workout-entry,.school-task,.card,.tile,.life-row,.chat,.bf-section,[data-bf-node],.life-notes';
  const stats = '.ringval .number,.soft-stat .value,.soft-stat strong,.life-stat b,.life-xp,.aura-value,.stat-value,.macro .number,.food-macros .number,[data-af-number]';
  const bars = '.bar>i,.aura-bar>span,.barfill,.afp-track>i,.af-rank-track>i';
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
      {translate:'0px 0px',scale:'1 1',transformOrigin:'top left'}],420);
  }

  function after(root, previous, changed, direction = 0) {
    if (!motion()) return;
    if(changed && root.id==='screen'){
      const header=root.querySelector('.head'),page=root.querySelector('.pad,.onboarding');
      if(header)play(header,[{opacity:.15,transform:`translate3d(${direction*30}px,-13px,0)`},{opacity:1,transform:'translate3d(0,0,0)'}],420,0,settle,'page');
      if(page)play(page,[{opacity:.18,transform:`translate3d(${direction*52}px,18px,0) scale(.975)`},{opacity:1,transform:'translate3d(0,0,0) scale(1)'}],540,0,'cubic-bezier(.16,.85,.23,1)','page');
    }

    slots.forEach((selector, index) => {
      const found = entries(root,selector,index);
      if (index === 6 && changed) {
        const cards = [];
        for (const {element} of found) {
          if (cards.some(card => card.contains(element)) || element.closest(shared)) continue;
          play(element,[{opacity:.05,translate:(direction * 18)+'px 36px',scale:'.92'},{opacity:1,translate:'0px 0px',scale:'1'}],
            540,Math.min(cards.length,5)*55,'cubic-bezier(.16,.85,.23,1)','entry');
          cards.push(element);
          if (cards.length === 8) break;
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
    if (copy) play(copy,[{translate:'0px '+Math.max(0,start || 0)+'px'},{translate:'0px '+Math.min(420,copy.offsetHeight*.7)+'px'}],320);
    const animation = play(ghost,[{opacity:1},{opacity:0}],320);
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
      translate:'0px '+((1-t)*(replacing?64:Math.min(420,panel.offsetHeight*.72)))+'px',
      opacity:Math.max(0,Math.min(1,.22+t))
    })),560,0,'linear');
  }

  let tabRect = null, tabId = '', dragOrigin = null;
  function captureDockDrag(lens,nav){
    if(!lens||!nav)return;
    const r=lens.getBoundingClientRect(), n=nav.getBoundingClientRect();
    dragOrigin={x:r.left-n.left+(r.width-lens.offsetWidth)/2,y:lens.offsetTop,w:lens.offsetWidth,h:lens.offsetHeight,sx:r.width/Math.max(1,lens.offsetWidth),sy:r.height/Math.max(1,lens.offsetHeight)};
  }
  function nav(root, reset = false) {
    const nav = root.querySelector('.nav'), selected = nav?.querySelector('button.active');
    if (!selected) { tabRect = null; tabId = ''; dragOrigin=null; return; }
    const id=selected.dataset.id, base=nav.getBoundingClientRect(), rect=selected.getBoundingClientRect();
    const current={x:rect.left-base.left+3,y:rect.top-base.top+2,w:rect.width-6,h:rect.height-4};
    const old=dragOrigin||tabRect;
    const wasDragged=!!dragOrigin;dragOrigin=null;
    let lens=nav.querySelector('.af-nav-lens');
    if(!lens){lens=document.createElement('span');lens.className='af-nav-lens';lens.setAttribute('aria-hidden','true');nav.prepend(lens);}
    Object.assign(lens.style,{left:current.x+'px',top:current.y+'px',width:current.w+'px',height:current.h+'px'});
    if(!reset&&old&&(id!==tabId||wasDragged)){
      const dx=old.x-current.x, stretch=Math.min(.70,.20+Math.abs(dx)/240), maxX=base.width-current.w-2;
      const direction=Math.sign(-dx)||1;
      const frames=curve.map((value,i)=>{
        const t=i/(curve.length-1), speed=i?Math.abs(value-curve[i-1])*(curve.length-1):0;
        const addedStretch=stretch*Math.min(1,speed/3)*Math.sin(Math.PI*t);
        let sx=1+(old.sx?old.sx-1:0)*Math.pow(1-t,4)+addedStretch;
        let sy=1+(old.sy?old.sy-1:0)*Math.pow(1-t,4)-Math.min(.23,addedStretch*.34);
        let x=current.x+dx*(1-value),extra=Math.max(0,(sx-1)*current.w/2);
        x=Math.max(2+extra,Math.min(maxX-extra,x));
        if(i===curve.length-1){sx=1;sy=1;x=current.x;}
        const asym=Math.min(18,(sx-1)*32),lead=50+asym,tail=50-asym;
        return {offset:t,transform:`translate3d(${x-current.x}px,0,0) scale(${sx},${sy})`,borderRadius:direction>0?`${tail}% ${lead}% ${lead}% ${tail}% / 50%`:`${lead}% ${tail}% ${tail}% ${lead}% / 50%`};
      });
      play(lens,frames,560,0,'linear','dock');
      play(selected,[{transform:'translateY(0) scale(.90)'},{offset:.5,transform:'translateY(-5px) scale(1.12)'},{transform:'translateY(0) scale(1)'}],390,0,settle,'dock-icon');
    }
    tabRect=current;tabId=id;
  }

  const control = 'button,[role=switch],[data-a].soft-stat,[data-a].cardbtn,[data-a].life-row,[data-a].life-tile,[data-a].mission-item,[data-a].gym-workout-entry';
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
          scale:String((Number.isFinite(scale) ? scale : .90)*(1-t)+t)
        })),430,0,'linear','press');
      }
      if (drag && (!event || drag.id === event.pointerId)) {
        const {panel, offset, start, expanded} = drag;
        drag = null;
        if (!panel.isConnected) return;
        const distance = event ? event.clientY-start : offset;
        panel.style.removeProperty('translate');
        if (!cancelled && distance < -32) {
          panel.classList.add('afp-expanded');
        } else if (!cancelled && distance > 42 && expanded) {
          panel.classList.remove('afp-expanded');
        } else if (!cancelled && offset > Math.min(125,panel.offsetHeight*.24)) {
          close();
        } else if (!cancelled && Math.abs(distance)<8) {
          panel.classList.toggle('afp-expanded');
        } else {
          play(panel,springFrames(t => ({translate:'0px '+(offset*(1-t))+'px'})),330,0,'linear');
        }
        panel.querySelector('.handle')?.setAttribute('aria-expanded',String(panel.classList.contains('afp-expanded')));
      }
    }
    root.addEventListener('pointerdown', event => {
      if (!event.isPrimary || event.button !== 0) return;
      const handle = event.target.closest('.sheet-top > .handle');
      if (handle) {
        const panel = handle.closest('.sheet');
        animations.get(panel)?.get('default')?.cancel();
        drag = {panel,id:event.pointerId,start:event.clientY,offset:0,expanded:panel.classList.contains('afp-expanded')};
        handle.setPointerCapture?.(event.pointerId);
        return;
      }
      if (!motion()) return;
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
      drag.offset = Math.max(-24,event.clientY-drag.start);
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
    '.missionicon','.permission-icon','.camera .symbol','.exicon',
    '.photobox','.review-map-scroll','.qa-device','.aura-pip'
  ].join(',');
  const primarySelector = '.stat-glyph,.life-glyph,.macro-glyph,.life-flat-icon,.soft-arrow,.iconbtn,.quick,.soft-stat,.soft-mission,.soft-main,.card,.cardbtn,.life-row,.life-hero,.life-mini-hero,.life-stat,.life-tile,.gym-workout-entry,.gym-setup,.gym-hero,.trainer-hero,.camera,.btn,.food-macros>div,.coach-status';
  let wantedGlass = false;
  const glassOn = () => wantedGlass && !transparent.matches;
  const tracked = new Set();
  const glyphSelector = '.stat-glyph,.life-glyph,.macro-glyph,.life-flat-icon,.life-big-icon,.soft-arrow,.missionicon,.permission-icon,.camera .symbol,.exicon';
  const protectedSelector = '.home-bubble,.speech,.speech-text,.soft-mascot,.home-mascot,.trainer-mascot,.raster-icon';
  const rgba = /rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*(?:,\s*([\d.]+)\s*)?\)/g;
  const parseColor = value => {
    const m = value.match(/rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)(?:\s*,\s*([\d.]+))?/);
    return m ? [Number(m[1]),Number(m[2]),Number(m[3]),Number(m[4]??1)] : [37,33,39,1];
  };
  function clearSurface(el) {
    tracked.delete(el);
    el.removeAttribute('data-af-surface');
    for(const name of ['--af-tint','--af-material-art','--af-water-rim','--af-glint-x','--af-glint-y'])el.style.removeProperty(name);
  }
  function surfaces(scope) {
    if(!glassOn()||!scope)return;
    for(const el of tracked)if(!el.isConnected)tracked.delete(el);
    const additions=[];
    for(const el of scope.querySelectorAll(surfaceSelector)){
      if(el.closest(protectedSelector)) {if(el.hasAttribute('data-af-surface'))clearSurface(el);continue;}
      if(el.hasAttribute('data-af-surface'))continue;
      const style=getComputedStyle(el),image=style.backgroundImage;
      if(image!=='none'&&(image.includes('url(')||!image.includes('gradient(')))continue;
      const [red,green,blue,originalAlpha]=parseColor(style.backgroundColor);
      const colorful=Math.max(red,green,blue)-Math.min(red,green,blue)>45;
      const light=Math.min(red,green,blue)>175;
      const glyph=el.matches(glyphSelector);
      const input=el.matches('.field,.select,.ob-input,.sheet');
      const vivid=colorful && Math.max(red,green,blue)>180;
      const kind=glyph?'glyph':light?'light':vivid?'vivid':colorful?'accent':input?'input':'neutral';
      // Saturated functional colors stay saturated. Neutral materials transmit more.
      const alpha=glyph ? .98 : light ? .96 : input ? .76 : vivid ? .93 : colorful ? .83 : .49;
      const tint=(r,g,b,a)=>'rgba('+[r,g,b,(alpha*Number(a??1)).toFixed(3)].join(',')+')';
      let color=style.backgroundColor.replace(rgba,(_,r,g,b,a)=>tint(r,g,b,a));
      const art=image.replace(rgba,(_,r,g,b,a)=>tint(r,g,b,a));
      if(originalAlpha===0&&image==='none'){
        if(!el.matches(primarySelector)||glyph)continue;
        color='rgba(37,33,39,.43)';
      }
      additions.push([el,color,art,kind]);
    }
    for(const [el,color,art,kind] of additions){
      el.style.setProperty('--af-tint',color);
      el.style.setProperty('--af-material-art',art);
      el.setAttribute('data-af-surface',kind);
      tracked.add(el);
    }
  }
  function audit(scope) {
    const items=Array.from(scope.querySelectorAll(primarySelector)).filter(el=>{if(el.offsetWidth<12||el.offsetHeight<12||el.closest(protectedSelector))return false;if(el.matches(glyphSelector)&&!el.hasAttribute('data-af-surface')){const st=getComputedStyle(el);if(parseColor(st.backgroundColor)[3]===0&&st.backgroundImage==='none')return false;}return true;});
    let painted=0;
    for(const el of items){
      const style=getComputedStyle(el);
      if(el.hasAttribute('data-af-surface')&&style.backgroundImage.includes('radial-gradient'))painted++;
    }
    const bubbles=Array.from(scope.querySelectorAll('.home-bubble,.trainer-hero .speech'));
    const bubbleClean=bubbles.every(el=>{
      const cs=getComputedStyle(el);
      return !el.hasAttribute('data-af-surface')&&cs.backgroundImage==='none'&&cs.boxShadow==='none'&&parseColor(cs.backgroundColor)[3]===1;
    });
    return {total:items.length,painted,bubbleClean};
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
  window.AuraMotion = {bind,before,after,nav,captureDockDrag,modalIn,modalOut,theme,surfaces,glassBackdrop,toast,bubble,measure,audit};
})();
