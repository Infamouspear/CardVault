param([Parameter(Mandatory=$true)][string]$Plan, [switch]$Launch)
$ErrorActionPreference = 'Stop'
if ($Launch) {
    # Dart's normal launch supplies arguments reliably. Start-Process performs
    # the detached handoff so this bootstrap can return before CardVault exits.
    $folder = Split-Path -Parent ([IO.Path]::GetFullPath($Plan))
    $arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "'+$PSCommandPath+'" -Plan "'+([IO.Path]::GetFullPath($Plan))+'"'
    Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $arguments -WindowStyle Hidden | Out-Null
    exit 0
}
Start-Transcript -LiteralPath (Join-Path (Split-Path -Parent $Plan) 'updater-startup.log') -Append | Out-Null
$job = Get-Content -LiteralPath $Plan -Raw -Encoding UTF8 | ConvertFrom-Json
$target = [IO.Path]::GetFullPath($job.installDir).TrimEnd('\')
$data = [IO.Path]::GetFullPath($job.dataDir).TrimEnd('\')
$backup = [IO.Path]::GetFullPath($job.backupDir).TrimEnd('\')
$exe = Join-Path $target 'cardvault.exe'
$ack = [IO.Path]::GetFullPath($job.ack)
$changed = $false
$newProcess = $null
$updateMutex = $null
function Write-Result([string]$message, [bool]$success) {
    $json = @{message=$message;success=$success;version=$job.version} | ConvertTo-Json
    [IO.File]::WriteAllText($job.result, $json, (New-Object Text.UTF8Encoding($false)))
    if($job.startupResult){[IO.File]::WriteAllText($job.startupResult, $json, (New-Object Text.UTF8Encoding($false)))}
}
function Inside([string]$child,[string]$parent) { return $child.StartsWith($parent+'\',[StringComparison]::OrdinalIgnoreCase) }
try {
    if ($target -eq [IO.Path]::GetPathRoot($target).TrimEnd('\') -or
        $target -eq $data -or (Inside $data $target) -or (Inside $target $data) -or
        !(Inside $backup $data) -or !(Inside $ack $data) -or !(Test-Path -LiteralPath $exe)) { throw 'Unsafe installation or recovery path.' }
    if ((Get-Item -LiteralPath $target).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Installation junctions are not supported.' }
    if (@(Get-ChildItem -LiteralPath $target -Recurse -Force | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }).Count -gt 0) { throw 'Installation contains a link. No files were replaced.' }
    $stream=[IO.File]::OpenRead($job.installer)
    try { $algorithm=[Security.Cryptography.SHA256]::Create();$actual=([BitConverter]::ToString($algorithm.ComputeHash($stream))).Replace('-','').ToLowerInvariant() } finally { $stream.Dispose() }
    if ($actual -ne $job.sha256) { throw 'Installer checksum changed.' }
    $sha=[Security.Cryptography.SHA256]::Create()
    $mutexName='Local\CardVaultUpdate-'+([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($data.ToLowerInvariant())))).Replace('-','')
    $updateMutex=New-Object -TypeName System.Threading.Mutex -ArgumentList @($false,$mutexName)
    if(!$updateMutex.WaitOne(0)){throw 'Another CardVault update is already running.'}
    if ($job.started) {
        $receipt = @{version=$job.version;pid=$PID} | ConvertTo-Json
        [IO.File]::WriteAllText($job.started, $receipt, (New-Object Text.UTF8Encoding($false)))
    }
    $parent = Get-Process -Id $job.pid -ErrorAction SilentlyContinue
    if ($parent) { try { Wait-Process -Id $job.pid -Timeout 120 -ErrorAction Stop } catch { if(Get-Process -Id $job.pid -ErrorAction SilentlyContinue){throw} } }
    New-Item -ItemType Directory -Path $backup -ErrorAction Stop | Out-Null
    Get-ChildItem -LiteralPath $target -Force | Copy-Item -Destination $backup -Recurse -Force
    $changed = $true
    $log = Join-Path $data 'updates\installer.log'
    $arguments = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS /DIR="'+$target+'" /LOG="'+$log+'"'
    $setup = Start-Process -FilePath $job.installer -ArgumentList $arguments -WindowStyle Hidden -Wait -PassThru
    if ($setup.ExitCode -ne 0) { throw ('Installer failed with exit code '+$setup.ExitCode) }
    if ((Get-Item -LiteralPath $exe).VersionInfo.ProductVersion.Split('+')[0] -ne $job.version) { throw 'Installed version does not match release.' }
    $appArgs = '--update-ack="'+$ack+'" --vault-path="'+$job.database+'"'
    $newProcess = Start-Process -FilePath $exe -ArgumentList $appArgs -WorkingDirectory $target -WindowStyle Normal -PassThru
    $ready = $false
    for ($attempt=0;$attempt -lt 90;$attempt++) {
        if (Test-Path -LiteralPath $ack) {
            $receipt = Get-Content -LiteralPath $ack -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($receipt.version -eq $job.version -and $receipt.schema -ge 4) { $ready=$true;break }
        }
        if ($newProcess.HasExited) { break }
        Start-Sleep -Milliseconds 1000
        $newProcess.Refresh()
    }
    if (!$ready) { throw 'Updated app did not confirm that its database opened.' }
    Write-Result 'Update installed successfully. Your vault was preserved.' $true
} catch {
    $reason=$_.Exception.Message
    if ($newProcess -and !$newProcess.HasExited) { Stop-Process -Id $newProcess.Id -ErrorAction SilentlyContinue; $newProcess.WaitForExit(15000) | Out-Null }
    if ($changed) {
        try {
            Get-ChildItem -LiteralPath $backup -Force | Copy-Item -Destination $target -Recurse -Force
            if ($job.databaseBackup) {
                $db=[IO.Path]::GetFullPath($job.database)
                $saved=[IO.Path]::GetFullPath($job.databaseBackup)
                if (!(Inside $db $data) -or !(Inside $saved $data) -or $db -eq $saved) { throw 'Invalid database recovery path.' }
                Copy-Item -LiteralPath $saved -Destination $db -Force
                foreach ($suffix in @('-wal','-shm','-journal')) { $sidecar=$db+$suffix;if(Test-Path -LiteralPath $sidecar){Remove-Item -LiteralPath $sidecar -Force} }
            }
            Write-Result ('Update failed; previous app and database restored. '+$reason) $false
            Start-Process -FilePath $exe -ArgumentList ('--vault-path="'+$job.database+'"') -WorkingDirectory $target -WindowStyle Normal | Out-Null
        } catch { Write-Result ('Update recovery needs attention. Backups remain at '+$backup+'. '+$_.Exception.Message) $false }
    } else {
        Write-Result ('Update cancelled before installation. '+$reason) $false
        if(!(Get-Process -Id $job.pid -ErrorAction SilentlyContinue) -and (Test-Path -LiteralPath $exe)){Start-Process -FilePath $exe -ArgumentList ('--vault-path="'+$job.database+'"') -WorkingDirectory $target -WindowStyle Normal | Out-Null}
    }
}

finally { if($updateMutex){try{$updateMutex.ReleaseMutex()}catch{};$updateMutex.Dispose()}; try{Stop-Transcript | Out-Null}catch{} }
