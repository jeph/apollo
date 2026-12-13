#Requires -Version 7.4

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

$version = '1.25.0'
if (!(Get-Module -ListAvailable PSScriptAnalyzer | Where-Object Version -EQ $version)) {
    Install-PSResource -Name PSScriptAnalyzer -Version $version -Repository PSGallery -TrustRepository -Scope CurrentUser
}
Import-Module PSScriptAnalyzer -RequiredVersion $version

$files = git -c core.quotePath=false ls-files --cached --others --exclude-standard -- '*.ps1'
foreach ($file in $files) {
    $issues = Invoke-ScriptAnalyzer -Path $file
    if ($issues) {
        $issues | Format-Table -AutoSize | Out-Host
        throw "PSScriptAnalyzer found issues in $file"
    }
    $source = Get-Content -LiteralPath $file -Raw
    $formatted = Invoke-Formatter -ScriptDefinition $source
    if ($source.ReplaceLineEndings() -cne $formatted.ReplaceLineEndings()) {
        throw "Run Invoke-Formatter on $file"
    }
}
