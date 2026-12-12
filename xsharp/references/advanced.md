# Advanced X# language features

This guide covers generics, delegates, lambdas, async/await, async streams, LINQ, iterators, and scoped resource/synchronization blocks. Examples use **modern X# 3.x** (Core dialect, .NET 8+, `AZ=true`, `Nullable=enable`).

## Generics and constraints

Generic types, interfaces, methods, and delegates use `<T>` syntax. Constraints use `WHERE T IS ...` (not C#'s `:`). Covariance (`OUT`) and contravariance (`IN`) are supported on generic interfaces and delegates.

```xsharp
PUBLIC INTERFACE IRepository<OUT T> WHERE T IS CLASS
    METHOD GetAll() AS IReadOnlyList<T>
END INTERFACE

PUBLIC CLASS Factory<T> WHERE T IS CLASS, IComparable<T>, NEW()
    PUBLIC METHOD Create() AS T => T{}
END CLASS

PUBLIC STATIC CLASS Utilities
    PUBLIC STATIC METHOD FirstOrFallback<T>(items AS IEnumerable<T>, fallback AS T) AS T WHERE T IS STRUCTURE
        FOREACH VAR item IN items
            RETURN item
        NEXT
        RETURN fallback
    END METHOD
END CLASS
```

Supported constraints: `CLASS`, `STRUCTURE` (or `STRUCT`), a base class or interface name, and `NEW()`. Multiple constraints for one type parameter are comma-separated (`WHERE T IS CLASS, IDisposable, NEW()`); multiple type parameters repeat `WHERE U IS ...`. C# 7.3+ / 8+ constraints `notnull` (`XS0246`), `unmanaged` (`XS0246`), and `class?` (`XS9002`) are **not** supported in X# 3.1 syntax; when implementing a .NET BCL interface method that carries `where T : notnull` (such as `ILogger.BeginScope<TState>`), use an **explicit interface implementation** (`METHOD ILogger.BeginScope<TState>(state AS TState) AS IDisposable?`) so constraints are inherited automatically without `error XS0425`.

## Delegates, lambdas, and xBase codeblocks

### Modern .NET delegates and lambdas

Use `DELEGATE` for custom delegate types, or standard `Func<...>` / `Action<...>` / `Predicate<T>`. Lambdas use `{ params => body }` with inferred or explicit parameter types, single expressions, or multi-line statement blocks:

```xsharp
PUBLIC DELEGATE Transform(value AS REAL8) AS REAL8

FUNCTION DemoLambdas() AS VOID
    // Single-expression lambdas (inferred and explicit parameter types)
    LOCAL square AS Transform
    square := { x => x * x }
    square := { x AS REAL8 => x * x }

    // Parameterless and multi-parameter lambdas
    LOCAL greet := { => "Hello" } AS Func<STRING>
    LOCAL add := { a, b => a + b } AS Func<INT, INT, INT>

    // Multi-line statement-block lambda (body starts on next line)
    LOCAL describe AS Func<INT, STRING>
    describe := { n AS INT =>
        IF n > 0
            RETURN i"+{n}"
        ENDIF
        RETURN n:ToString()
    }

    // Anonymous method (supports ASYNC modifier)
    LOCAL fetchAsync AS Func<INT, Task<INT>>
    fetchAsync := ASYNC DELEGATE(ms AS INT) {
        AWAIT Task.Delay(ms)
        RETURN ms
    }

    // Natural delegate type inference (X# 3.1): VAR infers Func<INT, INT>
    VAR doubled := { x AS INT => x * 2 }
    Console.WriteLine(i"{square(4)} {greet()} {add(2, 3)} {describe(5)} {doubled(6)}")
END FUNCTION
```

- **Lambda body forms**: `{ params => body }` accepts (1) a single expression (`{ x => x * 2 }`), (2) a single-line comma-separated expression list returning the last expression (`{ x AS INT => x += 1, x * 2 }`), or (3) a multi-line statement block whose first statement **must start on a new line** after `=>` (putting `{ x AS INT => RETURN x * 2 }` on one line fails with `XS9002`).
- **Async callbacks**: `{ ... => ... }` lambdas do not take a leading `ASYNC` keyword in X# grammar; for inline async callbacks use `ASYNC DELEGATE(...) { ... }`, or wrap an `ASYNC METHOD` call inside `{ ctx => HandleAsync(ctx) }`.
- **Method groups & explicit delegate construction**: Standard method-group conversion works directly (`LOCAL fn := MyStaticMethod AS Func<INT, INT>` or `LOCAL instFn := obj:AddTo AS Func<INT, INT>`). In existing VO/X# code you may also see the explicit delegate constructor form `MyDelegate{obj, @MyClass.AddTo()}`.

### Legacy xBase codeblocks (non-Core dialects)

In non-Core dialects (VO, VFP, XPP, Harbour, Vulcan), xBase codeblocks use `{|a, b| expr}` or `{|| expr}` and are evaluated via `Eval(cb, ...)` from `XSharp.RT`. They are a distinct runtime type (`CODEBLOCK`), not directly interchangeable with typed .NET `Func<...>`/`Action<...>` delegates. Use `{ x => ... }` lambdas for .NET APIs, LINQ, and ASP.NET Core. (Note: Bring Your Own Runtime / BYOR was removed in X# 3.0.)

## Async, await, and async streams

X# supports full .NET `ASYNC`/`AWAIT` (`Task`, `Task<T>`, `ValueTask`, `CancellationToken`), `IAsyncEnumerable<T>` (`FOREACH AWAIT`), and `IAsyncDisposable` (`BEGIN USING AWAIT`):

```xsharp
USING System.Collections.Generic
USING System.Runtime.CompilerServices
USING System.Threading
USING System.Threading.Tasks

PUBLIC CLASS StreamWorker
    PUBLIC ASYNC STATIC METHOD ReadNumbersAsync( ;
        [EnumeratorCancellation] ct := DEFAULT(CancellationToken) AS CancellationToken) AS IAsyncEnumerable<INT>
        FOR LOCAL i := 1 AS INT TO 3
            AWAIT Task.Delay(10, ct)
            YIELD RETURN i * 10
        NEXT
    END METHOD

    PUBLIC ASYNC STATIC METHOD SumAsync(ct AS CancellationToken) AS Task<INT>
        LOCAL total := 0 AS INT
        FOREACH AWAIT VAR n IN ReadNumbersAsync(ct)
            total += n
        NEXT
        RETURN total
    END METHOD

    PUBLIC ASYNC STATIC METHOD UseAsyncResource(resource AS IAsyncDisposable) AS Task
        BEGIN USING AWAIT resource
            AWAIT Task.Delay(1)
        END USING
    END METHOD
END CLASS
```

- `ASYNC FUNCTION Start() AS Task` (or `Task<INT>`) is supported as an executable entry point.
- Always propagate `CancellationToken` on async I/O and avoid blocking with `.Result` / `.Wait()` in ASP.NET Core or UI contexts.

## LINQ and iterators

Both LINQ **method syntax** (with `{ x => ... }` lambdas) and **query expression syntax** (with `;` line continuations) are fully supported when `USING System.Linq` is in scope:

```xsharp
USING System.Collections.Generic
USING System.Linq

PUBLIC RECORD Order(Customer AS STRING, Total AS DECIMAL)
END RECORD

FUNCTION DemoLinq(orders AS IEnumerable<Order>) AS VOID
    // Query syntax (trailing ; continues the query across lines)
    VAR bigOrders := FROM o IN orders ;
                     LET tax := o:Total * 0.2m ;
                     WHERE o:Total >= 100m ;
                     ORDERBY o:Total DESCENDING ;
                     SELECT CLASS { o:Customer, GrandTotal := o:Total + tax }

    // Method syntax (fluent chaining also uses ; across lines)
    VAR names := orders ;
        :Where({ o => o:Total >= 100m }) ;
        :OrderByDescending({ o => o:Total }) ;
        :Select({ o => o:Customer }) ;
        :ToList()
END FUNCTION
```

Supported query clauses: `FROM`, `LET`, `WHERE`, `JOIN x IN seq ON k1 EQUALS k2 [INTO grp]`, `ORDERBY expr [ASCENDING|DESCENDING]`, `GROUP expr BY key`, `SELECT`, and `INTO` continuations.

### Iterators (`YIELD RETURN` / `YIELD BREAK`)

```xsharp
FUNCTION RangeEven(max AS INT) AS IEnumerable<INT>
    FOR LOCAL i := 0 AS INT TO max STEP 2
        IF i > 100
            YIELD BREAK   // YIELD EXIT is also accepted
        ENDIF
        YIELD RETURN i
    NEXT
END FUNCTION
```

## Resource lifetime, locking, and scoped blocks

```xsharp
USING System.IO

FUNCTION ScopedBlocksDemo(path AS STRING, syncRoot AS OBJECT) AS INT
    // Modern using declaration — disposed automatically at enclosing scope exit
    USING VAR stream := File.OpenRead(path)
    VAR length := (INT) stream:Length

    // Explicit block using (also supports BEGIN USING AWAIT for IAsyncDisposable)
    BEGIN USING VAR reader := StreamReader{stream}
        Console.WriteLine(reader:ReadLine())
    END USING

    // Monitor lock
    BEGIN LOCK syncRoot
        // Critical section
    END LOCK

    // Explicit overflow checking / unchecking blocks
    BEGIN CHECKED
        length += 1
    END CHECKED

    // Local lexical scope block
    BEGIN SCOPE
        VAR temp := length * 2
        Console.WriteLine(temp)
    END SCOPE

    RETURN length
END FUNCTION
```

- `BEGIN UNSAFE ... END UNSAFE` and `BEGIN FIXED ... END FIXED` require `<Unsafe>true</Unsafe>` (`/unsafe+`); see [interop-and-unsafe.md](interop-and-unsafe.md).
- `WITH expr ... END WITH` lets you omit the target expression before `:Member` / `.Member` inside the block.

## Scripting (`xsi`, `XSharpScript`, and `ExecScript`)

X# provides two distinct scripting mechanisms—choose based on whether you want **Roslyn-based standalone/embedded scripts** or **xBase runtime script execution**:

### 1. Roslyn X# scripting (`xsi.exe`, `.prgx`, and `XSharp.Scripting`)
- **CLI / REPL**: `xsi.exe` runs interactive submissions or script files (`xsi.exe script.prgx arg1 arg2`). Scripts use `.prgx` files, do **not** declare a `Start()` entry point, and support `#r "Assembly.dll"` (load assembly reference) and `#load "helper.prgx"` (include another script).
- **Application hosting**: Reference `XSharp.Scripting.dll` and `XSharp.CodeAnalysis.dll` and import `LanguageService.CodeAnalysis.Scripting` and `LanguageService.CodeAnalysis.Xsharp.Scripting`:
  - Run or evaluate scripts with `XSharpScript.RunAsync(code, options, globals)` (returns `ScriptState`, inspect variables with `state:GetVariable("name")`) or `XSharpScript.EvaluateAsync<T>(code, options, globals)` (returns strongly typed `T`).
  - Pre-compile reusable scripts with `XSharpScript.Create<T>(code, options, TYPEOF(MyGlobals))`, then call `script:Compile()` (inspect diagnostics before running) or `script:CreateDelegate()` for fast repeated execution.
  - Pass host inputs/APIs through a **globals object** (its public fields/methods appear directly as script variables/functions) and/or a shared referenced assembly. (Avoid passing `Assembly.GetExecutingAssembly()` on CoreCLR; prefer a separate shared contract assembly or globals object.)
- **Important scripting rules & limits**:
  - **No `NAMESPACE` declarations** inside scripts.
  - Top-level `LOCAL` variables compile into fields of the Roslyn submission class; top-level `FUNCTION`s become methods; top-level types become nested types—so **extension methods cannot be declared in a script**, and `SELF`/`SUPER` are unavailable at top level.
  - **No security sandbox**: Scripts compile into an in-memory dynamic assembly inside the host process/AppDomain with full trust. Never execute untrusted user input.
  - Syntax errors throw `CompilationErrorException`; runtime errors surface inside `Task` / `AggregateException` (`InnerException`).

### 2. Runtime `ExecScript()` (`XSharp.RT`)
- Available in non-Core dialects via `XSharp.RT` (originally added for FoxPro compatibility and usable across xBase dialects).
- Compiles and **caches** multi-line X# strings at runtime with access to runtime/application functions, `#command` UDCs (`USE`, `GO TOP`, `SKIP`, etc.), local variables, and visible `PUBLIC`/`PRIVATE` memvars:
  ```xsharp
  // Non-Core dialect with XSharp.RT
  VAR code := e"LOCAL n := 21\nRETURN n * 2"
  VAR result := ExecScript(code)
  ```
- **Security warning**: Like `MCompile()`/`MExec()` and Roslyn scripting, `ExecScript()` executes arbitrary .NET/xBase code in-process—never pass untrusted input.

Verified on X# 3.1 (.NET 8, Core dialect, `AZ=true`, `AllowDot=true`, `ModernSyntax=true`, `Nullable=enable`).
