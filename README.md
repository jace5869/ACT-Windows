# ACT - Agentic Command Tool

ACT - Agentic Command Tool (ACT Windows 0.7.4) is a single-file, agentic system-administration runner
for Windows Server.
It uses GenAI or AskSage as a planning engine, executes approved PowerShell commands on
the real host, records structured evidence, and refuses completion until every goal
from the original task is satisfied.

The runner is deliberately **not a sandbox**. Child commands inherit the Windows user
token, elevation level, filesystem and registry permissions, and network access of the
PowerShell process that launched ACT.

## Compatibility

- Windows PowerShell 5.1 is the baseline.
- PowerShell 7 is also tested.
- The script is plain ASCII from 0.7.4 on, so Windows PowerShell 5.1 reads it the same with
  or without a byte order mark.
- No external PowerShell modules are required.
- Unsigned-script compatibility is tested with `-ExecutionPolicy Bypass`.

## v0.6.4

Version 0.6.4 removes a Windows console wait that could appear immediately after ACT
accepted and displayed a plan. The animated `thinking` indicator previously wrote to the
same console from a background PowerShell runspace while the task thread waited for the
provider. On some Windows PowerShell and console-host combinations, teardown of that
runspace did not finish until Enter or another key generated a console event.

The indicator is now rendered once by the task thread and cleared after the provider
returns. It performs no background console writes, allocates no spinner runspace, and
does not consume keyboard input. Set `ACT_SPINNER=0` to hide the indicator entirely.

## v0.6.3

Version 0.6.3 stops successful checks from turning into open-ended verification loops:

- approved opaque remote inspections, such as `Invoke-Command` wrapping a remote `Get-*`
  query, count as read evidence for an inspection step instead of being mislabeled as a
  mutation that must verify itself;
- observation-led objectives such as "check Software Center update status" remain reads;
  an explicit follow-up such as "and install updates" still creates mutation intent;
- each unchanged step phase is limited to four executed attempts, including different
  successful connectivity probes, and post-mutation verification is separately limited to
  four failed checks; four commands proposed against an already-complete step also stop the
  protocol loop before those commands execute;
- a related bare `Test-Path` check may use exact `True` or `False`, so a normal archive
  existence check is accepted despite the general six-character proof minimum.

Mutation verification remains mandatory and cannot be disabled by a prompt, but it is now a
bounded decision: one valid check completes the step and four unusable checks stop the run.

## v0.6.2

Version 0.6.2 makes auto mode practical for administration and fixes first-run setup:

- `Invoke-Command`, `Invoke-Expression`, call operators, member/method invocation,
  interpreter wrappers, encoded wrappers, and remote sessions are caution-level wrappers,
  not destructive actions by themselves. Literal destructive payloads inside them are still
  inspected.
- Auto mode asks only for a narrow set of catastrophic destructive payloads rather than for
  every advisory `danger` command, and toggling auto no longer adds a second confirmation.
- `:setup` prompts for the active provider key and saves provider settings to
  `%LOCALAPPDATA%\ACT\config.json`; keys are protected with Windows DPAPI for the current
  user. No user environment variable or `setx` step is required.

## v0.6.1

Version 0.6.1 closes the deflection escape hatches that let a backend refuse tasks with
"I am only a conversational assistant and cannot perform local actions"
(the review is archived outside the repo):

- `ask` and `finish` messages are now screened by the deflection detector; a persona
  refusal wrapped in a legal JSON action is rejected with a corrective nudge and audited
  as `deflection_rejected` instead of being shown to the operator;
- the deflection detector recognizes "I am a/an (conversational|text-based|AI|chatbot|...)"
  personas and "cannot perform (actions)" refusals, not just "as an AI" and "cannot run";
- question-phrased live host queries ("what is the hostname", "how much memory is free
  on the server", "which services are stopped") are classified as host tasks, so a
  `requires_host=false` opt-out can no longer end them conversationally;
- `ACT_HISTORY_BUDGET` now budgets the conversation only - the pinned system prompt no
  longer consumes the turn budget (heavy mid-task truncation was a prime trigger for
  backend persona drift);
- the pinned task state is folded into the per-request system message instead of being
  injected as a second consecutive `user` turn, which strict OpenAI-compatible gateways
  rejected with HTTP 400 (then miscached as a `response_format` incompatibility).

## v0.6.0

Version 0.6.0 improves completion reliability and reduces unnecessary model turns:

- the original request is pinned into every model request and represented by an immutable
  goal ledger that survives history trimming and replanning;
- a replacement plan must cover every remaining goal, cannot redo completed goals, and is
  committed only after full validation, so a rejected replan never destroys the active plan;
- up to three validated replacement plans are allowed when an approach fails;
- a successful mutation must be verified before its plan can be replaced;
- a plan may include `next_action`, allowing its first operation to run without another model call;
- two to eight independent AST-proven local reads can execute concurrently with `batch`;
- long commands can run once in the background and be awaited locally with `wait_job`;
- state-word verification is boundary-aware, so `active` does not match `inactive` or `not active`;
- JSON response-mode rejection is cached per provider endpoint instead of being reprobed after
  every provider switch;
- default model context is smaller (`ACT_OBS_CHARS=3000`, `ACT_HISTORY_BUDGET=24000`); and
- transactional backups fall back to a verified temp directory when a locked-down profile
  silently refuses LocalApplicationData directory creation.

The default model remains `gemini-3.1-pro-preview`; model changes are still manual through
`:model`, `-Model`, or the provider environment variables.

These changes do not relax command approval, model-boundary redaction, audit fail-closed
behavior, or the transactional structured-edit path.

```powershell
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File .\act.ps1 -Test
```

Script signing policy and PowerShell language mode are separate controls. Secure child
execution and transactional file writes require `FullLanguage`; ACT refuses degraded
in-process execution under Constrained Language Mode.

## Providers

### GenAI

```powershell
.\act.ps1
# At the ACT prompt:
:setup
```

### AskSage

```powershell
.\act.ps1
# At the ACT prompt:
:provider asksage
:setup
```

Setup stores each provider's key, URL, and model in
`%LOCALAPPDATA%\ACT\config.json`; the key is DPAPI-protected for the current Windows user.
`ACT_CONFIG` can select another config path. Existing `GENAI_*`, `ASKSAGE_*`, and
`ACT_PROVIDER` variables remain optional overrides for managed deployments.

AskSage authentication uses the existing OpenAI-compatible endpoint and sends the key
through `Authorization: Bearer`, `x-access-tokens`, and `x-api-key`. GenAI uses Bearer
authentication only. JSON-mode and assistant-prefill rejection automatically fall back
to the common JSON-over-chat protocol. What an endpoint refused is remembered per
endpoint and model, so switching away and back does not repeat a known-rejected request. Planning does not
depend on provider-native tool calls. JSON mode and the `{` assistant prefill are both
ON by default (`ACT_JSON_MODE=0` / `ACT_PREFILL=0` opt out).

When a key is configured, startup queries the provider's live model list once per
session (`ACT_MODEL_DISCOVERY=0` disables; `:models` refreshes on demand). With
`-Race` (or `ACT_RACE=1`, or `:race on` in a session) the planning turn of each task is
sent to every available model at once -- restrict the field with
`ACT_RACE_MODELS=gemini-3.5-flash,gemini-3.1-pro-preview`. ACT waits for every model to
answer, then the model you are on judges the candidates (anonymized as A, B, C...), picks
the best or merges them into one plan, and executes the task itself. If only one model
answers usably, or they all propose the same action, the judge turn is skipped; if the
judge fails, ACT falls back to your model's own candidate. Cost: one request per model
plus a judge turn. A slow model doesn't hold everyone up: once most models have
answered (with at least two usable plans), the rest get `ACT_RACE_GRACE` seconds
(default 30) and are then dropped as "too slow"; `ACT_RACE_GRACE=0` waits for every
model up to `GENAI_TIMEOUT`.

### Key pools (0.6.26)

A provider can hold more than one API key. ACT takes a key for each request. When a key is
rate limited, the same request goes at once to the next free key.

**Keys are issued to people.** Use only keys whose owners agreed to share them, and ask the
GenAI owners whether a team key fits your use better.

In `%LOCALAPPDATA%\ACT\config.json`, list the keys under `api_keys`, beside the key `:setup`
saved (`key_protected`). An entry is a key, or a key with a label (the label names the owner or
the key). A key written by hand is stored as written, not DPAPI-protected: keep the file private,
or use `GENAI_KEYS` instead.

```json
{
  "key_rotation": "failover",
  "key_cooldown_seconds": 60,
  "key_usage_log": "C:\\ProgramData\\ACT\\keys.jsonl",
  "providers": {
    "genai": {
      "key_protected": "(saved by :setup)",
      "api_keys": ["second-key", {"key": "third-key", "label": "team key"}]
    }
  }
}
```

Or set `GENAI_KEYS` (`GENAI_BETA_KEYS`, `ASKSAGE_KEYS`): keys separated by commas or new lines,
after `GENAI_KEY` when that is set too. Keys from the environment replace the file's.

- **One key** is a pool of one: ACT behaves as before.
- **Labels** default to `key 1`, `key 2` and so on, in the order given. ACT never prints a key:
  messages name the label, and `:keys` adds the last 4 characters of a long key.
- **`key_rotation`** (`ACT_KEY_ROTATION`): `failover` (the default) uses key 1 until it is
  limited, then the next. `round-robin` takes the next key for each request.
- **Rate limited** (HTTP 429, a token-limit reply, or 503 with `Retry-After`): the key is parked
  until the `Retry-After` time, else for `key_cooldown_seconds` (`ACT_KEY_COOLDOWN`, 60).
  The request is sent again at once on the next free key.
- **Every key parked:** ACT waits as it does today, until the first key is free again.
- **A bad setting** (an `api_keys` entry without a key, an unknown `key_rotation`) stops ACT
  with `configuration error: ...`.
- **Refused** (HTTP 401 or 403): when another key works for the same request, the refused key is
  not used again this session, and one line names its label. When every key is refused, the
  request itself is the problem and the error is reported as before.
- **Race mode (`-Race`) and `ACT_PLAN_MODEL`** use the pool too: each request takes its own key, so racers
  may use different keys.
- **`:keys`** shows each key's label, state (ok, parked until a time, or refused) and requests
  this session. `:probe` and `:status` show labels only.
- **`key_usage_log`** (`ACT_KEY_USAGE_LOG`, off by default): one JSON line per reply with the
  time, provider, label, model, tokens when the reply gives them, and the local user name.
- **Redaction:** every key of every pool is removed from what ACT sends to the model, from error
  messages, the result file (`act.result/1`) and the audit log. Commands ACT runs never see
  `*_KEYS` variables.
- Formats and features that `:probe` learns stay per endpoint and model, not per key.

### Two endpoint formats: OpenAI and Anthropic (0.6.19)

A gateway can take requests in two formats: the OpenAI one (`.../v1/chat/completions`, the
provider URL) and the Anthropic Messages API (`.../v1/messages`). Some models are served on
only one of them - a key can list a model on both and still get HTTP 400 for it on
chat/completions because it is only served on `/v1/messages`. ACT speaks both:

- **auto** (the default): a model ACT has not learned yet is sent exactly as before, to the
  URL you configured (normally the OpenAI one). If that endpoint refuses the model,
  ACT tries the other one and remembers per model which one answered, for the session and in
  `config.json` when it exists (only the `formats` map is written, never the key).
- **Every refusal is read.** An HTTP 400 that names something ACT sent (`temperature`,
  `max_tokens`, `tool_choice`, `tools`, `response_format`, the `{` prefill) drops just that,
  for that model only. One that names none of them (e.g. "invalid model name") tries the other
  endpoint. If nothing works, the error shows each endpoint's own reason.
- **`:probe`** tests the current model (`:probe <model>`, or `:probe all` for the whole list)
  on both endpoints - a minimal request, then ACT's full request - and prints each result with
  the server's reason, then keeps the format that works:

  ```text
    claude-sonnet-4-5
      OpenAI     basic HTTP 400: Invalid model name passed in model=claude-sonnet-4-5
      Anthropic  basic OK   full OK
      -> Anthropic endpoint
    gpt-5
      OpenAI     basic OK   full OK (without temperature)
      Anthropic  basic HTTP 400: model: gpt-5 not found
      -> OpenAI endpoint
  ```
- `:setup` also asks for the Anthropic URL (default: the URL with `/chat/completions` replaced
  by `/messages`) and the format (`auto` / `openai` / `anthropic`), then probes the model you
  picked and offers to test every model. `ACT_API_FORMAT=openai|anthropic` forces one format
  for every provider; `GENAI_ANTHROPIC_URL`, `GENAI_BETA_ANTHROPIC_URL` and
  `ASKSAGE_ANTHROPIC_URL` set a provider's Anthropic URL.

### Faster turns, fewer empty replies (0.6.22)

- **Temperature: `ACT_TEMPERATURE=auto` (the default).** Gemini 3 and later (a model id
  matching `gemini-3`, `gemini-3.1-...`, `google-gemini-3.5-...`) and the reasoning models
  (`gpt-5*`, `o1`/`o3`/`o4`, e.g. `gpt-5.4-gov`, `gpt-o3-mini-gov`) are sent **no**
  temperature, so they run at their vendor default; every other model still gets `0.2`.
  Google's [Gemini 3 developer guide](https://ai.google.dev/gemini-api/docs/gemini-3) says:
  "For all Gemini 3 models, we strongly recommend keeping the temperature parameter at its
  default value of 1.0 ... below 1.0 may lead to unexpected behavior, such as looping or
  degraded performance" - looping and empty replies are exactly what a low temperature cost
  ACT on Gemini 3. Reasoning models accept only their default and used to cost one refused
  request first. `ACT_TEMPERATURE=0.7` (any number 0-2) forces a value for every model;
  `ACT_TEMPERATURE=default` never sends one. `:status` and `:probe` show the effective value
  (`temperature: model default (Gemini 3)`).
- **Streaming: `ACT_STREAM=auto|1|0`.** Interactive sessions stream replies (OpenAI format);
  `-NonInteractive` runs do not unless `ACT_STREAM=1`. The thinking line shows only a
  character counter (`thinking... · 340 chars`), never raw model text: the reply is
  assembled, translated back from placeholders and sanitized as a whole, exactly as before.
  **Esc cancels a streaming model call at once**: ACT closes the connection (the gateway stops
  generating) and the task ends as cancelled (exit 4); in race mode every racer stops. A
  gateway or TLS-inspecting proxy that cannot stream (a plain JSON answer, a stream cut off
  before `[DONE]`, malformed or error events) costs nothing: ACT uses the answer or repeats
  that request once without streaming, remembers it for the model, and says so in one grey
  line. Not streamed: the Anthropic format (this release), Constrained Language Mode (no
  `HttpClient` there), and Windows PowerShell 5.1 with the TLS-validation bypass. A slow
  trickle cannot outlive `GENAI_TIMEOUT`, and `ACT_MAX_API_RESPONSE` (default 8 MiB) caps the
  total. A non-streaming request (`ACT_STREAM=0`, `-NonInteractive`, the cases above) cannot
  be cancelled with Esc; Ctrl+C still ends the task.
- **Structured output: `ACT_JSON_MODE=auto|schema|object|0`.** When tools are off or refused,
  `auto` (the default; `1` still works) asks for the action protocol as a strict JSON schema
  (`response_format: json_schema`, `strict: true`), so the gateway itself returns one valid
  action. Optional fields are nullable in that schema and ACT removes the nulls before its
  normal checks (`false` and `0` keep their meaning); a plan's `next_action` travels as a
  JSON-encoded string. A gateway that rejects the schema gets it non-strict, then plain JSON
  mode (`json_object`), then nothing - learned per model. `schema` never falls back to
  `json_object`; `object` is the 0.6.21 behaviour; `0` is off. Tools and `response_format`
  are never sent together.
- **Command results as tool turns: `ACT_TOOL_RESULTS=auto|tool|user`.** With `tool`, a model
  that answered with a function call gets that call back verbatim (including Gemini's
  `thought_signature`, which is never masked) followed by a `role: "tool"` message carrying
  the command output; ACT's own notes follow as user messages. `user` keeps the previous
  behaviour (results as user messages). `auto` uses tool turns only for models `:probe`
  confirmed. A model that refuses them (e.g. HTTP 400 "invalid thought signature") is
  switched to user messages for the session - its tools stay on. Each model only ever gets
  its own calls back: race candidates and `ACT_PLAN_MODEL` turns reach other models as plain
  text.
- **Empty or cut-off replies.** `finish_reason: length` with no usable action (thinking
  tokens used up the output limit) is retried once with a higher limit (4 x the model's limit,
  at least 16384, at most 65536), kept for that model; if it is still cut off ACT says
  "the model used its whole output limit without answering (raise ACT_MAX_TOKENS)". A content
  filter / safety block is reported as such, not as an empty reply. An empty reply gets one
  rescue request with the action schema instead of tools, then the older recovery steps.
  The result file counts these under `model_retries`.
- **Rate limits.** HTTP 429 and 503 with `Retry-After` (seconds or a date) wait as long as the
  gateway asks, plus 0-20% jitter, within the turn's time budget:
  `(rate limited; waiting 2.2s as the gateway asks)`. Esc ends the wait. A 429 that says the
  token, quota or credit budget is exhausted ends the request at once (switch with
  `:provider`).
- **Clearer errors.** A 404 that names the model or says it is retired / deprecated / does
  not exist is about the model, not a missing endpoint: ACT still tries the other format once,
  then leads with the first endpoint's reason and adds "model X is not served - possibly a
  retired alias (GenAI.mil retires aliases 60 days after deprecation); :models lists the
  current ones". A 403 from the other endpoint during the automatic switch is listed after
  the first error ("no permission for the Anthropic endpoint"). A 401 adds "the key is
  invalid, missing or locked - run :setup with a new key".
- **`:probe` checks the new features** for each model it tests, one line each under "basic",
  and says when there is nothing to do:
  ```text
      OpenAI     basic OK   full OK
      Anthropic  basic HTTP 404: Not Found
                 stream OK
                 structured output OK (strict)
                 tool results not supported (HTTP 400: Invalid thought signature) - nothing to do: ACT sends command results as user messages
                 temperature: model default
      -> OpenAI endpoint
  ```
  The results are saved per provider and model next to the learned formats in an existing
  config file (`"features": {"<model>": {"stream": true, "schema": "strict",
  "tool_results": false}}`; never the key) and loaded at start-up. `ACT_STREAM`,
  `ACT_JSON_MODE` and `ACT_TOOL_RESULTS` set to anything but `auto` override them.

### Output limit for thinking models (0.6.23)

- **`ACT_MAX_TOKENS=auto` (the default).** Gemini 2.5 and later (`gemini-2.5-*`, `gemini-3*`,
  AskSage `google-gemini-2.5-...`) and the reasoning models (`gpt-5*`, `o1`/`o3`/`o4`) think
  before they answer, and that thinking counts against the output limit. At the old 4096 a
  Gemini reply could use the whole limit thinking and come back EMPTY (`finish_reason:
  length`) - the "model returns nothing" turns. These models now get 16384; every other model
  keeps 4096. The limit is a cap, not a cost: tokens are billed as used. A number
  (`ACT_MAX_TOKENS=8000`) forces one limit for every model. `:status` and `:probe` show the
  effective value: `output limit 16384 (thinking model)`.
- **`:probe` judges by content now.** `full OK` means the reply carried a usable action (a
  tool call or a JSON object, parsed as a real turn parses it), not just HTTP 200. A reply that
  did not says what came back:
  ```text
      OpenAI     basic OK   full empty (finish_reason=length, reasoning 4096 of 4096 output tokens)
                 structured output not supported (the reply was not a JSON object: finish_reason=stop, reply starts: "Sure! Here is") - nothing to do: ...
  ```
  A reply cut off by the output limit is tested again once with a higher limit; when that
  works the line says `OK (needed a higher output limit: 65536)` and ACT keeps that limit for
  the model (config file `features`, `"max_tokens"`). A connection reset, timeout or HTTP
  502/503/504 during a probe is retried once before it is reported. With `ACT_DEBUG=1`, every
  probe test that failed after an HTTP 200 prints the first 600 characters of the body to
  stderr (`2> debug.txt`).
- `:probe` takes several models, separated by spaces or commas (`:probe gpt-5.6-sol-gov,
  gemini-2.5-pro`); a name the provider's live model list does not contain is still tested and
  marked `(not in the provider's model list)`. Nothing is recorded for a model that neither
  endpoint accepted.
- **After upgrading, run `:probe all` again**: results recorded by 0.6.22 were judged by
  HTTP status only.

For fully offline provisioning, admins can
paste a key into the `$script:EmbeddedGenAiKey` / `$script:EmbeddedAskSageKey`
variables at the top of the script (env vars and `:setup` config still override;
restrict the file's ACL if you do this).

## Usage

```powershell
.\act.ps1
.\act.ps1 'Inspect failed Windows services and report likely causes'
.\act.ps1 -NonInteractive 'Report free space on all fixed drives'
Get-Content .\server.log | .\act.ps1 'Summarize the failures'
```

To continue a typed line, end it with a space followed by `\`. A trailing backslash
in a folder name stays part of the task.

In the interactive prompt, a multi-line clipboard paste is automatically collected and
submitted as one task -- the reader takes every keystroke from a single raw-input path,
so pasted lines are never split into separate tasks. `:paste` remains available for hosts
that cannot read raw keys (Windows PowerShell ISE, redirected input); end that mode with
`EOF` or `FINISH` on its own line. To confirm paste works in your own terminal, run
`tools/test-paste.ps1` and paste a multi-line block.

Important interactive commands:

- `:setup` — prompt for and save the active provider's key, URL, and model.
- `:plan` — show the active plan, step status, and evidence IDs.
- `:jobs` — show tracked background jobs without waiting.
- `:undo` — revert the latest structured file change in this session.
- `:status` — show provider, model, temperature, streaming, tool results, privilege,
  language mode, audit, and plan status.
- `:probe [ids|all]` — test models (space- or comma-separated) on both endpoint formats and
  their features.
- `:provider` / `:model` — inspect or change the active provider and model.
- `:cwd` — inspect or change the working directory.
- `:reset` — clear conversation and plan state.

The default task budget is 100 loop steps (`ACT_MAX_STEPS`). A nested plan `next_action`
uses a loop step but no additional provider request. After four replies without progress,
ACT tells the model which step to take. Four more without progress stop the run with
a summary and retry advice. Four failed checks after a change and the whole-task
repeat limit remain separate safeguards. Conversation history is
trimmed to `ACT_HISTORY_BUDGET` throughout long tasks. The original task, current plan
version, goal status, evidence IDs, working directory, and next legal action are injected
separately into every provider request and are not lost when older conversation turns expire.

## Planning and completion verification

The first substantive action for every task is a provider-neutral JSON `plan` action. An
essential clarification `ask` may come first when an operator choice is required to form the
goals. The initial host plan declares immutable task goals and ordered steps with:

- one or more goal IDs mapping the step to the original request;
- a stable step ID;
- a concrete description;
- an observable verification criterion.

A plan step describes an outcome, not a one-command quota. Discovery, mutation, waiting,
and verification may use several distinct actions with the same `step_id`. If an approach
fails, the model may declare a replacement plan for all remaining goals. ACT validates the
entire replacement before committing it, archives the superseded version, preserves completed
goals and evidence, and allows at most three replacements. A replacement cannot discard an
unverified successful mutation.

Every successful command or structured file operation receives a harness-issued
evidence ID such as `obs-001`. Read-only evidence completes an ordinary inspection
step. Approved opaque commands use the declared step intent: they can complete an
inspection step, but are treated conservatively as mutation evidence for a declared
change. An explicit mutation or any edit/write moves its step to `verifying`. Once a
step is verifying, an opaque command cannot recursively become another mutation; only
a proven read can verify it.

ACT derives mutation intent from the task and step objective descriptions; verification
wording never creates mutation intent. Observation-led requests (`check`, `inspect`,
`query`, `list`, and similar verbs) remain reads unless they explicitly direct a follow-up
change. A mutation-intent task
must declare at least one explicit mutation step, and that step cannot complete from a
read alone: it requires mutation evidence followed by read-only verification. ACT also
classifies file-target output redirection (`>`, `>>`, `2>`, `*>`) as mutation.

Apart from the disk comparisons below, a change needs a separate check with the same
`step_id`. The command must:

- pass ACT's AST-based read-only validation;
- exit successfully;
- include an `expect_contains` value with at least six non-whitespace characters that
  appears in stdout (stderr cannot satisfy verification); a related bare `Test-Path`
  filesystem check may instead use exact `True` or `False`;
- obtain that text from host state rather than `Write-Output`, `Write-Host`, formatting,
  or another model-authored literal; and
- provide fresh proof when the same text was already observed before an unrelated mutation.

Single state-word expectations are matched at token boundaries and reject direct negation;
for example, `active` cannot be satisfied by `inactive` or `not active`.

Steps still execute in declared order. If a model omits `step_id`, ACT safely binds the action
to the one legal next step and audits the inference. A read that runs successfully but does
not yet satisfy `expect_contains` is not placed in the repeat blocklist, allowing bounded
polling while a service or other asynchronous state transition settles.

Apart from declined approval or an explained no-op, `finish` requires that every original task goal is complete, every active host step has
evidence, and every mutated step has a successful post-change verification. Knowledge-only tasks use `requires_host=false`
with an empty plan. A task-side operational-intent check rejects that no-host opt-out for
requests that inspect or change the machine.

For performance, `batch` accepts two to eight independent local commands only when each one
passes the AST read-only gate, keeps the same location and needs no approval. Several
commands can share the current read step. The batch can advance to the next read step
in order. Their isolated child processes run concurrently,
but results and evidence remain associated with their declared steps.

A long individual `run` may set `background=true`. ACT starts it once, returns a job ID, and
uses `wait_job` to wait locally for up to 3600 seconds without spending model calls polling.
An optional AST-proven `verify_command` plus `expect_contains` can verify a successful
background mutation in the same wait action. `jobs` and interactive `:jobs` are non-blocking
status checks. An uncollected background job keeps its plan step in `running` state and blocks
replanning, preventing live work from being silently abandoned.

## Delegate: worker sub-agents (0.6.28)

The `delegate` action hands one self-contained sub-task to a worker: a fresh ACT loop with its
own model, step budget and context, that works on its own and reports back. It is meant for
deep troubleshooting: plan on a strong model, let a cheaper model run many similar checks or
follow a log trail, and keep their intermediate output out of the parent's conversation. The
same contract as ACT-Linux 0.6.28.

```powershell
.\act.ps1 -PlanModel model-a -WorkerModel model-b `
    "The web service on this host is down. Delegate two read tasks: trace the first event-log error back to its cause, and check the service dependencies. Explain which evidence links them."
```

The model sends `{"action": "delegate", "task": "...", "context": "...", "mode": "read" | "normal",
"why": "..."}` (optional `model`, `max_steps`), or `"tasks": [...]` for several read tasks at once.

- **Fresh context.** The worker sees the system prompt, the parent's `context` and its task,
  never the parent's history. It starts in the parent's working directory.
- **Model.** The action's `model` when the provider lists it (an unknown model is refused, said
  on screen, and the default used), else `ACT_WORKER_MODEL` (used as given, like `-Model`), else
  the session model. A worker
  never races, and `-PlanModel` does not apply inside it.
- **One report.** The parent gets one "delegate result" per action: status (`done`, `failed`,
  `budget`, `cancelled`, `refused`), the worker's summary, the commands it ran with exit codes,
  bounded evidence (`ACT_DELEGATE_REPORT_CHARS`), and its token use. The report is redacted and
  treated as untrusted data, like command output. It counts as evidence only when the worker
  ran a real command, and the parent still verifies a change before it finishes.
- **How it runs.** A worker runs in ACT's own runspace while the parent waits (the parent's
  conversation, plan, evidence and background jobs are put back afterwards). Several read tasks
  run at once, each in its own runspace with a copy of the settings and the program as it was
  loaded (never re-read from disk). Under Constrained Language Mode delegate is off (commands
  do not run there at all).

**Safety: a worker never gets more than its parent.**

- The same risk classes, approval mode, `-Allow` list, `-ReadOnly`, key pool and endpoint.
- `mode: read`: a command that is not a proven read, and every file change, is refused without
  asking; the report says what the worker would need (`needs: ...`). Read tasks may run at once.
- `mode: normal`: one worker at a time. Anything that is not a proven read asks exactly as the
  parent would, and the prompt names the worker (`[worker 2 · model-b] wants to run: ...`); this
  holds under `-Auto` too. With `-NonInteractive` it follows `-Allow` or is denied (exit 4).
- A worker cannot ask the operator a question: its question becomes its report
  (`needs: <question>`). It cannot start or wait for background jobs.
- Esc (also at a worker's approval prompt, or `a`bort there) cancels the worker, and the parent
  stops as after a cancelled command. Ctrl+C stops the workers (their commands are killed and
  their runspaces freed), then the parent.
- Limits: worker steps, nesting depth, workers per task, and time (the parent's remaining time).

| Setting | Default | Effect |
| --- | --- | --- |
| `ACT_WORKER_MODEL` | session model | Default worker model (`-WorkerModel`, `:workermodel <id>\|off`). |
| `ACT_DELEGATE` | on | `off` removes the action (`-NoDelegate`, `:delegate on\|off`). |
| `ACT_DELEGATE_MAX_STEPS` | 25 | Model steps per worker; an action may ask for fewer. |
| `ACT_DELEGATE_DEPTH` | 2 | How deep workers may delegate again; 0 turns delegation off. |
| `ACT_DELEGATE_MAX` | 8 | Workers per operator task, nested workers included. |
| `ACT_DELEGATE_PARALLEL` | 3 | Read workers at the same time. |
| `ACT_DELEGATE_REPORT_CHARS` | 4000 | Characters of findings and evidence per worker report. |

`:status` shows both settings. `:quiet on` shows one line per worker (task, status, steps,
tokens) instead of its steps; an approval prompt still shows. The `act.result/1` file has a
`delegations` list (task, model, mode, status, steps, tokens, summary, commands with exit codes).

## Approval and execution model

**Default mode** asks unless ACT can verify a read. It checks the parsed PowerShell
commands, their parameters and the installed commands they resolve to. Common local
diagnostics such as `Get-Service`, `Get-Content .\app.log -Tail 50` and `whoami /groups`
can run unattended. Unknown tools, unrecognized options, parameter abbreviations,
unlisted flag combinations, UNC paths and remote computer parameters need review.
DNS lookups and explicit localhost probes remain among the permitted diagnostics.
A `Get-` verb alone does not qualify. `ForEach-Object` can select a short list of
properties such as `Name` and `FullName`. Other members and script blocks need review.

**Auto mode** (`-Auto` or `ACT_AUTO=1`) lets ordinary changes run without asking.
For example, `Restart-Service Spooler` and a single file deletion in a working folder
can run immediately. A locally classified danger action or a match in the additional
Auto checks requires confirmation. In non-interactive use ACT refuses those actions
(exit 4), even with `-Allow`. Text inside a verified read, such as a search pattern
containing `reg delete`, is treated as data.

ACT checks individual commands and the whole pipeline, including quoted and escaped
spellings. It asks about recursive and bulk deletes, destructive member calls, splatted
changes, encoded PowerShell, remote changes, privileged group changes, disabling network
adapters and stopping management or security services. The checks also cover disk and
power operations, destructive cloud, database and Git commands, firewall lockouts,
registry imports and deletions, scheduled task creation and removal, event log clearing,
and attempts to change ACT's own log or state directory. A simple remote read such as
`Invoke-Command -ComputerName SITEA { Get-Process }` can still run unattended in Auto.
Static web reads are limited to explicit HTTP(S) addresses and a short list of options.
Proxy settings, credentials, custom headers and file transfers require review for
`Invoke-WebRequest` and `Invoke-RestMethod`.

The model's own risk self-assessment is merged in for advisory display (escalation only -
the higher tier wins); in auto mode the danger-tier gate uses ACT's own classification, so a
model that labels an ordinary command "high" does not stop an unattended run. Model commands run in fresh child PowerShell processes with provider
keys and other secret-looking variables removed from their environment; their output is read
with a size cap and a bounded wait, so a runaway command cannot exhaust memory or hang ACT.
Files, registry changes, services, and other host state persist across actions; child-only
variables, functions, imported modules, and `Set-Location` do not. Text that reaches the
terminal (model replies, command output, plan steps) has escape sequences and control or
bidirectional characters removed (shown as `<U+XXXX>` in a command you are asked to approve),
so it cannot repaint the screen or disguise a command you are approving.

**Protected files** include Windows and Program Files, startup and profile scripts,
SSH configuration, registry hives, UNC shares including SYSVOL and NETLOGON, IIS and
Chocolatey configuration, and ACT state. Structured edits and writes to these paths
require confirmation. ACT also checks redirects, file cmdlets and common native and
.NET writers for protected targets. Auto checks proposed file content for destructive
commands.

Operator guidance files (`ProgramData\act_prompt`, `~\.act_prompt`) enter the model's system
prompt, so they are ignored, with a warning, unless you, an administrator or SYSTEM own them and
nobody else can write to them. ACT restricts access to the session backup directory and
`:undo` applies the same ownership and write checks to backups. Non-interactive runs wait at most
`ACT_STDIN_WAIT` seconds (default 5) for piped input.

**Limits of Auto mode.** Auto is a set of checks on the proposed command. It can
run programs, scripts, aliases and interpreter commands whose effects ACT cannot
predict. Computed targets, indirect calls, other encodings, remote side effects
and changes made by a program after launch can escape the checks. The child has
your permissions. Use Auto only with trusted inputs and an account whose access
matches the task. Command output, files and web content can contain instructions
that try to mislead the model.

**Redaction** applies to model messages (including piped input), audit records
and result files. ACT looks for credential fields, command-line passwords, key blocks
and common hash formats. It withholds output for known secret stores and detected
restricted file operands. This is best effort. Dynamic paths, transformed data and
secrets in ordinary prose can still be missed. Keep secrets out of prompts and
protect logs, results and backups.

**AppLocker / WDAC hosts.** Each approved command runs from a short-lived script under
`%TEMP%` (`powershell -File`). Where script rules block `%TEMP%`, every `run` fails after you
approve it; allow-list ACT's temp scripts by publisher/hash policy, or run ACT where scripts
in the user's temp folder are permitted. Under Constrained Language Mode ACT refuses to run
commands at all.

## Approved commands: letting a known-safe fix run unattended

Read-only commands already run without a prompt. To let one specific *change* run without
asking - for a scheduled job, an Ansible/AAP run, or a command you trust - add an anchored
allow pattern:

```powershell
# one pattern (interactive or -NonInteractive)
.\act.ps1 -NonInteractive -Allow 'Restart-Service -Name W3SVC' -ResultFile r.json "IIS is down; fix it"

# several patterns: ACT_ALLOW, one regex per line (also what Task Scheduler / win_command need)
$env:ACT_ALLOW = "Restart-Service -Name (W3SVC|Spooler)`nStart-Service -Name WinRM"
.\act.ps1 -NonInteractive -ResultFile r.json "a service is stopped; start it"
```

Rules: the pattern must match the **whole** command (case-insensitive, anchored); the command
must be one plain command with constant arguments (no pipeline, `;`, `&&`, redirection,
variables, subexpressions); it is never a file edit; and it is **never** the danger tier or a
catastrophic payload - those are refused even if a pattern matches. A refused command in
`-NonInteractive` mode prints the exact `-Allow` line you would add. Every command run this
way is recorded in the audit log and the result file as `pre_approved`. In site-automation the
same list is the `site_act_allow` variable (see that repo's `docs/APPROVED_COMMANDS.md`).

Running ACT from an elevated administrator shell gives approved commands that same
elevation. See [EXECUTION_MODEL.md](EXECUTION_MODEL.md) for the complete contract.

## Transactional file changes and undo

Structured `edit` and `write` actions provide:

- strict required-field validation;
- encoding, BOM, and line-ending preservation;
- content-hash TOCTOU checks;
- private, unique, verified backups;
- same-directory atomic replacement;
- LIFO `:undo`, including removal of newly created files;
- an append-only undo audit event and completion-state reset for the reverted path;
- refusal to overwrite a file changed after ACT wrote it.

Before restoring or deleting a file, ACT compares its SHA-256 with the hash recorded
after the write. If they differ, ACT prints `skipped <path>: changed since ACT wrote it`
and keeps the undo record. ACT refuses backups outside this session's backup folder.
It also refuses undo if the target, backup, or any parent folder is a reparse point
such as a junction or symbolic link.

## Runbooks in 0.7.4

Paste a messy runbook (from email or a wiki — broken numbering, unnumbered steps, or steps
hidden in sentences) and ACT turns it into ordered `CHECK`, `CHANGE`, and `YOU` steps, then
walks through them one step at a time.

- **Entry points:**
  - `:runbook FILE` — load a text runbook file.
  - `:runbook` — paste mode (same reader as `:paste`; finish with `EOF` or `FINISH`).
  - `:runbook resume` — resume from the saved atomic state file beside the audit log
    (`%LOCALAPPDATA%\ACT\runbooks\state.json`, or `<audit-dir>\runbooks\state.json`).
    The steps run in the folder the runbook was started in, also when you resume from
    another folder.
  - `.\act.ps1 -Runbook FILE` — one-shot mode (supports `-NonInteractive` and `-ResultFile`).
  - Under Constrained Language Mode a runbook is refused in one line (ACT runs no commands
    there).
- **Text files only:** UTF-8 (with or without BOM) and UTF-16 (with BOM) up to 256 KiB are
  accepted. `.pdf`, `.doc`, `.docx`, `.rtf`, `.odt`, `.xls`, `.xlsx`, `.ppt`, `.pptx`, and
  `.msg` are refused before opening in one line (`ACT-RUNBOOK: ... save it as text or paste
  it`). Other files containing NUL bytes are also refused in one line.
- **Safety and verification:**
  - One model call parses the numbered source lines (same redaction and pseudonymization path
    as task text). Code verifies every non-empty line is used by a step or listed as left out,
    enforces source order (no crossing ranges, no duplicates), and refuses unknown kinds, bad
    line numbers, 0 steps, or more than 60 steps (one retry with the reason, then stops).
  - Text inside a runbook can never approve actions, enable auto mode, or change ACT's rules.
  - `CHECK` steps require operator approval for any non-read-only command or edit even in
    `-Auto` mode, using merged risk (local + model-stated). `CHANGE` steps follow ACT's
    normal approval, never-safe, and backup rules. `YOU` steps never run commands; confirm
    with `[y] done [s] skip [q] stop` (records `BY YOU` and time).
  - A step is `OK` only with exit 0, explicit `"outcome": "done"`, and existing `TaskPlan`
    verification evidence. When a `CHANGE` step makes no changes, ACT shows the checks and
    asks `Count this step as done?` — only a fresh `[y]` typed at an interactive terminal
    counts (never `-Auto`, `-Allow`, piped stdin, or `-NonInteractive`).
  - On failure, ACT stops without automatic retries and offers `[r]` try again, `[f]` look
    for a fix with me (merged-risk confirmation on every non-read-only action, edit, or
    delegate; never auto-replays the step), `[s]` skip, or `[q]` stop and show undo steps.
- **Undo:** `:undo` applies to **this session only**. After a `:runbook resume`, `[q]` lists
  the saved backup paths from the state file and notes they must be restored by hand
  (`:backups`).
- **Saved state and report:** stored beside the audit log in `runbooks\`, created with the
  same directory protection as ACT's backup journal, with secrets redacted before cutting.
  Interrupted steps warn `"was interrupted, state unknown"` and ask before running again.

## Steps shown one by one in 0.7.4

A normal task with two or more planned steps prints a line per step, such as
`Step 2 of 4  CHECK  Read the service state`, and under it `OK` or `FAILED` with one line
of proof. These lines take the place of the plan list. They are left out with `-Quiet`,
`-ResultFile`, in workers and when output is redirected. A runbook prints its own step lines.

## Approval and disk cleanup in 0.7.3

If you say “ask me before changing anything”, ACT prompts for changes even with `-Auto`
or `:auto on`. A plan step can use `"kind":"ask"` for approval or other input. ACT also
recognizes requests such as “wait for my OK”. A plain yes to a proposed change covers one
change step. A clarification or an answer with conditions leaves the normal run
prompt in place. Dangerous commands still need their own approval. ACT reuses a
plain yes only for the same question. An answer completes a question step.
Declining a change stops the task. ACT shows its findings without another model call.
With `-NonInteractive`, an ask step stops with exit code 4.

A change request needs evidence of a change. If a check shows no work is needed,
ACT can instead finish with “Nothing was changed” and the reason.
ACT can repeat a read while verifying a change, up to the verification limits. An extra
read can add evidence to a completed step. Ordinary repeat limits still apply.
For cleanup, repeat `Get-Volume`, `Get-PSDrive` or `Get-CimInstance Win32_LogicalDisk`.
The increase in free space must exceed the rounding of both readings. ACT can
also use a file it saw shrink or disappear on the same drive. Otherwise, without
a previous reading, supply `expect_contains`. ACT always checks this text when
provided. After six changes without proof, ACT stops and reports what remains.
If space stays full, check for deleted files still held open by a service.

## Audit

ACT writes fail-closed JSONL audit events to:

```text
%LOCALAPPDATA%\ACT\audit.jsonl
```

Override it with `ACT_AUDIT_LOG`. Events include session/operator/privilege context,
task hashes, plan versions and goal counts, approvals, evidence IDs, background starts,
exit metadata, output hashes,
file results, and completion. If the audit log cannot be initialized or appended, ACT
refuses execution.

Audit log rotation, durable session resume, and persistent undo state are not
implemented yet.

### Troubleshooting a full disk

ACT keeps a cut-off final line and adds an `audit_repaired` record. The next record
continues the hash chain. A failed write is rolled back under the writer lock.

- **ACT-SPACE** — Free space or raise your quota and retry. ACT refuses an edit if it
  cannot save the backup. When logging works, `run` can empty or delete an expendable
  file. If the audit volume is full, free space or set `ACT_AUDIT_LOG` to a private file
  on a volume with space and restart ACT. ACT never picks a different drive for you.
- **ACT-AUDIT** — Check the path and write permissions, then restart ACT.

## Privacy: pseudonymization (0.6.18, on by default)

Host names, domain names, IP addresses, user names and e-mail addresses are replaced with
stable placeholders (`host-3`, `domain-1.invalid`, `NTDOMAIN-1`, `198.18.0.41`, `user-2`) in a
copy of every request to the model, and the model's replies are translated back before ACT
parses them. Classification, `-Allow` matching, execution, verification, edits, the display
and the result file only ever see real values; the model only ever sees placeholders.
Addresses in the same /24 keep the same pseudo /24. Masked automatically: IP addresses, names
ending in a common domain suffix, e-mail addresses, this computer's names, the NetBIOS
domain, hosts-file names and local profile accounts; add other names with `ACT_PSEUDO_NAMES`
or `-PseudoName`. Detection is best effort: a short name ACT cannot recognize is sent as
written. `:pseudo show` lists the session's mapping; `ACT_PSEUDONYMIZE=0`, `-NoPseudonymize`
or `:pseudo off` turns it off.

## Non-interactive exit codes

- `0` — completed and verified (or all runbook steps finished `OK` / `BY YOU` / `SKIPPED`).
- `2` — configuration, audit, or unreadable/refused runbook file failure.
- `3` — model/provider failure.
- `4` — incomplete, denied, cancelled, malformed, failed runbook step, or verification failure.
- `5` — (`-Runbook -NonInteractive`) runbook has doubts that require operator review.
- `6` — (`-Runbook -NonInteractive`) stopped at a manual `YOU` step.

With `-NonInteractive`, a refused action does not end the run: the model is told it was not
run and finishes with its diagnosis; the run exits `4` with the refusals reported as the
proposed fix.

## Automation: `-Allow`, `-ResultFile`

**Start here:** [docs/AUTOMATION_GUIDE.md](docs/AUTOMATION_GUIDE.md) — step-by-step guide and use-case
cookbook (Linux and Windows hosts, scripts, Ansible, AAP approval workflows).

- `-ResultFile PATH` (or `ACT_RESULT_FILE`) writes one JSON summary of a one-shot run on
  every exit path — status (`completed` / `needs_approval` / `stopped` / `error` /
  `cancelled`), the model's summary, every command with how it was approved, refused actions,
  files changed. Schema `act.result/1`, identical to ACT-Linux:
  [docs/RESULT_FILE.md](docs/RESULT_FILE.md).
- `-Allow 'pattern1','pattern2'` (or `ACT_ALLOW`, one per line) pre-approves specific `run`
  commands. Each pattern must match the whole command (case-insensitive); the PowerShell
  parser must see exactly one command with constant arguments (no pipeline, `;`, `&&`,
  redirection, variables, subexpressions), never the danger tier, never a file edit. With
  `-NonInteractive` this is an allowlist-only fix mode. `powershell.exe -File act.ps1` (Task
  Scheduler, Ansible `win_command`) cannot pass an array, so supply several patterns through
  `ACT_ALLOW`, one per line:
  ```powershell
  .\act.ps1 -NonInteractive -Allow 'Restart-Service -Name (W3SVC|Spooler)' `
      -ResultFile C:\Temp\r.json "IIS is down; find out why and fix it"
  ```
- The Ansible `act_triage` role in ACT-Linux targets Linux hosts; the same contract makes a
  Windows variant (win_copy + win_command) straightforward.

## Logging, backups and undo

- **Audit log (on by default):** `%LOCALAPPDATA%\ACT\audit.jsonl` (override with `ACT_AUDIT_LOG`).
  The exact value `ACT_AUDIT_LOG=off` is the only way to turn logging off, and the startup
  banner then prints `Logging is OFF (ACT_AUDIT_LOG=off)` in red. If the log cannot be written,
  ACT prints one red line at startup naming the path and reason. Each new record carries `prev_sha256`,
  the SHA-256 of the previous UTF-8 line excluding line endings (64 zeros for the first).
  Where Windows already has an `ACT` event source, ACT also attempts to copy approvals
  and results to that log. The local log must be readable and writable. The chain can
  reveal edits when checked against a trusted copy. Anyone with write access can still
  replace the log and recompute the hashes.
- **Backups:** `%LOCALAPPDATA%\ACT\backups\<session>` holds verified copies of files before ACT
  modifies them. After every file change ACT prints `backup: <path>   undo: :undo`. Run
  `:backups` to list this session's backups, the folder, and its total size. Old backup folders
  are never deleted automatically; delete them by hand when no longer needed.
- **Undo** — The banner shows `revert: :undo (this session only)`. Run `:undo` to reverse
  the latest verified file change. Exiting clears the undo history. Backup files stay on disk
  for manual recovery.

## Models: planner and worker

- **Planner model** (`ACT_PLAN_MODEL`, `-PlanModel`, `:planmodel`, setup Step 3) plans tasks.
  Existing users with a saved `model` keep it as the planner. When picking from the provider's
  live model list, ACT preselects the first id containing `neon` that does not contain
  `orchestrator`, else a current model present in that live list, else the first live model.
  Menu pick lists never offer an unavailable old model as a default when a live list exists
  and it is not in it.
- **Worker model** (`ACT_WORKER_MODEL`, `-WorkerModel`, `:worker` / `:workermodel`, setup
  Step 4) runs the steps and delegated worker sub-agents. There is no hidden third model.
  The model that runs steps is, in order: `-Model` flag; a pick made in this session
  (`:model`, `:worker`, `:setup`); the provider's environment model variable (`GENAI_MODEL`,
  `ASKSAGE_MODEL`, or `GENAI_BETA_MODEL`); the saved worker; the saved model; the default.
  `:worker off` returns to the next in that order. With no saved roles and no worker given
  (automation), behaviour stays as in 0.7.1, including `-PlanModel`, `ACT_PLAN_MODEL`,
  `-WorkerModel`, `ACT_WORKER_MODEL` and race.
- **Session picks and overrides:** picks in `:model`, `:worker`, `:planmodel` and `:setup`
  take effect immediately for the next step. When an environment variable or flag decides
  the model, `:model` and `:status` show
  `Worker model  <id>  (from <ENV_VAR> in your environment)` (or `(from -Model flag)`), and
  after a pick or setup ACT prints one yellow line reminding you that the environment variable
  will be used again at the next start until you remove it from your shell profile.
- **Fallback:** when saved roles exist or the session is interactive, and the provider reports
  that the model is not available to this key (403 no access to this model, or 404/400 unknown
  model — never a bad key, quota, content or network error), ACT remembers the refused model
  for this session, prints `<id> is not available to your key; using <id2>.`, and retries the
  same turn once on the saved worker, then the planner, skipping already refused models. If
  nothing is left, the error names the model, where its setting came from, and `:model`.
  Fallback never changes approvals, grading, redaction or pseudonymization.
- Both planner and worker are saved in `%LOCALAPPDATA%\ACT\config.json` with your provider
  settings. Run `:model` for the numbered menu (planner, worker, race, auto, setup, provider),
  or `:setup` to walk through Steps 1-4 again.

- **Answer formatting:** final answers, prose summaries and clarifying questions are formatted
  for interactive consoles (headings, aligned/wrapping tables, severity and `Use%` colours,
  hanging lists, untouched code blocks). Set `ACT_FORMAT=0` to print raw text. `NO_COLOR` and
  `mono` disable colour while keeping layout and backticks.

## Self-tests

```powershell
.\act.ps1 -Test
.\tools\test-0700.ps1
.\tools\test-0701.ps1
.\tools\test-0702.ps1
.\tools\test-0703.ps1
```

The suite drives streaming, rate limits, tool-result turns and `:probe` against a loopback
mock gateway on 127.0.0.1 (a `TcpListener` in its own runspace), through the real
web cmdlet and `HttpClient` code paths. It points `ACT_CONFIG` at a temporary file
and refuses to start if it would use your real `%LOCALAPPDATA%\ACT\config.json`.

GitHub Actions runs the complete suite under unsigned Windows PowerShell 5.1 and
PowerShell 7 on Windows.
