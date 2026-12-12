[CmdletBinding(DefaultParameterSetName = 'InlineCode')]
param(
    [Parameter(Mandatory = $true, ParameterSetName = 'InlineCode')]
    [ValidateNotNullOrEmpty()]
    [string]$Code,

    [Parameter(Mandatory = $true, ParameterSetName = 'SourceFile')]
    [ValidateNotNullOrEmpty()]
    [string]$SourcePath,

    [string[]]$AdditionalFiles = @(),

    [ValidateSet('Core', 'XBaseNet', 'VO', 'FoxPro', 'XPP', 'Harbour', 'Vulcan')]
    [string]$Dialect = 'Core',

    [string]$TargetFramework = 'net8.0',

    [ValidateSet('Debug', 'Release')]
    [string]$Configuration = 'Debug',

    [ValidateSet('Exe', 'Library')]
    [string]$OutputType = 'Exe',

    [hashtable]$Properties = @{},

    [string[]]$Packages = @(),

    [switch]$AutoRuntime,

    [string]$RuntimeVersion = '',

    [switch]$BuildOnly,

    [switch]$DumpPpo,

    [switch]$DumpRsp,

    [string]$CopyArtifactsTo = '',

    [ValidateRange(5, 600)]
    [int]$TimeoutSeconds = 60,

    [switch]$Json
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Escape-XmlValue {
    param([string]$Value)
    return [System.Security.SecurityElement]::Escape($Value)
}

function Find-CachedPackageVersion {
    param([string]$PackageId)

    $cacheRoots = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($env:NUGET_PACKAGES)) {
        [void]$cacheRoots.Add($env:NUGET_PACKAGES)
    }
    if (-not [string]::IsNullOrWhiteSpace($env:USERPROFILE)) {
        [void]$cacheRoots.Add((Join-Path $env:USERPROFILE '.nuget\packages'))
    }
    if (-not [string]::IsNullOrWhiteSpace($env:HOME)) {
        [void]$cacheRoots.Add((Join-Path $env:HOME '.nuget/packages'))
    }

    $pkgLower = $PackageId.ToLowerInvariant()
    $versions = New-Object System.Collections.Generic.List[string]
    foreach ($root in $cacheRoots) {
        $pkgDir = Join-Path $root $pkgLower
        if (Test-Path -LiteralPath $pkgDir -PathType Container) {
            foreach ($dir in (Get-ChildItem -LiteralPath $pkgDir -Directory -ErrorAction SilentlyContinue)) {
                [void]$versions.Add($dir.Name)
            }
        }
    }

    if ($versions.Count -eq 0) {
        return $null
    }

    # Prefer highest numeric/semver-ish version (stable before prerelease on same core version)
    $parsed = foreach ($v in ($versions | Select-Object -Unique)) {
        $parts = $v -split '-', 2
        $core = $parts[0]
        $isPre = ($parts.Length -gt 1)
        $verObj = $null
        try {
            $verObj = [version]$core
        } catch {
            $verObj = [version]'0.0.0.0'
        }
        [pscustomobject]@{
            Raw     = $v
            Version = $verObj
            Stable  = (-not $isPre)
        }
    }

    $best = $parsed | Sort-Object -Property @{ Expression = { $_.Version }; Descending = $true }, @{ Expression = { $_.Stable }; Descending = $true }, @{ Expression = { $_.Raw }; Descending = $true } | Select-Object -First 1
    return $best.Raw
}

function Invoke-ProcessBounded {
    param(
        [string]$FileName,
        [string]$Arguments,
        [string]$WorkingDirectory,
        [int]$TimeoutSec
    )

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FileName
    $psi.Arguments = $Arguments
    $psi.WorkingDirectory = $WorkingDirectory
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi

    $timedOut = $false
    $exitCode = -1
    $stdOut = ''
    $stdErr = ''
    try {
        [void]$proc.Start()
        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()

        if (-not $proc.WaitForExit($TimeoutSec * 1000)) {
            $timedOut = $true
            try {
                if ($env:OS -eq 'Windows_NT') {
                    & taskkill.exe /F /T /PID $proc.Id 2>$null | Out-Null
                } else {
                    $proc.Kill()
                }
            } catch {
                try { $proc.Kill() } catch { }
            }
            try { [void]$proc.WaitForExit(3000) } catch { }
        } else {
            $proc.WaitForExit()
            $exitCode = $proc.ExitCode
        }

        try {
            if ($outTask.Wait(3000)) { $stdOut = $outTask.Result }
        } catch { }
        try {
            if ($errTask.Wait(3000)) { $stdErr = $errTask.Result }
        } catch { }
    } finally {
        $proc.Dispose()
    }

    return [pscustomobject]@{
        ExitCode = $exitCode
        TimedOut = $timedOut
        StdOut   = $stdOut
        StdErr   = $stdErr
    }
}

$dotnetCmd = Get-Command dotnet -ErrorAction SilentlyContinue
if ($null -eq $dotnetCmd) {
    throw 'Prerequisite missing: dotnet CLI was not found on PATH. Install a compatible .NET SDK and X# build targets before running xsharp-probe.'
}

if ($PSCmdlet.ParameterSetName -eq 'SourceFile') {
    if (-not (Test-Path -LiteralPath $SourcePath -PathType Leaf)) {
        throw "Source file not found: $SourcePath"
    }
}

if (-not [string]::IsNullOrWhiteSpace($CopyArtifactsTo)) {
    if (-not (Test-Path -LiteralPath $CopyArtifactsTo -PathType Container)) {
        throw "CopyArtifactsTo directory does not exist: $CopyArtifactsTo"
    }
}

# Build package reference list
$pkgList = New-Object System.Collections.Generic.List[object]
foreach ($pkgSpec in $Packages) {
    $parts = $pkgSpec -split '=', 2
    if ($parts.Length -ne 2 -or [string]::IsNullOrWhiteSpace($parts[0]) -or [string]::IsNullOrWhiteSpace($parts[1])) {
        throw "Invalid -Packages entry '$pkgSpec'. Expected format: 'PackageId=Version'."
    }
    [void]$pkgList.Add([pscustomobject]@{
        Id            = $parts[0].Trim()
        Version       = $parts[1].Trim()
        PrivateAssets = ''
    })
}

if ($AutoRuntime -and $Dialect -ne 'Core') {
    $runtimePkgId = switch ($Dialect) {
        'VO'       { 'XSharp.VO' }
        'FoxPro'   { 'XSharp.VFP' }
        'XPP'      { 'XSharp.XPP' }
        'Harbour'  { 'XSharp.Harbour' }
        'XBaseNet' { 'XSharp.RT' }
        'Vulcan'   { 'XSharp.RT' }
        default    { 'XSharp.RT' }
    }

    $alreadyPresent = $false
    foreach ($p in $pkgList) {
        if ($p.Id.Equals($runtimePkgId, [System.StringComparison]::OrdinalIgnoreCase)) {
            $alreadyPresent = $true
            break
        }
    }

    if (-not $alreadyPresent) {
        $ver = $RuntimeVersion
        if ([string]::IsNullOrWhiteSpace($ver)) {
            $ver = Find-CachedPackageVersion -PackageId $runtimePkgId
        }
        if ([string]::IsNullOrWhiteSpace($ver)) {
            throw "Could not auto-detect a cached version for '$runtimePkgId' in the local NuGet cache. Pass -RuntimeVersion '<version>' explicitly."
        }
        [void]$pkgList.Add([pscustomobject]@{
            Id            = $runtimePkgId
            Version       = $ver
            PrivateAssets = ''
        })
    }
}

# Add .NET Framework reference assemblies automatically if targeting net4x and cached
if ($TargetFramework -match '^net4\d') {
    $hasRefPkg = $false
    foreach ($p in $pkgList) {
        if ($p.Id.Equals('Microsoft.NETFramework.ReferenceAssemblies', [System.StringComparison]::OrdinalIgnoreCase)) {
            $hasRefPkg = $true
            break
        }
    }
    if (-not $hasRefPkg) {
        $refVer = Find-CachedPackageVersion -PackageId 'Microsoft.NETFramework.ReferenceAssemblies'
        if (-not [string]::IsNullOrWhiteSpace($refVer)) {
            [void]$pkgList.Add([pscustomobject]@{
                Id            = 'Microsoft.NETFramework.ReferenceAssemblies'
                Version       = $refVer
                PrivateAssets = 'all'
            })
        }
    }
}

$stageDir = Join-Path ([System.IO.Path]::GetTempPath()) ('xsharp-probe-' + [Guid]::NewGuid().ToString('N'))
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

try {
    [void](New-Item -Path $stageDir -ItemType Directory -Force)

    # Copy or write primary source file
    $mainPrgName = 'Program.prg'
    if ($PSCmdlet.ParameterSetName -eq 'InlineCode') {
        [System.IO.File]::WriteAllText((Join-Path $stageDir $mainPrgName), $Code, $utf8NoBom)
    } else {
        $mainPrgName = [System.IO.Path]::GetFileName($SourcePath)
        Copy-Item -LiteralPath $SourcePath -Destination (Join-Path $stageDir $mainPrgName) -Force
    }

    foreach ($extra in $AdditionalFiles) {
        if (-not (Test-Path -LiteralPath $extra -PathType Leaf)) {
            throw "Additional file not found: $extra"
        }
        Copy-Item -LiteralPath $extra -Destination (Join-Path $stageDir ([System.IO.Path]::GetFileName($extra))) -Force
    }

    # Build .xsproj XML
    $propLines = New-Object System.Collections.Generic.List[string]
    [void]$propLines.Add("    <OutputType>$(Escape-XmlValue $OutputType)</OutputType>")
    [void]$propLines.Add("    <TargetFramework>$(Escape-XmlValue $TargetFramework)</TargetFramework>")
    [void]$propLines.Add("    <Dialect>$(Escape-XmlValue $Dialect)</Dialect>")

    $hasPpoProp = $false
    foreach ($key in $Properties.Keys) {
        if ($key -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
            throw "Invalid MSBuild property name: $key"
        }
        if ($key.Equals('PPO', [System.StringComparison]::OrdinalIgnoreCase)) {
            $hasPpoProp = $true
        }
        $valStr = [string]$Properties[$key]
        [void]$propLines.Add("    <$key>$(Escape-XmlValue $valStr)</$key>")
    }
    if ($DumpPpo -and -not $hasPpoProp) {
        [void]$propLines.Add('    <PPO>true</PPO>')
    }

    $pkgLines = New-Object System.Collections.Generic.List[string]
    foreach ($p in $pkgList) {
        if (-not [string]::IsNullOrWhiteSpace($p.PrivateAssets)) {
            [void]$pkgLines.Add("    <PackageReference Include=`"$(Escape-XmlValue $p.Id)`" Version=`"$(Escape-XmlValue $p.Version)`" PrivateAssets=`"$(Escape-XmlValue $p.PrivateAssets)`" />")
        } else {
            [void]$pkgLines.Add("    <PackageReference Include=`"$(Escape-XmlValue $p.Id)`" Version=`"$(Escape-XmlValue $p.Version)`" />")
        }
    }

    $xsprojSb = New-Object System.Text.StringBuilder
    [void]$xsprojSb.AppendLine('<Project Sdk="Microsoft.NET.Sdk">')
    [void]$xsprojSb.AppendLine('  <PropertyGroup>')
    foreach ($l in $propLines) { [void]$xsprojSb.AppendLine($l) }
    [void]$xsprojSb.AppendLine('  </PropertyGroup>')
    if ($pkgLines.Count -gt 0) {
        [void]$xsprojSb.AppendLine('  <ItemGroup>')
        foreach ($l in $pkgLines) { [void]$xsprojSb.AppendLine($l) }
        [void]$xsprojSb.AppendLine('  </ItemGroup>')
    }
    [void]$xsprojSb.AppendLine('</Project>')

    $projPath = Join-Path $stageDir 'Probe.xsproj'
    [System.IO.File]::WriteAllText($projPath, $xsprojSb.ToString(), $utf8NoBom)

    # Execute dotnet build or dotnet run
    $shouldBuildOnly = ($BuildOnly -or $OutputType -eq 'Library')
    if ($shouldBuildOnly) {
        $argsStr = "build `"$projPath`" -c $Configuration --nologo"
    } else {
        $argsStr = "run --project `"$projPath`" -c $Configuration"
    }

    $exec = Invoke-ProcessBounded -FileName $dotnetCmd.Source -Arguments $argsStr -WorkingDirectory $stageDir -TimeoutSec $TimeoutSeconds

    # Extract diagnostics
    $combined = ($exec.StdOut + [Environment]::NewLine + $exec.StdErr)
    $diagList = New-Object System.Collections.Generic.List[string]
    foreach ($line in ($combined -split "`r?`n")) {
        if ($line -match '\b(error|warning)\s+([A-Z]{2,5}\d{3,5})\s*:') {
            [void]$diagList.Add($line.Trim())
        }
    }

    # Read PPO / RSP if requested
    $ppoText = ''
    $rspText = ''
    $ppoFile = Get-ChildItem -Path $stageDir -Recurse -Filter '*.ppo' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($DumpPpo -and $null -ne $ppoFile) {
        $ppoText = [System.IO.File]::ReadAllText($ppoFile.FullName)
    }
    $rspFile = Get-ChildItem -Path (Join-Path $stageDir 'obj') -Recurse -Filter '*.rsp' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($DumpRsp -and $null -ne $rspFile) {
        $rspText = [System.IO.File]::ReadAllText($rspFile.FullName)
    }

    # Optionally copy artifacts before cleanup
    $copiedFiles = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($CopyArtifactsTo)) {
        $binDir = Join-Path $stageDir "bin\$Configuration\$TargetFramework"
        if (Test-Path -LiteralPath $binDir -PathType Container) {
            foreach ($ext in @('Probe.dll', 'Probe.exe', 'Probe.pdb')) {
                $src = Join-Path $binDir $ext
                if (Test-Path -LiteralPath $src -PathType Leaf) {
                    $dst = Join-Path $CopyArtifactsTo $ext
                    Copy-Item -LiteralPath $src -Destination $dst -Force
                    [void]$copiedFiles.Add($dst)
                }
            }
        }
        if ($null -ne $ppoFile) {
            $dstPpo = Join-Path $CopyArtifactsTo $ppoFile.Name
            Copy-Item -LiteralPath $ppoFile.FullName -Destination $dstPpo -Force
            [void]$copiedFiles.Add($dstPpo)
        }
        if ($null -ne $rspFile) {
            $dstRsp = Join-Path $CopyArtifactsTo $rspFile.Name
            Copy-Item -LiteralPath $rspFile.FullName -Destination $dstRsp -Force
            [void]$copiedFiles.Add($dstRsp)
        }
    }

    $resultObj = [pscustomobject]@{
        Dialect         = $Dialect
        TargetFramework = $TargetFramework
        Configuration   = $Configuration
        OutputType      = $OutputType
        BuildOnly       = [bool]$shouldBuildOnly
        ExitCode        = $exec.ExitCode
        TimedOut        = $exec.TimedOut
        Diagnostics     = $diagList.ToArray()
        StdOut          = $exec.StdOut
        StdErr          = $exec.StdErr
        Ppo             = $ppoText
        Rsp             = $rspText
        CopiedArtifacts = $copiedFiles.ToArray()
    }

    if ($Json) {
        $resultObj | ConvertTo-Json -Depth 5
    } else {
        Write-Output "=== XSHARP-PROBE ($Dialect | $TargetFramework | $Configuration | ExitCode=$($exec.ExitCode) | TimedOut=$($exec.TimedOut)) ==="
        if ($diagList.Count -gt 0) {
            Write-Output '--- DIAGNOSTICS ---'
            foreach ($d in $diagList) { Write-Output $d }
        }
        if (-not [string]::IsNullOrWhiteSpace($exec.StdOut)) {
            Write-Output '--- STDOUT ---'
            Write-Output $exec.StdOut
        }
        if (-not [string]::IsNullOrWhiteSpace($exec.StdErr)) {
            Write-Output '--- STDERR ---'
            Write-Output $exec.StdErr
        }
        if ($DumpRsp) {
            Write-Output '--- RSP ---'
            if ([string]::IsNullOrWhiteSpace($rspText)) { Write-Output '(no .rsp file generated)' } else { Write-Output $rspText }
        }
        if ($DumpPpo) {
            Write-Output '--- PPO ---'
            if ([string]::IsNullOrWhiteSpace($ppoText)) { Write-Output '(no .ppo file generated)' } else { Write-Output $ppoText }
        }
        if ($copiedFiles.Count -gt 0) {
            Write-Output '--- COPIED ARTIFACTS ---'
            foreach ($c in $copiedFiles) { Write-Output $c }
        }
    }

    if ($exec.TimedOut) {
        exit 124
    }
    exit $exec.ExitCode
} finally {
    if (Test-Path -LiteralPath $stageDir) {
        for ($attempt = 0; $attempt -lt 3; $attempt++) {
            try {
                Remove-Item -LiteralPath $stageDir -Recurse -Force -ErrorAction Stop
                break
            } catch {
                Start-Sleep -Milliseconds 150
            }
        }
    }
}
