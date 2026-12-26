Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type @"
using System; using System.Runtime.InteropServices;
public class W { public struct R { public int L, T, X, B; } [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out R r); [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y); [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint x, uint y, uint d, int e); [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h); [DllImport("user32.dll")] public static extern bool SetProcessDPIAware(); [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow(); }
"@
[W]::SetProcessDPIAware() | Out-Null
$log = "$env:RUNNER_TEMP\nx.log"; $env:NXLOG = $log; "" | Set-Content $log
$p = Start-Process -PassThru "build\windows\x64\runner\Release\nexgrab.exe"
$seen = 0
for ($i = 0; $i -lt 400; $i++) {
  Start-Sleep -Milliseconds 700
  $l = @(Get-Content $log)
  while ($seen -lt $l.Count) {
    $x = $l[$seen]; $seen++
    if ($x -like 'SHOT *') {
      $n = $x.Substring(5); $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
      $m = New-Object System.Drawing.Bitmap $b.Width, $b.Height; $g = [System.Drawing.Graphics]::FromImage($m)
      $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size); $m.Save("$env:RUNNER_TEMP\$n.png")
      "--- $n windows:"; Get-Process nexgrab | ForEach-Object { "$($_.Id) [$($_.MainWindowTitle)] $([int]($_.WorkingSet64/1MB)) MB" }
      $f = [W]::GetForegroundWindow(); "samne: " + (Get-Process | Where-Object { $_.MainWindowHandle -eq $f } | ForEach-Object { $_.MainWindowTitle })
    }
    if ($x -like 'TYPE *') { $h = (Get-Process nexgrab | Where-Object { $_.MainWindowTitle -eq 'NexGrab' }).MainWindowHandle; [W]::SetForegroundWindow($h) | Out-Null; $r = New-Object W+R; [W]::GetWindowRect($h, [ref]$r) | Out-Null
      [W]::SetCursorPos($r.X - 47, $r.T + 122) | Out-Null; [W]::mouse_event(2,0,0,0,0); [W]::mouse_event(4,0,0,0,0); Start-Sleep -Milliseconds 700
      [W]::SetCursorPos([int](($r.L + $r.X) / 2) + 60, $r.T + 122) | Out-Null; [W]::mouse_event(2,0,0,0,0); [W]::mouse_event(4,0,0,0,0); Start-Sleep -Milliseconds 500; [System.Windows.Forms.SendKeys]::SendWait('^a'); [System.Windows.Forms.SendKeys]::SendWait($x.Substring(5)) }
    if ($x -like 'KEYS *') { $h = (Get-Process nexgrab | Where-Object { $_.MainWindowTitle -like '*Download complete*' } | Select-Object -First 1).MainWindowHandle; "done window: $h"; if ($h) { [W]::SetForegroundWindow($h) | Out-Null; Start-Sleep -Milliseconds 600; [System.Windows.Forms.SendKeys]::SendWait($x.Substring(5)) } }
    if ($x -like 'DEKHO *') { $x; (New-Object -ComObject Shell.Application).Windows() | ForEach-Object { "  explorer: [$($_.Document.Folder.Self.Path)] chuni hui: [$(($_.Document.SelectedItems() | ForEach-Object { $_.Name }) -join '|')]" }
      Get-CimInstance Win32_Process | Where-Object { $_.Name -match 'msedge|chrome|OpenWith|notepad' -and ($_.CommandLine -match 'Report|OpenWith|Ahmed') } | Select-Object -First 2 | ForEach-Object { "  app: $($_.Name) $($_.CommandLine)" }
      $f = [W]::GetForegroundWindow(); "  samne: " + (Get-Process | Where-Object { $_.MainWindowHandle -eq $f } | ForEach-Object { "$($_.Name) $($_.MainWindowTitle)" }) }
    if ($x -eq 'SAAF') { (New-Object -ComObject Shell.Application).Windows() | ForEach-Object { $_.Quit() } }
    if ($x -eq 'ENTER') { $h = (Get-Process nexgrab | Where-Object { $_.MainWindowTitle -like '*File Info*' }).MainWindowHandle; if ($h) { [W]::SetForegroundWindow($h) | Out-Null; Start-Sleep -Milliseconds 400; [System.Windows.Forms.SendKeys]::SendWait('{ENTER}') } }
  }
  if ($l -contains 'KHATAM' -or $p.HasExited) { break }
}
Start-Sleep 5; "bache hue process: " + @(Get-Process nexgrab -ErrorAction SilentlyContinue).Count
Get-Content $log
