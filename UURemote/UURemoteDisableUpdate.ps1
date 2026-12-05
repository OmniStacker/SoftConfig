#Requires -Version 5.1
<#
.SYNOPSIS
    UU远程 PC版 去强制更新补丁（通用版 v4）

.DESCRIPTION
    原理：UU远程上报给服务端的版本号（请求头 X-Param-VN / X-Param-VC、
    nrd_version 参数、UA）就是程序自身的版本号，服务端拿它和最新版比较，
    低了就弹强制更新。本脚本把安装目录下 7 个主程序文件里的版本号统一改成
    同长度的全 9 版本（例如 4.48.1.5606 -> 9.99.9.9999），等长替换，不破坏
    文件结构。改完之后服务端看到的是一个比最新版还新的版本，不再推强制更新。

    通用逻辑：脚本不写死版本号，而是从每个文件里自动解析当前版本号，再生成
    同长度的全 9 版本去替换。所以不管以后官方出 4.49、4.50 还是 5.x，只要
    版本号格式还是 x.y.z(.w)，这个脚本都能用。

    改动覆盖：
      1) 文本版本号（ASCII + UTF-16 两种编码，即版本资源 StringFileInfo 里的
         FileVersion / ProductVersion 值）；
      2) 版本资源的数值版本号（VS_FIXEDFILEINFO 里的 FileVersionMS/LS、
         ProductVersionMS/LS），这一项才是服务端/程序内部比较真正会读的值。

    安全设计：
      - 全程离线，不联网、不下载、不上传、不执行任何外部程序；
      - 只在目标安装目录内改写 7 个固定文件名，改动前自动生成 .bak；
      - 先在内存里改、核对通过才落盘；落盘后核对不通过会自动用 .bak 还原；
      - 重复运行安全：已打过补丁的文件会被识别为"跳过"，不会重复破坏。

    使用方法：先正常安装官方 UU远程，然后右键本脚本 -> 以管理员身份运行。
    恢复原版：.\UURemoteDisableUpdate.ps1 -Restore

.PARAMETER InstallDir
    手动指定安装目录（内含 GameViewer.exe）。不给则自动探测。

.PARAMETER Restore
    还原模式：用各文件的 .bak 备份覆盖回去（不删除 .bak，可反复还原）。

.PARAMETER DryRun
    只做第一阶段的分析并退出，既不写文件，也不询问确认。
    正常运行时脚本本来就会"先分析、再确认、后执行"，本开关用于更大范围的免确认演练。

.PARAMETER Yes
    跳过交互确认，直接执行第二阶段（适合无人值守 / 计划任务 / 自动化测试）。
    请配合先看过一次 -DryRun 的输出再使用。

.PARAMETER AllowPartial
    允许在"目标文件不全"的目录上继续。
    默认验收标准是：所选目录必须同时存在全部 7 个目标文件（7/7）。
    若官方后续版本改了文件构成，可用此开关放行（仍会列出缺失项）。

.PARAMETER SkipAdminCheck
    跳过管理员检查（仅用于测试；真正改写 Program Files 下文件仍需要管理员）。

.PARAMETER NoPause
    结束后不等待回车（适合无人值守 / 计划任务 / 自动化测试）。

.EXAMPLE
    .\UURemoteDisableUpdate.ps1
    自动找目录 -> 分析并显示计划 -> 询问确认 -> 执行。

.EXAMPLE
    .\UURemoteDisableUpdate.ps1 -DryRun
    只看分析结果，不动文件、不询问。

.EXAMPLE
    .\UURemoteDisableUpdate.ps1 -Yes
    看完计划后不再询问，直接执行。

.EXAMPLE
    .\UURemoteDisableUpdate.ps1 -Restore
    用 .bak 还原成官方原版（同样先分析、再确认）。

.NOTES
    v2 修复记录（相对 v1）：
      1. 文件改用 UTF-8 with BOM。v1 是无 BOM 的 UTF-8，Windows PowerShell 5.1
         会按 ANSI(CP936) 解码，中文字符吞掉换行导致 4 处语法错误，脚本在
         5.1 下根本无法启动，且 "UU远程" 正则会变成乱码导致注册表匹配失配。
      2. 修正候选路径拼写错误 UURemot -> UURemote，并补充多组候选目录，
         同时支持从 UninstallString 反推安装目录。
      3. 数值版本号改为直接解析 VS_FIXEDFILEINFO 自行计算，不再依赖
         FileVersion 文本；FileVersion 带 "(winbuild...)" 之类注解时也能识别
         （v1 会返回空值，随后在核对阶段抛 ArgumentNullException，
         而文件其实已经被改写）。
      4. 改为"先改内存副本 -> 全量核对 -> 通过才落盘"，落盘后核对失败
         自动用 .bak 还原；不再出现"已经写坏却只报个失败"。
      5. 已是全 9 状态时计为"跳过"而不是"失败"，可反复运行。
      6. 文本替换增加版本号边界校验，避免 "4.48.1" 命中 "4.48.1.5606" 内部
         造成把真实版本改成 "9.99.9.5606" 这类破坏。
      7. 只结束安装目录内的同名进程，避免误杀别处的同名程序。
      8. 新增 -Restore / -DryRun / -NoPause 参数，返回明确的退出码。
      9. 修正注释里"数值特征串共 28 字节"的错误（实际 24 字节）。

    v3 修复记录：
      10. 安装目录探测重写为多源反查，不再只认 8 个硬编码路径。依次尝试：
          App Paths、服务 ImagePath、注册表卸载项（HKLM+HKCU × 32/64 位视图）、
          厂商键（SOFTWARE\Netease 等）下的路径型值、正在运行的进程、
          常见路径（新增 Netease\GameViewer、Netease\UU远程 等目录名与各磁盘）、
          限深目录扫描（默认深度 4、时间预算 25 秒），最后才询问用户。
          其中 "C:\Program Files\Netease\GameViewer\bin" 这类目录名以前完全没覆盖。
      11. 卸载项扫描补齐 HKCU（免安装/当前用户安装的软件只写 HKCU）并显式指定
          RegistryView，避免 32 位 PowerShell 下 HKLM\SOFTWARE 被重定向导致漏查。
      12. 手工输入的目录现在会校验并允许重输；-InstallDir 给错时自动回退到自动探测，
          不再直接失败退出。
      13. 命中时会打印来源，便于排查为什么选中了某个目录。
      14. 同一份安装往往同时暴露父目录和 bin 子目录（实测 ...\Netease\GameViewer
          只有 1 个 GameViewer.exe，7 个目标文件都在其下的 bin 里）。因此改为
          汇总全部来源的候选目录、按"命中目标文件数"打分择优，而不是第一个能用的就返回。

    v4 修复记录：
      15. 目录验收标准收紧为"所选目录必须同时存在全部 7 个目标文件"（7/7）。
          达不到 7/7 时不会静默选一个残缺目录，而是列出缺失文件；
          交互模式下可确认继续，或用 -AllowPartial 显式放行。
      16. 保留并补全 UURemote 与 GameViewer 两套命名体系的检索：厂商键、App Paths、
          服务名、卸载项、常见路径（按 厂商 × 产品 × 目录深度 的组合展开），
          目录扫描也同时搜 GameViewer.exe 与 UURemote.exe，兼顾不同历史版本。
      17. DryRun 并入正式流程：默认行为变为"阶段1 分析（不写任何文件）-> 显示计划
          -> 询问确认 -> 阶段2 执行"。取消则一个字节都不改。-DryRun 只跑阶段1，
          -Yes 跳过询问。还原模式同样先分析后确认。

    免责：本脚本修改厂商已签名程序，会使数字签名失效，并切断官方更新通道，
    可能导致漏掉安全修复，亦可能违反用户协议。请自行评估后使用。
#>

param(
    [string]$InstallDir = "",
    [switch]$Restore,
    [switch]$DryRun,
    [switch]$Yes,
    [switch]$AllowPartial,
    [switch]$SkipAdminCheck,
    [switch]$NoPause
)

$ErrorActionPreference = "Stop"

$script:ServiceWasRunning = $false
$script:RefText = $null

$TargetFiles = @(
    "GameViewer.exe",
    "GameViewerServer.exe",
    "GameViewerHealthd.exe",
    "GameViewerLauncher.exe",
    "Upgrade.exe",
    "cleanup_utils.exe",
    "uuyc-cli.exe"
)

$ProcessNames = @(
    "GameViewer",
    "GameViewerServer",
    "GameViewerHealthd",
    "GameViewerLauncher",
    "Upgrade",
    "cleanup_utils",
    "uuyc-cli"
)

$ServiceName = "GameViewerService"

# ---------------- 输出辅助 ----------------
function Write-Ok   { param([string]$Text) Write-Host $Text -ForegroundColor Green }
function Write-Note { param([string]$Text) Write-Host $Text }
function Write-Warn { param([string]$Text) Write-Host $Text -ForegroundColor Yellow }
function Write-Fail { param([string]$Text) Write-Host $Text -ForegroundColor Red }

function Pause-BeforeExit {
    if ($NoPause) { return }
    try { if ([Environment]::UserInteractive) { Read-Host "按回车退出" | Out-Null } } catch { }
}

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $pr = New-Object Security.Principal.WindowsPrincipal($id)
    return $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Join-Safe {
    param([string]$Base, [string]$Child)
    if ([string]::IsNullOrWhiteSpace($Base)) { return $null }
    if ([string]::IsNullOrWhiteSpace($Child)) { return $Base }
    try { return (Join-Path $Base $Child) } catch { return $null }
}

function Get-MissingTargets {
    # 返回该目录下"缺失的目标文件"名单；空数组表示 7/7 齐全
    param([string]$Dir)

    $missing = @()
    if (-not $Dir) { return $TargetFiles }
    if (-not (Test-Path -LiteralPath $Dir -PathType Container)) { return $TargetFiles }
    foreach ($f in $TargetFiles) {
        if (-not (Test-Path -LiteralPath (Join-Path $Dir $f))) { $missing += $f }
    }
    return $missing
}

function Confirm-Action {
    # 两阶段执行的"阶段2 放行"闸门。默认必须人工确认。
    param([string]$Question, [switch]$AutoYes)

    if ($AutoYes) {
        Write-Note "（已指定 -Yes，跳过确认）"
        return $true
    }
    if (-not [Environment]::UserInteractive) {
        Write-Warn "当前不是交互式会话，未指定 -Yes，已取消。"
        return $false
    }

    while ($true) {
        $ans = $null
        try { $ans = Read-Host "$Question [y/N]" } catch { return $false }
        if ($null -eq $ans) { return $false }
        $a = "$ans".Trim().ToLowerInvariant()
        if ($a -eq 'y' -or $a -eq 'yes') { return $true }
        if ($a -eq '' -or $a -eq 'n' -or $a -eq 'no') { return $false }
        Write-Warn "请输入 y 或 n。"
    }
}

# ---------------- 找安装目录 ----------------
# v3：改为多源探测，按"便宜且精确 -> 昂贵"的顺序尝试，任一命中即返回。
#   A. 注册表 App Paths：程序自己注册的 exe 全路径（最准）
#   B. 注册表服务项 ImagePath：GameViewerService 等服务指向的 exe
#   C. 注册表卸载项（HKLM/HKCU × 32/64 位视图）：InstallLocation / DisplayIcon / UninstallString
#   D. 注册表厂商键（SOFTWARE\Netease 等）下所有"路径型"字符串值
#   E. 正在运行的目标进程所在目录
#   F. 常见硬编码路径（含 Netease\GameViewer、Netease\UU远程、各磁盘）
#   G. 对 Program Files / ProgramData / LocalAppData 及各磁盘根做限深扫描（带时间预算）
#   H. 询问用户（校验后重试，不再一次输错就退出）

function Get-RegistryViews {
    # 显式指定 32/64 位视图，避免因 PowerShell 位数导致 HKLM\SOFTWARE 被重定向而漏查
    $views = New-Object System.Collections.ArrayList
    if ([Environment]::Is64BitOperatingSystem) { [void]$views.Add([Microsoft.Win32.RegistryView]::Registry64) }
    [void]$views.Add([Microsoft.Win32.RegistryView]::Registry32)
    return $views
}

function Get-RegistryHives {
    return @([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryHive]::CurrentUser)
}

function Open-RegKeySafe {
    param($Hive, $View, [string]$SubPath)
    $base = $null
    try { $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($Hive, $View) } catch { return $null }
    if ($null -eq $base) { return $null }
    $key = $null
    try { $key = $base.OpenSubKey($SubPath, $false) } catch { $key = $null }
    try { $base.Close() } catch { }
    return $key
}

function Add-RegistryStringPaths {
    # 递归收集"像路径"的字符串值（用于厂商键反查）
    param($Key, [int]$Depth, [string]$Source, $Out)

    if ($null -eq $Key) { return }
    if ($Depth -lt 0) { return }

    foreach ($name in ($Key.GetValueNames())) {
        $val = $null
        try { $val = $Key.GetValue($name) } catch { $val = $null }
        if (($val -is [string]) -and ($val -match '^"?[A-Za-z]:\\')) {
            [void]$Out.Add([pscustomobject]@{ Source = $Source; KeyName = $Key.Name; ValueName = $name; Path = $val })
        }
    }
    if ($Depth -eq 0) { return }

    foreach ($sub in ($Key.GetSubKeyNames())) {
        $k = $null
        try { $k = $Key.OpenSubKey($sub, $false) } catch { $k = $null }
        if ($k) {
            try { Add-RegistryStringPaths -Key $k -Depth ($Depth - 1) -Source $Source -Out $Out } finally { $k.Close() }
        }
    }
}

function Get-AppPathCandidates {
    # A：App Paths 里登记的就是 exe 全路径
    $out = New-Object System.Collections.ArrayList
    $seen = @{}
    foreach ($hive in (Get-RegistryHives)) {
        foreach ($view in (Get-RegistryViews)) {
            foreach ($exe in @("GameViewer.exe", "UURemote.exe")) {
                $sub = "SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\$exe"
                $k = Open-RegKeySafe -Hive $hive -View $view -SubPath $sub
                if (-not $k) { continue }
                try {
                    $v = $null
                    try { $v = $k.GetValue("") } catch { $v = $null }
                    if ($v) {
                        $key = ("{0}|{1}" -f $exe, $v).ToLowerInvariant()
                        if (-not $seen.ContainsKey($key)) {
                            $seen[$key] = $true
                            [void]$out.Add([pscustomobject]@{ Source = "App Paths[$exe]"; Path = "$v" })
                        }
                    }
                } finally { $k.Close() }
            }
        }
    }
    return $out
}

function Get-ServiceCandidates {
    # B：服务 ImagePath，例如 "C:\Program Files\Netease\GameViewer\bin\GameViewerServer.exe" -service
    $out = New-Object System.Collections.ArrayList
    $root = "HKLM:\SYSTEM\CurrentControlSet\Services"
    if (-not (Test-Path -LiteralPath $root)) { return $out }
    foreach ($anyKey in (Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
        $n = $anyKey.PSChildName
        if ($n -notmatch "(?i)gameviewer|^uu|netease") { continue }
        $ip = $null
        try { $ip = (Get-ItemProperty -LiteralPath $anyKey.PSPath -Name "ImagePath" -ErrorAction Stop).ImagePath } catch { $ip = $null }
        if ($ip) { [void]$out.Add([pscustomobject]@{ Source = "服务[$n]"; Path = "$ip" }) }
    }
    return $out
}

function Get-UninstallCandidates {
    # C：卸载项（含 HKCU 与两个位数视图）
    # 同一程序在 64/32 位视图下通常各有一份，按"名称+两个路径"去重后再返回
    $out = New-Object System.Collections.ArrayList
    $seen = @{}
    $subPath = "SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall"
    foreach ($hive in (Get-RegistryHives)) {
        foreach ($view in (Get-RegistryViews)) {
            $root = Open-RegKeySafe -Hive $hive -View $view -SubPath $subPath
            if (-not $root) { continue }
            try {
                foreach ($name in ($root.GetSubKeyNames())) {
                    $k = $null
                    try { $k = $root.OpenSubKey($name, $false) } catch { continue }
                    if (-not $k) { continue }
                    try {
                        $dn = $null
                        try { $dn = $k.GetValue("DisplayName") } catch { $dn = $null }
                        if (-not $dn) { continue }
                        if ($dn -notmatch "UU远程|UURemote|GameViewer|Netease|网易") { continue }

                        $loc = $k.GetValue("InstallLocation")
                        $icon = $k.GetValue("DisplayIcon")
                        $uninst = $k.GetValue("UninstallString")
                        $quiet = $k.GetValue("QuietUninstallString")

                        $key = ("{0}|{1}|{2}|{3}" -f $dn, $loc, $icon, $uninst).ToLowerInvariant()
                        if ($seen.ContainsKey($key)) { continue }
                        $seen[$key] = $true

                        [void]$out.Add([pscustomobject]@{
                            Source             = "卸载项[$($hive.ToString())]"
                            DisplayName        = "$dn"
                            InstallLocation    = $loc
                            DisplayIcon        = $icon
                            UninstallString    = $uninst
                            QuietUninstallString = $quiet
                        })
                    } finally { $k.Close() }
                }
            } finally { $root.Close() }
        }
    }
    return $out
}

function Get-VendorRegistryCandidates {
    # D：厂商键下所有路径型字符串（网易系软件常把安装路径写在自己的键里）
    $out = New-Object System.Collections.ArrayList
    foreach ($hive in (Get-RegistryHives)) {
        foreach ($view in (Get-RegistryViews)) {
            foreach ($v in @("Netease", "UURemote", "GameViewer", "UU远程")) {
                $k = Open-RegKeySafe -Hive $hive -View $view -SubPath "SOFTWARE\$v"
                if (-not $k) { continue }
                try {
                    Add-RegistryStringPaths -Key $k -Depth 2 -Source "厂商键[SOFTWARE\$v]" -Out $out
                } finally { $k.Close() }
            }
        }
    }
    return $out
}

function Get-ProcessCandidates {
    # E：已经在跑的目标进程
    $out = New-Object System.Collections.ArrayList
    foreach ($pn in $ProcessNames) {
        foreach ($p in @(Get-Process -Name $pn -ErrorAction SilentlyContinue)) {
            $path = $null
            try { $path = $p.Path } catch { $path = $null }
            if ($path) { [void]$out.Add([pscustomobject]@{ Source = "运行进程[$pn]"; Path = $path }) }
        }
    }
    return $out
}

function Get-DirsFromPath {
    # 把"注册表里的路径/命令行/图标串"翻译成若干候选目录
    # 处理：环境变量、引号、DisplayIcon 的 ",0" 后缀、带参数的命令行、指向父目录的情况
    param([string]$RawPath)

    $out = @()
    if (-not $RawPath) { return $out }

    $s = [string]$RawPath
    $s = [Environment]::ExpandEnvironmentVariables($s)
    $s = [regex]::Replace($s, ',\s*-?\d+\s*$', '')   # 去掉 ",0"
    $s = $s.Trim().Trim('"').Trim()

    # 带参数的命令行，截到第一个 .exe 为止
    $m = [regex]::Match($s, '^(.*?\.exe)', 'IgnoreCase')
    if ($m.Success) { $s = $m.Groups[1].Value.Trim().Trim('"').Trim() }

    $s = $s.TrimEnd('\')
    if (-not $s) { return $out }

    if (Test-Path -LiteralPath $s -PathType Container) {
        $out += $s
        $out += (Join-Safe $s "bin")
        return $out
    }

    $dir = $null
    try { $dir = Split-Path -Parent $s } catch { $dir = $null }
    if ($dir) {
        $out += $dir
        $out += (Join-Safe $dir "bin")
        $up = $null
        try { $up = Split-Path -Parent $dir } catch { $up = $null }
        if ($up) {
            $out += $up
            $out += (Join-Safe $up "bin")
        }
    }
    return $out
}

function Get-InstallDirScore {
    # 目录里命中多少个目标文件。用于在"父目录"和"bin 子目录"之间择优：
    # 实测 UU远程 的 ...\Netease\GameViewer 只有 1 个 GameViewer.exe，
    # 真正的 7 个目标文件都在 ...\Netease\GameViewer\bin 下。
    param([string]$Dir)

    if (-not $Dir) { return 0 }
    if (-not (Test-Path -LiteralPath $Dir -PathType Container)) { return 0 }
    $n = 0
    foreach ($f in $TargetFiles) {
        if (Test-Path -LiteralPath (Join-Path $Dir $f)) { $n++ }
    }
    return $n
}

function Test-InstallDir {
    param([string]$Dir)
    return ((Get-InstallDirScore -Dir $Dir) -ge 1)
}

function Get-NormalizedDir {
    param([string]$Dir)
    if (-not $Dir) { return $Dir }
    try { return (Resolve-Path -LiteralPath $Dir -ErrorAction Stop).Path } catch { return $Dir.TrimEnd('\') }
}

function Get-FixedCandidates {
    # F：常见安装位置。
    # 为兼容不同历史版本的命名，按 "厂商 × 产品 × 深度" 的组合展开：
    #   厂商：Netease / 网易 / (无厂商前缀)
    #   产品：GameViewer / UURemote / UU远程 / UU远程PC版 / UURemote PC版
    # 覆盖 Netease\GameViewer\bin、Netease\UURemote\bin、Program Files\UURemote\bin 等
    $list = @()
    $bases = @(
        ${env:ProgramFiles},
        ${env:ProgramFiles(x86)},
        $env:LOCALAPPDATA,
        (Join-Safe $env:LOCALAPPDATA "Programs"),
        $env:ProgramData
    )
    $vendors = @("Netease", "网易", "")
    $products = @("GameViewer", "UURemote", "UU远程", "UU远程PC版", "UURemote PC版")

    $subs = @()
    foreach ($v in $vendors) {
        foreach ($pr in $products) {
            if ($v) {
                $subs += ("{0}\{1}" -f $v, $pr)
                $subs += ("{0}\{1}\bin" -f $v, $pr)
            } else {
                $subs += $pr
                $subs += ("{0}\bin" -f $pr)
            }
        }
    }

    foreach ($b in $bases) {
        if ([string]::IsNullOrWhiteSpace($b)) { continue }
        foreach ($s in $subs) {
            $p = Join-Safe $b $s
            if ($p) { $list += $p }
        }
    }

    # 其它磁盘上的常见位置
    foreach ($d in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
        if (-not $d.Root) { continue }
        if ($d.Root -notmatch '^[A-Za-z]:\\$') { continue }
        if ($d.Root -match '(?i)^C:\\$') { continue }
        foreach ($s in @("Netease\GameViewer\bin", "Netease\UURemote\bin", "GameViewer\bin", "UURemote\bin")) {
            $list += (Join-Safe $d.Root $s)
            $list += (Join-Safe $d.Root ("Program Files\" + $s))
            $list += (Join-Safe $d.Root ("Program Files (x86)\" + $s))
        }
        $list += (Join-Safe $d.Root "Games\Netease\GameViewer\bin")
    }
    return $list
}

function Find-InstallDirByScan {
    # G：限深扫描，带时间预算，兜底用
    param([int]$MaxDepth = 4, [int]$TimeBudgetSeconds = 25, [string[]]$Roots = $null)

    $start = Get-Date

    if (-not $Roots) {
        $Roots = @()
        foreach ($r in @(${env:ProgramFiles}, ${env:ProgramFiles(x86)}, $env:ProgramData, $env:LOCALAPPDATA, (Join-Safe $env:LOCALAPPDATA "Programs"))) {
            if ($r -and (Test-Path -LiteralPath $r)) { $Roots += $r }
        }
        foreach ($d in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) {
            if (-not $d.Root) { continue }
            if ($d.Root -notmatch '^[A-Za-z]:\\$') { continue }
            if ($d.Root -match '(?i)^C:\\$') { continue }
            $Roots += $d.Root
        }
    }

    foreach ($root in $Roots) {
        if (((Get-Date) - $start).TotalSeconds -gt $TimeBudgetSeconds) {
            Write-Warn "  扫描已用满 $TimeBudgetSeconds 秒，停止扫描。"
            break
        }
        Write-Note "  扫描 $root （深度 $MaxDepth，查找 GameViewer.exe / UURemote.exe）…"
        $hits = @()
        foreach ($exeName in @("GameViewer.exe", "UURemote.exe")) {
            try {
                $hits += @(Get-ChildItem -LiteralPath $root -Filter $exeName -Recurse -Depth $MaxDepth -File -ErrorAction SilentlyContinue)
            } catch { }
        }

        if ($hits.Count -eq 0) { continue }

        # 同一份安装常同时命中父目录和 bin 子目录，按目标文件数择优
        $best = $null
        $bestScore = 0
        foreach ($h in $hits) {
            foreach ($d in @($h.DirectoryName, (Join-Safe $h.DirectoryName "bin"))) {
                $s = Get-InstallDirScore -Dir $d
                if ($s -gt $bestScore) { $bestScore = $s; $best = $d }
            }
        }
        if ($best) { return (Get-NormalizedDir $best) }
    }
    return $null
}

function Find-InstallDir {
    # 把所有来源的候选目录汇总去重，再按"命中目标文件数"打分择优。
    # 这样同一份安装同时暴露父目录和 bin 子目录时，会选内容更完整的那个。
    $cands = New-Object System.Collections.ArrayList
    $seen = @{}

    $push = {
        param([string]$Dir, [string]$Source)
        if (-not $Dir) { return }
        $d = ([string]$Dir).Trim()
        if (-not $d) { return }
        $d = $d.TrimEnd('\')
        if (-not $d) { return }
        $k = $d.ToLowerInvariant()
        if ($seen.ContainsKey($k)) { return }
        $seen[$k] = $true
        [void]$cands.Add([pscustomobject]@{ Dir = $d; Source = $Source })
    }

    $statParts = @()

    # A. App Paths
    $appPaths = @(Get-AppPathCandidates)
    $statParts += "App Paths $($appPaths.Count) 条"
    foreach ($x in $appPaths) {
        foreach ($d in (Get-DirsFromPath $x.Path)) { & $push $d $x.Source }
    }

    # B. 服务项
    $svcItems = @(Get-ServiceCandidates)
    $statParts += "服务项 $($svcItems.Count) 个"
    foreach ($x in $svcItems) {
        foreach ($d in (Get-DirsFromPath $x.Path)) { & $push $d $x.Source }
    }

    # C. 卸载项
    $uninstItems = @(Get-UninstallCandidates)
    $statParts += "卸载项 $($uninstItems.Count) 个"
    foreach ($x in $uninstItems) {
        foreach ($d in (Get-DirsFromPath $x.InstallLocation)) { & $push $d ($x.Source + " / " + $x.DisplayName) }
        foreach ($d in (Get-DirsFromPath $x.DisplayIcon)) { & $push $d ($x.Source + " / " + $x.DisplayName) }
        foreach ($d in (Get-DirsFromPath $x.UninstallString)) { & $push $d ($x.Source + " / " + $x.DisplayName) }
        foreach ($d in (Get-DirsFromPath $x.QuietUninstallString)) { & $push $d ($x.Source + " / " + $x.DisplayName) }
    }

    # D. 厂商键
    $vendorItems = @(Get-VendorRegistryCandidates)
    $statParts += "厂商键路径值 $($vendorItems.Count) 个"
    foreach ($x in $vendorItems) {
        foreach ($d in (Get-DirsFromPath $x.Path)) { & $push $d ($x.Source + " / " + $x.ValueName) }
    }

    # E. 运行中的进程
    $procItems = @(Get-ProcessCandidates)
    $statParts += "运行进程 $($procItems.Count) 个"
    foreach ($x in $procItems) {
        foreach ($d in (Get-DirsFromPath $x.Path)) { & $push $d $x.Source }
    }

    # F. 常见路径
    $fixed = @(Get-FixedCandidates)
    $statParts += "常见路径 $($fixed.Count) 个"
    foreach ($p in $fixed) { & $push $p "常见安装路径" }

    # 打分择优：首选"7 个目标文件齐全"的目录
    $best = $null
    $bestScore = 0
    foreach ($c in $cands) {
        $s = Get-InstallDirScore -Dir $c.Dir
        if ($s -gt $bestScore) {
            $bestScore = $s
            $best = $c
        }
    }

    $full = $TargetFiles.Count

    if ($best -and $bestScore -ge $full) {
        Write-Note ("  → 命中：{0}（来源：{1}；{2}/{2} 个目标文件齐全）" -f (Get-NormalizedDir $best.Dir), $best.Source, $full)

        $others = @()
        foreach ($c in $cands) {
            if ($c.Dir -eq $best.Dir) { continue }
            $s = Get-InstallDirScore -Dir $c.Dir
            if ($s -ge 1) { $others += ("{0}={1}个" -f $c.Dir, $s) }
        }
        if ($others.Count -gt 0) {
            $shown = @($others | Select-Object -First 3)
            Write-Note ("  （其它也命中但内容更少的目录：{0}）" -f ($shown -join '；'))
        }
        return (Get-NormalizedDir $best.Dir)
    }

    # 没有 7/7 的目录：先看扫描结果
    if (-not $best) {
        Write-Warn "前面几项都没命中，开始按文件名扫描（可能要几秒）…"
        $scanned = Find-InstallDirByScan
        if ($scanned) {
            $s = Get-InstallDirScore -Dir $scanned
            if ($s -ge $full) {
                Write-Note "  → 命中：$scanned（来源：目录扫描；$full/$full 个目标文件齐全）"
                return $scanned
            }
            if (-not $best) { $best = [pscustomobject]@{ Dir = $scanned; Source = "目录扫描" }; $bestScore = $s }
        }
    }

    # 仍有"部分命中"的候选：按验收标准不能直接采用，需明确放行
    if ($best -and $bestScore -ge 1) {
        $missing = @(Get-MissingTargets -Dir $best.Dir)
        Write-Warn ("只找到 {0}/{1} 个目标文件：{2}" -f $bestScore, $full, (Get-NormalizedDir $best.Dir))
        Write-Warn ("缺少：{0}" -f ($missing -join '、'))

        if ($AllowPartial) {
            Write-Warn "已指定 -AllowPartial，在该目录上继续（缺失项会被跳过）。"
            return (Get-NormalizedDir $best.Dir)
        }
        if ($Yes) {
            Write-Warn "已指定 -Yes 但未指定 -AllowPartial：按 7/7 验收标准放弃该目录。"
            return $null
        }
        $q = "是否仍在这个不完整的目录上继续？"
        if (Confirm-Action -Question $q) {
            return (Get-NormalizedDir $best.Dir)
        }
        Write-Note "已放弃该目录，改为手工指定。"
    }

    # H. 询问用户
    Write-Warn "没有自动找到满足 7/7 的安装目录。已尝试：$($statParts -join '、')、目录扫描。"
    while ($true) {
        Write-Note "请把安装目录粘贴进来（例如 C:\Program Files\Netease\GameViewer\bin），直接回车退出："
        $ans = Read-Host "安装目录"
        if ($null -eq $ans) { return $null }
        $ans = "$ans".Trim().Trim('"').Trim()
        $ans = $ans.TrimEnd('\')
        if (-not $ans) { return $null }

        $missing = @(Get-MissingTargets -Dir $ans)
        if ($missing.Count -eq 0) { return (Get-NormalizedDir $ans) }

        $found = $full - $missing.Count
        if ($found -ge 1) {
            Write-Warn ("该目录只有 {0}/{1} 个目标文件，缺少：{2}" -f $found, $full, ($missing -join '、'))
            if ($AllowPartial) {
                Write-Warn "已指定 -AllowPartial，接受该目录。"
                return (Get-NormalizedDir $ans)
            }
            if ($Yes) {
                Write-Warn "已指定 -Yes 但未指定 -AllowPartial：不接受不完整的目录。"
                return $null
            }
            if (Confirm-Action -Question "是否仍在该目录上继续？") { return (Get-NormalizedDir $ans) }
        } else {
            Write-Fail "这个目录里没有任何目标程序：$ans"
        }
    }
}

# ---------------- 停 / 起 目标服务与进程 ----------------
function Stop-Targets {
    param([string]$Dir)

    $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -eq "Running") {
        Write-Note "正在停止服务 $ServiceName ..."
        try {
            Stop-Service -Name $ServiceName -Force -ErrorAction Stop
        } catch {
            Write-Warn "停止服务失败：$($_.Exception.Message)"
        }
        $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
        if ($svc -and $svc.Status -eq "Running") {
            Write-Warn "服务仍在运行，文件可能被占用，写入有失败风险。"
        } else {
            $script:ServiceWasRunning = $true
        }
    }

    $normDir = $null
    if ($Dir) { $normDir = $Dir.TrimEnd('\') + '\' }

    foreach ($pn in $ProcessNames) {
        $procs = @(Get-Process -Name $pn -ErrorAction SilentlyContinue)
        foreach ($proc in $procs) {
            $procPath = $null
            try { $procPath = $proc.Path } catch { $procPath = $null }

            if ($normDir -and $procPath -and (-not $procPath.StartsWith($normDir, [System.StringComparison]::OrdinalIgnoreCase))) {
                Write-Warn "跳过同名但不在安装目录内的进程：$pn（$procPath）"
                continue
            }
            try {
                $proc.Kill()
                [void]$proc.WaitForExit(5000)
                Write-Note "已结束进程：$pn（PID $($proc.Id)）"
            } catch {
                Write-Warn "结束进程失败：$pn（$($_.Exception.Message)）"
            }
        }
    }

    # 等待文件句柄释放
    $deadline = (Get-Date).AddSeconds(15)
    while ((Get-Date) -lt $deadline) {
        $left = 0
        foreach ($pn in $ProcessNames) { $left += @(Get-Process -Name $pn -ErrorAction SilentlyContinue).Count }
        if ($left -eq 0) { break }
        Start-Sleep -Milliseconds 300
    }
}

function Start-Targets {
    if (-not $script:ServiceWasRunning) { return }
    try {
        Start-Service -Name $ServiceName -ErrorAction Stop
        Write-Note "已恢复服务 $ServiceName。"
    } catch {
        Write-Warn "恢复服务失败：$($_.Exception.Message)"
    }
    $script:ServiceWasRunning = $false
}

# ---------------- 字节处理工具 ----------------
function Find-Bytes {
    param([byte[]]$Data, [byte[]]$Pattern)
    $found = New-Object System.Collections.Generic.List[int]
    if ($null -eq $Pattern -or $Pattern.Length -eq 0 -or $null -eq $Data) { return $found }
    if ($Data.Length -lt $Pattern.Length) { return $found }
    $i = 0
    while ($i -le ($Data.Length - $Pattern.Length)) {
        $j = [Array]::IndexOf($Data, $Pattern[0], $i)
        if ($j -lt 0 -or $j -gt ($Data.Length - $Pattern.Length)) { break }
        $match = $true
        for ($k = 1; $k -lt $Pattern.Length; $k++) {
            if ($Data[$j + $k] -ne $Pattern[$k]) { $match = $false; break }
        }
        if ($match) { $found.Add($j); $i = $j + $Pattern.Length } else { $i = $j + 1 }
    }
    return $found
}

function Test-VersionBoundary {
    # 判断某个版本号字节串前后是否被数字或点包围（包围说明它不是完整版本号）
    param([byte[]]$Data, [int]$Pos, [int]$PatternLength, [switch]$Utf16)

    $before = -1
    $after = -1

    if ($Utf16) {
        if ($Pos -ge 2) { $before = $Data[$Pos - 2] }
        $afterIdx = $Pos + $PatternLength
        if (($afterIdx + 1) -lt $Data.Length) { $after = $Data[$afterIdx] }
    } else {
        if ($Pos -ge 1) { $before = $Data[$Pos - 1] }
        $afterIdx = $Pos + $PatternLength
        if ($afterIdx -lt $Data.Length) { $after = $Data[$afterIdx] }
    }

    foreach ($b in @($before, $after)) {
        if ($b -lt 0) { continue }
        if (($b -ge 0x30 -and $b -le 0x39) -or ($b -eq 0x2E)) { return $false }
    }
    return $true
}

function Get-VersionTextEncoder {
    param([switch]$Utf16)
    if ($Utf16) { return [System.Text.Encoding]::Unicode }
    return [System.Text.Encoding]::ASCII
}

function Replace-VersionText {
    # 等长替换；只替换"完整版本号"位置（前后不是数字/点）
    param([byte[]]$Data, [string]$Old, [string]$New, [switch]$Utf16)

    if (-not $Old) { return 0 }
    $enc = Get-VersionTextEncoder -Utf16:$Utf16
    $o = $enc.GetBytes($Old)
    $n = $enc.GetBytes($New)
    if ($o.Length -ne $n.Length) {
        Write-Warn "新旧版本号长度不一致，跳过替换：$Old -> $New"
        return 0
    }

    $count = 0
    foreach ($pos in (Find-Bytes -Data $Data -Pattern $o)) {
        if (Test-VersionBoundary -Data $Data -Pos $pos -PatternLength $o.Length -Utf16:$Utf16) {
            [Array]::Copy($n, 0, $Data, $pos, $n.Length)
            $count++
        }
    }
    return $count
}

function Count-VersionText {
    param([byte[]]$Data, [string]$Old, [switch]$Utf16)

    if (-not $Old) { return 0 }
    $enc = Get-VersionTextEncoder -Utf16:$Utf16
    $o = $enc.GetBytes($Old)
    $count = 0
    foreach ($pos in (Find-Bytes -Data $Data -Pattern $o)) {
        if (Test-VersionBoundary -Data $Data -Pos $pos -PatternLength $o.Length -Utf16:$Utf16) { $count++ }
    }
    return $count
}

# ---------------- 版本号通用逻辑 ----------------
function Get-MaxVersionText {
    # 每个数字段换成等长的 9，例如 4.48.1.5606 -> 9.99.9.9999
    param([string]$Version)

    if (-not $Version) { return $null }
    $parts = $Version -split '\.'
    $out = @()
    foreach ($p in $parts) {
        if ($p.Length -eq 0) { $out += $p } else { $out += ('9' * $p.Length) }
    }
    return ($out -join '.')
}

function Split-VersionWord {
    # 把一个 DWORD 拆成两个 WORD：高 16 位 / 低 16 位
    param([uint32]$Value)
    $hi = [int]([Math]::Floor($Value / 65536))
    $lo = [int]($Value % 65536)
    return @($hi, $lo)
}

function Join-VersionWord {
    param([uint32]$High, [uint32]$Low)
    return [uint32](([int64]$High * 65536) + [int64]$Low)
}

function Get-MaxVersionWord {
    # 数值段取"同位数全 9"，上限 65535（0 也提升为 9，保证比原值大）
    param([uint32]$Value)

    if ($Value -eq 0) { return [uint32]9 }
    $digits = ([string]$Value).Length
    $max = [int64]0
    for ($i = 0; $i -lt $digits; $i++) { $max = $max * 10 + 9 }
    if ($max -gt 65535) { $max = 65535 }
    return [uint32]$max
}

function Get-VersionTexts {
    # 从版本资源里读 FileVersion / ProductVersion 的版本号部分（纯字节解析）
    # 兼容 "4.48.1.5606" 与 "10.0.26100.9818 (winbuild.160101.0800)" 这类带注解的值
    param([byte[]]$Data)

    $result = @{ FileVersion = $null; ProductVersion = $null }

    foreach ($label in @("FileVersion", "ProductVersion")) {
        $keyBytes = [System.Text.Encoding]::Unicode.GetBytes($label)
        $key = $keyBytes + [byte[]]@(0, 0)
        $hits = Find-Bytes -Data $Data -Pattern $key
        if ($hits.Count -eq 0) { continue }

        $p = $hits[0] + $key.Length

        # 跳过对齐填充（0~8 个 0 字节，按 2 字节步进）
        $skipped = 0
        while ($skipped -lt 8 -and ($p + 1) -lt $Data.Length -and $Data[$p] -eq 0 -and $Data[$p + 1] -eq 0) {
            $p += 2
            $skipped += 2
        }

        # 读 UTF-16 字符串直到 0 结束
        $sb = New-Object System.Text.StringBuilder
        while (($p + 1) -lt $Data.Length -and $sb.Length -lt 128) {
            $code = $Data[$p] -bor ($Data[$p + 1] -shl 8)
            if ($code -eq 0) { break }
            [void]$sb.Append([char]$code)
            $p += 2
        }
        $raw = $sb.ToString()

        # 只取前导的版本号部分，允许后面跟空格/括号等注解
        $m = [regex]::Match($raw, '^\s*(\d+(?:\.\d+){1,3})(?![\d.])')
        if ($m.Success) { $result[$label] = $m.Groups[1].Value }
    }
    return $result
}

function Get-NumericBlocks {
    # 定位版本资源的数值块 VS_FIXEDFILEINFO：
    #   dwSignature     0xFEEF04BD
    #   dwStrucVersion  0x00010000
    #   dwFileVersionMS / LS, dwProductVersionMS / LS
    # 共 24 字节（v1 注释误写为 28 字节）
    param([byte[]]$Data)

    $sig = [byte[]]@(0xBD, 0x04, 0xEF, 0xFE, 0x00, 0x00, 0x01, 0x00)
    $key = [System.Text.Encoding]::Unicode.GetBytes("VS_VERSION_INFO")
    $list = @()

    foreach ($h in (Find-Bytes -Data $Data -Pattern $sig)) {
        if ($h -lt 8) { continue }
        if (($h + 24) -gt $Data.Length) { continue }

        # 结构校验：签名前 256 字节内应当出现 UTF-16 的 VS_VERSION_INFO 键，
        # 否则视为误命中，不碰它
        $lo = [Math]::Max(0, $h - 256)
        $len = $h - $lo
        $window = New-Object byte[] $len
        [Array]::Copy($Data, $lo, $window, 0, $len)
        if ((Find-Bytes -Data $window -Pattern $key).Count -eq 0) { continue }

        $list += [pscustomobject]@{
            Offset = $h
            FileMS = [BitConverter]::ToUInt32($Data, $h + 8)
            FileLS = [BitConverter]::ToUInt32($Data, $h + 12)
            ProdMS = [BitConverter]::ToUInt32($Data, $h + 16)
            ProdLS = [BitConverter]::ToUInt32($Data, $h + 20)
        }
    }
    return $list
}

# ---------------- 打补丁 ----------------
function Invoke-Patch {
    param([string]$Dir, [switch]$Preview)

    $patched = 0
    $skipped = 0
    $failed = 0
    $details = @()
    $script:RefText = $null

    foreach ($file in $TargetFiles) {
        $path = Join-Path $Dir $file
        if (-not (Test-Path -LiteralPath $path)) {
            Write-Warn "跳过（不存在）：$file"
            $skipped++
            continue
        }

        try {
            $orig = [System.IO.File]::ReadAllBytes($path)
        } catch {
            Write-Fail "读取失败：$file（$($_.Exception.Message)）"
            $failed++
            continue
        }

        # 在内存副本上操作，核对通过才落盘
        $data = New-Object byte[] $orig.Length
        [Array]::Copy($orig, 0, $data, 0, $orig.Length)

        $texts = Get-VersionTexts -Data $orig
        $blocks = @(Get-NumericBlocks -Data $orig)
        $changes = @()
        $expectedBlocks = @()

        # 1) 文本版本号（ASCII + UTF-16），必要时再退一步试三段式
        $replacedOld = @()
        foreach ($label in @("FileVersion", "ProductVersion")) {
            $old = $texts[$label]
            if (-not $old) { continue }
            $new = Get-MaxVersionText -Version $old
            if (-not $new -or $old -eq $new) { continue }

            $ascii = Replace-VersionText -Data $data -Old $old -New $new
            $utf16 = Replace-VersionText -Data $data -Old $old -New $new -Utf16

            if (($ascii + $utf16) -eq 0) {
                # 有的程序只写三段式常量。这里带边界校验替换，不会误伤 x.y.z.w 内部的 x.y.z
                $m3 = [regex]::Match($old, '^(\d+\.\d+\.\d+)\.\d+$')
                if ($m3.Success) {
                    $old3 = $m3.Groups[1].Value
                    $new3 = Get-MaxVersionText -Version $old3
                    $ascii = Replace-VersionText -Data $data -Old $old3 -New $new3
                    $utf16 = Replace-VersionText -Data $data -Old $old3 -New $new3 -Utf16
                    if (($ascii + $utf16) -gt 0) {
                        $old = $old3
                        $new = $new3
                    }
                }
            }

            if (($ascii + $utf16) -gt 0) {
                $changes += "$label 文本：$old -> $new（ASCII $ascii 处 / UTF-16 $utf16 处）"
                if ($replacedOld -notcontains $old) { $replacedOld += $old }
            }
        }

        # 2) 数值版本号（不依赖上面的文本，自己算）
        foreach ($b in $blocks) {
            $fc = @(Split-VersionWord -Value $b.FileMS) + @(Split-VersionWord -Value $b.FileLS)
            $pc = @(Split-VersionWord -Value $b.ProdMS) + @(Split-VersionWord -Value $b.ProdLS)

            $nfc = @()
            foreach ($c in $fc) { $nfc += (Get-MaxVersionWord -Value ([uint32]$c)) }
            $npc = @()
            foreach ($c in $pc) { $npc += (Get-MaxVersionWord -Value ([uint32]$c)) }

            # 16 位上限提示：某段位数过多（>=5 位）时只能截到 65535
            $capped = $false
            for ($i = 0; $i -lt 4; $i++) {
                if (([uint32]$nfc[$i] -eq 65535) -and ([uint32]$fc[$i] -ne 65535)) { $capped = $true }
                if (([uint32]$npc[$i] -eq 65535) -and ([uint32]$pc[$i] -ne 65535)) { $capped = $true }
            }

            $newFileMS = Join-VersionWord -High $nfc[0] -Low $nfc[1]
            $newFileLS = Join-VersionWord -High $nfc[2] -Low $nfc[3]
            $newProdMS = Join-VersionWord -High $npc[0] -Low $npc[1]
            $newProdLS = Join-VersionWord -High $npc[2] -Low $npc[3]

            $same = ($newFileMS -eq $b.FileMS) -and ($newFileLS -eq $b.FileLS) -and
                    ($newProdMS -eq $b.ProdMS) -and ($newProdLS -eq $b.ProdLS)
            if ($same) { continue }

            [Array]::Copy([BitConverter]::GetBytes([uint32]$newFileMS), 0, $data, $b.Offset + 8, 4)
            [Array]::Copy([BitConverter]::GetBytes([uint32]$newFileLS), 0, $data, $b.Offset + 12, 4)
            [Array]::Copy([BitConverter]::GetBytes([uint32]$newProdMS), 0, $data, $b.Offset + 16, 4)
            [Array]::Copy([BitConverter]::GetBytes([uint32]$newProdLS), 0, $data, $b.Offset + 20, 4)

            $expectedBlocks += [pscustomobject]@{
                Offset = $b.Offset
                FileMS = $newFileMS
                FileLS = $newFileLS
                ProdMS = $newProdMS
                ProdLS = $newProdLS
            }
            $msg = "数值块@0x{0:X}：文件版本 {1} -> {2}，产品版本 {3} -> {4}" -f $b.Offset, ($fc -join '.'), ($nfc -join '.'), ($pc -join '.'), ($npc -join '.')
            if ($capped) { $msg += "（有段超过 4 位，数值字段上限 65535，已截断）" }
            $changes += $msg
        }

        # 3) 兜底：本文件自己没版本信息时，沿用已探测到的版本号做纯文本替换
        if ($changes.Count -eq 0 -and $script:RefText) {
            $old = $script:RefText
            $new = Get-MaxVersionText -Version $old
            if ($new -and $old -ne $new) {
                $ascii = Replace-VersionText -Data $data -Old $old -New $new
                $utf16 = Replace-VersionText -Data $data -Old $old -New $new -Utf16
                if (($ascii + $utf16) -gt 0) {
                    $changes += "沿用已探测版本 $old -> $new（ASCII $ascii 处 / UTF-16 $utf16 处）"
                    if ($replacedOld -notcontains $old) { $replacedOld += $old }
                }
            }
        }

        # 记录参考版本，供后续无版本资源的文件使用
        if (-not $script:RefText -and $texts["FileVersion"]) { $script:RefText = $texts["FileVersion"] }

        if ($changes.Count -eq 0) {
            Write-Warn "跳过（无版本信息可改，或已经是全 9 状态）：$file"
            $skipped++
            continue
        }

        Write-Note "—— $file"
        foreach ($c in $changes) { Write-Note "     $c" }
        $details += [pscustomobject]@{ File = $file; Changes = @($changes) }

        if ($Preview) { $patched++; continue }

        # 备份（已有备份则保留最早的原始备份，不覆盖）
        $bak = "$path.bak"
        if (-not (Test-Path -LiteralPath $bak)) {
            try {
                Copy-Item -LiteralPath $path -Destination $bak -Force
            } catch {
                Write-Fail "备份失败，已放弃改写：$file（$($_.Exception.Message)）"
                $failed++
                continue
            }
        }
        $bakLength = (Get-Item -LiteralPath $bak).Length
        if ($bakLength -ne $orig.Length) {
            Write-Fail "备份大小与原件不一致，已放弃改写：$file"
            $failed++
            continue
        }

        # 落盘
        try {
            [System.IO.File]::WriteAllBytes($path, $data)
        } catch {
            Write-Fail "写入失败：$file（$($_.Exception.Message)）"
            $failed++
            continue
        }

        # 落盘后核对
        $errors = @()
        try {
            $check = [System.IO.File]::ReadAllBytes($path)
        } catch {
            $errors += "无法回读"
            $check = $null
        }

        if ($check) {
            foreach ($old in $replacedOld) {
                if ((Count-VersionText -Data $check -Old $old) -gt 0) { $errors += "ASCII 旧值仍有残留（$old）" }
                if ((Count-VersionText -Data $check -Old $old -Utf16) -gt 0) { $errors += "UTF-16 旧值仍有残留（$old）" }
            }
            foreach ($e in $expectedBlocks) {
                if (($e.Offset + 24) -gt $check.Length) { $errors += "数值块位置越界"; continue }
                if ([BitConverter]::ToUInt32($check, $e.Offset + 8) -ne $e.FileMS) { $errors += "FileVersionMS 未更新" }
                if ([BitConverter]::ToUInt32($check, $e.Offset + 12) -ne $e.FileLS) { $errors += "FileVersionLS 未更新" }
                if ([BitConverter]::ToUInt32($check, $e.Offset + 16) -ne $e.ProdMS) { $errors += "ProductVersionMS 未更新" }
                if ([BitConverter]::ToUInt32($check, $e.Offset + 20) -ne $e.ProdLS) { $errors += "ProductVersionLS 未更新" }
            }
        }

        if ($errors.Count -gt 0) {
            Write-Fail ("核对失败：$file（" + ($errors -join "；") + "），正在从备份还原…")
            try {
                Copy-Item -LiteralPath $bak -Destination $path -Force
                Write-Note "已自动还原：$file"
            } catch {
                Write-Fail "自动还原失败，请手工把 $bak 改回 $file"
            }
            $failed++
            continue
        }

        Write-Ok "已打补丁：$file"
        $patched++
    }

    return @{ Patched = $patched; Skipped = $skipped; Failed = $failed; Details = $details }
}

# ---------------- 还原 ----------------
function Invoke-Restore {
    param([string]$Dir, [switch]$Preview)

    $restored = 0
    $skipped = 0
    $failed = 0
    $details = @()

    foreach ($file in $TargetFiles) {
        $path = Join-Path $Dir $file
        $bak = "$path.bak"

        if (-not (Test-Path -LiteralPath $bak)) {
            Write-Warn "没有备份，跳过：$file"
            $skipped++
            continue
        }

        if (-not (Test-Path -LiteralPath $path)) {
            $details += [pscustomobject]@{ File = $file; Changes = @("从备份创建（当前文件不存在）") }
            if ($Preview) { Write-Note "（预演）将从备份创建：$file"; $restored++; continue }
            try {
                Copy-Item -LiteralPath $bak -Destination $path -Force
                Write-Ok "已从备份创建：$file"
                $restored++
            } catch {
                Write-Fail "恢复失败：$file（$($_.Exception.Message)）"
                $failed++
            }
            continue
        }

        $curHash = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
        $bakHash = (Get-FileHash -LiteralPath $bak -Algorithm SHA256).Hash
        if ($curHash -eq $bakHash) {
            Write-Note "已是备份状态，跳过：$file"
            $skipped++
            continue
        }

        $details += [pscustomobject]@{ File = $file; Changes = @("用 .bak 覆盖回原版") }
        if ($Preview) { Write-Note "（预演）将用备份还原：$file"; $restored++; continue }

        try {
            Copy-Item -LiteralPath $bak -Destination $path -Force
            $newHash = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
            if ($newHash -eq $bakHash) {
                Write-Ok "已还原：$file"
                $restored++
            } else {
                Write-Fail "还原后校验不一致：$file"
                $failed++
            }
        } catch {
            Write-Fail "还原失败：$file（$($_.Exception.Message)）"
            $failed++
        }
    }

    return @{ Restored = $restored; Skipped = $skipped; Failed = $failed; Details = $details }
}

# ================= 主流程 =================
# 两阶段执行：
#   阶段 1（分析）：只读，逐文件算出"会改什么"，不写盘、不停服务、不杀进程
#   阶段 2（执行）：用户确认后才停服务/杀进程并真正写入

if (-not $SkipAdminCheck) {
    if (-not (Test-Admin)) {
        Write-Fail "请右键本脚本，选择「以管理员身份运行」。"
        Pause-BeforeExit
        exit 1
    }
}

if ($Restore) { Write-Note "*** 还原模式：用 .bak 备份恢复官方原版 ***" }
if ($DryRun) { Write-Note "*** 只分析不执行（-DryRun）：不会写任何文件 ***" }

# ---------- 确定安装目录 ----------
if ($InstallDir) {
    $InstallDir = "$InstallDir".Trim().Trim('"').Trim()
    $InstallDir = $InstallDir.TrimEnd('\')

        $missing = @(Get-MissingTargets -Dir $InstallDir)
    if ($missing.Count -eq $TargetFiles.Count) {
        Write-Warn "指定的目录里没有任何目标程序，改为自动探测：$InstallDir"
        $InstallDir = ""
    } elseif ($missing.Count -gt 0) {
        Write-Warn ("指定的目录只有 {0}/{1} 个目标文件，缺少：{2}" -f ($TargetFiles.Count - $missing.Count), $TargetFiles.Count, ($missing -join '、'))
        if (-not $AllowPartial) {
            if ($Yes) {
                Write-Fail "已指定 -Yes 但未指定 -AllowPartial：按 7/7 验收标准放弃该目录。"
                Pause-BeforeExit
                exit 1
            }
            Write-Warn "按验收标准应 7/7 齐全；继续使用该目录请加 -AllowPartial，或先回车改自动探测。"
            if (-not (Confirm-Action -Question "仍在该目录上继续？")) { $InstallDir = "" }
        }
    }
}
if (-not $InstallDir) {
    Write-Note "正在自动探测 UU远程 安装目录…"
    $InstallDir = Find-InstallDir
}

if ($null -eq $InstallDir) { $InstallDir = "" }
$InstallDir = "$InstallDir".Trim().Trim('"').TrimEnd('\')

if (-not $InstallDir) {
    Write-Fail "没有可用的安装目录，已退出。"
    Pause-BeforeExit
    exit 1
}

$missingFinal = @(Get-MissingTargets -Dir $InstallDir)
if ($missingFinal.Count -eq $TargetFiles.Count) {
    Write-Fail "安装目录无效，找不到任何目标程序：$InstallDir"
    Pause-BeforeExit
    exit 1
}

Write-Note ("安装目录：{0}" -f $InstallDir)
if ($missingFinal.Count -gt 0) {
    Write-Warn ("注意：该目录缺少 {0} 个目标文件（{1}），这些文件会被跳过。" -f $missingFinal.Count, ($missingFinal -join '、'))
} else {
    Write-Ok ("目录校验通过：{0}/{0} 个目标文件齐全。" -f $TargetFiles.Count)
}
Write-Note ""

$exitCode = 0

# ---------- 阶段 1：分析 ----------
try {
    Write-Note "========== 阶段 1/2：分析（不写入任何文件） =========="

    if ($Restore) {
        $plan = Invoke-Restore -Dir $InstallDir -Preview
        $pending = $plan.Restored
    } else {
        $plan = Invoke-Patch -Dir $InstallDir -Preview
        $pending = $plan.Patched
    }

    Write-Note ""
    Write-Note ("分析结果：待处理 {0} 个，跳过 {1} 个，异常 {2} 个" -f $pending, $plan.Skipped, $plan.Failed)
    Write-Note ""

    if ($pending -eq 0) {
        if ($plan.Failed -gt 0) {
            Write-Warn "没有可执行的改动，且有异常项，请检查上面的提示。"
            $exitCode = 2
        } else {
            Write-Ok "没有需要改动的文件（可能已打过补丁，或本机版本无需处理）。"
        }
        exit $exitCode
    }

    if ($DryRun) {
        Write-Warn "已按 -DryRun 停止：以上改动并未执行。去掉 -DryRun 即可进入确认与执行阶段。"
        exit 0
    }

    # ---------- 确认 ----------
    Write-Note "========== 请确认 =========="
    Write-Note "以上计划会修改 $InstallDir 下的 $pending 个文件，并为其生成 .bak 备份。"
    Write-Note "注意：这会使数字签名失效，并切断官方更新通道。"
    $question = "确认执行吗？"
    if (-not (Confirm-Action -Question $question -AutoYes:$Yes)) {
        Write-Warn "已取消，未做任何修改。"
        exit 0
    }

    # ---------- 阶段 2：执行 ----------
    Write-Note ""
    Write-Note "========== 阶段 2/2：执行 =========="
    Stop-Targets -Dir $InstallDir

    try {
        if ($Restore) {
            $r = Invoke-Restore -Dir $InstallDir
            Write-Note ""
            Write-Note ("还原完成：成功 {0} 个，跳过 {1} 个，失败 {2} 个。" -f $r.Restored, $r.Skipped, $r.Failed)
            if ($r.Failed -gt 0) { $exitCode = 2 }
        } else {
            $r = Invoke-Patch -Dir $InstallDir
            Write-Note ""
            if ($r.Failed -eq 0) {
                Write-Ok ("完成：{0} 个文件已打补丁，跳过 {1} 个，失败 0 个。" -f $r.Patched, $r.Skipped)
                Write-Note "现在启动 UU远程，版本号会显示为全 9 的版本，不会再提示强制更新。"
            } else {
                Write-Warn ("完成：成功 {0} 个，跳过 {1} 个，失败 {2} 个。请检查上面标红/标黄的行。" -f $r.Patched, $r.Skipped, $r.Failed)
                $exitCode = 2
            }

            $selfName = "UURemoteDisableUpdate.ps1"
            if ($PSCommandPath) { $selfName = [System.IO.Path]::GetFileName($PSCommandPath) }
            Write-Note ("恢复方法：.\{0} -Restore" -f $selfName)
            Write-Note "（也可以退出程序后，把同目录下各文件的 .bak 改回原名）"
        }
    } finally {
        Start-Targets
    }
} catch {
    Write-Fail "执行出错：$($_.Exception.Message)"
    $exitCode = 1
} finally {
    Pause-BeforeExit
}

exit $exitCode
