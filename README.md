# Defilade Dynamic Teams

为 Windows Steam 版 Defilade 的前线（Frontlines）和 RTS 遭遇战（Skirmish RTS）增加可配置的双队房间。保留原版特殊分队，默认可选到 8v8。仅面向好友邀请的私人房间。

## 下载与安装

[下载完整 ZIP（GitHub Releases）](https://github.com/AsterleedsGuild0/DefiladeMutiPlayer/releases/latest)。在 **Assets** 中选择 `DefiladeMultiPlayer-v版本号.zip`，不要下载 `Source code`。已包含 DFL 加载器，无需 Git、PowerShell 或 DefiladeSE。

适配 Windows Steam v0.1.277（Build 27690032）。4v4 及以上房间的所有玩家都需要安装相同版本。

1. 关闭游戏。在 Steam 库中右键 Defilade → 管理 → 浏览本地文件，找到 `Defilade.exe` 所在目录。
2. **仅首次安装**：把该目录中的 `libgodotsteam.windows.template_release.x86_64.dll` 重命名为 `libgodotsteam.beforedfl.dll`，保留在原目录。加载器需要这个确切文件名。若已有备份或 `dfl` 目录，先停止，切勿覆盖原版备份。
3. 解压 ZIP，将里面的 `dfl` 文件夹和 `libgodotsteam.windows.template_release.x86_64.dll` 放到 `Defilade.exe` 旁边，不要放进 `mods`。
4. 从 Steam 启动，确认主菜单底部出现 `Dynamic Teams`。创建私人房间，在「队伍」中继续切换至 4v4 或更大规模。

**更新本 MOD**：关闭游戏，保留原版备份，不再重命名 DLL。先另存 `dfl/dynamic_teams.json`，覆盖安装新包后恢复配置。已有本项目脚本安装的同版本无需重复安装。其他 DFL 用户请勿直接覆盖已有加载器或同时启用 `four_v_four`。独立的 DefiladeSE 和 `mods` 目录无需修改。

### 可选：从源码安装（需要 Git）

```powershell
git clone https://github.com/AsterleedsGuild0/DefiladeMutiPlayer.git
cd DefiladeMutiPlayer
$game = 'E:\SteamLibrary\steamapps\common\Defilade'
.\install.ps1 -Game $game
```

安装器从 [T Defilade Mods 0.7.1](https://github.com/Tr-st-n/T-Defilade-Mods/tree/1e32ee15feaec4dc143664135f4a7bb984679136) 获取 DFL 加载器，检查 DLL 指纹后将原 GodotSteam DLL 备份为 `libgodotsteam.beforedfl.dll`，安装代理 DLL 和 `dfl` 目录。不改 EXE、PCK、DefiladeSE 或其 `mods` 目录。已有其他 DFL 安装时脚本会停止；不要同时启用上游 4v4 插件。更新本项目后重新运行安装命令，保留已有配置。

## 房主改成 10v10

编辑游戏目录下的 **`dfl/dynamic_teams.json`**，不是仓库中的模板。保存为 UTF-8：

```json
{
  "team": {
    "max_size": 10
  }
}
```

退出旧房间并新建私人房间，无须重启游戏。在「队伍」选项从 3v3 继续切换到需要的规模，再通过 Steam 邀请好友。上限不是默认选中值。双方席位列表可独立滚动。加入者读取房主上限，不改本地文件；扩容房间检查插件版本及文件一致性，不检查其他 DefiladeSE 模组。

`max_size` 为 3–63 的整数，格式错误沿用上次有效值，首次无效时使用 8。63 是 AI 位掩码的保护边界，**不是实测可玩人数**。大厅人数、Steam 成员上限和实际战斗承载力不同。大规模联机、地图出生位置、经济及战斗同步均属实验性，未验证满员开战。遇到版本不匹配或加载失败，查看 `%APPDATA%\Godot\app_userdata\Defilade\dfl.log`。

## RTS 开局基地容量

房主选择的双队规模超过地图上限时，开始按钮会提示换图或减少席位。按所选规模计算，包括空位；不改变原版 1v1–3v3、特殊分队或前线模式。保留游戏原生的动态基地选址、地形检查和建造间距，不在开局后移动基地。

随机图默认每队小图 4、中图 6、大图 10。8v8 和 10v10 请选大图；1.5 km 随机图实测两种规模都出现过一方少生成一座基地。可在房主配置的 `map` 对象中分别设置 `small_max_team_size`、`medium_max_team_size`、`large_max_team_size`（整数 3–63），同时受 `team.max_size` 限制。旧配置不必更新。沙漠、沙漠河流、苏联城市按中图，真实秋季按大图，工业镇等其他地图保守按小图。东线村庄 460/600/860 米分别限制为 3/3/4，1680/2240 米按中图/大图。

地图限制不保证每个种子都有足够平地。扩容 RTS 开局缺总部时，MOD 按初始工程车识别缺失的军队，先按原间距扩大选址搜索，再尝试 160、140、120 米。只在补建期间调整己方基地间距，不移动已有总部，不改变之后的建造规则。仍缺总部时请更换地图或减少人数。可查看 `dfl.log` 或 `dfl_battle.log` 中的 `Restored HQ` 和 `Missing starting HQs`。

## 卸载

关闭游戏。若还有其他插件使用 DFL，只移除 `dfl/plugins/dynamic_teams` 和 `dfl/dynamic_teams.json`，保留加载器及备份。

- **ZIP 手动安装**：确认原版备份仍在，移走 `dfl` 目录和本包的代理 DLL，将 `libgodotsteam.beforedfl.dll` 改回 `libgodotsteam.windows.template_release.x86_64.dll`。
- **脚本安装**：执行 `.\install.ps1 -Game $game -Uninstall`。

如果 Steam 更新已替换 DLL，或不确定哪个文件是原版，不要覆盖新版 DLL；移走本 MOD 后通过 Steam 验证游戏文件完整性。

## 构建发布包

在仓库根目录用 PowerShell 7 运行 `pwsh -File .\package.ps1`（需要 Git）。脚本下载固定版本的 DFL，校验代理 DLL，输出 ZIP 及 SHA-256。无需本地安装游戏。

## 许可

MIT。插件改编自 Tr-st-n 的 [four_v_four](https://github.com/Tr-st-n/T-Defilade-Mods/tree/1e32ee15feaec4dc143664135f4a7bb984679136/packages/4v4)，保留原作者版权与许可。非官方项目，不包含 Defilade 游戏文件。
