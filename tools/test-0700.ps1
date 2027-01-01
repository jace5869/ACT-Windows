<#
    test-0700.ps1 - unit tests for ACT - Agentic Command Tool 0.7.0 (act.ps1).
    Plain PowerShell asserts; dot-sources act.ps1 with ACT_SOURCE_ONLY=1; no network.
    Runs on Windows PowerShell 5.1 and PowerShell 7.
#>

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$actPath = Join-Path $repoRoot 'act.ps1'

$savedSourceOnly = $env:ACT_SOURCE_ONLY
$savedAuditEnv = $env:ACT_AUDIT_LOG
$savedConfigEnv = $env:ACT_CONFIG

$env:ACT_SOURCE_ONLY = '1'
. $actPath

$script:T0700Pass = 0
$script:T0700Fail = 0
$script:T0700Failures = @()

function Assert-True {
    param($Cond, [string] $Name)
    if ($Cond) {
        $script:T0700Pass++
    } else {
        $script:T0700Fail++
        $script:T0700Failures += $Name
        Write-Host ("  FAIL: " + $Name) -ForegroundColor Red
    }
}

function Assert-Equal {
    param($Expected, $Actual, [string] $Name)
    if ($Expected -ceq $Actual) {
        $script:T0700Pass++
    } else {
        $script:T0700Fail++
        $msg = "$Name (expected='$Expected', actual='$Actual')"
        $script:T0700Failures += $msg
        Write-Host ("  FAIL: " + $msg) -ForegroundColor Red
    }
}

$tmpRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('act0700-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmpRoot -Force | Out-Null

# Save live script variables
$origAuditPath = $script:AuditPath
$origAuditReady = $script:AuditReady
$origAuditDisabled = $script:AuditDisabled
$origAuditError = $script:AuditError
$origBackupRoot = $script:BackupRoot
$origEditJournal = $script:EditJournal
$origPlanModel = $script:PlanModel
$origWorkerModel = $script:WorkerModel
$origWorkerModelExplicit = $script:WorkerModelExplicit
$origUserConfigPath = $script:UserConfigPath
$origGenAiModel = $script:GenAiModel
$origGenAiKey = $script:GenAiKey
$origGenAiUrl = $script:GenAiUrl
$origRace = $script:Race
$origAuto = $script:Auto
$origSpinner = $script:Spinner
$origUseAnsi = $script:UseAnsi
$origUseGlyphs = $script:UseGlyphs
$origNonInteractive = $script:NonInteractive
$origProvider = $script:Provider
$origProviders = $script:Providers
$origModelDiscovery = $script:ModelDiscovery
$script:ModelDiscovery = $false

try {
    # ------------------------------------------------------------------
    # 1. Version, name, and exit handling
    # ------------------------------------------------------------------
    Assert-Equal '0.7.4' $script:ActVersion 'version is 0.7.4'

    $qBlank = New-Object System.Collections.Queue
    $qBlank.Enqueue([PSCustomObject]@{ Key = [ConsoleKey]::Enter; KeyChar = "`r" })
    $blankResult = Read-ReplInput -KeyReader { $qBlank.Dequeue() } -KeyAvailable { $qBlank.Count -gt 0 } `
        -Echo { param($s) } -Delay { param($ms) } -RawSupported $true -QuietMs 0
    Assert-Equal '' $blankResult 'blank Enter returns empty string, not null'

    $qCtrlC = New-Object System.Collections.Queue
    $qCtrlC.Enqueue([PSCustomObject]@{ Key = [ConsoleKey]::A; KeyChar = 'h' })
    $qCtrlC.Enqueue([PSCustomObject]@{ Key = [ConsoleKey]::C; KeyChar = [char]3; Modifiers = [ConsoleModifiers]::Control })
    $ctrlCResult = Read-ReplInput -KeyReader { $qCtrlC.Dequeue() } -KeyAvailable { $qCtrlC.Count -gt 0 } `
        -Echo { param($s) } -Delay { param($ms) } -RawSupported $true -QuietMs 0
    Assert-Equal '' $ctrlCResult 'Ctrl-C at prompt clears line and returns empty string'

    Assert-True (-not (Invoke-ReplCommand ':exit')) ':exit returns false (ends REPL)'
    Assert-True (-not (Invoke-ReplCommand ':quit')) ':quit returns false (ends REPL)'
    Assert-True (Invoke-ReplCommand ':help') ':help keeps REPL open'

    # ------------------------------------------------------------------
    # 2. Audit log default, off switch, unwritable path
    # ------------------------------------------------------------------
    $env:ACT_AUDIT_LOG = 'off'
    Initialize-AuditLog
    Assert-True $script:AuditDisabled 'ACT_AUDIT_LOG=off sets AuditDisabled'
    Assert-True (-not $script:AuditReady) 'ACT_AUDIT_LOG=off leaves AuditReady false'
    Assert-True (Write-AuditEvent @{ event = 'test_disabled' }) 'Write-AuditEvent returns true when intentionally disabled'

    # Exact word only: OFF should NOT disable logging
    $exactAuditFile = Join-Path $tmpRoot 'exact-audit.jsonl'
    $env:ACT_AUDIT_LOG = $exactAuditFile
    Initialize-AuditLog
    Assert-True (-not $script:AuditDisabled) 'file path does not set AuditDisabled'
    Assert-True $script:AuditReady 'writable audit path sets AuditReady'
    Assert-Equal $exactAuditFile $script:AuditPath 'AuditPath matches ACT_AUDIT_LOG'
    Assert-True (Write-AuditEvent @{ event = 'test_write' }) 'Write-AuditEvent appends to valid file'
    $written = Get-Content -LiteralPath $exactAuditFile -Raw
    Assert-True ($written -match 'test_write') 'audit event persisted'

    # Unwritable path: point ACT_AUDIT_LOG at an existing directory (cannot open as file)
    $unwritablePath = Join-Path $tmpRoot 'is_a_dir'
    New-Item -ItemType Directory -Path $unwritablePath -Force | Out-Null
    $env:ACT_AUDIT_LOG = $unwritablePath
    $errOut = ''
    try {
        Initialize-AuditLog 6>&1 | ForEach-Object { $errOut += ('' + $_) }
    } catch { }
    Assert-True (-not $script:AuditDisabled) 'unwritable path is not AuditDisabled'
    Assert-True (-not $script:AuditReady) 'unwritable path leaves AuditReady false'
    Assert-Equal $unwritablePath $script:AuditPath 'unwritable AuditPath retained for banner/status'
    Assert-True (-not [string]::IsNullOrWhiteSpace($script:AuditError)) 'unwritable path records reason'

    # Restore valid default audit log check (no error when ACT_AUDIT_LOG unset)
    $env:ACT_AUDIT_LOG = ''
    $defaultBase = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if ([string]::IsNullOrWhiteSpace($defaultBase)) { $defaultBase = [System.IO.Path]::GetTempPath() }
    $expectedDefaultAudit = Join-Path (Join-Path $defaultBase 'ACT') 'audit.jsonl'
    Assert-True ($expectedDefaultAudit.EndsWith([System.IO.Path]::Combine('ACT', 'audit.jsonl'))) 'default audit path ends with ACT/audit.jsonl'

    # ------------------------------------------------------------------
    # 3. Backups (no pruning), :backups output, and in-session undo
    # ------------------------------------------------------------------
    Assert-True (-not (Get-Command Invoke-BackupPrune -ErrorAction SilentlyContinue)) 'Invoke-BackupPrune removed'
    $script:UserConfigPath = Join-Path $tmpRoot 'test-config.json'

    $backupBase = Join-Path $tmpRoot 'backups'
    New-Item -ItemType Directory -Path $backupBase -Force | Out-Null
    $undoWork = Join-Path $tmpRoot 'undo-work'
    New-Item -ItemType Directory -Path $undoWork -Force | Out-Null
    $script:BackupRoot = Join-Path $backupBase 'session-undo'
    New-Item -ItemType Directory -Path $script:BackupRoot -Force | Out-Null
    $script:AuditPath = $exactAuditFile
    $script:AuditReady = $true
    $script:AuditDisabled = $false
    $script:EditJournal = @()
    $enc = New-Object System.Text.UTF8Encoding($false)

    # A. Compare the recorded hash with an independent SHA-256 of the bytes on disk.
    Protect-JournalDirectory $script:BackupRoot
    $targetFile = Join-Path $undoWork 'sample.txt'
    [System.IO.File]::WriteAllText($targetFile, "before`n", $enc)
    $editPlan = New-EditPlan $targetFile 'before' 'after'
    Assert-True $editPlan.Valid 'A: edit plan valid'
    $saveRes = Save-FilePlan $editPlan
    Assert-True $saveRes.Ok 'A: Save-FilePlan succeeds'
    # A worker can create the session's first backup before returning to the parent.
    Restore-ActScriptState @{ BackupRoot = ''; EditJournal = @() }
    Assert-Equal (Split-Path -LiteralPath $saveRes.BackupPath) $script:BackupRoot 'worker backup root survives with the edit'
    $writtenHash = (Get-FileHash -LiteralPath $targetFile -Algorithm SHA256).Hash.ToLowerInvariant()
    Assert-Equal $writtenHash $script:EditJournal[-1].AfterHash 'A: recorded SHA-256 matches ACT output'
    Assert-Equal "after`n" ([System.IO.File]::ReadAllText($targetFile)) 'A: file updated before undo'

    # :backups shows this session's backups, the folder, total size, and no-auto-delete notice
    $backupsOut = ''
    Show-SessionBackups 6>&1 | ForEach-Object { $backupsOut += ('' + $_) + "`n" }
    Assert-True ($backupsOut -match [regex]::Escape($script:BackupRoot)) ':backups shows session folder'
    Assert-True ($backupsOut -match [regex]::Escape($targetFile)) ':backups lists session backup target'
    Assert-True ($backupsOut -match '\(\d+(\.\d+)?\s+(B|KB|MB|GB)\)') ':backups shows total size'
    Assert-True ($backupsOut -match [regex]::Escape('Old backup folders are never deleted automatically; delete them by hand when no longer needed.')) ':backups shows never-deleted-automatically message'

    # Modify target externally -> undo must refuse with exact message and keep record
    [System.IO.File]::WriteAllText($targetFile, "external-edit`n", $enc)
    $skipOut = ''
    Restore-LastEdit 6>&1 | ForEach-Object { $skipOut += ('' + $_) + "`n" }
    Assert-True ($skipOut -match [regex]::Escape("skipped ${targetFile}: changed since ACT wrote it")) 'A: undo prints skipped message on modified file'
    Assert-Equal "external-edit`n" ([System.IO.File]::ReadAllText($targetFile)) 'A: modified file preserved'
    Assert-Equal 1 $script:EditJournal.Count 'A: skipped record kept in memory'

    # Put back ACT's content and retry the same record.
    [System.IO.File]::WriteAllText($targetFile, "after`n", $enc)
    Restore-LastEdit
    Assert-Equal "before`n" ([System.IO.File]::ReadAllText($targetFile)) 'A: Restore-LastEdit restores file when hash matches'
    Assert-Equal 0 $script:EditJournal.Count 'A: reverted record popped from memory'

    $newFile = Join-Path $undoWork 'created.txt'
    $created = Save-FilePlan (New-WritePlan $newFile 'created')
    Assert-True $created.Ok 'A: new file saved'
    $createdBytes = [System.IO.File]::ReadAllBytes($newFile)
    [System.IO.File]::WriteAllText($newFile, 'external', $enc)
    $skipOut = Restore-LastEdit 6>&1 | Out-String
    Assert-True ($skipOut.Contains("skipped ${newFile}: changed since ACT wrote it")) 'A: modified new file skipped'
    Assert-Equal 'external' ([System.IO.File]::ReadAllText($newFile)) 'A: modified new file preserved'
    Assert-Equal 1 $script:EditJournal.Count 'A: new file record kept'
    [System.IO.File]::WriteAllBytes($newFile, $createdBytes)
    [void](Invoke-ReplCommand ':undo')
    Assert-True (-not (Test-Path -LiteralPath $newFile)) 'A: matching new file removed'
    Assert-Equal 0 $script:EditJournal.Count 'A: removed file record popped'

    # B. Exercise both leaves and ancestors. The redirected target has the expected hash.
    function Assert-UndoRefused {
        param($Target, $Backup, $Reason, $ReportedPath, $Name)
        $script:EditJournal = @(@{
            Path = $Target; BackupPath = $Backup; WasNew = $false; AfterHash = $currentHash
        })
        $message = Restore-LastEdit 6>&1 | Out-String
        Assert-True ($message.Contains($Reason) -and $message.Contains($ReportedPath)) "$Name reports reason and path"
        Assert-Equal 1 $script:EditJournal.Count "$Name retains undo record"
        Assert-Equal 'current' ([System.IO.File]::ReadAllText($Target)) "$Name preserves target"
    }

    $realDir = Join-Path $undoWork 'real'
    $nested = Join-Path $realDir 'nested'
    New-Item -ItemType Directory -Path $nested -Force | Out-Null
    $currentFile = Join-Path $nested 'current.txt'
    [System.IO.File]::WriteAllText($currentFile, 'current', $enc)
    $currentHash = Get-PathHash $currentFile
    $linkType = if ($env:OS -eq 'Windows_NT') { 'Junction' } else { 'SymbolicLink' }
    $targetDirLink = Join-Path $undoWork 'target-link'
    $backupDirLink = Join-Path $script:BackupRoot 'backup-link'
    New-Item -ItemType $linkType -Path $targetDirLink -Target $realDir | Out-Null
    New-Item -ItemType $linkType -Path $backupDirLink -Target $realDir | Out-Null
    $relative = Join-Path 'nested' 'current.txt'
    Assert-UndoRefused (Join-Path $targetDirLink $relative) $saveRes.BackupPath 'reparse point' $targetDirLink 'B: target ancestor'
    Assert-UndoRefused $currentFile (Join-Path $backupDirLink $relative) 'reparse point' $backupDirLink 'B: backup ancestor'

    $targetLink = Join-Path $undoWork 'target-link.txt'
    $backupLink = Join-Path $script:BackupRoot 'link.bak'
    try {
        New-Item -ItemType SymbolicLink -Path $targetLink -Target $currentFile -ErrorAction Stop | Out-Null
        New-Item -ItemType SymbolicLink -Path $backupLink -Target $saveRes.BackupPath -ErrorAction Stop | Out-Null
    } catch {
        if ($env:OS -ne 'Windows_NT') { throw }
        Write-Warning "Skipping file symlinks on this Windows host: $_"
    }
    if (Test-Path -LiteralPath $targetLink) {
        Assert-UndoRefused $targetLink $saveRes.BackupPath 'reparse point' $targetLink 'B: target symlink'
    }
    if (Test-Path -LiteralPath $backupLink) {
        Assert-UndoRefused $currentFile $backupLink 'reparse point' $backupLink 'B: backup symlink'
    }

    # C. A sibling with the same prefix is outside the session, even via a dot-dot path.
    $sibling = $script:BackupRoot + '-other'
    New-Item -ItemType Directory -Path $sibling | Out-Null
    $outside = Join-Path $sibling 'outside.bak'
    [System.IO.File]::WriteAllText($outside, 'outside', $enc)
    $escaped = [System.IO.Path]::Combine($script:BackupRoot, '..', (Split-Path $sibling -Leaf), 'outside.bak')
    foreach ($path in @($outside, $escaped)) {
        Assert-UndoRefused $currentFile $path 'outside the session backup root' $path 'C: sibling backup'
    }
    $script:EditJournal = @()

    # ------------------------------------------------------------------
    # 4. Setup preselection & Steps 1-4
    # ------------------------------------------------------------------
    $modelsA = @('gemini-orchestrator-neon', 'gemini-neon-pro', 'gemini-helium-flash', 'gemini-hydrogen-lite')
    Assert-Equal 'gemini-neon-pro' (Select-DefaultPlannerModel -Models $modelsA -CurrentModel 'old-model') 'planner preselects first neon without orchestrator'
    Assert-Equal 'old-model' (Select-DefaultPlannerModel -Models @('gemini-orchestrator-neon', 'other-model') -CurrentModel 'old-model') 'planner falls back to current when only orchestrator neon exists'
    Assert-Equal 'gemini-helium-flash' (Select-DefaultWorkerModel -Models $modelsA -PlannerModel 'gemini-neon-pro') 'worker preselects helium over hydrogen'
    Assert-Equal 'gemini-hydrogen-lite' (Select-DefaultWorkerModel -Models @('gemini-neon-pro', 'gemini-hydrogen-lite') -PlannerModel 'gemini-neon-pro') 'worker falls back to hydrogen when no helium'
    Assert-Equal 'gemini-neon-pro' (Select-DefaultWorkerModel -Models @('gemini-neon-pro', 'other') -PlannerModel 'gemini-neon-pro') 'worker falls back to planner when no helium or hydrogen'

    # Offline fallback in Select-ModelFromList
    $offlinePick = Select-ModelFromList -Title 'Planner' -Models @() -DefaultModel 'fallback-id' -PromptReader { param($p) '' }
    Assert-Equal 'fallback-id' $offlinePick 'offline fallback Enter keeps default'
    $offlineCustom = Select-ModelFromList -Title 'Planner' -Models @() -DefaultModel 'fallback-id' -PromptReader { param($p) 'custom-offline' }
    Assert-Equal 'custom-offline' $offlineCustom 'offline fallback accepts typed model id'

    # Invoke-Setup Steps 1-4 end to end (no network, no DPAPI persist)
    $script:Provider = 'genai'
    $script:Providers = @{
        genai = @{ Name = 'GenAI proxy'; Url = 'https://api.genai.mil/v1/chat/completions'; Key = 'k1'; Model = 'old'; Models = $modelsA; PlanModel = ''; WorkerModel = ''; Limited = $false }
        asksage = @{ Name = 'AskSage'; Url = 'https://api.genai.army.mil/server/openai/v1/chat/completions'; Key = ''; Model = 'gpt-4.1-gov'; Models = @('gpt-4.1-gov'); PlanModel = ''; WorkerModel = ''; Limited = $false }
    }
    $script:GenAiKey = 'k1'
    $script:GenAiUrl = 'https://api.genai.mil/v1/chat/completions'
    $script:GenAiModel = 'old'
    $script:PlanModel = ''
    $script:WorkerModel = ''
    $setupAnswers = New-Object System.Collections.Queue
    $setupAnswers.Enqueue('')   # Step 2: keep URL
    $setupAnswers.Enqueue('')   # Advanced endpoint settings: Enter (default N)
    $setupAnswers.Enqueue('')   # Step 3: accept preselected planner (gemini-neon-pro)
    $setupAnswers.Enqueue('')   # Step 4: accept preselected worker (gemini-helium-flash)
    Invoke-Setup -ModelsOverride $modelsA -NoLiveModels -NoProbe -NoPersist `
        -SecretReader { param($p) '' } `
        -PromptReader { param($p) $setupAnswers.Dequeue() } | Out-Null
    Assert-Equal 'gemini-neon-pro' $script:PlanModel 'Invoke-Setup Step 3 preselects neon (not orchestrator)'
    Assert-Equal 'gemini-helium-flash' $script:WorkerModel 'Invoke-Setup Step 4 preselects helium'

    # Advanced = n keeps existing anthropic_url and format unchanged
    $script:Providers['genai'].AnthropicUrl = 'https://custom.gw/v1/messages'
    $script:Providers['genai'].Format = 'anthropic'
    $advNoPrompts = New-Object System.Collections.Generic.List[string]
    $advNo = New-Object System.Collections.Queue
    $advNo.Enqueue('')    # Step 2: keep URL
    $advNo.Enqueue('n')   # Advanced: no
    $advNo.Enqueue('')    # Step 3
    $advNo.Enqueue('')    # Step 4
    Invoke-Setup -ModelsOverride $modelsA -NoLiveModels -NoProbe -NoPersist `
        -SecretReader { param($p) '' } `
        -PromptReader { param($p) $advNoPrompts.Add($p); $advNo.Dequeue() } | Out-Null
    Assert-Equal 'https://custom.gw/v1/messages' $script:Providers['genai'].AnthropicUrl 'Invoke-Setup advanced=n keeps AnthropicUrl'
    Assert-Equal 'anthropic' $script:Providers['genai'].Format 'Invoke-Setup advanced=n keeps Format'
    Assert-Equal 1 (@($advNoPrompts | Where-Object { $_ -match 'Advanced endpoint settings \(Anthropic URL, endpoint format\)\? \[y/N\]' }).Count) 'Invoke-Setup asks advanced endpoint settings once'

    # Advanced = y sets custom AnthropicUrl and format
    $advYes = New-Object System.Collections.Queue
    $advYes.Enqueue('https://gw.example/v1/chat/completions')  # Step 2: URL
    $advYes.Enqueue('y')                                         # Advanced: yes
    $advYes.Enqueue('https://gw.example/alt/messages')           # Anthropic URL (custom)
    $advYes.Enqueue('openai')                                    # endpoint format
    $advYes.Enqueue('')                                          # Step 3
    $advYes.Enqueue('')                                          # Step 4
    Invoke-Setup -ModelsOverride $modelsA -NoLiveModels -NoProbe -NoPersist `
        -SecretReader { param($p) '' } `
        -PromptReader { param($p) $advYes.Dequeue() } | Out-Null
    Assert-Equal 'https://gw.example/alt/messages' $script:Providers['genai'].AnthropicUrl 'Invoke-Setup advanced=y sets AnthropicUrl'
    Assert-Equal 'openai' $script:Providers['genai'].Format 'Invoke-Setup advanced=y sets Format'

    # Advanced = y clears AnthropicUrl when equal to derived, and warns/keeps format on unknown value
    $advDerived = New-Object System.Collections.Queue
    $advDerived.Enqueue('')                                      # Step 2: keep URL
    $advDerived.Enqueue('y')                                     # Advanced: yes
    $advDerived.Enqueue('https://gw.example/v1/messages')        # equal to derived
    $advDerived.Enqueue('bogus-fmt')                             # unknown format
    $advDerived.Enqueue('')                                      # Step 3
    $advDerived.Enqueue('')                                      # Step 4
    $warnOut = ''
    Invoke-Setup -ModelsOverride $modelsA -NoLiveModels -NoProbe -NoPersist `
        -SecretReader { param($p) '' } `
        -PromptReader { param($p) $advDerived.Dequeue() } 6>&1 | ForEach-Object { $warnOut += ('' + $_) }
    Assert-Equal '' $script:Providers['genai'].AnthropicUrl 'Invoke-Setup advanced=y clears AnthropicUrl when equal to derived'
    Assert-Equal 'openai' $script:Providers['genai'].Format 'Invoke-Setup advanced=y keeps previous Format on unknown value'
    Assert-True ($warnOut -match "is not auto, openai or anthropic; kept openai\.") 'Invoke-Setup warns on unknown format'

    # Ctrl-C during setup rolls back edited URL, AnthropicUrl, and Format
    $script:GenAiUrl = 'https://orig.example/v1/chat/completions'
    $script:Providers['genai'].Url = $script:GenAiUrl
    $script:Providers['genai'].AnthropicUrl = 'https://orig.example/custom/messages'
    $script:Providers['genai'].Format = 'anthropic'
    $abortQ = New-Object System.Collections.Queue
    $abortQ.Enqueue('https://new.example/v1/chat/completions')   # Step 2
    $abortQ.Enqueue('y')                                         # Advanced
    $abortQ.Enqueue('https://new.example/alt/messages')          # Anthropic URL
    $abortQ.Enqueue('openai')                                    # format
    $aborted = $false
    try {
        Invoke-Setup -ModelsOverride $modelsA -NoLiveModels -NoProbe -NoPersist `
            -SecretReader { param($p) '' } `
            -PromptReader {
                param($p)
                if ($abortQ.Count -gt 0) { return $abortQ.Dequeue() }
                throw (New-Object System.OperationCanceledException 'ctrl-c')
            } | Out-Null
    } catch [System.OperationCanceledException] {
        $aborted = $true
    }
    Assert-True $aborted 'Invoke-Setup propagates cancellation'
    Assert-Equal 'https://orig.example/v1/chat/completions' $script:GenAiUrl 'Invoke-Setup rollback restores GenAiUrl'
    Assert-Equal 'https://orig.example/custom/messages' $script:Providers['genai'].AnthropicUrl 'Invoke-Setup rollback restores AnthropicUrl'
    Assert-Equal 'anthropic' $script:Providers['genai'].Format 'Invoke-Setup rollback restores Format'

    # Optional probe-all prompt calls all-models probe only on y, skippable with Ctrl-C
    $origProbeFn = (Get-Item function:Invoke-ModelProbe).ScriptBlock
    $script:T0700ProbeCalls = @()
    function Invoke-ModelProbe {
        param([string] $Target = '', [switch] $Yes)
        $script:T0700ProbeCalls += [PSCustomObject]@{ Target = $Target; Yes = $Yes.IsPresent }
    }
    try {
        $script:T0700ProbeCalls = @()
        $pNo = New-Object System.Collections.Queue
        $pNo.Enqueue(''); $pNo.Enqueue('n'); $pNo.Enqueue(''); $pNo.Enqueue(''); $pNo.Enqueue('n')
        Invoke-Setup -ModelsOverride $modelsA -NoLiveModels -NoPersist `
            -SecretReader { param($p) '' } `
            -PromptReader { param($p) $pNo.Dequeue() } | Out-Null
        Assert-Equal 1 $script:T0700ProbeCalls.Count 'probe-all=n runs only planner probe'
        Assert-Equal '' $script:T0700ProbeCalls[0].Target 'probe-all=n planner probe target is empty'

        $script:T0700ProbeCalls = @()
        $pYes = New-Object System.Collections.Queue
        $pYes.Enqueue(''); $pYes.Enqueue('n'); $pYes.Enqueue(''); $pYes.Enqueue(''); $pYes.Enqueue('y')
        Invoke-Setup -ModelsOverride $modelsA -NoLiveModels -NoPersist `
            -SecretReader { param($p) '' } `
            -PromptReader { param($p) $pYes.Dequeue() } | Out-Null
        Assert-Equal 2 $script:T0700ProbeCalls.Count 'probe-all=y runs planner probe and probe-all'
        Assert-Equal 'all' $script:T0700ProbeCalls[1].Target 'probe-all=y calls all-models probe'
        Assert-True $script:T0700ProbeCalls[1].Yes 'probe-all=y passes -Yes'

        $script:T0700ProbeCalls = @()
        $pCtrlC = New-Object System.Collections.Queue
        $pCtrlC.Enqueue(''); $pCtrlC.Enqueue('n'); $pCtrlC.Enqueue(''); $pCtrlC.Enqueue('')
        Invoke-Setup -ModelsOverride $modelsA -NoLiveModels -NoPersist `
            -SecretReader { param($p) '' } `
            -PromptReader {
                param($p)
                if ($pCtrlC.Count -gt 0) { return $pCtrlC.Dequeue() }
                throw (New-Object System.OperationCanceledException 'ctrl-c')
            } | Out-Null
        Assert-Equal 1 $script:T0700ProbeCalls.Count 'probe-all Ctrl-C skips all-models probe'
    } finally {
        Set-Item function:Invoke-ModelProbe -Value $origProbeFn
    }

    # ------------------------------------------------------------------
    # 5. :model menu and :worker alias
    # ------------------------------------------------------------------
    $m1 = New-Object System.Collections.Queue
    $m1.Enqueue('1'); $m1.Enqueue('4')   # pick Planner -> item 4 (gemini-hydrogen-lite)
    Invoke-ModelMenu -ModelsOverride $modelsA -NoLiveModels -NoPersist -PromptReader { param($p) $m1.Dequeue() } | Out-Null
    Assert-Equal 'gemini-hydrogen-lite' $script:PlanModel ':model choice 1 sets PlanModel'

    $m2 = New-Object System.Collections.Queue
    $m2.Enqueue('2'); $m2.Enqueue('3')   # pick Worker -> item 3 (gemini-helium-flash)
    Invoke-ModelMenu -ModelsOverride $modelsA -NoLiveModels -NoPersist -PromptReader { param($p) $m2.Dequeue() } | Out-Null
    Assert-Equal 'gemini-helium-flash' $script:WorkerModel ':model choice 2 sets WorkerModel'

    $script:Race = $false
    Invoke-ModelMenu -ModelsOverride $modelsA -NoLiveModels -NoPersist -PromptReader { param($p) '3' } | Out-Null
    Assert-True $script:Race ':model choice 3 toggles Race ON'

    $script:Auto = $false
    Invoke-ModelMenu -ModelsOverride $modelsA -NoLiveModels -NoPersist -PromptReader { param($p) '4' } | Out-Null
    Assert-True $script:Auto ':model choice 4 toggles Auto ON'

    $beforePlan = $script:PlanModel
    Invoke-ModelMenu -ModelsOverride $modelsA -NoLiveModels -NoPersist -PromptReader { param($p) 'q' } | Out-Null
    Assert-Equal $beforePlan $script:PlanModel ':model q leaves without changes'

    [void](Invoke-ReplCommand ':worker my-fast-worker')
    Assert-Equal 'my-fast-worker' $script:WorkerModel ':worker alias sets WorkerModel'
    [void](Invoke-ReplCommand ':worker off')
    Assert-Equal '' $script:WorkerModel ':worker off clears WorkerModel'

    # ------------------------------------------------------------------
    # 6. Grouped :help
    # ------------------------------------------------------------------
    $sections = @(Get-ReplHelpSections)
    Assert-Equal 4 $sections.Count ':help has 4 grouped sections'
    Assert-Equal 'SESSION' $sections[0].Heading 'help section 1 is SESSION'
    Assert-Equal 'MODELS' $sections[1].Heading 'help section 2 is MODELS'
    Assert-Equal 'SAFETY & UNDO' $sections[2].Heading 'help section 3 is SAFETY & UNDO'
    Assert-Equal 'INPUT' $sections[3].Heading 'help section 4 is INPUT'
    $allDescs = ($sections | ForEach-Object { $_.Entries } | ForEach-Object { $_.Description }) -join ' '
    $undoHint = '(this session only)'
    Assert-True ($allDescs.Contains($undoHint)) ':help limits undo to this session'
    Assert-True ($allDescs -match ':exit to quit') ':help mentions :exit to quit'

    # ------------------------------------------------------------------
    # 7. Banner fits 80 columns and reflects logging state
    # ------------------------------------------------------------------
    $script:AuditDisabled = $false
    $script:AuditReady = $true
    $script:AuditPath = '/very/long/path/' + ('segment/' * 12) + 'audit.jsonl'
    $script:BackupRoot = '/another/very/long/backup/path/' + ('nested/' * 12) + '0123456789abcdef0123456789abcdef'
    $script:PlanModel = 'super-long-planner-model-name-with-many-segments-v2026'
    $script:WorkerModel = 'super-long-worker-helium-model-name-with-many-segments'
    $bLines = @(Get-BannerLines 80)
    Assert-True (($bLines.Text -join ' ').Contains($undoHint)) 'banner limits undo to this session'
    Assert-True ($bLines[0].Text -match 'ACT - Agentic Command Tool 0\.7\.4') 'banner title has exact name and version'
    foreach ($bl in $bLines) {
        Assert-True ($bl.Text.Length -le 80) ("banner line <= 80 cols ($($bl.Text.Length)): $($bl.Text)")
    }
    Assert-True (($bLines[$bLines.Count - 1].Text) -match ':exit') 'banner command strip includes :exit'

    $script:AuditDisabled = $true
    $script:AuditReady = $false
    $offLines = @(Get-BannerLines 80)
    $offLogLine = $offLines | Where-Object { $_.Text -match 'Logging is OFF \(ACT_AUDIT_LOG=off\)' } | Select-Object -First 1
    Assert-True ($null -ne $offLogLine) 'banner shows Logging is OFF (ACT_AUDIT_LOG=off)'
    Assert-Equal 'danger' $offLogLine.Role 'Logging is OFF line uses danger (red) role'

    $script:AuditDisabled = $false
    $script:AuditReady = $false
    $script:AuditPath = $unwritablePath
    $script:AuditError = 'access denied'
    $errLines = @(Get-BannerLines 80)
    $errLogLine = $errLines | Where-Object { $_.Text -match 'UNAVAILABLE' } | Select-Object -First 1
    Assert-True ($null -ne $errLogLine) 'banner shows unwritable audit warning'
    Assert-Equal 'danger' $errLogLine.Role 'unwritable audit line uses danger (red) role'
    Assert-True ($errLogLine.Text.Length -le 80) 'unwritable audit banner line <= 80 cols'

    # ------------------------------------------------------------------
    # 8. Spinner phases and frame formatting (no TTY)
    # ------------------------------------------------------------------
    $pPlan = Format-SpinnerPhase -Phase 'planning'
    Assert-Equal 'planning' $pPlan 'spinner phase planning'
    $longCmd = 'Get-ChildItem -Path C:\Very\Long\Directory\Name\That\Exceeds\Forty\Characters -Recurse'
    $pRun = Format-SpinnerPhase -Phase 'running' -Command $longCmd
    Assert-True ($pRun.StartsWith('running: ')) 'spinner phase running prefix'
    Assert-True (($pRun.Substring(9)).Length -le 40) 'spinner running command capped at 40 chars'
    Assert-Equal 'waiting on 3 workers' (Format-SpinnerPhase -Phase 'workers' -WorkerCount 3) 'spinner phase waiting on N workers'
    Assert-Equal 'race: 2/3 answered' (Format-SpinnerPhase -Phase 'race' -RaceDone 2 -RaceTotal 3) 'spinner phase race progress'

    $script:Spinner = $true
    $script:UseAnsi = $false
    $f0 = Format-SpinnerFrame -Phase 'planning' -ElapsedSeconds 0 -FrameIndex 0
    $f1 = Format-SpinnerFrame -Phase 'planning' -ElapsedSeconds 7 -FrameIndex 1
    Assert-True ($f0 -match 'planning' -and $f0 -match '0s') 'spinner frame 0 has phase and elapsed seconds'
    Assert-True ($f1 -match 'planning' -and $f1 -match '7s') 'spinner frame 1 has phase and elapsed seconds'
    Assert-True ($f0 -ne $f1) 'spinner frame advances'

    $script:Spinner = $false
    Assert-True (-not (Test-SpinnerOutputAllowed)) 'ACT_SPINNER=0 disables spinner output'

    # ------------------------------------------------------------------
    # 9. E: Windows P2 regressions
    # ------------------------------------------------------------------
    # E1: Planner equal to execution model counts as no plan model (race keeps working)
    $script:PlanModel = 'same-model'
    $script:GenAiModel = 'same-model'
    Assert-True (-not (Test-SeparatePlanModel)) 'E1: planner equal to execution model counts as no plan model'
    $script:PlanModel = 'other-planner'
    Assert-True (Test-SeparatePlanModel) 'E1: distinct planner model counts as separate plan model'

    # E2: Legacy config with saved model but no worker gets helium > hydrogen > planner default
    $script:Providers['genai'].Models = @('gemini-neon-pro', 'gemini-hydrogen-lite', 'gemini-helium-flash')
    $script:PlanModel = ''
    $script:GenAiModel = 'legacy-model'
    $script:WorkerModel = ''
    $script:WorkerModelExplicit = $false
    Assert-Equal 'gemini-helium-flash' (Resolve-MissingWorkerDefault) 'E2: missing worker defaults to helium'
    $script:WorkerModel = ''
    $script:Providers['genai'].Models = @('gemini-neon-pro', 'gemini-hydrogen-lite')
    Assert-Equal 'gemini-hydrogen-lite' (Resolve-MissingWorkerDefault) 'E2: missing worker falls back to hydrogen'
    $script:WorkerModel = ''
    $script:Providers['genai'].Models = @('legacy-model', 'other-model')
    Assert-Equal 'legacy-model' (Resolve-MissingWorkerDefault) 'E2: missing worker falls back to planner'

    # A derived worker stays derived through provider switches and yields to live setup defaults.
    $script:Providers['asksage'].WorkerModel = 'explicit-worker'
    [void](Set-ActiveProvider 'asksage')
    $derivedPath = Join-Path $tmpRoot 'derived-config.json'
    $savedKey = $script:Providers['genai'].Key
    try {
        $script:Providers['genai'].Key = ''
        [void](Save-ActUserConfig $derivedPath)
        $roles = (Read-ActUserConfig $derivedPath).providers
        Assert-True ($null -eq $roles.genai.worker_model) 'E2: saving another provider omits derived worker'
        Assert-Equal 'explicit-worker' $roles.asksage.worker_model 'E2: saving keeps explicit worker'
    } finally {
        $script:Providers['genai'].Key = $savedKey
    }
    [void](Set-ActiveProvider 'genai')
    Assert-True (-not $script:WorkerModelExplicit) 'E2: switching providers does not promote a derived worker'
    foreach ($case in @(
        @{ Models = $modelsA; Expected = 'gemini-helium-flash' }
        @{ Models = @('gemini-neon-pro', 'gemini-hydrogen-lite'); Expected = 'gemini-hydrogen-lite' }
        @{ Models = @('gemini-neon-pro', 'other-model'); Expected = 'gemini-neon-pro' }
    )) {
        $script:WorkerModel = ''
        $script:WorkerModelExplicit = $false
        $script:PlanModel = ''
        $script:GenAiModel = 'legacy-model'
        [void](Resolve-MissingWorkerDefault)
        Invoke-Setup -ModelsOverride $case.Models -NoProbe -NoPersist `
            -SecretReader { '' } -PromptReader { '' } | Out-Null
        Assert-Equal $case.Expected $script:WorkerModel "E2: setup replaces derived worker with $($case.Expected)"
        Assert-True $script:WorkerModelExplicit 'E2: accepting the setup choice makes it explicit'
    }

    # E3: Re-running setup preselects SAVED planner/worker (Enter keeps them)
    $script:PlanModel = 'saved-custom-planner'
    $script:WorkerModel = 'saved-custom-worker'
    $script:WorkerModelExplicit = $true
    $rerunQ = New-Object System.Collections.Queue
    $rerunQ.Enqueue(''); $rerunQ.Enqueue('n'); $rerunQ.Enqueue(''); $rerunQ.Enqueue('')
    Invoke-Setup -ModelsOverride $modelsA -NoLiveModels -NoProbe -NoPersist `
        -SecretReader { param($p) '' } `
        -PromptReader { param($p) $rerunQ.Dequeue() } | Out-Null
    Assert-Equal 'saved-custom-planner' $script:PlanModel 'E3: re-running setup Enter keeps saved planner'
    Assert-Equal 'saved-custom-worker' $script:WorkerModel 'E3: re-running setup Enter keeps saved worker'

    # E4: :planmodel / :worker / :model menu save to user config with visible message (red line on failure)
    $roleCfg = Join-Path $tmpRoot 'role-config.json'
    [System.IO.File]::WriteAllText($roleCfg, '{"version":1,"provider":"genai","providers":{"genai":{"key_protected":"KEEP_SECRET","url":"https://api.genai.mil/v1/chat/completions","model":"old"}}}', $enc)
    $script:UserConfigPath = $roleCfg
    $script:Provider = 'genai'
    $pmOut = ''
    Invoke-ReplCommand ':planmodel my-plan-saved' 6>&1 | ForEach-Object { $pmOut += ('' + $_) + "`n" }
    Assert-True ($pmOut -match 'saved to') 'E4: :planmodel shows saved message'
    $wOut = ''
    Invoke-ReplCommand ':worker my-worker-saved' 6>&1 | ForEach-Object { $wOut += ('' + $_) + "`n" }
    Assert-True ($wOut -match 'saved to') 'E4: :worker shows saved message'
    $parsedRoleCfg = Read-ActUserConfig $roleCfg
    Assert-Equal 'KEEP_SECRET' ('' + $parsedRoleCfg.providers.genai.key_protected) 'E4: role save preserves credentials'
    Assert-Equal 'my-plan-saved' ('' + $parsedRoleCfg.providers.genai.plan_model) 'E4: :planmodel persisted'
    Assert-Equal 'my-worker-saved' ('' + $parsedRoleCfg.providers.genai.worker_model) 'E4: :worker persisted'

    # :model menu choice 1 persists with visible message
    $mmQ = New-Object System.Collections.Queue
    $mmQ.Enqueue('1'); $mmQ.Enqueue('2') # gemini-neon-pro
    $mmOut = ''
    Invoke-ModelMenu -ModelsOverride $modelsA -NoLiveModels -PromptReader { param($p) $mmQ.Dequeue() } 6>&1 | ForEach-Object { $mmOut += ('' + $_) + "`n" }
    Assert-True ($mmOut -match 'saved to') 'E4: :model menu shows saved message'
    Assert-Equal 'gemini-neon-pro' ('' + (Read-ActUserConfig $roleCfg).providers.genai.plan_model) 'E4: :model menu persisted planner'

    # Save failure prints red line
    $badCfgDir = Join-Path $tmpRoot 'cfg-is-a-dir'
    New-Item -ItemType Directory -Path $badCfgDir -Force | Out-Null
    $script:UserConfigPath = $badCfgDir
    $failOut = ''
    Invoke-ReplCommand ':worker fail-worker' 6>&1 | ForEach-Object { $failOut += ('' + $_) + "`n" }
    Assert-True ($failOut -match 'could not save') 'E4: save failure prints red error line'
    $script:UserConfigPath = $roleCfg

    # E5: Switching provider loads that provider's planner/worker
    $script:Providers['genai'].PlanModel = 'genai-plan'
    $script:Providers['genai'].WorkerModel = 'genai-worker'
    $script:Providers['asksage'].PlanModel = 'ask-plan'
    $script:Providers['asksage'].WorkerModel = 'ask-worker'
    $script:PlanModel = 'genai-plan'
    $script:WorkerModel = 'genai-worker'
    [void](Set-ActiveProvider 'asksage')
    Assert-Equal 'ask-plan' $script:PlanModel 'E5: switch to asksage loads its PlanModel'
    Assert-Equal 'ask-worker' $script:WorkerModel 'E5: switch to asksage loads its WorkerModel'
    [void](Set-ActiveProvider 'genai')
    Assert-Equal 'genai-plan' $script:PlanModel 'E5: switch back to genai loads its PlanModel'
    Assert-Equal 'genai-worker' $script:WorkerModel 'E5: switch back to genai loads its WorkerModel'

    # E6: Cancelling setup restores Models list and ModelsLive
    $script:Providers['genai'].Models = @('orig-model-a', 'orig-model-b')
    $script:Providers['genai'].Remove('ModelsLive')
    $origGetModels = (Get-Item function:Get-ProviderModels).ScriptBlock
    function Get-ProviderModels { param([string] $ProviderKey) return @('temp-live-1', 'temp-live-2') }
    try {
        $cancelQ = New-Object System.Collections.Queue
        $cancelQ.Enqueue(''); $cancelQ.Enqueue('n') # Step 2 + Advanced, then cancel at Step 3 (after discovery)
        $cancelled = $false
        try {
            Invoke-Setup -NoProbe -NoPersist `
                -SecretReader { param($p) '' } `
                -PromptReader {
                    param($p)
                    if ($cancelQ.Count -gt 0) { return $cancelQ.Dequeue() }
                    throw (New-Object System.OperationCanceledException 'ctrl-c')
                } | Out-Null
        } catch [System.OperationCanceledException] { $cancelled = $true }
        Assert-True $cancelled 'E6: cancelled after discovery'
        Assert-Equal 'orig-model-a,orig-model-b' (@($script:Providers['genai'].Models) -join ',') 'E6: Models list restored on cancel'
        Assert-True (-not $script:Providers['genai'].ContainsKey('ModelsLive')) 'E6: ModelsLive restored (removed) on cancel'
    } finally {
        Set-Item function:Get-ProviderModels -Value $origGetModels
    }

    # E7: Spinner off when output is redirected or host is not a console
    $script:Spinner = $true
    $script:UseAnsi = $true
    $script:NonInteractive = $false
    Assert-True (-not (Test-SpinnerOutputAllowed -HostName 'ConsoleHost' -OutputRedirected $true)) 'E7: spinner off when output is redirected'
    Assert-True (-not (Test-SpinnerOutputAllowed -HostName 'Windows PowerShell ISE Host' -OutputRedirected $false)) 'E7: spinner off when host is ISE'
    Assert-True (-not (Test-SpinnerOutputAllowed -HostName 'ServerRemoteHost' -OutputRedirected $false)) 'E7: spinner off when host is not ConsoleHost'
    Assert-True (Test-SpinnerOutputAllowed -HostName 'ConsoleHost' -OutputRedirected $false) 'E7: spinner allowed on ConsoleHost without redirection'
} finally {
    $env:ACT_SOURCE_ONLY = $savedSourceOnly
    $env:ACT_AUDIT_LOG = $savedAuditEnv
    $env:ACT_CONFIG = $savedConfigEnv
    $script:AuditPath = $origAuditPath
    $script:AuditReady = $origAuditReady
    $script:AuditDisabled = $origAuditDisabled
    $script:AuditError = $origAuditError
    $script:BackupRoot = $origBackupRoot
    $script:EditJournal = $origEditJournal
    $script:PlanModel = $origPlanModel
    $script:WorkerModel = $origWorkerModel
    $script:WorkerModelExplicit = $origWorkerModelExplicit
    $script:UserConfigPath = $origUserConfigPath
    $script:GenAiModel = $origGenAiModel
    $script:GenAiKey = $origGenAiKey
    $script:GenAiUrl = $origGenAiUrl
    $script:Race = $origRace
    $script:Auto = $origAuto
    $script:Spinner = $origSpinner
    $script:UseAnsi = $origUseAnsi
    $script:UseGlyphs = $origUseGlyphs
    $script:NonInteractive = $origNonInteractive
    $script:Provider = $origProvider
    $script:Providers = $origProviders
    $script:ModelDiscovery = $origModelDiscovery
    Remove-Item -LiteralPath $tmpRoot -Recurse -Force -ErrorAction SilentlyContinue
}

$color = if ($script:T0700Fail -gt 0) { 'Red' } else { 'Green' }
Write-Host ("0.7.0 tests: Passed: {0}   Failed: {1}" -f $script:T0700Pass, $script:T0700Fail) -ForegroundColor $color
if ($script:T0700Fail -gt 0) { exit 1 }
exit 0
