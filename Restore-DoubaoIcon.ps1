<#
.SYNOPSIS
  还原豆包输入法任务栏头像为官方原版。

.DESCRIPTION
  读取 backup\manifest.json，把 Replace-DoubaoIcon.ps1 备份的原始文件复制回去，
  然后重启资源管理器让任务栏图标刷新。
#>
param(
    [switch]$NoRestart,
    [switch]$KeepWindowOpen,
    [switch]$NoPause,
    [switch]$NoElevate,
    [string]$BackupDir = ''
)

$ErrorActionPreference = 'Stop'

function Close-IfNeeded {
    if ($KeepWindowOpen -and -not $NoPause) { Read-Host '按回车键关闭' | Out-Null }
}
function Fail([string]$Message) {
    Write-Host ("[x] " + $Message) -ForegroundColor Red
    Close-IfNeeded
    exit 1
}
function Say([string]$Message, [string]$Color = 'Gray') { Write-Host $Message -ForegroundColor $Color }
function Wait-Explorer {
    for ($i = 0; $i -lt 24; $i++) {
        Start-Sleep -Milliseconds 500
        if (Get-Process -Name explorer -ErrorAction SilentlyContinue) { return $true }
    }
    return $false
}

# ---------------- 权限 ----------------
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
$isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -and -not $NoElevate) {
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $PSCommandPath + '"'))
    if ($NoRestart) { $argList += '-NoRestart' }
    if ($KeepWindowOpen) { $argList += '-KeepWindowOpen' }
    if ($NoPause) { $argList += '-NoPause' }
    Write-Host '[*] 还原系统文件需要管理员权限，马上弹 UAC，点“是”即可。' -ForegroundColor Yellow
    try {
        $p = Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argList -Wait -PassThru
        exit $p.ExitCode
    } catch {
        Write-Host ('[x] 没拿到管理员权限: ' + $_.Exception.Message) -ForegroundColor Red
        exit 1
    }
}

if (-not $BackupDir) { $BackupDir = Join-Path $PSScriptRoot 'backup' }
$manifestPath = Join-Path $BackupDir 'manifest.json'
if (-not (Test-Path -LiteralPath $manifestPath)) {
    Fail ('没找到备份记录: ' + $manifestPath + '（可能还没运行过替换脚本）')
}
$raw = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8
if (-not $raw -or -not $raw.Trim()) { Fail '备份记录是空的。' }
$parsed = ConvertFrom-Json -InputObject $raw
if ($parsed -is [System.Array]) { $manifest = $parsed } else { $manifest = @($parsed) }
if ($manifest.Count -eq 0) { Fail '备份记录是空的。' }

function Replace-File([string]$Target, [string]$Source) {
    try {
        Copy-Item -LiteralPath $Source -Destination $Target -Force -ErrorAction Stop
        return $true
    } catch {
        $old = $Target + '.doubao_old'
        try {
            if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Force -ErrorAction SilentlyContinue }
            Rename-Item -LiteralPath $Target -NewName ([IO.Path]::GetFileName($Target) + '.doubao_old') -Force -ErrorAction Stop
            Copy-Item -LiteralPath $Source -Destination $Target -Force -ErrorAction Stop
            return $true
        } catch {
            return $false
        }
    }
}

$restored = 0
$missing = 0
foreach ($entry in $manifest) {
    $target = [string]$entry.target
    $backup = [string]$entry.backup
    if (-not (Test-Path -LiteralPath $backup)) { Say ('[!] 备份文件不见了: ' + $backup) 'Yellow'; $missing++; continue }
    if (-not (Test-Path -LiteralPath $target)) { Say ('[!] 目标文件不存在（可能换了版本）: ' + $target) 'Yellow'; $missing++; continue }
    if (Replace-File $target $backup) {
        Say ('[+] 已还原 ' + $target) 'Green'
        $restored++
    } else {
        Say ('[!] 还原失败: ' + $target) 'Yellow'
        $missing++
    }
}

if (-not $NoRestart) {
    Say '[*] 重启资源管理器以刷新任务栏...' 'Yellow'
    $exp = Get-Process -Name explorer -ErrorAction SilentlyContinue
    if ($exp) {
        $exp | Stop-Process -Force
        Start-Sleep -Seconds 2
        if (Wait-Explorer) { Say '[*] 资源管理器已恢复' }
        else { Say '[!] 资源管理器没能自动重启，请手动重启电脑或重新登录' 'Yellow' }
    }
    $ctf = Get-Process -Name ctfmon -ErrorAction SilentlyContinue
    if ($ctf) { $ctf | Stop-Process -Force }
}

Say ''
if ($restored -gt 0) { Say ('还原完成：' + $restored + ' 个文件。') 'Cyan' }
if ($missing -gt 0) { Say ('有 ' + $missing + ' 个文件未能还原/跳过，请看上面的提示。') 'Yellow' }
Say '任务栏图标应该回到官方“豆包姐”了。'
Close-IfNeeded
