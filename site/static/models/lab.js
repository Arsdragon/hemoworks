(function () {
  "use strict";
  const $ = id => document.getElementById(id);
  const rows=JSON.parse($("catalogue").textContent);
  const {base,model,launch}=document.body.dataset;
  const lang=document.documentElement.lang;
  const L=(ru,en)=>lang==="ru"?ru:en;
  const canvas=$("screen"), thumb=$("fallback"), scrub=$("position"), gesture=$("gesture");
  const controls=document.querySelectorAll("[data-3d]");
  const alternate=$("language").getAttribute("href");
  const cards=[...document.querySelectorAll(".sample")];
  const pointers=new Map();
  const motion=window.matchMedia("(prefers-reduced-motion: reduce)");
  let framing=[0,0];
  let studio, index=-1, loaded=false, angle, zoom=1, phase=0, total=1, duration=1, tick=0;
  let isolate=false, playing=!motion.matches, request, pending=0, touched=0;
  const clamp=(n,lo,hi)=>Math.max(lo,Math.min(n,hi));
  const pad=x=>String(x).padStart(2,"0");
  const selected=()=>Math.max(0,rows.findIndex(x=>x.id===new URLSearchParams(location.search).get("model")));

  const voice=$("voice"), listen=$("listen");
  let audible=false, soundToken=0;
  voice.volume=.82;

  function setListenLabel() {
    const title=audible?L("Отключить звук (S)","Mute sound (S)"):L("Слушать модель (S)","Listen to this model (S)");
    listen.title=title;
    listen.setAttribute("aria-label",title);
    listen.setAttribute("aria-pressed",String(audible));
  }

  function syncVoice() {
    const token=++soundToken;
    if (!loaded || !audible || !playing || document.hidden) {
      if (!voice.paused) voice.pause();
      return;
    }
    const src=base+"audio/"+rows[index].id+".wav";
    if (voice.getAttribute("src")!==src) voice.src=src;
    const failed=()=>{
      if (token!==soundToken) return;
      audible=false;
      setListenLabel();
      gesture.textContent=L("Не удалось включить звук. Модель можно рассмотреть без него.","Sound unavailable. You can still explore this model.");
    };
    try {
      voice.currentTime=(phase%1)*duration;
      const started=voice.play();
      if (started) started.catch(failed);
    } catch (_) { failed(); }
  }
  listen.onclick=()=>{
    if (!loaded) return;
    audible=!audible;
    setListenLabel();
    if (audible && !playing) toggle(true);
    else syncVoice();
  };
  setListenLabel();

  function trace(parsed) {
    const curves=[[],[]];
    for (let i=0;i<=parsed.frames;i++) {
      const t=i/parsed.frames, {weights}=parsed.pose(t);
      for (let k=0;k<2;k++) curves[k].push((240*t).toFixed(2)+","+(22-20*weights[k]).toFixed(2));
    }
    $("trackA").setAttribute("points",curves[0].join(" "));
    $("trackB").setAttribute("points",curves[1].join(" "));
  }
  function frameStep(amount) {
    if (!loaded) return;
    toggle(false);
    phase=(Math.floor(phase*total+1e-6)+total+amount)%total/total;
    draw();
  }
  scrub.addEventListener("keydown",ev=>{
    if (["ArrowRight","ArrowUp","ArrowLeft","ArrowDown"].includes(ev.key)) {
      ev.preventDefault();
      frameStep(ev.key==="ArrowRight"||ev.key==="ArrowUp"?1:-1);
    }
  });

  function active(yn,text) {
    loaded=yn;
    $("trace").toggleAttribute("hidden",!yn);
    syncVoice();
    for (const control of controls) control.disabled=!yn;
    canvas.hidden=!yn;
    canvas.tabIndex=yn?0:-1;
    thumb.hidden=yn;
    gesture.textContent=text;
    if (!yn) {
      cancelAnimationFrame(pending);
      pending=0;
      $("time").textContent="—";
      scrub.value="0";
    }
  }
  function toggle(action) {
    playing=action;
    syncVoice();
    const label=playing?L("Пауза","Pause"):L("Запустить","Play");
    $("pause").title=label;
    $("pause").setAttribute("aria-label",label);
    $("pause").classList.toggle("running",playing);
    tick=0;
    wake();
  }
  function reset(top=false) {
    zoom=1;
    framing=[0,0];
    angle=top?HemoGL.axis(0,Math.PI/2):HemoGL.upright(index>=18);
    wake();
  }
  function local([x,y]) {
    const rect=canvas.getBoundingClientRect();
    const width=Math.max(1,rect.width);
    return [2*(x-rect.left)/width-1,1-2*(y-rect.top)/width];
  }
  function magnify(x,from=[0,0],to=from) {
    const previous=zoom;
    zoom=clamp(x,.72,2.7);
    const extent=.82*Math.max(0,zoom-1);
    framing=framing.map((v,i)=>clamp(to[i]+(v-from[i])*zoom/previous,-extent,extent));
    wake();
  }
  function resize() {
    const w=clamp(Math.round(canvas.clientWidth*(window.devicePixelRatio||1)),250,1280);
    if (canvas.width!==w) canvas.width=canvas.height=w;
    wake();
  }
  function draw() {
    if (!loaded) return;
    studio.draw(phase,angle,zoom,isolate,framing);
    scrub.value=Math.round(1000*phase);
    $("now").setAttribute("transform","translate("+(240*phase).toFixed(2)+" 0)");
    const frame=1+Math.min(total-1,Math.floor(phase*total+1e-6));
    const label=pad(frame)+" / "+pad(total);
    if ($("time").textContent!==label) {
      $("time").textContent=label;
      scrub.setAttribute("aria-valuetext",L("Кадр ","Frame ")+label);
    }
  }
  function update(ms) {
    pending=0;
    if (!loaded || document.hidden) return;
    if (!tick || !playing || ms-tick>=31) {
      if (audible && playing && !voice.paused && voice.readyState>=2) phase=(voice.currentTime/duration)%1;
      else if (tick && playing) phase=(phase+Math.min(.18,(ms-tick)/1000)/duration)%1;
      tick=ms;
      draw();
    }
    if (playing) wake();
  }
  function wake() {
    if (loaded && !document.hidden && !pending) pending=requestAnimationFrame(update);
  }
  function fail() {
    active(false,L("Доступен вид сверху. Скачайте GLB для просмотра в 3D.","Top view only. Download the GLB to open it in a 3D viewer."));
  }

  async function load(i, push=false) {
    index=(i+rows.length)%rows.length;
    const item=rows[index], id=item.id, seq=++touched;
    if (request) request.abort();
    pointers.clear();
    if (studio) studio.clear();
    document.body.dataset.group=item.group;
    const query="?model="+encodeURIComponent(id);
    if (push && !window.HemoSamples) {
      try {history.pushState(null,"",query);} catch (_) {}
    }
    $("language").href=alternate+query;
    $("game").href=launch+"&model="+id;
    $("glb").href=model+id+".glb";
    $("glb").download="HEMOWORKS-"+id+".glb";
    $("bytes").textContent=item.kb+" "+L("КБ","kB");
    $("organ").textContent=item.name;
    document.title=item.name+" · HEMOWORKS 3D";
    $("hint").textContent=item.hint;
    $("anatomy").textContent=item.layer;
    $("family").textContent=item.family;
    $("number").textContent=pad(index+1)+" / "+rows.length;
    thumb.src=base+"thumb/"+id+".webp";
    thumb.alt=item.name;
    canvas.setAttribute("aria-label",item.name);
    for (const [j,card] of cards.entries()) card.setAttribute("aria-current",String(j===index));
    active(false,L("Загрузка модели…","Loading model…"));
    phase=0;
    tick=0;
    try {
      if (!studio) studio=HemoGL.renderer(canvas);
      reset();
      let bytes;
      if (window.HemoSamples) {
        bytes=Uint8Array.from(atob(window.HemoSamples[id]),c=>c.charCodeAt(0)).buffer;
      } else {
        request=new AbortController();
        const response=await fetch(model+id+".glb",{signal:request.signal});
        if (!response.ok) throw Error("No GLB");
        bytes=await response.arrayBuffer();
      }
      if (seq!==touched) return;
      const parsed=HemoGL.parse(bytes);
      if (parsed.name!==id) throw Error("Model mismatch");
      studio.load(parsed);
      duration=parsed.duration;
      total=parsed.frames;
      trace(parsed);
      active(true,window.matchMedia("(pointer:coarse)").matches
        ? L("Один палец вращает, два меняют масштаб и положение.","Drag to rotate. Use two fingers to zoom and pan.")
        : L("Тяните для поворота, с Shift для сдвига. Колесо меняет масштаб.","Drag to rotate. Scroll to zoom. Shift and drag to pan."));
      resize();
      draw();
    } catch (e) {
      if (seq===touched && e.name!=="AbortError") fail();
    }
  }
  function step(n) { load(index+n,true); }
  $("prev").onclick=()=>step(-1);
  $("next").onclick=()=>step(1);
  $("minus").onclick=()=>magnify(zoom/1.26);
  $("plus").onclick=()=>magnify(zoom*1.26);
  $("home").onclick=()=>reset();
  $("isolate").onclick=()=>{
    isolate=!isolate;
    $("isolate").setAttribute("aria-pressed",String(isolate));
    $("isolate").textContent=isolate?L("Показать всё","Show all"):L("Выделить","Isolate");
    wake();
  };
  $("above").onclick=()=>reset(true);
  $("pause").onclick=()=>toggle(!playing);
  scrub.addEventListener("pointerdown",()=>toggle(false));
  scrub.oninput=()=>{
    toggle(false);
    phase=Number(scrub.value)/1000;
    draw();
  };
  cards.forEach((card,i)=>card.onclick=()=>{
    if (i!==index) load(i,true);
    if (canvas.getBoundingClientRect().top<0) document.querySelector(".heading").scrollIntoView({block:"start",behavior:motion.matches?"instant":"smooth"});
  });
  document.addEventListener("keydown",ev=>{
    if (ev.altKey || ev.metaKey || ev.ctrlKey || ev.target===scrub) return;
    switch(ev.key) {
      case ",": case "б": case "Б": frameStep(-1); break;
      case ".": case "ю": case "Ю": frameStep(1); break;
      case "s": case "S": case "ы": case "Ы": listen.click(); break;
      case "ArrowLeft": step(-1); break;
      case "ArrowRight": step(1); break;
      case " ": if (!loaded || /^(BUTTON|A)$/.test(ev.target.tagName)) return; toggle(!playing); break;
      case "f": case "F": case "а": case "А": $("isolate").click(); break;
      case "0": if (!loaded) return; reset(); break;
      case "=": case "+": if (!loaded) return; magnify(zoom*1.11); break;
      case "-": if (!loaded) return; magnify(zoom/1.11); break;
      default:return;
    }
    ev.preventDefault();
  });
  const point=ev=>[ev.clientX,ev.clientY];
  function midpoint() {
    const [a,b]=pointers.values();
    return local([(a[0]+b[0])/2,(a[1]+b[1])/2]);
  }
  function span() {
    const [a,b]=pointers.values();
    return Math.max(2,Math.hypot(a[0]-b[0],a[1]-b[1]));
  }
  canvas.addEventListener("pointerdown",ev=>{
    if (ev.button!==0 || !loaded || pointers.size>=2) return;
    canvas.setPointerCapture(ev.pointerId);
    pointers.set(ev.pointerId,point(ev));
  });
  canvas.addEventListener("pointermove",ev=>{
    const old=pointers.get(ev.pointerId);
    if (!old || !loaded) return;
    const d=pointers.size===2?span():0;
    const from=d?midpoint():null;
    pointers.set(ev.pointerId,point(ev));
    if (d) magnify(zoom*span()/d,from,midpoint());
    else if (ev.shiftKey && zoom>1) magnify(zoom,local(old),local(point(ev)));
    else {
      const rate=4.2/Math.max(1,canvas.clientWidth);
      angle=HemoGL.orbit(angle,(ev.clientX-old[0])*rate,(ev.clientY-old[1])*rate);
      wake();
    }
  });
  for (const event of ["pointerup","pointercancel","lostpointercapture"]) {
    canvas.addEventListener(event,ev=>pointers.delete(ev.pointerId));
  }
  canvas.addEventListener("wheel",ev=>{
    if (!loaded || ev.ctrlKey || ev.metaKey) return;
    ev.preventDefault();
    magnify(zoom*Math.exp(-clamp(ev.deltaY*(ev.deltaMode?12:1),-120,120)*.0019),local(point(ev)));
  },{passive:false});
  canvas.ondblclick=()=>reset();
  canvas.addEventListener("webglcontextlost",ev=>{
    ev.preventDefault();
    touched++;
    studio=null;
    fail();
  });
  canvas.addEventListener("webglcontextrestored",()=>load(index));
  window.addEventListener("pagehide",()=>{++soundToken;if(!voice.paused) voice.pause();});
  window.addEventListener("pageshow",e=>{if(e.persisted) syncVoice();});
  document.addEventListener("visibilitychange",()=>{
    syncVoice();
    if (!document.hidden) {tick=0; wake();}
    else { cancelAnimationFrame(pending); pending=0; }
  });
  window.addEventListener("resize",()=>{pointers.clear();resize();});
  if (typeof ResizeObserver==="function") new ResizeObserver(resize).observe(canvas);
  window.addEventListener("popstate",()=>load(selected()));
  if (motion.addEventListener) motion.addEventListener("change",e=>{if(e.matches) toggle(false);});
  toggle(playing);
  load(selected());
})();
