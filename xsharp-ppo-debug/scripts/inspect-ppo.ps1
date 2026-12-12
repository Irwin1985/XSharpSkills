[CmdletBinding(DefaultParameterSetName = 'ByProject')]
param(
    [Parameter(Mandatory = $true, ParameterSetName = 'ByProject')]
    [ValidateNotNullOrEmpty()]
    [string]$ProjectPath,

    [Parameter(ParameterSetName = 'ByFiles')]
    [string]$PpoPath = '',

    [Parameter(ParameterSetName = 'ByFiles')]
    [string]$RspPath = '',

    [string]$SourceFile = '',

    [ValidateRange(0, 1000000)]
    [int]$StartLine = 0,

    [ValidateRange(0, 1000000)]
    [int]$EndLine = 0,

    [ValidateSet('Debug', 'Release')]
    [string]$Configuration = 'Debug',

    [string]$TargetFramework = '',

    [ValidateRange(5, 600)]
    [int]$TimeoutSeconds = 90,

    [switch]$Json
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Read-LinesShared {
    param([string]$FilePath)
    $list = New-Object System.Collections.Generic.List[string]
    $fs = [System.IO.File]::Open($FilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try {
        $sr = New-Object System.IO.StreamReader($fs, $true)
        try {
            while (-not $sr.EndOfStream) {
                [void]$list.Add($sr.ReadLine())
            }
        } finally {
            $sr.Dispose()
        }
    } finally {
        $fs.Dispose()
    }
    return ,$list.ToArray()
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
                if ($env:OS -eq 'Windows_NT') { & taskkill.exe /F /T /PID $proc.Id 2>$null | Out-Null }
                else { $proc.Kill() }
            } catch { try { $proc.Kill() } catch { } }
            try { [void]$proc.WaitForExit(3000) } catch { }
        } else {
            $proc.WaitForExit()
            $exitCode = $proc.ExitCode
        }
        try { if ($outTask.Wait(3000)) { $stdOut = $outTask.Result } } catch { }
        try { if ($errTask.Wait(3000)) { $stdErr = $errTask.Result } } catch { }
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

function Split-CommandArgs {
    param([string]$Text)
    $argsOut = New-Object System.Collections.Generic.List[string]
    $sb = New-Object System.Text.StringBuilder
    $inQuotes = $false
    for ($i = 0; $i -lt $Text.Length; $i++) {
        $ch = $Text[$i]
        if ($ch -eq '"') {
            $inQuotes = -not $inQuotes
            continue
        }
        if (-not $inQuotes -and [char]::IsWhiteSpace($ch)) {
            if ($sb.Length -gt 0) {
                [void]$argsOut.Add($sb.ToString())
                [void]$sb.Clear()
            }
            continue
        }
        [void]$sb.Append($ch)
    }
    if ($sb.Length -gt 0) {
        [void]$argsOut.Add($sb.ToString())
    }
    return ,$argsOut.ToArray()
}

function Parse-RspContent {
    param([string[]]$Lines)
    $dialect = ''
    $strictFlags = New-Object System.Collections.Generic.List[string]
    $compatFlags = New-Object System.Collections.Generic.List[string]
    $defines = New-Object System.Collections.Generic.List[string]
    $includes = New-Object System.Collections.Generic.List[string]
    $headerFlags = New-Object System.Collections.Generic.List[string]
    $noWarn = New-Object System.Collections.Generic.List[string]
    $refCount = 0
    $xsharpRefs = New-Object System.Collections.Generic.List[string]
    $sources = New-Object System.Collections.Generic.List[string]

    $tokens = Split-CommandArgs -Text ($Lines -join ' ')
    foreach ($raw in $tokens) {
        $t = $raw.Trim()
        if ([string]::IsNullOrWhiteSpace($t)) { continue }

        if ($t -match '(?i)^/dialect:(.+)$') {
            $dialect = $Matches[1]
        } elseif ($t -match '(?i)^/(az|allowdot|namedarguments|modernsyntax|enforceoverride|enforceself|cs|nullable|ovf|checked|unsafe|initlocals|ins|allowoldstyleassignments)([+:-].*)?$') {
            [void]$strictFlags.Add($t)
        } elseif ($t -match '(?i)^/(vo\d+|fox\d+|xpp\d+|lb|memvar|undeclared|noinit)([+:-].*)?$') {
            [void]$compatFlags.Add($t)
        } elseif ($t -match '(?i)^/(d|define):(.+)$') {
            [void]$defines.Add($Matches[2])
        } elseif ($t -match '(?i)^/(i|include):(.+)$') {
            [void]$includes.Add($Matches[2])
        } elseif ($t -match '(?i)^/(nostddefs|stddefs|ppo|codepage)([+:-].*)?$') {
            [void]$headerFlags.Add($t)
        } elseif ($t -match '(?i)^/nowarn:(.+)$') {
            [void]$noWarn.Add($Matches[1])
        } elseif ($t -match '(?i)^/(r|reference):(.+)$') {
            $refCount++
            $refVal = $Matches[2].Trim('"')
            $refLeaf = [System.IO.Path]::GetFileName($refVal)
            if ($refLeaf -match '(?i)^(XSharp\.|VO[A-Z])') {
                [void]$xsharpRefs.Add($refLeaf)
            }
        } elseif (-not $t.StartsWith('/') -and $t -match '(?i)\.prg$') {
            [void]$sources.Add($t)
        }
    }

    return [pscustomobject]@{
        Dialect         = $dialect
        StrictFlags     = $strictFlags.ToArray()
        CompatFlags     = $compatFlags.ToArray()
        Defines         = $defines.ToArray()
        IncludePaths    = $includes.ToArray()
        HeaderFlags     = $headerFlags.ToArray()
        NoWarn          = $noWarn.ToArray()
        ReferenceCount  = $refCount
        XSharpRefs      = @($xsharpRefs | Select-Object -Unique)
        SourceFiles     = $sources.ToArray()
    }
}

function Parse-PpoAligned {
    param(
        [string[]]$Lines,
        [string]$DefaultFile,
        [string]$FilterFile,
        [int]$MinLine,
        [int]$MaxLine
    )

    $curFile = $DefaultFile
    $curLine = 1
    $filterLeaf = if ([string]::IsNullOrWhiteSpace($FilterFile)) { '' } else { [System.IO.Path]::GetFileName($FilterFile) }
    $filterStem = if ([string]::IsNullOrWhiteSpace($FilterFile)) { '' } else { [System.IO.Path]::GetFileNameWithoutExtension($FilterFile) }
    $entries = New-Object System.Collections.Generic.List[object]

    for ($i = 0; $i -lt $Lines.Length; $i++) {
        $ln = $Lines[$i]
        if ($ln -match '^\s*#line\s+(\d+)(?:\s+"([^"]+)")?') {
            $curLine = [int]$Matches[1]
            if ($Matches.Count -ge 3 -and -not [string]::IsNullOrWhiteSpace($Matches[2])) {
                $curFile = $Matches[2]
            }
            continue
        }

        if ([string]::IsNullOrWhiteSpace($ln)) {
            if ($curLine -gt 0) { $curLine++ }
            continue
        }

        $trimmed = $ln.Trim()
        # Filter out pure standard-header noise unless user explicitly asked for that header
        $fileLeaf = if ([string]::IsNullOrWhiteSpace($curFile)) { '' } else { [System.IO.Path]::GetFileName($curFile) }
        $includeRow = $true
        if (-not [string]::IsNullOrWhiteSpace($filterLeaf)) {
            if (-not ($fileLeaf.Equals($filterLeaf, [System.StringComparison]::OrdinalIgnoreCase) -or
                      [System.IO.Path]::GetFileNameWithoutExtension($fileLeaf).Equals($filterStem, [System.StringComparison]::OrdinalIgnoreCase))) {
                $includeRow = $false
            }
        } elseif ($fileLeaf -match '(?i)\.(xh|vh|ch)$') {
            $includeRow = $false
        }

        if ($includeRow -and $MinLine -gt 0 -and $curLine -lt $MinLine) { $includeRow = $false }
        if ($includeRow -and $MaxLine -gt 0 -and $curLine -gt $MaxLine) { $includeRow = $false }

        if ($includeRow) {
            [void]$entries.Add([pscustomobject]@{
                PpoLine    = $i + 1
                SourceFile = $fileLeaf
                SourceLine = $curLine
                Code       = $trimmed
            })
        }

        if ($curLine -gt 0) { $curLine++ }
    }

    return ,$entries.ToArray()
}

$stageDir = ''
$createdPpoFiles = New-Object System.Collections.Generic.List[string]
$buildExitCode = 0
$buildTimedOut = $false
$buildDiags = New-Object System.Collections.Generic.List[string]
$resolvedPpo = ''
$resolvedRsp = ''

try {
    if ($PSCmdlet.ParameterSetName -eq 'ByProject') {
        $dotnetCmd = Get-Command dotnet -ErrorAction SilentlyContinue
        if ($null -eq $dotnetCmd) {
            throw 'Prerequisite missing: dotnet CLI was not found on PATH.'
        }
        if (-not (Test-Path -LiteralPath $ProjectPath -PathType Leaf)) {
            throw "Project file not found: $ProjectPath"
        }
        $fullProj = (Resolve-Path -LiteralPath $ProjectPath).ProviderPath
        $projDir = [System.IO.Path]::GetDirectoryName($fullProj)

        $stageDir = Join-Path ([System.IO.Path]::GetTempPath()) ('xsharp-ppo-' + [Guid]::NewGuid().ToString('N'))
        $tempObj = Join-Path $stageDir 'obj'
        $tempBin = Join-Path $stageDir 'bin'
        [void](New-Item -Path $tempObj -ItemType Directory -Force)
        [void](New-Item -Path $tempBin -ItemType Directory -Force)

        # Snapshot pre-existing .ppo files in project dir so we can clean up any .ppo emitted beside .prg by xsc
        $preExistingPpo = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($ep in (Get-ChildItem -Path $projDir -Recurse -Filter '*.ppo' -File -ErrorAction SilentlyContinue)) {
            [void]$preExistingPpo.Add($ep.FullName)
        }

        # Use forward slashes for trailing-slash MSBuild dir properties to avoid Win32 `\"` quote escaping
        $tempObjArg = ($tempObj -replace '\\', '/') + '/'
        $tempBinArg = ($tempBin -replace '\\', '/') + '/'

        $argList = New-Object System.Collections.Generic.List[string]
        [void]$argList.Add("build `"$fullProj`"")
        [void]$argList.Add("-c $Configuration")
        [void]$argList.Add('--nologo')
        [void]$argList.Add('-p:PPO=true')
        [void]$argList.Add("-p:BaseIntermediateOutputPath=`"$tempObjArg`"")
        [void]$argList.Add("-p:OutputPath=`"$tempBinArg`"")
        if (-not [string]::IsNullOrWhiteSpace($TargetFramework)) {
            [void]$argList.Add("-f $TargetFramework")
        }

        $exec = Invoke-ProcessBounded -FileName $dotnetCmd.Source -Arguments ($argList -join ' ') -WorkingDirectory $projDir -TimeoutSec $TimeoutSeconds
        $buildExitCode = $exec.ExitCode
        $buildTimedOut = $exec.TimedOut

        $combined = ($exec.StdOut + [Environment]::NewLine + $exec.StdErr)
        foreach ($line in ($combined -split "`r?`n")) {
            if ($line -match '\b(error|warning)\s+([A-Z]{2,5}\d{3,5})\s*:') {
                [void]$buildDiags.Add($line.Trim())
            }
        }
        if ($buildExitCode -ne 0 -and $buildDiags.Count -eq 0 -and -not [string]::IsNullOrWhiteSpace($combined)) {
            [void]$buildDiags.Add($combined.Trim())
        }

        # Locate .rsp inside tempObj
        $rspFiles = @(Get-ChildItem -Path $tempObj -Recurse -Filter '*.rsp' -ErrorAction SilentlyContinue)
        if ($rspFiles.Count -gt 0) {
            $resolvedRsp = $rspFiles[0].FullName
        }

        # Collect ALL newly emitted .ppo files beside sources + any inside stageDir (cleaning projDir ones in finally)
        $ppoCandidates = New-Object System.Collections.Generic.List[System.IO.FileInfo]
        foreach ($np in (Get-ChildItem -Path $projDir -Recurse -Filter '*.ppo' -File -ErrorAction SilentlyContinue)) {
            if (-not $preExistingPpo.Contains($np.FullName)) {
                [void]$createdPpoFiles.Add($np.FullName)
                [void]$ppoCandidates.Add($np)
            }
        }
        foreach ($sp in (Get-ChildItem -Path $stageDir -Recurse -Filter '*.ppo' -File -ErrorAction SilentlyContinue)) {
            [void]$ppoCandidates.Add($sp)
        }
        if ($ppoCandidates.Count -gt 0) {
            if (-not [string]::IsNullOrWhiteSpace($SourceFile)) {
                $stem = [System.IO.Path]::GetFileNameWithoutExtension($SourceFile)
                $matchPpo = $ppoCandidates | Where-Object { [System.IO.Path]::GetFileNameWithoutExtension($_.Name).Equals($stem, [System.StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 1
                if ($null -ne $matchPpo) { $resolvedPpo = $matchPpo.FullName }
                else { $resolvedPpo = $ppoCandidates[0].FullName }
            } else {
                $nonGen = $ppoCandidates | Where-Object { $_.Name -notmatch '(?i)(AssemblyAttributes|AssemblyInfo)\.ppo$' } | Select-Object -First 1
                if ($null -ne $nonGen) { $resolvedPpo = $nonGen.FullName }
                else { $resolvedPpo = $ppoCandidates[0].FullName }
            }
        }
    } else {
        if ([string]::IsNullOrWhiteSpace($PpoPath) -and [string]::IsNullOrWhiteSpace($RspPath)) {
            throw 'Specify at least one of -PpoPath or -RspPath (or use -ProjectPath).'
        }
        if (-not [string]::IsNullOrWhiteSpace($PpoPath)) {
            if (-not (Test-Path -LiteralPath $PpoPath -PathType Leaf)) { throw "PPO file not found: $PpoPath" }
            $resolvedPpo = (Resolve-Path -LiteralPath $PpoPath).ProviderPath
        }
        if (-not [string]::IsNullOrWhiteSpace($RspPath)) {
            if (-not (Test-Path -LiteralPath $RspPath -PathType Leaf)) { throw "RSP file not found: $RspPath" }
            $resolvedRsp = (Resolve-Path -LiteralPath $RspPath).ProviderPath
        }
    }

    $rspSummary = $null
    if (-not [string]::IsNullOrWhiteSpace($resolvedRsp)) {
        $rspLines = Read-LinesShared -FilePath $resolvedRsp
        $rspSummary = Parse-RspContent -Lines $rspLines
    }

    $ppoEntries = @()
    $hints = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($resolvedPpo)) {
        $ppoLines = Read-LinesShared -FilePath $resolvedPpo
        $defaultSrc = [System.IO.Path]::GetFileNameWithoutExtension($resolvedPpo) + '.prg'
        $ppoEntries = Parse-PpoAligned -Lines $ppoLines -DefaultFile $defaultSrc -FilterFile $SourceFile -MinLine $StartLine -MaxLine $EndLine

        foreach ($entry in $ppoEntries) {
            if ($entry.Code -match '^\s*#(elif|elseif)\b') {
                [void]$hints.Add("Line $($entry.SourceLine): #elif/#elseif detected in PPO (X# does not support #elif; nest #if inside #else).")
            }
            if ($entry.Code -match '\b__SqlResolveName\b|\b__Vfp') {
                # Informational check only if XS9073 appeared in build diagnostics
                if (($buildDiags -join ' ') -match 'XS9073') {
                    [void]$hints.Add("Line $($entry.SourceLine): UDC expanded to FoxPro runtime helper alongside XS9073 — verify XSharp.VFP NuGet version matches the installed X# compiler.")
                }
            }
        }
    }

    foreach ($d in $buildDiags) {
        if ($d -match 'WRN_ObsoleteInclude|XS9075') {
            [void]$hints.Add("Obsolete legacy header skipped automatically by compiler ($d).")
        }
    }

    $resultObj = [pscustomobject]@{
        BuildExitCode   = $buildExitCode
        BuildTimedOut   = $buildTimedOut
        Diagnostics     = $buildDiags.ToArray()
        RspFile         = $resolvedRsp
        RspSummary      = $rspSummary
        PpoFile         = $resolvedPpo
        AlignedPpoCount = $ppoEntries.Count
        AlignedPpo      = $ppoEntries
        Hints           = @($hints | Select-Object -Unique)
    }

    if ($Json) {
        $resultObj | ConvertTo-Json -Depth 6
        exit 0
    }

    Write-Output '=== XSHARP-PPO-DEBUG ==='
    if ($PSCmdlet.ParameterSetName -eq 'ByProject') {
        Write-Output ("Build ExitCode: {0} | TimedOut: {1} | Diagnostics: {2}" -f $buildExitCode, $buildTimedOut, $buildDiags.Count)
        foreach ($d in $buildDiags) { Write-Output ('  ' + $d) }
    }

    if ($null -ne $rspSummary) {
        Write-Output ''
        Write-Output '--- EFFECTIVE .RSP SWITCHES ---'
        Write-Output ('Dialect      : ' + $rspSummary.Dialect)
        Write-Output ('Strict/Core  : ' + ($rspSummary.StrictFlags -join ' '))
        Write-Output ('Compat Flags : ' + ($rspSummary.CompatFlags -join ' '))
        Write-Output ('Defines      : ' + ($rspSummary.Defines -join '; '))
        Write-Output ('Header Flags : ' + ($rspSummary.HeaderFlags -join ' '))
        if ($rspSummary.IncludePaths.Count -gt 0) {
            Write-Output ('IncludePaths : ' + ($rspSummary.IncludePaths -join '; '))
        }
        if ($rspSummary.NoWarn.Count -gt 0) {
            Write-Output ('NoWarn       : ' + ($rspSummary.NoWarn -join '; '))
        }
        Write-Output ('References   : {0} total (X#/VOSDK: {1})' -f $rspSummary.ReferenceCount, ($rspSummary.XSharpRefs -join ', '))
    }

    if ($resultObj.Hints.Count -gt 0) {
        Write-Output ''
        Write-Output '--- PREPROCESSOR HINTS ---'
        foreach ($h in $resultObj.Hints) { Write-Output ('- ' + $h) }
    }

    Write-Output ''
    Write-Output ('--- ALIGNED .PPO OUTPUT ({0} non-empty lines) ---' -f $ppoEntries.Count)
    if ($ppoEntries.Count -eq 0) {
        Write-Output '(no matching .ppo lines found; check -SourceFile / -StartLine / -EndLine or verify PPO was emitted)'
    } else {
        $lastSrc = ''
        foreach ($e in $ppoEntries) {
            if ($e.SourceFile -ne $lastSrc) {
                $lastSrc = $e.SourceFile
                Write-Output ('[File: {0}]' -f $lastSrc)
            }
            Write-Output ('  L{0,-5} (ppo:{1,-5}) {2}' -f $e.SourceLine, $e.PpoLine, $e.Code)
        }
    }
} finally {
    foreach ($cp in $createdPpoFiles) {
        if (Test-Path -LiteralPath $cp -PathType Leaf) {
            Remove-Item -LiteralPath $cp -Force -ErrorAction SilentlyContinue
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($stageDir) -and (Test-Path -LiteralPath $stageDir)) {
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
