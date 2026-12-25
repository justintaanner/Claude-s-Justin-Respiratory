# Applies and undoes every tweak for real. Meant for a throwaway Windows machine, not your PC.
if (-not $env:CI) { throw 'This changes real settings. It only runs in CI.' }
. (Join-Path $PSScriptRoot '..\Engine.ps1')
$script:BackupFile = Join-Path $env:TEMP 'pctuner-test\backup.json'
function Snapshot($t) { if ($t.powerPlan) { Get-PowerPlan } else { @(foreach ($v in $t.values) { Read-Reg $v.path $v.name }) | ConvertTo-Json -Compress } }

$tweaks = @(Get-Tweaks); $bad = 0
if ($tweaks.Count -lt 10) { throw "Only $($tweaks.Count) tweaks loaded" }
if (@($tweaks.id | Select-Object -Unique).Count -ne $tweaks.Count) { throw 'Duplicate tweak ids' }
foreach ($t in $tweaks) {
    try {
        $before = Snapshot $t; $was = Test-Tweak $t
        Enable-Tweak $t
        if (-not (Test-Tweak $t)) { throw 'not applied' }
        if (-not $was -and -not (Get-Backup).ContainsKey($t.id)) { throw 'no backup' }
        Undo-Tweak $t.id
        if ((Snapshot $t) -ne $before) { throw "undo mismatch: $before -> $(Snapshot $t)" }
        "ok    $($t.id)$(if ($was) { ' (was already set)' })"
    } catch { $bad++; "FAIL  $($t.id): $_" }
}

# A failed apply must put back the value it already changed.
$p = 'HKCU\Software\PCTunerTest'
Write-Reg $p 'a' 'DWord' 7
$broken = [pscustomobject]@{ id = 'broken'; values = @([pscustomobject]@{ path = $p; name = 'a'; kind = 'DWord'; value = 1 }, [pscustomobject]@{ path = $p; name = 'b'; kind = 'DWord'; value = 'not a number' }) }
$threw = $false; try { Enable-Tweak $broken } catch { $threw = $true }
if ($threw -and (Read-Reg $p 'a').value -eq 7 -and -not (Get-Backup).ContainsKey('broken')) { 'ok    rollback' } else { $bad++; 'FAIL  rollback' }

Get-PCCheck | Format-Table -Wrap | Out-String
if ($bad) { throw "$bad test(s) failed" }
