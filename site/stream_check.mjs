import {readFile} from "node:fs/promises";
import {createHash} from "node:crypto";
import {strict as assert} from "node:assert";
import {gunzipSync,gzipSync} from 'node:zlib';
import {createReadStream} from "node:fs";
import {createRequire} from "node:module";
import {join} from 'node:path';
const [site, release] = process.argv.slice(2);
const play = join(site,"play");
const text=async name=>readFile(join(play,name),'utf8');
const table=JSON.parse((await text('data-map.js')).split(' = ')[1].trim().slice(0,-1));
const fn=(await text('player.js')).split('window.fetchHemoworksAsset = ')[1].split('const sizes =')[0];
const res=async part=>new Response(await readFile(join(play,part)));
const load=Function('fetch','filesByName','location','return '+fn)(res,table,{href:'https://example.org/play/'});
const hash=data=>createHash('sha256').update(data).digest('hex');
await Promise.all(Object.entries(table).map(async ([file,{size,mime,parts}])=>{
  const r=await load(file);
  assert(r.ok);
  assert.equal(r.headers.get('content-type'),mime);
  const body=await r.arrayBuffer();
  assert.equal(body.byteLength,size);
  const expected=gunzipSync(Buffer.concat(await Promise.all(parts.map(k=>readFile(join(play,'data',k))))));
  assert.equal(hash(Buffer.from(body)),hash(expected));
  if(file==='index.wasm')assert(WebAssembly.validate(body));
  console.log(file,mime,size,hash(expected).slice(0,20),'OK');
}));

// A recoverable error in part two must never trigger another request for
// part one. Use the actual browser reader with a tiny local gzip stream.
const sample = Buffer.from("Two Wings: restored vessel network".repeat(90));
const gzip = gzipSync(sample);
const slices = [gzip.subarray(0,22),gzip.subarray(22)];
const parts = slices.map((b,i)=>'pck-'+i+'-'+hash(b).slice(0,16)+'.bin');
const testTable = {'index.pck':{parts,lengths:slices.map(b=>b.length),size:sample.length,mime:'application/octet-stream'}};
const makeLoader = stub=>Function('fetch','filesByName','location','return '+fn)(stub,testTable,{href:'https://example.org/play/'});
const count = [0,0];
const retry = makeLoader(async (name,options)=>{
  const i=parts.indexOf(name.slice(5));
  count[i]++;
  if (i===1 && count[i]===1) return new Response(slices[i].subarray(0,3));
  if (i===1 && count[i]===2) return new Response(null,{status:503});
  if (i===1) assert.equal(options.cache,'reload');
  return new Response(slices[i]);
});
assert.deepEqual(Buffer.from(await (await retry('index.pck?v=2')).arrayBuffer()),sample);
assert.deepEqual(count,[1,3]);
let missing=0;
const absent = makeLoader(async ()=>{missing++;return new Response(null,{status:404});});
await assert.rejects((await absent('index.pck')).arrayBuffer(),/HTTP 404/);
assert.equal(missing,1);
const aborts=[];
const broken = makeLoader(async (name,{signal})=>{
  aborts.push(signal);
  return new Response(new ReadableStream({start(out){out.error(new Error('interrupted'));}}));
});
await assert.rejects((await broken('index.pck')).arrayBuffer(),/interrupted/);
assert.equal(aborts.length,3);
assert(aborts.every(signal=>signal.aborted));
if(globalThis.crypto?.subtle){
  const corrupt = makeLoader(async name=>new Response(new Uint8Array(slices[parts.indexOf(name.slice(5))].length)));
  await assert.rejects((await corrupt('index.pck')).arrayBuffer(),/Damaged game part/);
}
// The 4.7.2 progress wrapper originally lost stream reader failures. Make
// sure a final error reaches the caller instead of leaving a hanging startup.
const engine = await text('index.js');
const preloader = engine.slice(engine.indexOf('const Preloader ='),engine.indexOf('const EngineConfig ='));
const Loader=Function('window',preloader+';return Preloader;')({fetchHemoworksAsset:absent});
const preload=new Loader();
let timer;
try{
  await assert.rejects(Promise.race([
    preload.loadPromise('index.pck',sample.length,false),
    new Promise((_,reject)=>{timer=setTimeout(()=>reject(new Error('hung loader')),3000);})
  ]),/HTTP 404/);
  assert.equal(missing,2);
}finally{clearTimeout(timer);}
console.log('Stream retries, HTTP failures, corrupt parts and startup rejection OK');

// Use exactly the streaming implementation offered by the website. Compare
// each locally read download to the independently computed release digest.
const {createSHA256} = createRequire(import.meta.url)(join(site,"vendor","sha256.umd.min.js"));
const records = (await readFile(join(site,"SHA256SUMS.txt"),"utf8")).trim().split("\n");
for (const record of records) {
  const [expected, name] = record.split("  ");
  assert.match(name,/^HEMOWORKS(?:-[a-zA-Z0-9-]+\.(?:apk|zip|pdf|mp4)|\.blend)$/);
  const hasher = await createSHA256();
  hasher.init();
  for await (const chunk of createReadStream(join(release,name),{highWaterMark:2*1024*1024})){
    hasher.update(chunk);
  }
  assert.equal(hasher.digest("hex"), expected, name);
}
console.log(records.length,"files verified with the website's local SHA-256 library");
