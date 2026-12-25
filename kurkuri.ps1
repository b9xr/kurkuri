$TestMap = $false
$NoElevate = $false
$Hold = ($env:KURKURI_HOLD -eq '1')
$LocalPayload = ''
$PayloadUrl = 'https://raw.githubusercontent.com/b9xr/kurkuri/main/payload.enc'
$LicUrl = 'https://raw.githubusercontent.com/b9xr/kurkuri/main/lic.json'
$Key = ''
$WatchSecs = 300
for ($ai = 0; $ai -lt $args.Count; $ai++) {
    $tok = [string]$args[$ai]
    $next = ''
    if ($ai + 1 -lt $args.Count) { $next = [string]$args[$ai + 1] }
    switch -Regex ($tok) {
        '^-TestMap$' { $TestMap = $true; continue }
        '^-NoElevate$' { $NoElevate = $true; continue }
        '^-Hold$' { $Hold = $true; continue }
        '^-LocalPayload$' { $LocalPayload = $next; $ai++; continue }
        '^-PayloadUrl$' { $PayloadUrl = $next; $ai++; continue }
        '^-LicUrl$' { $LicUrl = $next; $ai++; continue }
        '^-Key$' { $Key = $next; $ai++; continue }
        '^-WatchSecs$' { try { $WatchSecs = [int]$next } catch { }; $ai++; continue }
    }
}

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$ScriptUrl = 'https://raw.githubusercontent.com/b9xr/kurkuri/main/kurkuri.ps1'
$PayloadKeyObf = 'utdu2RHChEEWUrzaFlut58FN5HLB6diYQvDg0y9cmWs='
$LocalFallback = 'C:\xi\xi\x64\Release\kurkuri_core.dll'
$Esc = [char]27
$script:Hwid = ''
$script:KeyHash = ''

function Rgb([string]$hex) {
    return @(
        [Convert]::ToInt32($hex.Substring(0, 2), 16),
        [Convert]::ToInt32($hex.Substring(2, 2), 16),
        [Convert]::ToInt32($hex.Substring(4, 2), 16)
    )
}

function Paint([string]$text, [string]$fg, [string]$bgHex = '') {
    $r, $g, $b = Rgb $fg
    $seq = "$Esc[38;2;$r;$g;$b"
    if ($bgHex) {
        $br, $bg, $bb = Rgb $bgHex
        $seq += "$Esc[48;2;$br;$bg;$bb"
    }
    return $seq + 'm' + $text + "$Esc[0m"
}

function Write-Ok([string]$m)   { Write-Host ((Paint '  [+] ' '7FA9EE') + (Paint $m 'C2CEE6')) }
function Write-Err([string]$m)  { Write-Host ((Paint '  [-] ' 'F38BA8') + (Paint $m 'F38BA8')) }
function Write-Info([string]$m) { Write-Host ((Paint '  [ ] ' '4D72B9') + (Paint $m '7186B3')) }

function Fail([string]$m) {
    Write-Host ''
    Write-Err $m
    if ($Hold) { [void](Read-Host '  press enter to close') }
    exit 1
}

function Write-Banner {
    $art = @(
        '##   ## ##   ## ######  ##   ## ##   ## ######  #####',
        '##  ##  ##   ## ##   ## ##  ##  ##   ## ##   ##   #  ',
        '## ##   ##   ## ##   ## ## ##   ##   ## ##   ##   #  ',
        '####    ##   ## ######  ####    ##   ## ######    #  ',
        '## ##   ##   ## ##  ##  ## ##   ##   ## ##  ##    #  ',
        '##  ##  ##   ## ##   ## ##  ##  ##   ## ##   ##   #  ',
        '##   ##  ####   ##   ## ##   ##  ####   ##   ## #####'
    )
    $rows = @('8FB4F2', '7CA6EE', '6996E2', '5884D2', '4D72B9', '4266B0', '3C61A5')
    $bg = '0C1C3D'
    $block = [string][char]0x2588
    Write-Host ''
    for ($i = 0; $i -lt $art.Count; $i++) {
        $line = $art[$i].Replace('#', $block)
        Write-Host (Paint ('  ' + $line.PadRight(57)) $rows[$i] $bg)
    }
    Write-Host (Paint ('  ' + ('-' * 57)) '34538F' $bg)
    Write-Host (Paint '  fileless edition' '628FDB' $bg)
    Write-Host (Paint ('  ' + (' ' * 57)) '628FDB' $bg)
}

function Get-WebBytes([string]$url) {
    $wc = New-Object System.Net.WebClient
    $wc.Headers.Add('User-Agent', 'kurkuri-fileless')
    try { return $wc.DownloadData($url) } finally { $wc.Dispose() }
}

function Get-WebString([string]$url) {
    $wc = New-Object System.Net.WebClient
    $wc.Headers.Add('User-Agent', 'kurkuri-fileless')
    try { return $wc.DownloadString($url) } finally { $wc.Dispose() }
}

function Get-Sha256Hex([string]$text, [string]$case = 'X2') {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { $bytes = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($text)) } finally { $sha.Dispose() }
    return -join ($bytes | ForEach-Object { $_.ToString($case) })
}

function Get-LocalHwid {
    $guid = ''
    try {
        $guid = [string](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Cryptography' -ErrorAction Stop).MachineGuid
    } catch {
        throw 'cannot read MachineGuid'
    }
    $guid = $guid.Trim().ToLowerInvariant()
    if (-not $guid) { throw 'empty MachineGuid' }
    return (Get-Sha256Hex $guid 'X2')
}

function Get-License {
    for ($i = 0; $i -lt 2; $i++) {
        try {
            $url = $LicUrl + '?t=' + [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
            $raw = Get-WebString $url
            $obj = $raw | ConvertFrom-Json
            if ($obj -and $obj.keys) { return $obj }
        } catch {
            Start-Sleep -Milliseconds 350
        }
    }
    return $null
}

function Get-KeyState([string]$hash, $lic) {
    $prop = $lic.keys.PSObject.Properties[$hash]
    if (-not $prop) { return 'unknown' }
    $e = $prop.Value
    if ($e.revoked) { return 'revoked' }
    $bound = ''
    if ($e.hwid) { $bound = ([string]$e.hwid).Trim().ToUpperInvariant() }
    if ($bound -and $bound -ne $script:Hwid) { return 'hwid' }
    return 'ok'
}

function Test-KeyFormat([string]$k) {
    return [regex]::IsMatch($k, '^KUR(-[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{5}){4}$')
}

function Get-PayloadKey {
    $raw = [Convert]::FromBase64String($PayloadKeyObf)
    $out = New-Object byte[] $raw.Length
    for ($i = 0; $i -lt $raw.Length; $i++) { $out[$i] = [byte]($raw[$i] -bxor 0x5A) }
    return $out
}

function Decrypt-Payload([byte[]]$blob) {
    if ($blob.Length -lt 48) { throw 'payload is too small' }
    $key = Get-PayloadKey
    $iv = New-Object byte[] 16
    [Array]::Copy($blob, 0, $iv, 0, 16)
    $aes = New-Object System.Security.Cryptography.AesCryptoServiceProvider
    $aes.KeySize = 256
    $aes.Key = $key
    $aes.IV = $iv
    $aes.Mode = [System.Security.Cryptography.CipherMode]::CBC
    $aes.Padding = [System.Security.Cryptography.PaddingMode]::PKCS7
    $dec = $aes.CreateDecryptor()
    try {
        return $dec.TransformFinalBlock($blob, 16, $blob.Length - 16)
    } finally {
        $dec.Dispose()
        $aes.Dispose()
    }
}

function Get-PayloadBytes {
    if ($LocalPayload) {
        if (-not (Test-Path -LiteralPath $LocalPayload -PathType Leaf)) { throw "local payload not found: $LocalPayload" }
        return [IO.File]::ReadAllBytes($LocalPayload)
    }
    try {
        return Get-WebBytes ($PayloadUrl + '?t=' + [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds())
    } catch {
        if (Test-Path -LiteralPath $LocalFallback -PathType Leaf) {
            Write-Info 'remote payload unreachable, using local build'
            return [IO.File]::ReadAllBytes($LocalFallback)
        }
        throw "payload download failed: $($_.Exception.Message)"
    }
}

$ShimSource = @'
using System;
using System.Runtime.InteropServices;
using System.Text;

namespace Kurkuri
{
    public static class Native
    {
        [DllImport("kernel32.dll")] static extern IntPtr GetStdHandle(int nStdHandle);
        [DllImport("kernel32.dll")] static extern bool GetConsoleMode(IntPtr h, out uint mode);
        [DllImport("kernel32.dll")] static extern bool SetConsoleMode(IntPtr h, uint mode);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindowW(string cls, string title);

        public static void EnableVt()
        {
            try
            {
                IntPtr h = GetStdHandle(-11);
                uint m;
                if (h != IntPtr.Zero && h != new IntPtr(-1) && GetConsoleMode(h, out m)) SetConsoleMode(h, m | 4u);
                h = GetStdHandle(-12);
                if (h != IntPtr.Zero && h != new IntPtr(-1) && GetConsoleMode(h, out m)) SetConsoleMode(h, m | 4u);
            }
            catch { }
        }

        public static bool IsAlive()
        {
            return FindWindowW("KurkuriMenu", null) != IntPtr.Zero || FindWindowW("KurkuriOverlay", null) != IntPtr.Zero;
        }
    }

    public static class Core
    {
        const uint MEM_COMMIT = 0x1000, MEM_RESERVE = 0x2000, MEM_RELEASE = 0x8000;
        const uint PAGE_EXECUTE_READWRITE = 0x40, PAGE_EXECUTE_READ = 0x20, PAGE_READWRITE = 0x04, PAGE_READONLY = 0x02;

        [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr VirtualAlloc(IntPtr addr, UIntPtr size, uint type, uint protect);
        [DllImport("kernel32.dll", SetLastError = true)] static extern bool VirtualFree(IntPtr addr, UIntPtr size, uint type);
        [DllImport("kernel32.dll", SetLastError = true)] static extern bool VirtualProtect(IntPtr addr, UIntPtr size, uint newProtect, out uint oldProtect);
        [DllImport("kernel32.dll", CharSet = CharSet.Ansi, SetLastError = true)] static extern IntPtr LoadLibraryA(string name);
        [DllImport("kernel32.dll", CharSet = CharSet.Ansi, SetLastError = true)] static extern IntPtr GetProcAddress(IntPtr mod, string name);
        [DllImport("kernel32.dll", EntryPoint = "GetProcAddress", SetLastError = true)] static extern IntPtr GetProcAddressOrdinal(IntPtr mod, IntPtr ordinal);
        [DllImport("kernel32.dll")] static extern bool FlushInstructionCache(IntPtr proc, IntPtr addr, UIntPtr size);
        [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
        [DllImport("kernel32.dll")] static extern bool RtlAddFunctionTable(IntPtr table, uint count, IntPtr baseAddr);

        [UnmanagedFunctionPointer(CallingConvention.StdCall)]
        delegate uint EntryFn(IntPtr hinst, uint reason, IntPtr reserved);

        static string ReadCStr(byte[] buf, int off)
        {
            int e = off;
            while (e < buf.Length && buf[e] != 0) e++;
            return Encoding.ASCII.GetString(buf, off, e - off);
        }

        static bool ResolveImports(byte[] img, int dirs)
        {
            uint impRva = BitConverter.ToUInt32(img, dirs + 8);
            uint impSize = BitConverter.ToUInt32(img, dirs + 12);
            if (impRva == 0 || impSize == 0) return true;
            int p = (int)impRva;
            for (int guard = 0; guard < 256; guard++)
            {
                uint oft = BitConverter.ToUInt32(img, p);
                uint nameRva = BitConverter.ToUInt32(img, p + 12);
                uint ft = BitConverter.ToUInt32(img, p + 16);
                if (nameRva == 0) break;
                string dll = ReadCStr(img, (int)nameRva);
                IntPtr mod = LoadLibraryA(dll);
                if (mod == IntPtr.Zero) return false;
                int t = (int)(oft != 0 ? oft : ft);
                int iat = (int)ft;
                for (int k = 0; k < 65536; k++)
                {
                    ulong val = BitConverter.ToUInt64(img, t);
                    if (val == 0) break;
                    IntPtr fn;
                    if ((val & 0x8000000000000000UL) != 0)
                    {
                        fn = GetProcAddressOrdinal(mod, new IntPtr((long)(val & 0xFFFF)));
                    }
                    else
                    {
                        string fnName = ReadCStr(img, (int)(val & 0x7FFFFFFF) + 2);
                        fn = GetProcAddress(mod, fnName);
                    }
                    if (fn == IntPtr.Zero) return false;
                    Buffer.BlockCopy(BitConverter.GetBytes(fn.ToInt64()), 0, img, iat, 8);
                    t += 8;
                    iat += 8;
                }
                p += 20;
            }
            return true;
        }

        static void Relocate(byte[] img, int dirs, long delta)
        {
            if (delta == 0) return;
            uint relRva = BitConverter.ToUInt32(img, dirs + 5 * 8);
            uint relSz = BitConverter.ToUInt32(img, dirs + 5 * 8 + 4);
            if (relRva == 0 || relSz == 0) return;
            int p = (int)relRva;
            int end = Math.Min(img.Length, p + (int)relSz);
            while (p + 8 <= end)
            {
                uint pageRva = BitConverter.ToUInt32(img, p);
                uint blockSize = BitConverter.ToUInt32(img, p + 4);
                if (blockSize < 8) break;
                int cnt = ((int)blockSize - 8) / 2;
                for (int i = 0; i < cnt; i++)
                {
                    int at = p + 8 + i * 2;
                    if (at + 2 > end) break;
                    ushort e = BitConverter.ToUInt16(img, at);
                    int type = e >> 12;
                    int off = e & 0xFFF;
                    int where = (int)pageRva + off;
                    if (type == 10 && where + 8 <= img.Length)
                    {
                        long v = BitConverter.ToInt64(img, where) + delta;
                        Buffer.BlockCopy(BitConverter.GetBytes(v), 0, img, where, 8);
                    }
                    else if (type == 3 && where + 4 <= img.Length)
                    {
                        int v = unchecked(BitConverter.ToInt32(img, where) + (int)delta);
                        Buffer.BlockCopy(BitConverter.GetBytes(v), 0, img, where, 4);
                    }
                }
                p += (int)blockSize;
            }
        }

        public static long Map(byte[] pe)
        {
            if (pe == null || pe.Length < 0x200) return 0;
            if (pe[0] != 0x4D || pe[1] != 0x5A) return 0;
            int lfanew = BitConverter.ToInt32(pe, 0x3C);
            if (lfanew <= 0 || lfanew + 0x108 > pe.Length) return 0;
            if (BitConverter.ToUInt32(pe, lfanew) != 0x00004550) return 0;
            int coff = lfanew + 4;
            int machine = BitConverter.ToUInt16(pe, coff);
            int nsec = BitConverter.ToUInt16(pe, coff + 2);
            int optSize = BitConverter.ToUInt16(pe, coff + 16);
            int opt = coff + 20;
            if (machine != 0x8664 || BitConverter.ToUInt16(pe, opt) != 0x20B) return 0;
            uint entryRva = BitConverter.ToUInt32(pe, opt + 0x10);
            ulong imageBase = BitConverter.ToUInt64(pe, opt + 0x18);
            uint sizeOfImage = BitConverter.ToUInt32(pe, opt + 0x38);
            uint sizeOfHeaders = BitConverter.ToUInt32(pe, opt + 0x3C);
            int dirs = opt + 0x70;
            if (sizeOfImage < 0x1000 || sizeOfImage > 0x20000000) return 0;
            if (sizeOfHeaders == 0 || sizeOfHeaders > pe.Length || sizeOfHeaders > sizeOfImage) return 0;

            IntPtr alloc = VirtualAlloc(new IntPtr(unchecked((long)imageBase)), new UIntPtr(sizeOfImage), MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
            if (alloc == IntPtr.Zero) alloc = VirtualAlloc(IntPtr.Zero, new UIntPtr(sizeOfImage), MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
            if (alloc == IntPtr.Zero) return 0;

            byte[] img = new byte[sizeOfImage];
            Buffer.BlockCopy(pe, 0, img, 0, (int)sizeOfHeaders);
            int secs = opt + optSize;
            for (int i = 0; i < nsec; i++)
            {
                int s = secs + i * 40;
                uint va = BitConverter.ToUInt32(pe, s + 12);
                uint rsize = BitConverter.ToUInt32(pe, s + 16);
                uint rptr = BitConverter.ToUInt32(pe, s + 20);
                if (rsize == 0) continue;
                if (rptr + rsize > pe.Length || va + rsize > sizeOfImage) continue;
                Buffer.BlockCopy(pe, (int)rptr, img, (int)va, (int)rsize);
            }

            long delta = alloc.ToInt64() - unchecked((long)imageBase);
            Relocate(img, dirs, delta);
            if (!ResolveImports(img, dirs))
            {
                VirtualFree(alloc, UIntPtr.Zero, MEM_RELEASE);
                return 0;
            }
            Marshal.Copy(img, 0, alloc, img.Length);

            for (int i = 0; i < nsec; i++)
            {
                int s = secs + i * 40;
                uint va = BitConverter.ToUInt32(img, s + 12);
                uint vsize = BitConverter.ToUInt32(img, s + 8);
                uint ch = BitConverter.ToUInt32(img, s + 36);
                if (vsize == 0) continue;
                uint prot = (ch & 0x20000000) != 0
                    ? ((ch & 0x80000000) != 0 ? PAGE_EXECUTE_READWRITE : PAGE_EXECUTE_READ)
                    : ((ch & 0x80000000) != 0 ? PAGE_READWRITE : PAGE_READONLY);
                uint old;
                VirtualProtect(new IntPtr(alloc.ToInt64() + (long)va), new UIntPtr(vsize), prot, out old);
            }

            uint exRva = BitConverter.ToUInt32(img, dirs + 3 * 8);
            uint exSz = BitConverter.ToUInt32(img, dirs + 3 * 8 + 4);
            if (exRva != 0 && exSz != 0)
                RtlAddFunctionTable(new IntPtr(alloc.ToInt64() + (long)exRva), exSz / 12, alloc);

            FlushInstructionCache(GetCurrentProcess(), alloc, new UIntPtr(sizeOfImage));

            IntPtr entry = new IntPtr(alloc.ToInt64() + (long)entryRva);
            EntryFn fn = (EntryFn)Marshal.GetDelegateForFunctionPointer(entry, typeof(EntryFn));
            uint ok = 0;
            try { ok = fn(alloc, 1, IntPtr.Zero); }
            catch { ok = 0; }
            if (ok == 0) return 0;
            return alloc.ToInt64();
        }
    }
}
'@

function Initialize-Shim {
    if (-not ('Kurkuri.Core' -as [type])) {
        Add-Type -TypeDefinition $ShimSource -Language CSharp
    }
    try { [Kurkuri.Native]::EnableVt() } catch { }
}

function Request-Admin {
    Write-Info 'requesting administrator...'
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass')
    if ($PSCommandPath) {
        $argList += @('-File', "`"$PSCommandPath`"", '-Hold')
    } else {
        $cmd = "`$env:KURKURI_HOLD='1'; try { `$c=(Invoke-WebRequest -Uri '$ScriptUrl' -UseBasicParsing).Content; if (`$c -is [byte[]]) { `$c=[Text.Encoding]::UTF8.GetString(`$c) }; Invoke-Expression `$c } catch { Write-Host `$_.Exception.Message; Read-Host 'press enter to close' }"
        $argList += @('-Command', "`"$cmd`"")
    }
    try {
        Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -Verb RunAs | Out-Null
    } catch {
        Write-Err 'elevation was cancelled'
    }
}

function Read-LoginKey($lic) {
    if ($Key) {
        $script:KeyHash = Get-Sha256Hex $Key.Trim().ToUpperInvariant() 'x2'
        return $Key.Trim().ToUpperInvariant()
    }
    for ($try = 0; $try -lt 6; $try++) {
        Write-Host ''
        [Console]::Write((Paint '  key ' '628FDB') + (Paint '> ' '4D72B9'))
        $line = ''
        try { $line = Read-Host } catch { return '' }
        $k = ([string]$line).Trim().ToUpperInvariant()
        if (-not $k) { continue }
        if (-not (Test-KeyFormat $k)) {
            Write-Host ((Paint '  [-] ' 'F38BA8') + (Paint 'bad key format (expected KUR-XXXXX-XXXXX-XXXXX-XXXXX)' 'F38BA8'))
            continue
        }
        $script:KeyHash = Get-Sha256Hex $k 'x2'
        $state = Get-KeyState $script:KeyHash $lic
        if ($state -eq 'ok') {
            return $k
        } elseif ($state -eq 'hwid') {
            Write-Host ((Paint '  [-] ' 'F38BA8') + (Paint 'this key is bound to another pc' 'F38BA8'))
        } elseif ($state -eq 'revoked') {
            Write-Host ((Paint '  [-] ' 'F38BA8') + (Paint 'this key has been revoked' 'F38BA8'))
        } else {
            Write-Host ((Paint '  [-] ' 'F38BA8') + (Paint 'unknown key' 'F38BA8'))
        }
    }
    return ''
}

function Start-Live([byte[]]$pe) {
    Initialize-Shim
    $base = [Kurkuri.Core]::Map($pe)
    if ($base -eq 0) { Fail 'failed to map the core into this process' }
    Write-Ok ("mapped at 0x{0:X}" -f $base)
    return $base
}

Initialize-Shim
Write-Banner

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -and -not $NoElevate -and -not $TestMap) {
    Request-Admin
    return
}

if ($TestMap) {
    try {
        $blob = Get-PayloadBytes
        $pe = $blob
        if (-not ($blob.Length -gt 2 -and $blob[0] -eq 0x4D -and $blob[1] -eq 0x5A)) {
            $pe = Decrypt-Payload $blob
        }
        Write-Ok ("payload ready ({0} KB)" -f [Math]::Round($pe.Length / 1KB))
        $base = Start-Live $pe
        Write-Info 'test mode: mapped, idling until the menu closes'
        $seen = $false
        for ($i = 0; $i -lt 40; $i++) {
            Start-Sleep -Milliseconds 250
            if ([Kurkuri.Native]::IsAlive()) { $seen = $true; break }
        }
        if (-not $seen) { Write-Err 'window did not appear'; exit 1 }
        for ($i = 0; $i -lt 240; $i++) {
            Start-Sleep -Milliseconds 250
            if (-not [Kurkuri.Native]::IsAlive()) { break }
        }
        if ($Hold) { [void](Read-Host '  press enter to close') }
        exit 0
    } catch {
        Fail $_.Exception.Message
    }
}

try {
    $script:Hwid = Get-LocalHwid
} catch {
    Fail ("cannot compute hwid: {0}" -f $_.Exception.Message)
}

Write-Info 'connecting to license server...'
$lic = Get-License
if ($null -eq $lic) { Fail 'license server unreachable - try again' }
Write-Ok 'license server ready'

$key = Read-LoginKey $lic
if (-not $key) { Fail 'login cancelled' }

$state = Get-KeyState $script:KeyHash $lic
if ($state -ne 'ok') { Fail 'key is no longer valid' }
Write-Host ((Paint '  [+] ' '7FA9EE') + (Paint 'welcome back' 'C2CEE6') + (Paint ("  hwid {0}" -f $script:Hwid.Substring(0, 16)) '4D72B9'))

try {
    Write-Info 'fetching payload...'
    $blob = Get-PayloadBytes
    $pe = $blob
    if (-not ($blob.Length -gt 2 -and $blob[0] -eq 0x4D -and $blob[1] -eq 0x5A)) {
        $pe = Decrypt-Payload $blob
    }
    if (-not ($pe.Length -gt 2 -and $pe[0] -eq 0x4D -and $pe[1] -eq 0x5A)) { throw 'payload is not a valid image' }
    Write-Ok ("payload ready ({0} KB)" -f [Math]::Round($pe.Length / 1KB))
} catch {
    Fail $_.Exception.Message
}

Write-Info 'injecting...'
$base = Start-Live $pe
Write-Ok 'injected - waiting for roblox'
Write-Ok 'insert = menu, f8 = overlay, keep this window open'

$seen = $false
$started = [DateTime]::UtcNow
$nextCheck = $started.AddSeconds([Math]::Max(30, $WatchSecs))
while ($true) {
    Start-Sleep -Milliseconds 600
    $alive = [Kurkuri.Native]::IsAlive()
    if (-not $seen) {
        if ($alive) {
            $seen = $true
        } elseif (([DateTime]::UtcNow - $started).TotalSeconds -gt 20) {
            Write-Host ''
            Write-Err 'the menu never appeared - payload failed to start'
            if ($Hold) { [void](Read-Host '  press enter to close') }
            exit 1
        }
    } elseif (-not $alive) {
        Write-Info 'menu closed - exiting'
        exit 0
    }
    if ([DateTime]::UtcNow -ge $nextCheck) {
        $nextCheck = [DateTime]::UtcNow.AddSeconds([Math]::Max(30, $WatchSecs))
        $fresh = Get-License
        if ($null -ne $fresh) {
            $st = Get-KeyState $script:KeyHash $fresh
            if ($st -ne 'ok') {
                Write-Host ''
                Write-Err ("license no longer valid ({0}) - closing" -f $st)
                Start-Sleep -Seconds 2
                Stop-Process -Id $PID -Force
            }
        }
    }
}
