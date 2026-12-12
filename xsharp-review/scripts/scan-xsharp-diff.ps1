[CmdletBinding(DefaultParameterSetName = 'GitDiff')]
param(
    [Parameter(ParameterSetName = 'GitDiff')]
    [string]$RepoPath = '.',

    [Parameter(ParameterSetName = 'GitDiff')]
    [string]$BaseRef = '',

    [Parameter(Mandatory = $true, ParameterSetName = 'ExplicitFiles')]
    [string[]]$Files,

    [ValidateSet('Markdown', 'Json')]
    [string]$Format = 'Markdown'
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
            while (-not $sr.EndOfStream) { [void]$list.Add($sr.ReadLine()) }
        } finally { $sr.Dispose() }
    } finally { $fs.Dispose() }
    return ,$list.ToArray()
}

# Build target map: FullPath -> HashSet<int> of changed line numbers ($null means scan whole file)
$targets = @{}
$displayBase = ''

if ($PSCmdlet.ParameterSetName -eq 'ExplicitFiles') {
    foreach ($fp in $Files) {
        if (-not (Test-Path -LiteralPath $fp -PathType Leaf)) {
            throw "File not found: $fp"
        }
        $full = (Resolve-Path -LiteralPath $fp).ProviderPath
        $targets[$full] = $null
    }
    $displayBase = (Get-Location).Path
} else {
    if (-not (Test-Path -LiteralPath $RepoPath -PathType Container)) {
        throw "Repository directory not found: $RepoPath"
    }
    $repoFull = (Resolve-Path -LiteralPath $RepoPath).ProviderPath
    $displayBase = $repoFull

    $gitCmd = Get-Command git -ErrorAction SilentlyContinue
    if ($null -eq $gitCmd) {
        throw 'git was not found on PATH. Pass -Files to scan files without git.'
    }

    $diffArgs = if ([string]::IsNullOrWhiteSpace($BaseRef)) {
        @('-C', $repoFull, 'diff', '--unified=0', '--no-color', 'HEAD')
    } else {
        @('-C', $repoFull, 'diff', '--unified=0', '--no-color', "$BaseRef...HEAD")
    }

    $diffLines = & $gitCmd.Source @diffArgs 2>$null
    if ($LASTEXITCODE -ne 0) {
        # Fallback if HEAD does not exist yet
        $diffLines = & $gitCmd.Source -C $repoFull diff --unified=0 --no-color 2>$null
    }

    $curRel = ''
    $curNewLine = 0
    foreach ($dl in @($diffLines)) {
        if ($dl -match '^\+\+\+ b/(.+)$') {
            $curRel = $Matches[1]
            continue
        }
        if ($dl -match '^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@') {
            $curNewLine = [int]$Matches[1]
            continue
        }
        if ($dl.StartsWith('+') -and -not $dl.StartsWith('+++')) {
            if ($curRel -match '(?i)\.(prg|xh|vh|xsproj)$') {
                $full = Join-Path $repoFull ($curRel -replace '/', '\')
                if (Test-Path -LiteralPath $full -PathType Leaf) {
                    if (-not $targets.ContainsKey($full)) {
                        $targets[$full] = New-Object 'System.Collections.Generic.HashSet[int]'
                    }
                    [void]$targets[$full].Add($curNewLine)
                }
            }
            $curNewLine++
        }
    }
}

$findings = New-Object System.Collections.Generic.List[object]

function Add-Finding {
    param(
        [string]$Tier,
        [string]$Severity,
        [string]$Rule,
        [string]$File,
        [int]$Line,
        [string]$Message,
        [string]$Snippet
    )
    $snip = if ($Snippet.Length -gt 105) { $Snippet.Substring(0, 105) + '...' } else { $Snippet }
    [void]$findings.Add([pscustomobject]@{
        Tier     = $Tier
        Severity = $Severity
        Rule     = $Rule
        File     = $File
        Line     = $Line
        Message  = $Message
        Snippet  = $snip
    })
}

function Should-ReportLine {
    param($ChangedSet, [int]$LineNo)
    if ($null -eq $ChangedSet) { return $true }
    return $ChangedSet.Contains($LineNo)
}

foreach ($fullPath in $targets.Keys) {
    $changedSet = $targets[$fullPath]
    $rel = if ($fullPath.StartsWith($displayBase.TrimEnd('\') + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
        $fullPath.Substring($displayBase.TrimEnd('\').Length + 1)
    } else {
        [System.IO.Path]::GetFileName($fullPath)
    }

    $lines = Read-LinesShared -FilePath $fullPath
    $rawAll = $lines -join "`n"
    $ext = [System.IO.Path]::GetExtension($fullPath).ToLowerInvariant()

    if ($ext -eq '.xsproj') {
        for ($i = 0; $i -lt $lines.Length; $i++) {
            $ln = $lines[$i]
            $lineNo = $i + 1
            if (-not (Should-ReportLine $changedSet $lineNo)) { continue }
            if ($ln -match '(?i)<AZ>\s*(true|false)\s*</AZ>') {
                Add-Finding 'Tier 1' 'High' 'XSPROJ_AZ_CHANGE' $rel $lineNo 'Modifying <AZ> changes array indexing base across the whole project; audit all bracket indices and loops.' $ln.Trim()
            }
            if ($ln -match '(?i)<Dialect>') {
                Add-Finding 'Tier 1' 'High' 'XSPROJ_DIALECT_CHANGE' $rel $lineNo 'Changing <Dialect> alters lexical, operator, and runtime semantics; verify downstream compatibility.' $ln.Trim()
            }
        }
        continue
    }

    $hasNativeDecl = ($rawAll -match '(?i)\b(_DLL|DllImport|DECLARE\s+[A-Za-z_]+\s+IN)\b')
    $hasZeroIndex = ($rawAll -match '\[0\]')
    $hasOneBasedXBase = ($rawAll -match '(?i)\b(ADel|AIns|AScan|SubStr|At)\s*\(')
    if ($hasZeroIndex -and $hasOneBasedXBase) {
        Add-Finding 'Tier 1' 'Medium' 'AZ_ONE_BASED_MIX' $rel 1 'File contains both `[0]` 0-based indexing and 1-based xBase functions (`ADel`/`AIns`/`AScan`/`SubStr`/`At`); verify index bases are not mixed.' 'File-level check'
    }

    # Parse routines for context-sensitive checks (FINALLY restoration, ASYNC/AWAIT ThreadLocal, loops)
    $routineBlocks = New-Object System.Collections.Generic.List[object]
    $curBlock = $null
    $loopDepth = 0
    $inClass = $false

    for ($i = 0; $i -lt $lines.Length; $i++) {
        $ln = $lines[$i]
        $lineNo = $i + 1
        $trimmed = $ln.Trim()
        if ($trimmed -eq '' -or $trimmed.StartsWith('//') -or $trimmed.StartsWith('*') -or $trimmed.StartsWith('&&')) {
            continue
        }
        $codeOnly = $trimmed -replace '\s+//.*$', ''

        if ($codeOnly -match '(?i)^\s*(PUBLIC\s+|INTERNAL\s+|PRIVATE\s+|PROTECT(ED)?\s+)?(SEALED\s+|ABSTRACT\s+|STATIC\s+|PARTIAL\s+)?CLASS\b') {
            $inClass = $true
        } elseif ($codeOnly -match '(?i)^\s*END\s+CLASS\b') {
            $inClass = $false
        }

        if ($codeOnly -match '(?i)^\s*(PUBLIC\s+|PRIVATE\s+|PROTECT(ED)?\s+|INTERNAL\s+)?(STATIC\s+)?(VIRTUAL\s+|OVERRIDE\s+|NEW\s+)?(ASYNC\s+)?(FUNCTION|PROCEDURE|METHOD|CONSTRUCTOR)\b') {
            $curBlock = [pscustomobject]@{
                StartLine  = $lineNo
                IsAsync    = ($codeOnly -match '(?i)\bASYNC\b')
                HasAwait   = $false
                HasFinally = $false
                StateHits  = (New-Object System.Collections.Generic.List[object])
                AsyncHits  = (New-Object System.Collections.Generic.List[object])
            }
            [void]$routineBlocks.Add($curBlock)
            $loopDepth = 0
        } elseif ($null -ne $curBlock) {
            if ($codeOnly -match '(?i)\bAWAIT\b') { $curBlock.HasAwait = $true }
            if ($codeOnly -match '(?i)^\s*FINALLY\b') { $curBlock.HasFinally = $true }
            if ($codeOnly -match '(?i)\b(SetExact|SetDateFormat|SetDeleted|SetCollation|ErrorBlock|DbSelectArea)\s*\([^)]+\)|\bCoreDb\.Notify\s*\+=') {
                [void]$curBlock.StateHits.Add([pscustomobject]@{ Line = $lineNo; Text = $trimmed })
            }
            if ($curBlock.IsAsync -and ($codeOnly -match '(?i)\b(DbUseArea|DbSelectArea|DbSeek|DbSkip|FieldGet|FieldPut|USE\s+\w|MEMVAR\b|SetExact|SetDateFormat|SetDeleted)\b')) {
                [void]$curBlock.AsyncHits.Add([pscustomobject]@{ Line = $lineNo; Text = $trimmed })
            }
            if ($codeOnly -match '(?i)^\s*END\s+(FUNCTION|PROCEDURE|METHOD|CONSTRUCTOR)\b|^\s*(ENDFUNC|ENDPROC)\b') {
                $curBlock = $null
                $loopDepth = 0
            }
        }

        # Loop tracking for hot-path allocation smells
        if ($codeOnly -match '(?i)^\s*(FOR|FOREACH|DO\s+WHILE|WHILE|REPEAT|SCAN)\b') { $loopDepth++ }
        elseif ($codeOnly -match '(?i)^\s*(NEXT|ENDDO|END\s+WHILE|END\s+FOR|UNTIL|ENDSCAN|ENDFOR)\b') { if ($loopDepth -gt 0) { $loopDepth-- } }

        if (-not (Should-ReportLine $changedSet $lineNo)) { continue }

        # Tier 1 silent compile-clean traps
        if ($codeOnly -match '(?i)^\s*#(elif|elseif)\b') {
            Add-Finding 'Tier 1' 'Critical' 'SILENT_ELIF' $rel $lineNo 'X# has no `#elif`; inside a false `#if` branch it is silently skipped with zero errors. Nest `#if` inside `#else`.' $trimmed
        }
        if ($codeOnly -match '(?i)(?<![A-Za-z0-9_])(i|ie|ei)"[^"]*\{[A-Za-z_][A-Za-z0-9_]*:[A-Za-z_][A-Za-z0-9_]*\}[^"]*"') {
            Add-Finding 'Tier 1' 'High' 'SILENT_INTERP_COLON' $rel $lineNo 'Single `:` inside `i"..."` under AllowDot=true silently formats `obj.ToString()` instead of accessing the property.' $trimmed
        }
        if ($codeOnly -match '(?i)(?<![A-Za-z0-9_])(i|ie|ei)"[^"]*\{[^\{\}:]+,\s*-?\d+(::[^\}]+)?\}[^"]*"') {
            Add-Finding 'Tier 1' 'Medium' 'SILENT_INTERP_ALIGN' $rel $lineNo 'Interpolated alignment `,width` is silently ignored in X# 3.1; use `String.Format` or `:PadLeft()`.' $trimmed
        }
        if ($codeOnly -match '(?i)\bFOR\b.*\bDOWNTO\b.*\bSTEP\s*-\s*\d+') {
            Add-Finding 'Tier 1' 'Critical' 'SILENT_DOWNTO_INF_LOOP' $rel $lineNo '`FOR ... DOWNTO ... STEP -N` lowers to `i -= (-N)` and loops infinitely; use a positive `STEP`.' $trimmed
        }

        # Tier 3 security & native interop
        if ($codeOnly -match '(?i)\b(MCompile|MExec|ExecScript)\s*\(([^)]+)\)') {
            $argExpr = $Matches[2].Trim()
            if ($argExpr -notmatch '^["'']') {
                Add-Finding 'Tier 3' 'High' 'MACRO_INJECTION_RISK' $rel $lineNo 'Dynamic runtime macro/script execution compiles arbitrary X#/.NET code in-process; confirm input is strictly trusted.' $trimmed
            }
        }
        if ($hasNativeDecl -and ($codeOnly -match '(?i)\b(FOpen|FCreate)\s*\(')) {
            Add-Finding 'Tier 3' 'High' 'FOPEN_NATIVE_HANDLE' $rel $lineNo 'X# `FOpen()`/`FCreate()` returns a managed FileStream table key, NOT a Win32 OS handle; never pass it to Win32 P/Invoke APIs.' $trimmed
        }

        # Tier 4 performance & visibility hygiene
        if ($loopDepth -gt 0 -and ($codeOnly -match '\b(JsonSerializerOptions\s*\{|Regex\s*\{)')) {
            Add-Finding 'Tier 4' 'Medium' 'HOT_LOOP_ALLOC' $rel $lineNo 'Avoid creating `JsonSerializerOptions{}` or `Regex{}` inside loops; cache once in a `PRIVATE STATIC INITONLY` field.' $trimmed
        }
        if ($codeOnly -match '(?i)\b(GC\.Collect|CollectForced)\s*\(') {
            Add-Finding 'Tier 4' 'Low' 'MANUAL_GC_COLLECT' $rel $lineNo 'Avoid forcing GC collection in application code; use `IDisposable` (`USING VAR`) for timely handle release.' $trimmed
        }
        if ($inClass -and ($codeOnly -match '(?i)^\s*(METHOD|PROPERTY|FIELD)\s+[A-Za-z_]') -and ($codeOnly -notmatch '(?i)\b(IDisposable|IEnumerable|ILogger)\.' )) {
            Add-Finding 'Tier 4' 'Low' 'IMPLICIT_PUBLIC_MEMBER' $rel $lineNo 'Member omits access modifier and defaults to `PUBLIC` in X#; specify `PRIVATE`, `PROTECT`, `INTERNAL`, or `PUBLIC` explicitly.' $trimmed
        }
    }

    # Emit routine-level Tier 2 findings
    foreach ($blk in $routineBlocks) {
        if (-not $blk.HasFinally) {
            foreach ($sh in $blk.StateHits) {
                if (Should-ReportLine $changedSet $sh.Line) {
                    Add-Finding 'Tier 2' 'High' 'UNRESTORED_RUNTIME_STATE' $rel $sh.Line 'RuntimeState / ErrorBlock / workarea / Notify mutation without a `FINALLY` restoration block in this routine.' $sh.Text
                }
            }
        }
        if ($blk.IsAsync -and $blk.HasAwait) {
            foreach ($ah in $blk.AsyncHits) {
                if (Should-ReportLine $changedSet $ah.Line) {
                    Add-Finding 'Tier 2' 'Critical' 'ASYNC_THREADLOCAL_STATE' $rel $ah.Line 'RDD workarea or `RuntimeState` access inside an `ASYNC` routine with `AWAIT` (`RuntimeState` and `Workareas` are `ThreadLocal`).' $ah.Text
                }
            }
        }
    }
}

$report = [pscustomobject]@{
    Mode          = $PSCmdlet.ParameterSetName
    FilesScanned  = $targets.Count
    FindingCount  = $findings.Count
    Findings      = $findings.ToArray()
}

if ($Format -eq 'Json') {
    $report | ConvertTo-Json -Depth 5
    exit 0
}

Write-Output '# X# Diff & Code Review Scan'
Write-Output ''
Write-Output ('- **Files Scanned**: {0} | **Findings**: {1}' -f $targets.Count, $findings.Count)
Write-Output ''
if ($findings.Count -eq 0) {
    Write-Output 'No automated X# review risks flagged in the scanned scope.'
    exit 0
}
Write-Output '| Tier | Severity | Rule | Location | Message |'
Write-Output '|---|---|---|---|---|'
foreach ($f in $findings) {
    Write-Output ('| {0} | {1} | `{2}` | `{3}:{4}` | {5} |' -f $f.Tier, $f.Severity, $f.Rule, $f.File, $f.Line, $f.Message)
}
