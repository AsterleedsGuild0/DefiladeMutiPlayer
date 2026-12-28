// Indices follow the replay header's classes and hulls, not military record roles.
const soldiers = [
  '步枪兵','机枪手','神射手','军医','支援兵','火箭筒手','无人机操作员','迫击炮一号手','迫击炮二号手',
  '医疗后送兵','工兵','坦克乘员','搬运兵','单兵防空导弹手','反坦克导弹射手','反坦克导弹副手','狙击手','观察手'
]
const vehicles = [
  '坦克','多用途车','卡车','冰雹火箭炮','武装皮卡','M119 榴弹炮','雌鹿直升机','2A7V 坦克',
  'BMP-3 步兵战车','M2A3 步兵战车','弹药车','雷达车','T-90 坦克','防空车','架桥坦克','AH-64 直升机',
  'UH-60 直升机','多用途车','TOS-1A 火箭炮','M1130 指挥车','BTR-80 装甲车','防雷车','防雷车',
  '四驱车','挖掘机','无人地面车','飞毛腿导弹车','T-72 坦克','喀秋莎火箭炮','T-90M 坦克','M1A2 坦克','KA-52 直升机'
]

const id = n => Number.isInteger(n) && n >= 0 && n <= 2147483647 ? n : -1
const seat = (team, force) => `${team}:${force}`
const ref = r => id(r?.epoch) >= 0 && id(r.index) >= 0 ? `${r.epoch}:${r.index}` : null
const counters = () => ({downs:0, linked:0, hulls:0, deaths:0, losses:0, recovered:0})

// Window clocks and player ordinals are local to that process. Only an unambiguous
// force can receive a nickname; a changed occupant cannot be dated on the host.
function namesBySeat(rows, rosterRows, sides) {
  let stable
  for (const row of rosterRows.length ? rosterRows : rows) {
    if (row?.event !== 'roster' || row.available === false) continue
    if (row.seat_conflict || !Array.isArray(row.players)) return new Map()
    const snapshot = new Map(), occupants = new Map()
    for (const p of row.players) {
      const team = id(p?.team), force = id(p?.force)
      if (team < 0 || force < 0) continue
      if (p.local && row.local_seat?.length === 2 && (row.local_seat[0] !== team || row.local_seat[1] !== force)) return new Map()
      const side = row.sides?.[team], key = seat(team, force)
      const count = sides?.[team]?.forces ?? side?.forces ?? row.session_forces?.[team]
      const shared = count != null && (force >= count || count <= 1 ||
        (side && side.forces !== count) || (row.session_forces && row.session_forces[team] !== count))
      const name = typeof p.nickname === 'string' ? p.nickname.trim() : ''
      const duplicate = id(p.player) >= 0 && occupants.has(p.player)
      if (duplicate) snapshot.set(occupants.get(p.player), null)
      else if (id(p.player) >= 0) occupants.set(p.player, key)
      if (duplicate || shared || !name || side?.ai_slots?.includes(force) || snapshot.has(key)) snapshot.set(key, null)
      else snapshot.set(key, {team, force, name, count, player:p.player, seat:p.seat})
    }
    // A player ordinal is meaningful only within this one roster stream.
    stable ??= snapshot
    for (const [key, old] of stable) {
      const now = snapshot.get(key)
      if (!now || old.name !== now.name || old.player !== now.player || old.seat !== now.seat || old.count !== now.count) stable.delete(key)
    }
    if (!stable.size) return stable
  }
  const names = new Map()
  if (!stable) return names
  // Headless hosts know occupancy even without the lobby. A force must have
  // just one occupant in every snapshot that supplies this independent check.
  for (const row of rows) {
    if (row?.event !== 'occupancy' && !(row?.event === 'roster' && row.available === false)) continue
    for (const [key, {team, force, count}] of stable) {
      const side = row.sides?.[team], slots = side?.player_slots
      if (!Array.isArray(slots)) continue
      if ((count != null && side.forces !== count) || side.ai_slots?.includes(force) ||
          !slots.includes(force) || slots.indexOf(force) !== slots.lastIndexOf(force)) stable.delete(key)
    }
  }
  for (const [key, p] of stable) names.set(key, p.name)
  return names
}

function owner(team, force, ai, names) {
  if (team < 0 || force < 0) return '归属未知'
  const side = ['蓝方','红方'][team] ?? `阵营 ${team + 1}`
  if (ai) return `${side} AI ${force + 1}`
  return names.get(seat(team, force)) || `${side} ${force + 1} 号位`
}

function confirmed(r, source, victim) {
  if (r.attribution !== 'native' || !source || !victim || source.team === victim.team || source.unit === victim.unit) return false
  for (const a of [source, victim]) if (a.unit < 0 || a.team < 0 || a.force < 0) return false
  if (r.source_team != null && r.source_team !== source.team) return false
  if (r.victim_team != null && r.victim_team !== victim.team) return false
  if (r.source_record != null && (id(r.source_record) < 0 || r.source_record === r.victim_record)) return false
  return true
}

function sameUnit(a, b) {
  return a.unit === b.unit && a.team === b.team && a.force === b.force
}

// Resolve by unit first. If the capture attributed different native entries
// to one wreck, no attacker can be confirmed. For entries without a unit,
// reconcile only the counts, never infer a kill or unit from timing.
function hullEvidence(rows) {
  const claims = new Set(), contested = new Set(), overlap = new Set()
  const refs = new Set(), groups = new Map()
  for (const r of rows) {
    if (r?.event === 'end') break
    if (r?.event !== 'aar_hull') continue
    const key = ref(r)
    if (key && refs.has(key)) continue
    if (key) refs.add(key)
    const unit = id(r.victim?.unit)
    if (unit >= 0) {
      if (claims.has(unit)) contested.add(unit)
      claims.add(unit)
      continue
    }
    const team = id(r.victim_team), kind = id(r.victim_kind)
    const time = Number.isFinite(r.native_time) ? r.native_time : r.sim_time
    if (team < 0 || kind < 0 || !Number.isFinite(time)) continue
    const group = `${team}:${kind}`
    if (!groups.has(group)) groups.set(group, {native:[], observed:[]})
    groups.get(group).native.push({row:r, time})
  }
  if (groups.size) {
    const seen = new Set()
    for (const r of rows) {
      if (r?.event === 'end') break
      if (r?.event !== 'vehicle_loss' || !Number.isFinite(r.sim_time)) continue
      const unit = id(r.victim?.unit ?? r.unit)
      if (unit < 0 || claims.has(unit) || seen.has(unit)) continue
      seen.add(unit)
      groups.get(`${id(r.victim?.team)}:${id(r.victim?.kind)}`)?.observed.push(r.sim_time)
    }
    // Allow one second of polling skew. A sorted one-to-one sweep keeps the
    // observed victims plus only excess native losses, including same-tick ties.
    for (const {native, observed} of groups.values()) {
      if (!observed.length) continue
      observed.sort((a,b) => a - b)
      native.sort((a,b) => a.time - b.time)
      let i = 0
      for (const {row, time} of native) {
        while (observed[i] < time - 1) i++
        if (observed[i] <= time + 1) {
          overlap.add(row)
          i++
        }
      }
    }
  }
  return {claims, contested, overlap}
}

export function summarizeBattle(rows, rosterRows = []) {
  const begin = rows.find(r => r?.event === 'begin')
  const start = Number.isFinite(begin?.sim_time) ? begin.sim_time : 0
  const names = namesBySeat(rows, rosterRows, begin?.sides)
  const players = new Map(), units = new Map(), events = []
  const coverage = {down:0, downKnown:0, hull:0, hullKnown:0, death:0, linked:0, recovered:0}
  const seen = new Set(), wrecks = new Set(), activeDown = new Map()
  let duration = 0, complete = false

  const {claims, contested, overlap} = hullEvidence(rows)

  function actor(raw, row, vehicle) {
    if (!raw && !row) return null
    const team = id(raw?.team ?? row?.victim_team), force = id(raw?.force)
    const unit = id(raw?.unit ?? row?.unit)
    const ai = raw?.affiliation === 'ai' || begin?.sides?.[team]?.ai_slots?.includes(force)
    const name = owner(team, force, ai, names)
    const kindId = id(raw?.kind ?? row?.victim_kind)
    const kind = (raw?.category === 'vehicle' || vehicle) ? vehicles[kindId] ?? '未知载具' : soldiers[kindId] ?? '未知兵种'
    return {name, team, force, unit, kind}
  }

  function score(a, field) {
    if (a.team < 0 || a.force < 0) return
    const key = seat(a.team, a.force)
    if (!players.has(key)) players.set(key, {name:a.name, team:a.team, force:a.force, ...counters()})
    if (field) players.get(key)[field]++
    if (a.unit < 0) return
    const unitKey = `${key}:${a.unit}`
    let stat = units.get(unitKey)
    if (!stat) {
      stat = {...a, ...counters()}
      units.set(unitKey, stat)
    } else if (stat.kind !== a.kind && !stat.kind.split(' / ').includes(a.kind)) {
      stat.kind += ' / ' + a.kind
    }
    if (field) stat[field]++
  }

  for (const r of rows) {
    const native = r?.event === 'aar_down' || r?.event === 'aar_hull'
    if (!native && r?.event !== 'soldier_death' && r?.event !== 'soldier_recovered' && r?.event !== 'vehicle_loss' && r?.event !== 'end') continue
    const key = native ? ref(r) : null
    if (key && seen.has(key)) continue
    if (key) seen.add(key)
    const observed = Number.isFinite(r.sim_time) ? r.sim_time - start : 0
    const time = Math.max(0, native && Number.isFinite(r.native_time) ? r.native_time - start : observed)
    duration = Math.max(duration, observed, time)
    if (r.event === 'end') {
      complete = r.reason === 'ended'
      break
    }

    const hull = r.event === 'aar_hull' || r.event === 'vehicle_loss'
    if (hull && overlap.has(r)) continue
    const victim = actor(r.victim, r, hull)
    const unit = victim.unit
    if (hull && unit >= 0) {
      if (wrecks.has(unit) || (!native && claims.has(unit) && !contested.has(unit))) continue
      wrecks.add(unit)
    }
    const event = {time, type:'', source:null, victim, linked:false}
    events.push(event)
    if (native) {
      event.type = hull ? 'hull' : 'down'
      coverage[event.type]++
      const source = actor(r.source)
      if ((!hull || !contested.has(unit)) && confirmed(r, source, victim)) {
        coverage[event.type + 'Known']++
        event.source = source
        score(source, hull ? 'hulls' : 'downs')
      }
      score(victim, hull ? 'losses' : null)
      if (!hull && unit >= 0) activeDown.set(unit, {key, event})
    } else if (hull) {
      event.type = 'loss'
      coverage.hull++
      score(victim, 'losses')
    } else {
      const down = activeDown.get(unit)
      activeDown.delete(unit)
      if (r.event === 'soldier_recovered') {
        event.type = 'recovered'
        coverage.recovered++
        score(victim, 'recovered')
        continue
      }
      event.type = 'death'
      coverage.death++
      score(victim, 'deaths')
      // Death is observed independently. Only an explicit native reference in
      // this uninterrupted episode links it to an attacker, never a hit hint.
      const link = r.preceding_down
      if (!down?.key || down.key !== ref(link) || !down.event.source || !sameUnit(victim, down.event.victim)) continue
      if (link.source && !sameUnit(link.source, down.event.source)) continue
      event.source = down.event.source
      event.linked = down.event.linked = true
      coverage.linked++
      score(event.source, 'linked')
    }
  }
  events.sort((a,b) => a.time - b.time)
  return {started:typeof begin?.started === 'string' ? begin.started : '', duration, complete,
    players:[...players.values()], units:[...units.values()], events, coverage}
}
