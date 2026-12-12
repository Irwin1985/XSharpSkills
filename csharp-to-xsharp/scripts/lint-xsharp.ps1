[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$Path,

    [string]$Dialect = '',

    [Nullable[bool]]$AllowDot = $null,

    [ValidateSet('Text', 'Json')]
    [string]$Format = 'Text'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Path)) {
    throw "Path not found: $Path"
}

$resolved = (Resolve-Path -LiteralPath $Path).ProviderPath
$isFile = Test-Path -LiteralPath $resolved -PathType Leaf
$baseDir = if ($isFile) { [System.IO.Path]::GetDirectoryName($resolved) } else { $resolved }

function Get-RelativePathSafe {
    param([string]$Base, [string]$Target)
    $b = $Base.TrimEnd('\', '/') + '\'
    if ($Target.StartsWith($b, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $Target.Substring($b.Length)
    }
    return [System.IO.Path]::GetFileName($Target)
}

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

# Auto-detect Dialect and AllowDot from nearest .xsproj if omitted
$effDialect = $Dialect
$effAllowDot = $AllowDot
if ([string]::IsNullOrWhiteSpace($effDialect) -or $null -eq $effAllowDot) {
    $searchDir = $baseDir
    for ($depth = 0; $depth -lt 4 -and -not [string]::IsNullOrWhiteSpace($searchDir); $depth++) {
        $proj = Get-ChildItem -LiteralPath $searchDir -Filter '*.xsproj' -File -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -ne $proj) {
            $rawProj = (Read-LinesShared -FilePath $proj.FullName) -join "`n"
            if ([string]::IsNullOrWhiteSpace($effDialect) -and $rawProj -match '(?i)<Dialect>\s*([A-Za-z]+)\s*</Dialect>') {
                $effDialect = $Matches[1]
            }
            if ($null -eq $effAllowDot -and $rawProj -match '(?i)<AllowDot>\s*(true|false)\s*</AllowDot>') {
                $effAllowDot = ($Matches[1].ToLowerInvariant() -eq 'true')
            }
            break
        }
        $parent = [System.IO.Path]::GetDirectoryName($searchDir)
        if ($parent -eq $searchDir) { break }
        $searchDir = $parent
    }
}
if ([string]::IsNullOrWhiteSpace($effDialect)) { $effDialect = 'Core' }
if ($null -eq $effAllowDot) { $effAllowDot = ($effDialect -eq 'Core') }

$prgFiles = New-Object System.Collections.Generic.List[System.IO.FileInfo]
if ($isFile) {
    [void]$prgFiles.Add((Get-Item -LiteralPath $resolved))
} else {
    foreach ($f in (Get-ChildItem -LiteralPath $resolved -Recurse -Filter '*.prg' -File -ErrorAction SilentlyContinue)) {
        if ($f.FullName -match '(?i)(\\|/)(bin|obj|\.git|packages|node_modules|\.vs|\.ShadowDesigner)(\\|/)') { continue }
        [void]$prgFiles.Add($f)
    }
}

$issues = New-Object System.Collections.Generic.List[object]

function Add-Issue {
    param(
        [string]$File,
        [int]$Line,
        [string]$Severity,
        [string]$RuleId,
        [string]$Message,
        [string]$Snippet
    )
    $snip = if ($Snippet.Length -gt 100) { $Snippet.Substring(0, 100) + '...' } else { $Snippet }
    [void]$issues.Add([pscustomobject]@{
        File     = $File
        Line     = $Line
        Severity = $Severity
        Rule     = $RuleId
        Message  = $Message
        Snippet  = $snip
    })
}

$shadowTypes = @('Host', 'File', 'Path', 'Directory', 'Environment', 'Console', 'Task', 'Encoding')

foreach ($f in $prgFiles) {
    $rel = Get-RelativePathSafe -Base $baseDir -Target $f.FullName
    $lines = Read-LinesShared -FilePath $f.FullName

    $switchDepth = 0
    $inRoutine = $false
    $routineStart = 0
    $routineLines = New-Object System.Collections.Generic.List[string]
    $inBlockComment = $false
    $inTextBlock = $false

    for ($i = 0; $i -lt $lines.Length; $i++) {
        $ln = $lines[$i]
        $lineNo = $i + 1
        $trimmed = $ln.Trim()

        if ($inBlockComment) {
            if ($trimmed -match '\*/') { $inBlockComment = $false }
            continue
        }
        if ($trimmed.StartsWith('/*')) {
            if ($trimmed -notmatch '\*/') { $inBlockComment = $true }
            continue
        }
        if ($inTextBlock) {
            if ($trimmed -match '(?i)^ENDTEXT\b') { $inTextBlock = $false }
            continue
        }
        if ($trimmed -match '(?i)^TEXT\s+TO\b') {
            $inTextBlock = $true
            continue
        }
        if ($trimmed -eq '' -or $trimmed.StartsWith('//')) {
            continue
        }

        # Strip trailing // comment for structural checks (naive outside quotes)
        $codeOnly = $trimmed -replace '\s+//.*$', ''

        # 1. Standalone [Attribute] line missing trailing ;
        if ($codeOnly -match '^\[[^\]]+\]$') {
            if ($codeOnly -notmatch '(?i)^\[(assembly|module)\s*:') {
                Add-Issue $rel $lineNo 'Error' 'ATTR_MISSING_SEMI' 'Standalone attribute line must end with `;` (line continuation) or X# fails with XS9002.' $trimmed
            }
        }

        # 2. Integer range literal without spaces around `..` (arr[1..4], arr[..2], arr[2..])
        if ($codeOnly -match '\[\s*(\d+\.\.\d*|\.\.\d+)\s*\]') {
            Add-Issue $rel $lineNo 'Error' 'RANGE_NO_SPACE' 'Put spaces around `..` adjacent to integer literals (e.g., `arr[1 .. 4]`, `arr[.. 2]`) to avoid XS9002.' $trimmed
        }

        # 3. Plain "..." string containing \n / \r / \t escapes (not e"..." / ie"..." / ei"...")
        $strMatches = [regex]::Matches($codeOnly, '(?<![A-Za-z0-9_])"([^"]*)"')
        foreach ($sm in $strMatches) {
            $inner = $sm.Groups[1].Value
            if ($inner -match '\\[nrt]') {
                # Ignore Windows paths like "C:\temp\new" (starts with drive letter or leading backslash)
                if ($inner -notmatch '^[A-Za-z]:\\|\\\\') {
                    Add-Issue $rel $lineNo 'Warning' 'PLAIN_STRING_ESCAPE' 'Plain `"..."` strings do not interpret `\n`/`\r`/`\t`; prefix with `e"..."` or `ie"..."`.' $trimmed
                    break
                }
            }
        }

        # 4 & 5. Interpolated string single-colon member access (under AllowDot=true) & ignored alignment
        $interpMatches = [regex]::Matches($codeOnly, '(?i)(?<![A-Za-z0-9_])(i|ie|ei)"([^"]*)"')
        foreach ($im in $interpMatches) {
            $inner = $im.Groups[2].Value
            if ($effAllowDot -and ($inner -match '\{[A-Za-z_][A-Za-z0-9_]*:[A-Za-z_][A-Za-z0-9_]*\}')) {
                Add-Issue $rel $lineNo 'Error' 'INTERP_SINGLE_COLON' 'Single `:` inside `i"..."` under AllowDot=true is parsed as a format specifier (silently prints ToString()); use `{obj.Prop}` or extract a local.' $trimmed
            }
            if ($inner -match '\{[^\{\}:]+,\s*-?\d+(::[^\}]+)?\}') {
                Add-Issue $rel $lineNo 'Warning' 'INTERP_ALIGNMENT' 'Interpolated alignment `,width` (e.g. `i"{n,5}"`) is silently ignored in X# 3.1; use `String.Format` or `:PadLeft()`.' $trimmed
            }
        }

        # 6. SWITCH tracking + EXIT inside SWITCH
        if ($codeOnly -match '(?i)^SWITCH\b') { $switchDepth++ }
        elseif ($codeOnly -match '(?i)^END\s*SWITCH\b') { if ($switchDepth -gt 0) { $switchDepth-- } }
        elseif ($switchDepth -gt 0 -and ($codeOnly -match '(?i)^EXIT\b')) {
            Add-Issue $rel $lineNo 'Error' 'SWITCH_EXIT' 'X# SWITCH auto-breaks every non-empty CASE; `EXIT` inside SWITCH is a compile error.' $trimmed
        }

        # 7. #elif / #elseif
        if ($codeOnly -match '(?i)^#(elif|elseif)\b') {
            Add-Issue $rel $lineNo 'Error' 'PREPROC_ELIF' 'X# has no `#elif` (silently skipped in false `#if` branch; XS9002 in true branch). Nest `#if` inside `#else`.' $trimmed
        }

        # 8. DOWNTO with negative STEP
        if ($codeOnly -match '(?i)\bFOR\b.*\bDOWNTO\b.*\bSTEP\s*-\s*\d+') {
            Add-Issue $rel $lineNo 'Error' 'DOWNTO_NEG_STEP' '`DOWNTO` subtracts `STEP`; using a negative `STEP` increments infinitely. Use a positive `STEP` with `DOWNTO`.' $trimmed
        }

        # 9. LOCAL FUNCTION with => expression body
        if ($codeOnly -match '(?i)^\s*LOCAL\s+(FUNCTION|PROCEDURE)\b.*=>') {
            Add-Issue $rel $lineNo 'Error' 'LOCAL_FUNC_ARROW' '`LOCAL FUNCTION` does not support `=>` expression bodies (XS8057); use a block body ending with `END FUNCTION`.' $trimmed
        }

        # 10. TYPEOF(Foo<>) without space
        if ($codeOnly -match '(?i)\bTYPEOF\s*\(\s*[A-Za-z_][A-Za-z0-9_.]*<>\s*\)') {
            Add-Issue $rel $lineNo 'Error' 'TYPEOF_OPEN_GENERIC' '`<>` lexes as `!=` inside `TYPEOF(List<>)` (XS9002); insert a space: `TYPEOF(List< >)`.' $trimmed
        }

        # 11. Unsupported C# syntax forms & stray C# semicolons
        if ($codeOnly -match '(?i)\bINHERIT\s+[A-Za-z_][A-Za-z0-9_.]*\s*\(') {
            Add-Issue $rel $lineNo 'Error' 'INHERIT_BASE_ARGS' 'Primary-constructor `INHERIT Base(args)` is not supported in X# 3.1 (XS9002); declare an explicit `CONSTRUCTOR` calling `SUPER(args)`.' $trimmed
        }
        if ($codeOnly -match '(?i)\bWHERE\s+[A-Za-z_][A-Za-z0-9_]*\s+IS\s+.*\b(NOTNULL|UNMANAGED)\b|\bWHERE\s+[A-Za-z_][A-Za-z0-9_]*\s+IS\s+CLASS\?') {
            Add-Issue $rel $lineNo 'Error' 'UNSUPPORTED_CONSTRAINT' '`notnull`, `unmanaged`, and `class?` constraints are not in X# 3.1; use explicit interface implementation for BCL `where T : notnull` methods.' $trimmed
        }
        if ($codeOnly -match '(?i)\bnew\s+[A-Z][A-Za-z0-9_<>]*\s*\(') {
            Add-Issue $rel $lineNo 'Error' 'CSHARP_NEW_KEYWORD' 'X# does not use `new Type(...)` for construction; write `Type{...}`.' $trimmed
        }
        if ($codeOnly -match '(?i)\bswitch\s*\{') {
            Add-Issue $rel $lineNo 'Error' 'CSHARP_SWITCH_EXPR' 'C# `switch { ... }` expressions are not in X# 3.1; use a `SWITCH ... END SWITCH` statement.' $trimmed
        }
        if ($codeOnly -match '(?i)^\s*(RETURN|VAR|LOCAL|USING\s+VAR)\b.*;\s*$') {
            if ($codeOnly -notmatch ':\s*$' -and $codeOnly -notmatch '(\+|-|\*|/|=>|,|\()\s*;\s*$') {
                Add-Issue $rel $lineNo 'Warning' 'STRAY_TRAILING_SEMI' 'Trailing `;` in X# is line continuation (not a statement terminator) and will glue the next line onto this statement.' $trimmed
            }
        }
        if ($codeOnly -match '(?i)^\s*USING\s+VAR\s+[A-Za-z_][A-Za-z0-9_]*\s*=\s*[^=]') {
            Add-Issue $rel $lineNo 'Error' 'ASSIGN_SINGLE_EQ' 'Use `:=` for assignment in X# (`USING VAR x := ...`), not `=`.' $trimmed
        }

        # 12. Core unescaped xBase type / hard keyword local declarations
        if ($effDialect -eq 'Core' -and ($codeOnly -match '(?i)^\s*(LOCAL|VAR)\s+(date|array|float|usual|symbol|currency|binary|codeblock|psz|end|next)\b')) {
            Add-Issue $rel $lineNo 'Error' 'UNESCAPED_KEYWORD' "Identifier '$($Matches[2])' is a reserved token even in Core dialect (XS9007/XS9002); escape with `@@$($Matches[2])` or rename." $trimmed
        }

        # Routine tracking for static-type shadowing check (XS0841)
        if ($codeOnly -match '(?i)^\s*(PUBLIC\s+|PRIVATE\s+|PROTECT(ED)?\s+|INTERNAL\s+)?(STATIC\s+)?(VIRTUAL\s+|OVERRIDE\s+|NEW\s+)?(ASYNC\s+)?(FUNCTION|PROCEDURE|METHOD|CONSTRUCTOR)\b') {
            $inRoutine = $true
            $routineStart = $lineNo
            $routineLines.Clear()
            [void]$routineLines.Add($codeOnly)
        } elseif ($inRoutine) {
            [void]$routineLines.Add($codeOnly)
            if ($codeOnly -match '(?i)^\s*END\s+(FUNCTION|PROCEDURE|METHOD|CONSTRUCTOR)\b|^\s*(ENDFUNC|ENDPROC)\b') {
                $body = $routineLines -join "`n"
                foreach ($st in $shadowTypes) {
                    $localPat = "(?im)\b(LOCAL|VAR|USING\s+VAR)\s+$st\b"
                    $typePat = "(?m)\b$st\."
                    if (($body -match $localPat) -and ($body -match $typePat)) {
                        Add-Issue $rel $routineStart 'Error' 'CASE_SHADOW_STATIC' "Case-insensitive local named '$st' collides with static type '$st.' in the same routine (error XS0841); rename the local (e.g., app$st)." "Routine starting at line $routineStart"
                    }
                }
                $inRoutine = $false
                $routineLines.Clear()
            }
        }
    }
}

$summary = [pscustomobject]@{
    ScannedPath  = $resolved
    Dialect      = $effDialect
    AllowDot     = [bool]$effAllowDot
    FilesScanned = $prgFiles.Count
    IssueCount   = $issues.Count
    Issues       = $issues.ToArray()
}

if ($Format -eq 'Json') {
    $summary | ConvertTo-Json -Depth 5
    if ($issues.Count -gt 0) { exit 1 } else { exit 0 }
}

Write-Output ('=== XSHARP PORT LINTER ({0} | Dialect={1} | AllowDot={2} | Files={3} | Issues={4}) ===' -f $resolved, $effDialect, $effAllowDot, $prgFiles.Count, $issues.Count)
if ($issues.Count -eq 0) {
    Write-Output 'Clean: 0 C#-to-X# porting traps detected.'
    exit 0
}
foreach ($iss in $issues) {
    Write-Output ('[{0}] {1}:{2} ({3}) {4}' -f $iss.Severity.ToUpperInvariant(), $iss.File, $iss.Line, $iss.Rule, $iss.Message)
    Write-Output ('    > ' + $iss.Snippet)
}
exit 1
