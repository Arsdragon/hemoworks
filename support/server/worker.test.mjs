// Node 22.13+ with node:sqlite. No network, Cloudflare login or Steam keys.
import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { DatabaseSync } from 'node:sqlite'
import service from './worker.js'

const fixture = () => {
  const db = new DatabaseSync(':memory:')
  db.exec(readFileSync(new URL('schema.sql', import.meta.url), 'utf8'))
  // Use real SQLite for statements, including D1's numbered bind parameters.
  const DB = {
    prepare(sql) {
      let seq = 0
      const stmt = db.prepare(sql.replace(/\?(\d*)/g, (_,n) => ':p'+(n || ++seq)))
      let params = {}
      return {
        bind(...values) {
          params = Object.fromEntries(values.map((v,i) => ['p'+(i+1), v]))
          return this
        },
        first: () => stmt.get(params),
        all: () => ({ results: stmt.all(params) }),
        run() {
          const row = stmt.run(params)
          return { meta: { last_row_id: row.lastInsertRowid, changes: row.changes } }
        }
      }
    },
    batch: stmts => stmts.map(stmt => stmt.run())
  }
  return { DB, db }
}

const player = {player_id:'1'.repeat(32), player_key:'2'.repeat(64)}
const post = (env, data) => service.fetch(new Request('https://local.invalid/v1/messages', {
  method:'POST', body: JSON.stringify({...player, text:'Test message', channel:'chat', ...data})
}), env)
const steam = { STEAM_WEB_API_KEY:'simulated', STEAM_APP_ID:'10001', SUPPORTER_DLC_ID:'10002' }
const owner = '76561198000000001'
const ticket = '0123456789abcdef'.repeat(8)
const auth = (id=owner) => ({response:{params:{result:'OK',steamid:id}}})

test('letters remain independent of DLC and contain no privilege', async t => {
  const env = fixture()
  t.after(() => env.db.close())
  const network = t.mock.method(globalThis,'fetch',()=>{ throw Error('Unexpected network') })
  const res = await post(env,{ channel:'letter', supporter:true, steam_ticket:ticket })
  assert.equal(res.status,200)
  assert.equal((await res.json()).supporter,false)
  assert.equal(network.mock.callCount(),0)
  assert.equal(env.db.prepare('SELECT steam_id FROM threads').get().steam_id,'')
})
test('no key, no ticket, malformed ticket or mismatched configuration', async t => {
  const env = fixture()
  t.after(() => env.db.close())
  const network = t.mock.method(globalThis,'fetch',()=>{ throw Error('Unexpected network') })
  assert.equal((await post(env,{supporter:true})).status,503)
  Object.assign(env,steam)
  for (const input of [undefined, false, '', 'ABC', 'zz', 'aa'.repeat(2561)]) {
    assert.equal((await post(env,{supporter:true,steam_ticket:input})).status,403)
  }
  env.SUPPORTER_DLC_ID = env.STEAM_APP_ID
  assert.equal((await post(env,{steam_ticket:ticket})).status,503)
  assert.equal(network.mock.callCount(),0)
  assert.equal(env.db.prepare('SELECT COUNT(*) n FROM messages').get().n,0)
})
test('ownership only after valid authentication. A badge and a reused proof do not authorize a second chat', async t => {
  const env = {...fixture(), ...steam}
  t.after(() => env.db.close())
  let user = owner
  const network = t.mock.method(globalThis,'fetch',async (url,options) => {
    assert.equal(options.redirect,'error')
    assert.equal(url.origin,'https://partner.steam-api.com')
    assert.equal(url.searchParams.get('key'),steam.STEAM_WEB_API_KEY)
    if (url.pathname.includes('/AuthenticateUserTicket/')) {
      assert.equal(url.searchParams.get('identity'),'hemoworks-support')
      assert.equal(url.searchParams.get('appid'),steam.STEAM_APP_ID)
      return Response.json(auth(user))
    }
    assert.equal(url.pathname,'/ISteamUser/CheckAppOwnership/v2/')
    assert.equal(url.searchParams.get('steamid'),user)
    assert.equal(url.searchParams.get('appid'),steam.SUPPORTER_DLC_ID)
    return Response.json({appownership:{ownsapp:true}})
  })
  const answer = await post(env,{steam_ticket:ticket,supporter:false})
  assert.equal(answer.status,200)
  assert.equal((await answer.json()).supporter,true)
  assert.equal(network.mock.callCount(),2)
  assert.equal((await post(env,{supporter:true})).status,403)
  assert.equal((await post(env,{steam_ticket:ticket.toUpperCase()})).status,403)
  user = '76561198000000002'
  assert.equal((await post(env,{steam_ticket:'22'.repeat(10)})).status,403)
  assert.equal((await post(env,{channel:'letter'})).status,200)
  const rows = env.db.prepare('SELECT * FROM threads').all()
  assert.equal(rows.length,2)
  assert.ok(rows.every(r => r.steam_id === owner))
  for (const table of ['threads','messages','quota']) {
    const stored = JSON.stringify(env.db.prepare('SELECT * FROM '+table).all())
    for (const raw of [ticket,steam.STEAM_WEB_API_KEY,player.player_key]) assert.ok(!stored.includes(raw))
  }
  assert.equal(env.db.prepare("SELECT COUNT(*) n FROM messages WHERE channel='chat'").get().n,1)
})
test('API errors and invalid ownership fail closed without disclosing secrets',async t=>{
  const env = {...fixture(), ...steam}
  t.after(() => env.db.close())
  const responses = [
    [null,503], [503,503], [{response:{params:{steamid:owner}}},403],
    [auth('bad'),403], [auth(),{appownership:{ownsapp:false}},403],
    [auth(),{appownership:{ownsapp:'false'}},403], [auth(),null,503],
  ]
  let queue = []
  t.mock.method(globalThis,'fetch',async () => {
    const value = queue.shift()
    if (value === null) throw Error(steam.STEAM_WEB_API_KEY)
    if (value === 503) return new Response('',{status:503})
    return Response.json(value)
  })
  for (const seq of responses) {
    queue = seq.slice(0,-1)
    const res = await post(env,{steam_ticket:ticket, supporter:true})
    assert.equal(res.status,seq.at(-1))
    assert.ok(!(await res.text()).includes(steam.STEAM_WEB_API_KEY))
    assert.equal(queue.length,0)
  }
  assert.equal(env.db.prepare('SELECT COUNT(*) n FROM messages').get().n,0)
})
