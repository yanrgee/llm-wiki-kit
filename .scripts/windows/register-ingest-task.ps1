# Registers the 10-minute auto-ingest task for the designated Windows machine.
# Usage: powershell -ExecutionPolicy Bypass -File .scripts\windows\register-ingest-task.ps1 -WikiDir D:\llm-wiki
# ASCII only on purpose: Windows PowerShell 5.1 misreads UTF-8 scripts without a BOM.
param(
  [Parameter(Mandatory = $true)][string]$WikiDir,
  [string]$TaskName = 'llm-wiki-ingest',
  [string]$GitBash = 'C:\Program Files\Git\bin\bash.exe'
)
$ErrorActionPreference = 'Stop'
if (-not (Test-Path (Join-Path $WikiDir '.scripts\wiki-ingest.sh'))) { throw "wiki-ingest.sh not found under $WikiDir" }
$WikiDir = (Resolve-Path $WikiDir).Path   # the task runs from another folder, so the path must be absolute
if (-not (Test-Path $GitBash)) { throw "Git Bash not found: $GitBash" }

[Environment]::SetEnvironmentVariable('LLM_WIKI', $WikiDir, 'User')

$script = (Join-Path $WikiDir '.scripts\wiki-ingest.sh') -replace '\\', '/'
# conhost --headless hides the console window. It also swallows the exit code, so the task result is always 0.
$action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument "--headless `"$GitBash`" -l `"$script`""
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 10)
# No time limit: a forced kill would leave the lock behind and could orphan a running claude.
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Seconds 0)
$principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force | Out-Null
Write-Output "Registered $TaskName. Check $WikiDir\.state\ingest.log after it runs."
