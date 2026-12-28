import {readFile} from "node:fs/promises";
import {createHash} from "node:crypto";
import {strict as assert} from "node:assert";
import {gunzipSync} from 'node:zlib';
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

// Use exactly the streaming implementation offered by the website. Compare
// each locally read download to the independently computed release digest.
const {createSHA256} = createRequire(import.meta.url)(join(site,"vendor","sha256.umd.min.js"));
const records = (await readFile(join(site,"SHA256SUMS.txt"),"utf8")).trim().split("\n");
for (const record of records) {
  const [expected, name] = record.split("  ");
  assert.match(name,/^HEMOWORKS-[a-zA-Z0-9-]+\.(apk|zip|pdf|mp4)$/);
  const hasher = await createSHA256();
  hasher.init();
  for await (const chunk of createReadStream(join(release,name),{highWaterMark:2*1024*1024})){
    hasher.update(chunk);
  }
  assert.equal(hasher.digest("hex"), expected, name);
}
console.log(records.length,"files verified with the website's local SHA-256 library");
