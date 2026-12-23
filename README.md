# 用豆包输入法，但不想看见豆姐的大头照怎么办？

很简单：**给她换张脸。**

更准确地说：豆包输入法任务栏右下角那个小头像，**根本不是你的账号头像**，而是焊死在程序文件图标资源里的固定图片。你在豆包里把账号头像换成猫、换成狗、换成二次元，任务栏那位豆姐依旧岿然不动——主打一个陪伴。

所以本工具是一把小小的撬棍：把你给的图片裁成合适尺寸，塞进 `tsf-oime*.dll` 的图标资源里，再把任务栏刷新一下，完事。

不想看了？双击还原脚本，豆姐还是你的豆姐。

| 之前 | 之后 |
| --- | --- |
| ![before](docs/before_icon.png) | ![after](docs/after_icon.png) |

（下图是实际换完后的任务栏效果）

![after](docs/after_tray.png)

## 快速上手（拖拽版）

1. 下载本仓库（`Code` → `Download ZIP`，解压到任意目录）。
2. 准备一张图（PNG / JPG 都行）。不是正方形也没关系，默认**从图片顶部裁出正方形**；想居中裁可以看下面的命令行用法。
3. 把你的图片**拖到 `Replace-DoubaoIcon.bat` 上**。
4. 弹出 UAC 时点「是」；资源管理器会闪一下重新加载，任务栏图标就换好了。
5. 反悔了？双击 `Restore-DoubaoIcon.bat`，按提示点 UAC 的「是」即可。

> 替换和还原都会重启一次资源管理器（任务栏），已打开的文件夹窗口可能会关闭，属于正常现象。

## 命令行用法

```powershell
# 替换（默认从顶部裁正方形）
powershell -NoProfile -ExecutionPolicy Bypass -File .\Replace-DoubaoIcon.ps1 -Image ".\avatar.png"

# 居中裁正方形
powershell -NoProfile -ExecutionPolicy Bypass -File .\Replace-DoubaoIcon.ps1 -Image ".\avatar.png" -Crop Center

# 还原
powershell -NoProfile -ExecutionPolicy Bypass -File .\Restore-DoubaoIcon.ps1
```

参数：

| 参数 | 说明 |
| --- | --- |
| `-Image` | 必填，新头像图片路径 |
| `-Crop` | `Top`（默认，顶部裁正方形）或 `Center`（居中裁正方形） |
| `-NoRestart` | 改完不重启资源管理器（自己手动重启或注销） |
| `-NoElevate` | 不自动请求管理员权限（自己已经是管理员时用） |
| `-BackupDir` / `-GeneratedDir` | 自定义备份目录 / 生成图片目录 |
| `-NoPause` / `-KeepWindowOpen` | 窗口停留相关（一般不用管） |

## 它到底动了什么

- 目标：`tsf-oime.dll`、`tsf-oime-core.dll`（x64 和 x86 各一份，分别在 `C:\Windows\System32`、`C:\Windows\SysWow64` 和 `C:\Program Files\DoubaoIME` 下），以及桌面状态栏的 `logo.png`。
- 图标资源：DLL 里 ID 为 100 的图标组，包含 16/20/24/32/40/48/64/128/256 共 9 个尺寸；脚本会读原始尺寸，用 `System.Drawing` 生成同样的多尺寸 PNG 图标再打包回去。
- 改资源的姿势：Win32 的 `BeginUpdateResourceW` / `UpdateResourceW` / `EndUpdateResourceW`。
- 旧文件备份在 `backup\`，并写入 `backup\manifest.json`；还原脚本按它恢复。
- 脚本会自动从注册表 `HKLM\SOFTWARE\DoubaoIme\VersionDir` 读取当前版本目录（读不到就取 `versions\` 下最新的），所以版本目录变了也能找到。

**没有碰**：账号系统、输入法引擎、键盘逻辑、联网功能。本工具纯本地，不收集任何数据。

## 常见问题

**更新后又变回豆姐了？**
正常的。自动更新会把程序文件换回官方版，再拖一次图片即可。

**为什么设置窗口里还是豆姐？**
这次只替换任务栏图标和桌面状态栏的 logo。设置窗口里的图标在 `.exe` / 皮肤资源里，想一起换的话欢迎 PR。

**会不会把输入法搞坏？**
只改图标资源，不改逻辑，且有备份和还原脚本。但改的是程序文件，理论上仍有风险，介意的话请先手动备份或不要用。

**Windows 会不会因为签名失效拦我？**
涉及的 DLL 数字签名会失效，Windows 一般照常加载（本工具在 Windows 11 + 豆包输入法 1.2.0.15 上验证过）。个别杀软可能因为“系统目录里的 DLL 被改过”而报警，这是改程序文件的通病；不舒服就还原。

**为什么默认从顶部裁？**
因为任务栏图标很小，脸通常在上半部分；当然你可以用 `-Crop Center`。

**源码/原理都在哪？**
就这两个 `.ps1` 文件（`Replace-DoubaoIcon.ps1` 约 400 行，`Restore-DoubaoIcon.ps1` 约 100 行），逻辑都在里面，没有编译产物。

## 环境

- Windows 10 / 11（x64），Windows PowerShell 5.1 或更高
- 需要管理员权限（UAC 确认）
- 仅针对豆包输入法（PC 版）验证过；输入法未来如果改了文件结构可能失效

## 许可

MIT（见 [LICENSE](LICENSE)）。
