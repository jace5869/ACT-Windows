<#
    test-paste.ps1 -- standalone paste-capture harness for ACT-Windows.

    Purpose: verify that a MULTI-LINE clipboard paste is captured as ONE block in
    YOUR actual terminal, without running full ACT or shipping anything. The unit
    tests in act.ps1 can only prove the assembly logic (they feed a mocked key
    queue); only a human pasting into a real terminal proves the paste itself.

    This file carries a COPY of Read-ReplInput identical to the one in act.ps1 so it
    can run on its own. If you change the reader in act.ps1, update this copy too.

    Run it:
        powershell -ExecutionPolicy Bypass -File .\tools\test-paste.ps1     # Windows PowerShell 5.1
        pwsh -File .\tools\test-paste.ps1                                    # PowerShell 7

    Then paste a 3-line block at the prompt. PASS = it reports "captured 3 line(s)".
    Type :quit to leave.
#>

function Read-ReplInput {
    param(
        [scriptblock] $KeyReader,
        [scriptblock] $KeyAvailable,
        [scriptblock] $Echo,
        [scriptblock] $Delay,
        [scriptblock] $FallbackReadLine,
        [object]      $RawSupported,
        [int]         $QuietMs = 250
    )
    if ($null -eq $KeyReader)        { $KeyReader        = { [Console]::ReadKey($true) } }
    if ($null -eq $KeyAvailable)     { $KeyAvailable     = { [Console]::KeyAvailable } }
    if ($null -eq $Echo)             { $Echo             = { param($s) [Console]::Write($s) } }
    if ($null -eq $Delay)            { $Delay            = { param($ms) Start-Sleep -Milliseconds $ms } }
    if ($null -eq $FallbackReadLine) { $FallbackReadLine = { Read-Host } }

    $rawOk = $RawSupported
    if ($null -eq $rawOk) {
        $rawOk = $true
        try { $null = & $KeyAvailable } catch { $rawOk = $false }
    }
    if (-not $rawOk) {
        $line = & $FallbackReadLine
        if ($null -eq $line) { return $null }
        return ('' + $line)
    }

    $sb      = New-Object System.Text.StringBuilder
    $inPaste = $false

    while ($true) {
        $key = & $KeyReader
        if ($null -eq $key) { break }
        $kk = $key.Key
        $ch = $key.KeyChar

        if ($kk -eq [ConsoleKey]::Enter) {
            $whole   = $sb.ToString()
            $nl      = $whole.LastIndexOf("`n")
            $curLine = if ($nl -ge 0) { $whole.Substring($nl + 1) } else { $whole }

            if ($nl -lt 0 -and $curLine.TrimStart().StartsWith(':')) {
                & $Echo "`n"; break
            }
            if ($curLine -match '\s\\\s*$') {
                $sb.Length = $sb.Length - $curLine.Length
                [void]$sb.Append(($curLine -replace '\s\\\s*$', ''))
                [void]$sb.Append("`n"); & $Echo "`n"; continue
            }
            if ([bool](& $KeyAvailable)) {
                $inPaste = $true
                [void]$sb.Append("`n"); & $Echo "`n"; continue
            }
            if ($inPaste -and $QuietMs -gt 0) {
                $seen = $false
                $deadline = [DateTime]::UtcNow.AddMilliseconds($QuietMs)
                while ([DateTime]::UtcNow -lt $deadline) {
                    if ([bool](& $KeyAvailable)) { $seen = $true; break }
                    & $Delay 10
                }
                if ($seen) { [void]$sb.Append("`n"); & $Echo "`n"; continue }
            }
            & $Echo "`n"; break
        }
        elseif ($kk -eq [ConsoleKey]::Backspace) {
            if ($sb.Length -gt 0 -and $sb[$sb.Length - 1] -ne [char]10) {
                $sb.Length = $sb.Length - 1
                & $Echo "`b `b"
            }
        }
        elseif ($ch -eq [char]13 -or $ch -eq [char]10) {
        }
        elseif ($ch -ne [char]0) {
            [void]$sb.Append($ch)
            & $Echo ([string]$ch)
        }

        if ([bool](& $KeyAvailable)) { $inPaste = $true }
    }

    $text = $sb.ToString()
    $esc  = [string][char]27
    return ($text.Replace($esc + '[200~', '').Replace($esc + '[201~', ''))
}

# --- driver -----------------------------------------------------------------
$host_name = try { $Host.Name } catch { 'unknown' }
Write-Host ''
Write-Host 'ACT-Windows paste harness' -ForegroundColor Cyan
Write-Host ("Host: {0}   PSVersion: {1}" -f $host_name, $PSVersionTable.PSVersion) -ForegroundColor DarkGray
Write-Host 'Paste a multi-line block, or type a line and press Enter. :quit to leave.' -ForegroundColor DarkGray
Write-Host ''

while ($true) {
    Write-Host 'paste> ' -NoNewline -ForegroundColor Green
    $captured = Read-ReplInput
    if ($null -eq $captured) { break }
    if ($captured.Trim() -eq ':quit') { break }
    if ([string]::IsNullOrEmpty($captured.Trim())) { continue }

    $lines = $captured -split "`n"
    Write-Host ("  -> captured {0} line(s), {1} chars" -f $lines.Count, $captured.Length) -ForegroundColor Yellow
    for ($i = 0; $i -lt $lines.Count; $i++) {
        Write-Host ("     [{0}] {1}" -f ($i + 1), $lines[$i]) -ForegroundColor DarkYellow
    }
    if ($lines.Count -gt 1) {
        Write-Host '  PASS: multi-line paste captured as one block.' -ForegroundColor Green
    } else {
        Write-Host '  (single line -- paste a multi-line block to test the fix)' -ForegroundColor DarkGray
    }
    Write-Host ''
}
Write-Host 'done.' -ForegroundColor DarkGray
