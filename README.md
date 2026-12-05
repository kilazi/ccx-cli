# ccx
Run several Claude subscriptions side by side in Claude Code, each with its own login, all with the same hooks, skills, settings, MCP servers and memory.

![ccx ls and ccx run with two made-up accounts](docs/ccx.png)

```
curl -fsSL https://raw.githubusercontent.com/kilazi/ccx-cli/main/install.sh | bash
```

Open a new shell, then `ccx add work` (opens the browser login for that account; repeat per account).
`ccx run work` launches one session on that account, `ccx use work` sets the default for new launches, `ccx ls` shows email + plan, `ccx doctor` checks the setup.
In scripts or tmux: `CCX_PROFILE=work claude ...`. Precedence: `CCX_PROFILE` > `CLAUDE_CONFIG_DIR` > `ccx use` > plain `~/.claude`.
Needs bash, git and python3. macOS (Keychain) and Linux (credentials file). Running sessions never change account.

## Why not /login, or a CLAUDE_CONFIG_DIR alias?
Switching with /login swaps the one login every running session shares, so the others end up on the new account.
An alias per account works, but each config dir then has its own CLAUDE.md, hooks, skills, settings, MCP servers and memory, and they drift apart.
ccx gives each account a dir under `~/.claude-profiles/` with its own credential slot (`CLAUDE_SECURESTORAGE_CONFIG_DIR` kept equal to the config dir) and its own sessions and history.
Everything else is symlinked to `~/.claude`, MCP servers are copied from `~/.claude.json`, and auto-memory points at the one `~/.claude/projects/<repo>/memory` store.
It never reads or prints a token. `test/run.sh` runs 50 checks in a throwaway HOME against a fake claude.

Apache-2.0. Reusing it? Keep the NOTICE: credit kilazi/ccx-cli.

More: https://kilazi.com/wiki/ccx-cli/ · by kilazi
