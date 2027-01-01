// Run real scripts against the built pages without a browser or network.
// DOM stand-ins cover media, native dialogs, clipboard and scrolling.
import { JSDOM, VirtualConsole } from 'jsdom';
import { readFileSync } from 'node:fs';
import { resolve, join } from 'node:path';
import { Script } from 'node:vm';
import { setImmediate } from 'node:timers/promises';
import assert from 'node:assert/strict';

if (!process.argv[2] || !process.argv[3]) throw Error('Usage: node client.mjs PATH_TO_DIST PATH_TO_ARTIFACTS');
const dist = resolve(process.argv[2]), artifacts = resolve(process.argv[3]);
const read = file => readFileSync(join(dist,file),'utf8');
let checks=0;
function eq(value,expected,description) {
  assert.deepEqual(value,expected,description);
  checks++;
}
const devices = [
  ['Win32','Windows NT 10.0; Win64; x64','windows'],
  ['Linux armv8l','Linux; Android 14','android'],
  ['Linux x86_64','Linux x86_64','linux'],
  ['Linux aarch64','Linux aarch64','arm'],
  ['Linux','Linux','choose-linux'],
  ['MacIntel','Macintosh','other'],
  ['Linux x86_64','CrOS x86_64','other'],
  ['iPhone','iPhone OS','other'],
];

function page(folder, scripts, platform='', agent='', hash='') {
  const console = new VirtualConsole(), errors=[];
  console.on('jsdomError', e=>errors.push(e.message));
  const dom = new JSDOM(read(folder+'index.html'), {
    url:'https://example.invalid/'+folder+hash, runScripts:'outside-only', virtualConsole:console
  });
  const w = dom.window, d=w.document, $=s=>d.querySelector(s), all=s=>[...d.querySelectorAll(s)];
  let clipboard='';
  Object.defineProperties(w.navigator, {
    platform:{value:platform},userAgent:{value:agent},
    clipboard:{value:{writeText: async t=>{clipboard=t;}}}
  });
  w.HTMLDialogElement.prototype.showModal=function(){ this.open=true; };
  w.HTMLDialogElement.prototype.close=function(){ this.open=false; this.dispatchEvent(new w.Event('close')); };
  w.HTMLElement.prototype.scrollIntoView=()=>{};
  w.requestAnimationFrame=fn=>fn(0);
  w.TextEncoder=TextEncoder;
  w.TextDecoder=TextDecoder;
  for (const script of scripts) {
    new Script(read(script),{filename:script}).runInContext(dom.getInternalVMContext());
  }
  // Suppress jsdom navigation after the page's actual click handlers have run.
  d.addEventListener('click',e=>{ if(e.target.closest('a'))e.preventDefault(); });
  const key=(target,code)=>target.dispatchEvent(new w.KeyboardEvent('keydown',{key:code,bubbles:true,cancelable:true}));
  return {w,d,$,all,key,copied:()=>clipboard, done(){ eq(errors,[],'no unhandled DOM errors');w.close(); }};
}

async function soundNavigation(folder) {
  const {w,$,all,done}=page(folder,['client.js'],'Win32','Windows');
  const player=$('#sound-reel'),film=$('#living-atlas'),buttons=all('.sound-cues button');
  let ready=0,stopped=true,playingFilm=false,plays=0,ended=false;
  Object.defineProperties(player,{
    paused:{get:()=>stopped},ended:{get:()=>ended},readyState:{get:()=>ready}
  });
  Object.defineProperty(film,'paused',{get:()=>!playingFilm});
  player.play=()=>{plays++;stopped=false;player.dispatchEvent(new w.Event('play'));return Promise.resolve();};
  player.pause=()=>{stopped=true;};
  film.pause=()=>{playingFilm=false;};
  eq(buttons.map(b=>Number(b.dataset.at)),[0,3,6,9,12,15,18,22,24],'Sound cue timings');
  eq(player.preload,'none','no audio until user action');
  eq($('.sound-cues').hidden,false,'cue navigation available');
  eq($('.sound-wave path').getAttribute('d').split('M').length,181,'stereo waveform detail');
  eq($('.sound-cues [aria-current]'),null,'start silent');
  playingFilm=true;
  buttons[6].click();
  eq(playingFilm,false,'reel pauses film');
  eq(plays,1,'play inside the pointer gesture');
  eq(player.currentTime,0,'wait before seeking until metadata is ready');
  buttons[4].click();
  ready=1;
  player.dispatchEvent(new w.Event('loadedmetadata'));
  eq(player.currentTime,12,'latest click takes priority while loading');
  player.currentTime=20.3;
  player.dispatchEvent(new w.Event('timeupdate'));
  eq($('.sound-cues [aria-current]')===buttons[6],true,'chapter follows playback');
  eq($('.sound-now').getAttribute('offset'),'0.6767','wave progress');
  for(const button of buttons){
    button.click();
    eq(player.currentTime,Number(button.dataset.at),'seek on cue click');
    eq(all('.sound-cues [aria-current]').length,1,'one selected cue');
  }
  playingFilm=true;
  film.dispatchEvent(new w.Event('play'));
  eq(stopped,true,'film pauses reel');
  ended=true;
  player.dispatchEvent(new w.Event('ended'));
  eq($('.sound-cues [aria-current]'),null,'clear on end');
  player.play=()=>Promise.reject(new Error('media unavailable'));
  buttons[8].click();
  await setImmediate();
  eq($('.sound-cues [aria-current]'),null,'clear on blocked playback');
  done();
}
for(const folder of ['', 'en/']) await soundNavigation(folder);

async function landing(folder) {
  const {w,d,$,all,key,copied,done}=page(folder,['vendor/sha256.umd.min.js','client.js'],'Win32','Windows');
  eq($('#install-save').textContent.includes('JSON'),true,'transfer instructions');
  const preview=$('#install-save .save-preview');
  eq(preview.href===preview.querySelector('img').src,true,'full size save preview');
  eq(new URL(preview.href).pathname,folder?'/img/saves-en.webp':'/img/saves.webp','localized save screen');
  w.history.pushState(null,'','#install-save');
  w.dispatchEvent(new w.Event('hashchange'));
  eq($('#install-save').open,true,'deep link to save instructions');
  $('.nav-toggle').click();
  eq($('#navigation').classList.contains('open'),true,'mobile navigation opens');
  key($('.nav-toggle'),'Escape');
  eq($('.nav-toggle').getAttribute('aria-expanded'),'false','mobile navigation closes');
  $('.build.linux').click();
  eq($('#linux').open,true,'architecture picker');
  $('#linux a[data-file="arm"]').click();
  eq($('#linux').open,false,'close on choice');
  eq($('#notice-file').textContent,'HEMOWORKS-Linux-ARM64.zip','file in toast');
  $('#notice-link').click();
  eq($('#install-linux').open,true,'reveal installation steps');
  $('.more-builds a[data-file="source"]').click();
  eq($('#notice-link').href,$('a.guide').href,'source build guide');
  const thumbs=all('.thumb');
  eq(thumbs.length>1,true,'screenshots present');
  thumbs.at(-1).click();
  eq($('#current-shot').src,thumbs.at(-1).querySelector('img').src,'selected screenshot');
  $('.bigshot').click();
  eq($('#viewer').open,true,'enlarged screenshot');
  key($('#viewer'),'ArrowRight');
  eq($('#full-shot').src,thumbs[0].querySelector('img').src,'wrap to first screenshot');
  $('#viewer [data-dismiss]').click();
  eq($('#viewer').open,false,'close screenshot');
  $('[data-check]').click();
  eq($('#checks').open,true,'digest dialog');
  eq(all('.hashes li').length,15,'all release files');
  $('[data-copy]').click();
  await setImmediate();
  eq(copied(),$('.hashes li code').textContent,'copy SHA-256');
  const input=$('#local-file'), button=$('#choose-file'), result=$('#result');
  eq(button.hidden,false,'local verifier ready');
  async function check(data, expected) {
    Object.defineProperty(input,'files',{value:[new Blob([data])],configurable:true});
    input.dispatchEvent(new w.Event('change'));
    const end=Date.now()+15000;
    while(button.disabled && Date.now()<end)await setImmediate();
    eq(button.disabled,false,'file processing finishes');
    eq(result.dataset.kind,expected,'local verification result: '+result.textContent);
  }
  await check('wrong length','bad');
  const bytes=readFileSync(join(artifacts,'HEMOWORKS-Studio.zip'));
  await check(bytes,'good');
  eq(result.textContent.includes('HEMOWORKS-Studio.zip'),true,'correct filename');
  bytes[bytes.length>>1]^=1;
  await check(bytes,'bad');
  done();
}

async function atlas(folder) {
  // Catalogue IDs are stable, the browsing order follows the chapters.
  const plates=JSON.parse(read('art/catalogue.js').split(' = ',2)[1].trim().slice(0,-1));
  const last=plates.at(-1).id, prev=plates.at(-2).id;
  const {w,d,$,all,key,copied,done}=page(folder+'art/',['art/catalogue.js','art/atlas.js'],'','','#'+last);
  eq($('#plate').open,true,'deep link opens');
  eq($('#image').src.endsWith('p'+String(last).padStart(3,'0')+'.webp'),true,'full artwork');
  eq($('#forward').disabled,true,'last illustration');
  key($('#plate'),'ArrowLeft');
  eq(w.location.hash,'#'+prev,'previous artwork');
  eq($('#alternate').hash,'#'+prev,'translation points to same artwork');
  $('#link').click();
  await setImmediate();
  eq(copied(),w.location.href,'copy deep link');
  $('#close').click();
  eq($('#plate').open,false,'deep link closes');
  eq(all('.tile').length,8,'final page');
  eq($('#chapter').options.length,21,'twenty chapters');
  $('#prev').click();
  eq(all('.tile')[0].dataset.plate,String(plates[216].id),'previous page');
  $('#find').value='№ 006';
  $('#find').oninput();
  eq(all('.tile').map(b=>b.dataset.plate),['6'],'number search');
  $('.tile').click();
  eq($('#index').textContent.startsWith('#006'),true,'selected from filter');
  eq($('#forward').disabled,true,'single search result');
  $('#close').click();
  await new Promise(resolve=>w.addEventListener('hashchange',resolve,{once:true}));
  eq($('#plate').open,false,'close uses history');
  $('#find').value='__no_matching_art__';
  $('#find').oninput();
  eq($('.empty').hidden,false,'no results');
  $('#reset').click();
  eq(all('.tile').length,12,'reset');
  $('#chapter').selectedIndex=1;
  $('#chapter').onchange();
  eq(Number.parseInt($('#count').textContent)<236,true,'chapter filter');
  done();
}

for(const folder of ['', 'en/']){
  for(const [platform,ua,k] of devices) {
    const {$,done}=page(folder,['client.js'],platform,ua);
    const primary=$('#primary'), file=k==='choose-linux'?'linux':k;
    if(file==='other'){
      eq(primary.hash,'#downloads','platform chooser');
      eq(primary.hasAttribute('download'),false,'no wrong binary');
    }else{
      eq(primary.dataset.file,file,ua);
      eq(primary.download,$('a.build[data-file="'+file+'"], #linux a[data-file="'+file+'"]').download,'platform filename');
      eq($('#primary-meta').textContent.includes('NaN'),false,'size reported');
      if(k==='choose-linux'){
        primary.click();
        eq($('#linux').open,true,'neutral Linux architecture');
      }
    }
    eq($('#choose-file').hidden,true,'manual checks if local hasher unavailable');
    done();
  }
  await landing(folder);
  await atlas(folder);
}
console.log('SITE DOM '+checks+' assertions passed, 2 languages, '+devices.length+' user agents');
