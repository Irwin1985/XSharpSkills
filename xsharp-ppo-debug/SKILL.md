---
name: xsharp-ppo-debug
description: Diagnose X# preprocessor macros, #command/#translate UDC expansions, header include chains (XSharpDefs.xh/CustomDefs.xh), and effective xsc compiler switches by inspecting .ppo and .rsp outputs cleanly.
---

# Debug X# preprocessor expansions and `.rsp` compiler switches

Use this skill when an X# command (`USE`, `SELECT`, `CREATE CURSOR`, `TEXT TO`, custom `#command`/`#translate`) fails to parse, binds to an unexpected runtime helper (`XS9073` / `EG_NOVAR`), or behaves differently from what `.xsproj` appears to configure.

## Safety guarantees

- When given `-ProjectPath`, [scripts/inspect-ppo.ps1](scripts/inspect-ppo.ps1) redirects `BaseIntermediateOutputPath` and `OutputPath` into a unique `%TEMP%` directory (`dotnet build -p:PPO=true ...`) so it **never modifies or dirties the project's `obj/` or `bin/` folders**, and cleans up `%TEMP%` in `finally`.
- When given existing `-PpoPath` / `-RspPath` files, it opens them strictly read-only (`FileShare.ReadWrite`).
- Zero third-party dependencies; runs on Windows PowerShell 5.1 and PowerShell 7+.

## Workflow

1. Run [scripts/inspect-ppo.ps1](scripts/inspect-ppo.ps1) (resolved relative to this skill directory) against either:
   - An `.xsproj` (`-ProjectPath .\MyApp.xsproj -SourceFile Orders.prg -StartLine 40 -EndLine 70`), OR
   - Already-generated `.ppo` / `.rsp` files (`-PpoPath obj\Debug\net8.0\Orders.ppo -RspPath obj\Debug\net8.0\MyApp.rsp`).
2. Inspect the **Effective `.rsp` Switches** section first:
   - Verify actual `/dialect`, `/az`, `/allowdot`, `/fox1`–`/fox3`, `/vo1`–`/vo17`, `/lb`, `/memvar`, `/d:...` defines, `/i:...` include paths, and `/nostddefs` / `/stddefs`.
3. Inspect the **Aligned `.ppo` Expansion** section:
   - The script strips empty standard-header boilerplate and groups expanded output under `#line <N> "<file>"` markers so you can compare the exact tokens seen by the X# parser against your original `.prg` lines.
   - Remember `XSharpDefs.xh` includes headers in LIFO override order: `TEXT TO` → runtime UDCs → `dbcmd.xh` → `memvar.xh` → dialect `*Cmd.xh` (`FoxProCmd.xh`/`XbasePPCmd.xh`/`HarbourCmd.xh`) → `set.xh` → `CustomDefs.xh`.
4. Check the **Automatic Preprocessor Warnings** section for `#elif` traps, `WRN_ObsoleteInclude`, or unexpanded `[MACRO]` hints.

## Common invocations

Build an `.xsproj` into `%TEMP%` with `PPO=true` and inspect lines 20–55 of `Orders.prg`:

```powershell
& ".\scripts\inspect-ppo.ps1" -ProjectPath .\MyApp.xsproj -SourceFile Orders.prg -StartLine 20 -EndLine 55
```

Inspect an existing `.ppo` and `.rsp` file directly (no rebuild):

```powershell
& ".\scripts\inspect-ppo.ps1" -PpoPath .\obj\Debug\net8.0\Orders.ppo -RspPath .\obj\Debug\net8.0\MyApp.rsp -StartLine 10 -EndLine 40
```

Emit machine-readable JSON:

```powershell
& ".\scripts\inspect-ppo.ps1" -ProjectPath .\MyApp.xsproj -SourceFile Program.prg -Json
```

## Key parameters

| Parameter | Purpose |
|---|---|
| `-ProjectPath` | Path to `.xsproj` (runs isolated `dotnet build -p:PPO=true` in `%TEMP%`). |
| `-PpoPath` / `-RspPath` | Direct paths to existing `.ppo` and/or `.rsp` files (read-only, no build). |
| `-SourceFile` | Optional `.prg` filename or stem to select when a project has multiple `.ppo` files. |
| `-StartLine` / `-EndLine` | Optional original `.prg` line range to filter `#line`-aligned `.ppo` output. |
| `-Configuration` / `-TargetFramework` | Build configuration (`Debug` default) and optional TFM for multi-targeted projects. |
| `-TimeoutSeconds` | Bounded build timeout in seconds (default `90`). |
| `-Json` | Emits structured JSON with categorized RSP switches, aligned PPO blocks, and hints. |
