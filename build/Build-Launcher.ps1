<#
    Builds WindowsFixer.exe (a tiny launcher) and assets\WindowsFixer.ico.
    Uses only what ships with Windows: WPF to draw the icon and the .NET Framework C# compiler.

    The exe asks for administrator rights itself (UAC shows "WindowsFixer") and then starts
    WindowsFixer.ps1 with no console window. It must stay in the WindowsFixer folder.

    Run:  powershell -ExecutionPolicy Bypass -File build\Build-Launcher.ps1
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$version = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -TotalCount 1).Trim()   # e.g. 1.0.0
$fileVersion = "$version.0"
$assets = Join-Path $root 'assets'
New-Item -ItemType Directory -Path $assets -Force | Out-Null
Add-Type -AssemblyName PresentationCore, WindowsBase

# ------------------------------------------------------------------ icon
function New-IconPng([int]$Size) {
    $dv = New-Object Windows.Media.DrawingVisual
    $dc = $dv.RenderOpen()
    $s = $Size / 256.0
    $dc.PushTransform((New-Object Windows.Media.ScaleTransform $s, $s))
    $grad = New-Object Windows.Media.LinearGradientBrush (
        [Windows.Media.Color]::FromRgb(0x3B, 0x82, 0xF6), [Windows.Media.Color]::FromRgb(0x1D, 0x4E, 0xD8), 45.0)
    $dc.DrawRoundedRectangle($grad, $null, (New-Object Windows.Rect 8, 8, 240, 240), 56, 56)
    # four "window panes", the bottom-right one replaced by a check mark
    $pane = New-Object Windows.Media.SolidColorBrush ([Windows.Media.Color]::FromArgb(0xE6, 0xFF, 0xFF, 0xFF))
    foreach ($r in @((New-Object Windows.Rect 52, 52, 66, 66), (New-Object Windows.Rect 138, 52, 66, 66), (New-Object Windows.Rect 52, 138, 66, 66))) {
        $dc.DrawRoundedRectangle($pane, $null, $r, 10, 10)
    }
    $pen = New-Object Windows.Media.Pen ([Windows.Media.Brushes]::White), 20
    $pen.StartLineCap = 'Round'; $pen.EndLineCap = 'Round'; $pen.LineJoin = 'Round'
    $geo = [Windows.Media.Geometry]::Parse('M 140,172 L 162,194 L 206,146')
    $dc.DrawGeometry($null, $pen, $geo)
    $dc.Pop(); $dc.Close()
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap $Size, $Size, 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($dv)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $ms = New-Object IO.MemoryStream
    $enc.Save($ms)
    , $ms.ToArray()
}

$sizes = 16, 20, 24, 32, 40, 48, 64, 128, 256
$pngs = foreach ($sz in $sizes) { , (New-IconPng $sz) }
$ico = Join-Path $assets 'WindowsFixer.ico'
$fs = [IO.File]::Create($ico)
$bw = New-Object IO.BinaryWriter $fs
$bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $dim = if ($sizes[$i] -ge 256) { 0 } else { $sizes[$i] }
    $bw.Write([byte]$dim); $bw.Write([byte]$dim); $bw.Write([byte]0); $bw.Write([byte]0)
    $bw.Write([uint16]1); $bw.Write([uint16]32)
    $bw.Write([uint32]$pngs[$i].Length); $bw.Write([uint32]$offset)
    $offset += $pngs[$i].Length
}
foreach ($p in $pngs) { $bw.Write($p) }
$bw.Close()
[IO.File]::WriteAllBytes((Join-Path $assets 'WindowsFixer-256.png'), $pngs[-1])
Write-Host "icon:     $ico"

# ------------------------------------------------------------------ launcher exe
$tmp = Join-Path $env:TEMP ('wf-build-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
    $cs = Join-Path $tmp 'Launcher.cs'
    Set-Content -LiteralPath $cs -Encoding UTF8 -Value (@'
using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Windows.Forms;

[assembly: System.Reflection.AssemblyTitle("WindowsFixer")]
[assembly: System.Reflection.AssemblyProduct("WindowsFixer")]
[assembly: System.Reflection.AssemblyDescription("Debloat and simplify Windows")]
[assembly: System.Reflection.AssemblyVersion("@VERSION@")]
[assembly: System.Reflection.AssemblyFileVersion("@VERSION@")]

static class Launcher
{
    [STAThread]
    static int Main(string[] args)
    {
        string dir = AppDomain.CurrentDomain.BaseDirectory;
        string script = Path.Combine(dir, "WindowsFixer.ps1");
        if (!File.Exists(script))
        {
            MessageBox.Show("WindowsFixer.ps1 was not found next to WindowsFixer.exe.\n\nKeep WindowsFixer.exe inside the WindowsFixer folder.",
                "WindowsFixer", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
        string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
        string extra = string.Join(" ", args.Select(a => a.Contains(" ") ? "\"" + a.Replace("\"", "") + "\"" : a));
        var psi = new ProcessStartInfo(ps, "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File \"" + script + "\" " + extra);
        psi.UseShellExecute = false;
        psi.CreateNoWindow = true;
        psi.WorkingDirectory = dir;
        try { Process.Start(psi); }
        catch (Exception e)
        {
            MessageBox.Show("Could not start PowerShell:\n" + e.Message, "WindowsFixer", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
        return 0;
    }
}
'@).Replace('@VERSION@', $fileVersion)
    $manifest = Join-Path $tmp 'app.manifest'
    Set-Content -LiteralPath $manifest -Encoding UTF8 -Value (@'
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
  <assemblyIdentity version="@VERSION@" name="WindowsFixer.Launcher" type="win32"/>
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v3">
    <security>
      <requestedPrivileges>
        <requestedExecutionLevel level="requireAdministrator" uiAccess="false"/>
      </requestedPrivileges>
    </security>
  </trustInfo>
  <compatibility xmlns="urn:schemas-microsoft-com:compatibility.v1">
    <application>
      <supportedOS Id="{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}"/>
    </application>
  </compatibility>
</assembly>
'@).Replace('@VERSION@', $fileVersion)
    $csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    if (-not (Test-Path $csc)) { $csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
    $exe = Join-Path $root 'WindowsFixer.exe'
    $out = & $csc /nologo /target:winexe /platform:anycpu /optimize+ "/win32icon:$ico" "/win32manifest:$manifest" `
        /reference:System.Windows.Forms.dll /reference:System.Core.dll "/out:$exe" $cs 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Compile failed:`n$($out -join "`n")" }
    Write-Host "launcher: $exe v$version ($([math]::Round((Get-Item $exe).Length / 1KB, 1)) KB)"
} finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
