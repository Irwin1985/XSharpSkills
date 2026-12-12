# Modernizing legacy X# codebases

Use this playbook when upgrading older X#, Visual Objects (VO), Vulcan, Visual FoxPro (VFP), Xbase++ (XPP), or Harbour projects to SDK-style `.NET 8/9/10+` projects and idiomatic X# 3.x.

> **Golden rule**: Never flip `<Dialect>`, `<AZ>`, or `<VO*>` switches silently on an existing codebase. Modernize in **three separate, verifiable stages** so regressions are easy to isolate.

## Stage 1 — `.xsproj`, target framework, and package modernization

### 1. Convert legacy non-SDK `.xsproj` to SDK-style
Old project files carry `ToolsVersion="4.0"`, explicit `<Compile Include="..."/>` lists, and `<Import Project="$(XSharpMsBuildDir)\XSharp.targets" />`. Convert to a clean SDK-style `.xsproj` while **preserving the existing `<Dialect>` and compatibility switches** first:

```xml
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Library</OutputType>
    <!-- Multi-target temporarily if migrating incrementally from .NET Framework -->
    <TargetFrameworks>net472;net8.0</TargetFrameworks>
    <Dialect>VO</Dialect>
    <AZ>false</AZ>
    <VO15>true</VO15>
    <RootNamespace>LegacyApp.Core</RootNamespace>
  </PropertyGroup>

  <ItemGroup>
    <!-- Replace local DLL HintPaths / GAC refs with X# 3 NuGet packages -->
    <PackageReference Include="XSharp.VO" Version="3.1.0" />
  </ItemGroup>

  <ItemGroup Condition="'$(TargetFramework)' == 'net472'">
    <!-- Keep net47-only dependencies (e.g., XSharp.VOSDK) isolated while porting -->
  </ItemGroup>
</Project>
```

- SDK-style X# projects automatically include `**/*.prg`, nest `*.xh` / `*.designer.prg` / `*.resx` files, and exclude `bin/` and `obj/`.
- Use conditional compilation `#ifdef NET8_0_OR_GREATER` (or `#ifdef NETFRAMEWORK`) to bridge .NET Framework vs .NET 8+ APIs during multi-targeting.
- **X# 3 NuGet migration**: Replace local `XSharp.*.dll` paths and removed BYOR (Bring Your Own Runtime, removed in X# 3.0) references with X# 3 NuGet packages (`XSharp.Core`, `XSharp.RT`, `XSharp.VO`, `XSharp.VFP`, `XSharp.XPP`, `XSharp.VOSDKTyped`). Note that untyped `XSharp.VOSDK` targets `net47` only; see [common-runtime.md](common-runtime.md).
- **DBF codepages on .NET 8+**: Before opening ANSI/OEM DBF files on .NET 8+, register codepages once at startup:
  ```xsharp
  System.Text.Encoding.RegisterProvider(System.Text.CodePagesEncodingProvider.Instance)
  ```
- **Choosing a target dialect**:
  - Keep `VO` / `FoxPro` / `XPP` / `Harbour` while porting existing code.
  - Consider **`XBaseNet`** (X# 3.1+) for modernized libraries that still need `USUAL`, `DATE`, `ARRAY`, or RDDs but want modern lexical rules (no `MEMVAR`, no `&&` comments, `'a'` as `CHAR`).
  - Extract pure business logic, APIs, and new services into **`Core`** projects (`AZ=true`, `Nullable=enable`, zero X# runtime dependency).

## Stage 2 — Incremental compiler hardening

Once the SDK-style project builds and tests pass, tighten compiler switches **one step at a time** (committing and testing between steps):

1. **`<VO15>false</VO15>`** — Require explicit types on locals and parameters instead of silently defaulting to `USUAL`.
2. **`<EnforceOverride>true</EnforceOverride>`** — Surface accidental method hiding vs `OVERRIDE`/`NEW` (note methods are non-`VIRTUAL` unless `/vo3+`).
3. **`<AllowOldStyleAssignments>false</AllowOldStyleAssignments>`** — Eliminate ambiguous `=` assignments in favor of `:=`.
4. **`<ModernSyntax>true</ModernSyntax>`** *(when leaving legacy lexical quirks behind)* — Disables `*` / `&&` comments and `[...]` bracketed strings; replace them with `//`, `.AND.`, and `"..."`.
5. **`<NamedArgs>true</NamedArgs>` and `<AllowDot>true</AllowDot>`** — Align with modern .NET and Core defaults (remember to audit any `i"{obj:Prop}"` interpolated strings if enabling `AllowDot=true`; use `{obj.Prop}` or a local variable inside `i"..."`).
6. **Nullable reference types**: Adopt `#nullable enable` file-by-file before enabling `<Nullable>enable</Nullable>` project-wide.

### High-risk switch: `AZ=false` → `AZ=true` (1-based → 0-based arrays)

Do **not** flip `<AZ>true</AZ>` casually on an existing project. Either keep legacy projects on `AZ=false` and put new code in `AZ=true` assemblies, or audit every call site below before flipping:

- **Direct array indexing**: `arr[1]` → `arr[0]`, and `arr[ALen(arr)]` / `arr[arr:Length]` → `arr[arr:Length - 1]` (or `arr[^1]`).
- **Loop bounds**: `FOR i := 1 TO arr:Length` → `FOR LOCAL i := 0 AS INT TO arr:Length - 1` (or convert to `FOREACH VAR item IN arr`, which is immune to `AZ`).
- **xBase runtime functions stay 1-based even with `AZ=true`**: `SubStr(s, 1, 3)`, `At("x", s)`, `ADel(arr, 2)`, `AIns(arr, 1)`, and `AScan(arr, val)` still use **1-based positions** regardless of `AZ`, while bracket indexing (`arr[0]`) becomes 0-based! Mixing both on the same variable is a common off-by-one bug.

## Stage 3 — Safe before → after refactoring patterns

### 1. `ACCESS` / `ASSIGN` → `PROPERTY`
Check whether callers rely on `VIRTUAL` overriding, `INSTANCE` field self-dispatch, or late-bound `Send(obj, #Name)` / `IsAccess` / `IsAssign` before converting.

```xsharp
// Legacy VO style
CLASS LegacyCustomer
    PROTECT _name AS STRING
    ACCESS FullName AS STRING
        RETURN SELF:_name
    ASSIGN FullName(cValue AS STRING)
        SELF:_name := cValue:Trim()
END CLASS

// Modern X# style (Core / XBaseNet / VO)
PUBLIC CLASS Customer
    PRIVATE _name := "" AS STRING
    PUBLIC PROPERTY FullName AS STRING
        GET => _name
        SET => _name := VALUE:Trim()
    END PROPERTY
END CLASS
```

### 2. `CLIPPER` → typed `STRICT` signatures
Before removing `CLIPPER`, audit every caller for omitted arguments (`Foo(1,,3)`), `PCount()`, `_ARGS()`, and `Default(REF arg, val)`. Replace omitted-argument patterns with explicit default parameter values or overloads:

```xsharp
// Legacy CLIPPER
FUNCTION FormatCode(cPrefix, nWidth) AS STRING CLIPPER
    Default(REF nWidth, 4)
    RETURN PadL(cPrefix, nWidth, "0")

// Modern typed signature
PUBLIC FUNCTION FormatCode(prefix AS STRING, width := 4 AS INT) AS STRING
    RETURN prefix:PadLeft(width, '0')
END FUNCTION
```

### 3. `BEGIN SEQUENCE ... RECOVER` → `TRY ... CATCH`
Trace every `BREAK value` path and check `VO17` and active `ErrorBlock()` handlers before rewriting: `BREAK` can throw arbitrary non-`Exception` payloads wrapped by the runtime, whereas `TRY`/`CATCH` operates on typed `System.Exception` hierarchies.

```xsharp
// Modern exception handling
PUBLIC FUNCTION ParsePort(text AS STRING) AS INT
    TRY
        RETURN Int32.Parse(text)
    CATCH ex AS FormatException
        THROW ArgumentException{i"Invalid port: {text}", NAMEOF(text), ex}
    END TRY
END FUNCTION
```

### 4. Mixed `ARRAY` → generic `List<T>` / `T[]` / `Dictionary<K, V>`
Legacy `ARRAY` stores heterogeneous `USUAL` items and `ADel(arr, pos)` shifts elements without shrinking (`ALen` stays unchanged with trailing `NIL` until `ASize`). Replace with strongly typed collections:

```xsharp
// Modern generic collections (0-based, strongly typed, auto-resizing)
VAR items := List<STRING>{}{"Alpha", "Beta", "Gamma"}
items:RemoveAt(1) // Removes "Beta" and shrinks Count to 2

VAR lookup := Dictionary<STRING, INT>{}{{"Alpha", 1}, {"Gamma", 3}}
```

### 5. `Init()` / `Axit()` → `CONSTRUCTOR` and `IDisposable` (`USING VAR`)
`Axit()` maps to a GC finalizer (non-deterministic, runs on the finalizer thread). Move unmanaged/handle cleanup into `IDisposable.Dispose()` and consume with `USING VAR`:

```xsharp
PUBLIC CLASS TempFileHandle IMPLEMENTS IDisposable
    PRIVATE INITONLY _stream AS FileStream

    PUBLIC CONSTRUCTOR(path AS STRING)
        _stream := File.OpenRead(path)
    END CONSTRUCTOR

    PUBLIC METHOD Dispose() AS VOID
        _stream:Dispose()
    END METHOD
END CLASS
```

### 6. `DEFINE` / `GLOBAL` / `MEMVAR` → `CONST` / `IOptions<T>` / DI services
- Replace `DEFINE` constants with typed `PUBLIC CONST` (or `STATIC INITONLY` for non-primitive values).
- Replace mutable `GLOBAL` and `PUBLIC`/`PRIVATE` memvar state with injected services and `IOptions<T>`—mutable globals are not thread-safe in ASP.NET Core, background workers, or `ASYNC`/`AWAIT` code. See [modern-dotnet-patterns.md](modern-dotnet-patterns.md) for DI and `IOptions<T>` patterns.

## Related references

- Recommended greenfield `.xsproj` & modern app recipes: [modern-dotnet-patterns.md](modern-dotnet-patterns.md)
- Visual Objects (VO) migration specifics & VOSDK: [vo.md](vo.md#migrating-from-visual-objects-vo-to-x)
- Visual FoxPro (VFP) migration paths & traps: [foxpro-vfp.md](foxpro-vfp.md#migrating-from-visual-foxpro-vfp-to-x)
- Compiler switches (`VO1`–`VO17`, `AZ`, `ModernSyntax`, `Nullable`): [compiler-options.md](compiler-options.md)
- Performance & eliminating legacy overhead (`/lb`, `USUAL`, `CLIPPER`, `/fox2`): [performance-and-optimization.md](performance-and-optimization.md)
- 7-dialect comparison matrix: [dialects.md](dialects.md)
- X# 3 NuGet packages & `XSharp.RT` vs .NET BCL mapping: [common-runtime.md](common-runtime.md)
