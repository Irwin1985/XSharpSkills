[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string] $ProgramText,
    [string] $VfpProgId = 'VisualFoxPro.Application.9',
    [string] $OutputPath = (Join-Path $env:TEMP ('VFP9-Oracle-' + [guid]::NewGuid().ToString('N') + '.txt')),
    [ValidateRange(1, 3600)]
    [int] $TimeoutSeconds = 30
)

$ErrorActionPreference = 'Stop'

if (-not ('Vfp9OracleProcessGuard' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;

public sealed class Vfp9OracleProcessGuard : IDisposable {
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr CreateJobObject(IntPtr lpJobAttributes, string lpName);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool SetInformationJobObject(
        IntPtr hJob,
        int infoClass,
        ref JOBOBJECT_EXTENDED_LIMIT_INFORMATION info,
        uint length);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool AssignProcessToJobObject(IntPtr hJob, IntPtr hProcess);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr OpenProcess(uint access, bool inherit, int pid);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool CloseHandle(IntPtr h);

    [StructLayout(LayoutKind.Sequential)]
    private struct JOBOBJECT_BASIC_LIMIT_INFORMATION {
        public long PerProcessUserTimeLimit;
        public long PerJobUserTimeLimit;
        public uint LimitFlags;
        public UIntPtr MinimumWorkingSetSize;
        public UIntPtr MaximumWorkingSetSize;
        public uint ActiveProcessLimit;
        public UIntPtr Affinity;
        public uint PriorityClass;
        public uint SchedulingClass;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct IO_COUNTERS {
        public ulong ReadOperationCount;
        public ulong WriteOperationCount;
        public ulong OtherOperationCount;
        public ulong ReadTransferCount;
        public ulong WriteTransferCount;
        public ulong OtherTransferCount;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct JOBOBJECT_EXTENDED_LIMIT_INFORMATION {
        public JOBOBJECT_BASIC_LIMIT_INFORMATION BasicLimitInformation;
        public IO_COUNTERS IoInfo;
        public UIntPtr ProcessMemoryLimit;
        public UIntPtr JobMemoryLimit;
        public UIntPtr PeakProcessMemoryUsed;
        public UIntPtr PeakJobMemoryUsed;
    }

    private const int JobObjectExtendedLimitInformationClass = 9;
    private const uint JobObjectLimitKillOnJobClose = 0x2000;
    private const uint ProcessTerminateAndSetQuota = 0x0101;

    private readonly object _sync = new object();
    private IntPtr _job = IntPtr.Zero;
    private Process _process;
    private Timer _watchdog;
    private volatile bool _timedOut;
    private bool _disposed;

    public int ProcessId { get; private set; }
    public bool TimedOut { get { return _timedOut; } }

    public bool HasExited {
        get {
            lock (_sync) {
                try {
                    return _process == null || _process.HasExited;
                } catch {
                    return true;
                }
            }
        }
    }

    public Vfp9OracleProcessGuard(int pid) {
        ProcessId = pid;
        _process = Process.GetProcessById(pid);

        IntPtr job = CreateJobObject(IntPtr.Zero, null);
        if (job != IntPtr.Zero) {
            var info = new JOBOBJECT_EXTENDED_LIMIT_INFORMATION();
            info.BasicLimitInformation.LimitFlags = JobObjectLimitKillOnJobClose;
            uint infoSize = (uint)Marshal.SizeOf(typeof(JOBOBJECT_EXTENDED_LIMIT_INFORMATION));
            if (SetInformationJobObject(job, JobObjectExtendedLimitInformationClass, ref info, infoSize)) {
                IntPtr hProc = OpenProcess(ProcessTerminateAndSetQuota, false, pid);
                if (hProc != IntPtr.Zero) {
                    if (AssignProcessToJobObject(job, hProc)) {
                        _job = job;
                        job = IntPtr.Zero;
                    }
                    CloseHandle(hProc);
                }
            }
            if (job != IntPtr.Zero) {
                CloseHandle(job);
            }
        }
    }

    public void StartWatchdog(int timeoutMs, bool markTimedOut) {
        StopWatchdog();
        if (markTimedOut) {
            _timedOut = false;
        }
        _watchdog = new Timer(delegate {
            if (markTimedOut) {
                _timedOut = true;
            }
            ForceKill();
        }, null, timeoutMs, Timeout.Infinite);
    }

    public void StopWatchdog() {
        Timer existing = Interlocked.Exchange(ref _watchdog, null);
        if (existing != null) {
            existing.Dispose();
        }
    }

    public bool WaitForExit(int timeoutMs) {
        Process proc;
        lock (_sync) {
            proc = _process;
        }
        if (proc == null) {
            return true;
        }
        try {
            return proc.WaitForExit(timeoutMs);
        } catch {
            return true;
        }
    }

    public void ForceKill() {
        lock (_sync) {
            if (_process == null) {
                return;
            }
            try {
                if (!_process.HasExited) {
                    _process.Kill();
                    _process.WaitForExit(5000);
                }
            } catch {
            }
        }
    }

    public void Dispose() {
        StopWatchdog();
        ForceKill();
        lock (_sync) {
            if (_disposed) {
                return;
            }
            _disposed = true;
            if (_job != IntPtr.Zero) {
                CloseHandle(_job);
                _job = IntPtr.Zero;
            }
            if (_process != null) {
                _process.Dispose();
                _process = null;
            }
        }
    }
}
'@
}

$output = [System.IO.Path]::GetFullPath($OutputPath)
$outputDirectory = [System.IO.Path]::GetDirectoryName($output)
if (!(Test-Path -LiteralPath $outputDirectory -PathType Container)) {
    throw "Output directory does not exist: $outputDirectory"
}
$errorOutput = $output + '.error'
$stagingDirectory = Join-Path $env:TEMP ('VFP9-Oracle-' + [guid]::NewGuid().ToString('N'))
$vfp = $null
$guard = $null

try {
    New-Item -ItemType Directory -Path $stagingDirectory | Out-Null
    $programPath = Join-Path $stagingDirectory 'oracle.prg'
    $runnerPath = Join-Path $stagingDirectory 'runner.prg'
    $ascii = [System.Text.ASCIIEncoding]::new()
    foreach ($character in $ProgramText.ToCharArray()) {
        if ([int]$character -gt 127) {
            throw 'VFP9 oracle source must be ASCII. Use VFP CHR()/CHRTRAN() for non-ASCII test values.'
        }
    }
    $source = $ProgramText.Replace("`r`n", "`n").Replace("`r", "`n").Replace("`n", "`r`n")
    [System.IO.File]::WriteAllText($programPath, $source, $ascii)

    $runnerSource = @(
        'LPARAMETERS tcProgram, tcOutput, tcError'
        'LOCAL loErr'
        'TRY'
        '    DO (tcProgram) WITH (tcOutput)'
        'CATCH TO loErr'
        "    STRTOFILE(TRANSFORM(loErr.ErrorNo) + '|' + loErr.Message + CHR(13) + CHR(10), tcError, 1)"
        'ENDTRY'
        'RETURN'
    ) -join "`r`n"
    [System.IO.File]::WriteAllText($runnerPath, $runnerSource + "`r`n", $ascii)

    foreach ($path in @($output, $errorOutput)) {
        if (Test-Path -LiteralPath $path) {
            throw "Refusing to overwrite an existing oracle output: $path"
        }
    }

    $vfp = New-Object -ComObject $VfpProgId
    $vfpPid = [int]$vfp.ProcessId
    $guard = New-Object Vfp9OracleProcessGuard($vfpPid)

    $guard.StartWatchdog($TimeoutSeconds * 1000, $true)
    $doError = $null
    try {
        $vfp.Visible = $false
        $vfp.DoCmd('SET TALK OFF')
        $vfp.DoCmd('SET SAFETY OFF')
        $vfp.DoCmd('SET TABLEPROMPT OFF')
        $vfp.DoCmd('SET NOTIFY OFF')
        $vfp.DoCmd('SET CONSOLE OFF')
        $vfp.DoCmd('SET BELL OFF')
        $vfp.DoCmd('SET ASSERTS OFF')
        $vfp.DoCmd('SET STATUS BAR OFF')

        $doubleQuote = [char]34
        $doCmd = 'DO ' + $doubleQuote + $runnerPath + $doubleQuote + ' WITH ' +
            $doubleQuote + $programPath + $doubleQuote + ', ' +
            $doubleQuote + $output + $doubleQuote + ', ' +
            $doubleQuote + $errorOutput + $doubleQuote
        $vfp.DoCmd($doCmd)
    }
    catch {
        $doError = $_
    }
    finally {
        $guard.StopWatchdog()
    }

    if ($guard.TimedOut) {
        throw "VFP9 oracle timed out after ${TimeoutSeconds}s and process PID $($guard.ProcessId) was terminated (likely blocked by a modal dialog, WAIT, MESSAGEBOX, or infinite loop)."
    }
    if (Test-Path -LiteralPath $errorOutput) {
        throw "VFP reported an unhandled oracle error:`n$(Get-Content -LiteralPath $errorOutput -Raw)"
    }
    if ($null -ne $doError) {
        throw $doError
    }
    if (!(Test-Path -LiteralPath $output)) {
        throw "VFP completed without creating the oracle report: $output"
    }

    Get-Content -LiteralPath $output
    Write-Host "Oracle report: $output"
}
finally {
    if ($null -ne $guard) {
        $guard.StopWatchdog()
    }

    if ($null -ne $vfp) {
        if ($null -eq $guard -or (-not $guard.TimedOut -and -not $guard.HasExited)) {
            if ($null -ne $guard) {
                $guard.StartWatchdog(2000, $false)
            }
            try {
                try { $vfp.DoCmd('ON ERROR') } catch { }
                try { $vfp.DoCmd('ON SHUTDOWN') } catch { }
                try { $vfp.DoCmd('CLEAR EVENTS') } catch { }
                try { $vfp.DoCmd('EXECSCRIPT("DO WHILE TXNLEVEL() > 0" + CHR(13) + "ROLLBACK" + CHR(13) + "ENDDO")') } catch { }
                try { $vfp.DoCmd('CLOSE ALL') } catch { }
                try { $vfp.DoCmd('CLEAR PROGRAM') } catch { }
                try { $vfp.Quit() } catch { }
            }
            finally {
                if ($null -ne $guard) {
                    $guard.StopWatchdog()
                }
            }
        }
        try { [void][System.Runtime.InteropServices.Marshal]::FinalReleaseComObject($vfp) } catch { }
        $vfp = $null
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
    }

    if ($null -ne $guard) {
        [void]$guard.WaitForExit(1500)
        $guard.Dispose()
        $guard = $null
    }

    if (Test-Path -LiteralPath $stagingDirectory) {
        $removed = $false
        for ($attempt = 0; $attempt -lt 3; $attempt++) {
            try {
                Remove-Item -LiteralPath $stagingDirectory -Recurse -Force -ErrorAction Stop
                $removed = $true
                break
            }
            catch {
                Start-Sleep -Milliseconds 100
            }
        }
        if (-not $removed) {
            Write-Warning "Could not remove the private VFP staging directory: $stagingDirectory. No project files were used."
        }
    }
}
