# Preprocessor and xBase commands

X# includes a compile-time preprocessor supporting C-style directives, `#nullable`, `#pragma`, built-in compiler macros, and xBase user-defined commands (`#command` / `#translate`). Preprocessor expansion runs before parsing and can dramatically change what the parser sees.

## Directives

| Directive | Purpose |
|---|---|
| `#define NAME [value]` / `#define F(x) expr` / `#undef NAME` | Defines or removes a preprocessor constant or function-like macro. |
| `#ifdef SYM` / `#ifndef SYM` / `#if expr` / `#else` / `#endif` | Conditional compilation blocks (**no `#elif` / `#elseif`**). |
| `#include "file.xh"` | Inserts header file contents (searches project dir, `IncludePaths` / `/i`, and `INCLUDE` env var). |
| `#pragma options(...)` / `#pragma warnings(...)` / `#pragma warning ...` | File-scoped compiler option and warning controls (see [compiler-options.md](compiler-options.md)). |
| `#nullable enable` / `disable` / `restore` | Controls nullable reference type annotations and warnings per file/region. |
| `#region label` / `#endregion` | Collapsible editor code regions. |
| `#warning msg` / `#error msg` / `#stdout msg` | Emits a compile-time warning, error, or stdout diagnostic message. |
| `#line ...` | Adjusts reported source line/file mapping (used by code generators). |
| `#command` / `#xcommand` / `#ycommand` / `#translate` / `#xtranslate` / `#ytranslate` | Defines xBase user-defined commands (UDCs) and expression translations. |
| `TEXT TO var ... ENDTEXT` | Multiline text block (works even in pure `Core` via `XSharpDefs.xh`, expanding to `System.Text.StringBuilder`; do not call raw `#text := ...` directly—it fails with `XS9002`). |

```xsharp
#define DOUBLE_IT(x) ((x) * 2)   // NO space between name and '('!
#define MODE 2

#ifdef __XSHARP3__
    // X# 3.x specific code
#endif

#if MODE == 2 .AND. !RELEASE
    #pragma warning disable 168  // C#-style list or #pragma warnings(168, disable)
    LOCAL unused AS INT
    #pragma warnings(pop)        // also #pragma options(pop)
#else
    #if MODE == 1                // nest #if inside #else (no #elif!)
        // ...
    #endif
#endif
```

### Critical preprocessor syntax traps

- **No `#elif` / `#elseif` (silent skip trap!)**: X# does not recognize `#elif`. Inside a **false** `#if` branch, `#elif cond` is **silently skipped as dead code** (zero errors/warnings, branch never compiles!); inside a **true** `#if` branch, it fails with `XS9002`. Always nest `#if` inside `#else`.
- **`#if` expressions vs built-in macros**: `#if` evaluates X# comparison/logical expressions over `#define` symbols (undefined identifiers evaluate to `FALSE`). However, built-in macros like `__ARRAYBASE__` fail inside `#if` in X# 3.1 (`XS9002`)—use `#ifdef` / `#ifndef` for built-in flag macros (such as `__XSHARP3__`, `__DIALECT_CORE__`) or a normal runtime `IF __ARRAYBASE__ == 0`.
- **Function-like `#define` spacing**: `#define DOUBLE_IT(x) ((x) * 2)` requires **no whitespace** before `(`. Adding a space (`#define DOUBLE_IT (x) ...`) defines a plain object-like macro whose expansion literally starts with `(x)` (`XS0103` / `XS0246`).
- **`#define` dot protection & bracketed strings**: `#define` tokens are **not** expanded immediately before or after a `.` (`System.Console.WriteLine(...)` is unaffected by `#define Console ...`), whereas `:` does not block expansion. In addition, X#'s preprocessor does **not** expand `#define` inside `[...]` bracketed strings (unlike VFP9, which does—replace macro-dependent `[...]` strings when porting from FoxPro).
- **Obsolete legacy `.vh`/`.ch` headers**: When an X# runtime or VOSDK assembly is already referenced, `#include` of legacy headers such as `set.vh`, `set.ch`, `errorcodes.vh`, `voguiclasses.vh`, or `class.ch` emits `WRN_ObsoleteInclude` and is skipped automatically (its definitions come from the referenced assembly).
- **Do not confuse `#define` with `DEFINE`**: `#define` is textual preprocessor substitution; `DEFINE Name := expr [AS Type]` is a language-level compile-time constant on the `Functions` class. In modern Core code, prefer `PUBLIC CONST` inside a class or `LOCAL CONST` inside a routine.

## Built-in predefined macros

The compiler automatically defines these macros during preprocessing (verified from `XSharpPreprocessor.cs`):

| Category | Macros |
|---|---|
| Compiler & runtime | `__XSHARP__` (`TRUE`), `__XSHARP3__` (`TRUE` in X# 3.x), `__XSHARP_RT__` (`TRUE` when XSharp runtime referenced), `__VERSION__`, `__DEBUG__` (`TRUE` when `DEBUG` defined) |
| Dialect | `__DIALECT__` (string name), `__DIALECT_CORE__`, `__DIALECT_VO__` (`__VO__`), `__DIALECT_VULCAN__` (`__VULCAN__`), `__DIALECT_HARBOUR__`, `__DIALECT_XBASEPP__` (`__XPP__`), `__DIALECT_FOXPRO__` |
| Array & source location | `__ARRAYBASE__` (`0` when `AZ=true`, `1` when `AZ=false`), `__FILE__`, `__LINE__`, `__MODULE__`, `__SRCLOC__`, `__ENTITY__`, `__FUNCTION__`, `__SIG__`, `__DATE__`, `__TIME__`, `__UTCTIME__` |
| Option flags (`TRUE`/`FALSE`) | `__VO1__`..`__VO17__`, `__FOX1__`..`__FOX3__`, `__XPP1__`, `__MEMVAR__`, `__UNDECLARED__` |

Standard .NET TFM defines (such as `NET8_0_OR_GREATER`, `NET10_0_OR_GREATER`, `NET472`) are also supplied automatically by the .NET SDK in SDK-style projects.

## Built-in statements vs xBase commands (UDCs)

- **Statements** (`IF`, `SWITCH`, `FOR`, `FOREACH`, `TRY`, `CLASS`, `RECORD`, `LOCAL`, `RETURN`, etc.) are built into the X# parser and work across dialects (including Core).
- **Commands** (`USE`, `REPLACE`, `APPEND BLANK`, `SET ORDER`, `WAIT`, `ACCEPT`, etc.) are **not** parser keywords—they are `#command` / `#translate` UDCs loaded from a standard header file (default `XSharpDefs.xh` or dialect headers) and expanded into runtime function calls.
- **Core dialect rarely defines UDCs** (except standard `TEXT TO ... ENDTEXT`), though understanding UDC syntax is essential when reading or debugging `.xh`/`.ch` headers in existing codebases.
- **Standard header dispatch order (`XSharpDefs.xh`)**: Unless `<NoStandardDefs>true</NoStandardDefs>` is set, `XSharpDefs.xh` is auto-included at the top of every `.prg` in a deliberate LIFO override order: common `TEXT TO` → non-Core runtime UDCs (`ACCEPT`, `WAIT`, `DEFAULT`, `STORE`, `RUN`, etc.) → `dbcmd.xh` (generic DBF commands) → `memvar.xh` (when `__MEMVAR__` is defined) → dialect-specific command headers (`XbasePPCmd.xh`, `FoxProCmd.xh`, or `HarbourCmd.xh`, which override `dbcmd.xh` via LIFO) → `set.xh` → **`CustomDefs.xh`**. Placing a project-specific `CustomDefs.xh` on `IncludePaths` lets a repository add or override project-wide UDCs cleanly without editing compiler headers or touching every `.prg`.

### Reading `#command` and `#translate` UDC rules

- **Scope & matching**: `#command` matches a **complete statement** from start-of-line; `#translate` matches **any sub-expression or clause**. Plain `#command`/`#translate` allow 4-letter keyword abbreviations (case-insensitive); `#xcommand`/`#xtranslate` require full keywords (case-insensitive); `#ycommand`/`#ytranslate` require full keywords **and exact case**.
- **Precedence**: Preprocessing expands in order `#define` → `#translate` → `#command` (reprocessing until stable). Multiple UDC rules match **LIFO (last-defined wins)**—define general rules before specific ones. `#undef` does **not** remove `#command` or `#translate` rules.

| Marker syntax | Role | Meaning |
|---|---|---|
| `<x>` | Match / Result | Regular match (single expression) / verbatim substitution in result. |
| `<x,...>` | Match | Comma-separated list of expressions. |
| `<x:w1,w2>` | Match | Restricted keyword list (matches one of the listed words). |
| `<*x*>` | Match | Wild match (everything to end of statement). |
| `<(x)>` | Match / Result | Extended expression (e.g., unquoted path) / smart stringify (leaves `(expr)` unquoted, quotes bare tokens). |
| `<#x>` / `<%x%>` | Match | Single non-whitespace token / wildcard list (`a*,b*`). |
| `[clause]` | Match / Result | Optional match clause (any order) / emitted only if matched (repeating when list-matched). |
| `<"x">` / `<{x}>` / `<.x.>` | Result | Normal stringify / blockify (`{|| x}`) / logify (`TRUE` if matched, else `FALSE`). |
| `\<`, `;`, `;;` | Result | `\<` emits literal `<`; `;` separates multiple statements in one result; `;;` separates adjacent result statements across continuation lines. |

## Debugging macro and command expansions

When a command or macro fails to parse or expands unexpectedly:

1. Build with `<PPO>true</PPO>` (or `dotnet build -p:PPO=true`) to generate a `.ppo` file containing the exact preprocessed X# code seen by the parser.
2. Check `<NoStandardDefs>`, `<StandardDefs>`, `<IncludePaths>`, and `#include` statements (or pass `/showincludes` / `/showdefs` via `CommandLineOption`).
3. Remember `/vo8` changes preprocessor case sensitivity and `#ifdef` semantics in legacy VO projects.
4. Inspect the expanded `.ppo` before rewriting a legacy command into direct function calls—UDCs can inject codeblocks, save/restore runtime settings (e.g., `SetDeleted()`), or supply omitted parameters.
