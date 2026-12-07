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
    运行后进入交互菜单，选 1 一键禁用、选 2 一键恢复，全程分步提示，不需要记参数。
    也可以用远程一键命令（见 UURemoteDisableUpdate-Online.ps1）。

.PARAMETER InstallDir
    手动指定安装目录（内含 GameViewer.exe）。不给则自动探测。

.PARAMETER Restore
    自动化模式：直接执行"恢复官方原版"（不进入菜单）。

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

.PARAMETER DisableSac
    尝试直接改注册表关闭「智能应用控制」(Smart App Control)，不执行打补丁。
    需要管理员权限；一般要重启后才真正生效；该功能关闭后无法再通过设置界面开启（只能重置系统）。

.PARAMETER IgnoreSac
    跳过「智能应用控制」检查强行打补丁（开启 SAC 的机器上，打完客户端很可能无法启动）。

.EXAMPLE
    .\UURemoteDisableUpdate-Local.ps1
    自动找目录 -> 分析并显示计划 -> 询问确认 -> 执行。

.EXAMPLE
    .\UURemoteDisableUpdate-Local.ps1 -DryRun
    只看分析结果，不动文件、不询问。

.EXAMPLE
    .\UURemoteDisableUpdate-Local.ps1 -Yes
    看完计划后不再询问，直接执行。

.EXAMPLE
    .\UURemoteDisableUpdate-Local.ps1 -Restore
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

    v5 变更：
      18. 改为交互菜单驱动，不再需要记参数：
            1) 一键禁用（自动定位 -> 校验 7/7 -> 预演 -> 备份 -> 执行 -> 校验）
            2) 一键恢复（用 .bak 还原）
            3) 仅预演（只读）
            4) 更换/手工指定安装目录
            5) 未提权时可一键以管理员身份重启
          -- 每一步都有 [1/5] 之类的分步提示，出错给可操作的中文建议。
      19. 所有错误都转成人话提示（目录找不到、文件被占用、权限不足、没有备份、
          目标文件不全、GitHub 不可达等），不再直接抛异常堆栈。
      20. 交互路径不再调用 exit，避免通过 irm|iex 运行时把用户的窗口关掉；
          只有作为 .ps1 文件运行结束时才 exit 传递退出码。
      21. 带 -Yes / -DryRun / -Restore 时仍走原来的非交互批量模式，兼容自动化。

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
    [switch]$NoPause,
    [switch]$DisableSac,
    [switch]$IgnoreSac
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

# ---------------- 智能应用控制（Smart App Control） ----------------
# 改了版本号的 exe 签名会失效，SAC 处于「开启」时客户端会被系统拦下
# （提示「此应用的一部分已被阻止」），且 SAC 没有单程序白名单，只能整体关闭。
function Get-SacState {
    $key = 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy'
    $res = [pscustomobject]@{ State = $null; Level = 'NA'; Text = '不适用（本系统未提供智能应用控制）' }
    if (-not (Test-Path -LiteralPath $key)) { return $res }

    $v = $null
    try { $v = (Get-ItemProperty -LiteralPath $key -Name 'VerifiedAndReputablePolicyState' -ErrorAction Stop).VerifiedAndReputablePolicyState } catch { $v = $null }
    if ($null -eq $v) {
        $res.Level = 'Unknown'
        $res.Text = '未知（读不到状态值）'
        return $res
    }

    $n = [int]$v
    $res.State = $n
    switch ($n) {
        0 { $res.Level = 'Off';     $res.Text = '智能应用控制 已关闭' }
        1 { $res.Level = 'Enforce'; $res.Text = '智能应用控制 开启（会拦截签名无效的程序）' }
        2 { $res.Level = 'Eval';    $res.Text = '智能应用控制 评估模式（仅记录，暂不拦截）' }
        default { $res.Level = 'Unknown'; $res.Text = "智能应用控制 状态未知（$n）" }
    }
    return $res
}

function Disable-Sac {
    # 尝试直接改注册表关闭 SAC。技术上可行，但：需要重启才生效、可能被系统还原、且不可逆。
    $key = 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy'
    if (-not (Test-Path -LiteralPath $key)) {
        Write-Fail '  本系统没有智能应用控制的策略键。'
        return $false
    }
    $before = Get-SacState
    if ($before.Level -eq 'Off') {
        Write-Ok '  智能应用控制已经是关闭状态。'
        return $true
    }
    if (-not (Test-Admin)) {
        Write-Fail '  关闭智能应用控制需要管理员权限。'
        return $false
    }

    Write-Note ('  当前状态：' + $before.Text)
    try {
        Set-ItemProperty -LiteralPath $key -Name 'VerifiedAndReputablePolicyState' -Value 0 -Type DWord -ErrorAction Stop
    } catch {
        Write-Fail ('  写入注册表失败：' + $_.Exception.Message)
        Write-Note '  请改用设置界面关闭：设置 → 隐私和安全性 → Windows 安全中心 → 应用和浏览器控制 → 智能应用控制'
        return $false
    }

    $after = Get-SacState
    if ($after.Level -eq 'Off') {
        Write-Ok '  注册表状态已改为「关闭」。'
        Write-Warn '  一般需要重启系统后才真正生效，重启后请重新运行本脚本确认。'
        Write-Warn '  注意：智能应用控制一旦关闭，无法再通过设置界面重新开启（只能重置系统）。'
        return $true
    }
    Write-Warn ('  已写入，但读回状态仍是：' + $after.Text)
    Write-Note '  可能被系统或安全软件立即还原，建议改用设置界面关闭。'
    return $false
}

function Assert-SacOk {
    # 打补丁前的前置检查：返回 $true 表示可以继续
    $sac = Get-SacState
    $script:SacState = $sac
    if ($sac.Level -ne 'Enforce') { return $true }
    if ($IgnoreSac) {
        Write-Warn '  已指定 -IgnoreSac，跳过智能应用控制检查（客户端可能无法启动）。'
        return $true
    }

    Write-Host ''
    Write-Host '  ✗ 检测到「智能应用控制」处于开启状态。' -ForegroundColor Red
    Write-Host '    打完补丁后程序签名会失效，客户端启动时会被系统拦截，提示「此应用的一部分已被阻止」。' -ForegroundColor Yellow
    Write-Host ''
    Write-Host '    关闭方法：' -ForegroundColor White
    Write-Host '      设置 → 隐私和安全性 → Windows 安全中心 → 应用和浏览器控制 → 智能应用控制 → 关闭' -ForegroundColor Gray
    Write-Host '    关闭后重新运行本脚本即可。' -ForegroundColor Gray
    Write-Host ''
    Write-Host '    （高级：用 -DisableSac 让脚本直接改注册表尝试关闭，需重启生效且不可逆）' -ForegroundColor DarkGray
    Write-Host ''

    if (-not $NoPause -and [Environment]::UserInteractive) {
        $a = $null
        try { $a = Read-Host '  现在打开「Windows 安全中心」吗？[y/N]' } catch { $a = 'n' }
        if ("$a".Trim() -match '^[Yy]') {
            try { Start-Process 'ms-settings:windowsdefender'; Write-Note '  已尝试打开设置界面。' } catch { Write-Warn '  打开设置失败，请手动打开。' }
        }
    }
    return $false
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
    param([switch]$NoPrompt)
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
    if ($NoPrompt) {
        Write-Warn "没有自动找到满足 7/7 的安装目录。可用菜单 4) 手工指定。"
        return $null
    }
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
function Test-DirRelated {
    # 判断两个目录是否属于同一套安装（相等，或互为父子）
    param([string]$A, [string]$B)

    if (-not $A -or -not $B) { return $false }
    $a = $A.TrimEnd('\')
    $b = $B.TrimEnd('\')
    if ((-not $a) -or (-not $b)) { return $false }
    if ([string]::Equals($a, $b, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    if ($a.StartsWith($b + '\', [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    if ($b.StartsWith($a + '\', [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    return $false
}

function Get-ServiceInstallDir {
    # 从服务注册表 ImagePath 反推 exe 所在目录
    $key = "HKLM:\SYSTEM\CurrentControlSet\Services\$ServiceName"
    $ip = $null
    try { $ip = (Get-ItemProperty -Path $key -Name "ImagePath" -ErrorAction Stop).ImagePath } catch { return $null }
    if (-not $ip) { return $null }
    $raw = [Environment]::ExpandEnvironmentVariables([string]$ip)
    $m = [regex]::Match($raw, '^\s*"?([A-Za-z]:\\[^"]+?\.exe)')
    if (-not $m.Success) { return $null }
    try { return (Split-Path -Parent $m.Groups[1].Value) } catch { return $null }
}

function Stop-Targets {
    param([string]$Dir)

    # 只有在目标目录确实是这个服务的安装目录（或位于其下/其父级）时才动服务，
    # 避免处理 A 目录时把 B 目录那套安装的服务停掉。
    $svcDir = Get-ServiceInstallDir
    $touchService = $true
    if ($Dir -and $svcDir -and -not (Test-DirRelated $svcDir $Dir)) {
        $touchService = $false
        Write-Note "服务 $ServiceName 属于另一处安装（$svcDir），跳过服务操作。"
    }

    if ($touchService) {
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
            if ($normDir -and (-not $procPath)) {
                Write-Warn "无法确认进程路径，已跳过：$pn（如需结束请手动操作）"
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
    param([string]$Dir, [switch]$Preview, [switch]$Quiet, [switch]$NoDetail)

    $patched = 0
    $skipped = 0
    $failed = 0
    $details = @()
    $script:RefText = $null

    foreach ($file in $TargetFiles) {
        $path = Join-Path $Dir $file
        if (-not (Test-Path -LiteralPath $path)) {
            if (-not $Quiet) { Write-Warn "跳过（不存在）：$file" }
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
            if (-not $Quiet) { Write-Warn "跳过（无版本信息可改，或已经是全 9 状态）：$file" }
            $skipped++
            continue
        }

        if (-not $NoDetail) {
            Write-Note "—— $file"
            foreach ($c in $changes) { Write-Note "     $c" }
        }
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
    param([string]$Dir, [switch]$Preview, [switch]$Quiet)

    $restored = 0
    $skipped = 0
    $failed = 0
    $details = @()

    foreach ($file in $TargetFiles) {
        $path = Join-Path $Dir $file
        $bak = "$path.bak"

        if (-not (Test-Path -LiteralPath $bak)) {
            if (-not $Quiet) { Write-Warn "没有备份，跳过：$file" }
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
            if (-not $Quiet) { Write-Note "已是备份状态，跳过：$file" }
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

# ================= 交互界面 =================
# 设计目标：默认双击/右键运行即进入菜单，不需要记任何参数。
# 参数仍保留，供自动化（-Yes / -DryRun / -Restore / -InstallDir）使用。

$script:WorkDir = ""
$script:IsAdmin = $false
$script:Status = $null

function Write-Title {
    param([string]$Text)
    Write-Host ""
    Write-Host ("=" * 64) -ForegroundColor DarkCyan
    Write-Host ("  " + $Text) -ForegroundColor Cyan
    Write-Host ("=" * 64) -ForegroundColor DarkCyan
}

function Write-Step {
    param([string]$Index, [string]$Text)
    Write-Host ""
    Write-Host ("  [" + $Index + "] ") -ForegroundColor DarkGray -NoNewline
    Write-Host $Text -ForegroundColor White
}

function Write-Detail {
    param([string]$Text)
    Write-Host ("        " + $Text) -ForegroundColor Gray
}

function Show-Problem {
    param([string]$What, [string[]]$Hints)
    Write-Host ""
    Write-Host ("  ✗ " + $What) -ForegroundColor Red
    if ($Hints) {
        foreach ($h in $Hints) { Write-Host ("    · " + $h) -ForegroundColor Yellow }
    }
}

function Wait-Continue {
    param([string]$Prompt = "  按回车返回主菜单…")
    if ($NoPause) { return }
    try { Read-Host $Prompt | Out-Null } catch { }
}

# ---------------- 状态读取 ----------------
function Get-TargetState {
    # 返回 State: Missing / Patched / Pending / NoVersion / Unknown
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) { return [pscustomobject]@{ State = 'Missing'; Version = '' } }

    $data = $null
    try { $data = [System.IO.File]::ReadAllBytes($Path) } catch { return [pscustomobject]@{ State = 'Unknown'; Version = '' } }

    $texts = Get-VersionTexts -Data $data
    $ver = $null
    if ($texts.FileVersion) { $ver = $texts.FileVersion }
    elseif ($texts.ProductVersion) { $ver = $texts.ProductVersion }

    if ($ver) {
        if ($ver -match '^9+(\.9+)+$') { return [pscustomobject]@{ State = 'Patched'; Version = $ver } }
        return [pscustomobject]@{ State = 'Pending'; Version = $ver }
    }

    $blocks = @(Get-NumericBlocks -Data $data)
    if ($blocks.Count -gt 0) {
        $comps = @(Split-VersionWord -Value $blocks[0].FileMS) + @(Split-VersionWord -Value $blocks[0].FileLS)
        $allMax = $true
        foreach ($c in $comps) { if (($c -ne 9) -and ($c -ne 65535)) { $allMax = $false } }
        if ($allMax) { return [pscustomobject]@{ State = 'Patched'; Version = '(数值)' } }
        return [pscustomobject]@{ State = 'Pending'; Version = '(数值)' }
    }

    return [pscustomobject]@{ State = 'NoVersion'; Version = '' }
}

function Update-Status {
    param([string]$Dir)

    $st = @{
        Total = 0; Patched = 0; Pending = 0; NoVersion = 0; Missing = 0; Unknown = 0
        Items = @()
    }
    if ($Dir) {
        foreach ($f in $TargetFiles) {
            $r = Get-TargetState -Path (Join-Path $Dir $f)
            $st[$r.State] = [int]$st[$r.State] + 1
            $st.Total = [int]$st.Total + 1
            $st.Items += [pscustomobject]@{ File = $f; State = $r.State; Version = $r.Version }
        }
    }
    $script:Status = $st
    return $st
}

# ---------------- 目录解析 ----------------
function Get-WorkDir {
    # 已确定就复用；否则自动探测。失败返回 $null（由调用方给友好提示）。
    if ($script:WorkDir -and (Test-InstallDir $script:WorkDir)) { return $script:WorkDir }

    if ($InstallDir) {
        $p = "$InstallDir".Trim().Trim('"').TrimEnd('\')
        if (Test-InstallDir $p) {
            $script:WorkDir = Get-NormalizedDir $p
            return $script:WorkDir
        }
    }

    Write-Detail "正在自动探测（App Paths / 服务 / 卸载项 / 厂商键 / 进程 / 常见路径 / 扫描）…"
    $d = Find-InstallDir -NoPrompt:(-not $script:IsAdmin)
    if ($d) { $script:WorkDir = $d }
    return $d
}

function Set-WorkDirInteractive {
    Write-Title "④ 更换 / 手工指定安装目录"
    Write-Host "  直接回车 = 重新自动探测      输入 q = 放弃返回" -ForegroundColor Gray

    $ans = $null
    try { $ans = Read-Host "  安装目录" } catch { return }
    if ($null -eq $ans) { return }
    $ans = "$ans".Trim().Trim('"').TrimEnd('\')

    if ($ans -eq 'q' -or $ans -eq 'Q') { return }
    if (-not $ans) {
        $script:WorkDir = ""
        $d = Find-InstallDir
        if ($d) {
            $script:WorkDir = $d
            Write-Ok ("  已定位：" + $d)
        }
        return
    }

    if (-not (Test-InstallDir $ans)) {
        Show-Problem ("这个目录里没有目标程序：" + $ans) @(
            "请指向包含 GameViewer.exe 的目录，通常是 ...\Netease\GameViewer\bin",
            "右键地址栏粘贴路径时注意去掉多余引号"
        )
        return
    }
    $script:WorkDir = Get-NormalizedDir $ans
    Write-Ok ("  已设置为：" + $script:WorkDir)
}

function Restart-Elevated {
    $self = $PSCommandPath
    if (-not $self) {
        Show-Problem "当前是内存方式运行（irm | iex），无法自我提权。" @(
            "请另开一个「以管理员身份运行」的 PowerShell 窗口",
            "再执行一次远程命令即可（它会自动申请提权）"
        )
        return
    }
    try {
        Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $self + '"'))
        Write-Ok "  已在新窗口以管理员身份启动，请到新窗口继续操作。"
    } catch {
        Show-Problem ("提权失败：" + $_.Exception.Message) @(
            "可能是在 UAC 弹窗里点了「否」",
            "也可以手动：右键脚本 → 以管理员身份运行"
        )
    }
}

# ---------------- 三项主功能 ----------------
function Invoke-PatchFlow {
    Write-Title "① 一键禁用强制更新"

    if (-not (Assert-SacOk)) { return }

    Write-Step "1/5" "定位 UU远程 安装目录"
    $dir = Get-WorkDir
    if (-not $dir) {
        Show-Problem "没能自动找到 UU远程 安装目录。" @(
            "确认本机已安装官方 UU远程（脚本找的是 GameViewer.exe）",
            "以管理员身份运行后重试（注册表/服务信息更完整）",
            "用菜单 4) 手工指定安装目录，例如 C:\Program Files\Netease\GameViewer\bin"
        )
        return
    }
    Write-Detail ("目录：" + $dir)

    Write-Step "2/5" "校验目标文件"
    $missing = @(Get-MissingTargets -Dir $dir)
    $present = $TargetFiles.Count - $missing.Count
    if ($present -eq 0) {
        Show-Problem "这个目录里没有任何目标程序。" @(
            "可能指向了错误的目录",
            "用菜单 4) 重新指定，通常应指向 ...\Netease\GameViewer\bin"
        )
        return
    }
    if ($missing.Count -gt 0) {
        Show-Problem ("只找到 {0}/{1} 个目标文件，缺少：{2}" -f $present, $TargetFiles.Count, ($missing -join '、')) @(
            "可能是官方改动了文件构成，不影响已有文件的处理",
            ("继续只会处理存在的 {0} 个文件，其余跳过" -f $present)
        )
        if (-not $AllowPartial) {
            if (-not (Confirm-Action -Question "  仍要继续吗？")) {
                Write-Detail "已取消，未做任何修改。"
                return
            }
        }
    } else {
        Write-Detail ("{0}/{0} 个目标文件齐全" -f $TargetFiles.Count)
    }

    Write-Step "3/5" "预演分析（只读，不修改任何文件）"
    $plan = $null
    try {
        $plan = Invoke-Patch -Dir $dir -Preview -Quiet
    } catch {
        Show-Problem ("分析失败：" + $_.Exception.Message) @(
            "文件可能被其它程序锁定，先完全退出 UU远程 再试",
            "确认是管理员身份运行"
        )
        return
    }

    if ($plan.Patched -eq 0) {
        Write-Detail "分析结果：没有需要改动的文件"
        Write-Host ""
        Write-Ok "  当前已经是禁用状态，无需处理。"
        if ($plan.Failed -gt 0) {
            Show-Problem ("有 {0} 个文件分析异常" -f $plan.Failed) @(
                "可先执行菜单 2) 恢复官方原版，或重装 UU远程 后再试"
            )
        }
        return
    }
    Write-Detail ("将修改 {0} 个文件，跳过 {1} 个" -f $plan.Patched, $plan.Skipped)

    Write-Step "4/5" "结束相关进程 → 自动备份(.bak) → 写入"
    $r = $null
    try {
        Stop-Targets -Dir $dir
        $r = Invoke-Patch -Dir $dir -Quiet -NoDetail
    } catch {
        Show-Problem ("执行过程中出错：" + $_.Exception.Message) @(
            "文件被占用：请完全退出 UU远程（含右下角托盘图标）后重试",
            "写入 Program Files 需要管理员权限",
            "已改动的文件都留有 .bak，可用菜单 2) 还原"
        )
        return
    } finally {
        Start-Targets
    }

    Write-Step "5/5" "校验结果"
    $st = Update-Status -Dir $dir
    Write-Detail ("已禁用 {0} 个 / 未处理 {1} 个 / 无版本资源 {2} 个" -f $st.Patched, $st.Pending, $st.NoVersion)

    if ($r -and $r.Failed -gt 0) {
        Show-Problem ("有 {0} 个文件处理失败（成功 {1} 个）" -f $r.Failed, $r.Patched) @(
            "多半是文件被占用：完全退出 UU远程 后重跑一次即可",
            "失败的文件已自动用 .bak 还原，不会留下半成品",
            "反复失败可用菜单 2) 恢复官方原版后重装客户端"
        )
        return
    }

    Write-Host ""
    Write-Ok ("  完成：{0} 个文件已改为全 9 版本。" -f $r.Patched)
    Write-Detail "重新打开 UU远程 就不会再提示强制更新。"
    Write-Detail "随时可以用菜单 2) 一键恢复官方原版。"
}

function Invoke-RestoreFlow {
    Write-Title "② 一键恢复官方原版"

    Write-Step "1/4" "定位 UU远程 安装目录"
    $dir = Get-WorkDir
    if (-not $dir) {
        Show-Problem "没能自动找到 UU远程 安装目录。" @(
            "用菜单 4) 手工指定安装目录",
            "或以管理员身份运行后重试"
        )
        return
    }
    Write-Detail ("目录：" + $dir)

    Write-Step "2/4" "检查备份文件"
    $withBak = @()
    foreach ($f in $TargetFiles) {
        if (Test-Path -LiteralPath (Join-Path $dir ($f + ".bak"))) { $withBak += $f }
    }
    if ($withBak.Count -eq 0) {
        Show-Problem "没有找到任何 .bak 备份，无法恢复。" @(
            "说明这台机器可能从未打过本补丁，本来就无需恢复",
            "如果只是想确认状态，可用菜单 3) 预演（只读）"
        )
        return
    }
    Write-Detail ("可还原 {0} 个文件：{1}" -f $withBak.Count, ($withBak -join '、'))

    Write-Step "3/4" "结束相关进程 → 还原 → 校验"
    $r = $null
    try {
        Stop-Targets -Dir $dir
        $r = Invoke-Restore -Dir $dir -Quiet
    } catch {
        Show-Problem ("还原过程中出错：" + $_.Exception.Message) @(
            "文件被占用：请完全退出 UU远程 后重试",
            "需要管理员权限才能写入 Program Files"
        )
        return
    } finally {
        Start-Targets
    }

    Write-Step "4/4" "汇总"
    $st = Update-Status -Dir $dir
    Write-Detail ("当前状态：已禁用 {0} 个 / 未处理 {1} 个" -f $st.Patched, $st.Pending)

    if ($r -and $r.Failed -gt 0) {
        Show-Problem ("有 {0} 个文件还原失败" -f $r.Failed) @(
            "文件被占用是最常见原因，完全退出 UU远程 后再试",
            "备份没有被删除，可以反复重试"
        )
        return
    }

    Write-Host ""
    Write-Ok ("  完成：{0} 个文件已还原为官方原版。" -f $r.Restored)
    Write-Detail "UU远程 可能会提示更新，按正常流程升级即可。"
}

function Invoke-PlanFlow {
    Write-Title "③ 仅预演（不修改任何文件）"

    Write-Step "1/3" "定位安装目录"
    $dir = Get-WorkDir
    if (-not $dir) {
        Show-Problem "没能自动找到 UU远程 安装目录。" @("用菜单 4) 手工指定")
        return
    }
    Write-Detail ("目录：" + $dir)

    Write-Step "2/3" "读取当前状态"
    $st = Update-Status -Dir $dir
    Write-Host ""
    foreach ($it in $st.Items) {
        $label = $it.State
        $color = "Gray"
        if ($it.State -eq 'Patched') { $label = "已禁用"; $color = "Green" }
        elseif ($it.State -eq 'Pending') { $label = "未处理"; $color = "Yellow" }
        elseif ($it.State -eq 'Missing') { $label = "缺失"; $color = "DarkGray" }
        elseif ($it.State -eq 'NoVersion') { $label = "无版本资源"; $color = "DarkGray" }
        Write-Host ("        {0,-24} " -f $it.File) -NoNewline -ForegroundColor Gray
        Write-Host ("{0,-12}" -f $label) -NoNewline -ForegroundColor $color
        Write-Host $it.Version -ForegroundColor DarkGray
    }

    Write-Step "3/3" "预演分析"
    try {
        $plan = Invoke-Patch -Dir $dir -Preview -Quiet
    } catch {
        Show-Problem ("分析失败：" + $_.Exception.Message) @("文件被占用时先退出 UU远程 再试")
        return
    }

    Write-Host ""
    if ($plan.Patched -eq 0) {
        Write-Ok "  没有需要改动的文件（已是禁用状态，或本机版本无需处理）。"
    } else {
        Write-Ok ("  若执行，将修改 {0} 个文件（跳过 {1} 个）。" -f $plan.Patched, $plan.Skipped)
        Write-Detail "选择菜单 1) 即可自动备份并执行。"
    }
}

# ---------------- 菜单 ----------------
function Show-Header {
    Write-Host ""
    Write-Host "  UU远程 · 去强制更新 / 恢复工具   v5" -ForegroundColor Cyan
    Write-Host "  纯本地操作：不联网、不上传、只改动安装目录内 7 个文件" -ForegroundColor DarkGray
    Write-Host ("-" * 64) -ForegroundColor DarkGray

    Write-Host "  权限：" -NoNewline -ForegroundColor Gray
    if ($script:IsAdmin) {
        Write-Host "管理员" -ForegroundColor Green -NoNewline
    } else {
        Write-Host "未提权（可能无法写入 Program Files）" -ForegroundColor Yellow -NoNewline
    }
    Write-Host ""

    if ($script:SacState) {
        Write-Host "  安全：" -NoNewline -ForegroundColor Gray
        $color = "DarkGray"
        switch ($script:SacState.Level) {
            'Off'     { $color = "Green" }
            'Enforce' { $color = "Red" }
            'Eval'    { $color = "Yellow" }
        }
        Write-Host $script:SacState.Text -ForegroundColor $color
    }

    Write-Host "  目录：" -NoNewline -ForegroundColor Gray
    if ($script:WorkDir) {
        Write-Host $script:WorkDir -ForegroundColor White
    } else {
        Write-Host "尚未定位（选择 1/2 会自动探测）" -ForegroundColor DarkGray
    }

    if ($script:Status -and $script:Status.Total -gt 0) {
        Write-Host "  状态：" -NoNewline -ForegroundColor Gray
        Write-Host ("已禁用 " + $script:Status.Patched + " 个") -ForegroundColor Green -NoNewline
        Write-Host ("  ·  未处理 " + $script:Status.Pending + " 个") -ForegroundColor Yellow -NoNewline
        if ($script:Status.NoVersion -gt 0) { Write-Host ("  ·  无版本资源 " + $script:Status.NoVersion + " 个") -ForegroundColor DarkGray -NoNewline }
        if ($script:Status.Missing -gt 0) { Write-Host ("  ·  缺失 " + $script:Status.Missing + " 个") -ForegroundColor DarkGray -NoNewline }
        Write-Host ""
    }
}

function Show-Menu {
    Write-Host ("-" * 64) -ForegroundColor DarkGray
    Write-Host "  1) 一键禁用强制更新   （自动定位 → 预演 → 备份 → 执行）" -ForegroundColor White
    Write-Host "  2) 一键恢复官方原版   （用 .bak 还原）" -ForegroundColor White
    Write-Host "  3) 仅预演，看看会改什么（不修改任何文件）" -ForegroundColor Gray
    Write-Host "  4) 更换 / 手工指定安装目录" -ForegroundColor Gray
    if (-not $script:IsAdmin) {
        Write-Host "  5) 以管理员身份重新启动本工具" -ForegroundColor Yellow
    }
    if ($script:SacState -and $script:SacState.Level -eq 'Enforce') {
        Write-Host "  6) 检查 / 尝试关闭「智能应用控制」（关闭后才能打补丁）" -ForegroundColor Yellow
    }
    Write-Host "  0) 退出" -ForegroundColor Gray
    Write-Host ("-" * 64) -ForegroundColor DarkGray
}

function Invoke-MainMenu {
    $script:IsAdmin = Test-Admin
    $script:SacState = Get-SacState

    # 显式指定的目录优先，不被自动探测覆盖
    if ($InstallDir) {
        $p0 = "$InstallDir".Trim().Trim('"').TrimEnd('\')
        if (Test-InstallDir $p0) { $script:WorkDir = Get-NormalizedDir $p0 }
    }

    if (-not $script:WorkDir) {
        Write-Note "正在读取当前状态…"
        $d = $null
        try { $d = Find-InstallDir -NoPrompt } catch { $d = $null }
        if ($d) { $script:WorkDir = $d }
    }
    Update-Status -Dir $script:WorkDir | Out-Null

    while ($true) {
        Show-Header
        Show-Menu

        $choice = $null
        try { $choice = Read-Host "  请选择" } catch { $choice = "0" }
        if ($null -eq $choice) { $choice = "0" }
        $choice = "$choice".Trim()

        if ($choice -eq '0' -or $choice -eq '') {
            Write-Host ""
            Write-Note "  已退出，未做任何修改。"
            return 0
        }

        switch ($choice) {
            '1' {
                Invoke-PatchFlow
                Wait-Continue
                Update-Status -Dir $script:WorkDir | Out-Null
            }
            '2' {
                Invoke-RestoreFlow
                Wait-Continue
                Update-Status -Dir $script:WorkDir | Out-Null
            }
            '3' {
                Invoke-PlanFlow
                Wait-Continue
            }
            '4' {
                Set-WorkDirInteractive
                Update-Status -Dir $script:WorkDir | Out-Null
                Wait-Continue
            }
            '5' {
                if ($script:IsAdmin) {
                    Write-Note "  当前已经是管理员身份。"
                    Wait-Continue
                } else {
                    Restart-Elevated
                    return 0
                }
            }
            '6' {
                Write-Title "⑥ 智能应用控制"
                $sac = Get-SacState
                $script:SacState = $sac
                Write-Note ("  当前状态：" + $sac.Text)
                Write-Host ""
                if ($sac.Level -eq 'Off') {
                    Write-Ok "  已经是关闭状态，可以直接选 1) 打补丁。"
                } else {
                    Write-Warn "  关闭方法（推荐，官方途径）："
                    Write-Note "    设置 → 隐私和安全性 → Windows 安全中心 → 应用和浏览器控制 → 智能应用控制 → 关闭"
                    Write-Host ""
                    Write-Warn "  也可以让本脚本直接改注册表尝试关闭（需重启生效，且不可逆）："
                    if (-not (Confirm-Action -Question "  现在尝试改注册表关闭智能应用控制吗？")) {
                        Write-Note "  已取消。"
                    } else {
                        [void](Disable-Sac)
                    }
                }
                $script:SacState = Get-SacState
                Wait-Continue
            }
            default {
                Write-Warn ("  无效输入：" + $choice + "  请输入 0 - 6")
                Start-Sleep -Milliseconds 700
            }
        }
    }
}

# ---------------- 自动化（带参数时走这里，保持旧行为）----------------
function Invoke-BatchMode {
    if (-not $SkipAdminCheck -and -not (Test-Admin)) {
        Write-Fail "请以管理员身份运行（右键 → 以管理员身份运行）。"
        return 1
    }

    # 打补丁前先确认智能应用控制不会拦
    if (-not (Assert-SacOk)) {
        Write-Fail "已中止：请先关闭「智能应用控制」后重试（详见 README）。"
        return 1
    }

    $dir = ""
    if ($InstallDir) {
        $dir = "$InstallDir".Trim().Trim('"').TrimEnd('\')
        if (-not (Test-InstallDir $dir)) { $dir = "" }
    }
    if (-not $dir) { $dir = Find-InstallDir }
    if ($null -eq $dir) { $dir = "" }
    if (-not $dir) {
        Write-Fail "没有可用的安装目录，已退出。"
        return 1
    }

    $missing = @(Get-MissingTargets -Dir $dir)
    if (($missing.Count -gt 0) -and (-not $AllowPartial)) {
        Write-Warn ("目录缺少 {0} 个目标文件：{1}" -f $missing.Count, ($missing -join '、'))
    }

    Write-Note ("安装目录：" + $dir)

    if ($Restore) {
        $plan = Invoke-Restore -Dir $dir -Preview
    } else {
        $plan = Invoke-Patch -Dir $dir -Preview
    }

    $pending = $plan.Patched
    if ($Restore) { $pending = $plan.Restored }

    Write-Note ""
    Write-Note ("分析结果：待处理 {0} 个，跳过 {1} 个，异常 {2} 个" -f $pending, $plan.Skipped, $plan.Failed)

    if ($pending -eq 0) {
        if ($plan.Failed -gt 0) { return 2 }
        Write-Ok "没有需要改动的文件。"
        return 0
    }
    if ($DryRun) {
        Write-Warn "已按 -DryRun 停止，以上改动并未执行。"
        return 0
    }
    if (-not (Confirm-Action -Question "  确认执行吗？" -AutoYes:$Yes)) {
        Write-Warn "已取消，未做任何修改。"
        return 0
    }

    Stop-Targets -Dir $dir
    try {
        if ($Restore) {
            $r = Invoke-Restore -Dir $dir
            Write-Note ("还原完成：成功 {0} 个，跳过 {1} 个，失败 {2} 个。" -f $r.Restored, $r.Skipped, $r.Failed)
            if ($r.Failed -gt 0) { return 2 }
            return 0
        }
        $r = Invoke-Patch -Dir $dir
        Write-Note ("完成：成功 {0} 个，跳过 {1} 个，失败 {2} 个。" -f $r.Patched, $r.Skipped, $r.Failed)
        if ($r.Failed -gt 0) { return 2 }
        return 0
    } finally {
        Start-Targets
    }
}

# ================= 入口 =================

$exitCode = 0
try {
    if ($DisableSac) {
        Write-Title "关闭「智能应用控制」"
        $ok = Disable-Sac
        $exitCode = $(if ($ok) { 0 } else { 1 })
    } elseif ($Yes -or $DryRun -or $Restore) {
        $exitCode = Invoke-BatchMode
    } else {
        $exitCode = Invoke-MainMenu
    }
} catch {
    Write-Host ""
    Write-Fail ("发生意外错误：" + $_.Exception.Message)
    Write-Host "  可以把上面的报错发出来，或先尝试菜单 2) 恢复官方原版。" -ForegroundColor Yellow
    $exitCode = 1
} finally {
    if (-not $NoPause -and $PSCommandPath) {
        try { Read-Host "  按回车退出" | Out-Null } catch { }
    }
}

if ($PSCommandPath) { exit $exitCode }
