# Deployment, diagnostics, and debugging

## Common X# compiler diagnostics and fixes

Use this triage table first when an agent-authored build fails or behaves unexpectedly:

| Symptom / diagnostic | Most likely cause in X# | Fix |
|---|---|---|
| `error XS9002: Parser: unexpected End of Expression, are you missing a ']' ?` on an `[Attribute]` line | Attribute placed on the line above a declaration without trailing `;`. | Add `;` at end of every attribute line (`[Fact];`, `[HttpGet];`), or put the attribute inline on the same line. |
| `error XS9002: Parser: unexpected input '.4'` on `arr[1..4]` | Lexer read `1.` as a floating-point literal before `.4`. | Put spaces around `..` after integer literals: `arr[1 .. 4]`, `arr[.. 2]`, `arr[2 ..]`. |
| `error XS9002` on `switch { ... }`, `with { ... }`, `[1, 2, 3]`, `"""`, `expr!`, `INHERIT Base(x)`, `ref struct`, `partial method` | Generated C#-only syntax that is not part of the X# 3.1 grammar. | Replace with X# equivalent (see [csharp-to-xsharp.md](csharp-to-xsharp.md#c-features-not-supported-in-x-31-syntax-avoid-hallucinating)). |
| `error XS9007: Feature 'date' is not available in the selected dialect Core` (or `XS9002` on `next`/`end`) | Unescaped xBase type token (`date`, `array`, `float`, `usual`, `symbol`) or hard keyword used as a local/parameter/field name. | Escape with `@@` (`LOCAL @@date := "2026" AS STRING`) or pick a non-keyword name. |
| `error XS0841: Cannot use local variable 'Host' before it is declared` | Case-insensitive local (`USING VAR host := ...`) shadows a static class (`Host`, `File`, `Path`) used earlier in the same method. | Rename the local variable (`USING VAR appHost := ...`) or qualify the static type. |
| `error XS8057: Block bodies and expression bodies cannot both be provided` on `LOCAL FUNCTION` | Used `=>` on a `LOCAL FUNCTION`. | Use a block body (`RETURN ...` and `END FUNCTION`) for `LOCAL FUNCTION`. |
| `error XS1558: 'Functions' does not have a suitable static 'Start' function` | Missing `Start` entry point—very common in `.NET 8+` xUnit/NUnit `.xsproj` because `Microsoft.NET.Test.Sdk` forces `OutputType=Exe` without generating a program file for X#. | For apps, add `FUNCTION Start() AS VOID`; for .NET 8+ test projects, add `<GenerateProgramFile>false</GenerateProgramFile>` and a stub `FUNCTION Start() AS VOID`. |
| `error XS0117` / `XS0246` on `obj.Member` | `AllowDot` is `false` (default in non-Core dialects). | Use `:` for instance members (`obj:Member`), or check project's `AllowDot` setting. |
| `error XS0103` / `XS0246` on a valid-looking property/variable name like `Date`, `Class`, `Object` | Unescaped X# keyword used as an identifier. | Escape with `@@` (e.g., `@@Date`, `@@Object`). |
| `error XS0718: 'Functions': static types cannot be used as type arguments` | Passing X#'s generated static `Functions` class to a generic such as `WebApplicationFactory<Functions>`. | Declare a non-static marker class (`PUBLIC CLASS ApiMarker END CLASS`) and pass `ApiMarker` instead. |
| `error XS0103` on `ApplicationConfiguration` or `XS0534` on `[JsonSerializable]` | C#-targeted Roslyn source generators do not emit into pure `.xsproj` builds. | Use pure-X# runtime equivalents (`Application.SetHighDpiMode(...)` + `EnableVisualStyles()`, standard `JsonSerializer`, `Regex{"...", RegexOptions.Compiled}`). |
| `error MC1000` in `Microsoft.WinFX.targets` (`MarkupCompilePass1`) on `net8.0-windows` WPF | CoreCLR `dotnet build` cannot load the .NET Framework `X#` `CodeDomProvider` for `.xaml` `x:Class` codegen. | Build `.NET 8+` CLI WPF windows in pure X# code (or `XamlReader.Parse(...)`) or use WinForms; see [modern-dotnet-patterns.md](modern-dotnet-patterns.md#modern-desktop-ui-winforms-and-wpf-on-net80-windows). |
| `warning XS8669` in `*.designer.prg` | Roslyn treats `*.designer.prg` as generated code where `?` nullable annotations require an explicit directive. | Add `#nullable enable` at the top of the `*.designer.prg` file. |
| `error XS0108` / `XS0115` on derived methods/properties | Missing `VIRTUAL` on base member or missing `OVERRIDE`/`NEW` on derived member (note X# methods are non-virtual unless `/vo3+`). | Add `VIRTUAL` on base and `OVERRIDE` (or `NEW`) on derived. |
| `EXIT` inside `SWITCH` error | Used `EXIT` like C# `break;` inside a `SWITCH` `CASE`. | Remove `EXIT`; X# `SWITCH` auto-breaks every non-empty `CASE`. |
| Backslash sequences like `"\n"` or `"\t"` printed literally | Plain `"..."` strings in X# do not interpret backslash escapes. | Prefix with `e` (`e"a\nb"`) or `ie`/`ei` (`ie"a\n{x}"`). |
| `i"{obj:Prop}"` silently prints the type name of `obj` (or `XS9002` on `{(obj:Prop)}`) | With `AllowDot=true` (Core default), single `:` inside `{...}` splits a format specifier instead of accessing a member. | Use `{obj.Prop}` (under `AllowDot=true`) or extract `VAR p := obj:Prop` into a local variable before interpolating; use `::` for format specifiers (`i"{val::F2}"`). |
| Format error in `i"{val:F2}"` | Single `:` parsed as member access when `AllowDot=false`. | Use double colon `::`: `i"{val::F2}"`. |
| `IndexOutOfRangeException` on `arr[0]` or off-by-one loops | `AZ=false` (1-based arrays) vs `AZ=true` (0-based arrays). | Inspect `<AZ>` (or `__ARRAYBASE__`) in `.xsproj` and adjust indexing or use `FOREACH`. |
| `NotSupportedException` / unknown codepage when opening DBF on .NET 8+ | Legacy ANSI/OEM encodings are not registered by default on modern .NET. | Call `System.Text.Encoding.RegisterProvider(System.Text.CodePagesEncodingProvider.Instance)` at startup. |
| Unexpected `=` string match (`"ABC" = "A"` is `TRUE`) | Non-Core dialect single `=` string prefix matching when `SetExact()` is `FALSE`. | Use `==` for exact string equality. |
| Spurious "Include file not found" on an existing `.xh`, or `XS9xxx` native resource BOM warning | Non-UTF-8 encoding on `.xh` include files (known compiler issue), or a UTF-8 BOM in `.rc`/resource includes. | Re-save `.xh` headers as UTF-8; remove UTF-8 BOMs from native `.rc` resource files. |
| `warning XS9073` + runtime `EG_NOVAR` on UDC helpers (`__SqlResolveName`, `__Vfp*`) | Version skew between installed X# compiler standard headers (`VfpDefs.xh`/`XSharpDefs.xh`) and an older pinned `XSharp.VFP`/`XSharp.RT` package while `Undeclared=true`. | Align the `XSharp.VFP`/`XSharp.RT` runtime package version with the installed X# compiler version, and inspect expanded code with `-p:PPO=true`. |

## Compiler-generated classes and startup hooks

When reading stack traces, inspecting IL (e.g., ILSpy), using reflection, or calling X# from C#, expect these compiler-synthesized symbols:

| Emitted symbol | Meaning and practical impact |
|---|---|
| `<Namespace>.Functions` (or `<AssemblyName>.Functions`, `.` → `_`) | Static class holding public top-level `FUNCTION`, `PROCEDURE`, `GLOBAL`, and `DEFINE` declarations. Cannot be used as a generic type argument (`XS0718`). |
| `Functions$<FileName>$` | Per-file static class holding file-scoped `STATIC FUNCTION`, `STATIC GLOBAL`, and `STATIC DEFINE` declarations (invisible outside that `.prg`). |
| `Functions.$Init1`..`$Init3`, `$Exit`, `<Module>.$AppInit()`, `<Module>.$AppExit()`, `<Module>.RunInitProcs()` | Synthesized startup/shutdown wiring for `INIT1`/`INIT2`/`INIT3`/`EXIT` procedures across referenced X# assemblies (and dynamically loaded assemblies via `XSharpLoadLibrary()`). **Caveat**: A C# host executable does **not** emit `<Module>.$AppInit()`, so X# libraries used from C# should not rely on implicit `INIT` procedures. |
| `Xs$PSZLiteralsTable` / `Xs$SymbolTable` | Static tables caching `PSZ(_CAST, "...")` pointers (process lifetime) and literal `#Symbol` entries. |

## Systematic debugging workflow

1. **Classify the failure**: lexing/parsing (`XS9xxx`), binding/type checking (`XS0xxx`), MSBuild/restore configuration, missing assembly/NuGet package, runtime exception, xBase runtime state (`SetExact`, `SetDateFormat`, work area), or native interop.
2. **Read the first diagnostic and inspect the effective build arguments**:
   - Check `<OutputName>.rsp` in `obj/<Config>/<Tfm>/` (or `%TEMP%\LastXSharpResponseFile.Rsp`) to see the exact switches passed to `xsc`.
   - For preprocessor/UDC problems, build with `dotnet build -p:PPO=true` and read the generated `.ppo` file.
   - To rule out stale shared compiler server state during parallel/mixed-casing builds, test with `dotnet build -p:UseSharedCompilation=false`.
3. **Isolate**: Reduce tricky compiler or runtime issues to a minimal `.xsproj` preserving `<Dialect>`, `<TargetFramework>`, and active options, then run `dotnet build` / `dotnet test` and capture the exact command and output.

## `.NET` runtime behavior for X# applications (CoreCLR vs .NET Framework)

When running X# applications on modern `.NET 8/9/10+` (CoreCLR) or migrating from `.NET Framework 4.x`, account for these runtime behaviors:

- **`RuntimeState` and `Workareas` are `ThreadLocal` (critical `ASYNC` / ASP.NET Core trap)**:
  - In `XSharp.Core`, `XSharp.RuntimeState` stores per-thread settings (`SetExact`, `SetDateFormat`, `SetDeleted`, `SetCollation`, etc.) and open DBF `Workareas` in a `ThreadLocal<RuntimeState>` that clones the initial state when each OS thread first accesses it.
  - Across `AWAIT` boundaries in ASP.NET Core or `Task.Run`, execution can resume on a **different ThreadPool thread** with different `SET` settings or an empty workarea table. Never hold open DBF workareas or rely on temporary `SetExact()`/`SetDateFormat()` mutations across `AWAIT` points—run RDD work synchronously on an isolated scope/dedicated thread, use VFP `DataSession` isolation, or use async ADO.NET / EF Core.
- **`RuntimeState.Dialect` detection under C# hosts and `dotnet test`**:
  - `RuntimeState` auto-detects the active dialect from `[XSharp.Internal.CompilerVersionAttribute]` on **`Assembly.GetEntryAssembly()`**.
  - When a runtime-backed X# library (`VO`, `FoxPro`, `XPP`, `Harbour`) is hosted inside a **C# executable** or **`dotnet test` (`testhost`)**, the entry assembly does not carry that X# dialect attribute. Set `XSharp.RuntimeState.Dialect := XSharp.XSharpDialect.FoxPro` (or `VO`/`XPP`) explicitly during host/test startup whenever dialect-sensitive runtime behavior matters.
- **No GAC on `.NET 8+`**: Modern .NET does not load assemblies from the Global Assembly Cache. Deploy all runtime packages (`XSharp.Core`, `XSharp.RT`, `XSharp.MacroCompiler`, dialect DLLs) and native libraries side-by-side via NuGet / `dotnet publish`.
- **Codepages and non-Windows defaults**: `XSharp.Core` registers `CodePagesEncodingProvider.Instance` inside `RuntimeState`'s static constructor on `.NET 5+`, but pure-`Core` apps (or code reading ANSI/OEM files before touching `RuntimeState`) must call `Encoding.RegisterProvider(CodePagesEncodingProvider.Instance)` explicitly. On Linux/macOS (`!RuntimeState.RunningOnWindows`), `RuntimeState` defaults to DOS codepage `437`, Win codepage `1252`, and `CollationMode.Unicode`.
- **GC, finalizers, and `AppDomain` changes**:
  - `DESTRUCTOR()` / `Axit()` runs non-deterministically on the GC finalizer thread—never touch WinForms/VOSDK UI handles in a finalizer; implement `IDisposable` (`USING VAR`) instead and avoid `GC.Collect()`/`CollectForced()` in hot paths.
  - `.NET 8+` runs in a single `AppDomain` (no `AppDomain.CreateDomain` sandboxes); use `System.Runtime.Loader.AssemblyLoadContext` for dynamic plugin loading/unloading.
- **Globalization (ICU vs NLS)**: Modern `.NET` uses ICU by default (instead of legacy Windows NLS), which can subtly change culture-sensitive string sorting (`"a" < "b"`) and date/number formatting—use `StringComparison.Ordinal` and `CultureInfo.InvariantCulture` for keys, protocols, and serialized formats.
- **Single-file, ReadyToRun, Trimming, and NativeAOT**:
  - Under `<PublishSingleFile>true</PublishSingleFile>`, `Assembly.Location` returns an empty string—resolve adjacent config/DBF/INI files via `AppContext.BaseDirectory`.
  - `<PublishReadyToRun>true</PublishReadyToRun>` (R2R) safely accelerates cold startup for pure-Core deployments, whereas IL trimming and NativeAOT conflict with late binding (`/lb`), macro compilation (`MCompile`/`&`), `Send()`/`CreateInstance()`, and dynamic RDD loading.

## Deployment and publishing checks

- **Pure Core apps**: Deploy like standard .NET apps (`dotnet publish -c Release`), requiring only the target .NET runtime (or self-contained RID publish). No X# runtime DLLs are needed unless referenced. Compiled pure-Core (and `.NET 8+` `XSharp.RT`-backed) assemblies run cross-platform on Linux/macOS/containers, though **building** `.xsproj` requires an environment with the X# compiler/MSBuild targets installed (see [projects-and-builds.md](projects-and-builds.md)).
- **Runtime-backed dialects (`XBaseNet`, VO, VFP, XPP, Harbour, Vulcan)**: Ensure the matching X# 3 NuGet runtime packages (`XSharp.RT`, `XSharp.VO`, `XSharp.VFP`, etc.) are packaged cleanly—do not ship repository-local paths or GAC-only assumptions.
- **Trimming / NativeAOT caution**: Avoid IL trimming or NativeAOT for code relying on late binding (`/lb`), macro compilation (`MCompile`/`&`), `Send()`/`CreateInstance()` reflection, or dynamic RDD loading unless explicitly tested end-to-end.
- **Platform & native dependencies**: Validate native Win32 DLLs, VOSDK GUI/resources, `XSharp.VFP.UI`, database providers (ODBC/OLE DB/SQLite/ADS), and DBF/index/memo data files in a clean target environment.
- **Runtime debug hooks**: `AltD()` compiles to a debugger break when a debugger is attached; `XSharp.RT` also provides runtime debug/error helpers (`ErrorBlock()`, `ProcName()`, `ProcLine()`). A successful CLI build does not guarantee IDE debugger attachment.
