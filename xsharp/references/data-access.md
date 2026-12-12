# X# data access, RDDs, and SQL

First determine which data layer the application uses: **modern .NET data access** (ADO.NET, Dapper, EF Core), **functional DBF RDD APIs**, **XSharp.SQLRdd**, or **VOSDK `DBServer` classes**. Each has distinct packages, conventions, and runtime semantics.

## Modern .NET data access (Core and modern apps)

In modern X# applications (Core or any dialect on .NET 8+), standard .NET data libraries work natively without xBase work areas:

- **ADO.NET**: `Microsoft.Data.SqlClient`, `Npgsql`, `Microsoft.Data.Sqlite`, `System.Data.Common`. Use `USING VAR conn := ...` and `AWAIT conn:OpenAsync(ct)` with parameterized queries.
- **Micro-ORMs & ORMs**: Dapper (`QueryAsync<MyRecord>(...)`) and Entity Framework Core (`DbContext`, `DbSet<T>`, LINQ) work with X# `CLASS` and `RECORD` models.
- Remember to terminate attribute lines with `;` when annotating EF Core or data-model properties (e.g., `[Key];`, `[Required];`, `[Column("cust_id")];`).

## DBF tables and RDD work areas

DBF support is provided by `XSharp.RDD` (bundled in the `XSharp.RT` NuGet package). For work-area code examples, see [vo.md](vo.md#dbf-work-areas).

- **Modern .NET 8+ codepage prerequisite**: Before opening ANSI/OEM DBF files on .NET 8/9/10+, register legacy codepages once at application startup (or ensure `XSharp.RuntimeState` is initialized first):
  ```xsharp
  System.Text.Encoding.RegisterProvider(System.Text.CodePagesEncodingProvider.Instance)
  ```
- **Choose the matching driver (`XSharp.RDD`)**: Confirm the driver matches the table, index, and memo format (and native client bitness for Advantage):

| Driver family | Driver names | Format & requirements |
|---|---|---|
| Standard DBF + index/memo | `DBFNTX` (`.dbt`/`.ntx`), `DBFCDX` (`.fpt`/`.cdx`), `DBFVFP` (`.fpt`/`.cdx` + VFP types/NULL/auto-inc/DBC) | Bundled in `XSharp.RDD` (`XSharp.RT` NuGet). Pure managed .NET. |
| Minimal / no-index DBF | `DBF` / `CAVODBF` (DBF only), `DBFDBT` (DBF + DBT), `DBFFPT` (DBF + FPT) | Bundled in `XSharp.RDD` when index support is not needed. |
| Advantage Database Server | `ADSADT`, `AXDBFCDX`, `AXDBFNTX`, `AXDBFVFP`, `Advantage.ADSADT`, `Advantage.AXSQLCDX`/`NTX`/`VFP` | Requires external native Advantage client libraries (`ACE32`/`ACE64`, `adsloc32`/`adsloc64`) matching process `<PlatformTarget>` (`x86` vs `x64`). |
| SQL-backed RDD | `XSharp.SQLRdd` | Separate library exposing SQL Server/ODBC/OLE DB/SQLite via RDD workareas. |

- **Thread-local workareas & concurrency (`Workareas.MaxWorkareas = 4096`)**: Each OS thread owns its own `Workareas` table (up to 4,096 areas per thread via `ThreadLocal<RuntimeState>`; VFP `DataSession` further isolates areas per session). Functions like `Eof()`, `FieldGet()`, and `DbSkip()` operate on the thread's currently selected area unless qualified (`ALIAS->FIELD` or `(alias)->(Eof())`). Save `Select()` and restore `DbSelectArea(oldArea)` in `FINALLY`, always close opened areas, and **never hold open workareas across `AWAIT` boundaries** in ASP.NET Core or async code (continuations may resume on a different thread; see [deployment-and-debugging.md](deployment-and-debugging.md#net-runtime-behavior-for-x-applications-coreclr-vs-net-framework)).
- **Orders, locking, deleted records, and Rushmore**: Set the intended index order before `DbSeek()` and match key expressions and collation (`SetCollation()`). Treat shared/exclusive open flags, record/file locking (`RLock()`/`FLock()`/`DbUnlock()`), deleted-record visibility (`SetDeleted()`), and memo/blob fields as explicit requirements. **Important performance note**: Rushmore query optimization is **not yet implemented** in `XSharp.RDD`—rely on index orders (`DbSetOrder`, `DbSeek`, `DbSetScope`, `KEYMATCH()`) rather than unindexed `SET FILTER` / `LOCATE` scans on large tables (see [performance-and-optimization.md](performance-and-optimization.md)).
- **Default driver & OEM/ANSI conversion (`RddSetDefault()`, `SetAnsi()`)**: Use `RddSetDefault("DBFCDX")` (or `"DBFVFP"`, `"DBFNTX"`, `"SQLRDD"`) to configure the thread's default RDD when `DbUseArea()`/`USE` omits a driver name, and check `SetAnsi()` (`SET ANSI` / `Set.CharSet`) whenever DBF character fields undergo OEM↔ANSI transcoding.
- **Do not copy library project flags**: The `XSharp.Rdd` library's own internal build options (`AZ`, `AllowDot`, `EnforceSelf`) are not application defaults. Follow the target application's `.xsproj` settings and NuGet references.
- **Transactions**: Do not assume generic ACID transaction semantics across plain DBF drivers.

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

`XSharp.SQLRdd` exposes SQL databases through xBase RDD/workarea abstractions (`"SQLRDD"` driver, buffered locally in an ADO.NET `DataTable`):

- **Providers**: Select a built-in provider with `SqlDbSetProvider("SqlServer" | "ODBC" | "OleDb" | "MySql" | "Oracle" | "PostgresSql" | "Sqlite")` (default is `"ODBC"`), or register a custom provider via `SqlDbRegisterProvider(name, type)`. Ensure the matching ADO.NET provider assembly/driver is referenced and matches your target framework and bitness.
- **Connections & ADO.NET pooling**: Open the default connection with `SqlDbOpenConnection(connStr [, callback])` or a named connection with `SqlDbOpenConnection("MyConn", connStr [, callback])`, and close with `SqlDbCloseConnection(nameOrHandle)`. **Web/multi-user apps**: By default `SqlDbCacheConnection(TRUE)` keeps connections open for the app lifetime (desktop pattern)—call **`SqlDbCacheConnection(FALSE)`** at startup in web/service apps so connections close and participate in ADO.NET connection pooling when tables close.
- **Table mode vs Query mode**:
  - **Table mode** (`USE MyConn::Customers VIA "SQLRDD"`): Read/write; emulates `RecNo()`/`Deleted()` via metadata-configured columns and translates `INDEX ON`/`SEEK` into SQL `CREATE INDEX`/`WHERE` clauses.
  - **Query mode** (`MyConn::SELECT * FROM Customers WHERE ...`): Read-only local `DataTable` by default (updates require an application callback); sort with SQL `ORDER BY` rather than local CDX indexes.
- **Metadata configuration**: Each `SqlDbConnection` resolves table/index/RecNo/Deleted metadata through its `MetadataProvider`—defaulting to `IniMetaDataProvider` (`SQLRDD.INI`), with built-in alternatives `DatabaseMetadataProvider` (`xs_tableinfo` and `xs_indexinfo` SQL tables), `CallBackDataProvider`, or a custom `IMetadataProvider`.
- **Provider variance**: SQL dialects, paging (`TOP`/`LIMIT`), NULL handling, key columns, updatable columns, and transaction behavior vary across backends—verify target-database behavior explicitly rather than assuming portability across providers.

## VOSDK data servers (`DBServer`)

Migrated Visual Objects applications often wrap tables in VOSDK `DBServer` / `SQLSelect` subclasses (from `XSharp.VOSDK` or `XSharp.VOSDKTyped`). Search the project for `DBServer` and generated server classes, and preserve that data layer when making application changes.
