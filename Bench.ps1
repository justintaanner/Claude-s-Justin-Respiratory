# Records real frame times with Intel PresentMon and compares runs. Needs Diagnose.ps1.
$script:DataDir = Join-Path $env:LOCALAPPDATA 'PCTuner'
$script:PmUrl = 'https://github.com/GameTechDev/PresentMon/releases/download/v2.4.1/PresentMon-2.4.1-x64.exe'
$script:PmHash = 'd74183e7ae630f72cd3690be0373ecbfdc6cbb86578148aab8fa2a7166068f34'

function Get-PresentMon {
    # Checked before every use, because it runs as administrator.
    $exe = Join-Path $script:DataDir 'PresentMon-2.4.1.exe'
    if ((Test-Path $exe) -and (Get-FileHash $exe).Hash -eq $script:PmHash) { return $exe }
    $null = New-Item -ItemType Directory -Force $script:DataDir
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest $script:PmUrl -OutFile $exe -UseBasicParsing
    if ((Get-FileHash $exe).Hash -ne $script:PmHash) { Remove-Item $exe; throw 'The PresentMon download did not match its known checksum, so it was not used.' }
    $exe
}

function Get-Average($Values) { if (@($Values).Count) { (@($Values) | Measure-Object -Average).Average } }

# Turns a PresentMon file into the numbers that matter.
function Read-Capture($Csv) {
    $rows = @(Import-Csv $Csv)
    if (-not $rows) { throw 'No frames were recorded. Make sure the game was open and in front.' }
    # A game can own several surfaces, so use the busiest one.
    $rows = @(($rows | Group-Object SwapChainAddress | Sort-Object Count -Descending | Select-Object -First 1).Group)
    $cols = $rows[0].PSObject.Properties.Name
    $pick = { param($Names) $Names | Where-Object { $cols -contains $_ } | Select-Object -First 1 }
    $cFrame = & $pick @('MsBetweenPresents', 'FrameTime', 'MsBetweenAppStart')
    $cGpu = & $pick @('MsGPUBusy', 'GPUBusy'); $cCpu = & $pick @('MsCPUBusy', 'CPUBusy')
    $cLat = & $pick @('DisplayLatency', 'MsDisplayLatency'); $cClick = & $pick @('MsClickToPhotonLatency', 'ClickToPhotonLatency')
    if (-not $cFrame) { throw "Unexpected PresentMon columns: $($cols -join ', ')" }
    $num = { param($Col) if ($Col) { foreach ($r in $rows) { $d = 0.0; if ([double]::TryParse($r.$Col, 'Float', [cultureinfo]::InvariantCulture, [ref]$d) -and $d -gt 0) { $d } } } }
    $ft = @(& $num $cFrame)
    if ($ft.Count -lt 100) { throw "Only $($ft.Count) frames were recorded, which is too few. Make sure the game was in front and moving." }
    $total = ($ft | Measure-Object -Sum).Sum
    $slow = @($ft | Sort-Object -Descending); $median = $slow[[int]($slow.Count / 2)]
    $low = { param($Share) 1000 / (Get-Average ($slow | Select-Object -First ([math]::Max(1, [int]($slow.Count * $Share))))) }
    $busy = { param($Col) if ($Col) { [math]::Round([math]::Min(100, 100 * (& $num $Col | Measure-Object -Sum).Sum / $total)) } }
    $round = { param($V) if ($null -ne $V) { [math]::Round($V, 1) } }
    [pscustomobject]@{
        frames = $ft.Count; fps = [math]::Round(1000 * $ft.Count / $total, 1)
        low1 = [math]::Round((& $low 0.01), 1); low01 = [math]::Round((& $low 0.001), 1)
        stutters = [math]::Round(@($ft | Where-Object { $_ -gt 2.5 * $median -and $_ -gt $median + 8 }).Count * 60000 / $total, 1)
        gpuBusy = & $busy $cGpu; cpuBusy = & $busy $cCpu
        latency = & $round (Get-Average @(& $num $cLat)); click = & $round (Get-Average @(& $num $cClick))
        mode = if ($cols -contains 'PresentMode') { ($rows | Group-Object PresentMode | Sort-Object Count -Descending | Select-Object -First 1).Name }
    }
}

function Invoke-Capture($ProcessId, $Game, $Label, $Seconds = 60, $Delay = 15) {
    $exe = Get-PresentMon
    $csv = Join-Path $script:DataDir 'capture.csv'
    if (Test-Path $csv) { Remove-Item $csv }
    # A direct counter, because asking WMI uses enough CPU to disturb the game. Its name is translated
    # on non-English Windows, where this reading is simply left out.
    $meter = try { New-Object Diagnostics.PerformanceCounter 'Processor Information', '% Processor Performance', '_Total' } catch { }
    if ($meter) { $null = $meter.NextValue() }
    Start-Sleep $Delay
    try { [Console]::Beep(900, 250) } catch { }
    $p = Start-Process $exe "--process_id $ProcessId --output_file `"$csv`" --timed $Seconds --terminate_after_timed --no_console_stats --stop_existing_session --session_name PCTuner" -WindowStyle Hidden -PassThru
    $null = $p.Handle   # keeps the exit code readable
    $before = Get-CpuTimes; $clock = [Diagnostics.Stopwatch]::StartNew(); $gpu = @(); $cpu = @(); $front = @()
    while (-not $p.HasExited) {
        if ($clock.Elapsed.TotalSeconds -gt $Seconds + 30) { $p.Kill(); throw 'PresentMon did not stop in time.' }
        $front += [int]([PCT.Native]::ActivePid() -eq $ProcessId)
        $s = Invoke-NvidiaSmi 'temperature.gpu', 'clocks.gr', 'memory.used', 'memory.total', 'clocks_throttle_reasons.hw_thermal_slowdown', 'clocks_throttle_reasons.sw_thermal_slowdown'
        if ($s) { $gpu += [pscustomobject]$s }
        if ($meter) { $cpu += $meter.NextValue() }
        $null = $p.WaitForExit(5000)
    }
    $elapsed = $clock.Elapsed.TotalSeconds; $after = Get-CpuTimes
    try { [Console]::Beep(600, 400) } catch { }
    if (-not (Test-Path $csv)) { throw "PresentMon recorded nothing (exit code $($p.ExitCode)). Make sure the game is running." }
    $r = Read-Capture $csv
    $top = @(Compare-CpuTimes $before $after $elapsed @($PID, $ProcessId, $p.Id) | Where-Object percent -ge 2 | Sort-Object percent -Descending | Select-Object -First 4 | ForEach-Object { "$($_.name) $($_.percent)%" })
    $r | Add-Member -NotePropertyMembers ([ordered]@{
        id = [guid]::NewGuid().ToString(); date = (Get-Date).ToString('yyyy-MM-dd HH:mm'); game = $Game; label = $Label
        hz = ([PCT.Native]::Screens() | Measure-Object Hz -Maximum).Maximum
        inFront = [math]::Round(100 * (Get-Average $front)); cpuSpeed = $(if ($cpu) { [math]::Round((Get-Average $cpu)) })
        gpuTemp = $(if ($gpu) { ($gpu | ForEach-Object { [int]$_.'temperature.gpu' } | Measure-Object -Maximum).Maximum })
        vram = $(if ($gpu) { [math]::Round(100 * ($gpu | ForEach-Object { [double]$_.'memory.used' / [double]$_.'memory.total' } | Measure-Object -Maximum).Maximum) })
        gpuHot = [bool]($gpu | Where-Object { $_.'clocks_throttle_reasons.hw_thermal_slowdown' -eq 'Active' -or $_.'clocks_throttle_reasons.sw_thermal_slowdown' -eq 'Active' })
        others = $top -join ', '
    })
    # Store missing readings as real nulls, or they come back from the file as empty objects.
    foreach ($x in $r.PSObject.Properties) { if ($null -eq $x.Value) { $x.Value = $null } }
    $r
}

function Get-Runs {
    $f = Join-Path $script:DataDir 'runs.json'
    if (Test-Path $f) { $list = Get-Content $f -Raw | ConvertFrom-Json; foreach ($r in $list) { $r } }
}

function Save-Runs($Runs) {
    $null = New-Item -ItemType Directory -Force $script:DataDir
    $f = Join-Path $script:DataDir 'runs.json'
    ConvertTo-Json -InputObject @($Runs) -Depth 4 | Set-Content "$f.tmp" -Encoding UTF8
    Move-Item "$f.tmp" $f -Force
}

# What is limiting this game, and what to do about it.
function Get-RunAdvice($R) {
    if ($R.inFront -lt 80) { New-Finding 'fix' 100 'The game was not in front the whole time' 'Do not trust this run. Switch to the game before the first beep and stay in it until the second.' }
    if ($null -ne $R.gpuBusy) {
        if ($R.gpuBusy -ge 93) { New-Finding 'check' 90 "The graphics card is the limit ($($R.gpuBusy)% busy)" 'Windows and CPU tweaks will not add FPS here. Lower shadows, volumetrics, reflections and ray tracing, or use DLSS or FSR. An FPS cap or Reflex cuts the input lag this causes.' }
        elseif ($R.cpuBusy -ge 85) { New-Finding 'check' 90 "The CPU or RAM is the limit (GPU only $($R.gpuBusy)% busy)" 'Lowering graphics quality will not help much. RAM speed, Curve Optimizer, closing background programs, and lowering view distance and crowd density will.' }
        else { New-Finding 'good' 0 'Something is holding FPS back on purpose' "Neither the CPU nor the GPU is full (GPU $($R.gpuBusy)%). That normally means an FPS cap or V-Sync, which is good for smoothness. If you set neither, the game engine itself is the limit." }
    }
    if ($R.gpuHot) { New-Finding 'fix' 95 "Graphics card is slowing down from heat ($($R.gpuTemp) C)" 'Clean it, improve case airflow, raise the fan curve, or undervolt it.' }
    if ($R.vram -ge 96) { New-Finding 'fix' 85 "Video memory is full ($($R.vram)%)" 'This causes stutter that gets worse over time. Lower texture quality one step.' }
    if ($R.cpuSpeed -and $R.cpuSpeed -lt 90) { New-Finding 'fix' 88 "CPU ran below its base speed ($($R.cpuSpeed)%)" 'Look for heat, a power limit in the BIOS, or a power saving plan. A strict FPS cap can also cause this, and then it is fine.' }
    if ($R.stutters -ge 3) { New-Finding 'fix' 80 "$($R.stutters) stutters per minute" "$(if ($R.others) { "Busy in the background: $($R.others). " })If this was the first run after a driver or game update, run it again, because games build shaders the first time. If it stays, cap your FPS and check Fix my PC." }
    elseif ($R.others) { New-Finding 'check' 50 'Other programs were busy during the run' "$($R.others). Close them if you do not need them." }
    if ($R.mode -like 'Composed: Copy*') { New-Finding 'fix' 70 'Windows is adding a step before your screen' "The game is shown through '$($R.mode)', which adds delay. Use fullscreen, or turn on Optimizations for windowed games on the Games page." }
    $cap = [int][math]::Floor([math]::Min($R.low1, (Get-VrrCap $R.hz)))
    if ($cap -ge 40) { New-Finding 'check' 40 "Try an FPS cap of $cap" "That is what this PC holds even in the slow moments, up to your $($R.hz) Hz screen. Set it in the game or in RivaTuner, then run this again and compare 1% lows and delay." }
}

# Welch's t-test: is the difference bigger than the normal spread between runs?
function Compare-Metric($A, $B) {
    $stat = { param($X) $m = Get-Average $X; $v = ($X | ForEach-Object { ($_ - $m) * ($_ - $m) } | Measure-Object -Sum).Sum / ($X.Count - 1); $m, ($v / $X.Count) }
    $ma, $va = & $stat $A; $mb, $vb = & $stat $B
    $change = 100 * ($mb - $ma) / $ma
    $se = $va + $vb
    if ($se -eq 0) { $real = $ma -ne $mb } else {
        $df = $se * $se / ($va * $va / ($A.Count - 1) + $vb * $vb / ($B.Count - 1))
        $crit = 12.71, 4.30, 3.18, 2.78, 2.57, 2.45, 2.36, 2.31, 2.26, 2.23
        $real = [math]::Abs($mb - $ma) / [math]::Sqrt($se) -gt $crit[[math]::Max(1, [math]::Min(10, [math]::Floor($df))) - 1]
    }
    [pscustomobject]@{ a = [math]::Round($ma, 1); b = [math]::Round($mb, 1); change = [math]::Round($change, 1); real = $real -and [math]::Abs($change) -ge 1 }
}

function Compare-Runs($A, $B) {
    if ($A.Count -lt 3 -or $B.Count -lt 3) { New-Finding 'check' 0 'Record at least 3 runs of each' "You have $($A.Count) and $($B.Count). One run is not proof, because games vary a few percent on their own."; return }
    foreach ($m in @('fps', 'Average FPS', 1), @('low1', '1% low FPS', 1), @('latency', 'Display delay (ms)', -1)) {
        $x = @($A.($m[0]) | Where-Object { $null -ne $_ }); $y = @($B.($m[0]) | Where-Object { $null -ne $_ })
        if ($x.Count -lt 3 -or $y.Count -lt 3) { continue }
        $c = Compare-Metric $x $y
        $word = if (-not $c.real) { 'no real difference' } elseif ($c.change * $m[2] -gt 0) { 'better' } else { 'worse' }
        $level = switch ($word) { 'better' { 'good' } 'worse' { 'fix' } default { 'check' } }
        New-Finding $level 0 "$($m[1]): $word" "$($c.a) to $($c.b) ($(if ($c.change -gt 0) { '+' })$($c.change)%).$(if (-not $c.real) { ' That is within normal variation between runs.' })"
    }
}
