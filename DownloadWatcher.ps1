param([ValidateSet('run','start','stop','status')][string]$Action = 'run', [string]$Directory = "$env:USERPROFILE\Downloads")
$ErrorActionPreference = 'Stop'
$homeDir = Join-Path $PSScriptRoot 'runtime'
$pidFile = Join-Path $homeDir 'watcher.pid'
$logFile = Join-Path $homeDir 'watcher.log'
New-Item -ItemType Directory -Force -Path $homeDir | Out-Null
function Get-WatcherProcess {
    if (-not (Test-Path -LiteralPath $pidFile)) { return $null }
    $watcherId = 0
    if (-not [int]::TryParse((Get-Content -LiteralPath $pidFile -Raw).Trim(), [ref]$watcherId)) { return $null }
    $p = Get-CimInstance Win32_Process -Filter "ProcessId = $watcherId" -ErrorAction SilentlyContinue
    if ($p -and $p.Name -match '^powershell(\.exe)?$' -and $p.CommandLine -and $p.CommandLine.Contains($PSCommandPath) -and $p.CommandLine -match '(?i)(?:^|\s)run(?:\s|$)') { return $p }
    return $null
}
if ($Action -eq 'start') {
    if (Get-WatcherProcess) { Write-Host 'Download watcher is already running.'; exit }
    Start-Process powershell.exe -WindowStyle Hidden -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',('"' + $PSCommandPath + '"'),'run')
    Write-Host 'Download watcher starting.'; exit
}
if ($Action -eq 'stop') {
    $p = Get-WatcherProcess
    if ($p) { Stop-Process -Id $p.ProcessId; Write-Host 'Download watcher stopped.' } else { Write-Host 'Download watcher is not running.' }
    exit
}
if ($Action -eq 'status') { if (Get-WatcherProcess) { Write-Host 'Download watcher is running.' } else { Write-Host 'Download watcher is not running.' }; exit }
$blender = 'C:\Program Files\Blender Foundation\Blender 5.0\blender.exe'
$blendLimit = 3
$blendWindow = [TimeSpan]::FromSeconds(30)
$blendClock = [Diagnostics.Stopwatch]::StartNew()
$blendStarts = [System.Collections.Generic.Queue[TimeSpan]]::new()

function Open-BlendFile([string]$path) {
    $cutoff = $blendClock.Elapsed - $blendWindow
    while ($blendStarts.Count -gt 0 -and $blendStarts.Peek() -le $cutoff) {
        [void]$blendStarts.Dequeue()
    }
    if ($blendStarts.Count -ge $blendLimit) {
        Log "Skipped Blender auto-open (rate limit): $path"
        return
    }
    try {
        Start-Process -FilePath $blender -ArgumentList ('"' + $path + '"')
        $blendStarts.Enqueue($blendClock.Elapsed)
        Log "Opened $path"
    } catch { Log "Could not launch $path : $_" }
}

$mutex = New-Object System.Threading.Mutex($false, 'Local\CodexDownloadWatcher')
if (-not $mutex.WaitOne(0)) { exit }
try {
    Set-Content -LiteralPath $pidFile -Value $PID
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    function Log([string]$message) { Add-Content -LiteralPath $logFile -Value ("{0} {1}" -f (Get-Date -Format s), $message) }
    $seen = @{}
    Get-ChildItem -LiteralPath $Directory -File | ForEach-Object { $seen[$_.FullName] = @{ Length=$_.Length; Modified=$_.LastWriteTimeUtc; Stable=0; Done=$true } }
    Log "Started watching $Directory"
    while ($true) {
        foreach ($f in Get-ChildItem -LiteralPath $Directory -File -ErrorAction SilentlyContinue) {
            if ($f.Extension -notin @('.zip','.blend')) { continue }
            $key = $f.FullName
            if (-not $seen.ContainsKey($key)) { $seen[$key] = @{ Length=$f.Length; Modified=$f.LastWriteTimeUtc; Stable=0; Done=$false }; continue }
            $s = $seen[$key]
            if ($s.Done) { continue }
            if ($s.Length -ne $f.Length -or $s.Modified -ne $f.LastWriteTimeUtc) { $s.Length=$f.Length; $s.Modified=$f.LastWriteTimeUtc; $s.Stable=0; continue }
            $s.Stable++
            if ($s.Stable -lt 3) { continue }
            try {
                $stream = [IO.File]::Open($key, 'Open', 'Read', 'None'); $stream.Close()
                if ($f.Extension -ieq '.blend') {
                    Open-BlendFile $key
                } else {
                    $destination = Join-Path $Directory $f.BaseName
                    if (Test-Path -LiteralPath $destination) { Log "Skipped existing destination: $destination"; $s.Done=$true; continue }
                    $staging = Join-Path $Directory ('.download-watcher-' + [guid]::NewGuid().ToString('N'))
                    try { [IO.Compression.ZipFile]::ExtractToDirectory($key, $staging); Move-Item -LiteralPath $staging -Destination $destination -ErrorAction Stop } finally { if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force } }
                    Log "Extracted $key to $destination"
                    try { Start-Process -FilePath explorer.exe -ArgumentList ('/n,"' + $destination + '"') } catch { Log "Could not open folder $destination : $_" }
                    foreach ($blendFile in Get-ChildItem -LiteralPath $destination -Filter '*.blend' -File -Recurse) {
                        Open-BlendFile $blendFile.FullName
                    }
                }
                $s.Done=$true
            } catch { Log "Failed $key : $_"; $s.Done=$true }
        }
        foreach ($key in @($seen.Keys)) { if (-not (Test-Path -LiteralPath $key)) { $seen.Remove($key) } }
        Start-Sleep -Seconds 1
    }
} finally { if (Test-Path -LiteralPath $pidFile) { Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue }; $mutex.ReleaseMutex(); $mutex.Dispose() }


