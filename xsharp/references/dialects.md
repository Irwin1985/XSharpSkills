# X# dialects and compatibility

X# supports seven compiler dialects: **Core**, **XBaseNet**, **VO**, **Vulcan**, **FoxPro**, **XPP** (Xbase++), and **Harbour**. Always confirm `<Dialect>` in the project's `.xsproj` and inspect nearby source files before editing—never guess the dialect from `.prg` file extensions alone.

## Which dialect should I choose?

- **New modern .NET projects (pure .NET, zero xBase runtime)**: Use **`Core`** (see [modern-dotnet-patterns.md](modern-dotnet-patterns.md) for the recommended `.xsproj` profile).
- **Modernized .NET projects that still need xBase types or RDDs** (`USUAL`, `DATE`, `ARRAY`, DBFs) without legacy memvars, `&&` comments, or single-quoted strings: Consider **`XBaseNet`** (introduced in X# 3.1) with `XSharp.RT`.
- **Maintaining or porting legacy xBase applications**: Keep the project's existing dialect (`VO`, `FoxPro`, `XPP`, `Harbour`, or `Vulcan`) and compiler flags intact.

## Seven-dialect comparison matrix

Grounded in the X# 3.1 compiler (`Dialect.cs` and `DifferencesBetweenDialects.md`):

| Feature / default rule | `Core` | `XBaseNet` | `VO` | `Vulcan` | `FoxPro` | `XPP` | `Harbour` |
|---|---|---|---|---|---|---|---|
| Requires X# runtime (`XSharp.RT`) | No | Yes | Yes | Yes | Yes | Yes | Yes |
| xBase types (`USUAL`, `ARRAY`, `DATE`, `SYMBOL`, `CODEBLOCK`, `FLOAT`, `CURRENCY`, `BINARY`, `PSZ`) | No | Yes | Yes | Yes | Yes | Yes | Yes |
| Default `.` allowed for instance members (`AllowDot`) | Yes | No | No | No | Yes | No | No |
| Single-quoted `'...'` strings (vs `CHAR` literal) | `CHAR` only | `CHAR` only | String | `CHAR` only | String | String | String |
| `&&` as single-line comment (vs logical AND) | `&&` = AND | `&&` = AND | Comment | `&&` = AND | Comment | Comment | Comment |
| 4-letter keyword abbreviations | No | No | Yes | No | Yes | No* | Yes |
| Memory variables (`MEMVAR`/`PUBLIC`/`PRIVATE`, requires `/memvar`) | No | No | Yes | No | Yes | Yes | Yes |
| Late binding on `[LateBinding]` types | No | Yes | Opt (`/lb`) | Opt (`/lb`) | Yes | Yes | Opt (`/lb`) |
| `VOSTRUCT` / `UNION` | No | No | Yes | Yes | No | No | No |
| Dedicated class syntax & dialect features | — | — | `ACCESS`/`ASSIGN`, `CLIPPER` | VO-like | `DEFINE CLASS`, `LPARAMETERS`, top-level stmts, `TEXT..ENDTEXT`, `/fox3` | `CLASS..FROM..ENDCLASS`, `INLINE METHOD` | Harbour functions/headers |

\* `Dialect.cs` disables 4-letter abbreviations for `XPP` in X# 3.1; verify against the target project's compiler version if maintaining older XPP code. In Core, `AllowDot`, `NamedArgs`, and `AZ` can still be set explicitly in `.xsproj`.

## Working with dialects safely

- **Preserve the active dialect and switches** when editing existing code. Do not silently rewrite dialect-specific syntax or flip options (`AZ`, `VO*`, `FOX*`, `AllowDot`, `LB`, `MemVar`).
- **Syntax acceptance != runtime equivalence**: A construct accepted by the compiler can still differ in runtime behavior from the original product (Visual Objects, Visual FoxPro, Xbase++, Harbour). Verify against the project's referenced X# runtime assembly and tests.
- **Porting**: Treat automated exporters (`VOXporter`, `VFPXporter`, `XPorter`) as starting points; compile, inspect generated settings, and test runtime behavior.
- **No BYOR in X# 3**: Bring Your Own Runtime (mapping `USUAL`/`ARRAY` directly to Vulcan runtime DLLs) was removed in X# 3.0; non-Core dialects compile against `XSharp.Core` and `XSharp.RT`.

## Dialect runtime starting points

- **Core**: Pure .NET—no X# runtime dependency required (you may optionally reference `XSharp.Core` or `XSharp.RT` if calling specific helpers).
- **XBaseNet**: Uses `XSharp.RT` (and `XSharp.Core`) for xBase types, RDDs, and `[LateBinding]` support while keeping modern lexical rules (no memvars, no `&&` comments, `'a'` is `CHAR`).
- **VO**: Uses `XSharp.VO` (and optionally `XSharp.VOSDK` on `net47` or `XSharp.VOSDKTyped` for ported frameworks). See [vo.md](vo.md).
- **FoxPro / VFP**: Uses `XSharp.VFP` (and `XSharp.VFP.UI` for forms/controls). See [foxpro-vfp.md](foxpro-vfp.md).
- **XPP (Xbase++)**: Uses `XSharp.XPP` for Xbase++ classes, database, internationalization, and string APIs. See [xpp-and-harbour.md](xpp-and-harbour.md).
- **Harbour**: Uses `XSharp.RT` (and optionally `XSharp.Harbour` for Harbour-specific compatibility helpers); do not assume full library parity without checking tests. See [xpp-and-harbour.md](xpp-and-harbour.md).
- **Vulcan**: Legacy dialect common in shared runtime test suites; check test project settings (such as `AZ=false` and `VO13`–`VO15`) before reusing fragments.
- **NuGet package map & modernization**: See [common-runtime.md](common-runtime.md) for X# 3 NuGet packages and [modernizing-legacy-code.md](modernizing-legacy-code.md) for upgrading legacy projects to SDK-style `.NET 8+`.

Official documentation: <https://www.xsharp.eu/help>
