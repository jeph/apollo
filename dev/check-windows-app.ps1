#Requires -Version 7.4

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

Push-Location "$PSScriptRoot/../app"
try {
    flutter pub get --enforce-lockfile
    flutter test --no-pub test/shared/native
    flutter build windows --release --flavor prod --no-pub --target tool/pip_shaders/draw_all.dart

    $log = New-TemporaryFile
    $errors = New-TemporaryFile
    $process = Start-Process -FilePath (Resolve-Path 'build/windows/x64/prod/runner/Release/apollo.exe') `
        -RedirectStandardOutput $log -RedirectStandardError $errors -PassThru
    $finished = $process.WaitForExit([TimeSpan]::FromMinutes(15))
    if (!$finished) { Stop-Process -InputObject $process }
    Get-Content $log, $errors
    if (!$finished) { throw 'Drawing with every shader took more than 15 minutes' }
    if ($process.ExitCode -ne 0) { throw "Drawing with every shader ended with code $($process.ExitCode)" }
    if (Select-String -Path $errors -Pattern 'ERROR' -CaseSensitive) { throw 'Flutter printed an error while drawing' }
}
finally {
    Pop-Location
}
