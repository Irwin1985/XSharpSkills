# X# for C# and .NET developers

Use this guide when you know .NET and C# well but have little or no prior X# experience. Examples below use modern X# 3.x in the **Core** dialect on .NET 8+ with `AZ=true` (zero-based arrays), `AllowDot=true`, `NamedArgs=true`, `ModernSyntax=true`, `EnforceOverride=true`, `Nullable=enable`, and `ImplicitUsings=enable`.

Instance member access in examples uses `:` because `:` works in every dialect and regardless of `AllowDot`. Static members and namespaces use `.`. When inspecting an **existing** project, always follow its `.xsproj` dialect and compiler switches rather than forcing these settings.

## Mental model in five bullets

- **Line-oriented, keyword-terminated blocks**: Statements end at the newline; blocks close with `END CLASS`, `END METHOD`, `ENDIF`, `NEXT`, `END SWITCH`, `END TRY`, etc., not `{ }`.
- **Dual-role semicolon `;`**: A **trailing `;`** at the end of a line (optionally followed by `//` or `/* ... */` comments) is **line continuation**—do NOT put `;` at the end of normal statements like in C#, or you will glue the next line onto the current statement. A **mid-line `;`** followed by another statement on the same line acts as a **statement separator** (`a := 1 ; b := 2`). Put `;` at the end of `[Attribute];` lines above declarations.
- **No `new` operator for construction**: Instantiate types with `TypeName{args}` and optional object/collection initializers `{Prop := val}` or `{item1, item2}`.
- **Default visibility is `PUBLIC`**: Omitting an access modifier on a type, field, property, or method makes it `PUBLIC` (the opposite of C#'s `internal` and `private`).
- **Case-insensitive by default**: Identifiers match case-insensitively unless `/cs+` (`<CS>true</CS>`) is enabled. Avoid naming a local variable the same as a static type used in the same method (e.g., `VAR host := builder:Build()` shadows `Host.CreateApplicationBuilder(...)` and fails with `error XS0841`, just like `VAR file`/`File` or `VAR path`/`Path`), and avoid parameter/member collisions differing only in case (or qualify members with `SELF:`).

## C# to modern X# Rosetta table

| Concept | C# | Modern X# (Core, X# 3.x) |
|---|---|---|
| File-scoped namespace | `namespace App.Models;` | `NAMESPACE App.Models` |
| Block namespace | `namespace App { ... }` | `BEGIN NAMESPACE App ... END NAMESPACE` |
| Imports / global / static / alias | `using Sys;`<br>`global using Sys;`<br>`using static System.Math;`<br>`using Dict = ...;` | `USING Sys`<br>`GLOBAL USING Sys`<br>`USING STATIC System.Math`<br>`USING Dict := ...` |
| Entry point | `static void Main(string[] args)`<br>`static async Task Main()` | `FUNCTION Start(args AS STRING[]) AS VOID`<br>`ASYNC FUNCTION Start() AS Task` |
| Typed / inferred local | `int x = 1;`<br>`var s = "hi";` | `LOCAL x := 1 AS INT`<br>`VAR s := "hi"` |
| Constant / readonly field | `const int Max = 10;`<br>`readonly int _id;` | `LOCAL CONST Max := 10 AS INT` (or `PUBLIC CONST` in class)<br>`PRIVATE INITONLY _id AS INT` |
| Construction & initializer | `new Person("Ada") { Age = 36 }` | `Person{"Ada"}{Age := 36}` |
| Collection / array literal | `new List<int> { 1, 2 }`<br>`new[] { "a", "b" }` | `List<INT>{}{1, 2}`<br>`<STRING>{"a", "b"}` |
| Array allocation | `new int[3]` | `INT[]{3}` |
| Record / record struct | `public record Person(string Name, int Age);`<br>`public record struct Pt(double X, double Y);` | `PUBLIC RECORD Person(Name AS STRING, Age AS INT)`<br>`END RECORD`<br>`PUBLIC RECORD STRUCTURE Pt(X AS REAL8, Y AS REAL8)`<br>`END STRUCTURE` |
| Primary constructor class | `public class Svc(ILogger log) { ... }` | `PUBLIC CLASS Svc(log AS ILogger) ... END CLASS` |
| Inheritance & interfaces | `class B : A, IDisposable`<br>`interface IC : IA, IB` | `CLASS B INHERIT A IMPLEMENTS IDisposable`<br>`INTERFACE IC INHERIT IA, IB` |
| `this` / `base` | `this.Prop`, `base(x)` | `SELF:Prop`, `SUPER(x)` |
| Auto / init / expr property | `public string Name { get; init; } = "";`<br>`public int Len => Name.Length;` | `PUBLIC PROPERTY Name AS STRING AUTO GET INIT := ""`<br>`PUBLIC PROPERTY Len AS INT => Name:Length` |
| Indexer | `public string this[int i] { get => ...; }` | `PUBLIC PROPERTY SELF[i AS INT] AS STRING`<br>`    GET => ...`<br>`END PROPERTY` |
| Method / expression body | `public int Double(int x) => x * 2;` | `PUBLIC METHOD Double(x AS INT) AS INT => x * 2` |
| Extension method | `public static bool IsBlank(this string? s)` | `PUBLIC STATIC METHOD IsBlank(SELF s AS STRING?) AS LOGIC` |
| Attribute on own line | `[Fact]`<br>`public void Test1()` | `[Fact];`<br>`PUBLIC METHOD Test1() AS VOID` |
| Escaped keyword identifier | `@date`, `@class` | `@@Date`, `@@Class` |
| Escaped / interpolated / multiline string | `"a\nb"` / `@"say ""hi"""`<br>`$"{val:F2}"`<br>`$"a\n{x}"` | `e"a\nb"` / `"say ""hi"""`<br>`i"{val::F2}"`<br>`ie"a\n{x}"` (multiline: `TEXT TO s ... ENDTEXT`) |
| Nullability & null ops | `string? s = null;`<br>`s?.Length`<br>`s ?? "x"` / `s ??= "x"` | `LOCAL s := NULL AS STRING?`<br>`s?:Length` (or `s?.Length`)<br>`s ?? "x"` (or `s DEFAULT "x"`) / `s ??= "x"` |
| Type check / cast / `as` | `(int)x`, `x as string`<br>`x is string s`<br>`x is not null` | `(INT) x`, `x ASTYPE STRING`<br>`x IS STRING VAR s`<br>`x IS NOT NULL` |
| Switch with type pattern | `switch (o) { case string s when s.Length > 0: ...; break; default: ...; break; }` | `SWITCH o`<br>`CASE s AS STRING WHEN s:Length > 0`<br>`    ...`<br>`OTHERWISE`<br>`    ...`<br>`END SWITCH` |
| Loops & jumps | `for (int i = 0; i < n; i++)`<br>`foreach (var x in xs)`<br>`await foreach (var x in xs)`<br>`break;` / `continue;` | `FOR LOCAL i := 0 AS INT TO n - 1 ... NEXT`<br>`FOREACH VAR x IN xs ... NEXT`<br>`FOREACH AWAIT VAR x IN xs ... NEXT`<br>`EXIT` / `LOOP` |
| `using` / `await using` | `using var s = Open();`<br>`await using (var r = ...)` | `USING VAR s := Open()`<br>`BEGIN USING AWAIT VAR r := ... END USING` |
| `out var` / discard | `int.TryParse(s, out var n)`<br>`int.TryParse(s, out _)` | `Int32.TryParse(s, OUT VAR n)`<br>`Int32.TryParse(s, OUT NULL)` |
| Lambda | `x => x * 2`<br>`(x) => { ... }` | `{ x => x * 2 }`<br>`{ x AS INT => ... }` |
| Tuple & deconstruction | `(int Id, string Name) t = (1, "a");`<br>`var (id, _) = t;` | `LOCAL t := TUPLE{1, "a"} AS (Id AS INT, Name AS STRING)`<br>`VAR (id, _) := t` |
| Ranges & indices | `arr[^1]`, `arr[1..4]`, `arr[..2]` | `arr[^1]`, `arr[1 .. 4]`, `arr[.. 2]` |
| `STATIC` scope & visibility | `private` / `internal` file helpers | `STATIC FUNCTION` / `STATIC GLOBAL` = **file-private**; `STATIC LOCAL` = persistent local |
| Global namespace alias | `global::System.Console` | `GLOBAL::System.Console` |
| Static abstract / generic math | `static abstract T Create();` | `STATIC ABSTRACT METHOD Create() AS T` (`WHERE T IS INumber<T>`) |
| `nameof` / `typeof` / `default` | `nameof(Foo)`, `typeof(int)`, `default(int)` | `NAMEOF(Foo)`, `TYPEOF(INT)`, `DEFAULT(INT)` |

## Top 16 pitfalls for agents new to X#

1. **Attributes on their own line MUST end with `;`**:
   Because newlines terminate statements, omitting `;` produces a misleading diagnostic (`error XS9002: Parser: unexpected End of Expression, are you missing a ']' ?`).
   ```xsharp
   // WRONG:
   [Fact]
   PUBLIC METHOD MyTest() AS VOID

   // RIGHT (trailing semicolon, or place inline on the same line):
   [Fact];
   PUBLIC METHOD MyTest() AS VOID
   ```
2. **Plain `"..."` strings do NOT interpret backslash escapes (unlike `CHAR` literals)**:
   `"C:\temp\new"` is already literal (embed a literal `"` by doubling it: `"She said ""hi"""`, which also works in `i"..."` and `e"..."`). For `\n`, `\r`, `\t`, `\"`, `\\`, `\x`, `\u`, prefix with `e` (or `ie`/`ei`): `e"line1\nline2"`, `ie"row\t{count}"`. By contrast, **`CHAR` literals (`'\n'`, `'\t'`, `'\\'`, `c'\n'`) DO process backslash escapes**.
3. **Interpolated string colons (`:` vs `::`) and alignment**:
   Use **`::`** before format specifiers (`i"{value::F2}"`) so they work regardless of `AllowDot`. Conversely, when `AllowDot=true` (Core default), a single `:` inside `{...}` is treated as a format separator—so **`i"{obj:Prop}"` silently prints `obj.ToString()` instead of `obj:Prop` with zero compiler warning!** Inside `i"..."`, always use `{obj.Prop}` (with `AllowDot=true`) or extract `VAR p := obj:Prop` into a local first. Escape literal braces as `{{` and `}}`. Also note that **`,alignment` (`i"{n,5}"`) is silently ignored in X# 3.1**—use `String.Format("{0,5}", n)` or `:PadLeft(5)` for fixed-width padding.
4. **Ranges need spaces around `..` after integer literals**:
   Writing `nums[1..4]` fails with `error XS9002: Parser: unexpected input '.4'` because the lexer reads `1.` as a floating-point literal. Write `nums[1 .. 4]`, `nums[.. 2]`, and `nums[2 ..]`.
5. **Assignment is `:=`, not `=`**:
   Single `=` is an equality operator in xBase (in Core, `=` as assignment triggers a warning or error unless `AllowOldStyleAssignments=true`). Always write `:=` for assignment and `==` for exact equality.
6. **Binary `~` is bitwise XOR; `^` and `**` are exponentiation**:
   `2 ^ 3` evaluates to `Math.Pow(2, 3)` (`8.0`), NOT bitwise XOR. Use `5 ~ 3` for bitwise XOR and `~flags` for bitwise NOT.
7. **`SWITCH` auto-breaks and forbids `EXIT`**:
   Do not write `EXIT` or `BREAK` to end a `CASE` in `SWITCH`; `EXIT` inside `SWITCH` is a compile error. Empty consecutive `CASE` labels fall through to the next non-empty case automatically.
8. **Default visibility is `PUBLIC` (not `private` / `internal`)**:
   Always write `PRIVATE`, `PROTECT`, or `INTERNAL` explicitly whenever you want encapsulation.
9. **Escaping keywords uses `@@`, not `@` — including xBase type names in Core**:
   `@x` is address-of / `REF`. Prefix hard keywords and xBase type tokens with `@@` whenever you use them as **local variables, parameters, record parameters, fields, or unqualified references** (`LOCAL @@date := "2026" AS STRING`, `LOCAL @@end := 10 AS INT`, `RECORD Event(@@Date AS STRING)`). Even in `Core`, unescaped `date`/`array`/`float`/`usual`/`symbol`/`currency`/`binary` in declarations fail with `XS9007` or `XS9002`. After `:` or `.` member access (`Random.Shared:Next`, `Console.In`, `range:End`), X# 3.1 Core accepts keywords directly, though `@@Next`/`@@In`/`@@End` also work and may be needed in older dialects.
   - Common hard keywords that require `@@` in declarations/unqualified expressions (`XSharpLexer.g4`): `ACCESS`, `AS`, `ASSIGN`, `BEGIN`, `BREAK`, `CASE`, `CAST`, `CLASS`, `DECLARE`, `DEFINE`, `DIM`, `DO`, `DOWNTO`, `ELSE`, `ELSEIF`, `END`, `EXIT`, `EXPORT`, `FIELD`, `FOR`, `FUNCTION`, `GLOBAL`, `HIDDEN`, `IF`, `IIF`, `INHERIT`, `INSTANCE`, `IS`, `LOCAL`, `LOOP`, `MEMBER`, `MEMVAR`, `METHOD`, `NAMEOF`, `NEXT`, `OTHERWISE`, `PARAMETERS`, `PRIVATE`, `PROCEDURE`, `PROTECTED`, `PUBLIC`, `RECOVER`, `RETURN`, `SELF`, `SEQUENCE`, `SIZEOF`, `STATIC`, `STEP`, `STRICT`, `SUPER`, `TO`, `TYPEOF`, `UNION`, `UPTO`, `USING`, `WHILE`, `CATCH`, `FINALLY`, `THROW` — plus xBase type tokens (`ARRAY`, `BINARY`, `CODEBLOCK`, `CURRENCY`, `DATE`, `FLOAT`, `PSZ`, `SYMBOL`, `USUAL`).
10. **Numeric type & suffix differences**:
    `LONGINT` (and `LONG`) is **32-bit** `System.Int32`, not 64-bit (use `INT64` / `UINT64`). Single-precision float suffix is **`S`/`s`** (`1.5s`), NOT `F`; double is `D`/`d`; decimal is `M`/`m`; unsigned int is `U`/`u`; `L`/`l` is 32-bit signed.
11. **Single quotes `'...'` are dialect-dependent**:
    In Core, Vulcan, and XBaseNet, `'a'` is a `CHAR` literal and `'abc'` is invalid. In VO, FoxPro, XPP, and Harbour, `'abc'` is a `STRING` literal. Use `c'a'` or `c"a"` for a `CHAR` literal across all dialects.
12. **Array indexing depends on `AZ` (`/az`)**:
    With `AZ=false` (default in many legacy dialects), CLR arrays are 1-based (`arr[1]` is the first element). With `AZ=true` (recommended for modern Core), arrays are 0-based (`arr[0]`), matching `.NET` APIs, `Index` (`^1`), and `Range` (`1 .. 4`).
13. **`FOR` upper bounds are inclusive, and `DOWNTO` subtracts `STEP`**:
    `FOR VAR i := 0 TO n - 1` iterates `0, 1, ..., n - 1` (like `i <= n - 1`). With `DOWNTO`, always use a **positive** `STEP` (`FOR VAR i := 6 DOWNTO 0 STEP 2` → `6, 4, 2, 0`); writing `DOWNTO ... STEP -2` lowers to `i -= (-2)` (`i += 2`) and creates an **infinite loop**! (With `TO`, use `STEP -2` to step downward.)
14. **Methods are non-`VIRTUAL` by default (unless `/vo3+`)**:
    Mark overridable base methods `VIRTUAL` and derived overrides `OVERRIDE` (enable `EnforceOverride=true` in modern projects so mistakes fail at compile time).
15. **`LOCAL FUNCTION` requires a block body, and top-level `FUNCTION` beats class `METHOD`**:
    Top-level functions and class methods support `=>` expression bodies, but `LOCAL FUNCTION` requires `RETURN ...` and `END FUNCTION` (using `=>` triggers `error XS8057`). Also watch name collisions: inside a class, an unqualified call matching both a class `METHOD` (static or instance) and a top-level `FUNCTION` resolves to the **top-level `FUNCTION`** (`warning XS9066`)—qualify with `ClassName.Method()` or `SELF:Method()`.
16. **No `#elif` preprocessor directive (silent skip trap!)**:
    X# has only `#if`, `#ifdef`, `#ifndef`, `#else`, and `#endif`. Writing `#elif` inside a false `#if` branch is **silently ignored with zero errors or warnings** (inside a true branch it fails with `XS9002`). Always nest `#if` inside `#else`.

## C# features NOT in X# syntax & pure-X# Roslyn capability matrix

Verified empirically against X# 3.1 (`XSharp.g4`, `XSharpTreeTransformationCore.cs`, and `.NET 8` Core builds).

### Supported modern .NET / Roslyn capabilities in pure X# 3.1
- **`GLOBAL::` root namespace alias**: `GLOBAL::System.Console.WriteLine(...)` works.
- **Consuming `Span<T>`, `ReadOnlySpan<T>`, and `Memory<T>`**: `text:AsSpan()[1 .. 4]`, `FOREACH VAR ch IN span`, and `arr:AsMemory(1, 2)` all compile and run cleanly.
- **`STATIC ABSTRACT`, `STATIC VIRTUAL`, and `STATIC CONSTRUCTOR` on interfaces**: Supported for .NET 7+ generic math (`WHERE T IS INumber<T>`, `T.Zero`, custom `STATIC ABSTRACT METHOD` contracts) and static interface initialization (`STATIC CONSTRUCTOR()`).
- **Record primary-constructor `[property: ...]` attributes & `TEXT TO ... ENDTEXT`**: `[property: JsonPropertyName("id")]` works on `RECORD` primary constructor parameters, and `TEXT TO var ... ENDTEXT` builds multiline strings via `StringBuilder` even in pure `Core` (when standard headers are enabled).

### C# features NOT supported in X# 3.1 syntax (avoid hallucinating)

| C# feature | Not supported in X# | Idiomatic pure-X# equivalent |
|---|---|---|
| `switch` expression (`x switch { 1 => "a", _ => "b" }`) | No | `SWITCH x ... CASE 1 ... OTHERWISE ... END SWITCH` (or helper method/function) |
| C# 9+ pattern matching (`CASE > 10`, `CASE 1 OR 2`, `x IS Person{Age := 18}`, `x IS [1, 2]`) | No (fails with `XS9002`) | Use `CASE n AS INT WHEN n > 10`, stacked empty `CASE` labels, `DO CASE`, or `IF x IS Person VAR p .AND. p:Age == 18` |
| Nullable array & tuple shorthand (`string[]?`, `string?[]`, `(int, string)?`) | No (fails with `XS9002`: `?` attaches only to `typeName`) | Use `List<STRING?>` / `IReadOnlyList<STRING?>` and `Nullable<ValueTuple<INT, STRING>>` |
| Target-typed `new()` (`List<int> xs = new();`) | No (`{}` is a literal array) | Always specify the type name: `VAR xs := List<INT>{}` |
| Bare tuple literal `(1, "a")` in expressions | No under `ModernSyntax=true` (`XS9224`: parsed as legacy comma expression list) | Write `TUPLE{1, "a"}` or `TUPLE(1, "a")` (bare `(INT, STRING)` works in type positions) |
| Open generic `typeof(List<>)` without space | No (`<>` lexes as `!=` → `XS9002`) | Insert a space: `TYPEOF(List< >)` (multi-arg `TYPEOF(Dictionary<,>)` needs no space) |
| Record `with { Age = 30 }` clone expression | No (`WITH` is a member-shorthand statement block) | Construct a new record instance or provide a helper method |
| Primary-constructor base arguments (`class Sub(int x) : Base(x)`) | No (`INHERIT Base(x)` fails with `XS9002`; note `RECORD Sub INHERIT Base` itself works) | Declare an explicit `CONSTRUCTOR(x AS INT)` calling `SUPER(x)` |
| C# 12 collection expression (`[1, 2, 3]`) & dict index initializer (`{ ["k"] = "v" }`) | No (`[...]` fails with `XS9002`) | `<INT>{1, 2, 3}`, `List<INT>{}{1, 2, 3}`, `Dictionary<K,V>{}{{"k", "v"}}` or `:Add("k", "v")` |
| Raw / multiline strings (`"""..."""` or multiline `@"..."`) | No (multiline `"..."` fails with `XS1039`) | Use `TEXT TO var ... ENDTEXT` (works in pure `Core` when standard headers are enabled), `e"a\nb"`, or concatenate across lines with `+ ;` |
| Interpolated string alignment (`$"{n,5}"`) | Silently ignored in X# 3.1 (prints `n` unpadded) | Use `String.Format("{0,5}", n)` or `:PadLeft(5)` / `:PadRight(5)` |
| `#elif` preprocessor directive | No (silently skipped in false `#if` branch; `XS9002` in true branch) | Nest `#if` inside `#else` |
| C# 7.3+ / 8+ generic constraints (`notnull`, `unmanaged`, `class?`) | No (`XS0246` / `XS9002`) | Use `CLASS`, `STRUCTURE`, base/interface types, and `NEW()`. When implementing a BCL interface method with `where T : notnull` (e.g., `ILogger.BeginScope<TState>`), use an **explicit interface implementation** (`METHOD ILogger.BeginScope<TState>(...)`) to avoid `XS0425` |
| C# 12 `using` tuple/pointer aliases (`using P = (int, string);`, `using unsafe ...`) | No (`XS9002`; generic type aliases `USING IntList := List<INT>` DO work) | Use a `RECORD`, `STRUCTURE`, or standard generic `USING Alias := Namespace.Type<T>` |
| Named `OUT VAR` (`TryParse(result := OUT VAR n)`) | No (`XS9002` / `XS9065`) | Pass `OUT VAR n` positionally or declare `LOCAL n` first and pass `result := OUT n` |
| Postfix null-forgiving operator (`expr!` / `null!`) | No (`!` is prefix logical NOT; fails with `XS9002`) | Null-check with `IF expr IS NOT NULL`, use nullable field `Type?`, or assign in `CONSTRUCTOR` |
| `ref struct` / `readonly struct` / `ref return` declarations | No (fails with `XS9002`) | Consume BCL `Span<T>`/`ReadOnlySpan<T>` directly; use regular `STRUCTURE` with `INITONLY` fields |
| `partial method` declarations | No (fails with `XS9002`) | Use `VIRTUAL` hook methods, events, or delegates |
| C#-targeted Roslyn Source Generators (`[GeneratedRegex]`, `[JsonSerializable]`, `[LoggerMessage]`, WinForms `ApplicationConfiguration`) | C# generators do not emit into pure `.xsproj` builds | Use pure-X# runtime APIs: `Regex{"...", RegexOptions.Compiled}`, `JsonSerializer` with shared `JsonSerializerOptions`, `LoggerMessage.Define<...>`, explicit `Application.SetHighDpiMode(...)` |
| `required` property modifier | No | Use primary constructor parameters or constructor + `AUTO GET INIT` |
| `file`-scoped types (`file class Foo`) | No | Use `INTERNAL CLASS Foo` |
| Top-level statements (outside FoxPro) | No in Core/VO/Vulcan/XPP/Harbour | Put startup code in `FUNCTION Start() AS VOID` (or `ASYNC FUNCTION Start() AS Task`) |
| `async` lambda shorthand (`async x => ...`) | No on `{ => }` lambda rule | Use `ASYNC DELEGATE(x AS Type) { ... }` or call an `ASYNC METHOD` from `{ x => RunAsync(x) }` |

## Next references

- Full syntax and literals: [basics.md](basics.md)
- Records, primary constructors, classes, properties, extension methods: [types-and-members.md](types-and-members.md)
- Operators, pattern matching, nullability, tuples: [expressions-and-calls.md](expressions-and-calls.md)
- Generics, lambdas, async streams, LINQ, scoped blocks: [advanced.md](advanced.md)
- ASP.NET Core, DI, JSON, xUnit, C# interop: [modern-dotnet-patterns.md](modern-dotnet-patterns.md)
