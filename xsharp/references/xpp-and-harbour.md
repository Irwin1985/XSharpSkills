# Xbase++ (`XPP`) and Harbour dialects in X#

Use this guide when reading, maintaining, or porting Xbase++ (`<Dialect>XPP</Dialect>`) or Harbour (`<Dialect>Harbour</Dialect>`) projects. Always inspect the project's `.xsproj` first to confirm active switches (`LB`, `MemVar`, `Undeclared`, `InitLocals`, `VO*`, `XPP1`, `AZ`) and referenced runtime packages.

## Xbase++ (`XPP`) dialect

### Project setup and entry point
- Set `<Dialect>XPP</Dialect>` and reference the `XSharp.XPP` NuGet package (which depends on `XSharp.RT` and `XSharp.Core`).
- Typical XPP compatibility properties (matching the official XPP console template): `<LB>true</LB>`, `<MemVar>true</MemVar>`, `<Undeclared>true</Undeclared>`, `<InitLocals>true</InitLocals>`, `<Ins>true</Ins>`, `<NamedArgs>false</NamedArgs>`, plus VO compatibility switches as needed (`VO2`–`VO16`, and `/xpp1` for Xbase++ class/inheritance conventions).
- The standard Xbase++ entry point is **`FUNCTION Main(...)`** or **`PROCEDURE Main`** (instead of `Start`).

### Xbase++ class declaration syntax
XPP introduces a dedicated class syntax (`CLASS ... ENDCLASS`) with visibility sections, `CLASS VAR` static fields, `::` shorthand for `SELF:`, inline and out-of-class methods, and `Class():New(...)` instantiation:

```xsharp
// Dialect: XPP, PackageReference: XSharp.XPP
USING System

CLASS Person
    CLASS VAR Count AS INT                 // Static field (shared by class)
PROTECTED:
    VAR Id AS INT NOSAVE                   // NOSAVE emits [NonSerialized]
EXPORTED:
    VAR FirstName AS STRING
    VAR LastName AS STRING

    INLINE CLASS METHOD InitClass()        // Static constructor
        Count := 0
        RETURN

    INLINE METHOD Init(cFirst AS STRING, cLast AS STRING) // Compiles to .NET constructor
        Count += 1
        ::Id := Count                      // :: is shorthand for SELF:
        ::FirstName := cFirst
        ::LastName := cLast
        RETURN SELF

    INLINE METHOD FullName() AS STRING
        RETURN ::FirstName + " " + ::LastName

    // Forward declarations inside CLASS .. ENDCLASS use untyped parameter names (or omit params)
    SYNC METHOD MatchesLast(cLast)         // SYNC serializes concurrent calls
    ACCESS CLASS METHOD TotalCreated AS INT
ENDCLASS

// Out-of-class implementations specify full parameter & return types
METHOD Person:MatchesLast(cLast AS STRING) AS LOGIC
    RETURN Lower(::LastName) == Lower(cLast)

CLASS METHOD Person:TotalCreated() AS INT
    RETURN Count

CLASS Employee FROM Person
EXPORTED:
    VAR Role AS STRING
    INLINE METHOD Init(cFirst AS STRING, cLast AS STRING, cRole AS STRING)
        SUPER(cFirst, cLast)               // Base Init() is a .NET constructor -> call SUPER(...)
        ::Role := cRole
        RETURN SELF
ENDCLASS

FUNCTION Main() AS VOID
    LOCAL oEmp AS Employee
    oEmp := Employee():New("Ada", "Lovelace", "Engineer") // Employee{...} also works
    Console.WriteLine(oEmp:FullName() + " - " + oEmp:Role)
    Console.WriteLine(Person.TotalCreated)
    RETURN
```

Key XPP rules and caveats (verified on X# 3.1 / .NET 8):
- **Visibility sections**: `EXPORTED:` (`PUBLIC`), `PROTECTED:`, and `HIDDEN:` (`PRIVATE`) apply to all following members until the next section label.
- **Field modifiers**: `CLASS VAR` (static), `NOSAVE` (`[NonSerialized]`), `READONLY`, `SHARED`, and `ASSIGNMENT HIDDEN|PROTECTED|EXPORTED` (separate setter visibility).
- **Method & class modifiers**: `INLINE` (body declared inside `CLASS ... ENDCLASS`), `CLASS` (static), `SYNC` (synchronized lock), `DEFERRED` (`ABSTRACT`), `INTRODUCE` (`NEW`), `FINAL` (`SEALED`), `FREEZE`, and `ACCESS`/`ASSIGN` (property getter/setter).
- **Forward declarations vs implementations**: Parameter lists on forward declarations inside `CLASS ... ENDCLASS` accept **untyped names only** (`SYNC METHOD MatchesLast(cLast)`); adding `AS Type` on a forward declaration fails with `XS9002`. Put `AS Type` signatures on the out-of-class `METHOD ClassName:MethodName(...)` implementation.
- **`Init()` is a .NET constructor**: In derived XPP classes, chain to the base constructor with **`SUPER(args)`** (calling `SUPER:Init(args)` fails with `XS0117` / `XS7036`).
- **`FROM` vs `SHARING` (`warning XS9201`)**: `CLASS Derived FROM Base` compiles and emits `warning XS9201` noting that `FROM` is interpreted as `SHARING` because base-class instance variables are always shared in the .NET runtime. Use `SHARING` if you want to silence the warning.
- **`XSharp.XPP` runtime types**: Includes `XSharp.XPP.Abstract`, `XSharp.XPP.DataObject` (dynamic property bag via `NoIvarGet`/`NoIvarPut`), `ClassObject`, `StaticClassObject`, `XDocument`, `XError`, and XPP database/OOP/string/XML helpers.

## Harbour dialect

### Project setup and syntax notes
- Set `<Dialect>Harbour</Dialect>`. The official Harbour console template references `XSharp.RT` (with `VO15=true`, `Ins=true`, `NamedArgs=false`) and uses `FUNCTION Start() AS VOID STRICT` as its entry point.
- Reference `XSharp.Harbour` as well when porting code that relies on Harbour-specific compatibility functions or initialization:
  - `XSharp.Harbour` initializes Harbour numeric defaults via `InitHarbour()` (`SetDecimal(0)`, `SetDigit(10)`, `SetFixed(TRUE)`) and provides helpers such as `Hb_ADel(aArray, nPos, lAutoSize)` and `Hb_AIns(aArray, nPos, xValue, lAutoSize)`.
- **Lexical & preprocessor traits**:
  - Defines `__DIALECT_HARBOUR__` (see [preprocessor-and-commands.md](preprocessor-and-commands.md)).
  - Single-quoted `'...'` literals are **strings** (use `c'A'` for `CHAR`).
  - `&&` starts a single-line comment (use `.AND.` for logical AND).
  - 4-letter VO keyword abbreviations are enabled by default.
- **Compatibility boundary**: `XSharp.Harbour` is a lightweight compatibility layer over `XSharp.RT`, not a full drop-in replacement for every Harbour contrib/C extension. Verify Harbour-specific library APIs, headers, and array/string edge semantics against `XSharp.RT` and `XSharp.Harbour` tests before assuming parity.

Verified on X# 3.1 (.NET 8, `Dialect=XPP` with `XSharp.XPP` 3.1.0; Harbour notes grounded in `XSharp.Harbour`, `p_harbourconsole`, and `Dialect.cs`).
