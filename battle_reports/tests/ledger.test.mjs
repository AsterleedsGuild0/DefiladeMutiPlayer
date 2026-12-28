import test from 'node:test'
import assert from 'node:assert/strict'
import {summarizeBattle} from '../ledger.mjs'

const begin = {event:'begin', schema:2, role:'host', started:'2030-04-01T00:00:00', sim_time:70,
  sides:[{forces:2, ai_slots:[]}, {forces:2, ai_slots:[0]}]}
const roster = {event:'roster', available:true, sim_time:947, session_forces:[2,2], players:[
  {team:0, force:1, player:1, nickname:'竹'}, {team:0, force:0, player:2, nickname:'松'}
]}
const shooter = {team:0, force:0, unit:41, category:'soldier', kind:6, affiliation:'unknown'}
const target = {team:1, force:0, unit:62, category:'soldier', kind:1, affiliation:'ai'}
const truck = {team:1, force:0, unit:87, category:'vehicle', kind:2}
const down = {event:'aar_down', epoch:3, index:0, attribution:'native', source:shooter, victim:target,
  source_team:0, victim_team:1, native_time:71.25, sim_time:71.5}
const death = {event:'soldier_death', unit:62, victim:target, sim_time:76, preceding_down:{epoch:3,index:0,source:shooter}}
const recovery = {event:'soldier_recovered', unit:62, victim:target, sim_time:73}
const end = {event:'end', reason:'ended', sim_time:81}

test('local roster joins on side and force, never client events, player ordinal or clock', () => {
  const second = {...down, index:1, source:{...shooter, force:1, player:2, unit:21}, victim:{...target, unit:64}}
  const rows = [begin, down, down, second, {...down,epoch:4}, end]
  const report = summarizeBattle(rows, [{...begin, role:'client', sim_time:945}, roster, death, {...end,sim_time:1234}])
  assert.deepEqual(report.events.map(e=>[e.time,e.source.name,e.victim.name]), [
    [1.25,'松','红方 AI 1'], [1.25,'竹','红方 AI 1'], [1.25,'松','红方 AI 1']
  ])
  assert.equal(report.players.find(p=>p.name==='竹').downs, 1)
  assert.equal(report.players.find(p=>p.name==='松').downs, 2)
  assert.equal(report.duration, 11)
  assert.equal(report.complete, true)
  assert.deepEqual(summarizeBattle([begin,roster,...rows.slice(1)]), report)
})

test('recoveries close the old episode; only an explicit reference to the new down links', () => {
  const next = {...down, index:1, native_time:74, sim_time:74, source:{...shooter, kind:0}, victim:{...target, kind:4}}
  const report = summarizeBattle([begin, down, recovery, next, {...death, victim:next.victim, preceding_down:{epoch:3,index:1}}])
  assert.deepEqual(report.events.map(e=>[e.type,e.linked,e.source?.kind]), [
    ['down',false,'无人机操作员'], ['recovered',false,undefined], ['down',true,'步枪兵'], ['death',true,'步枪兵']
  ])
  assert.deepEqual(report.coverage, {down:2,downKnown:2,hull:0,hullKnown:0,death:1,linked:1,recovered:1})
  assert.equal(report.units.length, 2)
  const source = report.units.find(u=>u.unit===41), victim = report.units.find(u=>u.unit===62)
  assert.deepEqual([source.downs, source.linked, source.recovered, source.kind], [2,1,0,'无人机操作员 / 步枪兵'])
  assert.deepEqual([victim.deaths, victim.recovered, victim.kind], [1,1,'机枪手 / 支援兵'])
  assert.equal(report.players.find(p=>p.team===1).recovered, 1)
  assert.equal(report.players.find(p=>p.team===0).linked, 1)
})

test('stale, missing, inconsistent or reused death references do not award credit', () => {
  for (const rows of [
    [down, recovery, death], [down, {...down,index:1}, death], [down, {...death,preceding_down:null}],
    [down, {...death,preceding_down:{epoch:4,index:0}}], [down, {...death,victim:{...target,force:1}}],
    [down, {...death,preceding_down:{epoch:3,index:0,source:{...shooter,unit:72}}}], [death]
  ]) {
    const report = summarizeBattle([begin, ...rows])
    assert.equal(report.coverage.linked, 0)
    assert.equal(report.events.at(-1).source, null)
    assert.equal(report.coverage.death, 1)
  }
  assert.equal(summarizeBattle([begin, down, death, death]).coverage.linked, 1)
})

test('simultaneous vehicles: pair by unit even across polls; fallback loss has no attacker', () => {
  const tank = {...shooter,category:'vehicle',kind:8}
  const loss = {event:'vehicle_loss',sim_time:71.6,unit:87,victim:truck,last_hit:{source:shooter}}
  const hull = {...down,event:'aar_hull',source:tank,victim:truck}
  const rows = [begin, loss, {...loss,unit:88,victim:{...truck,unit:88}}, hull, {...hull,index:1,victim:{...truck,unit:89}},
    {...loss,unit:89,victim:{...truck,unit:89}}]
  const report = summarizeBattle(rows)
  assert.deepEqual(report.events.map(e=>[e.type,e.victim.unit,e.source?.kind]), [
    ['hull',87,'BMP-3 步兵战车'], ['hull',89,'BMP-3 步兵战车'], ['loss',88,undefined]
  ])
  assert.equal(report.coverage.hull, 3)
  assert.equal(report.coverage.hullKnown, 2)
  assert.equal(report.players.find(p=>p.team===1).losses, 3)
  assert.equal(report.units.find(u=>u.unit===41).hulls, 2)
  assert.equal(report.units.find(u=>u.unit===87).losses, 1)
})

test('unresolved hulls overlapping wreck observations do not multiply casualties or imply a source', () => {
  const loss = {event:'vehicle_loss', unit:87, victim:truck, sim_time:71.5}
  const unresolved = {...down,event:'aar_hull',victim:undefined,victim_kind:2,sim_time:71.8}
  const second = {...loss,unit:90,victim:{...truck,unit:90}}
  const report = summarizeBattle([begin, loss, second, unresolved, {...unresolved,index:1}])
  assert.equal(report.coverage.hull, 2)
  assert.equal(report.coverage.hullKnown, 0)
  assert.deepEqual(report.events.map(e=>[e.type,e.victim.unit,e.source]), [['loss',87,null],['loss',90,null]])
  assert.equal(report.players.find(p=>p.team===1).losses, 2)
  const extra = summarizeBattle([begin, unresolved, loss, {...unresolved,index:1}, {...unresolved,index:2,native_time:75}])
  assert.equal(extra.coverage.hull, 3)
  assert.equal(extra.events.filter(e=>e.type==='hull' && !e.source).length, 2)
  for (const other of [{victim_team:0}, {victim_kind:24}, {native_time:82}]) {
    assert.equal(summarizeBattle([begin,loss,{...unresolved,...other}]).coverage.hull, 2)
  }
})

test('a wreck claimed twice has no confirmed attacker; retransmission is not a second claim', () => {
  const loss = {event:'vehicle_loss', unit:87, victim:truck, sim_time:71.5}
  const hull = {...down,event:'aar_hull',victim:truck,victim_kind:2}
  const contested = {...hull,index:1,source:{...shooter,unit:42}}
  for (const rows of [[loss,hull,contested], [hull,contested,loss], [hull,contested]]) {
    const report = summarizeBattle([begin,...rows])
    assert.equal(report.coverage.hull, 1)
    assert.equal(report.coverage.hullKnown, 0)
    assert.equal(report.events[0].source, null)
    assert.equal(report.units.find(u=>u.unit===87).losses, 1)
  }
  const known = summarizeBattle([begin,loss,hull,{...hull}])
  assert.equal(known.coverage.hullKnown, 1)
  assert.equal(known.players.find(p=>p.team===0).hulls, 1)
})

test('unknowns and friendly or contradictory evidence are not enemy credits', () => {
  const report = summarizeBattle([begin, {...down, attribution:'unknown',recent_hit:{source:shooter}},
    {...down,index:1, source:{...shooter,team:1},source_team:1}, {...down,index:2,victim_team:0},
    {...down,index:3,victim:undefined,victim_kind:3}, {...down,index:4,source:{...shooter,unit:-1}},
    {...down,index:5,attribution:'conflicting_record'}, {...down,index:6,event:'aar_hull',source:undefined,victim:truck},
    {event:'soldier_down',unit:62,victim:target,sim_time:80}, death])
  assert.deepEqual(report.coverage, {down:6,downKnown:0,hull:1,hullKnown:0,death:1,linked:0,recovered:0})
  assert.ok(report.events.every(e=>e.source===null))
  const unknown = report.events[3].victim
  assert.deepEqual([unknown.team, unknown.force, unknown.unit, unknown.kind], [1,-1,-1,'军医'])
  assert.equal(report.duration, 6)
})

test('shared or reassigned seats stay anonymous, without inventing AI owners', () => {
  for (const supplement of [
    [{...roster,seat_conflict:true}], [{...roster,session_forces:[1,2]}],
    [{...roster,players:[...roster.players,roster.players[1]]}],
    [roster,{...roster,players:[{team:0,force:0,nickname:'梅'}]}]
  ]) {
    const report = summarizeBattle([begin,down], supplement)
    assert.equal(report.events[0].source.name, '蓝方 1 号位')
  }
  const moved = {...down,index:1,source:{...shooter,force:1}}
  const report = summarizeBattle([begin,down,moved], [roster])
  assert.deepEqual(report.units.filter(u=>u.unit===41).map(u=>[u.name,u.downs]), [['松',1],['竹',1]])
})

test('window names require a stable unique occupant throughout all available snapshots', () => {
  const [first,second] = roster.players
  const other = {...down,index:1,source:{...shooter,force:1,unit:43}}
  for (const players of [[first], [first,{...second,player:3}], [first,{...second,seat:'w2'}], [first,second,second]]) {
    const changed = {...roster,players}
    for (const snapshots of [[roster,changed], [changed,roster]]) {
      const report = summarizeBattle([begin,down,other], snapshots)
      assert.deepEqual(report.events.map(e=>e.source.name), ['蓝方 1 号位','竹'])
    }
  }
  for (const bad of [{seat_conflict:true}, {players:[first,{...second,player:first.player}]},
    {players:[first,{...second,local:true}],local_seat:[0,1]}]) {
    const report = summarizeBattle([begin,down,other], [roster,{...roster,...bad},roster])
    assert.deepEqual(report.events.map(e=>e.source.name), ['蓝方 1 号位','蓝方 2 号位'])
  }
})

test('both headless and compact host occupancy veto conflicting window names for affected forces', () => {
  const other = {...down,index:1,source:{...shooter,force:1,unit:43}}
  for (const header of [{event:'occupancy'}, {event:'roster',available:false,players:[]}]) {
    const snapshot = slots => ({...header,sides:[{forces:2,player_slots:slots,ai_slots:[]},begin.sides[1]]})
    const valid = snapshot([0,1])
    const feed = (...snapshots) => summarizeBattle([begin,...snapshots,down,other], [roster]).events.map(e=>e.source.name)
    assert.deepEqual(feed({...header,sides:begin.sides}, valid, snapshot([1,0])), ['松','竹'])
    assert.deepEqual(feed(snapshot([0,0])), ['蓝方 1 号位','蓝方 2 号位'])
    assert.deepEqual(feed(valid, snapshot([1]), valid), ['蓝方 1 号位','竹'])
    assert.deepEqual(feed(snapshot([0,0,1]), valid), ['蓝方 1 号位','竹'])
    assert.deepEqual(feed(valid, snapshot([])), ['蓝方 1 号位','蓝方 2 号位'])
  }
})

test('irrelevant host samples do not change the compact ledger; only ended completes a round', () => {
  const compact = [begin, down, death]
  const raw = [begin, {event:'unit',unit:41,force:1}, {...down,xz:[3,7],elapsed_ms:960},
    {...death,recent_hit:{source:target}}, {event:'anchors',sim_time:188}]
  assert.deepEqual(summarizeBattle(raw), summarizeBattle(compact))
  assert.equal(summarizeBattle(raw).complete, false)
  for (const reason of ['arena_changed','lobby','game_unavailable','unload',undefined]) {
    assert.equal(summarizeBattle([...raw,{...end,reason}]).complete, false)
  }
})
