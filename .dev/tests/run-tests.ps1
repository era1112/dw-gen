# Test suite for dw-gen.ps1. Runs dw-gen.ps1 in a child process of the same
# PowerShell that runs this file:
#   powershell.exe -NoProfile -File tests\run-tests.ps1
#   pwsh -NoProfile -File tests/run-tests.ps1
# Exit 0 when all tests pass, 1 otherwise.

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$here     = Split-Path -Parent $MyInvocation.MyCommand.Path
$root     = Split-Path -Parent $here
$dw       = Join-Path $root 'dw-gen.ps1'
$stream   = Join-Path $here 'stream.bin'
$expected = Join-Path $here 'stream.expected'
$listRef  = Join-Path $root 'eff_large_wordlist.txt'
$psExe    = (Get-Process -Id $PID).Path
$tmp      = Join-Path ([System.IO.Path]::GetTempPath()) ('dw-gen-tests-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $tmp)

$script:pass = 0
$script:fail = 0
function Ok([string]$Name, [bool]$Cond, [string]$Detail = '') {
  if ($Cond) { $script:pass++; Write-Host "PASS  $Name" }
  else { $script:fail++; Write-Host "FAIL  $Name"; if ($Detail) { Write-Host "      $Detail" } }
}

function Quote-Arg([string]$A) {
  if ($A -ne '' -and $A -notmatch '[\s"]') { return $A }
  return '"' + ($A -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
}

# Run a script with arguments; returns @{ Rc; Out (byte[]); OutText; Err }
function Invoke-Dw([string]$Script, [string[]]$DwArgs) {
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $psExe
  $all = @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $Script) + $DwArgs
  $psi.Arguments = ($all | ForEach-Object { Quote-Arg $_ }) -join ' '
  $psi.UseShellExecute = $false
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.CreateNoWindow = $true
  $p = [System.Diagnostics.Process]::Start($psi)
  $errTask = $p.StandardError.ReadToEndAsync()
  $ms = New-Object System.IO.MemoryStream
  $p.StandardOutput.BaseStream.CopyTo($ms)
  $p.WaitForExit()
  $bytes = $ms.ToArray()
  return @{
    Rc = $p.ExitCode
    Out = $bytes
    OutText = [System.Text.Encoding]::ASCII.GetString($bytes)
    Err = $errTask.Result
  }
}

function Same-Bytes([byte[]]$A, [byte[]]$B) {
  if ($A.Length -ne $B.Length) { return $false }
  for ($i = 0; $i -lt $A.Length; $i++) { if ($A[$i] -ne $B[$i]) { return $false } }
  return $true
}

function Count-Words([string]$Text) {
  return @($Text.TrimEnd("`n").Split(' ') | Where-Object { $_ -ne '' }).Count
}

try {
  Write-Host "dw-gen tests: PowerShell $($PSVersionTable.PSVersion) ($($PSVersionTable.PSEdition)), $([Environment]::OSVersion.VersionString)"

  # --- the script file itself -------------------------------------------------
  $raw = [System.IO.File]::ReadAllBytes($dw)
  $nonAscii = @($raw | Where-Object { $_ -gt 127 }).Count
  Ok 'dw-gen.ps1 is ASCII, LF only, no BOM' (($nonAscii -eq 0) -and ([Array]::IndexOf($raw, [byte]13) -lt 0))

  # --- usage errors (exit 2) --------------------------------------------------
  $r = Invoke-Dw $dw @('-Words', '7', '-MinEntropy', '90'); Ok '-Words with -MinEntropy -> exit 2' ($r.Rc -eq 2 -and $r.Out.Length -eq 0) "rc=$($r.Rc)"
  $r = Invoke-Dw $dw @('-Bogus');                           Ok 'unknown parameter -> exit 2' ($r.Rc -eq 2) "rc=$($r.Rc)"
  $r = Invoke-Dw $dw @('-Words', '0');                      Ok '-Words 0 -> exit 2' ($r.Rc -eq 2) "rc=$($r.Rc)"
  $r = Invoke-Dw $dw @('-Words', '65');                     Ok '-Words 65 -> exit 2' ($r.Rc -eq 2) "rc=$($r.Rc)"
  $r = Invoke-Dw $dw @('-Words');                           Ok '-Words without value -> exit 2' ($r.Rc -eq 2) "rc=$($r.Rc)"
  $r = Invoke-Dw $dw @('-Prefix', 'X', '-NoPrefix');        Ok '-Prefix with -NoPrefix -> exit 2' ($r.Rc -eq 2) "rc=$($r.Rc)"

  # --- help / version ----------------------------------------------------------
  $r = Invoke-Dw $dw @('-Help')
  Ok '-Help -> exit 0, text on stderr only' ($r.Rc -eq 0 -and $r.Out.Length -eq 0 -and $r.Err.Length -gt 0) "rc=$($r.Rc)"
  Ok '-Help does not mention the hidden test parameter' ($r.Err -notmatch 'TestRandomSource')
  $r = Invoke-Dw $dw @('-Version')
  Ok "-Version -> 'dw-gen 1.0.0' on stderr" ($r.Rc -eq 0 -and $r.Out.Length -eq 0 -and $r.Err.Trim() -eq 'dw-gen 1.0.0') "rc=$($r.Rc) err=$($r.Err)"

  # --- word list integrity (exit 1) ---------------------------------------------
  $ref = [System.IO.File]::ReadAllBytes($listRef)
  $copy = Join-Path $tmp 'list.txt'
  [System.IO.File]::WriteAllBytes($copy, $ref)
  $tampered = [byte[]]$ref.Clone()
  $tampered[$tampered.Length - 2] = [byte][char]'n'     # zoom -> zoon
  $tamperedPath = Join-Path $tmp 'tampered.txt'
  [System.IO.File]::WriteAllBytes($tamperedPath, $tampered)
  $r = Invoke-Dw $dw @('-WordList', $tamperedPath, '-TestRandomSource', $stream)
  Ok 'tampered -WordList -> exit 1' ($r.Rc -eq 1 -and $r.Out.Length -eq 0 -and $r.Err -match 'SHA256 mismatch') "rc=$($r.Rc) err=$($r.Err)"
  $crlfPath = Join-Path $tmp 'crlf.txt'
  [System.IO.File]::WriteAllText($crlfPath, ([System.Text.Encoding]::ASCII.GetString($ref) -replace "`n", "`r`n"), (New-Object System.Text.ASCIIEncoding))
  $r = Invoke-Dw $dw @('-WordList', $crlfPath, '-TestRandomSource', $stream)
  Ok 'CRLF -WordList -> exit 1' ($r.Rc -eq 1 -and $r.Out.Length -eq 0 -and $r.Err -match 'CRLF') "rc=$($r.Rc)"
  $noNl = Join-Path $tmp 'nofinalnl.txt'
  [System.IO.File]::WriteAllBytes($noNl, $ref[0..($ref.Length - 2)])
  $r = Invoke-Dw $dw @('-WordList', $noNl, '-TestRandomSource', $stream)
  Ok '-WordList without final newline -> exit 1' ($r.Rc -eq 1) "rc=$($r.Rc)"
  $r = Invoke-Dw $dw @('-WordList', (Join-Path $tmp 'missing.txt'))
  Ok 'missing -WordList -> exit 1' ($r.Rc -eq 1) "rc=$($r.Rc)"
  # Tampered embedded list: copy the script and change the last word.
  $scriptText = [System.Text.Encoding]::ASCII.GetString($raw)
  $badScript = Join-Path $tmp 'dw-tampered.ps1'
  [System.IO.File]::WriteAllText($badScript, $scriptText.Replace("66666`tzoom`n'@", "66666`tzoon`n'@"), (New-Object System.Text.ASCIIEncoding))
  $r = Invoke-Dw $badScript @('-TestRandomSource', $stream)
  Ok 'tampered embedded list -> exit 1' ($r.Rc -eq 1 -and $r.Out.Length -eq 0 -and $r.Err -match 'SHA256 mismatch') "rc=$($r.Rc) err=$($r.Err)"

  # --- fixed byte stream ---------------------------------------------------------
  $r1 = Invoke-Dw $dw @('-TestRandomSource', $stream, '-Count', '5', '-Words', '7')
  # "-Separator:-" because Windows PowerShell 5.1 -File rejects a bare "-" argument.
  $r2 = Invoke-Dw $dw @('-TestRandomSource', $stream, '-Count', '5', '-Words', '7', '-NoPrefix', '-Separator:-')
  $actual = [byte[]]($r1.Out + $r2.Out)
  Ok 'stream.bin -> stream.expected (byte-identical)' ($r1.Rc -eq 0 -and $r2.Rc -eq 0 -and (Same-Bytes $actual ([System.IO.File]::ReadAllBytes($expected)))) "rc=$($r1.Rc)/$($r2.Rc) err=$($r1.Err)$($r2.Err)"
  Ok "test mode warns 'TEST MODE: NOT RANDOM' on stderr" ($r1.Err -match '(?m)^TEST MODE: NOT RANDOM\r?$')
  Ok 'stream starts with rejections, then abacus, zoom' ($r1.OutText.StartsWith('1!Aabacuszoom'))

  $r = Invoke-Dw $dw @('-WordList', $copy, '-TestRandomSource', $stream, '-Count', '5', '-Words', '7')
  Ok '-WordList reference copy gives the same output as the embedded list' ($r.Rc -eq 0 -and (Same-Bytes $r.Out $r1.Out)) "rc=$($r.Rc)"

  $r = Invoke-Dw $dw @('-TestRandomSource', $stream, '-MinEntropy', '128', '-Separator', ' ', '-NoPrefix')
  Ok '-MinEntropy 128 -> 10 words' ($r.Rc -eq 0 -and (Count-Words $r.OutText) -eq 10) "rc=$($r.Rc) out=$($r.OutText)"
  $r = Invoke-Dw $dw @('-TestRandomSource', $stream, '-MinEntropy', '91', '-Separator', ' ', '-NoPrefix')
  Ok '-MinEntropy 91 -> 8 words' ($r.Rc -eq 0 -and (Count-Words $r.OutText) -eq 8) "rc=$($r.Rc)"

  $r = Invoke-Dw $dw @('-TestRandomSource', $stream, '-Count', '100', '-Words', '64')
  Ok 'exhausted test stream -> exit 1' ($r.Rc -eq 1 -and $r.Err -match 'exhausted') "rc=$($r.Rc)"
  $short = Join-Path $tmp 'short.bin'
  [System.IO.File]::WriteAllBytes($short, ([System.IO.File]::ReadAllBytes($stream))[0..2])
  $r = Invoke-Dw $dw @('-TestRandomSource', $short)
  Ok '3-byte stream -> exit 1, nothing on stdout' ($r.Rc -eq 1 -and $r.Out.Length -eq 0) "rc=$($r.Rc)"

  # --- real randomness ---------------------------------------------------------------
  $r = Invoke-Dw $dw @('-Count', '3', '-Entropy')
  $lines = @($r.OutText.Split("`n"))
  $good = ($lines.Count -eq 4) -and ($lines[3] -eq '')
  for ($i = 0; $i -lt 3 -and $good; $i++) { if ($lines[$i] -cnotmatch '^1!A[a-z-]+$') { $good = $false } }
  Ok 'stdout has exactly 3 passphrase lines (LF)' ($r.Rc -eq 0 -and $good) "rc=$($r.Rc) out=$($r.OutText)"
  Ok '-Entropy report on stderr (90.47 bits)' (($r.Err -match '(?m)^bits: +90\.47\r?$') -and ($r.Err -match 'prefix adds no entropy'))
  $r = Invoke-Dw $dw @('-Separator', ' ', '-NoPrefix')
  Ok 'default word count is 7, stderr empty' ($r.Rc -eq 0 -and (Count-Words $r.OutText) -eq 7 -and $r.Err.Length -eq 0) "rc=$($r.Rc)"
  $r = Invoke-Dw $dw @('-Words', '10', '-Separator', ' ')
  Ok '-Words 10 -> 10 words' ($r.Rc -eq 0 -and (Count-Words $r.OutText) -eq 10 -and $r.OutText.StartsWith('1!A')) "rc=$($r.Rc)"
  $r = Invoke-Dw $dw @('-SelfTest')
  Ok '-SelfTest passes' ($r.Rc -eq 0 -and $r.Out.Length -eq 0 -and $r.Err -match '(?m)^self-test: PASS\r?$') "rc=$($r.Rc)"
  foreach ($l in $r.Err.TrimEnd().Split("`n")) { Write-Host ('      | ' + $l.TrimEnd("`r")) }
}
finally {
  Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host "$($script:pass) passed, $($script:fail) failed"
if ($script:fail -eq 0) { exit 0 } else { exit 1 }
