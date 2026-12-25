# Tests the scan, the frame time maths and a real PresentMon recording.
foreach ($f in 'Engine', 'Diagnose', 'Bench') { . (Join-Path $PSScriptRoot "..\$f.ps1") }
$script:DataDir = Join-Path $env:TEMP 'pctuner measure'   # the space is deliberate
$null = New-Item -ItemType Directory -Force $script:DataDir
$bad = 0
function Check($Name, $Ok, $Got) { if ($Ok) { "ok    $Name" } else { $script:bad++; "FAIL  $Name (got $Got)" } }

foreach ($x in @('CMK32GX5M2B6000C36', 34, 6000), @('F5-6000J3038F16G', 34, 6000), @('F4-3600C16-16GTZN', 26, 3600), @('KF560C36-16', 34, 6000), @('KF432C16BB/8', 26, 3200), @('CP16G60C36U5B', 34, 6000), @('BL8G36C16U4B.M8FE1', 26, 3600), @('M378A1K43CB2-CTD', 26, 0), @('CT16G4DFRA32A', 26, 0), @('', 0, 0)) {
    $got = Get-RatedRam $x[0] $x[1]; Check "RAM $($x[0])" ($got -eq $x[2]) $got
}
Check 'VRR cap' ((Get-VrrCap 144) -eq 138 -and (Get-VrrCap 240) -eq 224) (Get-VrrCap 144)

$findings = @(Get-Findings)
$findings | ForEach-Object { "      [$($_.level)] $($_.title): $($_.text)" }
Check 'every scan section finished' (-not ($findings | Where-Object level -eq 'error')) ''

# 990 frames of 10 ms and 10 of 50 ms: 96.2 FPS, 1% low 20, GPU half busy.
$csv = Join-Path $script:DataDir 'fake.csv'
$lines = @('Application,SwapChainAddress,PresentMode,MsBetweenPresents,MsCPUBusy,MsGPUBusy,DisplayLatency,MsClickToPhotonLatency')
$lines += foreach ($i in 1..1000) { $t = if ($i % 100) { 10 } else { 50 }; "g.exe,0x1,Hardware: Independent Flip,$t.0,$($t * 0.95),$($t / 2),NA,NA" }
$lines += 'g.exe,0x2,Composed: Flip,999.0,1,1,NA,NA'
$lines | Set-Content $csv
$r = Read-Capture $csv
Check 'frame maths' ($r.fps -eq 96.2 -and $r.low1 -eq 20 -and $r.gpuBusy -eq 50 -and $r.cpuBusy -eq 95 -and $null -eq $r.latency -and $r.stutters -gt 50) ($r | ConvertTo-Json -Compress)
$r | Add-Member -NotePropertyMembers @{ inFront = 100; hz = 144; others = '' }
Check 'finds the CPU limit' (@(Get-RunAdvice $r | Where-Object title -like 'The CPU or RAM*').Count -eq 1) ''
Check 'real gain' (Compare-Metric @(100, 101, 99) @(110, 111, 109)).real ''
Check 'noise is not a gain' (-not (Compare-Metric @(100, 108, 95) @(104, 99, 110)).real) ''
Save-Runs @($r); Check 'one saved run' (@(Get-Runs).Count -eq 1) @(Get-Runs).Count
Save-Runs @(); Check 'no saved runs' (@(Get-Runs).Count -eq 0) @(Get-Runs).Count

# The whole recording path, with a stand-in for PresentMon that hands over the file above.
$fake = Join-Path $script:DataDir 'fake.cmd'
"@ping -n 4 127.0.0.1 >nul`r`n@copy /y `"$csv`" `"$(Join-Path $script:DataDir 'capture.csv')`" >nul" | Set-Content $fake -Encoding ASCII
$real = ${function:Get-PresentMon}
function Get-PresentMon { $fake }
$r = Invoke-Capture $PID 'test' 'x' 2 0
Check 'recording path' ($r.fps -eq 96.2 -and $r.label -eq 'x' -and $r.id -and $null -ne $r.inFront -and $r.cpuSpeed -gt 0) ($r | ConvertTo-Json -Compress)
"      $(@(Get-RunAdvice $r).Count) tips; $($r | ConvertTo-Json -Compress)"
Check 'recording does not load the CPU itself' ($r.others -notmatch 'WmiPrvSE') $r.others
Save-Runs @($r, $r, $r); $back = @(Get-Runs)
Check 'missing readings survive saving' ($back.Count -eq 3 -and $null -eq $back[0].latency -and $null -eq $back[0].vram) ($back[0] | ConvertTo-Json -Compress)
$cmp = @(Compare-Runs $back $back)
Check 'compare skips missing readings' ($cmp.Count -eq 2 -and -not ($cmp | Where-Object title -notlike '*no real difference')) $cmp.Count
${function:Get-PresentMon} = $real

# Record something that really draws frames.
$html = Join-Path $script:DataDir 'spin.html'
'<title>spin</title><canvas id=c width=600 height=400></canvas><script>let x=c.getContext("2d"),i=0;(function f(){x.fillStyle="hsl("+(i++%360)+",90%,50%)";x.fillRect(0,0,600,400);requestAnimationFrame(f)})()</script>' | Set-Content $html
$edge = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
$prof = Join-Path $script:DataDir 'edge'
$null = Start-Process $edge "--no-first-run --ignore-gpu-blocklist --use-gl=angle --use-angle=d3d11-warp --enable-unsafe-swiftshader --user-data-dir=`"$prof`" --app=`"file:///$($html.Replace('\', '/').Replace(' ', '%20'))`"" -PassThru
Start-Sleep 6
$exe = Get-PresentMon
$all = Join-Path $script:DataDir 'all.csv'
$p = Start-Process $exe "--output_file `"$all`" --timed 4 --terminate_after_timed --no_console_stats --stop_existing_session --session_name PCTunerTest" -WindowStyle Hidden -PassThru -Wait
"      PresentMon exit code $($p.ExitCode)"
if (Test-Path $all) {
    "      columns: $(Get-Content $all -TotalCount 1)"
    $groups = Import-Csv $all | Group-Object Application, ProcessID | Sort-Object Count -Descending
    $groups | ForEach-Object { "      $($_.Name): $($_.Count) frames" }
}
Check 'PresentMon ran' ($p.ExitCode -eq 0) $p.ExitCode
if ($groups) {
    $id = [int]$groups[0].Group[0].ProcessID
    $r = Invoke-Capture $id 'test' 'x' 10 0
    "      $($r | ConvertTo-Json -Compress)"
    Check 'real recording' ($r.fps -gt 5 -and $r.frames -ge 100) $r.fps
} else { 'skip  nothing on this machine draws frames that PresentMon can see' }
Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" | Where-Object { $_.CommandLine -like "*$prof*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
if ($bad) { throw "$bad test(s) failed" }
