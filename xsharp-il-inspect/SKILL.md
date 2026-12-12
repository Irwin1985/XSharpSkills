---
name: xsharp-il-inspect
description: Inspect compiled X# .NET assemblies (.dll/.exe) read-only without loading or locking them. Reports X# CompilerVersion/dialect metadata, synthesized Functions/$AppInit hooks, hot-path legacy bottlenecks (CLIPPER, late binding, USUAL, /vo3 VIRTUAL, NeedsAccessToLocals, VOSTRUCT), and C# interop API casing.
---

# Inspect compiled X# assemblies (ABI, metadata, and hotspots)

Use this skill when you need ground truth on what the X# compiler actually emitted into a `.dll` or `.exe`—whether diagnosing `RuntimeState.Dialect` under C# hosts/`dotnet test`, checking startup `$Init1`–`$Init3` hooks, auditing hot-path legacy overhead, or verifying the public API surface exposed to case-sensitive C# consumers.

## Safety and compatibility guarantees

- [scripts/inspect-xsharp-assembly.ps1](scripts/inspect-xsharp-assembly.ps1) reads the PE/CLI ECMA-335 metadata tables directly via a self-contained C# 5 binary reader opened **read-only (`FileShare.ReadWrite`)**.
- **Zero assembly loading, zero file locking, zero external dependencies**: inspects `net47`, `net472`, `netstandard2.0`, `net8.0`, and `net10.0` assemblies (`x86`, `x64`, `AnyCPU`) identically on both Windows PowerShell 5.1 and PowerShell 7+ without needing `ilspycmd`, `ildasm`, or referenced dependency DLLs.

## Workflow

1. Run [scripts/inspect-xsharp-assembly.ps1](scripts/inspect-xsharp-assembly.ps1) (resolved relative to this skill directory) against any compiled X# `.dll` or `.exe`.
2. Review the four audit sections:
   - **Identity & X# Metadata**: Architecture (`AnyCPU`/`x86`/`x64`), `TargetFrameworkAttribute`, `CompilerVersionAttribute` (verifies exact dialect & compiler version), `ClassLibraryAttribute` (`GlobalClassName`/`DefaultNameSpace`), `ImplicitNamespaceAttribute` (`/ins`), and `XSharp.*`/`VOSDK` assembly references.
   - **Compiler-Synthesized Symbols & Startup Hooks**: Detects `Functions`, `Functions$<File>$`, `<Module>.$AppInit` / `$Init1`–`$Init3` / `$Exit` (critical when a C# executable hosts an X# library, because C# hosts do not run `$AppInit`), `Xs$SymbolTable`, and `Xs$PSZLiteralsTable`.
   - **Hot-Path & Legacy Overhead Scan**: Counts `CLIPPER` methods (`ClipperCallingConventionAttribute`), `[AllowLateBinding]` types, `[NeedsAccessToLocals]` methods, `VOSTRUCT` types (with 32-bit `Size`/`LargestMemberSize`), `INSTANCE` fields (`IsInstanceAttribute`), `VIRTUAL` instance methods (detecting `/vo3+`), and external `MemberRef` calls to late-binding/memvar/macro helpers (`__InternalSend`, `Send`, `CSend`, `IVarGet`, `IVarPut`, `__MemVarGet`/`__MemVarPut`, `MCompile`, `MExec`, `ExecScript`, `CreateInstance`, `MemAlloc`).
   - **C# Interop Surface Check**: Lists public types (optionally filtered with `-TypeFilter`) and flags non-PascalCase public types or methods that can cause friction for case-sensitive C# callers.

## Common invocations

Inspect a compiled X# library or executable:

```powershell
& ".\scripts\inspect-xsharp-assembly.ps1" -Path .\bin\Release\net8.0\MyApp.dll
```

Filter public type details or emit machine-readable JSON:

```powershell
& ".\scripts\inspect-xsharp-assembly.ps1" -Path .\bin\Release\net8.0\MyLib.dll -TypeFilter Order
& ".\scripts\inspect-xsharp-assembly.ps1" -Path .\bin\Release\net8.0\MyLib.dll -Json
```

## Key parameters

| Parameter | Purpose |
|---|---|
| `-Path` | Path to a compiled `.dll` or `.exe` .NET assembly. |
| `-TypeFilter` | Optional substring filter to narrow the listed public types/methods. |
| `-MaxItems` | Cap on sample lists printed in text mode (default `25`). |
| `-Json` | Emits structured JSON output. |
