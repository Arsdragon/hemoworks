(() => {
  'use strict';
  const $ = (s, root=document) => root.querySelector(s);
  const $$ = (s, root=document) => [...root.querySelectorAll(s)];
  const ru = document.documentElement.lang === 'ru';
  const tr = (r, e) => ru ? r : e;
  const files = Object.fromEntries($$('a[data-file]').map(a => [a.dataset.file, {file:a.download,link:a.href}]));
  const sizes = Object.fromEntries($$('a[data-size]').map(a=>[a.dataset.file,(Number(a.dataset.size)/1e6).toFixed(1)]));
  const media = $$('video,audio');
  for (const clip of media) clip.addEventListener('play',()=>{
    for (const other of media) if (other!==clip && !other.paused) other.pause();
  });
  // Jump directly from the first user gesture, including on mobile Safari.
  const reel=$('#sound-reel');
  const cueGroup=$('.sound-cues');
  if (reel && cueGroup) {
    const cues=$$('button[data-at]',cueGroup);
    const stops=$$('.sound-now');
    let pending=null;
    let selected=-1;
    const mark=(seconds)=>{
      const next=cues.reduce((n,button,i)=>seconds>=Number(button.dataset.at)?i:n,-1);
      if (next!==selected) {
        if (selected>=0) cues[selected].removeAttribute('aria-current');
        selected=next;
        if (next>=0) cues[next].setAttribute('aria-current','true');
      }
      const offset=Math.min(1,Math.max(0,seconds/30)).toFixed(4);
      for (const stop of stops) stop.setAttribute('offset',offset);
    };
    const seek=()=>{
      if (pending!==null && reel.readyState>0) {
        reel.currentTime=pending;
        pending=null;
      }
    };
    reel.addEventListener('loadedmetadata',seek);
    const sync=()=>mark(reel.ended ? -1 : pending ?? reel.currentTime);
    for (const event of ['timeupdate','seeking','play','ended']) reel.addEventListener(event,sync);
    const reset=()=>{pending=null;mark(-1);};
    reel.addEventListener('error',reset);
    for (const button of cues) button.addEventListener('click',()=>{
      pending=Number(button.dataset.at);
      mark(pending);
      seek();
      reel.play()?.catch(reset);
    });
    cueGroup.hidden=false;
  }
  const $primary = $('#primary');
  const platforms = {windows:'Windows',linux:'Linux',arm:'Linux ARM64',android:'Android'};
  function pickPlatform(){
    const platform = navigator.userAgentData?.platform || navigator.platform || '';
    const ua = navigator.userAgent;
    if (/android/i.test(platform+' '+ua)) return 'android';
    if (/Win/.test(platform) || /Windows/.test(ua)) return 'windows';
    if (/Linux/i.test(platform + ' ' + ua) && !/CrOS/.test(ua)){
      const machine = (navigator.platform || '') + ' ' + ua;
      if (/(aarch64|arm64)/i.test(machine)) return 'arm';
      if (/x86_64|amd64|x64/i.test(machine)) return 'linux';
      return 'choose-linux';
    }
    return 'other';
  }
  function recommend(k) {
    const choice = k==='choose-linux';
    if (choice) k='linux';
    let details;
    if (!platforms[k]) {
      $primary.href = '#downloads';
      delete $primary.dataset.file;
      $primary.removeAttribute('download');
      $('span',$primary).textContent = tr('Выбрать платформу','Choose platform');
      details = ['Windows','Android','Linux','Web'];
    } else {
      $primary.href = files[k].link;
      $primary.download = files[k].file;
      $primary.dataset.file = k;
      $('span',$primary).textContent = tr('Скачать для ','Download for ') + platforms[k];
      const size = (ru ? sizes[k].replace('.',',') : sizes[k]) + tr(' МБ',' MB');
      if (choice) {
        $primary.dataset.linux='true';
        $primary.setAttribute('aria-haspopup','dialog');
        details=['ZIP','x86-64','ARM64'];
      } else {
        details = k==='android' ? ['APK','Android 7.0+',size] : ['ZIP',k==='arm'?'ARM64':'x86-64',size];
      }
    }
    $('#primary-meta').replaceChildren(...details.map(t=>{const s=document.createElement('span');s.textContent=t;return s;}));
  }
  recommend(pickPlatform());
  const sky = $('#stars');
  let seed = 63847;
  const random = () => ((seed = (Math.imul(seed,1664525)+1013904223)>>>0) / 4294967296);
  for (let i=0;i<140;i++){
    const s = document.createElement('i');
    s.style.cssText='--x:'+random()*66+'%;--y:'+random()*100+'%;--size:'+(random()**3*1.6+.65)+'px;--op:'+(random()*.46+.1)+';--delay:'+-random()*9+'s';
    sky.appendChild(s);
  }
  const nav = $('#navigation'), toggle = $('.nav-toggle'), language=$('.language');
  function menu(open=false) {
    nav.classList.toggle('open',open);
    toggle.setAttribute('aria-expanded',String(open));
  }
  toggle.addEventListener('click',() => menu(!nav.classList.contains('open')));
  document.addEventListener('click', e=>{
    if (!e.target.closest('.nav-toggle')) menu();
    if (!language.contains(e.target)) language.open=false;
  });
  document.addEventListener('keydown',e=>{
    if (e.key!=='Escape') return;
    if(language.open){language.open=false;$('summary',language).focus()}
    if(nav.classList.contains('open')){menu();toggle.focus()}
  });
  document.addEventListener('focusin',e=>{
    if (!language.contains(e.target)) language.open=false;
    if (!e.target.closest('header')) menu();
  });
})();

(() => {
  'use strict';
  const $ = (s,root=document)=>root.querySelector(s);
  const $$ = (s,root=document)=>[...root.querySelectorAll(s)];
  const ru = document.documentElement.lang === 'ru';
  const tr=(r,e)=>ru?r:e;
  const linux=$('#linux'), checks=$('#checks'), lightbox=$('#viewer'), popup=$('.notice');
  function open(dialog) {
    popup.hidden=true;
    dialog.showModal();
    dialog.scrollTop=0;
  }
  $$('[data-linux]').forEach(trigger=>trigger.addEventListener('click',e=>{
    if(e.ctrlKey||e.altKey||e.shiftKey||e.metaKey) return;
    e.preventDefault();
    open(linux);
  }));
  $('[data-check]').addEventListener('click', e=>{
    if (e.ctrlKey || e.altKey || e.shiftKey || e.metaKey) return;
    e.preventDefault();open(checks);
  });
  $$('dialog').forEach(dialog=>{
    let backdrop=false;
    dialog.addEventListener('pointerdown', e=>{backdrop=e.target===dialog;});
    dialog.addEventListener('click', e=>{
      if ((backdrop && e.target===dialog) || e.target.closest('[data-dismiss]')) dialog.close();
      backdrop=false;
    });
  });
  const cards=$$('.thumb'), caption=$('#shot-name'), text=$('#shot-info'), shot=$('#current-shot'), expanded=$('#full-shot');
  let slide=0;
  function show(i) {
    slide=(i+cards.length)%cards.length;
    cards.forEach((b,j)=>b.setAttribute('aria-pressed',String(slide===j)));
    const thumb=cards[slide], src=$('img',thumb).src, title=thumb.dataset.title;
    caption.textContent=title;
    text.textContent=thumb.dataset.about;
    shot.src=src;shot.alt=title;
    if(lightbox.open) {
      expanded.src=src;expanded.alt=title;
      $('#viewer-title').textContent=title;
      $('#viewer-index').textContent=(slide+1)+' / '+cards.length;
    }
  }
  cards.forEach((b,i)=>b.addEventListener('click',()=>show(i)));
  $$('[data-step]').forEach(b=>b.addEventListener('click',()=>show(slide+Number(b.dataset.step))));
  $('.bigshot').addEventListener('click',()=>{open(lightbox);show(slide);});
  document.addEventListener('keydown',e=>{
    if (e.key==='Escape' && !document.querySelector('dialog[open]')) popup.hidden=true;
    if (!lightbox.open && !e.target.closest('.deck'))return;
    if (e.key==='ArrowLeft'||e.key==='ArrowRight'){
      e.preventDefault();
      show(slide+(e.key==='ArrowLeft'?-1:1));
      if (e.target.closest('.thumbs')) cards[slide].focus({preventScroll:true});
    }
  });
  [$('.bigshot'), expanded].forEach(node=>{
    let start;
    node.addEventListener('touchstart', e=>{
      start=e.touches.length===1?e.touches[0]:null;
    },{passive:true});
    node.addEventListener('touchcancel',()=>{start=null;},{passive:true});
    node.addEventListener('touchend', e=>{
      if (!start || !e.changedTouches.length || e.touches.length || window.visualViewport?.scale>1){start=null;return;}
      const dx=e.changedTouches[0].clientX-start.clientX,dy=e.changedTouches[0].clientY-start.clientY;
      if(Math.abs(dx)>52 && Math.abs(dx)>2*Math.abs(dy)){
        if(e.cancelable)e.preventDefault();
        show(slide+(dx<0?1:-1));
      }
      start=null;
    },{passive:false});
  });
  let timer=0;
  const noticeLink=$('#notice-link');
  function notice(anchor) {
    clearTimeout(timer);
    if(linux.open)linux.close();
    const key=anchor.dataset.file==='arm'?'linux':anchor.dataset.file;
    $('#notice-file').textContent=anchor.download;
    noticeLink.hidden=!['source','linux','android','windows','web'].includes(key);
    if (key==='source') {
      noticeLink.href=document.querySelector('a.guide').href;
      noticeLink.textContent=tr('Как собрать','Build guide');
      noticeLink.target='_blank';noticeLink.rel='noopener';
      delete noticeLink.dataset.install;
    } else {
      noticeLink.removeAttribute('target');
      noticeLink.href='#install-'+key;
      noticeLink.dataset.install=key;
      noticeLink.textContent=tr('Как установить','How to install');
    }
    popup.hidden=false;
    timer=setTimeout(()=>{if(!popup.matches(':hover,:focus-within'))popup.hidden=true;},9000);
  }
  $('.notice button').addEventListener('click',()=>{popup.hidden=true;});
  $$('[data-file]').filter(a=>!a.hasAttribute('data-linux')).forEach(a=>{
    a.addEventListener('click',e=>{
      if(!e.defaultPrevented&&!e.ctrlKey&&!e.shiftKey&&!e.metaKey&&!e.altKey)notice(a);
    });
  });
  function reveal(hash){
    if(!/^#install-(android|linux|windows|web|save)$/.test(hash))return;
    const panel=$(hash);panel.open=true;
    requestAnimationFrame(()=>panel.scrollIntoView({block:'start'}));
  }
  document.addEventListener('click',e=>{
    const a=e.target.closest('[data-install]');
    if (!a||!a.dataset.install) return;
    if(linux.open)linux.close();
    popup.hidden=true;
    reveal(a.hash);
  });
  window.addEventListener('hashchange',()=>reveal(location.hash));
  reveal(location.hash);

  const hashes=Object.fromEntries($$('.hashes li').map(li=>[$('code',li).textContent,$('strong',li).textContent]));
  const pick=$('#choose-file'), upload=$('#local-file'), result=$('#result');
  function report(txt,kind) {
    result.textContent=txt;
    result.dataset.kind=kind||'';
  }
  const sizes=new Set($$('.hashes li').map(li=>Number(li.dataset.bytes)));
  if(!globalThis.hashwasm?.createSHA256){
    pick.hidden=true;
    report(tr('Проверка здесь недоступна. Сравните SHA-256 вручную со списком ниже.', 'Automatic checks are unavailable here. Compare SHA-256 manually using the list below.'));
  }
  pick.addEventListener('click',()=>upload.click());
  upload.addEventListener('change',async()=>{
    const file=upload.files[0];
    if (!file) return;
    upload.value='';
    if (!sizes.has(file.size)){
      report(tr('Такого размера нет в списке файлов этой версии.','No file in this release has that size.'),'bad');
      return;
    }
    pick.disabled=true;
    report(tr('Вычисляем SHA-256…','Calculating SHA-256…'));
    try{
      // Hash one small local slice at a time, even for the original PNG collection.
      const sha=await hashwasm.createSHA256();
      const step=2*1024*1024;
      sha.init();
      let previous=-1;
      for(let i=0;i<file.size;i+=step) {
        sha.update(new Uint8Array(await file.slice(i,i+step).arrayBuffer()));
        const pct=Math.floor(Math.min(file.size,i+step)/file.size*100);
        if(pct!==previous)report(tr('Проверка файла','Checking file')+' · '+pct+'%');
        previous=pct;
      }
      const hex=sha.digest('hex');
      if(Object.hasOwn(hashes,hex)){
        report(tr('Файл совпадает с оригиналом. ','Matches the original. ')+hashes[hex],'good');
      }else{
        report(tr('Сумма не совпала. Проверьте версию или скачайте файл заново.','No matching checksum. Check the version or download the file again.'),'bad');
      }
    }catch{
      report(tr('Не удалось прочитать файл. Попробуйте сверить сумму вручную.','Could not read the file. Try comparing the checksum manually.'),'bad');
    }finally{pick.disabled=false;}
  });
  $$('[data-copy]').forEach(b=>b.addEventListener('click',async()=>{
    const info=$('#copied');
    try {
      await navigator.clipboard.writeText(b.dataset.copy);
      $('use',b).setAttribute('href','#i-ok');
      b.setAttribute('aria-label',tr('Скопировано','Copied'));
      info.textContent=tr('Сумма скопирована.','Checksum copied.');
      setTimeout(()=>{
        $('use',b).setAttribute('href','#i-copy');
        b.setAttribute('aria-label',tr('Копировать SHA-256 для ','Copy SHA-256 for ')+hashes[b.dataset.copy]);
        info.textContent='';
      },2200);
    }catch{
      const selection=window.getSelection();
      const range=document.createRange();
      range.selectNodeContents($('code',b.closest('li')));
      selection.removeAllRanges();
      selection.addRange(range);
      info.textContent=tr('Текст выделен. Скопируйте его вручную.','Text selected. Copy it manually.');
    }
  }));
})();
