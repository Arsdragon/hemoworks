(() => {
  'use strict';
  const lang = document.documentElement.lang;
  const tr = (ru, en) => lang === 'ru' ? ru : en;
  const part = 'chapter_' + lang;
  const el = id => document.getElementById(id);
  const grid = el('plates'), viewer = el('plate'), search = el('find'), select = el('chapter');
  const src = document.body.dataset.src;
  const total = plates.length;
  const pageSize = 12;
  const padded = n => String(n).padStart(3, '0');
  const norm = t => t.toLowerCase().replaceAll('ё','е').trim();
  const list = plates.map(p=>({...p, keys:norm([p.ru,p.en,p.chapter_ru,p.chapter_en].join(' '))}));
  let hits = list, page = 0, selected = 0;
  for (const name of new Set(list.map(x=>x[part]))) {
    const option = document.createElement('option');
    option.textContent = name;
    option.value = name;
    select.append(option);
  }

  function render(refocus = false) {
    const pages = Math.max(1,Math.ceil(hits.length/pageSize));
    page = Math.max(0, Math.min(page,pages-1));
    const fragment = document.createDocumentFragment();
    hits.slice(page*pageSize,(page+1)*pageSize).forEach((p,offset)=>{
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'tile';
      button.dataset.plate = p.id;
      button.setAttribute('aria-haspopup','dialog');
      button.addEventListener('click',()=>openPlate(page*pageSize + offset, true));
      const picture = document.createElement('span');
      picture.className = 'frame';
      const img = document.createElement('img');
      img.alt = '';
      img.src = src+'m'+padded(p.id)+'.webp';
      img.loading = (offset > 3) ? 'lazy' : 'eager';
      img.decoding = 'async';
      picture.append(img);
      const line = document.createElement('span');
      line.className = 'tag';
      const number = document.createElement('small');
      number.textContent = padded(p.id);
      const caption = document.createElement('strong');
      caption.textContent = p[lang];
      line.append(number,caption);
      button.append(picture,line);
      fragment.append(button);
    });
    grid.replaceChildren(fragment);
    document.querySelector('.empty').hidden = hits.length !== 0;
    document.querySelector('.turn').hidden = pages < 2;
    el('prev').disabled = page === 0;
    el('next').disabled = page === pages-1;
    el('number').textContent = (page+1) + ' / ' + pages;
    el('count').textContent = hits.length + tr(' из ',' of ') + total;
    if (refocus && grid.firstChild) {
      document.querySelector('.filters').scrollIntoView({block:'start'});
      grid.firstChild.focus({preventScroll:true});
    }
  }
  function filter() {
    const q = norm(search.value);
    const id = q.match(/^(?:#|№)?\s*(\d+)$/);
    const words = q.split(/\s+/);
    hits = list.filter(p=>(!select.value || p[part]===select.value) &&
      (id ? p.id===Number(id[1]) : words.every(t=>p.keys.includes(t))));
    page=0;
    render();
  }
  function turn(by) {
    if (page+by<0 || (page+by)*pageSize>=hits.length) return;
    page+=by;
    render(true);
  }
  function reset() {search.value=''; select.value=''; filter();}
  el('prev').onclick = ()=>turn(-1);
  el('next').onclick = ()=>turn(1);
  el('reset').onclick = ()=>{reset();search.focus();};
  document.querySelector('.filters').onsubmit = event=>{
    event.preventDefault();
    if(hits.length)openPlate(0,true);
  };
  search.oninput=filter;
  select.onchange=filter;

  function openPlate(index, push=false) {
    if(index<0 || index>=hits.length)return;
    selected=index;
    const p=hits[index], id=padded(p.id);
    const full=src+'p'+id+'.webp';
    el('image').src=full;
    el('image').alt=p[lang];
    el('zoom').href=full;
    el('index').textContent='#'+id+'   ·   '+(index+1)+' / '+hits.length;
    el('group').textContent=p[part];
    el('title').textContent=p[lang];
    el('back').disabled=index===0;
    el('forward').disabled=index===hits.length-1;
    el('status').textContent='';
    if (!viewer.open) viewer.showModal();
    const hash='#'+p.id;
    if (push) history.pushState({fromGrid:true},'',hash);
    else if (location.hash!==hash) history.replaceState(history.state,'',hash);
    el('alternate').hash=hash;
  }
  function hide() {
    if (!viewer.open) return;
    viewer.close();
    el('alternate').hash='';
    const nextPage=Math.floor(selected/pageSize);
    if (page!==nextPage) {page=nextPage;render();}
    grid.children[selected%pageSize]?.focus({preventScroll:false});
  }
  function closePlate(){
    if (history.state?.fromGrid) history.back();
    else {history.replaceState(null,'',location.pathname+location.search);hide();}
  }
  function locationChanged(){
    const key=location.hash.slice(1);
    if (!key) {hide();return;}
    const id=Number(key);
    if (!Number.isInteger(id) || !list.some(p=>p.id===id)) {hide();return;}
    if (!hits.some(p=>p.id===id)) reset();
    const i=hits.findIndex(p=>p.id===id);
    openPlate(i);
  }
  el('close').onclick=closePlate;
  viewer.addEventListener('cancel',e=>{e.preventDefault();closePlate();});
  viewer.addEventListener('click',e=>{if(e.target===viewer)closePlate();});
  el('back').onclick=()=>openPlate(selected-1);
  el('forward').onclick=()=>openPlate(selected+1);
  el('link').onclick=async()=>{
    const url=location.href;
    try {await navigator.clipboard.writeText(url);el('status').textContent=tr('Ссылка скопирована','Link copied');}
    catch {el('status').textContent=url;}
  };
  let start;
  const image=el('image');
  image.addEventListener('touchstart',e=>{start=e.touches.length===1?e.touches[0]:null;},{passive:true});
  image.addEventListener('touchcancel',()=>{start=null;});
  image.addEventListener('touchend',e=>{
    if(!start || e.touches.length || window.visualViewport?.scale>1)return;
    const dx=e.changedTouches[0].clientX-start.clientX;
    const dy=e.changedTouches[0].clientY-start.clientY;
    start=null;
    if(Math.abs(dx)>50 && Math.abs(dx)>Math.abs(dy)*2)openPlate(selected+(dx<0?1:-1));
  },{passive:true});
  document.addEventListener('keydown',e=>{
    if(e.altKey || e.metaKey || e.ctrlKey || e.isComposing)return;
    if(viewer.open){
      if(e.key==='ArrowRight'||e.key==='ArrowLeft'){
        e.preventDefault();openPlate(selected+(e.key==='ArrowRight'?1:-1));
      }
      return;
    }
    if(e.target===search || e.target===select)return;
    if(e.key==='/'){e.preventDefault();search.focus();}
    if(e.key==='PageDown'||e.key==='PageUp'){e.preventDefault();turn(e.key==='PageDown'?1:-1);}
  });
  window.addEventListener('hashchange',locationChanged);
  filter();
  locationChanged();
})();
