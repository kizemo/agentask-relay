<!-- SPAWN_RULE_BEGIN -->
Start the next link with the built-in `session_create` tool: pass only `agent_name` / `title` / `workspace_dir` (the exact backslash absolute path from `relay.json.host_workspace_dir`, copied byte for byte from the `workspace_dir` of one row of `project_list`) / `model` / `content`; never pass `project` (the host lowercases that argument before it looks the project row up and then inserts a NEW project row of its own, which files the chain under a second, nearly empty sidebar project and asks the human to confirm it) / `effort` / `defer_first_turn` / `parent_session_id`.
<!-- SPAWN_RULE_END -->

--- STEP 2: start the first link session (runtime = mcode) ---

Read {{REPO}}\docs\relay\next-relay-prompt.txt in full, then:

mcp_invoke(tool_name="session_create", arguments={
  agent_name   : "me",
  title        : "relay-01of<MM>-<short stage name> [<chain_tag>]",
  workspace_dir: "<the value the launcher printed as OK host_project_value value=...>",
  model        : "<model policy in section 5 of docs\RELAY-ADAPTATION.md>",
  content      : "<full text of next-relay-prompt.txt>"
})

Never pass `effort` / `defer_first_turn` / `parent_session_id` (the schema has no such fields).
Never pass `project`: the host lowercases that argument before it looks the project row up, so the
chain lands in a NEW project row of its own -- a second, nearly empty project in the sidebar that
the human has to confirm -- instead of the project the chain was started from. `workspace_dir` is
the argument that keeps the chain inside its project, and only when it is byte for byte the
`workspace_dir` of one row of `project_list`. In the default exact mode the value above is the
project row of the repository root; when the launcher reports `mode=parent` it is the parent
project directory instead, and the prompt already forces absolute paths. If that value is not in
`project_list` verbatim, write `blocked` instead of starting the link; never fall back to `project`.
`chain_tag` is what the launcher printed as `OK chain_tag=...`: it goes into the title so two
chains stay distinguishable in the sidebar and the newest link is identifiable.

--- STEP 3: hand the lock over to the new session ---

pwsh -NoProfile -ExecutionPolicy Bypass -File "{{REPO}}\docs\relay\relay-lock.ps1" -Action verify -SessionId <new session id> -Nonce <the nonce printed by SPAWN_PERMIT>

--- STEP 4: read the session back and verify ---

mavis session get {"session_id":"<new id>"} -- check `project_id` / `workspace_dir` / `effective_model` / `status`;
`project_id` must be the project whose `workspace_dir` you passed, and `workspace_dir` must be the
same string, not a private `sessions\<sid>\workspace` directory.

## PRE-SPAWN GATE

Before `session_create`, run:

```
pwsh -NoProfile -File docs\relay\relay-lock.ps1 -Action prespawn -Stage <stage number>
```

It refuses (exit 3 or 5) when the chain is stopped, when the lock belongs to
another link, when jobs registered against this link are still alive, or when an
unconsumed permit is younger than its TTL. A refusal means: do not spawn.
Only a `SPAWN_PERMIT` line authorises a spawn, and the permit is consumed exactly
once by the `-Action verify` call above.
