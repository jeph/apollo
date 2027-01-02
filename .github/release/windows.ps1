$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

Push-Location app
try {
    flutter pub get --enforce-lockfile
    flutter build windows --release --flavor prod --no-pub --build-name $env:VERSION --build-number $env:GITHUB_RUN_NUMBER
}
finally {
    Pop-Location
}

$bundle = Join-Path $env:RUNNER_TEMP 'Apollo'
Copy-Item 'app/build/windows/x64/prod/runner/Release' $bundle -Recurse
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
$crt = Get-ChildItem "$vs\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT" -Directory |
    Sort-Object { [version]$_.Parent.Parent.Name } -Descending | Select-Object -First 1
if (!$crt) { throw 'Missing Visual C++ x64 redistributable' }
Copy-Item "$($crt.FullName)\*.dll" $bundle

$zip = Join-Path $PWD 'Apollo.zip'
[System.IO.Compression.ZipFile]::CreateFromDirectory($bundle, $zip, 'Optimal', $true)
$unpacked = Join-Path $env:RUNNER_TEMP 'unpacked'
[System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $unpacked)
$exe = Get-Item "$unpacked\Apollo\apollo.exe"
$info = $exe.VersionInfo
if ($info.ProductName -ne 'Apollo' -or $info.ProductVersion -ne "$env:VERSION+$env:GITHUB_RUN_NUMBER") {
    throw "Unexpected Windows product $($info.ProductName) $($info.ProductVersion)"
}
foreach ($file in 'flutter_windows.dll', 'apollo_shared.dll', 'msvcp140.dll', 'vcruntime140.dll', 'data\app.so', 'data\icudtl.dat', 'data\flutter_assets\AssetManifest.bin') {
    if (!(Test-Path "$($exe.DirectoryName)\$file" -PathType Leaf)) { throw "Missing $file" }
}
dart app/tool/check_shared_library.dart "$($exe.DirectoryName)\apollo_shared.dll"

$process = Start-Process -FilePath $exe.FullName -WorkingDirectory $exe.DirectoryName -PassThru
try {
    $deadline = [DateTime]::UtcNow.AddSeconds(60)
    do {
        if ($process.WaitForExit(500)) { throw "Apollo exited with code $($process.ExitCode)" }
        $process.Refresh()
        if ($process.MainWindowTitle -eq 'Apollo' -and $process.Responding) {
            Write-Output "Opened Apollo $($info.ProductVersion) from the unpacked ZIP"
            return
        }
    } while ([DateTime]::UtcNow -lt $deadline)
    throw 'Apollo did not open its first window'
}
finally {
    if (!$process.HasExited) { Stop-Process -InputObject $process }
}
