# Maintaining the skills in this repository

This repository contains ten Agent Skills maintained by the user:

- `xsharp/` — X# application development skill (`xsharp/SKILL.md` and `xsharp/references/`).
- `vfp-verify/` — Visual FoxPro 9 oracle verification skill (`vfp-verify/SKILL.md` and `vfp-verify/scripts/run-vfp9-oracle.ps1`).
- `xsharp-probe/` — Disposable `%TEMP%` X# scratch runner and differential harness (`xsharp-probe/SKILL.md`, `scripts/run-xsharp-probe.ps1`).
- `dbf-inspect/` — Read-only binary inspector for `.dbf`, `.dbc`, `.fpt`, `.dbt`, `.cdx`, and `.ntx` files (`dbf-inspect/SKILL.md`, `scripts/inspect-dbf.ps1`).
- `xsharp-compiler-dev/` — X# compiler, runtime, and test suite contributor workflow (`xsharp-compiler-dev/SKILL.md`, `references/repo-map-and-workflows.md`).
- `xsharp-migrate-audit/` — Read-only static migration readiness auditor for legacy VO/VFP/non-SDK `.xsproj` codebases (`xsharp-migrate-audit/SKILL.md`, `scripts/audit-xsharp-migration.ps1`).
- `xsharp-ppo-debug/` — Preprocessor `.ppo` and `.rsp` forensic debugger (`xsharp-ppo-debug/SKILL.md`, `scripts/inspect-ppo.ps1`).
- `xsharp-il-inspect/` — Read-only ECMA-335 PE/CLI metadata and hot-path scanner for compiled X# assemblies (`xsharp-il-inspect/SKILL.md`, `scripts/inspect-xsharp-assembly.ps1`).
- `csharp-to-xsharp/` — Disciplined C# → pure-X# 3.x porting workflow and pre-compile linter (`csharp-to-xsharp/SKILL.md`, `scripts/lint-xsharp.ps1`).
- `xsharp-review/` — X#-specific code and PR diff reviewer for silent compile-clean bugs (`xsharp-review/SKILL.md`, `scripts/scan-xsharp-diff.ps1`).

## Shared rules (all skills)

- Do not install these skills or add them to the current agent instance. The user maintains them in this folder.
- Treat `C:\Projects\Xsharp-CS12` as a read-only evidence source when available. Do not edit it as part of skill maintenance.
- Preserve each skill's `name` and valid Agent Skills frontmatter in `SKILL.md`. Keep links and script references relative within each skill (never hardcode agent-specific install directories), except for intentional links to authoritative external documentation.
- Do not claim that repository-local paths, packages, templates, or locally installed runtimes/tooling exist in every user's environment. Explain how to check availability or discover prerequisites instead.
- Never leave temporary verification projects, oracle scripts, cursors, or generated reports inside this repository.
- Run a lightweight metadata, frontmatter, and relative-link check after edits.

## Maintaining the `xsharp` skill (`xsharp/`)

### Purpose and boundaries

- Keep the skill useful to agents writing, understanding, modernizing, porting, and debugging X# application code.
- Keep compiler/runtime repository contribution guidance outside this skill's scope; direct those tasks to the repository's contributor instructions.
- Keep application build guidance focused on SDK-style .NET projects and the `dotnet` CLI. Do not add Visual Studio build workflows.

### Evidence and accuracy

- Inspect the target project's `.xsproj`, dialect, target framework, compiler options, references, and nearby source before documenting behavior as generally applicable.
- Ground syntax claims in parser/compiler tests and working samples. Ground runtime claims in the implementation and relevant runtime tests. A grammar rule alone does not establish runtime semantics.
- Label dialect-specific syntax and behavior. Record relevant test project settings when they affect examples, such as dialect or array indexing options.
- Do not imply complete compatibility from parsing or compilation. Call out meaningful project, framework, provider, platform, or native-library requirements.
- Prefer short, representative examples over copied manual content or exhaustive API inventories. Verify changed examples with the installed X# toolchain when practical (in a scratch location outside the repo), and state limits when that is unavailable; do not imply a build validates runtime behavior.
- Use `xsharp/references/source-evidence-index.md` to locate source, samples, tests, and public documentation. Re-search the current checkout if a referenced path has moved.

### Organization and maintenance

- Keep `xsharp/SKILL.md` concise and use it to route agents to focused references. Put substantial topic-specific detail in `xsharp/references/` and link it from the router.
- Before adding a reference, check whether an existing guide is the better home. Avoid duplicating guidance; update links and the grammar coverage index (`xsharp/references/language-core.md`) when adding or moving a topic.
- Update `xsharp/references/maintenance-checklist.md` or `xsharp/references/source-evidence-index.md` when the maintenance workflow or evidence layout changes.

## Maintaining the `vfp-verify` skill (`vfp-verify/`)

### Purpose and boundaries

- Keep `vfp-verify/` focused on running small, deterministic Visual FoxPro 9 oracle comparisons against X# using a locally installed VFP9 runtime via COM automation (`VisualFoxPro.Application.9`) and `vfp-verify/scripts/run-vfp9-oracle.ps1`.
- Treat VFP9 as an optional local Windows prerequisite (typically `C:\Program Files (x86)\Microsoft Visual FoxPro 9\vfp9.exe`). Never instruct agents to install or register VFP9 automatically when the COM ProgID or runtime is missing; report the missing registration/runtime instead.
- Keep `vfp-verify/SKILL.md` concise and task-focused; put reusable automation mechanics in `vfp-verify/scripts/` and reference them relative to the skill directory.

### Helper script and staging invariants

- Preserve the safety guarantees in `vfp-verify/scripts/run-vfp9-oracle.ps1`:
  - Reject non-ASCII input and write staged PRGs as **ASCII with CRLF line endings and no UTF-8 BOM** (VFP9 rejects UTF-8 BOMs when executing PRGs).
  - Configure VFP9 non-interactively (`SET TABLEPROMPT OFF`, `SET SAFETY OFF`, `SET TALK OFF`, etc.) so missing tables or prompts do not block on hidden modal dialogs.
  - Stage temporary `.prg`/`.fxp` files in a unique `%TEMP%` directory, refuse to overwrite existing report or `.error` files, and never write oracle artifacts or generated cursors into this repository or a target project.
  - Track the exact spawned `$vfp.ProcessId`, bind only that PID to a Win32 Job Object (`JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`) and bounded `-TimeoutSeconds` watchdog, attempt graceful VFP teardown (`ON ERROR`/`ON SHUTDOWN`/`ROLLBACK`/`CLOSE ALL`/`Quit()` + `Marshal.FinalReleaseComObject`), verify process exit (force-killing only that exact PID if still alive), and then remove the temporary staging directory in `finally` — never touch unrelated `vfp9.exe` instances.
  - Keep the script (and embedded C# `Add-Type` helper) compatible with Windows PowerShell 5.1 as well as PowerShell 7+.

### Evidence, compatibility claims, and verification

- Document and require recording the exact VFP9 version (`VERSION(5)`), error numbers, query inputs, and optimizer states (`SET OPTIMIZE` and X# optimizer toggles) for every comparison.
- Treat surprising or invalid-scope VFP9 outputs as **observed behavior to investigate**, not automatically as X# compatibility rules.
- When a verified VFP9 finding belongs in durable X# FoxPro guidance (such as `xsharp/references/foxpro-vfp.md`), update `xsharp/` under its evidence rules and clearly distinguish observed VFP9 behavior from X# runtime behavior.
- After editing `vfp-verify/scripts/run-vfp9-oracle.ps1`, validate PowerShell parsing (`[System.Management.Automation.Language.Parser]::ParseFile(...)`); only run a live COM oracle smoke test when VFP9 is available locally and confirm no files are created in the workspace.

## Maintaining the companion X# skills (`xsharp-probe/`, `dbf-inspect/`, `xsharp-compiler-dev/`, `xsharp-migrate-audit/`, `xsharp-ppo-debug/`, `xsharp-il-inspect/`, `csharp-to-xsharp/`, `xsharp-review/`)

### Shared companion-skill invariants

- **Zero external third-party dependencies**: Keep all helper scripts compatible with **Windows PowerShell 5.1 as well as PowerShell 7+** using only standard `.NET` BCL (and embedded C# 5 `Add-Type` helpers where binary or PE metadata parsing is needed). Avoid PS 7+-only syntax (`??`, `?:` ternary, `&&`/`||`, `-AsHashtable`), and guard single-line array returns with unary `,` so PowerShell does not unwrap 1-element arrays.
- **Strictly read-only & lock-free**: Inspection, audit, lint, and review scripts (`dbf-inspect`, `xsharp-migrate-audit`, `xsharp-il-inspect`, `csharp-to-xsharp`, `xsharp-review`, and file-mode `xsharp-ppo-debug`) must never modify user files and must open binary/text files with `FileMode.Open, FileAccess.Read, FileShare.ReadWrite` so live tables or assemblies are never locked.
- **Disposable `%TEMP%` staging & bounded execution**: Build/execution scripts (`xsharp-probe`, project-mode `xsharp-ppo-debug`) must stage exclusively in a unique `%TEMP%` folder (redirecting `BaseIntermediateOutputPath` and `OutputPath` for `xsharp-ppo-debug`), enforce bounded timeouts with process-tree termination on timeout, avoid PowerShell event-job wrappers (`Register-ObjectEvent` / `Remove-Job`), and remove temporary staging folders in `finally`.
- **Clean boundaries**: Keep compiler/runtime repo contribution instructions inside `xsharp-compiler-dev/` (never merge them into `xsharp/`). Keep C# syntax tables inside `xsharp/references/csharp-to-xsharp.md` and keep `csharp-to-xsharp/` focused on the operational porting + linting workflow.
- **Verification after edits**: After modifying any script under these skills, run `[System.Management.Automation.Language.Parser]::ParseFile(...)` across all `.ps1` files, run targeted live smoke tests in `%TEMP%` / scratch directories outside the repository, and verify zero files are left in the workspace.
