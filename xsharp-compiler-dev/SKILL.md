---
name: xsharp-compiler-dev
description: Contribute to, debug, build, and test the X# compiler, Roslyn integration, runtime libraries (XSharp.Core/RT/Rdd/VFP/VO/XPP/Harbour/SQLRdd), standard .xh headers, and compiler/runtime test suites inside an XSharpPublic checkout. Use for compiler/runtime repository work rather than X# application development.
---

# X# compiler and runtime development

Use this skill when working **inside an X# compiler/runtime repository checkout** (e.g., `XSharpPublic`), fixing compiler diagnostics, parser/lowering behavior, standard UDC headers, or runtime/RDD/VFP/VO library bugs. For writing or porting end-user X# applications, use the `xsharp` skill instead.

## Workflow

1. **Read repository instructions first**: Check the checkout's root `AGENTS.md` and `src/.editorconfig` before making edits. Confirm the active branch—X# compiler/runtime development normally branches from **`dev`**, not `master`.
2. **Locate the right subsystem**: Consult [references/repo-map-and-workflows.md](references/repo-map-and-workflows.md) to pick the narrowest solution (`Compiler.slnx`, `Runtime.slnx`, `RuntimeNet8.slnx`, `SqlRdd.slnx`, `Tools.slnx`, or `MacroCompiler.sln`) rather than building `Master.slnx` unnecessarily.
   - Before changing `XSharp.VFP` or its tests, check the [VFP runtime settings and review checklist](references/repo-map-and-workflows.md#working-on-xsharpvfp). The runtime compiles in case-sensitive XBaseNet and the tests use FoxPro.
3. **Follow hard repository invariants**:
   - **Roslyn isolation**: Every modification inside `src/Roslyn/` MUST stay guarded by `#if XSHARP`. Never alter Roslyn code outside `#if XSHARP` guards.
   - **Runtime ↔ compiler-test sync**: When changing runtime assemblies (`XSharp.Core`, `XSharp.RT`, `XSharp.Rdd`, `XSharp.VFP`, `XSharp.VO`, etc.), update the copied runtime assemblies in `src/CompilerTests/Runtime/` when running or submitting compiler tests.
   - **Header ↔ runtime sync**: Standard UDC headers live in `src/Common/` (`XSharpDefs.xh`, `dbcmd.xh`, `FoxProCmd.xh`, `XbasePPCmd.xh`, `HarbourCmd.xh`, `set.xh`, `memvar.xh`). Any new helper function emitted by a UDC must exist in the matching runtime assembly to avoid `XS9073` / `EG_NOVAR` skew.
   - **Compiler server hygiene**: Before rebuilding the compiler (`BuildCompiler.cmd`), stop lingering `XSCompiler.exe` / `VBCSCompiler.exe` processes and unset `XSharpDev` during compiler self-builds so MSBuild does not invoke the output compiler it is overwriting.
4. **Reproduce before fixing (TDD + oracle loop)**:
   - For **VFP compatibility issues**, verify Visual FoxPro 9's actual output first with `vfp-verify` (recording exact `VERSION(5)`, error numbers, and `SET OPTIMIZE` states). Treat surprising VFP9 edge cases as observed behavior to evaluate—not automatically as compatibility rules.
   - Add a minimal failing test in the matching test suite (`src/Runtime/XSharp.VFP.Tests`, `XSharp.Rdd.Tests`, `XSharp.RT.Tests`, `XSharp.VO.Tests`, or `src/CompilerTests/Applications/C*`/`R*`) before implementing the fix.
5. **Respect repo formatting conventions**: Verify `src/.editorconfig` (typically CRLF line endings, 4 spaces for `.cs`/`.prg`/`.xh`/`.vh`, 2 spaces for XML/project files, UTF-8 with BOM on code files—keep UTF-8 **without BOM** on native `.rc` resource files).

## Reference

- [references/repo-map-and-workflows.md](references/repo-map-and-workflows.md) — Subsystem layout, solution files, build scripts, compiler/runtime test commands, grammar-to-Roslyn pipeline, and common troubleshooting checks.
