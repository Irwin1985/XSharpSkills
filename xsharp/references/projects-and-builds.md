# X# projects, builds, and tests

For SDK-style X# application projects (`.xsproj`), use the standard `dotnet` CLI workflow. It requires a compatible .NET SDK and installed X# compiler/MSBuild build targets; inspect the environment before assuming specific templates or package feeds exist.

## Discover templates and create a project

- List installed X# templates with `dotnet new list xs` (template short names typically start with `xs`, such as `xsconsoleapplication`, `xsclasslibrarycore`, `xswebmap`, `xswebroute`, `xswpfapplication`, `xswindowsformsapplication`, `xsvoconsole`, `xsvfpconsole`, `xsharbourconsole`, `xsxppconsole`, and xUnit/NUnit/MSTest templates, depending on the installed X# version).
- Inspect a template's parameters before using it: `dotnet new <short-name> --help`.
- Example creation (when `xsconsoleapplication` is listed):
  ```powershell
  dotnet new xsconsoleapplication -n MyApp -o MyApp
  ```
- Do not install template packages unless the user asks or authorizes it. If no suitable template is installed, write a minimal SDK-style `.xsproj` matching the desired SDK (`Microsoft.NET.Sdk` or `Microsoft.NET.Sdk.Web`) and verify with `dotnet build`.

## SDK-style `.xsproj` anatomy

X# 3 uses standard .NET SDK project semantics (`.prg` files in the project folder are compiled automatically, output folders are excluded, and `Foo.xh` nests under `Foo.prg` when present):

```xml
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Exe</OutputType>                <!-- Exe | Library | WinExe -->
    <TargetFramework>net8.0</TargetFramework>   <!-- or <TargetFrameworks>net8.0;net10.0</TargetFrameworks> -->
    <Dialect>Core</Dialect>                     <!-- Core | XBaseNet | VO | FoxPro | XPP | Harbour | Vulcan -->
    <RootNamespace>MyApp</RootNamespace>
    <Nullable>enable</Nullable>
    <ImplicitUsings>enable</ImplicitUsings>
    <AZ>true</AZ>
    <AllowDot>true</AllowDot>
    <NamedArgs>true</NamedArgs>
    <ModernSyntax>true</ModernSyntax>
    <EnforceOverride>true</EnforceOverride>
  </PropertyGroup>
  <ItemGroup>
    <!-- Project-wide global usings (processed by XSharp.GenerateGlobalUsings.targets) -->
    <Using Include="System.Text.Json" />
    <!-- NuGet packages and project references work just like C# -->
    <!-- <PackageReference Include="XSharp.RT" Version="..." /> -->
    <!-- <ProjectReference Include="..\MyLib\MyLib.xsproj" /> -->
  </ItemGroup>
</Project>
```

Key SDK variations:

| App type | Project SDK / key properties |
|---|---|
| Console app | `Microsoft.NET.Sdk`, `<OutputType>Exe</OutputType>` |
| Class library | `Microsoft.NET.Sdk`, `<OutputType>Library</OutputType>` |
| ASP.NET Core Web API | `Microsoft.NET.Sdk.Web` (no `<OutputType>` needed; defaults to `Exe`) |
| WinForms / WPF | `Microsoft.NET.Sdk`, `<OutputType>WinExe</OutputType>`, `<TargetFramework>net8.0-windows</TargetFramework>`, `<UseWindowsForms>true</UseWindowsForms>` or `<UseWPF>true</UseWPF>` |
| Unit tests (.NET 8+) | `Microsoft.NET.Sdk`, `<OutputType>Library</OutputType>`, `<GenerateProgramFile>false</GenerateProgramFile>`, `Microsoft.NET.Test.Sdk` + xUnit/NUnit/MSTest + a stub `FUNCTION Start() AS VOID` (see [modern-dotnet-patterns.md](modern-dotnet-patterns.md#unit-testing-in-x-dotnet-test)) |
| Multi-targeting | `<TargetFrameworks>net472;net8.0</TargetFrameworks>` (use conditional `<PropertyGroup Condition="'$(TargetFramework)' == 'net8.0'">` when needed) |

For all X#-specific MSBuild properties and compiler switches (`AZ`, `AllowDot`, `NamedArgs`, `ModernSyntax`, `EnforceSelf`, `EnforceOverride`, `CS`, `Nullable`, `VO1`–`VO17`, `FOX1`–`FOX3`, `XPP1`, etc.), see [compiler-options.md](compiler-options.md).

For recommended greenfield modern `.xsproj` recipes and ASP.NET Core / xUnit / C# interop examples, see [modern-dotnet-patterns.md](modern-dotnet-patterns.md).

## CLI build, run, and test workflow

1. **Inspect first**: Read the `.xsproj` (and any `Directory.Build.props` / `Directory.Build.targets` / `.sln`) to confirm `<Dialect>`, target framework, compiler properties, conditional groups, and NuGet/project references.
2. **Restore, build, run, test**:
   ```powershell
   dotnet restore MyApp.xsproj
   dotnet build MyApp.xsproj
   dotnet run --project MyApp.xsproj
   dotnet test MyApp.Tests.xsproj
   ```
3. **Override a property temporarily** (for diagnostics or testing only): `dotnet build -p:PPO=true` or `dotnet build -p:AZ=true`.
4. **Separate build vs runtime validation**: Report the exact command and outcome; a successful `dotnet build` proves compilation, not runtime behavior.
5. **Do not silently alter project defaults**: Never flip `<Dialect>`, `<TargetFramework>`, `<AZ>`, or `<VO*>` flags on an existing project just to silence an isolated error without checking downstream compatibility.
6. **Solutions, `Directory.Build.props`, and NuGet packaging**:
   - Manage solutions with standard CLI commands (`dotnet new sln`, `dotnet sln add MyApp/MyApp.xsproj`).
   - Share common X# compiler properties (`Dialect`, `AZ`, `AllowDot`, `ModernSyntax`, `EnforceOverride`, `Nullable`, `ImplicitUsings`) across a multi-project repo in `Directory.Build.props` (X# 3.1 preserves user-defined `DefaultItemExcludes` from `Directory.Build.props`).
   - Author and pack X# class libraries into NuGet packages with `dotnet pack -c Release` after setting `<PackageId>`, `<Version>`, and optionally `<GenerateDocumentationFile>true</GenerateDocumentationFile>`.
7. **Build-host vs runtime-host reality (CI/CD & Docker)**:
   - Compiling `.xsproj` projects requires an environment with the **X# compiler and MSBuild targets installed**; stock Linux container images such as `mcr.microsoft.com/dotnet/sdk:8.0` do **not** include X# targets out of the box—do not generate a `Dockerfile` that runs `dotnet build MyApp.xsproj` inside a vanilla Linux SDK image without verifying X# build tooling is installed there.
   - Compiled **pure-Core** (and `.NET 8+` `XSharp.RT`-backed) X# assemblies **run cross-platform** on Linux, macOS, and containers: publish on a build host with X# targets (`dotnet publish MyApp.xsproj -c Release -r linux-x64 --no-self-contained -o publish/`), then copy `publish/` into `mcr.microsoft.com/dotnet/aspnet:8.0` or `runtime:8.0`.
8. **If X# targets or the SDK are missing**: Report the missing prerequisite clearly; do not fall back to Visual Studio build workflows in this skill.

## Code formatting, `.editorconfig`, and Roslyn analyzers

X# supports standard [EditorConfig](https://editorconfig.org/) settings (`indent_style`, `indent_size`, `tab_width`, `end_of_line`, `charset`, `trim_trailing_whitespace`, `insert_final_newline`) plus **12 X#-specific properties** (which override personal IDE defaults when present):

| X# `.editorconfig` key | Values | Controls |
|---|---|---|
| `keyword_case` | `upper`, `lower`, `title`, `none` | Keyword casing (`PUBLIC CLASS` vs `public class` vs `Public Class`) |
| `udc_case` | `true`, `false` | Match casing of `#command`/`#translate` UDC keywords |
| `identifier_case` | `true`, `false` | Synchronize identifier casing to declaration |
| `indent_namespace` | `true`, `false` | Indent content inside `BEGIN NAMESPACE` |
| `indent_type_members` | `true`, `false` | Indent methods/properties inside types |
| `indent_type_fields` | `true`, `false` | Indent fields inside types |
| `indent_entity_content` | `true`, `false` | Indent function/method/property bodies |
| `indent_block_content` | `true`, `false` | Indent `IF`/`FOR`/`TRY`/`SWITCH` blocks |
| `indent_case_label` | `true`, `false` | Indent `CASE`/`OTHERWISE` inside `SWITCH`/`DO CASE` |
| `indent_case_content` | `true`, `false` | Indent statements under `CASE`/`OTHERWISE` |
| `indent_continued_lines` | `true`, `false` | Indent lines continued with `;` |
| `indent_preprocessor` | `true`, `false` | Indent `#if`/`#ifdef` preprocessor blocks |

Recommended `.editorconfig` baseline for modern SDK-style X# repositories:

```ini
root = true

[*.{prg,xh,vh,ch}]
charset = utf-8
end_of_line = crlf
indent_style = space
indent_size = 4
trim_trailing_whitespace = true
insert_final_newline = true

# X#-specific formatting rules
keyword_case = upper
udc_case = true
identifier_case = true
indent_namespace = false
indent_type_members = true
indent_type_fields = true
indent_entity_content = true
indent_block_content = true
indent_case_label = false
indent_case_content = true
indent_continued_lines = true
indent_preprocessor = false

# Diagnostic severity overrides (works with XSxxxx compiler diagnostics)
dotnet_diagnostic.XS8600.severity = warning
dotnet_diagnostic.XS8602.severity = warning
```

- **Idiomatic modern X# style for agents**: Match the repository's existing `keyword_case` (default to consistent `UPPERCASE` keywords on greenfield code), close blocks with matching terminators (`END CLASS`, `END METHOD`, `END FUNCTION`, `END CONSTRUCTOR`, `ENDIF`), specify visibility explicitly (`PRIVATE`/`PROTECT`/`INTERNAL`/`PUBLIC`), and prefer file-scoped `NAMESPACE` in new files.
- **Roslyn analyzers**: Reference analyzer NuGet packages with `PrivateAssets="all"` and tune severities via `dotnet_diagnostic.<ID>.severity = error|warning|suggestion|silent|none` in `.editorconfig` (or `<WarningsAsErrors>` / `<NoWarn>` in `.xsproj`). Note that C#-targeted **source generators** (`[GeneratedRegex]`, `[JsonSerializable]`) do not generate code for pure `.prg` projects; see [csharp-to-xsharp.md](csharp-to-xsharp.md).
