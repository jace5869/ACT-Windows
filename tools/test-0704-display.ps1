<#
    test-0704-display.ps1 - normal task step display, Windows PowerShell 5.1 and PowerShell 7.
    Offline. Model replies, operator input and command results are scripted.
#>
param([switch] $Constrained)
$actPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'act.ps1'
$savedSourceOnly = $env:ACT_SOURCE_ONLY
$savedNoColor = $env:NO_COLOR
$env:ACT_SOURCE_ONLY = '1'

if ($Constrained) {
    # Load the functions in CLM too. Old top-level ArrayList initializers are not CLM-safe.
    $ExecutionContext.SessionState.LanguageMode = 'ConstrainedLanguage'
    . $actPath 2>$null
    $ErrorActionPreference = 'Stop'
    if ($ExecutionContext.SessionState.LanguageMode -ne 'ConstrainedLanguage') { throw 'not CLM' }
    function Test-StepConsole { $true }
    $script:ThemeName = 'mono'
    Initialize-Theme
    Reset-TaskPlanState
    $script:PlanDeclared = $true
    $script:CurrentPlan = @(@{Id='a'; Description='Read demo'}, @{Id='b'})
    Start-PlanStepDisplay $script:CurrentPlan[0]
    Write-StepOutcome SKIPPED ('x' * 150)
    Close-PlanStepDisplay
    exit 0
}

$ErrorActionPreference = 'Stop'
. $actPath
$script:T0704Pass = 0
$script:T0704Fail = 0

function Assert-True {
    param($Cond, [string] $Name)
    if ($Cond) { $script:T0704Pass++ }
    else {
        $script:T0704Fail++
        Microsoft.PowerShell.Utility\Write-Host ('  FAIL: ' + $Name) -ForegroundColor Red
    }
}

function Assert-Equal {
    param($Expected, $Actual, [string] $Name)
    Assert-True ($Expected -ceq $Actual) ("$Name (expected='$Expected', actual='$Actual')")
}

function Get-TestDisplay {
    param([scriptblock] $Block)
    $script:Colors = @()
    $script:Shown = ''
    function Write-Host {
        param($Object = '', [switch] $NoNewline, $ForegroundColor)
        if ($ForegroundColor) { $script:Colors += $ForegroundColor }
        $script:Shown += ('' + $Object)
        if (-not $NoNewline) { $script:Shown += "`n" }
    }
    & $Block
    return $script:Shown.TrimEnd([char]10)
}

function Invoke-DisplayLoop {
    param([object[]] $Replies, [object[]] $Results, [string] $Request = 'Check demo')
    Get-TestDisplay {
        $script:Loop = Invoke-ActTaskWithScriptedProvider $Request $Replies $Results
    }
}

try {
    $source = [IO.File]::ReadAllText($actPath)
    $block = [regex]::Match($source, '(?ms)^# BEGIN step-display\n.*?^# END step-display\n(?=function Reset-TaskPlanState )')
    if (-not $block.Success) { throw 'Missing step-display block before Reset-TaskPlanState' }
    Assert-True (([IO.File]::ReadAllBytes($actPath) -gt 127).Count -eq 0) 'ASCII script including display'
    Assert-True (-not $source.Contains("`r")) 'LF endings'
    $tokens = $null
    $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($actPath, [ref]$tokens, [ref]$errors)
    Assert-Equal 0 $errors.Count 'act.ps1 parses'
    Assert-True ($block.Value -notmatch '\?\?|&&|\|\||\s\?\s|::new\(|Add-Type|\bclass\s+\w') 'PS 5.1 syntax and CLM guard'
    if ($PSVersionTable.PSVersion.Major -gt 5) {
        $winPS = Get-Command powershell.exe -CommandType Application -ErrorAction SilentlyContinue
        if ($winPS) {
            $parse51 = @'
if ($PSVersionTable.PSVersion.Major -ne 5 -or $PSVersionTable.PSVersion.Minor -ne 1) { exit 1 }
$tokens = $null
$errors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path ./act.ps1).Path, [ref]$tokens, [ref]$errors)
if ($errors.Count) { exit 1 }
'@
            Push-Location (Split-Path -Parent $actPath)
            try {
                & $winPS.Source -NoProfile -Command $parse51
                Assert-Equal 0 $LASTEXITCODE 'native Windows PowerShell 5.1 parse'
            } finally { Pop-Location }
        } else { Write-Host 'SKIP Windows PowerShell 5.1 unavailable' }
    }
    $child = (Get-Process -Id $PID).Path
    $clm = (& $child -NoProfile -File $PSCommandPath -Constrained 2>&1) -join "`n"
    Assert-True ($LASTEXITCODE -eq 0 -and $clm.Contains('Step 1 of 2  CHECK  Read demo') -and
                 $clm.Contains('   SKIPPED  xxx') -and $clm.Contains('   FAILED  not completed')) "CLM display: $clm"

    $script:ThemeName = 'default'
    Initialize-Theme
    $script:UseAnsi = $false
    $script:TestWidth = 80
    $sample = {
        Write-StepHeadline -Number 1 -Total 6 -Kind CHECK -Title 'Read demo'
        Write-StepOutcome -Status OK -Proof 'running'
    }
    $plain = "Step 1 of 6  CHECK  Read demo`n   OK    running"
    Assert-Equal (-not [Console]::IsOutputRedirected) (Test-StepConsole) 'real output redirection'
    if ([Console]::IsOutputRedirected) {
        Assert-Equal '' (Get-TestDisplay $sample) 'redirected display'
    }
    function Test-StepConsole { return (-not $script:Redirected) }
    function Get-AnswerWidth { return $script:TestWidth }
    Remove-Item Env:NO_COLOR -ErrorAction SilentlyContinue
    Assert-Equal $plain (Get-TestDisplay $sample) 'Linux spacing with console colors'
    Assert-Equal 'Cyan,Green' ($script:Colors -join ',') 'console colors'
    $labels = Get-TestDisplay {
        Write-StepHeadline 2 6 CHANGE 'Update'
        Write-StepHeadline 3 6 YOU 'Confirm'
        foreach ($status in @('FAILED','SKIPPED','BY YOU','NOT DONE')) { Write-StepOutcome $status 'detail' }
    }
    Assert-Equal 'Yellow,Magenta,Red,Yellow,Magenta,DarkGray' ($script:Colors -join ',') 'kind and outcome colors'
    Assert-True ($labels -notmatch '(?m) $') 'no trailing spaces with colors'
    $script:UseAnsi = $true
    $esc = [char]27
    $colored = Get-TestDisplay $sample
    Assert-True ($colored.Contains("$esc[") -and ($colored -replace '\x1b\[[0-9;]*m','') -ceq $plain) 'themed ANSI'
    $env:NO_COLOR = '1'
    Assert-Equal $plain (Get-TestDisplay $sample) 'NO_COLOR without escapes'
    Assert-Equal 0 $script:Colors.Count 'NO_COLOR without foreground'
    Remove-Item Env:NO_COLOR
    $script:ThemeName = 'mono'
    Initialize-Theme
    Assert-Equal $plain (Get-TestDisplay $sample) 'mono'
    Assert-Equal 0 $script:Colors.Count 'mono without foreground'
    foreach ($status in @('FAILED','SKIPPED','BY YOU','NOT DONE')) {
        Assert-Equal "   $status  demo" (Get-TestDisplay { Write-StepOutcome $status 'demo' }) "$status spacing"
    }
    Assert-Equal 'Step 2 of 3    demo' (Get-TestDisplay { Write-StepHeadline 2 3 '' demo }) 'empty kind'
    Assert-Equal '   OK' (Get-TestDisplay { Write-StepOutcome OK '   ' }) 'empty proof'
    $unsafe = "safe$esc[2J$esc]0;hidden$([char]7)$([char]0x202e)`t text`n here "
    Assert-Equal "Step 1 of 2  YOU  safe text here`n   FAILED  safe text here" (Get-TestDisplay {
        Write-StepHeadline 1 2 YOU $unsafe
        Write-StepOutcome FAILED $unsafe
    }) 'clean before wrapping'

    # H/K. Words, long paths, oversized tokens and aligned continuations.
    foreach ($width in @(80,120)) {
        $script:TestWidth = $width
        $prefix = 'Step 2 of 6  CHANGE  '
        $room = $width - $prefix.Length
        $path = 'C:\demo\2026-1\backup-' + ('x' * ($room - 26)) + '.bin'
        $lines = (Get-TestDisplay { Write-StepHeadline 2 6 CHANGE "Saved backup $path" }) -split "`n"
        Assert-Equal ($prefix + 'Saved backup') $lines[0] "move whole path at $width"
        Assert-Equal ((' ' * $prefix.Length) + $path) $lines[1] "path aligns at $width"
        $long = $path + $path + $path
        $lines = (Get-TestDisplay { Write-StepOutcome FAILED "Saved $long" }) -split "`n"
        Assert-Equal '   FAILED  Saved' $lines[0] "oversize starts on new line at $width"
        Assert-Equal $width $lines[1].Length "hard split at $width"
        Assert-Equal $long (($lines[1..3] -replace '^ {11}','') -join '') "recover oversize path at $width"
        $body = ('Check wide ' + [char]0x4e2d + ' words ') * 24
        $lines = (Get-TestDisplay { Write-StepOutcome OK $body }) -split "`n"
        Assert-True (-not @($lines | Where-Object { (Get-AnswerDisplayWidth $_) -gt $width -or $_ -match ' $' }).Count) "display width $width"
        Assert-Equal $body.Trim() (($lines -replace '^   OK    |^ {9}','') -join ' ') "lossless proof at $width"
    }
    $script:TestWidth = 0
    Assert-Equal 80 ((Get-TestDisplay { Write-StepOutcome OK ('x' * 100) }) -split "`n")[0].Length 'unknown width'
    $script:TestWidth = 80

    # G/J/X. Only plan observations are summarized, never the supplied display text.
    Assert-Equal 'Done.' (Get-StepProof 'Done (evidence obs-001) (obs-002, obs-003) .') 'observation groups'
    Assert-Equal 'Full (100% use); no space.' (Get-StepProof 'Full (100% use) per obs-001; no space.') 'punctuation'
    Assert-Equal 'Done, verified.' (Get-StepProof 'Done [see obs-001], verified by obs-002.') 'brackets'
    foreach ($word in 'evidence see per from in via by of'.Split(' ')) {
        Assert-Equal 'Verified.' (Get-StepProof "Verified $word obs-001.") "remove $word"
    }
    Assert-Equal 'Used 2.5 GB. OK!' (Get-StepProof 'Used 2.5 GB. OK! More detail here.' 22) 'keep complete sentences'
    Assert-Equal 'OK?' (Get-StepProof 'OK? More here.' 3) 'sentence at limit'
    Assert-Equal ('Only part' + [char]0x2026) (Get-StepProof 'Only part fits here. Next.' 11) 'word boundary'
    $secret = 'z' * 64
    Assert-Equal 'DEMO_TOKEN=[REDACTED]' (Get-StepProof "DEMO_TOKEN=$secret" 25) 'redact before cutting'

    foreach ($mode in @('Quiet','ResultPath','Worker','Redirected')) {
        $old = Get-Variable $mode -Scope Script -ValueOnly -ErrorAction SilentlyContinue
        try {
            Set-Variable $mode -Scope Script -Value 'test'
            Assert-Equal '' (Get-TestDisplay $sample) "$mode silent"
        } finally { Set-Variable $mode -Scope Script -Value $old }
        Assert-Equal $plain (Get-TestDisplay $sample) "display returns after $mode"
    }

    # The real plan, evidence, approval and retry paths. No child process for batch reads.
    function Start-HostCommandProcess {
        param($Command, $LenientErrors)
        return @{ Finished=$true; Result=(Invoke-HostCommand $Command) }
    }
    function Receive-HostCommandProcess { param($Handle) return @{Completed=$true; Result=$Handle.Result} }
    $script:Auto = $true
    $script:UseJsonMode = $true
    $script:NonInteractive = $false
    $script:ReadOnly = $false
    $script:Race = $false
    $script:FullLang = $true
    $script:ObsChars = 3000
    $plan = '{"action":"plan","requires_host":true,"steps":[{"id":"a","description":"Read demo"},{"id":"b","description":"Change app.conf"}]}'
    $read = '{"action":"run","command":"Get-Date","step_id":"a"}'
    $change = '{"action":"run","command":"Set-Content app.conf new","step_id":"b"}'
    $verify = '{"action":"run","command":"Get-Content app.conf","expect_contains":"mode=new","step_id":"b"}'
    $finish = '{"action":"finish","message":"Finished."}'
    $ok = @{StdOut="`nready (obs-002).`nmore"; ExitCode=0}
    $changed = @{StdOut=''; ExitCode=0}
    $verified = @{StdOut='mode=new'; ExitCode=0}
    $failed = @{StdOut=''; StdErr='error'; ExitCode=1}
    $shown = Invoke-DisplayLoop @($plan,$read,$change,$verify,$finish) @($ok,$changed,$verified)
    Assert-True ($script:Loop.ExitCode -eq 0 -and $shown -match '(?s)Step 1 of 2  CHECK  Read demo.*Get-Date.*   OK    ready\..*Step 2 of 2  CHANGE  Change app.conf.*Get-Content.*   OK    mode=new') "read then verify: $shown"
    Assert-True ($shown -notmatch 'Plan v1|obs-002|FAILED' -and [regex]::Matches($shown,'(?m)^Step ').Count -eq 2 -and
                 [regex]::Matches($shown,'(?m)^   OK ').Count -eq 2) 'one pair per step'
    $shown = Invoke-DisplayLoop @($plan,$read,$change,'__ESC__') @($ok,$changed)
    Assert-True ($shown.Contains('   FAILED  change not verified') -and [regex]::Matches($shown,'(?m)^   OK ').Count -eq 1) 'unverified mutation cannot pass'
    $one = '{"action":"plan","requires_host":true,"steps":[{"id":"a","description":"Read demo"}]}'
    $shown = Invoke-DisplayLoop @($one,$read,$finish) @($ok)
    Assert-True ($script:Loop.ExitCode -eq 0 -and $shown.Contains('Plan v1') -and $shown -notmatch '(?m)^Step |^   OK ') 'one step keeps old display'
    $askPlan = $plan.Replace('Read demo','Ask the user for approval')
    $ask = '{"action":"ask","message":"Should I change app.conf?"}'
    $script:ActTestReadHostAnswer = 'no'
    $shown = Invoke-DisplayLoop @($askPlan,$ask) @()
    Assert-True ($shown -match '(?s)Step 1 of 2  YOU  Ask the user for approval.*Should I change.*   FAILED  declined' -and
                 $shown -notmatch '(?m)^   OK |^Step 2') 'answer refused'
    $script:ActTestReadHostAnswer = 'yes'
    $shown = Invoke-DisplayLoop @($askPlan,$ask,$change,$verify,$finish) @($changed,$verified)
    Assert-True ($shown -match '(?s)Step 1 of 2  YOU.*OK    operator answered.*Step 2 of 2  CHANGE.*OK    mode=new') 'answer accepted'
    $reads = $plan.Replace('Change app.conf','Read more')
    $batch = '{"action":"batch","commands":[{"step_id":"a","command":"Get-Date"},{"step_id":"b","command":"Get-Location"}]}'
    $shown = Invoke-DisplayLoop @($reads,$batch,$finish) @($ok,$verified)
    Assert-True ($script:Loop.ExitCode -eq 0 -and $shown -match '(?s)Step 1 of 2.*OK    ready\..*Step 2 of 2.*OK    mode=new') 'batch results in plan order'
    $shown = Invoke-DisplayLoop @($reads,$read,$reads,$batch,$finish) @($failed,$ok,$verified)
    Assert-True ($script:Loop.ExitCode -eq 0 -and $shown -match '(?s)Step 1 of 2.*FAILED  replanned.*Step 1 of 2.*OK    ready\.') 'replan reuses id'

    # The standard scripted executor omits the real stdout echo. Exercise it with fixture data.
    $shown = Get-TestDisplay {
        $script:Replies = @($plan,$read,$change,$verify,$verify,$finish)
        $script:Outputs = @('first proof','','mode=old',"mode=new`nsecond line")
        function Invoke-GenAIChat {
            $reply = $script:Replies[0]
            $script:Replies = @($script:Replies | Select-Object -Skip 1)
            return $reply
        }
        function Invoke-HostCommand {
            param($Command, $LenientErrors, [switch] $DeferSingleLine)
            $result = @{StdOut=$script:Outputs[0]; StdErr=''; ExitCode=0; TimedOut=$false}
            $script:Outputs = @($script:Outputs | Select-Object -Skip 1)
            if ($result.StdOut) { Write-PlanReadOutput $result $DeferSingleLine }
            return $result
        }
        function Write-AuditEvent { return $true }
        function Resolve-Approval { return 'yes' }
        $script:MaxSteps = 6
        Invoke-ActTask 'Check demo'
    }
    Assert-True ($shown.Contains('   OK    first proof') -and [regex]::Matches($shown,'first proof').Count -eq 1) 'short stdout appears once'
    Assert-True ($shown -match '(?s)Step 2 of 2.*mode=old.*mode=new\nsecond line.*OK    change verified') 'failed verification keeps original output before retry'
    Assert-True ([regex]::Matches($shown,'mode=new').Count -eq 1 -and $shown -notmatch 'FAILED') 'no transcript repeated as proof'
} finally {
    $env:ACT_SOURCE_ONLY = $savedSourceOnly
    $env:NO_COLOR = $savedNoColor
}
Write-Host ("test-0704-display.ps1: Passed=" + $script:T0704Pass + " Failed=" + $script:T0704Fail)
if ($script:T0704Fail -gt 0) { exit 1 }
exit 0
