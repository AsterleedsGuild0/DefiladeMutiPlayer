import test from 'node:test'
import assert from 'node:assert/strict'
import {pairRounds} from '../rounds.mjs'
import {summarizeBattle} from '../ledger.mjs'

const host={event:'begin',role:'host',schema:2,sim_time:0,started:'2026-12-29T02:50:35',sides:[{forces:2},{forces:2}]}
const windowBegin={...host,role:'client',started:'2026-12-29T02:50:47',sim_time:1462}
const roster={event:'roster',sim_time:1462,players:[{team:0,force:1,nickname:'指挥官'}]}
const loss={event:'vehicle_loss',sim_time:10,unit:5,victim:{unit:5,team:0,force:1,kind:2,category:'vehicle'}}
const encode=(...xs)=>xs.map(x=>JSON.stringify(x)).join('\n')+'\n'

test('窗口时钟不影响房主记录，未写完的尾行不冒充结算',()=>{
  const text=encode(host,loss)+'{"event":"end"'
  const report=summarizeBattle(...pairRounds([encode(windowBegin,roster,{...loss,sim_time:1500}),text]))
  assert.equal(report.duration,10)
  assert.equal(report.coverage.hull,1)
  assert.equal(report.players[0].name,'指挥官')
  assert.equal(report.complete,false)
  assert.deepEqual(summarizeBattle(...pairRounds([encode(host,roster,loss)])),report)
})

test('禁止串局、旧客户端冒充权威端以及忽略中段损坏',()=>{
  assert.throws(()=>pairRounds([encode(windowBegin)]),/只有客户端/)
  assert.throws(()=>pairRounds([encode(host),encode(host)]),/一次只导入/)
  assert.throws(()=>pairRounds([encode(host,host)]),/多场/)
  for(const change of [{sides:[{forces:3},{forces:2}]},{started:'2026-12-29T02:25:00'}])
    assert.throws(()=>pairRounds([encode(host),encode({...windowBegin,...change},roster)]),/拒绝合并/)
  assert.throws(()=>pairRounds([encode(host)+'!\n'+encode(loss)]),/损坏/)
})
