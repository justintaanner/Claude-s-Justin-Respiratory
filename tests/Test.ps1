# Applies and undoes every tweak for real. Meant for a throwaway Windows machine, not your PC.
if (-not $env:CI) { throw 'This changes real settings. It only runs in CI.' }
. (Join-Path $PSScriptRoot '..\Engine.ps1')
$script:BackupFile = Join-Path $env:TEMP 'pctuner-test\backup.json'
function Snapshot($t) { if ($t.powerPlan) { Get-PowerPlan } else { @(Get-Targets $t | ForEach-Object { Read-Target $_ }) | ConvertTo-Json -Compress } }

# Build a fake gaming PC in a scratch registry key, since cloud machines have no real devices.
$root = 'HKLM\SOFTWARE\PCTunerTest'
$script:EnumRoot = "$root\Enum"; $script:ClassRoot = "$root\Class"
$script:Devices = @(foreach ($x in @('PCI\VEN_10DE&1\a', 'Display'), @('PCI\VEN_1002&1\b', 'Display'), @('PCI\VEN_8086&1\c', 'Net'), @('PCI\VEN_1022&1\d', 'USB'), @('USB\VID_046D\e', 'HIDClass')) {
    [pscustomobject]@{ id = $x[0]; class = $x[1]; guid = $(if ($x[1] -eq 'Net') { '{00000000-0000-0000-0000-00000c7e5700}' }) } })
$n = 0
foreach ($x in $script:Devices) {
    $dp = "$script:EnumRoot\$($x.id)\Device Parameters"
    Write-Reg "$script:EnumRoot\$($x.id)" 'Driver' 'String' "{test}\000$n"
    if ($x.class -ne 'USB') { Write-Reg "$dp\Interrupt Management\MessageSignaledInterruptProperties" 'MSISupported' 'DWord' 0 }
    $n++
}
Write-Reg "$script:EnumRoot\PCI\VEN_10DE&1\a\Device Parameters\Interrupt Management\Affinity Policy" 'AssignmentSetOverride' 'Binary' ([byte[]](1, 2, 3))
Write-Reg "$script:EnumRoot\USB\VID_046D\e\Device Parameters" 'EnhancedPowerManagementEnabled' 'DWord' 1
Write-Reg "$script:ClassRoot\{test}\0001" 'EnableUlps' 'DWord' 1
Write-Reg "$script:ClassRoot\{test}\0002" '*EEE' 'String' '1'
Write-Reg "$script:ClassRoot\{test}\0002" '*InterruptModeration' 'String' '1'
function Get-CimInstance { param($ClassName, $Filter) if ($ClassName -eq 'Win32_Processor') { [pscustomobject]@{ Name = 'Test CPU'; NumberOfCores = 8; NumberOfLogicalProcessors = 16 } } else { CimCmdlets\Get-CimInstance @PSBoundParameters } }
# Start from settings the tweaks have to change.
Set-PowerPlan '381b4222-f694-41f0-9685-ff5bb260df2e'
Write-Reg 'HKCU\Software\Microsoft\DirectX\UserGpuPreferences' 'DirectXUserGlobalSettings' 'String' 'VRROptimizeEnable=1;SwapEffectUpgradeEnable=0;'


$tweaks = @(Get-Tweaks); $bad = 0; $skipped = @()
if ($tweaks.Count -lt 10) { throw "Only $($tweaks.Count) tweaks loaded" }
if (@($tweaks.id | Select-Object -Unique).Count -ne $tweaks.Count) { throw 'Duplicate tweak ids' }
foreach ($t in $tweaks) {
    try {
        if ((Get-TweakState $t) -eq 'none') { $skipped += $t.id; continue }
        $before = Snapshot $t; $was = Test-Tweak $t
        Enable-Tweak $t
        if (-not (Test-Tweak $t)) { throw 'not applied' }
        if (-not $was -and -not (Get-Backup).ContainsKey($t.id)) { throw 'no backup' }
        Undo-Tweak $t.id
        if ((Snapshot $t) -ne $before) { throw "undo mismatch: $before -> $(Snapshot $t)" }
        "ok    $($t.id)$(if ($was) { ' (was already set)' })"
    } catch { $bad++; "FAIL  $($t.id): $_" }
}

if ($skipped) { "skip  not on this machine: $($skipped -join ', ')" }
foreach ($id in 'msi-mode', 'affinity', 'nvidia-p0', 'amd-ulps', 'usb-devices', 'nic-power', 'nic-moderation', 'nagle', 'dynamic-tick', 'sched-tasks', 'pcie-power') {
    if ($skipped -contains $id) { $bad++; "FAIL  $id was skipped" }
}
function Check($Name, $Ok) { if ($Ok) { "ok    $Name" } else { $script:bad++; "FAIL  $Name" } }

$w = $tweaks | Where-Object id -eq 'windowed-games'
Enable-Tweak $w
Check 'windowed-games keeps other settings' ((Read-Reg $w.values[0].path $w.values[0].name).value -eq 'VRROptimizeEnable=1;SwapEffectUpgradeEnable=1;')
Undo-Tweak $w.id

# Applying on one plan, switching plan and applying again must undo both plans.
$c = $tweaks | Where-Object id -eq 'pcie-power'; $balanced = Get-PowerPlan
$a1 = Snapshot $c; Enable-Tweak $c
Set-PowerPlan '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
cmd /c "powercfg /setacvalueindex scheme_current $($c.power[0].sub) $($c.power[0].setting) 2"
$b1 = Snapshot $c; Enable-Tweak $c; Undo-Tweak $c.id
$b2 = Snapshot $c; Set-PowerPlan $balanced; $a2 = Snapshot $c
Check 'power setting undone on both plans' ($a1 -eq $a2 -and $b1 -eq $b2)

# Cleaning must not follow a link out of the folder.
$tmp = Join-Path $env:TEMP 'pctuner-clean'; $safe = Join-Path $env:TEMP 'pctuner-safe'
$null = New-Item -ItemType Directory -Force "$tmp\sub", $safe
'x' | Set-Content "$tmp\sub\old.txt"; 'x' | Set-Content "$tmp\new.txt"; 'x' | Set-Content "$safe\keep.txt"
(Get-Item "$tmp\sub\old.txt").LastWriteTime = (Get-Date).AddDays(-9); (Get-Item "$safe\keep.txt").LastWriteTime = (Get-Date).AddDays(-9)
cmd /c "mklink /J `"$tmp\link`" `"$safe`"" | Out-Null
$null = Clear-Folder $tmp 2
Check 'cleanup' (-not (Test-Path "$tmp\sub\old.txt") -and (Test-Path "$tmp\new.txt") -and (Test-Path "$safe\keep.txt"))

# A failed apply must put back the value it already changed.
$p = 'HKCU\Software\PCTunerTest'
Write-Reg $p 'a' 'DWord' 7
$broken = [pscustomobject]@{ id = 'broken'; values = @([pscustomobject]@{ path = $p; name = 'a'; kind = 'DWord'; value = 1 }, [pscustomobject]@{ path = $p; name = 'b'; kind = 'DWord'; value = 'not a number' }) }
$threw = $false; try { Enable-Tweak $broken } catch { $threw = $true }
if ($threw -and (Read-Reg $p 'a').value -eq 7 -and -not (Get-Backup).ContainsKey('broken')) { 'ok    rollback' } else { $bad++; 'FAIL  rollback' }

Get-PCCheck | Format-Table -Wrap | Out-String
if ($bad) { throw "$bad test(s) failed" }
