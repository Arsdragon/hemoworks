(() => {
  'use strict';
  const ru = new URLSearchParams(location.search).get('lang') !== 'en';
  const pick = (r, e) => ru ? r : e;
  document.documentElement.lang = pick('ru', 'en');
  document.title = pick('HEMOWORKS · Играть в браузере','HEMOWORKS · Play in browser');
  const el = id => document.getElementById(id);
  const load = el('load'), progress = el('progress'), label = el('notice'), value = el('value');
  const back = el('back'), retry = el('retry'), canvas = el('canvas');
  back.textContent = pick('К скачиванию', 'Back to downloads');
  back.href = pick('../#downloads', '../en/#downloads');
  retry.textContent = pick('Повторить', 'Retry');
  retry.onclick = () => location.reload();
  label.textContent = pick('Загружаем игру', 'Loading game');
  function message(text) {
    load.hidden = false;
    load.classList.add('failed');
    value.hidden = progress.hidden = true;
    retry.hidden = false;
    label.textContent = text;
  }
  if (!window.DecompressionStream || typeof Engine === 'undefined' || typeof filesByName === 'undefined') {
    message(pick('Для запуска нужен современный браузер с WebGL 2. Вы также можете скачать игру.', 'Please use a current browser with WebGL 2 or download the game.'));
    return;
  }
  const missing = Engine.getMissingFeatures({threads:false});
  if (missing.length) {
    const webgl=missing.some(x=>String(x).toLowerCase().includes('webgl'));
    message(webgl ? pick('Не удалось включить WebGL 2. Включите аппаратное ускорение в браузере или скачайте игру для своего устройства.',
                         'WebGL 2 is unavailable. Enable hardware acceleration in your browser or download a build for your device.')
                  : pick('Браузер не поддерживает запуск игры. Обновите его или скачайте игру для своего устройства.',
                         'Your browser cannot run this build. Please update it or download the game for your device.'));
    return;
  }

  // This hook is confined to the Godot preloader. Other network requests use native fetch.
  window.fetchHemoworksAsset = async file => {
    const key = new URL(file,location.href).pathname.split('/').at(-1);
    if (!Object.hasOwn(filesByName,key)) return fetch(file);
    const {parts,lengths,size,mime} = filesByName[key];
    let index = 0, canceled = false, active;
    // Keep at most one compressed part per file in this reader. A broken
    // connection can retry that part before any of its bytes reach gzip.
    async function readPart(part, length, attempt) {
      const controller = active = new AbortController();
      const stall = () => setTimeout(() => controller.abort(), 45000);
      let timer = stall();
      try {
        const response = await fetch('data/' + part, {
          signal:controller.signal, cache:attempt ? 'reload' : 'default'
        });
        if (!response.ok || !response.body) {
          throw Object.assign(new Error('HTTP '+response.status+' '+part), {status:response.status});
        }
        const data = new Uint8Array(length);
        const reader = response.body.getReader();
        let used = 0;
        for (;;) {
          clearTimeout(timer);
          timer = stall();
          const block = await reader.read();
          if (block.done) break;
          if (used + block.value.length > length) throw new Error('Oversized game part: '+part);
          data.set(block.value,used);
          used += block.value.length;
        }
        if (used !== length) throw new Error('Incomplete game part: '+part);
        if (globalThis.crypto?.subtle) {
          const hash = new Uint8Array(await crypto.subtle.digest('SHA-256',data));
          const id = Array.from(hash.subarray(0,8),n=>n.toString(16).padStart(2,'0')).join('');
          if (!part.endsWith('-'+id+'.bin')) throw new Error('Damaged game part: '+part);
        }
        return data;
      } catch (error) {
        controller.abort();
        throw error;
      } finally {
        clearTimeout(timer);
      }
    }
    const compressed = new ReadableStream({
      async pull(out) {
        if (index >= parts.length) {out.close();return;}
        for (let attempt=0; !canceled; attempt++) {
          try {
            const block = await readPart(parts[index],lengths[index],attempt);
            if (!canceled) {out.enqueue(block);index++;}
            return;
          } catch (error) {
            if (canceled) return;
            if (attempt >= 2 || [401,403,404,410].includes(error.status)) throw error;
            await new Promise(resolve=>setTimeout(resolve,350*(attempt+1)));
          }
        }
      },
      cancel() {canceled=true;active?.abort();}
    }, {highWaterMark:0});
    const stream = compressed.pipeThrough(new DecompressionStream('gzip'));
    return new Response(stream,{headers:{'Content-Type':mime, 'Content-Length':String(size)}});
  };
  const sizes = Object.fromEntries(Object.entries(filesByName).map(([file,meta]) => [file,meta.size]));
  const engine = new Engine({
    args:[], canvasResizePolicy:2, executable:'index', fileSizes:sizes,
    ensureCrossOriginIsolationHeaders:false, focusCanvas:true, gdextensionLibs:[]
  });
  let ended = false;
  engine.startGame({
    canvas,
    onProgress(current,total) {
      if (total <= 0) return;
      const pct = Math.min(100,Math.floor(current * 100 / total));
      progress.value = pct;
      value.textContent = pct + '%';
      if(pct === 100) label.textContent = pick('Запускаем сердце', 'Starting the heartbeat');
    },
    onExit() {
      ended = true;
      retry.textContent = pick('Играть снова','Play again');
      message(pick('Игра закрыта.','Game closed.'));
    }
  }).then(() => {
    if (ended) return;
    load.hidden = true;
    canvas.focus({preventScroll:true});
  }).catch(error => {
    console.error(error);
    message(pick('Не удалось запустить игру. Проверьте соединение или скачайте сборку для своего устройства.', 'Could not start the game. Check your connection or download a build for your device.'));
  });
})();
