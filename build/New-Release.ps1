<#
    Publishes a new WindowsFixer release on GitHub in one command.

    What it does:
      1. Checks the working tree is clean and the tag does not exist yet.
      2. Optionally bumps VERSION (-Version), commits and pushes it.
      3. Runs the test suite (stops on any failure).
      4. Builds WindowsFixer.exe and the icon.
      5. Packages dist\WindowsFixer-vX.Y.Z.zip from the committed source plus the exe
         (Windows line endings, forward-slash paths, no tests).
      6. Writes release notes: install steps, changes since the last release, SHA-256.
      7. Creates the GitHub release (tag vX.Y.Z on the pushed commit) and uploads the ZIP,
         then downloads it again to confirm the checksum.

    Needs: git, GitHub CLI (gh) signed in with push access.

    Examples:
      powershell -ExecutionPolicy Bypass -File build\New-Release.ps1 -Version 1.1.0
      powershell -ExecutionPolicy Bypass -File build\New-Release.ps1 -Version 1.1.0 -DryRun
      powershell -ExecutionPolicy Bypass -File build\New-Release.ps1 -NotesFile my-notes.md -Draft

    -DryRun   builds the ZIP and notes in dist\ but commits, pushes and publishes nothing.
    -Draft    publishes the release as a draft you can review on GitHub before making it public.
    -NotesFile  use your own release notes; the install steps and checksum are appended.
#>
param(
    [ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version,
    [string]$NotesFile,
    [switch]$Draft,
    [switch]$DryRun,
    [switch]$SkipTests
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

function Step([string]$Text) { Write-Host "`n>> $Text" -ForegroundColor Cyan }
function Fail([string]$Text) { Write-Host "x $Text" -ForegroundColor Red; exit 1 }
function Invoke-Git { $out = & git.exe @args 2>&1; if ($LASTEXITCODE -ne 0) { Fail "git $($args -join ' ') failed:`n$($out -join "`n")" }; $out }

$gh = (Get-Command gh -ErrorAction SilentlyContinue).Source
if (-not $gh) { $gh = Join-Path $env:ProgramFiles 'GitHub CLI\gh.exe' }
if (-not (Test-Path $gh)) { Fail 'GitHub CLI (gh) is not installed. Install it with: winget install --id GitHub.cli' }
& $gh auth status *> $null
if ($LASTEXITCODE -ne 0) { Fail 'GitHub CLI is not signed in. Run: gh auth login' }

# ------------------------------------------------------------------ 1. preflight
Step 'Checking the repository'
if (Invoke-Git status --porcelain) {
    if (-not $DryRun) { Fail 'You have uncommitted changes. Commit or stash them first.' }
    Write-Host '! Uncommitted changes are not included: the ZIP is built from the last commit.' -ForegroundColor Yellow
}
$branch = (Invoke-Git rev-parse --abbrev-ref HEAD) | Select-Object -First 1
if ($branch -ne 'main') { Write-Host "! You are on '$branch', not 'main'." -ForegroundColor Yellow }

$current = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -TotalCount 1).Trim()
if (-not $Version) { $Version = $current }
$tag = "v$Version"
Invoke-Git fetch --tags --quiet origin | Out-Null
if (& git.exe tag --list $tag) { Fail "Tag $tag already exists. Pass a new -Version (current VERSION is $current)." }
$prevTag = (& git.exe describe --tags --abbrev=0 2>$null)
Write-Host "Releasing $tag$(if ($prevTag) { " (previous: $prevTag)" })$(if ($DryRun) { ' [DRY RUN]' })"

# ------------------------------------------------------------------ 2. version bump
if ($Version -ne $current) {
    Step "Setting VERSION to $Version"
    if ($DryRun) { Write-Host '  (dry run: VERSION file not changed)' }
    else {
        Set-Content -LiteralPath (Join-Path $root 'VERSION') -Value $Version -Encoding ASCII
        Invoke-Git add VERSION | Out-Null
        Invoke-Git commit --quiet -m "Release $tag" | Out-Null
    }
}

# ------------------------------------------------------------------ 3. tests
if ($SkipTests) { Write-Host "`n! Skipping tests" -ForegroundColor Yellow }
else {
    Step 'Running tests'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'tests\Run-Tests.ps1') | Select-String 'Passed:|\[-\]' | ForEach-Object { Write-Host "  $($_.Line.Trim())" }
    if ($LASTEXITCODE -ne 0) { Fail "$LASTEXITCODE test(s) failed. Nothing was published." }
}

# ------------------------------------------------------------------ 4. build
Step 'Building WindowsFixer.exe'
if ($DryRun -and $Version -ne $current) {
    # Build with the new version number without touching the committed VERSION file.
    $orig = Get-Content -LiteralPath (Join-Path $root 'VERSION') -Raw
    Set-Content -LiteralPath (Join-Path $root 'VERSION') -Value $Version -Encoding ASCII
}
try { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'Build-Launcher.ps1') | ForEach-Object { Write-Host "  $_" } }
finally { if ($orig) { [IO.File]::WriteAllText((Join-Path $root 'VERSION'), $orig) } }
if ($LASTEXITCODE -ne 0) { Fail 'Building the launcher failed.' }
$exeVer = (Get-Item (Join-Path $root 'WindowsFixer.exe')).VersionInfo.FileVersion
if ($exeVer -ne "$Version.0") { Fail "WindowsFixer.exe has version $exeVer, expected $Version.0" }

# ------------------------------------------------------------------ 5. package
Step 'Packaging the ZIP'
$dist = Join-Path $root 'dist'
$work = Join-Path $dist "work-$Version"
if (Test-Path $work) { Remove-Item $work -Recurse -Force }
New-Item -ItemType Directory -Path $work -Force | Out-Null
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$srcZip = Join-Path $work 'source.zip'
Invoke-Git archive --format=zip -o $srcZip HEAD | Out-Null          # applies .gitattributes (CRLF for scripts)
$stage = Join-Path $work 'WindowsFixer'
[IO.Compression.ZipFile]::ExtractToDirectory($srcZip, $stage)
foreach ($x in 'tests', 'docs', '.gitignore', '.gitattributes') { Remove-Item (Join-Path $stage $x) -Recurse -Force -ErrorAction SilentlyContinue }
if ($DryRun) { Set-Content -LiteralPath (Join-Path $stage 'VERSION') -Value $Version -Encoding ASCII }
Copy-Item (Join-Path $root 'WindowsFixer.exe') $stage

$zip = Join-Path $dist "WindowsFixer-$tag.zip"
if (Test-Path $zip) { Remove-Item $zip -Force }
$fs = [IO.File]::Open($zip, 'CreateNew')
$za = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create)
try {
    Get-ChildItem $stage -Recurse -File | Sort-Object FullName | ForEach-Object {
        $name = 'WindowsFixer/' + $_.FullName.Substring($stage.Length + 1).Replace('\', '/')   # forward slashes for every unzip tool
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $_.FullName, $name, [IO.Compression.CompressionLevel]::Optimal)
    }
} finally { $za.Dispose(); $fs.Dispose() }
Remove-Item $work -Recurse -Force
$hash = (Get-FileHash $zip -Algorithm SHA256).Hash
Write-Host ("  {0} ({1:N1} KB)`n  SHA-256 {2}" -f (Split-Path $zip -Leaf), ((Get-Item $zip).Length / 1KB), $hash)

# ------------------------------------------------------------------ 6. notes
Step 'Writing release notes'
$intro = if ($NotesFile) { (Get-Content -LiteralPath $NotesFile -Raw).Trim() }
else {
    $range = if ($prevTag) { "$prevTag..HEAD" } else { 'HEAD' }
    $changes = @(& git.exe log $range --no-merges --format='%s' 2>$null | Where-Object { $_ -and $_ -notmatch '^Release v\d' })
    $list = if ($changes.Count) { ($changes | ForEach-Object { "- $_" }) -join "`n" } else { '- Maintenance release.' }
    "## What's new`n`n$list"
}
$zipName = Split-Path $zip -Leaf
$notes = @"
$intro

## Install

1. Download **``$zipName``** below. Don't download "Source code", which doesn't include the exe.
2. Right-click the ZIP, choose **Properties**, tick **Unblock** and click **OK**.
3. Extract it to a folder you'll keep, for example ``C:\Tools\WindowsFixer``. When updating, extract over the old folder so your backups stay.
4. Double-click **``WindowsFixer.exe``** and choose **Yes** on the administrator prompt.

**Requirements:** Windows 10 (1809 or newer) or Windows 11, and an administrator account.

> **"Windows protected your PC"?** The exe is not code-signed. If you skipped step 2, click **More info > Run anyway**. You can also run ``WindowsFixer.cmd`` instead, or build the exe yourself with ``build\Build-Launcher.ps1``.

## Verify the download

``````
SHA-256  $hash  $zipName
``````

In PowerShell: ``Get-FileHash .\$zipName``
"@
$notesPath = Join-Path $dist "notes-$tag.md"
Set-Content -LiteralPath $notesPath -Value $notes -Encoding UTF8
Write-Host "  $notesPath"

if ($DryRun) {
    if ($Version -ne $current) {
        # Put the local exe back to the real version number.
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'Build-Launcher.ps1') | Out-Null
    }
    Write-Host "`nDry run finished. Review $zipName and notes-$tag.md in the dist folder. Nothing was committed, pushed or published." -ForegroundColor Green
    exit 0
}

# ------------------------------------------------------------------ 7. publish
Step 'Pushing commits'
Invoke-Git push --quiet origin $branch | Out-Null
$sha = (Invoke-Git rev-parse HEAD) | Select-Object -First 1

Step "Publishing $tag on GitHub"
$ghArgs = @('release', 'create', $tag, $zip, '--target', $sha, '--title', "WindowsFixer $tag", '--notes-file', $notesPath)
if ($Draft) { $ghArgs += '--draft' } else { $ghArgs += '--latest' }
$url = & $gh @ghArgs 2>&1
if ($LASTEXITCODE -ne 0) { Fail "gh release create failed:`n$($url -join "`n")" }
Write-Host "  $($url | Select-Object -Last 1)"

Step 'Checking the uploaded file'
$check = Join-Path $dist 'download-check'
if (Test-Path $check) { Remove-Item $check -Recurse -Force }
& $gh release download $tag --pattern $zipName --dir $check 2>&1 | Out-Null
$remote = (Get-FileHash (Join-Path $check $zipName) -Algorithm SHA256).Hash
Remove-Item $check -Recurse -Force
if ($remote -ne $hash) { Fail "Uploaded file checksum $remote does not match $hash" }
Write-Host "  checksum matches" -ForegroundColor Green
Write-Host "`nReleased $tag$(if ($Draft) { ' as a draft - publish it from the Releases page' })." -ForegroundColor Green
