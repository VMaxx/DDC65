# Plays a list of keys in the emulator and saves screenshots.
# First:  .\build.ps1 -Test   (with -Level n: a strong party at that level's stairs)
# Usage:  .\tools\test.ps1 -Keys 'snap SPACE snap W W E snap' [-Out dir] [-Wait 25] [-Timeout 90]
#   words: a single character, SPACE RETURN DEL F1 F3 F5 F7, snap (screenshot),
#   hold:n (from now on stop at picture n on the way; 0: as always),
#   wait:n (n/50 s, at most 250), go:LEVEL,X,Y,N|E|S|W[,TORCH 0-255], die, win.
# -Prog: another program that tools\asm.sh made. Each run works in its own folder (-Out), so
# two can run at once, if they start a second or more apart.
# xc65.exe (from Xemu) is looked for in the PATH, or say where it is with -Emulator; 64tass likewise with $env:TASS64.
# It gives up when nothing on the screen has changed for -Stall seconds.
# The program turns black into pink for a moment before a picture is to be taken and into
# light blue at the end; this script watches the emulator's window for that.
param([string]$Keys, [string]$Out = (Join-Path $PSScriptRoot '..\build\test'), [int]$Wait = 25,
      [int]$Timeout = 60, [int]$Stall = 9, [string]$Prog = 'ddc65', [string]$Emulator = 'xc65.exe')
$ErrorActionPreference = 'Stop'
$python = (Get-Command python -ErrorAction SilentlyContinue).Source
if (-not $python -or $python -like '*WindowsApps*') { $python = Join-Path $env:LOCALAPPDATA 'Python\bin\python.exe' }
$names = @{ SPACE = 0x20; RETURN = 0x0d; DEL = 0x14; F1 = 0x85; F3 = 0x86; F5 = 0x87; F7 = 0x88; snap = 0xfe }
[byte[]]$b = foreach ($w in ($Keys -split '\s+' | Where-Object { $_ })) {
    if ($w -match '^wait:(\d+)$') { [int]$Matches[1]; 0; continue }
    if ($w -eq 'die') { 1; 0xf0; continue }
    if ($w -eq 'win') { 1; 0xf1; continue }
    if ($w -match '^hold:(\d)$') { 1; 0xf3; 0; [int]$Matches[1]; continue }
    if ($w -match '^go:(\d+),(\d+),(\d+),([NESW])(,(\d+))?$') {
        1; 0xf2; 0; [int]$Matches[1] - 1; 0; [int]$Matches[2]; 0; [int]$Matches[3]; 0; 'NESW'.IndexOf($Matches[4].ToUpper())
        0; $(if ($Matches[6]) { [int]$Matches[6] } else { 255 }); 45; 0; continue }
    $Wait; if ($names.ContainsKey($w)) { $names[$w] } else { [int][char]$w.ToUpper() }
}
New-Item -ItemType Directory -Force $Out | Out-Null
$Out = (Resolve-Path $Out).Path
Remove-Item (Join-Path $Out '*.png')
$kf = Join-Path $Out 'keys.bin'
[IO.File]::WriteAllBytes($kf, [byte[]]($b + 50 + 0xff))
$disk = Join-Path $Out 'test.d81'
$env:DD_PROG = $Prog
& $python (Join-Path $PSScriptRoot 'make_d81.py') $disk $kf
if ($LASTEXITCODE) { throw 'make_d81.py failed' }
Add-Type -AssemblyName System.Drawing
if (-not ('XemuWin' -as [type])) { Add-Type @'
using System; using System.Runtime.InteropServices; using System.Text;
public class XemuWin {
 public delegate bool E(IntPtr h, IntPtr l);
 [DllImport("user32.dll")] static extern bool EnumWindows(E e, IntPtr l);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out int p);
 [DllImport("user32.dll")] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
 [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr d, uint f);
 [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out R r);
 [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
 public struct R { public int l,t,r,b; }
 public static IntPtr Find(int pid) { IntPtr f = IntPtr.Zero;
  EnumWindows((h, l) => { int p; GetWindowThreadProcessId(h, out p); if (p == pid) { var s = new StringBuilder(200);
   GetWindowText(h, s, 200); if (s.ToString().StartsWith("Commodore 65")) f = h; } return true; }, IntPtr.Zero); return f; }
}
'@ }
[void][XemuWin]::SetProcessDPIAware()
$p = Start-Process $Emulator -ArgumentList '-besure', '-8', "`"$disk`"", '-autoload' -PassThru -RedirectStandardOutput (Join-Path $Out 'log.txt')
$end = (Get-Date).AddSeconds($Timeout); $n = 0; $was = $false; $done = $false; $last = $null; $sum = 0; $since = Get-Date
try {
    while (-not $done -and (Get-Date) -lt $end -and -not $p.HasExited) {
        Start-Sleep -Milliseconds 120
        $h = [XemuWin]::Find($p.Id); if ($h -eq [IntPtr]::Zero) { continue }
        $r = New-Object XemuWin+R; [void][XemuWin]::GetClientRect($h, [ref]$r); if ($r.r -le 0) { continue }
        $bm = New-Object Drawing.Bitmap $r.r, $r.b
        $g = [Drawing.Graphics]::FromImage($bm); $dc = $g.GetHdc()
        [void][XemuWin]::PrintWindow($h, $dc, 3); $g.ReleaseHdc($dc); $g.Dispose()
        $c = $bm.GetPixel(8, 8)
        $snap = $c.R -gt 200 -and $c.B -gt 200 -and $c.G -lt 60
        if ($was -and -not $snap) { $bm.Save((Join-Path $Out ('{0:d2}.png' -f $n))); $n++ }
        $was = $snap
        $h2 = 0; for ($y = 40; $y -lt $r.b; $y += 23) { for ($x = 40; $x -lt $r.r; $x += 29) { $h2 = ($h2 * 31 + $bm.GetPixel($x, $y).ToArgb()) % 1000000007 } }
        if ($h2 -ne $sum) { $sum = $h2; $since = Get-Date }
        elseif (((Get-Date) - $since).TotalSeconds -gt $Stall) { Write-Host "nothing has moved for $Stall seconds"; if ($last) { $last.Dispose() }; $last = $bm; break }
        $done = $c.R -lt 60 -and $c.B -gt 200 -and $c.G -gt 200
        if ($last) { $last.Dispose() }
        $last = $bm
    }
} finally { if (-not $p.HasExited) { $p.Kill() } }
if (-not $done) { Write-Host 'TIMED OUT: the last picture is in last.png'; if ($last) { $last.Save((Join-Path $Out 'last.png')) } }
Write-Host "$n pictures in $Out"
