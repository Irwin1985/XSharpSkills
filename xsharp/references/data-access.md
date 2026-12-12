# X# data access, RDDs, and SQL

First determine which data layer the application uses: **modern .NET data access** (ADO.NET, Dapper, EF Core), **functional DBF RDD APIs**, **XSharp.SQLRdd**, or **VOSDK `DBServer` classes**. Each has distinct packages, conventions, and runtime semantics.

## Modern .NET data access (Core and modern apps)

In modern X# applications (Core or any dialect on .NET 8+), standard .NET data libraries work natively without xBase work areas:

- **ADO.NET**: `Microsoft.Data.SqlClient`, `Npgsql`, `Microsoft.Data.Sqlite`, `System.Data.Common`. Use `USING VAR conn := ...` and `AWAIT conn:OpenAsync(ct)` with parameterized queries.
- **Micro-ORMs & ORMs**: Dapper (`QueryAsync<MyRecord>(...)`) and Entity Framework Core (`DbContext`, `DbSet<T>`, LINQ) work with X# `CLASS` and `RECORD` models.
- Remember to terminate attribute lines with `;` when annotating EF Core or data-model properties (e.g., `[Key];`, `[Required];`, `[Column("cust_id")];`).

## DBF tables and RDD work areas

DBF support is provided by `XSharp.RDD` (bundled in the `XSharp.RT` NuGet package). For work-area code examples, see [vo.md](vo.md#dbf-work-areas).

- **Modern .NET 8+ codepage prerequisite**: Before opening ANSI/OEM DBF files on .NET 8/9/10+, register legacy codepages once at application startup:
  ```xsharp
  System.Text.Encoding.RegisterProvider(System.Text.CodePagesEncodingProvider.Instance)
  ```
- **Choose the matching driver**: Common drivers include `DBFNTX`, `DBFCDX`, and `DBFVFP` (plus Advantage drivers where native client libraries are installed). Confirm the driver matches the table, index (`.ntx`/`.cdx`), and memo (`.dbt`/`.fpt`) format.
- **Track selected work areas & aliases**: Functions like `Eof()`, `FieldGet()`, and `DbSkip()` operate on the currently selected work area unless qualified (`ALIAS->FIELD` or `(alias)->(Eof())`). Save `Select()` and restore `DbSelectArea(oldArea)` in `FINALLY`; always close opened areas on both success and failure.
- **Orders, locking, and deleted records**: Set the intended index order before `DbSeek()` and match key expressions and collation (`SetCollation()`). Treat shared/exclusive open flags, record/file locking (`RLock()`/`FLock()`/`DbUnlock()`), deleted-record visibility (`SetDeleted()`), and memo/blob fields as explicit requirements.
- **Do not copy library project flags**: The `XSharp.Rdd` library's own internal build options (`AZ`, `AllowDot`, `EnforceSelf`) are not application defaults. Follow the target application's `.xsproj` settings and NuGet references.
- **Driver-specific features**: Advantage (ADS) functions require native ADS client libraries and platform support. Do not assume generic transaction semantics across plain DBF drivers.

### Workarea events (`CoreDb.Notify` and `IDbNotify`)

You can monitor or audit `CoreDb` workarea operations in two ways:

1. **Delegate event (`CoreDb.Notify`)**: Subscribe a function/method matching `XSharp.DbNotifyEventHandler(oRDD AS XSharp.RDD.IRdd, oEvent AS XSharp.DbNotifyEventArgs) AS VOID` with `CoreDb.Notify += Handler` and remove with `CoreDb.Notify -= Handler`.
2. **Client object (`IDbNotify`)**: Implement `XSharp.IDbNotify` (`METHOD Notify(oRDD AS XSharp.RDD.IRdd, oEvent AS XSharp.DbNotifyEventArgs) AS VOID`), register via `DbRegisterClient(notifier)`, and unregister via `DbUnRegisterClient(notifier)`.

```xsharp
// Non-Core dialect with XSharp.RT
FUNCTION AuditRdd(oRDD AS XSharp.RDD.IRdd, oEvent AS XSharp.DbNotifyEventArgs) AS VOID
    VAR aliasName := IIF(oRDD != NULL, oRDD:Alias, "(multi-area)")
    VAR eventType := oEvent:Type
    VAR eventData := oEvent:Data
    System.Console.WriteLine(i"{aliasName}: {eventType} -> {eventData}")
END FUNCTION

// Always unregister in FINALLY
CoreDb.Notify += AuditRdd
TRY
    // Perform DBF operations...
FINALLY
    CoreDb.Notify -= AuditRdd
END TRY
```

- **Guard against `NULL` `oRDD`**: Multi-area calls such as `DbCommitAll()` and `DbUnlockAll()` pass `oRDD == NULL`.
- **Inspect `oEvent:Type` (`DbNotificationType`) and `oEvent:Data`** (e.g., field name for `FieldPut`, record number for append/delete).
- **Avoid recursion and overhead**: Keep handlers tiny, **never manipulate workareas inside the handler**, and always unregister promptly before the listener goes out of scope. Internal RDD-to-RDD calls (such as `CreateOrder()` internally calling `GoTop()`) do not emit separate `CoreDb` events.

## SQL cursors and `DataTable` bridge (`XSharp.Data`)

`XSharp.Data.dll` (bundled inside the `XSharp.RT` NuGet package) provides .NET SQL data access helpers, VFP SQL cursor support, and data-aware classes/functions that expose DBF workareas or cursors as .NET `DataTable` / `DataSource` objects for data-bound UI or reporting components.

## SQL RDD (`XSharp.SQLRdd`)

`XSharp.SQLRdd` exposes SQL databases through xBase RDD/work-area abstractions.

- Inspect provider registration, connection configuration (e.g., `SqlRdd.Ini` or code-based config), metadata tables, and custom SQL server classes in the target project.
- Supported backends (SQL Server, ODBC, OLE DB, SQLite, etc.) have provider-specific packages, native drivers, SQL dialects, paging, NULL handling, key columns, updatable columns, and transaction behavior—do not assume behavior transfers unchanged across providers.

## VOSDK data servers (`DBServer`)

Migrated Visual Objects applications often wrap tables in VOSDK `DBServer` / `SQLSelect` subclasses (from `XSharp.VOSDK` or `XSharp.VOSDKTyped`). Search the project for `DBServer` and generated server classes, and preserve that data layer when making application changes.
