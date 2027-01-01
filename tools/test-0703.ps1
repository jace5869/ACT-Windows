<#
    test-0703.ps1 - unit tests for ACT - Agentic Command Tool 0.7.3 (act.ps1).
    Covers terminal Markdown answer formatting matching ACT Linux 0.7.3:
    gates (ACT_FORMAT, workers, redirected output, NO_COLOR, mono),
    headings/bold/code/italic/links/hr/bullets/numbered lists/fences,
    tables at widths 80/120/200, block fallback, severity and percent rules,
    Windows paths and globs, sample.md vs new80.ans/new120.ans (when present),
    control-character sanitization, error fallback, 200 KB performance,
    ConstrainedLanguage mode, non-ASCII check, and PS 5.1 parse check.
    Runs offline on Windows PowerShell 5.1 and PowerShell 7.
#>

param([switch] $TmpfsReadings)
$ErrorActionPreference = 'Stop'
if ($TmpfsReadings) {
    # Run only in the private mount namespace created by the test below.
    $dir = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($dir)
    try {
        & mount -t tmpfs -o size=128k tmpfs $dir
        if ($LASTEXITCODE) { exit 77 }
        try {
            $file = Join-Path $dir 'fixture'
            $drive = [IO.DriveInfo]::new($dir)
            if ($drive.TotalSize -ne 128KB) { throw 'Unexpected tmpfs size' }
            [IO.File]::WriteAllBytes($file, [byte[]]::new(128KB))
            $full = $drive.AvailableFreeSpace
            [IO.File]::WriteAllBytes($file, [byte[]]::new(0))
            $free = $drive.AvailableFreeSpace
            if ($full -ne 0 -or $free -le 0) { throw 'Expected a full tmpfs followed by free space' }
            "$full $free"
        } finally { & umount $dir }
    } finally { [IO.Directory]::Delete($dir) }
    exit 0
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$actPath = Join-Path $repoRoot 'act.ps1'

$savedSourceOnly = $env:ACT_SOURCE_ONLY
$savedAuditEnv   = $env:ACT_AUDIT_LOG
$savedActFormat  = $env:ACT_FORMAT
$savedNoColor    = $env:NO_COLOR
$savedColumns    = $env:COLUMNS

$env:ACT_SOURCE_ONLY = '1'
. $actPath

$script:T0703Pass = 0
$script:T0703Fail = 0

function Assert-True {
    param($Cond, [string] $Name)
    if ($Cond) { $script:T0703Pass++ }
    else {
        $script:T0703Fail++
        Write-Host ("  FAIL: " + $Name) -ForegroundColor Red
    }
}

function Assert-Equal {
    param($Expected, $Actual, [string] $Name)
    if ($Expected -ceq $Actual) { $script:T0703Pass++ }
    else {
        $script:T0703Fail++
        Write-Host ("  FAIL: " + $Name + " (expected='" + $Expected + "', actual='" + $Actual + "')") -ForegroundColor Red
    }
}

function Strip-Ansi {
    param([string] $Text)
    return [regex]::Replace($Text, '\x1b\[[0-9;]*m', '')
}

try {
    $env:ACT_AUDIT_LOG = 'off'
    Remove-Item Env:NO_COLOR -ErrorAction SilentlyContinue
    Remove-Item Env:ACT_FORMAT -ErrorAction SilentlyContinue
    Remove-Item Env:COLUMNS -ErrorAction SilentlyContinue

    $script:ThemeName = 'default'
    Initialize-Theme
    $script:UseAnsi = $true
    $script:UseColor = $true
    $script:UseGlyphs = $true
    $script:FormatAnswers = $true
    $script:Worker = $null

    $esc = [char]27
    $bt = [string][char]96
    $bullet = [string][char]0x2022
    $ruleCh = [string][char]0x2500

    # 1. Version & rules
    Assert-Equal '0.7.4' $script:ActVersion 'version is 0.7.4'
    $banner0 = @(Get-BannerLines 80)
    Assert-True ($banner0[0].Text -match '0\.7\.4') 'banner shows version 0.7.4'
    Assert-True ($script:AnswerRules.ContainsKey('Severity')) 'AnswerRules has Severity'
    Assert-True ($script:AnswerRules.ContainsKey('PercentThresholds')) 'AnswerRules has PercentThresholds'

    # 2. Gates: ACT_FORMAT, worker, redirected output
    $gateSample = "### Title`n**CRITICAL** ${bt}ls -la${bt}`n| a | b |`n|---|---|`n| 1 | ok |"
    foreach ($off in @('0', 'false', 'no', 'off')) {
        $env:ACT_FORMAT = $off
        Assert-Equal $gateSample (Format-Answer -Text $gateSample -Width 80) ("ACT_FORMAT=$off leaves text raw")
    }
    $env:ACT_FORMAT = '1'
    $script:Worker = @{ Label = 'w1' }
    Assert-Equal $gateSample (Format-Answer -Text $gateSample -Width 80) 'worker leaves text raw'
    $script:Worker = $null
    if ([Console]::IsOutputRedirected) {
        Assert-Equal $gateSample (Format-Answer -Text $gateSample -Width 80) 'redirected output leaves text raw'
    }
    Assert-True ((Format-Answer -Text $gateSample -Width 80 -Force) -cne $gateSample) 'Force formats sample'

    # 3. NO_COLOR and mono theme: identical layout, zero escapes, backticks kept
    $ncSample = "### Status`nCheck ${bt}nginx${bt} and **CRITICAL** alert.`n- item one`n---`n| svc | state | Use% |`n| --- | --- | ---: |`n| web | ok | 97% |"
    $colored = Format-Answer -Text $ncSample -Width 80 -Force
    $env:NO_COLOR = '1'
    $noColor = Format-Answer -Text $ncSample -Width 80 -Force
    Remove-Item Env:NO_COLOR -ErrorAction SilentlyContinue
    $script:ThemeName = 'mono'
    Initialize-Theme
    $mono = Format-Answer -Text $ncSample -Width 80 -Force
    $script:ThemeName = 'default'
    Initialize-Theme
    $script:UseAnsi = $true
    $script:UseColor = $true
    $script:UseGlyphs = $true

    Assert-True ($colored.Contains("$esc[")) 'colored output has ANSI escapes'
    Assert-True (-not $noColor.Contains([string]$esc)) 'NO_COLOR has zero escapes'
    Assert-True (-not $mono.Contains([string]$esc)) 'mono has zero escapes'
    Assert-Equal $noColor $mono 'NO_COLOR and mono produce identical layout'
    Assert-True ($noColor.Contains("${bt}nginx${bt}")) 'NO_COLOR keeps backticks'
    Assert-True ($mono.Contains("${bt}nginx${bt}")) 'mono keeps backticks'
    Assert-True (-not (Strip-Ansi $colored).Contains("${bt}nginx${bt}")) 'colored strips backticks'
    Assert-Equal ((Strip-Ansi $colored).Replace('nginx', "${bt}nginx${bt}")) $noColor 'NO_COLOR matches colored layout'

    # 4. Headings, bold, code, italic, links, hr, non-heading '#'
    $mdElem = "### First`nIntro with **bold**, ${bt}echo hi${bt}, *(Note: read only)*, *note*, and [docs](https://example.invalid/guide).`n#### Second`n---`n#hashtag and #!/bin/bash stay raw.`n## Trailing ###"
    $elemOut = Format-Answer -Text $mdElem -Width 120 -Force
    $elemPlain = Strip-Ansi $elemOut
    $elemLines = $elemPlain -split "`n"
    Assert-Equal 'First' $elemLines[0] 'first heading has no leading blank line'
    Assert-True ($elemOut.Contains("$esc[1;36mFirst$esc[0m")) 'heading is bold+cyan'
    $secIdx = [Array]::IndexOf($elemLines, 'Second')
    Assert-True ($secIdx -gt 0 -and $elemLines[$secIdx - 1] -eq '') 'subsequent heading has blank line before it'
    Assert-True ($elemOut.Contains("$esc[1mbold$esc[0m")) 'bold styled'
    Assert-True ($elemOut.Contains("$esc[36mecho hi$esc[0m")) 'code styled cyan'
    Assert-True (-not $elemPlain.Contains("${bt}echo hi${bt}")) 'colored strips code backticks'
    Assert-True ($elemPlain.Contains('(Note: read only)')) 'italic parenthetical note stripped'
    Assert-True ($elemPlain.Contains('*note*,')) 'inline single-word star kept literal'
    Assert-True ($elemPlain.Contains('docs (https://example.invalid/guide)')) 'link expanded'
    Assert-True ($elemOut.Contains("$esc[90m" + ($ruleCh * 120) + "$esc[0m")) 'hr rendered thin grey line'
    Assert-True ($elemPlain.Contains('#hashtag and #!/bin/bash stay raw.')) 'non-heading hashes preserved'
    Assert-True ($elemPlain.Contains('Trailing') -and -not $elemPlain.Contains('###')) 'closing heading hashes stripped'

    # 5. Bullets, nested, numbered hang, ACT_GLYPHS=0 ASCII fallback
    $listMd = "- alpha beta gamma delta epsilon zeta eta theta iota`n  - nested one two three four five six seven eight`n10. first numbered item wrapping neatly across columns"
    $uLines = (Strip-Ansi (Format-Answer -Text $listMd -Width 32 -Force)) -split "`n"
    Assert-True ($uLines[0].StartsWith("$bullet alpha")) 'UTF-8 bullet marker'
    Assert-True ($uLines[1].StartsWith('  ')) 'bullet wrapped hang indent'
    $nestedIdx = -1
    for ($i = 0; $i -lt $uLines.Count; $i++) { if ($uLines[$i].Contains("$bullet nested")) { $nestedIdx = $i; break } }
    Assert-True ($nestedIdx -ge 0 -and $uLines[$nestedIdx].StartsWith("  $bullet nested")) 'nested bullet indented'
    Assert-True ($nestedIdx -ge 0 -and $uLines[$nestedIdx + 1].StartsWith('    ')) 'nested bullet hang indent'
    $numIdx = -1
    for ($i = 0; $i -lt $uLines.Count; $i++) { if ($uLines[$i].StartsWith('10. first')) { $numIdx = $i; break } }
    Assert-True ($numIdx -ge 0 -and $uLines[$numIdx + 1].StartsWith('    ')) 'numbered hang indent'
    foreach ($ul in $uLines) { Assert-True ((Get-AnswerDisplayWidth $ul) -le 32) "list line fits width 32: $ul" }

    $script:UseGlyphs = $false
    $aLines = (Strip-Ansi (Format-Answer -Text $listMd -Width 32 -Force)) -split "`n"
    Assert-True ($aLines[0].StartsWith('- alpha')) 'ASCII bullet fallback when UseGlyphs=false'
    Assert-Equal ('-' * 20) (Strip-Ansi (Format-Answer -Text '---' -Width 20 -Force)) 'ASCII hr fallback'
    $script:UseGlyphs = $true

    # 6. Fenced code block: indented 4, unwrapped, unchanged, uncolored
    $longCode = "CRITICAL **bold** ${bt}x${bt} # comment | pipe * glob __init__ " + ('z' * 100)
    $fenceMd = "Before`n${bt}${bt}${bt}python`n$longCode`n${bt}${bt}${bt}`nAfter"
    $fenceLines = (Format-Answer -Text $fenceMd -Width 80 -Force) -split "`n"
    Assert-Equal 'Before' $fenceLines[0] 'fence before'
    Assert-Equal ('    ' + $longCode) $fenceLines[1] 'fence indented 4 and unchanged/unwrapped'
    Assert-True (-not $fenceLines[1].Contains([string]$esc)) 'fence uncolored'
    Assert-Equal 'After' $fenceLines[2] 'fence after'

    $fence4 = "${bt}${bt}${bt}${bt}md`n${bt}${bt}${bt}`ninside`n${bt}${bt}${bt}`n${bt}${bt}${bt}${bt}"
    Assert-Equal ("    ${bt}${bt}${bt}`n    inside`n    ${bt}${bt}${bt}") (Format-Answer -Text $fence4 -Width 80 -Force) '4-backtick fence holds 3-backtick fence'

    # 7. Tables at widths 80, 120, 200: Unicode alignment, right align, severity & percent colours, no trailing spaces
    $sampleTable = "| Name | Size |`n| --- | ---: |`n| Demo | 1 |"
    $tables = @($sampleTable, $sampleTable, $sampleTable.Replace('Demo','demo'),
                $sampleTable.Replace('1','20'), $sampleTable.Replace('---:',':---'))
    $separate = @($tables | ForEach-Object { Format-Answer -Text $_ -Width 80 -Force })
    $together = Format-Answer -Text ($tables -join "`n`n") -Width 80 -Force
    Assert-True ($together -ceq ($separate -join "`n`n")) 'repeated tables preserve case, values and alignment'
    $sampleProse = 'The **Demo** directory uses 20 MB on disk.'
    $prose = @($sampleProse, $sampleProse, "  $sampleProse", $sampleProse.ToLowerInvariant())
    $separate = @($prose | ForEach-Object { Format-Answer -Text $_ -Width 21 -Force })
    $together = Format-Answer -Text ($prose -join "`n") -Width 21 -Force
    Assert-True ($together -ceq ($separate -join "`n")) 'repeated prose preserves case, wrapping and indentation'
    $cafe = 'caf' + [char]0x00E9
    $jp = [string][char]0x65E5 + [char]0x672C
    $tblMd = "| Service | Status | Use% | Free% | Avail% | Size |`n| --- | --- | ---: | ---: | ---: | ---: |`n| nginx | running | 96% | 99% | 98% | 10MB |`n| $cafe | degraded | 85% | 15% | 15% | 5MB |`n| $jp | failed | 84% | 16% | 16% | 1MB |`n| cache | ok | 12% | 88% | 88% | 2MB |"
    foreach ($w in 80, 120, 200) {
        $tout = Format-Answer -Text $tblMd -Width $w -Force
        $tlines = $tout -split "`n"
        $tplain = @($tlines | ForEach-Object { Strip-Ansi $_ })
        Assert-True ($tlines[0].Contains("$esc[1mService$esc[0m")) "tbl w=$w bold header"
        Assert-True ($tplain[1] -match ('^' + [regex]::Escape($ruleCh) + '+$')) "tbl w=$w header rule"
        $hdrW = Get-AnswerDisplayWidth $tplain[0]
        Assert-True ($hdrW -le $w) "tbl w=$w fits width"
        foreach ($pl in $tplain) {
            Assert-Equal $hdrW (Get-AnswerDisplayWidth $pl) "tbl w=$w equal row display width"
            Assert-Equal $pl.TrimEnd() $pl "tbl w=$w no trailing spaces"
        }
        $useEnd = $tplain[0].IndexOf('Use%') + 4
        Assert-Equal '96%' $tplain[2].Substring($useEnd - 3, 3) "tbl w=$w right-aligned Use%"
        Assert-True ($tlines[2].Contains("$esc[32mrunning$esc[0m")) "tbl w=$w running green"
        Assert-True ($tlines[3].Contains("$esc[33mdegraded$esc[0m")) "tbl w=$w degraded yellow"
        Assert-True ($tlines[4].Contains("$esc[31mfailed$esc[0m")) "tbl w=$w failed red"
        Assert-True ($tlines[5].Contains("$esc[32mok$esc[0m")) "tbl w=$w ok green"
        Assert-True ($tlines[2].Contains("$esc[31m96%$esc[0m")) "tbl w=$w 96% red"
        Assert-True ($tlines[3].Contains("$esc[33m85%$esc[0m")) "tbl w=$w 85% yellow"
        Assert-True (-not $tlines[4].Contains("$esc[31m84%")) "tbl w=$w 84% not red"
        Assert-True (-not $tlines[4].Contains("$esc[33m84%")) "tbl w=$w 84% not yellow"
        Assert-True (-not $tlines[2].Contains("$esc[31m99%")) "tbl w=$w Free% 99% not colored"
        Assert-True (-not $tlines[2].Contains("$esc[31m98%")) "tbl w=$w Avail% 98% not colored"
        Assert-True (-not $tlines[5].Contains("$esc[33m88%")) "tbl w=$w Free% 88% not colored"
    }

    # 8. Table wrap with divider between wrapped rows across 80/120/200
    $wrapTbl = "| Host | State | Log Path | Note |`n| --- | --- | --- | --- |`n| web-01 | healthy | /var/log/httpd/ssl_access_2026_12_28.log | normal traffic across all active frontend workers today |`n| db-01 | warning | /var/lib/postgresql/data/pg_log/server_error_main.log | slow queries detected during nightly backup window |"
    foreach ($w in 80, 120, 200) {
        $wp = @((Strip-Ansi (Format-Answer -Text $wrapTbl -Width $w -Force)) -split "`n")
        foreach ($pl in $wp) {
            Assert-True ((Get-AnswerDisplayWidth $pl) -le $w) "wrap tbl w=$w line fits"
            Assert-Equal $pl.TrimEnd() $pl "wrap tbl w=$w no trailing spaces"
        }
        $ruleCount = @($wp | Where-Object { $_ -match ('^' + [regex]::Escape($ruleCh) + '+$') }).Count
        if ($w -le 120) {
            Assert-Equal 2 $ruleCount "wrap tbl w=$w has thin line between wrapped rows"
        } else {
            Assert-Equal 1 $ruleCount "wrap tbl w=$w single-line rows have header rule only"
        }
    }

    # 9. Table block fallback when too narrow
    $blkTbl = "| Service | Status | Endpoint | Owner | Region |`n| --- | --- | --- | --- | --- |`n| api-gateway | running | https://internal.example.invalid/v1/healthcheck | platformteam | us-east-1 |`n| auth-service | critical | https://auth.example.invalid/oauth/token | identityteam | us-west-2 |"
    $blkOut = Format-Answer -Text $blkTbl -Width 50 -Force
    $blkPlain = Strip-Ansi $blkOut
    Assert-True ($blkPlain.Contains('Service: api-gateway')) 'block fallback row 1'
    Assert-True ($blkPlain.Contains('Service: auth-service')) 'block fallback row 2'
    Assert-True ($blkOut.Contains("$esc[1mapi-gateway$esc[0m")) 'block fallback bold first col'
    Assert-True ($blkOut.Contains("$esc[32mrunning$esc[0m")) 'block fallback running green'
    Assert-True ($blkOut.Contains("$esc[31mcritical$esc[0m")) 'block fallback critical red'
    $compact = [regex]::Replace($blkPlain, '\s+', '')
    Assert-True ($compact.Contains('https://internal.example.invalid/v1/healthcheck')) 'block fallback never cuts url 1'
    Assert-True ($compact.Contains('https://auth.example.invalid/oauth/token')) 'block fallback never cuts url 2'

    # 10. Table pipe inside code and escaped pipe
    $pipeTbl = "| Command | Result |`n| --- | --- |`n| ${bt}ps aux \| grep nginx${bt} | ok |`n| ${bt}a | b${bt} | passed |"
    $pipeLines = (Format-Answer -Text $pipeTbl -Width 80 -Force) -split "`n"
    Assert-Equal 4 $pipeLines.Count 'table pipe inside code keeps 4 lines'
    Assert-True ($pipeLines[3].Contains('a | b')) 'table keeps pipe inside backticks'

    # 11. Severity rules: only at start of cell or bold, never negated/yes/no/prose
    $sevMd = "Plain prose critical urgent failed error down warning degraded ok passed healthy running yes no.`nBold **critical** **urgent** **failed** **error** **down** **warning** **degraded** **ok** **passed** **healthy** **running** **yes** **no**.`nCode **${bt}critical${bt}**, and ${bt}error_log${bt}."
    $sevLines = (Format-Answer -Text $sevMd -Width 200 -Force) -split "`n"
    Assert-True (-not $sevLines[0].Contains([string]$esc)) 'plain prose has zero severity color'
    foreach ($sw in @('critical', 'urgent', 'failed', 'error', 'down')) {
        Assert-True ($sevLines[1].Contains("$esc[1;31m$sw$esc[0m")) "bold $sw is red"
    }
    foreach ($sw in @('warning', 'degraded')) {
        Assert-True ($sevLines[1].Contains("$esc[1;33m$sw$esc[0m")) "bold $sw is yellow"
    }
    foreach ($sw in @('ok', 'passed', 'healthy', 'running')) {
        Assert-True ($sevLines[1].Contains("$esc[1;32m$sw$esc[0m")) "bold $sw is green"
    }
    Assert-True ($sevLines[1].Contains("$esc[1myes$esc[0m")) 'bold yes has no color'
    Assert-True ($sevLines[1].Contains("$esc[1mno$esc[0m")) 'bold no has no color'
    Assert-True (-not $sevLines[2].Contains("$esc[1;31mcritical$esc[0m")) 'code in bold not red'
    Assert-True ($sevLines[2].Contains("$esc[36mcritical$esc[0m")) 'code in bold stays cyan'

    $negMd = "| Check | Result |`n|---|---|`n| a | not running |`n| b | 0 failed |`n| c | No error |`n| d | slow down |`n| e | ${bt}sshd${bt} failed |`n| f | failed: timeout |`n| g | OK - 3 of 3 |`n**not running** **no errors, ok**"
    $negOut = Format-Answer -Text $negMd -Width 120 -Force
    foreach ($keep in @('not running', '0 failed', 'No error', 'slow down')) {
        Assert-True ($negOut.Contains($keep)) "negated stays plain: $keep"
    }
    Assert-True ($negOut.Contains("$esc[31mfailed$esc[0m: timeout")) 'failed: timeout red'
    Assert-True ($negOut.Contains("$esc[32mOK$esc[0m - 3 of 3")) 'OK - 3 of 3 green'
    Assert-Equal 1 ([regex]::Matches($negOut, [regex]::Escape("$esc[31m")).Count) 'exactly one red severity'
    Assert-Equal 1 ([regex]::Matches($negOut, [regex]::Escape("$esc[32m")).Count) 'exactly one green severity'
    Assert-Equal 0 ([regex]::Matches($negOut, [regex]::Escape("$esc[1;3")).Count) 'zero bold severity in negated bold'

    # 12. Windows paths, globs, __init__, unclosed **, unclosed fence
    $winPairs = @(
        @{ In = '**C:\Temp is full.**'; Want = 'C:\Temp is full.' },
        @{ In = '**/var/log is full.** Now'; Want = '**/var/log is full.** Now' },
        @{ In = 'In **/etc/sssd/**'; Want = 'In **/etc/sssd/**' },
        @{ In = '**/*.log and logs/**/a'; Want = '**/*.log and logs/**/a' },
        @{ In = '**/a.log or **/b.log'; Want = '**/a.log or **/b.log' },
        @{ In = 'Path C:\Users\*\AppData stays literal.'; Want = 'Path C:\Users\*\AppData stays literal.' },
        @{ In = 'Module __init__ uses snake_case and another_var_name.'; Want = 'Module __init__ uses snake_case and another_var_name.' },
        @{ In = 'Check *.log, foo*.txt and /var/log/* carefully.'; Want = 'Check *.log, foo*.txt and /var/log/* carefully.' },
        @{ In = 'Compute 2 * 3 * 4 and 2 ** 3 ** 4.'; Want = 'Compute 2 * 3 * 4 and 2 ** 3 ** 4.' },
        @{ In = 'Run ps aux | grep nginx on the host.'; Want = 'Run ps aux | grep nginx on the host.' },
        @{ In = 'Unclosed **bold stays literal.'; Want = 'Unclosed **bold stays literal.' },
        @{ In = "Unclosed ${bt}code stays literal."; Want = "Unclosed ${bt}code stays literal." },
        @{ In = "Before`n${bt}${bt}${bt}bash`necho hi`nstill unclosed"; Want = "Before`n${bt}${bt}${bt}bash`necho hi`nstill unclosed" }
    )
    foreach ($wp in $winPairs) {
        $got = Strip-Ansi (Format-Answer -Text $wp.In -Width 120 -Force)
        Assert-Equal $wp.Want $got ("preserve: " + $wp.In.Replace("`n", '\n'))
    }
    Assert-True ((Format-Answer -Text '**C:\Temp is full.**' -Width 80 -Force).Contains("$esc[1mC:\Temp is full.$esc[0m")) 'Windows path bold is bold'

    # Gate fixes. Only pass literal command examples to the renderer.
    foreach ($pair in @(
        @{ In = '**Use `2**8` bytes**'; Want = 'Use 2**8 bytes' },
        @{ In = '**Use ``a** b`` here**'; Want = 'Use a** b here' },
        @{ In = '__Use `x__ y` here__'; Want = 'Use x__ y here' },
        @{ In = '__init__.py and __bold__'; Want = '__init__.py and bold' },
        @{ In = '(__bold__) -**bold**: _(note)_ *(note)*'; Want = '(bold) -bold: (note) (note)' }
    )) {
        Assert-Equal $pair.Want (Strip-Ansi (Format-Answer $pair.In -Width 80 -Force)) ('emphasis ' + $pair.In)
    }
    foreach ($raw in @('C:\Logs\**\a and C:\Temp\**\b', '2**3 + 2**4', '**/a.log and /var/log/**',
                       'C:\*(foo)*\bar', 'C:\_(foo)_\bar', 'a__b__c', 'a_b_c', '**.log**', '**x/**', 'x**a**', '**a**b')) {
        Assert-Equal $raw (Format-Answer $raw -Width 80 -Force) ('literal ' + $raw)
    }
    foreach ($raw in @('    * * * * * /bin/job', "`t* * * * * /bin/job", '* * * * * /bin/job',
                       '  * */2 1,3 JAN MON-FRI /bin/job', '    * **raw**', "`t1. **raw**")) {
        $md = "Before`n`n" + $raw
        Assert-Equal $md (Format-Answer $md -Width 80 -Force) ('cron or code ' + $raw)
    }
    $nested = Format-Answer "- parent`n    * child`n    * * * * * /bin/job" -Width 80 -Force
    Assert-Equal "$bullet parent`n    $bullet child`n    * * * * * /bin/job" $nested 'nested item and cron'
    $inlineFence = '``` `x` ``` ok' + "`n### H"
    Assert-Equal ('`x` ok' + "`n`nH") (Strip-Ansi (Format-Answer $inlineFence -Width 80 -Force)) 'backtick in fence info'
    $longPath = '/long/' + ('a' * 80) + '.log'
    foreach ($punct in '.', ',') {
        $got = Strip-Ansi (Format-Answer ($bt + $longPath + $bt + $punct) -Width 80 -Force)
        Assert-Equal ($longPath + $punct) $got 'long code keeps punctuation'
    }
    $word = @(ConvertTo-AnswerInlineSpans '`abcdefghij`,' $true)
    $chunks = Split-AnswerWordAtBreaks $word $script:AnswerRules.BreakChars
    Assert-Equal 1 $chunks.Count 'one chunk with two spans'
    Assert-Equal 11 (Get-AnswerMinWordWidth $word) 'punctuation contributes to minimum width'
    $longValue = 'x' * 90
    $block = Format-Answer "| H |`n|---|`n| $longValue |" -Width 80 -Force
    Assert-Equal ('H: ' + $longValue) (Strip-Ansi $block) 'one-line block keeps label and value'
    Assert-Equal '1. ' (Format-Answer '1. ' -Width 80 -Force) 'empty numbered item'
    $header = 'H' * 90
    Assert-Equal $header (Format-Answer "| $header |`n|---|" -Width 80 -Force) 'wide header-only table'

    $commands = @(
        '*.log',
        'find -name ''*.log'' -o -name ''*.gz''',
        'find / -name *log* -o -name *old*',
        'logs/**/a and b/**/c',
        '**/a.log and /var/log/**',
        '/var/log/* /var/tmp/*.gz',
        'printf ''%s\n'' *.* 2>&1',
        '2>&1',
        'awk ''{print $1}''',
        'sed ''s/\*//''',
        '$env:X',
        'C:\a\*_*\b',
        'C:\Logs\**\a and C:\Temp\**\b',
        'C:\*(foo)*\bar',
        'C:\Users\*\AppData',
        'Get-Item -Path C:\Temp\*.log',
        'Get-ChildItem -Filter ''*_*.txt''',
        '\\server\share\**\*.bak',
        '__init__.py',
        'python3 -m pkg.__init__',
        '2**3 + 2**4',
        '2**8',
        'echo $((2**3 + 2**4))',
        'kernel ** versions',
        'kernel-6.12.** kernel-6.13.**',
        'rpm -q kernel-6.12.3-1.x86_64',
        'ls -ld /boot/vmlinuz-6.* /lib/modules/*/',
        'tar -tf backup-2026-12-28.tar.gz',
        'grep -E ''a.*b'' file_name',
        'du -sh /var/log/** /tmp/**'
    )
    foreach ($cmd in $commands) {
        Assert-Equal $cmd (Format-Answer $cmd -Width 80 -Force) ('plain ' + $cmd)
        Assert-Equal ($bullet + ' ' + $cmd) (Format-Answer ('- ' + $cmd) -Width 80 -Force) ('list ' + $cmd)
        $table = Strip-Ansi (Format-Answer "| Command |`n|---|`n| $cmd |" -Width 80 -Force)
        Assert-Equal $cmd ($table -split "`n", 3)[2] ('cell ' + $cmd)
    }

    # 13. Sample.md vs new80.ans and new120.ans (when reference folder exists)
    $refDir = [string]$env:ACT_TEST_REF_DIR
    if ($refDir -and (Test-Path (Join-Path $refDir 'sample.md'))) {
        $sampleText = [System.IO.File]::ReadAllText((Join-Path $refDir 'sample.md')).TrimEnd("`n")
        foreach ($w in 80, 120) {
            $gotPlain = Strip-Ansi (Format-Answer -Text $sampleText -Width $w -Force)
            $expRaw = [System.IO.File]::ReadAllText((Join-Path $refDir "new$w.ans"))
            $expLines = (Strip-Ansi $expRaw).TrimEnd("`n") -split "`n"
            if ($expLines.Count -gt 2 -and $expLines[0] -eq '' -and $expLines[1].StartsWith([string][char]0x23FA + ' ')) {
                $expLines[1] = $expLines[1].Substring(2)
                $expLines = $expLines[1..($expLines.Length - 1)]
            }
            $expPlain = $expLines -join "`n"
            # The original sample predates the rule preserving ** adjacent to '/'.
            $expPlain = $expPlain.Replace('/var/log is full. It holds', '**/var/log is full.** It holds')
            Assert-Equal $expPlain $gotPlain "sample.md matches new$w.ans (plain)"
        }
    }

    # 14. Control-character sanitization & non-ANSI Write-Host -ForegroundColor path
    $evil = "Hello $esc[31;5mRED$esc[0m $esc]0;pwned title$([char]7) $esc[2Jclear safe"
    $safeCleaned = ConvertTo-SafeTerminalText $evil
    Assert-True (-not $safeCleaned.Contains('pwned title')) 'sanitize removes OSC title'
    Assert-True (-not $safeCleaned.Contains("$esc[31;5m")) 'sanitize removes CSI color'
    Assert-True (-not $safeCleaned.Contains("$esc[2J")) 'sanitize removes CSI clear'
    Assert-True ($safeCleaned.Contains('safe')) 'sanitize keeps safe text'

    # Non-ANSI color path uses Write-Host -ForegroundColor with zero raw escape codes
    $script:UseAnsi = $false
    $script:UseColor = $true
    $recorded = @()
    function Write-Host {
        param([Parameter(Position = 0)] $Object = '', [switch] $NoNewline, $ForegroundColor)
        $script:RecordedWrites += @{ Text = ('' + $Object); FG = ('' + $ForegroundColor); NN = [bool]$NoNewline }
    }
    $script:RecordedWrites = @()
    Write-Answer '=' "### Head`n| s | st |`n|---|---|`n| a | failed |" 'success' -Width 80 -Force
    Remove-Item Function:\Write-Host -ErrorAction SilentlyContinue
    $rawEscCount = @($script:RecordedWrites | Where-Object { $_.Text.Contains([string]$esc) }).Count
    Assert-Equal 0 $rawEscCount 'non-ANSI Write-Answer emits zero raw escape codes'
    Assert-True (@($script:RecordedWrites | Where-Object { $_.FG -eq 'Cyan' -and $_.Text.Contains('Head') }).Count -ge 1) 'non-ANSI heading uses Cyan on dark bg'
    Assert-True (@($script:RecordedWrites | Where-Object { $_.FG -eq 'Red' -and $_.Text.Contains('failed') }).Count -ge 1) 'non-ANSI severity uses Red'
    $script:UseAnsi = $true

    # First line keeps clear of the marker; a table, list or code starts on a line of its own
    function Get-MarkedLines {
        param([string] $Text)
        $script:RecordedWrites = @()
        function Write-Host {
            param([Parameter(Position = 0)] $Object = '', [switch] $NoNewline, $ForegroundColor)
            $script:RecordedWrites += (('' + $Object) + $(if ($NoNewline) { '' } else { "`n" }))
        }
        Write-Answer '=' $Text 'success' -Width 80 -Force
        return @((Strip-Ansi ($script:RecordedWrites -join '')).Split([char]10))
    }
    $env:NO_COLOR = '1'
    $null = Get-MarkedLines '**Use `2**8` bytes**'
    Assert-Equal ('  = Use `2**8` bytes' + "`n") ($script:RecordedWrites -join '') 'NO_COLOR includes marker'
    Remove-Item Env:NO_COLOR -ErrorAction SilentlyContinue
    $marked = Get-MarkedLines ('word ' * 60)
    Assert-True (@($marked | Where-Object { $_.Length -gt 80 }).Count -eq 0) 'no line runs over the edge behind the marker'
    Assert-True ($marked[0].StartsWith('  = word')) 'prose starts behind the marker'
    foreach ($block in @("| a | b |`n|---|---:|`n| x | 1 |", "- one`n- two", "1. one`n2. two", (('```', 'code', '```') -join "`n"), '    code', '---')) {
        $marked = Get-MarkedLines $block
        Assert-Equal '  = ' $marked[0] ('own line for: ' + $block.Substring(0, 3))
    }
    foreach ($plain in @('Done.', "### Disks`ntext", 'a | b')) {
        Assert-True ((Get-MarkedLines $plain)[0].Length -gt 4) ('behind the marker: ' + $plain.Substring(0, 3))
    }

    # 15. Renderer exception fallback returns raw/sanitized text
    $origGetLines = (Get-Item Function:\Get-AnswerLines).ScriptBlock
    function Get-AnswerLines { param($Text, $Width, $UseColor, $IsUtf8) throw 'boom' }
    $fb = Format-Answer -Text '### Fallback' -Width 80 -Force
    $env:NO_COLOR = '1'
    $null = Get-MarkedLines '### Fallback'
    Assert-Equal ("  = ### Fallback`n") ($script:RecordedWrites -join '') 'NO_COLOR renderer fallback'
    Remove-Item Env:NO_COLOR -ErrorAction SilentlyContinue
    Set-Item Function:\Get-AnswerLines -Value $origGetLines
    Assert-Equal '### Fallback' $fb 'exception in renderer falls back to raw text'

    # 16. ISE / missing width returns 80
    $savedWidth = $env:COLUMNS
    Remove-Item Env:COLUMNS -ErrorAction SilentlyContinue
    Assert-Equal 120 (Get-AnswerWidth 120) 'explicit width wins'
    $psISE = $true
    Assert-Equal 'Heading' (Strip-Ansi (Format-Answer '### Heading')) 'ISE formats without Force'
    Assert-Equal 80 (Get-AnswerWidth 0) 'ISE defaults to 80 columns'
    Remove-Variable psISE -ErrorAction SilentlyContinue
    $env:COLUMNS = $savedWidth

    # 17. Performance: 200 KB normal and adversarial payloads under 3 s
    $perfBlock = "### Section`nStatus is **running** with ${bt}systemctl status nginx${bt} and [docs](https://example.invalid/doc).`n- bullet item with *.log and snake_case and /var/log/*`n| svc | st | Used% |`n| --- | --- | ---: |`n| nginx | ok | 45% |`n`n"
    $bigNormal = $perfBlock * ([int](205000 / $perfBlock.Length) + 1)
    $perfCases = @(
        @{ Name = '200KB normal';        Text = $bigNormal },
        @{ Name = '200KB unclosed bold'; Text = ('**a ' * 52000) },
        @{ Name = '200KB unclosed bt';   Text = (("${bt}a ") * 70000) },
        @{ Name = '200KB unclosed star'; Text = ('*a*b ' * 42000) },
        @{ Name = '200KB unclosed link'; Text = ('[a ' * 70000) },
        @{ Name = '100KB link paren';    Text = ('[a](' * 25000) },
        @{ Name = '200KB pipes';         Text = ("a | b | c`n" * 21000) }
    )
    foreach ($gate in @(
        @{ Pattern = '**a '; Tail = '**a' },
        @{ Pattern = '*('; Tail = ')*' },
        @{ Pattern = '[a]('; Tail = '' },
        @{ Pattern = '[a]('; Tail = ')' }
    )) {
        foreach ($count in 1, 2000) {
            $line = ($gate.Pattern * [int](200000 / $count / $gate.Pattern.Length)) + $gate.Tail
            $perfCases += @{ Name = "200KB $($gate.Pattern) $count lines"; Text = (@($line) * $count -join "`n") }
        }
    }
    foreach ($pc in $perfCases) {
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $res = Format-Answer -Text $pc.Text -Width 80 -Force
        $sw.Stop()
        Assert-True ($sw.Elapsed.TotalSeconds -lt 3.0) ($pc.Name + ' under 3s (' + [Math]::Round($sw.Elapsed.TotalSeconds, 3) + 's)')
        Assert-True ($res.Length -gt 0) ($pc.Name + ' non-empty output')
    }

    # 18. ConstrainedLanguage mode test in child pwsh process
    $pwshBin = (Get-Process -Id $PID).Path
    $clmCode = @"
`$env:ACT_SOURCE_ONLY = '1'
. '$actPath'
`$ExecutionContext.SessionState.LanguageMode = 'ConstrainedLanguage'
`$script:UseAnsi = `$false
`$script:UseColor = `$true
`$script:UseGlyphs = `$true
`$sample = "### Status`n**C:\Temp is full.**`n- item one`n| svc | st | Use% |`n|---|---|---:|`n| web | failed | 97% |"
`$out = Format-Answer -Text `$sample -Width 80 -Force
if (`$ExecutionContext.SessionState.LanguageMode -ne 'ConstrainedLanguage') { throw 'not CLM' }
if (-not `$out.Contains('Status') -or -not `$out.Contains('C:\Temp is full.') -or -not `$out.Contains('failed')) { throw 'bad output' }
Write-Output 'CLM_OK'
"@
    $clmOut = (& $pwshBin -NoProfile -Command $clmCode 2>&1) -join "`n"
    Assert-True ($clmOut.Contains('CLM_OK')) ('ConstrainedLanguage mode runs cleanly: ' + $clmOut)

    # 19. Pure ASCII check of 0.7.3 formatter block + LF line ends + PS 5.1 parse check
    $actText = [System.IO.File]::ReadAllText($actPath)
    $startIdx = $actText.IndexOf('# Terminal Markdown answer formatter (0.7.3)')
    $endIdx = $actText.IndexOf('function Format-ShortPath')
    Assert-True ($startIdx -gt 0 -and $endIdx -gt $startIdx) 'formatter block markers found'
    $blockText = $actText.Substring($startIdx, $endIdx - $startIdx)
    $badChars = 0
    for ($i = 0; $i -lt $blockText.Length; $i++) {
        if ([int]$blockText[$i] -gt 127) { $badChars++ }
    }
    Assert-Equal 0 $badChars '0.7.3 formatter block is pure ASCII'
    Assert-True (-not $actText.Contains("`r`n")) 'act.ps1 keeps LF line endings'
    Assert-True (-not [regex]::IsMatch($blockText, '\?\?|&&|\|\||::new\(|Add-Type|\bclass\s+\w')) '0.7.3 block has no PS7-only or CLM-forbidden constructs'

    $fullNonAscii = 0
    for ($i = 0; $i -lt $actText.Length; $i++) {
        if ([int]$actText[$i] -gt 127) { $fullNonAscii++ }
    }
    if ($fullNonAscii -gt 0) {
        Write-Host ("  NOTE: act.ps1 has $fullNonAscii pre-existing non-ASCII char(s) outside the 0.7.3 block (comments from 0.6.5)") -ForegroundColor Yellow
    }

    $parseTokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($actPath, [ref]$parseTokens, [ref]$parseErrors)
    Assert-Equal 0 $parseErrors.Count 'act.ps1 parses with zero syntax errors'
    # Offline task loops. All command proposals go to the scripted executor.
    $loopDir = Join-Path ([IO.Path]::GetTempPath()) ('act-loops-' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($loopDir)
    $savedConfig = $env:ACT_CONFIG
    $savedKey = $env:GENAI_KEY
    try {
        $env:ACT_CONFIG = Join-Path $loopDir 'config.json'
        $env:GENAI_KEY = 'fake-model-key'
        Initialize-ActConfig
        $script:Auto = $true
        $script:NonInteractive = $false
        $script:ReadOnly = $false
        $script:Race = $false
        $script:PreApproved = @()
        $approvalPlan = '{"action":"plan","requires_host":true,"goals":[{"id":"g","description":"Change app.conf"}],"steps":[{"id":"ask","description":"Ask the user to approve the app.conf change","goal_ids":["g"]},{"id":"change","description":"Change app.conf","goal_ids":["g"]}]}'
        $ask = '{"action":"ask","message":"Approve this change?"}'
        $change = '{"action":"run","command":"Set-Content app.conf new","step_id":"change"}'
        $verify = '{"action":"run","command":"Get-Content app.conf","expect_contains":"mode=new"}'
        $finish = '{"action":"finish","message":"Finished."}'
        $taskText = 'Change app.conf. Ask me before changing it.'
        $ok = @{StdOut='mode=new'; StdErr=''; ExitCode=0}
        foreach ($text in @('Ask me for permission','Get user input','Wait for my OK','Obtain operator confirmation','Ask for approval','Ask the user for approval for the change: delete the old logs and truncate app.log')) {
            Assert-True (Test-AskDescription $text) $text
        }
        foreach ($text in @('Ask the DNS server','Approve the package in the store','Ask for permission and edit app.conf','Ask for approval to delete the old logs and then delete them')) {
            Assert-True (-not (Test-AskDescription $text)) $text
        }
        foreach ($text in @('ask me before editing','ask for approval','ask for my permission','ask for confirmation','wait for my ok','wait for my go',"don't change anything without my ok")) {
            Assert-True (Test-ApprovalRequested $text) $text
        }
        foreach ($text in @('do not ask me before editing', 'change it without asking me')) {
            Assert-True (-not (Test-ApprovalRequested $text)) $text
        }
        $cases = @($ask, $change, '{"action":"batch"}', '{"action":"wait_job"}','{"action":"edit"}','{"action":"write"}')
        $answers = @('yes','y','ok','approved','okay','yes please')
        for ($i=0; $i -lt $cases.Count; $i++) {
            $script:ActTestReadHostAnswer = $answers[$i]
            $r = Invoke-ActTaskWithScriptedProvider $taskText @($approvalPlan,$cases[$i],$change,$verify,$finish) @($ok,$ok) -RealApproval 6>$null
            Assert-Equal 0 $r.ExitCode "approval $i finish"
            Assert-Equal 'user_answer' $r.Evidence[0].Kind "approval $i evidence"
            Assert-Equal 2 $r.ExecutorCalls.Count "approval $i no stray dispatch"
            Assert-Equal 1 $r.ReadHostPrompts.Count "approval $i prompt"
            Assert-True ($r.Prompts[2] -match 'Go on with step change') 'step nudge'
            Assert-True ($r.Prompts[0] -match 'Auto mode: on') 'auto announced'
        }
        $script:ActTestReadHostAnswer = ''
        foreach ($answer in @('n','no','stop','',$null,'later')) {
            $script:ActTestAnswerQueue = New-Object System.Collections.Queue
            $script:ActTestAnswerQueue.Enqueue($answer)
            $script:ActTestAnswerQueue.Enqueue('maybe')
            $r = Invoke-ActTaskWithScriptedProvider $taskText @($approvalPlan,$ask,$change,$finish) @() -RealApproval 6>$null
            Assert-Equal 0 $r.ExitCode 'finish after decline'
            Assert-Equal 0 $r.ExecutorCalls.Count 'decline blocks change'
            Assert-True ($r.Messages[-1].content -match 'Approval declined') 'decline note'
        }
        Assert-True (($r.Messages.content -join ' ') -match 'later' -and $r.ReadHostPrompts[1] -match 'yes or no') 'clarify once'
        $script:ActTestAnswerQueue = New-Object System.Collections.Queue
        $script:ActTestAnswerQueue.Enqueue('yes')
        $script:ActTestAnswerQueue.Enqueue('n')
        $danger = '{"action":"run","command":"Restart-Computer -Force","step_id":"change"}'
        $r = Invoke-ActTaskWithScriptedProvider $taskText @($approvalPlan,$ask,$danger) @() -RealApproval 6>$null
        Assert-Equal 2 $r.ReadHostPrompts.Count 'danger still prompts'
        Assert-Equal 0 $r.ExecutorCalls.Count 'danger refused'
        $script:NonInteractive = $true
        $r = Invoke-ActTaskWithScriptedProvider $taskText @($approvalPlan,$change) @() -RealApproval 6>$null
        Assert-Equal 4 $r.ExitCode 'noninteractive ask'
        Assert-Equal 1 $r.RepliesRemaining 'immediate stop'
        $script:NonInteractive = $false
        $script:ActTestReadHostAnswer = 'blue'
        $inputPlan = '{"action":"plan","requires_host":true,"steps":[{"id":"pick","kind":"ask","description":"Which name?"}]}'
        $r = Invoke-ActTaskWithScriptedProvider 'Pick a name' @($inputPlan,'{"action":"ask","message":"Which name?"}',$finish) @() 6>$null
        Assert-True ($r.ExitCode -eq 0 -and $r.Prompts[-1] -match 'blue') 'free input passes through'
        $script:ActTestReadHostAnswer = 'n'
        $changePlan = '{"action":"plan","requires_host":true,"steps":[{"id":"change","description":"Change app.conf"}]}'
        $r = Invoke-ActTaskWithScriptedProvider $taskText @($changePlan,$change,$finish) @() -RealApproval 6>$null
        Assert-True ($r.ExitCode -eq 0 -and $r.ExecutorCalls.Count -eq 0 -and $r.ReadHostPrompts.Count -eq 1) 'guard without ask'
        $read = '{"action":"run","command":"Get-Content app.conf"}'
        $r = Invoke-ActTaskWithScriptedProvider 'Change app.conf' @($changePlan,$change,$read,$verify,$finish) @($ok,$ok,$ok) 6>$null
        Assert-True ($r.ExitCode -eq 0 -and $r.ExecutorCalls.Count -eq 3) 'same verification read'
        $spacePlan = '{"action":"plan","requires_host":true,"steps":[{"id":"look","description":"Check what fills C:"},{"id":"change","description":"Clean up logs"}]}'
        $volume = '{"action":"run","command":"Get-Volume -DriveLetter C"}'
        $before = @{ StdOut="DriveLetter SizeRemaining Size`nC 0 100GB"; ExitCode=0 }
        $after = @{ StdOut="DriveLetter SizeRemaining Size`nC 12GB 100GB"; ExitCode=0 }
        $extra = '{"action":"run","command":"Get-Date"}'
        $extra2 = '{"action":"run","command":"Get-Location","step_id":"look"}'
        $r = Invoke-ActTaskWithScriptedProvider 'Clean up logs' @($spacePlan,$volume,$change,$volume,$volume,$extra,$extra2,$finish) @($before,$ok,$before,$after,$ok,$ok) 6>$null
        Assert-True ($r.ExitCode -eq 0 -and $r.ExecutorCalls.Count -eq 6) 'space proof and extra checks'
        Assert-True ($r.Prompts[-1] -match 'open handles') 'unchanged space'
        Assert-Equal 1024 (Get-SpaceReadings 'Get-CimInstance Win32_LogicalDisk' "DeviceID FreeSpace`nC: 1024")['C/free'] 'logical disk'
        Assert-Equal 1GB (Get-SpaceReadings 'Get-PSDrive C' "Name Used (GB) Free (GB)`nC 7 1")['C/free'] 'drive reading'
        foreach ($text in @('Clean up','Free disk space','Purge logs','Vacuum','Rotate')) {
            Assert-True (Test-StepMutationIntent $text '') $text
        }
        Assert-True (-not (Test-StepMutationIntent 'Check what fills the disk' '')) 'space inspection'

        foreach ($text in @('Clean up old logs in /var/log','Clean /var/log','Free up space on /var/log',
                'Free space by removing rotated logs','Truncate the largest active log','Purge old journal files',
                'Vacuum the systemd journal','Force log rotation','Compress old logs','Empty the log file',
                'Reclaim space','Perform the cleanup','Reduce /var/log usage below 80%')) {
            Assert-True ((Test-TaskRequiresHost $text) -and (Test-StepMutationIntent $text '')) $text
        }
        foreach ($text in @('Identify which logs are safe to delete','List files that can be removed',
                'Check whether log rotation works','Find what is filling /var/log')) {
            Assert-True (-not (Test-StepMutationIntent $text '')) $text
        }
        foreach ($text in @('Ask the user for approval to delete the files','Request approval before cleanup','Get confirmation')) {
            Assert-True ((Test-AskDescription $text) -and -not (Test-StepMutationIntent $text '')) $text
        }
        $nullPlan = '{"action":"plan","requires_host":true,"goals":null,"steps":[{"id":"look","description":"Check time","verification":null,"kind":null,"goal_ids":null}],"next_action":null}'
        foreach ($code in @('null','""','0','255','300','"abc"','true','false','-1','"0"','[0]')) {
            $nullable = '{"action":"run","command":"Get-Date","step_id":null,"expect_contains":null,"risk":null,"reason":null,"thought":null,"background":null,"expect_exit_code":' + $code + '}'
            $r = Invoke-ActTaskWithScriptedProvider 'Check time' @($nullPlan,$nullable,$finish) @($ok) 6>$null
            if ($code -in @('null','""','0','255')) {
                Assert-True ($r.ExitCode -eq 0 -and $r.ExecutorCalls.Count -eq 1) "optional fields $code"
            } else {
                Assert-True ($r.ExecutorCalls.Count -eq 0 -and $r.Prompts[-1] -match 'integer from 0 to 255') "invalid code $code"
            }
        }

        # Batch launches bypass Invoke-HostCommand. Mock both process boundaries too.
        $oldStart = ${function:Start-HostCommandProcess}
        $oldReceive = ${function:Receive-HostCommandProcess}
        try {
            function Start-HostCommandProcess {
                param($Command, $LenientErrors)
                return @{ Finished=$true; Result=(Invoke-HostCommand $Command) }
            }
            function Receive-HostCommandProcess { param($Handle) return @{Completed=$true; Result=$Handle.Result} }
            $batchPlan = '{"action":"plan","requires_host":true,"steps":[{"id":"look","description":"Read time and directory"},{"id":"more","description":"Read process list"},{"id":"change","description":"Change app.conf"}]}'
            $batch = '{"action":"batch","commands":[{"step_id":"look","command":"Get-Date","expect_exit_code":null},{"step_id":"look","command":"Get-Location"},{"step_id":"more","command":"Get-Process"}]}'
            $r = Invoke-ActTaskWithScriptedProvider 'Change app.conf' @($batchPlan,$batch,$change,$verify,$finish) @($ok,$ok,$ok,$ok,$ok) 6>$null
            Assert-True ($r.ExitCode -eq 0 -and $r.ExecutorCalls.Count -eq 5) 'two reads for one step then advance'
            $failedRead = @{StdOut=''; StdErr='error'; ExitCode=1}
            $r = Invoke-ActTaskWithScriptedProvider 'Change app.conf' @($batchPlan,$batch,$change) @($ok,$failedRead,$ok) 6>$null
            Assert-True ($r.ExecutorCalls.Count -eq 3 -and $r.Plan[0].Status -eq 'pending' -and $r.Prompts[-1] -match 'run in order') 'failed sibling blocks change'
            foreach ($bad in @($batch.Replace('"more"','"change"'),$batch.Replace('Get-Date','Set-Content app.conf new'),
                               $batch.Replace('null','true'),$batch.Replace(']}',',{"step_id":"look","command":"Get-Date"}]}'))) {
                $r = Invoke-ActTaskWithScriptedProvider 'Change app.conf' @($batchPlan,$bad) @() 6>$null
                Assert-True ($r.ExecutorCalls.Count -eq 0 -and $r.Prompts[-1] -match 'BATCH REJECTED') 'reject whole unsafe or unordered batch'
            }
        } finally {
            Set-Item Function:Start-HostCommandProcess $oldStart
            Set-Item Function:Receive-HostCommandProcess $oldReceive
        }

        $mixed = '{"action":"plan","requires_host":true,"steps":[{"id":"change","description":"Propose cleanup, ask for approval, then delete"}]}'
        $proposal = '{"action":"ask","message":"I would delete A, B, C - do you approve?"}'
        $retry = '{"action":"ask","message":"  i WOULD   delete A, B, C - do you approve!"}'
        foreach ($plan073 in @($mixed,$approvalPlan)) {
            foreach ($answer in @('yes','y','ok','go ahead')) {
                $script:ActTestReadHostAnswer = $answer
                $r = Invoke-ActTaskWithScriptedProvider $taskText @($plan073,$proposal,$retry,$proposal,$finish,$change,$verify,$finish) @($ok,$ok) -RealApproval 6>$null
                Assert-True ($r.ExitCode -eq 0 -and $r.ReadHostPrompts.Count -eq 1 -and $r.ExecutorCalls.Count -eq 2) "one question for $answer"
                Assert-True ($r.Prompts[2] -match 'approves everything proposed' -and $r.Prompts[3] -match 'Already approved') "approval instruction for $answer"
                Assert-True ($r.Prompts[5] -match 'FINISH REJECTED') 'answer alone cannot close a mixed step'
            }
        }
        $script:ActTestAnswerQueue = New-Object System.Collections.Queue
        $script:ActTestAnswerQueue.Enqueue('yes')
        $script:ActTestAnswerQueue.Enqueue('no')
        $newTarget = '{"action":"ask","message":"May I also delete D?"}'
        $r = Invoke-ActTaskWithScriptedProvider $taskText @($mixed,$proposal,$newTarget,$finish) @() 6>$null
        Assert-True ($r.ReadHostPrompts.Count -eq 2 -and $r.Messages[-1].content -match 'Approval declined') 'a new target needs a new answer'
        $script:ActTestReadHostAnswer = 'no'
        $r = Invoke-ActTaskWithScriptedProvider $taskText @($mixed,$proposal,$change) @() -RealApproval 6>$null
        Assert-True ($r.ExitCode -eq 0 -and -not $r.ExecutorCalls.Count -and $r.Messages[-1].content -match 'Approval declined') 'mixed step declined'
        $r = Invoke-ActTaskWithScriptedProvider 'Update app.conf' @('{"action":"plan","requires_host":true,"steps":[{"id":"change","description":"Update app.conf"}]}','{"action":"ask","message":"Proceed?"}',$change) @() 6>$null
        Assert-True (-not $r.ExecutorCalls.Count -and $r.Messages[-1].content -match 'Approval declined') 'a no to Proceed is respected'
        foreach ($text in 'Delete the old logs?','Shall I truncate app.log?','Is it ok to delete C:\Temp\a.log?','The disk is full. May I delete the old logs?','Do you want me to restart the service?') {
            Assert-True (Test-ProposesChange $text) "proposal: $text"
        }
        foreach ($text in 'Do you wish me to update marker.txt?','I will delete C:\Temp\old.log. Is that fine?','I will delete C:\Temp\old.log. Does that work for you?') {
            Assert-True (Test-ProposesChange $text) "proposal: $text"
        }
        Assert-True (-not (Test-ProposesChange 'Check complete. The update is pending. Is marker.txt empty?')) 'a statement beside a plain question is no proposal'
        foreach ($text in 'Is marker.txt empty?','Does the log need a restart to rotate?','Which name?','Proceed?') {
            Assert-True (-not (Test-ProposesChange $text)) "plain question: $text"
        }
        $noChange = '{"action":"finish","message":"Nothing was changed: No old logs remain."}'
        $r = Invoke-ActTaskWithScriptedProvider 'Clean up logs' @($spacePlan,$noChange,$volume,$finish,$noChange) @($after) 6>$null
        Assert-True ($r.ExitCode -eq 0 -and $r.Prompts[2] -match 'FINISH REJECTED' -and $r.Prompts[4] -match 'FINISH REJECTED') 'no change requires evidence and a reason'
        $r = Invoke-ActTaskWithScriptedProvider 'Clean up logs' @($spacePlan,$volume,$change,$noChange) @($before,$ok) 6>$null
        Assert-True ($r.Prompts[-1] -match 'FINISH REJECTED') 'no-op claim cannot bypass verification'

        $failure = '{"action":"finish","message":"Nothing was changed: Permission denied."}'
        $r = Invoke-ActTaskWithScriptedProvider 'Clean up logs' @($spacePlan,$volume,$failure) @($before) 6>$null
        Assert-True ($r.Prompts[-1] -match 'FINISH REJECTED') 'failed cleanup is not an explained no-op'

        # Only the scripted executor receives proposals. Directory views and
        # filters must survive both a preceding disk query and a failed cleanup.
        $children = '{"action":"run","command":"Get-ChildItem C:\\logs -File | Measure-Object Length -Sum"}'
        $list = '{"action":"run","command":"Get-ChildItem C:\\logs -Recurse -File"}'
        $compound = '{"action":"run","command":"Get-PSDrive C; Get-ChildItem C:\\logs -Force"}'
        $drive = '{"action":"run","command":"Get-PSDrive C | Select-Object Name,Free"}'
        $tail = '{"action":"run","command":"Get-Content app.conf -Tail 10"}'
        $all = '{"action":"run","command":"Get-Content -LiteralPath app.conf"}'
        foreach ($proposal in @($volume,$children,$list,$compound,$drive,$read,$tail)) {
            $cmd = ($proposal | ConvertFrom-Json).command
            Assert-True (Test-ProvenPlanRead $cmd) "proven read $cmd"
        }
        foreach ($cmd in @('Get-PSDrive C; Remove-Item C:\logs\file',
                'Get-ChildItem C:\logs | Set-Content out', 'Get-Content $(Remove-Item x)',
                'Get-Volume > out', 'Get-PSDrive C; Get-Date > file')) {
            Assert-True (-not (Test-ProvenPlanRead $cmd)) "refuse read credit $cmd"
        }
        $r = Invoke-ActTaskWithScriptedProvider 'Change app.conf' @(
            $changePlan,$children,$list,$read,$all,$tail,$tail.Replace('10','20'),$change,$verify,$finish
        ) @($ok,$ok,$ok,$ok,$ok,$ok,$ok) 6>$null
        Assert-True ($r.ExitCode -eq 0 -and $r.ExecutorCalls.Count -eq 7) 'distinct folder and content views'
        Assert-True ($r.Prompts[5] -match 'already in obs-003, use it.*Next step:.*change') 'repeat names observation and next action'
        $opaque = '{"action":"run","command":"Read-VendorReport app.conf","risk":"safe"}'
        $declared = '{"action":"run","command":"Vendor-Apply app.conf","risk":"mutating"}'
        $savedAuto073 = $script:Auto
        $script:Auto = $false
        $script:ActTestReadHostAnswer = 'yes'
        try {
            $r = Invoke-ActTaskWithScriptedProvider 'Change app.conf' @(
                $changePlan,$opaque,$declared,$verify,$finish
            ) @($ok,$ok,$ok) -RealApproval 6>$null
            Assert-True ($r.ExitCode -eq 0 -and $r.ReadHostPrompts.Count -eq 2) 'opaque safe look still prompts'
            Assert-True (-not $r.Evidence[0].Mutation -and $r.Evidence[1].Mutation -and
                         $r.Evidence[2].Verification) 'only declared opaque change enters verification'
        } finally { $script:Auto = $savedAuto073 }

        $vacuum = '{"action":"run","command":"Clear-Content C:\\logs\\empty.log","risk":"safe"}'
        $remove = '{"action":"run","command":"Remove-Item C:\\logs\\app.log.1","risk":"safe"}'
        $retryPlan = @($spacePlan,$volume,$children,$list,$vacuum,$children,$remove,$volume,$finish)
        $r = Invoke-ActTaskWithScriptedProvider 'Clean up logs' $retryPlan @($before,$ok,$ok,$ok,$ok,$ok,$after) 6>$null
        Assert-True ($r.ExitCode -eq 0 -and $r.ExecutorCalls.Count -eq 7 -and $r.Plan[1].Verified) 'cleanup can retry after empty log'
        Assert-True ($r.Evidence[4].Kind -eq 'inspection' -and -not $r.Evidence[4].Verification -and
                     $r.Evidence[5].Mutation -and $r.Evidence[6].Verification) 'looks do not verify cleanup'
        Assert-True ($r.Prompts[-1] -notmatch 'Verification attempt|REJECTED|already in obs-|never declared usable proof') 'no refusal during cleanup'
        $r = Invoke-ActTaskWithScriptedProvider 'Clean up logs' @(
            $spacePlan,$drive,$compound,$vacuum,$list,$tail,$children,$compound,$drive,$remove,$drive,$finish
        ) @($before,$ok,$ok,@{ExitCode=1},$ok,$ok,$ok,$before,$ok,$after) 6>$null
        Assert-True ($r.ExitCode -eq 0 -and $r.ExecutorCalls.Count -eq 10 -and $r.Plan[1].Verified) 'successful and failed looks leave proof budget intact'
        Assert-True ($r.Prompts[-1] -match 'No space was freed' -and $r.Prompts[-1] -notmatch 'attempt 2/') 'only unchanged drive counts against proof limit'

        $proofPlan = $spacePlan.Replace(']}',',{"id":"proof","description":"Verify free space on C:"}]}')
        foreach ($sid in @('look','change','proof')) {
            $proof = $volume.Replace('}',',"step_id":"' + $sid + '"}')
            $r = Invoke-ActTaskWithScriptedProvider 'Clean up logs' @($proofPlan,$volume,$change,$proof,$finish) @($before,$ok,$after) 6>$null
            Assert-True ($r.ExitCode -eq 0 -and $r.ExecutorCalls.Count -eq 3 -and $r.Plan[1].Verified) "one proof under $sid"
        }
        # Gate 3. Commands below are data for the scripted executor only.
        function Set-TestAnswers($First,$Next='n') {
            $script:ActTestAnswerQueue = New-Object System.Collections.Queue
            $script:ActTestAnswerQueue.Enqueue($First)
            $script:ActTestAnswerQueue.Enqueue($Next)
        }
        function New-TestAsk($Question) { return (@{action='ask';message=$Question} | ConvertTo-Json -Compress) }
        foreach ($pair in @(
            @('Should I delete C:\Logs\app.log.1?', 'yes', 'Should I delete all files?'),
            @('Should I delete /var/log/a.log and /var/log/b.log?', 'yes, but only /var/log/a.log', 'Should I delete /var/log/b.log?'),
            @('Delete C:\Temp\app.log and check D:\Logs?', 'yes', 'Delete D:\Logs\app.log?')
        )) {
            Assert-True (!(Test-SameProposal $pair[2] $pair[0])) "distinct question $($pair[2])"
            Set-TestAnswers $pair[1]
            $r = Invoke-ActTaskWithScriptedProvider $taskText @($approvalPlan,(New-TestAsk $pair[0]),(New-TestAsk $pair[2]),$finish) @() 6>$null
            Assert-Equal 2 $r.ReadHostPrompts.Count "new scope $($pair[2])"
        }
        $guardTask = 'Clean /var/log and restart nginx; ask me for approval before changing anything'
        $question = New-TestAsk 'Please confirm if /var/log/app is the folder to inspect? (yes/no)'
        Set-TestAnswers yes
        $r = Invoke-ActTaskWithScriptedProvider $guardTask @($question,$changePlan,$change,$finish) @($ok) -RealApproval 6>$null
        Assert-True ($r.ReadHostPrompts.Count -eq 2 -and !$r.ExecutorCalls.Count) 'clarification keeps prompt'
        Set-TestAnswers 'yes, but only /var/log/a.log'
        $limited = New-TestAsk 'Approve deleting /var/log/a.log and /var/log/b.log?'
        $r = Invoke-ActTaskWithScriptedProvider $guardTask @($approvalPlan,$limited,$change,$finish) @($ok) -RealApproval 6>$null
        Assert-True ($r.ReadHostPrompts.Count -eq 2 -and !$r.ExecutorCalls.Count -and $r.Prompts[2] -match 'yes, but only') 'limited yes keeps prompt'
        $two = $changePlan.Replace(']}',',{"id":"restart","description":"Restart nginx"}]}')
        Set-TestAnswers yes
        $r = Invoke-ActTaskWithScriptedProvider $guardTask @($two,(New-TestAsk 'Should I delete /var/log/a.log?'),$change,$verify,
            '{"action":"run","command":"Restart-Service nginx"}',$finish) @($ok,$ok,$ok) -RealApproval 6>$null
        Assert-Equal 2 $r.ExecutorCalls.Count 'second change needs approval'
        $getInput = '{"action":"plan","requires_host":true,"steps":[{"id":"s1","kind":"ask","description":"Get user input on deleting /var/log/app.log","verification":"user answers"},{"id":"s2","description":"Delete /var/log/app.log","verification":"file removed"}]}'
        foreach ($q in @('Do you approve deleting /var/log/app.log?', 'Would you like me to delete /var/log/app.log?')) {
            Set-TestAnswers no
            $p = if ($q.StartsWith('Do')) { $getInput } else { $changePlan }
            $r = Invoke-ActTaskWithScriptedProvider 'Delete /var/log/app.log' @($p,(New-TestAsk $q),$remove,$finish) @($ok) 6>$null
            Assert-True (!$r.ExecutorCalls.Count -and $r.RepliesRemaining -eq 2) "declined $q"
        }
        foreach ($task in @('Ask for my approval before cleaning up /var/log','Ask me before deleting /var/log/app.log')) {
            $r = Invoke-ActTaskWithScriptedProvider $task @($inputPlan,$finish) @() 6>$null
            Assert-True $script:TaskMutationIntent "task change $task"
        }
        $script:ActTestAnswerQueue.Clear()
        $script:ActTestReadHostAnswer = 'yes'
        $both = $approvalPlan.Replace('"Ask the user to approve the app.conf change"', '"Ask user for approval to delete old logs and truncate app.log","kind":"ask"')
        $double = $approvalPlan.Replace('"Ask the user to approve the app.conf change"', '"Ask user approval to clean /var/log/a.log","kind":"ask"').Replace('},{"id":"change"', '},{"id":"again","description":"Confirm to proceed with /var/log/a.log","kind":"ask","goal_ids":["g"]},{"id":"change"')
        $q = New-TestAsk 'Should I delete old logs and truncate app.log?'
        foreach ($p in @($both,$double)) {
            $r = Invoke-ActTaskWithScriptedProvider $taskText @($p,$q,$q,$change,$verify,$finish) @($ok,$ok) -RealApproval 6>$null
            Assert-True ($r.Plan[0].Kind -eq 'ask' -and $r.ExitCode -eq 0 -and $r.ReadHostPrompts.Count -eq 1) "explicit ask $($r.Plan.Count)"
        }
        $proof = $volume.Replace('}',',"expect_contains":"missing text"}')
        $grow = '{"action":"run","command":"Set-Content C:\\Logs\\a.log \"larger text\""}'
        $r = Invoke-ActTaskWithScriptedProvider 'Clean up logs' @($spacePlan,$volume,$grow,$proof,$finish) @($before,$ok,$after) 6>$null
        Assert-True (!$r.Plan[1].Verified) 'gain still requires matching text'
        # The space was measured, so a text that was there before or a short one is fine: one check, no repeats.
        foreach ($text in @('SizeRemaining','Size')) {
            $proof = $volume.Replace('}',",`"expect_contains`":`"$text`"}")
            $r = Invoke-ActTaskWithScriptedProvider 'Clean up logs' @($spacePlan,$volume,$vacuum,$proof,$finish) @($before,$ok,$after) 6>$null
            Assert-True ($r.Plan[1].Verified -and $r.ExitCode -eq 0) "one check proves measured space $text"
        }
        $oldState = ${function:Get-CleanupFileState}
        try {
            $script:Length073 = 0
            function Get-CleanupFileState { $script:Length073++; return @{Drive='C'; Length=$script:Length073; Time=0} }
            $r = Invoke-ActTaskWithScriptedProvider 'Change app.conf' @($changePlan,$grow,$volume,$finish) @($ok,$after) 6>$null
            Assert-True (!$r.Plan[0].Verified) 'growth is not proof'
        } finally { Set-Item Function:Get-CleanupFileState $oldState }
        foreach ($pair in @(
            @("C 1.2GB","C 1331200000"),
            @("C 10000`nD 0","C 14096`nD 0")
        )) {
            $v = '{"action":"run","command":"Get-Volume"}'
            $r = Invoke-ActTaskWithScriptedProvider 'Clean D: logs' @($spacePlan.Replace('Clean up logs','Clean D: logs'),$v,$vacuum,$v,$finish) @(
                @{StdOut="DriveLetter SizeRemaining`n"+$pair[0]},$ok,@{StdOut="DriveLetter SizeRemaining`n"+$pair[1]}) 6>$null
            Assert-True (!$r.Plan[1].Verified) "rounding or unrelated drive $($pair[0])"
        }
        foreach ($desc in @('Verify C: and D: disk space','Verify C: disk usage is below 80% and rsyslog is active','Verify C: disk usage below 80%')) {
            Assert-True (!(Test-SpaceCheckStep @{Description=$desc;Kind='host';ExpectedMutation=$false} 'Get-Volume C')) $desc
        }
        foreach ($different in @($false,$true)) {
            $seq = @($spacePlan,$volume)
            for ($n=0; $n -lt 10; $n++) {
                $seq += $(if ($different) { $vacuum.Replace('empty',"empty$n") } elseif ($n%2) { $remove } else { $vacuum })
                $seq += $volume
            }
            $r = Invoke-ActTaskWithScriptedProvider 'Clean up logs' $seq (@($before)+@($ok,$before)*10) 6>$null
            Assert-True ($r.ExitCode -eq 4 -and $r.RepliesRemaining) "bounded cleanup $different"
            if ($different) { Assert-Equal 13 $r.ExecutorCalls.Count 'six changes and six checks' }
            else { Assert-True ($r.ExecutorCalls.Count -lt 13) 'repeated changes do not reset proof attempts' }
        }
        $checkE = '{"action":"run","command":"Get-Volume -DriveLetter E","expect_contains":"Healthy"}'
        $r = Invoke-ActTaskWithScriptedProvider 'Format E: and verify with Get-Volume' @($changePlan,$change,$checkE,$finish) @(
            $ok,@{StdOut="DriveLetter HealthStatus SizeRemaining`nE Healthy 1GB"}) 6>$null
        Assert-True ($r.ExitCode -eq 0 -and $r.Plan[0].Verified) 'normal proof without baseline'
        $r = Invoke-ActTaskWithScriptedProvider 'Check /var/log and clean up old logs if needed' @($spacePlan,$volume,
            '{"action":"finish","message":"Nothing was changed: /var/log is only 10% full."}') @(@{StdOut="DriveLetter SizeRemaining Size`nC 90GB 100GB"}) 6>$null
        Assert-Equal 0 $r.ExitCode 'conditional no change'
        $oldStart = ${function:Start-HostCommandProcess}
        $oldStatus = ${function:Get-ActBackgroundJobStatus}
        $oldJobId = $script:NextBackgroundJobId
        try {
            $script:NextBackgroundJobId = 1
            function Start-HostCommandProcess { return @{Result=@{Started=$true};Process=@{Id=42}} }
            function Get-ActBackgroundJobStatus { return @{Completed=$false} }
            $poll = '{"action":"wait_job","job_id":1,"step_id":"s1","timeout":30}'
            $r = Invoke-ActTaskWithScriptedProvider 'Change app.conf' (@($changePlan.Replace('"change"','"s1"'),
                $change.Replace('"change"','"s1"').Replace('}',',"background":true}'))+@($poll)*9) @() 6>$null
            Assert-True ($r.RepliesRemaining -eq 0 -and $r.Prompts[-1] -match 'still running' -and $r.Prompts[-1] -notmatch 'No progress') 'running job can poll'
            $script:BackgroundJobs.Clear()
            $script:NextBackgroundJobId = 1
            function Get-ActBackgroundJobStatus { return @{Completed=$true;Result=@{ExitCode=0;DurationMs=1}} }
            $jobCheck = '{"action":"wait_job","job_id":1,"step_id":"change","verify_command":"Get-Volume -DriveLetter E","expect_contains":"Healthy"}'
            $r = Invoke-ActTaskWithScriptedProvider 'Format E: and verify with Get-Volume' @(
                $changePlan,$change.Replace('}',',"background":true}'),$jobCheck,$finish
            ) @(@{StdOut="DriveLetter HealthStatus SizeRemaining`nE Healthy 1GB"}) 6>$null
            Assert-True ($r.ExitCode -eq 0 -and $r.Plan[0].Verified) 'normal job proof without baseline'
        } finally {
            Set-Item Function:Start-HostCommandProcess $oldStart
            $script:BackgroundJobs.Clear()
            $script:NextBackgroundJobId = $oldJobId
            Set-Item Function:Get-ActBackgroundJobStatus $oldStatus
        }
        foreach ($suffix in @(' 2>$null',' 2>&1',' | Format-Table -AutoSize')) {
            Assert-True ((Get-SpaceReadings ('Get-Volume -DriveLetter C'+$suffix) $after.StdOut).Count) "parse $suffix"
        }
        $script:ActTestReadHostAnswer = 'n'
        foreach ($stalls in @(0,7)) {
            $r = Invoke-ActTaskWithScriptedProvider $taskText (@($spacePlan,$extra)+@($finish)*$stalls+@($change,$finish)) @($before) -RealApproval 6>$null
            Assert-True ($r.ExitCode -eq 0 -and $r.RepliesRemaining -eq 1 -and $r.ExecutorCalls.Count -eq 1) "declined at $stalls"
            Assert-True ($r.Messages[-1].content -match 'Approval declined[\s\S]+ {4}[\s\S]*C 0 100GB') 'keep findings after decline'
        }
        & {
            Set-StrictMode -Version Latest
            $script:CurrentPlan = @($r.Plan[-1])
            $script:CurrentPlan[0].Status = 'verifying'
            try { $resolved = Resolve-ActionPlanStep ($volume | ConvertFrom-Json); Assert-True $resolved.Ok 'strict pending' }
            catch { Assert-True $false "strict pending $_" }
        }
        Assert-True ($actText -notmatch '\$asking = \$currentStep.Kind') 'strict null current step'
        Assert-True ($actText -notmatch '\$verifyingRead -and \$spaceProof.Ok') 'strict null space proof'

        $requests = @(
            'clean up /var/log, it is 100% full',
            'clean up /var/log, it is 100% full. ask me for approval before you delete anything',
            '/var/log partition is at 100%. find out what is filling it, ask me for approval and then clean it up',
            'free up space on /var/log, the partition is 100% full',
            'clean up the full partition /var/log and ask for my approval first',
            '/var/log partition is at 100%. find out what is filling it, ask me for approval and then clean it up',
            '/var/log is at 100%, please fix it'
        )
        $disk = '{"action":"run","command":"Get-PSDrive C"}'
        $script:ActTestReadHostAnswer = 'yes'
        try {
            for ($i=0; $i -lt $requests.Count; $i++) {
                $script:Auto = $i -ne 5
                $sequence = @($spacePlan,$disk)
                if ($i -in @(1,2,4)) {
                    $sequence[0] = $spacePlan.Replace('{"id":"change"', '{"kind":"ask","id":"ask","description":"Get approval"},{"id":"change"')
                    $sequence += New-TestAsk 'Should I delete old logs on C:?'
                }
                $r = Invoke-ActTaskWithScriptedProvider $requests[$i] ($sequence+@($vacuum,$disk,$finish)) @($before,$ok,$after) -RealApproval 6>$null
                Assert-True ($r.ExitCode -eq 0 -and $r.ExecutorCalls.Count -eq 3 -and $r.ReadHostPrompts.Count -eq [int]($i -in @(1,2,4,5))) "full disk $i"
            }
            $script:Auto = $false
            $script:ActTestReadHostAnswer = 'n'
            $r = Invoke-ActTaskWithScriptedProvider 'Change app.conf' @($changePlan,$change,$finish) @() -RealApproval 6>$null
            Assert-True ($r.ExitCode -eq 0 -and $r.RepliesRemaining -eq 1) 'manual change declined'
        } finally { $script:Auto = $true }
        Set-TestAnswers yes
        $generic = New-TestAsk 'Confirm? (yes/no)'
        $r = Invoke-ActTaskWithScriptedProvider $taskText @($double,$generic,$generic,$change,$finish) @() -RealApproval 6>$null
        Assert-True ($r.ReadHostPrompts[-1] -match 'Run this' -and !$r.ExecutorCalls.Count) 'repeat confirmation closes ask without lifting guard'
        foreach ($suffix in @(' 2>$null',' 2>&1',' | Format-Table -AutoSize')) {
            $query = @{action='run';command='Get-Volume -DriveLetter C'+$suffix} | ConvertTo-Json -Compress
            $r = Invoke-ActTaskWithScriptedProvider 'Clean up logs' @($spacePlan,$query,$vacuum,$query,$finish) @($before,$ok,$after) 6>$null
            Assert-True ($r.ExitCode -eq 0 -and $r.Plan[1].Verified) "proof with $suffix"
        }

        if ($IsLinux -and (Get-Command unshare -ErrorAction SilentlyContinue) -and (Get-Command mount -ErrorAction SilentlyContinue)) {
            & unshare -Urnm --propagation private /usr/bin/true
            $available = $LASTEXITCODE -eq 0
            if ($available) {
                $values = & unshare -Urnm --propagation private (Get-Process -Id $PID).Path -NoProfile -File $PSCommandPath -TmpfsReadings
            }
            if (-not $available -or $LASTEXITCODE -eq 77) {
                Write-Host 'SKIP private tmpfs unavailable'
            } else {
                Assert-True ($LASTEXITCODE -eq 0 -and $values -match '^0 [1-9]\d*$') 'full private tmpfs'
                $counts = $values -split ' '
                $old = @{ StdOut="DriveLetter SizeRemaining Size`nC $($counts[0]) 131072"; ExitCode=0 }
                $new = @{ StdOut="DriveLetter SizeRemaining Size`nC $($counts[1]) 131072"; ExitCode=0 }
                $r = Invoke-ActTaskWithScriptedProvider 'Clean up logs' @($proofPlan,$volume,$change,$volume,$finish) @($old,$ok,$new) 6>$null
                Assert-True ($r.ExitCode -eq 0 -and $r.Plan[1].Verified) 'full tmpfs proof via scripted provider'
                $r = Invoke-ActTaskWithScriptedProvider 'Clean up logs' $retryPlan @($old,$ok,$ok,$ok,$ok,$ok,$new) 6>$null
                Assert-True ($r.ExitCode -eq 0 -and $r.ExecutorCalls.Count -eq 7 -and $r.Plan[1].Verified) 'full tmpfs with second cleanup'
            }
        } else { Write-Host 'SKIP no unshare' }

        $badCode = '{"action":"run","command":"Get-Date","expect_exit_code":300}'
        $pattern = @($badCode,$extra,$extra,$finish)
        $r = Invoke-ActTaskWithScriptedProvider 'Change app.conf' (@($changePlan) + $pattern + @($change,$verify,$finish)) @($ok,$ok,$ok) 6>$null
        Assert-True ($r.ExitCode -eq 0 -and $r.Prompts[5] -match 'Next step only: Make the change for change') 'stall recovers'
        $r = Invoke-ActTaskWithScriptedProvider 'Change app.conf' (@($changePlan) + $pattern + $pattern + @($change)) @($ok) 6>$null
        Assert-True ($r.ExitCode -eq 4 -and $r.RepliesRemaining -eq 1 -and $r.ExecutorCalls.Count -eq 1) 'stop after eight stalls'
        Assert-Equal 1 @($r.Messages | Where-Object { $_.content -match 'Next step only:' }).Count 'one stall warning'

        $defaultVolume = "DriveLetter FriendlyName FileSystemType DriveType HealthStatus OperationalStatus SizeRemaining Size`nC NTFS Fixed Healthy OK 0 B 100 GB"
        Assert-Equal 0 (Get-SpaceReadings 'Get-Volume' $defaultVolume)['C/free'] 'empty volume default table'
        $step073 = @{ Status='verifying'; SpaceBefore=@{}; FreedDrive='' }
        Assert-True ($null -eq (Update-SpaceReadings 'Get-PSDrive C' "Name Free`nC 120" $step073)) 'no proof without baseline'
        Assert-True (-not (Update-SpaceReadings 'Get-PSDrive D' "Name Free`nD 120" $step073).Ok) 'other drive refused'
        Assert-True (-not (Update-SpaceReadings 'Get-PSDrive C' "Name Free`nC 0" $step073).Ok) 'full drive refused'
        $step073.SpaceBefore = @{'C/free'=@{Free=100;Rounding=1}}
        Assert-True (Update-SpaceReadings 'Get-CimInstance Win32_LogicalDisk' "DeviceID : C:`nFreeSpace : 110" $step073).Ok 'CIM list'
        Assert-True (-not (Update-SpaceReadings 'Get-CimInstance Win32_LogicalDisk' "DeviceID : C:`nFreeSpace : 80" $step073).Ok) 'less space refused'
        $two073 = [pscustomobject]@{ Status='verifying'; Description='Free disk space'; FreedDrive=''
            SpaceBefore=@{ 'C/free'=@{Free=100;Rounding=0}; 'D/free'=@{Free=120;Rounding=0} } }
        Assert-True ((Update-SpaceReadings 'Get-PSDrive' "Name Free`nC 100`nD 120" $two073).Error -match 'No space was freed') 'nothing grew on any drive'
        Assert-True ($null -eq (Update-SpaceReadings 'Get-PSDrive' "Name Free`nC 100`nD 900" $two073)) 'which drive was meant is not known'
        Assert-True ((Get-StorageError (New-Object IO.IOException('full', -2147024784)) -Edit) -match 'ACT-SPACE.*backup.*run') 'backup error advice'
        $env:ACT_AUDIT_LOG = Join-Path $loopDir 'audit.jsonl'
        [IO.File]::WriteAllText($env:ACT_AUDIT_LOG, '{"partial":')
        Initialize-AuditLog
        Assert-True (Write-AuditEvent @{event='after'}) 'audit writable after repair'
        $lines = [IO.File]::ReadAllLines($env:ACT_AUDIT_LOG)
        Assert-Equal '{"partial":' $lines[0] 'keep cut bytes'
        Assert-Equal 'audit_repaired' ($lines[1] | ConvertFrom-Json).event 'repair marker'
        foreach ($i in 1,2) {
            Assert-Equal (Get-TextHash $lines[$i-1]) ($lines[$i] | ConvertFrom-Json).prev_sha256 'repair chain'
        }
        $original = ${function:Add-AuditBytes}
        $originalHash = Get-PathHash $env:ACT_AUDIT_LOG
        try {
            foreach ($mode in @('short','full')) {
                Initialize-AuditLog
                Set-Item Function:script:Add-AuditBytes -Value {
                    param($Stream,$Bytes)
                    $Stream.Write($Bytes,0,3)
                    if ($mode -eq 'full') { throw (New-Object IO.IOException('disk full', -2147024784)) }
                }
                $accepted = Write-AuditEvent @{event='partial'} 6>$null
                Assert-True (-not $accepted) "$mode write refused"
                Assert-Equal $originalHash (Get-PathHash $env:ACT_AUDIT_LOG) "$mode rollback"
                Assert-Equal $env:ACT_AUDIT_LOG $script:AuditPath 'no drive switch'
                Assert-True ($script:AuditError -match 'ACT-SPACE.*ACT_AUDIT_LOG') "$mode recovery advice"
            }
            Assert-True ($script:AuditError -match 'ACT-SPACE.*ACT_AUDIT_LOG') 'space recovery advice'
        } finally { Set-Item Function:script:Add-AuditBytes -Value $original }
    } finally {
        $env:ACT_CONFIG = $savedConfig
        $env:GENAI_KEY = $savedKey
        Remove-Item -LiteralPath $loopDir -Recurse -Force
    }
}
finally {
    Remove-Item Function:\Write-Host -ErrorAction SilentlyContinue
    if ($null -eq $savedSourceOnly) { Remove-Item Env:ACT_SOURCE_ONLY -ErrorAction SilentlyContinue } else { $env:ACT_SOURCE_ONLY = $savedSourceOnly }
    if ($null -eq $savedAuditEnv)   { Remove-Item Env:ACT_AUDIT_LOG -ErrorAction SilentlyContinue }   else { $env:ACT_AUDIT_LOG = $savedAuditEnv }
    if ($null -eq $savedActFormat)  { Remove-Item Env:ACT_FORMAT -ErrorAction SilentlyContinue }      else { $env:ACT_FORMAT = $savedActFormat }
    if ($null -eq $savedNoColor)    { Remove-Item Env:NO_COLOR -ErrorAction SilentlyContinue }        else { $env:NO_COLOR = $savedNoColor }
    if ($null -eq $savedColumns)    { Remove-Item Env:COLUMNS -ErrorAction SilentlyContinue }         else { $env:COLUMNS = $savedColumns }
}

Write-Host ("test-0703.ps1: Passed=" + $script:T0703Pass + " Failed=" + $script:T0703Fail)
if ($script:T0703Fail -gt 0) { exit 1 }
exit 0
