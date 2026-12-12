---
name: vfp-verify
description: Verify Visual FoxPro 9 SQL or language behavior against X# using the locally installed VFP9 runtime and COM automation.
---

# Verify behavior with Visual FoxPro 9

Use this skill when a compatibility question needs an actual Visual FoxPro 9 result. The known local runtime is registered as `VisualFoxPro.Application.9`; the usual executable is `C:\Program Files (x86)\Microsoft Visual FoxPro 9\vfp9.exe`.

## Workflow

1. Reduce the question to a small set of deterministic queries with in-memory cursors. Include only inputs and edge cases that distinguish the possible behaviors.
2. Write a VFP PRG source string in the current PowerShell session. It must start with `LPARAMETERS tcOutput`, write its report to `tcOutput`, and close cursors it creates. Use `TRY/CATCH` around individual queries when an error is an expected observation.
3. Invoke [scripts/run-vfp9-oracle.ps1](scripts/run-vfp9-oracle.ps1) (resolved relative to this skill directory) with `-ProgramText $program` (and optional `-TimeoutSeconds`, default `30`). The helper writes an ASCII, CRLF PRG and its compiled FXP in a unique `%TEMP%` directory, runs VFP9 non-interactively (`SET TABLEPROMPT OFF`, `SET SAFETY OFF`, `SET TALK OFF`, etc.), attaches the spawned `$vfp.ProcessId` to a Win32 Job Object + timeout watchdog so only that oracle instance is guaranteed to terminate even on errors, hangs, or cancellation, prints the report, and removes the staged source and compiled file. The default report remains in `%TEMP%`; use `-OutputPath` to choose another existing directory.
4. Compare VFP rows, nulls, duplicates, ordering, and errors with X# using equivalent input data. Turn X# optimizations on and off when behavior could depend on its optimizer.
5. Report which cases match, which differ, and the exact VFP version and error numbers. Treat surprising or invalid-scope behavior as an observed result to investigate, not automatically as a compatibility rule.

Example invocation from PowerShell (from this skill's directory, or resolving `scripts/run-vfp9-oracle.ps1` relative to the directory containing this `SKILL.md`):

```powershell
$program = "LPARAMETERS tcOutput`nSTRTOFILE('VFP ' + TRANSFORM(VERSION(5)) + CHR(13) + CHR(10), tcOutput)`nRETURN"
& ".\scripts\run-vfp9-oracle.ps1" -ProgramText $program
```

## Compatibility notes

- VFP9 automation is available via `VisualFoxPro.Application.9`. Keep generated PRGs ASCII without a UTF-8 BOM; VFP9 rejects the BOM when executing a PRG.
- VFP9 rejects explicit `CROSS JOIN` with error 36 in the verified installation. Use a comma-separated source list as the VFP comparison for Cartesian products; classify explicit `CROSS JOIN` in X# as an extension unless later verification shows otherwise.
- A mixed comma/LEFT JOIN query whose `ON` expression refers to a source before the joined pair produced surprising values in VFP9, unchanged by `SET OPTIMIZE OFF`. Keep such cases isolated and distinguish VFP's observed behavior from normal in-scope join predicates.
- Do not add oracle files, generated cursors, or reports to the project. Keep source and compiled artifacts in `%TEMP%`; only change project tests or code when the user asks for those changes.

If the COM ProgID is unavailable, check the known executable path and report the missing registration/runtime. Do not install or register VFP automatically.