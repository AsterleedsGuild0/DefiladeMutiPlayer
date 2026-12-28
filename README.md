# Defilade Dynamic Teams

想和好友玩 **4v4、5v5 或 8v8**？这个非官方 MOD 可以扩大《Defilade》前线和 RTS 遭遇战的私人房间，也能用机器人（BOT）补足人数。默认每队最多 8 人，房主可以改成 10 人。

**[下载最新版安装包](https://github.com/AsterleedsGuild0/DefiladeMutiPlayer/releases/latest)** · 适用于 Windows Steam 版 v0.1.277（Build 27690032）。4v4 及以上请所有玩家安装同一版本，通过好友邀请加入。

## 首次安装

1. 在下载页的 **Assets** 中下载 `DefiladeMultiPlayer-v版本号.zip`，不要选 `Source code`。安装包已含 DFL 加载器，无需另装 DefiladeSE。
2. 关闭游戏。在 Steam 库右键 Defilade → 管理 → 浏览本地文件，找到 `Defilade.exe`。
3. 将同目录的 `libgodotsteam.windows.template_release.x86_64.dll` 重命名为 `libgodotsteam.beforedfl.dll`。这是原版备份，请保留。**如果已有备份或 `dfl` 文件夹，请勿覆盖，先看下方更新说明。**
4. 解压安装包，把里面的 `dfl` 文件夹和 `libgodotsteam.windows.template_release.x86_64.dll` 放到 `Defilade.exe` 旁边，不要放进 `mods`。
5. 从 Steam 启动游戏。主菜单底部出现 `Dynamic Teams` 就说明加载成功。

## 和好友开一局

1. 进入「多人游戏」→「创建房间」，选择前线或 RTS 遭遇战。
2. 在「队伍」一栏点右箭头增加人数，点左箭头减少人数。选好规模后点「邀请好友」。
3. 需要机器人时，在对应队伍下方点「本方机器人」的左右箭头。两边的席位可以分别滚动，按钮固定在列表下方。

**RTS 无法开战？** 随机小图默认最多 4v4，中图 6v6，大图 10v10。限制按所选席位计算，空位也算。请换大图或减少每队人数。大规模对局仍属实验性，若缺少开局总部，请减少人数后重开。

## 房主改成 10v10

用记事本打开游戏目录中的 `dfl/dynamic_teams.json`，把 `"max_size": 8` 改为 `"max_size": 10`，保留其他设置。保存后退出旧房间并新建房间，再用箭头选到 10v10。无需重启游戏，好友也不用改配置。

`max_size` 可填 3–63 的整数，表示每队上限，不代表实际能稳定支持的人数。RTS 还受地图限制。

## 更新与卸载

- **更新本 MOD**：关闭游戏，备份 `dfl/dynamic_teams.json`，用新版 ZIP 中的 `dfl` 文件夹和 DLL 覆盖旧版，再恢复配置。不要再次重命名 DLL。
- **已有其他 DFL 插件**：不要覆盖已有加载器，也不要同时启用 `four_v_four`。联机提示版本不符时，先确认所有人使用同一份安装包。
- **卸载**：关闭游戏，移走 `dfl/plugins/dynamic_teams` 和 `dfl/dynamic_teams.json`。如果没有其他 DFL 插件，且确认原版备份完好，再移走 `dfl` 文件夹和安装包提供的 DLL，把备份改回原文件名。Steam 更新后若不确定文件版本，请用 Steam 验证游戏文件完整性。

## 构建发布包

开发者可用 Git 和 PowerShell 7 在仓库根目录运行 `pwsh -File .\package.ps1`，生成带加载器的 ZIP 并输出 SHA-256。

## 可选战报插件（实验性）

Battle Reports 单独打包，不在 Dynamic Teams 的安装包里。需要 PowerShell 7 和 Node.js。运行 `pwsh -File .\battle_reports\package.ps1`，关闭游戏后将 `battle_reports/archive/BattleReports-v*.zip` 内的 `dfl` 文件夹和 `BattleReports.html` 放到已有 DFL API 2 的游戏根目录。不要替换加载器或原有插件。

房主和希望接收战报的成员各自安装。插件默认通过游戏会话同步战斗事件，昵称由各端的本地名册补充。只想本机记录时，在 `dfl/plugins/battle_reports` 新建空文件 `LOCAL_ONLY`，重启游戏。放入空文件 `OFF` 可停用插件。Steam 多机同步仍待实测。

战后等几秒再退房，双击 `BattleReports.html`，从 `%APPDATA%\Godot\app_userdata\Defilade\battle_reports\rounds` 选择本局的 `host` 或 `received` 文件。没有收到完整结算时，请房主导出战报。导出的 HTML 可能包含玩家昵称，分享前请先确认。

## 许可

MIT。基于 [T Defilade Mods 的 four_v_four](https://github.com/Tr-st-n/T-Defilade-Mods/tree/1e32ee15feaec4dc143664135f4a7bb984679136/packages/4v4) 改编，保留原作者版权与许可。不包含游戏本体。
