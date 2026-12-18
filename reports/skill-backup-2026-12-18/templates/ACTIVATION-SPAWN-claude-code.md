<!-- SPAWN_RULE_BEGIN -->
Claude Code has no `session_create` tool: start the next link with `docs\relay\relay-spawn.ps1 -Runtime claude-code -PromptFile docs\relay\next-relay-prompt.txt -WorkspaceDir <repo root> -Execute -AdoptLock` (the next link is a headless Claude Code process).
<!-- SPAWN_RULE_END -->

<!-- SPAWN_COMMAND_BEGIN -->
pwsh -NoProfile -ExecutionPolicy Bypass -File {{REPO}}\docs\relay\relay-spawn.ps1 -Runtime claude-code -PromptFile {{REPO}}\docs\relay\next-relay-prompt.txt -WorkspaceDir {{REPO}} -Execute -AdoptLock
<!-- SPAWN_COMMAND_END -->

--- STEP 2: start the first link (runtime = claude-code) ---

Claude Code has no session_create tool, so the next link is a headless CLI process.
The launcher already wrote the prompt to {{REPO}}\docs\relay\next-relay-prompt.txt.

Dry run first (prints the exact command, runs nothing): run the command below without
`-Execute -AdoptLock`.

Then run it for real:

{{SPAWN_COMMAND}}

The line `RELAY_SPAWN_OK runtime=claude-code session_id=<uuid>` is the success marker.
The link runs to completion as a child process; it advances the chain itself by running
the same command again (see the house-rules block, section A.5).

--- STEP 3: hand the lock over to the new session ---

Already done by `-AdoptLock` (it takes a prespawn permit internally and adopts with the nonce).
Without that flag, run the gate by hand - take the permit FIRST, then adopt with its nonce:

pwsh -NoProfile -ExecutionPolicy Bypass -File "{{REPO}}\docs\relay\relay-lock.ps1" -Action prespawn -Stage 0
pwsh -NoProfile -ExecutionPolicy Bypass -File "{{REPO}}\docs\relay\relay-lock.ps1" -Action adopt -SessionId <session id> -Nonce <the nonce printed by SPAWN_PERMIT>

--- STEP 4: read the run back and verify ---

The spawn driver prints `RELAY_SPAWN_OK runtime=claude-code session_id=<uuid>`.
Check the id is non-empty and that the lock file now names that id:

pwsh -NoProfile -ExecutionPolicy Bypass -File "{{REPO}}\docs\relay\relay-lock.ps1" -Action status
