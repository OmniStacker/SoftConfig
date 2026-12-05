# UU远程 去强制更新

网易 **UU远程（PC版）** 客户端会按本地程序版本号与服务端最新版比较，版本偏低就弹强制更新、不给用。
本目录的脚本把安装目录里 7 个主程序内嵌的版本号统一改成"同长度全 9"版本（例如 `4.39.1.1375` → `9.99.9.9999`），
服务端比对后视为更高版本，从而不再推强制更新。

## 文件

| 文件 | 用途 |
| --- | --- |
| `UURemoteDisableUpdate.ps1` | **本地版**：下载后右键「以管理员身份运行」，进入交互菜单 |
| `uu.ps1` | **远程一键入口**（MAS 风格）：`irm ... \| iex` 一条命令搞定 |

两个脚本最终进入的是**同一个菜单**，`uu.ps1` 只负责「检查环境 → 必要时提权 → 拉取本地版并启动」。

> `uu.ps1` 刻意写成**纯 ASCII、无 BOM、无 param 块**：这样既能 `irm | iex`，也能被另存为文件后直接运行
> （Windows PowerShell 5.1 会把无 BOM 文件按 ANSI 解码，含中文就会解析失败）。
> 代价是它的几行状态提示是英文的 —— 真正的界面（中文菜单、分步提示）全部由主脚本提供。

## 方式一：本地运行（推荐，最稳）

1. 下载 `UURemoteDisableUpdate.ps1`。
2. 右键 → **以管理员身份运行**。
3. 出现菜单：

```
  UU远程 · 去强制更新 / 恢复工具   v5
  纯本地操作：不联网、不上传、只改动安装目录内 7 个文件
----------------------------------------------------------------
  权限：管理员
  目录：C:\Program Files\Netease\GameViewer\bin
  状态：已禁用 0 个  ·  未处理 6 个  ·  无版本资源 1 个
----------------------------------------------------------------
  1) 一键禁用强制更新   （自动定位 → 预演 → 备份 → 执行）
  2) 一键恢复官方原版   （用 .bak 还原）
  3) 仅预演，看看会改什么（不修改任何文件）
  4) 更换 / 手工指定安装目录
  0) 退出
----------------------------------------------------------------
```

4. 选 `1` 即可。脚本按 5 步走，每步都有提示：

```
[1/5] 定位 UU远程 安装目录
[2/5] 校验目标文件            → 7/7 个目标文件齐全
[3/5] 预演分析（只读）        → 列出每个文件 4.39.1.1375 -> 9.99.9.9999
[4/5] 结束相关进程 → 自动备份(.bak) → 写入
[5/5] 校验结果                → 已禁用 6 个 / 未处理 0 个
```

> 选项 `1` 本身就是"确认"动作，中途不再二次询问；想先只看不改，用选项 `3`。

## 方式二：远程一键

在**管理员** PowerShell（或任意 PowerShell，脚本会自动申请提权）里执行：

```powershell
irm https://raw.githubusercontent.com/OmniStacker/SoftConfig/main/UURemote/uu.ps1 | iex
```

行为：
- 未提权 → 自动下载主程序到 `%TEMP%`，弹 UAC 申请提权，在**新窗口**里打开同一套菜单；
- 已提权 → 直接在当前窗口拉取并进入菜单。

> 为什么不直接 `irm .../UURemoteDisableUpdate.ps1 | iex`：该文件带 UTF-8 BOM，
> `iex` 不跳过 BOM，会把 `#Requires`、`param()` 当成命令名，**所有参数静默失效**。
> `uu.ps1` 是特意做的无 BOM、无 `param()` 的入口，专供 `irm | iex`。

## 校验（可选）

`uu.ps1` 与主程序都以 **LF** 存储在仓库里，`raw` 直接返回该字节流，可对照：

| 文件 | 大小 | SHA256 |
| --- | --- | --- |
| `UURemoteDisableUpdate.ps1` | 74,851 | `ACD3838F87511247671F6FD0EB0A4338F5E1484CDCCC01CEA6864A512F43BC85` |
| `uu.ps1` | 3,922 | `91FB31E308B69234F4A0A2D002AF875D91A5ACE6AFD0AEDD5161E56F7CFB9C72` |

```powershell
$u = 'https://raw.githubusercontent.com/OmniStacker/SoftConfig/main/UURemote/UURemoteDisableUpdate.ps1'
$f = "$env:TEMP\UURemoteDisableUpdate.ps1"
Invoke-WebRequest $u -OutFile $f
(Get-FileHash $f -Algorithm SHA256).Hash
```

> 用 `git clone`（`core.autocrlf=true`）检出的文件是 CRLF，哈希与上表不同，属正常。

## 参数（自动化 / 无人值守用）

平时用菜单即可，下面这些参数是给脚本化调用的，带上任一参数就不进菜单：

| 参数 | 说明 |
| --- | --- |
| `-DryRun` | 只分析，不写文件、不询问 |
| `-Yes` | 跳过交互确认，直接执行 |
| `-Restore` | 直接执行"恢复官方原版" |
| `-AllowPartial` | 允许在目标文件不全的目录上继续（默认要求 7/7） |
| `-InstallDir "路径"` | 指定安装目录，跳过自动探测 |
| `-SkipAdminCheck` | 跳过管理员检查（仅测试用） |
| `-NoPause` | 结束时不等待回车 |

```powershell
powershell -ExecutionPolicy Bypass -File .\UURemoteDisableUpdate.ps1 -DryRun
powershell -ExecutionPolicy Bypass -File .\UURemoteDisableUpdate.ps1 -Yes -NoPause
powershell -ExecutionPolicy Bypass -File .\UURemoteDisableUpdate.ps1 -Restore -Yes -NoPause
```

## 特点

- **不写死版本号**：从文件里解析当前版本再生成等长全 9 版本，官方升级到 4.49 / 5.x 仍可用。
- **两类版本号都改**：版本资源里的文本版本（ASCII + UTF-16）与数值版本（`VS_FIXEDFILEINFO`），后者才是程序内部比较时真正读的值。
- **多源探测安装目录**：注册表 App Paths、服务 `ImagePath`、卸载项（HKLM/HKCU × 32/64 位视图）、厂商键、运行中的进程、150 条常见路径、限深扫描；7 个文件齐全（7/7）才算合格。
- **只动自己的服务/进程**：若 `GameViewerService` 或同名进程不属于目标目录，直接跳过，避免误伤另一处安装。
- **安全兜底**：先改内存副本并全量核对，通过才落盘；落盘后核对失败自动用 `.bak` 还原。
- **幂等**：已是全 9 状态的文件计为"跳过"，可反复运行。
- **错误讲人话**：目录找不到、文件被占用、权限不足、没有备份、目标文件不全，都会给出可操作的建议，而不是抛异常堆栈。

## 注意事项

- **必须管理员权限**：修改 `Program Files` 需要提权，非提权运行会提示并退出（退出码 1）。
- **不要在本机 UU远程 会话里执行**：脚本会结束 `GameViewer.exe` / `GameViewerServer.exe` 等进程，
  而 UU远程 的远程会话正由这些进程承载 —— 在会话内运行会**把自己踢下线**。请用本地控制台、RDP、SSH 或物理机。
- 改写厂商已签名的程序会使**数字签名失效**，可能被安全软件启发式告警。
- 版本号被抬高后，**官方更新通道等于被关闭**（更新器 `Upgrade.exe` 也会被结束），之后的安全修复需要靠"一键恢复"还原后再手动升级。
- 请自行评估风险与合规性；本脚本仅用于个人学习与本地环境测试。
- 还原不删除 `.bak`，可反复还原；官方升级后若要再打补丁，`.bak` 只在缺失时才重新生成（避免覆盖最早的原始备份）。
