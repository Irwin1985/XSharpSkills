---
name: csharp-to-xsharp
description: Port C# code, libraries, ASP.NET Core/EF Core samples, or tutorials into idiomatic pure X# 3.x (.NET 8+) using a disciplined Translate -> Lint -> Build -> Verify loop with an automated pre-compile C#-ism linter.
---

# Port C# code to idiomatic pure X# 3.x

Use this skill when converting C# source files, NuGet READMEs, ASP.NET Core / EF Core / xUnit tutorials, or `.NET` samples into clean, pure-X# 3.x (`<Dialect>Core</Dialect>`, `AZ=true`, `AllowDot=true`, `NamedArgs=true`, `ModernSyntax=true`, `EnforceOverride=true`, `Nullable=enable`).

For the full syntax Rosetta table and capability matrix, consult `xsharp/references/csharp-to-xsharp.md` alongside this operational porting workflow.

## Workflow (Translate → Lint → Build → Verify)

1. **Confirm target project settings**: Check the destination `.xsproj` for `<Dialect>`, `<AZ>`, `<AllowDot>`, `<Nullable>`, `<ImplicitUsings>`, and `<TargetFramework>`. Do not change an existing project's dialect or switches unless asked.
2. **Translate C# constructs that lack direct X# 3.1 syntax**:
   - `switch` expressions → `SWITCH ... CASE ... OTHERWISE ... END SWITCH` (no `EXIT` inside `SWITCH`).
   - Record `with { Prop = v }` → construct a new record or add a `WithX(...)` helper method.
   - Primary-constructor base chaining `class Sub(int x) : Base(x)` → explicit `CONSTRUCTOR(x AS INT)` calling `SUPER(x)`.
   - C# 12 collection expressions `[1, 2, 3]` / target-typed `new()` → `<INT>{1, 2, 3}`, `List<INT>{}{1, 2, 3}`, explicit `TypeName{}`.
   - C# 9+ relational/logical/property patterns (`> 10`, `1 or 2`, `is Foo { X: 1 }`) → `CASE n AS INT WHEN n > 10`, stacked empty `CASE` labels, or `IF x IS Foo VAR f .AND. f:X == 1`.
   - Nullable arrays/tuples (`string[]?`, `string?[]`, `(int, string)?`) → `List<STRING?>` / `IReadOnlyList<STRING?>` and `Nullable<ValueTuple<INT, STRING>>`.
   - C# source generators (`[GeneratedRegex]`, `[JsonSerializable]`, `[LoggerMessage]`, WinForms `ApplicationConfiguration`) → `Regex{"...", RegexOptions.Compiled}`, shared `JsonSerializerOptions`, `LoggerMessage.Define<...>`, explicit `Application.SetHighDpiMode(...)`.
   - BCL interfaces with `where T : notnull` (e.g., `ILogger.BeginScope<TState>`) → **explicit interface implementation** (`METHOD ILogger.BeginScope<TState>(state AS TState) AS IDisposable?`) to avoid `XS0425`.
   - Standalone attributes → terminate every line above a declaration with **`;`** (`[Fact];`, `[HttpGet];`).
   - Escape hard keywords and xBase type tokens (`date`, `array`, `end`, `next`, `float`, `object`) with **`@@`**, and avoid case-insensitive locals (`host`, `file`, `path`) shadowing static classes (`Host`, `File`, `Path`).
3. **Run the pre-compile linter before building**:
   Invoke [scripts/lint-xsharp.ps1](scripts/lint-xsharp.ps1) (resolved relative to this skill directory) on the ported `.prg` file(s) to catch leftover C#-isms and silent X# traps (`[Attr]` missing `;`, `arr[1..4]`, plain `"\n"`, `i"{obj:Prop}"`, `i"{n,5}"`, `EXIT` in `SWITCH`, `#elif`, `DOWNTO STEP -`, `LOCAL FUNCTION =>`, `TYPEOF(List<>)`, trailing statement `;`, static-type shadowing).
4. **Build and test**: Run `dotnet build` and `dotnet test` (or `xsharp-probe` for standalone snippets) and confirm zero warnings and verified runtime output.

## Common invocations

Lint a ported `.prg` file or project folder:

```powershell
& ".\scripts\lint-xsharp.ps1" -Path .\PortedService.prg
& ".\scripts\lint-xsharp.ps1" -Path .\src\MyApp -Format Json
```

## Key parameters

| Parameter | Purpose |
|---|---|
| `-Path` | Single `.prg` file or directory to scan (skips `bin/`, `obj/`, `.git/`). |
| `-Dialect` | Optional dialect override (`Core` default; auto-detected from nearby `.xsproj` when omitted). |
| `-AllowDot` | Optional boolean override for `AllowDot` (`$true` in `Core`, or auto-detected from `.xsproj`). |
| `-Format` | `Text` (default) or `Json`. |
