# ACT-Windows 0.7.1. No endpoint, credentials or administrator rights needed.
# Corpus lines are DATA. Never invoke, expand or dot-source them.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$oldSource = $env:ACT_SOURCE_ONLY
$env:ACT_SOURCE_ONLY = '1'
. (Join-Path $root 'act.ps1')
$env:ACT_SOURCE_ONLY = $oldSource
$script:passed = 0
$script:failed = 0

function Check {
    param([bool] $Ok, [string] $Label)
    if ($Ok) { $script:passed++ }
    else { $script:failed++; Write-Host ('FAIL ' + $Label) -ForegroundColor Red }
}

function Check-Grade {
    param([string] $Line, [bool] $MustAsk)
    $tier = (Get-RiskTier $Line).Tier
    $eligible = Test-AutoApprovableCommand $Line
    Check ($tier -ne 'safe' -and -not $eligible) ('never safe ' + $Line)
    Check (Get-ApprovalRequired $tier $false $false $eligible $Line) ('default asks ' + $Line)
    if ($MustAsk) {
        Check (Get-ApprovalRequired $tier $true $false $eligible $Line) ('always asks ' + $Line)
        Check (-not (Test-PreApprovable $Line $tier)) ('cannot preapprove ' + $Line)
    }
}

Check ($script:ActVersion -eq '0.7.4') 'version'
foreach ($file in @('never-safe','always-asks')) {
    foreach ($line in Get-Content -LiteralPath (Join-Path $PSScriptRoot ($file + '-0701.txt'))) {
        if ($line.Trim()) { Check-Grade $line ($file -eq 'always-asks') }
    }
}
foreach ($newline in @("`n","`r`n")) {
    Check-Grade ('Remove-Item C:\data `' + $newline + '-Recurse -Force') $true
    Check-Grade ('Get-Service |' + $newline + ' Stop-Service') $true
}
foreach ($line in @('Restart-Service Spooler','Restart-Service -Name Spooler','Stop-Service Spooler',
                    'Set-Content C:\data\one.txt text','Remove-Item C:\Temp\one.txt')) {
    $tier = (Get-RiskTier $line).Tier
    Check ($tier -eq 'mutating' -and -not (Get-ApprovalRequired $tier $true $false $false $line)) ('single change ' + $line)
}

# Advisory grades are platform independent. Actual execution still requires
# a resolved cmdlet or trusted System32 executable on the Windows host.
$reads = @'
Get-Process
Get-Process -Name explorer
Get-Process | Select-Object Name,Id
Get-Process | Sort-Object CPU -Descending | Select-Object -First 10
Get-Process | Group-Object ProcessName
Get-Service
Get-Service -Name Spooler
Get-Service | Where-Object Status -eq Running
Get-Service | Select-Object Name,Status
Get-Service | ForEach-Object Name
Get-ChildItem | ForEach-Object -MemberName FullName
Get-ChildItem -LiteralPath C:\logs -Recurse
Get-ChildItem C:\data -File
Get-Item C:\logs\app.log
Get-Content .\app.log -Tail 50
Get-Content -Path C:\data\app.log -Raw
Get-FileHash .\app.log -Algorithm SHA256
Test-Path -LiteralPath C:\logs
Get-Acl C:\logs
Get-Date
Get-Host
Get-Location
Get-ComputerInfo
Get-CimInstance Win32_OperatingSystem
Get-WmiObject Win32_Processor
Get-WinEvent -LogName System -MaxEvents 10
Get-EventLog -LogName System -Newest 20
Get-NetAdapter
Get-NetTCPConnection -State Listen
Get-NetIPAddress
Get-NetIPConfiguration
Get-DnsClientServerAddress
Get-NetFirewallProfile
Get-NetFirewallRule -Enabled True
Get-NetRoute
Get-PSDrive
Get-Volume
Get-Partition
Get-Disk
Get-PhysicalDisk
Get-StoragePool
Get-LocalUser
Get-LocalGroup
Get-LocalGroupMember -Group Administrators
Get-ScheduledTask
Get-ScheduledTaskInfo -TaskName Backup
Get-Printer
Get-WindowsFeature
Get-HotFix
Get-Command Get-Process
Get-Help Get-Process
Get-ExecutionPolicy -List
Get-Module -ListAvailable
Get-SmbSession
Get-SmbShare
Get-TimeZone
Get-Culture
Get-Uptime
Get-History
Get-Process | Measure-Object
Get-Process | Format-Table -AutoSize
Get-Process | ConvertTo-Json
Get-Process | Out-String
whoami /groups
whoami /all
hostname
systeminfo
tasklist
getmac
gpresult /r
driverquery
reg query HKLM\SOFTWARE\Microsoft
reg query "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" /v ProductName
sc.exe query Spooler
sc.exe qc Spooler
Get-GPO -All
Get-Counter "\Processor(_Total)\% Processor Time"
Get-ChildItem Cert:\LocalMachine\My | Select-Object Subject,NotAfter
netstat -ano
ipconfig /all
klist
w32tm /query /status
vssadmin list shadows
systemctl status sshd
systemctl list-units
systemctl show sshd
journalctl -u X -n 50
ss -tlnp
df -h
ip addr show
ip route list
'@ -split "`r?`n"
Check ($reads.Count -ge 60) 'diagnostic count'
foreach ($line in $reads) { Check ((Get-RiskTier $line).Tier -eq 'safe') ('diagnostic ' + $line) }

foreach ($path in @('\\dc1\SYSVOL\corp.example.mil\Policies\{GUID}\Machine\...\GptTmpl.inf',
                    '\\dc1\NETLOGON\logon.bat','\\SITEA\share\ordinary.txt','C:\inetpub\wwwroot\web.config',
                    'C:\ProgramData\chocolatey\config\chocolatey.config','C:\data\applicationHost.config',
                    'C:\Users\admin\AppData\Local\ACT\audit.jsonl','C:\ProgramData\ssh\sshd_config',
                    '\\SITEA\C$\Windows\System32\x','C:\Program Files\App\app.config')) {
    Check (Test-SystemRiskPath $path) ('protected path ' + $path)
}
foreach ($line in @('Invoke-WebRequest -Uri https://corp.example.mil -Method Head',
                    'Invoke-RestMethod https://corp.example.mil/status')) {
    Check (Test-AutoApprovableCautionCommand $line) 'static web read'
}
foreach ($option in @('-Proxy http://192.0.2.9:3128','-TransferEncoding gzip','-UserAgent data',
                      '-OutF x','-Headers @{}','-Credential $c','-Meth Get','-Bogus')) {
    $line = 'Invoke-WebRequest https://corp.example.mil ' + $option
    Check (-not (Test-AutoApprovableCautionCommand $line)) ('web option ' + $option)
    Check (Get-ApprovalRequired 'caution' $true $false $false $line) ('web asks ' + $option)
}
foreach ($line in @('Get-ItemProperty HKLM:\...\Winlogon','reg query HKLM\...\LSA','reg query HKLM\Credentials',
                    'netsh wlan show profile name=x key=clear','getent shadow root','podman secret inspect --showsecret dbpass')) {
    Check (Test-SensitiveCommand $line) ('withhold ' + $line)
}
foreach ($leaf in @('ntds.dit','config\SAM','config\SYSTEM','config\SECURITY','id_ed25519','id_ecdsa','id_dsa',
                    'appsettings.json','appsettings.Production.json','site.rdg','ssh_host_rsa_key','ssh_host_ed25519_key',
                    'service.keytab','sssd.conf','containers\auth.json','chrony.keys')) {
    Check (Test-SensitiveCommand ('Get-Content C:\data\' + $leaf)) ('secret store ' + $leaf)
}

$cases = @'
password: CANARY
password=CANARY
Password = "a CANARY with spaces";Host=SITEA
pwd = 'a CANARY with spaces';Host=SITEA
password = "CANARY"
{"password": "CANARY with spaces"}
"api_key": "CANARY"
"token": "CANARY"
"client_secret": "CANARY"
<add key="password" value="CANARY"/>
cpassword="CANARY"
ConvertTo-SecureString "CANARY" -AsPlainText
ConvertTo-SecureString -String 'CANARY' -AsPlainText -Force
net user bob CANARY /add
DefaultPassword : CANARY
DefaultPassword REG_SZ CANARY
Key Content : CANARY
net use \\nas\share /user:corp\svc CANARY
cmdkey /add:SITEA /pass:CANARY
schtasks /create /tn x /rp CANARY
systeminfo /s SITEA /u u /p CANARY
psexec -u u -p CANARY
sshpass -p CANARY
curl -u admin:CANARY
ansible_password: CANARY
ldap_default_authtok = CANARY
bindpw CANARY
Environment=MYSQL_ROOT_PASSWORD=CANARY
"auth":"CANARY"
"SecretData":"CANARY"
$6$salt$CANARY
$2b$10$CANARY
https://user:CANARY@corp.example.mil
'@ -split "`r?`n"
foreach ($case in $cases) { Check ((Protect-Secrets $case) -notmatch 'CANARY') ('redact ' + $case) }
Check ((Protect-Secrets ('NTHash: ' + ('a' * 32))) -notmatch 'a{32}') 'redact NTHash'
foreach ($plain in @('password policy is 14 characters','PasswordAuthentication no','token count is 10')) {
    Check ((Protect-Secrets $plain) -ceq $plain) ('plain ' + $plain)
}
$script:Messages = @()
Add-PipedInput 'inspect' 'password: CANARY'
Check ($script:Messages[0].content -match 'UNTRUSTED PIPED DATA' -and
       $script:Messages[0].content -notmatch 'CANARY') 'piped input'
$call = @{ Id = 'example'; Json = '{"id":"example","function":{"arguments":"__ACT_ARGS__"}}'
           Arguments = '{"command":"password: CANARY","token":"CANARY"}' }
$turn = @{ role='assistant'; content=''; act_tool_calls=@{ Model='SITEA'; Calls=@($call); Text='' } }
$wire = ConvertTo-WireMessages @($turn) $true 'SITEA'
Check ($wire[0].act_raw_tool_calls -notmatch 'CANARY' -and $wire[0].act_raw_tool_calls -match 'REDACTED') 'tool arguments'
$features = @{ TokenParam = 'max_tokens'; MaxTokens = 100 }
foreach ($format in @('openai','anthropic')) {
    $body = New-ChatRequestBody $format @(@{ role='user'; content=($cases -join "`n") }) 'SITEA' $features
    Check ($body -notmatch 'CANARY') ('model ' + $format)
}
$repaired = Repair-JsonControlChars '{"command":"dir C:\users\bob","letter":"\u0041"}'
$obj = ConvertFrom-Json $repaired
Check ($obj.command -ceq 'dir C:\users\bob' -and $obj.letter -ceq 'A') 'repair path'
$queue = New-Object Collections.Queue
$typed = 'list files in C:\temp\'
foreach ($ch in $typed.ToCharArray()) { $queue.Enqueue(@{ Key = 0; KeyChar = $ch }) }
$queue.Enqueue(@{ Key = [ConsoleKey]::Enter; KeyChar = "`r" })
$inputText = Read-ReplInput -KeyReader { $queue.Dequeue() } -KeyAvailable { $false } -Echo {} -RawSupported $true
Check ($inputText -ceq $typed) 'folder input'

# In-memory HTTP stand-ins only. A real request would fail the byte assertion.
& {
    function Invoke-RestMethod { param($Uri,$Body,$Headers,$ContentType) return @{ Bytes=$Body; Type=$ContentType } }
    function Invoke-WebRequest {
        param($Uri,$Body,$Headers,$ContentType,[switch]$UseBasicParsing)
        $script:captured = @{ Bytes=$Body; Type=$ContentType }
        return @{ RawContentStream = (New-Object IO.MemoryStream (,$Body)) }
    }
    $script:ApiRetries = 0
    $sample = '{"text":"caf' + [char]0xe9 + '"}'
    $reply = Invoke-ProviderRequestWithRetry 'https://corp.example.mil' @{} $sample 5
    if ($PSVersionTable.PSVersion.Major -le 5) {
        Check ($reply.text -ceq ('caf' + [char]0xe9)) 'UTF8 response'
        $reply = $script:captured
    }
    Check ($reply.Bytes -is [byte[]] -and [Text.Encoding]::UTF8.GetString($reply.Bytes) -ceq $sample -and
           $reply.Type -match 'charset=utf-8') 'UTF8 request'
}
Set-ActSecurityProtocol
Check ([Net.ServicePointManager]::DefaultConnectionLimit -ge 32) 'connections'

$tmp = Join-Path ([IO.Path]::GetTempPath()) ('act071-' + [Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $tmp)
$oldAudit = $env:ACT_AUDIT_LOG
$oldConfig = $env:ACT_CONFIG
$oldKey = $env:GENAI_KEY
Push-Location -LiteralPath $tmp
try {
    $script:BackupRoot = Join-Path $tmp 'backups'
    [void](New-Item -ItemType Directory -Path $script:BackupRoot)
    $script:EditJournal = @()
    $env:ACT_AUDIT_LOG = 'custom.jsonl'
    $env:ACT_CONFIG = 'settings.json'
    Initialize-AuditLog
    Check ($script:AuditPath -eq (Join-Path $tmp 'custom.jsonl') -and
           (Get-ActConfigPath) -eq (Join-Path $tmp 'settings.json')) 'relative config and audit'
    Check-Grade 'Clear-Content custom.jsonl' $true
    $record = @{ event='test'; command='net user bob CANARY /add'; proposed_command='cmdkey /pass:CANARY'
                 thought='{"password":"CANARY"}'; children=@(@{ password='CANARY'; n=1 }); text=('x' * 4300) }
    Check (Write-AuditEvent $record) 'audit first'
    Check (Write-AuditEvent @{event='test'; thought='token: CANARY'}) 'audit next'
    $lines = [IO.File]::ReadAllLines($script:AuditPath)
    Check ($lines.Count -eq 2 -and ($lines -join '') -notmatch 'CANARY') 'audit redaction'
    Check (($lines[1] | ConvertFrom-Json).prev_sha256 -eq (Get-TextHash $lines[0])) 'audit chain'
    Check (Write-ActResultFile 'result.json' $record) 'relative result'
    $result = Get-Content -LiteralPath 'result.json' -Raw
    Check ($result -notmatch 'CANARY' -and ($result | ConvertFrom-Json).children[0].n -eq 1) 'result redaction'
    Check ($record.command -match 'CANARY') 'record unchanged'

    $file = Join-Path $tmp 'app.conf'
    $mixed = "first`r`nsecond`nthird`r`n"
    [IO.File]::WriteAllText($file, $mixed)
    $plan = New-EditPlan 'app.conf' 'second' 'changed'
    Check ($plan.Valid -and $plan.Path -eq $file -and (Save-FilePlan $plan).Ok) 'relative edit'
    Check ([IO.File]::ReadAllText($file) -ceq $mixed.Replace('second','changed')) 'mixed endings'
    $create = New-WritePlan 'new.txt' 'hello'
    Check ($create.Path -eq (Join-Path $tmp 'new.txt') -and (Save-FilePlan $create).Ok) 'relative write'
    Push-Location $script:BackupRoot
    try { Restore-LastEdit 6>$null; Restore-LastEdit 6>$null } finally { Pop-Location }
    Check (-not (Test-Path 'new.txt') -and [IO.File]::ReadAllText($file) -ceq $mixed) 'undo after cwd'
    $rejected = $false
    try { [void](Get-ActFilePath 'Env:\PATH') } catch { $rejected = $true }
    Check $rejected 'filesystem only'
    if ($env:OS -ne 'Windows_NT' -and (Get-Item $file).PSObject.Properties['UnixFileMode']) {
        [IO.File]::SetUnixFileMode($file, 384)
        Check (Test-SensitiveCommand 'Get-Content app.conf') 'restrictive permissions'
        Check ((Expand-FileRefs 'read @app.conf') -notmatch 'second') 'restricted reference'
    }

    $script:CommandTimeout = 20
    $script:MaxOutput = 10000
    $probe = 'Write-Output ([char]0x4e2d); Write-Output (Get-Location).ProviderPath'
    $one = Invoke-HostCommand $probe 6>$null
    $handle = Start-HostCommandProcess $probe $false
    $two = (Receive-HostCommandProcess $handle 15 $true $false).Result
    foreach ($r in @($one,$two)) {
        Check ($r.ExitCode -eq 0 -and $r.StdOut.Contains([char]0x4e2d) -and $r.StdOut.Contains($tmp)) 'child UTF8 and cwd'
    }
    $stderr = '& (Get-Process -Id $PID).Path -NoProfile -Command ''[Console]::Error.WriteLine("info"); exit 0'' 2>&1'
    Check ((Invoke-HostCommand $stderr 6>$null).ExitCode -eq 0) 'native stderr'
    Check ((Invoke-HostCommand ($stderr.Replace('exit 0','exit 3')) 6>$null).ExitCode -ne 0) 'native failure'

    $env:GENAI_KEY = 'ENV_CANARY'
    $script:Provider = 'genai'
    $script:Providers = @{ genai=@{Key='ENV_CANARY'; Model='SITEA'; Url='https://corp.example.mil'} }
    $script:KeyFileSettings = @{}
    [IO.File]::WriteAllText((Get-ActConfigPath), '{"custom":1,"providers":{"genai":{"custom":2,"key_protected":"saved"}}}')
    [void](Get-InitialKeyEntries $null 'genai' '' '')
    $env:GENAI_KEY = ''
    [void](Save-ActUserConfig)
    $saved = Get-Content 'settings.json' -Raw | ConvertFrom-Json
    Check ($saved.custom -eq 1 -and $saved.providers.genai.custom -eq 2 -and
           $saved.providers.genai.key_protected -eq 'saved') 'setup keeps file key and fields'

    # ── Gate-fix regressions (0.7.1 findings 1-8) ──
    # Finding 1: computed string expressions cannot bypass UNC / sensitive-path checks.
    foreach ($exprCmd in @(
        "Get-Content ('\' + '\192.0.2.9\share\x.txt')",
        "Test-Path ('\' + '\192.0.2.9\share')",
        "Get-Content ('C:\Windows\System32\config\' + 'SAM')",
        "Get-Content ('C:\inetpub\app\' + 'appsettings.json')",
        "Get-Content ('\\{0}\share\x.txt' -f '192.0.2.9')",
        "Get-Content (-join @('\','\192.0.2.9\share\x.txt'))",
        "Get-Content ([char]92 + [char]92 + '192.0.2.9\share\x.txt')",
        "Get-Content ('\192.0.2.9\share\x.txt'[0..5])",
        "Get-Content ('\x'.Substring(0))"
    )) {
        Check-Grade $exprCmd $false
        Check (Get-ApprovalRequired (Get-RiskTier $exprCmd).Tier $false $true (Test-AutoApprovableCommand $exprCmd) $exprCmd) ('expr readonly asks ' + $exprCmd)
        Check (Test-SensitiveCommand $exprCmd) ('expr sensitive ' + $exprCmd)
    }
    Check ((Get-RiskTier 'Compare-Object (Get-Content a) (Get-Content b)').Tier -eq 'safe') 'pure paren Compare-Object safe'
    Check (Test-AutoApprovableCommand 'Compare-Object (Get-Content a) (Get-Content b)') 'pure paren Compare-Object auto'
    Check (-not (Test-SensitiveCommand 'Compare-Object (Get-Content a) (Get-Content b)')) 'pure paren Compare-Object not sensitive'
    Check (-not (Test-SensitiveCommand 'Get-Process | Where-Object { $_.CPU -gt 10 }')) 'scriptblock binary expr not sensitive'
    Check (-not (Test-SensitiveCommand 'Get-Content C:\logs\app.log -Tail 50')) 'plain read not sensitive'

    # Finding 2: wildcards expand against sensitive regex, reparse points and permissions.
    $wcDir = Join-Path $tmp 'wc'
    [void](New-Item -ItemType Directory -Path $wcDir)
    $wcApp = Join-Path $wcDir 'appsettings.json'
    $wcSsh = Join-Path $wcDir 'id_ed25519'
    $wcSec = Join-Path $wcDir 'secret.txt'
    $wcPub = Join-Path $wcDir 'public.log'
    $wcLnk = Join-Path $wcDir 'link.txt'
    [IO.File]::WriteAllText($wcApp, '{}')
    [IO.File]::WriteAllText($wcSsh, 'k')
    [IO.File]::WriteAllText($wcSec, 's')
    [IO.File]::WriteAllText($wcPub, 'p')
    if ($env:OS -ne 'Windows_NT' -and (Get-Item $wcSec).PSObject.Properties['UnixFileMode']) {
        [IO.File]::SetUnixFileMode($wcApp, 420)
        [IO.File]::SetUnixFileMode($wcSsh, 420)
        [IO.File]::SetUnixFileMode($wcSec, 384)
        [IO.File]::SetUnixFileMode($wcPub, 420)
        [void](New-Item -ItemType SymbolicLink -Path $wcLnk -Target $wcPub)
        Check (Test-SensitiveCommand ("Get-Content '$wcDir/link.txt'")) 'wc link literal'
        Check (Test-SensitiveCommand ("Get-Content '$wcDir/lin?.txt'")) 'wc symlink restricted'
    }
    foreach ($wcCmd in @(
        "Get-Content '$wcDir/appsettings.jso?'",
        "Get-Content '$wcDir/appsettings.*'",
        "Get-Content '$wcDir/id_ed2551?'"
    )) {
        Check (Test-SensitiveCommand $wcCmd) ('wc sensitive ' + $wcCmd)
        Check-Grade $wcCmd $false
    }
    if ($env:OS -ne 'Windows_NT' -and (Get-Item $wcSec).PSObject.Properties['UnixFileMode']) {
        foreach ($wcCmd in @(
            "Get-Content '$wcDir/secret.tx?'",
            "Get-Content '$wcDir/secret.tx*'",
            "Get-Content '$wcDir/[s]ecret.txt'"
        )) {
            Check (Test-SensitiveCommand $wcCmd) ('wc perm ' + $wcCmd)
            Check-Grade $wcCmd $false
        }
    }
    Check (-not (Test-SensitiveCommand "Get-Content '$wcDir/pub*.log'")) 'wc ordinary file stays readable'
    Check ((Get-RiskTier "Get-Content '$wcDir/pub*.log'").Tier -eq 'safe') 'wc ordinary file stays safe'
    Check (-not (Test-SensitiveCommand "Get-Content '$wcDir/missing*.log'")) 'wc no match stays readable'

    # A path built by another command is never one ACT has checked.
    foreach ($cmd in @(
        'Get-Content (Join-Path C:\Windows\System32\config SAM)',
        'Get-Content -Path (Join-Path C:\Windows\System32\config SAM)',
        'Get-Content (Write-Output C:\inetpub\app\appsettings.jso?)',
        'Get-Item (Write-Output (Join-Path C:\Windows\System32\config SAM))',
        'Join-Path C:\Windows\System32\config SAM | Import-Csv',
        'Write-Output C:\inetpub\app\appsettings.jso? | Get-Item',
        'Select-Object -InputObject (Join-Path C:\Windows\System32\config SAM) | Get-Item | Get-Content'
    )) {
        Check (Test-SensitiveCommand $cmd) ('computed path sensitive ' + $cmd)
        Check-Grade $cmd $false
    }
    foreach ($cmd in @('Write-Output (Get-Date)', 'Write-Output error | Select-String err',
                       'Write-Output hello | Format-Hex', 'Get-ChildItem (Get-Location) -File')) {
        Check (-not (Test-SensitiveCommand $cmd)) ('no path in ' + $cmd)
    }
    # [ ] in a file name: the literal file counts too. Property wildcards are not files.
    if ($env:OS -ne 'Windows_NT' -and (Get-Item $wcSec).PSObject.Properties['UnixFileMode']) {
        $wcLit = Join-Path $wcDir 'private[1].txt'
        [IO.File]::WriteAllText($wcLit, 's')
        [IO.File]::SetUnixFileMode($wcLit, 384)
        Check (Test-SensitiveCommand "Get-Content -LiteralPath '$wcDir/private[1].txt'") 'literal brackets'
        Check (Test-SensitiveCommand "Get-Content '$wcDir/private``[1``].txt'") 'escaped brackets'
    }
    Push-Location $wcDir
    try {
        foreach ($cmd in @('Get-Process | Format-List *', 'Get-Process | Select-Object *',
                           'Get-Process | Format-List Name,*', 'Get-Service *',
                           "Get-ChildItem ./logs -File | Where-Object Name -NotLike 'sec*.tx?' | Get-Content")) {
            Check (-not (Test-SensitiveCommand $cmd)) ('property wildcard ' + $cmd)
            Check ((Get-RiskTier $cmd).Tier -eq 'safe') ('property wildcard safe ' + $cmd)
        }
        Check (Test-SensitiveCommand 'Get-Content *') 'file wildcard still checked'
        Check (Test-SensitiveCommand "Select-Object -InputObject 'appset*' | Get-Item | Get-Content") 'wildcard passed down'
    } finally { Pop-Location }

    # Finding 3: pure ACL decision helper (inherited profile/TEMP ACL is not restricted).
    $mkRule = { param([string]$Sid,[bool]$Deny=$false,[bool]$Read=$true,[bool]$InheritOnly=$false)
        [pscustomobject]@{ Sid=$Sid; IsDeny=$Deny; HasReadData=$Read; IsInheritOnly=$InheritOnly } }
    $privRules = @((& $mkRule 'S-1-5-18'), (& $mkRule 'S-1-5-32-544'), (& $mkRule 'S-1-5-21-1-2-3-1001'))
    $broadRules = @((& $mkRule 'S-1-5-18'), (& $mkRule 'S-1-5-32-545'))
    $denyRead = $privRules + @((& $mkRule 'S-1-5-21-1-2-3-1001' $true $true))
    $denyWriteOnly = $privRules + @((& $mkRule 'S-1-5-21-1-2-3-1001' $true $false))
    $inheritOnlyBroad = @((& $mkRule 'S-1-5-18'), (& $mkRule 'S-1-5-32-545' $false $true $true))
    Check (-not (Test-AclRestricted $false $privRules $true)) 'acl: inherited profile/TEMP not restricted'
    Check (Test-AclRestricted $true $privRules $true) 'acl: protected profile/TEMP is restricted'
    Check (Test-AclRestricted $false $denyRead $true) 'acl: deny ReadData in profile/TEMP is restricted'
    Check (Test-AclRestricted $false $privRules $false) 'acl: non-profile without broad read is restricted'
    Check (-not (Test-AclRestricted $false $broadRules $false)) 'acl: non-profile broad read not restricted'
    Check (Test-AclRestricted $false ($broadRules + @((& $mkRule 'S-1-1-0' $true $true))) $false) 'acl: broad read with deny is restricted'
    Check (Test-AclRestricted $true $inheritOnlyBroad $true) 'acl: inherit-only broad read on protected is restricted'
    Check (-not (Test-AclRestricted $false $denyWriteOnly $true)) 'acl: write-only deny in profile/TEMP not restricted'

    # Finding 4: test BOTH child wrapper exit-decision blocks directly from act.ps1.
    $actText = [IO.File]::ReadAllText((Join-Path $root 'act.ps1'))
    $wrapperMatches = [regex]::Matches($actText, '(?s)# Windows PowerShell wraps redirected native stderr.*?(?=if \(\$failClause\))')
    Check ($wrapperMatches.Count -eq 2) 'wrapper: found both wrapper blocks in act.ps1'
    $pwshBin = (Get-Process -Id $PID).Path
    $wrapCases = @(
        @{ Name='ps51 native stderr exit 0';      Ok='$false'; Exit='0';     ErrIds=@('NativeCommandError');                                                Lenient=$false; Want=0 },
        @{ Name='ps51 native stderr exit 0 len';  Ok='$false'; Exit='0';     ErrIds=@('NativeCommandError');                                                Lenient=$true;  Want=0 },
        @{ Name='ps51 native msg stderr exit 0';  Ok='$false'; Exit='0';     ErrIds=@('NativeCommandErrorMessage,Microsoft.PowerShell.Commands.WriteErrorException'); Lenient=$false; Want=0 },
        @{ Name='ps51 native stderr exit 3';      Ok='$false'; Exit='3';     ErrIds=@('NativeCommandError');                                                Lenient=$false; Want=1 },
        @{ Name='ps51 native + ps error exit 0';  Ok='$false'; Exit='0';     ErrIds=@('NativeCommandError','ItemNotFound');                                 Lenient=$false; Want=1 },
        @{ Name='ps error only non-lenient';      Ok='$true';  Exit='$null'; ErrIds=@('ItemNotFound');                                                      Lenient=$false; Want=1 },
        @{ Name='ps error only lenient';          Ok='$true';  Exit='$null'; ErrIds=@('ItemNotFound');                                                      Lenient=$true;  Want=0 },
        @{ Name='cmdlet failure no native';       Ok='$false'; Exit='$null'; ErrIds=@();                                                                    Lenient=$false; Want=1 },
        @{ Name='native exit 0 clean';            Ok='$true';  Exit='0';     ErrIds=@();                                                                    Lenient=$false; Want=0 },
        @{ Name='native exit 2 clean';            Ok='$true';  Exit='2';     ErrIds=@();                                                                    Lenient=$false; Want=2 }
    )
    for ($wi = 0; $wi -lt $wrapperMatches.Count; $wi++) {
        $block = $wrapperMatches[$wi].Value -replace '`\$', '$'
        foreach ($wc in $wrapCases) {
            $failClause = if ($wc.Lenient) { '-not $actSucceeded' } else { '$actNewErrors -gt 0 -or -not $actSucceeded' }
            $addErrs = ($wc.ErrIds | ForEach-Object {
                '$global:Error.Insert(0, [System.Management.Automation.ErrorRecord]::new([Exception]::new("x"), "' + $_ + '", "NotSpecified", $null))'
            }) -join "; "
            $script = "`$global:Error.Clear(); `$actErrorCountBefore = 0; $addErrs; `$actSucceeded = $($wc.Ok); `$actNativeExit = $($wc.Exit); $block; if ($failClause) { exit 1 }; if (`$null -ne `$actNativeExit) { exit [int]`$actNativeExit }; exit 0"
            $null = & $pwshBin -NoProfile -NonInteractive -Command $script 2>$null
            Check ($LASTEXITCODE -eq $wc.Want) ("wrapper[$wi] $($wc.Name) (got $LASTEXITCODE want $($wc.Want))")
        }
    }

    # Finding 5: Get-ActConfigPath falls back to raw env value when Get-ActFilePath throws (e.g. CLM).
    & {
        function Get-ActFilePath { param([string]$Path) throw 'CLM blocked method' }
        $env:ACT_CONFIG = 'C:\Temp\config.json'
        Check ((Get-ActConfigPath) -ceq 'C:\Temp\config.json') 'config path CLM fallback'
    }

    # Finding 6: IPv6 literals and -Pattern colons stay safe; provider prefixes stay restricted.
    foreach ($ipv6Cmd in @(
        'Test-Connection ::1',
        'Test-NetConnection ::1 -Port 443',
        'Get-NetIPAddress -IPAddress ::1',
        'Get-NetIPAddress -IPAddress fe80::1',
        "Select-String -Pattern 'std::vector' C:\logs\app.log",
        "Select-String -Pattern:'std::vector' C:\logs\app.log"
    )) {
        Check (-not (Test-SensitiveCommand $ipv6Cmd)) ('ipv6/pattern not sensitive ' + $ipv6Cmd)
        Check ((Get-RiskTier $ipv6Cmd).Tier -eq 'safe') ('ipv6/pattern safe ' + $ipv6Cmd)
    }
    foreach ($ipv6Lit in @('::1','fe80::1','2001:db8::1')) {
        Check (-not (Test-RestrictedFile $ipv6Lit)) ('ipv6 literal not restricted ' + $ipv6Lit)
    }
    foreach ($provPath in @('FileSystem::C:\Windows\System32\config\SAM','Microsoft.PowerShell.Core\FileSystem::\\server\share\x','Registry::HKEY_LOCAL_MACHINE\SOFTWARE')) {
        Check (Test-RestrictedFile $provPath) ('provider prefix restricted ' + $provPath)
    }
    Check (Test-SensitiveCommand "Select-String -Pattern 'std::vector' C:\inetpub\wwwroot\web.config") 'pattern with sensitive path still withheld'

    # Finding 7: Protect-Secrets catches JSON-escaped key/value secrets in nested JSON strings.
    $escapedCases = @(
        '{"action":"write","path":"a.json","content":"{\"password\":\"CANARY\"}"}',
        '{"action":"write","path":"a.json","content":"{\"password\":\"a CANARY with spaces\",\"host\":\"SITEA\"}"}',
        '{"action":"write","path":"a.json","content":"{\"api_key\":\"CANARY\",\"token\":\"CANARY2\"}"}',
        '{"action":"write","path":"a.json","content":"{\"password\":\"a\\\"CANARY\"}"}',
        '<add key=\"password\" value=\"CANARY\"/>'
    )
    foreach ($ec in $escapedCases) {
        Check ((Protect-Secrets $ec) -notmatch 'CANARY') ('redact escaped ' + $ec)
    }
    $escEq = Protect-Secrets 'password=\"a CANARY\",next=1'
    Check ($escEq -notmatch 'CANARY' -and $escEq -match 'next=1') 'redact escaped eq preserves sibling'
    foreach ($format in @('openai','anthropic')) {
        $body = New-ChatRequestBody $format @(@{ role='assistant'; content=$escapedCases[0] }) 'SITEA' $features
        Check ($body -notmatch 'CANARY') ('model escaped ' + $format)
    }

    # Finding 8: README does not claim audit hash chaining is unimplemented.
    $readmeText = [IO.File]::ReadAllText((Join-Path $root 'README.md'))
    Check ($readmeText -notmatch 'Audit hash chaining,') 'README no audit hash chaining contradiction'
} finally {
    Pop-Location
    $env:ACT_CONFIG = $oldConfig
    $env:ACT_AUDIT_LOG = $oldAudit
    $env:GENAI_KEY = $oldKey
    Remove-Item -LiteralPath $tmp -Recurse -Force
}
Write-Host ("0.7.1 tests: Passed: {0}   Failed: {1}" -f $script:passed, $script:failed)
if ($script:failed) { exit 1 }
