# FoxPro and Visual FoxPro in X#

Use this guide for projects with `<Dialect>FoxPro</Dialect>` or containing Visual FoxPro commands, `DEFINE CLASS` definitions, or `XSharp.VFP` / `XSharp.VFP.UI` references. Always inspect `<Dialect>`, `/fox1`–`/fox3`, `AllowDot`, `AllowOldStyleAssignments`, `MemVar`, `Undeclared`, `LB`, and nearby `.prg` files—syntax acceptance and full VFP9 runtime equivalence are separate questions.

## Project setup and compiler switches

- Set `<Dialect>FoxPro</Dialect>` and reference `XSharp.VFP` (matching the installed X# compiler version—header/runtime version skew can cause UDC-expanded helpers such as `__SqlResolveName` or `__Vfp*` to emit `warning XS9073` and fail at runtime under `Undeclared=true`).
- Typical FoxPro project properties (matching `p_vfpconsole`): `<AllowDot>true</AllowDot>`, `<AllowOldStyleAssignments>true</AllowOldStyleAssignments>`, `<NamedArgs>false</NamedArgs>`, `<MemVar>true</MemVar>`, `<LB>true</LB>`, `<InitLocals>true</InitLocals>`, `<VO15>true</VO15>`, plus:
  - **`FOX1` (`/fox1`)**: Classes without an explicit base class inherit from `XSharp.VFP.Custom`.
  - **`FOX2` (`/fox2`)**: FoxPro-compatible parenthesized arrays (`aItems(1)`) and single-value array fill (note: can carry runtime overhead).
  - **`FOX3` (`/fox3`, X# 3.1)**: FoxPro-compatible dot syntax, `Cursor.Field` expressions inside codeblocks, `THISFORM` / `FindForm` rewriting, and improved member/static dot resolution. Also defines `__FOX3__` and is usable via `#pragma options("fox3", enable)`.

## Language, classes, cursors, and SQL example

FoxPro dialect supports `DEFINE CLASS ... ENDDEFINE`, `LPARAMETERS`, `DIMENSION` / `LOCAL ARRAY`, `WITH THIS ... ENDWITH`, `TEXT TO ... ENDTEXT`, `AND`/`OR`/`NOT`/`XOR` keywords, `ENDFOR`/`ENDFUNC`/`ENDPROC`/`ENDTRY`/`ENDWITH`, `SCAN ... ENDSCAN`, and VFP cursor/SQL commands:

```xsharp
// Dialect: FoxPro (FOX1=true, FOX2=true, FOX3=true, AllowDot=true, AllowOldStyleAssignments=true)
// PackageReference: XSharp.VFP (version aligned with installed X# compiler)
USING System

FUNCTION Start() AS VOID
    // Required on .NET 8+ before opening DBF/cursor files with ANSI/OEM codepages
    System.Text.Encoding.RegisterProvider(System.Text.CodePagesEncodingProvider.Instance)

    LOCAL loSvc, lcSummary, lcNote
    loSvc = CREATEOBJECT("OrderReporter")
    lcSummary = loSvc.RunReport()
    Console.WriteLine(lcSummary) // "Ada:300"

    TEXT TO lcNote NOSHOW
Line 1
Line 2
    ENDTEXT

    // Do NOT pre-declare `LOCAL loErr` in the same scope — CATCH TO declares loErr (avoids XS0136)
    TRY
        THROW Exception{"Simulated error"}
    CATCH TO loErr
        Console.WriteLine(loErr:Message)
    ENDTRY
    RETURN
ENDFUNC

DEFINE CLASS OrderReporter AS Custom
    cPrefix = ""

    FUNCTION Init()
        WITH THIS
            .cPrefix = ""
        ENDWITH
        RETURN .T.
    ENDFUNC

    FUNCTION RunReport()
        LOCAL lcResult
        CREATE CURSOR Orders (Cust C(10), Amount N(8, 2))
        INSERT INTO Orders VALUES ("Ada", 100)
        INSERT INTO Orders VALUES ("Ada", 200)
        INSERT INTO Orders VALUES ("Grace", 50)

        SELECT Cust, SUM(Amount) AS Total ;
            FROM Orders ;
            WHERE Amount >= 100 ;
            GROUP BY Cust ;
            INTO CURSOR Summary

        lcResult = ""
        SCAN
            lcResult = ALLTRIM(Summary.Cust) + ":" + ALLTRIM(STR(Summary.Total, 10, 0))
        ENDSCAN

        // Pass the alias name (or parenthesize expressions: USE IN (SELECT("Summary")))
        USE IN Summary
        USE IN Orders
        RETURN lcResult
    ENDFUNC
ENDDEFINE
```

## Key VFP → X# semantics and traps to verify

- **Null and logical values**: In FoxPro dialect, `NIL` evaluates to `FALSE`, whereas `.NULL.` translates to `NULL` (`.T.` / `.F.` are logical literals).
- **`CATCH TO loErr` scoping (`XS0136`)**: Unlike VFP9, `CATCH TO loErr` in X# declares `loErr` in the catch block scope—pre-declaring `LOCAL loErr` in the enclosing function fails with `error XS0136`.
- **`USE IN` alias expression**: Write `USE IN AliasName` (or parenthesize an expression: `USE IN (SELECT("AliasName"))` or call `DbCloseArea("AliasName")`). Unparenthesized `USE IN SELECT("AliasName")` can throw `Invalid alias specification` under X#'s UDC expansion.
- **Arrays & `[FoxArrayResultAttribute]`**: VFP array functions (`AMembers()`, `APrinters()`, `AUsed()`, `ATagInfo()`) and `SCATTER ARRAY` use FoxPro-compatible `__FoxArray` semantics; in X# 3.x, `[FoxArrayResultAttribute]` creates a private array variable when called with an undeclared variable.
- **VFP 3.1 runtime & SQL behaviors**:
  - `XSharp.VFP` includes `DBFVFP` (DBF/CDX/FPT), `DBC` database containers (`OPEN DATABASE`, `ADD TABLE`/`REMOVE TABLE`/`RENAME TABLE`, long field names), `CAST()`, `SCATTER`/`GATHER`, `CURSORTOXML()`/`XMLTOCURSOR()`, `KEYMATCH()`, `LOOKUP()`, `NEWOBJECT()`, `CPCONVERT()`/`GETCP()`, `_TALLY` (updated by `COUNT`, `REPLACE`, `DELETE`, `RECALL`, `SUM`, `AVERAGE`), and `XSharp.RDD.DataSession` isolation (`SELF:DataSession`).
  - `SET EXACT ON` in VFP dialect ignores trailing blanks (X# 3.1); `DELETE FROM` without a `WHERE` clause deletes all rows; `SET PATH TO ... ADDITIVE` appends folders; `STRTOFILE(..., .T.)` handles missing target files.
  - **VFP9 compatibility boundary**: Do not assume identical SQL/edge-case behavior without testing (for example, explicit `CROSS JOIN` is supported as an X# extension whereas VFP9 rejects it). When verifying subtle SQL or language quirks against Visual FoxPro 9, compare exact versions, error numbers, nulls, ordering, and optimizer states.

## Migrating from Visual FoxPro (VFP) to X#

### Realistic compatibility status and migration paths

100% drop-in VFP9 parity is not possible due to core VFP vs .NET runtime differences, and VFP compatibility layers in X# are at different maturity levels:
- **Mature**: X# FoxPro compiler syntax (`DEFINE CLASS`, `LPARAMETERS`, `FOR EACH`, `/fox1`–`/fox3`), `DBFVFP` RDD (DBF/CDX/FPT, VFP field types, auto-increment, NULLs, DBC commands), and core VFP commands/SQL.
- **Actively evolving**: Built-in VFP function edge cases, `XSharp.VFP.UI` (`Form`, `FormSet`, `Grid`, `PageFrame`, menus, `CursorAdapter`, `WAIT WINDOW`, `INPUTBOX`, `GETPRINTER`, `PUTFILE`, `LOCFILE`, `ON KEY LABEL`), and VFP FRX report rendering. Always test against the installed X# release.

Two pragmatic migration strategies (grounded in `VFP Port - Getting Started.md`):
1. **Incremental / hybrid bridge (recommended for large production VFP9 apps)**: Build new business logic, HTTP/JSON clients, cryptography, and services as X# `.NET` class libraries and call them from your existing VFP9 app via COM or .NET bridge tools (e.g., `wwDotNetBridge` / `FoxBridge`), migrating standalone utilities and WinForms tools first.
2. **Full project conversion via `VFPXporter`**: Converts PJX/VCX/SCX/MNX/FRX projects into X# solutions (X# 3.1 adds `KeepFolderStructure`, per-library projects, `WITH`/`ENDWITH` expansion, `=<`/`=>` operator normalization, and DBC metadata injection). Treat exporter output as a baseline—review UI assets (`XSharp.VFP.UI` is a separate dependency from `XSharp.VFP`) and test every form, query, and report.

### VFP9 → X# porting traps to audit

- **Bracketed strings and `#define`**: Unlike VFP9 (which expands `#define` macros inside `[...]`), **X#'s preprocessor does NOT expand `#define` inside `[...]` bracketed strings** (`[GREET]` stays literal `"GREET"`). Replace macro-dependent bracket strings with `"..."` + constants or explicit concatenation.
- **No Rushmore query optimization yet**: `XSharp.RDD` does not yet implement VFP9 Rushmore optimization—unindexed `SET FILTER` / `LOCATE` scans over large tables will be linear. Use active index tags (`SET ORDER`, `SEEK`, `KEYMATCH()`, `DbSetScope`) or move heavy queries to SQL Server/SQLite/`XSharp.SQLRdd` (see [performance-and-optimization.md](performance-and-optimization.md)).
- **32-bit FLLs, ActiveX, and OLE controls**: VFP FLL libraries cannot run natively in .NET, and 32-bit in-process ActiveX/COM controls require `<PlatformTarget>x86</PlatformTarget>` on Windows (or modern .NET replacements).
- **`XSharp.VFP` object & `Collection` runtime semantics**:
  - `XSharp.VFP.Empty` (base of `Abstract` → `Custom` and `Collection`) implements `IDynamicProperties` / `IDynamicProperties2` with `[AllowLateBinding]`, supporting runtime `AddProperty()` (including array property syntax like `AddProperty("Items(3)")`) and `RemoveProperty()`.
  - In X# 3.1, `Custom:NewObject(...)` returns `NULL_OBJECT` and `Custom:RemoveObject(...)` returns `FALSE`—use top-level `CREATEOBJECT()` / `NEWOBJECT()` or `Custom:AddObject()` instead. Designer methods (`ResetToDefault`, `ReadExpression`, `WriteExpression`, `ReadMethod`, `SaveAsClass`, `WriteMethod`, `ShowWhatsThis`) are `[Obsolete]` unsupported stubs.
  - `Custom:DESTRUCTOR()` invokes `SELF:Destroy()` on the GC finalizer thread—call `Destroy()` explicitly when cleanup touches UI controls or deterministic handles.
  - `XSharp.VFP.Collection` enforces **all-keyed or all-unkeyed** items based on the first `Add()` call (mixing keyed and unkeyed items throws an exception). Keyed collections store items in a `SortedList<STRING, OBJECT>`, so `oBefore`/`oAfter` positioning applies only to unkeyed collections.
- **Verifying VFP9 equivalence**: Never infer VFP9 runtime parity from compilation alone. When investigating subtle SQL, null, ordering, or command differences against Visual FoxPro 9, record exact versions (`VERSION(5)`), error numbers, inputs, and optimizer states (`SET OPTIMIZE`). When a local X# reference checkout is available, see `docs/Porting/VFP Port - Getting Started.md`.

Verified on X# 3.1 (.NET 8, `Dialect=FoxPro`, `FOX1`/`FOX2`/`FOX3`, `AllowDot=true`, `AllowOldStyleAssignments=true`, matching X# 3.1 `XSharp.VFP` runtime).
