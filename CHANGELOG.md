# Changelog

## 0.7.4 — 2026-12-29

**To set up:** nothing.

- **Runbooks (ported from ACT for Linux 0.7.4):** `:runbook FILE`, `:runbook` (paste mode,
  same reader as `:paste`), `:runbook resume`, and `-Runbook FILE` turn a messy text runbook
  into ordered `CHECK` / `CHANGE` / `YOU` steps and walk them in code with a fresh context
  per step.
- **Text files only:** UTF-8 (with or without BOM) and UTF-16 (with BOM), up to 256 KiB.
  `.pdf`, `.doc`, `.docx`, `.rtf`, `.odt`, `.xls`, `.xlsx`, `.ppt`, `.pptx`, and `.msg` are
  refused before opening in one line (`ACT-RUNBOOK: ... save it as text or paste it`). Any
  other file containing NUL bytes or NUL characters is refused in one line. Runbook text
  never pulls in other files: `@file` references are not expanded in a runbook step.
- **Safety and verification:** one parse model call (+1 retry) with strict line coverage,
  source order, no crossing ranges, and no duplicates. Untrusted runbook text can never
  approve actions, enable auto mode, or change rules. `CHECK` steps force confirmation for
  any non-read-only command or edit using merged risk even with `-Auto`. `CHANGE` no-change
  finishes require a fresh interactive `[y]` (never `-Auto`, `-Allow`, piped input, or
  `-NonInteractive`). Guarded tasks use merged risk for `run`, `batch`, and `wait_job`.
  Failed changing commands stay failed until a related recovery change is verified; empty
  scopes are never cleared by unrelated reads. All shown/saved lists, doubts, left-out
  lines, and failure outputs are redacted before cutting.
- **Path proof hint:** verification hints name `Test-Path -LiteralPath <path>` with
  `"expect_contains":"True"` or `"False"`.
- **Undo, state, and exit codes:** state and reports are saved atomically beside the audit
  log (`runbooks\`) using the existing directory protection. `:undo` applies to this session
  only; after resume, saved backup paths are listed for manual restore (`:backups`).
  A resumed runbook runs in the folder it was started in; the session's folder is put back
  afterwards.
  `-NonInteractive` exits `0` (all ok), `2` (bad/refused file or setup), `3` (model error),
  `4` (failed/refused/unconfirmed/interrupted), `5` (doubts), `6` (manual `YOU` step).
  `-ResultFile` adds `steps` to `act.result/1` (additive) and uses the `runbook_finish`
  summary.
- **Steps shown one by one:** a normal task with two or more planned steps now prints
  `Step 2 of 4  CHECK  <what the step does>` and then `OK` or `FAILED` with one line of
  proof, as ACT for Linux does. These lines take the place of the plan list. Off with
  `-Quiet`, `-ResultFile`, in workers and when output is redirected. A runbook prints its
  own step lines.
- **Compatibility:** Windows PowerShell 5.1 and PowerShell 7, plain ASCII, LF line endings.
  Under Constrained Language Mode a runbook is refused in one line (ACT runs no commands
  there).

## 0.7.3 — 2026-12-28

**To set up:** nothing.

- A plain yes approves the proposed change for one step. ACT asks again if the
  question changes. Dangerous commands still need their own approval.
- If you decline a change, ACT shows what it found and stops without calling the model again.
- ACT can inspect a folder again and try another cleanup. It checks for a real gain
  in free space on the same drive or a file it saw shrink or disappear. It still checks
  any expected text. It stops after six changes if it cannot verify the result.
- ACT accepts missing or empty exit code checks and several reads for one step.
  If a check shows no work is needed, ACT can finish by explaining why.
- After four replies without progress, ACT tells the model what to do next. After
  four more, it stops. Waiting for a running job does not count against this limit.
- ACT rolls back failed log writes and preserves a cut-off line with an `audit_repaired`
  record. If the audit disk fills up during a write, ACT explains how to restore
  logging and keeps the chosen audit path.

**Terminal Markdown answer formatting (matching ACT Linux 0.7.3)**

- **Readable answers:** final answers, prose summaries and operator questions are formatted
  for interactive consoles after `ConvertTo-SafeTerminalText` control-character cleanup.
  Files, `-ResultFile` JSON, history, audit log, workers and redirected output keep raw text.
- **Tables and colours:** aligned GFM tables with right-aligned `---:` numeric columns,
  wrapping at spaces/delimiters with a thin divider between wrapped rows, `Header: value`
  block fallback when too narrow, and no trailing spaces. Severity and `Use%`/`Used%` colours
  trigger only at the start of a cell or bold span (never `not running`, `0 failed`, or
  `No error`). Accent is `Cyan` on dark backgrounds and `DarkCyan` on light ones.
- **Safe content preservation:** fenced and indented code blocks, inline code, globs,
  `__init__`, `/var/log/**`, `logs/**/a`, Windows backslash paths, `C:\Users\*\AppData`,
  unclosed `**` and unclosed fences are preserved unchanged. `**C:\Temp is full.**` renders
  bold.
- **Controls and compatibility:** set `ACT_FORMAT=0` (or `false`/`no`/`off`) to print raw
  text. `NO_COLOR` and `mono` keep layout without colour and preserve backticks. ISE or hosts
  without a width default to 80 columns; non-UTF-8 consoles and `ACT_GLYPHS=0` use `-` for
  bullets and rules. Any renderer error falls back to sanitized raw text. CLM-safe, pure
  ASCII additions, Windows PowerShell 5.1 and PowerShell 7 compatible.

## 0.7.2 — 2026-12-26

**Clear planner and worker model selection, env override notices, and model fallback**

- **No hidden third model:** steps and delegated tasks run on the worker model; the planner
  plans. The step execution model follows `-Model`, a session pick (`:model`, `:worker`,
  `:setup`), the provider's environment model variable (`GENAI_MODEL`, `ASKSAGE_MODEL`, or
  `GENAI_BETA_MODEL`), saved `worker_model`, saved `model`, and the default. `:worker off`
  returns to the next in that order. Automation with no saved roles and no worker given stays
  as in 0.7.1.
- **Immediate effect:** picks in `:model`, `:worker`, `:planmodel` and `:setup` take effect
  at once for the next step.
- **Visible overrides:** when an environment variable or `-Model` flag decides the model,
  `:model` and `:status` show `Worker model  <id>  (from <ENV_VAR> in your environment)` (or
  `(from -Model flag)`). After a pick or setup while the environment variable is set, ACT
  prints one yellow warning naming that variable.
- **Unavailable-model fallback:** when saved roles exist or the session is interactive, a
  403 model-access error or 404/400 unknown-model error (never 401/bad key, quota, content,
  or network errors) remembers the refused model for the session and retries the turn once
  on the saved worker, then the planner, skipping already refused models. If none remain,
  the error names the model, its origin, and `:model`. Approvals, grading, redaction and
  pseudonymization are unchanged.
- **Live pick lists:** menus and defaults never offer an unavailable old model when a live
  model list exists and does not contain it. Banner and `(planning on X; executing on Y)`
  show the true models.
- **No digits-only model IDs:** `:setup`, `:model`, interactive model selection, `:planmodel`
  and `:worker` never accept a digits-only value as a model name (with a list it must be a
  listed number; without a list it asks for the full model name; `:planmodel 0` stays `off`).
  Digits-only `model`, `plan_model` or `worker_model` values already saved in config are
  ignored at startup with one yellow warning naming them and `:setup`, without rewriting the
  file automatically (including non-interactive runs).

To set up: nothing; if `GENAI_MODEL` (or `ASKSAGE_MODEL` / `GENAI_BETA_MODEL`) is set in your
shell profile, remove it to keep choices saved by `:setup`, `:model` or `:worker`.
- Picking a model yourself, or a new key or URL in `:setup`, gives a model that was refused
  earlier another try. `:model` and `:status` name the model of delegated tasks when
  `-WorkerModel` or `ACT_WORKER_MODEL` makes it differ from the Worker model.

## 0.7.1 — 2026-12-25

**Security fixes for ACT Windows**

- ACT checks read commands and their options more closely. Auto asks before more
  bulk deletes, encoded commands, remote changes and actions that could lock you out.
  An ordinary restart of one service still runs without a prompt in Auto.
- ACT now hides more passwords and keys in model requests, piped input, audit records
  and results. Setup leaves environment keys out of the config file.
- ACT protects its own files and more system and shared paths. Each audit record
  links to the previous record. Windows can receive a second copy of approvals and
  results when an ACT event source already exists.
- Relative paths follow the PowerShell working folder. Edits keep untouched line endings.
  A folder ending in a backslash submits normally. ACT handles more Windows paths in JSON.
- Fixed UTF-8 handling, concurrent model requests and false failures from native
  programs that report progress on the error stream.

To set up: nothing

## 0.7.0 — 2026-12-20

**ACT - Agentic Command Tool 0.7.0** — menus, first-run setup, logging and backups shown,
`:exit`, and animated progress.

- **Name:** displayed everywhere as `ACT - Agentic Command Tool` (banner, `:help`, header
  comment, `README.md`).
- **Exit:** interactive sessions end with `:exit` or `:quit`; blank Enter re-prompts; Ctrl+C at
  the prompt clears the line. Banner and `:help` say `:exit to quit`.
- **Logging on by default:** stays at `%LOCALAPPDATA%\ACT\audit.jsonl`. `ACT_AUDIT_LOG=off`
  (exact word) is the only way to disable it, and the banner displays
  `Logging is OFF (ACT_AUDIT_LOG=off)` in red. Unwritable logs report one red line at startup
  naming the path and reason. One-shot runs print only the logging line to stderr unless quiet.
- **Backups and undo** — Windows shows `revert: :undo (this session only)`. Undo skips
  files whose SHA-256 changed after ACT wrote them and keeps the record for retry.
  It rejects backups outside the session folder and reparse points anywhere in either path.
  ACT retains backups in `%LOCALAPPDATA%\ACT\backups\<session>` until you delete them.
  The new `:backups` command lists this session's backups, the folder, and its total size.
- **Start banner:** fits 80 columns (shortens long paths with `~` and `...`), shows audit path
  (or red OFF/error line), backup folder, planner/worker models, `auto`/`race`, and quick
  commands ending with `:exit`.
- **First-run setup (`:setup`):** 4 numbered steps (`Step 1 of 4` .. `Step 4 of 4`) for API key,
  URL, planner model (live list; preselected first id with `neon` and not `orchestrator`, else
  current), and worker model (keeps explicit choices, otherwise preselects `helium` >
  `hydrogen` > planner). Offline fallback to typed entry. Persists planner and worker in
  `config.json` and ends with a summary.
- **`:model` menu, `:worker` alias, grouped `:help`:** `:model` opens a 6-item numbered menu
  (planner, worker, race, auto, setup, provider; Enter/`q` leaves). `:worker` aliases
  `:workermodel`. `:help` groups commands into `SESSION`, `MODELS`, `SAFETY & UNDO`, and
  `INPUT` with shortcut keys.
- **Animated progress:** main-thread spinner (no background runspace or cross-thread console
  I/O) driven from waiting loops with elapsed seconds and phase (`planning`,
  `running: <cmd 40 chars>`, `waiting on N workers`, `race: X/Y answered`). `ACT_SPINNER=0`
  disables it; no animation when output is redirected or non-interactive.
- **To set up:** nothing; logging and backups now live in `%LOCALAPPDATA%\ACT\audit.jsonl` and
  `%LOCALAPPDATA%\ACT\backups\<session>`.

## 0.6.28 — 2026-11-26

**Delegate: worker sub-agents**, the same behaviour and wording as ACT-Linux 0.6.28 (README,
"Delegate: worker sub-agents"). The model can hand a self-contained sub-task to a worker: a
fresh ACT loop with its own model, step budget and context that reports back once.

- **The action:** `{"action": "delegate", "task" | "tasks", "context", "mode": "read" | "normal",
  "why"}`, optional `model` and `max_steps`. In the tool schema, the strict schema and the prompt.
- **Safety:** a worker gets no more than its parent: the same risk classes, approval mode,
  `-Allow` list, `-ReadOnly`, key pool and endpoint. Read workers refuse anything that is not a
  proven read without asking; normal workers ask as the parent would (also under `-Auto`), and
  the prompt names the worker. A worker's question becomes its report (`needs: ...`); no
  background jobs. Esc cancels the worker and stops the parent; Ctrl+C stops both.
- **Runspaces:** one worker runs in ACT's runspace and the parent's state is put back after it;
  read tasks run at once in their own runspaces, loaded from the program image in memory, and
  are stopped and freed on Esc or Ctrl+C. A command still running when its worker stops is killed.
- **Limits:** `ACT_DELEGATE_MAX_STEPS` (25), `ACT_DELEGATE_DEPTH` (2), `ACT_DELEGATE_MAX` (8 per
  task), `ACT_DELEGATE_PARALLEL` (3 read workers at once), `ACT_DELEGATE_REPORT_CHARS` (4000),
  and the parent's remaining time.
- **Settings:** `ACT_WORKER_MODEL` / `-WorkerModel` / `:workermodel`, `ACT_DELEGATE` /
  `-NoDelegate` / `:delegate`; `:quiet` shows one line per worker; `:status` shows both.
- **Result file:** `act.result/1` gains a `delegations` list (additive; the schema stays 1).
- **Fixed on the way:** at a file-change approval, `[e]dit` now declines the change (it used to
  apply the original); an edit's diff is redacted before it reaches the model; a command still
  running when ACT is stopped (Ctrl+C) is killed, also in a read batch.
- **Stopping workers never holds the parent:** on Esc, runspaces still busy after 2 seconds (on
  Windows PowerShell 5.1 a web request in flight) finish stopping in a cleanup runspace; ACT waits
  for those (at most 15 seconds) before it exits.
- **Known limits (0.6.28):** a file change approved just before a worker's time ends can still be
  written if the save itself is slow; a model request retried just before a worker's time ends
  can still wait for its full request timeout (non-streaming); a background process started by an
  approved command can outlive the command (as without workers); live model discovery for a
  worker's `model` can take longer than the worker has left.
- **Read classifier:** `gpresult /h` and `/x` (report files), `Get-WindowsUpdateLog`,
  `Get-ClusterLog`, `Get-NetView` and `Test-ComputerSecureChannel -Repair` are no longer reads.
  Quoted secrets (`password="..."`, `token: '...'`) are redacted, also in an edit's diff and its
  preview. A host where ACT cannot time-limit a worker's prompt (no pollable console) answers no.
- **Self-tests:** the loopback mock gateway opens its runspace before it returns (a runspace
  count taken right after could miss it, a flaky "runspace is freed" failure on CI).
- **To set up:** nothing. Delegation is on; `ACT_DELEGATE=off` turns it off.

## 0.6.27 — 2026-11-16

No change. The version is kept in step with ACT-Linux 0.6.27 (Python 3.6 is supported there).

## 0.6.26 — 2026-11-15

**Key pools**, the same behaviour and wording as ACT-Linux 0.6.26. A provider can hold several
API keys, and ACT moves to the next one when a key is rate limited (README, "Key pools"). Keys
are issued to people: use only keys whose owners agreed, and ask the GenAI owners about a team
key.

- **Setup:** `api_keys` beside the saved key in a provider's record of `config.json` (a key,
  `{"key": "...", "label": "..."}` or `{"key_protected": "...", "label": "..."}`), or
  `GENAI_KEYS` / `GENAI_BETA_KEYS` / `ASKSAGE_KEYS` (comma or newline separated). One key behaves
  exactly as before. `:setup` keeps the file's `api_keys`.
- **Rotation:** `key_rotation` / `ACT_KEY_ROTATION`: `failover` (default, key 1 until it is
  limited) or `round-robin` (the next key for each request).
- **A rate-limited key** (429, a quota reply, 503 with `Retry-After`) is parked until its
  `Retry-After`, else `key_cooldown_seconds` / `ACT_KEY_COOLDOWN` (60). The request goes at once
  to the next free key. Every key parked: the usual `Retry-After` wait, for the first key free.
- **A refused key** (401/403) is dropped for the session when another key works for the same
  request, with one line naming its label. Every key refused: the error is reported as before.
- **Race mode and `ACT_PLAN_MODEL`** take a key per request; `:probe` asks with one key (the
  first not refused), as ACT-Linux.
- **`:keys`** shows labels, state (ok / parked until / refused) and requests this session.
  `:probe` and `:status` show labels only. A key is never printed.
- **`key_usage_log` / `ACT_KEY_USAGE_LOG`** (off by default): one JSON line per reply with time,
  provider, label, model, tokens and the local user name.
- **Redaction:** `Protect-Secrets` now removes every key ACT holds by its value (before 0.6.26
  only key shapes were caught: `Bearer ...`, `sk-...`). The result file and the audit log are
  scrubbed of keys too.
- **A bad key setting** stops ACT with `configuration error: ...`, as ACT-Linux (exit 2 there).
- Self-tests: 46 new (rotation, park and Retry-After, 401 and 403, every key parked, race,
  usage log, `:keys`, redaction, config parsing, Constrained Language Mode). The mock gateway can
  answer one API key only (`Auth`).

## 0.6.25 — 2026-10-21

Version matches ACT-Linux 0.6.25. That release makes `act` retry a reply cut off partway through
its body (Python's `IncompleteRead`, which crashed a run) instead of ending the run. `act.ps1`
already retried these: PowerShell reports them as `The response ended prematurely` (7) or
`The underlying connection was closed` (5.1), which its transient-failure check matches;
`act.ps1` behaves exactly as in 0.6.24.

## 0.6.24 — 2026-10-12

Version matches ACT-Linux 0.6.24. That release changes only ACT-Linux's Ansible content
(`podman_app_health.yml` finds the containers by itself); `act.ps1` behaves exactly as in 0.6.23.

## 0.6.23 — 2026-10-02

`:probe all` on GenAI.mil showed `full OK` for every Gemini model and yet `structured output
not supported (the reply was not a JSON object)` and `tool results not supported (the model did
not answer with a tool call)`: the probe accepted any HTTP 200, and the replies were most
likely empty because thinking used up the 4096-token output limit. Same behaviour and strings
as ACT-Linux 0.6.23.

- **`ACT_MAX_TOKENS=auto` is the new default:** 16384 for thinking models (Gemini 2.5 and
  later, `gpt-5*`, `o1`/`o3`/`o4`; AskSage-style ids match too), 4096 for every other model. A
  number still forces one limit for every model. A limit `:probe` learned for a model is used
  unless the variable is a number. `:status` and `:probe` show it
  (`output limit 16384 (thinking model)`). The `finish_reason: length` retry now raises the
  model's own limit (4x, at least 16384, at most 65536).
- **`:probe` judges by content:** `full OK` only when the reply carries a usable action;
  otherwise `full empty (finish_reason=..., reasoning N of M output tokens)` or `full no action
  (..., reply starts: "...")`. The feature tests say what came back the same way. A reply cut
  off by the output limit is tested again once with a higher limit (`OK (needed a higher
  output limit: N)`, recorded as `max_tokens` in the config file's `features`). A connection
  reset, timeout or HTTP 502/503/504 is retried once. `ACT_DEBUG=1` prints the first 600
  characters of every 200 body whose test failed.
- **`:probe a b,c`** tests several models (spaces and/or commas); names missing from the live
  model list get `(not in the provider's model list)`; nothing is recorded for a model that
  neither endpoint accepted, and the config file is not touched then.
- A dropped connection on PowerShell 7 ("An error occurred while sending the request", caused
  by "The response ended prematurely" / a reset) is now recognized as transient and retried,
  in tasks as well as in `:probe`.
- Run `:probe all` again after upgrading.

## 0.6.22 — 2026-10-02

Faster turns and fewer "the model refused and returned nothing" turns. ACT-Windows and
ACT-Linux implement the same behaviour, variable names, `:probe` lines and result-file field.

- **`ACT_TEMPERATURE=auto` is the new default.** Gemini 3 and later and the reasoning models
  (`gpt-5*`, `o1`/`o3`/`o4`, e.g. `gpt-5.4-gov`, `gpt-o3-mini-gov`) get no temperature (their
  vendor default); every other model still gets 0.2. Google's Gemini 3 developer guide
  recommends keeping Gemini 3 at its default 1.0 because lower values "may lead to unexpected
  behavior, such as looping or degraded performance". A number forces a value for every
  model, `default`/`omit` never sends one; `:status` and `:probe` show the effective value.
- **Streaming (`ACT_STREAM=auto|1|0`).** Interactive sessions stream OpenAI-format replies
  (not `-NonInteractive` runs unless `ACT_STREAM=1`), read with `HttpClient` and the same
  pending-`ReadAsync` + `Task.Wait(200)` loop as the capped output reader, so it works on
  Windows PowerShell 5.1 and real Windows sockets. Only a character counter is shown while the
  reply arrives; it is translated back from placeholders and sanitized as a whole as before.
  **Esc now cancels a streaming model call at once** by closing the connection (all racers in
  race mode); the task ends as cancelled (exit 4, result `cancelled`). Gateways and proxies
  that cannot stream fall back to a normal request by themselves (remembered per model, one
  grey note). `GENAI_TIMEOUT` and the new `ACT_MAX_API_RESPONSE` cap are enforced inside the
  read loop. The Anthropic format and Constrained Language Mode are not streamed.
- **`Retry-After` on 429/503** (seconds or HTTP-date) is honoured with 0-20% jitter, capped at
  the remaining turn budget, also in race mode, and Esc ends the wait. A quota/credit 429 is
  terminal at once (it used to be retried three times first).
- **Clearer errors.** A 404 that names the model or says retired/deprecated/does not exist is a
  model problem, not a missing endpoint: the other format is still tried once, then the first
  endpoint's reason leads, with a retired-alias hint. A 403 from the other endpoint during the
  automatic switch is reported after the first error instead of replacing it. A 401 adds
  "the key is invalid, missing or locked - run :setup with a new key".
- **finish_reason is read.** `length` (Anthropic `max_tokens`) without a usable action is
  retried once with a higher output limit (max(4 x ACT_MAX_TOKENS, 16384), at most 65536),
  kept for the model; a content filter / refusal / safety block is reported as such; an empty
  reply gets one rescue request with the action schema instead of tools - it no longer turns
  tools off for the model. New result-file key `model_retries`
  `{length, rescue, rate_limited, content_filter}` (always present; schema stays `act.result/1`).
- **Structured outputs (`ACT_JSON_MODE=auto|schema|object|0`, `1` = `auto`).** With tools off or
  refused, ACT asks for a strict `json_schema` of the action protocol (nullable optional
  fields; nulls are stripped before validation), then non-strict, then `json_object`, then
  nothing - learned per model and endpoint. Never together with `tools`.
- **Tool-result turns (`ACT_TOOL_RESULTS=auto|tool|user`).** A model's own tool call can be
  sent back verbatim (Gemini 3 `thought_signature` included, never masked) with the command
  output as a `role: "tool"` message and ACT's notes after it. One internal history is
  rendered per request and per model (race and plan model mix support safely; a model only
  ever gets its own calls back); a 400 about tool messages or thought signatures switches only
  that model to user messages and keeps its tools. `auto` uses tool turns for models `:probe`
  confirmed.
- **`:probe`** also tests streaming, structured output and tool-result turns and prints the
  temperature, one line each with what to do (usually nothing), and saves the results per
  model as `features` next to `formats` in an existing config file (never the key).
- **Constrained Language Mode:** the retry backoff and the new request code avoid `[Math]` and
  `[ref]` parsing, which CLM refuses; a non-streamed request with a Retry-After wait and an
  output-limit retry is tested end to end in a CLM child against the mock gateway.
- Tests: a loopback mock gateway (`TcpListener` on 127.0.0.1 in its own runspace) drives the
  real `Invoke-RestMethod` and `HttpClient` paths; the suite points `ACT_CONFIG` at a temp file
  and refuses to start if it would use the real config. The command classifier is unchanged
  (315 corpus commands, zero verdict changes).

## 0.6.21 — 2026-09-30

Hardening release from the full code review; parity with ACT-Linux 0.6.21 (there is no
Windows 0.6.20 release - the version matches ACT-Linux, whose 0.6.20 briefly let `--allow`
approve danger-tier commands). Read-only commands keep running unprompted - only specific
write/execute forms are gated.

- **Large output is read quickly.** The capped output reader keeps reading while data is
  arriving (one Windows pipe read returns only ~4 KB), so a command that prints megabytes no
  longer takes tens of seconds or runs into the command timeout.

- **Auto mode keeps its promise.** Danger-tier commands always ask, also under `-Auto`, and in
  non-interactive mode they are refused (exit 4). `-Allow` never approves them. The
  catastrophic matcher now also catches abbreviated parameters (`-Rec`), pipeline deletion,
  `.Delete($true)`, `robocopy /MIR`, `reg delete`, `sc delete`, event-log clearing,
  security-feature disabling, feature removal and `takeown`/`icacls` on system
  paths, shadow-copy deletion (`vssadmin delete shadows`, `wmic shadowcopy delete`) and
  `format X:`. `schtasks /delete` and `net user x /del` are danger tier too. Quoted or
  backtick-escaped native verbs and switches (`reg 'delete'`, `sc.exe "delete"`,
  `schtasks '/delete'`) are graded like the bare form, because PowerShell strips the quotes
  before the tool runs; an AST-proven read is exempt, so its quoted search text stays data.
  Help text, README and EXECUTION_MODEL now say the same thing.
- **Read-only commands are not gated by auto mode.** The danger tier that asks under `-Auto` is
  ACT's own classification: a model that labels a command "high" no longer stops an unattended
  run, and an AST-validated read never asks (a search for `'reg delete'`, a folder named
  `del`). Display-only forms stay unprompted: `icacls <path>` without a change switch,
  `robocopy ... /L`, `net localgroup administrators` (only `/add` is the danger tier).
- **System-location writes ask.** `edit`/`write` under Startup folders, PowerShell profiles,
  `System32\Tasks`, `drivers\etc` and the ProgramData Start Menu are always confirmed.
- **Terminal-safe output.** Escape sequences, control, bidi and zero-width characters in
  model text, plan steps and command output are stripped; in a command shown for approval
  they are made visible as `<U+XXXX>`.
- **Bounded child I/O.** Command output of a `run` is read with a size cap, and the wait for the
  pipes is bounded for every child (batch reads and background jobs are capped after reading), so a command that floods output or leaves a grandchild holding the pipe no longer
  exhausts memory or hangs ACT. Secret-looking environment variables are removed from child
  processes.
- **API key hygiene.** The key is sent only over https (or to this machine;
  `ACT_ALLOW_HTTP_KEY=1` overrides), redirects are never followed with credentials, and the
  TLS-bypass escape hatch now works on PowerShell 7 (per request, scoped to the listed host).
  `Retry-After` is honoured. A 400 that only mentions `max_tokens` in a value complaint no
  longer flips the parameter name, and features dropped on a guess are retried after a few
  requests instead of staying off for the session.
- **Audit log** tolerates a second writer: a sharing violation is retried briefly instead of
  refusing the run (writers still open it exclusively, so records never interleave).
- A saved key that cannot be decrypted (config copied to another user or machine) now says so.
- **Guidance files and the undo journal are ownership-checked.** `ProgramData\act_prompt` and
  `~\.act_prompt` (put in the model's system prompt) are ignored, with a warning, unless the
  owner is you/an administrator/SYSTEM and nobody else can write to them. The backup journal
  directory is locked to the current user and `:undo` refuses an untrusted backup.
- **More sensitive write targets.** `.ssh`, `authorized_keys`, `ProgramData\ssh`, `NTUSER.DAT`/
  `UsrClass.dat` and PowerShell profile scripts (all hosts) always ask. Under `-Auto`, an
  `edit`/`write` whose payload matches the catastrophic set asks too.
- **`ask` answers are secret-redacted** before they go back to the model.
- **Result file `tokens`** is now filled (provider-reported usage, null when none).
- **Output truncation semantics.** A command that prints more than the cap is allowed to finish
  and its output is marked `[output truncated: ...]` (exit code preserved); a process that keeps
  flooding far past the cap is killed and marked `[output exceeded ...]`.
- **Non-interactive stdin** is read with a bounded wait (`ACT_STDIN_WAIT`, default 5 s) so a
  scheduled run with no input never hangs.
- **Read-only regression corpus.** The self-test now carries 80+ everyday read-only commands
  (processes, services, event logs, network, disks, registry reads, native `whoami`/`tasklist`
  ...) that must stay auto-approvable and stay tier `safe`, and 60+ write/execute forms
  (`Set-Content`/`Out-File`/`Add-Content`, redirection, `Invoke-Expression`/`iex`,
  `Start-Process`, `Remove-Item` ...) that must stay gated.
- **Banner.** The start-up banner and splash no longer name an organization; set
  `ACT_BANNER_ORG` to show yours.
- `-Allow` never approves a danger-tier command (the same rule as ACT-Linux `--allow`).
- Known differences from ACT-Linux: git/`findstr`/cmd built-ins and PowerShell aliases (`ls`, `dir`,
  `gci`) are not on the unattended list and prompt without `-Auto` (unchanged since 0.6.19); ESC cancel of an in-flight model call is not
  implemented.
- Docs: new "Approved commands" README section, documented `ACT_MAX_TOKENS`, `ACT_FEWSHOT`,
  `ACT_PROSE_ANSWERS`, `ACT_GLYPHS`, `ACT_SWOOSH`, `ACT_ALLOW_HTTP_KEY`; AppLocker/WDAC note.
  Stale review files moved out of the repo.

## 0.6.19 — 2026-09-29

Parity with ACT-Linux 0.6.19: both endpoint formats, and every HTTP 400 read instead of
guessed at.

- **OpenAI and Anthropic request formats.** Besides chat/completions, ACT now speaks the
  Anthropic Messages API (`.../v1/messages`: top-level `system`, `max_tokens` always, no
  `response_format`, tools with `input_schema`, `tool_choice {"type": "any"}`, `x-api-key` +
  `anthropic-version` headers). Replies are converted to the chat shape, so tool calls, the
  prefill, race mode and every parser work unchanged. Per provider in `config.json`: `format`
  (`auto` default / `openai` / `anthropic`), `anthropic_url` (default: the URL with
  `/chat/completions` replaced by `/messages`) and `formats` (which endpoint each model
  answered on). `ACT_API_FORMAT` forces a format; `GENAI_ANTHROPIC_URL`,
  `GENAI_BETA_ANTHROPIC_URL`, `ASKSAGE_ANTHROPIC_URL` set the Anthropic URL.
- **auto:** a model ACT has not learned yet is sent exactly as before (the format the URL
  names, normally OpenAI - AskSage serves its `*-claude-*` models there). A 400 that names
  nothing ACT sent (e.g. "Invalid model name") or a 404 switches to the other
  endpoint once; the endpoint that answers is remembered per model for the session and in an
  existing `config.json` (only the `formats` map is written, never the key).
- **The 400 is read, not guessed at.** A refusal naming `max_tokens`, `temperature`,
  `tool_choice`, `tools`, `response_format` or the prefill drops exactly that, for that model
  only: what an endpoint refused is now kept per provider + endpoint + model, so one model's
  refusal no longer turns tools or JSON mode off for another. New: `temperature` (reasoning
  models take only the default) and `tool_choice`. Only a refusal that names nothing falls
  back to dropping optional fields one by one.
- **The failure says why.** Before, a refused request printed only `Response status code does
  not indicate success: 400 (Bad Request)`. Now: `Request to 'genai' (model X) failed (HTTP
  400): <the server's reason>`, one line per endpoint when both were tried, and a pointer to
  `:probe`. `ACT_DEBUG=1` also logs every error body. Race drop reasons include the server's
  reason.
- **`:probe [model|all]`** tests a model on both endpoints (a minimal request, then ACT's full
  request), prints each result with the server's reason, and keeps the format that works.
  `:setup` asks for the Anthropic URL and the format, then probes the chosen model and offers
  to test every model.
- `:status` shows the endpoint format; `:models` falls back to the Anthropic side's `/models`.
- **Fixed:** re-running `:setup` when `config.json` already existed failed with "the local
  config could not be saved" (`[IO.File]::Replace` was handed `''` for its backup path, since
  PowerShell passes `$null` to a .NET string parameter as an empty string).
- The new request and reply code runs under Constrained Language Mode (a self-test runs it in a
  CLM child shell).

## 0.6.18 — 2026-09-25

Parity with ACT-Linux 0.6.18: privacy at the model boundary.

- **Pseudonymization, on by default.** Host names, domain names, IP addresses, user names and
  e-mail addresses are replaced with stable placeholders in a copy of every request to the model
  (`host-3`, `domain-1.invalid`, `NTDOMAIN-1`, `198.18.0.41`, `2001:db8::…`, `user-2`), and the
  model's replies are translated back before they are parsed. Risk classification, `-Allow`
  matching, execution, verification, file edits, the display and the result file all see real
  values; the model only sees placeholders. It applies to every model call: single, race (every
  racer; the judge goes through the same path), plan-model and native tool calls.
  - Masked: IPv4 (the same /24 stays the same pseudo /24 in 198.18.0.0/15, and a model-written
    address in a known pseudo subnet maps back), IPv6 (per /64, in 2001:db8::/32), names ending
    in a common domain suffix (`.mil`, `.gov`, `.com`, `.local`, …), e-mail addresses, this
    computer's names (`COMPUTERNAME`, DNS host name, `USERDNSDOMAIN`), the NetBIOS domain
    (`CORP\jdoe` becomes `NTDOMAIN-1\user-1`), names in the hosts file, local profile accounts,
    and any name in `ACT_PSEUDO_NAMES` / `-PseudoName` / `"pseudo_names"` in the config file.
  - Best effort: a short host name ACT has no way to recognize is still sent as written.
  - Turn it off with `ACT_PSEUDONYMIZE=0`, `-NoPseudonymize`, `"pseudonymize": false` (kept
    across `:setup`), or `:pseudo off`. `:pseudo show` prints the session's mapping. The
    `task_start` audit event records `pseudonymize`.
  - Runs under Constrained Language Mode (verified: no `[ipaddress]`, `[Math]` or other non-core
    types; IPv6 is parsed with plain string operations).
  - Fails closed: if masking hits any error, the request is not sent; a reply that cannot be
    translated back is discarded.
  - A placeholder the model re-capitalizes (`Host-1` at the start of a sentence) still maps back.
- MySQL/MariaDB passwords glued to `-p` (`mysql -pS3cret`) are redacted before anything is sent.

## 0.6.16 — 2026-09-24

Parity with ACT-Linux 0.6.16: the automation contract.

- **`-ResultFile` / `ACT_RESULT_FILE`: a structured result for automation.** One JSON
  object (schema `act.result/1`, identical on Linux and Windows) written on every exit path
  of a task run: status (`completed` / `needs_approval` / `stopped` / `error` /
  `cancelled`), exit code, the model's summary, every command with how it was approved
  (`auto` / `pre_approved` / `operator`), refused actions (the proposed fix, with the model's
  reasoning), files changed, and a `changed` flag. Command output is deliberately excluded.
  Written atomically, including on setup errors and Ctrl-C. See `docs/RESULT_FILE.md`.
- **`-Allow` / `ACT_ALLOW`: pre-approved commands.** A `run` command whose whole text
  matches a pattern (case-insensitive) runs without a prompt, including under
  `-NonInteractive`. The PowerShell parser must see exactly one command with constant
  arguments - no pipeline, `;`, `&&`, redirection, call operator, variables, or
  subexpressions - and never the danger tier or a catastrophic payload. Patterns never cover
  structured file edits/writes, `-ReadOnly`, or commands salvaged from prose. An invalid
  pattern is a config error (exit 2).
- **`-NonInteractive` refusals now report the proposed fix.** Windows already kept going
  after a refusal; now the refused action is recorded with the model's reasoning, the model
  is told it was not run and must not be retried, and a finish is accepted even though the
  refused fix step never completed. The run still exits 4, and the result file reports
  `needs_approval` with the refused actions.
- **`docs/AUTOMATION_GUIDE.md`**: a step-by-step guide - install, first unattended run,
  pre-approved fixes, scheduled health checks, Ansible, AAP (credential type, job templates,
  approval workflow, schedules, EDA), Windows hosts, a use-case cookbook, troubleshooting.
- Refused actions carry `pre_approvable` (could an `-Allow` pattern ever run this?).
- Self-test harness: `-RealApproval` keeps the real approval gate so `-NonInteractive` and
  `-Allow` are tested through the actual run loop.

## 0.6.15 — 2026-09-24

Parity with ACT-Linux 0.6.15.

- **`:race on` now picks the best plan instead of the fastest.** Race mode used to crown
  whichever model answered first and switch the whole session to it. It now sends the
  planning turn to every available model (e.g. on gemini-3.8-flash: 2.5-pro, 3.6-flash,
  3.7-flash, and 3.8-flash itself), **waits for all of them**, and has the model you are
  on judge the candidates: pick the best one or merge them into one better plan. The task
  then executes on your model; the session is never switched. Details:
  - Candidates are shown to the judge anonymized as A, B, C… (so it weighs content, not
    its own name) and framed as untrusted data; the judge's pick still goes through every
    normal plan, safety, and approval gate.
  - The candidate listing is folded into the judge's copy of the request (no second
    consecutive user turn, which strict gateways reject) and never enters session history.
  - One usable candidate, or all candidates proposing the same action, skips the judge
    turn. A judge error or unusable judge reply falls back to your model's own candidate
    (else the first usable one). No usable candidate at all takes the normal path, as before.
  - One status line reports the outcome: how many models answered, whether the judge
    picked (and whose) or merged, and which models dropped and why (HTTP status, timeout,
    no usable action). The `race_result` event now carries judge/outcome/chosen/
    candidates/dropped.
  - **Slow models don't hold the race hostage.** Once most racers have answered and at
    least two usable plans are in, the stragglers get `ACT_RACE_GRACE` more seconds
    (default 30), then they're dropped as "too slow" and the judge goes with what
    arrived. `ACT_RACE_GRACE=0` waits for every model; `GENAI_TIMEOUT` caps it either way.
  - Cost: one request per model plus a judge turn (a dropped straggler's request still
    counts against the provider).
  - A racer whose request fails at the connection level is now reported with its
    error; PowerShell turns a faulted task's `.Result` into `$null` instead of throwing.

## 0.6.14 — 2026-09-08

Parity with ACT-Linux 0.6.14.

- **AskSage gpt-5-class models no longer fail every turn with HTTP 400.** OpenAI's newer
  models (gpt-5*, o-series) and the Ask Sage gateway that fronts them reject the
  `max_tokens` field outright: `Unsupported parameter: 'max_tokens' is not supported with
  this model. Use 'max_completion_tokens' instead.` The 400 fell through the tools →
  json-mode → prefill drop ladder (none of which was the problem) and the task died at
  `HTTP 400 from API`. A 400/422 that names either field now swaps the output-limit
  field to the other name, retries inside the same call, and remembers the choice per
  endpoint for the session (at most one flip, so two picky errors can't ping-pong). The
  race path sends whatever the endpoint has already taught it. Older models and proxies
  that only accept `max_tokens` are untouched: the swap only fires on that specific
  complaint. `ACT_TOKEN_PARAM=max_tokens|max_completion_tokens` forces one and disables
  the auto-detect.

## 0.6.13 — 2026-08-29

Parity with ACT-Linux 0.6.13. (No 0.6.12 on Windows: that Linux release ported
`Resolve-PrefillContent`, which this build already had — the version jumps so the two
implementations carry the same number for the same fix.)

- **An endpoint that accepts the tool schema and ignores it is now detected.** Tool
  support was probed only by HTTP 400/422. AskSage accepts the `tools` field and answers
  in prose, so the probe never fired, the request looked completely successful, and
  `$script:ToolsSupport` recorded the endpoint as *supporting* tools — permanently, for
  the session.

  That was fatal rather than merely wasteful, because tool mode also suppresses the `{`
  prefill: the harness kept asking an endpoint that ignores schemas for a tool call, with
  its strongest anti-prose lever switched off, until the JSON-format ceiling stopped the
  task. Every task, every time.

  A 200 carrying no tool call now drops tools for that endpoint and retries inside the
  same call — one extra request instead of a dead task — and remembers the endpoint, so
  later turns go straight to JSON mode with the prefill restored. Tool support is recorded
  only when a tool call actually comes back.

  Workaround on an older build: `ACT_TOOLS=0`, `-NoTools`, or `:tools off`.

- **The parallel-read batch test now reports why it failed.** Those two assertions are the
  only place the suite launches real child processes in parallel, and they have failed
  intermittently on Windows runners — 5.1 in run 30523582538 (2026-07-30) and PowerShell 7
  in run 33055222941 (2026-08-27) — while passing everywhere else. The bare counts named
  no cause, so two red runs four weeks apart produced no diagnosis. On failure the test now
  prints each item's step, exit code, timed-out and killed flags from the audit trail. This
  is instrumentation, not a root-cause fix: the intermittent failure has never been
  reproduced off a Windows runner.

Self-tests 646 → 652.

## 0.6.11 — 2026-08-27

Parity with ACT-Linux 0.6.11.

- **Anthropic-style tool calls are now parsed.** Some gateways (seen live on the GenAI
  beta proxy) return the action as a `tool_use` entry with `name`/`input` at the top
  level — or the payload as a JSON string in `arguments` or `text` — instead of the
  OpenAI `{"function": {"name", "arguments"}}` wrapper. Those replies were rejected as
  empty/unrecognized and cost the whole turn even though the harness held a complete,
  valid action. `ConvertFrom-ToolCall` now falls back to the top-level shape; truncated
  payloads are still refused rather than half-executed.

## 0.6.10 — 2026-08-27

Parity with ACT-Linux 0.6.10.

- **New provider: `genai-beta`** — the GenAI beta proxy at
  `https://api-beta.genai.mil/v1/chat/completions`. Same OpenAI-compatible shape and
  plain-Bearer auth as the stable `genai` provider, but a separate host, key, and model
  set (grok / gemini / gpt previews land there first). Select it with
  `-Provider genai-beta`, `ACT_PROVIDER=genai-beta`, or `:provider` in a session;
  configure with `:setup` or `GENAI_BETA_KEY` / `GENAI_BETA_URL` / `GENAI_BETA_MODEL`.
  Default model is `gemini-2.5-pro`; live `/models` discovery fills in the real list.
  The key is DPAPI-protected in the config like the others, and `GENAI_BETA_KEY` is
  stripped from child-process environments alongside the existing key variables.

## 0.6.9 — 2026-08-20

Parity with ACT-Linux 0.6.9: two harness-side loop fixes — replies that drop the
`action` key, and steps that get stuck in VERIFYING.

- **A missing `action` key is recovered from the payload shape.** Weak backends
  routinely emit an otherwise perfect action object with `action` dropped or empty —
  `{"thought":...,"steps":[...]}` or `{"command":"Get-Service"}`. Those hit the `default`
  branch of the action switch and got a generic "Unknown action" re-prompt, costing a
  whole model turn (up to `GENAI_TIMEOUT`, default 120s here) and an unproductive strike,
  for a reply the harness already held every field of. The new `Resolve-ModelAction` maps
  action aliases (`execute`/`run_command`/`shell` → `run`, and so on — previously the
  Windows build had no alias mapping at all) and, failing that, infers the action when
  exactly one payload shape matches (`steps`→plan, 2+ `commands`→batch, `command`→run,
  `path`+`content`→write, `path`+`find`→edit, `job_id`→wait_job). A dim notice is printed
  whenever it fires. Deliberately conservative: `finish` and `ask` are never inferred, so
  a stray `{"message":"..."}` can neither end the task nor prompt the operator; ambiguous
  shapes are still rejected; and a recovered action goes through the same per-action
  validation and the same AST classify/approval gate as a declared one.
- **Rejected verifications no longer share one budget.** A post-mutation verification is
  rejected either because the proof FAILED (command failed, or the output lacked the
  declared text) or because the proof DECLARATION was malformed (no `expect_contains`,
  too short, a verifier not AST-proven read-only). Both charged the single
  `$verificationFailureLimit` counter, so a step whose change had actually applied could
  be killed by two formatting slips plus two failed probes — and because each strike
  costs a full model turn, the run appeared to hang before it died. Declaration defects
  now count against their own budget of the same size. Nothing is proven that was not
  proven before: a rejected verification still credits no evidence and never completes a
  step.
- **A missing-`expect_contains` reject now quotes a usable proof line** taken from the
  verification output the command just produced, instead of only naming the field. The
  stop message for a step that ran out of declaration attempts also says plainly that the
  change itself may have succeeded and it was the verification that did not.

- **Per-phase model routing (`ACT_PLAN_MODEL` / `-PlanModel` / `:planmodel`).** The
  planning turn can now go to one model while the steps execute on another — plan on a
  strong reasoning model, execute on a fast one, or the reverse when a model plans well
  but drifts during execution. The swap is local to the planning turn and never
  persisted, so `:model` and `:status` keep reporting the model that does the work. An
  explicit plan model outranks `ACT_RACE`, which would otherwise pick the planner by
  latency and then run the whole task on it.

- **The race winner must be a usable action, not merely parseable JSON.** The race hands
  the whole task to its winner, so a fast model returning `{"error":"overloaded"}` beat a
  slower model returning a correct action — and every remaining step then ran on the model
  least able to follow the protocol, chosen because it was fastest at failing.
- **The self-test no longer swallows a misspelled assertion.** `Assert-False` did not
  exist; calls to it raised `CommandNotFound`, which is statement-terminating, so the run
  continued, those assertions never counted, and the suite still printed `ALL TESTS
  PASSED`. `Assert-False` now exists and the suite fails on an unknown `Assert-*` command.
- The 0.6.9 logic review (archived outside the repo since 0.6.20) records the root cause shared by these bugs and the
  findings still open.

- **Native tool-calling (`ACT_TOOLS`, default on; `-NoTools` / `:tools`).** The action
  protocol is now sent as an OpenAI-style function schema, so the *endpoint* enforces it:
  `action` cannot go missing, and required fields cannot be absent. A returned tool call is
  rendered back into exactly the action JSON the text path produced, so
  `Resolve-ModelAction`, the plan gate, and every downstream check are untouched. This
  demotes the whole malformed-reply apparatus — JSON mode, `{` prefill, brace extraction,
  prose re-prompts, shape inference — to a fallback for endpoints without tool support.
  Support is detected per endpoint exactly like JSON mode: an HTTP 400/422 drops tools,
  remembers the rejection, and retries down the ladder (tools → JSON mode → plain). Race
  mode sends the schema too. Two notes: tools replace `response_format` rather than joining
  it (several gateways reject the pair), and because `tool_choice` is `required`, a model
  cannot answer in prose while tools are active — the plan-complete prose-answer path
  applies to the fallback only.

Self-tests 531 → 643.

## 0.6.8 — 2026-08-13

Multi-model release (parity with ACT-Linux 0.6.8): live model discovery, the
planning-turn race, embedded keys.

- **Live model discovery at startup.** When the active provider has an API key, the
  REPL start queries the provider's live model list (best-effort, 3s timeout, once per
  session via `Update-ProviderModels`) and replaces the curated fallback, so `:model`,
  `:models`, and race mode work from what the endpoint actually serves. The banner shows
  the discovered count. Disable with `ACT_MODEL_DISCOVERY=0`.
- **Multi-model race (`-Race` / `ACT_RACE=1` / `:race`).** The planning turn of each
  task is broadcast concurrently (HttpClient async) to every available model — or the
  explicit `ACT_RACE_MODELS=a,b` list; the first reply containing a parseable JSON
  action wins and the rest of the task executes on that model. A dry race falls back to
  the normal retrying single-model path, so the race can only make a task faster, never
  fail it. Requires FullLanguage; Constrained Language Mode degrades to single-model.
  Off by default.
- **Embedded API keys for limited deployments.** `$script:EmbeddedGenAiKey` /
  `$script:EmbeddedAskSageKey` near the top of the script let an admin bake a key into a
  distributed copy. Lowest precedence: env vars and `:setup`-saved (DPAPI-protected)
  config still win. Not best practice — the comment says so; restrict the file's ACL.
- **`ACT_PREFILL` now defaults ON.** Combined with JSON mode (already default) the '{'
  prefill is the strongest lever against prose replies; endpoints that reject a trailing
  assistant turn are detected (HTTP 400/422) and it is dropped automatically. Set
  `ACT_PREFILL=0` to opt out.

## 0.6.7 — 2026-08-05

JSON-compliance quality-of-life for weak backends (parity with ACT-Linux 0.6.7).

- **Prose-reply recovery: prefill now sticks.** The one-shot `$forcePrefillNext`
  wins the immediate retry but not the war: backends that alternate prose/JSON
  churn two model calls per action and burn the unproductive budget. After 2
  consecutive prose replies — or 3 cumulative in a task — `UsePrefill` now
  enables itself for the rest of the session (dim notice printed), instead of
  the failure path telling the user to set `$env:ACT_PREFILL=1` by hand.
  Endpoints that reject prefill are still honored via `PrefillRejected`.

ACT Windows previously shipped no changelog, so release-to-release differences — including
the fact that 0.6.4 was a Windows spinner-only release with none of the Linux 0.6.4
features — were invisible to anyone reading only the shipped docs. Starting at 0.6.5 this
file tracks them.

## 0.6.6 — 2026-07-30

Planning-reliability release for weak backends — the Windows port of Linux 0.6.6, same
three fixes, all in `Set-TaskPlanFromAction` and the plan-rejected retry path:

- **Goals-without-steps plans are salvaged** into one step per goal (id derivation
  mirrors `ConvertTo-ValidatedTaskGoals`, so `goal_ids` and coverage line up) instead of
  failing `A host plan requires from 1 to 20 steps` identically on every retry.
- **Generic assistant-workflow plans are rejected with steering feedback** ("Receive and
  analyze the user's request … Format the output" validates structurally but plans the
  assistant, not the task). Steps naming any distinctive task token are exempt.
- **The retry message appends a copyable JSON plan template** on those two rejection
  shapes; a new guard rejects step descriptions still containing a `<placeholder>`, so
  echoing the template verbatim cannot validate.

Self-tests 523 → 531.

## 0.6.5 — 2026-07-25

Security, correctness, and REPL usability.

### Read-only classifier

- **`ForEach-Object` naming a member is no longer read-only.** Position 0 of
  `ForEach-Object` binds `-MemberName`, and that form produces none of the forbidden AST
  node types — so `Get-Process x | ForEach-Object Kill`,
  `Get-ChildItem -Recurse | ForEach-Object Delete` and
  `Get-Service | ForEach-Object -MemberName Stop` were auto-approvable *and* booked as
  read-only proof, while the equivalent `ForEach-Object { $_.Kill() }` was correctly
  rejected for its scriptblock. Both the approval and display classifiers now reject a
  `ForEach-Object` that names a member instead of taking a scriptblock.

### Evidence integrity

- **Verification evidence must come from a host read.** The synthetic-proof check was a
  denylist of output cmdlets while the approval allowlist is a verb wildcard, so the
  `ConvertFrom-*` / `Select-*` families slipped between them: `ConvertTo-Json` was denied
  but `ConvertFrom-Json` was not, and it will echo whatever literal it is handed. A model
  could satisfy a post-mutation check with
  `ConvertFrom-Json '{"Status":"applied-successfully"}'` and the step was marked verified
  complete without touching the host — a mutation that silently no-op'd reported clean.
  The check is now a positive test on the pipeline head. Downstream filters are
  unrestricted, so `Get-Service X | Where-Object Status -eq 'Stopped'` still verifies.

### Plan and job state

- **A plan may start no-host, but may no longer become no-host.** A replacement plan with
  `requires_host=false` validated with an empty steps array, which skipped goal coverage,
  emptied the plan, and made `finish` legal with goals still pending.
- **Background jobs no longer survive a task reset.** The job table outlived
  `Reset-TaskPlanState`, and since plain-string steps normalise to `step-<index>`, a stale
  job from a previous unrelated task could be offered as the authoritative next action and
  its output recorded as evidence for the new task. Still-running children are reaped.
- **History is trimmed at the top of the loop.** The trim ran only on fall-through paths;
  `batch` and `wait_job` end in `continue` and are the heaviest output producers, so
  `ACT_HISTORY_BUDGET` was silently not enforced on batch-heavy tasks.

### Approval

- **Structured `edit`/`write` now pass their payload to the approval helper.** Under
  `-Auto` the helper returns `Test-AutoConfirmationRequired $Command`, and `$Command`
  defaulted to `''` here — so for structured writes the catastrophic matcher had nothing
  to match and the auto gate was not narrowed but absent, unlike `run`. This restores
  parity with `run`; it deliberately does **not** add a danger-tier prompt. Approval scope
  is unchanged from 0.6.4.

### REPL

- **Arrow keys work.** Left/Right move the caret, Home/End jump to the ends, Delete removes
  forward, and Backspace works mid-line. Arrow keys arrive with `KeyChar` 0 and the
  character-append branch is guarded by `$ch -ne [char]0`, so they were read off the queue
  and silently discarded — the caret could not be moved at all.
- **Up/Down recall previous entries** (session-scoped, 200 entries, consecutive duplicates
  skipped, never persisted). Recalled entries are editable.
- Editing applies to single-line input. The append and end-of-buffer backspace fast paths
  are untouched, so multi-line paste assembly is unchanged.
