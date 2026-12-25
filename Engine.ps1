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
        $Value = switch ($Kind) { 'DWord' { [int]$Value } 'Binary' { , [byte[]]$Value } default { [string]$Value } }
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

# Where Windows keeps devices and their drivers. The tests point these at a fake copy.
$script:EnumRoot = 'HKLM\SYSTEM\CurrentControlSet\Enum'
$script:ClassRoot = 'HKLM\SYSTEM\CurrentControlSet\Control\Class'
$script:Devices = $null
$script:Build = [Environment]::OSVersion.Version.Build

function Get-Devices {
    if ($null -eq $script:Devices) {
        $script:Devices = @(Get-CimInstance Win32_PnPEntity -Filter "Status='OK'" | Where-Object { $_.PNPDeviceID -match '^(PCI|USB)\\' } | ForEach-Object {
            [pscustomobject]@{ id = $_.PNPDeviceID; class = $_.PNPClass; guid = $null }
        })
        $nics = @(Get-CimInstance Win32_NetworkAdapter -Filter 'PhysicalAdapter=TRUE')
        foreach ($d in $script:Devices) { $d.guid = ($nics | Where-Object PNPDeviceID -eq $d.id | Select-Object -First 1).GUID }
    }
    $script:Devices
}

function New-Target($Path, $Name, $Kind, $Value) { [pscustomobject]@{ path = $Path; name = $Name; kind = $Kind; value = $Value } }

function Get-DriverKey($Device) {
    $r = Read-Reg "$script:EnumRoot\$($Device.id)" 'Driver'
    if ($r.existed) { "$script:ClassRoot\$($r.value)" }
}

# Works out which registry values a hardware tweak means on this particular PC.
function Get-DeviceTargets($What) {
    $pci = @(Get-Devices | Where-Object { $_.id -like 'PCI\*' })
    $gpu = @($pci | Where-Object class -eq 'Display'); $net = @($pci | Where-Object class -eq 'Net')
    switch ($What) {
        'msi' {
            foreach ($d in $pci | Where-Object { 'Display', 'Net', 'USB', 'MEDIA', 'SCSIAdapter', 'HDC' -contains $_.class }) {
                $p = "$script:EnumRoot\$($d.id)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
                # Forcing MSI on a driver that does not list it can stop the device working.
                if ((Read-Reg $p 'MSISupported').existed) { New-Target $p 'MSISupported' 'DWord' 1 }
            }
        }
        'affinity' {
            $cpus = @(Get-CimInstance Win32_Processor)
            $cores = ($cpus | Measure-Object NumberOfCores -Sum).Sum; $threads = ($cpus | Measure-Object NumberOfLogicalProcessors -Sum).Sum
            if ($cores -lt 6 -or $threads -gt 64) { return }
            $step = if ($threads -gt $cores) { 2 } else { 1 }
            $core = 1   # core 0 already handles most of Windows' own work
            foreach ($group in $gpu, @($pci | Where-Object class -eq 'USB'), $net) {
                $mask = [BitConverter]::GetBytes([uint64]1 -shl ($core * $step))
                foreach ($d in $group) {
                    $p = "$script:EnumRoot\$($d.id)\Device Parameters\Interrupt Management\Affinity Policy"
                    New-Target $p 'DevicePolicy' 'DWord' 4
                    New-Target $p 'AssignmentSetOverride' 'Binary' $mask
                }
                $core++
            }
        }
        'nvidia' { foreach ($d in $gpu | Where-Object id -like '*VEN_10DE*') { $k = Get-DriverKey $d; if ($k) { New-Target $k 'DisableDynamicPstate' 'DWord' 1 } } }
        'amd' { foreach ($d in $gpu | Where-Object id -like '*VEN_1002*') { $k = Get-DriverKey $d; if ($k -and (Read-Reg $k 'EnableUlps').existed) { New-Target $k 'EnableUlps' 'DWord' 0 } } }
        'usb' {
            foreach ($d in Get-Devices | Where-Object { $_.id -like 'USB\*' }) {
                foreach ($n in 'EnhancedPowerManagementEnabled', 'SelectiveSuspendEnabled') {
                    $r = Read-Reg "$script:EnumRoot\$($d.id)\Device Parameters" $n
                    if ($r.existed -and $r.kind -eq 'DWord') { New-Target $r.path $n 'DWord' 0 }
                }
            }
        }
        { $_ -like 'nic-*' } {
            foreach ($d in $net) {
                $k = Get-DriverKey $d; if (-not $k) { continue }
                if ($What -eq 'nic-power') { New-Target $k 'PnPCapabilities' 'DWord' 24 }
                $names = if ($What -eq 'nic-power') { '*EEE', 'EnableGreenEthernet', '*SelectiveSuspend', 'PowerSavingMode', 'ULPMode' } else { '*InterruptModeration' }
                foreach ($n in $names) { $r = Read-Reg $k $n; if ($r.existed -and $r.kind -eq 'String') { New-Target $k $n 'String' '0' } }
            }
        }
        'nagle' {
            foreach ($d in $net | Where-Object guid) {
                $p = "HKLM\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$($d.guid)"
                New-Target $p 'TcpAckFrequency' 'DWord' 1; New-Target $p 'TCPNoDelay' 'DWord' 1
            }
        }
    }
}

# Every setting a tweak changes on this PC. Empty means the tweak does not apply here.
function Get-Targets($Tweak) {
    if ($Tweak.minBuild -and $script:Build -lt $Tweak.minBuild) { return }
    foreach ($v in $Tweak.values) {
        if ($v.onlyIfPresent -and -not (Read-Reg $v.path $v.name).existed) { continue }
        if ($v.token) {
            # One string holds several settings ("A=1;B=0;"), so change ours and keep the rest.
            $keep = @("$((Read-Reg $v.path $v.name).value)".Split(';') | Where-Object { $_ -and $_ -notlike "$($v.token)=*" })
            New-Target $v.path $v.name 'String' ((@($keep) + "$($v.token)=$($v.value)" -join ';') + ';')
        } else { New-Target $v.path $v.name $v.kind $v.value }
    }
    if ($Tweak.devices) { Get-DeviceTargets $Tweak.devices }
    if ($Tweak.power) {
        $scheme = Get-PowerPlan
        foreach ($p in $Tweak.power) {
            $t = [pscustomobject]@{ type = 'power'; scheme = $scheme; sub = $p.sub; setting = $p.setting; value = $p.value }
            if ((Read-Target $t).existed) { $t }
        }
    }
    foreach ($b in $Tweak.bcd) { if ($b) { [pscustomobject]@{ type = 'bcd'; name = $b.name; value = $b.value } } }
    foreach ($n in $Tweak.tasks) { if ($n) { $t = [pscustomobject]@{ type = 'task'; name = $n; value = 'off' }; if ((Read-Target $t).existed) { $t } } }
}

function Read-Target($T) {
    $r = [pscustomobject]@{ type = $T.type; name = $T.name; existed = $false; value = $null }
    switch ($T.type) {
        'power' {
            # The labels are translated, but the last two hex numbers are always plugged-in then battery.
            $hex = [regex]::Matches((cmd /c "powercfg /qh $($T.scheme) $($T.sub) $($T.setting) 2>&1" | Out-String), '0x[0-9a-fA-F]{8}')
            $r = [pscustomobject]@{ type = 'power'; scheme = $T.scheme; sub = $T.sub; setting = $T.setting; existed = $hex.Count -ge 2; value = $null }
            if ($r.existed) { $r.value = [Convert]::ToInt64($hex[$hex.Count - 2].Value, 16) }
        }
        'bcd' {
            $out = cmd /c 'bcdedit /enum {current} 2>&1' | Out-String
            if ($LASTEXITCODE) { throw 'Could not read the boot settings.' }
            if ($out -match "(?m)^$($T.name)\s+(\S+)") { $r.existed = $true; $r.value = $Matches[1] }
        }
        'task' {
            $i = $T.name.LastIndexOf('\') + 1
            $task = Get-ScheduledTask -TaskPath $T.name.Substring(0, $i) -TaskName $T.name.Substring($i) -ErrorAction SilentlyContinue
            if ($task) { $r.existed = $true; $r.value = if ($task.Settings.Enabled) { 'on' } else { 'off' } }
        }
        default { $r = Read-Reg $T.path $T.name }
    }
    $r
}

# Sets one setting, or puts back a saved one.
function Set-Target($T, $Existed = $true) {
    switch ($T.type) {
        'power' {
            if ((powercfg /list | Out-String) -notmatch $T.scheme) { return }   # that plan was deleted since
            $null = cmd /c "powercfg /setacvalueindex $($T.scheme) $($T.sub) $($T.setting) $($T.value) 2>&1"
            if ($LASTEXITCODE) { throw 'Windows refused the power setting.' }
            if ((Get-PowerPlan) -eq $T.scheme) { Set-PowerPlan $T.scheme }   # makes it take effect now
        }
        'bcd' {
            $out = if ($Existed) { cmd /c "bcdedit /set {current} $($T.name) $($T.value) 2>&1" } else { cmd /c "bcdedit /deletevalue {current} $($T.name) 2>&1" }
            if ($LASTEXITCODE -and ($Existed -or (Read-Target $T).existed)) { throw "Windows refused the boot setting: $out" }
        }
        'task' {
            $i = $T.name.LastIndexOf('\') + 1
            $a = @{ TaskPath = $T.name.Substring(0, $i); TaskName = $T.name.Substring($i) }
            if (-not (Get-ScheduledTask @a -ErrorAction SilentlyContinue)) { return }
            $null = if ($T.value -eq 'off') { Disable-ScheduledTask @a } else { Enable-ScheduledTask @a }
        }
        default { if ($Existed) { Write-Reg $T.path $T.name $T.kind $T.value } else { Remove-Reg $T.path $T.name } }
    }
}

function Get-TargetKey($T) { "$($T.type)|$($T.path)|$($T.scheme)|$($T.setting)|$($T.name)" }

# 'on', 'off' or 'none' (does not apply to this PC)
function Get-TweakState($Tweak) {
    if ($Tweak.powerPlan) { if ((Get-PowerPlan) -eq $Tweak.powerPlan) { return 'on' } else { return 'off' } }
    $targets = @(Get-Targets $Tweak)
    if (-not $targets) { return 'none' }
    foreach ($t in $targets) {
        $now = Read-Target $t
        if (-not $now.existed -or "$($now.value)" -ne "$($t.value)") { return 'off' }
    }
    'on'
}

function Test-Tweak($Tweak) { (Get-TweakState $Tweak) -eq 'on' }

function Restore-Saved($Saved) {
    if ($Saved.powerPlan) { Set-PowerPlan $Saved.powerPlan; return }
    foreach ($s in $Saved.values) {
        # Skip devices that have been unplugged or replaced since.
        if ($s.path -like "$script:EnumRoot\*") {
            $device = $s.path.Substring(0, $s.path.IndexOf('\Device Parameters'))
            $key = (Open-Hive $device).OpenSubKey($device.Substring(5))
            if (-not $key) { continue }
            $key.Close()
        }
        Set-Target $s $s.existed
    }
}

function Enable-Tweak($Tweak) {
    $state = Get-TweakState $Tweak
    if ($state -eq 'on') { return }
    if ($state -eq 'none') { throw 'This tweak does not apply to your PC.' }
    $backup = Get-Backup
    $previous = $backup[$Tweak.id]
    if ($Tweak.powerPlan) {
        $current = [pscustomobject]@{ powerPlan = Get-PowerPlan }
        if (-not $previous) { $backup[$Tweak.id] = $current }
    } else {
        $targets = @(Get-Targets $Tweak)
        $current = [pscustomobject]@{ values = @(foreach ($t in $targets) { Read-Target $t }) }
        foreach ($s in $current.values) {
            if ($s.path -and $s.existed -and 'DWord', 'String', 'ExpandString', 'Binary' -notcontains $s.kind) { throw "Unexpected data in $($s.path)\$($s.name), so nothing was changed." }
        }
        # Keep what was saved first: it is how the PC was before this app. Add only new devices or plans.
        $known = @(if ($previous) { $previous.values })
        $keys = @($known | ForEach-Object { Get-TargetKey $_ })
        $backup[$Tweak.id] = [pscustomobject]@{ values = @($known) + @($current.values | Where-Object { $keys -notcontains (Get-TargetKey $_) }) }
    }
    Save-Backup $backup
    try {
        if ($Tweak.powerPlan) { Set-PowerPlan $Tweak.powerPlan } else { foreach ($t in $targets) { Set-Target $t } }
        if (-not (Test-Tweak $Tweak)) { throw 'Windows did not keep the change.' }
    } catch {
        $problem = $_
        Restore-Saved $current
        if ($previous) { $backup[$Tweak.id] = $previous } else { $backup.Remove($Tweak.id) }
        Save-Backup $backup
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

# Deletes files older than the given days and returns the bytes freed. Never follows links to other
# folders, and skips anything in use.
function Clear-Folder($Path, $Days) {
    $freed = 0
    $dir = New-Object IO.DirectoryInfo $Path
    if (-not $dir.Exists -or $dir.Attributes -band [IO.FileAttributes]::ReparsePoint) { return $freed }
    $items = try { $dir.GetFileSystemInfos() } catch { @() }
    foreach ($i in $items) {
        if ($i.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        if ($i -is [IO.DirectoryInfo]) {
            $freed += Clear-Folder $i.FullName $Days
            try { if ($i.LastWriteTime -lt (Get-Date).AddDays(-$Days)) { $i.Delete() } } catch { }   # only succeeds when empty
        } elseif ($i.LastWriteTime -lt (Get-Date).AddDays(-$Days)) {
            $size = $i.Length
            try { $i.Delete(); $freed += $size } catch { }
        }
    }
    $freed
}

function Clear-Junk {
    $freed = 0
    foreach ($p in $env:TEMP, "$env:SystemRoot\Temp", "$env:SystemRoot\Minidump", "$env:LOCALAPPDATA\CrashDumps") { $freed += Clear-Folder $p 2 }
    if (Get-Command Delete-DeliveryOptimizationCache -ErrorAction SilentlyContinue) { try { $null = Delete-DeliveryOptimizationCache -Force } catch { } }
    $freed
}

function Clear-ShaderCache {
    $freed = 0
    foreach ($p in 'D3DSCache', 'NVIDIA\DXCache', 'NVIDIA\GLCache', 'AMD\DxCache', 'AMD\DxcCache', 'AMD\VkCache', 'AMD\GLCache') { $freed += Clear-Folder (Join-Path $env:LOCALAPPDATA $p) 0 }
    $freed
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
    'Microsoft.Copilot' = 'Copilot'; 'Microsoft.OutlookForWindows' = 'New Outlook'; 'Microsoft.YourPhone' = 'Phone Link'
    'MicrosoftWindows.Client.WebExperience' = 'Widgets'; 'Microsoft.Windows.DevHome' = 'Dev Home'; 'Microsoft.BingSearch' = 'Bing search'
    'Microsoft.PowerAutomateDesktop' = 'Power Automate'; 'Microsoft.Getstarted' = 'Tips'; 'MicrosoftCorporationII.QuickAssist' = 'Quick Assist'
    'MicrosoftCorporationII.MicrosoftFamily' = 'Family Safety'; 'Microsoft.MixedReality.Portal' = 'Mixed Reality Portal'; 'Microsoft.SkypeApp' = 'Skype'
    'Microsoft.XboxGamingOverlay' = 'Xbox Game Bar (keep it on a 7950X3D or similar Ryzen)'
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
