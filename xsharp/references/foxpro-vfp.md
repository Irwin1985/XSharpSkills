# FoxPro and Visual FoxPro

Use this guide for projects with `<Dialect>FoxPro</Dialect>` or containing Visual FoxPro commands, `DEFINE CLASS` definitions, or `XSharp.VFP` / `XSharp.VFP.UI` references. Always inspect `<Dialect>`, `/fox1`–`/fox3`, `AllowDot`, `MemVar`, `Undeclared`, `LB`, and nearby `.prg` files—syntax acceptance and full VFP runtime equivalence are separate questions.

## Language, classes, and `/fox3` (X# 3.1)

FoxPro dialect supports top-level executable statements, `LPARAMETERS`, `DIMENSION`, `TEXT ... ENDTEXT`, `AND`/`OR`/`NOT`/`XOR` keywords, `ENDFOR`/`ENDFUNC`/`ENDPROC`/`ENDTRY`/`ENDWITH`, `SCAN ... ENDSCAN`, and VFP `DEFINE CLASS ... ENDDEFINE` declarations:

```xsharp
DEFINE CLASS Greeter AS Custom
    cPrefix = "Hello"

    FUNCTION Greet(cName)
        RETURN THIS.cPrefix + ", " + cName
    ENDFUNC
ENDDEFINE
```

- **Key FoxPro compiler switches**:
  - `FOX1` (`/fox1`): Classes without an explicit base class inherit from `XSharp.VFP.Custom`.
  - `FOX2` (`/fox2`): FoxPro-compatible parenthesized arrays and single-value array fill (note: can carry runtime overhead).
  - `FOX3` (`/fox3`, X# 3.1): FoxPro-compatible dot syntax, `Cursor.Field` expressions inside codeblocks, `THISFORM` / `FindForm` rewriting, and improved member/static dot resolution. Also defines `__FOX3__` and is usable via `#pragma options("fox3", enable)`.
- **Follow local project style**: Preserve whether the project uses `DEFINE CLASS` or X# `CLASS ... END CLASS`, and note that in FoxPro dialect `NIL` has the value `FALSE` while `.NULL.` translates to `NULL`.

## Data, cursors, and runtime (`XSharp.VFP`)

- VFP apps rely heavily on work areas, aliases, `DBFVFP` (DBF/CDX/FPT), `DBC` database containers (`OPEN DATABASE`, `ADD TABLE`, long field names), SQL/cursor commands (`SELECT ... INTO CURSOR`, `SCATTER`/`GATHER`, `CURSORTOXML`/`XMLTOCURSOR`), `_TALLY`, and `XSharp.RDD.DataSession` isolation (`SELF:DataSession`).
- On .NET 8/9/10+, register legacy codepages (`Encoding.RegisterProvider(CodePagesEncodingProvider.Instance)`) before opening DBF/FPT files.
- Check `SET EXACT` (note X# 3.1 ignores trailing blanks under `SET EXACT ON` in VFP dialect), `SET DELETED`, `SET PATH ... ADDITIVE`, null handling, and collation explicitly before altering queries or replacing commands with .NET APIs.

## UI and migration (`XSharp.VFP.UI`)

- VFP UI classes (`Form`, `FormSet`, `Grid`, `PageFrame`, menus, `WAIT WINDOW`, `INPUTBOX`, `GETPRINTER`, `ON KEY LABEL`, `CursorAdapter`) live in `XSharp.VFP.UI`, a separate dependency from `XSharp.VFP`.
- Inspect form/resource assets and exporter-generated code before modifying UI classes. VFPXporter outputs and `docs/Porting/VFP Port - Getting Started.md` (when an X# checkout is available) provide migration context; verify every behavior against the active X# release and project tests.
