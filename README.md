# Defilade Dynamic Teams

为 Windows Steam 版 Defilade 的前线（Frontlines）和 RTS 遭遇战（Skirmish RTS）增加可配置的双队房间。保留原版特殊分队，默认可选到 8v8。仅面向好友邀请的私人房间。

## 安装

适配 v0.1.277，Steam Build 27690032。所有玩家安装相同版本，关闭游戏后在 PowerShell 中执行（需要 Git）：

```powershell
git clone https://github.com/azmiao/DefiladeMutiPlayer.git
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

## 卸载

关闭游戏，在相同目录执行 ` .\install.ps1 -Game $game -Uninstall`。若无其他 DFL 插件，会恢复原 DLL，并将设置保存在游戏目录的 `dfl.disabled-时间戳` 中。若 Steam 更新已替换 DLL，脚本会拒绝覆盖，避免还原过期文件。

## 许可

MIT。插件改编自 Tr-st-n 的 [four_v_four](https://github.com/Tr-st-n/T-Defilade-Mods/tree/1e32ee15feaec4dc143664135f4a7bb984679136/packages/4v4)，保留原作者版权与许可。非官方项目，不包含 Defilade 游戏文件。
