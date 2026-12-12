---
name: xsharp-migrate-audit
description: Perform a read-only static migration readiness and risk audit of legacy Visual Objects (VO), Visual FoxPro (VFP), or non-SDK X# solutions before modernizing to SDK-style .NET 8+ X# 3.x.
---

# Audit legacy X# / VO / VFP solutions for migration risks

Use this skill **before** modifying a legacy Visual Objects (`VOXporter`), Visual FoxPro (`VFPXporter`), Vulcan, or pre-SDK `.xsproj` codebase. It scans `.xsproj`, `.prg`, `.xh`, `.vh`, and `.rc` files read-only and produces a prioritized Stage 1 / Stage 2 / Stage 3 scorecard with exact file counts and sample locations.

## Safety guarantees

- [scripts/audit-xsharp-migration.ps1](scripts/audit-xsharp-migration.ps1) is **strictly read-only**—it never modifies source, project, or resource files and writes nothing into the audited repository.
- Runs on Windows PowerShell 5.1 and PowerShell 7+ with zero third-party dependencies.
- Automatically skips `bin/`, `obj/`, `.git/`, `packages/`, `node_modules/`, and `.vs/`.

## Workflow

1. Run [scripts/audit-xsharp-migration.ps1](scripts/audit-xsharp-migration.ps1) (resolved relative to this skill directory) against the solution or project directory.
2. Triage findings by modernization stage (matching `xsharp/references/modernizing-legacy-code.md`):
   - **Stage 1 (`.xsproj`, TFM & Packaging)**: Legacy non-SDK `.xsproj` (`ToolsVersion`), removed BYOR / local `HintPath` DLLs, `net47`-only `XSharp.VOSDK` (`VOGUIClasses`/`VOReportClasses`), `AssemblyInfo.prg` duplicate-attribute risk (`XS0579`), UTF-8 BOMs in `.rc` files, and non-UTF-8 `.xh`/`.vh` headers.
   - **Stage 2 (Compiler Switch Hardening)**: `AZ=false` (1-based array indexing), `VO1`–`VO17` / `LB` / `MemVar` / `FOX2` hot-path flags, `VOXporter` `<NoWarn>` suppressions, and silent `#elif` preprocessor traps.
   - **Stage 3 (Runtime, Interop & Concurrency Refactoring)**: `CLIPPER` signatures, `VOSTRUCT`/`UNION` 32→64-bit pointer audits (`LONGINT` vs `PTR`), `FOpen`/`FCreate` near `_DLL`/`DllImport`, `Axit()` finalizers, `MemAlloc` manual-free leaks, VFP `[...]` bracket strings referencing `#define` symbols, `SET FILTER`/`LOCATE` unindexed scans (no Rushmore yet), `Custom:NewObject`/`RemoveObject` unimplemented VFP stubs, and `GLOBAL`/`MEMVAR`/RDD workarea usage inside `ASYNC` routines.
3. Use the report to scope a safe incremental plan before flipping any `<Dialect>`, `<TargetFramework>`, `<AZ>`, or `<VO*>` property.

## Common invocations

Generate a Markdown readiness report for a repository or folder:

```powershell
& ".\scripts\audit-xsharp-migration.ps1" -Path C:\Path\To\LegacySolution
```

Emit machine-readable JSON with up to 10 sample locations per rule:

```powershell
& ".\scripts\audit-xsharp-migration.ps1" -Path C:\Path\To\LegacySolution -MaxExamples 10 -Format Json
```

## Key parameters

| Parameter | Purpose |
|---|---|
| `-Path` | Root directory (or single `.xsproj` / `.prg` file) to audit. |
| `-MaxExamples` | Maximum `file:line` sample hits retained per risk rule (default `5`). |
| `-Format` | `Markdown` (default) or `Json`. |
