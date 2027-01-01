# ACT Windows execution model

ACT Windows is deliberately a same-permission system-administration runner. It is not
an operating-system sandbox.

Every approved command runs in a fresh child PowerShell process with the same Windows
user token, elevation level, group membership, filesystem and registry permissions,
and network access as the parent ACT process. If ACT is started from an elevated
administrator shell, approved commands run with that elevated access.

The child process boundary is retained because it prevents a model-generated command
from modifying ACT's in-memory functions, variables, approval state, or provider
configuration. Provider API keys are removed from the child environment. These are
process-integrity and secret-isolation controls; they do not reduce host permissions.

Every ordinary action gets a new child process. Host state such as files, registry values,
service state, scheduled tasks, and installed software persists. Child-only PowerShell state
does not: variables, functions, aliases, imported modules, PSDrives, and `Set-Location` vanish
when that action exits.

ACT may launch several child processes at once only for a `batch` of two to eight commands
that independently pass the same AST read-only allowlist, map to consecutive inspection steps,
do not redirect output to files, and require no approval. Each result stays bound to its own
step and receives its own audit event and evidence ID.

A `run` with `background=true` uses the same classification and approval path before launch.
It is tracked by a harness-issued job ID and is never relaunched by `wait_job`. Waiting occurs
locally for up to 3600 seconds; it does not consume repeated provider calls. A successful
background mutation still leaves the plan step in `verifying` until an AST-proven read-only
command satisfies its verification criterion.

Evidence classification is intentionally three-way. Proven reads are observations and known
mutations are changes. An approved but opaque command can satisfy a declared inspection step
(for example, `Invoke-Command` around a remote `Get-*` query), while the same opacity is treated
conservatively for a declared change. It cannot verify an existing mutation. Four actions that
leave a step in the same lifecycle phase, or four rejected post-mutation checks, stop the task
instead of allowing varied probes to reset the general loop counter. After a successful step,
four further actions aimed at that completed step stop before execution.

The model conversation is not the source of truth for completion. ACT keeps the original task,
immutable goal ledger, plan version, step state, and evidence in harness memory and injects a
compact authoritative snapshot into every provider request. A new plan is validated completely
before it can replace the active plan. Invalid replacements preserve the prior plan; completed
goals and evidence survive valid replacements.

Command classification and confirmation remain policy controls, but the confirmation
line depends on the mode:

- **Default (interactive, no `-Auto`):** fail closed — anything not a proven read-only
  command requires confirmation (unknown, caution, mutating, and danger).
- **`-Auto` / `ACT_AUTO=1` (hands-off, opt-in; changed in 0.6.20):** safe, caution and
  mutating commands run without asking. A command ACT's own classifier calls **danger** always
  asks, and so does anything the independent catastrophic matcher recognizes: recursive/bulk
  deletion (also with abbreviated parameters), disk/data/infrastructure destruction,
  destructive cloud/cluster/database and Git operations, container-volume or account deletion,
  firewall lockout, boot configuration, power state, `reg delete`, `sc delete`,
  `schtasks /delete`, shadow-copy deletion, `format X:`, event-log
  clearing, security-feature disabling, `robocopy /MIR` and `takeown`/`icacls` on system
  paths. Since 0.7.1 the checks include encoded PowerShell, destructive pipeline
  operations, remote changes, management service lockouts and changes to ACT state.
  Ordinary single-target changes can still run unattended. See the README for limits.
  The model's own risk label is advisory and never adds an auto-mode prompt, and an
  AST-validated read never asks. In non-interactive mode a command that would ask is denied (exit 4) unless an
  anchored `-Allow` pattern matches it - and `-Allow` never approves the danger tier.

Editing or writing a file under a system location (Startup folders, PowerShell profiles,
`System32\Tasks`, `drivers\etc`, the ProgramData Start Menu) always asks.

None of this is an OS security boundary; auto mode in particular trades prompts for the
classifier's judgment and should be enabled only where that trade is acceptable.

## Model calls (0.6.22)

Nothing the model sends is shown or acted on while it arrives. In interactive sessions a reply
is streamed (OpenAI format, `ACT_STREAM=auto`), but the console shows only a character count;
the complete reply is then translated back from placeholders, sanitized and parsed exactly as
a non-streamed one, and only a complete, validated action is classified and executed.
Pressing Esc while a reply streams closes the connection - the gateway stops generating - and
the task ends as cancelled (exit 4), the same outcome as an interrupted task. A non-streamed
request (`-NonInteractive`, `ACT_STREAM=0`, Constrained Language Mode, the Anthropic format)
cannot be interrupted with Esc; `GENAI_TIMEOUT` still bounds it.

With `ACT_TOOL_RESULTS=tool` (or `auto` for a model `:probe` confirmed), command output goes
back to the model as the result of the model's own tool call instead of a user message. This
changes only the shape of the conversation, not what is sent: the same redaction and
pseudonymization apply to the call's arguments and to the output; the opaque parts of the call
(its id and Gemini's `thought_signature`) are passed back unchanged and are never masked.
