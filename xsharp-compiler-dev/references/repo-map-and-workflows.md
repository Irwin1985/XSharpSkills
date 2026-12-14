# X# compiler and runtime repository map and workflows

Always confirm paths in the active checkout (directory layouts evolve across releases).

## Repository layout

| Path | Responsibility |
|---|---|
| `src/Compiler/src/Compiler/XSharpCodeAnalysis/` | ANTLR grammar (`Parser/XSharp.g4`, `XSharpLexer.g4`, `XSharpLexerCode.cs`), preprocessor (`Preprocessor/XSharpPreprocessor.cs`), Roslyn tree lowering (`Parser/XSharpTreeTransformationCore.cs`), command-line options (`CommandLine/`). |
| `src/Compiler/src/Compiler/xsc/` | Standalone compiler driver (`xsc.exe`). |
| `src/Compiler/src/Compiler/XSharpBuildTask/` | MSBuild task & targets (`Xsc.cs`, `XSharp.props`, `XSharp.SDK.Props`, `XSharp.Core.targets`, `XSharp.CurrentVersion.targets`, `XSharp.GenerateGlobalUsings.targets`). |
| `src/Compiler/src/Compiler/XSFullMacroCompiler/` | Roslyn-backed full macro compiler. |
| `src/Roslyn/` | Forked Microsoft Roslyn source (**all edits must stay inside `#if XSHARP`**). |
| `src/Common/` | Shared standard headers (`XSharpDefs.xh`, `dbcmd.xh`, `memvar.xh`, `FoxProCmd.xh`, `XbasePPCmd.xh`, `HarbourCmd.xh`, `set.xh`, `CustomDefs.xh`) and common constants. |
| `src/Runtime/XSharp.Core/` | Low-level runtime state (`RuntimeState`), compiler attributes (`Types/Attributes.prg`), encoding/collations, error enums. |
| `src/Runtime/XSharp.RT/` | Shared xBase types (`USUAL`, `ARRAY`, `DATE`, `FLOAT`, `CURRENCY`, `SYMBOL`, `CODEBLOCK`, `PSZ`) and runtime functions (`Functions/*.prg`). |
| `src/Runtime/XSharp.Rdd/` | DBF/NTX/CDX/FPT/DBT/VFP/Advantage RDD engines (`Dbf/`, `DbfCdx/`, `DbfNtx/`, `DbfFpt/`, `DbfDbt/`, `DbfVfp/`, `Enums.prg`). |
| `src/Runtime/XSharp.SQLRdd/` | ADO.NET-backed SQL RDD (`DBMS/`, `Functions/`, `Metadata/`, `RDD/`). |
| `src/Runtime/XSharp.VFP/`, `XSharp.VO/`, `XSharp.XPP/`, `XSharp.Harbour/`, `XSharp.Data/` | Dialect runtime libraries and `DataTable`/SQL helpers. |
| `src/Runtime/VOSDK/` & `VOSdkTyped/` | Ported Visual Objects SDK libraries (`VOGUIClasses`, `VORDDClasses`, `VOSQLClasses`, etc.). |
| `src/Runtime/MacroCompiler/` | Fast standalone runtime macro compiler. |
| `src/Runtime/XSharp.*.Tests/` | Unit test suites per runtime assembly (`XSharp.Core.Tests`, `XSharp.RT.Tests`, `XSharp.Rdd.Tests`, `XSharp.VFP.Tests`, `XSharp.VO.Tests`, `XSharp.SQLRdd.Tests`, etc.). |
| `src/CompilerTests/` | Compiler & runtime integration tests (`Applications/C*` fixed issues, `R*` runtime regressions, `Analyzers/`, `Automated/CompilerTests.prg`, `Runtime/`). |
| `src/Tools/` | `VOXporter`, `VFPXPorter`, `Convert2SDKProject`, `UDCTester`, `ExtractDocs`. |
| `src/VisualStudio/` | Visual Studio IDE integration (requires Windows + VS SDK; targets .NET Framework). |
| `Artifacts/` | Central build output (`Artifacts/Bin/`, `Artifacts/Obj/`, `Artifacts/Tests/*.Log`). |

## Solutions and build scripts

| Solution / Script | Scope | Notes |
|---|---|---|
| `ContinuousIntegrationBuild.cmd` | CI bootstrap + Release compiler | Invokes `VsDevCmd.bat` and `src/BuildCompiler.cmd Release`. |
| `src/BuildCompiler.cmd <Debug\|Public\|Release\|All>` | `src/Compiler.slnx` | Kills `XSCompiler.exe` / `VBCSCompiler.exe`, clears `XSharpDev`, restores, builds with MSBuild, writes `build-<Config>.log`. |
| `src/BuildRT.cmd <Debug\|Release\|Documentation\|All>` | `src/RuntimeNet8.slnx` + NuGet packaging | Uses `XSharpDev` compiler if set; invokes `Runtime/NuGet/CreateAllNuget.bat` and writes `buildRt<Config>.log`. |
| `src/Compiler.slnx` | Compiler only | Fast iteration when working on parser/preprocessor/lowering/MSBuild tasks. |
| `src/Runtime.slnx` / `src/RuntimeNet8.slnx` | Runtime libraries | Use targeted project builds (`dotnet build src/Runtime/XSharp.VFP/XSharp.VFP.xsproj`) during inner loops. |
| `src/SqlRdd.slnx` / `src/MacroCompiler.sln` / `src/Tools.slnx` | Focused subsystems | Avoids building unrelated VS or VOSDK assemblies. |
| `src/Master.slnx` | Full repository | Heavy; prefer focused solutions during development. |

## Working on XSharp.VFP

Check both projects under `src/Runtime/` and their imported properties in the target checkout. The projects declare these settings:

| Setting | `XSharp.VFP` | `XSharp.VFP.Tests` |
|---|---|---|
| Dialect | `XBaseNet` | `FoxPro` |
| Case sensitivity (`CS`) | `true` | `false` |
| Target frameworks | `net47`, `net8.0` | `net47` |
| Explicit Fox switches | None | Only `Fox2=true` |
| `EnforceSelf` | `true` | Check inherited defaults |
| `NoStandardDefs` | `true` | `false` |

In runtime code, match identifier casing exactly and qualify instance members with `SELF:`. When adapting a test or reproducer, rewrite FoxPro-specific syntax for XBaseNet and check which headers are available before using standard commands. In tests, keep the suite's existing switches. It enables `AllowDot` separately and does not explicitly enable `Fox1` or `Fox3`.

### Review checklist

- **Public signatures.** Follow the existing XML `<include>` path into `src/Docs/VfpRuntimeDocs.xml`. Match each parameter's spelling and case to its `<param name="...">` entry. For example, `AddBs` in `StringFunctions.prg` uses `cPath` under `Runtimefunctions/addbs`. Flag existing discrepancies for review before renaming a public parameter. A new function gets the `/// <include file="VfpRuntimeDocs.xml" path="Runtimefunctions/<name>/*" />` line, not its own `<summary>`. When VFP accepts alternatives for one parameter (`a | b`), use two overloads or one `USUAL` parameter, after checking in VFP which type each alternative really has.
- **Internal helpers.** Keep implementation helpers inside a class. For stateless helpers, follow the `INTERNAL STATIC CLASS` and `INTERNAL STATIC METHOD` pattern in `PathHelpers` or `StrConvHelpers` (`StringFunctions.prg`) and `FileHelpers` (`FileFunctions.prg`). Keep new helpers out of the global function surface.
- **The `__` prefix.** A top-level `__Xxx` function is one that a UDC or the compiler calls, such as `__VfpUnsupported` in `MiscFunctions.prg`, and it is marked `/// <exclude/>`. Don't use the prefix for implementation helpers.
- **Unsupported commands.** A VFP command that won't be implemented compiles and does nothing: map it to `__VfpUnsupported` in `src/Common/FoxProCmd.xh` (see `CLEAR` or `LABEL`) instead of using `#error`.
- **What VFP has and the runtime leaves out.** When a VFP list or table is copied into the runtime and some entries are left out, keep them in place, commented out, with the reason. `CodePageFunctions.prg` keeps `/* 620, */` with a note that .NET has no encoding for it. Inside a list continued with `;`, use `/* ... */ ;`, because a `//` comment breaks the continuation.
- **Arrays.** `XSharp.VFP` arrays are 1-based. `GatherScatter.prg` switches to 0-based for one block with `#pragma options ("az", on)`, so check for that before indexing.
- **Tests that use memvars.** A test class that touches memvars sets the dialect and registers memvar support in its static constructor, as `TallyTests.prg` does. Otherwise the test can pass or fail depending on which class ran first.

  ```xsharp
  STATIC CONSTRUCTOR
      XSharp.RuntimeState.Dialect := XSharpDialect.FoxPro
      RegisterFoxMemVarSupport()
  END CONSTRUCTOR
  ```
- **Verification.** Build the runtime for both target frameworks using the project build above without a framework filter. Run the focused regression tests below with a filter matching the change and confirm the intended tests ran. The `net47` suite leaves `net8.0` runtime behavior untested.

## Running tests cleanly

1. **Targeted runtime unit tests** (fastest inner loop):
   ```powershell
   dotnet test src/Runtime/XSharp.VFP.Tests/XSharp.VFP.Tests.xsproj --filter "FullyQualifiedName~SqlSelect"
   dotnet test src/Runtime/XSharp.Rdd.Tests/XSharp.Rdd.Tests.xsproj
   dotnet test src/Runtime/XSharp.RT.Tests/XSharp.RT.Tests.xsproj
   ```
   Inspect each test project's `.xsproj` first. For example, `XSharp.RT.Tests` often uses the `Vulcan` dialect with `AZ=false`. See [Working on XSharp.VFP](#working-on-xsharpvfp) for the VFP suite's settings.
2. **Compiler regression suite**:
   - Run `RunCompilertests.cmd` from the repo root (invokes `src/CompilerTests/runtests.cmd` using `Artifacts/Bin/xsc/Release/net472/xsc.exe`).
   - Logs write to `Artifacts/Tests/LogFixed.Log` (`XSFIXEDTESTS=TRUE`) and `Artifacts/Tests/LogBroken.Log` (`XSFIXEDTESTS=False`).
   - Check `src/CompilerTests/Runtime/` whenever runtime DLLs change so compiler tests execute against the updated runtime.

## Grammar, preprocessor, and lowering pipeline

When fixing a language syntax or semantics bug, trace the pipeline in order:
1. **Preprocessor (`XSharpPreprocessor.cs` + `src/Common/*.xh`)**: Check `/ppo` output first to confirm whether the bug originates in macro/UDC expansion rather than the parser.
2. **Lexer & Grammar (`XSharpLexer.g4`, `XSharpLexerCode.cs`, `XSharp.g4`)**: Confirm tokenization and parse tree shape (useful `xsc` debug flags: `/lexonly`, `/parseonly`, `/ast`).
3. **Roslyn Syntax Lowering (`XSharpTreeTransformationCore.cs` & companion partial files)**: X# parses via ANTLR and lowers into Roslyn C# syntax trees (`Microsoft.CodeAnalysis.CSharp.Syntax`) before Roslyn binding and emit.
4. **Runtime semantics (`src/Runtime/XSharp.*`)**: Many xBase constructs lower to calls on `XSharp.RT.Functions`, `XSharp.VFP.Functions`, or `XSharp.Internal` helpers—verify both the emitted call and the runtime implementation.

## Troubleshooting contributor builds

- **Locked `XSCompiler.exe` / stale build server**: Run `dotnet build-server shutdown` or terminate `XSCompiler.exe` / `VBCSCompiler.exe`, or test with `-p:UseSharedCompilation=false`.
- **Testing an in-tree dev compiler**: Set `XSharpDev` when building runtime/sample projects against your freshly built compiler, and clear `XSharpDev` before rebuilding the compiler itself. If the runtime build fails with `XS9017: Invalid dialect XBaseNet`, the installed compiler is older than the checkout: build with the in-tree compiler.
- **Line endings & encodings**: Follow `src/.editorconfig` (Windows `CRLF`, 4 spaces for code, 2 spaces for XML/project files, UTF-8 with BOM on code files; never add UTF-8 BOM to `.rc` resource files).
