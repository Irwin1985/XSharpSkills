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

## Migrating from Visual Objects (VO) to X#

When porting an existing Visual Objects codebase (or maintaining a `VOXporter` output), keep `<Dialect>VO</Dialect>` and the original VO compatibility switches (`VO1`–`VO17`, `AZ=false`, `LB`, `MemVar`) until the application compiles and passes end-to-end runtime verification; only then modernize incrementally (see [modernizing-legacy-code.md](modernizing-legacy-code.md)).

### Recommended VO → X# workflow

1. **Export & compile baseline**: Run `VOXporter` to convert VO repositories/AEFs into an X# solution, convert `.xsproj` files to SDK style, and replace local DLL/GAC links with X# 3 NuGet packages (`XSharp.VO`, plus `XSharp.VOSDK` on `net47`/`net472` or `XSharp.VOSDKTyped` on `net47`/`net8.0`).
2. **Replace native third-party VO libraries**: Native VO DLLs cannot load directly in .NET—replace libraries such as `bBrowser`, `ReportPro`, `FabTools`, `Xs2Ado` (`VO2Ado`), `SEUIXP`, and `RightSLE` with their .NET/X# ports.
3. **Preserve generated GUI & resource layout**: VO windows, dialogs, menus, and `.rc` / `.xsfrm` / `.xsmnu` files depend on VOSDK GUI assemblies (`VOGUIClasses.dll`, `net47` only) and generated `.prg` files. Keep UTF-8 BOMs out of `.rc` files (`XS9xxx` warnings) and trace resource IDs before moving files.
4. **Preserve dynamic OOP hooks**: `CreateInstance(#ClassName)`, `IsInstanceOf`, `IsAccess`, `IsAssign`, and `IsMethod` support dynamic VO frameworks and designers—confirm types remain registered and accessible before refactoring `ACCESS`/`ASSIGN` or renaming classes.

### Hard VO vs .NET / X# breaking differences to fix manually

| VO behavior | X# / .NET reality | Manual migration fix |
|---|---|---|
| Adding methods to classes in another module/library | .NET forbids adding methods to compiled types in external assemblies (`compat-VO`). | Rewrite as **extension methods** (`SELF` parameter in a `STATIC CLASS`) or **subclass** the target type. |
| `FOpen()` / `FCreate()` returning Win32 OS handles | X# returns managed `FileStream` table keys (`IntPtr`), **not** Win32 OS handles. | Never pass `FOpen()` handles to Win32 P/Invoke APIs; use `FileStream` / `SafeFileHandle` when an OS handle is required. |
| Closing a `MemAlloc` memory group frees all blocks | `XSharp.Core` allocates via `Marshal.AllocHGlobal`; closing a group does **not** auto-free blocks. | Free allocations explicitly with `MemFree()`; audit leaks using `MemTrace(TRUE)` and `MemWalk(callback)`. |
| `Axit()` deterministic cleanup | `Axit()` compiles to a GC finalizer running non-deterministically on the finalizer thread (cannot touch UI controls directly). | Move handle/resource cleanup into `IDisposable.Dispose()` (`USING VAR`) or explicit `Destroy()`/`Close()` methods. |
| 32-bit VO pointers & structs on 64-bit .NET | `LONGINT` is 32-bit while `PTR` (`IntPtr`) is 64-bit on `x64`, shifting `VOSTRUCT` field offsets and breaking 32-bit native DLLs/OCXs. | Use `PTR`/`NINT` for native handles, audit `VOSTRUCT` layouts, or pin `<PlatformTarget>x86</PlatformTarget>` while 32-bit native/OCX dependencies remain. |
| `XSharp.VOSDK` vs `XSharp.VOSDKTyped` | Untyped `XSharp.VOSDK` (including `VOGUIClasses`/`VOReportClasses`) targets **`net47` only**; `XSharp.VOSDKTyped` targets `net47` and `net8.0` (Console/System/RDD/SQL only). | Keep untyped VOSDK GUI apps on `net472` (or multi-target `net472;net8.0` for shared business/data libraries) until migrating UI to WinForms/WPF/Web. |
| Legacy Vulcan.NET runtime coexistence (BYOR removed in X# 3.0) | X# 3 no longer maps `USUAL`/`DATE` to Vulcan DLLs automatically. | When temporarily interoping with compiled Vulcan DLLs, convert `USUAL` via `(OBJECT)`, `DATE` via `(System.DateTime)`, and call `VulcanRTFuncs.Functions.*` explicitly. |

### Real-world `VOXporter` porting traps

- **Extension methods are invisible to late binding (`/lb` / `Send()`)**: Replacing a VO cross-assembly class method with an X# extension method (`SELF oEdit AS RichEdit`) works for early-bound calls, **but late-bound calls (`/lb` or `Send()`) do not discover extension methods**. Subclass the target type when callers rely on late binding—for example, `VOXporter` replaces VO's `App:Start()` method with `CLASS xApp INHERIT App` and a `[STAThread]; FUNCTION Start() AS VOID` calling `xApp{}:Start()`.
- **Method, property, and IVar name collisions**: .NET forbids a property and a method with the same name (`XS9046` / `XS0119`)—for example, VOSDK renamed `TextControl:Font` property to `:ControlFont` (keeping the `Font()` method). Same-named `INSTANCE` fields and `ACCESS`/`ASSIGN` members also collide (`VOXporter` prefixes backing fields with `_`).
- **Assembly name vs class name collision**: If an executable is named `Pizza.exe` and also declares `CLASS PIZZA`, X#'s synthesized `Pizza.Exe.Functions` namespace collides with the class name—rename either `<AssemblyName>` or the class.
- **VO OLE/COM indexed properties and COM event threads**: VO's `oSheet:[Range, "A1", "A1"]` translates to `oSheet:Range["A1", "A1"]`, which fails under late-bound `OBJECT` (`/lb`) because X# treats `["A1", "A1"]` as an array index. Switch COM variables to typed interop interfaces/PIAs (e.g., `Application` / `ApplicationClass`) or `DYNAMIC`. Also remember that COM event callbacks (such as Excel `WorkbookBeforeSave`) fire on a **separate COM thread**, not the UI thread—marshal UI updates before touching controls.
- **Win32 `@Func()` callbacks and VOSDK `SplitWindow` native DLL**: Raw `@MyFunc()` function pointers passed to Win32 APIs must be converted to managed delegates (and kept rooted against GC collection while native code holds the pointer). VOSDK `SplitWindow` depends on VO's native `Cato3spl.dll` (and `MSVCRT.dll`) deployed alongside the EXE under `<PlatformTarget>x86</PlatformTarget>`.
- **Dual VO/X# source & `VOXporter` `<NoWarn>` codes**: Wrap X#-only adjustments in `#ifdef __XSHARP__` when maintaining shared VO/X# source. Recognize legacy warnings commonly suppressed by `VOXporter` (`162` unreachable, `618` obsolete such as `CollectForced`, `649` unused private fields, `9025` missing return, `9032` return in `ASSIGN`/ctor/dtor, `9043` ambiguous cross-assembly function) so you fix rather than hide warnings in new code.

When a local X# reference checkout is available, see `XSharp.VO.Tests/OOPTests.prg`, `src/Samples/VOExporterExamples/After`, `docs/Help/Topics/Example-1..4`, and `docs/Porting/VO Port - Getting Started.md`.

Verified on X# Empordà 3.1 (.NET 8, `Dialect=VO`, `XSharp.VO` 3.1.0, `XSharp.RDD`): `USUAL`/array/codeblock, `CLIPPER`, `ErrorBlock`, date-format save/restore, and DBFNTX scan examples. With `AZ=true`, bracket indices become 0-based while `ADel(items, 2)` remains 1-based.
