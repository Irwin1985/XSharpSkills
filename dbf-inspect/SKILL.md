---
name: dbf-inspect
description: Inspect binary DBF, DBC, FPT, DBT, CDX, and NTX xBase files strictly read-only without VFP9 or locking tables. Use to diagnose DBF format signatures, LDID codepages (SetAnsi/CodePagesEncodingProvider), field layouts, deleted rows, CDX/NTX index tag expressions, memo block sizes, or to generate starter X# RECORD / SQL DDL schemas.
---

# Inspect binary DBF, memo, and index files

Use this skill when debugging DBF/RDD encoding mismatches, inspecting legacy xBase tables or index tags, auditing table integrity, or modeling an existing DBF table in modern X# / SQL—without needing VFP9 installed or risking locks on live files.

## Safety guarantees

- [scripts/inspect-dbf.ps1](scripts/inspect-dbf.ps1) opens every file strictly **read-only with `FileShare.ReadWrite`** (`FileMode.Open, FileAccess.Read, FileShare.ReadWrite`).
- Zero third-party dependencies: runs natively on Windows PowerShell 5.1 and PowerShell 7+ using only the `.NET` BCL.
- Row scanning is bounded by `-MaxScanRows` (default `50000`) so multi-gigabyte tables inspect safely without hanging.

## Workflow

1. Run [scripts/inspect-dbf.ps1](scripts/inspect-dbf.ps1) (resolved relative to this skill directory) pointing `-Path` at a `.dbf`, `.dbc`, `.cdx`, `.ntx`, `.fpt`, or `.dbt` file.
   - When `-Path` is a `.dbf` or `.dbc`, the script automatically inspects adjacent structural `.cdx`, `.fpt`, and `.dbt` sidecar files when present (pass `-IndexPath` to inspect an external `.ntx` or non-structural `.cdx`).
2. Check the **Header & Codepage** output first:
   - **Signature byte**: Distinguishes dBase III+ (`0x03`/`0x83`), VO ANSI (`0x07`/`0x87`), FoxPro 2.x (`0xF5`), and Visual FoxPro (`0x30`/`0x31` AutoInc/`0x32` VarChar) — determines whether `DBFNTX`, `DBFCDX`, or `DBFVFP` is required.
   - **LDID codepage byte**: Maps directly to the Windows/DOS/Mac codepage and `IsAnsi` flag so you know whether `Encoding.RegisterProvider(CodePagesEncodingProvider.Instance)` (`.NET 8+`) and `SetAnsi(TRUE/FALSE)` match the table on disk.
   - **Size consistency**: Flags truncated files or unexpected record counts immediately.
3. Review **Fields**, **Memo header**, and **CDX/NTX tag expressions** (key expression, `FOR` filter, descending/unique flags, VFP collation) before writing `DbSeek()` / `DbSetScope()` / `INDEX ON` code.
4. Optionally pass `-SampleRows N` to preview decoded records or `-Emit XSharpRecord` / `-Emit SqlDdl` to scaffold a strongly typed X# 3.x `RECORD` or SQL `CREATE TABLE` definition.

## Common invocations

Inspect a DBF table, its structural `.cdx`/`.fpt`, and preview 5 rows:

```powershell
& ".\scripts\inspect-dbf.ps1" -Path .\Customers.dbf -SampleRows 5
```

Inspect a DBF together with a separate `.ntx` index file:

```powershell
& ".\scripts\inspect-dbf.ps1" -Path .\Orders.dbf -IndexPath .\OrdersByCust.ntx
```

Inspect a standalone `.cdx` or `.ntx` index file:

```powershell
& ".\scripts\inspect-dbf.ps1" -Path .\Customers.cdx
```

Generate a starter modern X# `RECORD` or SQL DDL from a DBF schema (or machine-readable `-Json`):

```powershell
& ".\scripts\inspect-dbf.ps1" -Path .\Customers.dbf -Emit XSharpRecord
& ".\scripts\inspect-dbf.ps1" -Path .\Customers.dbf -Emit SqlDdl
& ".\scripts\inspect-dbf.ps1" -Path .\Customers.dbf -Json
```

## Key parameters

| Parameter | Purpose |
|---|---|
| `-Path` | Path to `.dbf`, `.dbc`, `.cdx`, `.ntx`, `.fpt`, or `.dbt` file. |
| `-IndexPath` | Optional extra `.cdx` or `.ntx` file to inspect alongside a `.dbf`. |
| `-SampleRows` | Number of decoded sample records to display (default `0`, max `100`). |
| `-MaxScanRows` | Maximum rows scanned for active/deleted counts (default `50000`; `0` skips row scan). |
| `-Emit` | Optional schema generator: `None` (default), `XSharpRecord`, or `SqlDdl`. |
| `-Json` | Emits structured JSON output instead of formatted text. |
