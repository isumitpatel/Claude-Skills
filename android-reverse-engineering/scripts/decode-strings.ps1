# decode-strings.ps1 -- Quick decoder for Base64 / hex / single-byte XOR / ROT13.
# Useful during Phase 6 to unwrap obfuscated constants found in code.
param(
    [Parameter(Position=0)]
    [string]$Value,
    [string]$File,
    [ValidateSet('auto','b64','hex','xor','rot13','reverse')]
    [string]$Mode = 'auto',
    [int]$XorKey = 0,
    [Alias('h')]
    [switch]$Help
)

$ErrorActionPreference = 'Stop'

function Show-Usage {
    Write-Host @"
Usage:
  decode-strings.ps1 <value> [-Mode auto|b64|hex|xor|rot13|reverse] [-XorKey N]
  decode-strings.ps1 -File <path> [-Mode ...]

Examples:
  decode-strings.ps1 SGVsbG8gd29ybGQ=                 # auto / base64
  decode-strings.ps1 -Mode hex 48656c6c6f
  decode-strings.ps1 -Mode xor -XorKey 0x42 <hexbytes>
  decode-strings.ps1 -Mode rot13 "Uryyb"
  decode-strings.ps1 -File secrets.txt                # decode every line

Auto mode tries: base64, hex, rot13, reverse -- prints any printable result.
"@
    exit 0
}

if ($Help) { Show-Usage }

function Get-DecodeBase64 {
    param([string]$s)
    try {
        $b = [Convert]::FromBase64String($s)
        $t = [Text.Encoding]::UTF8.GetString($b)
        $printable = (($t -replace '[^\x20-\x7E\n\r\t]', '').Length / [Math]::Max(1, $t.Length))
        if ($printable -lt 0.8) { return $null }
        return $t
    } catch { return $null }
}

function Get-DecodeHex {
    param([string]$s)
    $clean = $s -replace '[^0-9A-Fa-f]', ''
    if (($clean.Length % 2) -ne 0 -or $clean.Length -lt 2) { return $null }
    try {
        $bytes = New-Object byte[] ($clean.Length / 2)
        for ($i = 0; $i -lt $clean.Length; $i += 2) {
            $bytes[$i/2] = [Convert]::ToByte($clean.Substring($i, 2), 16)
        }
        $t = [Text.Encoding]::UTF8.GetString($bytes)
        $printable = (($t -replace '[^\x20-\x7E\n\r\t]', '').Length / [Math]::Max(1, $t.Length))
        if ($printable -lt 0.8) { return $null }
        return $t
    } catch { return $null }
}

function Get-DecodeRot13 {
    param([string]$s)
    $sb = New-Object Text.StringBuilder
    foreach ($c in $s.ToCharArray()) {
        $code = [int][char]$c
        if ($code -ge 65 -and $code -le 90)      { $code = (($code - 65 + 13) % 26) + 65 }
        elseif ($code -ge 97 -and $code -le 122) { $code = (($code - 97 + 13) % 26) + 97 }
        [void]$sb.Append([char]$code)
    }
    return $sb.ToString()
}

function Get-DecodeReverse {
    param([string]$s)
    $arr = $s.ToCharArray()
    [Array]::Reverse($arr)
    return -join $arr
}

function Get-DecodeXor {
    param([string]$s, [int]$key)
    $clean = $s -replace '[^0-9A-Fa-f]', ''
    if (($clean.Length % 2) -ne 0) { return $null }
    try {
        $bytes = New-Object byte[] ($clean.Length / 2)
        for ($i = 0; $i -lt $clean.Length; $i += 2) {
            $bytes[$i/2] = [Convert]::ToByte($clean.Substring($i, 2), 16) -bxor $key
        }
        return [Text.Encoding]::UTF8.GetString($bytes)
    } catch { return $null }
}

function Invoke-Decode {
    param([string]$s)
    if ([string]::IsNullOrWhiteSpace($s)) { return }
    Write-Host "INPUT: $s"
    if ($Mode -eq 'auto') {
        $b64 = Get-DecodeBase64 $s
        if ($b64) { Write-Host "  [base64] $b64" }
        $hx  = Get-DecodeHex $s
        if ($hx)  { Write-Host "  [hex]    $hx" }
        $r13 = Get-DecodeRot13 $s
        if ($r13 -ne $s -and $r13 -match '^[\x20-\x7E]+$') { Write-Host "  [rot13]  $r13" }
        $rev = Get-DecodeReverse $s
        if ($rev -ne $s) { Write-Host "  [rev]    $rev" }
    } else {
        $r = $null
        switch ($Mode) {
            'b64'     { $r = Get-DecodeBase64 $s }
            'hex'     { $r = Get-DecodeHex $s }
            'rot13'   { $r = Get-DecodeRot13 $s }
            'reverse' { $r = Get-DecodeReverse $s }
            'xor'     {
                if ($XorKey -le 0) {
                    # try all 1-byte keys; print the most printable result
                    $best = $null; $bestScore = 0
                    for ($k = 1; $k -lt 256; $k++) {
                        $d = Get-DecodeXor -s $s -key $k
                        if (-not $d) { continue }
                        $p = (($d -replace '[^\x20-\x7E\n\r\t]', '').Length / [Math]::Max(1, $d.Length))
                        if ($p -gt $bestScore) { $bestScore = $p; $best = "[xor key=0x{0:X2}] {1}" -f $k, $d }
                    }
                    if ($best) { Write-Host "  $best (best of 1-byte keyspace)" }
                    return
                }
                $r = Get-DecodeXor -s $s -key $XorKey
            }
        }
        if ($r) { Write-Host "  [$Mode] $r" } else { Write-Host "  (decode failed)" }
    }
    Write-Host ""
}

if ($File) {
    if (-not (Test-Path $File)) { Write-Host "Error: file not found: $File" -ForegroundColor Red; exit 1 }
    Get-Content $File | ForEach-Object { Invoke-Decode $_.Trim() }
    return
}

if (-not $Value) { Show-Usage }
Invoke-Decode $Value
