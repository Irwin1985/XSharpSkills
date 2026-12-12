---
name: xsharp-review
description: Review X# code changes, git diffs, and pull requests specifically for silent X# bugs that compile cleanly (AZ 0/1-based mixing, unrestored RuntimeState/workareas, ThreadLocal RDD across AWAIT, silent #elif and interpolated colon traps, macro injection, and PUBLIC-by-default leaks).
---

# Review X# diffs and code for silent bugs

Use this skill when reviewing X# pull requests, diffs, or recently modified `.prg`/`.xh`/`.xsproj` files. Unlike general style reviews, this workflow targets **X#-specific bugs that compile with zero errors** and fail silently or corrupt state at runtime.

## Workflow

1. **Run the automated diff scanner first**:
   Invoke [scripts/scan-xsharp-diff.ps1](scripts/scan-xsharp-diff.ps1) (resolved relative to this skill directory) against the working tree, a git base ref (`-BaseRef main`), or explicit files (`-Files ...`). The script is strictly read-only.
2. **Audit every finding plus context using the 4-tier X# review checklist**:
   - **Tier 1 — Silent Logic & Data Corruption**:
     - `#elif` / `#elseif` (silently skipped inside a false `#if` branch with zero diagnostics).
     - `i"{obj:Prop}"` under `AllowDot=true` (silently prints `obj.ToString()`) and `i"{n,5}"` (silently drops alignment).
     - `FOR ... DOWNTO ... STEP -<n>` (increments infinitely).
     - `AZ` 0-based vs 1-based mixing (`arr[0]` alongside 1-based `ADel`/`AIns`/`AScan`/`SubStr`/`At`).
     - Non-Core single `=` string comparisons where `SetExact()` is `FALSE` (prefix matching instead of exact `==`).
   - **Tier 2 — Concurrency, `RuntimeState`, and Lifetime**:
     - Temporary mutations to `SetExact()`, `SetDateFormat()`, `SetDeleted()`, `SetCollation()`, `ErrorBlock()`, `Select()`/`DbSelectArea()`, or `CoreDb.Notify +=` without `TRY ... FINALLY` restoration.
     - Open DBF workareas or `RuntimeState` mutations spanning an `AWAIT` point (`RuntimeState` and `Workareas` are `ThreadLocal`; continuations can hop threads).
     - `Axit()` / `DESTRUCTOR()` touching UI controls or relying on deterministic cleanup instead of `IDisposable`.
     - Missing `Encoding.RegisterProvider(CodePagesEncodingProvider.Instance)` before ANSI/OEM DBF access on `.NET 8+`.
   - **Tier 3 — Native Interop & Security**:
     - Untrusted input passed into `MCompile()`, `MExec()`, `ExecScript()`, or `XSharpScript` (in-process arbitrary code execution).
     - `FOpen()` / `FCreate()` handles passed into Win32 `_DLL` / `[DllImport]` APIs (X# returns managed `FileStream` keys, not Win32 OS handles).
     - Unrooted Win32 callback delegates (`@MyFunc()`) or `VOSTRUCT` 32-bit `LONGINT` vs 64-bit `PTR` mismatches on `AnyCPU`/`x64`.
   - **Tier 4 — Performance & Public API Hygiene**:
     - Omitted access modifiers accidentally exposing `PUBLIC` fields/methods (X# defaults to `PUBLIC`, not `private`/`internal`).
     - Per-call `JsonSerializerOptions{}` or uncompiled `Regex{}` inside loops, `GC.Collect()`/`CollectForced()`, or hot-path `/lb`/`CLIPPER`/`USUAL` regressions.
     - `INIT1`–`INIT3` side effects in X# libraries consumed by C# hosts (C# executables do not synthesize `<Module>.$AppInit()`).
3. **Report prioritized review comments** with file, line, severity, root cause, and concrete X# fix.

## Common invocations

Scan current uncommitted git changes in a repository:

```powershell
& ".\scripts\scan-xsharp-diff.ps1" -RepoPath .
```

Scan changes relative to `main` (or scan explicit files without git):

```powershell
& ".\scripts\scan-xsharp-diff.ps1" -RepoPath . -BaseRef main
& ".\scripts\scan-xsharp-diff.ps1" -Files .\Orders.prg, .\Data\Store.prg -Format Json
```

## Key parameters

| Parameter | Purpose |
|---|---|
| `-RepoPath` | Git repository root (default `.`); inspects staged + unstaged diff when `-BaseRef` is omitted. |
| `-BaseRef` | Optional git base ref/commit (e.g., `main`, `HEAD~1`) to scan `git diff <BaseRef>...HEAD`. |
| `-Files` | Scan explicit `.prg`/`.xh`/`.xsproj` files directly (no git required). |
| `-Format` | `Markdown` (default) or `Json`. |
