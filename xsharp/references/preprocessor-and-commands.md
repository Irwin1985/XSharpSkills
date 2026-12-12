# Preprocessor and xBase commands

X# includes a compile-time preprocessor supporting C-style directives, `#nullable`, `#pragma`, built-in compiler macros, and xBase user-defined commands (`#command` / `#translate`). Preprocessor expansion runs before parsing and can dramatically change what the parser sees.

## Directives

| Directive | Purpose |
|---|---|
| `#define NAME [value]` / `#undef NAME` | Defines or removes a preprocessor macro or conditional symbol. |
| `#ifdef SYM` / `#ifndef SYM` / `#if expr` / `#else` / `#endif` | Conditional compilation blocks. |
| `#include "file.xh"` | Inserts header file contents (searches project dir, `IncludePaths` / `/i`, and `INCLUDE` env var). |
| `#pragma options(...)` / `#pragma warnings(...)` | File-scoped compiler option and warning controls (see [compiler-options.md](compiler-options.md)). |
| `#nullable enable` / `disable` / `restore` | Controls nullable reference type annotations and warnings per file/region. |
| `#region label` / `#endregion` | Collapsible editor code regions. |
| `#warning msg` / `#error msg` / `#stdout msg` | Emits a compile-time warning, error, or stdout diagnostic message. |
| `#line ...` | Adjusts reported source line/file mapping (used by code generators). |
| `#command ... => ...` / `#translate ... => ...` | Defines xBase user-defined commands (UDCs) and expression translations. |
| `TEXT [TO var] ... ENDTEXT` | Multiline text/template block (dialect-dependent, common in FoxPro/xBase). |

```xsharp
#ifdef __XSHARP3__
    // X# 3.x specific code
#endif

#ifdef DEBUG
    #warning Debug build active
#endif
```

> **Do not confuse `#define` with `DEFINE`**: `#define` is a textual preprocessor substitution; `DEFINE Name := expr [AS Type]` is a language-level compile-time constant on the `Globals` (`Functions`) class that avoids macro collision bugs. In modern Core code, prefer `PUBLIC CONST` inside a class or `LOCAL CONST` inside a routine.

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
- **Core dialect does not use xBase commands**: commands generally depend on `XSharp.RT` and xBase types (`USUAL`).

## Debugging macro and command expansions

When a command or macro fails to parse or expands unexpectedly:

1. Build with `<PPO>true</PPO>` (or `dotnet build -p:PPO=true`) to generate a `.ppo` file containing the exact preprocessed X# code seen by the parser.
2. Check `<NoStandardDefs>`, `<StandardDefs>`, `<IncludePaths>`, and `#include` statements (or pass `/showincludes` / `/showdefs` via `CommandLineOption`).
3. Remember `/vo8` changes preprocessor case sensitivity and `#ifdef` semantics in legacy VO projects.
4. Inspect the expanded `.ppo` before rewriting a legacy command into direct function calls—UDCs can inject codeblocks, save/restore runtime settings (e.g., `SetDeleted()`), or supply omitted parameters.
