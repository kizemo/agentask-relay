<!-- SPAWN_RULE_BEGIN -->
OpenClaw has no `session_create` tool: start the next link with the `sessions_spawn` tool inside the same workspace (repo root). Take the permit gate first: run `docs\relay\relay-lock.ps1 -Action prespawn -Stage <this link number>` BEFORE spawning, put the printed nonce into the child prompt, then after spawning run `docs\relay\relay-lock.ps1 -Action verify -SessionId <new id> -Nonce <nonce>`.
<!-- SPAWN_RULE_END -->

--- STEP 2: start the first link (runtime = openclaw) ---

OpenClaw has no session_create tool. It spawns a child session with its own
`sessions_spawn` tool, inside the workspace that is already configured for this repo.

Read {{REPO}}\docs\relay\next-relay-prompt.txt in full, then spawn one session with:

  tool      : sessions_spawn
  workspace : {{REPO}}
  prompt    : <full text of next-relay-prompt.txt>
  task      : relay-01of<MM>-<short stage name>

The spawn tool returns the new session id. Keep it.

Note: OpenClaw injects the workspace bootstrap files (AGENTS.md among them) into the
system prompt of every new session, so the managed block in this repo's AGENTS.md is what
the child link reads. If the OpenClaw workspace is NOT this repo, copy the managed block
into the workspace root AGENTS.md first.

--- STEP 3: hand the lock over to the new session (permit gate) ---

The permit must be taken BEFORE the spawn in STEP 2 (see PRE-SPAWN GATE below);
the nonce it prints must already be inside the child prompt. After the spawn:

pwsh -NoProfile -ExecutionPolicy Bypass -File "{{REPO}}\docs\relay\relay-lock.ps1" -Action verify -SessionId <new session id> -Nonce <the nonce printed by SPAWN_PERMIT>

--- STEP 4: read the session back and verify ---

Read the spawned session back with the OpenClaw session reader and check that its
workspace is {{REPO}} and that it is running. Then check the lock:

pwsh -NoProfile -ExecutionPolicy Bypass -File "{{REPO}}\docs\relay\relay-lock.ps1" -Action status

--- PRE-SPAWN GATE (run BEFORE STEP 2) ---

pwsh -NoProfile -ExecutionPolicy Bypass -File "{{REPO}}\docs\relay\relay-lock.ps1" -Action prespawn -Stage <stage number>

It prints SPAWN_PERMIT nonce=<nonce>. Put that nonce into the child prompt before
spawning; STEP 3 then consumes it with -Action verify. Spawning without a permit
opens a second writer; verify without the nonce is refused (PERMIT_INVALID).
