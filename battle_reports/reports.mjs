import {mkdirSync,readFileSync,readdirSync,statSync,writeFileSync} from 'node:fs'
import {basename,join} from 'node:path'
import {fileURLToPath} from 'node:url'
import {pairRounds} from './rounds.mjs'
import {summarizeBattle} from './ledger.mjs'
import {renderReport} from './report-page.mjs'

const files = process.argv.slice(2)
if (!files.length) {
  const dir = join(process.env.APPDATA, 'Godot','app_userdata','Defilade','battle_reports','rounds')
  const recent = readdirSync(dir).filter(f=>f.endsWith('.jsonl')).map(f=>join(dir,f))
    .map(path=>({path,time:statSync(path).mtimeMs})).sort((a,b)=>b.time-a.time)
  if (!recent.length) throw new Error('尚无本地或房主同步的战报。')
  files.push(recent[0].path)
}
const [rows,roster] = pairRounds(files.map(f=>readFileSync(f,'utf8')))
const report = summarizeBattle(rows,roster)
const dir = fileURLToPath(new URL('archive/attributed/',import.meta.url))
mkdirSync(dir,{recursive:true})
const target = join(dir,basename(files[0],'.jsonl')+'.html')
writeFileSync(target,renderReport(report))
console.log(target,report.complete ? '已结算' : '未见完整结算',report.coverage)
