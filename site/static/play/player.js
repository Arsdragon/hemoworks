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
    const {parts,size,mime} = filesByName[key];
    let index = 0, reader, controller = new AbortController();
    const compressed = new ReadableStream({
      async pull(out) {
        while (true) {
          if (!reader) {
            if (index === parts.length) {out.close();return;}
            const part = parts[index++];
            const response = await fetch('data/' + part, {signal:controller.signal});
            if (!response.ok || !response.body) throw new Error('HTTP '+response.status+' '+part);
            reader = response.body.getReader();
          }
          const block = await reader.read();
          if (!block.done) {out.enqueue(block.value);return;}
          reader.releaseLock();
          reader = undefined;
        }
      },
      cancel() {controller.abort();}
    });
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
