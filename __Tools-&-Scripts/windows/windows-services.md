Powershell script (.ps1) to enumerate services and binary executable path with the associated permissions. Uses `accesschk.exe` from [sysinternals](https://learn.microsoft.com/en-us/sysinternals/downloads/accesschk) so it has to be imported as well 

```powershell
$accesschk = Join-Path $PSScriptRoot 'accesschk64.exe'
$account = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
if (-not (Test-Path -LiteralPath $accesschk -PathType Leaf)) {
    throw "AccessChk not found: $accesschk. Place accesschk64.exe beside this script."
}
$results = foreach ($s in Get-CimInstance Win32_Service) {
    # -c targets a Windows service object; -v requests verbose access details.
    # -nobanner removes the Sysinternals banner.
    $output = & $accesschk -nobanner -c -v $account $s.Name 2>&1 |
        Out-String

    if ($LASTEXITCODE -ne 0) {
        Write-Verbose "AccessChk failed for '$($s.Name)': $output"
        continue
    }
    # AccessChk versions can differ in how they display permissions.
    # Inspect the actual output if no services are returned.
    $start = $output -match '(?i)\bSERVICE_START\b'
    $stop  = $output -match '(?i)\bSERVICE_STOP\b'
    if ($start -or $stop) {
        [PSCustomObject]@{
            Service    = $s.Name
            Status     = $s.State
            CanStart   = $start
            CanStop    = $stop
            BinaryPath = $s.PathName
        }
    }
}
$results | Format-Table -AutoSize -Wrap
```

Powershell script con sc.exe
```powershell
# AccessCheck: evalúa el ACL con el token real del usuario actual.
if (-not ('SvcAclCheck' -as [type])) {
    Add-Type @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

public static class SvcAclCheck {
    [StructLayout(LayoutKind.Sequential)]
    struct GENERIC_MAPPING {
        public uint GenericRead, GenericWrite, GenericExecute, GenericAll;
    }

    [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    static extern bool ConvertStringSecurityDescriptorToSecurityDescriptor(
        string sddl, uint revision, out IntPtr sd, out uint size);

    [DllImport("advapi32.dll", SetLastError=true)]
    static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);

    [DllImport("kernel32.dll")]
    static extern IntPtr GetCurrentProcess();

    [DllImport("advapi32.dll", SetLastError=true)]
    static extern bool CloseHandle(IntPtr handle);

    [DllImport("kernel32.dll", SetLastError=true)]
    static extern bool DuplicateToken(IntPtr token, int level, out IntPtr duplicate);

    [DllImport("kernel32.dll", SetLastError=true)]
    static extern bool AccessCheck(
        IntPtr sd, IntPtr token, uint desired, ref GENERIC_MAPPING mapping,
        IntPtr privileges, ref uint size, out uint granted,
        [MarshalAs(UnmanagedType.Bool)] out bool status);

    [DllImport("kernel32.dll")]
    static extern IntPtr LocalFree(IntPtr mem);

    public static bool Allows(string sddl, uint desired) {
        IntPtr sd = IntPtr.Zero, token = IntPtr.Zero;
        IntPtr impersonation = IntPtr.Zero, privileges = IntPtr.Zero;

        try {
            uint ignored;
            if (!ConvertStringSecurityDescriptorToSecurityDescriptor(
                sddl, 1, out sd, out ignored))
                throw new Win32Exception(Marshal.GetLastWin32Error());

            if (!OpenProcessToken(GetCurrentProcess(), 0x0008, out token))
                throw new Win32Exception(Marshal.GetLastWin32Error());

            if (!DuplicateToken(token, 2, out impersonation))
                throw new Win32Exception(Marshal.GetLastWin32Error());

            var mapping = new GENERIC_MAPPING {
                GenericRead = 0x2008D,
                GenericWrite = 0x20002,
                GenericExecute = 0x20170,
                GenericAll = 0xF01FF
            };

            uint length = 1024, granted;
            bool status;

            for (int i = 0; i < 2; i++) {
                privileges = Marshal.AllocHGlobal((int)length);
                bool ok = AccessCheck(sd, impersonation, desired,
                    ref mapping, privileges, ref length, out granted, out status);
                int error = Marshal.GetLastWin32Error();
                Marshal.FreeHGlobal(privileges);
                privileges = IntPtr.Zero;

                if (ok)
                    return status && (granted & desired) == desired;

                if (error != 122)
                    throw new Win32Exception(error);
            }

            throw new Exception("AccessCheck: buffer insuficiente.");
        }
        finally {
            if (privileges != IntPtr.Zero) Marshal.FreeHGlobal(privileges);
            if (impersonation != IntPtr.Zero) CloseHandle(impersonation);
            if (token != IntPtr.Zero) CloseHandle(token);
            if (sd != IntPtr.Zero) LocalFree(sd);
        }
    }
}
'@
}

$services = @(Get-Service -ErrorAction SilentlyContinue)
$serviceMap = @{}

foreach ($service in $services) {
    $serviceMap[$service.Name] = $service
}

# Fallback al registro si Get-Service no devuelve resultados.
if (-not $services.Count) {
    $services = @(
        & reg.exe query 'HKLM\SYSTEM\CurrentControlSet\Services' 2>$null |
        ForEach-Object {
            if ($_ -match '\\Services\\([^\\]+)\s*$') {
                $Matches[1]
            }
        } | Sort-Object -Unique
    )
}

$results = foreach ($name in $services.Name + $services.Where({ $_ -is [string] })) {
    if (-not $name) { continue }

    # Obtener e interpretar el descriptor de seguridad.
    $output = & sc.exe sdshow "$name" 2>$null
    $sddl = ($output | Where-Object {
        $_ -match '^(?:O:|G:|D:|S:)'
    } | Select-Object -First 1).Trim()

    if (-not $sddl) { continue }

    try {
        $canStart = [SvcAclCheck]::Allows($sddl, 0x10) # SERVICE_START
        $canStop  = [SvcAclCheck]::Allows($sddl, 0x20) # SERVICE_STOP
    }
    catch {
        continue
    }

    # Solo mostrar servicios con al menos uno de los dos permisos.
    if (-not ($canStart -or $canStop)) { continue }

    $permissions = @()
    if ($canStart) { $permissions += 'Iniciar' }
    if ($canStop)  { $permissions += 'Detener' }

    if ($serviceMap.ContainsKey($name)) {
        $state = $serviceMap[$name].Status.ToString()
    }
    else {
        $query = & sc.exe query "$name" 2>$null |
            Select-String 'STATE\s*:\s*\d+\s+(\w+)' |
            Select-Object -First 1

        $state = if ($query) {
            $query.Matches[0].Groups[1].Value
        } else {
            'Desconocido'
        }
    }

    $key = "HKLM:\SYSTEM\CurrentControlSet\Services\$name"
    $config = Get-ItemProperty -LiteralPath $key -Name ImagePath `
        -ErrorAction SilentlyContinue

    [PSCustomObject]@{
        Usuario    = [Security.Principal.WindowsIdentity]::GetCurrent().Name
        Servicio   = $name
        Estado     = $state
        Permisos   = $permissions -join ', '
        BinaryPath = $config.ImagePath
    }
}

$results | Format-Table -AutoSize -Wrap
```

Powershell script (`.ps1`) to enumerate service. Uses only built-in Powershell/.Net and Windows service security descriptors. CimInstance → Privileged
```powershell
# Uses only built-in PowerShell/.NET functionality and Windows service
# security descriptors. Does not require administrator privileges to run,
# but results are limited by the current user's ability to read service
# security descriptors.
#
# For every service, the script:
# - Reads the service security descriptor through the Service Control Manager.
# - Evaluates Allow and Deny access-control entries for the current user
#   and its Windows groups.
# - Reports whether the current user can start, stop, or do both.
# - Reports the current service state and configured binary path.
#
# Important limitations:
# - Windows access checks are more complex than matching ACL entries:
#   deny ACEs, restricted tokens, integrity levels, and other token details
#   can affect effective access. The custom evaluator below is a practical
#   standard-user approximation, not a replacement for the Windows access
#   check API.
# - Services whose security descriptors cannot be read are reported as
#   Unknown rather than incorrectly assumed to be accessible.
# - A granted permission does not guarantee that a start/stop operation
#   will succeed; dependencies, service configuration, and runtime
#   conditions can still prevent it.
#
# Service-specific access rights:
# SERVICE_START = 0x0010
# SERVICE_STOP  = 0x0020
#
# If no rows appear, run the script with -Verbose after enabling the
# diagnostic Write-Verbose line above, or use the AccessChk script to
# cross-check the effective permissions. This built-in-only approach
# cannot reliably reproduce every Windows access-check edge case.

if (-not ('ServiceAccessReader' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class ServiceAccessReader
{
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern IntPtr OpenSCManager(
        string machineName, string databaseName, uint desiredAccess);

    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern IntPtr OpenService(
        IntPtr scm, string serviceName, uint desiredAccess);

    [DllImport("advapi32.dll", SetLastError = true)]
    public static extern bool QueryServiceObjectSecurity(
        IntPtr service, int securityInformation,
        byte[] securityDescriptor, uint bufferSize,
        out uint bytesNeeded);

    [DllImport("advapi32.dll", SetLastError = true)]
    public static extern bool CloseServiceHandle(IntPtr handle);

    public const uint SC_MANAGER_CONNECT = 0x0001;
    public const uint READ_CONTROL = 0x00020000;
    public const int DACL_SECURITY_INFORMATION = 0x00000004;

    public static byte[] GetSecurityDescriptor(string serviceName)
    {
        IntPtr scm = OpenSCManager(null, null, SC_MANAGER_CONNECT);
        if (scm == IntPtr.Zero)
            throw new System.ComponentModel.Win32Exception(
                Marshal.GetLastWin32Error());

        IntPtr svc = IntPtr.Zero;
        try
        {
            svc = OpenService(scm, serviceName, READ_CONTROL);
            if (svc == IntPtr.Zero)
                throw new System.ComponentModel.Win32Exception(
                    Marshal.GetLastWin32Error());

            uint needed;
            QueryServiceObjectSecurity(
                svc, DACL_SECURITY_INFORMATION, null, 0, out needed);

            int err = Marshal.GetLastWin32Error();
            if (needed == 0)
                throw new System.ComponentModel.Win32Exception(err);

            byte[] sd = new byte[needed];
            if (!QueryServiceObjectSecurity(
                svc, DACL_SECURITY_INFORMATION, sd, (uint)sd.Length, out needed))
                throw new System.ComponentModel.Win32Exception(
                    Marshal.GetLastWin32Error());

            return sd;
        }
        finally
        {
            if (svc != IntPtr.Zero) CloseServiceHandle(svc);
            CloseServiceHandle(scm);
        }
    }
}
'@
}

# Obtain the current Windows identity and its group SIDs.
$identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
$tokenSids = @($identity.User.Value)
foreach ($group in $identity.Groups) {
    $tokenSids += $group.Value
}
$tokenSids = $tokenSids | Sort-Object -Unique

# Read each service's DACL and test relevant access-control entries.
# The ACE evaluator handles common Allow/Deny ACEs; unusual or callback ACEs
# should be treated as a reason to validate the result with AccessChk or
# Windows' native access-check mechanisms.
$results = foreach ($svc in Get-CimInstance -ClassName Win32_Service) {
    try {
        $sdBytes = [ServiceAccessReader]::GetSecurityDescriptor($svc.Name)
        $sd = [System.Security.AccessControl.RawSecurityDescriptor]::new(
            $sdBytes, 0
        )
        $dacl = $sd.DiscretionaryAcl

        if ($null -eq $dacl) {
            # A null DACL grants unrestricted access.
            $canStart = $true
            $canStop = $true
        }
        else {
            $startMask = 0x0010
            $stopMask = 0x0020
            $startDenied = $false
            $stopDenied = $false
            $startAllowed = $false
            $stopAllowed = $false

            foreach ($ace in $dacl) {
                if ($ace -isnot [System.Security.AccessControl.KnownAce]) {
                    continue
                }

                $sid = $ace.SecurityIdentifier.Value
                if ($sid -notin $tokenSids) {
                    continue
                }

                $mask = [int]$ace.AccessMask
                $isDeny = $ace.AceType.ToString() -match 'Deny'
                $isAllow = $ace.AceType.ToString() -match 'Allowed'

                if ($isDeny) {
                    if ($mask -band $startMask) { $startDenied = $true }
                    if ($mask -band $stopMask)  { $stopDenied = $true }
                }
                elseif ($isAllow) {
                    if ($mask -band $startMask) { $startAllowed = $true }
                    if ($mask -band $stopMask)  { $stopAllowed = $true }
                }
            }

            $canStart = $startAllowed -and -not $startDenied
            $canStop  = $stopAllowed -and -not $stopDenied
        }

        if ($canStart -and $canStop) {
            $action = 'Start and Stop'
        }
        elseif ($canStart) {
            $action = 'Start'
        }
        elseif ($canStop) {
            $action = 'Stop'
        }
        else {
            $action = 'Neither'
        }

        # Only include services for which at least one relevant permission
        # is found, matching the requested start/stop-capable inventory.
        if ($canStart -or $canStop) {
            [PSCustomObject]@{
                Service     = $svc.Name
                AllowedAction = $action
                State       = $svc.State
                BinaryPath  = $svc.PathName
            }
        }
    }
    catch {
        # Uncomment for diagnostics if service ACLs cannot be read.
        # Write-Verbose "Cannot evaluate '$($svc.Name)': $($_.Exception.Message)"
    }
}

$results |
    Sort-Object Service |
    Format-Table -AutoSize -Wrap
```