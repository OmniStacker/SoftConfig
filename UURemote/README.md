# UU远程 去强制更新

网易 **UU远程（PC版）** 客户端会按本地程序版本号与服务端最新版比较，版本偏低就弹强制更新、不给用。
本目录的脚本把安装目录里 7 个主程序内嵌的版本号统一改成"同长度全 9"版本（例如 `4.39.1.1375` → `9.99.9.9999`），
服务端比对后视为更高版本，从而不再推强制更新。

## 文件

| 文件 | 说明 |
| --- | --- |
| `UURemoteDisableUpdate.ps1` | 主脚本，Windows PowerShell 5.1 及以上 |

## 使用方法

1. 正常安装官方 UU远程（不建议在远程会话进行中操作）。
2. 右键 `UURemoteDisableUpdate.ps1` → **以管理员身份运行**。
3. 脚本会先**自动探测安装目录**并做**只读分析**，列出每个文件将要改动的内容。
4. 确认无误后输入 `y` 回车，才会真正停服务、备份 `.bak` 并写入。
5. 取消（输入 `n` 或直接回车）则一个字节都不会改。

## 远程拉取执行（从 GitHub 直接跑）

在**已提权**的 PowerShell 里执行。这里有两个坑必须先处理：文件带 UTF-8 BOM，且 `param()` 必须是首语句。

先看计划（只读，不写任何文件）：

```powershell
$u = 'https://raw.githubusercontent.com/OmniStacker/SoftConfig/main/UURemote/UURemoteDisableUpdate.ps1'
& ([scriptblock]::Create((Invoke-RestMethod $u).TrimStart([char]0xFEFF))) -DryRun
```

确认无误后正式执行（`-Yes` 跳过交互确认，`-NoPause` 避免结尾等回车）：

```powershell
& ([scriptblock]::Create((Invoke-RestMethod $u).TrimStart([char]0xFEFF))) -Yes -NoPause
```

还原官方原版：

```powershell
& ([scriptblock]::Create((Invoke-RestMethod $u).TrimStart([char]0xFEFF))) -Restore -Yes -NoPause
```

> **`TrimStart([char]0xFEFF)` 不能省，也不要用 `irm $u | iex`。**
> GitHub raw 返回的内容以 BOM(U+FEFF) 开头，`Invoke-Expression` / `[scriptblock]::Create`
> 会把它当成首行标记的一部分，导致 `#Requires` 被当作命令名（`CommandNotFoundException`），
> 进而 `param()` 不再是首语句、同样报错 —— **结果是所有参数静默失效**：
> `-DryRun`、`-Restore`、`-Yes` 全部被忽略，脚本按默认行为跑到确认环节。
> `[System.Management.Automation.Language.Parser]::ParseInput` 能正确跳过 BOM，所以静态解析看不出这个问题，只有真正 `iex` 时才暴露。

### 更稳妥：先落地、校验后再跑

```powershell
$u = 'https://raw.githubusercontent.com/OmniStacker/SoftConfig/main/UURemote/UURemoteDisableUpdate.ps1'
$f = "$env:TEMP\UURemoteDisableUpdate.ps1"
Invoke-WebRequest $u -OutFile $f
(Get-FileHash $f -Algorithm SHA256).Hash      # 应为 39043A57C49D50542036C113A110A53CEA66ADA5D065EB0C20640335023F2C57
powershell -ExecutionPolicy Bypass -File $f -DryRun
```

- 上述哈希对应**仓库内 LF 存储**的版本；用 `git clone` 检出（`core.autocrlf=true`）得到的是 CRLF 版本，哈希不同，属正常。
- 本机执行策略若为 `Restricted`（Windows 客户端默认），直接 `.\UURemoteDisableUpdate.ps1` 会报
  `cannot be loaded because running scripts is disabled`，改用 `powershell -ExecutionPolicy Bypass -File ...`
  或 `Set-ExecutionPolicy -Scope Process Bypass` 即可；`Invoke-WebRequest` 下载的文件不带 Mark-of-the-Web，无需 `Unblock-File`。
- 若再套一层引号（`ssh 主机 powershell -Command "..."`、计划任务等），URL 请用**单引号**，
  否则外层双引号会在传参时被剥掉，命令里只剩裸 URL 而报 `CommandNotFoundException`；复杂场景可直接用 `-EncodedCommand`。

## 参数

| 参数 | 说明 |
| --- | --- |
| `-DryRun` | 只做分析，不写文件、不询问确认 |
| `-Yes` | 跳过交互确认，直接执行（无人值守用） |
| `-AllowPartial` | 允许在目标文件不全的目录上继续（默认要求 7/7 齐全） |
| `-Restore` | 用 `.bak` 备份还原成官方原版（同样先分析再确认） |
| `-InstallDir "路径"` | 手动指定安装目录 |
| `-SkipAdminCheck` | 跳过管理员检查（仅测试用） |
| `-NoPause` | 结束时不等待回车 |

示例：

```powershell
# 只看会改什么
.\UURemoteDisableUpdate.ps1 -DryRun

# 自动探测 + 分析 + 确认后执行
.\UURemoteDisableUpdate.ps1

# 已确认过计划，直接执行
.\UURemoteDisableUpdate.ps1 -Yes

# 还原官方原版
.\UURemoteDisableUpdate.ps1 -Restore
```

## 特点

- **不写死版本号**：从文件里解析当前版本再生成等长全 9 版本，官方升级到 4.49 / 5.x 仍可用。
- **改动覆盖两类版本号**：版本资源里的文本版本（ASCII + UTF-16）与数值版本（`VS_FIXEDFILEINFO`），后者才是程序内部比较时真正读的值。
- **多源探测安装目录**：注册表 App Paths、服务 `ImagePath`、卸载项（HKLM/HKCU × 32/64 位视图）、厂商键、运行中的进程、150 条常见路径、限深扫描。
- **7/7 验收**：所选目录必须同时存在全部 7 个目标文件，否则列出缺失项并拒绝，不会悄悄改错目录。
- **安全兜底**：先改内存副本并全量核对，通过才落盘；落盘后核对失败会自动用 `.bak` 还原。
- **幂等**：已是全 9 状态的文件计为"跳过"，可反复运行。

## 注意事项

- **必须管理员权限**：非提权运行只会打印提示并退出（退出码 1）。
- **不要在本机 UU远程 会话里执行**：脚本执行阶段会结束 `GameViewer.exe` / `GameViewerServer.exe` 等进程，
  而 UU远程 的远程会话正是由这些进程承载 —— 在会话内运行会**立刻把自己踢下线**。
  请在本地控制台，或用 RDP / SSH / 物理机等其它通道执行。
- 远程、无人值守场景请加 `-Yes -NoPause`，否则会卡在两处交互：执行确认、结尾等回车。
- 改写厂商已签名的程序会使**数字签名失效**，可能被安全软件启发式告警。
- 版本号被抬高后，**官方更新通道等于被关闭**（更新器 `Upgrade.exe` 也会被结束），之后的安全修复需要靠 `-Restore` 还原后再手动升级。
- 请自行评估风险与合规性；本脚本仅用于个人学习与本地环境测试。
- 还原不删除 `.bak`，可反复还原；升级官方版本后若要再打补丁，`.bak` 只有在缺失时才会重新生成（避免覆盖最早的原始备份）。

