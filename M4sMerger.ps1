#requires -version 5.1
<#
  m4s 合并工具 · 图形界面版
  ------------------------------------------------------------
  用途：把 B 站等网站下载的两个 .m4s 文件（视频流 + 音频流）
        无损合成一个可以直接播放的 .mp4。
  依赖：ffmpeg（放在本脚本同目录、或 PATH 里、或常见安装位置都能自动找到）
  作者：小睦 / 和田
#>
param(
    # 支持从命令行/拖到 bat 上时带文件进来
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$Files
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

[System.Windows.Forms.Application]::EnableVisualStyles()
[System.Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false)

# ============================== 全局状态 ==============================
$script:AppDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $PSCommandPath }
$script:Ffmpeg = $null
$script:Items = New-Object System.Collections.ArrayList   # 用户加进来的文件
$script:Queue = @()                                       # 配对后的任务
$script:Rows = @()                                        # 列表里对应的行
$script:Index = 0
$script:Proc = $null
$script:ErrTask = $null
$script:OutTask = $null
$script:Running = $false
$script:InTick = $false
$script:LastOutDir = $null
$script:StartedAt = $null
$script:CrashLog = Join-Path $env:TEMP 'm4s_merger_error.log'

# 出问题时别让窗口无声消失：记日志 + 弹提示
function Write-Crash([string]$where, $err) {
    try {
        $line = "[{0}] {1}`r`n{2}`r`n" -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $where, $err
        Add-Content -LiteralPath $script:CrashLog -Value $line -Encoding UTF8
    }
    catch { }
}

[System.Windows.Forms.Application]::add_ThreadException({
        param($s, $e)
        Write-Crash 'UI异常' $e.Exception.ToString()
        try {
            [void][System.Windows.Forms.MessageBox]::Show(
                "出错了：$($e.Exception.Message)`r`n`r`n详细信息已记录到：`r`n$script:CrashLog",
                'm4s 合并工具', 'OK', 'Error')
        }
        catch { }
    })

# ============================== 找 ffmpeg ==============================
function Find-Ffmpeg {
    $cands = @(
        (Join-Path $script:AppDir 'ffmpeg.exe'),
        (Join-Path $script:AppDir 'bin\ffmpeg.exe')
    )
    foreach ($c in $cands) { if (Test-Path -LiteralPath $c) { return $c } }

    $cmd = Get-Command ffmpeg.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }

    $known = @(
        'D:\MSST\MSST-GUI-1.4.0\env\ffmpeg.exe',
        'D:\JianyingPro\8.1.1.12944\ffmpeg.exe',
        'D:\MitaCore260901\MitaCore260901\bin\ffmpeg.exe',
        'C:\ffmpeg\bin\ffmpeg.exe'
    )
    foreach ($p in $known) { if (Test-Path -LiteralPath $p) { return $p } }
    return $null
}

# ============================== 小工具函数 ==============================
function Get-UniqueOutPath([string]$dir, [string]$base) {
    $out = Join-Path $dir ($base + '.mp4')
    $i = 2
    while (Test-Path -LiteralPath $out) {
        $out = Join-Path $dir ('{0} ({1}).mp4' -f $base, $i)
        $i++
    }
    return $out
}

function Get-CommonName([string]$a, [string]$b) {
    $x = [System.IO.Path]::GetFileNameWithoutExtension($a)
    $y = [System.IO.Path]::GetFileNameWithoutExtension($b)
    $n = [Math]::Min($x.Length, $y.Length)
    $i = 0
    while ($i -lt $n -and $x[$i] -eq $y[$i]) { $i++ }
    $p = $x.Substring(0, $i).TrimEnd([char[]]@('.', '_', '-', ' ', '['))
    if ($p.Length -lt 2) { $p = $x }
    return $p
}

function Write-Log([string]$msg, [string]$color = '') {
    $stamp = (Get-Date).ToString('HH:mm:ss')
    $line = '[{0}] {1}' -f $stamp, $msg
    $log.AppendText($line + [Environment]::NewLine)
    $log.SelectionStart = $log.TextLength
    $log.ScrollToCaret()
    [System.Windows.Forms.Application]::DoEvents()
}

# ============================== 界面 ==============================
$form = New-Object System.Windows.Forms.Form
$form.Text = 'm4s 合并工具 · 小睦'
$form.StartPosition = 'CenterScreen'
$form.ClientSize = New-Object System.Drawing.Size(752, 620)
$form.MinimumSize = New-Object System.Drawing.Size(680, 560)
$form.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
$form.BackColor = [System.Drawing.Color]::FromArgb(247, 248, 250)
$form.AllowDrop = $true

$uiFontBig = New-Object System.Drawing.Font('Microsoft YaHei UI', 15, [System.Drawing.FontStyle]::Bold)
$uiFontHint = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)

$lblTitle = New-Object System.Windows.Forms.Label
$lblTitle.Text = 'm4s 合并工具'
$lblTitle.Font = $uiFontBig
$lblTitle.AutoSize = $true
$lblTitle.Location = New-Object System.Drawing.Point(18, 14)
$lblTitle.ForeColor = [System.Drawing.Color]::FromArgb(30, 33, 40)
$form.Controls.Add($lblTitle)

$lblSub = New-Object System.Windows.Forms.Label
$lblSub.Text = '视频流 + 音频流 → 无损合成 mp4（不转码，几秒完成）'
$lblSub.AutoSize = $true
$lblSub.Location = New-Object System.Drawing.Point(20, 46)
$lblSub.ForeColor = [System.Drawing.Color]::FromArgb(120, 128, 140)
$form.Controls.Add($lblSub)

$lblFf = New-Object System.Windows.Forms.Label
$lblFf.AutoSize = $false
$lblFf.AutoEllipsis = $true
$lblFf.Size = New-Object System.Drawing.Size(716, 17)
$lblFf.Location = New-Object System.Drawing.Point(20, 68)
$lblFf.Anchor = 'Top, Left, Right'
$lblFf.ForeColor = [System.Drawing.Color]::FromArgb(120, 128, 140)
$form.Controls.Add($lblFf)

$toolTip = New-Object System.Windows.Forms.ToolTip

# ---- 拖拽区 ----
$panelDrop = New-Object System.Windows.Forms.Panel
$panelDrop.Location = New-Object System.Drawing.Point(18, 94)
$panelDrop.Size = New-Object System.Drawing.Size(716, 92)
$panelDrop.Anchor = 'Top, Left, Right'
$panelDrop.BorderStyle = 'FixedSingle'
$panelDrop.BackColor = [System.Drawing.Color]::FromArgb(238, 244, 253)
$panelDrop.AllowDrop = $true
$form.Controls.Add($panelDrop)

$lblDrop = New-Object System.Windows.Forms.Label
$lblDrop.Dock = 'Fill'
$lblDrop.TextAlign = 'MiddleCenter'
$lblDrop.Text = "把 .m4s 文件直接拖到这里（可以一次拖很多个）`r`n需要的是一对两个：一个 _video、一个 _audio，自动配对"
$lblDrop.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10)
$lblDrop.ForeColor = [System.Drawing.Color]::FromArgb(70, 110, 175)
$lblDrop.AllowDrop = $true
$panelDrop.Controls.Add($lblDrop)

# ---- 按钮 ----
function New-Btn([string]$text, [int]$x, [int]$w) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $text
    $b.Location = New-Object System.Drawing.Point($x, 196)
    $b.Size = New-Object System.Drawing.Size($w, 32)
    $b.FlatStyle = 'System'
    $b.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
    $form.Controls.Add($b)
    return $b
}

$btnAdd = New-Btn '选择文件…' 18 110
$btnClear = New-Btn '清空列表' 136 96
$btnStart = New-Btn '开始合并' 240 118
$btnOpen = New-Btn '打开输出文件夹' 366 140

# ---- 任务列表 ----
$lv = New-Object System.Windows.Forms.ListView
$lv.Location = New-Object System.Drawing.Point(18, 238)
$lv.Size = New-Object System.Drawing.Size(716, 226)
$lv.Anchor = 'Top, Left, Right, Bottom'
$lv.View = 'Details'
$lv.FullRowSelect = $true
$lv.GridLines = $false
$lv.HeaderStyle = 'Nonclickable'
$lv.HideSelection = $false
$lv.BorderStyle = 'FixedSingle'
$lv.BackColor = [System.Drawing.Color]::White
[void]$lv.Columns.Add('视频文件', 250)
[void]$lv.Columns.Add('音频文件', 210)
[void]$lv.Columns.Add('输出文件名', 160)
[void]$lv.Columns.Add('状态', 80)
$form.Controls.Add($lv)

# ---- 进度条 + 日志 ----
$progress = New-Object System.Windows.Forms.ProgressBar
$progress.Location = New-Object System.Drawing.Point(18, 486)
$progress.Size = New-Object System.Drawing.Size(716, 14)
$progress.Anchor = 'Bottom, Left, Right'
$form.Controls.Add($progress)

$log = New-Object System.Windows.Forms.TextBox
$log.Location = New-Object System.Drawing.Point(18, 508)
$log.Size = New-Object System.Drawing.Size(716, 94)
$log.Anchor = 'Bottom, Left, Right'
$log.Multiline = $true
$log.ReadOnly = $true
$log.ScrollBars = 'Vertical'
$log.BackColor = [System.Drawing.Color]::FromArgb(252, 252, 253)
$log.ForeColor = [System.Drawing.Color]::FromArgb(90, 96, 106)
$log.Font = New-Object System.Drawing.Font('Consolas', 9)
$log.BorderStyle = 'FixedSingle'
$form.Controls.Add($log)

# 小标签，说明日志区
$lblLogTip = New-Object System.Windows.Forms.Label
$lblLogTip.Text = '运行记录'
$lblLogTip.AutoSize = $true
$lblLogTip.Location = New-Object System.Drawing.Point(18, 470)
$lblLogTip.Anchor = 'Bottom, Left'
$lblLogTip.ForeColor = [System.Drawing.Color]::FromArgb(140, 148, 158)
$form.Controls.Add($lblLogTip)
$progress.BringToFront()

# ============================== 配对逻辑 ==============================
function Rebuild-Queue {
    $script:Queue = @()
    $groups = @{}
    $unknownByDir = @{}

    foreach ($f in $script:Items) {
        $dir = [System.IO.Path]::GetDirectoryName($f)
        $base = [System.IO.Path]::GetFileNameWithoutExtension($f)
        $m = [regex]::Match($base, '(?i)^(?<k>.+?)[\.\-_\s](?<t>video|audio)$')
        if ($m.Success) {
            $key = '{0}|{1}' -f $dir.ToLower(), $m.Groups['k'].Value.ToLower()
            if (-not $groups.ContainsKey($key)) {
                $groups[$key] = @{ Dir = $dir; Name = $m.Groups['k'].Value; Video = $null; Audio = $null }
            }
            $kind = $m.Groups['t'].Value.ToLower()
            if ($kind -eq 'video') { if (-not $groups[$key].Video) { $groups[$key].Video = $f } }
            else { if (-not $groups[$key].Audio) { $groups[$key].Audio = $f } }
        }
        else {
            if (-not $unknownByDir.ContainsKey($dir)) {
                $unknownByDir[$dir] = New-Object System.Collections.ArrayList
            }
            [void]$unknownByDir[$dir].Add($f)
        }
    }

    $tmp = New-Object System.Collections.ArrayList
    foreach ($g in $groups.Values) {
        $vid = $g.Video
        $aud = $g.Audio
        if (-not $vid -and -not $aud) { continue }
        # 只下到了音频流（没有视频）：当一个普通文件转封装，不能硬拼
        if (-not $vid -and $aud) { $vid = $aud; $aud = $null }
        [void]$tmp.Add([pscustomobject]@{
                Dir = $g.Dir; Name = $g.Name; Video = $vid; Audio = $aud; State = 'pending'
            })
    }

    # 文件名里没有 _video/_audio 标记的，同目录内按顺序两两配对
    foreach ($dir in $unknownByDir.Keys) {
        $list = @($unknownByDir[$dir] | Sort-Object)
        for ($i = 0; $i -lt $list.Count; $i += 2) {
            $a = $list[$i]
            if ($i + 1 -lt $list.Count) {
                $b = $list[$i + 1]
                [void]$tmp.Add([pscustomobject]@{
                        Dir = $dir; Name = (Get-CommonName $a $b); Video = $a; Audio = $b; State = 'pending'
                    })
            }
            else {
                [void]$tmp.Add([pscustomobject]@{
                        Dir = $dir; Name = [System.IO.Path]::GetFileNameWithoutExtension($a); Video = $a; Audio = $null; State = 'pending'
                    })
            }
        }
    }

    $script:Queue = @($tmp | Sort-Object -Property @{ Expression = { [System.IO.Path]::GetFileName($_.Video) } })

    # 算输出路径：先按名字去掉旧文件冲突，再统一刷新界面
    foreach ($job in $script:Queue) {
        $job | Add-Member -NotePropertyName Out -NotePropertyValue '' -Force
    }
    $used = @{}
    foreach ($job in $script:Queue) {
        $base = $job.Name
        $out = Join-Path $job.Dir ($base + '.mp4')
        $i = 2
        while ((Test-Path -LiteralPath $out) -or $used.ContainsKey($out)) {
            $out = Join-Path $job.Dir ('{0} ({1}).mp4' -f $base, $i)
            $i++
        }
        $used[$out] = $true
        $job.Out = $out
    }

    Refresh-List
}

function Refresh-List {
    $lv.BeginUpdate()
    $lv.Items.Clear()
    $script:Rows = @()
    foreach ($job in $script:Queue) {
        $it = New-Object System.Windows.Forms.ListViewItem([System.IO.Path]::GetFileName($job.Video))
        [void]$it.SubItems.Add($(if ($job.Audio) { [System.IO.Path]::GetFileName($job.Audio) }else { '（只有单个文件，直接转封装）' }))
        [void]$it.SubItems.Add([System.IO.Path]::GetFileName($job.Out))
        [void]$it.SubItems.Add($(switch ($job.State) {
                    'pending' { '等待' }
                    'running' { '处理中…' }
                    'done' { '完成' }
                    'failed' { '失败' }
                }))
        switch ($job.State) {
            'done' { $it.ForeColor = [System.Drawing.Color]::FromArgb(16, 130, 84) }
            'failed' { $it.ForeColor = [System.Drawing.Color]::FromArgb(196, 56, 56) }
            default { $it.ForeColor = [System.Drawing.Color]::FromArgb(40, 44, 52) }
        }
        [void]$lv.Items.Add($it)
        $script:Rows += $it
    }
    $lv.EndUpdate()
    $lblDrop.Text = if ($script:Queue.Count -gt 0) {
        '已加入 {0} 个任务。可以继续拖文件进来，然后点「开始合并」' -f $script:Queue.Count
    }
    else {
        "把 .m4s 文件直接拖到这里（可以一次拖很多个）`r`n需要的是一对两个：一个 _video、一个 _audio，自动配对"
    }
    [System.Windows.Forms.Application]::DoEvents()
}

function Update-RowState([int]$i) {
    if ($i -lt 0 -or $i -ge $script:Rows.Count) { return }
    $job = $script:Queue[$i]
    $it = $script:Rows[$i]
    $it.SubItems[3].Text = switch ($job.State) {
        'pending' { '等待' }
        'running' { '处理中…' }
        'done' { '完成' }
        'failed' { '失败' }
    }
    switch ($job.State) {
        'done' { $it.ForeColor = [System.Drawing.Color]::FromArgb(16, 130, 84) }
        'failed' { $it.ForeColor = [System.Drawing.Color]::FromArgb(196, 56, 56) }
        'running' { $it.ForeColor = [System.Drawing.Color]::FromArgb(40, 90, 180) }
        default { $it.ForeColor = [System.Drawing.Color]::FromArgb(40, 44, 52) }
    }
    [System.Windows.Forms.Application]::DoEvents()
}

# ============================== 添加文件 ==============================
function Add-FilePaths([string[]]$paths) {
    $added = 0
    $skipped = 0
    foreach ($p in $paths) {
        if (-not $p) { continue }
        if (-not (Test-Path -LiteralPath $p)) { $skipped++; continue }
        $item = Get-Item -LiteralPath $p
        if ($item.PSIsContainer) {
            # 拖了个文件夹进来：递归找里面的 m4s
            $inner = @(Get-ChildItem -LiteralPath $item.FullName -Recurse -Filter '*.m4s' -File | Select-Object -First 200)
            foreach ($x in $inner) {
                if (-not $script:Items.Contains($x.FullName)) { [void]$script:Items.Add($x.FullName); $added++ }
            }
            continue
        }
        if ($item.Extension.ToLower() -notin @('.m4s', '.mp4', '.m4a', '.webm', '.mp4v', '.aac', '.flac', '.mka')) {
            $skipped++
            continue
        }
        if (-not $script:Items.Contains($item.FullName)) {
            [void]$script:Items.Add($item.FullName)
            $added++
        }
    }
    if ($added -gt 0) {
        Write-Log ('加入 {0} 个文件' -f $added)
        Rebuild-Queue
    }
    if ($skipped -gt 0) {
        Write-Log ('忽略了 {0} 个非视频/音频文件' -f $skipped)
    }
}

# ============================== 合并流程 ==============================
function Set-UiRunning([bool]$on) {
    $script:Running = $on
    $btnStart.Enabled = -not $on
    $btnAdd.Enabled = -not $on
    $btnClear.Enabled = -not $on
    if ($on) {
        $btnStart.Text = '正在合并…'
        $progress.Style = 'Marquee'
        $progress.MarqueeAnimationSpeed = 30
    }
    else {
        $btnStart.Text = '开始合并'
        $progress.Style = 'Blocks'
        $progress.MarqueeAnimationSpeed = 0
        $progress.Value = 0
    }
    [System.Windows.Forms.Application]::DoEvents()
}

function Start-Queue {
    # 跳过已完成的任务，找下一个要做的
    while ($script:Index -lt $script:Queue.Count -and $script:Queue[$script:Index].State -eq 'done') {
        $script:Index++
    }

    if ($script:Index -ge $script:Queue.Count) {
        $script:Timer.Stop()
        $script:Proc = $null
        Set-UiRunning $false
        $ok = @($script:Queue | Where-Object { $_.State -eq 'done' }).Count
        $bad = @($script:Queue | Where-Object { $_.State -eq 'failed' }).Count
        if ($bad -eq 0) {
            Write-Log ('全部完成：{0} 个文件成功' -f $ok)
            $lblDrop.Text = '全部完成！mp4 就在原 m4s 文件旁边，点「打开输出文件夹」就能看到'
        }
        else {
            Write-Log ('结束：成功 {0} 个，失败 {1} 个（失败原因见上面）' -f $ok, $bad)
        }
        return
    }

    $job = $script:Queue[$script:Index]
    $job.State = 'running'
    Update-RowState $script:Index

    $v = $job.Video
    $a = $job.Audio
    $out = $job.Out
    if (-not $v -and $a) { $v = $a; $a = $null }

    if ($a) {
        Write-Log ('合并：{0} + {1}' -f [System.IO.Path]::GetFileName($v), [System.IO.Path]::GetFileName($a))
        $argList = @('-y', '-nostdin', '-nostats', '-hide_banner', '-loglevel', 'error', '-i', "`"$v`"", '-i', "`"$a`"", '-c', 'copy', '-movflags', '+faststart', "`"$out`"")
    }
    else {
        Write-Log ('单文件转封装：{0}' -f [System.IO.Path]::GetFileName($v))
        $argList = @('-y', '-nostdin', '-nostats', '-hide_banner', '-loglevel', 'error', '-i', "`"$v`"", '-c', 'copy', "`"$out`"")
    }

    $script:StartedAt = Get-Date
    try {
        # 用 .NET Process + ReadToEndAsync 拿 stderr：
        # 不用 PowerShell 的事件回调（线程池里跑 PS 脚本会和主线程抢运行空间，界面会崩）
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $script:Ffmpeg
        $psi.Arguments = ($argList -join ' ')
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardError = $true
        $psi.RedirectStandardOutput = $true

        $p = New-Object System.Diagnostics.Process
        $p.StartInfo = $psi
        [void]$p.Start()
        $script:ErrTask = $p.StandardError.ReadToEndAsync()
        $script:OutTask = $p.StandardOutput.ReadToEndAsync()
        $script:Proc = $p
    }
    catch {
        $job.State = 'failed'
        Write-Log ('启动 ffmpeg 失败：' + $_.Exception.Message)
        Update-RowState $script:Index
        $script:Index++
        Start-Queue
        return
    }
    $script:Timer.Start()
}

function Complete-Current([object]$procObj) {
    $exitCode = $null
    try {
        # WaitForExit 会等异步 stderr 读完，避免日志缺尾巴
        $procObj.WaitForExit()
        $exitCode = $procObj.ExitCode
    }
    catch { $exitCode = -1 }
    $job = $script:Queue[$script:Index]

    $okOut = $false
    if (Test-Path -LiteralPath $job.Out) {
        $fi = Get-Item -LiteralPath $job.Out
        if ($fi.Length -gt 0 -and $fi.LastWriteTime -ge $script:StartedAt.AddSeconds(-2)) { $okOut = $true }
    }

    if ($exitCode -eq 0 -and $okOut) {
        $job.State = 'done'
        $mb = [math]::Round((Get-Item -LiteralPath $job.Out).Length / 1MB, 1)
        Write-Log ('  完成 → {0}（{1} MB）' -f [System.IO.Path]::GetFileName($job.Out), $mb)
        $script:LastOutDir = $job.Dir
    }
    else {
        $job.State = 'failed'
        Write-Log ('  失败（ffmpeg 退出码 {0}）' -f $exitCode)
        $errText = ''
        try {
            if ($script:ErrTask -and -not $script:ErrTask.IsCompleted) { $null = $script:ErrTask.Wait(2000) }
            if ($script:ErrTask -and $script:ErrTask.Status -eq 'RanToCompletion') { $errText = $script:ErrTask.Result }
        }
        catch { }
        if ($errText) {
            $err = @(($errText -split "`r?`n"))
            $tail = $err | Where-Object { $_.Trim() -ne '' } | Select-Object -Last 6
            foreach ($line in $tail) { Write-Log ('    ' + $line.Trim()) }
        }
        if (-not $script:Ffmpeg) {
            Write-Log '    没有找到 ffmpeg.exe，把它放到脚本同目录即可'
        }
    }
    Update-RowState $script:Index
    $script:Index++
    Start-Queue
}

# ============================== 事件绑定 ==============================
$script:Timer = New-Object System.Windows.Forms.Timer
$script:Timer.Interval = 300
$script:Timer.Add_Tick({
        if ($script:InTick) { return }
        if (-not $script:Proc) { return }
        $script:InTick = $true
        try {
            try { $alive = -not $script:Proc.HasExited } catch { $alive = $false }
            if ($alive) { return }
            $script:Timer.Stop()
            # 先摘掉进程引用，防止 Write-Log 里的 DoEvents 触发重入、重复推进队列
            $doneProc = $script:Proc
            $script:Proc = $null
            Complete-Current $doneProc
        }
        catch {
            Write-Crash 'Timer回调' $_.Exception.ToString()
            Write-Log ('内部错误：' + $_.Exception.Message)
        }
        finally {
            $script:InTick = $false
        }
    })

$btnAdd.Add_Click({
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Title = '选择 .m4s 文件（可多选，也可以按住 Ctrl 一次选一对）'
        $dlg.Filter = 'm4s 文件 (*.m4s)|*.m4s|所有文件 (*.*)|*.*'
        $dlg.Multiselect = $true
        if ($script:Items.Count -gt 0) {
            try { $dlg.InitialDirectory = [System.IO.Path]::GetDirectoryName($script:Items[0]) } catch { }
        }
        if ($dlg.ShowDialog($form) -eq 'OK') { Add-FilePaths $dlg.FileNames }
    })

$btnClear.Add_Click({
        $script:Items.Clear()
        $script:Index = 0
        $script:Queue = @()
        Refresh-List
        $log.Clear()
        Write-Log '列表已清空'
    })

$btnStart.Add_Click({
        if ($script:Running) { return }
        if ($script:Queue.Count -eq 0) {
            [void][System.Windows.Forms.MessageBox]::Show($form, '还没有文件。先把 .m4s 拖进来，或点「选择文件」。', 'm4s 合并工具', 'OK', 'Information')
            return
        }
        if (-not $script:Ffmpeg) {
            $r = [System.Windows.Forms.MessageBox]::Show($form,
                "没有找到 ffmpeg.exe。`r`n`r`n可以这样解决：`r`n1. 把 ffmpeg.exe 放到本工具同一个文件夹里（最简单）；`r`n2. 或者装一次 ffmpeg 并加进 PATH。`r`n`r`n仍然继续吗？（会继续，但很可能失败）",
                '缺 ffmpeg', 'YesNo', 'Warning')
            if ($r -ne 'Yes') { return }
        }
        foreach ($job in $script:Queue) { if ($job.State -ne 'done') { $job.State = 'pending' } }
        # 重新算一遍输出路径，避免上次残留
        foreach ($job in $script:Queue) {
            if (Test-Path -LiteralPath $job.Out) { $job.Out = Get-UniqueOutPath $job.Dir $job.Name }
        }
        Refresh-List
        $script:Index = 0
        Set-UiRunning $true
        Write-Log ('开始处理 {0} 个任务' -f $script:Queue.Count)
        if (-not $script:Ffmpeg) { Write-Log '警告：ffmpeg 未找到' }
        Start-Queue
    })

$btnOpen.Add_Click({
        $dir = $script:LastOutDir
        if (-not $dir -and $script:Queue.Count -gt 0) { $dir = $script:Queue[0].Dir }
        if (-not $dir -and $script:Items.Count -gt 0) { $dir = [System.IO.Path]::GetDirectoryName($script:Items[0]) }
        if ($dir -and (Test-Path -LiteralPath $dir)) {
            Start-Process explorer.exe $dir
        }
        else {
            Write-Log '还没有可打开的输出位置'
        }
    })

# 三个控件共用同一套拖拽处理（窗体、面板、面板上的文字标签）
$script:OnDragEnter = {
    if ($_.Data.GetDataPresent([System.Windows.Forms.DataFormats]::FileDrop)) {
        $_.Effect = [System.Windows.Forms.DragDropEffects]::Copy
        $panelDrop.BackColor = [System.Drawing.Color]::FromArgb(216, 232, 252)
    }
    else {
        $_.Effect = [System.Windows.Forms.DragDropEffects]::None
    }
}

$script:OnDragLeave = {
    $panelDrop.BackColor = [System.Drawing.Color]::FromArgb(238, 244, 253)
}

$script:OnDragDrop = {
    $panelDrop.BackColor = [System.Drawing.Color]::FromArgb(238, 244, 253)
    $dropped = $_.Data.GetData([System.Windows.Forms.DataFormats]::FileDrop)
    if ($dropped) { Add-FilePaths ([string[]]$dropped) }
}

foreach ($ctl in @($form, $panelDrop, $lblDrop)) {
    $ctl.AllowDrop = $true
    $ctl.Add_DragEnter($script:OnDragEnter)
    $ctl.Add_DragLeave($script:OnDragLeave)
    $ctl.Add_DragDrop($script:OnDragDrop)
}

$form.Add_Shown({
        # 启动时找一次 ffmpeg
        $script:Ffmpeg = Find-Ffmpeg
        if ($script:Ffmpeg) {
            $lblFf.Text = 'ffmpeg：' + $script:Ffmpeg
            $lblFf.ForeColor = [System.Drawing.Color]::FromArgb(120, 128, 140)
            $toolTip.SetToolTip($lblFf, $script:Ffmpeg)
        }
        else {
            $lblFf.Text = '⚠ 没找到 ffmpeg，请把 ffmpeg.exe 放到本工具同目录'
            $lblFf.ForeColor = [System.Drawing.Color]::FromArgb(196, 56, 56)
        }
        Write-Log '就绪。把 m4s 拖进上面的框就能开始。'
        if ($Files -and $Files.Count -gt 0) {
            Add-FilePaths $Files
        }
    })

$form.Add_FormClosing({
        if ($script:Running) {
            $r = [System.Windows.Forms.MessageBox]::Show($form, '还在合并中，确定要关掉吗？当前任务会被中断。', '确认关闭', 'YesNo', 'Question')
            if ($r -ne 'Yes') { $_.Cancel = $true; return }
            try { if ($script:Proc -and -not $script:Proc.HasExited) { $script:Proc.Kill() } } catch { }
        }
    })

[void]$form.ShowDialog()
