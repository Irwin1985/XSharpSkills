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

## UI and migration (`XSharp.VFP.UI`)

- VFP UI classes (`Form`, `FormSet`, `Grid`, `PageFrame`, menus, `WAIT WINDOW`, `INPUTBOX`, `GETPRINTER`, `PUTFILE`, `LOCFILE`, `ON KEY LABEL`, `CursorAdapter`) live in `XSharp.VFP.UI`, a separate dependency from `XSharp.VFP`.
- Inspect form/resource assets and exporter-generated code before modifying UI classes. `VFPXporter` outputs and `docs/Porting/VFP Port - Getting Started.md` (when an X# reference checkout is available) provide migration context; verify every behavior against the active X# release and project tests.

Verified on X# 3.1 (.NET 8, `Dialect=FoxPro`, `FOX1`/`FOX2`/`FOX3`, `AllowDot=true`, `AllowOldStyleAssignments=true`, matching X# 3.1 `XSharp.VFP` runtime).
