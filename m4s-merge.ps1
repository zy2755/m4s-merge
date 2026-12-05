#requires -version 5.1
<#
  m4s 合并工具 · 命令行版
  ------------------------------------------------------------
  用法：
    powershell -ExecutionPolicy Bypass -File m4s-merge.ps1 视频.m4s 音频.m4s
    或者把两个 m4s 文件一起拖到 M4sMerger.bat 上

  只传一个文件也行：会把它单独转封装成 mp4（音频流就变成能播的 mp4）。
  输出文件放在源文件同一个目录，文件名去掉 _video / _audio 后缀。

  作者：小睦 / 和田
#>
param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$Files
)

$ErrorActionPreference = 'Stop'
$script:AppDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $PSCommandPath }

function Write-Step([string]$msg) { Write-Host $msg }

# ---------- 找 ffmpeg ----------
function Find-Ffmpeg {
    foreach ($c in @((Join-Path $script:AppDir 'ffmpeg.exe'), (Join-Path $script:AppDir 'bin\ffmpeg.exe'))) {
        if (Test-Path -LiteralPath $c) { return $c }
    }
    $cmd = Get-Command ffmpeg.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    foreach ($p in @(
            'D:\MSST\MSST-GUI-1.4.0\env\ffmpeg.exe',
            'D:\JianyingPro\8.1.1.12944\ffmpeg.exe',
            'D:\MitaCore260901\MitaCore260901\bin\ffmpeg.exe',
            'C:\ffmpeg\bin\ffmpeg.exe'
        )) {
        if (Test-Path -LiteralPath $p) { return $p }
    }
    return $null
}

# ---------- 去掉 _video / _audio 后缀 ----------
function Get-BaseName([string]$path) {
    $n = [System.IO.Path]::GetFileNameWithoutExtension($path)
    $m = [regex]::Match($n, '(?i)^(?<k>.+?)[\.\-_\s](video|audio)$')
    if ($m.Success) { return $m.Groups['k'].Value }
    return $n
}

function Test-IsAudio([string]$path) {
    return [bool]([regex]::IsMatch([System.IO.Path]::GetFileNameWithoutExtension($path), '(?i)[\.\-_\s]audio$'))
}

function Get-UniqueOutPath([string]$dir, [string]$base) {
    $out = Join-Path $dir ($base + '.mp4')
    $i = 2
    while (Test-Path -LiteralPath $out) {
        $out = Join-Path $dir ('{0} ({1}).mp4' -f $base, $i)
        $i++
    }
    return $out
}

Write-Host ''
Write-Host 'm4s 合并工具 · 命令行版（小睦）'
Write-Host '--------------------------------'

if (-not $Files -or $Files.Count -eq 0) {
    Write-Host '用法：把两个 m4s 文件（一个视频流 + 一个音频流）一起拖到 M4sMerger.bat 图标上'
    Write-Host '      或者：M4sMerger.bat 视频.m4s 音频.m4s'
    exit 1
}

$list = @()
foreach ($f in $Files) {
    if (-not (Test-Path -LiteralPath $f)) {
        Write-Host "[错误] 文件不存在：$f"
        exit 1
    }
    $list += (Get-Item -LiteralPath $f).FullName
}

$ff = Find-Ffmpeg
if (-not $ff) {
    Write-Host '[错误] 没找到 ffmpeg.exe。请把它放到本工具同一目录下。'
    exit 1
}
Write-Host "ffmpeg：$ff"

# ---------- 判断谁是视频谁是音频 ----------
$video = $null
$audio = $null
if ($list.Count -ge 2) {
    $audioCand = @($list | Where-Object { Test-IsAudio $_ })
    $videoCand = @($list | Where-Object { -not (Test-IsAudio $_) })
    $video = if ($videoCand.Count -gt 0) { $videoCand[0] } else { $list[0] }
    $audio = if ($audioCand.Count -gt 0) { $audioCand[0] } else { @($list | Where-Object { $_ -ne $video })[0] }
}
else {
    $video = $list[0]
}

$dir = [System.IO.Path]::GetDirectoryName($video)
$base = Get-BaseName $video
$out = Get-UniqueOutPath $dir $base

$ffArgs = if ($audio) {
    @('-y', '-nostdin', '-nostats', '-hide_banner', '-loglevel', 'error', '-i', "`"$video`"", '-i', "`"$audio`"", '-c', 'copy', '-movflags', '+faststart', "`"$out`"")
}
else {
    @('-y', '-nostdin', '-nostats', '-hide_banner', '-loglevel', 'error', '-i', "`"$video`"", '-c', 'copy', "`"$out`"")
}

if ($audio) {
    Write-Host ('合并：{0} + {1}' -f [System.IO.Path]::GetFileName($video), [System.IO.Path]::GetFileName($audio))
}
else {
    Write-Host ('单文件转封装：{0}' -f [System.IO.Path]::GetFileName($video))
}
Write-Host '正在合并（无损，不转码）...'

# 用 .NET Process 调 ffmpeg：异步读 stderr，避免 Start-Process 的环境变量重名 bug
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $ff
$psi.Arguments = ($ffArgs -join ' ')
$psi.UseShellExecute = $false
$psi.CreateNoWindow = $true
$psi.RedirectStandardError = $true
$psi.RedirectStandardOutput = $true

$proc = New-Object System.Diagnostics.Process
$proc.StartInfo = $psi
[void]$proc.Start()
$errTask = $proc.StandardError.ReadToEndAsync()
$nullTask = $proc.StandardOutput.ReadToEndAsync()
$proc.WaitForExit()
$stderrText = ''
try { $stderrText = $errTask.Result } catch { }

if ($proc.ExitCode -eq 0 -and (Test-Path -LiteralPath $out)) {
    $mb = [math]::Round((Get-Item -LiteralPath $out).Length / 1MB, 1)
    Write-Host ''
    Write-Host "[完成] 已生成：$out（$mb MB）"
    exit 0
}
else {
    Write-Host ''
    Write-Host ('[失败] ffmpeg 退出码 {0}' -f $proc.ExitCode)
    if ($stderrText) {
        ($stderrText -split "`r?`n") |
            Where-Object { $_.Trim() -ne '' } | Select-Object -Last 8 | ForEach-Object { Write-Host ('  ' + $_.Trim()) }
    }
    exit 1
}
