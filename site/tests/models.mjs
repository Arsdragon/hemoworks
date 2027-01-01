// Run the actual GLB decoder and UI against local files. The context double
// checks draw calls and resource lifetime. Pixel checks run separately.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { setImmediate } from "node:timers/promises";
import { JSDOM } from "jsdom";

const dir=resolve(process.argv[2]);
const offline=process.argv.includes("--offline");
const read=file=>readFileSync(join(dir,file),"utf8");
let cases=0;
function check(v,why) {
  assert.ok(v,why);
  cases++;
}

function context() {
  const buffers=new Set(), arrays=new Set();
  const values={};
  let calls=0;
  let shell=0;
  const gl=new Proxy({
    createBuffer() {const b={}; buffers.add(b); return b;},
    deleteBuffer(b) {assert.ok(buffers.delete(b));},
    createVertexArray() {const a={}; arrays.add(a); return a;},
    deleteVertexArray(a) {assert.ok(arrays.delete(a));},
    getAttribLocation() {return 1;},
    getUniformLocation(_,name) {return name;},
    uniform1i(k,x) {values[k]=x;},
    uniform1f(k,x) {values[k]=x;},
    uniform2fv(k,x) {values[k]=Array.from(x);},
    uniform4fv(k,x) {values[k]=Array.from(x);},
    getShaderParameter() {return true;}, getProgramParameter() {return true;},
    drawElements(_,n) {assert.ok(n>0 && n%3===0); calls++; shell+=values.shell;},
  },{get:(o,k)=>k in o?o[k]:(k.toUpperCase()===k?1:()=>{})});
  return {gl,values,buffers,arrays,get calls() {return calls;},get shell() {return shell;}};
}

async function setup(en, broken=false) {
  const page=offline?(en?"EN.html":"RU.html"):(en?"en/":"")+"models/index.html";
  const dom=new JSDOM(read(page), {url:"https://test.invalid/"+page+"?model="+(en?"driller":"heart"),runScripts:"outside-only",pretendToBeVisual:true});
  const w=dom.window,d=w.document,$=k=>d.getElementById(k);
  const engine=context();
  let requests=0, frame;
  let muted=true;
  const sound=$("voice");
  Object.defineProperty(sound,"paused",{get:()=>muted});
  Object.defineProperty(sound,"readyState",{get:()=>muted?0:4});
  sound.play=()=>{muted=false;return Promise.resolve();};
  sound.pause=()=>{muted=true;};
  w.TextDecoder=TextDecoder;
  w.matchMedia=q=>({matches:en&&q.includes("reduced-motion")});
  w.requestAnimationFrame=cb=>{frame=cb;return 1;};
  w.cancelAnimationFrame=()=>{frame=null;};
  $("screen").getContext=()=>broken?null:engine.gl;
  $("screen").setPointerCapture=()=>{};
  $("screen").getBoundingClientRect=()=>({top:0,left:0,width:500,height:500});
  w.fetch=async (path,options)=>{
    requests++;
    const bytes=readFileSync(join(dir,new URL(path,w.location.href).pathname));
    return {ok:!options.signal.aborted,arrayBuffer:async()=>bytes.buffer.slice(bytes.byteOffset,bytes.byteOffset+bytes.byteLength)};
  };
  if (offline) w.eval(read("local.js"));
  for (const name of ["glb.js","lab.js"]) w.eval(read((offline?"":"models/")+name));
  const next=async (now=530)=>{
    await setImmediate();
    const cb=frame;
    frame=null;
    if (cb) cb(now);
  };
  await next();
  return {w,d,$,engine,next,get requests(){return requests;}};
}

for (const en of [false,true]) {
  const app=await setup(en);
  const {w,d,$,engine,next}=app;
  const data=JSON.parse($("catalogue").textContent);
  const samples=[...d.querySelectorAll(".sample")];
  const mark=()=>d.querySelector(".sample[aria-current=true]").dataset.idx;
  check(data.length===28&&samples.length===28,"complete set");
  check(mark()===(en?"19":"0"),"direct link");
  check($("pause").classList.contains("running")!==en,"reduced motion");
  check(app.requests===(offline?0:1),"one request or full offline set");
  check(!$("screen").hidden,"WebGL available");
  check($("voice").paused && !$("voice").hasAttribute("src"),"no autoplay or prefetch");
  for (const [i,card] of samples.entries()) {
    card.click();
    await next();
    const row=data[i];
    check(mark()===String(i),row.id);
    check($("organ").textContent===row.name && $("anatomy").textContent===row.layer,"name and layer");
    check($("game").href.endsWith("model="+row.id),"game deep link");
    check($("language").href.endsWith("?model="+row.id),"preserve selection");
    check($("glb").href.endsWith("/"+row.id+".glb"),"GLB download");
    const file=readFileSync(join(dir,offline?"../GLB":"models",row.id+".glb"));
    const model=w.HemoGL.parse(file.buffer.slice(file.byteOffset,file.byteOffset+file.byteLength));
    check(model.name===row.id && Math.abs(model.frames/model.duration-24)<.1,"24 fps clip");
    check(model.parts.some(p=>p.study)&&model.parts.some(p=>!p.study),"separable parts");
    check(engine.buffers.size===model.parts.reduce((n,p)=>n+p.attrs.length+1,0),"previous buffers released");
    check(engine.arrays.size===model.parts.length,"previous arrays released");
    const beginning=model.pose(0),last=model.pose(1);
    check(beginning.weights.every((n,i)=>Math.abs(n-last.weights[i])<.00001),"closed motion");
    $("position").value=375;
    $("position").dispatchEvent(new w.Event("input"));
    check(!$("pause").classList.contains("running"),"drag pauses");
    check(engine.values.weights.every((n,i)=>Math.abs(n-model.pose(.375).weights[i])<.00001),"phase maps to clip");
    check($("trackA").getAttribute("points").split(" ").length===model.frames+1 &&
      $("trackB").getAttribute("points")!==$("trackA").getAttribute("points"),"two Blender curves");
    const fileAudio=readFileSync(join(dir,offline?"":"models","audio",row.id+".wav"));
    check(fileAudio.readUInt32LE(24)===24000 && fileAudio.readUInt32LE(40)===model.frames*2000,"PCM sample alignment");
    $("listen").click();
    check(!$("voice").paused && $("voice").src.endsWith("/audio/"+row.id+".wav") &&
      $("listen").getAttribute("aria-pressed")==="true","opt-in sound");
    $("voice").currentTime=model.duration*.5;
    await next(760);
    check(Number($("position").value)===500 && $("now").getAttribute("transform")==="translate(120.00 0)","sound drives cursor");
    $("position").dispatchEvent(new w.KeyboardEvent("keydown",{key:"ArrowRight",bubbles:true}));
    check($("voice").paused && $("time").textContent.startsWith(String(Math.floor(model.frames*.5)+2).padStart(2,"0")),"native frame step");
    $("listen").click();
    check($("voice").paused && $("listen").getAttribute("aria-pressed")==="false","muted");
    const draws=engine.shell;
    $("isolate").click();
    await next();
    check(engine.shell>draws&&$("isolate").getAttribute("aria-pressed")==="true","ghost layer");
    $("isolate").click();
    await next();
  }
  $("next").click();
  await next();
  check(mark()==="0","wrap next");
  $("prev").click();
  await next();
  check(mark()==="27","wrap previous");
  $("plus").click();
  await next();
  check(engine.values.zoom>1,"zoom");
  $("above").click();
  await next();
  check(engine.values.zoom===1,"reset scale");
  const finger=(name,id,x,y)=>$("screen").dispatchEvent(Object.assign(new w.Event(name),{pointerId:id,clientX:x,clientY:y,button:0}));
  const q=engine.values.turn;
  finger("pointerdown",1,100,100);
  finger("pointermove",1,135,105);
  await next();
  check(engine.values.turn.some((value,j)=>Math.abs(value-q[j])>.001),"orbit");
  finger("pointerdown",2,235,105);
  finger("pointermove",2,335,105);
  await next();
  check(engine.values.zoom>1.5,"pinch");
  const [fx,fy]=engine.values.framing;
  check(fx>.35&&fy<-.45,"zoom follows focal point");
  finger("pointermove",1,135,125);
  finger("pointermove",2,335,125);
  await next();
  check(Math.abs(engine.values.framing[1]-fy+.08)<.001,"two-finger pan");
  w.dispatchEvent(new w.Event("resize"));
  finger("pointermove",2,140,105);
  await next();
  check(engine.values.zoom>1.5,"end gesture on rotation");
  samples[2].click();samples[11].click();samples[6].click();
  await next();
  check(mark()==="6"&&!$("screen").hidden,"last selection wins");
  check(engine.values.framing.every(n=>n===0),"selection resets position");
  if (offline) check(!app.requests,"offline operation");
  w.close();
}
const backup=await setup(false,true);
check(backup.$("screen").hidden&&!backup.$("fallback").hidden&&backup.$("pause").disabled,"fallback without WebGL");
backup.$("next").click();await backup.next();
check(backup.$("glb").download==="HEMOWORKS-lung.glb","fallback selection and download");
backup.w.close();
console.log("3D lab "+(offline?"offline":"hosted")+" assertions:",cases);
