# DMC5 RE Tools

《鬼泣5》PC 版 [REFramework](https://github.com/praydog/REFramework) 工具集合。

## CombatLab 战斗观测

在虚空训练场实时查看动作与动画帧、按键时间、移动轨迹、镜头、碰撞体和 HitStop，支持冻结回看和 CSV 导出。无敌线索需要结合实际受击验证。独立弹体和部分武器判定未覆盖。

### 安装

1. 安装适用于《鬼泣5》的 REFramework，启动一次游戏后退出。
2. 下载 [CombatLab.lua](output/CombatLab/CombatLab.lua) 的原始文件，放入游戏目录下的 reframework/autorun/。只需这一个 Lua 文件。
3. 将 Windows 本机的 C:/Windows/Fonts/msyh.ttc 复制为游戏目录下的 reframework/fonts/CombatLab-CN.ttc，用于中文显示。仓库不分发字体。
4. 进入离线虚空训练场。按 Insert，展开 Script Generated UI → CombatLab 调整显示。

**F6** 显隐 · **F7** 清空缓存 · **F8** 导出 · **F9** 冻结采样 · **F10** 判定体

[完整使用说明](output/CombatLab/使用说明.md)

### 开发

修改 [源码模块](scripts/combat) 后，在仓库根目录使用 PowerShell 7 和 Lua 执行以下命令。请同时提交源码和重新生成的安装版。

~~~powershell
./scripts/combat/build.ps1
lua scripts/combat/check.lua
~~~

构建只更新 output/CombatLab/CombatLab.lua。模拟测试覆盖采样、动作切换、冻结回看和 CSV 导出。游戏版本更新后仍需实机核对。
