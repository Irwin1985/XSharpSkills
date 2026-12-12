---
name: xsharp
description: Help write, understand, modernize, port, and debug X# application code on .NET 8/9/10+ and .NET Framework. Use when working with modern Core X# 3.x, XBaseNet, VO, Visual FoxPro, Vulcan, Xbase++, or Harbour dialects, SDK-style .xsproj projects, ASP.NET Core/EF Core/WinForms/WPF/xUnit in X#, or X# build and runtime issues.
---

# X# application development

Use this skill for X# application code, modern .NET workflows, legacy modernization, porting, and project-level diagnostics. For changes to the X# compiler, runtime repository, Visual Studio integration, or build tools themselves, follow the compiler repository's contributor instructions instead.

## Workflow

1. **Inspect project context first**: Read the `.xsproj` (plus `Directory.Build.props`, `.editorconfig`, and nearby `.prg` files) to confirm `<Dialect>`, `<TargetFramework>`, compiler options (`AZ`, `AllowDot`, `NamedArgs`, `ModernSyntax`, `Nullable`, `VO*`, `FOX*`, `XPP1`), and references. If ambiguous, state your assumption clearly.
2. **Distinguish existing vs new projects**: Preserve the active dialect and switches on existing codebases—never silently rewrite between dialects or flip project options. For **greenfield modern .NET projects**, default to `<Dialect>Core</Dialect>` with the pure-X# modern `.xsproj` profile in [modern-dotnet-patterns.md](references/modern-dotnet-patterns.md).
3. **Write idiomatic X# 3.x**: Use modern X# constructs (`NAMESPACE`, `GLOBAL USING`, `RECORD`, primary constructors, `USING VAR`, `FOREACH AWAIT`, `IS NOT NULL`, `SWITCH` patterns, extension methods, `System.Text.Json`) where the project targets modern .NET and X# 3.x.
4. **Verify with `dotnet` CLI**: For SDK-style `.xsproj` projects, prefer `dotnet restore`, `dotnet build`, `dotnet run`, and `dotnet test` when the .NET SDK and X# build targets are installed. Separate compilation success from runtime verification.
5. **State compatibility limits**: Never assume syntax acceptance proves runtime equivalence across xBase dialects or native/UI libraries.

## Essential X# rules (read first if new to X#)

- **Line-oriented blocks & `;` continuation**: Blocks end with `END CLASS`, `END METHOD`, `ENDIF`, `NEXT`, `END SWITCH`, etc. (not `{ }`). Put a trailing **`;`** to continue a line—**mandatory on standalone `[Attribute];` lines**, multiline fluent chains, and LINQ queries.
- **Assignment & equality**: Assign with `:=`, compare with `==` / `!=`. Avoid single `=` for assignment (and in non-Core dialects, `=` on strings does `SetExact()` prefix matching).
- **Member access & construction**: Instance members always accept `:` (`obj:Method()`, `SELF:Prop`); `.` works on static members/namespaces and on instance members when `AllowDot=true`. Construct with `TypeName{args}` (no `new` keyword).
- **Visibility, casing & escaping**: Default visibility is **`PUBLIC`** (specify `PRIVATE`/`PROTECT`/`INTERNAL` explicitly). Identifiers are case-insensitive unless `/cs+` (avoid locals like `host`/`file` shadowing `Host`/`File`). Escape keywords and xBase type tokens (`date`, `next`, `end`, `array`) with **`@@`** (not `@`).
- **Strings, interpolation & ranges**: Plain `"..."` strings do **not** escape backslashes—use `e"..."` or `ie"..."` for `\n`/`\t`. Interpolated format specifiers use **`::`** (`i"{val::F2}"`); never put single `:` member access inside `i"..."` under `AllowDot=true`. Put spaces around `..` after integer literals (`arr[1 .. 4]`).
- **Operators, arrays & `SWITCH`**: Binary `~` is bitwise XOR (`^`/`**` is exponentiation). Array base depends on `AZ` (`AZ=true` is 0-based; `AZ=false` is 1-based). `SWITCH` auto-breaks every non-empty `CASE`—never write `EXIT` inside `SWITCH`.

## References

### Start here and modern X# language
- [csharp-to-xsharp.md](references/csharp-to-xsharp.md) — **Read first if you know C#/.NET**: Rosetta table, top 16 pitfalls, `@@` keyword escaping, and pure-X# Roslyn capability matrix.
- [basics.md](references/basics.md) — Entry points, namespaces, imports (`GLOBAL::`), built-in types, literals, variables, arrays/`Span<T>`, control flow, and `TRY`/`CATCH`.
- [types-and-members.md](references/types-and-members.md) — `RECORD`, primary constructors, classes, structs, interfaces (`STATIC ABSTRACT`), modifiers, properties, indexers, extension methods (`SELF`), events, `[Attribute];`, operators, and XML docs.
- [expressions-and-calls.md](references/expressions-and-calls.md) — Operator precedence, pattern checks (`IS [NOT]`, `ASTYPE`), nullability (`?`, `?:`, `??`, `??=`), ranges/indices, parameters (`OUT VAR`/`OUT NULL`), local functions, and tuples.
- [advanced.md](references/advanced.md) — Generics, delegates/lambdas vs codeblocks, `ASYNC`/`AWAIT`, `FOREACH AWAIT`, `BEGIN USING AWAIT`, LINQ, `YIELD`, `USING VAR`, scoped blocks, `WITH`, and scripting (`xsi`, `XSharpScript`, `ExecScript`).
- [language-core.md](references/language-core.md) — Grammar coverage map across all language references.

### Modern .NET projects, apps, and modernization
- [modern-dotnet-patterns.md](references/modern-dotnet-patterns.md) — Pure-X# greenfield `.xsproj` profile, ASP.NET Core, Hosted Services/DI/Logging/`HttpClient`, EF Core, `System.Text.Json`, xUnit/`NSubstitute`/`WebApplicationFactory`, WinForms/WPF on `net8.0-windows`, and C# ↔ X# `ProjectReference` interop.
- [modernizing-legacy-code.md](references/modernizing-legacy-code.md) — 3-stage playbook for upgrading legacy `.xsproj`/VO/VFP/Vulcan code to SDK-style `.NET 8+` (including `AZ` audit and safe before→after refactorings).
- [projects-and-builds.md](references/projects-and-builds.md) — SDK-style `.xsproj` layouts, template discovery (`dotnet new list xs`), `dotnet` CLI / CI / Docker / `dotnet pack`, `Directory.Build.props`, all 12 X# `.editorconfig` properties, and Roslyn analyzers.
- [compiler-options.md](references/compiler-options.md) — Complete MSBuild property and `xsc` switch reference (modern, diagnostics, and VO/FoxPro/XPP compatibility) plus `#pragma` directives.
- [preprocessor-and-commands.md](references/preprocessor-and-commands.md) — Preprocessor directives, built-in macros (`__XSHARP3__`, `__DIALECT_*__`, `__ARRAYBASE__`), UDC commands, and `/ppo` expansion.
- [deployment-and-debugging.md](references/deployment-and-debugging.md) — Common `XSxxxx` compiler diagnostics & fixes, compiler-generated classes/`INIT` hooks, `.NET` runtime / `ThreadLocal` `RuntimeState` behavior, `.rsp`/`.ppo` triage, and `dotnet publish` / cross-platform / AOT cautions.
- [performance-and-optimization.md](references/performance-and-optimization.md) — X# & .NET optimization levers: eliminating `/lb`, `USUAL`, `CLIPPER`, `/vo3`, `/fox2` hot-path costs, `Span<T>`/`ArrayPool<T>`/`IN` structs, RDD indexing (no Rushmore yet), and profiling.

### Dialects, runtime, data, and native interop
- [dialects.md](references/dialects.md) — 7-dialect comparison matrix (`Core`, `XBaseNet`, `VO`, `Vulcan`, `FoxPro`, `XPP`, `Harbour`) and dialect selection guidance.
- [common-runtime.md](references/common-runtime.md) — X# 3 NuGet packages, modern .NET vs `XSharp.RT` APIs, `RuntimeState` settings, `ErrorBlock()`, and shared runtime source starting points.
- [data-access.md](references/data-access.md) — Modern ADO.NET/Dapper/EF Core, DBF/RDD drivers (`CodePagesEncodingProvider` on .NET 8+), workarea events (`CoreDb.Notify`/`IDbNotify`), `XSharp.Data`, `XSharp.SQLRdd`, and VOSDK `DBServer`.
- [interop-and-unsafe.md](references/interop-and-unsafe.md) — Modern `[DllImport]` / `EXTERN`, `BEGIN UNSAFE`/`FIXED`, Windows COM automation (`DYNAMIC`), `PTR`/`NINT`, and legacy VO `_DLL` / `PSZ` / FoxPro `DECLARE`.
- [vo.md](references/vo.md) — Visual Objects types (`USUAL`, `ARRAY`, `CODEBLOCK`), `CLIPPER`/`Send`/`ErrorBlock`, locale, DBF work areas, and VOSDK/porting patterns.
- [foxpro-vfp.md](references/foxpro-vfp.md) — Visual FoxPro `DEFINE CLASS`, `/fox3`, cursors/SQL (`CREATE CURSOR`/`SELECT`/`SCAN`), `TRY/CATCH`, `DataSession`, `XSharp.VFP`, and `XSharp.VFP.UI`.
- [xpp-and-harbour.md](references/xpp-and-harbour.md) — Xbase++ (`CLASS ... FROM ... ENDCLASS`, `EXPORTED:`, `INLINE METHOD`, `::`, `SYNC`, `Main()`, `XSharp.XPP`) and Harbour (`XSharp.Harbour`) syntax and runtime notes.

### Evidence and skill maintenance
- [source-evidence-index.md](references/source-evidence-index.md) — How to verify syntax and runtime claims against an optional local X# checkout or official docs (<https://www.xsharp.eu/help>).
- [maintenance-checklist.md](references/maintenance-checklist.md) — Checklist for keeping this skill accurate and portable.
