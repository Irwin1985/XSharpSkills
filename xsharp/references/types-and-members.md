# Types and members

Use `CLASS ... END CLASS` for reference types, `RECORD ... END RECORD` (or `RECORD CLASS ... END CLASS`) for value-equality reference records, `RECORD STRUCTURE ... END STRUCTURE` for value-type records, `STRUCTURE ... END STRUCTURE` for managed value types, `INTERFACE ... END INTERFACE` for contracts, and `ENUM ... END ENUM` for named integral values. Compatibility forms (`VOSTRUCT`, `UNION`) are dialect-specific; confirm the project dialect before using them.

Examples below assume **modern X# 3.x** (Core dialect, .NET 8+, `AZ=true`, `Nullable=enable`).

## Records and primary constructors (X# 3.x)

X# 3.1 supports records (`RECORD`, `RECORD CLASS`, `RECORD STRUCTURE`) and **primary constructors** on `RECORD`, `CLASS`, and `STRUCTURE`. Positional records synthesize `init`-only properties, value-based `==`/`!=`/`Equals`/`GetHashCode`, `ToString()`, and `Deconstruct`.

```xsharp
NAMESPACE MyApp.Models

PUBLIC RECORD Person(Name AS STRING, Age AS INT)
    PUBLIC METHOD Describe() AS STRING => i"{Name} ({Age})"
END RECORD

PUBLIC RECORD CLASS Employee
    PUBLIC PROPERTY Id AS INT AUTO GET INIT
    PUBLIC PROPERTY FullName AS STRING AUTO GET INIT := ""
END RECORD

PUBLIC RECORD STRUCTURE Point2D(X AS REAL8, Y AS REAL8)
    PUBLIC METHOD DistanceSquared() AS REAL8 => X * X + Y * Y
END STRUCTURE

PUBLIC CLASS Greeter(prefix AS STRING)
    PUBLIC METHOD Greet(target AS STRING) AS STRING => i"{prefix}, {target}!"
END CLASS
```

- Records must still close with `END RECORD` (or `END CLASS` for `RECORD CLASS`, `END STRUCTURE` for `RECORD STRUCTURE`).
- **Record inheritance & base constructors**: `PUBLIC RECORD SubRec INHERIT BaseRec` is supported (including value equality across inherited properties). Primary-constructor `INHERIT Base(arg)` chaining is **not** supported in X# 3.1 syntax; when inheriting from a positional base record or forwarding arguments to a base constructor (such as EF Core `DbContext(options)`), write an explicit `CONSTRUCTOR(...)` calling `SUPER(...)`.
- X# does **not** have C#'s record `with { ... }` clone expression (`WITH` is a member-shorthand statement block); construct a new record instance or expose a helper method when copying with modifications.

## Classes, structures, interfaces, and enums

```xsharp
[Flags];
PUBLIC ENUM Permissions AS INT
    MEMBER None  := 0
    MEMBER Read  := 1
    MEMBER Write := 2
    MEMBER All   := Read | Write
END ENUM

PUBLIC INTERFACE IFormatter
    METHOD Format(value AS STRING) AS STRING
END INTERFACE

PUBLIC CLASS Job IMPLEMENTS IFormatter
    PRIVATE INITONLY _createdAt := DateTime.UtcNow AS DateTime
    PUBLIC CONST DefaultTitle := "Untitled" AS STRING

    PUBLIC PROPERTY Title AS STRING AUTO GET INIT := DefaultTitle
    PUBLIC PROPERTY IsReady AS LOGIC => !String.IsNullOrWhiteSpace(SELF:Title)

    PUBLIC CONSTRUCTOR()
        SELF(DefaultTitle)
    END CONSTRUCTOR

    PUBLIC CONSTRUCTOR(title AS STRING)
        SELF:Title := title
    END CONSTRUCTOR

    PUBLIC VIRTUAL METHOD Format(value AS STRING) AS STRING => i"[{SELF.Title}] {value}" // use . (AllowDot=true) or a local var inside i"..."
END CLASS

PUBLIC SEALED CLASS UrgentJob INHERIT Job
    PUBLIC CONSTRUCTOR(title AS STRING)
        SUPER(title)
    END CONSTRUCTOR

    PUBLIC OVERRIDE METHOD Format(value AS STRING) AS STRING => "URGENT " + SUPER:Format(value)
END CLASS
```

- **Inheritance & interfaces**: Classes use `INHERIT BaseType` and `IMPLEMENTS I1, I2`; interfaces inherit one or more base interfaces with **`INHERIT I1, I2`** (or `: I1, I2`, NOT `IMPLEMENTS`). X# 3.1 interfaces also support .NET 7+ `STATIC ABSTRACT` / `STATIC VIRTUAL` members (for generic math such as `WHERE T IS INumber<T>` and factory contracts) as well as **`STATIC CONSTRUCTOR()`** for static interface initialization.
- **Enums**: The `MEMBER` keyword before enum values is optional (`Low := 1` or `MEMBER Low := 1`), and underlying integral types use `AS` (or `INHERIT`), e.g., `ENUM Level AS BYTE`. Unlike C#, X# allows **implicit conversion from an enum to its underlying integer** (`LOCAL n := Color.Blue AS INT`) and direct enum–integer arithmetic/comparison (`Color.Red + 1`, `Color.Red == 1`); converting an integer back to an enum still requires an explicit cast (`(Color) 2`, else `error XS0266`).
- **Constructor chaining**: Call `SELF(args)` for another constructor on the same type or `SUPER(args)` for the base constructor. Unlike C#, `SUPER(...)` in X# does not strictly have to be the very first statement when not using chaining constraints, though keeping it first is cleanest.
- **Static constructors & destructors**: Declare `STATIC CONSTRUCTOR()` (no access modifier) and `DESTRUCTOR()` (finalizer; prefer `IDisposable` over finalizers).
- **Partial, static, and nested types**: Use `PARTIAL CLASS` to split definitions across files, `STATIC CLASS` for utility/extension-method containers, and nested `CLASS`/`STRUCTURE`/`ENUM`/`INTERFACE`/`DELEGATE` declarations directly inside a class (accessed as `Outer.Inner`; use `NEW` if hiding an inherited nested type). (Note: `PARTIAL METHOD`, `ref struct`, and `readonly struct` declarations are not in X# 3.1 syntax.)
- **Nested object & collection initializers**: Like C#, you can populate pre-initialized sub-object or collection properties directly inside `{...}` without repeating the inner type name: `OrderBox{}{Info := {Label := "urgent"}, Tags := {"vip", "new"}}`.
- **Legacy out-of-class VO members (for reading existing code)**: Outside `XPP`, older VO/X# code can declare `DECLARE METHOD Ping() AS STRING` inside a class and implement it outside as `METHOD Ping() AS STRING CLASS LegacyHolder` (or `CONSTRUCTOR() CLASS ...` / `DESTRUCTOR() CLASS ...`). In `Core`, the declaring class must be marked `PARTIAL CLASS` (otherwise `error XS0260`). Prefer inline members inside `CLASS ... END CLASS` in new code.

## Visibility and hierarchy modifiers

> **Important difference from C#**: Omitting an access modifier on a type, field, property, or method in X# makes it **`PUBLIC`** (not `internal` or `private`). Always specify `PRIVATE`, `PROTECT`, or `INTERNAL` explicitly for non-public members.

| Modifier | Synonym / notes | Scope / effect |
|---|---|---|
| `PUBLIC` | `EXPORT` | Visible everywhere (X# default when omitted). |
| `INTERNAL` | — | Visible only within the same assembly (or `InternalsVisibleTo`). |
| `PROTECT` | `PROTECTED` | Visible in declaring type and derived types. |
| `INTERNAL PROTECT` | `INTERNAL PROTECTED` | Visible in same assembly or derived types. |
| `PRIVATE` | `HIDDEN` | Visible only inside the declaring type. |
| `STATIC` | — | Context-dependent (4 meanings—see below). |
| `CONST` / `INITONLY` | — | Compile-time constant / runtime `readonly` field initialized inline or in constructor. |
| `VIRTUAL` / `OVERRIDE` / `NEW` | — | Polymorphic override / explicit hiding. Methods are **non-virtual** by default unless `/vo3+`. Enable `EnforceOverride=true` in modern projects. |
| `ABSTRACT` / `SEALED` | — | Must be overridden / cannot be inherited or further overridden. |
| `PARTIAL` / `EXTERN` / `VOLATILE` | — | Split type / external method (e.g., `[DllImport]`) / volatile field. |

Legacy VO `INSTANCE` fields bind inside the class through matching `ACCESS`/`ASSIGN` members rather than directly to the backing field; avoid in new modern code.

### Four meanings of `STATIC` & function-vs-method precedence

- **`STATIC CLASS` / member**: Type-level class, field, property, or method (same as C#).
- **`STATIC CONSTRUCTOR()`**: Type initializer on a `CLASS`, `STRUCTURE`, or (in X# 3.1) `INTERFACE`.
- **`STATIC FUNCTION` / `STATIC GLOBAL` / `STATIC DEFINE`**: **File-private** visibility (visible only within the declaring `.prg` file—multiple files in the same namespace may declare identical `STATIC FUNCTION`/`STATIC GLOBAL` names).
- **`STATIC LOCAL` / `LOCAL STATIC`**: Persistent routine-scoped variable initialized once per application run (requires an explicit `AS Type`; `STATIC VAR` fails with `XS9044`).
- **Name-resolution trap**: Inside a class, if an unqualified call matches both a class `METHOD` (static or instance) and a top-level `FUNCTION` in scope, **X# resolves to the top-level `FUNCTION`** (`warning XS9066`). Always qualify static methods with `ClassName.Method()` and instance methods with `SELF:Method()` when a top-level function shares the name.

## Properties and indexers

X# supports four property styles:

```xsharp
PUBLIC CLASS Account
    PRIVATE _balance := 0m AS DECIMAL
    PRIVATE INITONLY _tags := List<STRING>{} AS List<STRING>
    PRIVATE INITONLY _meta := Dictionary<STRING, STRING>{} AS Dictionary<STRING, STRING>

    // 1. Auto-property with asymmetric visibility and initializer
    PUBLIC PROPERTY Owner AS STRING AUTO GET PRIVATE SET := ""

    // 2. Init-only auto-property
    PUBLIC PROPERTY Id AS STRING AUTO GET INIT := ""

    // 3. Expression-bodied read-only property (also accepts single-line GET/SET:
    //    PUBLIC PROPERTY Name AS STRING GET _name SET _name := VALUE)
    PUBLIC PROPERTY HasFunds AS LOGIC => _balance > 0m

    // 4. Multi-line property with custom validation (block or => accessors)
    PUBLIC PROPERTY Balance AS DECIMAL
        GET => _balance
        SET
            IF VALUE < 0m
                THROW ArgumentOutOfRangeException{NAMEOF(VALUE)}
            ENDIF
            _balance := VALUE
        END SET
    END PROPERTY

    // Default indexer (C# `this[int index]`)
    PUBLIC PROPERTY SELF[index AS INT] AS STRING
        GET => _tags[index]
        SET => _tags[index] := VALUE
    END PROPERTY

    // Named indexed property (X# supports multiple indexed properties on one type)
    PUBLIC PROPERTY Meta[key AS STRING] AS STRING
        GET => _meta[key]
        SET => _meta[key] := VALUE
    END PROPERTY
END CLASS
```

- Inside `SET` and `INIT` accessors, the implicit incoming argument is `VALUE`.
- **Auto-property shorthand rules**: `PROPERTY Foo AS STRING AUTO` (no `GET`/`SET`) generates a **read-write** (`GET` + `SET`) auto-property; `AUTO GET` generates a **get-only** auto-property; writing `PROPERTY Foo AS STRING GET SET` without `AUTO` emits `warning XS9047` (still generates an auto-property).
- Default indexers use `SELF[...]` (invoked as `account[0]`). Unlike C#, X# also allows **named indexed properties** (`account:Meta["tier"]`).

## Methods, expression bodies, and extension methods

- **Expression-bodied members (`=>`)** are supported on methods, top-level functions, properties, property accessors (`GET =>`, `SET =>`, `INIT =>`), constructors, destructors, operators, and event accessors (`ADD =>`, `REMOVE =>`). (Note: `LOCAL FUNCTION` requires a block body with `END FUNCTION`.)
- **Explicit interface implementation**: Qualify the member with the interface name, e.g., `METHOD IDisposable.Dispose() AS VOID`.
- **Extension methods**: Put a `STATIC METHOD` inside a top-level `STATIC CLASS` and mark the first parameter with **`SELF`** (X#'s equivalent of C#'s `this` parameter modifier):

```xsharp
PUBLIC STATIC CLASS StringExtensions
    PUBLIC STATIC METHOD IsBlank(SELF text AS STRING?) AS LOGIC => String.IsNullOrWhiteSpace(text)
END CLASS

// Usage (once the namespace is in scope via USING):
// IF maybeText:IsBlank() ... ENDIF
```

## Events and delegates

```xsharp
PUBLIC DELEGATE ProgressHandler(percent AS INT) AS VOID

PUBLIC CLASS Downloader
    PUBLIC EVENT Progress AS ProgressHandler

    PRIVATE _raw AS EventHandler?
    PUBLIC EVENT Completed AS EventHandler
        ADD => _raw += VALUE
        REMOVE => _raw -= VALUE
    END EVENT

    PUBLIC METHOD Report(p AS INT) AS VOID
        IF SELF:Progress IS NOT NULL
            SELF:Progress(p)
        ENDIF
    END METHOD
END CLASS
```

Subscribe and unsubscribe with `+=` and `-=`.

## Attributes

Attributes precede declarations in square brackets (`[AttributeName(posArg, NamedProp := value)]`).

> **Critical line-continuation rule**: Because X# is line-oriented, an attribute placed on the line **above** a declaration **must end with `;`** (otherwise the parser fails with `error XS9002: Parser: unexpected End of Expression, are you missing a ']' ?`). Inline attributes on the same line do not need `;`.

```xsharp
[assembly: CLSCompliant(FALSE)]

[Obsolete("Use NewService instead"), Serializable];
PUBLIC CLASS LegacyService
    [JsonPropertyName("created_utc")];
    PUBLIC PROPERTY CreatedUtc AS DateTime AUTO GET SET
END CLASS
```

Multiple attributes can be comma-separated inside one `[Attr1, Attr2];` block or stacked on separate `;`-terminated lines. Supported targets include `assembly:`, `module:`, `class:`, `method:`, `property:`, `field:`, `return:`, `param:`, `event:`, `enum:`, `interface:`, `structure:`, `constructor:`, and `delegate:`—including `[field: NonSerialized];` on auto-properties, `[return: MaybeNull];` on methods, `[NotNullWhen(TRUE)]` inline on `OUT` parameters for `TryGet*` methods under `<Nullable>enable</Nullable>` (`METHOD TryLookup(k AS STRING, [NotNullWhen(TRUE)] v OUT STRING?) AS LOGIC`), and `[property: JsonPropertyName("item_id")]` directly on `RECORD` primary-constructor parameters (`PUBLIC RECORD Item([property: JsonPropertyName("item_id")] Id AS INT)`).

## Operators and conversions

Overload operators with `PUBLIC STATIC OPERATOR <symbol>(...) AS ReturnType`, or conversions with `IMPLICIT` / `EXPLICIT`:

```xsharp
PUBLIC STRUCTURE Amount
    PUBLIC INITONLY Value AS DECIMAL

    PUBLIC CONSTRUCTOR(value AS DECIMAL)
        SELF:Value := value
    END CONSTRUCTOR

    PUBLIC STATIC OPERATOR +(left AS Amount, right AS Amount) AS Amount => Amount{left:Value + right:Value}
    PUBLIC STATIC OPERATOR ==(left AS Amount, right AS Amount) AS LOGIC => left:Value == right:Value
    PUBLIC STATIC OPERATOR !=(left AS Amount, right AS Amount) AS LOGIC => left:Value != right:Value
    PUBLIC STATIC OPERATOR EXPLICIT(source AS Amount) AS DECIMAL => source:Value
END STRUCTURE
```

- Overloadable symbols: `+`, `-`, `!`, `~` (unary NOT and binary XOR), `++`, `--`, `TRUE`, `FALSE` (e.g., `PUBLIC STATIC OPERATOR TRUE(v AS FlagVal) AS LOGIC => v:Active`), `*`, `/`, `%`, `&`, `|`, `<<`, `>>`, `==`, `!=` (`<>`/`#`), `>`, `<`, `>=`, `<=` (plus `OPERATOR AND` / `OR`, which map to bitwise `&` / `|`).
- Do **not** overload `^` for XOR (in X#, `^` is exponentiation and `~` is bitwise XOR).

## XML documentation comments

Use triple slashes (`///`) directly before declarations, using standard .NET XML tags (`<summary>`, `<param>`, `<returns>`, `<remarks>`, `<see cref="..."/>`). Generic `cref` attributes accept braces (`cref="List{T}"`) as well as escaped angle brackets. Enable generation via `<DocumentationFile>` or `/doc:`.

Verified on X# 3.1 (.NET 8, Core dialect, `AZ=true`, `AllowDot=true`, `ModernSyntax=true`, `EnforceOverride=true`, `Nullable=enable`).
