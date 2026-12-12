---
name: xsharp-probe
description: Compile and run small disposable X# verification probes in a temporary directory without touching the workspace. Use to test X# compiler diagnostics, dialect switches, .NET vs .NET Framework behavior, preprocessor .ppo/.rsp output, or side-by-side differential comparisons with vfp-verify.
---

# Run disposable X# probes

Use this skill when you need to verify how the installed X# compiler and runtime actually compile or execute a small X# snippet—across dialects, compiler switches, or target frameworks—without polluting the user's repository.

## Prerequisites

- Requires the `dotnet` CLI and installed X# compiler/MSBuild targets on the local machine.
- For non-Core dialects (`VO`, `FoxPro`, `XPP`, `Harbour`, `XBaseNet`, `Vulcan`), requires access to the matching `XSharp.*` NuGet packages (either in the local NuGet cache or configured feeds).
- Never install X# tooling or alter global NuGet configuration automatically; report missing prerequisites clearly.

## Workflow

1. Reduce the question to a minimal self-contained X# snippet (with `FUNCTION Start() AS VOID` for `Exe` probes, or classes/functions for `-BuildOnly -OutputType Library`).
2. Invoke [scripts/run-xsharp-probe.ps1](scripts/run-xsharp-probe.ps1) (resolved relative to this skill directory). The helper stages an SDK-style `.xsproj` and `.prg` in a unique `%TEMP%` directory, runs `dotnet build` or `dotnet run` with a bounded `-TimeoutSeconds` watchdog (default `60`), extracts compiler diagnostics (`XSxxxx` / `MSBxxxx`), optionally prints `.ppo` or `.rsp` output, and deletes the temporary staging directory in `finally`.
3. For **VFP9 vs X# differential verification**, run the same dataset and queries through `vfp-verify` and `xsharp-probe` (`-Dialect FoxPro -AutoRuntime -Properties @{ FOX1='true'; FOX2='true'; FOX3='true'; AllowDot='true'; AllowOldStyleAssignments='true' }`), then compare rows, nulls, ordering, and error codes.
4. For **switch-sensitivity checks** (e.g., `AZ=true` vs `AZ=false`, `VO15=true` vs `VO15=false`, `net472` vs `net8.0`), run the same snippet twice varying only `-Properties` or `-TargetFramework`.

## Common invocations

Run a modern Core `.NET 8` snippet:

```powershell
$code = @"
USING System
FUNCTION Start() AS VOID
    VAR nums := <INT>{10, 20, 30, 40}
    Console.WriteLine(String.Join(",", nums[1 .. 3]))
END FUNCTION
"@
& ".\scripts\run-xsharp-probe.ps1" -Code $code -Properties @{ AZ = 'true'; AllowDot = 'true'; Nullable = 'enable' }
```

Run a FoxPro snippet with auto-detected local `XSharp.VFP` package and dump `.ppo` expansion:

```powershell
& ".\scripts\run-xsharp-probe.ps1" -SourcePath .\snippet.prg -Dialect FoxPro -AutoRuntime `
    -Properties @{ FOX1 = 'true'; FOX2 = 'true'; FOX3 = 'true'; AllowDot = 'true'; AllowOldStyleAssignments = 'true' } `
    -DumpPpo -DumpRsp
```

Build a library probe and inspect diagnostics only (`-BuildOnly -Json`):

```powershell
& ".\scripts\run-xsharp-probe.ps1" -Code $code -OutputType Library -BuildOnly -Configuration Release -Json
```

## Key parameters

| Parameter | Purpose |
|---|---|
| `-Code` / `-SourcePath` | Inline X# source string or path to an existing `.prg` file (read-only copy). |
| `-AdditionalFiles` | Extra `.prg` or `.xh` files to copy into the temporary probe project. |
| `-Dialect` | `Core` (default), `XBaseNet`, `VO`, `FoxPro`, `XPP`, `Harbour`, or `Vulcan`. |
| `-TargetFramework` | TFM such as `net8.0` (default), `net10.0`, `net8.0-windows`, or `net472`. |
| `-Configuration` | `Debug` (default) or `Release`. |
| `-OutputType` | `Exe` (default) or `Library`. |
| `-Properties` | Hashtable of `.xsproj` properties (`AZ`, `AllowDot`, `NamedArgs`, `ModernSyntax`, `Nullable`, `VO1`–`VO17`, `FOX1`–`FOX3`, `LB`, `TreatWarningsAsErrors`, etc.). |
| `-Packages` | Explicit NuGet references formatted as `'PackageId=Version'`. |
| `-AutoRuntime` / `-RuntimeVersion` | Auto-adds the matching `XSharp.*` dialect package (discovering the highest cached version in the local NuGet cache unless `-RuntimeVersion` is supplied). |
| `-BuildOnly` | Runs `dotnet build` without executing the output. |
| `-DumpPpo` / `-DumpRsp` | Enables `<PPO>true</PPO>` and prints expanded `.ppo` and/or compiler `.rsp` contents. |
| `-CopyArtifactsTo` | Optional existing directory where built `.dll`/`.exe`/`.ppo`/`.rsp` files are copied before `%TEMP%` cleanup (useful for chaining into `xsharp-il-inspect`). |
| `-TimeoutSeconds` | Hard upper bound on `dotnet` execution (default `60`, range `5`–`600`). |
| `-Json` | Emits machine-readable JSON with `ExitCode`, `TimedOut`, `Diagnostics`, `StdOut`, `StdErr`, `Ppo`, and `Rsp`. |

## Guardrails

- Never stage probe files inside a user's project or repository; keep all builds in `%TEMP%`.
- Remember that `-AutoRuntime` inspects the local NuGet cache (`$env:NUGET_PACKAGES` or `%USERPROFILE%\.nuget\packages`); if no cached version is found and `-RuntimeVersion` is omitted, the script fails clearly so you can pass `-RuntimeVersion` explicitly instead of guessing.
- On `.NET 8+` probes that open ANSI/OEM DBF files, include `System.Text.Encoding.RegisterProvider(System.Text.CodePagesEncodingProvider.Instance)` in the snippet.
