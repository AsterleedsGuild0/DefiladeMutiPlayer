// A network report is already on the host clock. A window log can only
// supply its roster; never splice its events or elapsed time into this stream.
export function parseRound(text) {
  const rows = []
  const lines = text.replace(/^\uFEFF/, '').split('\n')
  for (const [i,line] of lines.entries()) {
    if (!line.trim()) continue
    let row
    try { row = JSON.parse(line) } catch {
      if (i === lines.length - 1) break // open JSONL writer
      throw new Error(`第 ${i+1} 行损坏，无法可靠统计。`)
    }
    if (!row || typeof row.event !== 'string' || !Number.isFinite(row.sim_time)) throw new Error(`第 ${i+1} 行不是战报事件。`)
    if (row.event === 'begin' && rows.length) throw new Error('文件包含多场战斗，请按局导入。')
    if (rows.at(-1)?.event === 'end') throw new Error('结算后仍有记录，请检查是否混入其他对局。')
    if (['begin','roster','occupancy','aar_down','aar_hull','soldier_death','soldier_recovered','vehicle_loss','end'].includes(row.event)) rows.push(row)
  }
  if (rows[0]?.event !== 'begin' || rows[0].schema !== 2 || !['host','client'].includes(rows[0].role)) throw new Error('请选择联机战报 JSONL，而非原版回放或运行日志。')
  return rows
}

export function pairRounds(texts) {
  const rounds = texts.map(parseRound)
  const host = rounds.find(r => r[0].role === 'host')
  if (!host) throw new Error('只有客户端观测，没有房主战果。请选择 rounds 目录的同步文件或房主原始记录。')
  if (rounds.length === 1) return [host, []]
  const win = rounds.find(r => r[0].role === 'client')
  if (rounds.length !== 2 || !win) throw new Error('一次只导入一局。旧版数据可同时选择房主和本机窗口两个文件。')
  const layout = r => r[0].sides?.map(s => s.forces).join(',')
  const dt = Date.parse(win[0].started) - Date.parse(host[0].started)
  // Legacy logs have no common UUID. Only allow an explicitly selected pair
  // with compatible layouts and start times. Never guess from newest files.
  if (!Number.isFinite(dt) || Math.abs(dt) > 180000 || !layout(host) || layout(host) !== layout(win)) throw new Error('窗口与主机开局时间或编制不一致，已拒绝合并。')
  return [host, win.filter(r => r.event === 'roster')]
}
