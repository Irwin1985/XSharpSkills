[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$Path,

    [ValidateRange(1, 50)]
    [int]$MaxExamples = 5,

    [ValidateSet('Markdown', 'Json')]
    [string]$Format = 'Markdown'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Path)) {
    throw "Audit path not found: $Path"
}

$resolvedRoot = (Resolve-Path -LiteralPath $Path).ProviderPath
$isSingleFile = Test-Path -LiteralPath $resolvedRoot -PathType Leaf
$baseDir = if ($isSingleFile) { [System.IO.Path]::GetDirectoryName($resolvedRoot) } else { $resolvedRoot }

function Get-RelativePathSafe {
    param([string]$Base, [string]$Target)
    $b = $Base.TrimEnd('\', '/') + '\'
    if ($Target.StartsWith($b, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $Target.Substring($b.Length)
    }
    return $Target
}

function Test-ExcludedPath {
    param([string]$FullPath)
    return ($FullPath -match '(?i)(\\|/)(bin|obj|\.git|packages|node_modules|\.vs|TestResults|\.ShadowDesigner)(\\|/)')
}

function Test-HasUtf8Bom {
    param([string]$FilePath)
    $fs = [System.IO.File]::Open($FilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try {
        if ($fs.Length -lt 3) { return $false }
        $buf = New-Object byte[] 3
        [void]$fs.Read($buf, 0, 3)
        return ($buf[0] -eq 0xEF -and $buf[1] -eq 0xBB -and $buf[2] -eq 0xBF)
    } finally {
        $fs.Dispose()
    }
}

function Test-ValidUtf8 {
    param([string]$FilePath)
    $bytes = $null
    $fs = [System.IO.File]::Open($FilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try {
        $bytes = New-Object byte[] $fs.Length
        $read = 0
        while ($read -lt $bytes.Length) {
            $n = $fs.Read($bytes, $read, $bytes.Length - $read)
            if ($n -le 0) { break }
            $read += $n
        }
    } finally {
        $fs.Dispose()
    }
    $strictUtf8 = New-Object System.Text.UTF8Encoding($false, $true)
    try {
        [void]$strictUtf8.GetString($bytes)
        return $true
    } catch {
        return $false
    }
}

function Read-LinesShared {
    param([string]$FilePath)
    $lines = New-Object System.Collections.Generic.List[string]
    $fs = [System.IO.File]::Open($FilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try {
        $sr = New-Object System.IO.StreamReader($fs, $true)
        try {
            while (-not $sr.EndOfStream) {
                [void]$lines.Add($sr.ReadLine())
            }
        } finally {
            $sr.Dispose()
        }
    } finally {
        $fs.Dispose()
    }
    return ,$lines.ToArray()
}

$findings = @{}
$ruleOrder = New-Object System.Collections.Generic.List[string]

function Register-Rule {
    param(
        [string]$Id,
        [string]$Stage,
        [string]$Severity,
        [string]$Title,
        [string]$Guidance
    )
    [void]$ruleOrder.Add($Id)
    $findings[$Id] = [pscustomobject]@{
        Id       = $Id
        Stage    = $Stage
        Severity = $Severity
        Title    = $Title
        Guidance = $Guidance
        Count    = 0
        Examples = (New-Object System.Collections.Generic.List[string])
    }
}

function Add-Hit {
    param(
        [string]$RuleId,
        [string]$Location,
        [string]$Detail
    )
    $r = $findings[$RuleId]
    $r.Count++
    if ($r.Examples.Count -lt $MaxExamples) {
        $snippet = if ($Detail.Length -gt 110) { $Detail.Substring(0, 110) + '...' } else { $Detail }
        [void]$r.Examples.Add("${Location}: $snippet")
    }
}

# Stage 1 rules (.xsproj, TFM, packaging, resources)
Register-Rule 'NON_SDK_XSPROJ'   'Stage 1' 'High'   'Legacy non-SDK .xsproj project files'              'Convert ToolsVersion="4.0" projects to <Project Sdk="Microsoft.NET.Sdk"> while preserving Dialect/switches first.'
Register-Rule 'HINTPATH_OR_BYOR' 'Stage 1' 'High'   'Local DLL HintPath or legacy BYOR/Vulcan refs'     'Replace local HintPath/GAC/BYOR DLLs with X# 3 NuGet packages (BYOR was removed in X# 3.0).'
Register-Rule 'VOSDK_NET47_ONLY' 'Stage 1' 'High'   'Untyped XSharp.VOSDK GUI/Report dependency'        'VOGUIClasses/VOReportClasses target net47 only; isolate UI on net472 or multi-target shared logic.'
Register-Rule 'ASSEMBLYINFO_DUP' 'Stage 1' 'Medium' 'SDK project with legacy AssemblyInfo.prg'          'Add <GenerateAssemblyInfo>false</GenerateAssemblyInfo> or remove duplicate attributes to avoid XS0579.'
Register-Rule 'RC_UTF8_BOM'      'Stage 1' 'Medium' 'Native .rc resource files with UTF-8 BOM'          'Strip UTF-8 BOM from .rc files to avoid NativeResourceCompiler warnings/errors.'
Register-Rule 'HEADER_NON_UTF8'  'Stage 1' 'Medium' 'Non-UTF-8 .xh/.vh header files'                    'Re-save as UTF-8 or configure <CodePage> (non-UTF-8 headers can trigger spurious include failures).'

# Stage 2 rules (compiler switch hardening & silent preprocessor hazards)
Register-Rule 'AZ_ONE_BASED'     'Stage 2' 'Medium' 'Projects with 1-based arrays (AZ=false)'           'Audit arr[1], ALen(), and FOR 1..Length before flipping AZ=true (xBase funcs stay 1-based).'
Register-Rule 'LEGACY_FLAGS'     'Stage 2' 'Medium' 'Hot-path legacy switches (LB/VO15/VO14/VO3/FOX2)'  'Keep during baseline porting; disable incrementally in hot/modern libraries for performance.'
Register-Rule 'PREPROC_ELIF'     'Stage 2' 'High'   'Unsupported #elif / #elseif directives'            'X# has no #elif (silently skipped in false #if branch, XS9002 in true branch); nest #if in #else.'

# Stage 3 rules (runtime, VO/VFP semantics, interop, concurrency)
Register-Rule 'CLIPPER_ROUTINES' 'Stage 3' 'Medium' 'CLIPPER calling convention routines'               'Audit PCount()/_ARGS()/omitted params before converting to typed STRICT signatures.'
Register-Rule 'VOSTRUCT_LAYOUT'  'Stage 3' 'High'   'VOSTRUCT / UNION native struct definitions'        'Audit 32-bit LONGINT vs 64-bit PTR field sizes or pin <PlatformTarget>x86</PlatformTarget>.'
Register-Rule 'FOPEN_PINVOKE'    'Stage 3' 'High'   'FOpen/FCreate in files with _DLL / DllImport'      'X# FOpen() returns managed FileStream table keys, NOT Win32 OS handles; never pass to Win32 APIs.'
Register-Rule 'AXIT_FINALIZER'   'Stage 3' 'Medium' 'Axit() / DESTRUCTOR() cleanup methods'             'Runs non-deterministically on GC finalizer thread; migrate handles/UI cleanup to IDisposable.'
Register-Rule 'MEMALLOC_MANUAL'  'Stage 3' 'Medium' 'MemAlloc unmanaged allocations'                    'Closing a memory group does NOT auto-free blocks in X#; ensure explicit MemFree() or MemTrace.'
Register-Rule 'VFP_BRACKET_MACRO' 'Stage 3' 'High'  'Bracketed [...] string matching a #define symbol'  'X# does NOT expand #define inside [...] strings (unlike VFP9); replace with "..." + constants.'
Register-Rule 'RDD_UNINDEXED'    'Stage 3' 'Medium' 'SET FILTER / LOCATE scans (no Rushmore yet)'       'XSharp.RDD has no Rushmore yet; replace large-table scans with index orders, SEEK, or DbSetScope.'
Register-Rule 'VFP_UNIMPL_STUB'  'Stage 3' 'Medium' 'Unimplemented XSharp.VFP Custom methods'           'Custom:NewObject()/RemoveObject() return NULL/FALSE in X# 3.1; use CREATEOBJECT()/AddObject().'
Register-Rule 'ASYNC_STATE_TRAP' 'Stage 3' 'High'   'RDD workareas or MEMVAR/Set* in ASYNC routines'    'RuntimeState and Workareas are ThreadLocal; never hold open workareas or SET mutations across AWAIT.'

# Collect files
$allFiles = New-Object System.Collections.Generic.List[System.IO.FileInfo]
$extensions = @('.xsproj', '.prg', '.xh', '.vh', '.rc')
if ($isSingleFile) {
    [void]$allFiles.Add((Get-Item -LiteralPath $resolvedRoot))
} else {
    foreach ($f in (Get-ChildItem -LiteralPath $resolvedRoot -Recurse -File -ErrorAction SilentlyContinue)) {
        if (Test-ExcludedPath -FullPath $f.FullName) { continue }
        if ($extensions -contains $f.Extension.ToLowerInvariant()) {
            [void]$allFiles.Add($f)
        }
    }
}

$xsprojFiles = New-Object System.Collections.Generic.List[System.IO.FileInfo]
$prgFiles = New-Object System.Collections.Generic.List[System.IO.FileInfo]
$headerFiles = New-Object System.Collections.Generic.List[System.IO.FileInfo]
$rcFiles = New-Object System.Collections.Generic.List[System.IO.FileInfo]

foreach ($f in $allFiles) {
    switch ($f.Extension.ToLowerInvariant()) {
        '.xsproj' { [void]$xsprojFiles.Add($f) }
        '.prg'    { [void]$prgFiles.Add($f) }
        '.xh'     { [void]$headerFiles.Add($f) }
        '.vh'     { [void]$headerFiles.Add($f) }
        '.rc'     { [void]$rcFiles.Add($f) }
    }
}

# 1. Inspect .xsproj files
foreach ($pf in $xsprojFiles) {
    $rel = Get-RelativePathSafe -Base $baseDir -Target $pf.FullName
    $lines = Read-LinesShared -FilePath $pf.FullName
    $raw = $lines -join "`n"
    $isSdk = ($raw -match '<Project\s+[^>]*Sdk\s*=')

    if (-not $isSdk) {
        Add-Hit 'NON_SDK_XSPROJ' $rel 'Non-SDK .xsproj (missing Sdk="..." attribute)'
    } else {
        $projDir = $pf.DirectoryName
        $asmInfo = Join-Path $projDir 'Properties\AssemblyInfo.prg'
        if ((Test-Path -LiteralPath $asmInfo -PathType Leaf) -and ($raw -notmatch '(?i)<GenerateAssemblyInfo>\s*false\s*</GenerateAssemblyInfo>')) {
            Add-Hit 'ASSEMBLYINFO_DUP' $rel 'Properties\AssemblyInfo.prg exists without <GenerateAssemblyInfo>false</GenerateAssemblyInfo>'
        }
    }

    for ($i = 0; $i -lt $lines.Length; $i++) {
        $ln = $lines[$i]
        $loc = "${rel}:$($i + 1)"
        if ($ln -match '(?i)<HintPath>|VulcanRT|BYOR') {
            Add-Hit 'HINTPATH_OR_BYOR' $loc $ln.Trim()
        }
        if ($ln -match '(?i)(VOGUIClasses|VOReportClasses|Include\s*=\s*"XSharp\.VOSDK")') {
            Add-Hit 'VOSDK_NET47_ONLY' $loc $ln.Trim()
        }
        if ($ln -match '(?i)<AZ>\s*false\s*</AZ>') {
            Add-Hit 'AZ_ONE_BASED' $loc $ln.Trim()
        }
        if ($ln -match '(?i)<(LB|VO3|VO14|VO15|FOX2|MemVar|Undeclared)>\s*true\s*</\1>') {
            Add-Hit 'LEGACY_FLAGS' $loc $ln.Trim()
        }
    }
}

# 2. Inspect .rc files for UTF-8 BOM
foreach ($rf in $rcFiles) {
    if (Test-HasUtf8Bom -FilePath $rf.FullName) {
        $rel = Get-RelativePathSafe -Base $baseDir -Target $rf.FullName
        Add-Hit 'RC_UTF8_BOM' $rel 'Contains UTF-8 BOM (EF BB BF)'
    }
}

# 3. Inspect .xh / .vh headers for non-UTF-8 + #elif + collect #define symbols
$definedSymbols = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)

foreach ($hf in $headerFiles) {
    $rel = Get-RelativePathSafe -Base $baseDir -Target $hf.FullName
    if (-not (Test-ValidUtf8 -FilePath $hf.FullName)) {
        Add-Hit 'HEADER_NON_UTF8' $rel 'Non-UTF-8 byte sequence detected'
    }
    $lines = Read-LinesShared -FilePath $hf.FullName
    for ($i = 0; $i -lt $lines.Length; $i++) {
        $ln = $lines[$i]
        if ($ln -match '^\s*#define\s+([A-Za-z_][A-Za-z0-9_]*)') {
            [void]$definedSymbols.Add($Matches[1])
        }
        if ($ln -match '^\s*#(elif|elseif)\b') {
            Add-Hit 'PREPROC_ELIF' "${rel}:$($i + 1)" $ln.Trim()
        }
    }
}

# 4. Inspect .prg files
foreach ($cf in $prgFiles) {
    $rel = Get-RelativePathSafe -Base $baseDir -Target $cf.FullName
    $lines = Read-LinesShared -FilePath $cf.FullName
    $rawText = $lines -join "`n"
    $hasNativeDecl = ($rawText -match '(?i)\b(_DLL|DllImport|DECLARE\s+[A-Za-z_]+\s+IN)\b')

    $localDefines = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($sym in $definedSymbols) { [void]$localDefines.Add($sym) }

    $inAsync = $false
    for ($i = 0; $i -lt $lines.Length; $i++) {
        $ln = $lines[$i]
        $trimmed = $ln.Trim()
        if ($trimmed.StartsWith('//') -or $trimmed.StartsWith('*') -or $trimmed.StartsWith('&&')) {
            continue
        }
        $loc = "${rel}:$($i + 1)"

        if ($ln -match '^\s*#define\s+([A-Za-z_][A-Za-z0-9_]*)') {
            [void]$localDefines.Add($Matches[1])
        }
        if ($ln -match '^\s*#(elif|elseif)\b') {
            Add-Hit 'PREPROC_ELIF' $loc $trimmed
        }
        if ($ln -match '(?i)\b(FUNCTION|PROCEDURE|METHOD|CONSTRUCTOR|ACCESS|ASSIGN)\b.*\bCLIPPER\b') {
            Add-Hit 'CLIPPER_ROUTINES' $loc $trimmed
        }
        if ($ln -match '(?i)^\s*(PUBLIC\s+|INTERNAL\s+|PRIVATE\s+)?(VOSTRUCT|UNION)\s+[A-Za-z_]') {
            Add-Hit 'VOSTRUCT_LAYOUT' $loc $trimmed
        }
        if ($hasNativeDecl -and ($ln -match '(?i)\b(FOpen|FCreate)\s*\(')) {
            Add-Hit 'FOPEN_PINVOKE' $loc $trimmed
        }
        if ($ln -match '(?i)^\s*(PUBLIC\s+|PROTECT(ED)?\s+|PRIVATE\s+)?(METHOD\s+Axit\b|DESTRUCTOR\b)') {
            Add-Hit 'AXIT_FINALIZER' $loc $trimmed
        }
        if ($ln -match '(?i)\bMemAlloc\s*\(') {
            Add-Hit 'MEMALLOC_MANUAL' $loc $trimmed
        }
        if ($ln -match '(?i)\b(SET\s+FILTER\s+TO|LOCATE\s+FOR)\b') {
            Add-Hit 'RDD_UNINDEXED' $loc $trimmed
        }
        if ($ln -match '(?i)(:|[\.]|\bTHIS\.|\bSELF:)(NewObject|RemoveObject)\s*\(') {
            Add-Hit 'VFP_UNIMPL_STUB' $loc $trimmed
        }

        # Check [...] bracket strings that match a known #define symbol (VFP macro-in-brackets trap)
        if ($localDefines.Count -gt 0 -and $ln -match '\[([A-Za-z_][A-Za-z0-9_]*)\]') {
            $bMatches = [regex]::Matches($ln, '\[([A-Za-z_][A-Za-z0-9_]*)\]')
            foreach ($bm in $bMatches) {
                $candSym = $bm.Groups[1].Value
                if ($localDefines.Contains($candSym)) {
                    # Ignore standalone attribute lines `[Attr];`
                    if ($trimmed -notmatch '^\s*\[' + [regex]::Escape($candSym) + '\]\s*;?\s*$') {
                        Add-Hit 'VFP_BRACKET_MACRO' $loc $trimmed
                    }
                }
            }
        }

        # Track ASYNC routine boundaries for ThreadLocal RuntimeState/Workarea trap
        if ($ln -match '(?i)\bASYNC\s+(STATIC\s+)?(VIRTUAL\s+|OVERRIDE\s+)?(FUNCTION|METHOD|PROCEDURE)\b') {
            $inAsync = $true
        } elseif ($inAsync -and ($ln -match '(?i)^\s*END\s+(FUNCTION|METHOD|PROCEDURE)\b|^\s*(ENDFUNC|ENDPROC)\b')) {
            $inAsync = $false
        } elseif ($inAsync) {
            if ($ln -match '(?i)\b(DbUseArea|DbSelectArea|DbSeek|DbSkip|FieldGet|FieldPut|USE\s+\w|MEMVAR\b|SetExact|SetDateFormat|SetDeleted)\b') {
                Add-Hit 'ASYNC_STATE_TRAP' $loc $trimmed
            }
        }
    }
}

$orderedResults = New-Object System.Collections.Generic.List[object]
$totalHits = 0
foreach ($id in $ruleOrder) {
    $r = $findings[$id]
    $totalHits += $r.Count
    [void]$orderedResults.Add([pscustomobject]@{
        Id       = $r.Id
        Stage    = $r.Stage
        Severity = $r.Severity
        Title    = $r.Title
        Count    = $r.Count
        Guidance = $r.Guidance
        Examples = $r.Examples.ToArray()
    })
}

$report = [pscustomobject]@{
    AuditedPath  = $resolvedRoot
    FileCounts   = [pscustomobject]@{
        Projects = $xsprojFiles.Count
        Sources  = $prgFiles.Count
        Headers  = $headerFiles.Count
        NativeRc = $rcFiles.Count
    }
    TotalFindings = $totalHits
    Rules         = $orderedResults.ToArray()
}

if ($Format -eq 'Json') {
    $report | ConvertTo-Json -Depth 6
    exit 0
}

Write-Output '# X# Migration Readiness Audit'
Write-Output ''
Write-Output ('- **Audited Path**: `{0}`' -f $resolvedRoot)
Write-Output ('- **Files Scanned**: {0} `.xsproj`, {1} `.prg`, {2} `.xh`/`.vh`, {3} `.rc`' -f $xsprojFiles.Count, $prgFiles.Count, $headerFiles.Count, $rcFiles.Count)
Write-Output ('- **Total Risk Hits**: {0}' -f $totalHits)
Write-Output ''
Write-Output '## Summary Scorecard'
Write-Output ''
Write-Output '| Stage | Severity | Rule | Hits | Summary |'
Write-Output '|---|---|---|---|---|'
foreach ($r in $orderedResults) {
    if ($r.Count -gt 0) {
        Write-Output ('| {0} | {1} | `{2}` | {3} | {4} |' -f $r.Stage, $r.Severity, $r.Id, $r.Count, $r.Title)
    }
}
if ($totalHits -eq 0) {
    Write-Output '| - | - | *(none)* | 0 | No migration risk indicators detected. |'
}

$activeRules = $orderedResults | Where-Object { $_.Count -gt 0 }
if ($activeRules) {
    Write-Output ''
    Write-Output '## Detailed Findings'
    foreach ($r in $activeRules) {
        Write-Output ''
        Write-Output ('### [{0} / {1}] `{2}` - {3} ({4} hit(s))' -f $r.Stage, $r.Severity, $r.Id, $r.Title, $r.Count)
        Write-Output ('- **Guidance**: {0}' -f $r.Guidance)
        foreach ($ex in $r.Examples) {
            Write-Output ('  - `{0}`' -f $ex)
        }
    }
}
