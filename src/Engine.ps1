# WindowsFixer engine: applies, tests and undoes catalog items. No UI code in here.
# Every change except app removal, cleanup and one-way actions is written to a JSON backup first,
# so it can be rolled back from the Backups page.

Set-StrictMode -Off

if (-not $Script:WFRoot) { $Script:WFRoot = Split-Path -Parent $PSScriptRoot }
if (-not $Script:WFBackupDir) { $Script:WFBackupDir = Join-Path $Script:WFRoot 'backups' }
if (-not $Script:WFLogDir)    { $Script:WFLogDir    = Join-Path $Script:WFRoot 'logs' }
if (-not $Script:WFStatePath) { $Script:WFStatePath = Join-Path $Script:WFRoot 'state.json' }
if (-not $Script:WFMetricsPath) { $Script:WFMetricsPath = Join-Path $Script:WFRoot 'metrics.json' }
$Script:WFLogFile = Join-Path $Script:WFLogDir ('WindowsFixer-{0:yyyy-MM-dd}.log' -f (Get-Date))
$Script:WFDefaultHive = 'WF_DefaultUser'
if (-not (Get-Variable -Name WFDryRun -Scope Script -ErrorAction SilentlyContinue)) { $Script:WFDryRun = $false }
if (-not (Get-Variable -Name WFLogSink -Scope Script -ErrorAction SilentlyContinue)) { $Script:WFLogSink = $null }

# ------------------------------------------------------------------ logging
function Write-WFLog {
    param([string]$Message, [ValidateSet('Info', 'Ok', 'Warn', 'Error', 'Step')][string]$Level = 'Info')
    $prefix = @{ Info = '   '; Ok = ' + '; Warn = ' ! '; Error = ' x '; Step = '>> ' }[$Level]
    $line = '{0:HH:mm:ss} {1}{2}' -f (Get-Date), $prefix, $Message
    try {
        if (-not (Test-Path -LiteralPath $Script:WFLogDir)) { New-Item -ItemType Directory -Path $Script:WFLogDir -Force | Out-Null }
        Add-Content -LiteralPath $Script:WFLogFile -Value $line -Encoding UTF8
    } catch { }
    if ($Script:WFLogSink) { & $Script:WFLogSink $line $Level } else { Write-Host $line }
}

# ------------------------------------------------------------------ environment
function Test-WFAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-WFInsider {
    $k = 'HKLM:\SOFTWARE\Microsoft\WindowsSelfHost\Applicability'
    $p = Get-ItemProperty -LiteralPath $k -ErrorAction SilentlyContinue
    [bool]($p -and ($p.BranchName -or $p.EnablePreviewBuilds -eq 1 -or $p.EnablePreviewBuilds -eq 2))
}

function Get-WFBuild {
    if (-not $Script:WFBuildNo) {
        $Script:WFBuildNo = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuild
    }
    $Script:WFBuildNo
}

$Script:WFRequirementCache = @{}
function Test-WFRequirement([string]$Name) {
    if (-not $Script:WFRequirementCache.ContainsKey($Name)) {
        $Script:WFRequirementCache[$Name] = switch ($Name) {
            # Recall / Click to Do only exist on Copilot+ PCs, which have the AIX package.
            'Recall' { (Get-WFBuild) -ge 26100 -and [bool](Get-AppxPackage -Name 'MicrosoftWindows.Client.AIX' -ErrorAction SilentlyContinue) }
            default  { $true }
        }
    }
    $Script:WFRequirementCache[$Name]
}

# $false if the tweak does not exist on this Windows version / hardware.
function Test-WFTweakAvailable($Tweak) {
    $b = Get-WFBuild
    if ($Tweak.MinBuild -and $b -lt $Tweak.MinBuild) { return $false }
    if ($Tweak.MaxBuild -and $b -gt $Tweak.MaxBuild) { return $false }
    if ($Tweak.Requires -and -not (Test-WFRequirement $Tweak.Requires)) { return $false }
    $true
}

# ------------------------------------------------------------------ registry (via .NET, no wildcard surprises)
function Split-WFRegPath([string]$Path) {
    if ($Path -notmatch '^(HKCU|HKLM|HKCR|HKU):\\?(.*)$') { throw "Unsupported registry path: $Path" }
    $hive = switch ($Matches[1]) {
        'HKCU' { [Microsoft.Win32.RegistryHive]::CurrentUser }
        'HKLM' { [Microsoft.Win32.RegistryHive]::LocalMachine }
        'HKCR' { [Microsoft.Win32.RegistryHive]::ClassesRoot }
        'HKU'  { [Microsoft.Win32.RegistryHive]::Users }
    }
    [pscustomobject]@{ Hive = $hive; SubKey = $Matches[2].TrimEnd('\') }
}

function Open-WFRegKey([string]$Path, [switch]$Writable, [switch]$Create) {
    $p = Split-WFRegPath $Path
    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($p.Hive, [Microsoft.Win32.RegistryView]::Registry64)
    if ($Create) { return $base.CreateSubKey($p.SubKey, $true) }
    $base.OpenSubKey($p.SubKey, [bool]$Writable)
}

function Test-WFRegKey([string]$Path) {
    $k = Open-WFRegKey $Path
    if ($k) { $k.Close(); return $true }
    $false
}

# Returns the highest key in $Path that does not exist yet (the one we would create), or $null.
function Get-WFMissingKeyRoot([string]$Path) {
    if (Test-WFRegKey $Path) { return $null }
    $p = Split-WFRegPath $Path
    $parts = $p.SubKey -split '\\'
    $prefix = $Path.Substring(0, $Path.IndexOf(':') + 2)
    for ($i = 1; $i -le $parts.Count; $i++) {
        $candidate = $prefix + ($parts[0..($i - 1)] -join '\')
        if (-not (Test-WFRegKey $candidate)) { return $candidate }
    }
    $Path
}

function Get-WFRegValue([string]$Path, [string]$Name) {
    $k = Open-WFRegKey $Path
    if (-not $k) { return [pscustomobject]@{ Exists = $false; Value = $null; Kind = $null } }
    try {
        if ($k.GetValueNames() -notcontains $Name -and -not ($Name -eq '' -and $null -ne $k.GetValue(''))) {
            return [pscustomobject]@{ Exists = $false; Value = $null; Kind = $null }
        }
        $v = $k.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        [pscustomobject]@{ Exists = $true; Value = $v; Kind = $k.GetValueKind($Name).ToString() }
    } finally { $k.Close() }
}

function ConvertTo-WFRegData($Value, [string]$Kind) {
    switch ($Kind) {
        'DWord'       { [int][int64]$Value }
        'QWord'       { [int64]$Value }
        'Binary'      { , [byte[]]@($Value | ForEach-Object { [byte]$_ }) }   # leading comma: don't unroll
        'MultiString' { , [string[]]@($Value) }
        default       { [string]$Value }
    }
}

function Set-WFRegValue([string]$Path, [string]$Name, $Value, [string]$Kind = 'DWord') {
    $k = Open-WFRegKey $Path -Create
    try { $k.SetValue($Name, (ConvertTo-WFRegData $Value $Kind), [Microsoft.Win32.RegistryValueKind]$Kind) }
    finally { $k.Close() }
}

function Remove-WFRegValue([string]$Path, [string]$Name) {
    $k = Open-WFRegKey $Path -Writable
    if ($k) { try { $k.DeleteValue($Name, $false) } finally { $k.Close() } }
}

function Remove-WFRegKey([string]$Path) {
    $p = Split-WFRegPath $Path
    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($p.Hive, [Microsoft.Win32.RegistryView]::Registry64)
    $base.DeleteSubKeyTree($p.SubKey, $false)
}

function Test-WFRegEqual($Current, $Wanted, [string]$Kind) {
    if ($null -eq $Current) { return $false }
    $w = ConvertTo-WFRegData $Wanted $Kind
    if ($Kind -in 'Binary', 'MultiString') { return (@($Current) -join ',') -eq (@($w) -join ',') }
    if ($Kind -in 'DWord', 'QWord') { return [int64]$Current -eq [int64]$w }
    [string]$Current -eq [string]$w
}

# ------------------------------------------------------------------ default user profile (new accounts)
function Get-WFDefaultProfilePath {
    $v = Get-WFRegValue 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList' 'Default'
    if ($v.Exists -and $v.Value) { [Environment]::ExpandEnvironmentVariables([string]$v.Value) } else { "$env:SystemDrive\Users\Default" }
}

# Maps an HKCU path to the mounted default-profile hive. Classes live in a separate hive, so they are skipped.
function ConvertTo-WFDefaultUserPath([string]$Path) {
    if ($Path -notlike 'HKCU:\*' -or $Path -like 'HKCU:\Software\Classes*') { return $null }
    "HKU:\$Script:WFDefaultHive\" + $Path.Substring(6)
}

function Mount-WFDefaultHive {
    if (Test-WFRegKey "HKU:\$Script:WFDefaultHive") { return }
    $file = Join-Path (Get-WFDefaultProfilePath) 'NTUSER.DAT'
    if (-not (Test-Path -LiteralPath $file)) { throw "Default user profile not found at $file" }
    $out = & reg.exe load "HKU\$Script:WFDefaultHive" $file 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Could not load the default user profile: $($out -join ' ')" }
}

function Dismount-WFDefaultHive {
    if (-not (Test-WFRegKey "HKU:\$Script:WFDefaultHive")) { return }
    $out = $null
    for ($i = 0; $i -lt 6; $i++) {
        [GC]::Collect(); [GC]::WaitForPendingFinalizers()
        $out = & reg.exe unload "HKU\$Script:WFDefaultHive" 2>&1
        if ($LASTEXITCODE -eq 0) { return }
        Start-Sleep -Milliseconds 500
    }
    Write-WFLog "Could not unload the default profile (it is released at the next restart): $($out -join ' ')" Warn
}

# ------------------------------------------------------------------ services
$Script:WFStartNames = @{ 0 = 'boot'; 1 = 'system'; 2 = 'auto'; 3 = 'demand'; 4 = 'disabled' }

function Get-WFServiceStart([string]$Name) {
    $v = Get-WFRegValue "HKLM:\SYSTEM\CurrentControlSet\Services\$Name" 'Start'
    if (-not $v.Exists) { return $null }
    $d = Get-WFRegValue "HKLM:\SYSTEM\CurrentControlSet\Services\$Name" 'DelayedAutostart'
    [pscustomobject]@{ Start = [int]$v.Value; Delayed = [bool]($d.Exists -and $d.Value -eq 1) }
}

function Set-WFServiceStart([string]$Name, [string]$Mode) {
    # Mode: auto | delayed-auto | demand | disabled
    $out = & sc.exe config $Name start= $Mode 2>&1
    if ($LASTEXITCODE -ne 0) { throw "sc.exe config $Name start= $Mode failed: $($out -join ' ')" }
}

# ------------------------------------------------------------------ scheduled tasks (COM API: much faster than the cmdlets)
function Split-WFTaskPath([string]$Full) {
    $i = $Full.LastIndexOf('\')
    [pscustomobject]@{ Path = $Full.Substring(0, $i + 1); Name = $Full.Substring($i + 1) }
}

function Get-WFTaskService {
    if (-not $Script:WFTaskSvc) {
        $Script:WFTaskSvc = New-Object -ComObject Schedule.Service
        $Script:WFTaskSvc.Connect()
    }
    $Script:WFTaskSvc
}

function Get-WFTask([string]$Full) {
    $t = Split-WFTaskPath $Full
    try {
        $folder = if ($t.Path -eq '\') { '\' } else { $t.Path.TrimEnd('\') }
        $task = (Get-WFTaskService).GetFolder($folder).GetTask($t.Name)
        [pscustomobject]@{ Task = $task; Enabled = [bool]$task.Enabled }
    } catch { $null }
}

function Set-WFTaskEnabled([string]$Full, [bool]$Enabled) {
    $t = Get-WFTask $Full
    if (-not $t) { throw "Task $Full not found" }
    $t.Task.Enabled = $Enabled
    if ((Get-WFTask $Full).Enabled -ne $Enabled) { throw "Task $Full did not change (access denied?)" }
}

# ------------------------------------------------------------------ one-way actions
function Get-WFOneDriveUninstaller {
    foreach ($root in 'HKCU:', 'HKLM:') {
        foreach ($sub in 'Software\Microsoft\Windows\CurrentVersion\Uninstall\OneDriveSetup.exe',
                         'Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\OneDriveSetup.exe') {
            $v = Get-WFRegValue "$root\$sub" 'UninstallString'
            if ($v.Exists -and $v.Value) { return [string]$v.Value }
        }
    }
    $null
}

# OneDrive comes either as a classic program (with an uninstaller) or, on newer builds,
# as the Store package Microsoft.OneDriveSync. Either counts as installed.
function Get-WFOneDriveInfo {
    [pscustomobject]@{
        Uninstaller = Get-WFOneDriveUninstaller
        Packages    = @(Get-AppxPackage -Name 'Microsoft.OneDriveSync' -ErrorAction SilentlyContinue)
    }
}

function Test-WFAction([string]$Action) {
    switch ($Action) {
        'UninstallOneDrive' { $i = Get-WFOneDriveInfo; return [bool]($i.Uninstaller -or $i.Packages.Count) }   # $true = still something to do
    }
    $false
}

function Invoke-WFAction([string]$Action) {
    switch ($Action) {
        'UninstallOneDrive' {
            $info = Get-WFOneDriveInfo
            if (-not $info.Uninstaller -and -not $info.Packages.Count) { Write-WFLog 'OneDrive is not installed.' Ok; return }
            Get-Process OneDrive, FileCoAuth -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
            if ($info.Uninstaller -and ($info.Uninstaller -match '^\s*"([^"]+)"\s*(.*)$' -or $info.Uninstaller -match '^\s*(\S+)\s*(.*)$')) {
                $exe = $Matches[1]; $argLine = $Matches[2]
                if ($argLine -notmatch '/uninstall') { $argLine = "$argLine /uninstall".Trim() }
                if ($argLine -notmatch '/silent') { $argLine = "$argLine /silent" }
                $p = Start-Process -FilePath $exe -ArgumentList $argLine -Wait -PassThru -WindowStyle Hidden
                if ($p.ExitCode -ne 0) { throw "OneDrive uninstaller exited with code $($p.ExitCode)" }
                Write-WFLog 'Classic OneDrive program uninstalled.' Ok
            }
            if ($info.Packages.Count) {
                try { Get-AppxPackage -AllUsers -Name 'Microsoft.OneDriveSync' -ErrorAction Stop | Remove-AppxPackage -AllUsers -ErrorAction Stop }
                catch { Get-AppxPackage -Name 'Microsoft.OneDriveSync' | Remove-AppxPackage -ErrorAction Stop }
                try {
                    Get-AppxProvisionedPackage -Online -ErrorAction Stop | Where-Object DisplayName -eq 'Microsoft.OneDriveSync' |
                        ForEach-Object { Remove-AppxProvisionedPackage -Online -PackageName $_.PackageName -AllUsers -ErrorAction Stop | Out-Null }
                } catch { Write-WFLog "Could not deprovision the OneDrive package: $($_.Exception.Message)" Warn }
                Write-WFLog 'OneDrive app package removed.' Ok
            }
            # Stop OneDrive from installing itself into accounts created later.
            try {
                Mount-WFDefaultHive
                Remove-WFRegValue "HKU:\$Script:WFDefaultHive\Software\Microsoft\Windows\CurrentVersion\Run" 'OneDriveSetup'
            } catch { Write-WFLog "Could not update the default profile: $($_.Exception.Message)" Warn }
            finally { Dismount-WFDefaultHive }
            Write-WFLog 'OneDrive uninstalled. Files in your OneDrive folder were not touched.' Ok
        }
        default { throw "Unknown action $Action" }
    }
}

# ------------------------------------------------------------------ tweak state
# Returns 'Applied' | 'Partial' | 'NotApplied' | 'NotApplicable'
function Get-WFTweakState($Tweak) {
    $total = 0; $done = 0
    foreach ($op in $Tweak.Ops) {
        if ($op.ContainsKey('Path')) {
            if ($op.BestEffort) { continue }   # Windows may overwrite these; the main op decides the state
            $total++
            $cur = Get-WFRegValue $op.Path $op.Name
            if ($cur.Exists -and (Test-WFRegEqual $cur.Value $op.Value $op.Kind)) { $done++ }
        } elseif ($op.ContainsKey('Service')) {
            $s = Get-WFServiceStart $op.Service
            if (-not $s) { continue }
            $total++
            $want = if ($op.Start -eq 'Disabled') { 4 } else { 3 }
            if ($s.Start -ge $want) { $done++ }
        } elseif ($op.ContainsKey('Task')) {
            $t = Get-WFTask $op.Task
            if (-not $t) { continue }
            $total++
            if (-not $t.Enabled) { $done++ }
        } elseif ($op.ContainsKey('Action')) {
            $total++
            if (-not (Test-WFAction $op.Action)) { $done++ }
        }
    }
    if ($total -eq 0) { return 'NotApplicable' }
    if ($done -eq $total) { return 'Applied' }
    if ($done -gt 0) { return 'Partial' }
    'NotApplied'
}

# ------------------------------------------------------------------ backup files
function New-WFBackup([string]$Label) {
    if (-not $Script:WFDryRun -and -not (Test-Path -LiteralPath $Script:WFBackupDir)) { New-Item -ItemType Directory -Path $Script:WFBackupDir -Force | Out-Null }
    $file = Join-Path $Script:WFBackupDir ('backup-{0:yyyyMMdd-HHmmss}.json' -f (Get-Date))
    $i = 1; while (Test-Path -LiteralPath $file) { $file = Join-Path $Script:WFBackupDir ('backup-{0:yyyyMMdd-HHmmss}-{1}.json' -f (Get-Date), $i++) }
    [pscustomobject]@{
        File = $file
        Data = [ordered]@{
            Version  = 1
            Created  = (Get-Date).ToString('s')
            Computer = $env:COMPUTERNAME
            User     = "$env:USERDOMAIN\$env:USERNAME"
            Label    = $Label
            Restored = $null
            Items    = New-Object System.Collections.ArrayList
        }
    }
}

function Save-WFBackup($Backup) {
    if ($Script:WFDryRun) { return }
    $Backup.Data | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $Backup.File -Encoding UTF8
}

function Read-WFBackupFile([string]$File) {
    $d = Get-Content -LiteralPath $File -Raw | ConvertFrom-Json
    # Older backups only had a file-level Restored date; carry it down to the items.
    if ($d.Restored) { foreach ($i in $d.Items) { if (-not $i.Restored) { $i | Add-Member -NotePropertyName Restored -NotePropertyValue $d.Restored -Force } } }
    $d
}

function Test-WFUndoableItem($Item) { $Item.Kind -in 'Reg', 'Service', 'Task' -and -not $Item.Restored }

function Get-WFBackups {
    if (-not (Test-Path -LiteralPath $Script:WFBackupDir)) { return @() }
    Get-ChildItem -LiteralPath $Script:WFBackupDir -Filter 'backup-*.json' | Sort-Object Name -Descending | ForEach-Object {
        try {
            $d = Read-WFBackupFile $_.FullName
            [pscustomobject]@{
                File     = $_.FullName
                Created  = [datetime]$d.Created
                Label    = $d.Label
                Count    = @($d.Items | Where-Object { Test-WFUndoableItem $_ }).Count
                Tweaks   = @($d.Items | Where-Object Tweak | ForEach-Object Tweak | Select-Object -Unique)
                Apps     = @($d.Items | Where-Object Kind -eq 'App' | ForEach-Object Package)
                Restored = $d.Restored
            }
        } catch { }
    }
}

# tweak id -> backup files (newest first) that still hold undoable items for it
function Get-WFBackupIndex {
    $index = @{}
    foreach ($b in (Get-WFBackups)) {
        $d = Read-WFBackupFile $b.File
        foreach ($id in @($d.Items | Where-Object { (Test-WFUndoableItem $_) -and $_.Tweak } | ForEach-Object Tweak | Select-Object -Unique)) {
            if (-not $index[$id]) { $index[$id] = New-Object System.Collections.ArrayList }
            [void]$index[$id].Add($b.File)
        }
    }
    $index
}

# ------------------------------------------------------------------ applied-state file (for drift detection)
function Get-WFStateData {
    if (Test-Path -LiteralPath $Script:WFStatePath) {
        try {
            $d = Get-Content -LiteralPath $Script:WFStatePath -Raw | ConvertFrom-Json
            return [pscustomobject]@{ AppliedTweaks = @($d.AppliedTweaks | Where-Object { $_ }); RemovedApps = @($d.RemovedApps | Where-Object { $_ }) }
        } catch { }
    }
    # First run of this version: rebuild from existing backups.
    $tw = New-Object System.Collections.Generic.HashSet[string]
    $ap = New-Object System.Collections.Generic.HashSet[string]
    foreach ($b in (Get-WFBackups)) {
        $d = Read-WFBackupFile $b.File
        foreach ($i in $d.Items) {
            if ((Test-WFUndoableItem $i) -and $i.Tweak) { [void]$tw.Add($i.Tweak) }
            elseif ($i.Kind -eq 'Action' -and $i.Tweak) { [void]$tw.Add($i.Tweak) }
            elseif ($i.Kind -eq 'App') { [void]$ap.Add($i.Package) }
        }
    }
    # Only count tweaks that are actually in effect now (a failed tweak also leaves items in its backup).
    $live = @($tw | Where-Object { $id = $_; $t = $Script:Tweaks | Where-Object Id -eq $id | Select-Object -First 1; $t -and (Get-WFTweakState $t) -in 'Applied', 'Partial' })
    $state = [pscustomobject]@{ AppliedTweaks = $live; RemovedApps = @($ap) }
    if (-not $Script:WFDryRun -and ($tw.Count -or $ap.Count)) { $state | ConvertTo-Json | Set-Content -LiteralPath $Script:WFStatePath -Encoding UTF8 }
    $state
}

function Update-WFState([string[]]$AddTweaks = @(), [string[]]$RemoveTweaks = @(), [string[]]$AddApps = @(), [string[]]$RemoveApps = @()) {
    if ($Script:WFDryRun) { return }
    $s = Get-WFStateData
    $tw = @(@($s.AppliedTweaks) + $AddTweaks | Where-Object { $_ -and $RemoveTweaks -notcontains $_ } | Select-Object -Unique)
    $ap = @(@($s.RemovedApps) + $AddApps | Where-Object { $_ -and $RemoveApps -notcontains $_ } | Select-Object -Unique)
    [pscustomobject]@{ AppliedTweaks = $tw; RemovedApps = $ap } | ConvertTo-Json | Set-Content -LiteralPath $Script:WFStatePath -Encoding UTF8
}

# Things you applied earlier that Windows (usually a feature update) has put back.
function Get-WFDrift([string[]]$Installed) {
    $s = Get-WFStateData
    $tweaks = foreach ($id in $s.AppliedTweaks) {
        $t = $Script:Tweaks | Where-Object Id -eq $id | Select-Object -First 1
        if ($t -and (Get-WFTweakState $t) -in 'NotApplied', 'Partial') { $t }
    }
    if (-not $Installed) { $Installed = @(Get-AppxPackage -ErrorAction SilentlyContinue | ForEach-Object Name) }
    $apps = @($s.RemovedApps | Where-Object { $Installed -contains $_ })
    [pscustomobject]@{ Tweaks = @($tweaks); Apps = @($apps) }
}

# ------------------------------------------------------------------ apply one op (records undo info first)
function Invoke-WFOp($Op, $Backup, [string]$TweakId, [string]$Note = '') {
    if ($Op.ContainsKey('Path')) {
        $cur = Get-WFRegValue $Op.Path $Op.Name
        $rec = [ordered]@{
            Kind = 'Reg'; Tweak = $TweakId; Path = $Op.Path; Name = $Op.Name
            Existed = $cur.Exists; Value = $cur.Value; ValueKind = $cur.Kind
            CreatedKey = (Get-WFMissingKeyRoot $Op.Path)
        }
        if ($cur.Value -is [byte[]]) { $rec.Value = @($cur.Value | ForEach-Object { [int]$_ }) }
        [void]$Backup.Data.Items.Add($rec); Save-WFBackup $Backup
        $shown = if ($Op.Name) { $Op.Name } else { '(default)' }
        if (-not $Script:WFDryRun) {
            try { Set-WFRegValue $Op.Path $Op.Name $Op.Value $Op.Kind }
            catch {
                if (-not $Op.BestEffort) { throw }
                $Backup.Data.Items.Remove($rec); Save-WFBackup $Backup
                Write-WFLog "skipped $($Op.Path)\$shown (Windows protects it; the policy setting covers it)"
                return
            }
        }
        Write-WFLog ("reg  {0}\{1} = {2}{3}" -f $Op.Path, $shown, $Op.Value, $Note)
    }
    elseif ($Op.ContainsKey('Service')) {
        $s = Get-WFServiceStart $Op.Service
        if (-not $s) { Write-WFLog "service $($Op.Service) not present - skipped"; return }
        $mode = if ($Op.Start -eq 'Disabled') { 'disabled' } else { 'demand' }
        [void]$Backup.Data.Items.Add([ordered]@{ Kind = 'Service'; Tweak = $TweakId; Name = $Op.Service; Start = $s.Start; Delayed = $s.Delayed })
        Save-WFBackup $Backup
        if (-not $Script:WFDryRun) {
            Set-WFServiceStart $Op.Service $mode
            if ($mode -eq 'disabled') { Stop-Service -Name $Op.Service -Force -ErrorAction SilentlyContinue }
        }
        Write-WFLog "service $($Op.Service) -> $mode"
    }
    elseif ($Op.ContainsKey('Task')) {
        $t = Get-WFTask $Op.Task
        if (-not $t) { Write-WFLog "task $($Op.Task) not present - skipped"; return }
        [void]$Backup.Data.Items.Add([ordered]@{ Kind = 'Task'; Tweak = $TweakId; Task = $Op.Task; WasEnabled = $t.Enabled })
        Save-WFBackup $Backup
        if (-not $Script:WFDryRun) { Set-WFTaskEnabled $Op.Task $false }
        Write-WFLog "task $($Op.Task) -> disabled"
    }
    elseif ($Op.ContainsKey('Action')) {
        [void]$Backup.Data.Items.Add([ordered]@{ Kind = 'Action'; Tweak = $TweakId; Action = $Op.Action })
        Save-WFBackup $Backup
        if ($Script:WFDryRun) { Write-WFLog "action $($Op.Action) (dry run)" } else { Invoke-WFAction $Op.Action }
    }
}

# ------------------------------------------------------------------ apps
function Get-WFAppStatus {
    # Returns installed removable packages for the current user, matched against the catalog.
    $installed = Get-AppxPackage -ErrorAction SilentlyContinue |
        Where-Object { -not $_.IsFramework -and $_.SignatureKind -ne 'System' -and -not $_.NonRemovable } |
        Sort-Object Name -Unique
    foreach ($pkg in $installed) {
        $cat = $Script:AppCatalog | Where-Object { $pkg.Name -like $_.Pattern } | Select-Object -First 1
        if ($cat) {
            [pscustomobject]@{ Package = $pkg.Name; Name = $cat.Name; Desc = $cat.Desc; Rec = [bool]$cat.Rec; Known = $true }
        } elseif (-not (Test-WFProtectedApp $pkg.Name)) {
            $pub = ($pkg.Publisher -replace '^CN=([^,]+).*$', '$1')
            [pscustomobject]@{ Package = $pkg.Name; Name = (Get-WFAppFriendlyName $pkg.Name); Desc = "$($pkg.Name)  -  publisher: $pub"; Rec = $false; Known = $false }
        }
    }
}

function Get-WFAppFriendlyName([string]$Package) {
    $cat = $Script:AppCatalog | Where-Object { $Package -like $_.Pattern } | Select-Object -First 1
    if ($cat) { return $cat.Name }
    if ($Script:FriendlyAppNames -and $Script:FriendlyAppNames[$Package]) { return $Script:FriendlyAppNames[$Package] }
    $Package
}

function Test-WFProtectedApp([string]$Name) {
    foreach ($p in $Script:ProtectedApps) { if ($Name -like $p) { return $true } }
    $false
}

function Test-WFRemovableApp([string]$Name) {
    if ($Script:AppCatalog | Where-Object { $Name -like $_.Pattern }) { return $true }
    -not (Test-WFProtectedApp $Name)
}

function Remove-WFApp([string]$Name, [bool]$AllUsers, $Backup) {
    if (-not (Test-WFRemovableApp $Name)) { Write-WFLog "$Name is protected - skipped" Warn; return $false }
    [void]$Backup.Data.Items.Add([ordered]@{ Kind = 'App'; Package = $Name; AllUsers = $AllUsers })
    Save-WFBackup $Backup
    if ($Script:WFDryRun) { Write-WFLog "remove app $Name (dry run)"; return $true }

    $removed = $false
    if ($AllUsers) {
        try {
            $pk = @(Get-AppxPackage -AllUsers -Name $Name -ErrorAction Stop)
            if ($pk.Count) { $pk | Remove-AppxPackage -AllUsers -ErrorAction Stop; $removed = $true }
        } catch { Write-WFLog "all-users removal of $Name failed, trying current user: $($_.Exception.Message)" Warn }
    }
    if (-not $removed) {
        $pk = @(Get-AppxPackage -Name $Name -ErrorAction SilentlyContinue)
        if ($pk.Count) { $pk | Remove-AppxPackage -ErrorAction Stop }
    }
    if ($AllUsers) {
        try {
            if (-not $Script:WFProvisioned) { $Script:WFProvisioned = @(Get-AppxProvisionedPackage -Online -ErrorAction Stop) }
            $Script:WFProvisioned | Where-Object { $_.DisplayName -eq $Name } | ForEach-Object {
                Remove-AppxProvisionedPackage -Online -PackageName $_.PackageName -AllUsers -ErrorAction Stop | Out-Null
                Write-WFLog "deprovisioned $Name (won't come back for new users)"
            }
        } catch { Write-WFLog "could not deprovision ${Name}: $($_.Exception.Message)" Warn }
    }
    Write-WFLog "removed app $Name" Ok
    $true
}

# ------------------------------------------------------------------ presets
function Get-WFPresetTweakIds([string]$Name) {
    $rec = @($Script:Tweaks | Where-Object Rec | ForEach-Object Id)
    switch ($Name) {
        'Minimal'     { @($Script:Presets.Minimal.Tweaks) }
        'Recommended' { $rec }
        'Aggressive'  { @($rec + $Script:Presets.Aggressive.ExtraTweaks | Select-Object -Unique) }
        default       { throw "Unknown preset $Name" }
    }
}

function Test-WFPresetApp([string]$Name, [string]$Package, [bool]$Rec) {
    $match = { param($list) foreach ($p in $list) { if ($Package -like $p) { return $true } }; $false }
    switch ($Name) {
        'Minimal'     { & $match $Script:Presets.Minimal.Apps }
        'Recommended' { $Rec }
        'Aggressive'  { $Rec -or (& $match $Script:Presets.Aggressive.ExtraApps) }
        default       { $false }
    }
}

function Export-WFSelection([string]$Path, [string[]]$Tweaks, [string[]]$Apps, [hashtable]$Options) {
    [ordered]@{
        Format = 'WindowsFixer.Selection'; Version = 1; Created = (Get-Date).ToString('s')
        Tweaks = @($Tweaks); Apps = @($Apps); Options = $Options
    } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $Path -Encoding UTF8
}

function Import-WFSelection([string]$Path) {
    $d = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    if ($d.Format -ne 'WindowsFixer.Selection') { throw 'This is not a WindowsFixer selection file.' }
    [pscustomobject]@{ Tweaks = @($d.Tweaks); Apps = @($d.Apps); Options = $d.Options }
}

# ------------------------------------------------------------------ restore point
function New-WFRestorePoint {
    if ($Script:WFDryRun) { Write-WFLog 'restore point (dry run)'; return $true }
    $key = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $freq = Get-WFRegValue $key 'SystemRestorePointCreationFrequency'
    try {
        Write-WFLog 'Creating a System Restore point (this can take a minute)...' Step
        try { Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop } catch { }
        Set-WFRegValue $key 'SystemRestorePointCreationFrequency' 0 'DWord'   # lift the 1-per-24h limit
        Checkpoint-Computer -Description 'WindowsFixer' -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop
        Write-WFLog 'Restore point created.' Ok
        $true
    } catch {
        Write-WFLog "Could not create a restore point: $($_.Exception.Message)" Warn
        $false
    } finally {
        if ($freq.Exists) { Set-WFRegValue $key 'SystemRestorePointCreationFrequency' $freq.Value 'DWord' }
        else { Remove-WFRegValue $key 'SystemRestorePointCreationFrequency' }
    }
}

# ------------------------------------------------------------------ main entry points
# $Progress: optional scriptblock called with (done, total)
function Invoke-WFApply {
    param(
        [string[]]$TweakIds = @(),
        [string[]]$Apps = @(),
        [bool]$AllUsers = $true,
        [bool]$RestorePoint = $true,
        [bool]$DefaultUser = $false,
        [scriptblock]$Progress
    )
    $tweaks = @($Script:Tweaks | Where-Object { $TweakIds -contains $_.Id })
    $total = $tweaks.Count + $Apps.Count; $n = 0
    $result = [pscustomobject]@{ Ok = 0; Failed = 0; NeedsExplorer = $false; BackupFile = $null }
    if ($total -eq 0) { Write-WFLog 'Nothing selected.' Warn; return $result }

    Write-WFLog ("Starting: {0} tweak(s), {1} app(s){2}" -f $tweaks.Count, $Apps.Count, $(if ($Script:WFDryRun) { ' [DRY RUN]' })) Step
    Save-WFBaseline
    if ($RestorePoint) {
        if (-not (New-WFRestorePoint)) { Write-WFLog 'Continuing without a restore point; WindowsFixer''s own backup is still made.' Warn }
    }

    $backup = New-WFBackup ("{0} tweaks, {1} apps" -f $tweaks.Count, $Apps.Count)
    $result.BackupFile = $backup.File
    $okTweaks = New-Object System.Collections.ArrayList
    $okApps = New-Object System.Collections.ArrayList

    $mounted = $false
    if ($DefaultUser -and ($tweaks.Ops | Where-Object { $_.Path -like 'HKCU:\*' })) {
        if ($Script:WFDryRun) { Write-WFLog 'per-user settings would also be written to the default profile (dry run)' }
        else {
            try { Mount-WFDefaultHive; $mounted = $true; Write-WFLog 'Per-user settings will also apply to new user accounts.' }
            catch { Write-WFLog "New user accounts will not get these settings: $($_.Exception.Message)" Warn }
        }
    }

    try {
        foreach ($t in $tweaks) {
            Write-WFLog $t.Title Step
            $firstItem = $backup.Data.Items.Count
            try {
                foreach ($op in $t.Ops) {
                    Invoke-WFOp $op $backup $t.Id
                    if ($mounted -and $op.ContainsKey('Path')) {
                        $dp = ConvertTo-WFDefaultUserPath $op.Path
                        if ($dp) { $o2 = $op.Clone(); $o2.Path = $dp; Invoke-WFOp $o2 $backup $t.Id '  (new accounts)' }
                    }
                }
                $result.Ok++; [void]$okTweaks.Add($t.Id)
                if ($t.Explorer) { $result.NeedsExplorer = $true }
            } catch {
                $result.Failed++
                $msg = $_.Exception.Message
                if ($msg -match 'unauthorized|access.*denied') {
                    $msg = 'Windows protects this setting from being changed by scripts.'
                    if ($t.SettingsUri) { $msg += ' Use "Open Settings" on its row to change it there.' }
                }
                Write-WFLog "Failed: $msg" Error
                # All-or-nothing: put back whatever part of this tweak already went through.
                $partial = @($backup.Data.Items | Select-Object -Skip $firstItem)
                if ($partial.Count) {
                    [array]::Reverse($partial)
                    foreach ($i in $partial) { try { Restore-WFItem ([pscustomobject]$i) } catch { } }
                    $backup.Data.Items.RemoveRange($firstItem, $backup.Data.Items.Count - $firstItem)
                    Save-WFBackup $backup
                    Write-WFLog 'Rolled back the parts of this tweak that were already applied.'
                }
            }
            $n++; if ($Progress) { & $Progress $n $total }
        }
    } finally { if ($mounted) { Dismount-WFDefaultHive } }

    foreach ($a in $Apps) {
        Write-WFLog "Removing app $a" Step
        try { if (Remove-WFApp $a $AllUsers $backup) { $result.Ok++; [void]$okApps.Add($a) } }
        catch { $result.Failed++; Write-WFLog "Failed to remove ${a}: $($_.Exception.Message)" Error }
        $n++; if ($Progress) { & $Progress $n $total }
    }

    Save-WFBackup $backup
    Update-WFState -AddTweaks $okTweaks -AddApps $okApps
    $lvl = if ($result.Failed) { 'Warn' } else { 'Ok' }
    $undo = if ($Script:WFDryRun) { 'dry run - nothing changed, no backup written' } else { "undo file: $(Split-Path $backup.File -Leaf)" }
    Write-WFLog ("Done. {0} succeeded, {1} failed ({2})." -f $result.Ok, $result.Failed, $undo) $lvl
    $result
}

# Puts one recorded item (registry value, service start type, task) back the way it was.
function Restore-WFItem($i) {
    switch ($i.Kind) {
        'Reg' {
            if ($Script:WFDryRun) { Write-WFLog "undo reg $($i.Path)\$($i.Name) (dry run)"; return }
            if ($i.CreatedKey) {
                Remove-WFRegKey $i.CreatedKey
                Write-WFLog "removed key $($i.CreatedKey)"
            } elseif ($i.Existed) {
                Set-WFRegValue $i.Path $i.Name $i.Value $i.ValueKind
                Write-WFLog "restored $($i.Path)\$($i.Name) = $($i.Value)"
            } else {
                Remove-WFRegValue $i.Path $i.Name
                Write-WFLog "removed value $($i.Path)\$($i.Name)"
            }
        }
        'Service' {
            $mode = if ($i.Start -eq 2 -and $i.Delayed) { 'delayed-auto' } else { $Script:WFStartNames[[int]$i.Start] }
            if (-not $Script:WFDryRun) { Set-WFServiceStart $i.Name $mode }
            Write-WFLog "service $($i.Name) -> $mode"
        }
        'Task' {
            if ($i.WasEnabled -and (Get-WFTask $i.Task)) {
                if (-not $Script:WFDryRun) { Set-WFTaskEnabled $i.Task $true }
                Write-WFLog "task $($i.Task) -> enabled"
            }
        }
    }
}

# Restores a backup file. With -TweakId, only that tweak's items are restored.
function Invoke-WFRestore([string]$File, [string]$TweakId) {
    $d = Read-WFBackupFile $File
    $items = @($d.Items | Where-Object { (Test-WFUndoableItem $_) -or $_.Kind -in 'App', 'Action' })
    if ($TweakId) { $items = @($items | Where-Object { $_.Tweak -eq $TweakId -and $_.Kind -notin 'App', 'Action' }) }
    [array]::Reverse($items)
    $ok = 0; $fail = 0; $done = New-Object System.Collections.ArrayList
    Write-WFLog ("Restoring {0}{1}" -f (Split-Path $File -Leaf), $(if ($TweakId) { " (only '$TweakId')" })) Step

    $needsHive = [bool]($items | Where-Object { $_.Kind -eq 'Reg' -and $_.Path -like "HKU:\$Script:WFDefaultHive\*" })
    $hiveOk = $false
    if ($needsHive -and -not $Script:WFDryRun) {
        try { Mount-WFDefaultHive; $hiveOk = $true } catch { Write-WFLog "Default profile unavailable, its settings are skipped: $($_.Exception.Message)" Warn }
    }
    try {
        foreach ($i in $items) {
            try {
                switch ($i.Kind) {
                    'Reg' {
                        if ($i.Path -like "HKU:\$Script:WFDefaultHive\*" -and -not $hiveOk -and -not $Script:WFDryRun) { break }
                        Restore-WFItem $i; $ok++; [void]$done.Add($i)
                    }
                    { $_ -in 'Service', 'Task' } { Restore-WFItem $i; $ok++; [void]$done.Add($i) }
                    'App'    { Write-WFLog "App $($i.Package) was removed - use 'Find in Store' on the Backups page to get it back." Warn }
                    'Action' { Write-WFLog "$($i.Action) cannot be undone automatically." Warn }
                }
            } catch {
                $fail++
                Write-WFLog "Failed to restore item: $($_.Exception.Message)" Error
            }
        }
    } finally { if ($hiveOk) { Dismount-WFDefaultHive } }

    if (-not $Script:WFDryRun) {
        $now = (Get-Date).ToString('s')
        foreach ($i in $done) { $i | Add-Member -NotePropertyName Restored -NotePropertyValue $now -Force }
        if (-not @($d.Items | Where-Object { Test-WFUndoableItem $_ }).Count) { $d.Restored = $now }
        $d | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $File -Encoding UTF8
        $tweakIds = if ($TweakId) { @($TweakId) } else { @($d.Items | Where-Object Tweak | ForEach-Object Tweak | Select-Object -Unique) }
        Update-WFState -RemoveTweaks $tweakIds
    }
    Write-WFLog ("Restore finished. {0} restored, {1} failed." -f $ok, $fail) $(if ($fail) { 'Warn' } else { 'Ok' })
    [pscustomobject]@{ Ok = $ok; Failed = $fail }
}

# Puts back the Windows default for a tweak that has no backup (e.g. it was changed by another tool).
function Reset-WFTweak($Tweak) {
    Write-WFLog "Resetting '$($Tweak.Title)' to the Windows default" Step
    foreach ($op in $Tweak.Ops) {
        if ($op.ContainsKey('Path')) {
            if ($Script:WFDryRun) { Write-WFLog "reset $($op.Path)\$($op.Name) (dry run)"; continue }
            if ($op.ResetDeletesKey) { Remove-WFRegKey $op.Path; Write-WFLog "removed key $($op.Path)" }
            else { Remove-WFRegValue $op.Path $op.Name; Write-WFLog "removed value $($op.Path)\$($op.Name)" }
        } elseif ($op.ContainsKey('Service')) {
            $def = $Script:ServiceDefaults[$op.Service]
            if ($def -and (Get-WFServiceStart $op.Service)) {
                if (-not $Script:WFDryRun) { Set-WFServiceStart $op.Service $def }
                Write-WFLog "service $($op.Service) -> $def"
            }
        } elseif ($op.ContainsKey('Task')) {
            if (Get-WFTask $op.Task) {
                if (-not $Script:WFDryRun) { Set-WFTaskEnabled $op.Task $true }
                Write-WFLog "task $($op.Task) -> enabled"
            }
        }
    }
}

# Undo one tweak: restore it from every backup that holds it (newest first, so the oldest
# original value wins); if no backup exists, reset it to the Windows default.
function Undo-WFTweak([string]$TweakId) {
    $t = $Script:Tweaks | Where-Object Id -eq $TweakId | Select-Object -First 1
    if (-not $t) { throw "Unknown tweak $TweakId" }
    $files = (Get-WFBackupIndex)[$TweakId]
    if ($files -and $files.Count) { foreach ($f in $files) { Invoke-WFRestore $f -TweakId $TweakId | Out-Null } }
    else { Reset-WFTweak $t; Update-WFState -RemoveTweaks $TweakId }
    Write-WFLog "'$($t.Title)' undone." Ok
    [pscustomobject]@{ NeedsExplorer = [bool]$t.Explorer }
}

function Restart-WFExplorer {
    Write-WFLog 'Restarting Explorer...' Step
    Get-Process explorer -ErrorAction SilentlyContinue | Stop-Process -Force
    # Windows restarts the shell by itself (as the normal, non-elevated user). Only start it if it doesn't.
    for ($i = 0; $i -lt 20; $i++) {
        Start-Sleep -Milliseconds 400
        if (Get-Process explorer -ErrorAction SilentlyContinue) { Write-WFLog 'Explorer restarted.' Ok; return }
    }
    Start-Process explorer.exe
    Write-WFLog 'Explorer started.' Ok
}

# ------------------------------------------------------------------ metrics (before / after)
function Get-WFMetrics {
    $os = Get-CimInstance Win32_OperatingSystem
    [pscustomobject]@{
        Time       = (Get-Date).ToString('s')
        Processes  = @(Get-Process).Count
        Services   = @(Get-Service | Where-Object Status -eq 'Running').Count
        RamUsedGB  = [math]::Round(($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / 1MB, 1)
        RamTotalGB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
        UptimeMin  = [int]((Get-Date) - $os.LastBootUpTime).TotalMinutes
        Startup    = @(Get-WFStartupItems | Where-Object Enabled).Count
    }
}

function Get-WFBaseline {
    if (-not (Test-Path -LiteralPath $Script:WFMetricsPath)) { return $null }
    try { (Get-Content -LiteralPath $Script:WFMetricsPath -Raw | ConvertFrom-Json).Baseline } catch { $null }
}

# Recorded once, right before the first change WindowsFixer makes.
function Save-WFBaseline([switch]$Force) {
    if ($Script:WFDryRun) { return }
    if (-not $Force -and (Test-Path -LiteralPath $Script:WFMetricsPath)) { return }
    try { @{ Baseline = Get-WFMetrics } | ConvertTo-Json | Set-Content -LiteralPath $Script:WFMetricsPath -Encoding UTF8 } catch { }
}

# ------------------------------------------------------------------ disk cleanup
# Size of a folder tree. Never follows junctions or symlinks out of the folder.
function Measure-WFTree([string]$Path, [int]$MinAgeHours = 0, [string]$Filter = '*') {
    $total = [int64]0
    if (-not $Path -or -not [IO.Directory]::Exists($Path)) { return $total }
    $cut = (Get-Date).AddHours(-$MinAgeHours)
    $root = New-Object IO.DirectoryInfo $Path
    $stack = New-Object System.Collections.Stack
    $stack.Push($root)
    while ($stack.Count) {
        $dir = $stack.Pop()
        $pattern = if ([object]::ReferenceEquals($dir, $root)) { $Filter } else { '*' }   # filter applies to the top level only
        try { $entries = $dir.GetFileSystemInfos($pattern) } catch { continue }
        foreach ($e in $entries) {
            if ($e.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            if ($e -is [IO.DirectoryInfo]) { $stack.Push($e) }
            elseif ($e.LastWriteTime -lt $cut) { $total += $e.Length }
        }
    }
    $total
}

# Deletes the contents of a folder (not the folder). Locked/in-use files are skipped.
# Junctions and symlinks are unlinked, never followed.
function Clear-WFTree([string]$Path, [int]$MinAgeHours = 0, [string]$Filter = '*') {
    if (-not $Path -or -not [IO.Directory]::Exists($Path)) { return }
    $cut = (Get-Date).AddHours(-$MinAgeHours)
    $root = New-Object IO.DirectoryInfo $Path
    try { $entries = $root.GetFileSystemInfos($Filter) } catch { return }
    foreach ($e in $entries) {
        try {
            if ($e.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                if ($e -is [IO.DirectoryInfo]) { [IO.Directory]::Delete($e.FullName, $false) } else { $e.Delete() }
            } elseif ($e -is [IO.DirectoryInfo]) {
                Clear-WFTree $e.FullName $MinAgeHours
                if (-not $e.GetFileSystemInfos().Count) { $e.Delete() }
            } elseif ($e.LastWriteTime -lt $cut) {
                if ($e.Attributes -band [IO.FileAttributes]::ReadOnly) { $e.Attributes = $e.Attributes -bxor [IO.FileAttributes]::ReadOnly }
                $e.Delete()
            }
        } catch { }
    }
}

function Get-WFRecycleBinSize {
    try {
        $shell = New-Object -ComObject Shell.Application
        $sum = [int64]0
        foreach ($i in $shell.NameSpace(10).Items()) { $sum += [int64]$i.Size }
        $sum
    } catch { $null }
}

function Get-WFFreeSpace { [int64](Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'").FreeSpace }

function Get-WFCleanupSize($Target) {
    switch ($Target.Special) {
        'Recycle' { return Get-WFRecycleBinSize }
        'DISM'    { return $null }
    }
    $sum = [int64]0
    foreach ($p in $Target.Paths) { $sum += Measure-WFTree ([Environment]::ExpandEnvironmentVariables($p)) ([int]$Target.MinAgeHours) $(if ($Target.Filter) { $Target.Filter } else { '*' }) }
    $sum
}

function Get-WFCleanupSizes {
    $r = @{}
    foreach ($t in $Script:CleanupTargets) { $r[$t.Id] = Get-WFCleanupSize $t }
    $r
}

function Invoke-WFCleanup([string[]]$Ids, [scriptblock]$Progress) {
    $targets = @($Script:CleanupTargets | Where-Object { $Ids -contains $_.Id })
    $freeBefore = Get-WFFreeSpace; $n = 0
    Write-WFLog ("Cleaning {0} item(s){1}" -f $targets.Count, $(if ($Script:WFDryRun) { ' [DRY RUN]' })) Step
    foreach ($t in $targets) {
        Write-WFLog $t.Title Step
        try {
            if ($Script:WFDryRun) {
                $sz = Get-WFCleanupSize $t
                Write-WFLog $(if ($null -eq $sz) { 'would run; size cannot be measured in advance (dry run)' } else { "would free about $(Format-WFSize $sz) (dry run)" })
            }
            else {
                switch ($t.Special) {
                    'Recycle' { Clear-RecycleBin -Force -ErrorAction SilentlyContinue }
                    'DISM' {
                        Write-WFLog 'Running DISM component cleanup. This can take 5-15 minutes, please wait...'
                        $p = Start-Process -FilePath "$env:SystemRoot\System32\dism.exe" -ArgumentList '/Online', '/Cleanup-Image', '/StartComponentCleanup' -Wait -PassThru -WindowStyle Hidden
                        if ($p.ExitCode -ne 0) { throw "DISM exited with code $($p.ExitCode)" }
                    }
                    'DOCache' {
                        if (Get-Command Delete-DeliveryOptimizationCache -ErrorAction SilentlyContinue) { Delete-DeliveryOptimizationCache -Force -ErrorAction SilentlyContinue }
                        foreach ($p in $t.Paths) { Clear-WFTree ([Environment]::ExpandEnvironmentVariables($p)) }
                    }
                    default {
                        $stopped = @()
                        foreach ($s in @($t.StopServices)) {
                            $svc = Get-Service $s -ErrorAction SilentlyContinue
                            if ($svc -and $svc.Status -eq 'Running') { Stop-Service $s -Force -ErrorAction SilentlyContinue; $stopped += $s }
                        }
                        try {
                            foreach ($p in $t.Paths) { Clear-WFTree ([Environment]::ExpandEnvironmentVariables($p)) ([int]$t.MinAgeHours) $(if ($t.Filter) { $t.Filter } else { '*' }) }
                        } finally { foreach ($s in $stopped) { Start-Service $s -ErrorAction SilentlyContinue } }
                    }
                }
                Write-WFLog 'done' Ok
            }
        } catch { Write-WFLog "Failed: $($_.Exception.Message)" Error }
        $n++; if ($Progress) { & $Progress $n $targets.Count }
    }
    $freed = [math]::Max(0, (Get-WFFreeSpace) - $freeBefore)
    Write-WFLog ("Cleanup finished. Freed {0}." -f (Format-WFSize $freed)) Ok
    $freed
}

function Format-WFSize($Bytes) {
    if ($null -eq $Bytes) { return '?' }
    if ($Bytes -ge 1TB) { return '{0:N2} TB' -f ($Bytes / 1TB) }
    if ($Bytes -ge 1GB) { return '{0:N1} GB' -f ($Bytes / 1GB) }
    if ($Bytes -ge 1MB) { return '{0:N0} MB' -f ($Bytes / 1MB) }
    if ($Bytes -ge 1KB) { return '{0:N0} KB' -f ($Bytes / 1KB) }
    "$Bytes bytes"
}

# ------------------------------------------------------------------ startup items
# Same mechanism Task Manager uses: StartupApproved values (odd first byte = disabled).
$Script:WFApproved = 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'

function Get-WFStartupItems {
    $sources = @(
        @{ Hive = 'HKCU'; Key = 'Software\Microsoft\Windows\CurrentVersion\Run';             Approved = 'Run';   Scope = 'You' }
        @{ Hive = 'HKLM'; Key = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Run';             Approved = 'Run';   Scope = 'All users' }
        @{ Hive = 'HKLM'; Key = 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Approved = 'Run32'; Scope = 'All users' }
    )
    foreach ($s in $sources) {
        $k = Open-WFRegKey "$($s.Hive):\$($s.Key)"
        if (-not $k) { continue }
        try {
            foreach ($n in $k.GetValueNames()) {
                if (-not $n) { continue }
                [pscustomobject]@{
                    Name = ($n -replace '_[0-9A-Fa-f]{32}$', ''); Command = [string]$k.GetValue($n); Scope = $s.Scope; Type = 'Registry'
                    ApprovedPath = "$($s.Hive):\$Script:WFApproved\$($s.Approved)"; ValueName = $n
                    Enabled = Test-WFStartupEnabled "$($s.Hive):\$Script:WFApproved\$($s.Approved)" $n
                }
            }
        } finally { $k.Close() }
    }
    foreach ($f in @(@{ Dir = [Environment]::GetFolderPath('Startup'); Hive = 'HKCU'; Scope = 'You' },
                     @{ Dir = [Environment]::GetFolderPath('CommonStartup'); Hive = 'HKLM'; Scope = 'All users' })) {
        if (-not $f.Dir -or -not (Test-Path -LiteralPath $f.Dir)) { continue }
        Get-ChildItem -LiteralPath $f.Dir -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' } | ForEach-Object {
            [pscustomobject]@{
                Name = [IO.Path]::GetFileNameWithoutExtension($_.Name); Command = $_.FullName; Scope = $f.Scope; Type = 'Folder'
                ApprovedPath = "$($f.Hive):\$Script:WFApproved\StartupFolder"; ValueName = $_.Name
                Enabled = Test-WFStartupEnabled "$($f.Hive):\$Script:WFApproved\StartupFolder" $_.Name
            }
        }
    }
    # Store apps that registered a startup task (Teams, Spotify, ...)
    $appRoot = 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData'
    $rk = Open-WFRegKey $appRoot
    if ($rk) {
        try {
            foreach ($fam in $rk.GetSubKeyNames()) {
                $fk = $rk.OpenSubKey($fam)
                if (-not $fk) { continue }
                foreach ($task in $fk.GetSubKeyNames()) {
                    $tk = $fk.OpenSubKey($task)
                    $state = if ($tk) { $tk.GetValue('State') } else { $null }
                    if ($tk) { $tk.Close() }
                    if ($null -eq $state -or $state -ge 3) { continue }   # 3/4 = set by policy, leave alone
                    $nice = ($fam -replace '_[a-z0-9]{13}$', '') -replace '^[A-Za-z0-9]+\.', ''
                    [pscustomobject]@{
                        Name = $nice; Command = "Store app ($fam)"; Scope = 'You'; Type = 'StoreApp'
                        ApprovedPath = "$appRoot\$fam\$task"; ValueName = 'State'; Enabled = ($state -eq 2)
                    }
                }
                $fk.Close()
            }
        } finally { $rk.Close() }
    }
    Get-WFStartupTasks
}

# Scheduled tasks (outside Windows' own folder) that run when you sign in or the PC starts.
function Get-WFStartupTasks {
    try { $svc = Get-WFTaskService } catch { return }
    $folders = New-Object System.Collections.Stack
    $folders.Push($svc.GetFolder('\'))
    while ($folders.Count) {
        $f = $folders.Pop()
        try { foreach ($sub in $f.GetFolders(0)) { if ($sub.Path -notlike '\Microsoft\Windows*') { $folders.Push($sub) } } } catch { }
        try { $tasks = @($f.GetTasks(1)) } catch { continue }
        foreach ($t in $tasks) {
            try {
                $def = $t.Definition
                $types = @($def.Triggers | ForEach-Object { $_.Type })
                if (-not ($types -contains 8 -or $types -contains 9)) { continue }   # 8 = at startup, 9 = at log on
                $exe = @($def.Actions | Where-Object { $_.Type -eq 0 } | ForEach-Object { ($_.Path + ' ' + $_.Arguments).Trim() }) -join '; '
                [pscustomobject]@{
                    Name = ($t.Name -replace '\{[0-9A-Fa-f-]{36}\}$', '' -replace '-S-1-5-[\d-]+$', ''); Command = $(if ($exe) { $exe } else { $t.Path })
                    Scope = $(if ($types -contains 8) { 'At startup' } else { 'At sign-in' }); Type = 'Task'
                    ApprovedPath = $t.Path; ValueName = $null; Enabled = [bool]$t.Enabled
                }
            } catch { }
        }
    }
}

function Test-WFStartupEnabled([string]$ApprovedPath, [string]$Name) {
    $v = Get-WFRegValue $ApprovedPath $Name
    if (-not $v.Exists -or -not ($v.Value -is [byte[]]) -or $v.Value.Length -eq 0) { return $true }
    ($v.Value[0] -band 1) -eq 0
}

function Set-WFStartupItem($Item, [bool]$Enabled) {
    if ($Item.Type -eq 'StoreApp') {
        if (-not $Script:WFDryRun) { Set-WFRegValue $Item.ApprovedPath 'State' $(if ($Enabled) { 2 } else { 1 }) 'DWord' }
    } elseif ($Item.Type -eq 'Task') {
        if (-not $Script:WFDryRun) { Set-WFTaskEnabled $Item.ApprovedPath $Enabled }
    } else {
        $bytes = New-Object byte[] 12
        if ($Enabled) { $bytes[0] = 2 } else {
            $bytes[0] = 3
            [BitConverter]::GetBytes([DateTime]::UtcNow.ToFileTimeUtc()).CopyTo($bytes, 4)
        }
        if (-not $Script:WFDryRun) { Set-WFRegValue $Item.ApprovedPath $Item.ValueName $bytes 'Binary' }
    }
    Write-WFLog ("Startup: {0} {1}" -f $Item.Name, $(if ($Enabled) { 'enabled' } else { 'disabled' })) Ok
}
