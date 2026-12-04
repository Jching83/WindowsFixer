# Tests for the WindowsFixer engine and catalog. Written for Pester 3.4, which ships with Windows.
# They only touch a throw-away registry key (HKCU:\Software\WindowsFixerTests) and a temp folder.
# Run with:  powershell -ExecutionPolicy Bypass -File tests\Run-Tests.ps1

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$Script:WFRoot = Split-Path -Parent $here
$Script:TestTemp = Join-Path $env:TEMP ('wf-tests-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $Script:TestTemp | Out-Null
$Script:WFBackupDir = Join-Path $Script:TestTemp 'backups'
$Script:WFLogDir = Join-Path $Script:TestTemp 'logs'
$Script:WFStatePath = Join-Path $Script:TestTemp 'state.json'
$Script:WFMetricsPath = Join-Path $Script:TestTemp 'metrics.json'
$Script:WFDryRun = $false
. (Join-Path $Script:WFRoot 'src\Catalog.ps1')
. (Join-Path $Script:WFRoot 'src\Engine.ps1')
$Script:WFLogSink = { param($line, $level) }   # keep test output quiet

$Script:Sandbox = 'HKCU:\Software\WindowsFixerTests'
$Script:RealTweaks = $Script:Tweaks
function Reset-Sandbox {
    Remove-WFRegKey $Script:Sandbox
    if (Test-Path $Script:WFBackupDir) { Remove-Item $Script:WFBackupDir -Recurse -Force }
    if (Test-Path $Script:WFStatePath) { Remove-Item $Script:WFStatePath -Force }
}
function Use-TestTweaks($List) { $Script:Tweaks = $List }

Describe 'Catalog' {
    It 'has unique tweak ids' {
        @($Script:RealTweaks.Id | Group-Object | Where-Object Count -gt 1).Count | Should Be 0
    }
    It 'gives every tweak the required fields' {
        foreach ($t in $Script:RealTweaks) {
            $t.Tab   | Should Match '^(Apps|Privacy|Simplify|Performance)$'
            $t.Risk  | Should Match '^(Safe|Caution)$'
            $t.Title | Should Not BeNullOrEmpty
            $t.Desc  | Should Not BeNullOrEmpty
            $t.Group | Should Not BeNullOrEmpty
            @($t.Ops).Count | Should BeGreaterThan 0
        }
    }
    It 'only uses known, well-formed operations' {
        foreach ($t in $Script:RealTweaks) {
            foreach ($op in $t.Ops) {
                if ($op.ContainsKey('Path')) {
                    { Split-WFRegPath $op.Path } | Should Not Throw
                    $op.Kind | Should Match '^(DWord|QWord|String|ExpandString|MultiString|Binary)$'
                    $op.ContainsKey('Value') | Should Be $true
                } elseif ($op.ContainsKey('Service')) {
                    $op.Start | Should Match '^(Manual|Disabled)$'
                } elseif ($op.ContainsKey('Task')) {
                    $op.Task | Should Match '^\\'
                } else {
                    $op.Action | Should Not BeNullOrEmpty
                }
            }
        }
    }
    It 'knows the Windows default for every service it changes' {
        foreach ($svc in @($Script:RealTweaks.Ops | Where-Object { $_.Service } | ForEach-Object Service)) {
            $Script:ServiceDefaults.ContainsKey($svc) | Should Be $true
        }
    }
    It 'only references existing tweaks in presets' {
        foreach ($id in @($Script:Presets.Minimal.Tweaks) + $Script:Presets.Aggressive.ExtraTweaks) {
            ($Script:RealTweaks.Id -contains $id) | Should Be $true
        }
    }
    It 'has unique app patterns' {
        @($Script:AppCatalog.Pattern | Group-Object | Where-Object Count -gt 1).Count | Should Be 0
    }
    It 'never points cleanup at a drive root, Windows or a profile folder itself' {
        $danger = @("$env:SystemDrive\", $env:SystemRoot, "$env:SystemDrive\Users", $env:USERPROFILE, $env:ProgramData, $env:LOCALAPPDATA) |
            ForEach-Object { $_.TrimEnd('\').ToLower() }
        foreach ($t in $Script:CleanupTargets) {
            ($t.Paths -or $t.Special) | Should Be $true
            foreach ($p in @($t.Paths)) {
                $full = [Environment]::ExpandEnvironmentVariables($p).TrimEnd('\').ToLower()
                if (-not $t.Filter) { ($danger -contains $full) | Should Be $false }
            }
        }
    }
}

Describe 'Registry helpers' {
    Reset-Sandbox
    It 'round-trips DWord, String, Binary and MultiString values' {
        Set-WFRegValue "$Sandbox\R" 'D' 7 'DWord'
        Set-WFRegValue "$Sandbox\R" 'S' 'hello' 'String'
        Set-WFRegValue "$Sandbox\R" 'B' ([byte[]](1, 2, 255)) 'Binary'
        Set-WFRegValue "$Sandbox\R" 'M' @('a', 'b') 'MultiString'
        (Get-WFRegValue "$Sandbox\R" 'D').Value | Should Be 7
        (Get-WFRegValue "$Sandbox\R" 'S').Value | Should Be 'hello'
        ((Get-WFRegValue "$Sandbox\R" 'B').Value -join ',') | Should Be '1,2,255'
        ((Get-WFRegValue "$Sandbox\R" 'M').Value -join ',') | Should Be 'a,b'
        (Get-WFRegValue "$Sandbox\R" 'B').Kind | Should Be 'Binary'
    }
    It 'reports the highest key that would be created' {
        Get-WFMissingKeyRoot "$Sandbox\R\X\Y" | Should Be "$Sandbox\R\X"
        Get-WFMissingKeyRoot "$Sandbox\R" | Should BeNullOrEmpty
    }
    It 'compares values by kind' {
        Test-WFRegEqual 1 1 'DWord' | Should Be $true
        Test-WFRegEqual 0 1 'DWord' | Should Be $false
        Test-WFRegEqual ([byte[]](1, 2)) @(1, 2) 'Binary' | Should Be $true
        Test-WFRegEqual $null 0 'DWord' | Should Be $false
    }
    It 'removes values' {
        Remove-WFRegValue "$Sandbox\R" 'D'
        (Get-WFRegValue "$Sandbox\R" 'D').Exists | Should Be $false
    }
    Reset-Sandbox
}

Describe 'Apply and undo' {
    $tweakA = @{ Id = 'test-a'; Title = 'A'; Ops = @(
        @{ Path = "$Sandbox\New\Deep"; Name = 'Val'; Value = 1; Kind = 'DWord' }
        @{ Path = "$Sandbox\Existing"; Name = 'Val'; Value = 1; Kind = 'DWord' }
    ) }
    $tweakFail = @{ Id = 'test-fail'; Title = 'Fails halfway'; Ops = @(
        @{ Path = "$Sandbox\Existing"; Name = 'First'; Value = 5; Kind = 'DWord' }
        @{ Path = "$Sandbox\Existing"; Name = 'Second'; Value = 'not a number'; Kind = 'DWord' }
    ) }
    $tweakBest = @{ Id = 'test-best'; Title = 'Best effort'; Ops = @(
        @{ Path = "$Sandbox\Existing"; Name = 'Main'; Value = 1; Kind = 'DWord' }
        @{ Path = "$Sandbox\Existing"; Name = 'Extra'; Value = 'bad'; Kind = 'DWord'; BestEffort = $true }
    ) }
    $tweakReset = @{ Id = 'test-reset'; Title = 'Reset'; Ops = @(
        @{ Path = "$Sandbox\Existing"; Name = 'R'; Value = 1; Kind = 'DWord' }
        @{ Path = "$Sandbox\Classic\Inproc"; Name = ''; Value = ''; Kind = 'String'; ResetDeletesKey = $true }
    ) }
    Use-TestTweaks @($tweakA, $tweakFail, $tweakBest, $tweakReset)

    It 'applies a tweak, records a backup and reports it as applied' {
        Reset-Sandbox
        Set-WFRegValue "$Sandbox\Existing" 'Val' 0 'DWord'
        $r = Invoke-WFApply -TweakIds 'test-a' -RestorePoint $false
        $r.Ok | Should Be 1
        Get-WFTweakState $tweakA | Should Be 'Applied'
        (Test-Path $r.BackupFile) | Should Be $true
        ((Get-WFStateData).AppliedTweaks -contains 'test-a') | Should Be $true
    }
    It 'restores a whole backup exactly, including removing keys it created' {
        $file = (Get-WFBackups)[0].File
        Invoke-WFRestore $file | Out-Null
        (Get-WFRegValue "$Sandbox\Existing" 'Val').Value | Should Be 0
        Test-WFRegKey "$Sandbox\New" | Should Be $false
        Get-WFTweakState $tweakA | Should Be 'NotApplied'
        ((Get-WFStateData).AppliedTweaks -contains 'test-a') | Should Be $false
        (Get-WFBackups)[0].Count | Should Be 0
    }
    It 'undoes one tweak back to the original value even after applying it twice' {
        Reset-Sandbox
        Set-WFRegValue "$Sandbox\Existing" 'Val' 9 'DWord'
        Invoke-WFApply -TweakIds 'test-a' -RestorePoint $false | Out-Null
        Start-Sleep -Milliseconds 1100   # separate backup file names
        Invoke-WFApply -TweakIds 'test-a' -RestorePoint $false | Out-Null
        @(Get-WFBackups).Count | Should Be 2
        Undo-WFTweak 'test-a' | Out-Null
        (Get-WFRegValue "$Sandbox\Existing" 'Val').Value | Should Be 9
        Test-WFRegKey "$Sandbox\New" | Should Be $false
    }
    It 'rolls back a tweak that fails halfway (all or nothing)' {
        Reset-Sandbox
        Set-WFRegValue "$Sandbox\Existing" 'First' 1 'DWord'
        $r = Invoke-WFApply -TweakIds 'test-fail' -RestorePoint $false
        $r.Failed | Should Be 1
        (Get-WFRegValue "$Sandbox\Existing" 'First').Value | Should Be 1
        @((Read-WFBackupFile $r.BackupFile).Items).Count | Should Be 0
        ((Get-WFStateData).AppliedTweaks -contains 'test-fail') | Should Be $false
    }
    It 'treats a failing best-effort op as a warning, not a failure' {
        Reset-Sandbox
        Set-WFRegValue "$Sandbox\Existing" 'Main' 0 'DWord'
        $r = Invoke-WFApply -TweakIds 'test-best' -RestorePoint $false
        $r.Ok | Should Be 1
        Get-WFTweakState $tweakBest | Should Be 'Applied'
    }
    It 'resets to Windows defaults when there is no backup' {
        Reset-Sandbox
        Set-WFRegValue "$Sandbox\Existing" 'R' 1 'DWord'
        Set-WFRegValue "$Sandbox\Classic\Inproc" '' '' 'String'
        Undo-WFTweak 'test-reset' | Out-Null
        (Get-WFRegValue "$Sandbox\Existing" 'R').Exists | Should Be $false
        Test-WFRegKey "$Sandbox\Classic\Inproc" | Should Be $false
    }
    It 'detects when something you applied was put back' {
        Reset-Sandbox
        Set-WFRegValue "$Sandbox\Existing" 'Val' 0 'DWord'
        Invoke-WFApply -TweakIds 'test-a' -RestorePoint $false | Out-Null
        @((Get-WFDrift @('none')).Tweaks).Count | Should Be 0
        Set-WFRegValue "$Sandbox\Existing" 'Val' 0 'DWord'   # "Windows Update" reverts it
        @((Get-WFDrift @('none')).Tweaks | ForEach-Object Id) -contains 'test-a' | Should Be $true
    }
    It 'does not write anything in a dry run' {
        Reset-Sandbox
        $Script:WFDryRun = $true
        try { Invoke-WFApply -TweakIds 'test-a' -RestorePoint $true | Out-Null }
        finally { $Script:WFDryRun = $false }
        Test-WFRegKey "$Sandbox\New" | Should Be $false
        Test-Path $Script:WFBackupDir | Should Be $false
    }
    Use-TestTweaks $Script:RealTweaks
    Reset-Sandbox
}

Describe 'Default user profile' {
    It 'maps per-user paths into the mounted default profile' {
        ConvertTo-WFDefaultUserPath 'HKCU:\Software\Foo' | Should Be 'HKU:\WF_DefaultUser\Software\Foo'
    }
    It 'skips Classes (separate hive) and machine-wide paths' {
        ConvertTo-WFDefaultUserPath 'HKCU:\Software\Classes\CLSID\x' | Should BeNullOrEmpty
        ConvertTo-WFDefaultUserPath 'HKLM:\SOFTWARE\Foo' | Should BeNullOrEmpty
    }
    It 'finds the default profile folder' {
        Test-Path (Get-WFDefaultProfilePath) | Should Be $true
    }
}

Describe 'App protection' {
    It 'never removes protected system packages' {
        foreach ($p in 'Microsoft.WindowsStore', 'Microsoft.SecHealthUI', 'Microsoft.HEVCVideoExtension',
                       'MicrosoftCorporationII.WindowsSubsystemForLinux', 'Microsoft.VCLibs.140.00', 'Microsoft.DesktopAppInstaller') {
            Test-WFRemovableApp $p | Should Be $false
        }
    }
    It 'allows catalog bloatware and unknown third-party apps' {
        Test-WFRemovableApp 'Microsoft.BingWeather' | Should Be $true
        Test-WFRemovableApp 'king.com.CandyCrushSaga' | Should Be $true
        Test-WFRemovableApp 'Contoso.SomeApp' | Should Be $true
    }
}

Describe 'Presets' {
    It 'Recommended is exactly the tweaks marked Rec' {
        (@(Get-WFPresetTweakIds 'Recommended') | Sort-Object) -join ',' | Should Be ((@($Script:Tweaks | Where-Object Rec | ForEach-Object Id) | Sort-Object) -join ',')
    }
    It 'Aggressive includes everything in Recommended' {
        $agg = @(Get-WFPresetTweakIds 'Aggressive')
        foreach ($id in (Get-WFPresetTweakIds 'Recommended')) { ($agg -contains $id) | Should Be $true }
    }
    It 'matches apps per preset' {
        Test-WFPresetApp 'Minimal' 'king.com.CandyCrushSaga' $true | Should Be $true
        Test-WFPresetApp 'Minimal' 'Microsoft.BingWeather' $true | Should Be $false
        Test-WFPresetApp 'Recommended' 'Microsoft.BingWeather' $true | Should Be $true
        Test-WFPresetApp 'Aggressive' 'Microsoft.YourPhone' $false | Should Be $true
        Test-WFPresetApp 'Recommended' 'Microsoft.YourPhone' $false | Should Be $false
    }
    It 'saves and loads a selection file' {
        $f = Join-Path $Script:TestTemp 'sel.json'
        Export-WFSelection $f @('adid', 'tips') @('Microsoft.BingWeather') @{ RestorePoint = $false }
        $s = Import-WFSelection $f
        ($s.Tweaks -join ',') | Should Be 'adid,tips'
        ($s.Apps -join ',') | Should Be 'Microsoft.BingWeather'
        $s.Options.RestorePoint | Should Be $false
    }
    It 'rejects files that are not selections' {
        $f = Join-Path $Script:TestTemp 'bad.json'
        '{"hello":1}' | Set-Content $f
        { Import-WFSelection $f } | Should Throw
    }
}

Describe 'Cleanup helpers' {
    $dir = Join-Path $Script:TestTemp 'clean'
    $outside = Join-Path $Script:TestTemp 'outside'
    New-Item -ItemType Directory -Path "$dir\sub", $outside -Force | Out-Null
    [IO.File]::WriteAllBytes("$dir\old.tmp", (New-Object byte[] 1000))
    [IO.File]::WriteAllBytes("$dir\sub\old2.tmp", (New-Object byte[] 500))
    [IO.File]::WriteAllBytes("$dir\new.tmp", (New-Object byte[] 300))
    [IO.File]::WriteAllBytes("$outside\keep.txt", (New-Object byte[] 10))
    foreach ($f in "$dir\old.tmp", "$dir\sub\old2.tmp") { (Get-Item $f).LastWriteTime = (Get-Date).AddDays(-3) }
    cmd.exe /c mklink /J "$dir\link" "$outside" | Out-Null

    It 'measures a folder, skipping recent files when asked and never following junctions' {
        Measure-WFTree $dir | Should Be 1800
        Measure-WFTree $dir 24 | Should Be 1500
    }
    It 'deletes old files, keeps recent ones and the folder itself' {
        Clear-WFTree $dir 24
        Test-Path "$dir\old.tmp" | Should Be $false
        Test-Path "$dir\sub" | Should Be $false
        Test-Path "$dir\new.tmp" | Should Be $true
        Test-Path $dir | Should Be $true
    }
    It 'unlinks junctions instead of deleting what they point to' {
        Test-Path "$dir\link" | Should Be $false
        Test-Path "$outside\keep.txt" | Should Be $true
    }
    It 'formats sizes' {
        Format-WFSize 512 | Should Be '512 bytes'
        Format-WFSize (5MB) | Should Be '5 MB'
        Format-WFSize (1.5GB) | Should Be ('{0:N1} GB' -f 1.5)
        Format-WFSize $null | Should Be '?'
    }
}

Describe 'Startup switches' {
    It 'writes the same enabled/disabled values Task Manager uses' {
        $item = [pscustomobject]@{ Name = 'Fake'; Type = 'Registry'; ApprovedPath = "$Sandbox\Approved"; ValueName = 'Fake' }
        Set-WFStartupItem $item $false
        Test-WFStartupEnabled $item.ApprovedPath 'Fake' | Should Be $false
        (Get-WFRegValue $item.ApprovedPath 'Fake').Value[0] | Should Be 3
        Set-WFStartupItem $item $true
        Test-WFStartupEnabled $item.ApprovedPath 'Fake' | Should Be $true
    }
    It 'treats a missing approval value as enabled' {
        Test-WFStartupEnabled "$Sandbox\Approved" 'NeverSeen' | Should Be $true
    }
    Reset-Sandbox
}

Remove-Item -LiteralPath $Script:TestTemp -Recurse -Force -ErrorAction SilentlyContinue
