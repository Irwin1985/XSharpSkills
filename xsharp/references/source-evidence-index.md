# X# source evidence index

Use the target application's `.xsproj`, official X# documentation (<https://www.xsharp.eu/help>), and—when a local X# compiler/runtime checkout is available—the repository paths below to verify uncertain syntax or runtime behavior. A grammar rule proves syntax recognition; a compiler test proves compilation; runtime source and tests prove execution behavior.

| Skill topic | First evidence to inspect |
|---|---|
| Core grammar & syntax rules | `src/Compiler/src/Compiler/XSharpCodeAnalysis/Parser/XSharp.g4`, `XSharpLexer.g4`, `XSharpLexerCode.cs` |
| Roslyn syntax lowering (records, primary ctors, ranges, patterns, async) | `src/Compiler/src/Compiler/XSharpCodeAnalysis/Parser/XSharpTreeTransformationCore.cs` |
| Dialects & default flags (`Core`, `XBaseNet`, `VO`, `FoxPro`, `XPP`, `Harbour`, `Vulcan`) | `src/Compiler/src/Compiler/XSharpCodeAnalysis/CommandLine/Dialect.cs`, `XSharpParseOptions.cs`, `XSharpCommandLineParser.cs` |
| MSBuild properties, SDK targets & global usings | `src/Compiler/src/Compiler/XSharpBuildTask/Xsc.cs`, `XSharp.Core.targets`, `XSharp.CurrentVersion.targets`, `XSharp.GenerateGlobalUsings.targets` |
| Preprocessor & built-in macros | `src/Compiler/src/Compiler/XSharpCodeAnalysis/Preprocessor/XSharpPreprocessor.cs` |
| Compiler regression & feature tests | `src/CompilerTests/Applications/C*` and `R*`, `src/Compiler/src/Compiler/XSTestCodeAnalysis/Tests` |
| Modern SDK project templates | `src/Templates/working/content/p_*` (e.g., `p_consoleapplication`, `p_classlibrarycore`, `p_webmap`, `p_webroute`, `p_xunitclasslibrary`, `p_wpfapplication`, `p_windowsformsapplication`, `p_xppconsole`, `p_harbourconsole`) |
| Language samples | `src/Samples/*/*.xsproj` and `.prg` files |
| Common runtime behavior | `src/Runtime/XSharp.RT/Functions` and `src/Runtime/XSharp.RT.Tests` |
| Dialect runtimes | Matching `XSharp.VO`, `XSharp.VFP`, `XSharp.VFP.UI`, `XSharp.XPP`, or `XSharp.Harbour` source and tests |
| DBF/RDD, workarea events, `XSharp.Data`, & SQL RDD | `src/Runtime/XSharp.Rdd`, `src/Runtime/XSharp.Rdd.Tests`, `src/Runtime/XSharp.Data`, `src/Runtime/XSharp.SQLRdd`, `src/Runtime/XSharp.SQLRdd.Tests` |
| VO frameworks & porting | `src/Runtime/VOSDK`, `src/Runtime/VOSdkTyped`, `src/Samples/VOExporterExamples`, `docs/Porting/` |
| Official Help manual & version history | `docs/Help/Maps/table_of_contents.xml`, `docs/Help/Topics/VersionHistory.xml`, `Nuget-Packages.xml`, `PropPage-Language.xml`, `PropPage-Dialect.xml`, `_EditorConfig-files.xml`, `X-Scripting.xml`, `Runtime-Scripting.xml`, `Workarea-Events.xml`, `new-feat-XBase-class-declarations.xml`, `XSharp_Data.xml`, `Special-classes-generated-by-t.xml`, `Compiler-magic-in-the-startup-code.xml`, `Subsystems-of-the-X-Runtime.xml`, `Known-Issues.xml`, `docs/Compiler/DifferencesBetweenC#andX#.md`, `DifferencesBetweenDialects.md` |

Repository paths and project settings evolve across releases. Never assume a local source checkout exists in a user's environment; keep skill guides self-contained and re-search by symbol if a cited path moves.
