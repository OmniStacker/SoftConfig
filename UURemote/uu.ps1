# UU远程 去强制更新 - 远程一键入口（MAS 风格）
#
# 用法（管理员 PowerShell 里执行；不提权时会自动申请提权）：
#   irm https://raw.githubusercontent.com/OmniStacker/SoftConfig/main/UURemote/uu.ps1 | iex
#
# 说明：
#   本文件是 UTF-8 无 BOM，专为 "irm ... | iex" 准备。
#   带 BOM 会让 iex 把 #Requires / param() 当成命令名，参数会全部失效，
#   所以这里刻意不写 #Requires、不写 param()。
#   若要下载到本地再运行，请用 UURemoteDisableUpdate.ps1（带 BOM，适合按文件执行）。

$ErrorActionPreference = 'Stop'

$Base = 'https://raw.githubusercontent.com/OmniStacker/SoftConfig/main/UURemote'
$Main = 'UURemoteDisableUpdate.ps1'

function Show-Line {
    param([string]$Text, [string]$Color = 'Gray')
    Write-Host $Text -ForegroundColor $Color
}

Show-Line ""
Show-Line "  ==============================================================" 'DarkCyan'
Show-Line "   UU远程 · 去强制更新 / 恢复          远程一键版" 'Cyan'
Show-Line "  ==============================================================" 'DarkCyan'
Show-Line ""

if ([System.Environment]::OSVersion.Platform -ne [System.PlatformID]::Win32NT) {
    Show-Line "  ✗ 本工具只支持 Windows。" 'Red'
    return
}

$isAdmin = $false
try {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $pr = New-Object Security.Principal.WindowsPrincipal($id)
    $isAdmin = $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
} catch {
    $isAdmin = $false
}

# ---------- 未提权：拉取主脚本到临时文件，申请提权在新窗口里跑 ----------
if (-not $isAdmin) {
    Show-Line "  ! 修改 Program Files 下的文件需要管理员权限。" 'Yellow'
    Show-Line "    正在申请提权（会弹出 UAC 确认框，请点「是」）…" 'Yellow'
    Show-Line ""

    $tmp = Join-Path $env:TEMP $Main
    try {
        Invoke-WebRequest -Uri ($Base + '/' + $Main) -OutFile $tmp -UseBasicParsing -ErrorAction Stop
    } catch {
        Show-Line ("  ✗ 下载主程序失败：" + $_.Exception.Message) 'Red'
        Show-Line "    处理建议：" 'Yellow'
        Show-Line "    · 检查网络 / 代理后重试" 'Yellow'
        Show-Line ("    · 或手动下载后在管理员窗口运行：" + $Base + '/' + $Main) 'White'
        return
    }

    try {
        Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $tmp + '"')
        )
        Show-Line "  √ 已在新窗口以管理员身份启动，请到那个窗口里继续操作。" 'Green'
        Show-Line "    本窗口可以关掉了。" 'DarkGray'
    } catch {
        Show-Line ("  ✗ 提权失败：" + $_.Exception.Message) 'Red'
        Show-Line "    （可能是 UAC 弹窗里点了「否」）" 'DarkGray'
        Show-Line "    手动处理：" 'Yellow'
        Show-Line "    1) 开始菜单搜索 PowerShell → 右键「以管理员身份运行」" 'Yellow'
        Show-Line "    2) 再执行一次同样的远程命令" 'Yellow'
        Show-Line ("    3) 主程序已在：" + $tmp) 'Gray'
    }
    return
}

# ---------- 已提权：拉取主脚本并进入交互菜单 ----------
try {
    Show-Line "  正在获取主程序…" 'DarkGray'
    $code = Invoke-RestMethod -Uri ($Base + '/' + $Main) -UseBasicParsing -ErrorAction Stop
    if (-not $code) { throw '下载内容为空' }

    # 关键：必须剥掉 BOM，否则 #Requires / param() 会被当成命令名，参数全部失效
    $code = ([string]$code).TrimStart([char]0xFEFF)

    $sb = [ScriptBlock]::Create($code)
    & $sb
} catch {
    Show-Line ""
    Show-Line ("  ✗ 启动失败：" + $_.Exception.Message) 'Red'
    Show-Line "    可能原因与处理：" 'Yellow'
    Show-Line "    · 访问不了 GitHub：检查网络或代理后重试" 'Yellow'
    Show-Line ("    · 手动下载地址：" + $Base + '/' + $Main) 'White'
    Show-Line "    · 下载后右键 → 以管理员身份运行" 'Gray'
}
