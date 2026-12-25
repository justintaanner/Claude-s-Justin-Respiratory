# Looks for real problems: wrong speeds, throttling, failing hardware, crashes.
$script:Native = @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices;
namespace PCT {
 [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] public struct DEVMODE {
  [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string dmDeviceName; public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
  public int dmFields, dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput; public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
  [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string dmFormName; public short dmLogPixels;
  public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency, dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight; }
 [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] public struct DISPLAY_DEVICE { public int cb;
  [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string DeviceName; [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string DeviceString; public int StateFlags;
  [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string DeviceID; [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string DeviceKey; }
 public class Screen { public string Name, Gpu; public int Width, Height, Hz, MaxHz; }
 public static class Native {
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern bool EnumDisplayDevices(string d, uint i, ref DISPLAY_DEVICE dd, uint f);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern bool EnumDisplaySettings(string d, int m, ref DEVMODE dm);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int ChangeDisplaySettingsEx(string d, ref DEVMODE dm, IntPtr h, uint f, IntPtr p);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  static DEVMODE New() { DEVMODE d = new DEVMODE(); d.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE)); return d; }
  public static uint ActivePid() { uint p; GetWindowThreadProcessId(GetForegroundWindow(), out p); return p; }
  public static List<Screen> Screens() {
   List<Screen> r = new List<Screen>();
   for (uint i = 0; ; i++) {
    DISPLAY_DEVICE a = new DISPLAY_DEVICE(); a.cb = Marshal.SizeOf(typeof(DISPLAY_DEVICE));
    if (!EnumDisplayDevices(null, i, ref a, 0)) break;
    if ((a.StateFlags & 1) == 0) continue;
    DEVMODE now = New(); if (!EnumDisplaySettings(a.DeviceName, -1, ref now)) continue;
    Screen s = new Screen(); s.Name = a.DeviceName; s.Gpu = a.DeviceString; s.Width = now.dmPelsWidth; s.Height = now.dmPelsHeight; s.Hz = now.dmDisplayFrequency; s.MaxHz = s.Hz;
    DEVMODE m = New();
    for (int k = 0; EnumDisplaySettings(a.DeviceName, k, ref m); k++)
     if (m.dmPelsWidth == now.dmPelsWidth && m.dmPelsHeight == now.dmPelsHeight && m.dmBitsPerPel == now.dmBitsPerPel && (m.dmDisplayFlags & 2) == 0 && m.dmDisplayFrequency > s.MaxHz) s.MaxHz = m.dmDisplayFrequency;
    r.Add(s);
   }
   return r;
  }
  // save=false lasts until sign-out or the next change
  public static int SetHz(string name, int hz, bool save) {
   DEVMODE d = New(); if (!EnumDisplaySettings(name, -1, ref d)) return -1;
   d.dmDisplayFrequency = hz; d.dmFields = 0x400000 | 0x80000 | 0x100000;
   int t = ChangeDisplaySettingsEx(name, ref d, IntPtr.Zero, 2, IntPtr.Zero); if (t != 0) return t;
   return ChangeDisplaySettingsEx(name, ref d, IntPtr.Zero, save ? 1u : 0u, IntPtr.Zero);
  }
 }
}
'@
if (-not ('PCT.Native' -as [type])) { Add-Type -TypeDefinition $script:Native }

function New-Finding($Level, $Impact, $Title, $Text, $Action, $ActionText, $Data) {
    [pscustomobject]@{ level = $Level; impact = $Impact; title = $Title; text = $Text; action = $Action; actionText = $ActionText; data = $Data }
}

# Works out the speed a memory stick was sold at from its part number. Returns 0 if unknown.
function Get-RatedRam($Part, $DdrType) {
    $p = "$Part".Trim().ToUpper(); $speed = 0
    if ($p -match '^KF[345](\d\d)[CSR]') { $speed = 100 * [int]$Matches[1] }              # Kingston Fury: KF560C36
    elseif ($p -match '^(BL|CP)\d+G(\d\d)C') { $speed = 100 * [int]$Matches[2] }          # Crucial Ballistix / Pro: CP16G60C36
    elseif ($p -match '(?<!\d)([2-9]\d(00|33|66))(?!\d)') { $speed = [int]$Matches[1] }   # CMK32GX5M2B6000C36, F5-6000J3038
    switch ($speed) { 2600 { $speed = 2666 } 2900 { $speed = 2933 } }
    $range = switch ($DdrType) { 26 { 2133, 5333 } 34 { 4800, 9200 } default { 0, 0 } }
    if ($speed -ge $range[0] -and $speed -le $range[1]) { $speed } else { 0 }
}

# Stays just under the refresh rate so G-Sync/FreeSync keeps working and frames do not queue.
function Get-VrrCap($Hz) { [int][math]::Floor($Hz - $Hz * $Hz / 3600) }

function Invoke-NvidiaSmi($Fields) {
    $exe = "$env:SystemRoot\System32\nvidia-smi.exe"
    if (-not (Test-Path $exe)) { return }
    $line = cmd /c "`"$exe`" --query-gpu=$($Fields -join ',') --format=csv,noheader,nounits 2>nul" | Select-Object -First 1
    if ($LASTEXITCODE -or -not $line) { return }
    $v = $line.Split(',') | ForEach-Object { $_.Trim() }
    if ($v.Count -ne $Fields.Count) { return }
    $r = @{}; for ($i = 0; $i -lt $Fields.Count; $i++) { $r[$Fields[$i]] = $v[$i] }
    $r
}

function Get-EventCount($Provider, $Ids, $Days = 14) {
    $f = @{ LogName = 'System'; ProviderName = $Provider; StartTime = (Get-Date).AddDays(-$Days) }
    if ($Ids) { $f.Id = $Ids }
    @(Get-WinEvent -FilterHashtable $f -MaxEvents 200 -ErrorAction SilentlyContinue).Count
}

function Get-CpuTimes { $r = @{}; foreach ($p in Get-Process) { try { if ($p.Id -gt 4) { $r["$($p.Id)|$($p.ProcessName)"] = $p.TotalProcessorTime.TotalSeconds } } catch { } }; $r }

# Programs that used CPU between two readings, as a share of the whole CPU.
function Compare-CpuTimes($Before, $After, $Seconds, $SkipIds) {
    $sum = @{}
    foreach ($k in $After.Keys) {
        $id, $name = $k.Split('|')
        if (-not $Before.ContainsKey($k) -or $SkipIds -contains [int]$id) { continue }
        $sum[$name] += $After[$k] - $Before[$k]
    }
    foreach ($n in $sum.Keys) { [pscustomobject]@{ name = $n; percent = [math]::Round(100 * $sum[$n] / $Seconds / [Environment]::ProcessorCount, 1) } }
}

function Find-Memory {
    $ram = @(Get-CimInstance Win32_PhysicalMemory)
    if (-not $ram) { return }
    $now = [int]($ram | Measure-Object ConfiguredClockSpeed -Minimum).Minimum
    $rated = @($ram | ForEach-Object { [math]::Max((Get-RatedRam $_.PartNumber $_.SMBIOSMemoryType), [int]$_.Speed) }) | Sort-Object | Select-Object -First 1
    $gb = [math]::Round(($ram | Measure-Object Capacity -Sum).Sum / 1GB)
    if ($now -and $rated -gt $now * 1.03) {
        New-Finding 'fix' 95 "Your RAM runs at $now, not $rated MT/s" "This is often the biggest free gain in CPU-limited games. Restart into the BIOS (usually Del or F2), turn on XMP, EXPO or DOCP profile 1, then save. If the PC becomes unstable, choose one speed step lower. With four sticks, the full speed may not be reachable."
    } elseif ($now) { New-Finding 'good' 0 'RAM speed' "$gb GB at $now MT/s. Compare that with the speed on the box, because some sticks do not report it." }
    if ($ram.Count -eq 1 -and $gb -ge 4) { New-Finding 'fix' 85 'Only one stick of RAM' 'This probably means half the memory bandwidth, which hurts 1% lows. Add a matching stick, or buy a matched pair, and use the slots your motherboard manual says (usually 2nd and 4th from the CPU).' }
    if ($gb -lt 15) { New-Finding 'check' 60 "$gb GB of RAM is tight for new games" 'If games stutter while memory use is above 90% in Task Manager, move to 16 GB, or ideally 32 GB.' }
    if (@($ram.PartNumber | ForEach-Object { "$_".Trim() } | Select-Object -Unique).Count -gt 1) { New-Finding 'check' 40 'Mixed RAM kits' 'Different sticks run at the settings of the slowest and can be unstable with XMP or EXPO on.' }
}

function Find-Display($IsLaptop) {
    $screens = @([PCT.Native]::Screens())
    $gpus = @((Get-CimInstance Win32_VideoController).Name)
    $dedicated = $gpus | Where-Object { $_ -match 'GeForce|RTX|GTX|Radeon (RX|Pro|VII)|Arc' -and $_ -notmatch 'Arc.*Graphics$' } | Select-Object -First 1
    foreach ($s in $screens) {
        if ($s.MaxHz -gt $s.Hz + 1) {
            New-Finding 'fix' 100 "Monitor runs at $($s.Hz) Hz but can do $($s.MaxHz) Hz" "At $($s.Width) x $($s.Height). A higher refresh rate is the most visible upgrade there is. If the picture fails, it goes back by itself after 15 seconds." 'hz' "Set $($s.MaxHz) Hz" $s
        } else { New-Finding 'good' 0 'Refresh rate' "$($s.Width) x $($s.Height) at $($s.Hz) Hz, the most Windows offers at this resolution. If the monitor is sold as faster, check the cable and the monitor's own menu." }
        if ($dedicated -and -not $IsLaptop -and $s.Gpu -match 'Intel.*(UHD|HD|Iris)|Radeon(\(TM\))? Graphics$') {
            New-Finding 'fix' 99 'Monitor is plugged into the motherboard' "It is connected to $($s.Gpu), not your $dedicated. Move the cable to the ports on the graphics card."
        }
    }
    $hz = ($screens | Measure-Object Hz -Maximum).Maximum
    if ($hz -ge 100) { New-Finding 'check' 50 'Lowest input lag setup' "Turn on Reflex or Anti-Lag in every game that has it. With G-Sync or FreeSync, cap at $(Get-VrrCap $hz) FPS for your $hz Hz screen (Reflex with V-Sync on in the driver does this by itself). Without them, turn V-Sync off and cap where the GPU stays under about 95%." }
}

function Find-Graphics {
    foreach ($g in Get-CimInstance Win32_VideoController | Where-Object { $_.DriverDate -and $_.Name -match 'NVIDIA|AMD|Radeon|Intel' }) {
        $age = [int]((Get-Date) - $g.DriverDate).TotalDays
        if ($age -gt 240) { New-Finding 'fix' 65 "Graphics driver is $([math]::Round($age / 30)) months old" "$($g.Name), version $($g.DriverVersion). Install the current one from nvidia.com, amd.com or intel.com. New games often need it." }
    }
    $n = Invoke-NvidiaSmi 'name', 'memory.total', 'pcie.link.width.current', 'pcie.link.width.max', 'power.limit', 'power.max_limit'
    if ($n) {
        $w = 0; $max = 0
        if ([int]::TryParse($n['pcie.link.width.current'], [ref]$w) -and [int]::TryParse($n['pcie.link.width.max'], [ref]$max) -and $w -lt $max) {
            $level = if ($w -le 4) { 'fix' } else { 'check' }
            New-Finding $level 80 "Graphics card uses $w of $max PCIe lanes" 'It may be in the wrong slot, not fully seated, or sharing lanes with an M.2 drive. Use the top slot. Going from 16 to 8 usually costs little, but 4 or fewer hurts.'
        }
        $q = cmd /c "`"$env:SystemRoot\System32\nvidia-smi.exe`" -q -d MEMORY 2>nul" | Out-String
        if ($q -match '(?s)BAR1 Memory Usage.*?Total\s*:\s*(\d+) MiB') {
            if ([int]$Matches[1] -lt 0.9 * [double]$n['memory.total']) { New-Finding 'fix' 70 'Resizable BAR is off' 'It gives several percent in many games on RTX 30 series and newer. In the BIOS, turn on Above 4G Decoding and Resizable BAR, and turn CSM off. If CSM is on now, first check that your system drive is GPT in Disk Management, or Windows will not start.' }
            else { New-Finding 'good' 0 'Resizable BAR' 'On.' }
        }
        New-Finding 'check' 45 'Undervolt the graphics card' 'Usually the same FPS with less heat and noise, and sometimes more FPS if it was hitting its power limit. In MSI Afterburner press Ctrl+F, find the clock your card holds in games, drag that point to about 0.90-0.95 V, flatten everything to its right and apply. Run a demanding game for an hour. If it crashes, add 0.025 V.'
    } elseif ((Get-CimInstance Win32_VideoController).Name -match 'Radeon RX') {
        New-Finding 'check' 45 'Smart Access Memory and undervolting' 'In AMD Software, open Performance > Tuning. Check that Smart Access Memory is on (if not, turn on Above 4G Decoding and Resizable BAR in the BIOS). Then lower the voltage in small steps of 25 mV, testing a demanding game each time.'
    }
}

function Find-Processor {
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $bios = Get-CimInstance Win32_BIOS; $board = Get-CimInstance Win32_BaseBoard
    $where = "$($board.Manufacturer) $($board.Product), BIOS $($bios.SMBIOSBIOSVersion)"
    if ($cpu.Name -match 'i[579]-1[34]\d00K|i[79]-1[34]\d00|i5-1[34]600') {
        if ($bios.ReleaseDate -lt [datetime]'2024-09-25') { New-Finding 'fix' 98 'Update your BIOS: this Intel CPU can be damaged without it' "Intel 13th and 14th gen desktop chips can degrade from too much voltage. Fixed BIOS versions came out from late September 2024, and yours is from $($bios.ReleaseDate.ToString('MMMM yyyy')) ($where). Get the newest from your motherboard maker and use Intel Default Settings." }
        else { New-Finding 'good' 0 'Intel voltage fix' "Your BIOS is recent enough that it should include it ($where)." }
    }
    if ($cpu.Name -match 'Ryzen.*\b[579]\d{3}') {
        $x3d = $cpu.Name -match 'X3D'
        $tip = if ($cpu.Name -match '5[678]00X3D') { 'This chip locks normal overclocking, but some boards still offer Curve Optimizer.' } elseif ($x3d) { 'X3D chips run cooler and hold their boost longer this way.' } else { 'RAM speed matters a lot on this chip too, so sort that first.' }
        New-Finding 'check' 55 'Tune your Ryzen with Curve Optimizer' "In the BIOS under Precision Boost Overdrive, set Curve Optimizer to all cores, negative 10. Test overnight with CoreCycler, then try negative 15 and 20. Go back a step at the first error. $tip"
    }
    $n = Get-EventCount 'Microsoft-Windows-Kernel-Processor-Power' 37
    if ($n) { New-Finding 'fix' 90 'Your CPU is being held back' "Windows logged the firmware limiting CPU speed $n time(s) in 14 days. The usual causes are heat, a power limit in the BIOS, or a weak laptop charger. Check temperatures with HWiNFO, clean the cooler, and renew the thermal paste if it passes 90 C." }
}

function Find-Stability {
    $n = Get-EventCount 'Microsoft-Windows-WHEA-Logger'
    if ($n) { New-Finding 'fix' 97 "Hardware errors logged: $n in 14 days" 'The CPU, RAM or a PCIe device is making mistakes, which causes stutter and crashes. If you overclocked, undervolted or turned on XMP/EXPO, step it back first. Then see Event Viewer > System, source WHEA-Logger, for the part involved.' }
    $n = Get-EventCount 'Display' 4101
    if ($n) { New-Finding 'fix' 88 "Graphics driver crashed $n time(s) in 14 days" 'Remove any GPU overclock or undervolt, then reinstall the driver cleanly. If it carries on, check the power cables to the card.' }
    $n = Get-EventCount 'Microsoft-Windows-Kernel-Power' 41
    if ($n) { New-Finding 'check' 75 "PC shut down unexpectedly $n time(s) in 14 days" 'If you did not hold the power button and had no power cut, suspect the power supply, overheating or unstable RAM.' }
    $n = Get-EventCount 'disk' @(7, 11, 51)
    if ($n) { New-Finding 'fix' 96 "Drive errors logged: $n in 14 days" 'Back up your files now. Then check the cable and the drive with CrystalDiskInfo.' }
    foreach ($d in Get-CimInstance Win32_PnPEntity -Filter 'ConfigManagerErrorCode<>0' | Where-Object { 22, 45 -notcontains $_.ConfigManagerErrorCode }) {
        New-Finding 'check' 35 "Device problem: $(if ($d.Name) { $d.Name } else { $d.PNPDeviceID })" "Windows reports error code $($d.ConfigManagerErrorCode). Install its driver from your PC or motherboard maker."
    }
}

function Find-Storage {
    foreach ($d in Get-PhysicalDisk) { if ("$($d.HealthStatus)" -ne 'Healthy') { New-Finding 'fix' 100 "Drive health warning: $($d.FriendlyName)" 'Back up your files now and plan to replace it.' } }
    $sys = Get-Partition -DriveLetter $env:SystemDrive[0] | Get-Disk
    $type = (Get-PhysicalDisk | Where-Object DeviceId -eq "$($sys.Number)").MediaType
    if ("$type" -eq 'HDD') { New-Finding 'fix' 92 'Windows is on a hard drive' 'Moving Windows and your games to an SSD is the biggest upgrade this PC can get. It cuts loading and streaming stutter.' }
    $disk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"
    $free = [math]::Round(100 * $disk.FreeSpace / $disk.Size)
    if ($free -lt 10) { New-Finding 'fix' 58 "System drive is $free% free" 'SSDs slow down when nearly full, and shader caches need room. Aim for 15% or more. The Cleanup page can help.' }
    else { New-Finding 'good' 0 'System drive' "Healthy, $free% free." }
    if (-not (Get-CimInstance Win32_PageFileUsage)) { New-Finding 'fix' 62 'Page file is off' 'Some games crash or stutter without it, even with plenty of RAM. Set it to automatic in Advanced system settings > Performance > Advanced > Virtual memory.' }
}

function Find-Security {
    $dg = Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard
    if ($dg.SecurityServicesRunning -contains 2) { New-Finding 'check' 48 'Memory Integrity is on' 'It can cost some FPS, mostly when the CPU is the limit. It also blocks some serious malware, and some anti-cheats require it. Benchmark first. If you still want it off, there is an Advanced tweak for it on the Security page.' }
}

function Find-Network {
    foreach ($a in Get-NetAdapter -Physical | Where-Object Status -eq 'Up') {
        if ($a.PhysicalMediaType -match '802.11|Wireless') { New-Finding 'check' 52 'You are on Wi-Fi' 'A cable is the real fix for lag spikes. If you cannot run one, use the 5 or 6 GHz band.' }
        elseif ($a.Speed -gt 0 -and $a.Speed -le 100000000) { New-Finding 'fix' 60 'Network cable is limited to 100 Mbit' "$($a.InterfaceDescription) should reach 1,000 or more. This is nearly always a damaged or old cable, or a slow port." }
    }
    $gw = (Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=TRUE').DefaultIPGateway | Where-Object { $_ -match '^\d+\.' } | Select-Object -First 1
    if ($gw) {
        $ping = New-Object Net.NetworkInformation.Ping
        $t = @(1..20 | ForEach-Object { try { $r = $ping.Send($gw, 500); if ("$($r.Status)" -eq 'Success') { [double]$r.RoundtripTime } } catch { } })
        # A router that never answers is just set to ignore pings.
        if ($t.Count) {
            $worst = ($t | Measure-Object -Maximum).Maximum
            if ($t.Count -lt 20 -or $worst -gt 30) { New-Finding 'fix' 72 'Unstable link to your router' "$(20 - $t.Count) of 20 pings were lost and the slowest took $worst ms. That problem is inside your home, not with your provider: try another cable, port or Wi-Fi band." }
            else { New-Finding 'good' 0 'Link to your router' "No loss, slowest reply $worst ms." }
        }
    }
}

function Find-Background {
    $a = Get-CpuTimes; $clock = [Diagnostics.Stopwatch]::StartNew(); Start-Sleep 5; $b = Get-CpuTimes
    $busy = @(Compare-CpuTimes $a $b $clock.Elapsed.TotalSeconds @($PID) | Where-Object percent -ge 2 | Sort-Object percent -Descending | Select-Object -First 5)
    if ($busy) { New-Finding 'fix' 68 'Programs are using your CPU right now' "$(($busy | ForEach-Object { "$($_.name) $($_.percent)%" }) -join ', '). Close what you do not need, or stop it starting with Windows." 'uri' 'Startup apps' 'ms-settings:startupapps' }
    else { New-Finding 'good' 0 'Background programs' 'Nothing is using much CPU right now.' }
}

function Get-Findings {
    $laptop = (Get-CimInstance Win32_ComputerSystem).PCSystemType -eq 2
    if ($laptop) { New-Finding 'check' 57 'Laptop: plug in and pick performance mode' "Use the charger that came with it, and choose the performance mode in the maker's app. On battery most laptops cut CPU and GPU power hard." }
    foreach ($check in 'Find-Memory', 'Find-Graphics', 'Find-Processor', 'Find-Stability', 'Find-Storage', 'Find-Security', 'Find-Network', 'Find-Background') {
        try { & $check } catch { New-Finding 'error' 0 "Could not finish: $($check.Substring(5))" "$_" }
    }
    try { Find-Display $laptop } catch { New-Finding 'error' 0 'Could not finish: Display' "$_" }
}
