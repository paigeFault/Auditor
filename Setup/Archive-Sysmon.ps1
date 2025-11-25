# ==========================
# Sysmon Forensic Archive with Chain-of-Custody + Verification + Event Log
# ==========================

# Paths
$SysmonLog   = "$env:windir\System32\winevt\Logs\Microsoft-Windows-Sysmon%4Operational.evtx"
$LocalDir    = "C:\Forensics\Sysmon\Archive"
$OneDriveDir = "$env:OneDrive\SysmonArchive"
$Timestamp   = (Get-Date).ToUniversalTime().ToString("yyyy-MM-dd_HH-mm-ss_UTC")
$EvtxOut     = "$LocalDir\Sysmon_$Timestamp.evtx"
$ZipOut      = "$LocalDir\Sysmon_$Timestamp.zip"
$HashFile    = "$LocalDir\Sysmon_$Timestamp.hash.txt"

# Copy current Sysmon log
Copy-Item $SysmonLog $EvtxOut -ErrorAction Stop

# Compress EVTX to ZIP
Compress-Archive -Path $EvtxOut -DestinationPath $ZipOut -Force

# Generate SHA-256 hash for chain-of-custody
$hashLocal = Get-FileHash -Path $ZipOut -Algorithm SHA256
$hashLocal.Hash | Out-File $HashFile

# Delete raw EVTX
Remove-Item $EvtxOut -Force

# Copy ZIP + hash file to OneDrive
Copy-Item $ZipOut $OneDriveDir -Force
Copy-Item $HashFile $OneDriveDir -Force

# Verify copied file hash
$ZipOneDrive = Join-Path $OneDriveDir (Split-Path $ZipOut -Leaf)
$hashOneDrive = Get-FileHash -Path $ZipOneDrive -Algorithm SHA256

if ($hashLocal.Hash -eq $hashOneDrive.Hash) {
    $verification = "SUCCESS"
} else {
    $verification = "FAILURE"
}

# Maintain only 10 newest archives on OneDrive
$Archives = Get-ChildItem $OneDriveDir -Filter "*.zip" | Sort-Object LastWriteTime -Descending
if ($Archives.Count -gt 10) {
    $Archives | Select-Object -Skip 10 | ForEach-Object {
        Remove-Item $_.FullName -Force
        # Remove corresponding hash file
        $hashToDelete = "$OneDriveDir\$($_.BaseName).hash.txt"
        if (Test-Path $hashToDelete) { Remove-Item $hashToDelete -Force }
    }
}

# Maintain 30-day local archive
Get-ChildItem $LocalDir -Recurse -File |
    Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-30) } |
    Remove-Item -Force

# Log hash + verification in Windows Event Log
$eventMessage = @"
Sysmon archive created: $ZipOut
SHA256: $($hashLocal.Hash)
OneDrive verification: $verification
UTC Timestamp: $Timestamp
"@

if (-not [System.Diagnostics.EventLog]::SourceExists("SysmonArchive")) {
    New-EventLog -LogName Application -Source "SysmonArchive"
}

Write-EventLog -LogName Application -Source "SysmonArchive" -EventId 1002 -EntryType Information -Message $eventMessage
