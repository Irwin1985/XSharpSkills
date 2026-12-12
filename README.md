# X# Agent Skills

A curated collection of **10 open [Agent Skills](https://agentskills.io)** that give AI coding agents—and human developers—reliable, empirically verified expertise across modern **X# 3.x** (`.NET 8/9/10+` and `.NET Framework`) and legacy xBase dialects (**XBaseNet**, **Visual Objects**, **Visual FoxPro**, **Vulcan**, **Xbase++**, and **Harbour**).

Whether you are building greenfield ASP.NET Core / EF Core / WinForms apps in pure X#, modernizing a 20-year-old VO or VFP codebase, inspecting binary DBF/CDX/NTX tables, or contributing to the X# compiler and runtime, you can enable just the flagship **`xsharp`** skill or the full 10-skill suite.

---

## Start Here: The `xsharp` Skill

If you only install one skill from this repository, start with **[`xsharp/`](xsharp/SKILL.md)**.

`xsharp` is the flagship X# application development skill. It is designed so an agent with **no prior X# experience** can write idiomatic, compilable pure-X# 3.x code while respecting the active `<Dialect>` and compiler switches of any existing codebase.

Inside [`xsharp/`](xsharp/SKILL.md), a concise router connects **22 focused reference guides**, including:
- **Fast ramp-up for C#/.NET developers**: A full C# ↔ X# Rosetta table, the top 16 agent pitfalls (e.g., `[Attribute];` line continuation, `arr[1 .. 4]` range spacing, `e"..."` escapes, `i"{val::F2}"` interpolation, `@@` keyword escaping, no `#elif`), and a pure-X# Roslyn capability matrix ([csharp-to-xsharp.md](xsharp/references/csharp-to-xsharp.md)).
- **Complete modern X# 3.x language coverage**: Records, primary constructors, pattern matching, nullability, generics, `ASYNC`/`AWAIT`, `FOREACH AWAIT`, LINQ, `Span<T>`, `STATIC ABSTRACT` interfaces, scripting, and native interop ([language-core.md](xsharp/references/language-core.md)).
- **Real-world `.NET 8+` recipes**: Recommended greenfield `.xsproj` profile, ASP.NET Core Minimal APIs & Controllers, Hosted Services / DI / `LoggerMessage.Define` / `TimeProvider` / typed `HttpClient`, EF Core, `System.Text.Json`, xUnit (`dotnet test`), WinForms/WPF on `net8.0-windows`, and C# ↔ X# solution interop ([modern-dotnet-patterns.md](xsharp/references/modern-dotnet-patterns.md)).
- **SDK builds, NuGet & `.NET` runtime**: `dotnet` CLI workflows, Central Package Management (`Directory.Packages.props`), multi-targeting `net472;net8.0`, all 12 X# `.editorconfig` properties, `XSxxxx` diagnostic triage, and `ThreadLocal<RuntimeState>` async/ASP.NET Core behavior ([projects-and-builds.md](xsharp/references/projects-and-builds.md), [deployment-and-debugging.md](xsharp/references/deployment-and-debugging.md)).
- **Legacy dialects, data & modernization**: 3-stage legacy modernization playbook, Visual Objects (`VOXporter` & `VOSDK`) and Visual FoxPro (`VFPXporter`, `/fox3`, `XSharp.VFP`) migration guides, DBF/RDD & `XSharp.SQLRdd`, and X#-specific performance tuning ([modernizing-legacy-code.md](xsharp/references/modernizing-legacy-code.md), [vo.md](xsharp/references/vo.md), [foxpro-vfp.md](xsharp/references/foxpro-vfp.md), [data-access.md](xsharp/references/data-access.md), [performance-and-optimization.md](xsharp/references/performance-and-optimization.md)).

---

## All 10 Skills at a Glance

The flagship `xsharp` skill covers knowledge and patterns; the 9 companion skills add **executable PowerShell tools**, **binary/assembly inspectors**, **live runtime oracles**, and **specialized operational workflows** without bloating everyday coding context.

| # | Skill | Purpose | Bundled Tooling | Local Prerequisites |
|---|---|---|---|---|
| 1 | **[`xsharp`](xsharp/SKILL.md)** | **Flagship X# application development skill** — modern X# 3.x, `.NET 8+`, all 7 dialects, migration, RDDs, diagnostics, and optimization. | 22 reference guides | None |
| 2 | **[`xsharp-probe`](xsharp-probe/SKILL.md)** | Compile and run small disposable X# snippets in `%TEMP%` across dialects, TFMs, and switches—with structured `XSxxxx` diagnostics, `.ppo`/`.rsp` dumps, and zero workspace pollution. | [`run-xsharp-probe.ps1`](xsharp-probe/scripts/run-xsharp-probe.ps1) | `.NET` SDK + X# compiler/MSBuild targets |
| 3 | **[`vfp-verify`](vfp-verify/SKILL.md)** | Run deterministic Visual FoxPro 9 SQL and language comparisons via COM automation (`VisualFoxPro.Application.9`) with Win32 Job Object PID cleanup. | [`run-vfp9-oracle.ps1`](vfp-verify/scripts/run-vfp9-oracle.ps1) | Optional local Windows Visual FoxPro 9 installation |
| 4 | **[`dbf-inspect`](dbf-inspect/SKILL.md)** | Strictly read-only binary inspector for `.dbf`, `.dbc`, `.fpt`, `.dbt`, `.cdx`, and `.ntx` files (format signature, LDID codepage, fields, deleted count, index tags, sample rows, X# `RECORD` / SQL DDL export). | [`inspect-dbf.ps1`](dbf-inspect/scripts/inspect-dbf.ps1) | PowerShell 5.1 or 7+ (no VFP9 required) |
| 5 | **[`xsharp-migrate-audit`](xsharp-migrate-audit/SKILL.md)** | Read-only static risk scanner for legacy VO, VFP, and non-SDK `.xsproj` codebases, producing a Stage 1 / Stage 2 / Stage 3 readiness scorecard across 18 risk rules. | [`audit-xsharp-migration.ps1`](xsharp-migrate-audit/scripts/audit-xsharp-migration.ps1) | PowerShell 5.1 or 7+ |
| 6 | **[`xsharp-ppo-debug`](xsharp-ppo-debug/SKILL.md)** | Forensic debugger for `#define` macros, `#command`/`#translate` UDC expansions, `.ppo` `#line`-aligned output, and effective `.rsp` compiler switches. | [`inspect-ppo.ps1`](xsharp-ppo-debug/scripts/inspect-ppo.ps1) | PowerShell 5.1 or 7+ (`.NET` SDK + X# targets for `-ProjectPath` builds) |
| 7 | **[`xsharp-il-inspect`](xsharp-il-inspect/SKILL.md)** | Read-only ECMA-335 PE/CLI metadata and hot-path scanner for compiled X# `.dll`/`.exe` assemblies (`CompilerVersion`, `$AppInit`/`$Init1..3`, `CLIPPER`, `VOSTRUCT`, `/vo3`, late-binding `MemberRef` hotspots, C# casing audit). | [`inspect-xsharp-assembly.ps1`](xsharp-il-inspect/scripts/inspect-xsharp-assembly.ps1) | PowerShell 5.1 or 7+ (no `ilspycmd` required) |
| 8 | **[`csharp-to-xsharp`](csharp-to-xsharp/SKILL.md)** | Disciplined **Translate → Lint → Build → Verify** workflow for porting C# samples or libraries to pure X# 3.x, backed by a pre-compile C#-ism linter. | [`lint-xsharp.ps1`](csharp-to-xsharp/scripts/lint-xsharp.ps1) | PowerShell 5.1 or 7+ |
| 9 | **[`xsharp-review`](xsharp-review/SKILL.md)** | Code and PR diff review workflow + scanner targeting **silent X# bugs that compile cleanly** (`#elif`, `i"{obj:Prop}"`, `DOWNTO STEP -`, unrestored `RuntimeState`, `AWAIT` + workareas, `AZ` mixing, macro injection). | [`scan-xsharp-diff.ps1`](xsharp-review/scripts/scan-xsharp-diff.ps1) | PowerShell 5.1 or 7+ (`git` optional for diff mode) |
| 10 | **[`xsharp-compiler-dev`](xsharp-compiler-dev/SKILL.md)** | Contributor workflow for developing, building, and testing inside an X# compiler/runtime repository checkout (`XSharpPublic`), separate from application development. | [`repo-map-and-workflows.md`](xsharp-compiler-dev/references/repo-map-and-workflows.md) | X# compiler/runtime repository checkout |

---

## How to Use

### 1. Install in Your AI Coding Agent

Every top-level folder containing a `SKILL.md` is a self-contained skill following the [Agent Skills](https://agentskills.io) format (compatible with Antigravity, Claude Code, Codex, Cursor, VS Code Copilot, and other Agent Skills clients).

- **Minimal setup**: Copy or symlink only the `xsharp/` folder into your agent's project-level skills directory (for example `.agents/skills/xsharp`) or your client's global skills folder.
- **Full suite**: Copy or symlink all 10 skill folders (or whichever companion skills fit your workflow) as sibling directories inside your agent's skills folder.
- **Keep folder structure intact**: Always copy or symlink each skill directory as a whole so relative links to `references/` and `scripts/` continue to resolve cleanly.

### 2. Example Prompts for Your Agent

Once the skills are available to your agent, ask naturally—agents match each skill from its description and workflow:

- **Modern X# development (`xsharp`)**:
  > *"Create a pure-X# 3.x `.NET 8` ASP.NET Core Minimal API with EF Core SQLite and an xUnit test project."*
- **Porting C# to X# (`csharp-to-xsharp` + `xsharp`)**:
  > *"Port this C# `BackgroundService` and `HttpClient` wrapper to idiomatic pure X# 3.x, lint it for C#-isms, and verify it compiles."*
- **Legacy migration planning (`xsharp-migrate-audit` + `xsharp`)**:
  > *"Audit this Visual Objects solution for migration blockers and give me a prioritized Stage 1–3 plan for moving to SDK-style `.NET 8`."*
- **Inspecting binary DBFs (`dbf-inspect`)**:
  > *"Inspect `Customers.dbf` and its `.cdx`/`.fpt` files, check the codepage and index tag expressions, and generate a starter X# `RECORD`."*
- **Testing dialect behavior (`xsharp-probe` + `vfp-verify`)**:
  > *"Run this FoxPro `SELECT ... LEFT JOIN` query in both Visual FoxPro 9 and X# `FoxPro` dialect and compare rows, nulls, and error codes."*
- **Debugging preprocessor macros (`xsharp-ppo-debug`)**:
  > *"Show the effective `.rsp` switches and `.ppo` expansion for lines 40–75 of `Orders.prg` without dirtying my `obj/` folder."*
- **Auditing compiled assemblies (`xsharp-il-inspect`)**:
  > *"Inspect `bin/Release/net8.0/LegacyCore.dll` for `CLIPPER` methods, late-binding hotspots, startup `$Init` hooks, and C# casing issues."*
- **Reviewing changes (`xsharp-review`)**:
  > *"Review my git diff against `main` specifically for silent X# bugs, unrestored `RuntimeState` settings, and `AWAIT` workarea traps."*
- **Contributing to X# itself (`xsharp-compiler-dev` + `vfp-verify`)**:
  > *"Trace how `XSharp.VFP` handles this SQL edge case in my `XSharpPublic` checkout, verify VFP9's behavior, and add a targeted unit test."*

### 3. Run the Bundled PowerShell Scripts Directly

All 8 helper scripts target **Windows PowerShell 5.1 as well as PowerShell 7+** with **zero third-party dependencies**, so you can also run them directly from your terminal:

```powershell
# Inspect a DBF table, structural CDX/FPT, preview 5 rows, and emit an X# RECORD
.\dbf-inspect\scripts\inspect-dbf.ps1 -Path .\Customers.dbf -SampleRows 5 -Emit XSharpRecord

# Run a read-only migration readiness audit on a legacy VO/VFP solution
.\xsharp-migrate-audit\scripts\audit-xsharp-migration.ps1 -Path .\MyLegacySolution

# Inspect a compiled X# assembly for dialect metadata, startup hooks, and hot-path bottlenecks
.\xsharp-il-inspect\scripts\inspect-xsharp-assembly.ps1 -Path .\bin\Release\net8.0\MyApp.dll

# Pre-compile lint ported X# files for leftover C#-isms
.\csharp-to-xsharp\scripts\lint-xsharp.ps1 -Path .\src\MyApp

# Review uncommitted git changes for silent X# bugs
.\xsharp-review\scripts\scan-xsharp-diff.ps1 -RepoPath .

# Run a disposable Core or FoxPro snippet in %TEMP% and inspect diagnostics / .rsp
.\xsharp-probe\scripts\run-xsharp-probe.ps1 -SourcePath .\snippet.prg -Dialect Core -Properties @{ AZ = 'true'; Nullable = 'enable' } -DumpRsp

# Inspect .rsp switches and #line-aligned .ppo output without dirtying project obj/bin
.\xsharp-ppo-debug\scripts\inspect-ppo.ps1 -ProjectPath .\MyApp.xsproj -SourceFile Orders.prg -StartLine 20 -EndLine 60
```

Most scripts also support `-Json` (or `-Format Json`) for scripting and CI pipelines.

---

## Safety & Design Guarantees

- **Zero external dependencies**: Binary DBF/CDX/NTX/FPT inspection (`dbf-inspect`) and ECMA-335 PE/CLI metadata inspection (`xsharp-il-inspect`) use self-contained embedded C# 5 helpers over the standard `.NET` BCL—no VFP9, `ilspycmd`, or NuGet tooling required.
- **Strictly read-only & lock-free**: All inspection, audit, lint, and review scripts never modify target files and open binary/text inputs with `FileMode.Open, FileAccess.Read, FileShare.ReadWrite`, so live production tables and assemblies are never locked.
- **Isolated `%TEMP%` staging**: Execution harnesses (`xsharp-probe`, `vfp-verify`, and project-mode `xsharp-ppo-debug`) stage temporary build/oracle artifacts exclusively in unique `%TEMP%` directories, enforce bounded execution timeouts, and clean up automatically in `finally` without touching your repository.
- **Exact-PID VFP9 cleanup**: `vfp-verify` binds only its own spawned `$vfp.ProcessId` to a Win32 Job Object (`JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`) and watchdog so stale oracle processes cannot leak and unrelated `vfp9.exe` windows are never touched.

---

## Repository Layout & Maintenance

```text
.
├── README.md                  # You are here
├── AGENTS.md                  # Maintenance rules & invariants for all 10 skills
├── xsharp/                    # Flagship X# application development skill (22 guides)
├── xsharp-probe/              # Disposable %TEMP% X# scratch runner
├── vfp-verify/                # Live Visual FoxPro 9 COM oracle
├── dbf-inspect/               # Read-only DBF/DBC/FPT/DBT/CDX/NTX binary inspector
├── xsharp-migrate-audit/      # Static legacy VO/VFP/.xsproj migration risk auditor
├── xsharp-ppo-debug/          # Preprocessor .ppo and .rsp forensic debugger
├── xsharp-il-inspect/         # Read-only PE/CLI X# ABI & hot-path scanner
├── csharp-to-xsharp/          # C# -> pure-X# porting workflow & pre-compile linter
├── xsharp-review/             # X#-specific diff/PR review checklist & scanner
└── xsharp-compiler-dev/       # X# compiler, runtime & test suite contributor skill
```

- **Maintaining or extending these skills**: Follow [AGENTS.md](AGENTS.md) and [xsharp/references/maintenance-checklist.md](xsharp/references/maintenance-checklist.md).
- **Official X# documentation**: <https://www.xsharp.eu/help>
