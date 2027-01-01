<#
    test-0702.ps1 - unit tests for ACT - Agentic Command Tool 0.7.2 (act.ps1).
    Covers model precedence, immediate picks, env override notices, fallback on
    403/404/400 (and not on 401/quota/content/network), live-list defaults,
    all three providers, and 0.7.1 automation compatibility.
    No real network calls; runs on Windows PowerShell 5.1 and PowerShell 7.
#>

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$actPath = Join-Path $repoRoot 'act.ps1'

$savedSourceOnly = $env:ACT_SOURCE_ONLY
$savedConfigEnv = $env:ACT_CONFIG
$savedAuditEnv = $env:ACT_AUDIT_LOG
$savedGenAiModel = $env:GENAI_MODEL
$savedAskSageModel = $env:ASKSAGE_MODEL
$savedGenAiBetaModel = $env:GENAI_BETA_MODEL
$savedActPlanModel = $env:ACT_PLAN_MODEL
$savedActWorkerModel = $env:ACT_WORKER_MODEL
$savedActProvider = $env:ACT_PROVIDER
$savedActRace = $env:ACT_RACE
$savedGenAiKey = $env:GENAI_KEY
$savedAskSageKey = $env:ASKSAGE_KEY
$savedGenAiBetaKey = $env:GENAI_BETA_KEY

$env:ACT_SOURCE_ONLY = '1'
. $actPath

$script:T0702Pass = 0
$script:T0702Fail = 0

function Assert-True {
    param($Cond, [string] $Name)
    if ($Cond) { $script:T0702Pass++ }
    else {
        $script:T0702Fail++
        Write-Host ("  FAIL: " + $Name) -ForegroundColor Red
    }
}

function Assert-Equal {
    param($Expected, $Actual, [string] $Name)
    if ($Expected -ceq $Actual) { $script:T0702Pass++ }
    else {
        $script:T0702Fail++
        Write-Host ("  FAIL: " + $Name + " (expected='" + $Expected + "', actual='" + $Actual + "')") -ForegroundColor Red
    }
}

function Clear-ModelEnv {
    Remove-Item Env:GENAI_MODEL -ErrorAction SilentlyContinue
    Remove-Item Env:ASKSAGE_MODEL -ErrorAction SilentlyContinue
    Remove-Item Env:GENAI_BETA_MODEL -ErrorAction SilentlyContinue
    Remove-Item Env:ACT_PLAN_MODEL -ErrorAction SilentlyContinue
    Remove-Item Env:ACT_WORKER_MODEL -ErrorAction SilentlyContinue
    Remove-Item Env:ACT_PROVIDER -ErrorAction SilentlyContinue
    Remove-Item Env:ACT_RACE -ErrorAction SilentlyContinue
    $script:LaunchModel = ''
    $script:LaunchProvider = ''
    $script:PlanModel = ''
    $script:WorkerModel = ''
    $script:WorkerModelExplicit = $false
    $script:RefusedModels = @{}
}

function New-MockHttpError {
    param([int] $StatusCode, [string] $Body, [string] $Message = '')
    if (-not $Message) { $Message = "HTTP $StatusCode error" }
    $ex = New-Object System.Exception $Message
    $resp = [PSCustomObject]@{ StatusCode = $StatusCode; Headers = $null }
    $ex | Add-Member -NotePropertyName 'Response' -NotePropertyValue $resp -Force
    $rec = New-Object System.Management.Automation.ErrorRecord $ex, 'MockHttp', ([System.Management.Automation.ErrorCategory]::ProtocolError), $null
    $rec.ErrorDetails = New-Object System.Management.Automation.ErrorDetails $Body
    return $rec
}

function New-MockChatResponse {
    param([string] $Text)
    return ([PSCustomObject]@{
        choices = @(
            [PSCustomObject]@{
                finish_reason = 'stop'
                message = [PSCustomObject]@{ role = 'assistant'; content = $Text }
            }
        )
    })
}

function Capture-Output {
    param([scriptblock] $Block)
    $sb = New-Object System.Text.StringBuilder
    & $Block 6>&1 *>&1 | ForEach-Object { [void]$sb.AppendLine('' + $_) }
    return $sb.ToString()
}

$tmpRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('act0702-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmpRoot -Force | Out-Null
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

try {
    $env:ACT_AUDIT_LOG = 'off'
    $script:ModelDiscovery = $false
    $script:UseAnsi = $false
    $script:UseColor = $false
    $script:NonInteractive = $false
    $script:Spinner = $false
    $script:ApiRetries = 0
    $script:StreamSetting = '0'
    $script:PseudoEnabled = $true
    $script:Auto = $false
    $script:AuditDisabled = $true
    $script:AuditReady = $false

    # 1. Version
    Assert-Equal '0.7.4' $script:ActVersion 'version is 0.7.4'
    $banner0 = @(Get-BannerLines 80)
    Assert-True ($banner0[0].Text -match '0\.7\.4') 'banner shows version 0.7.4'

    # 2. Exact user case: saved model gemini-3.7-flash, saved plan_model gemini-4-neon,
    #    saved worker_model gemini-4-hydrogen; no GENAI_MODEL, no -Model.
    Clear-ModelEnv
    $cfgUser = Join-Path $tmpRoot 'user-bug.json'
    [System.IO.File]::WriteAllText($cfgUser, '{"version":1,"provider":"genai","providers":{"genai":{"url":"https://api.genai.mil/v1/chat/completions","model":"gemini-3.7-flash","plan_model":"gemini-4-neon","worker_model":"gemini-4-hydrogen"}}}', $utf8NoBom)
    $env:ACT_CONFIG = $cfgUser
    $env:GENAI_KEY = 'fake-test-key'
    Initialize-ActConfig
    Assert-Equal 'gemini-4-hydrogen' $script:GenAiModel 'exact user case: saved worker beats saved model'
    Assert-Equal 'gemini-4-neon' $script:PlanModel 'exact user case: planner stays gemini-4-neon'
    Assert-Equal 'gemini-4-hydrogen' (Get-DefaultWorkerModel) 'exact user case: worker display is hydrogen'
    $bUser = (@(Get-BannerLines 80) | ForEach-Object { $_.Text }) -join "`n"
    Assert-True ($bUser -match 'Planner gemini-4-neon' -and $bUser -match 'Worker gemini-4-hydrogen' -and $bUser -notmatch 'gemini-3\.7-flash') 'exact user case: banner shows true models, no hidden 3.7-flash'

    # Menu pick updates immediately for next step (exact user case task run)
    $qMenu = New-Object System.Collections.Queue
    $qMenu.Enqueue('2')
    $qMenu.Enqueue('2') # pick gemini-4-hydrogen from override list
    Invoke-ModelMenu -ModelsOverride @('gemini-4-neon', 'gemini-4-hydrogen') -NoPersist -PromptReader { param($p) $qMenu.Dequeue() } | Out-Null
    Assert-Equal 'gemini-4-hydrogen' $script:GenAiModel 'menu pick sets live execution model immediately'

    $routeReplies = @(
        '{"action":"plan","requires_host":true,"steps":[{"id":"look","description":"Read probe","verification":"done"}]}'
        '{"action":"run","step_id":"look","command":"Get-Date"}'
        '{"action":"finish","message":"ok"}'
    )
    $outRoute = Capture-Output {
        $script:TestLoopRes = Invoke-ActTaskWithScriptedProvider 'probe' $routeReplies @(@{ StdOut = 'ok'; StdErr = ''; ExitCode = 0 })
    }
    Assert-Equal 'gemini-4-neon' $script:TestLoopRes.ModelsUsed[0] 'exact user case: planning runs on neon'
    Assert-Equal 'gemini-4-hydrogen' $script:TestLoopRes.ModelsUsed[1] 'exact user case: step runs on hydrogen'
    Assert-Equal 'gemini-4-hydrogen' $script:TestLoopRes.ModelsUsed[2] 'exact user case: finish runs on hydrogen'
    Assert-True ($outRoute -match '\(planning on gemini-4-neon; executing on gemini-4-hydrogen\)') 'exact user case: announcement shows true models'
    Assert-True ($outRoute -notmatch 'gemini-3\.7-flash') 'exact user case: no hidden 3.7-flash in output'

    # 3. Immediate effect in :worker, :planmodel, :model, :setup and :worker off order
    $cfgImmed = Join-Path $tmpRoot 'immed.json'
    [System.IO.File]::WriteAllText($cfgImmed, '{"version":1,"provider":"genai","providers":{"genai":{"url":"https://api.genai.mil/v1/chat/completions","model":"old-saved-model","plan_model":"plan-a","worker_model":"worker-a"}}}', $utf8NoBom)
    $env:ACT_CONFIG = $cfgImmed
    Clear-ModelEnv
    Initialize-ActConfig
    [void](Invoke-ReplCommand ':worker worker-b' 6>$null)
    Assert-Equal 'worker-b' $script:GenAiModel ':worker takes effect immediately'
    [void](Invoke-ReplCommand ':planmodel plan-b' 6>$null)
    Assert-Equal 'plan-b' $script:PlanModel ':planmodel takes effect immediately'
    $qM = New-Object System.Collections.Queue
    $qM.Enqueue('2'); $qM.Enqueue('worker-c')
    Invoke-ModelMenu -ModelsOverride @('plan-b', 'worker-c') -NoLiveModels -PromptReader { param($p) $qM.Dequeue() } 6>$null
    Assert-Equal 'worker-c' $script:GenAiModel ':model choice 2 takes effect immediately'
    $qS = New-Object System.Collections.Queue
    $qS.Enqueue(''); $qS.Enqueue('n'); $qS.Enqueue('plan-d'); $qS.Enqueue('worker-d')
    Invoke-Setup -ModelsOverride @('plan-d', 'worker-d') -NoLiveModels -NoProbe -NoPersist -SecretReader { param($p) '' } -PromptReader { param($p) $qS.Dequeue() } 6>$null
    Assert-Equal 'plan-d' $script:PlanModel ':setup updates planner immediately'
    Assert-Equal 'worker-d' $script:GenAiModel ':setup updates execution model immediately'

    # :worker off returns to next in order: saved model (when no flag/env)
    [void](Invoke-ReplCommand ':worker off' 6>$null)
    Assert-Equal 'old-saved-model' $script:GenAiModel ':worker off falls back to saved model'

    # :worker off with GENAI_MODEL set returns to GENAI_MODEL
    $env:GENAI_MODEL = 'env-m'
    [void](Invoke-ReplCommand ':worker session-w' 6>$null)
    Assert-Equal 'session-w' $script:GenAiModel 'session pick overrides GENAI_MODEL immediately'
    [void](Invoke-ReplCommand ':worker off' 6>$null)
    Assert-Equal 'env-m' $script:GenAiModel ':worker off returns to GENAI_MODEL when set'
    Remove-Item Env:GENAI_MODEL -ErrorAction SilentlyContinue

    # 4. Precedence with -Model flag and :model / :status label
    Clear-ModelEnv
    $env:ACT_CONFIG = $cfgUser
    $env:GENAI_MODEL = 'env-ignored-by-flag'
    $script:LaunchModel = 'cli-flag-model'
    Initialize-ActConfig
    Assert-Equal 'cli-flag-model' $script:GenAiModel '-Model flag beats env and saved worker'
    $statusFlag = Capture-Output { Show-SessionStatus }
    Assert-True ($statusFlag -match 'Worker model  cli-flag-model  \(from -Model flag\)') ':status names -Model flag'
    $menuFlag = Capture-Output { Invoke-ModelMenu -NoLiveModels -NoPersist -PromptReader { param($p) 'q' } }
    Assert-True ($menuFlag -match 'Worker model  cli-flag-model  \(from -Model flag\)') ':model names -Model flag'

    # 5. GENAI_MODEL set -> :setup -> restart
    Clear-ModelEnv
    $cfgRestart = Join-Path $tmpRoot 'restart.json'
    [System.IO.File]::WriteAllText($cfgRestart, '{"version":1,"provider":"genai","providers":{"genai":{"url":"https://api.genai.mil/v1/chat/completions","model":"gemini-3.7-flash"}}}', $utf8NoBom)
    $env:ACT_CONFIG = $cfgRestart
    $env:GENAI_MODEL = 'gemini-3.7-flash'
    $env:GENAI_KEY = 'fake-test-key'
    Initialize-ActConfig
    Assert-Equal 'gemini-3.7-flash' $script:GenAiModel 'startup uses GENAI_MODEL'
    $statusEnv = Capture-Output { Show-SessionStatus }
    Assert-True ($statusEnv -match 'Worker model  gemini-3\.7-flash  \(from GENAI_MODEL in your environment\)') ':status shows exact env notice'
    $menuEnv = Capture-Output { Invoke-ModelMenu -NoLiveModels -NoPersist -PromptReader { param($p) 'q' } }
    Assert-True ($menuEnv -match 'Worker model  gemini-3\.7-flash  \(from GENAI_MODEL in your environment\)') ':model shows exact env notice'

    $qRestart = New-Object System.Collections.Queue
    $qRestart.Enqueue(''); $qRestart.Enqueue('n'); $qRestart.Enqueue('1'); $qRestart.Enqueue('2')
    $setupWarnOut = Capture-Output {
        Invoke-Setup -ModelsOverride @('gemini-4-neon', 'gemini-4-hydrogen') -NoProbe -SecretReader { param($p) '' } -PromptReader { param($p) $qRestart.Dequeue() }
    }
    Assert-Equal 'gemini-4-hydrogen' $script:GenAiModel 'after :setup steps use picked hydrogen in session'
    Assert-True ($setupWarnOut -match 'GENAI_MODEL=gemini-3\.7-flash is set in your environment and will be used again at the next start\. Remove it from your shell profile to keep this choice\.') ':setup prints exact yellow env warning'

    # Restart with GENAI_MODEL still set -> GENAI_MODEL wins again
    Initialize-ActConfig
    Assert-Equal 'gemini-3.7-flash' $script:GenAiModel 'restart with GENAI_MODEL set still uses GENAI_MODEL'
    Assert-Equal 'gemini-4-hydrogen' $script:Providers['genai'].SavedWorkerModel 'saved worker preserved across restart'

    # Restart with GENAI_MODEL removed -> saved worker wins
    Remove-Item Env:GENAI_MODEL -ErrorAction SilentlyContinue
    Initialize-ActConfig
    Assert-Equal 'gemini-4-hydrogen' $script:GenAiModel 'restart without GENAI_MODEL uses saved worker'

    # 6. Each provider uses its real env variable name
    $providerSpecs = @(
        @{ Key = 'genai';      Env = 'GENAI_MODEL';      Val = 'env-genai-m'; KeyEnv = 'GENAI_KEY' }
        @{ Key = 'asksage';    Env = 'ASKSAGE_MODEL';    Val = 'env-ask-m';   KeyEnv = 'ASKSAGE_KEY' }
        @{ Key = 'genai-beta'; Env = 'GENAI_BETA_MODEL'; Val = 'env-beta-m';  KeyEnv = 'GENAI_BETA_KEY' }
    )
    foreach ($ps in $providerSpecs) {
        Clear-ModelEnv
        $env:ACT_PROVIDER = $ps.Key
        $env:ACT_CONFIG = Join-Path $tmpRoot ('prov-' + $ps.Key + '.json')
        Set-Item -Path ('Env:' + $ps.Env) -Value $ps.Val
        Set-Item -Path ('Env:' + $ps.KeyEnv) -Value 'fake-key'
        Initialize-ActConfig
        Assert-Equal $ps.Val $script:GenAiModel ("provider $($ps.Key) uses $($ps.Env)")
        $stOut = Capture-Output { Show-SessionStatus }
        $mnOut = Capture-Output { Invoke-ModelMenu -NoLiveModels -NoPersist -PromptReader { param($p) 'q' } }
        $expectedLabel = 'Worker model  ' + $ps.Val + '  (from ' + $ps.Env + ' in your environment)'
        Assert-True ($stOut.Contains($expectedLabel)) ("provider $($ps.Key) :status names $($ps.Env)")
        Assert-True ($mnOut.Contains($expectedLabel)) ("provider $($ps.Key) :model names $($ps.Env)")
        $warnOut = Capture-Output { Invoke-ReplCommand ':worker picked-x' }
        $expectedWarn = $ps.Env + '=' + $ps.Val + ' is set in your environment and will be used again at the next start. Remove it from your shell profile to keep this choice.'
        Assert-True ($warnOut.Contains($expectedWarn)) ("provider $($ps.Key) pick warns with $($ps.Env)")
    }
    Clear-ModelEnv

    # 7. Fallback tests (mocked Invoke-ProviderRequestWithRetry)
    $origInvoke = ${function:Invoke-ProviderRequestWithRetry}
    try {
        $script:MockHandler = $null
        $script:MockCalls = New-Object System.Collections.ArrayList
        function Invoke-ProviderRequestWithRetry {
            param([string] $Uri, [hashtable] $Headers, [string] $Body, [int] $TimeoutSec, [switch] $Stream)
            $parsed = $Body | ConvertFrom-Json
            [void]$script:MockCalls.Add('' + $parsed.model)
            return (& $script:MockHandler ('' + $parsed.model))
        }

        # 7a. 403 no access -> saved worker fallback + remembered for next turn
        $cfgFb = Join-Path $tmpRoot 'fb.json'
        [System.IO.File]::WriteAllText($cfgFb, '{"version":1,"provider":"genai","providers":{"genai":{"url":"https://api.genai.mil/v1/chat/completions","model":"gemini-3.7-flash","plan_model":"gemini-4-neon","worker_model":"gemini-4-hydrogen"}}}', $utf8NoBom)
        $env:ACT_CONFIG = $cfgFb
        $env:GENAI_MODEL = 'gemini-3.7-flash'
        $env:GENAI_KEY = 'fake-key'
        $script:NonInteractive = $false
        Initialize-ActConfig
        $script:ApiFormatForced = 'openai'
        $script:StreamSetting = '0'
        $script:ToolsMode = $false
        $script:ApiRetries = 0
        $script:MockCalls.Clear()
        $script:MockHandler = {
            param($m)
            if ($m -eq 'gemini-3.7-flash') {
                throw (New-MockHttpError 403 '{"error":{"message":"Your team does not have access to this model"}}')
            }
            return (New-MockChatResponse ('{"action":"finish","message":"ok from ' + $m + '"}'))
        }
        $fbOut = Capture-Output {
            $script:FbReply = Invoke-GenAIChat @(@{ role = 'user'; content = 'hi' })
        }
        Assert-True ($script:FbReply -match 'ok from gemini-4-hydrogen') '403 fallback succeeds on saved worker'
        Assert-Equal 'gemini-3.7-flash,gemini-4-hydrogen' ($script:MockCalls -join ',') '403 fallback tried env model then saved worker'
        Assert-True ($fbOut -match 'gemini-3\.7-flash is not available to your key; using gemini-4-hydrogen\.') '403 fallback prints exact yellow line'

        # Subsequent turn skips refused model without calling it again
        $script:MockCalls.Clear()
        $fbOut2 = Capture-Output {
            $script:FbReply2 = Invoke-GenAIChat @(@{ role = 'user'; content = 'hi again' })
        }
        Assert-Equal 'gemini-4-hydrogen' ($script:MockCalls -join ',') 'refused model remembered for session'
        Assert-True ($fbOut2 -notmatch 'not available to your key') 'already-refused model does not repeat warning'

        # Fallback never changes approvals, grading, redaction, or pseudonymization
        Assert-Equal $false $script:Auto 'fallback leaves auto/approvals unchanged'
        Assert-Equal $true $script:PseudoEnabled 'fallback leaves pseudonymization unchanged'
        Assert-True ((Protect-Secrets 'password: CANARY') -notmatch 'CANARY') 'fallback leaves redaction unchanged'
        Assert-Equal 'danger' (Get-RiskTier 'Remove-Item C:\data -Recurse -Force').Tier 'fallback leaves grading unchanged'

        # 7b. 404 unknown model -> falls back to worker then planner
        $script:RefusedModels = @{}
        $script:MockCalls.Clear()
        $script:MockHandler = {
            param($m)
            if ($m -eq 'gemini-3.7-flash') { throw (New-MockHttpError 404 '{"error":{"message":"model gemini-3.7-flash not found"}}') }
            if ($m -eq 'gemini-4-hydrogen') { throw (New-MockHttpError 400 '{"error":{"message":"unknown model gemini-4-hydrogen"}}') }
            return (New-MockChatResponse ('{"action":"finish","message":"ok from ' + $m + '"}'))
        }
        $fbOut3 = Capture-Output {
            $script:FbReply3 = Invoke-GenAIChat @(@{ role = 'user'; content = 'hi' })
        }
        Assert-True ($script:FbReply3 -match 'ok from gemini-4-neon') '404 then 400 falls back to planner'
        Assert-Equal 'gemini-3.7-flash,gemini-4-hydrogen,gemini-4-neon' ($script:MockCalls -join ',') 'fallback order: env -> worker -> planner'

        # 7c. 401 does NOT fall back
        $script:RefusedModels = @{}
        $script:MockCalls.Clear()
        $script:MockHandler = {
            param($m)
            throw (New-MockHttpError 401 '{"error":{"message":"Invalid API key"}}')
        }
        $r401 = Invoke-GenAIChat @(@{ role = 'user'; content = 'hi' }) 6>$null
        Assert-True ($null -eq $r401) '401 returns null'
        Assert-Equal 'gemini-3.7-flash' ($script:MockCalls -join ',') '401 does NOT fall back'
        Assert-True (-not (Test-ModelRefused 'gemini-3.7-flash')) '401 does NOT mark model refused'

        # 7d. 429 quota does NOT fall back
        $script:RefusedModels = @{}
        $script:MockCalls.Clear()
        $script:MockHandler = {
            param($m)
            throw (New-MockHttpError 429 '{"error":{"message":"insufficient_quota"}}')
        }
        $r429 = Invoke-GenAIChat @(@{ role = 'user'; content = 'hi' }) 6>$null
        Assert-True ($null -eq $r429) '429 returns null'
        Assert-Equal 'gemini-3.7-flash' ($script:MockCalls -join ',') '429 quota does NOT fall back'

        # 7e. Network error does NOT fall back
        $script:RefusedModels = @{}
        $script:MockCalls.Clear()
        $script:MockHandler = {
            param($m)
            throw (New-Object System.Exception 'The operation has timed out')
        }
        $rNet = Invoke-GenAIChat @(@{ role = 'user'; content = 'hi' }) 6>$null
        Assert-True ($null -eq $rNet) 'network timeout returns null'
        Assert-Equal 'gemini-3.7-flash' ($script:MockCalls -join ',') 'network error does NOT fall back'

        # 7f. Bare 404 page does NOT count as unknown model
        Assert-True (-not (Test-ModelUnavailableError -Code 404 -BodyText '<html>Not Found</html>' -Model 'gemini-3.7-flash')) 'bare 404 HTML is not unknown model'
        Assert-True (-not (Test-ModelUnavailableError -Code 403 -BodyText '{"error":{"message":"invalid api key"}}' -Model 'gemini-3.7-flash')) '403 bad key is not model unavailable'
        Assert-True (-not (Test-ModelUnavailableError -Code 400 -BodyText '{"error":{"message":"content_filter triggered"}}' -Model 'gemini-3.7-flash')) '400 content filter is not model unavailable'

        # 7g. All refused -> error names model, origin, and :model
        $script:RefusedModels = @{}
        $script:MockCalls.Clear()
        $script:MockHandler = {
            param($m)
            throw (New-MockHttpError 403 '{"error":{"message":"Your team does not have access to this model"}}')
        }
        $allOut = Capture-Output {
            $script:AllR = Invoke-GenAIChat @(@{ role = 'user'; content = 'hi' })
        }
        Assert-True ($null -eq $script:AllR) 'all refused returns null'
        Assert-True ($allOut -match 'gemini-3\.7-flash' -and $allOut -match 'GENAI_MODEL in your environment' -and $allOut -match ':model') 'all refused error names model, origin, and :model'

        # 7h. Non-interactive with NO saved roles does NOT fall back
        Clear-ModelEnv
        $cfgAuto = Join-Path $tmpRoot 'auto-noroles.json'
        [System.IO.File]::WriteAllText($cfgAuto, '{"version":1,"provider":"genai","providers":{"genai":{"url":"https://api.genai.mil/v1/chat/completions","model":"auto-m"}}}', $utf8NoBom)
        $env:ACT_CONFIG = $cfgAuto
        $env:GENAI_KEY = 'fake-key'
        $env:ACT_PLAN_MODEL = 'auto-plan'
        $env:ACT_WORKER_MODEL = 'auto-worker'
        $env:ACT_RACE = '1'
        $script:NonInteractive = $true
        Initialize-ActConfig
        $script:ApiFormatForced = 'openai'
        $script:StreamSetting = '0'
        $script:ToolsMode = $false
        $script:ApiRetries = 0
        Assert-Equal 'auto-m' $script:GenAiModel 'automation no saved roles: step model unchanged'
        Assert-Equal 'auto-plan' $script:PlanModel 'automation no saved roles: ACT_PLAN_MODEL preserved'
        Assert-Equal 'auto-worker' $script:WorkerModel 'automation no saved roles: ACT_WORKER_MODEL preserved'
        Assert-True $script:Race 'automation no saved roles: race preserved'
        $script:MockCalls.Clear()
        $script:MockHandler = {
            param($m)
            throw (New-MockHttpError 403 '{"error":{"message":"Your team does not have access to this model"}}')
        }
        $rAuto = Invoke-GenAIChat @(@{ role = 'user'; content = 'hi' }) 6>$null
        Assert-True ($null -eq $rAuto) 'automation no saved roles returns null on 403'
        Assert-Equal 'auto-m' ($script:MockCalls -join ',') 'automation no saved roles does NOT fall back'
        $script:NonInteractive = $false
        $script:ApiFormatForced = ''
    } finally {
        Set-Item -Path function:Invoke-ProviderRequestWithRetry -Value $origInvoke
    }

    # 8. Live pick list never offers unavailable old model as default
    $liveModels = @('gemini-4-neon', 'gemini-4-hydrogen')
    Assert-Equal 'gemini-4-neon' (Select-DefaultPlannerModel -Models $liveModels -CurrentModel 'gemini-3.7-flash' -SavedModel 'gemini-3.7-flash' -IsLive) 'live planner default skips unavailable old model'
    Assert-Equal 'gemini-4-hydrogen' (Select-DefaultWorkerModel -Models $liveModels -PlannerModel 'gemini-4-neon' -CurrentWorker 'gemini-3.7-flash' -IsLive) 'live worker default skips unavailable old model'
    $pickedDefault = Select-ModelFromList -Title 'Worker' -Models $liveModels -DefaultModel 'gemini-3.7-flash' -IsLive -PromptReader { param($p) '' } 6>$null
    Assert-Equal 'gemini-4-neon' $pickedDefault 'Select-ModelFromList -IsLive replaces unavailable default'

    Clear-ModelEnv
    $script:Providers['genai'].SavedPlanModel = 'gemini-3.7-flash'
    $script:Providers['genai'].SavedWorkerModel = 'gemini-3.7-flash'
    $script:Providers['genai'].Models = $liveModels
    $script:Providers['genai'].ModelsLive = $true
    $script:PlanModel = 'gemini-3.7-flash'
    $script:WorkerModel = 'gemini-3.7-flash'
    $script:WorkerModelExplicit = $true
    $qLive = New-Object System.Collections.Queue
    $qLive.Enqueue(''); $qLive.Enqueue('n'); $qLive.Enqueue(''); $qLive.Enqueue('')
    Invoke-Setup -ModelsOverride $liveModels -NoLiveModels -NoProbe -NoPersist -SecretReader { param($p) '' } -PromptReader { param($p) $qLive.Dequeue() } 6>$null
    Assert-Equal 'gemini-4-neon' $script:PlanModel 'Invoke-Setup with live list skips unavailable saved planner'
    Assert-Equal 'gemini-4-hydrogen' $script:WorkerModel 'Invoke-Setup with live list skips unavailable saved worker'

    # 9. Digits-only model IDs rejected everywhere and ignored when already saved
    # 9a. List not loaded + "6" in Select-ModelFromList
    $qNoList = New-Object System.Collections.Queue
    $qNoList.Enqueue('6')
    $qNoList.Enqueue('gemini-4-hydrogen')
    $noListOut = Capture-Output {
        $script:NoListPicked = Select-ModelFromList -Title 'Planner model' -Models @() -DefaultModel 'gemini-4-neon' -PromptReader { param($p) $qNoList.Dequeue() }
    }
    Assert-Equal 'gemini-4-hydrogen' $script:NoListPicked 'list not loaded: "6" rejected, next valid model accepted'
    Assert-True ($noListOut -match 'The model list did not load, so numbers do not work here\. Type the full model name, or press Enter to keep gemini-4-neon\.') 'list not loaded: exact warning shown'
    # Enter default is never digits-only (empty list)
    $noListDefOut = Capture-Output {
        $script:NoListDef = Select-ModelFromList -Title 'Planner model' -Models @() -DefaultModel '6' -PromptReader { param($p) '' }
    }
    Assert-Equal '' $script:NoListDef 'list not loaded: Enter default is never digits-only'

    # 9b. Out of range number (and overflow digits) in Select-ModelFromList
    $qOor = New-Object System.Collections.Queue
    $qOor.Enqueue('6')
    $qOor.Enqueue('999999999999999999')
    $qOor.Enqueue('2')
    $oorOut = Capture-Output {
        $script:OorPicked = Select-ModelFromList -Title 'Worker model' -Models @('gemini-4-neon', 'gemini-4-hydrogen') -DefaultModel '6' -IsLive -PromptReader { param($p) $qOor.Dequeue() }
    }
    Assert-Equal 'gemini-4-hydrogen' $script:OorPicked 'out of range: "6" and overflow rejected, valid "2" accepted'
    Assert-True ($oorOut -match 'Choose a listed number or type the model name\.') 'out of range: exact warning shown'
    Assert-Equal 'gemini-4-neon' (Select-DefaultPlannerModel -Models @('gemini-4-neon', 'gemini-4-hydrogen') -CurrentModel '6' -SavedModel '6') 'planner default never digits-only'
    Assert-Equal 'gemini-4-hydrogen' (Select-DefaultWorkerModel -Models @('gemini-4-neon', 'gemini-4-hydrogen') -PlannerModel '6' -CurrentWorker '6') 'worker default never digits-only'
    Assert-Equal '' (Select-DefaultWorkerModel -Models @() -PlannerModel '6' -CurrentWorker '6') 'worker default never digits-only when list empty'

    # 9c. Select-Model (interactive model picker): out of range, (custom) digits, no list
    $script:Providers['genai'].Models = @('gemini-4-neon', 'gemini-4-hydrogen')
    $script:Providers['genai'].ModelsLive = $true
    $script:GenAiModel = '6'
    $qSm = New-Object System.Collections.Queue
    $qSm.Enqueue('6')
    $qSm.Enqueue('3') # (custom)
    $qSm.Enqueue('6') # rejected inside custom
    $qSm.Enqueue('gemini-4-neon')
    $smOut = Capture-Output {
        $script:SmPicked = Select-Model -PromptReader { param($p) $qSm.Dequeue() }
    }
    Assert-Equal 'gemini-4-neon' $script:SmPicked 'Select-Model: rejects out-of-range and digits-only custom id'
    Assert-True ($smOut -match 'Choose a listed number or type the model name\.') 'Select-Model: warns on out-of-range/digits-only'

    $script:Providers['genai'].Models = @()
    $script:Providers['genai'].ModelsLive = $false
    $script:GenAiModel = 'gemini-4-neon'
    $qSmEmpty = New-Object System.Collections.Queue
    $qSmEmpty.Enqueue('6')
    $qSmEmpty.Enqueue('gemini-4-hydrogen')
    $smEmptyOut = Capture-Output {
        $script:SmEmptyPicked = Select-Model -PromptReader { param($p) $qSmEmpty.Dequeue() }
    }
    Assert-Equal 'gemini-4-hydrogen' $script:SmEmptyPicked 'Select-Model without list: rejects "6" and accepts typed model'
    Assert-True ($smEmptyOut -match 'The model list did not load, so numbers do not work here\.') 'Select-Model without list: warns properly'

    # 9d. :setup with list not loaded rejects "6" and accepts valid model name
    Clear-ModelEnv
    $qSetup6 = New-Object System.Collections.Queue
    $qSetup6.Enqueue(''); $qSetup6.Enqueue('n')
    $qSetup6.Enqueue('6'); $qSetup6.Enqueue('gemini-4-neon')
    $qSetup6.Enqueue('6'); $qSetup6.Enqueue('gemini-4-hydrogen')
    $setup6Out = Capture-Output {
        Invoke-Setup -ModelsOverride @() -NoLiveModels -NoProbe -NoPersist -SecretReader { param($p) '' } -PromptReader { param($p) $qSetup6.Dequeue() }
    }
    Assert-Equal 'gemini-4-neon' $script:PlanModel ':setup without list rejects "6" for planner'
    Assert-Equal 'gemini-4-hydrogen' $script:GenAiModel ':setup without list rejects "6" for worker'
    Assert-True ($setup6Out -match 'The model list did not load, so numbers do not work here\.') ':setup without list shows no-list warning'

    # 9e. Saved model "6" with neon/hydrogen saved -> steps run on hydrogen, config NOT rewritten
    Clear-ModelEnv
    $cfgSixRoles = Join-Path $tmpRoot 'saved-6-roles.json'
    $cfgSixRolesRaw = '{"version":1,"provider":"genai","providers":{"genai":{"url":"https://api.genai.mil/v1/chat/completions","model":"6","plan_model":"gemini-4-neon","worker_model":"gemini-4-hydrogen"}}}'
    [System.IO.File]::WriteAllText($cfgSixRoles, $cfgSixRolesRaw, $utf8NoBom)
    $env:ACT_CONFIG = $cfgSixRoles
    $env:GENAI_KEY = 'fake-test-key'
    $script:NonInteractive = $false
    $sixRolesOut = Capture-Output { Initialize-ActConfig }
    Assert-Equal 'gemini-4-hydrogen' $script:GenAiModel 'saved model "6" with neon/hydrogen: execution model is hydrogen'
    Assert-Equal 'gemini-4-neon' $script:PlanModel 'saved model "6" with neon/hydrogen: planner is neon'
    Assert-Equal 1 (@($sixRolesOut -split "`r?`n" | Where-Object { $_ -match '6' -and $_ -match ':setup' }).Count) 'saved model "6" prints ONE yellow warning naming 6 and :setup'
    Assert-Equal $cfgSixRolesRaw ([System.IO.File]::ReadAllText($cfgSixRoles, $utf8NoBom)) 'saved model "6": config file not rewritten automatically'
    $sixRouteReplies = @(
        '{"action":"plan","requires_host":true,"steps":[{"id":"look","description":"Read probe","verification":"done"}]}'
        '{"action":"run","step_id":"look","command":"Get-Date"}'
        '{"action":"finish","message":"ok"}'
    )
    $null = Capture-Output {
        $script:SixLoopRes = Invoke-ActTaskWithScriptedProvider 'probe' $sixRouteReplies @(@{ StdOut = 'ok'; StdErr = ''; ExitCode = 0 })
    }
    Assert-Equal 'gemini-4-neon' $script:SixLoopRes.ModelsUsed[0] 'saved model "6" with neon/hydrogen: planning runs on neon'
    Assert-Equal 'gemini-4-hydrogen' $script:SixLoopRes.ModelsUsed[1] 'saved model "6" with neon/hydrogen: step runs on hydrogen'

    # 9f. Saved model "6" alone -> default, one warning, config NOT rewritten
    Clear-ModelEnv
    $cfgSixAlone = Join-Path $tmpRoot 'saved-6-alone.json'
    $cfgSixAloneRaw = '{"version":1,"provider":"genai","providers":{"genai":{"url":"https://api.genai.mil/v1/chat/completions","model":"6"}}}'
    [System.IO.File]::WriteAllText($cfgSixAlone, $cfgSixAloneRaw, $utf8NoBom)
    $env:ACT_CONFIG = $cfgSixAlone
    $env:GENAI_KEY = 'fake-test-key'
    $sixAloneOut = Capture-Output { Initialize-ActConfig }
    Assert-Equal 'gemini-3.1-pro-preview' $script:GenAiModel 'saved "6" alone falls back to default'
    Assert-Equal '' $script:Providers['genai'].SavedModel 'saved "6" alone ignored in SavedModel'
    Assert-Equal 1 (@($sixAloneOut -split "`r?`n" | Where-Object { $_ -match '6' -and $_ -match ':setup' }).Count) 'saved "6" alone prints one warning naming 6 and :setup'
    Assert-Equal $cfgSixAloneRaw ([System.IO.File]::ReadAllText($cfgSixAlone, $utf8NoBom)) 'saved "6" alone: config file not rewritten automatically'

    # 9g. Saved plan_model/worker_model "6" (non-interactive) -> same ignore rule, no prompt, config untouched
    Clear-ModelEnv
    $cfgSixAll = Join-Path $tmpRoot 'saved-6-all.json'
    $cfgSixAllRaw = '{"version":1,"provider":"genai","providers":{"genai":{"url":"https://api.genai.mil/v1/chat/completions","model":"6","plan_model":"6","worker_model":"6"}}}'
    [System.IO.File]::WriteAllText($cfgSixAll, $cfgSixAllRaw, $utf8NoBom)
    $env:ACT_CONFIG = $cfgSixAll
    $env:GENAI_KEY = 'fake-test-key'
    $script:NonInteractive = $true
    $sixAllOut = Capture-Output { Initialize-ActConfig }
    Assert-Equal 'gemini-3.1-pro-preview' $script:GenAiModel 'non-interactive saved "6" all: execution falls back to default'
    Assert-Equal '' $script:PlanModel 'non-interactive saved "6" all: plan_model ignored'
    Assert-Equal 1 (@($sixAllOut -split "`r?`n" | Where-Object { $_ -match '6' -and $_ -match ':setup' }).Count) 'non-interactive saved "6" all: single warning naming 6 and :setup'
    Assert-Equal $cfgSixAllRaw ([System.IO.File]::ReadAllText($cfgSixAll, $utf8NoBom)) 'non-interactive saved "6" all: config file not rewritten'
    $script:NonInteractive = $false

    # 9h. :worker 6 and :planmodel 6 with and without list (:planmodel 0 stays "off")
    Clear-ModelEnv
    $cfgCmd = Join-Path $tmpRoot 'cmd-6.json'
    $cfgCmdRaw = '{"version":1,"provider":"genai","providers":{"genai":{"url":"https://api.genai.mil/v1/chat/completions","model":"gemini-4-neon","plan_model":"gemini-4-neon","worker_model":"gemini-4-hydrogen"}}}'
    [System.IO.File]::WriteAllText($cfgCmd, $cfgCmdRaw, $utf8NoBom)
    $env:ACT_CONFIG = $cfgCmd
    $env:GENAI_KEY = 'fake-test-key'
    Initialize-ActConfig

    # Without list: :worker 6 and :planmodel 6 refuse and save nothing
    $script:Providers['genai'].Models = @()
    $wNoListOut = Capture-Output { [void](Invoke-ReplCommand ':worker 6') }
    Assert-Equal 'gemini-4-hydrogen' $script:WorkerModel ':worker 6 without list keeps previous worker'
    Assert-Equal 'gemini-4-hydrogen' $script:GenAiModel ':worker 6 without list keeps execution model'
    Assert-True ($wNoListOut -match 'The model list did not load, so numbers do not work here\.') ':worker 6 without list prints no-list warning'
    Assert-Equal $cfgCmdRaw ([System.IO.File]::ReadAllText($cfgCmd, $utf8NoBom)) ':worker 6 without list saves nothing'

    $pNoListOut = Capture-Output { [void](Invoke-ReplCommand ':planmodel 6') }
    Assert-Equal 'gemini-4-neon' $script:PlanModel ':planmodel 6 without list keeps previous planner'
    Assert-True ($pNoListOut -match 'The model list did not load, so numbers do not work here\.') ':planmodel 6 without list prints no-list warning'
    Assert-Equal $cfgCmdRaw ([System.IO.File]::ReadAllText($cfgCmd, $utf8NoBom)) ':planmodel 6 without list saves nothing'

    # With short list (out of range): :worker 6 refuses and saves nothing
    $script:Providers['genai'].Models = @('m1', 'm2', 'm3')
    $wOorOut = Capture-Output { [void](Invoke-ReplCommand ':worker 6') }
    Assert-Equal 'gemini-4-hydrogen' $script:WorkerModel ':worker 6 out of range keeps previous worker'
    Assert-True ($wOorOut -match 'Choose a listed number or type the model name\.') ':worker 6 out of range prints exact warning'
    Assert-Equal $cfgCmdRaw ([System.IO.File]::ReadAllText($cfgCmd, $utf8NoBom)) ':worker 6 out of range saves nothing'

    # With list of 6 models: :worker 6 picks the 6th model and saves it
    $script:Providers['genai'].Models = @('m1', 'm2', 'm3', 'm4', 'm5', 'm6')
    $null = Capture-Output { [void](Invoke-ReplCommand ':worker 6') }
    Assert-Equal 'm6' $script:WorkerModel ':worker 6 with list picks 6th model'
    Assert-Equal 'm6' $script:GenAiModel ':worker 6 with list updates execution model'
    $savedAfterW6 = [System.IO.File]::ReadAllText($cfgCmd, $utf8NoBom) | ConvertFrom-Json
    Assert-Equal 'm6' $savedAfterW6.providers.genai.worker_model ':worker 6 with list persists resolved model id'

    # :planmodel 6 with list picks 6th model; :planmodel 0 stays "off"
    $null = Capture-Output { [void](Invoke-ReplCommand ':planmodel 6') }
    Assert-Equal 'm6' $script:PlanModel ':planmodel 6 with list picks 6th model'
    $p0Out = Capture-Output { [void](Invoke-ReplCommand ':planmodel 0') }
    Assert-Equal '' $script:PlanModel ':planmodel 0 stays off'
    Assert-True ($p0Out -match 'plan model OFF') ':planmodel 0 announces off'
    $script:Providers['genai'].Models = @()
    $p0NoListOut = Capture-Output { [void](Invoke-ReplCommand ':planmodel 0') }
    Assert-Equal '' $script:PlanModel ':planmodel 0 stays off even without list'
    Assert-True ($p0NoListOut -match 'plan model OFF') ':planmodel 0 without list announces off'

    # 10. Gate1 review fixes
    $origInvoke2 = ${function:Invoke-ProviderRequestWithRetry}
    try {
        $script:MockCalls = New-Object System.Collections.ArrayList
        $script:MockHandler = { param($m, $u) return (New-MockChatResponse ('{"action":"finish","message":"ok from ' + $m + '"}')) }
        function Invoke-ProviderRequestWithRetry {
            param([string] $Uri, [hashtable] $Headers, [string] $Body, [int] $TimeoutSec, [switch] $Stream)
            $parsed = $Body | ConvertFrom-Json
            [void]$script:MockCalls.Add('' + $parsed.model)
            return (& $script:MockHandler ('' + $parsed.model) ('' + $Uri))
        }

        # 10a. (P1 #1) No saved roles, live list with hydrogen -> displays match execution model, not suggestion
        Clear-ModelEnv
        $cfgNoRoles = Join-Path $tmpRoot 'g1-noroles.json'
        [System.IO.File]::WriteAllText($cfgNoRoles, '{"version":1,"provider":"genai","providers":{"genai":{"url":"https://api.genai.mil/v1/chat/completions","model":"model-def"}}}', $utf8NoBom)
        $env:ACT_CONFIG = $cfgNoRoles
        $env:GENAI_KEY = 'fake-test-key'
        $script:NonInteractive = $false
        Initialize-ActConfig
        $script:Providers['genai'].Models = @('gemini-4-neon', 'gemini-4-hydrogen')
        $script:Providers['genai'].ModelsLive = $true
        Assert-Equal 'model-def' (Get-DefaultWorkerModel) 'g1 P1#1: Get-DefaultWorkerModel is execution model, not suggested hydrogen'
        $g1Banner = ((Get-BannerLines 80) | ForEach-Object { $_.Text }) -join "`n"
        Assert-True ($g1Banner -match 'Worker model-def') 'g1 P1#1: banner shows execution model'
        $g1Status = Capture-Output { Show-SessionStatus }
        Assert-True ($g1Status -match 'worker model:\s+model-def') 'g1 P1#1: :status shows execution model'
        $g1Menu = Capture-Output { Invoke-ModelMenu -NoLiveModels -NoPersist -PromptReader { param($p) '' } }
        Assert-True ($g1Menu -match '2 Worker model\s+model-def') 'g1 P1#1: :model shows execution model'
        Assert-Equal 'gemini-4-hydrogen' (Select-DefaultWorkerModel -Models @('gemini-4-neon', 'gemini-4-hydrogen') -PlannerModel 'gemini-4-neon' -IsLive) 'g1 P1#1: picker Enter default still suggests hydrogen'

        # 10b. (P1 #2) GENAI_MODEL=neon, saved worker hydrogen -> delegate without model uses neon; named listed model kept
        Clear-ModelEnv
        $cfgEnvW = Join-Path $tmpRoot 'g1-env-worker.json'
        [System.IO.File]::WriteAllText($cfgEnvW, '{"version":1,"provider":"genai","providers":{"genai":{"url":"https://api.genai.mil/v1/chat/completions","model":"gemini-4-neon","plan_model":"gemini-4-neon","worker_model":"gemini-4-hydrogen"}}}', $utf8NoBom)
        $env:ACT_CONFIG = $cfgEnvW
        $env:GENAI_KEY = 'fake-test-key'
        $env:GENAI_MODEL = 'gemini-4-neon'
        $script:NonInteractive = $false
        Initialize-ActConfig
        $script:ModelDiscovery = $false
        $script:ApiFormatForced = 'openai'
        $script:StreamSetting = '0'
        $script:ToolsMode = $false
        $script:ApiRetries = 0
        $script:Providers['genai'].Models = @('gemini-4-neon', 'gemini-4-hydrogen')
        Assert-Equal 'gemini-4-neon' (Get-DefaultWorkerModel) 'g1 P1#2: Get-DefaultWorkerModel honors GENAI_MODEL over saved worker'
        $wCmdOut = Capture-Output { [void](Invoke-ReplCommand ':worker') }
        Assert-True ($wCmdOut -match 'worker model:\s+gemini-4-neon') 'g1 P1#2: :worker shows GENAI_MODEL'
        $script:MockCalls.Clear()
        $specNoM = Get-DelegateSpec ('{"action":"delegate","task":"sub","mode":"read","context":"c","why":"w"}' | ConvertFrom-Json)
        $dgNoM = @(Invoke-Delegate $specNoM (New-DelegateGroup) ([DateTime]::UtcNow.AddMinutes(5)) 6>$null)
        Assert-Equal 'gemini-4-neon' $dgNoM[0].Model 'g1 P1#2: delegated task without named model uses GENAI_MODEL (neon)'
        $specNamed = Get-DelegateSpec ('{"action":"delegate","task":"sub","mode":"read","model":"gemini-4-hydrogen","context":"c","why":"w"}' | ConvertFrom-Json)
        $dgNamed = @(Invoke-Delegate $specNamed (New-DelegateGroup) ([DateTime]::UtcNow.AddMinutes(5)) 6>$null)
        Assert-Equal 'gemini-4-hydrogen' $dgNamed[0].Model 'g1 P1#2: delegated task naming a listed model keeps it'
        $script:Worker = $dgNamed[0]
        $script:GenAiModel = 'gemini-4-hydrogen'
        try {
            $dgNested = @(Invoke-Delegate $specNoM (New-DelegateGroup) ([DateTime]::UtcNow.AddMinutes(5)) 6>$null)
        } finally { $script:Worker = $null; $script:GenAiModel = 'gemini-4-neon' }
        Assert-Equal 'gemini-4-neon' $dgNested[0].Model 'g3: a nested task without a named model runs on the session model'
        $script:Providers['genai'].LaunchWorkerModel = 'delegate-b'
        $dgFlag = @(Invoke-Delegate $specNoM (New-DelegateGroup) ([DateTime]::UtcNow.AddMinutes(5)) 6>$null)
        Assert-Equal 'delegate-b' $dgFlag[0].Model 'g2: a delegated task without a named model runs on -WorkerModel'
        $script:Providers['genai'].LaunchWorkerModel = ''

        # 10c. (P1 #3) Env model A refused, saved worker B succeeds -> displays, status, metadata show B; provider switch keeps A refused
        Clear-ModelEnv
        $cfgFbDisp = Join-Path $tmpRoot 'g1-fb-disp.json'
        [System.IO.File]::WriteAllText($cfgFbDisp, '{"version":1,"provider":"genai","providers":{"genai":{"url":"https://api.genai.mil/v1/chat/completions","model":"model-a","worker_model":"model-b"},"asksage":{"url":"https://api.genai.army.mil/server/openai/v1/chat/completions","model":"gpt-4.1-gov"}}}', $utf8NoBom)
        $env:ACT_CONFIG = $cfgFbDisp
        $env:GENAI_KEY = 'fake-test-key'
        $env:GENAI_MODEL = 'model-a'
        $script:NonInteractive = $false
        Initialize-ActConfig
        $script:ApiFormatForced = 'openai'
        $script:StreamSetting = '0'
        $script:ToolsMode = $false
        $script:ApiRetries = 0
        $script:MockCalls.Clear()
        $script:MockHandler = {
            param($m, $u)
            if ($m -eq 'model-a') { throw (New-MockHttpError 403 '{"error":{"message":"Your team does not have access to this model"}}') }
            return (New-MockChatResponse '{"action":"finish","message":"ok"}')
        }
        $null = Capture-Output { $script:G1FbReply = Invoke-GenAIChat @(@{ role = 'user'; content = 'hi' }) }
        Assert-Equal 'model-b' (Get-ActResultContext).model 'g1 P1#3: result metadata reports fallback model B'
        $g1FbStatus = Capture-Output { Show-SessionStatus }
        Assert-True ($g1FbStatus -match 'model:\s+model-b' -and $g1FbStatus -match 'worker model:\s+model-b') 'g1 P1#3: :status reports fallback model B'
        $g1FbMenu = Capture-Output { Invoke-ModelMenu -NoLiveModels -NoPersist -PromptReader { param($p) '' } }
        Assert-True ($g1FbMenu -match '2 Worker model\s+model-b') 'g1 P1#3: :model reports fallback model B'
        [void](Set-ActiveProvider 'asksage')
        [void](Set-ActiveProvider 'genai')
        Assert-Equal 'model-b' $script:GenAiModel 'g1 P1#3: switching provider and back does not re-select refused model A'
        $script:MockCalls.Clear()
        $null = Capture-Output { $null = Invoke-GenAIChat @(@{ role = 'user'; content = 'again' }) }
        Assert-Equal 'model-b' ($script:MockCalls -join ',') 'g1 P1#3: subsequent turn after switch still uses model B'

        # 10d. (P2 #2) 403 moderation/blocked and 400 Invalid model parameter never trigger fallback
        Assert-True (-not (Test-ModelUnavailableError -Code 403 -BodyText '{"error":{"message":"Content blocked by moderation for model neon"}}' -Model 'neon')) 'g1 P2#2: 403 moderation/blocked is not model unavailable'
        Assert-True (-not (Test-ModelUnavailableError -Code 400 -BodyText '{"error":{"message":"Invalid model parameter: temperature"}}' -Model 'neon')) 'g1 P2#2: 400 Invalid model parameter is not model unavailable'
        $script:RefusedModels = @{}
        $script:GenAiModel = 'model-a'
        $script:MockCalls.Clear()
        $script:MockHandler = {
            param($m, $u)
            throw (New-MockHttpError 403 '{"error":{"message":"Content blocked by moderation for model model-a"}}')
        }
        $g1ModR = Invoke-GenAIChat @(@{ role = 'user'; content = 'hi' }) 6>$null
        Assert-True ($null -eq $g1ModR) 'g1 P2#2: 403 moderation returns null'
        Assert-Equal 'model-a' ($script:MockCalls -join ',') 'g1 P2#2: 403 moderation does NOT fall back'
        Assert-True (-not (Test-ModelRefused 'model-a' 'genai')) 'g1 P2#2: 403 moderation does NOT mark model refused'

        # 10e. (P2 #3) Auto format: 404 unknown model then generic 404 Not Found -> triggers fallback
        Clear-ModelEnv
        $env:ACT_CONFIG = $cfgFbDisp
        $env:GENAI_KEY = 'fake-test-key'
        $env:GENAI_MODEL = 'model-a'
        $script:NonInteractive = $false
        Initialize-ActConfig
        $script:ApiFormatForced = ''
        $script:StreamSetting = '0'
        $script:ToolsMode = $false
        $script:ApiRetries = 0
        $script:MockCalls.Clear()
        $script:MockHandler = {
            param($m, $u)
            if ($m -eq 'model-a') {
                if ($u -match '/chat/completions') { throw (New-MockHttpError 404 '{"error":{"message":"unknown model model-a"}}') }
                throw (New-MockHttpError 404 'Not Found')
            }
            return (New-MockChatResponse '{"action":"finish","message":"ok from fallback"}')
        }
        $g1Auto404Out = Capture-Output { $script:G1Auto404R = Invoke-GenAIChat @(@{ role = 'user'; content = 'hi' }) }
        Assert-True ($script:G1Auto404R -match 'ok from fallback') 'g1 P2#3: 404 unknown model then generic 404 falls back'
        Assert-True ($g1Auto404Out -match 'model-a is not available to your key; using model-b\.') 'g1 P2#3: fallback warning printed'

        # 10f. (P2 #5) Auto format: 404 unknown model then 400 content_filter -> does NOT fall back
        $script:RefusedModels = @{}
        $script:MockCalls.Clear()
        $script:MockHandler = {
            param($m, $u)
            if ($m -eq 'model-a') {
                if ($u -match '/chat/completions') { throw (New-MockHttpError 404 '{"error":{"message":"unknown model model-a"}}') }
                throw (New-MockHttpError 400 '{"error":{"message":"content_filter triggered"}}')
            }
            return (New-MockChatResponse '{"action":"finish","message":"should not run"}')
        }
        $g1AutoCfR = Invoke-GenAIChat @(@{ role = 'user'; content = 'hi' }) 6>$null
        Assert-True ($null -eq $g1AutoCfR) 'g1 P2#5: 404 then 400 content_filter returns null'
        Assert-True ($script:MockCalls -notcontains 'model-b') 'g1 P2#5: 404 then 400 content_filter does NOT fall back'

        # 10g. (P2 #4) Digits-only from -Model, env, plan/worker overrides ignored with warning; dropped from live list
        Clear-ModelEnv
        $cfgG1Dig = Join-Path $tmpRoot 'g1-digits.json'
        [System.IO.File]::WriteAllText($cfgG1Dig, '{"version":1,"provider":"genai","providers":{"genai":{"url":"https://api.genai.mil/v1/chat/completions","model":"valid-saved","worker_model":"valid-worker"}}}', $utf8NoBom)
        $env:ACT_CONFIG = $cfgG1Dig
        $env:GENAI_KEY = 'fake-test-key'
        $script:LaunchModel = '6'
        $env:GENAI_MODEL = '7'
        $env:ACT_PLAN_MODEL = '8'
        $env:ACT_WORKER_MODEL = '9'
        $g1DigOut = Capture-Output { Initialize-ActConfig }
        Assert-Equal 'valid-worker' $script:GenAiModel 'g1 P2#4: digits-only -Model and env fall through to saved worker'
        Assert-Equal '' $script:PlanModel 'g1 P2#4: digits-only ACT_PLAN_MODEL ignored'
        Assert-Equal 'valid-worker' $script:WorkerModel 'g1 P2#4: digits-only ACT_WORKER_MODEL ignored'
        Assert-True ($g1DigOut -match '6' -and $g1DigOut -match '7' -and $g1DigOut -match '8' -and $g1DigOut -match '9' -and $g1DigOut -match ':setup') 'g1 P2#4: yellow warning names ignored digits-only values and :setup'
        $g1Filtered = Select-ChatModels @('6', 'gemini-4-neon', '42', 'gemini-4-hydrogen')
        Assert-Equal 'gemini-4-neon,gemini-4-hydrogen' ($g1Filtered -join ',') 'g1 P2#4: Select-ChatModels drops digits-only entries before numbering'

        # 10h. Non-interactive with saved roles (including piped analysis path) falls back and prints clear error when exhausted
        Clear-ModelEnv
        $env:ACT_CONFIG = $cfgFbDisp
        $env:GENAI_KEY = 'fake-test-key'
        $env:GENAI_MODEL = 'model-a'
        $script:NonInteractive = $true
        Initialize-ActConfig
        $script:ApiFormatForced = 'openai'
        $script:StreamSetting = '0'
        $script:ToolsMode = $false
        $script:ApiRetries = 0
        $script:MockCalls.Clear()
        $script:MockHandler = {
            param($m, $u)
            if ($m -eq 'model-a') { throw (New-MockHttpError 403 '{"error":{"message":"Your team does not have access to this model"}}') }
            return (New-MockChatResponse '{"action":"finish","message":"ok nonint"}')
        }
        $g1NiOut = Capture-Output { $script:G1NiR = Invoke-GenAIChat @(@{ role = 'user'; content = 'analyze piped' }) }
        Assert-True ($script:G1NiR -match 'ok nonint') 'g1 piped/non-interactive with saved roles falls back'
        Assert-True ($g1NiOut -match 'model-a is not available to your key; using model-b\.') 'g1 piped/non-interactive prints fallback warning'
        $script:NonInteractive = $false
        $script:ApiFormatForced = ''
    } finally {
        Set-Item -Path function:Invoke-ProviderRequestWithRetry -Value $origInvoke2
    }

    # 11. Second review
    function Write-RolesConfig {
        param([string] $Name, [string] $Json)
        $path = Join-Path $tmpRoot $Name
        [System.IO.File]::WriteAllText($path, $Json, $utf8NoBom)
        Clear-ModelEnv
        $script:PlanModel = ''; $script:WorkerModel = ''
        $env:ACT_CONFIG = $path
        $env:GENAI_KEY = 'fake-test-key'
        $env:ASKSAGE_KEY = 'fake-asksage-key'
    }
    $twoProviders = '{"version":1,"provider":"genai","providers":{"genai":{"url":"https://api.genai.mil/v1/chat/completions","plan_model":"planner-b","worker_model":"worker-a"},"asksage":{"plan_model":"planner-c","worker_model":"worker-c"}}}'

    # 11a. The fallback after a provider switch is that provider's planner
    Write-RolesConfig 'g2-switch.json' $twoProviders
    Initialize-ActConfig
    Add-RefusedModel 'worker-a' 'genai'
    Assert-Equal 'planner-b' (Get-DisplayWorkerModel) 'g2: refused worker falls back to the planner'
    [void](Set-ActiveProvider 'asksage')
    Assert-Equal 'worker-c' $script:GenAiModel 'g2: the other provider runs its own worker'
    [void](Set-ActiveProvider 'genai')
    Assert-Equal 'planner-b' $script:GenAiModel 'g2: switching back uses this provider''s planner, not the other one'
    Assert-Equal $script:GenAiModel (Get-DisplayWorkerModel) 'g2: the shown worker is the one that runs'

    # 11b. -WorkerModel beside a saved worker: shown, and used for delegated tasks
    Write-RolesConfig 'g2-worker.json' $twoProviders
    $script:WorkerModel = 'delegate-b'
    Initialize-ActConfig
    Assert-Equal 'worker-a' $script:GenAiModel 'g2: steps run on the saved worker'
    Assert-Equal 'delegate-b' (Get-DelegateModel) 'g2: delegated tasks run on -WorkerModel'
    $g2Menu = Capture-Output { Invoke-ModelMenu -NoLiveModels -NoPersist -PromptReader { param($p) 'q' } }
    Assert-True ($g2Menu -match 'Delegated tasks run on delegate-b  \(from -WorkerModel or ACT_WORKER_MODEL\)') 'g2: menu names the delegate model'
    $g2Status = Capture-Output { Show-SessionStatus }
    Assert-True ($g2Status -match 'Delegated tasks run on delegate-b') 'g2: status names the delegate model'
    $env:GENAI_MODEL = 'env-a'
    Assert-Equal 'delegate-b' (Get-DelegateModel) 'g2: GENAI_MODEL does not replace -WorkerModel (as in 0.7.1)'
    Remove-Item Env:GENAI_MODEL
    [void](Invoke-ReplCommand ':worker worker-x' 6>$null)
    Assert-Equal 'worker-x' (Get-DelegateModel) 'g2: a session pick replaces -WorkerModel'
    Assert-Equal '' (Get-DelegateModelNote) 'g2: no note when both are the same'

    # 11c. A digits-only parameter keeps the environment value
    Write-RolesConfig 'g2-numeric.json' $twoProviders
    $script:PlanModel = '6'; $env:ACT_PLAN_MODEL = 'env-planner'
    $script:WorkerModel = '7'; $env:ACT_WORKER_MODEL = 'env-worker'
    $g2Num = Capture-Output { Initialize-ActConfig }
    Assert-Equal 'env-planner' $script:PlanModel 'g2: -PlanModel 6 keeps ACT_PLAN_MODEL'
    Assert-Equal 'env-worker' $script:WorkerModel 'g2: -WorkerModel 7 keeps ACT_WORKER_MODEL'
    Assert-True ($g2Num -match '6' -and $g2Num -match '7') 'g2: ignored digits-only parameters are named'

    # 11d. A new key or an explicit pick gives a refused model another try
    Write-RolesConfig 'g2-newkey.json' $twoProviders
    Initialize-ActConfig
    foreach ($m in @('worker-a', 'other')) { Add-RefusedModel $m 'genai' }
    Add-RefusedModel 'worker-a' 'asksage'
    [void](Invoke-ReplCommand ':worker worker-a' 6>$null)
    Assert-Equal 'worker-a' (Get-DisplayWorkerModel) 'g2: an explicit pick retries a refused model'
    Assert-True (Test-ModelRefused 'other' 'genai') 'g2: a pick forgets only the picked model'
    Add-RefusedModel 'worker-a' 'genai'
    $qKey = New-Object System.Collections.Queue
    foreach ($a in @('', 'n', '', '')) { $qKey.Enqueue($a) }
    Invoke-Setup -ModelsOverride @('planner-b', 'worker-a') -NoLiveModels -NoProbe -NoPersist -SecretReader { param($p) 'fake-new-key' } -PromptReader { param($p) $qKey.Dequeue() } 6>$null
    Assert-Equal 'worker-a' (Get-DisplayWorkerModel) 'g2: setup with a new key retries a refused model'
    Assert-True (-not (Test-ModelRefused 'other' 'genai')) 'g2: a new key forgets every refusal of the provider'
    Assert-True (Test-ModelRefused 'worker-a' 'asksage') 'g2: refusals of another provider stay'
} finally {
    $env:ACT_SOURCE_ONLY = $savedSourceOnly
    $env:ACT_CONFIG = $savedConfigEnv
    $env:ACT_AUDIT_LOG = $savedAuditEnv
    $env:GENAI_MODEL = $savedGenAiModel
    $env:ASKSAGE_MODEL = $savedAskSageModel
    $env:GENAI_BETA_MODEL = $savedGenAiBetaModel
    $env:ACT_PLAN_MODEL = $savedActPlanModel
    $env:ACT_WORKER_MODEL = $savedActWorkerModel
    $env:ACT_PROVIDER = $savedActProvider
    $env:ACT_RACE = $savedActRace
    $env:GENAI_KEY = $savedGenAiKey
    $env:ASKSAGE_KEY = $savedAskSageKey
    $env:GENAI_BETA_KEY = $savedGenAiBetaKey
    try { [System.IO.Directory]::Delete($tmpRoot, $true) } catch { }
}

Write-Host ("0.7.2 tests: Passed: {0}   Failed: {1}" -f $script:T0702Pass, $script:T0702Fail)
if ($script:T0702Fail -gt 0) { exit 1 }
exit 0
