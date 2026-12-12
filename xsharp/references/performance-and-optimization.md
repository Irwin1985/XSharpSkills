# X# and .NET performance and optimization

Always measure before optimizing. X# compiles to standard .NET IL, so every CLR/JIT optimization applies—**plus** several X#-specific compiler switches and legacy runtime features (`USUAL`, `CLIPPER`, `/lb`, `/fox2`, `SetCollation`, unindexed RDD scans) can easily dominate runtime cost by 10x–100x if left active on hot paths.

## 1. Build, compiler, and JIT settings

- **Always benchmark and deploy Release builds**: `dotnet build -c Release` / `dotnet publish -c Release` sets `<Optimize>true</Optimize>` (enables IL optimizations and JIT inlining/devirtualization).
- **Startup speed**: For pure-Core console/service apps where cold start matters, `<PublishReadyToRun>true</PublishReadyToRun>` precompiles IL to native R2R images without the reflection/dynamic breakage of trimming or NativeAOT.
- **Assembly-level hygiene**:
  - Enable `<NoInit>true</NoInit>` on pure libraries that contain no `INIT1`–`INIT3` or `EXIT` procedures to skip empty module init hooks.
  - Keep `<VO2>false</VO2>` (`InitStrings` assigns `String.Empty` to every local string), `<InitLocals>false</InitLocals>`, and `<OVF>false</OVF>` on hot modern/Core assemblies where legacy implicit initialization or global overflow checking is unnecessary.
  - Mark non-inherited classes `SEALED CLASS` so the JIT can devirtualize and inline method calls (especially impactful in legacy projects with `/vo3+`, which marks all instance methods `VIRTUAL`).
  - Use `[MethodImpl(MethodImplOptions.AggressiveInlining)];` sparingly on tiny hot leaf helpers (remember the trailing `;`).

## 2. Eliminate X#-specific hot-path bottlenecks first

In mixed or migrated X# applications, removing legacy dynamic overhead almost always beats micro-optimizing algorithms:

| Bottleneck | Why it is expensive | Faster X# alternative |
|---|---|---|
| Late binding (`/lb+`, `Send()`, `IVarGet`/`IVarPut`) | Dynamic runtime lookup and dispatch on every member call (`XSharp.RT` docs warn against hot-path use). | Use typed interfaces/generics or early-bound classes; restrict `DYNAMIC` to COM automation boundaries. |
| Untyped `USUAL` / `/vo15+` / `/vo14+` (`FLOAT`) | Tagged runtime wrapper + repeated dynamic type checks and conversions on every arithmetic/call op. | Declare explicit CLR primitives (`INT`, `INT64`, `REAL8`, `DECIMAL`, `STRING`); set `VO15=false` and `VO14=false` in new/hot assemblies. |
| `CLIPPER` calling convention | Every call allocates a `PARAMS USUAL[]` array and unpacks positional locals at runtime. | Convert hot `CLIPPER` routines to typed `STRICT` signatures with explicit defaults/overloads (see [modernizing-legacy-code.md](modernizing-legacy-code.md)). |
| `/fox2+` (FoxPro parenthesized arrays) | Compiler/runtime dispatch to disambiguate `name(i)` array indexing vs function calls (`PropPage-Dialect` explicitly warns of slowdown). | Avoid `/fox2+` outside FoxPro compatibility modules that require `aItems(i)`. |
| Culture-sensitive string comparisons | Core `<`/`>` on `STRING` uses culture-sensitive rules; under `/vo13+`, `Clipper`/`Windows` collation adds per-comparison cost. | In Core hot paths use `String.CompareOrdinal` / `StringComparison.Ordinal`; in xBase runtime use `SetCollation(CollationMode.Ordinal)` when exact byte/code-unit order is acceptable. |
| Runtime macros (`MCompile`/`&`) & `ExecScript` | Compiles expressions dynamically and dispatches through dynamic scopes. | Never compile macros inside loops—cache compiled codeblocks/delegates or replace with compiled `{ x => ... }` lambdas. |

## 3. Modern .NET allocation and memory patterns in X#

Verified on X# 3.1 (`Core`, `.NET 8`, `Release`, `AZ=true`, `AllowDot=true`):

```xsharp
USING System
USING System.Buffers
USING System.Runtime.CompilerServices
USING System.Text
USING System.Text.Json
USING System.Text.RegularExpressions

PUBLIC STRUCTURE LargePoint
    PUBLIC INITONLY X AS REAL8
    PUBLIC INITONLY Y AS REAL8
    PUBLIC INITONLY Z AS REAL8
    PUBLIC CONSTRUCTOR(x AS REAL8, y AS REAL8, z AS REAL8)
        SELF:X := x ; SELF:Y := y ; SELF:Z := z
    END CONSTRUCTOR
END STRUCTURE

PUBLIC SEALED CLASS FastHelpers
    // Cache options and compiled Regex once — never allocate per call/request
    PRIVATE STATIC INITONLY _jsonOpts := JsonSerializerOptions{}{PropertyNameCaseInsensitive := TRUE} AS JsonSerializerOptions
    PRIVATE STATIC INITONLY _digits := Regex{"^\d+$", RegexOptions.Compiled} AS Regex

    // Declare `IN` to pass structs by readonly ref (omit `IN` at call sites: SumCoords(pt))
    [MethodImpl(MethodImplOptions.AggressiveInlining)];
    PUBLIC STATIC METHOD SumCoords(p IN LargePoint) AS REAL8 => p:X + p:Y + p:Z

    PUBLIC STATIC METHOD ParseSlice(line AS STRING) AS STRING
        VAR slice := line:AsSpan()[1 .. 4]            // zero-allocation ReadOnlySpan<CHAR> slice
        VAR buf := ArrayPool<BYTE>.Shared:Rent(256)   // pooled scratch buffer
        TRY
            VAR count := Encoding.UTF8:GetBytes(slice, buf)
            RETURN Encoding.UTF8:GetString(buf, 0, count)
        FINALLY
            ArrayPool<BYTE>.Shared:Return(buf)        // always return pooled buffers
        END TRY
    END METHOD
END CLASS
```

- **Strings in loops**: Use `StringBuilder` (pre-sized when length is roughly known) instead of `s += part` in loops.
- **Collections**: Replace untyped xBase `ARRAY` (`USUAL` slots + `AAdd`/`AScan` linear scans) with `T[]`, `List<T>`, `Dictionary<K, V>`, or `HashSet<T>` (`O(1)` lookup). Pass `StringComparer.Ordinal` or `StringComparer.OrdinalIgnoreCase` to string-keyed `Dictionary`/`HashSet` instances to avoid culture-sensitive hashing.
- **Zero-allocation structured logging & cached async**: Use `LoggerMessage.Define<...>` stored in `PRIVATE STATIC INITONLY` fields (the pure-X# alternative to C#'s `[LoggerMessage]` source generator) to eliminate per-call boxing and format parsing, and return `ValueTask<T>` from hot async methods that frequently complete synchronously from an in-memory cache (`RETURN ValueTask<INT>{cached}`).
- **Large value types**: Pass larger `STRUCTURE`s by readonly reference with `p IN MyStruct` (note: in X# syntax, write `IN` on the parameter declaration and pass `MyMethod(pt)` without `IN` at the call site).
- **Shared expensive instances**: Store `JsonSerializerOptions`, `Regex{"...", RegexOptions.Compiled}`, and `HttpClient` (via `IHttpClientFactory`) in `STATIC INITONLY` fields or DI singletons—recreating `JsonSerializerOptions{}` per call rebuilds reflection metadata caches every time.
- **Unmanaged memory (`MemCopy`/`MemSet`)**: X# 3.1 optimized `MemCopy()`/`MemSet()` for large unmanaged blocks; for managed byte arrays/buffers, prefer `Span<T>:CopyTo` / `Span<T>:Fill` / `Buffer.BlockCopy`.

## 4. DBF/RDD and SQL data-access optimizations

- **No Rushmore optimization in X# RDD (yet)**: Unlike VFP9, Rushmore query optimization is **not yet implemented** in `XSharp.RDD`. Unindexed `SET FILTER TO ...` or `LOCATE` on large tables performs full linear scans—use active index tags (`DbSetOrder`, `DbSeek`, `DbSetScope`, `KEYMATCH()`) instead, or offload heavy analytical queries to SQL Server/SQLite/PostgreSQL.
- **Cache field positions & avoid redundant transcoding**: Call `VAR namePos := FieldPos("NAME")` once before a `SCAN` / `DO WHILE !Eof()` loop and read via `FieldGet(namePos)` instead of repeating name resolution or `&cField` macro lookups on every record. Keep `SetAnsi(TRUE)` when DBF tables already store ANSI text to avoid repeated per-field OEM↔ANSI codepage conversion.
- **Batch I/O and detach observers**: Avoid `DbCommit()` inside row-by-row write loops, and unregister `CoreDb.Notify` / `IDbNotify` listeners during bulk imports.
- **EF Core & `XSharp.SQLRdd`**: Push filtering, sorting, and projection to the database (`WHERE`, `Select`, `.AsNoTracking()` for read-only queries) instead of pulling full tables into memory before filtering in X#.

## 5. Measuring and profiling

- **Quick micro-timing**: Use `Stopwatch.GetTimestamp()` / `Stopwatch.GetElapsedTime(started)` (never `DateTime.Now`).
- **Rigorous micro-benchmarks**: Create a small Release `Core` benchmark `.xsproj` referencing `BenchmarkDotNet` (ensure `<Optimize>true</Optimize>`).
- **Production/runtime diagnostics**: Use standard .NET CLI tools—`dotnet-counters` (GC, allocations, threadpool), `dotnet-trace` (CPU flamegraphs), and `dotnet-dump` (managed heap leaks).
- **Unmanaged `MemAlloc` leaks (VO/xBase)**: Enable `MemTrace(TRUE)` and inspect unreleased native blocks with `MemWalk(callback)` (see [common-runtime.md](common-runtime.md#files-memory-macros-symbols-and-codeblocks)).

Verified on X# 3.1 (.NET 8, `Core`, `-c Release`, `Optimize=true`, `NoInit=true`).
