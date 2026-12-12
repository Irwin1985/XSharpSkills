# X# language basics

This guide is a self-contained foundation for everyday X# syntax. Examples use **modern X# 3.x** in the **Core** dialect on .NET 8+ with zero-based arrays (`AZ=true`). Existing projects may use VO, FoxPro, XBaseNet, Vulcan, XPP, Harbour, or project-specific options; always inspect the `.xsproj` and nearby code before copying syntax. For a fast side-by-side bridge from C#, see [csharp-to-xsharp.md](csharp-to-xsharp.md).

## Program structure, namespaces, and imports

An executable entry point in X# is `FUNCTION Start(...)` (not `Main`). Supported entry signatures include `FUNCTION Start() AS VOID`, `FUNCTION Start(args AS STRING[]) AS INT`, and `ASYNC FUNCTION Start() AS Task` (or `Task<INT>`).

```xsharp
GLOBAL USING System.Collections.Generic
USING System
USING STATIC System.Math
USING TextBuilder := System.Text.StringBuilder

NAMESPACE MyApp

FUNCTION Start(args AS STRING[]) AS INT
    VAR sb := TextBuilder{}
    VAR argCount := args:Length
    sb:AppendLine(i"Args: {argCount}, Sqrt(9): {Sqrt(9)}")
    Console.WriteLine(sb:ToString())
    RETURN 0
END FUNCTION
```

- **Namespaces**: X# 3 supports **file-scoped namespaces** (`NAMESPACE MyApp.Domain` at the top of a file, one per file) as well as block namespaces (`BEGIN NAMESPACE MyApp ... END NAMESPACE`, which may be nested). You can also qualify a type name directly (`CLASS MyApp.Domain.Customer`).
- **Imports**: `USING Namespace` imports types; `GLOBAL USING Namespace` applies across the whole project (SDK projects also support `<ImplicitUsings>enable</ImplicitUsings>` and `<Using Include="..." />`); `USING STATIC Type` imports static members; `USING Alias := Namespace.Type` defines a namespace or named/generic type alias (e.g., `USING IntList := System.Collections.Generic.List<INT>`; C# 12 tuple/pointer aliases and `USING UNSAFE` are not supported in X# 3.1); `GLOBAL::Namespace.Type` qualifies from the root global namespace (e.g., `GLOBAL::System.Console`).
- **Line structure & comments**:
  - Statements end at the newline. A **trailing `;`** (optionally followed by whitespace and `// ...` or `/* ... */` before the newline) is **line continuation**—use it for multi-line statements, fluent chains, LINQ queries, and `[Attribute];` lines, and never leave a stray `;` at the end of a finished statement. A **mid-line `;`** followed by another statement on the same line acts as a **statement separator** (`LOCAL a := 1 AS INT ; LOCAL b := 2 AS INT`).
  - Use `//` for line comments, `/* ... */` for block comments, and `///` for XML documentation comments. (Legacy `*` at start of line and `&&` in non-Core dialects are disabled by `ModernSyntax=true`.)
- **Case sensitivity & escaping keywords**: X# is case-insensitive by default unless `/cs+` is set (watch for locals like `host` or `file` shadowing static types like `Host` or `File` in the same scope). Prefix hard keywords and xBase type tokens (`date`, `next`, `end`, `array`, `class`, etc.) with `@@` in variable, parameter, field, or unqualified identifier positions (e.g., `LOCAL @@date := "2026" AS STRING`); after `:` or `.` member access (`Random.Shared:Next`, `Console.In`, `range:End`), X# 3.1 Core accepts keywords directly, while `@@` remains valid across dialects. See [csharp-to-xsharp.md](csharp-to-xsharp.md) for the full keyword list.

## Built-in native types

All native types are aliases for standard .NET types and require no X# runtime in Core dialect.

| X# type | .NET type | Size / notes | Example literal |
|---|---|---|---|
| `BYTE` / `SBYTE` | `System.Byte` / `System.SByte` | 8-bit unsigned / signed | `(BYTE) 255` |
| `SHORTINT` / `WORD` | `System.Int16` / `System.UInt16` | 16-bit signed / unsigned | `(SHORTINT) -1` |
| `INT`, `LONGINT` | `System.Int32` | 32-bit signed (`LONGINT` is 32-bit!) | `42`, `42L`, `1_000` |
| `DWORD` | `System.UInt32` | 32-bit unsigned | `42U`, `0xFF_00U` |
| `INT64` / `UINT64` | `System.Int64` / `System.UInt64` | 64-bit signed / unsigned | `9_000_000_000` |
| `NINT` / `NUINT` | `System.IntPtr` / `System.UIntPtr` | Platform-sized integer | `(NINT) 16` |
| `REAL4` | `System.Single` | 32-bit IEEE float (suffix `S`/`s`, not `F`) | `3.5s` |
| `REAL8` | `System.Double` | 64-bit IEEE float (default real literal) | `3.5`, `3.5d`, `1e-4` |
| `DECIMAL` | `System.Decimal` | 128-bit exact decimal (suffix `M`/`m`) | `19.99m` |
| `LOGIC` | `System.Boolean` | Boolean | `TRUE`, `FALSE` |
| `CHAR` | `System.Char` | 16-bit UTF-16 code unit | `'A'` (Core), `c'A'` (all dialects) |
| `STRING` | `System.String` | Immutable UTF-16 string | `"hello"`, `e"a\nb"`, `i"{x}"` |
| `DATETIME` | `System.DateTime` | Date and time | `{^2026-12-12 09:30:00}` |
| `OBJECT` / `DYNAMIC` | `System.Object` / dynamic | Reference root / DLR dynamic | `NULL` |
| `PTR` | `System.IntPtr` | Unmanaged pointer/handle | `NULL_PTR` |
| `VOID` | `System.Void` | No return value | — |

xBase-specific types (`USUAL`, `ARRAY`, `DATE`, `FLOAT`, `CURRENCY`, `SYMBOL`, `CODEBLOCK`, `BINARY`, `PSZ`) require a non-Core dialect and the X# runtime (`XSharp.RT`); see [dialects.md](dialects.md) and [vo.md](vo.md).

## Literals

- **Strings**:
  - `"text"`: plain string. **Backslashes are literal** (`"C:\temp\new"` does not escape `\t` or `\n`). Embed a literal `"` by doubling it: `"She said ""hi"""` (doubled `""` works in `"..."`, `i"..."`, and `e"..."`). Plain and `e"..."` strings are **single-line** (a raw newline fails with `XS1039`); for multiline text in any dialect (including pure `Core`, unless `NoStandardDefs=true`), use `TEXT TO varName ... ENDTEXT` (expands to a `System.Text.StringBuilder`), or concatenate with `+ ;` / `e"line1\nline2"`.
  - `e"a\nb\t\\\""`: extended string supporting C-style escapes (`\\`, `\"`, `\'`, `\0`, `\a`, `\b`, `\f`, `\n`, `\r`, `\t`, `\v`, `\xHHHH`, `\uHHHH`).
  - `i"Total: {amount::F2}"`: interpolated string. Use **`::`** before format specifiers so formatting works regardless of `AllowDot`. Escape literal braces with `{{` and `}}`. **Cautions**: (1) when `AllowDot=true` (Core default), a single `:` inside `{...}` is parsed as a format separator—writing `{obj:Prop}` silently formats `obj` with format `"Prop"` instead of reading `Prop`! Use `{obj.Prop}` (under `AllowDot=true`) or extract into a local variable (`VAR p := obj:Prop`) before interpolating. (2) C#-style alignment (`i"{value,8::F2}"`) is **silently ignored** in X# 3.1—use `String.Format("{0,8:F2}", value)` or `:PadLeft(8)` when padding is required.
  - `ie"Row\t{id}"` or `ei"Row\t{id}"`: interpolated + escaped string.
- **Characters**: `'A'` is a `CHAR` literal in Core, Vulcan, and XBaseNet (multi-char `'abc'` is invalid there). In VO, FoxPro, XPP, and Harbour, single quotes delimit strings; use `c'A'` or `c"A"` for a portable `CHAR` literal in any dialect. Unlike plain `"..."` strings, **`CHAR` literals DO process backslash escapes** (`'\n'`, `'\t'`, `'\\'`, `'\''`, `'\0'`, `c'\n'`).
- **Numbers**: Supports decimal (`1_000_000`), hex (`0xFF_00`), and binary (`0b1010_0101`) with `_` digit separators. Suffixes: `U`/`u` (unsigned), `L`/`l` (32-bit signed), `S`/`s` (`REAL4`), `D`/`d` (`REAL8`), `M`/`m` (`DECIMAL`).
- **Dates & DateTimes**: `2026.12.12`, `{^2026-12-12}`, and `{^2026-12-12 14:30:00}` work in all dialects (compiled to `System.DateTime` in Core; date literals compile to `DATE` in xBase dialects).
- **Nulls**: Use `NULL` for reference types, nullable value types, and pointers (`NULL_STRING`, `NULL_OBJECT`, `NULL_PTR` also exist; note `/vo2` turns `NULL_STRING` into `String.Empty`).

## Variables, declarations, and assignment

Use `LOCAL name AS Type`, `LOCAL name := expr AS Type`, or `VAR name := expr` (`LOCAL IMPLIED` is a synonym for `VAR`). Always assign with `:=`.

```xsharp
LOCAL count := 3 AS INT
LOCAL a, b AS INT           // type propagates left: both a and b are INT
LOCAL CONST MaxRetries := 5 AS INT
VAR title := "items"        // inferred as STRING
VAR names := List<STRING>{}{"Ada", "Grace"}

a := count * 2
b := names:Count
count += b
```

- When declaring multiple variables in one `LOCAL` statement (`LOCAL a, b AS INT`), a trailing `AS Type` propagates backward to preceding untyped names in that list.
- **Persistent routine-scoped static locals**: `LOCAL STATIC counter := 0 AS INT` (or `STATIC LOCAL`) retains its value across calls (unlike C#, which has no `static` locals; `STATIC VAR` is rejected with `XS9044`—use an explicit type, and avoid in multi-threaded/async code without synchronization).
- **File-level globals, constants, and file-private functions**: Outside a class, `GLOBAL count := 0 AS INT` and `DEFINE MaxItems := 10 AS INT` compile onto the assembly's generated `Functions` class. Prefixing with `STATIC` (`STATIC FUNCTION Helper() AS VOID`, `STATIC GLOBAL _cache := 0 AS INT`) restricts visibility to **the declaring `.prg` file only** (other files may reuse the same names). Unqualified variable lookup checks (1) `LOCAL`/parameters, (2) `SELF` instance members, then (3) `GLOBAL`/`DEFINE`.
- Nullable types append `?`: `LOCAL age := NULL AS INT?` and `LOCAL note := NULL AS STRING?` (with `<Nullable>enable</Nullable>`). Note `?` attaches only to base type names—not array or tuple shorthand (see [expressions-and-calls.md](expressions-and-calls.md#nullable-types-and-null-safe-navigation)).

## Typed arrays and collections

Typed CLR arrays use `Type[]` (1D), `Type[,]` (multidimensional), and `Type[][]` (jagged).

```xsharp
// Assumes AZ=true (zero-based indexing)
LOCAL scores := INT[]{3} AS INT[]
scores[0] := 10
scores[1] := 20
scores[2] := 30

VAR names := <STRING>{"Ada", "Grace", "Lin"}
VAR last := names[^1]        // "Lin"
VAR firstTwo := names[.. 2]  // spaces around .. required after int literals: names[1 .. 3]

LOCAL grid := INT[,]{2, 2} AS INT[,]
grid[0, 1] := 7

VAR list := List<STRING>{}{"one", "two"}
list:Add("three")
```

- Bracket indexing obeys `AZ` (`/az`). With `AZ=false`, the first element is `scores[1]`. `FOREACH` is independent of index base.
- When slicing with integer literals, include spaces around `..` (`arr[1 .. 3]`, `arr[.. 2]`, `arr[2 ..]`) so `1.` is not lexed as a real literal.
- BCL `Span<T>`, `ReadOnlySpan<T>`, and `Memory<T>` can be consumed, sliced (`text:AsSpan()[1 .. 4]`), and iterated with `FOREACH` in pure X# (though declaring custom `ref struct` types is not supported in X# syntax).
- Do not confuse typed CLR arrays (`<STRING>{...}`) with legacy untyped xBase `ARRAY` literals (`{"Ada", 42}`, non-Core only) or `ARRAY OF <type>` declarations (`ARRAY OF` is a non-Core xBase typed-array feature and fails with `XS9007` in `Core`—use `STRING[]` in `Core`).

## Routines and structured control flow

Declare standalone routines with `FUNCTION` (returns a value or `VOID`) or `PROCEDURE` (void). Prefer `FUNCTION ... AS Type` in modern Core code.

```xsharp
FUNCTION Classify(n AS INT) AS STRING
    IF n < 0
        RETURN "negative"
    ELSEIF n == 0
        RETURN "zero"
    ELSE
        RETURN "positive"
    ENDIF
END FUNCTION

FUNCTION DescribeValue(value AS OBJECT?) AS STRING
    SWITCH value
    CASE s AS STRING WHEN s:Length > 0
        RETURN "text: " + s
    CASE 0
    CASE 1
        RETURN "binary digit"
    CASE n AS INT
        RETURN i"int: {n}"
    OTHERWISE
        RETURN "other"
    END SWITCH
END FUNCTION
```

All structured control-flow statements:

- **`IF` / `ELSEIF` / `ELSE` / `ENDIF`** (or `END IF`).
- **`SWITCH` / `CASE` / `OTHERWISE` / `END SWITCH`**:
  - Supports constant cases, type patterns (`CASE s AS STRING`), and `WHEN` guards.
  - **Auto-breaks** after every non-empty `CASE`; do **not** put `EXIT` inside `SWITCH` (compile error). Stacked empty `CASE` labels fall through to the next body.
- **`DO CASE` / `CASE condition` / `OTHERWISE` / `ENDCASE`**: Evaluates arbitrary boolean conditions top-to-bottom (like chained `IF`/`ELSEIF`).
- **`FOR` / `NEXT`**: Supports `FOR VAR i := 0 TO limit - 1` and `FOR LOCAL i := 0 AS INT TO limit - 1 STEP 2 ... NEXT` (bounds are **inclusive**). With `DOWNTO`, `STEP` is **subtracted** (`i -= step`), so always pass a **positive** step (`FOR VAR i := 6 DOWNTO 0 STEP 2` → `6, 4, 2, 0`; passing `DOWNTO ... STEP -2` increments `i` and loops infinitely!). With `TO`, use a negative `STEP` (`FOR VAR i := 6 TO 0 STEP -2`) to count down.
- **`FOREACH` / `NEXT`**: `FOREACH VAR item IN items ... NEXT` (and `FOREACH AWAIT VAR item IN asyncItems ... NEXT`). Always use one-word `FOREACH` in `Core` (two-word `FOR EACH` is FoxPro-only and fails with `XS9002` in `Core`). Unlike C# (`CS1656`), reassigning the iteration variable compiles with `warning XS9064` (mutating only the local copy, not the underlying collection).
- **`WHILE` / `END WHILE`** (or `DO WHILE ... ENDDO`) and **`REPEAT ... UNTIL condition`**.
- **Loop jumps**: `EXIT` exits the enclosing loop (C# `break`); `LOOP` jumps to the next iteration (C# `continue`).
- **`WITH expr [AS Type] ... END WITH`**: Member-access shorthand inside a block (`:Prop := value` targets `expr`); adding `AS SubType` narrows/casts the `WITH` target cleanly (e.g., `WITH baseRef AS SubBox`).
- **`BEGIN SCOPE ... END SCOPE`**: Introduces a nested local variable scope block.
- **Built-in console statements `?` / `??`**: `? a, b` and `?? a, b` work in all dialects (including pure `Core`, with no `XSharp.RT`). Unlike `Console.WriteLine`, **`?` outputs a *leading* newline** before space-separated values and **`??` outputs no leading newline**; prefer `Console.WriteLine`/`Console.Write` in modern Core code.

## Exceptions and resource cleanup

```xsharp
USING System
USING System.IO

FUNCTION ReadFirstLine(path AS STRING) AS STRING?
    TRY
        USING VAR reader := StreamReader{path}
        RETURN reader:ReadLine()
    CATCH ex AS FileNotFoundException WHEN path:Length > 0
        VAR fileName := ex:FileName
        Console.Error:WriteLine(i"Missing file: {fileName}")
        RETURN NULL
    FINALLY
        // Cleanup runs on normal return or exception
    END TRY
END FUNCTION
```

- `USING VAR x := ...` (and multi-declarator `USING VAR a := Open1(), b := Open2()`, disposed in reverse LIFO order `b` then `a`) disposes resources at the end of the enclosing scope (equivalent to C# 8 `using var`). For explicit block scope, use `BEGIN USING VAR x := ... END USING` (or `BEGIN USING AWAIT` for `IAsyncDisposable`).
- Use `THROW` (rethrow) or `THROW InvalidOperationException{"message"}`. `CATCH` supports optional variable/type (`CATCH ex AS Exception`) and `WHEN` filters.

Verified on X# 3.1 (.NET 8, Core dialect, `AZ=true`, `AllowDot=true`, `ModernSyntax=true`, `Nullable=enable`).
