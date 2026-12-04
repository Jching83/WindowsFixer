# Runs the WindowsFixer test suite with the Pester version that ships with Windows (3.4).
# No admin rights needed. Exit code = number of failed tests.
Import-Module Pester -MaximumVersion 4.99 -ErrorAction Stop
$r = Invoke-Pester -Script (Join-Path $PSScriptRoot 'WindowsFixer.Tests.ps1') -PassThru
exit $r.FailedCount
