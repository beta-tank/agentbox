# Adding a New Tool to AgentBox

This guide enables an agent to add support for any agentic coding tool (e.g., GitHub Copilot CLI, Aider, Cursor CLI) to AgentBox.

## Phase 1: Research the Tool

Before implementation, gather this information about the tool:

1. **Installation and updates**: Verify the official installer or package, supported platforms, and how to select a version or channel. Check whether the CLI self-updates at runtime.
2. **Command name**: What command runs the tool after installation
3. **Storage**: Verify where the tool keeps config, credentials, sessions, state, and cache, including applicable XDG overrides.
4. **Authentication**: How the tool authenticates (OAuth, API keys, env vars)
5. **Version command**: How to verify installation (usually `<command> --version`)
6. **Permissions**: Check how the tool configures permissions (e.g., AgentBox passes Claude's `--dangerously-skip-permissions`).
7. **Environment variable conflicts**: Does the tool read common env vars (GH_TOKEN, GITHUB_TOKEN, OPENAI_API_KEY, etc.) that may conflict with its own auth? AgentBox loads project `.env` files which may contain tokens for other tools.
8. **Service and environment**: Check whether the CLI starts or attaches to a service, where it records service state, and which process needs provider variables. Verify the private launch mode, any port requirements, and how to avoid accidental attachment to a host service.

Verify storage and service behavior against official documentation or source for the selected version before adding mounts or startup logic.

## Phase 2: Implementation

### Dockerfile

Claude Code and OpenCode use their native installers. Add a separate install block appropriate for the new tool, then verify the binary and selected version or channel as the container user.

### agentbox script

Make these changes:

**Tool validation**: Find where the script validates the `$tool` variable against allowed values ("claude", "opencode"). Add the new tool name to this check.

**Mounts**: Add the tool's mounts in `run_container`. Use the verified paths and document which data is shared, which state is per-project, and which cache can be recreated. Check whether startup or upgrades write to shared host data.

**Tool command**: Add the command where `tool_cmd` is selected. Preserve argument quoting and the `--` forwarding boundary. Apply any tool-specific permission or environment changes to the process that needs them; verify that a separate service receives the intended environment and uses the mounted paths.

**Help text**: Update the `show_help` function to:
- List the new tool in the `--tool` option description
- Add a usage example
- Update the environment variable example

### entrypoint.sh

Make these changes:

**PATH configuration**: If the tool installs to a custom bin directory (not `~/.local/bin`), add it to the PATH export at the top of the file.

**Version display**: Find the startup banner section that displays tool versions based on the `$TOOL` environment variable. Add an `elif` clause to display the new tool's version.

### README.md

Update documentation to mention the new tool option.

## Phase 3: User Verification

After completing the implementation, prompt the user with:

---

Run `agentbox --tool <newtool>` to test the new tool.

If it fails, share the error with sensitive values redacted. If startup migrated persisted data, use the tool's verified backup and rollback procedure before running an older version.

---

## Notes

- Tool names should be lowercase and simple (e.g., "copilot", "aider")
- Config directories mount from host to persist across container restarts
- Environment variables from `~/.agentbox/.env` and project `.env` are loaded automatically
