# ============================================
# Sysmon Install / Upgrade / Scheduled Task Setup
# Idempotent + Version Upgrade
# ============================================

# ---------------------------
# CONFIGURATION
# ---------------------------
$SysmonDir     = "C:\Program Files\Sysmon"
$SysmonExe     = Join-Path $SysmonDir "Sysmon64.exe"
$SysmonConfig  = "C:\Forensics\Setup\sysmonconfig.xml"
$ArchiveScript = "C:\Forensics\Setup\Archive-Sysmon.ps1"
$TaskName      = "Sysmon_Archive_Verified"
$LogName       = "Microsoft-Windows-Sysmon/Operational"
$MaxSizeMB     = 512   # Max size of the Sysmon log

# URL for Sysmon download
$SysmonZipUrl  = "https://download.sysinternals.com/files/Sysmon.zip"

# ---------------------------
# CREATE DIRECTORIES IF MISSING
# ---------------------------
New-Item -ItemType Directory -Force -Path $SysmonDir, (Split-Path $SysmonConfig), (Split-Path $ArchiveScript)

# ---------------------------
# FUNCTION: Get Installed Sysmon Version
# ---------------------------
function Get-SysmonVersion {
    if (Test-Path $SysmonExe) {
        $info = (Get-Command $SysmonExe).FileVersionInfo
        return [version]$info.FileVersion
    } else {
        return $null
    }
}

# ---------------------------
# DOWNLOAD & EXTRACT LATEST SYSMON
# ---------------------------
$TempZip = Join-Path $SysmonDir "Sysmon.zip"
Write-Output "[*] Downloading Sysmon to check version..."
Invoke-WebRequest -Uri $SysmonZipUrl -OutFile $TempZip
Expand-Archive -Path $TempZip -DestinationPath $SysmonDir -Force

$DownloadedExe = Join-Path $SysmonDir "Sysmon64.exe"
$DownloadedVersion = [version](Get-Command $DownloadedExe).FileVersionInfo.FileVersion
$InstalledVersion = Get-SysmonVersion

# ---------------------------
# DECIDE INSTALL OR UPGRADE
# ---------------------------
if ($InstalledVersion) {
    Write-Output "[*] Installed Sysmon version: $InstalledVersion"
    Write-Output "[*] Downloaded Sysmon version: $DownloadedVersion"
    if ($DownloadedVersion -gt $InstalledVersion) {
        Write-Output "[*] Upgrading Sysmon to version $DownloadedVersion..."
        Start-Process -FilePath $DownloadedExe -ArgumentList "-accepteula -i `"$SysmonConfig`"" -Verb RunAs -Wait
        Write-Output "[*] Sysmon upgraded."
    } else {
        Write-Output "[*] Installed Sysmon is up-to-date. Updating configuration..."
        Start-Process -FilePath $DownloadedExe -ArgumentList "-c `"$SysmonConfig`"" -Verb RunAs -Wait
        Write-Output "[*] Sysmon configuration updated."
    }
} else {
    Write-Output "[*] Sysmon not installed. Installing version $DownloadedVersion..."
    Start-Process -FilePath $DownloadedExe -ArgumentList "-accepteula -i `"$SysmonConfig`"" -Verb RunAs -Wait
    Write-Output "[*] Sysmon installed."
}

# Clean up extracted zip files
Remove-Item $TempZip -Force

# ---------------------------
# CONFIGURE SYS­MON EVENT LOG LIMITS
# ---------------------------
wevtutil sl $LogName /ms:$($MaxSizeMB * 1024 * 1024)
wevtutil sl $LogName /rt:true
Write-Output "[*] Sysmon Operational log configured with max size ${MaxSizeMB}MB and retention enabled."

# ---------------------------
# CREATE OR UPDATE SCHEDULED TASK
# ---------------------------
if (-not (Test-Path $ArchiveScript)) {
    Write-Warning "Archive script not found at $ArchiveScript. Skipping scheduled task creation."
} else {
    $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    $Action  = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-ExecutionPolicy Bypass -File `"$ArchiveScript`""
    $Trigger = New-ScheduledTaskTrigger -Daily -At 03:00

    if ($task) {
        Write-Output "[*] Scheduled task exists. Updating..."
        Set-ScheduledTask -TaskName $TaskName -Action $Action -Trigger $Trigger
    } else {
        Write-Output "[*] Creating scheduled task..."
        Register-ScheduledTask -TaskName $TaskName -Action $Action -Trigger $Trigger -RunLevel Highest -Force
    }
    Write-Output "[*] Scheduled task '$TaskName' ready."
}

Write-Output "[*] Sysmon installation/update/upgrade and scheduled task setup complete."
