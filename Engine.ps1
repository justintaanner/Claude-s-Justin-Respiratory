# Reads, applies and undoes the tweaks in tweaks.json. Works in Windows PowerShell 5.1.
$ErrorActionPreference = 'Stop'
$script:BackupFile = Join-Path $env:LOCALAPPDATA 'PCTuner\backup.json'

function Get-Tweaks {
    # Assign first: PowerShell 5.1 passes a JSON array down the pipeline as one object.
    $list = Get-Content (Join-Path $PSScriptRoot 'tweaks.json') -Raw | ConvertFrom-Json
    foreach ($t in $list) { $t }
}

function Open-Hive($Path) {
    $hive = if ($Path.StartsWith('HKLM\')) { 'LocalMachine' } elseif ($Path.StartsWith('HKCU\')) { 'CurrentUser' } else { throw "Unknown registry root: $Path" }
    [Microsoft.Win32.RegistryKey]::OpenBaseKey($hive, 'Registry64')
}

function Read-Reg($Path, $Name) {
    $key = (Open-Hive $Path).OpenSubKey($Path.Substring(5))
    try {
        if (-not $key -or $key.GetValueNames() -notcontains $Name) {
            return [pscustomobject]@{ path = $Path; name = $Name; existed = $false; kind = $null; value = $null }
        }
        [pscustomobject]@{ path = $Path; name = $Name; existed = $true; kind = "$($key.GetValueKind($Name))"
            value = $key.GetValue($Name, $null, 'DoNotExpandEnvironmentNames') }
    } finally { if ($key) { $key.Close() } }
}

function Write-Reg($Path, $Name, $Kind, $Value) {
    $key = (Open-Hive $Path).CreateSubKey($Path.Substring(5))
    try {
        if ($Kind -eq 'DWord') { $Value = [int]$Value } else { $Value = [string]$Value }
        $key.SetValue($Name, $Value, $Kind)
    } finally { $key.Close() }
}

function Remove-Reg($Path, $Name) {
    $key = (Open-Hive $Path).OpenSubKey($Path.Substring(5), $true)
    if ($key) { try { $key.DeleteValue($Name, $false) } finally { $key.Close() } }
}

function Get-PowerPlan {
    if ((powercfg /getactivescheme | Out-String) -match '[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}') { return $Matches[0].ToLower() }
    throw 'Could not read the active power plan.'
}

function Set-PowerPlan($Guid) {
    # Some PCs do not offer this plan, so check the result rather than trusting the command.
    $null = cmd /c "powercfg /setactive $Guid 2>&1"
    if ((Get-PowerPlan) -ne $Guid) { throw 'This PC does not offer that power plan.' }
}

function Get-Backup {
    $map = @{}
    if (Test-Path $script:BackupFile) {
        $data = Get-Content $script:BackupFile -Raw | ConvertFrom-Json
        foreach ($p in $data.PSObject.Properties) { $map[$p.Name] = $p.Value }
    }
    $map
}

function Save-Backup($Map) {
    $null = New-Item -ItemType Directory -Force (Split-Path $script:BackupFile)
    # Write then swap, so a crash cannot leave a half-written backup.
    $tmp = "$script:BackupFile.tmp"
    $Map | ConvertTo-Json -Depth 6 | Set-Content $tmp -Encoding UTF8
    Move-Item $tmp $script:BackupFile -Force
}

function Test-Tweak($Tweak) {
    if ($Tweak.powerPlan) { return (Get-PowerPlan) -eq $Tweak.powerPlan }
    foreach ($v in $Tweak.values) {
        $now = Read-Reg $v.path $v.name
        if (-not $now.existed -or "$($now.value)" -ne "$($v.value)") { return $false }
    }
    $true
}

function Restore-Saved($Saved) {
    if ($Saved.powerPlan) { Set-PowerPlan $Saved.powerPlan; return }
    foreach ($s in $Saved.values) {
        if ($s.existed) { Write-Reg $s.path $s.name $s.kind $s.value } else { Remove-Reg $s.path $s.name }
    }
}

function Enable-Tweak($Tweak) {
    if (Test-Tweak $Tweak) { return }
    $backup = Get-Backup
    if ($Tweak.powerPlan) {
        $current = [pscustomobject]@{ powerPlan = Get-PowerPlan }
    } else {
        $saved = @(foreach ($v in $Tweak.values) { Read-Reg $v.path $v.name })
        foreach ($s in $saved) {
            if ($s.existed -and 'DWord', 'String', 'ExpandString' -notcontains $s.kind) { throw "Unexpected data in $($s.path)\$($s.name), so nothing was changed." }
        }
        $current = [pscustomobject]@{ values = $saved }
    }
    # Keep the first backup: it holds what the PC had before this app touched it.
    $isNew = -not $backup.ContainsKey($Tweak.id)
    if ($isNew) { $backup[$Tweak.id] = $current; Save-Backup $backup }
    try {
        if ($Tweak.powerPlan) { Set-PowerPlan $Tweak.powerPlan }
        else { foreach ($v in $Tweak.values) { Write-Reg $v.path $v.name $v.kind $v.value } }
        if (-not (Test-Tweak $Tweak)) { throw 'Windows did not keep the change.' }
    } catch {
        $problem = $_
        Restore-Saved $current
        if ($isNew) { $backup.Remove($Tweak.id); Save-Backup $backup }
        throw $problem
    }
}

function Undo-Tweak($Id) {
    $backup = Get-Backup
    if (-not $backup.ContainsKey($Id)) { return }
    Restore-Saved $backup[$Id]
    $backup.Remove($Id)
    Save-Backup $backup
}

function Get-PCCheck {
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $os = Get-CimInstance Win32_OperatingSystem
    $ram = @(Get-CimInstance Win32_PhysicalMemory)
    $rows = @(
        [pscustomobject]@{ name = 'Windows'; value = "$($os.Caption) (build $($os.BuildNumber))"; note = '' }
        [pscustomobject]@{ name = 'Processor'; value = "$($cpu.Name)".Trim(); note = '' }
    )
    foreach ($g in Get-CimInstance Win32_VideoController) {
        $hz = [int]$g.CurrentRefreshRate
        $note = if ($hz -gt 0 -and $hz -le 60) { 'Running at 60 Hz or less. If your monitor is faster, raise it in Settings > Display > Advanced display.' } else { '' }
        $value = if ($hz) { "$($g.Name), $hz Hz" } else { $g.Name }
        $rows += [pscustomobject]@{ name = 'Graphics'; value = $value; note = $note }
    }
    if ($ram) {
        $gb = [math]::Round(($ram | Measure-Object Capacity -Sum).Sum / 1GB)
        $now = [int]($ram | Measure-Object ConfiguredClockSpeed -Minimum).Minimum
        $rated = [int]($ram | Measure-Object Speed -Minimum).Minimum
        $note = if ($now -and $rated -gt $now) { "Rated for $rated MT/s but running at $now. Turn on XMP or EXPO in your BIOS." }
                else { 'Compare this with the speed on the box. If it is lower, turn on XMP or EXPO in your BIOS.' }
        $rows += [pscustomobject]@{ name = 'Memory'; value = "$gb GB, $($ram.Count) stick(s), $now MT/s"; note = $note }
    }
    $disk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"
    $free = [math]::Round(100 * $disk.FreeSpace / $disk.Size)
    $note = if ($free -lt 15) { 'Low space can slow Windows down. Aim for at least 15% free.' } else { '' }
    $rows += [pscustomobject]@{ name = 'System drive'; value = "$free% free"; note = $note }
    $rows
}

$script:OptionalApps = [ordered]@{
    'Clipchamp.Clipchamp' = 'Clipchamp'; 'Microsoft.BingNews' = 'News'; 'Microsoft.BingWeather' = 'Weather'
    'Microsoft.MicrosoftSolitaireCollection' = 'Solitaire'; 'Microsoft.GetHelp' = 'Get Help'
    'Microsoft.WindowsFeedbackHub' = 'Feedback Hub'; 'Microsoft.MicrosoftOfficeHub' = 'Microsoft 365 hub'
    'Microsoft.People' = 'People'; 'Microsoft.WindowsMaps' = 'Maps'; 'Microsoft.ZuneVideo' = 'Movies & TV'
    'Microsoft.Todos' = 'To Do'; 'MSTeams' = 'Teams'; 'Microsoft.549981C3F5F10' = 'Cortana'
}

function Get-OptionalApps {
    $installed = @(Get-AppxPackage | ForEach-Object Name)
    foreach ($n in $script:OptionalApps.Keys) { if ($installed -contains $n) { [pscustomobject]@{ package = $n; title = $script:OptionalApps[$n] } } }
}

function Remove-OptionalApp($Package) {
    if (-not $script:OptionalApps.Contains($Package)) { throw 'That app is not on the removal list.' }
    Get-AppxPackage -Name $Package | Remove-AppxPackage
}

function New-RestorePoint {
    Enable-ComputerRestore -Drive "$env:SystemDrive\"
    $before = @(Get-ComputerRestorePoint).Count
    Checkpoint-Computer -Description 'Before PC Tuner' -RestorePointType MODIFY_SETTINGS -WarningAction SilentlyContinue
    if (@(Get-ComputerRestorePoint).Count -le $before) { throw 'Windows skipped it. It allows one of these every 24 hours, so you may already have a recent one.' }
}
