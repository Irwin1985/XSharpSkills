# Expressions and calls

This guide covers X# operators, precedence, type tests, nullability, ranges/indices, parameters, local functions, tuples, and anonymous types. Examples use **modern X# 3.x** (Core dialect, .NET 8+, `AZ=true`, `NamedArgs=true`, `Nullable=enable`).

## Operators and precedence

Listed from highest to lowest precedence (parenthesize whenever mixing operators across groups):

| Precedence group | Operators | Notes / C# differences |
|---|---|---|
| Primary & access | `x:M`, `x.M`, `x(args)`, `x[i]`, `x?:M`, `x?.M`, `x?[i]`, `Type{}` | `:` is always valid for instance members; `.` works for static members/namespaces and for instance members when `AllowDot=true`. |
| Postfix / prefix / casts | `x++`, `x--`, `(Type) x`, `AWAIT x`, `+x`, `-x`, `~x`, `@x`, `^x`, `STACKALLOC` | Unary `~` is bitwise NOT; unary `^` is from-end `Index` (`^1`). |
| Type checks | `x IS Type [VAR id]`, `x IS NOT NULL`, `x IS NOT Type [VAR id]`, `x ASTYPE Type` | `ASTYPE` is C#'s `as` (safe cast returning `NULL`). |
| Exponentiation | `^`, `**` | Compiles to `Math.Pow(a, b)` (`REAL8`), **not** XOR. |
| Multiplicative / additive | `*`, `/`, `%` then `+`, `-` | Watch `/vo12` (Clipper float division) in legacy VO projects. Binary `-` on `STRING` (trims trailing spaces) is xBase/non-Core only (`error XS0019` in Core). |
| Shift | `<<`, `>>` | Right operand converted to `INT`. |
| Relational | `<`, `<=`, `>`, `>=`, `==`, `=`, `!=`, `<>`, `#`, `$` | `==` is exact equality. Unlike C#, `<`, `<=`, `>`, `>=` work directly on `STRING` in Core using culture-sensitive comparison (`"B" < "a"` is `FALSE`; use `String.CompareOrdinal` for ordinal order). `a $ b` checks whether string `a` is a substring of `b` (null-safe, case-sensitive). In non-Core dialects, `=` and `!=`/`<>`/`#` on strings follow `SetExact()` (prefix match when `FALSE`). |
| Bitwise | `&` (AND), `~` (XOR), `\|` (OR) | **Binary `~` is bitwise XOR** (not `^`). Pseudo-functions `_AND(...)`, `_OR(...)`, `_XOR(...)`, `_NOT(...)` also exist. |
| Logical | `!` / `.NOT.`, `&&` / `.AND.`, `.XOR.`, `\|\|` / `.OR.` | In VO/VFP/XPP/Harbour (without `ModernSyntax=true`), `&&` starts a single-line comment—use `.AND.` there. In FoxPro, `AND`/`OR`/`NOT`/`XOR` keywords are also accepted. |
| Null-coalescing | `??`, `DEFAULT` | `a ?? b` and `a DEFAULT b` return `a` if non-null, else evaluate `b`. |
| Range | `a .. b`, `.. b`, `a ..` | **Include spaces around `..` after integer literals** (`1 .. 4`), or `1.` lexes as a float (`XS9002`). |
| Assignment (right-assoc) | `:=`, `+=`, `-=`, `*=`, `/=`, `%=`, `^=`, `&=`, `\|=`, `~=`, `<<=`, `>>=`, `??=` | Use `:=` for assignment (avoid single `=`). `??=` assigns only if the left side is `NULL`. |

### Three distinct meanings of `::` in X#

Because `::` appears in three unrelated contexts, interpret it by position:
1. **Root/extern namespace alias**: `GLOBAL::System.Console` or `MyAlias::Namespace.Type`.
2. **Interpolated string format specifier**: `i"{value::F2}"` (avoids single-`:` collision with member access).
3. **`SELF:` shorthand in `XPP` / `Harbour`**: `::FirstName` inside Xbase++/Harbour class methods.

### Inline conditional (`IIF`)

X# uses `IIF(condition, trueExpr, falseExpr)` (or `IF(condition, trueExpr, falseExpr)`) instead of C#'s ternary `?:` (because `?:` in X# is conditional member access!):

```xsharp
VAR label := IIF(count > 0, "non-empty", "empty")
```

## Type tests, conversions, and metadata operators

```xsharp
LOCAL box := "hello" AS OBJECT?

IF box IS NOT NULL
    IF box IS STRING VAR text .AND. text:Length > 0
        Console.WriteLine(text:ToUpper())
    ENDIF
ENDIF

IF box IS NOT INT
    Console.WriteLine("Not an integer")
ENDIF

VAR maybeText := box ASTYPE STRING      // NULL if not a STRING (does not throw)
VAR explicitNum := (INT) 42.9           // explicit cast (42)
VAR checkedNum := CHECKED((INT) count)  // throws OverflowException on overflow
VAR uncheckedNum := UNCHECKED(max + 1)

VAR t := TYPEOF(List<STRING>)
VAR open1 := TYPEOF(List< >)            // space required so <> is not lexed as != (XS9002)
VAR open2 := TYPEOF(Dictionary<,>)      // comma separates < and >
VAR sz := SIZEOF(INT)
VAR memberName := NAMEOF(String.IsNullOrWhiteSpace)
LOCAL zero := DEFAULT(INT) AS INT
LOCAL inferredDefault := DEFAULT() AS DateTime
LOCAL nullDefault := NULL(INT) AS INT   // synonym for DEFAULT(INT)
```

- **Pattern-matching scope**: `IS` supports `IS [NOT] NULL` and `IS [NOT] Type [VAR id]`, and `SWITCH` supports `CASE const [WHEN cond]` and `CASE id AS Type [WHEN cond]`. C# 9+ relational (`CASE > 10`), logical (`CASE 1 OR 2`), property (`o IS Box{Label := "a"}`), and list (`[1, 2]`) patterns are **not** supported in X# 3.1 (`XS9002`).
- **Casting unary-prefixed operands to user-defined types**: Built-in type casts like `(INT) -1` work directly; when casting a negated/prefixed expression to a **non-keyword type** (such as `Int32` or a custom struct), parenthesize the operand—`(Int32)(-x)`—because the parser's `CanFollowCast` disambiguation treats bare `(MyType) - x` as subtraction (which also ensures `(a) + 1` parses as addition, not a cast).
- **Legacy VO cast syntax (for reading older code)**: You may encounter `INT(x)`, `STRING(x)`, `INT(_CAST, x)`, `PTR(MyStruct, p)`, and `__CastClass(Type, expr)` in legacy VO/Vulcan code; prefer `(Type) x` and `x ASTYPE Type` in modern code.

## Nullable types and null-safe navigation

- **Nullable value types**: `LOCAL age := NULL AS INT?`. Use `age:HasValue`, `age:Value`, or `age ?? 0`.
- **Nullable reference types**: Enable `<Nullable>enable</Nullable>` in `.xsproj` (or `#nullable enable` / `#nullable disable` / `#nullable restore` in a file) and annotate nullable references with `?` (`STRING?`, `Person?`).
- **Nullable array & tuple syntax limit**: In X# 3.1 (`XSharp.g4`), `?` attaches only to a base `typeName`—writing `STRING[]?`, `STRING?[]`, or `(INT, STRING)?` fails with `error XS9002`. Use `List<STRING?>` / `IReadOnlyList<STRING?>` for collections of nullable elements and `Nullable<ValueTuple<INT, STRING>>` for nullable tuples.
- **Conditional access, delegate invoke & coalescing**:

```xsharp
LOCAL name := NULL AS STRING?
VAR len := name?:Length ?? 0        // ?: works in all modes; ?. also works
name ??= "anonymous"                // assigns because name is NULL
VAR fallback := name DEFAULT "none" // synonym for ??
VAR firstChar := name?[0]           // conditional indexing (AZ=true)
LOCAL cb := { x AS INT => x + 1 } AS Func<INT, INT>?
VAR invoked := cb?:Invoke(41) ?? 0  // null-conditional delegate call (no ?.(...) syntax)
```

X# has no postfix `!` null-forgiving operator; narrow nullable variables with `IF x IS NOT NULL` (or `IF x IS Type VAR nonNull`).

## Indices and ranges

With `AZ=true` (0-based arrays):

```xsharp
VAR nums := <INT>{10, 20, 30, 40, 50}
VAR last := nums[^1]         // 50
VAR middle := nums[1 .. 4]   // {20, 30, 40} — note spaces around ..
VAR head := nums[.. 2]       // {10, 20}
VAR tail := nums[2 ..]       // {30, 40, 50}
```

With `AZ=false`, ordinary bracket indexing is 1-based; avoid mixing 1-based indexing with `Index`/`Range` APIs.

## Parameters, arguments, and local functions

Declare required parameters as `name AS Type` and optional parameters as `name := defaultExpr AS Type`. In **Core** dialect, optional parameters must appear after all required parameters (`error XS1737`, matching C#), and skipping a middle argument positionally (`Foo(1, , 3)`) fails with `error XS0839`—use **named arguments** (`Foo(a := 1, c := 3)`) instead. (Non-trailing defaults and positional `, ,` skipping are non-Core/xBase runtime features.)

When `NamedArgs=true` (default in Core), pass arguments by name using `:=`: `Connect(host := "localhost", timeout := 30)`.
- **Named-argument vs local-assignment collision**: If a local variable has the same name as a parameter (e.g., `LOCAL host`), `Connect(host := "x")` assumes named-argument syntax and emits `warning XS9054`; wrap `Connect((host := "x"))` if you intentionally want an inline assignment expression.
- **Named `REF`/`OUT` arguments**: `Swap(a := REF sx, b := REF sy)` and `MakeOut(result := OUT outVal)` work, but **named `OUT VAR`** (`TryParse(result := OUT VAR n)`) is rejected (`XS9002`/`XS9065`)—pass `OUT VAR n` positionally or declare `LOCAL n` beforehand.

| Parameter declaration | Call-site syntax | Behavior |
|---|---|---|
| `x AS INT` | `x` | Passed by value. |
| `x REF INT` | `REF x` (or `@x`) | Caller passes an initialized variable by reference. |
| `x OUT INT` | `OUT x`, `OUT VAR x`, `OUT x AS INT`, `OUT NULL` | Receives an assigned value. `OUT NULL` discards the out value (like C# `out _`). |
| `x IN INT` | `x` *(do not write `IN x` at call site — `XS9002`)* | Read-only by-reference parameter (useful for passing larger `STRUCTURE` values without copying). |
| `values PARAMS INT[]` | `1, 2, 3` or an `INT[]` | Variable number of arguments. |

Note: Always write `REF x` explicitly in modern Core—omitting `REF` on an assignable variable emits `warning XS9071` and auto-adds `REF` (still mutating the caller's variable!), while passing `NULL` to a `REF` parameter fails in Core (`XS1503` / `XS1510`). In Core, `@x` can take an address (in unsafe contexts) or pass by ref with `/vo7`.

### Local functions

Declare helper routines scoped to an enclosing function or method with `LOCAL FUNCTION` / `LOCAL PROCEDURE` (including `ASYNC LOCAL FUNCTION`):

```xsharp
FUNCTION SumDoubled(values AS IEnumerable<INT>) AS INT
    LOCAL FUNCTION DoubleIt(v AS INT) AS INT
        RETURN v * 2
    END FUNCTION

    LOCAL total := 0 AS INT
    FOREACH VAR v IN values
        total += DoubleIt(v)
    NEXT
    RETURN total
END FUNCTION
```

> **Note**: `LOCAL FUNCTION` requires a block body ending with `END FUNCTION`; using `=>` on a `LOCAL FUNCTION` produces `error XS8057`.

## Tuples, deconstruction, and anonymous types

X# value tuples compile to `System.ValueTuple<...>`. In type positions, `TUPLE(T1, T2)`, `TUPLE{T1, T2}`, and `(T1, T2)` (minimum 2 elements) are all accepted. In value expressions, always write **`TUPLE{...}`** or **`TUPLE(...)`**—bare `(1, "a")` is parsed as a legacy parenthesized comma expression list (rejected under `ModernSyntax=true` with `error XS9224`).

```xsharp
FUNCTION SplitName(full AS STRING) AS (First AS STRING, Last AS STRING)
    VAR parts := full:Split(' ')
    RETURN TUPLE{First := parts[0], Last := IIF(parts:Length > 1, parts[1], "")}
END FUNCTION

FUNCTION DemoTuples() AS VOID
    VAR entry := TUPLE{Id := 1, Name := "Ada"}       // named ValueTuple
    VAR (id, name) := entry                          // inferred deconstruction
    LOCAL (a AS INT, b AS STRING) := entry           // explicitly typed deconstruction
    VAR (_, onlyName) := entry                       // discard with _

    LOCAL first, last AS STRING
    (first, last) := SplitName("Ada Lovelace")       // deconstruct into existing locals

    // Inferred tuple element names from variables/properties:
    VAR summary := TUPLE{first, entry:Id}
    VAR summaryFirst := summary:first
    VAR summaryId := summary:Id
    Console.WriteLine(i"{summaryFirst} #{summaryId}")
END FUNCTION
```

For anonymous reference types (common in LINQ projections), use `CLASS { ... }`:

```xsharp
VAR proj := CLASS { Name := "Ada", Length := 3 }
Console.WriteLine(proj:Name)
```

Verified on X# 3.1 (.NET 8, Core dialect, `AZ=true`, `AllowDot=true`, `NamedArgs=true`, `ModernSyntax=true`, `Nullable=enable`).
