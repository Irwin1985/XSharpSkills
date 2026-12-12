# Visual Objects in X#

Use this guide when maintaining, debugging, or porting Visual Objects (`<Dialect>VO</Dialect>`) projects in X#. For step-by-step migration toward modern SDK-style .NET 8+ code, also see [modernizing-legacy-code.md](modernizing-legacy-code.md).

## Project and runtime

Select `<Dialect>VO</Dialect>` in an SDK-style `.xsproj` and reference the `XSharp.VO` NuGet package (matching the project's pinned version and target framework). Check installed templates with `dotnet new list xs`.

| Component | When to look there |
|---|---|
| `XSharp.Core` and `XSharp.RT` | Shared runtime support, including `USUAL`, `ARRAY`, and xBase functions. |
| `XSharp.VO` | VO compatibility functions and OOP helpers (depends on `XSharp.RT`). |
| `XSharp.VOSDK` / `XSharp.VOSDKTyped` | Ported VO application classes (GUI, SQL, RDD, system classes). Note `XSharp.VOSDK` targets `net47` only; see [common-runtime.md](common-runtime.md). |
| `XSharp.RDD` (in `XSharp.RT`) | DBF tables, work areas, and record drivers (`DBFNTX`, `DBFCDX`, `DBFVFP`). |

Inspect `VO15` when maintaining declarations with omitted types. Check `VO11` through `VO14` for arithmetic conversions, division, string comparisons, and floating-point literal behavior. `VO16` affects default Clipper constructors and `VO17` affects `BEGIN SEQUENCE`. Keep the application's active settings when reproducing legacy behavior. See [compiler-options.md](compiler-options.md) for shared and VO-specific settings.

## USUAL and runtime types

`USUAL` carries a value whose type can change at runtime. Check the current value before converting it for a typed .NET API. Use predicates such as `IsNil()`, `IsString()`, and `IsArray()` where appropriate. `NIL` represents an absent usual value, `NULL_OBJECT` represents a null object reference, and an empty string is a string value. Converting a null reference to `USUAL` can satisfy `IsNil()` and compare equal to `NULL_OBJECT`.

| VO type | Application use |
|---|---|
| `DATE` | xBase date values. Check empty dates before converting to .NET date types. |
| `CURRENCY` | Fixed-scale monetary values. Check conversions and rounding when crossing a .NET API boundary. |
| `SYMBOL` | Symbol values such as `#LastName`. Check the expected type before substituting a string. |
| `CODEBLOCK` | Executable xBase block such as `{|item| item}`, evaluated with `Eval` or supplied to a runtime function. |
| `PSZ` | Pointer-oriented string interop. Check encoding, ownership, and lifetime at the native call boundary. |

## Mixed arrays and callbacks

`ARRAY` holds mixed runtime values and can grow or shrink. The example below uses one-based brackets with `AZ=false` (check the project's `AZ` option before indexing). Runtime functions follow 1-based positions regardless of `AZ`: for example, `ADel(items, 2)` removes position two, shifts subsequent elements, and leaves the array length unchanged with `NIL` in the final slot—use `ASize` to trim that slot and `ALen` for element count.

```xsharp
USING System

FUNCTION Start() AS VOID STRICT
    LOCAL value AS USUAL
    LOCAL items AS ARRAY
    LOCAL identity AS CODEBLOCK

    value := NIL
    IF !IsNil(value)
        THROW Exception{"Expected NIL"}
    ENDIF
    value := 42
    IF (INT) value != 42
        THROW Exception{"Expected an integer"}
    ENDIF
    value := "VO"
    IF !IsString(value)
        THROW Exception{"Expected a string"}
    ENDIF

    items := {value, TRUE}
    AAdd(items, 7)
    IF (STRING) items[1] != "VO" .OR. ALen(items) != 3
        THROW Exception{"Unexpected array contents"}
    ENDIF
    ADel(items, 2)
    IF ALen(items) != 3 .OR. (INT) items[2] != 7 .OR. !IsNil(items[3])
        THROW Exception{"Unexpected deletion behavior"}
    ENDIF
    ASize(items, 2)
    IF ALen(items) != 2
        THROW Exception{"Unexpected array length"}
    ENDIF

    identity := {|item| item}
    IF (INT) Eval(identity, 7) != 7
        THROW Exception{"Unexpected block result"}
    ENDIF
    AEval(items, {|item| Console.WriteLine((OBJECT) item)})
    RETURN
```

For `.NET` lambdas vs xBase codeblocks see [advanced.md](advanced.md); for typed CLR arrays see [basics.md](basics.md).

## Legacy declarations to recognize

- `CLIPPER` marks a compatibility calling convention. Inspect the signature and call sites before replacing it with a typed signature.
- `ACCESS` and `ASSIGN` declare VO-style property getter and setter methods. Check both (and `INSTANCE` fields) before converting them to a `PROPERTY`.
- `DEFINE` declares a compile-time constant; `GLOBAL` declares a global member. Check visibility and storage before moving either into a class.
- `BEGIN SEQUENCE` and `RECOVER` use compatibility control flow. Trace `BREAK` paths and check `VO17` before rewriting as `TRY`/`CATCH`.
- `VOSTRUCT` and `UNION` are legacy native layout forms; see [interop-and-unsafe.md](interop-and-unsafe.md).

## Dynamic calls and error handlers

A `CLIPPER` routine inspects supplied arguments with `PCount()`, and omitted trailing arguments read as `NIL`. Before converting a `CLIPPER` routine to a typed `STRICT` signature, audit callers for omitted arguments and check the body for `PCount()` or `_ARGS()`.

```xsharp
FUNCTION CountSupplied(first, second) AS INT CLIPPER
    RETURN PCount()
```

`CountSupplied(42)` returns `1`. Keep helper names distinct from compiler intrinsics such as `ArgCount`.

- `Send(target, #Describe)` dispatches by symbol at runtime; overload resolution can depend on actual runtime argument types, not only declared variables.
- For direct late-bound calls (`target:Describe()`), inspect the declared type and whether late binding (`/lb`) is enabled.
- `ErrorBlock()` reads or replaces the active runtime error handler callback (returning the previous `CODEBLOCK`). Always restore the previous handler in `FINALLY`:

```xsharp
LOCAL previous := (CODEBLOCK) ErrorBlock() AS CODEBLOCK
TRY
    ErrorBlock({|err| FALSE})
    // Call the legacy operation whose error behavior you intend to change.
FINALLY
    ErrorBlock(previous)
END TRY
```

Check what recovery values the calling operation expects before choosing a handler return value.

## Dates, locale, and legacy APIs

`CToD()` and `DToC()` use the active runtime date format. Set it explicitly when parsing known legacy text and always restore the previous format in `FINALLY`:

```xsharp
LOCAL oldFormat := SetDateFormat("dd/mm/yyyy") AS STRING
TRY
    VAR parsed := CToD("15/02/2024")
    Console.WriteLine(DToC(parsed))
FINALLY
    SetDateFormat(oldFormat)
END TRY
```

`GetAppLocaleID()` and `SetAppLocaleID()` are VO APIs; the setter changes both `CurrentCulture` and `CurrentUICulture` on the calling thread—save and restore both if changing temporarily.

| VO API | Behavior to check |
|---|---|
| `SysObject()` | Reads the runtime's application object slot; the setter returns the supplied object. |
| `OClone(object)` | Uses .NET memberwise cloning; referenced objects remain shared. |
| `SetClipCompFunc`, `SetWinCompFunc`, `SetWinCompFlags`, `NationInit` | Obsolete compatibility implementations returning zero or a null pointer; do not rely on old initialization or collation hooks. |

## DBF work areas

A work area holds an open table and its record position. Calls such as `Eof()` and `DbSkip()` operate on the currently selected area unless qualified. On .NET 8+, register `CodePagesEncodingProvider.Instance` at startup before opening ANSI/OEM DBFs (see [data-access.md](data-access.md)). Always close opened areas and restore `Select()` in `FINALLY`:

```xsharp
FUNCTION ScanNames(path AS STRING) AS VOID
    VAR oldArea := Select()
    IF !DbUseArea(TRUE, "DBFNTX", path, "VOREAD", TRUE, TRUE)
        THROW System.Exception{"Could not open DBF"}
    ENDIF
    TRY
        DbGoTop()
        DO WHILE !Eof()
            System.Console.WriteLine((STRING) VOREAD->NAME)
            DbSkip()
        ENDDO
    FINALLY
        DbCloseArea("VOREAD")
        DbSelectArea(oldArea)
    END TRY
```

The last two flags request shared and read-only access. VOSDK data classes such as `DBServer` are a separate layer above the functional RDD API.

## VOSDK, GUI resources, and porting patterns

When maintaining larger ported VO applications, the original source, exporter-generated code, and referenced VOSDK libraries often define behavior more clearly than isolated snippets:

- **Dynamic OOP helpers**: `CreateInstance(#ClassName)`, `IsInstanceOf`, `IsAccess`, `IsAssign`, and `IsMethod` support dynamic VO frameworks and designers—confirm types are registered and members remain accessible before refactoring `ACCESS`/`ASSIGN` or renaming classes.
- **GUI, resources, and generated files**: VO windows, dialogs, menus, forms, and `.rc` / `.xsfrm` / `.xsmnu` resources usually involve VOSDK GUI assemblies and generated `.prg` files. Trace startup, generated classes, resource IDs, and designer-owned files together and preserve the existing project layout.
- **Porting original VO projects**: When comparing exporter output (such as `VOXporter` before/after projects), separate compiler behavior, `XSharp.VO` runtime behavior, VOSDK frameworks, RDD drivers, and third-party native dependencies before replacing components. When a local X# reference checkout is available, see `XSharp.VO.Tests/OOPTests.prg`, `src/Samples/VOExporterExamples/After`, and `docs/Porting/VO Port - Getting Started.md`.

Verified on X# Empordà 3.1 (.NET 8, `Dialect=VO`, `XSharp.VO` 3.1.0, `XSharp.RDD`): `USUAL`/array/codeblock, `CLIPPER`, `ErrorBlock`, date-format save/restore, and DBFNTX scan examples. With `AZ=true`, bracket indices become 0-based while `ADel(items, 2)` remains 1-based.
