import {readFileSync,writeFileSync} from 'node:fs'

// Keep the CLI and the offline picker on the same parser, counters and page.
function embed(file, entry) {
  const src = readFileSync(new URL(file,import.meta.url),'utf8')
  return `const ${entry}=(()=>{${src.replace(/^export /gm,'').replace(/<\/script/gi,'<\\/script')}\nreturn ${entry}})();`
}

function picker() {
  const choose = document.querySelector('input')
  const status = document.querySelector('output')
  const save = document.querySelector('a')
  const preview = document.querySelector('iframe')
  let url = '', ticket = 0
  choose.addEventListener('change',async () => {
    const n = ++ticket
    save.hidden = preview.hidden = true
    if (url) URL.revokeObjectURL(url)
    const files = Array.from(choose.files)
    status.textContent = '正在本机读取…'
    try {
      if (files.length < 1 || files.length > 2) throw new Error('请选择一场战报；旧版可另选同局窗口日志。')
      const texts = await Promise.all(files.map(f=>f.text()))
      if (n !== ticket) return
      const report = summarizeBattle(...pairRounds(texts))
      url = URL.createObjectURL(new Blob([renderReport(report)],{type:'text/html;charset=utf-8'}))
      save.download = 'Defilade-'+report.started.replace(/[^\dT-]/g,'-')+'.html'
      save.href = preview.src = url
      save.hidden = preview.hidden = false
      status.textContent = (report.complete ? '已读到对局结算。' : '未读到完整结算，仅展示已采集事件。')+'导出的战报包含玩家昵称，分享前请确认。'
    } catch (err) {
      status.textContent = '无法导入：'+err.message
    }
  })
}

writeFileSync(process.argv[2], `<!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; frame-src blob:; img-src data:; base-uri 'none'; form-action 'none'">
<title>战报生成器 · Defilade</title><style>
*{box-sizing:border-box}body{color:#ebe9dd;background:#111c20;font:16px/1.6 system-ui,sans-serif;margin:0}main{max-width:1120px;padding:26px 5vw;margin:auto}small{color:#c8ae73;letter-spacing:.2em}h1{font-size:26px;margin:4px 0}code{overflow-wrap:anywhere;color:#a0dbcb;user-select:all}p,output{font-size:14px;color:#b9c8cb}input{max-width:100%;padding:4px 0}input::file-selector-button,a{color:#102529;background:#c5e0d6;padding:9px 18px;border-radius:3px;border:0;text-decoration:none;font-weight:bold;cursor:pointer}a{background:#ebc683}output{display:block;margin:10px 0;min-height:1em}iframe{width:100%;height:86vh;border:none}details{margin:1em 0}summary{cursor:pointer;color:#ebc683;font-size:14px}
</style><main><small>DEFILADE　/　BATTLE REPORTS　0.1.0</small><h1>把这一局带回去</h1>
<p>选择本局的 <b>.jsonl</b> 文件。数据只在本机处理，生成的 HTML 可直接发给队友。<br><code>%APPDATA%\\Godot\\app_userdata\\Defilade\\battle_reports\\rounds</code></p>
<input type="file" multiple accept=".jsonl" aria-label="选择本局战报"> <a hidden download>保存单场战报</a><output aria-live="polite"></output>
<details><summary>安装、同步与旧版采集</summary><p>先退出游戏。需要已安装的 DFL API 2（例如 Dynamic Teams 1.1.3 随附的版本）。将压缩包内的 dfl 文件夹合并到游戏根目录，确认存在 dfl/plugins/battle_reports/plugin.json。无需替换 DLL、修改 Dynamic Teams 或安装 DefiladeSE。退出游戏后，在 battle_reports 插件目录放入空文件 OFF 可停用；放入 LOCAL_ONLY 只采集本机，不同步。</p><p>房主开房后，有插件的成员会自动订阅。未安装者无需操作。房主文件名带 host，成员文件名带 received。战后等几秒再退房；未收到结算不能认作整局。没有收到同步文件时，请房主直接导出分享。昵称来自本机名册，不在战果通道传输；不确定归属的席位不会猜名字。</p><p>旧采集器：在 coop_diagnostics/battles 同时选中同一局的 worker 和 window 文件。仅可使用匹配的本机窗口补昵称，切勿跨局混用。</p></details></main>
<iframe title="单场战报预览" sandbox="allow-scripts" hidden></iframe><script type="module">
${embed('rounds.mjs','pairRounds')}
${embed('ledger.mjs','summarizeBattle')}
${embed('report-page.mjs','renderReport')}
(${picker.toString()})();</script></html>`)
