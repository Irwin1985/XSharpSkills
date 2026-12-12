[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string] $ProgramText,
    [string] $VfpProgId = 'VisualFoxPro.Application.9',
    [string] $OutputPath = (Join-Path $env:TEMP ('VFP9-Oracle-' + [guid]::NewGuid().ToString('N') + '.txt'))
)

$ErrorActionPreference = 'Stop'
$output = [System.IO.Path]::GetFullPath($OutputPath)
$outputDirectory = [System.IO.Path]::GetDirectoryName($output)
if (!(Test-Path -LiteralPath $outputDirectory -PathType Container)) {
    throw "Output directory does not exist: $outputDirectory"
}
$errorOutput = $output + '.error'
$stagingDirectory = Join-Path $env:TEMP ('VFP9-Oracle-' + [guid]::NewGuid().ToString('N'))
$vfp = $null

try {
    New-Item -ItemType Directory -Path $stagingDirectory | Out-Null
    $programPath = Join-Path $stagingDirectory 'oracle.prg'
    $ascii = [System.Text.ASCIIEncoding]::new()
    foreach ($character in $ProgramText.ToCharArray()) {
        if ([int]$character -gt 127) {
            throw 'VFP9 oracle source must be ASCII. Use VFP CHR()/CHRTRAN() for non-ASCII test values.'
        }
    }
    $source = $ProgramText.Replace("`r`n", "`n").Replace("`r", "`n").Replace("`n", "`r`n")
    [System.IO.File]::WriteAllText($programPath, $source, $ascii)

    foreach ($path in @($output, $errorOutput)) {
        if (Test-Path -LiteralPath $path) {
            throw "Refusing to overwrite an existing oracle output: $path"
        }
    }

    $vfp = New-Object -ComObject $VfpProgId
    $vfp.Visible = $false
    $vfp.DoCmd('SET TALK OFF')
    $vfp.DoCmd('SET SAFETY OFF')
    $singleQuote = [char]39
    $errorLiteral = $singleQuote + $errorOutput.Replace("'", "''") + $singleQuote
    $handler = "ON ERROR STRTOFILE(TRANSFORM(ERROR()) + '|' + MESSAGE() + CHR(13) + CHR(10), " + $errorLiteral + ', 1)'
    $vfp.DoCmd($handler)
    $doubleQuote = [char]34
    $vfp.DoCmd('DO ' + $doubleQuote + $programPath + $doubleQuote + ' WITH ' + $doubleQuote + $output + $doubleQuote)

    if (Test-Path -LiteralPath $errorOutput) {
        throw "VFP reported an unhandled oracle error:`n$(Get-Content -LiteralPath $errorOutput -Raw)"
    }
    if (!(Test-Path -LiteralPath $output)) {
        throw "VFP completed without creating the oracle report: $output"
    }

    Get-Content -LiteralPath $output
    Write-Host "Oracle report: $output"
}
finally {
    if ($null -ne $vfp) {
        try { $vfp.DoCmd('QUIT') } catch { }
        [void][System.Runtime.InteropServices.Marshal]::FinalReleaseComObject($vfp)
    }
    if (Test-Path -LiteralPath $stagingDirectory) {
        try {
            Remove-Item -LiteralPath $stagingDirectory -Recurse -Force -ErrorAction Stop
        }
        catch {
            Write-Warning "Could not remove the private VFP staging directory: $stagingDirectory. No project files were used."
        }
    }
}