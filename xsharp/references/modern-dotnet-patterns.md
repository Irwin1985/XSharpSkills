# Modern .NET application patterns in X#

Use this guide when building or modernizing .NET 8/9/10+ applications in X# 3.x. Every pattern below is grounded in the official X# 3 SDK templates and verified with the `dotnet` CLI.

> **Important**: Apply the greenfield `.xsproj` profile below only to **new** modern projects. For existing projects, preserve their `<Dialect>` and compiler switches unless the user explicitly asks to modernize them.

## Recommended greenfield `.xsproj` profile

For pure .NET applications with no legacy xBase dependencies, use `<Dialect>Core</Dialect>` with zero-based arrays and modern strictness flags:

```xml
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Exe</OutputType>
    <TargetFramework>net8.0</TargetFramework>
    <Dialect>Core</Dialect>
    <AZ>true</AZ>
    <AllowDot>true</AllowDot>
    <NamedArgs>true</NamedArgs>
    <ModernSyntax>true</ModernSyntax>
    <EnforceOverride>true</EnforceOverride>
    <Nullable>enable</Nullable>
    <ImplicitUsings>enable</ImplicitUsings>
    <RootNamespace>MyApp</RootNamespace>
  </PropertyGroup>
</Project>
```

- **Why each setting helps**: `AZ=true` aligns array indexing with .NET (`Span`, `Index`, `Range`, BCL APIs); `AllowDot=true` allows both `:` and `.` on instance members; `NamedArgs=true` enables `name := value`; `ModernSyntax=true` turns off legacy `*`/`&&` comments and `[...]` bracket strings; `EnforceOverride=true` catches accidental method hiding; `Nullable=enable` turns on null-state flow analysis; `ImplicitUsings=enable` auto-generates global usings for the selected SDK.
- **When to pick another dialect**: Use `<Dialect>XBaseNet</Dialect>` (plus `XSharp.RT`) if you need xBase types (`USUAL`, `DATE`, `ARRAY`) or RDDs without memvars/legacy comments; match `<Dialect>VO</Dialect>`, `FoxPro`, `XPP`, `Harbour`, or `Vulcan` when maintaining or porting legacy codebases.

## Modern X# design guidelines

When writing new X# 3.x code on `.NET 8+`:

- **Choose the right type shape**: Use `RECORD` for immutable DTOs and value-equality domain models, `STRUCTURE` / `RECORD STRUCTURE` for small value types (pass larger structs with `p IN MyStruct`), and `SEALED CLASS` by default unless a class is intentionally designed for inheritance (`VIRTUAL`/`OVERRIDE`).
- **Keep pure domain libraries in `Core`**: Even in solutions that maintain legacy VO/VFP UI or RDD adapters, isolate core domain logic, HTTP/JSON clients, and web APIs in `<Dialect>Core</Dialect>` (`AZ=true`, `Nullable=enable`, zero `XSharp.RT` dependency).
- **Avoid global/static mutable state in web and async code**: Do not use `GLOBAL`, `STATIC LOCAL`, `MEMVAR`, or open DBF workareas across `ASYNC`/`AWAIT` or ASP.NET Core requests (`RuntimeState` and `Workareas` are `ThreadLocal`; continuations can hop ThreadPool threads). Inject services and `IOptions<T>` via primary constructors instead.
- **Follow async and resource discipline**: Always propagate `CancellationToken` on async I/O, never block on tasks with `:Result` / `:Wait()` in ASP.NET Core or UI threads, and prefer `IDisposable`/`IAsyncDisposable` (`USING VAR`, `BEGIN USING AWAIT`) over `DESTRUCTOR()` / `Axit()`.
- **Public API hygiene**: Specify visibility explicitly (`PRIVATE`, `PROTECT`, `INTERNAL`, `PUBLIC`—never rely on X#'s `PUBLIC` default), use consistent PascalCase on public types/members so case-sensitive C# consumers interoperate cleanly, and prefer typed .NET primitives/collections over `USUAL`/`ARRAY` at public boundaries.
- **Performance mindset**: Avoid `/lb+`, `CLIPPER`, `USUAL`, and per-request `JsonSerializerOptions{}` or uncompiled `Regex` allocations on hot paths; see [performance-and-optimization.md](performance-and-optimization.md).

## ASP.NET Core Web APIs (Minimal APIs and Controllers)

Use `<Project Sdk="Microsoft.NET.Sdk.Web">` (identical to C# ASP.NET Core projects). Both Minimal APIs (`MapGet`/`MapPost`) and attribute-routed Controllers work cleanly, including **primary-constructor dependency injection**:

```xsharp
USING Microsoft.AspNetCore.Builder
USING Microsoft.AspNetCore.Http
USING Microsoft.AspNetCore.Mvc
USING Microsoft.Extensions.DependencyInjection

NAMESPACE MyWebApi

PUBLIC RECORD TodoItem(Id AS INT, Title AS STRING, Done AS LOGIC)
END RECORD

PUBLIC INTERFACE ITodoStore
    METHOD GetAll() AS IReadOnlyList<TodoItem>
    METHOD Add(title AS STRING) AS TodoItem
END INTERFACE

PUBLIC CLASS InMemoryTodoStore IMPLEMENTS ITodoStore
    PRIVATE INITONLY _items := List<TodoItem>{} AS List<TodoItem>

    PUBLIC METHOD GetAll() AS IReadOnlyList<TodoItem> => _items

    PUBLIC METHOD Add(title AS STRING) AS TodoItem
        VAR item := TodoItem{_items:Count + 1, title, FALSE}
        _items:Add(item)
        RETURN item
    END METHOD
END CLASS

[ApiController];
[Route("api/[controller]")];
PUBLIC CLASS TodosController(store AS ITodoStore) INHERIT ControllerBase
    [HttpGet];
    PUBLIC METHOD GetTodos() AS ActionResult<IReadOnlyList<TodoItem>> => Ok(store:GetAll())

    [HttpPost];
    PUBLIC METHOD CreateTodo([FromBody] title AS STRING) AS ActionResult<TodoItem> => Ok(store:Add(title))
END CLASS

FUNCTION Start(args AS STRING[]) AS VOID
    VAR builder := WebApplication.CreateBuilder(args)
    builder:Services:AddSingleton<ITodoStore, InMemoryTodoStore>()
    builder:Services:AddControllers()

    VAR app := builder:Build()
    app:MapGet("/health", { => Results.Ok("ok") })
    app:MapGet("/todos-minimal", { store AS ITodoStore => Results.Ok(store:GetAll()) })
    app:MapControllers()
    app:Run()
END FUNCTION
```

- Remember the **trailing `;`** on every standalone attribute line (`[ApiController];`, `[Route(...)];`, `[HttpGet];`).
- Multiline fluent builder chains also use trailing `;` (e.g., `policy:AllowAnyOrigin() ;` on each line).
- For async route handlers returning `Task`, call an `ASYNC METHOD` from the lambda (`{ ctx AS HttpContext => HandleAsync(ctx) }`) or use `ASYNC DELEGATE(...) { ... }`.

## JSON serialization (`System.Text.Json`)

Standard .NET `System.Text.Json` works with `RECORD`, `CLASS`, `[JsonPropertyName("...")];`, and escaped keywords (`@@Date`):

```xsharp
USING System.Text.Json
USING System.Text.Json.Serialization

PUBLIC CLASS EventPayload
    [JsonPropertyName("user_name")];
    PUBLIC PROPERTY UserName AS STRING AUTO GET SET := ""

    [JsonPropertyName("date")];
    PUBLIC PROPERTY @@Date AS STRING AUTO GET SET := ""
END CLASS

FUNCTION RoundTripJson() AS EventPayload?
    VAR options := JsonSerializerOptions{}{PropertyNameCaseInsensitive := TRUE, WriteIndented := TRUE}
    VAR payload := EventPayload{}{UserName := "ada", @@Date := "2026-12-12"}
    VAR json := JsonSerializer.Serialize(payload, options)
    RETURN JsonSerializer.Deserialize<EventPayload>(json, options)
END FUNCTION
```

- **Pure-X# JSON note**: C#-targeted Roslyn source generators (`[JsonSerializable]`, `[GeneratedRegex]`) do not emit code into pure `.xsproj` builds. Use standard `JsonSerializer.Serialize/Deserialize` with a shared `JsonSerializerOptions` instance (and `Regex{"...", RegexOptions.Compiled}` for compiled regexes).

## Hosted workers, configuration, logging, and typed `HttpClient`

Use `Microsoft.Extensions.Hosting` and `Microsoft.Extensions.Http` with primary-constructor DI, `IOptions<T>`, `ILogger<T>`, `BackgroundService`, and `GetFromJsonAsync<T>`:

```xsharp
USING System
USING System.Net.Http
USING System.Net.Http.Json
USING System.Threading
USING System.Threading.Tasks
USING Microsoft.Extensions.DependencyInjection
USING Microsoft.Extensions.Hosting
USING Microsoft.Extensions.Logging
USING Microsoft.Extensions.Options

NAMESPACE MyWorker

PUBLIC CLASS WorkerOptions
    PUBLIC PROPERTY BatchSize AS INT AUTO GET SET := 10
    PUBLIC PROPERTY Greeting AS STRING AUTO GET SET := "Hello"
END CLASS

PUBLIC RECORD StatusDto(Status AS STRING)
END RECORD

PUBLIC CLASS StatusClient(http AS HttpClient)
    PUBLIC ASYNC METHOD GetStatusAsync(ct AS CancellationToken) AS Task<StatusDto?>
        RETURN AWAIT http:GetFromJsonAsync<StatusDto>("/status", ct)
    END METHOD
END CLASS

PUBLIC CLASS PollWorker( ;
    options AS IOptions<WorkerOptions>, ;
    logger AS ILogger<PollWorker>, ;
    client AS StatusClient ;
) INHERIT BackgroundService

    PROTECTED OVERRIDE ASYNC METHOD ExecuteAsync(stoppingToken AS CancellationToken) AS Task
        VAR opts := options:Value
        VAR status := AWAIT client:GetStatusAsync(stoppingToken)
        VAR statusText := status?:Status ?? "unknown"
        logger:LogInformation("Worker started: {Greeting}, batch={BatchSize}, status={Status}", ;
            opts:Greeting, opts:BatchSize, statusText)
    END METHOD
END CLASS

ASYNC FUNCTION Start(args AS STRING[]) AS Task
    VAR builder := Host.CreateApplicationBuilder(args)
    builder:Services:Configure<WorkerOptions>(builder:Configuration:GetSection("Worker"))
    builder:Services:AddHttpClient<StatusClient>({ client => ;
        client:BaseAddress := Uri{"https://api.example.com"} ;
    })
    builder:Services:AddHostedService<PollWorker>()

    // Case-insensitivity trap: do NOT name this local `host`, or it shadows `Host` above (XS0841)
    USING VAR appHost := builder:Build()
    AWAIT appHost:RunAsync()
END FUNCTION
```

- **Case-insensitivity shadowing trap**: Never write `USING VAR host := builder:Build()` in the same method as `Host.CreateApplicationBuilder(args)`—because X# is case-insensitive by default, `host` shadows the static `Host` type and fails with `error XS0841: Cannot use local variable 'Host' before it is declared`. Use a distinct name such as `appHost`.
- **High-performance structured logging (`LoggerMessage.Define`) & testable time (`TimeProvider`)**: Because C#'s `[LoggerMessage]` Roslyn source generator does not emit code in pure `.xsproj` builds, cache `LoggerMessage.Define<...>` delegates in `PRIVATE STATIC INITONLY` fields for zero-allocation structured logging on hot paths. On `.NET 8+`, inject `TimeProvider` (register `TimeProvider.System` in DI) instead of calling `DateTime.UtcNow` directly so time-dependent logic stays unit-testable:
  ```xsharp
  PRIVATE STATIC INITONLY _logProcessed := LoggerMessage.Define<STRING, INT>( ;
      LogLevel.Information, ;
      EventId{1001, "ItemProcessed"}, ;
      "Processed {Name} with count {Count}") AS Action<ILogger, STRING, INT, Exception?>
  // Invoke: _logProcessed(logger, name, count, NULL)
  ```

## Entity Framework Core

Standard EF Core (`Microsoft.EntityFrameworkCore`, `Microsoft.EntityFrameworkCore.Sqlite`, `Microsoft.EntityFrameworkCore.SqlServer`, etc.) works in pure Core X# projects:

```xsharp
USING System.ComponentModel.DataAnnotations
USING System.Linq
USING Microsoft.EntityFrameworkCore

NAMESPACE MyApp.Data

PUBLIC CLASS Customer
    [Key];
    PUBLIC PROPERTY Id AS INT AUTO GET SET

    [MaxLength(100)];
    PUBLIC PROPERTY Name AS STRING AUTO GET SET := ""

    PUBLIC PROPERTY Email AS STRING AUTO GET SET := ""
END CLASS

// Explicit CONSTRUCTOR + SUPER(options) is required; primary-ctor `INHERIT DbContext(options)` is not in X# 3.1
PUBLIC CLASS AppDbContext INHERIT DbContext
    PUBLIC CONSTRUCTOR(options AS DbContextOptions<AppDbContext>)
        SUPER(options)
    END CONSTRUCTOR

    PUBLIC PROPERTY Customers AS DbSet<Customer> GET SELF:Set<Customer>()

    PROTECTED OVERRIDE METHOD OnModelCreating(modelBuilder AS ModelBuilder) AS VOID
        modelBuilder:Entity<Customer>({ entity =>
            entity:HasIndex({ c => c:Email }):IsUnique()
            entity:Property({ c => c:Name }):IsRequired():HasMaxLength(100)
        })
    END METHOD
END CLASS
```

Register and query via DI:

```xsharp
builder:Services:AddDbContext<AppDbContext>({ opts => opts:UseSqlite("Data Source=app.db") })

BEGIN USING VAR scope := appHost:Services:CreateScope()
    VAR db := scope:ServiceProvider:GetRequiredService<AppDbContext>()
    db:Customers:Add(Customer{}{Name := "Ada", Email := "ada@example.com"})
    AWAIT db:SaveChangesAsync()

    VAR matches := AWAIT db:Customers ;
        :Where({ c => c:Email == "ada@example.com" }) ;
        :OrderBy({ c => c:Name }) ;
        :ToListAsync()
END USING
```

- Remember the trailing `;` on standalone data-annotation lines (`[Key];`, `[MaxLength(100)];`) and on multiline LINQ fluent chains (`:Where(...) ;`).

## Unit testing in X# (`dotnet test`)

Modern `.NET 8+` xUnit test projects in X# have one crucial `.xsproj` detail: `Microsoft.NET.Test.Sdk` forces `OutputType=Exe` on .NET Core/.NET 8+ to emit `.runtimeconfig.json`, but only auto-generates an entry point for C#/VB/F#—not X#. Without a stub `Start` function, `dotnet test` fails with `error XS1558: 'Functions' does not have a suitable static 'Start' function`.

Include `<GenerateProgramFile>false</GenerateProgramFile>` in the `.xsproj` and a single empty `FUNCTION Start() AS VOID` in one test file:

```xml
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Library</OutputType>
    <GenerateProgramFile>false</GenerateProgramFile>
    <TargetFramework>net8.0</TargetFramework>
    <Dialect>Core</Dialect>
    <AZ>true</AZ>
    <AllowDot>true</AllowDot>
    <NamedArgs>true</NamedArgs>
    <ModernSyntax>true</ModernSyntax>
    <EnforceOverride>true</EnforceOverride>
    <Nullable>enable</Nullable>
    <ImplicitUsings>enable</ImplicitUsings>
    <IsPackable>false</IsPackable>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Microsoft.NET.Test.Sdk" Version="17.11.1" />
    <PackageReference Include="xunit" Version="2.9.2" />
    <PackageReference Include="xunit.runner.visualstudio" Version="2.8.2" />
  </ItemGroup>
</Project>
```

```xsharp
USING Xunit

NAMESPACE MyApp.Tests

FUNCTION Start() AS VOID
END FUNCTION

PUBLIC CLASS CalculatorTests
    [Fact];
    PUBLIC METHOD Add_ReturnsSum() AS VOID
        Assert.Equal(5, 2 + 3)
    END METHOD

    [Theory];
    [InlineData(2, 4)];
    [InlineData(5, 10)];
    PUBLIC METHOD Double_MatchesExpected(input AS INT, expected AS INT) AS VOID
        Assert.Equal(expected, input * 2)
    END METHOD
END CLASS
```

Run tests with `dotnet test`. To test `INTERNAL` X# types from a test assembly without hand-writing assembly attributes, add `<InternalsVisibleTo Include="MyApp.Tests" />` inside an `<ItemGroup>` in the library `.xsproj`. (On `.NET Framework` test targets like `net472`, `OutputType=Library` alone is sufficient without a stub `Start`. NUnit `[Test];` and MSTest `[TestClass];` / `[TestMethod];` projects on `.NET 8+` need the same `<GenerateProgramFile>false</GenerateProgramFile>` + stub `Start` setup.)

### Async tests, mocking (`NSubstitute`), and ASP.NET Core `WebApplicationFactory`

For ASP.NET Core integration tests (`Microsoft.AspNetCore.Mvc.Testing`), declare a small non-static anchor class (`PUBLIC CLASS ApiMarker END CLASS`) in the Web API project—X#'s generated `Functions` entry class is `STATIC` and cannot be passed as a generic type argument (`WebApplicationFactory<Functions>` fails with `error XS0718: static types cannot be used as type arguments`):

```xsharp
USING System
USING System.Net
USING System.Threading.Tasks
USING Microsoft.AspNetCore.Mvc.Testing
USING NSubstitute
USING MyWebApi
USING Xunit

NAMESPACE MyApp.Tests

PUBLIC CLASS AsyncAndMockTests
    [Fact];
    PUBLIC ASYNC METHOD ValidateAsync_ThrowsOnBlank() AS Task
        AWAIT Assert.ThrowsAsync<ArgumentException>({ => ValidateAsync("  ") })
    END METHOD

    [Fact];
    PUBLIC METHOD NSubstitute_MocksInterface() AS VOID
        VAR store := Substitute.For<ITodoStore>()
        store:GetAll():Returns(<TodoItem>{TodoItem{1, "Ship X#", FALSE}})

        VAR items := store:GetAll()
        Assert.Single(items)
        Assert.Equal("Ship X#", items[0]:Title)
    END METHOD
END CLASS

PUBLIC CLASS WebApiIntegrationTests(factory AS WebApplicationFactory<ApiMarker>) ;
    IMPLEMENTS IClassFixture<WebApplicationFactory<ApiMarker>>

    [Fact];
    PUBLIC ASYNC METHOD HealthEndpoint_ReturnsOk() AS Task
        USING VAR client := factory:CreateClient()
        VAR response := AWAIT client:GetAsync("/health")
        Assert.Equal(HttpStatusCode.OK, response:StatusCode)
    END METHOD
END CLASS
```

## Multi-language .NET solutions (X# ↔ C# interop)

X# compiles to standard IL assemblies and interoperates directly with C# projects via `<ProjectReference>` in the same solution:

- **X# calling C#**: Reference the `.csproj` from `.xsproj`, import its namespace with `USING`, and call types, generics, records, async methods, and extension methods directly.
- **C# calling X#**:
  - X# `CLASS`, `RECORD`, `STRUCTURE`, `INTERFACE`, and `ENUM` types appear as ordinary .NET types in their declared namespace.
  - Top-level X# `FUNCTION` and `GLOBAL` declarations compile into a static class named **`Functions`** inside the file's namespace (or `<AssemblyName>.Functions` / global `Functions` when no namespace is declared; file-scoped `STATIC FUNCTION`/`STATIC GLOBAL` compile into `Functions$<FileName>$`). For example, `PUBLIC FUNCTION MakeGreeting(name AS STRING) AS Greeting` inside `NAMESPACE XsLib` is called from C# as `XsLib.Functions.MakeGreeting("World")`.
  - **Startup `INIT1`–`INIT3` caveat with C# hosts**: When an X# executable starts, the X# compiler synthesizes `<Module>.$AppInit()` to run `INIT1`–`INIT3` procedures across referenced assemblies. A **C# host executable does not synthesize `$AppInit()`**—avoid relying on `INIT1`–`INIT3` side effects in X# libraries consumed by C# apps, or expose an explicit initialization method.
  - Keep consistent **PascalCase** spelling on public X# APIs because C# callers are case-sensitive even when the X# project is case-insensitive.
  - Convert xBase runtime types (`USUAL`, `ARRAY`, `DATE`, `SYMBOL`) to standard .NET types (`STRING`, `INT`, `DateTime`, `IReadOnlyList<T>`) at public boundaries consumed by C#.
  - Keep C# and X# in separate `<ProjectReference>` projects so X# projects stay pure X# with clean tooling and builds.

## Modern desktop UI (WinForms and WPF on `net8.0-windows`)

Target `<TargetFramework>net8.0-windows</TargetFramework>` and `<OutputType>WinExe</OutputType>`, and set `<UseWindowsForms>true</UseWindowsForms>` or `<UseWPF>true</UseWPF>`.

### Windows Forms (`<UseWindowsForms>true</UseWindowsForms>`)

```xsharp
// Program.prg
USING System
USING System.Windows.Forms

NAMESPACE MyWinFormsApp

[STAThread];
FUNCTION Start() AS VOID
    // Do NOT call ApplicationConfiguration.Initialize() — it is C#/VB source-generated (XS0103 in pure X#)
    Application.SetHighDpiMode(HighDpiMode.SystemAware)
    Application.EnableVisualStyles()
    Application.SetCompatibleTextRenderingDefault(FALSE)
    Application.Run(MainForm{})
END FUNCTION
```

```xsharp
// MainForm.prg
USING System
USING System.Windows.Forms

NAMESPACE MyWinFormsApp

PUBLIC PARTIAL CLASS MainForm INHERIT Form
    PRIVATE _clicks := 0 AS INT

    PUBLIC CONSTRUCTOR()
        SELF:InitializeComponent()
    END CONSTRUCTOR

    PRIVATE METHOD OnActionClick(sender AS OBJECT?, e AS EventArgs) AS VOID
        _clicks += 1
        SELF:Text := i"Clicks: {_clicks}"
    END METHOD
END CLASS
```

```xsharp
// MainForm.designer.prg — add #nullable enable explicitly because Roslyn treats *.designer.prg as generated code (avoids XS8669)
#nullable enable
USING System.ComponentModel
USING System.Drawing
USING System.Windows.Forms

NAMESPACE MyWinFormsApp

PUBLIC PARTIAL CLASS MainForm
    PRIVATE _components AS IContainer?
    PRIVATE _button AS Button?

    PROTECTED OVERRIDE METHOD Dispose(disposing AS LOGIC) AS VOID
        IF disposing .AND. _components IS NOT NULL
            _components:Dispose()
        ENDIF
        SUPER:Dispose(disposing)
    END METHOD

    PRIVATE METHOD InitializeComponent() AS VOID
        _components := Container{}
        _button := Button{}{Text := "Click me", Location := Point{20, 20}, AutoSize := TRUE}
        _button:Click += SELF:OnActionClick
        SELF:Controls:Add(_button)
        SELF:Text := "X# WinForms Demo"
        SELF:AutoScaleMode := AutoScaleMode.Font
    END METHOD
END CLASS
```

### WPF (`<UseWPF>true</UseWPF>`)

In pure X# with `dotnet build` on `.NET 8+`, build WPF windows programmatically (or load loose XAML at runtime with `System.Windows.Markup.XamlReader.Parse(...)`):

```xsharp
USING System
USING System.Windows
USING System.Windows.Controls

NAMESPACE MyWpfApp

PUBLIC CLASS MainWindow INHERIT Window
    PRIVATE _count := 0 AS INT
    PRIVATE INITONLY _status AS TextBlock

    PUBLIC CONSTRUCTOR()
        SELF:Title := "X# WPF Demo"
        SELF:Width := 360
        SELF:Height := 240

        _status := TextBlock{}{Text := "Ready", Margin := Thickness{0, 0, 0, 12}}
        VAR btn := Button{}{Content := "Count"}
        btn:Click += SELF:OnCountClick

        VAR panel := StackPanel{}{Margin := Thickness{16}}
        panel:Children:Add(_status)
        panel:Children:Add(btn)
        SELF:Content := panel
    END CONSTRUCTOR

    PRIVATE METHOD OnCountClick(sender AS OBJECT, e AS RoutedEventArgs) AS VOID
        _count += 1
        _status:Text := i"Clicks: {_count}"
    END METHOD
END CLASS

[STAThread];
FUNCTION Start() AS VOID
    VAR app := Application{}
    app:Run(MainWindow{})
END FUNCTION
```

> **Important `.NET 8+` `dotnet build` XAML caveat**: Compiled `.xaml` files with `x:Class` (`App.xaml` + `MainWindow.xaml` + `*.xaml.prg`) invoke `Microsoft.WinFX.targets` `MarkupCompilePass1 Language="X#"`, which fails under `dotnet build` on `.NET 8+` with `error MC1000: Unknown build error, 'Object reference not set to an instance of an object.'` because CoreCLR does not load the .NET Framework `CodeDomProvider`. For `dotnet` CLI `.NET 8+` desktop apps, construct WPF UI in pure X# code (or `XamlReader.Parse`) or use Windows Forms.

## Bridging DBF/RDD into modern .NET 8+ apps

- Before opening ANSI/OEM DBF files on .NET 8/9/10+, register legacy codepages once at startup:
  ```xsharp
  System.Text.Encoding.RegisterProvider(System.Text.CodePagesEncodingProvider.Instance)
  ```
- See [data-access.md](data-access.md) for ADO.NET, RDD workarea events, and `XSharp.SQLRdd`, and [modernizing-legacy-code.md](modernizing-legacy-code.md) for step-by-step legacy migration.

Verified on X# 3.1 (.NET 8): Core console, ASP.NET Core Web API (`Microsoft.NET.Sdk.Web`), Hosted Services / `IOptions<T>` / `ILogger<T>` / typed `HttpClient`, EF Core (`DbContext` + LINQ), xUnit (`dotnet test`, async `Assert.ThrowsAsync`, `NSubstitute`, `WebApplicationFactory<ApiMarker>`), C#↔X# `ProjectReference` interop, WinForms (`dotnet build`), and pure-code WPF (`dotnet build`).
