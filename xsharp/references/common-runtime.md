# X# runtime packages and common xBase APIs

Resolve symbols in the active project before adding or changing packages. Inspect `<TargetFramework>`, `<Dialect>`, `<PackageReference>`, `<ProjectReference>`, and imported `.props`/`.targets` in the `.xsproj` first.

## X# 3 NuGet packages

X# 3 ships official runtime NuGet packages targeting both **.NET Framework 4.7 (`net47`)** and **.NET 8.0 (`net8.0` and newer)** (except `XSharp.VOSDK`, which is `net47` only):

| NuGet package | Included assemblies | Depends on | Typical use |
|---|---|---|---|
| *(none)* | — | — | Pure **Core** dialect .NET apps need no X# runtime packages at all. |
| `XSharp.Core` | `XSharp.Core.dll` | *(none)* | Core compiler support attributes, runtime state basics, and helper interfaces. |
| `XSharp.RT` | `XSharp.RT.dll`, `XSharp.RT.Debugger.dll`, `XSharp.MacroCompiler.dll`, `XSharp.Data.dll`, `XSharp.RDD.dll` | `XSharp.Core` | Common xBase types (`USUAL`, `ARRAY`, `DATE`, `FLOAT`, `CURRENCY`, `SYMBOL`, `CODEBLOCK`, `BINARY`, `PSZ`), functions, macros, SQL/DataTable helpers, and DBF RDD engine. Required by all non-Core dialects (`XBaseNet`, VO, VFP, XPP, Harbour, Vulcan). |
| `XSharp.VO` | `XSharp.VO.dll` | `XSharp.RT` | Visual Objects dialect compatibility functions and OOP helpers. |
| `XSharp.VFP` | `XSharp.VFP.dll` | `XSharp.RT` | Visual FoxPro dialect runtime functions, commands, cursors, and classes. |
| `XSharp.XPP` | `XSharp.XPP.dll` | `XSharp.RT` | Xbase++ dialect runtime classes (`Abstract`, `DataObject`, `ClassObject`) and compatibility functions. |
| `XSharp.Harbour` | `XSharp.Harbour.dll` | `XSharp.RT` | Lightweight Harbour compatibility helpers (`Hb_ADel`, `Hb_AIns`, `InitHarbour`). |
| `XSharp.VOSDK` | `VOConsoleClasses`, `VOSystemClasses`, `VORDDClasses`, `VOGUIClasses`, `VOSQLClasses`, `VOInternetClasses`, `VOWin32APILibrary`, `VOReportClasses` | `XSharp.VO` | Ported untyped VO application frameworks (**.NET Framework 4.7 only**). |
| `XSharp.VOSDKTyped` | `XSharp.VOConsoleClasses`, `XSharp.VOSystemClasses`, `XSharp.VORDDClasses`, `XSharp.VOSQLClasses` | `XSharp.VO` | Typed VOSDK class libraries. |

Additional specialized libraries in the X# ecosystem include `XSharp.VFP.UI` (Visual FoxPro forms/controls UI layer), `XSharp.SQLRdd` (SQL-backed RDD driver), and `XSharp.MacroCompiler.Full` (Roslyn-backed macro compiler). Exact package names and versions can vary across releases; match the version pinned in the project or verify available packages in the configured NuGet feeds.

## UI, GUI, and legacy compatibility layers

Choose the UI/compatibility layer based on target platform and whether you are building greenfield vs porting:

| UI / compatibility layer | Target frameworks & OS | Best fit & constraints |
|---|---|---|
| **ASP.NET Core** (Web API / web UI) | `net8.0+`, cross-platform | Recommended for web backends, services, and cross-platform UIs (pure `Core`). |
| **Windows Forms** (`UseWindowsForms=true`) | `net8.0-windows` (or `net472`), Windows | Cleanest modern Windows desktop path in pure X# (`dotnet build` supported; initialize DPI/visual styles explicitly—no C# `ApplicationConfiguration`). |
| **WPF** (`UseWPF=true`, pure X# code / `XamlReader`) | `net8.0-windows`, Windows | Supported in pure X# code; avoid compiled `x:Class` `.xaml` under `dotnet build` on `.NET 8+` (`MC1000`). |
| **`XSharp.VOSDK`** (`VOGUIClasses`, `VOReportClasses`, etc.) | **`net47` / `net472` only**, Windows | Untyped Visual Objects GUI/window/dialog/menu compatibility layer for `VOXporter` apps. |
| **`XSharp.VOSDKTyped`** | `net47` and `net8.0` | Typed VOSDK Console/System/RDD/SQL libraries (does **not** bundle `VOGUIClasses`). |
| **`XSharp.VFP.UI`** | Windows desktop | Visual FoxPro `Form`/`FormSet`/`Grid`/`PageFrame`/menu/`CursorAdapter` compatibility layer (separate from `XSharp.VFP`; actively evolving). |

### Resolution and troubleshooting order

When diagnosing a missing or unexpected runtime API, check in this order:
1. Application call sites and active `USING` / `GLOBAL USING` / `<ImplicitUsings>` / `INS` settings.
2. Project `<PackageReference>`, `<ProjectReference>`, `<TargetFramework>`, and `<Dialect>`.
3. Matching dialect guide ([vo.md](vo.md), [foxpro-vfp.md](foxpro-vfp.md), [xpp-and-harbour.md](xpp-and-harbour.md)) and the API notes below.
4. Official X# documentation (<https://www.xsharp.eu/help>) or local source/tests when available ([source-evidence-index.md](source-evidence-index.md)).

Remember: a compiler test proves syntax or binding acceptance, whereas runtime implementation and runtime tests establish execution behavior.

## Modern .NET vs xBase runtime APIs

Shared xBase runtime functions live in `XSharp.RT` (used in non-Core dialects: `XBaseNet`, VO, VFP, XPP, Harbour, Vulcan) and often depend on thread/process state in `XSharp.RuntimeState`. In **modern Core** code, prefer standard .NET BCL APIs—they have zero global runtime state, full nullable annotations, and predictable cross-platform semantics:

| Task | Modern .NET (Core / new code) | Legacy xBase (`XSharp.RT`) |
|---|---|---|
| String formatting & trimming | `i"{val::F2}"`, `s:Trim()`, `s:Substring(...)`, `s:IndexOf(...)` | `Transform()`, `Str()`, `AllTrim()`, `SubStr()`, `At()` |
| Dates & currency | `DateTime`, `DateOnly`, `DateTimeOffset`, `DECIMAL` | `DATE`, `CToD()`, `DToC()`, `SetDateFormat()`, `SetEpoch()`, `CURRENCY` |
| File I/O | `System.IO.File`, `StreamReader`, `FileStream` | `FOpen()`, `FRead()`, `FWrite()`, `FClose()` (xBase integer handles) |
| Dynamic dispatch / callbacks | Interfaces, generics, `{ x => ... }` lambdas (`Func<>`/`Action<>`) | `CODEBLOCK` (`{|x| ...}`), `Eval()`, `MCompile()`, `MExec()`, `Send()` |
| Error handling | `TRY` / `CATCH` / `FINALLY` / `THROW` | `ErrorBlock()`, `BEGIN SEQUENCE` / `RECOVER` |

When maintaining existing xBase code, **do not blindly substitute .NET APIs** without checking formatting, rounding, encoding, and `RuntimeState` dependencies below.

## Common `XSharp.RT` behaviors and traps

### Strings, conversions, and numbers
- Common legacy functions: `Transform`, `Str`, `StrZero`, `Str3`, `Asc`, `Chr`, `SubStr`, `At`, `AllTrim`, `PadR`/`PadL`, `Descend`, `Val`.
- `AsString()` converts xBase values including symbols and pointers. Cast `USUAL` explicitly before passing to typed .NET APIs.
- `Str()`, `Val()`, and `Transform()` depend on runtime settings (decimal count, decimal separator, fixed width, digit grouping; note X# 3.1 fixed `usCulture` so Windows user locale overrides don't corrupt numeric conversions).
- `SetExact()` changes single-`=` string comparison behavior (prefix match when `FALSE`). Always save and restore its previous value around temporary changes in a `TRY ... FINALLY`.
- `SetCollation()` controls relational string comparisons (`<`, `<=`, `>`, `>=`) when `/vo13+` is enabled (`Clipper`, `Windows`, `Unicode`, or `Ordinal`—`Ordinal` is fastest).

### Dates and currency
- `CToD()` and `DToC()` depend on `SetDateFormat()` (and `SetCentury()` / `SetDateCountry()`).
- `SetEpoch()` controls the pivot year for two-digit years.
- `CURRENCY` values have fixed-scale rounding semantics; check conversion boundaries when interoperating with `.NET` `DECIMAL` or `REAL8`.
- Always save and restore temporary date/numeric settings in `FINALLY` blocks; see [vo.md](vo.md#dates-locale-and-legacy-apis) for a save/restore example.

### Files, memory, macros, symbols, and codeblocks
- xBase file functions (`FOpen`, `FCreate`, `FRead`, `FWrite`, `FSeek`, `FClose`) use `XSharp.Core` managed `FileStream` tables and `FError()` status codes rather than .NET `FileStream` exceptions. **Important VO migration difference**: unlike original VO, the `IntPtr` handle returned by `FOpen()`/`FCreate()` is an internal table key—**not** a Win32 OS file handle—so never pass it to Win32 P/Invoke APIs.
- Unmanaged static memory (`MemAlloc`/`MemFree`) uses `Marshal.AllocHGlobal` with guard blocks; unlike original VO, closing a memory group does not automatically free its blocks. Use `MemTrace(TRUE)` and `MemWalk(callback)` (where `callback` is `FUNCTION Walker(pMem AS PTR, nSize AS DWORD) AS LOGIC`) to audit unreleased allocations.
- `MCompile()` and `MExec()` (and `&` macro evaluation) compile and execute strings dynamically via `XSharp.MacroCompiler` (fast default, bundled in `XSharp.RT`). If runtime macros require full Roslyn X# syntax beyond the fast macro compiler, reference `XSharp.MacroCompiler.Full` (plus `XSharp.Scripting`/`XSharp.CodeAnalysis`) and register it once at startup with `SetMacroCompiler(TYPEOF(XSharp.MacroCompiler))`. Never pass untrusted input into macro evaluation; custom error handling can be registered via `RuntimeState.MacroCompilerErrorHandler`.
- `ErrorBlock()` gets or replaces the active runtime error handler callback; always restore the previous `CODEBLOCK` in `FINALLY`.
- `#Name` creates a `SYMBOL` literal. A `CODEBLOCK` (`{|x| x + 1}`) is invoked with `Eval(cb, args...)` and inspected with `CParamCount(cb)`. In X# 3.1, nested codeblocks in macro scripts can access surrounding locals. See [advanced.md](advanced.md) for `.NET` lambdas vs xBase codeblocks.

## Shared runtime source starting points

When a local X# reference checkout is available, use this index to inspect exact `XSharp.RT` implementations (do not assume every API behaves identically across every dialect):

| Area | Source starting point (`src/Runtime/XSharp.RT/Functions/`) | Check |
|---|---|---|
| Mixed arrays | `Array.prg` | Index base, resize/delete semantics, element type |
| Usual and conversions | `Usual.prg`, `Conversions.prg` | Runtime type, NIL/null distinctions, cast behavior |
| Memory variables | `MemVar.prg`, `MemVarSave.prg` | Scope, aliasing, lifetime, dialect availability |
| File and disk I/O | `File.prg`, `DiskIO.prg` | xBase handles and return/error conventions vs .NET streams |
| Strings and formatting | `String.prg`, `Transform.prg`, `Float.prg` | SET-dependent formatting, encoding, fixed-width behavior |
| Dates and settings | `Date.prg`, `Set.prg` | Date format, epoch, process/thread runtime state |
| Macros and symbols | `Macro.prg`, `Symbol.prg` | Evaluation context and dynamic-input trust |
| Errors and debugging | `Error.prg`, `Debugging.prg` | Active error block and runtime/compiler diagnostics |
| Memory and pointers | `Memory.prg`, `Psz.prg` | Ownership, pinning, allocation and release |

Shared runtime tests live under `src/Runtime/XSharp.RT.Tests` (typically Vulcan dialect with `AZ=false`); dialect-specific behavior is covered in `XSharp.VO.Tests`, `XSharp.VFP.Tests`, `XSharp.XPP.Tests`, and `XSharp.Harbour.Tests`. Check each test project's dialect and compiler properties before adopting its syntax or defaults.
