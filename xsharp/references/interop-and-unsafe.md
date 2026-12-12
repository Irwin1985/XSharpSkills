# Unsafe code and native interop

Native interop is platform-, architecture-, and dialect-sensitive. Prefer managed .NET APIs first; when calling native libraries, verify the exact DLL name, exported entry point, calling convention, character encoding (ANSI vs UTF-16/UTF-8), struct layout, pointer ownership, and target OS/architecture.

## Modern .NET P/Invoke (`[DllImport]`)

In modern Core (and any dialect on .NET 8+), use standard `System.Runtime.InteropServices` attributes with `PUBLIC STATIC EXTERN METHOD`. Remember the **trailing `;`** on attribute lines:

```xsharp
USING System.Runtime.InteropServices

PUBLIC STATIC CLASS NativeWin32
    [DllImport("kernel32.dll", SetLastError := TRUE)];
    PUBLIC STATIC EXTERN METHOD GetCurrentProcessId() AS DWORD

    [DllImport("user32.dll", CharSet := CharSet.Unicode, SetLastError := TRUE)];
    PUBLIC STATIC EXTERN METHOD MessageBox(hWnd AS PTR, text AS STRING, caption AS STRING, flags AS DWORD) AS INT
END CLASS
```

- Use `PTR` (`System.IntPtr`) or `NINT` / `NUINT` for native handles and pointer-sized integers (avoid `INT`/`DWORD` for pointer handles on 64-bit platforms).
- Use `[StructLayout(LayoutKind.Sequential, CharSet := CharSet.Unicode)];` on `STRUCTURE` definitions for native marshaling.
- Windows DLLs (`kernel32.dll`, `user32.dll`) are Windows-only; guard platform-specific calls (`OperatingSystem.IsWindows()`).

## Unsafe blocks, pointers, `FIXED`, and `STACKALLOC`

Unsafe code requires `<Unsafe>true</Unsafe>` (`/unsafe+`) in `.xsproj`.

```xsharp
PUBLIC UNSAFE STATIC METHOD SumBuffer(data AS INT[]) AS INT
    LOCAL total := 0 AS INT
    BEGIN FIXED LOCAL p := data AS INT PTR
        FOR LOCAL i := 0 AS INT TO data:Length - 1
            total += p[i]
        NEXT
    END FIXED
    RETURN total
END METHOD
```

- `BEGIN UNSAFE ... END UNSAFE` enables unsafe code for a single block (still requires `/unsafe+` on the assembly).
- `BEGIN FIXED LOCAL p := ... AS Type PTR ... END FIXED` pins managed objects/arrays while taking an explicitly typed pointer. Do not retain pinned pointers past `END FIXED`.
- `STACKALLOC` allocates unmanaged stack memory inside an unsafe context (for modern safe buffer slicing without `unsafe`, prefer `Span<T>` / `ReadOnlySpan<T>`).

## COM and OLE Automation (Windows)

For Windows-only COM automation (Office, VFP9 runtime, registered ActiveX/COM servers) in modern Core X#, activate via `Type.GetTypeFromProgID` + `Activator.CreateInstance`, invoke through `DYNAMIC`, mark entry threads `[STAThread];` when required by the server, and release the RCW in `FINALLY`:

```xsharp
USING System
USING System.Runtime.InteropServices
USING System.Runtime.Versioning

[SupportedOSPlatform("windows")];
PUBLIC STATIC CLASS ComAutomationHelper
    PUBLIC STATIC METHOD DescribeProgId(progId AS STRING) AS STRING
        VAR comType := Type.GetTypeFromProgID(progId)
        IF comType IS NULL
            THROW InvalidOperationException{i"COM ProgID not registered: {progId}"}
        ENDIF
        LOCAL comObj := NULL AS OBJECT?
        TRY
            comObj := Activator.CreateInstance(comType)
            IF comObj IS NULL
                THROW InvalidOperationException{i"Could not instantiate: {progId}"}
            ENDIF
            LOCAL app := (DYNAMIC) comObj AS DYNAMIC
            RETURN (STRING) app:ToString()
        FINALLY
            IF comObj IS NOT NULL .AND. Marshal.IsComObject(comObj)
                Marshal.FinalReleaseComObject(comObj)
            ENDIF
        END TRY
    END METHOD
END CLASS
```

- **Architecture / bitness**: Out-of-process COM servers can cross bitness, whereas **in-process 32-bit COM DLLs** require `<PlatformTarget>x86</PlatformTarget>`. Guard Windows-only calls with `OperatingSystem.IsWindows()`.
- **Legacy VO / VFP COM**: Ported VO apps often use VOSDK `OleAutoObject`; VFP-dialect code uses `CreateObject("ProgID")`. Never assume a local COM ProgID is registered in every environment—check availability and report missing registrations cleanly.

## Legacy VO and FoxPro DLL declarations

Existing VO and FoxPro codebases use dialect-specific external declarations:

- **VO `_DLL FUNCTION`**:
  ```xsharp
  _DLL FUNC GetModuleHandle(lpModuleName AS PSZ) AS PTR PASCAL:KERNEL32.GetModuleHandleA
  ```
  Calling conventions include `STRICT` (`__cdecl`), `PASCAL` / `WINCALL` / `CALLBACK` (`__stdcall`), `THISCALL`, `FASTCALL`, `CLIPPER`, and `ASPEN`. Optional trailing charset (`ANSI` / `UNICODE` / `AUTO`) may appear.
- **FoxPro `DECLARE ... IN`**:
  ```xsharp
  DECLARE INTEGER GetCurrentProcessId IN kernel32.dll
  ```
- **VO `VOSTRUCT`, `UNION`, and `PSZ`**: Legacy unsafe layout types and null-terminated string pointers (`PSZ`, `MemAlloc`, `MemFree`, `String2Psz`). Treat buffer ownership, encoding, and lifetime as explicit—compiler cast acceptance does not guarantee ABI layout correctness.
  - **`PSZ(_CAST, "literal")` vs `String2Psz("literal")`**: `PSZ(_CAST, ...)` caches an unmanaged allocation in `Xs$PSZLiteralsTable` for the **entire process lifetime**; prefer `String2Psz(...)` for call-scoped native strings (the compiler emits a `TRY ... FINALLY` calling `String2PszRelease` when the routine exits). Always test native calls on the target architecture (`x64` vs `x86`).
