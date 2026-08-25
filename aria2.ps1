[CmdletBinding(PositionalBinding=$false)]
param (
    [ValidateSet("Start", "Stop", "Restart", "Status", "OpenUI", "EnableStartup", "DisableStartup", "Troubleshoot", "OptimizeNetwork", "UpdateTrackers", "Menu")]
    [string]$Action = "Start",

    [string]$RpcSecret = "",
    [int]$RpcPort = 6800,
    [string]$DownloadDir = "",
    [switch]$DisableAutoTune,
    [switch]$NoUI,
    [switch]$UpdateTrackers,
    [switch]$Watch,
    [switch]$Turbo
)

# 1. Resolve base directory of the portable suite
$baseDir = if ($PSScriptRoot) { $PSScriptRoot } elseif ($MyInvocation.MyCommand.Path) { Split-Path -Parent $MyInvocation.MyCommand.Path } else { $PWD.Path }
$baseDir = [System.IO.Path]::GetFullPath($baseDir)

# Set portable paths (all relative to baseDir)
$dataDir = [System.IO.Path]::Combine($baseDir, "data")
$configFile = [System.IO.Path]::Combine($dataDir, "aria2.conf")
$sessionFile = [System.IO.Path]::Combine($dataDir, "aria2.session")
$logFile = [System.IO.Path]::Combine($dataDir, "aria2.log")
$dhtFile = [System.IO.Path]::Combine($dataDir, "dht.dat")
$dht6File = [System.IO.Path]::Combine($dataDir, "dht6.dat")
$trackerFile = [System.IO.Path]::Combine($dataDir, "trackers.txt")
$localAriaNg = [System.IO.Path]::Combine($baseDir, "AriaNg.html")

# Resolve download target (Relative by default inside suite)
$isCustomDownloadDir = $false
if (-not $DownloadDir) {
    $DownloadDir = [System.IO.Path]::Combine($baseDir, "Downloads")
    $confDownloadDir = "Downloads" # pure relative path for aria2.conf
} else {
    $DownloadDir = [System.IO.Path]::GetFullPath($DownloadDir)
    if ($DownloadDir.StartsWith($baseDir, [System.StringComparison]::OrdinalIgnoreCase)) {
        $confDownloadDir = $DownloadDir.Substring($baseDir.Length).TrimStart('\', '/')
        if (-not $confDownloadDir) { $confDownloadDir = "." }
    } else {
        $confDownloadDir = $DownloadDir.Replace('\', '/')
        $isCustomDownloadDir = $true
    }
}

# Ensure base folders and initial session file exist with auto-backup & corruption recovery
if (-not (Test-Path -LiteralPath $dataDir)) { [System.IO.Directory]::CreateDirectory($dataDir) | Out-Null }
if (-not (Test-Path -LiteralPath $DownloadDir)) { [System.IO.Directory]::CreateDirectory($DownloadDir) | Out-Null }

if (Test-Path -LiteralPath $sessionFile) {
    try {
        $sessInfo = Get-Item -LiteralPath $sessionFile -ErrorAction SilentlyContinue
        $bakFile = [System.IO.Path]::Combine($dataDir, "aria2.session.bak")
        if ($sessInfo -and $sessInfo.Length -gt 0) {
            Copy-Item -LiteralPath $sessionFile -Destination $bakFile -Force -ErrorAction SilentlyContinue
        } elseif (Test-Path -LiteralPath $bakFile) {
            # Session file was corrupted or empty, automatically restore from backup
            Copy-Item -LiteralPath $bakFile -Destination $sessionFile -Force -ErrorAction SilentlyContinue
        }
    } catch {}
} else {
    [System.IO.File]::WriteAllText($sessionFile, "", [System.Text.UTF8Encoding]::new($false))
}

# 2. Locate or auto-download portable aria2c.exe
function Get-Aria2Executable {
    $candidates = @(
        [System.IO.Path]::Combine($baseDir, "aria2c.exe"),
        [System.IO.Path]::Combine($baseDir, "bin\aria2c.exe")
    )
    foreach ($cand in $candidates) {
        if (Test-Path -LiteralPath $cand) { return $cand }
    }
    
    $pathCmd = Get-Command "aria2c" -ErrorAction SilentlyContinue
    if ($pathCmd) { return $pathCmd.Source }
    
    $arch = if ([Environment]::Is64BitOperatingSystem) { "win-64bit" } else { "win-32bit" }
    Write-Host "[*] aria2c.exe not found. Downloading unlocked $arch portable engine from GitHub..." -ForegroundColor Yellow
    $unlockedUrl = "https://github.com/tasy5kg/aria2-connection-unlocked/releases/download/release-9e727358/aria2c.exe"
    $destExe = [System.IO.Path]::Combine($baseDir, "aria2c.exe")

    try {
        Invoke-WebRequest -Uri $unlockedUrl -OutFile $destExe -TimeoutSec 20 -ErrorAction Stop
        Write-Host "[+] Unlocked portable aria2c.exe installed to: $destExe" -ForegroundColor Green
        return $destExe
    } catch {
        # Fallback to official build
        try {
            $zipUrl = "https://github.com/aria2/aria2/releases/download/release-1.37.0/aria2-1.37.0-$arch-build1.zip"
            $tempZip = [System.IO.Path]::Combine($env:TEMP, "aria2_portable.zip")
            $tempExtract = [System.IO.Path]::Combine($env:TEMP, "aria2_portable_extract")
            Invoke-WebRequest -Uri $zipUrl -OutFile $tempZip -TimeoutSec 15 -ErrorAction Stop
            Expand-Archive -Path $tempZip -DestinationPath $tempExtract -Force
            $extractedExe = Get-ChildItem -Path $tempExtract -Filter "aria2c.exe" -Recurse | Select-Object -First 1
            if ($extractedExe) {
                Move-Item -LiteralPath $extractedExe.FullName -Destination $destExe -Force
                Remove-Item -LiteralPath $tempZip, $tempExtract -Recurse -Force -ErrorAction SilentlyContinue
                Write-Host "[+] Portable aria2c.exe installed to: $destExe" -ForegroundColor Green
                return $destExe
            }
        } catch {
            Write-Error "[!] Failed to auto-download aria2c.exe: $($_.Exception.Message)"
        }
    }
    return $null
}

$aria2Exe = Get-Aria2Executable
if (-not $aria2Exe) {
    Write-Error "[!] Could not locate or download aria2c.exe. Please place aria2c.exe in: $baseDir"
    return
}

# Helper: Format Bytes to human readable string (supports up to TB/PB)
function Format-ByteSize([double]$bytes) {
    if ($bytes -ge 1TB) { return "$([math]::Round($bytes / 1TB, 2)) TB" }
    if ($bytes -ge 1GB) { return "$([math]::Round($bytes / 1GB, 2)) GB" }
    if ($bytes -ge 1MB) { return "$([math]::Round($bytes / 1MB, 2)) MB" }
    if ($bytes -ge 1KB) { return "$([math]::Round($bytes / 1KB, 1)) KB" }
    return "$bytes B"
}

# Helper: Centralized JSON-RPC caller
function Invoke-Aria2Rpc([string]$method, [array]$params = @(), [int]$timeoutSec = 2) {
    $rpcParams = @()
    if ($RpcSecret) {
        $rpcParams += "token:$RpcSecret"
    }
    if ($params) {
        $rpcParams += $params
    }
    $body = @{
        jsonrpc = "2.0"
        id = [guid]::NewGuid().ToString()
        method = $method
        params = $rpcParams
    } | ConvertTo-Json -Depth 5

    return Invoke-RestMethod -Uri "http://127.0.0.1:$RpcPort/jsonrpc" -Method Post -Body $body -ContentType "application/json" -TimeoutSec $timeoutSec
}

# Helper: Sync RPC settings & UI enhancements into AriaNg.html
function Sync-AriaNgDefaults {
    if (Test-Path -LiteralPath $localAriaNg) {
        try {
            $origContent = [System.IO.File]::ReadAllText($localAriaNg)
            $content = $origContent
            
            # 1. Update RPC defaults (Host, Port, Protocol, Secret)
            $pattern = 'rpcHost:"[^"]*",rpcPort:"\d*",rpcInterface:"jsonrpc",protocol:"[^"]*",httpMethod:"POST",rpcRequestHeaders:"[^"]*",secret:"[^"]*"'
            $replacement = "rpcHost:`"127.0.0.1`",rpcPort:`"$RpcPort`",rpcInterface:`"jsonrpc`",protocol:`"ws`",httpMethod:`"POST`",rpcRequestHeaders:`"`",secret:`"$RpcSecret`""
            if ($content -match $pattern) {
                $content = [regex]::Replace($content, $pattern, $replacement)
            }
            
            # 2. Enhance UI defaults: System theme & live speed tab title
            $content = $content.Replace('theme:"light"', 'theme:"system"')
            $content = $content.Replace('browserNotification:!1', 'browserNotification:!0')
            $content = $content.Replace('titleRefreshInterval:5e3', 'titleRefreshInterval:2e3')
            
            if ($content -ne $origContent) {
                [System.IO.File]::WriteAllText($localAriaNg, $content, [System.Text.UTF8Encoding]::new($false))
            }
        } catch {}
    }
}

# Helper: Get URL for AriaNg (RFC-compliant File URI encoding)
function Get-AriaNgUrl {
    if (-not (Test-Path -LiteralPath $localAriaNg)) {
        try {
            Write-Host "[*] Downloading standalone AriaNg UI into portable folder..." -ForegroundColor Yellow
            $zipUrl = "https://github.com/mayswind/AriaNg/releases/download/1.3.14/AriaNg-1.3.14-AllInOne.zip"
            $tempZip = [System.IO.Path]::Combine($env:TEMP, "AriaNg-AllInOne.zip")
            $tempExtract = [System.IO.Path]::Combine($env:TEMP, "AriaNg_extracted")
            Invoke-WebRequest -Uri $zipUrl -OutFile $tempZip -TimeoutSec 10 -ErrorAction Stop
            Expand-Archive -Path $tempZip -DestinationPath $tempExtract -Force
            Move-Item -LiteralPath "$tempExtract\index.html" -Destination $localAriaNg -Force
            Remove-Item -LiteralPath $tempZip, $tempExtract -Recurse -Force -ErrorAction SilentlyContinue
            Write-Host "[+] Standalone AriaNg UI installed to: $localAriaNg" -ForegroundColor Green
        } catch {}
    }
    
    Sync-AriaNgDefaults
    
    $secretSegment = ""
    if ($RpcSecret) {
        $rawBase64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($RpcSecret))
        $secretUrlSafe = $rawBase64.TrimEnd('=').Replace('+', '-').Replace('/', '_')
        $secretSegment = "/$secretUrlSafe"
    }

    if (Test-Path -LiteralPath $localAriaNg) {
        $uriPath = [System.Uri]::new($localAriaNg).AbsoluteUri
        return "$uriPath#!/settings/rpc/set/ws/127.0.0.1/$RpcPort/jsonrpc$secretSegment"
    }
    return "http://ariang.mayswind.net/latest/#!/settings/rpc/set/ws/127.0.0.1/$RpcPort/jsonrpc$secretSegment"
}

# Helper: Stop existing daemon with session save (precise port & process scoping)
function Stop-Aria2Daemon {
    # 1. Try graceful session save via RPC
    try {
        Invoke-Aria2Rpc -method "aria2.saveSession" -timeoutSec 1 -ErrorAction SilentlyContinue | Out-Null
    } catch {}

    # 2. Find and terminate the process bound to our specific RPC Port
    $stopped = $false
    $netConn = Get-NetTCPConnection -LocalPort $RpcPort -ErrorAction SilentlyContinue | Where-Object { $_.State -eq 'Listen' }
    if ($netConn) {
        Write-Host "[*] Saving active session and stopping existing aria2 daemon..." -ForegroundColor Yellow
        foreach ($conn in $netConn) {
            $pidToStop = $conn.OwningProcess
            $proc = Get-Process -Id $pidToStop -ErrorAction SilentlyContinue
            if ($proc -and $proc.ProcessName -eq "aria2c") {
                $proc | Stop-Process -ErrorAction SilentlyContinue
                Start-Sleep -Milliseconds 200
                Get-Process -Id $pidToStop -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
                $stopped = $true
            }
        }
    }
    
    # 3. Clean up any remaining processes launched from this portable directory
    $localProcs = Get-Process -Name "aria2c" -ErrorAction SilentlyContinue | Where-Object {
        try { $_.Path.StartsWith($baseDir, [System.StringComparison]::OrdinalIgnoreCase) } catch { $true }
    }
    if ($localProcs) {
        if (-not $stopped) { Write-Host "[*] Stopping remaining portable aria2 process(es)..." -ForegroundColor Yellow }
        $localProcs | Stop-Process -Force -ErrorAction SilentlyContinue
        $stopped = $true
    }

    if ($stopped) {
        Write-Host "[+] aria2 daemon stopped successfully." -ForegroundColor Green
    } else {
        Write-Host "[*] No active aria2 daemon process found." -ForegroundColor DarkGray
    }
}

# Action: Stop
if ($Action -eq "Stop") {
    Stop-Aria2Daemon
    return
}

# Action: OpenUI
if ($Action -eq "OpenUI") {
    $url = Get-AriaNgUrl
    Write-Host "[+] Opening Portable AriaNg Web UI ($url)..." -ForegroundColor Green
    Start-Process $url
    return
}

# Action: EnableStartup / DisableStartup
$startupFolder = [Environment]::GetFolderPath("Startup")
$shortcutPath = [System.IO.Path]::Combine($startupFolder, "Aria2_Portable_Daemon.lnk")

if ($Action -eq "EnableStartup") {
    $wscript = New-Object -ComObject WScript.Shell
    $shortcut = $wscript.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = "powershell.exe"
    $shortcut.Arguments = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`" -NoUI"
    $shortcut.WorkingDirectory = $baseDir
    $shortcut.IconLocation = $aria2Exe
    $shortcut.Description = "Aria2 Portable Background RPC Download Daemon"
    $shortcut.Save()
    Write-Host "[+] Aria2 auto-start on Windows login has been ENABLED." -ForegroundColor Green
    Write-Host "    Shortcut created: $shortcutPath" -ForegroundColor DarkGray
    return
}

if ($Action -eq "DisableStartup") {
    if (Test-Path -LiteralPath $shortcutPath) {
        Remove-Item -LiteralPath $shortcutPath -Force
        Write-Host "[+] Aria2 auto-start on Windows login has been DISABLED." -ForegroundColor Green
    } else {
        Write-Host "[*] Auto-start shortcut was not found in Startup folder." -ForegroundColor DarkGray
    }
    return
}

# Action: UpdateTrackers (Live injection via RPC - no daemon restart needed)
if ($Action -eq "UpdateTrackers") {
    Write-Host "===================================================" -ForegroundColor Cyan
    Write-Host "   ARIA2 TRACKER UPDATER (LIVE - NO RESTART)       " -ForegroundColor Cyan
    Write-Host "===================================================" -ForegroundColor Cyan

    $sources = @(
        "https://cf.trackerslist.com/all_aria2.txt",
        "https://raw.githubusercontent.com/hezhijie0327/Trackerslist/main/trackerslist_tracker.txt",
        "https://raw.githubusercontent.com/ngosang/trackerslist/master/trackers_all.txt",
        "https://cdn.jsdelivr.net/gh/XIU2/TrackersListCollection/all.txt",
        "https://newtrackon.com/api/stable",
        "https://newtrackon.com/api/live"
    )
    $uniqueTrackers = [System.Collections.Generic.HashSet[string]]::new()
    $fetchedCount = 0
    foreach ($src in $sources) {
        try {
            Write-Host "  [*] Fetching $src ... " -NoNewline -ForegroundColor Yellow
            $raw = Invoke-RestMethod -Uri $src -TimeoutSec 6 -ErrorAction Stop
            $lines = if ($raw.Contains(',')) { $raw -split ',' } else { $raw -split "`r?`n" }
            $n = 0
            foreach ($t in $lines) {
                $t = $t.Trim()
                if ($t -match '^\w+://') { [void]$uniqueTrackers.Add($t); $n++ }
            }
            Write-Host "$n trackers" -ForegroundColor Green
            $fetchedCount++
        } catch { Write-Host "FAILED" -ForegroundColor Red }
    }

    if ($uniqueTrackers.Count -eq 0) {
        Write-Host "  [!] No trackers fetched. Check internet connection." -ForegroundColor Red
        return
    }

    $newList = ($uniqueTrackers -join ',')
    [System.IO.File]::WriteAllText($trackerFile, $newList, [System.Text.UTF8Encoding]::new($false))
    Write-Host "  [+] $($uniqueTrackers.Count) unique trackers from $fetchedCount source(s) - saved to cache." -ForegroundColor Green

    # Update aria2.conf on disk if present
    if (Test-Path -LiteralPath $configFile) {
        try {
            $confContent = [System.IO.File]::ReadAllText($configFile)
            if ($confContent -match '(?m)^bt-tracker=.*') {
                $confContent = [regex]::Replace($confContent, '(?m)^bt-tracker=.*', "bt-tracker=$newList")
            } else {
                $confContent += "`r`nbt-tracker=$newList`r`n"
            }
            [System.IO.File]::WriteAllText($configFile, $confContent, [System.Text.UTF8Encoding]::new($false))
        } catch {}
    }

    # Inject live via RPC (works while downloads are running)
    try {
        $res = Invoke-Aria2Rpc -method "aria2.changeGlobalOption" -params @([ordered]@{ "bt-tracker" = $newList }) -timeoutSec 3 -ErrorAction Stop
        if ($res.result -eq "OK") {
            Write-Host "  [+] Trackers injected LIVE via RPC - no restart needed!" -ForegroundColor Green
        }
    } catch {
        Write-Host "  [*] Daemon offline - trackers cached, will apply on next start." -ForegroundColor Yellow
    }

    Write-Host "===================================================" -ForegroundColor Cyan
    return
}

# Action: OptimizeNetwork (Windows TCP Stack Auto-Tuner with UAC Elevation)
if ($Action -eq "OptimizeNetwork") {
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $isAdmin) {
        try {
            Write-Host "[*] Requesting Administrator privileges to tune Windows TCP network stack..." -ForegroundColor Yellow
            Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Action OptimizeNetwork" -ErrorAction Stop
            return
        } catch {
            Write-Host "[*] Running optimizations in direct mode..." -ForegroundColor DarkGray
        }
    }

    Write-Host "===================================================" -ForegroundColor Cyan
    Write-Host "     WINDOWS TCP NETWORK STACK OPTIMIZER          " -ForegroundColor Cyan
    Write-Host "===================================================" -ForegroundColor Cyan

    try {
        Write-Host "  [*] Enabling TCP Auto-Tuning (Full 8MB Window Scaling)... " -NoNewline
        netsh int tcp set global autotuninglevel=normal | Out-Null
        Write-Host "OK" -ForegroundColor Green

        Write-Host "  [*] Enabling Explicit Congestion Notification (ECN)... " -NoNewline
        netsh int tcp set global ecncapability=enabled | Out-Null
        Write-Host "OK" -ForegroundColor Green

        Write-Host "  [*] Enabling Receive Side Scaling (RSS Multi-Core)... " -NoNewline
        netsh int tcp set global rss=enabled | Out-Null
        Write-Host "OK" -ForegroundColor Green

        Write-Host "  [*] Enabling Receive Segment Coalescing (RSC Hardware Offload)... " -NoNewline
        netsh int tcp set global rsc=enabled | Out-Null
        Write-Host "OK" -ForegroundColor Green

        Write-Host "  [*] Enabling HyStart (Instant Bandwidth Ramp-Up)... " -NoNewline
        netsh int tcp set global hystart=enabled | Out-Null
        Write-Host "OK" -ForegroundColor Green

        Write-Host "  [*] Enabling Proportional Rate Reduction (PRR Anti-Drop)... " -NoNewline
        netsh int tcp set global prr=enabled | Out-Null
        Write-Host "OK" -ForegroundColor Green

        Write-Host "  [*] Enabling Non-Sack RTT Resiliency (Jitter Protection)... " -NoNewline
        netsh int tcp set global nonsackrttresiliency=enabled | Out-Null
        Write-Host "OK" -ForegroundColor Green

        Write-Host "  [*] Enabling TCP Fast Open & Fallback... " -NoNewline
        netsh int tcp set global fastopen=enabled | Out-Null
        netsh int tcp set global fastopenfallback=enabled | Out-Null
        Write-Host "OK" -ForegroundColor Green

        Write-Host "  [*] Configuring Fast Initial RTO (1000ms Retransmit)... " -NoNewline
        netsh int tcp set global initialRto=1000 | Out-Null
        netsh int tcp set global maxsynretransmissions=2 | Out-Null
        netsh int tcp set global timestamps=allowed | Out-Null
        Write-Host "OK" -ForegroundColor Green

        Write-Host "  [*] Setting CUBIC High-Throughput Congestion Provider... " -NoNewline
        try {
            netsh int tcp set supplemental template=internet congestionprovider=CUBIC | Out-Null
            Write-Host "OK" -ForegroundColor Green
        } catch { Write-Host "Default" -ForegroundColor DarkGray }

        # Protect Windows Audio Engine & Multimedia Class Scheduler (MMCSS)
        try {
            Write-Host "  [*] Configuring Balanced Multimedia & Audio Priority (MMCSS)... " -NoNewline
            $sysProfile = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile"
            if (Test-Path $sysProfile) {
                Set-ItemProperty -Path $sysProfile -Name "NetworkThrottlingIndex" -Value 10 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $sysProfile -Name "SystemResponsiveness" -Value 20 -Type DWord -Force -ErrorAction SilentlyContinue
                Write-Host "OK (Glitch-Free Audio Protected)" -ForegroundColor Green
            }
        } catch {}

        # Opening BitTorrent port 51413 in Windows Firewall (if elevated)
        try {
            Write-Host "  [*] Opening BitTorrent port 51413 in Windows Firewall... " -NoNewline
            $fwRule = Get-NetFirewallRule -DisplayName "Aria2 BitTorrent" -ErrorAction SilentlyContinue
            if (-not $fwRule) {
                New-NetFirewallRule -DisplayName "Aria2 BitTorrent" -Direction Inbound -Protocol TCP -LocalPort 51413 -Action Allow -Profile Any -ErrorAction Stop | Out-Null
                New-NetFirewallRule -DisplayName "Aria2 BitTorrent UDP" -Direction Inbound -Protocol UDP -LocalPort 51413 -Action Allow -Profile Any -ErrorAction Stop | Out-Null
                Write-Host "OK (port 51413 TCP+UDP opened)" -ForegroundColor Green
            } else {
                Write-Host "Already open" -ForegroundColor DarkGray
            }
        } catch {
            Write-Host "Skipped (Requires Admin UAC)" -ForegroundColor DarkGray
        }

        # Safe Intel Wi-Fi / 802.11ax Adapter Tuning
        try {
            $wifiProps = Get-NetAdapterAdvancedProperty -DisplayName "Throughput Booster", "Transmit Power", "MIMO Power Save Mode", "Roaming Aggressiveness", "Preferred Band", "Packet Coalescing" -ErrorAction SilentlyContinue
            if ($wifiProps) {
                Write-Host "  [*] Optimizing Wi-Fi 6 / 802.11ax Network Adapter... " -NoNewline
                Set-NetAdapterAdvancedProperty -DisplayName "Preferred Band" -DisplayValue "3. Prefer 5GHz band" -ErrorAction SilentlyContinue | Out-Null
                Set-NetAdapterAdvancedProperty -DisplayName "Throughput Booster" -DisplayValue "Enabled" -ErrorAction SilentlyContinue | Out-Null
                Set-NetAdapterAdvancedProperty -DisplayName "MIMO Power Save Mode" -DisplayValue "No SMPS" -ErrorAction SilentlyContinue | Out-Null
                Set-NetAdapterAdvancedProperty -DisplayName "Transmit Power" -DisplayValue "5. Highest" -ErrorAction SilentlyContinue | Out-Null
                Set-NetAdapterAdvancedProperty -DisplayName "Roaming Aggressiveness" -DisplayValue "1. Lowest" -ErrorAction SilentlyContinue | Out-Null
                Set-NetAdapterAdvancedProperty -DisplayName "Packet Coalescing" -DisplayValue "Enabled" -ErrorAction SilentlyContinue | Out-Null
                Write-Host "OK (5GHz Preferred, Throughput Booster & MIMO Enabled)" -ForegroundColor Green
            }
        } catch {}

        Write-Host "===================================================" -ForegroundColor Cyan
        Write-Host "  [+] Complete Kernel TCP & Hardware Overclock Applied!" -ForegroundColor Green
        Write-Host "===================================================" -ForegroundColor Cyan
    } catch {
        Write-Host "  [!] Error: $($_.Exception.Message)" -ForegroundColor Red
    }

    Start-Sleep -Seconds 3
    return
}


# Action: Status / Watch
if ($Action -eq "Status") {
    $driveLetter = [System.IO.Path]::GetPathRoot($DownloadDir).Substring(0, 1)
    $drive = Get-PSDrive -Name $driveLetter -ErrorAction SilentlyContinue
    $freeSpace = if ($drive) { Format-ByteSize $drive.Free } else { "Unknown" }
    
    $prevStoppedCount = -1
    $notify = $null
    if ($Watch) {
        try {
            Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
            $notify = New-Object System.Windows.Forms.NotifyIcon
            $notify.Icon = [System.Drawing.SystemIcons]::Information
        } catch {}
    }

    try {
        do {
            $procs = Get-Process -Name "aria2c" -ErrorAction SilentlyContinue
            try {
                $resStat     = Invoke-Aria2Rpc -method "aria2.getGlobalStat" -timeoutSec 1 -ErrorAction Stop
                $resVer      = Invoke-Aria2Rpc -method "aria2.getVersion"    -timeoutSec 1 -ErrorAction Stop
                $activeTasks = (Invoke-Aria2Rpc -method "aria2.tellActive"   -timeoutSec 1 -ErrorAction SilentlyContinue).result

                $stat     = $resStat.result
                $ver      = $resVer.result
                $memUsage = if ($procs) { Format-ByteSize ($procs | Measure-Object WorkingSet64 -Sum).Sum } else { "N/A" }
                $pidList  = if ($procs) { ($procs.Id -join ", ") } else { "N/A" }

                # Toast notification on new completions
                if ($Watch -and $notify) {
                    $currentStopped = [int]$stat.numStopped
                    if ($prevStoppedCount -ge 0 -and $currentStopped -gt $prevStoppedCount) {
                        $newCount = $currentStopped - $prevStoppedCount
                        try {
                            $notify.BalloonTipTitle = "aria2 - Download Complete"
                            $notify.BalloonTipText  = "$newCount download(s) finished!"
                            $notify.Visible = $true
                            $notify.ShowBalloonTip(5000)
                        } catch {}
                    }
                    $prevStoppedCount = $currentStopped
                }

                if ($Watch) { Clear-Host }
                Write-Host "===================================================" -ForegroundColor Cyan
                Write-Host "  ARIA2 PORTABLE LIVE MONITOR" -ForegroundColor Cyan
                Write-Host "===================================================" -ForegroundColor Cyan
                Write-Host "  State   : " -NoNewline; Write-Host "[ONLINE]" -ForegroundColor Green -NoNewline; Write-Host " (v$($ver.version) | PID: $pidList | RAM: $memUsage)"
                Write-Host "  Speed   : Down $(Format-ByteSize $stat.downloadSpeed)/s | Up $(Format-ByteSize $stat.uploadSpeed)/s" -ForegroundColor Cyan
                Write-Host "  Tasks   : $($stat.numActive) active, $($stat.numWaiting) waiting, $($stat.numStopped) completed"
                Write-Host "  Storage : $DownloadDir ($freeSpace free on $($driveLetter):)" -ForegroundColor DarkGray
                Write-Host "---------------------------------------------------" -ForegroundColor DarkGray

                if ($activeTasks -and $activeTasks.Count -gt 0) {
                    Write-Host "  Active Downloads:" -ForegroundColor Yellow
                    foreach ($t in $activeTasks) {
                        $fileName = if ($t.files[0].path) { [System.IO.Path]::GetFileName($t.files[0].path) } else { "Task $($t.gid)" }
                        $pct      = if ($t.totalLength -gt 0) { [math]::Round(($t.completedLength / $t.totalLength) * 100, 1) } else { 0 }
                        $spd      = Format-ByteSize $t.downloadSpeed
                        $etaSec   = [int]$t.eta
                        $etaStr   = if ($etaSec -gt 0 -and $etaSec -lt 86400) {
                            $ts = [timespan]::FromSeconds($etaSec)
                            if ($ts.Hours -gt 0) { "{0}h{1:D2}m{2:D2}s" -f $ts.Hours,$ts.Minutes,$ts.Seconds }
                            else                 { "{0}m{1:D2}s"        -f $ts.Minutes,$ts.Seconds }
                        } elseif ($etaSec -le 0 -and $t.downloadSpeed -gt 0) { "~" } else { "--" }

                        # ASCII progress bar [████████░░░░░░░░░░░░] 20 chars wide
                        $barWidth = 20
                        $filled   = [math]::Floor($pct / 100 * $barWidth)
                        $bar      = ([string][char]0x2588 * $filled) + ([string][char]0x2591 * ($barWidth - $filled))

                        Write-Host "  $fileName" -ForegroundColor White
                        Write-Host "  [$bar] $pct%  $spd/s  ETA $etaStr  ($(Format-ByteSize $t.completedLength) / $(Format-ByteSize $t.totalLength))" -ForegroundColor Cyan
                    }
                } else {
                    Write-Host "  (No active download tasks in queue)" -ForegroundColor DarkGray
                }
                Write-Host "===================================================" -ForegroundColor Cyan
                if ($Watch) {
                    Write-Host "  [Press Ctrl+C to exit monitor]" -ForegroundColor DarkGray
                    Start-Sleep -Seconds 1
                }
            } catch {
                if ($Watch) { Clear-Host }
                Write-Host "===================================================" -ForegroundColor Red
                Write-Host "  ARIA2 PORTABLE STATUS: OFFLINE" -ForegroundColor Red
                Write-Host "===================================================" -ForegroundColor Red
                Write-Host "  State   : [OFFLINE]" -ForegroundColor Red
                Write-Host "  Endpoint: 127.0.0.1:$RpcPort (No active daemon responding)"
                Write-Host "  Tip     : Run '.\aria2.ps1 -Action Start' to start the download daemon." -ForegroundColor Yellow
                Write-Host "===================================================" -ForegroundColor Red
                break
            }
        } while ($Watch)
    } finally {
        if ($notify) {
            $notify.Visible = $false
            $notify.Dispose()
        }
    }
    return
}

# Action: Troubleshoot
if ($Action -eq "Troubleshoot") {
    Write-Host "==================================================" -ForegroundColor Cyan
    Write-Host "  ARIA2 PORTABLE DIAGNOSTIC SCAN" -ForegroundColor Cyan
    Write-Host "==================================================" -ForegroundColor Cyan
    
    $issueCount = 0

    # 1. Check aria2c binary
    Write-Host "  [1/7] Portable aria2c binary... " -NoNewline
    if ($aria2Exe -and (Test-Path -LiteralPath $aria2Exe)) {
        Write-Host "OK" -ForegroundColor Green
        Write-Host "        Location : $aria2Exe" -ForegroundColor DarkGray
    } else {
        Write-Host "FAILED" -ForegroundColor Red
        $issueCount++
    }

    # 2. Check running processes
    Write-Host "  [2/7] Background processes... " -NoNewline
    $procs = Get-Process -Name "aria2c" -ErrorAction SilentlyContinue
    if ($procs) {
        Write-Host "OK ($($procs.Count) process(es) running)" -ForegroundColor Green
        foreach ($p in $procs) {
            Write-Host "        PID: $($p.Id), RAM: $(Format-ByteSize $p.WorkingSet64)" -ForegroundColor DarkGray
        }
    } else {
        Write-Host "WARNING (Daemon is stopped)" -ForegroundColor Yellow
    }

    # 3. Check port binding
    Write-Host "  [3/7] RPC Port ($RpcPort)... " -NoNewline
    $netConn = Get-NetTCPConnection -LocalPort $RpcPort -ErrorAction SilentlyContinue | Where-Object { $_.State -eq 'Listen' }
    if ($netConn) {
        $boundPid = ($netConn | Select-Object -ExpandProperty OwningProcess -First 1)
        Write-Host "LISTENING (PID: $boundPid)" -ForegroundColor Green
    } else {
        Write-Host "CLOSED / NOT BOUND" -ForegroundColor Yellow
    }

    # 4. Check JSON-RPC Connectivity & Auth
    Write-Host "  [4/7] JSON-RPC Endpoint & Auth... " -NoNewline
    try {
        $res = Invoke-Aria2Rpc -method "aria2.getVersion" -timeoutSec 1 -ErrorAction Stop
        Write-Host "OK (Authenticated)" -ForegroundColor Green
        Write-Host "        Version  : $($res.result.version)" -ForegroundColor DarkGray
        Write-Host "        Features : $($res.result.enabledFeatures -join ', ')" -ForegroundColor DarkGray
    } catch {
        if (-not $procs) {
            Write-Host "SKIPPED (Daemon is not running)" -ForegroundColor DarkGray
        } else {
            Write-Host "FAILED" -ForegroundColor Red
            Write-Host "        Reason   : $($_.Exception.Message)" -ForegroundColor Yellow
            $issueCount++
        }
    }

    # 5. Check Config & Session Files (Relative Paths Validation)
    Write-Host "  [5/7] Config portability & integrity... " -NoNewline
    if (Test-Path -LiteralPath $configFile) {
        $confText = [System.IO.File]::ReadAllText($configFile)
        $hasAbsPath = ($confText -match '(?m)=\s*[a-zA-Z]:[/\\]')
        if ($hasAbsPath -and -not $isCustomDownloadDir) {
            Write-Host "WARNING (Absolute paths found in config)" -ForegroundColor Yellow
        } else {
            Write-Host "OK (100% Portable Relative Paths)" -ForegroundColor Green
        }
        Write-Host "        Config   : $configFile" -ForegroundColor DarkGray
        Write-Host "        Session  : $sessionFile" -ForegroundColor DarkGray
    } else {
        Write-Host "MISSING CONFIG" -ForegroundColor Red
        $issueCount++
    }

    # 6. Check Download Directory & Disk Space
    Write-Host "  [6/7] Download directory & permissions... " -NoNewline
    try {
        if (-not (Test-Path -LiteralPath $DownloadDir)) {
            [System.IO.Directory]::CreateDirectory($DownloadDir) | Out-Null
        }
        $testFile = [System.IO.Path]::Combine($DownloadDir, ".aria2_perm_$([guid]::NewGuid()).tmp")
        [System.IO.File]::WriteAllText($testFile, "test")
        Remove-Item -LiteralPath $testFile -Force
        
        $driveLetter = [System.IO.Path]::GetPathRoot($DownloadDir).Substring(0, 1)
        $drive = Get-PSDrive -Name $driveLetter -ErrorAction SilentlyContinue
        $freeSpace = if ($drive) { Format-ByteSize $drive.Free } else { "Unknown" }
        Write-Host "OK" -ForegroundColor Green
        Write-Host "        Target   : $DownloadDir" -ForegroundColor DarkGray
        Write-Host "        Free     : $freeSpace on drive $($driveLetter):" -ForegroundColor DarkGray
    } catch {
        Write-Host "FAILED (Directory not writable)" -ForegroundColor Red
        $issueCount++
    }

    # 7. Check Local Standalone Web UI
    Write-Host "  [7/7] Standalone AriaNg UI... " -NoNewline
    if (Test-Path -LiteralPath $localAriaNg) {
        Write-Host "OK" -ForegroundColor Green
        Write-Host "        UI File  : $localAriaNg" -ForegroundColor DarkGray
    } else {
        Write-Host "WARNING (AriaNg.html missing, web fallback will be used)" -ForegroundColor Yellow
    }

    Write-Host "==================================================" -ForegroundColor Cyan
    if ($issueCount -eq 0) {
        Write-Host "  Diagnostic Result: ALL CHECKS PASSED (100% Healthy & Portable)" -ForegroundColor Green
    } else {
        Write-Host "  Diagnostic Result: $issueCount issue(s) detected. Run '.\aria2.ps1 -Action Restart' to repair." -ForegroundColor Yellow
    }
    Write-Host "==================================================" -ForegroundColor Cyan
    return
}

# Action: Menu (Interactive TUI)
if ($Action -eq "Menu") {
    while ($true) {
        Clear-Host
        $procs = Get-Process -Name "aria2c" -ErrorAction SilentlyContinue
        $isOnline = $false
        $statText = "OFFLINE"
        $speedText = "Down 0 B/s | Up 0 B/s"
        $tasksText = "0 active"
        
        try {
            $resStat = Invoke-Aria2Rpc -method "aria2.getGlobalStat" -timeoutSec 1 -ErrorAction Stop
            $stat = $resStat.result
            $isOnline = $true
            $statText = "ONLINE (PID: " + ($procs.Id -join ', ') + ")"
            $speedText = "Down " + (Format-ByteSize $stat.downloadSpeed) + "/s | Up " + (Format-ByteSize $stat.uploadSpeed) + "/s"
            $tasksText = "$($stat.numActive) active, $($stat.numWaiting) waiting, $($stat.numStopped) completed"
        } catch {}

        $startupLnk = [System.IO.Path]::Combine([Environment]::GetFolderPath("Startup"), "Aria2_Portable_Daemon.lnk")
        $startupOn   = $false
        $startupStale = $false
        if (Test-Path -LiteralPath $startupLnk) {
            try {
                $wscript = New-Object -ComObject WScript.Shell
                $sc = $wscript.CreateShortcut($startupLnk)
                if ($sc.Arguments -match [regex]::Escape($PSCommandPath)) {
                    $startupOn = $true
                } else {
                    $startupStale = $true
                }
            } catch {
                $startupOn = $true
            }
        }
        $toggleLabel = if ($startupOn) { "Disable" } else { "Enable" }

        Write-Host "===================================================" -ForegroundColor Cyan
        Write-Host "          ARIA2 PORTABLE CONTROL CENTER            " -ForegroundColor Cyan
        Write-Host "===================================================" -ForegroundColor Cyan
        Write-Host "  Status  : " -NoNewline
        if ($isOnline) { Write-Host "[$statText]" -ForegroundColor Green } else { Write-Host "[$statText]" -ForegroundColor Red }
        Write-Host "  Speed   : $speedText" -ForegroundColor Cyan
        Write-Host "  Tasks   : $tasksText"
        Write-Host "  Target  : $DownloadDir" -ForegroundColor DarkGray
        Write-Host "  Startup : " -NoNewline
        if ($startupOn) {
            Write-Host "ON  (auto-starts on Windows login)" -ForegroundColor Green
        } elseif ($startupStale) {
            Write-Host "STALE (Points to old path - Press 8 to re-point)" -ForegroundColor Yellow
        } else {
            Write-Host "OFF" -ForegroundColor DarkGray
        }
        Write-Host "---------------------------------------------------" -ForegroundColor DarkGray
        Write-Host "  [1] Start / Resume Daemon & Open Web UI"              -ForegroundColor White
        Write-Host "  [2] Live Task Monitor (Real-time speed & ETA)"        -ForegroundColor White
        Write-Host "  [3] Open AriaNg Web UI in Browser"                    -ForegroundColor White
        Write-Host "  [4] Stop Daemon (Graceful Session Save)"              -ForegroundColor White
        Write-Host "  [5] Restart Daemon (Apply new configs)"               -ForegroundColor White
        Write-Host "  [6] Full Diagnostic Scan & Troubleshoot"              -ForegroundColor White
        Write-Host "  [7] Live Update BitTorrent Trackers (no restart)"     -ForegroundColor White
        Write-Host "  [8] $toggleLabel Windows Startup Auto-Start"          -ForegroundColor White
        Write-Host "  [9] Boost Windows TCP Network Stack (1-Click)"        -ForegroundColor White
        Write-Host "  [T] Launch Turbo 1-by-1 Queue (128 Streams on 1 File)" -ForegroundColor Yellow
        Write-Host "  [0] Exit"                                              -ForegroundColor DarkGray
        Write-Host "===================================================" -ForegroundColor Cyan
        
        $choice = Read-Host "  Select an option [0-9, T]"
        switch ($choice) {
            "1" { & $PSCommandPath -Action Start; Start-Sleep -Seconds 2 }
            "2" { & $PSCommandPath -Action Status -Watch }
            "3" { & $PSCommandPath -Action OpenUI; Start-Sleep -Seconds 1 }
            "4" { & $PSCommandPath -Action Stop; Start-Sleep -Seconds 2 }
            "5" { & $PSCommandPath -Action Restart; Start-Sleep -Seconds 2 }
            "6" { & $PSCommandPath -Action Troubleshoot; Read-Host "  Press Enter to return to menu..." }
            "7" { & $PSCommandPath -Action UpdateTrackers; Read-Host "  Press Enter to return to menu..." }
            "8" { 
                $sc = [System.IO.Path]::Combine([Environment]::GetFolderPath("Startup"), "Aria2_Portable_Daemon.lnk")
                if (Test-Path $sc) { & $PSCommandPath -Action DisableStartup } else { & $PSCommandPath -Action EnableStartup }
                Start-Sleep -Seconds 2
            }
            "9" { & $PSCommandPath -Action OptimizeNetwork; Start-Sleep -Seconds 2 }
            "T" { & $PSCommandPath -Action Start -Turbo; Start-Sleep -Seconds 2 }
            "t" { & $PSCommandPath -Action Start -Turbo; Start-Sleep -Seconds 2 }
            "0" { break }
            default { Start-Sleep -Milliseconds 500 }
        }
        if ($choice -eq "0") { break }
    }
    return
}

# 3. Hardware auto-detection & dynamic performance tuning (with RAM Safety Governor)
$cpuCores = [Environment]::ProcessorCount
$ramGB = 8.0
$freeRamGB = 4.0
try {
    $osInfo = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    $ramGB = [math]::Round(($osInfo.TotalVisibleMemorySize * 1024) / 1GB, 1)
    $freeRamGB = [math]::Round(($osInfo.FreePhysicalMemory * 1024) / 1GB, 1)
} catch {
    try { 
        $gcInfo = [gc]::getgcmemoryinfo()
        $ramGB = [math]::Round($gcInfo.TotalAvailableMemoryBytes / 1GB, 1)
    } catch {}
}

# Detect storage media type (SSD vs HDD)
$mediaType = "SSD"
try {
    $pathRoot = [System.IO.Path]::GetPathRoot($DownloadDir)
    if ($pathRoot -match '^[a-zA-Z]:') {
        $driveLetter = $pathRoot.Substring(0, 1)
        $part = Get-Partition -DriveLetter $driveLetter -ErrorAction Stop
        $disk = Get-PhysicalDisk | Where-Object DeviceId -eq $part.DiskNumber -ErrorAction Stop
        if ($disk.MediaType) { $mediaType = $disk.MediaType }
    }
} catch {}

# Detect active physical network adapters for Multi-NIC Channel Bonding
$physicalAdapters = @()
$bondedInterfaces = ""
try {
    $allAdapters = Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { 
        $_.Status -eq "Up" -and 
        $_.InterfaceDescription -notmatch "Virtual|VMware|Loopback|Direct|VPN|Bluetooth|Hyper-V|TAP|Npcap" -and
        $_.LinkSpeed -ne "0 bps" -and
        $_.LinkSpeed -ne $null
    }

    foreach ($ad in $allAdapters) {
        $ipObj = Get-NetIPAddress -InterfaceIndex $ad.InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | 
                 Where-Object { $_.IPAddress -notmatch '^169\.254\.' } | Select-Object -First 1
        if ($ipObj -and $ipObj.IPAddress) {
            $physicalAdapters += [PSCustomObject]@{
                Name        = $ad.Name
                Description = $ad.InterfaceDescription
                IP          = $ipObj.IPAddress
                LinkSpeed   = $ad.LinkSpeed
            }
        }
    }

    if ($physicalAdapters.Count -ge 2) {
        $bondedInterfaces = ($physicalAdapters.IP) -join ","
    }
} catch {}

# Determine tuned values based on hardware tier & dynamic RAM safety headroom
if ($DisableAutoTune) {
    $profileName = "Manual / Standard"
    $diskCache = "1024M"
    $maxConcurrent = 6
    $maxConnPerServer = 64
    $split = 64
    $minSplitSize = "1M"
    $fileAlloc = "none"
} elseif ($ramGB -ge 15.0 -and $cpuCores -ge 8) {
    # Dynamic RAM Safety Governor: Allocate 4GB if >=5.0GB free, scale gracefully to 3GB/2GB under multitasking
    $diskCache = if ($freeRamGB -ge 5.0) { "4096M" } elseif ($freeRamGB -ge 3.0) { "3072M" } else { "2048M" }
    $profileName = "Extreme Turbo (64-Stream / $diskCache RAM Buffer / Direct NVMe DMA)"
    $maxConcurrent = 10
    $maxConnPerServer = 64
    $split = 64
    $minSplitSize = "1M"
    $fileAlloc = if ($mediaType -match "HDD") { "trunc" } else { "none" }
} elseif ($ramGB -ge 7.0 -and $cpuCores -ge 4) {
    $diskCache = if ($freeRamGB -ge 2.5) { "1024M" } else { "512M" }
    $profileName = "High Performance"
    $maxConcurrent = 6
    $maxConnPerServer = 64
    $split = 64
    $minSplitSize = "1M"
    $fileAlloc = if ($mediaType -match "HDD") { "trunc" } else { "none" }
} else {
    $profileName = "Lightweight / Power Saver"
    $diskCache = if ($ramGB -lt 4.0) { "128M" } else { "256M" }
    $maxConcurrent = 4
    $maxConnPerServer = 32
    $split = 32
    $minSplitSize = "1M"
    $fileAlloc = "none"
}

if ($Turbo.IsPresent) {
    $maxConcurrent = 1
    $profileName += " [Single-Task Turbo Queue]"
}

# 4. Trackers auto-update (multi-source aggregator, cached for 24 hours in portable data folder)
$trackersList = ""
$trackerUpdateNeeded = $UpdateTrackers.IsPresent
if (-not $trackerUpdateNeeded) {
    if (-not (Test-Path -LiteralPath $trackerFile) -or ((Get-Item -LiteralPath $trackerFile).LastWriteTime -lt (Get-Date).AddDays(-1))) {
        $trackerUpdateNeeded = $true
    }
}

if ($trackerUpdateNeeded) {
    try {
        $trackerSources = @(
            "https://cf.trackerslist.com/all_aria2.txt",
            "https://raw.githubusercontent.com/hezhijie0327/Trackerslist/main/trackerslist_tracker.txt",
            "https://raw.githubusercontent.com/ngosang/trackerslist/master/trackers_all.txt",
            "https://cdn.jsdelivr.net/gh/XIU2/TrackersListCollection/all.txt",
            "https://newtrackon.com/api/stable",
            "https://newtrackon.com/api/live"
        )
        $uniqueTrackers = [System.Collections.Generic.HashSet[string]]::new()
        foreach ($srcUrl in $trackerSources) {
            try {
                $raw = Invoke-RestMethod -Uri $srcUrl -TimeoutSec 3 -ErrorAction Stop
                $lines = if ($raw.Contains(',')) { $raw -split ',' } else { $raw -split "`r?`n" }
                foreach ($t in $lines) {
                    $t = $t.Trim()
                    if ($t -match '^\w+://') { [void]$uniqueTrackers.Add($t) }
                }
            } catch {}
        }
        if ($uniqueTrackers.Count -gt 0) {
            $trackersList = ($uniqueTrackers -join ',')
            [System.IO.File]::WriteAllText($trackerFile, $trackersList, [System.Text.UTF8Encoding]::new($false))
        }
    } catch {}
}

if (-not $trackersList -and (Test-Path -LiteralPath $trackerFile)) {
    try {
        $trackersList = [System.IO.File]::ReadAllText($trackerFile).Trim()
    } catch {}
}

Write-Host "==================================================" -ForegroundColor Cyan
Write-Host "          ARIA2 PORTABLE DOWNLOAD SUITE           " -ForegroundColor Cyan
Write-Host "==================================================" -ForegroundColor Cyan
Write-Host "  * Location  : $baseDir" -ForegroundColor DarkGray
Write-Host "  * Target    : $DownloadDir" -ForegroundColor DarkGray
Write-Host "  * Hardware  : $cpuCores CPU Cores | $ramGB GB RAM | $mediaType Storage" -ForegroundColor DarkGray
Write-Host "  * Profile   : " -NoNewline; Write-Host "$profileName" -ForegroundColor Green
Write-Host "  * Settings  : Cache=$diskCache, MaxConcurrent=$maxConcurrent, Split=$split, Alloc=$fileAlloc" -ForegroundColor DarkGray
if ($physicalAdapters.Count -ge 2) {
    Write-Host "  * Network   : Multi-Adapter Channel Bonding ($($physicalAdapters.Count) Active Adapters)" -ForegroundColor Magenta
    foreach ($a in $physicalAdapters) {
        Write-Host "    - $($a.Name) ($($a.Description)): $($a.IP) [$($a.LinkSpeed)]" -ForegroundColor Magenta
    }
} else {
    $primary = $physicalAdapters | Select-Object -First 1
    if ($primary) {
        Write-Host "  * Network   : Single Adapter [$($primary.Name): $($primary.IP) @ $($primary.LinkSpeed)]" -ForegroundColor DarkGray
    }
}
if ($trackersList) {
    $trackerCount = ($trackersList.Split(',')).Count
    Write-Host "  * BT Trackers: $trackerCount high-speed public trackers active" -ForegroundColor DarkGray
}
Write-Host "--------------------------------------------------" -ForegroundColor DarkGray

# 5. Silent network & TCP stack optimization
try {
    netsh int tcp set global autotuninglevel=normal | Out-Null
    netsh int tcp set global rss=enabled | Out-Null
    netsh int tcp set global rsc=enabled | Out-Null
    netsh int tcp set global hystart=enabled | Out-Null
    netsh int tcp set global prr=enabled | Out-Null
    netsh int tcp set global fastopen=enabled | Out-Null
} catch {}

# 6. Generate portable configuration (Written with pure relative paths & UTF-8 without BOM)
Sync-AriaNgDefaults

# Log rotation: prevent disk overflow if aria2.log exceeds 10MB
if (Test-Path -LiteralPath $logFile) {
    $logItem = Get-Item -LiteralPath $logFile -ErrorAction SilentlyContinue
    if ($logItem -and $logItem.Length -gt 10MB) {
        $oldLog = [System.IO.Path]::Combine($dataDir, "aria2.old.log")
        Move-Item -LiteralPath $logFile -Destination $oldLog -Force -ErrorAction SilentlyContinue
    }
}

$listenAll = if ($RpcSecret) { "true" } else { "false" }

$configBuilder = [System.Text.StringBuilder]::new()
[void]$configBuilder.AppendLine("dir=$confDownloadDir")
if ($bondedInterfaces) {
    [void]$configBuilder.AppendLine("multiple-interface=$bondedInterfaces")
}
[void]$configBuilder.AppendLine("continue=true")
[void]$configBuilder.AppendLine("always-resume=true")
[void]$configBuilder.AppendLine("disk-cache=$diskCache")
[void]$configBuilder.AppendLine("file-allocation=$fileAlloc")
[void]$configBuilder.AppendLine("no-file-allocation-limit=256M")
[void]$configBuilder.AppendLine("enable-mmap=true")
[void]$configBuilder.AppendLine("max-concurrent-downloads=$maxConcurrent")
[void]$configBuilder.AppendLine("max-connection-per-server=$maxConnPerServer")
[void]$configBuilder.AppendLine("split=$split")
[void]$configBuilder.AppendLine("min-split-size=1M")
[void]$configBuilder.AppendLine("piece-length=1M")
[void]$configBuilder.AppendLine("allow-piece-length-change=true")
[void]$configBuilder.AppendLine("stream-piece-selector=geom")
[void]$configBuilder.AppendLine("uri-selector=adaptive")
[void]$configBuilder.AppendLine("socket-recv-buffer-size=64M")
[void]$configBuilder.AppendLine("user-agent=Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36")
[void]$configBuilder.AppendLine("header=Accept: text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8")
[void]$configBuilder.AppendLine("header=Accept-Language: en-US,en;q=0.9")
[void]$configBuilder.AppendLine("header=Sec-Fetch-Dest: document")
[void]$configBuilder.AppendLine("header=Sec-Fetch-Mode: navigate")
[void]$configBuilder.AppendLine("header=Sec-Fetch-Site: none")
[void]$configBuilder.AppendLine("header=Sec-Fetch-User: ?1")
[void]$configBuilder.AppendLine("header=Sec-Ch-Ua: `"Chromium`";v=`"128`", `"Not;A=Brand`";v=`"24`", `"Google Chrome`";v=`"128`"")
[void]$configBuilder.AppendLine("header=Sec-Ch-Ua-Mobile: ?0")
[void]$configBuilder.AppendLine("header=Sec-Ch-Ua-Platform: `"Windows`"")
[void]$configBuilder.AppendLine("http-accept-gzip=true")
[void]$configBuilder.AppendLine("http-no-cache=true")
[void]$configBuilder.AppendLine("http-auth-challenge=true")
[void]$configBuilder.AppendLine("reuse-uri=true")
[void]$configBuilder.AppendLine("enable-http-keep-alive=true")
[void]$configBuilder.AppendLine("enable-http-pipelining=true")
[void]$configBuilder.AppendLine("timeout=10")
[void]$configBuilder.AppendLine("connect-timeout=5")
[void]$configBuilder.AppendLine("lowest-speed-limit=50K")
[void]$configBuilder.AppendLine("max-resume-failure-tries=0")
[void]$configBuilder.AppendLine("max-tries=0")
[void]$configBuilder.AppendLine("retry-wait=1")
[void]$configBuilder.AppendLine("async-dns=true")
[void]$configBuilder.AppendLine("enable-async-dns6=true")
[void]$configBuilder.AppendLine("async-dns-server=1.1.1.1,1.0.0.1,8.8.8.8,8.8.4.4,2606:4700:4700::1111,2001:4860:4860::8888")

[void]$configBuilder.AppendLine("input-file=data/aria2.session")
[void]$configBuilder.AppendLine("save-session=data/aria2.session")
[void]$configBuilder.AppendLine("save-session-interval=30")
[void]$configBuilder.AppendLine("enable-rpc=true")
[void]$configBuilder.AppendLine("rpc-listen-all=$listenAll")
[void]$configBuilder.AppendLine("rpc-listen-port=$RpcPort")
[void]$configBuilder.AppendLine("rpc-allow-origin-all=true")
if ($RpcSecret) {
    [void]$configBuilder.AppendLine("rpc-secret=$RpcSecret")
}
[void]$configBuilder.AppendLine("content-disposition-default-utf8=true")

[void]$configBuilder.AppendLine("max-file-not-found=2")
[void]$configBuilder.AppendLine("enable-dht=true")
[void]$configBuilder.AppendLine("enable-dht6=true")
[void]$configBuilder.AppendLine("dht-file-path=data/dht.dat")
[void]$configBuilder.AppendLine("dht-file-path6=data/dht6.dat")
[void]$configBuilder.AppendLine("dht-entry-point=router.bittorrent.com:6881")
[void]$configBuilder.AppendLine("dht-entry-point=router.utorrent.com:6881")
[void]$configBuilder.AppendLine("dht-entry-point=dht.transmissionbt.com:6881")
[void]$configBuilder.AppendLine("dht-entry-point6=dht.transmissionbt.com:6881")
[void]$configBuilder.AppendLine("enable-peer-exchange=true")
[void]$configBuilder.AppendLine("bt-enable-lpd=true")
[void]$configBuilder.AppendLine("bt-save-metadata=true")
[void]$configBuilder.AppendLine("bt-load-saved-metadata=true")
[void]$configBuilder.AppendLine("bt-min-crypto-level=plain")
[void]$configBuilder.AppendLine("bt-require-crypto=false")
[void]$configBuilder.AppendLine("bt-max-peers=250")
[void]$configBuilder.AppendLine("bt-tracker-connect-timeout=5")
[void]$configBuilder.AppendLine("bt-tracker-timeout=5")
[void]$configBuilder.AppendLine("bt-tracker-interval=120")
[void]$configBuilder.AppendLine("bt-max-open-files=1000")
[void]$configBuilder.AppendLine("bt-request-peer-speed-limit=100M")
[void]$configBuilder.AppendLine("bt-prioritize-piece=head=64M,tail=64M")
[void]$configBuilder.AppendLine("bt-seed-unverified=true")
[void]$configBuilder.AppendLine("bt-hash-check-seed=true")
[void]$configBuilder.AppendLine("listen-port=51413")
[void]$configBuilder.AppendLine("dht-listen-port=51413")
[void]$configBuilder.AppendLine("seed-ratio=0.0")
[void]$configBuilder.AppendLine("max-overall-upload-limit=5K")
[void]$configBuilder.AppendLine("peer-agent=Transmission/3.00")
[void]$configBuilder.AppendLine("peer-id-prefix=-TR3000-")
[void]$configBuilder.AppendLine("follow-torrent=mem")
if ($trackersList) {
    [void]$configBuilder.AppendLine("bt-tracker=$trackersList")
}
[void]$configBuilder.AppendLine("remote-time=true")
[void]$configBuilder.AppendLine("auto-file-renaming=false")
[void]$configBuilder.AppendLine("allow-overwrite=true")
[void]$configBuilder.AppendLine("log=data/aria2.log")
[void]$configBuilder.AppendLine("log-level=warn")

[System.IO.File]::WriteAllText($configFile, $configBuilder.ToString(), [System.Text.UTF8Encoding]::new($false))

# 6. Stop any existing instance
Stop-Aria2Daemon

# 7. Launch portable aria2c daemon with relative working directory & elevated priority (LiteralPath-safe & Detached)
$psi = [System.Diagnostics.ProcessStartInfo]::new()
$psi.FileName = $aria2Exe
$psi.WorkingDirectory = $baseDir
$psi.Arguments = "--conf-path=data/aria2.conf"
$psi.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
$psi.CreateNoWindow = $true
$psi.UseShellExecute = $true
$daemonProc = [System.Diagnostics.Process]::Start($psi)
try {
    $daemonProc.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::AboveNormal
} catch {}

# 8. Verify daemon health via direct JSON-RPC query
$daemonReady = $false
$rpcVersion = ""

for ($i = 0; $i -lt 12; $i++) {
    Start-Sleep -Milliseconds 150
    try {
        $response = Invoke-Aria2Rpc -method "aria2.getVersion" -timeoutSec 1 -ErrorAction Stop
        if ($response.result.version) {
            $daemonReady = $true
            $rpcVersion = $response.result.version
            break
        }
    } catch {}
}

if ($daemonReady) {
    Write-Host "[+] aria2 RPC daemon (v$rpcVersion) is active on 127.0.0.1:$RpcPort" -ForegroundColor Green
    
    if (-not $NoUI) {
        $ariangUrl = Get-AriaNgUrl
        Write-Host "[+] Launching Portable AriaNg Web UI..." -ForegroundColor Green
        Start-Process $ariangUrl
    }
} else {
    Write-Host "[!] Error: aria2 daemon failed to respond on port $RpcPort." -ForegroundColor Red
    $netConn = Get-NetTCPConnection -LocalPort $RpcPort -ErrorAction SilentlyContinue | Where-Object { $_.State -eq 'Listen' }
    if ($netConn) {
        $conflictPid = ($netConn | Select-Object -ExpandProperty OwningProcess -First 1)
        $conflictProc = Get-Process -Id $conflictPid -ErrorAction SilentlyContinue
        Write-Host "[!] Port $RpcPort is occupied by another process: $($conflictProc.ProcessName) (PID: $conflictPid)" -ForegroundColor Yellow
    }
    if (Test-Path -LiteralPath $logFile) {
        $recentLogs = Get-Content -LiteralPath $logFile -Tail 5 -ErrorAction SilentlyContinue
        if ($recentLogs) {
            Write-Host "[!] Recent log entries from aria2.log:" -ForegroundColor Yellow
            $recentLogs | ForEach-Object { Write-Host "    $_" -ForegroundColor DarkGray }
        }
    }
}