// Only the ledger's display fields cross into HTML. Filter keys are local ordinals.
export function renderReport(report) {
  const {players, units, events, coverage: c, duration, started, complete} = report
  const nonce = Array.from(globalThis.crypto.getRandomValues(new Uint8Array(16)), n => n.toString(16).padStart(2, '0')).join('')
  const esc = value => String(value).replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;').replaceAll("'", '&#39;')
  const two = n => String(n).padStart(2, '0')
  function clock(seconds, precise = false) {
    const ms = Math.round(seconds * 1000)
    return two(Math.floor(ms / 60000)) + ':' + two(Math.floor(ms / 1000) % 60) + (precise ? '.' + String(ms % 1000).padStart(3, '0') : '')
  }
  const playerKey = a => `${a.team}/${a.force}`
  const unitKey = a => `${playerKey(a)}/${a.unit}`
  const playerIds = new Map(players.map((p, i) => [playerKey(p), i]))
  const unitIds = new Map(units.map((u, i) => [unitKey(u), i]))
  const known = a => a && a.team >= 0 && a.force >= 0
  const playerId = a => known(a) ? playerIds.get(playerKey(a)) ?? '' : ''
  const unitId = a => a && a.unit >= 0 ? unitIds.get(unitKey(a)) ?? '' : ''
  const side = a => ['蓝方', '红方'][a.team] ?? '阵营未知'
  const number = a => a.unit >= 0 ? `#${esc(a.unit)}` : '编号未知'
  const kind = a => esc(a.kind || '单位未知')
  const owner = a => esc(a.name || '归属未知')
  const name = a => `<bdi class="name">${owner(a)}</bdi>`
  const displayName = a => a.name?.startsWith(side(a) + ' ') && /^(蓝方|红方) (AI \d+|\d+ 号位)$/.test(a.name) ? esc(a.name.slice(3)) : owner(a)
  const squad = a => `<span class="side">${side(a)}</span> <bdi class="name">${displayName(a)}</bdi>`
  const label = a => `<span class="serial">${number(a)}</span> ${kind(a)}`
  function follow(a, text) {
    const p = playerId(a), u = unitId(a)
    const team = a.team === 0 ? 'blue' : a.team === 1 ? 'red' : 'neutral'
    if (p === '' && u === '') return `<span class="${team}">${text}</span>`
    return `<button class="track ${team}" data-p="${p}" data-u="${u}" title="追踪${u === '' ? '指挥官' : '单位'}的交战记录">${text}</button>`
  }

  // An earlier attacker was itself destroyed by the owner of its previous target.
  // Require two distinct, fully attributed hull events, not just matching names.
  function counterstrike() {
    const shots = new Map()
    for (const e of events) {
      const {source, victim} = e
      if (e.type !== 'hull' || !known(source) || !known(victim) || source.team === victim.team) continue
      if (victim.unit >= 0) {
        const first = shots.get(`${unitKey(victim)}:${playerKey(source)}`)
        if (first && first.time < e.time) return [first, e]
      }
      if (source.unit >= 0) shots.set(`${unitKey(source)}:${playerKey(victim)}`, e)
    }
  }
  const leaders = metric => units.filter(u => u.unit >= 0 && u[metric] > 0).sort((a, b) => b[metric] - a[metric] || a.unit - b.unit).slice(0, 3)
  const shooters = leaders('downs'), hunters = leaders('hulls')
  function headline() {
    const pair = counterstrike()
    if (pair) {
      const [first, last] = pair, target = last.victim
      return `<small>交锋特写　/　反击</small><h2>${name(last.source)} 打了回来</h2>
        <p><time>${clock(first.time, true)}</time>　${name(first.source)} 的 ${label(first.source)} 击毁了${name(first.victim)}的 ${label(first.victim)}。<br>
        <time>${clock(last.time, true)}</time>　${name(last.source)} 的 ${label(last.source)} 击毁了这台 ${label(target)}。</p>
        ${follow(target, `回看 ${number(target)} 的交锋 →`)}`
    }
    const ace = hunters[0] ?? shooters[0]
    if (ace) return `<small>交锋特写　/　${ace.hulls ? '载具猎手' : '火力尖兵'}</small>
      <h2>${name(ace)} 的 ${label(ace)}</h2><p>这支单位击倒步兵 ${esc(ace.downs)} 次，其中 ${esc(ace.linked)} 次随后传来阵亡记录；另击毁载具 ${esc(ace.hulls)} 辆。</p>
      ${follow(ace, `回看 ${number(ace)} 的交锋 →`)}`
    return `<small>前线来电</small><h2>${events.length ? '战损有迹，火力来源待查' : '尚无交战记录'}</h2>
      <p>${events.length ? '目前没有可归到具体单位的战果。可在交战记录中查阅受击方与时间。' : '这份记录中没有可供复盘的事件，不能据此判断战况。'}</p>`
  }

  function rhythm() {
    const step = [1, 2, 5, 10, 15, 30, 60, 120, 300].find(n => duration <= n * 40) ?? Math.ceil(duration / 40)
    const bars = Array.from({length: Math.max(1, Math.ceil(duration / step))}, () => ({down: 0, hull: 0}))
    let peak = 0
    for (const {time, type} of events) {
      if (type !== 'down' && type !== 'hull' && type !== 'loss') continue
      const bin = bars[Math.min(bars.length - 1, Math.floor(time / step))]
      bin[type === 'down' ? 'down' : 'hull']++
      peak = Math.max(peak, bin.down + bin.hull)
    }
    const chart = peak && bars.map(({down, hull}, i) => {
      const h = down * 90 / peak, v = hull * 90 / peak
      return `<g><title>${clock(i * step)} 起：击倒 ${down}，载具损失 ${hull}</title><rect x="${10*i}" y="${100-h}" width="8" height="${h}"/><rect x="${10*i}" y="${100-h-v}" width="8" height="${v}" fill="#f38d61"/></g>`
    })
    return `<figure><figcaption>交火密度 <span>每 ${step} 秒 · 峰值 ${peak} 次</span></figcaption>
      ${peak ? `<svg viewBox="0 0 ${bars.length * 10} 100" preserveAspectRatio="none" role="img" aria-label="按时间堆叠的击倒与载具损失次数">${chart.join('')}</svg>` : '<p>暂无击倒或载具损失记录</p>'}
      <div class="axis"><time>00:00</time><span>击倒 ${esc(c.down)} 次</span><span>载具损失 ${esc(c.hull)} 辆</span><time>${clock(duration)}</time></div></figure>`
  }

  function standings() {
    if (!players.length) return '<p>暂无可比较的指挥官记录。</p>'
    const rows = players.slice().sort((a, b) => a.team - b.team || b.downs - a.downs || b.hulls - a.hulls)
    return `<table><thead><tr><th>指挥官</th><th>击倒</th><th>后亡</th><th>击毁</th><th>阵亡</th><th>损车</th><th>恢复</th></tr></thead>
      <tbody>${rows.map((p, i) => `<tr${i && rows[i-1].team !== p.team ? ' class="divider"' : ''}><th scope="row">${follow(p, squad(p))}</th>${['downs','linked','hulls','deaths','losses','recovered'].map(k => `<td>${esc(p[k])}</td>`).join('')}</tr>`).join('')}</tbody></table>`
  }
  function column(title, list, metric) {
    return `<div><h3>${title}</h3>${list.length ? list.map(a => `<div class="ace">${follow(a, `${squad(a)}<br>${label(a)}`)}<strong>${esc(a[metric])}</strong></div>`).join('') : '<p>暂无可归属战果</p>'}</div>`
  }
  function actor(a, missing) {
    return a ? follow(a, `${squad(a)} <span class="role">${label(a)}</span>`) : `<span class="muted">${missing}</span>`
  }
  const verbs = {down: '击倒', hull: '击毁', death: '阵亡', recovered: '恢复', loss: '载具损失'}
  function entry(e) {
    const missing = e.type === 'recovered' ? '不记救护者' : e.type === 'death' ? '未关联击倒' : '来源未知'
    const link = e.linked ? `<small>${e.type === 'death' ? '关联击倒' : '随后阵亡'}</small>` : ''
    return `<li class="log" data-type="${esc(e.type)}"${e.linked ? ' data-linked' : ''}><time>${clock(e.time, true)}</time><div>${actor(e.source, missing)}</div><b>${verbs[e.type]}${link}</b><div>${actor(e.victim, '受击方未知')}</div></li>`
  }
  const playerOptions = players.map(p => playerId(p) === '' ? '' : `<option value="${playerId(p)}">${side(p)} · ${displayName(p)}</option>`)
  const unitOptions = units.filter(u => u.unit >= 0).sort((a, b) => a.unit - b.unit).map(u => `<option value="${unitId(u)}" data-p="${playerId(u)}">${number(u)} ${kind(u)} · ${side(u)} ${displayName(u)}</option>`)
  const ratio = (n, total) => total ? `${esc(n)} / ${esc(total)}` : '无样本'
  return `<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; base-uri 'none'; form-action 'none'; script-src 'nonce-${nonce}'; style-src 'nonce-${nonce}'">
<title>${esc(started)} · Defilade 战地军报</title><style nonce="${nonce}">${reportStyle}</style></head>
<body><main id="top"><header>
  <div class="strip"><strong>DEFILADE　/　AFTER ACTION</strong><nav><a href="#score">战绩</a><a href="#timeline">交战记录 ↓</a></nav></div>
  <div class="mast"><h1>战地军报</h1><div>开局　<time>${esc(started || '时间未知')}</time><br>记录至　<time>${clock(duration, true)}</time></div><strong class="stamp${complete ? '' : ' partial'}">${complete ? '记录结束' : '记录未完'}</strong></div>
</header>
${complete ? '' : '<p class="warning">未见完整的结束记录。以下只统计已收到的事件，后续战果和损失可能缺失。</p>'}
<div class="spread front"><article>${headline()}</article>${rhythm()}</div>
<div class="spread boards" id="score">
  <section><h2><small>01</small> 双方战绩</h2>${standings()}
    <p class="note">后亡指击倒后能关联到阵亡的次数，已计入击倒。阵亡、损车和恢复都按己方统计；恢复不算救护战功。</p></section>
  <section><h2><small>02</small> 王牌单位</h2><div class="ranks">${column('击倒 · 次', shooters, 'downs')}${column('击毁 · 辆', hunters, 'hulls')}</div></section>
</div>
<p class="note">点指挥官或单位可追踪交锋。只有确认双方归属且阵营相对，才给出手方记战果。来源不明的损失仍列入记录。单位编号仅限本局。</p>
<section id="timeline" tabindex="-1"><h2><small>03</small> 交战记录</h2>
<div class="coverage"><b>归属核对</b><span>击倒 ${ratio(c.downKnown, c.down)}</span><span>载具击毁 ${ratio(c.hullKnown, c.hull)}</span><span>阵亡关联击倒 ${ratio(c.linked, c.death)}</span><span>恢复 ${esc(c.recovered)} 次</span></div>
<p class="note">以上为全场已确认数 / 记录数。时间从开局算起。阵亡行左侧是此前击倒该兵的单位，不代表补枪；载具损失若无击毁记录，不推定攻击者。</p>
<div id="filters">
  <select id="player" aria-label="指挥官"><option value="">全部指挥官</option>${playerOptions.join('')}</select>
  <select id="unit" aria-label="单位"><option value="">全部单位</option>${unitOptions.join('')}</select>
  <select id="role" aria-label="追踪方向"><option value="">攻受双方</option><option value="source">只看出手</option><option value="victim">只看受击与恢复</option></select>
  <select id="event" aria-label="事件类型"><option value="">全部事件</option>${Object.entries(verbs).map(([value, title]) => `<option value="${value}">${title}</option>`).join('')}<option value="linked">关联击倒与阵亡</option><option value="unknown">来源未知</option></select>
  <button id="clear">清除筛选</button>
</div>
<noscript>启用浏览器脚本后可筛选交战记录。</noscript>
<div class="pager"><output id="count" aria-live="polite">共 ${events.length} 条</output><a href="#top">回到报头 ↑</a></div>
<div class="log headings"><span>局内时间</span><span>出手方</span><span>事件</span><span>受击方</span></div>
<ol id="entries">${events.map(entry).join('')}</ol>
<p id="empty"${events.length ? ' hidden' : ''}>${events.length ? '没有匹配的交战记录，请更换或清除筛选。' : '未记录到交战事件。'}</p>
<div class="pager" id="pages" hidden><button id="prev">← 上一页</button><button id="next">下一页 →</button></div>
</section>
<footer>DEFILADE　/　战地军报　·　记录结束不代表胜负。<a href="#top">回到报头 ↑</a></footer>
</main><script nonce="${nonce}">(${followBattle.toString()})()<\/script></body></html>`
}

function followBattle() {
  const get = id => document.getElementById(id)
  const player = get('player'), unit = get('unit'), role = get('role'), type = get('event')
  const entries = Array.from(get('entries').children, row => ({
    row, source: row.children[1].firstElementChild.dataset, victim: row.children[3].firstElementChild.dataset
  }))
  const size = 40
  let matches = entries, start = 0
  function showPage() {
    const end = Math.min(start + size, matches.length)
    for (let i = start; i < end; i++) matches[i].row.hidden = false
    get('count').textContent = matches.length ? `${start + 1}–${end} / ${matches.length} 条` : '0 条'
    get('empty').hidden = matches.length !== 0
    get('pages').hidden = matches.length <= size
    get('prev').disabled = start === 0
    get('next').disabled = end === matches.length
  }
  function filter() {
    const p = player.value, u = unit.value, direction = role.value, event = type.value
    role.disabled = !p && !u
    const hit = a => (!p || p === a.p) && (!u || u === a.u)
    matches = entries.filter(({row, source, victim}) => {
      row.hidden = true
      if (event === 'linked') {
        if (!row.hasAttribute('data-linked')) return false
      } else if (event === 'unknown') {
        if (source.p || row.dataset.type === 'recovered') return false
      } else if (event && event !== row.dataset.type) return false
      return (direction !== 'victim' && hit(source)) || (direction !== 'source' && hit(victim))
    })
    start = 0
    showPage()
  }
  function selectPlayer(p, u = '') {
    player.value = p
    for (const option of unit.options) option.hidden = Boolean(p && option.value && option.dataset.p !== p)
    unit.value = u
    if (!u && !p) role.value = ''
    filter()
  }
  player.onchange = () => selectPlayer(player.value)
  unit.onchange = () => selectPlayer(player.value, unit.value)
  type.onchange = role.onchange = filter
  function focusLog() {
    get('timeline').focus({preventScroll: true})
    get('timeline').scrollIntoView()
  }
  document.addEventListener('click', e => {
    const actor = e.target.closest('.track')
    if (!actor && e.target.id !== 'clear') return
    type.value = role.value = ''
    selectPlayer(actor?.dataset.p || '', actor?.dataset.u || '')
    if (actor) focusLog()
  })
  function move(delta) {
    for (let i = start; i < Math.min(start + size, matches.length); i++) matches[i].row.hidden = true
    start += delta
    showPage()
    focusLog()
  }
  get('prev').onclick = () => move(-size)
  get('next').onclick = () => move(size)
  filter()
}

const reportStyle = `
*{box-sizing:border-box}
[hidden]{display:none!important}
:root{--ink:#202d29;--quiet:#58615a;--rule:#c7c4b4;--paper:#f8f5ea;--red:#a33d2a;--blue:#205e81;--serif:'Songti SC',STSong,SimSun,serif;--mono:Consolas,'SFMono-Regular',monospace}
body{margin:0;background:#e7e4d7;color:var(--ink);font:15px/1.62 'Microsoft YaHei UI','PingFang SC',sans-serif;overflow-wrap:anywhere}
main{width:min(1190px,100%);margin:auto;background:var(--paper);padding:22px clamp(18px,4vw,58px);box-shadow:0 0 45px #24281712}
h1,h2,h3,p,figure,ol{margin:0}
h1,h2{font-family:var(--serif);line-height:1.25}
h1{font-size:clamp(38px,5vw,62px);font-weight:900;letter-spacing:.12em}
h2{font-size:25px;margin-bottom:14px}
h3,small,.strip,.note,.headings,.pager,footer{font-size:13px}
small,.strip,time,.serial,td,.pager,strong{font-family:var(--mono);font-variant-numeric:tabular-nums}
small{color:var(--red);font-weight:bold;letter-spacing:.09em}
a,button{color:inherit;text-underline-offset:4px}
button,select{font:inherit;cursor:pointer;min-width:0}
button{border:0;background:none;padding:0;text-align:inherit;overflow-wrap:anywhere}
a:hover,.track:hover{color:var(--red);text-decoration:underline}
button:focus-visible,select:focus-visible,a:focus-visible{outline:3px solid #ca6a2e;outline-offset:2px}
.strip,.mast,.pager,.axis,figcaption,.ace,footer{display:flex;justify-content:space-between;gap:12px;align-items:center}
.strip{border-top:5px solid;border-bottom:1px solid;padding:6px 0;letter-spacing:.09em}
.strip strong:before{content:'';display:inline-block;vertical-align:middle;width:22px;height:12px;transform:skew(-22deg);background:repeating-linear-gradient(90deg,var(--red) 0 5px,transparent 5px 8px);margin-right:10px}
nav{display:flex;gap:24px}
.mast{padding:16px 0;border-bottom:4px double;gap:26px}
.mast div{margin-left:auto;color:var(--quiet);font-size:14px;text-align:right}
.stamp{color:#385e4c;border:4px double;transform:rotate(-4deg);font:700 18px var(--serif);letter-spacing:.1em;padding:5px 10px;white-space:nowrap}
.partial,.warning{color:var(--red)}
.warning{border-bottom:1px solid var(--rule);padding:7px 0;font-size:14px}
.spread{display:grid;grid-template-columns:minmax(0,1.27fr) minmax(0,1fr);gap:clamp(24px,3.6vw,50px);padding:24px 0}
.front{align-items:center;border-bottom:2px solid}
article h2{margin:7px 0 12px;font-size:clamp(26px,3.1vw,40px)}
article p{line-height:1.9}
article time{color:var(--red);font-weight:bold;font-size:14px}
article .track{color:var(--red);font-weight:bold;font-size:14px;margin-top:10px;border-bottom:1px solid}
figure{color:var(--paper);background:var(--ink);padding:16px 20px}
figcaption{font-weight:bold}
figcaption span,.axis{font-size:12px;font-weight:400}
figure svg{width:100%;height:105px;display:block;fill:#d6dec0;border-bottom:1px solid #afb6a9;margin:8px 0;background:repeating-linear-gradient(0deg,transparent 0 25px,#ffffff24 25px 26px)}
figure p{padding:30px 0;text-align:center}
.axis{gap:4px;flex-wrap:wrap}
.axis span:before{content:'';display:inline-block;width:8px;height:8px;background:#d6dec0;margin-right:5px}
.axis span+span:before{background:#f38d61}
.boards{padding-bottom:10px}
section h2 small{display:inline-block;vertical-align:middle;font-size:16px;border-right:1px solid;padding-right:10px;margin-right:5px}
table{width:100%;border-collapse:collapse;table-layout:fixed;font-size:16px}
th,td{text-align:right;border-bottom:1px solid var(--rule);padding:9px 2px}
thead th,h3{font-size:13px;border-block:1px solid var(--ink);padding:6px 0;color:var(--quiet)}
th:first-child{text-align:left;width:37%}
.divider th,.divider td{border-top:2px solid var(--ink)}
td:nth-child(2),td:nth-child(4){font-weight:bold}
td:nth-child(3){color:var(--quiet)}
.blue{--color:var(--blue)}.red{--color:var(--red)}
.side{font-size:12px;white-space:nowrap;color:var(--color,var(--quiet));border-left:4px solid;padding-left:5px;margin-right:3px}
.name{font-weight:bold}
.note,.muted,footer,.role{color:var(--quiet)}
.note{margin-top:9px}
.ranks{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:20px}
.ace{gap:6px;padding:7px 0;border-bottom:1px solid var(--rule);font-size:14px}
.ace strong{font-size:22px}
.ace:first-of-type strong{color:var(--red)}
.ranks p{font-size:14px;padding-top:12px}
#timeline{border-top:4px double;margin-top:24px;padding-top:20px;outline:0}
.coverage{display:flex;flex-wrap:wrap;gap:6px 24px;font-size:14px}
#filters{display:grid;grid-template-columns:1.25fr 2fr 1fr 1.1fr auto;gap:8px;margin:16px 0 8px;background:var(--ink);padding:12px}
select,#clear,.pager button{font-size:14px;padding:8px;background:var(--paper);color:var(--ink);border:1px solid var(--ink);border-radius:0}
#clear{background:none;border-color:var(--rule);color:var(--paper);text-align:center}
#clear:hover,.pager button:enabled:hover{color:var(--ink);background:#f1bd8b}
button:disabled{opacity:.45;cursor:default}
.pager{padding:8px 0}
.log{display:grid;grid-template-columns:96px minmax(0,1fr) 92px minmax(0,1fr);gap:14px;align-items:center;padding:10px 8px;border-bottom:1px solid var(--rule)}
.headings{border-block:1px solid;padding-block:6px;font-weight:bold}
.log>:nth-child(3){text-align:center}
#entries{list-style:none;padding:0}
.log time,.serial{font-size:14px}
.log small{display:block;font-size:12px;letter-spacing:0}
.log b{font-size:14px}
.log[data-type=hull] b,.log[data-type=loss] b{color:var(--red)}
.log[data-type=recovered] b{color:#2e6849}
.log:nth-child(even){background:#30260c05}
.log:hover{background:#eae5d6}
.role{display:block;font-size:14px}
#empty{text-align:center;padding:30px 0}
footer{border-top:2px solid;margin-top:18px;padding-top:14px}
@media(max-width:940px){
  .boards{grid-template-columns:1fr}
  #filters{grid-template-columns:repeat(6,minmax(0,1fr))}
  #filters>*{grid-column:span 2}
  #player,#unit{grid-column:span 3}
}
@media(max-width:740px){
  .spread{grid-template-columns:1fr;gap:18px;padding:18px 0}
  .mast{flex-wrap:wrap;gap:10px;justify-content:space-between}
  .mast div{order:3;width:100%;text-align:left;font-size:13px}
  .mast br{display:none}.mast time{margin-right:12px;display:inline-block}
  .strip{letter-spacing:0;font-size:11px}nav{gap:10px}.strip strong:before{display:none}
  .stamp{font-size:15px;padding:4px 6px}
  figure{padding:12px}
  .log{grid-template-columns:repeat(2,minmax(0,1fr));gap:6px 12px;font-size:14px;padding:10px 4px}
  .log time{grid-area:1/1}.log b{grid-area:1/2;text-align:right!important}.log small{display:inline;margin-left:6px}
  .headings>:nth-child(odd){display:none}
  .log>div:last-child,.headings>:last-child{text-align:right}
  .coverage{gap:5px 14px}
  .coverage b{width:100%}
  .ranks{gap:12px}
  #filters{padding:8px;gap:5px}
  #filters>*{font-size:13px;padding:9px 2px}
  th:first-child{width:33%}thead th{font-size:12px}tbody th,td{font-size:14px}
  footer a{flex-shrink:0}
}
@media(max-width:420px){
  main{padding:10px 12px}.mast br{display:block}
  .strip nav a:first-child{display:none}
  th .side,.ace .side{display:block}
  .ace strong{font-size:18px}
  #filters{grid-template-columns:repeat(2,minmax(0,1fr))}
  #filters>*{grid-column:span 1}
  #player,#unit,#clear{grid-column:span 2}
}
@media print{
  body,main{background:white;box-shadow:none;padding:0}
  nav,#filters,.pager,footer a,article button{display:none}
  figure{print-color-adjust:exact}
  .log,.ace,tr{break-inside:avoid}
}
`
