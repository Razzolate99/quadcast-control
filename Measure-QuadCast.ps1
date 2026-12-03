# Samples memory, CPU, and handle use of the running QuadCast Color Control app.
# Usage (from this folder, while the app is running):
#   powershell -ExecutionPolicy Bypass -File .\Measure-QuadCast.ps1 -Minutes 10 -IntervalSeconds 5
[CmdletBinding()]
param([double]$Minutes = 10, [int]$IntervalSeconds = 5, [string]$OutFile)
$ErrorActionPreference = 'Stop'

Add-Type -Namespace QuadCastPerf -Name Native -MemberDefinition '[DllImport("user32.dll")] public static extern uint GetGuiResources(IntPtr process, uint flags);'

$target = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.CommandLine -like '*QuadCast-Control.ps1*' -and $_.ProcessId -ne $PID } |
    Select-Object -First 1
if (-not $target) { throw 'QuadCast Control is not running. Start it with QuadCast-Control.vbs first.' }
$appId = [int]$target.ProcessId
$hostProc = Get-CimInstance Win32_Process -Filter "ProcessId=$($target.ParentProcessId)"
$hostId = if ($hostProc -and $hostProc.Name -eq 'conhost.exe') { [int]$hostProc.ProcessId } else { $null }

if (-not $OutFile) { $OutFile = Join-Path $PSScriptRoot ("perf-{0:yyyyMMdd-HHmmss}.csv" -f (Get-Date)) }
$cores = [Environment]::ProcessorCount
$samples = [System.Collections.Generic.List[object]]::new()
$end = (Get-Date).AddMinutes($Minutes)
Write-Host "Watching powershell.exe PID $appId$(if($hostId){" (+ conhost PID $hostId)"}) for $Minutes min. Ctrl+C to stop early."
Write-Host ('{0,-8} {1,10} {2,10} {3,8} {4,8} {5,6} {6,6} {7,8}' -f 'Time','Private MB','WorkSet MB','CPU %','Handles','GDI','USER','Threads')

$prevCpu = $null; $prevTime = $null
try {
    while ((Get-Date) -lt $end) {
        $p = Get-Process -Id $appId -ErrorAction SilentlyContinue
        if (-not $p) { Write-Warning 'The app exited.'; break }
        $now = Get-Date
        $cpu = $p.TotalProcessorTime.TotalSeconds
        $cpuPct = if ($null -ne $prevCpu) { [Math]::Round(($cpu - $prevCpu) / ($now - $prevTime).TotalSeconds / $cores * 100, 2) } else { 0 }
        $prevCpu = $cpu; $prevTime = $now
        $gdi = $user = $null
        try { $gdi = [QuadCastPerf.Native]::GetGuiResources($p.Handle, 0); $user = [QuadCastPerf.Native]::GetGuiResources($p.Handle, 1) } catch { }
        $hostMb = 0
        if ($hostId) { $h = Get-Process -Id $hostId -ErrorAction SilentlyContinue; if ($h) { $hostMb = [Math]::Round($h.WorkingSet64 / 1MB, 1) } }
        $row = [pscustomobject]@{
            Time        = $now.ToString('HH:mm:ss')
            PrivateMB   = [Math]::Round($p.PrivateMemorySize64 / 1MB, 1)
            WorkingSetMB= [Math]::Round($p.WorkingSet64 / 1MB, 1)
            ConhostMB   = $hostMb
            CpuPercent  = $cpuPct
            CpuSeconds  = [Math]::Round($cpu, 2)
            Handles     = $p.HandleCount
            GdiObjects  = $gdi
            UserObjects = $user
            Threads     = $p.Threads.Count
        }
        $samples.Add($row)
        Write-Host ('{0,-8} {1,10} {2,10} {3,8} {4,8} {5,6} {6,6} {7,8}' -f $row.Time,$row.PrivateMB,$row.WorkingSetMB,$row.CpuPercent,$row.Handles,$row.GdiObjects,$row.UserObjects,$row.Threads)
        Start-Sleep -Seconds $IntervalSeconds
    }
} finally {
    if ($samples.Count -gt 0) {
        $samples | Export-Csv -NoTypeInformation -Path $OutFile
        $first = $samples[0]; $last = $samples[$samples.Count - 1]
        $ws = $samples | Measure-Object WorkingSetMB -Average -Maximum -Minimum
        $pv = $samples | Measure-Object PrivateMB -Average -Maximum -Minimum
        $avgCpu = ($samples | Select-Object -Skip 1 | Measure-Object CpuPercent -Average).Average
        Write-Host ''
        Write-Host '--- Summary ---'
        Write-Host ("Working set : min {0} / avg {1:N1} / max {2} MB" -f $ws.Minimum,$ws.Average,$ws.Maximum)
        Write-Host ("Private     : min {0} / avg {1:N1} / max {2} MB" -f $pv.Minimum,$pv.Average,$pv.Maximum)
        if ($hostId) { Write-Host ("conhost     : {0} MB (headless console host)" -f $last.ConhostMB) }
        Write-Host ("CPU         : avg {0:N2}% of total CPU" -f $avgCpu)
        Write-Host ("Growth      : private {0:+0.0;-0.0} MB, handles {1:+0;-0}, GDI {2:+0;-0} over the run" -f ($last.PrivateMB-$first.PrivateMB),($last.Handles-$first.Handles),([int]$last.GdiObjects-[int]$first.GdiObjects))
        Write-Host "Samples saved to $OutFile"
    }
}
