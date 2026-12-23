<#
.SYNOPSIS
  把豆包输入法任务栏上的"豆包姐"头像换成你自己的图片。

.DESCRIPTION
  豆包输入法任务栏图标来自 tsf-oime*.dll 里的图标资源组（不是账号头像！），
  本脚本把给定图片裁成正方形、生成多尺寸图标，并替换这些程序文件里的图标资源。
  旧文件会备份到 backup\，可用 Restore-DoubaoIcon.ps1 还原。

.PARAMETER Image
  要作为新头像的图片（PNG/JPG/BMP/GIF 等，System.Drawing 能读的格式都行）。

.PARAMETER Crop
  Top（默认，从顶部裁正方形）或 Center（居中裁正方形）。

.EXAMPLE
  .\Replace-DoubaoIcon.ps1 -Image "C:\Users\me\avatar.png"
  .\Replace-DoubaoIcon.ps1 -Image ".\avatar.png" -Crop Center
#>
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$Image,
    [ValidateSet('Top', 'Center')]
    [string]$Crop = 'Top',
    [switch]$NoRestart,
    [switch]$KeepWindowOpen,
    [switch]$NoPause,
    [switch]$NoElevate,
    [string]$InstallDir = 'C:\Program Files\DoubaoIME',
    [string]$VersionDir = '',
    [string]$System32Dir = 'C:\Windows\System32',
    [string]$SysWow64Dir = 'C:\Windows\SysWow64',
    [string]$BackupDir = '',
    [string]$GeneratedDir = ''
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
function Say([string]$Message, [string]$Color = 'Gray') {
    Write-Host $Message -ForegroundColor $Color
}

# 看看有没有豆包输入法……没有就先吐槽一句
function Wait-Explorer {
    $back = $false
    for ($i = 0; $i -lt 24; $i++) {
        Start-Sleep -Milliseconds 500
        if (Get-Process -Name explorer -ErrorAction SilentlyContinue) { $back = $true; break }
    }
    return $back
}

# ---------------- 权限：不是管理员就自己请求提权 ----------------
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
$isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -and -not $NoElevate) {
    $resolved = Resolve-Path -LiteralPath $Image -ErrorAction SilentlyContinue
    if (-not $resolved) { Write-Host ("[x] 找不到图片: " + $Image) -ForegroundColor Red; exit 1 }
    $argList = @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $PSCommandPath + '"'),
        '-Image', ('"' + $resolved.Path + '"'), '-Crop', $Crop
    )
    if ($NoRestart) { $argList += '-NoRestart' }
    if ($KeepWindowOpen) { $argList += '-KeepWindowOpen' }
    if ($NoPause) { $argList += '-NoPause' }
    Write-Host '[*] 修改系统文件需要管理员权限，马上弹 UAC，点“是”即可。' -ForegroundColor Yellow
    try {
        $p = Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argList -Wait -PassThru
        exit $p.ExitCode
    } catch {
        Write-Host ('[x] 没拿到管理员权限: ' + $_.Exception.Message) -ForegroundColor Red
        exit 1
    }
}

$imagePath = (Resolve-Path -LiteralPath $Image).Path
if (-not (Test-Path -LiteralPath $imagePath -PathType Leaf)) { Fail ("找不到图片: " + $Image) }

if (-not $BackupDir)    { $BackupDir    = Join-Path $PSScriptRoot 'backup' }
if (-not $GeneratedDir) { $GeneratedDir = Join-Path $PSScriptRoot 'generated' }
New-Item -ItemType Directory -Force -Path $BackupDir, $GeneratedDir | Out-Null

# ---------------- 定位安装目录 ----------------
if (-not $VersionDir) {
    $reg = Get-ItemProperty -Path 'HKLM:\SOFTWARE\DoubaoIme' -ErrorAction SilentlyContinue
    if ($reg -and $reg.VersionDir -and (Test-Path -LiteralPath $reg.VersionDir)) {
        $VersionDir = $reg.VersionDir
    } else {
        $versionsRoot = Join-Path $InstallDir 'versions'
        if (Test-Path -LiteralPath $versionsRoot) {
            $cand = Get-ChildItem -LiteralPath $versionsRoot -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 1
            if ($cand) { $VersionDir = $cand.FullName }
        }
    }
}
if (-not $VersionDir -or -not (Test-Path -LiteralPath $VersionDir)) {
    Fail '没找到豆包输入法（C:\Program Files\DoubaoIME）。先装好豆包输入法再来。'
}

# ---------------- 收集要改的文件 ----------------
$dllTargets = @()
foreach ($p in @(
    (Join-Path $VersionDir 'tsf-oime-core.dll'),
    (Join-Path $VersionDir 'x86\tsf-oime-core.dll'),
    (Join-Path $InstallDir 'bootstrap\tsf-oime.dll'),
    (Join-Path $InstallDir 'bootstrap\x86\tsf-oime.dll'),
    (Join-Path $System32Dir 'tsf-oime.dll'),
    (Join-Path $SysWow64Dir 'tsf-oime.dll')
)) {
    if (Test-Path -LiteralPath $p) { $dllTargets += $p }
}
if ($dllTargets.Count -eq 0) { Fail '没找到 tsf-oime*.dll，输入法版本可能不一样。' }

$skinTargets = @()
foreach ($p in @(
    (Join-Path $VersionDir 'files\data\skin\default\light\status_wnd\logo.png'),
    (Join-Path $VersionDir 'files\data\skin\default\dark\status_wnd\logo.png')
)) {
    if (Test-Path -LiteralPath $p) { $skinTargets += $p }
}

# ---------------- 读取 DLL 里图标资源的原始尺寸 ----------------
$resCode = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class DoubaoIconRes {
    private const uint LOAD_LIBRARY_AS_DATAFILE = 0x2;
    private const int RT_ICON = 3;
    private const int RT_GROUP_ICON = 14;
    private delegate bool EnumNameProc(IntPtr hModule, IntPtr lpType, IntPtr lpName, IntPtr lParam);
    private delegate bool EnumLangProc(IntPtr hModule, IntPtr lpType, IntPtr lpName, ushort wLanguage, IntPtr lParam);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr LoadLibraryExW(string fileName, IntPtr hFile, uint flags);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool FreeLibrary(IntPtr hModule);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr FindResourceExW(IntPtr hModule, IntPtr lpType, IntPtr lpName, ushort wLanguage);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr LoadResource(IntPtr hModule, IntPtr hResInfo);
    [DllImport("kernel32.dll")]
    private static extern IntPtr LockResource(IntPtr hResData);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint SizeofResource(IntPtr hModule, IntPtr hResInfo);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool EnumResourceNamesW(IntPtr hModule, IntPtr lpType, EnumNameProc callback, IntPtr lParam);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool EnumResourceLanguagesW(IntPtr hModule, IntPtr lpType, IntPtr lpName, EnumLangProc callback, IntPtr lParam);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr BeginUpdateResourceW(string fileName, [MarshalAs(UnmanagedType.Bool)] bool deleteExisting);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool UpdateResourceW(IntPtr hUpdate, IntPtr lpType, IntPtr lpName, ushort wLanguage, byte[] data, uint dataSize);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool EndUpdateResourceW(IntPtr hUpdate, [MarshalAs(UnmanagedType.Bool)] bool discard);

    private static List<int> GetGroupIds(IntPtr h) {
        List<int> ids = new List<int>();
        EnumNameProc cb = delegate(IntPtr m, IntPtr t, IntPtr n, IntPtr l) {
            long v = n.ToInt64();
            if (v > 0 && v < 65536) ids.Add((int)v);
            return true;
        };
        EnumResourceNamesW(h, new IntPtr(RT_GROUP_ICON), cb, IntPtr.Zero);
        return ids;
    }
    private static List<ushort> GetLangs(IntPtr h, int type, int name) {
        List<ushort> langs = new List<ushort>();
        EnumLangProc cb = delegate(IntPtr m, IntPtr t, IntPtr n, ushort lang, IntPtr l) {
            langs.Add(lang);
            return true;
        };
        EnumResourceLanguagesW(h, new IntPtr(type), new IntPtr(name), cb, IntPtr.Zero);
        return langs;
    }
    private static byte[] ReadResource(IntPtr h, int type, int name, ushort lang) {
        IntPtr hr = FindResourceExW(h, new IntPtr(type), new IntPtr(name), lang);
        if (hr == IntPtr.Zero) return null;
        IntPtr hg = LoadResource(h, hr);
        if (hg == IntPtr.Zero) return null;
        IntPtr p = LockResource(hg);
        uint size = SizeofResource(h, hr);
        if (p == IntPtr.Zero || size == 0) return null;
        byte[] data = new byte[size];
        Marshal.Copy(p, data, 0, (int)size);
        return data;
    }
    public static int[] GetIconSizes(string path) {
        IntPtr h = LoadLibraryExW(path, IntPtr.Zero, LOAD_LIBRARY_AS_DATAFILE);
        if (h == IntPtr.Zero) throw new Exception("LoadLibraryEx failed: " + Marshal.GetLastWin32Error() + " " + path);
        try {
            List<int> groups = GetGroupIds(h);
            if (groups.Count == 0) throw new Exception("No icon group in " + path);
            int gid = groups[0];
            List<ushort> langs = GetLangs(h, RT_GROUP_ICON, gid);
            ushort lang = langs.Count > 0 ? langs[0] : (ushort)0;
            byte[] grp = ReadResource(h, RT_GROUP_ICON, gid, lang);
            if (grp == null) throw new Exception("No group data in " + path);
            int count = BitConverter.ToUInt16(grp, 4);
            int[] sizes = new int[count];
            for (int i = 0; i < count; i++) {
                int off = 6 + 14 * i;
                int w = grp[off] == 0 ? 256 : grp[off];
                sizes[i] = w;
            }
            return sizes;
        } finally { FreeLibrary(h); }
    }
    public static void PatchWithPngs(string path, int[] sizes, byte[][] pngs) {
        Dictionary<int, byte[]> map = new Dictionary<int, byte[]>();
        for (int i = 0; i < sizes.Length; i++) map[sizes[i]] = pngs[i];
        PatchFile(path, map);
    }
    public static void PatchFile(string path, Dictionary<int, byte[]> pngBySize) {
        IntPtr h = LoadLibraryExW(path, IntPtr.Zero, LOAD_LIBRARY_AS_DATAFILE);
        if (h == IntPtr.Zero) throw new Exception("LoadLibraryEx failed: " + Marshal.GetLastWin32Error() + " " + path);
        int gid; ushort lang; byte[] grp; int count; int[] ids; int[] sizes; byte[][] originals;
        try {
            List<int> groups = GetGroupIds(h);
            if (groups.Count == 0) throw new Exception("No icon group in " + path);
            gid = groups[0];
            List<ushort> langs = GetLangs(h, RT_GROUP_ICON, gid);
            lang = langs.Count > 0 ? langs[0] : (ushort)0;
            grp = ReadResource(h, RT_GROUP_ICON, gid, lang);
            if (grp == null) throw new Exception("No group data in " + path);
            count = BitConverter.ToUInt16(grp, 4);
            ids = new int[count]; sizes = new int[count]; originals = new byte[count][];
            for (int i = 0; i < count; i++) {
                int off = 6 + 14 * i;
                int w = grp[off] == 0 ? 256 : grp[off];
                int rid = BitConverter.ToUInt16(grp, off + 12);
                sizes[i] = w; ids[i] = rid;
                originals[i] = ReadResource(h, RT_ICON, rid, lang);
                if (originals[i] == null) throw new Exception("Icon resource " + rid + " missing in " + path);
            }
        } finally { FreeLibrary(h); }

        IntPtr upd = BeginUpdateResourceW(path, false);
        if (upd == IntPtr.Zero) throw new Exception("BeginUpdateResource failed: " + Marshal.GetLastWin32Error() + " " + path);
        bool ok = false;
        try {
            for (int i = 0; i < count; i++) {
                byte[] data = originals[i];
                if (pngBySize.ContainsKey(sizes[i])) data = pngBySize[sizes[i]];
                if (!UpdateResourceW(upd, new IntPtr(RT_ICON), new IntPtr(ids[i]), lang, data, (uint)data.Length))
                    throw new Exception("UpdateResource(icon) failed: " + Marshal.GetLastWin32Error());
                int off = 6 + 14 * i;
                byte[] sz = BitConverter.GetBytes((uint)data.Length);
                grp[off + 8] = sz[0]; grp[off + 9] = sz[1]; grp[off + 10] = sz[2]; grp[off + 11] = sz[3];
            }
            if (!UpdateResourceW(upd, new IntPtr(RT_GROUP_ICON), new IntPtr(gid), lang, grp, (uint)grp.Length))
                throw new Exception("UpdateResource(group) failed: " + Marshal.GetLastWin32Error());
            ok = true;
        } finally {
            if (!EndUpdateResourceW(upd, !ok)) {
                if (ok) throw new Exception("EndUpdateResource failed: " + Marshal.GetLastWin32Error());
            }
        }
    }
}
'@
Add-Type -TypeDefinition $resCode -ErrorAction Stop

$sizes = @()
foreach ($t in $dllTargets) {
    try {
        foreach ($s in [DoubaoIconRes]::GetIconSizes($t)) {
            if ($sizes -notcontains [int]$s) { $sizes += [int]$s }
        }
    } catch {
        Fail ('读取图标资源失败: ' + $t + ' - ' + $_.Exception.Message)
    }
}
$sizes = @($sizes | Sort-Object)
if ($sizes.Count -eq 0) { Fail '没读到任何图标资源，版本可能变了。' }

# ---------------- 用 System.Drawing 裁图并生成各尺寸 PNG ----------------
Add-Type -AssemblyName System.Drawing
$src = $null
try { $src = [System.Drawing.Image]::FromFile($imagePath) } catch { Fail ('读不了这张图片: ' + $_.Exception.Message) }
$sw = $src.Width; $sh = $src.Height
$side = [Math]::Min($sw, $sh)
if ($Crop -eq 'Top') { $cx = 0; $cy = 0 } else { $cx = [int](($sw - $side) / 2); $cy = [int](($sh - $side) / 2) }
$square = New-Object System.Drawing.Bitmap $side, $side
$sg = [System.Drawing.Graphics]::FromImage($square)
$sg.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$sg.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
$sg.DrawImage($src, (New-Object System.Drawing.Rectangle 0, 0, $side, $side), (New-Object System.Drawing.Rectangle $cx, $cy, $side, $side), [System.Drawing.GraphicsUnit]::Pixel)
$sg.Dispose()
$src.Dispose()

$pngs = @()
foreach ($s in $sizes) {
    $bmp = New-Object System.Drawing.Bitmap $s, $s
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
    $g.DrawImage($square, 0, 0, $s, $s)
    $g.Dispose()
    $ms = New-Object System.IO.MemoryStream
    $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
    $pngs += ,($ms.ToArray())
    $ms.Dispose()
    $bmp.Dispose()
}

# 桌面状态栏用的 88x88 logo
$logoBmp = New-Object System.Drawing.Bitmap 88, 88
$lg = [System.Drawing.Graphics]::FromImage($logoBmp)
$lg.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$lg.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
$lg.DrawImage($square, 0, 0, 88, 88)
$lg.Dispose()
$logoPath = Join-Path $GeneratedDir 'status_logo.png'
$logoBmp.Save($logoPath, [System.Drawing.Imaging.ImageFormat]::Png)
$logoBmp.Dispose()
$square.Save((Join-Path $GeneratedDir 'avatar_square.png'), [System.Drawing.Imaging.ImageFormat]::Png)
$square.Dispose()

# ---------------- 备份记录 ----------------
$manifestPath = Join-Path $BackupDir 'manifest.json'
$manifest = @()
if (Test-Path -LiteralPath $manifestPath) {
    try {
        $raw = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8
        if ($raw -and $raw.Trim()) {
            $parsed = ConvertFrom-Json -InputObject $raw
            if ($parsed -is [System.Array]) { $manifest = $parsed } else { $manifest = @($parsed) }
        }
    } catch { $manifest = @() }
}
function Save-Manifest {
    $json = ConvertTo-Json -InputObject @($script:manifest) -Depth 5
    Set-Content -LiteralPath $manifestPath -Value $json -Encoding UTF8
}
function Backup-Target([string]$Target) {
    $existing = $script:manifest | Where-Object { $_.target -ieq $Target } | Select-Object -First 1
    if ($existing -and (Test-Path -LiteralPath $existing.backup)) { return }
    $name = 'orig_' + [guid]::NewGuid().ToString('N').Substring(0, 8) + '_' + [IO.Path]::GetFileName($Target)
    $dest = Join-Path $script:BackupDir $name
    Copy-Item -LiteralPath $Target -Destination $dest -Force
    if ($existing) { $existing.backup = $dest }
    else { $script:manifest += [pscustomobject]@{ target = $Target; backup = $dest } }
    Save-Manifest
}
function Replace-File([string]$Target, [string]$NewFile, [bool]$SkipIfLocked) {
    try {
        Copy-Item -LiteralPath $NewFile -Destination $Target -Force -ErrorAction Stop
        return $true
    } catch {
        $old = $Target + '.doubao_old'
        try {
            if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Force -ErrorAction SilentlyContinue }
            Rename-Item -LiteralPath $Target -NewName ([IO.Path]::GetFileName($Target) + '.doubao_old') -Force -ErrorAction Stop
            Copy-Item -LiteralPath $NewFile -Destination $Target -Force -ErrorAction Stop
            return $true
        } catch {
            if (-not $SkipIfLocked) { throw }
            Write-Host ('[!] 跳过（被占用）: ' + $Target) -ForegroundColor Yellow
            return $false
        }
    }
}

# ---------------- 改 DLL 图标资源 ----------------
$tempDir = Join-Path ([IO.Path]::GetTempPath()) ('doubao_icon_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $tempDir | Out-Null
$changed = 0
try {
    $i = 0
    foreach ($t in $dllTargets) {
        $tmp = Join-Path $tempDir ('tsf_' + $i + '.dll'); $i++
        Copy-Item -LiteralPath $t -Destination $tmp -Force
        [DoubaoIconRes]::PatchWithPngs($tmp, [int[]]$sizes, [byte[][]]$pngs)
        # 先备份，再替换（正在使用的 DLL 走改名再复制）
        Backup-Target $t
        if (Replace-File $t $tmp $false) {
            Say ('[+] 已替换 ' + $t) 'Green'
            $changed++
        }
    }
} catch {
    Fail ('替换失败: ' + $_.Exception.Message)
} finally {
    Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
}

# ---------------- 改桌面状态栏 logo（可选，被占用就跳过） ----------------
foreach ($p in $skinTargets) {
    try {
        Backup-Target $p
        if (Replace-File $p $logoPath $true) { Say ('[+] 已替换 ' + $p) 'Green' }
    } catch {
        Write-Host ('[!] 状态栏 logo 替换失败（不影响任务栏）: ' + $p + ' - ' + $_.Exception.Message) -ForegroundColor Yellow
    }
}

# ---------------- 刷新任务栏 ----------------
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
Say ("完成！已替换 " + $changed + " 个 DLL。") 'Cyan'
Say '备份在 backup\，想还原就运行 Restore-DoubaoIcon.ps1（或双击 Restore-DoubaoIcon.bat）。'
Say '注意：豆包输入法自动更新后会把图标换回官方版，到时候再拖一次图片就行。'
Say '请打几个字确认输入法正常；如果任务栏图标没变，注销/重启一次或把资源管理器重启一下。'
Close-IfNeeded
