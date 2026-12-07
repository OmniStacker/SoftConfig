# UU远程 去强制更新

客户端会拿本地版本号和服务端比对，版本低就弹强制更新。本目录脚本把安装目录里 7 个主程序内嵌的版本号改成
「同长度全 9」版本（`4.48.0.5446` → `9.99.9.9999`），服务端视为更高版本，不再推更新。

---

## 用法（在线版）

管理员 PowerShell 里执行一条：

```powershell
irm https://raw.githubusercontent.com/OmniStacker/SoftConfig/main/UURemote/UURemoteDisableUpdate-Online.ps1 | iex
```

不是管理员也没关系，会自动弹 UAC 提权。进去后选 `1` 即可。

## 开始前

1. 装 **≤ 4.48.0** 的旧版；安装结束提示「重启更新 / 关闭应用」时选 **关闭应用**。
2. 若客户端启动时提示 **「此应用的一部分已被阻止」**，说明 Windows 11 的智能应用控制开着：

   ```
   设置 → 隐私和安全性 → Windows 安全中心 → 应用和浏览器控制 → 智能应用控制 → 关闭
   ```

   关掉后重新跑一次命令。

> 脚本只会**检测并提示**这一步，不会替你改系统设置。该开关关闭后无法再从设置界面打开。

## 本地版（仅当在线版不可用时）

网络受限、拉不到 GitHub 时：下载 `UURemoteDisableUpdate-Local.ps1` → 右键 **以管理员身份运行**。
功能与在线版完全一致（在线版本身也是拉取它来运行）。

---

## 文件

| 文件 | 角色 | 编码 |
| --- | --- | --- |
| `UURemoteDisableUpdate-Online.ps1` | 在线入口：检查环境 → 必要时提权 → 拉取主程序并启动 | 纯 ASCII、无 BOM |
| `UURemoteDisableUpdate-Local.ps1` | 主程序：完整功能与中文菜单 | UTF-8 with BOM |

编码不同不是随意的：`Online` 要被 `irm \| iex` 执行，带 BOM 会让 `iex` 把 `#Requires`/`param()` 当成命令名、参数全部失效；
`Local` 作为文件执行，PS 5.1 会把无 BOM 文件按 ANSI 解码导致中文解析失败。

## 校验

| 文件 | 字节 | SHA256 |
| --- | ---: | --- |
| `UURemoteDisableUpdate-Online.ps1` | 3,960 | `4FB3A91E57AC65CDF6B58CCDD6317B5B2DC71C1CFE8332E33C095372B9541605` |
| `UURemoteDisableUpdate-Local.ps1` | 78,510 | `8EFA3632ACCC818DE8877769E78CD9F4A518FA9A2B5490F72158A09E8C3C625F` |

```powershell
(Get-FileHash "$env:TEMP\UURemoteDisableUpdate-Local.ps1" -Algorithm SHA256).Hash
```

> `git clone`（`core.autocrlf=true`）检出的是 CRLF，哈希与上表不同，属正常。

## 参数（自动化用，平时不必）

| 参数 | 说明 |
| --- | --- |
| `-DryRun` | 只分析，不写文件 |
| `-Yes` | 跳过交互确认 |
| `-Restore` | 直接还原官方原版 |
| `-IgnoreSac` | 跳过智能应用控制检查强行打补丁（不推荐） |
| `-AllowPartial` | 允许目标文件不全的目录继续（默认要求 7/7） |
| `-InstallDir "路径"` | 指定安装目录 |
| `-NoPause` | 结束不等回车 |

## 注意

- **不要在本机 UU远程 会话里执行**：脚本会结束 `GameViewer.exe` 等进程，会把自己踢下线。
- 改了版本号 = 数字签名失效 = 官方更新通道关闭；需要更新时先用菜单 `2) 一键恢复官方原版`。
- 仅用于个人学习与本地环境测试。
