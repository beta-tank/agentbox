# AgentBox Development Notes (For Agents)

**Note**: Also read README.md for user-facing features, command usage, and Git authentication setup.

## Technical Context

### Project Origin
AgentBox is a simplified replacement for ClaudeBox. The user was maintaining patches to ClaudeBox but wanted to stop due to complexity. Key motivations:
- ClaudeBox has 1000+ users but too many features the user doesn't need
- Complex slot system and Bash 3.2 compatibility requirements made it hard to maintain
- Python profile in ClaudeBox was buggy
- User wanted automatic behavior without prompts

### Architecture Decisions

1. **Ephemeral Containers**: Containers use `--rm` flag and are destroyed on exit. This differs from ClaudeBox's persistent slot-based containers.

2. **Hash-Based Naming**: Container names use SHA256 hash of the canonical project directory path (first 12 chars) to ensure uniqueness and avoid conflicts.

3. **Bind Over Volume**: Claude CLI and OpenCode use bind mounts to host directories.

4. **SSH Implementation**: Currently mounts `~/.agentbox/ssh/` directory directly (not true SSH agent forwarding). Future improvement could use Docker's `--ssh` flag for better security.

5. **UID/GID Handling**: Dockerfile builds with host user's UID/GID passed as build args to minimize permission issues, but some remain (see ZSH history issue).

## Implementation Details

### File Responsibilities
- `Dockerfile`: Builds toolchains and installs Claude Code from its native stable channel and OpenCode from the native v2 installer's latest release channel by default.
- `entrypoint.sh`: Initializes the container environment, bootstraps OpenCode's private-server default, and `exec`s the command.
- `agentbox`: Parses wrapper options, detects rebuilds, selects bind mounts and env files, and `exec`s the container runtime.

### OpenCode v2 Runtime

- The entrypoint calls `opencode service set disabled true` for `--tool opencode`, including shell and tool-help invocations. This writes the service setting into shared config, so it also affects host OpenCode if it uses that directory. The normal client starts a private server in the container; there is no automatic port publication or host service connection. The wrapper does not insert `--standalone`; explicit server options are passed to OpenCode.
- The host config mount (by default `~/.config/opencode`) holds server config (`opencode.json` or `opencode.jsonc`), global client config (`cli.json`), plugins, and service policy. The shared data mount (by default `~/.local/share/opencode`) holds the SQLite database, sessions, credentials, and supporting data. V2 imports supported legacy credentials into SQLite; backing up `auth.json` alone is insufficient.
- State is mounted separately per project at `/home/agent/.local/state/opencode`: prompt history, model selections, plugin metadata, and runtime files such as a registry if a service was started explicitly. The host's own OpenCode state is not mounted. `/home/agent/.cache/opencode` lives in the ephemeral container. For a downgrade, restore a verified pre-upgrade config/data set and matching build inputs; per-project state and a private server do not isolate writes to the shared database.
- Nonempty host `XDG_CONFIG_HOME` and `XDG_DATA_HOME` must be absolute. The container receives fixed `HOME` and XDG locations. `~/.agentbox/.env` loads before the project `.env`, so project values take precedence and reach the in-container server. The wrapper rejects reserved HOME/XDG/OpenCode DB, server, and config overrides from these files. `--ignore-dot-env` skips both env files, including the global `AGENTBOX_EXTRA_HOSTS` setting. The project `.env` remains visible in the workspace.
- The argument parser stops at `--`: the remaining tokens are passed to the selected tool with quoting preserved, including names reserved by the wrapper. `agentbox shell [COMMAND [ARGS...]]` instead executes the command directly in the container, defaulting to Zsh.

### Rust and Windows MSVC Cross-Compilation

- Rust 1.99.1 uses the minimal rustup profile under the container user's `.cargo`/`.rustup`, with native host and `x86_64-pc-windows-msvc` targets. `ENV PATH` makes it available without shell initialization.
- Rust 1.101.0 is installed alongside the default for Launchy, with rustfmt, Clippy, and its own MSVC target. Only Cargo's registry and Git caches persist per project; rustup and its installed toolchains stay in the image.
- Mesa provides a CPU Vulkan adapter for headless GPUI. The image creates `/run/user/<uid>` (`XDG_RUNTIME_DIR`) and `/tmp/opencode` with mode 0700, owned by the agent.
- Clang/LLVM/LLD use Debian's version 19 packages and `/usr/lib/llvm-19/bin` for MSVC-compatible tools.
- Pinned xwin prepares Windows SDK 10.0.26100 and MSVC CRT 14.44.17.14 under `/opt/windows-sdk` at image build time, including case-fixing symlinks. Its download cache and executable are then removed.
- Target-specific C/C++ compiler flags and Cargo linker settings use that SDK without changing native Linux compilation. Cargo/npm cross-build wrappers are not included.
- A build-time smoke check runs as the agent user: compile a C dependency using Windows headers, archive it, link it into a Rust Windows PE with a resource, and package it with NSIS including a plugin. Full `unlocr` builds require its sources and project-specific dependencies.

### Rebuild Detection
The launcher compares the combined SHA256 hashes of `Dockerfile` and `entrypoint.sh` with the image's `agentbox.hash` label. It builds if the image or label is missing, if the hashes differ, or if `--rebuild` is passed. An image build does not prune images. The build context allowlists only `Dockerfile`, `entrypoint.sh`, and `.dockerignore`.

### Container Lifecycle
1. Detect container runtime (Docker or Podman)
2. Check the image hash and rebuild if needed
3. Run ephemeral container with all mounts
4. Container removed automatically on exit

### Container Runtime Detection

AgentBox supports both Docker and Podman via automatic detection:

**Detection Logic**:
1. Check if `docker` command exists AND daemon is running (`docker info` succeeds)
2. Fall back to `podman` if Docker check fails
3. Error if neither is available

**Runtime Variable**: Set once at startup in `main()`, used throughout via `$RUNTIME` variable substitution.

**Compatibility**: All Docker commands used are Podman-compatible:
- `build`, `run`, `inspect` - identical syntax
- All flags (`--rm`, `-it`, `-v`, `--env`, etc.) - fully compatible
- SELinux `:z` flag - supported by both runtimes
- Labels system - identical implementation

**Docker Preference**: Docker is tried first because:
- Larger user base (more tested)
- Daemon check ensures it's actually running
- Podman users typically understand they're using a Docker alternative

**Podman-Specific Handling**:
- `--userns=keep-id` flag added for Podman rootless mode to maintain UID/GID mapping between host and container
- Without this flag, Podman's user namespace mapping causes ownership mismatches on mounted volumes
- This flag is not supported by Docker, so it's only added when using Podman

### Mount Points
```bash
$PROJECT_DIR            # Project directory (mounted at full host path)
<additional_dirs>       # Additional directories via --add-dir (also mounted at full host paths)
/home/agent/.ssh        # SSH keys from ~/.agentbox/ssh/
/home/agent/.gitconfig  # Git config (read-only)
/home/agent/.npm        # NPM cache
/home/agent/.cache/pip  # Pip cache
/home/agent/.m2         # Maven cache
/home/agent/.gradle     # Gradle cache
/home/agent/.shell_history  # History directory (HISTFILE env var points to zsh_history inside)
/home/agent/.claude     # Claude config
/home/agent/.config/opencode  # OpenCode config
/home/agent/.local/share/opencode  # OpenCode shared data (database, sessions, credentials)
/home/agent/.local/state/opencode  # OpenCode per-project state
/home/agent/.context-mode   # Context Mode data when running OpenCode (from ~/.agentbox/context-mode)
```

## Testing

From the repository root, no container runtime required:

```bash
bash -n agentbox
bash -n entrypoint.sh
./agentbox --help
```

On a host with Docker or Podman, use isolated OpenCode config/data and a test workspace for CLI smoke checks:

```bash
agentbox --tool opencode -- --help
agentbox --tool opencode -- run --help
agentbox --tool opencode shell opencode debug paths
```

The [v2 integration results](plans/0001-opencode-v2-migration/results_step_09.md) record the actual Docker runs for `run`, TUI, shell, env, and concurrent projects on a copied database. The [cutover results](plans/0001-opencode-v2-migration/results_step_11.md) cover production migration, container recreation, and persistence.

## Potential Future Improvements

1. **True SSH Agent Forwarding**: Replace key mounting with Docker's `--ssh` flag
2. **Build Cache Optimization**: Better layer ordering for faster rebuilds
3. **Permission Fixes**: Solve ZSH history permission issue properly
4. **Debug Mode**: Add verbose logging for troubleshooting
5. **Config File**: Support `.agentboxrc` for user preferences
6. **WSL2 Optimizations**: Specific handling for WSL2 environments

## Known Technical Issues

### Claude CLI Triple Display
- **Root Cause**: Ink framework's TTY handling in containers
- **Attempted Fixes**: Terminal size handling, TTY allocation modes
- **Status**: Unfixable without Claude CLI framework changes

### ZSH History Permissions
- **Root Cause**: Host file ownership (host UID) vs container user (UID 1000)
- **Attempted Fixes**: Various permission strategies, all had side effects
- **Status**: Cosmetic issue, functionality works

### Image Size
Current image is large (~2GB) due to multiple language toolchains. Could optimize with:
- Multi-stage builds with slimmer final stage
- Optional language support via build args
- Better layer caching strategies

## Development Philosophy

1. **Simplicity First**: Resist feature creep. The value is in being simpler than ClaudeBox.
2. **Automatic Behavior**: Users shouldn't need to think about container management.
3. **No Prompts**: Everything should work without user interaction (except initial SSH setup).
4. **Fail Gracefully**: Clear error messages, automatic recovery where possible.

## Command Analysis

The `agentbox` script has these key functions:
- `detect_runtime()`: Detect available container runtime (Docker or Podman)
- `check_runtime()`: Verify a container runtime is available
- `calculate_hash()`: SHA256 hash for change detection
- `needs_rebuild()`: Compare hashes with image label
- `build_image()`: Docker build with proper args
- `mount_additional_dirs()`: Mount extra directories with intuitive folder names (e.g., /foo, /bar)
- `validate_dir_path()`: Validate directory paths (traversal check, system dirs, existence, duplicates)
- `run_container()`: Main container execution logic with all mounts and command execution
- `ssh_setup()`: Initialize ~/.agentbox/ssh/ directory

## Critical Implementation Notes

1. **Never use `-i` flag**: Git commands like `git rebase -i` won't work in non-interactive container context

2. **Path Hashing**: Container names use first 12 chars of SHA256(real_project_path) - collision risk is negligible

3. **Container Naming**: `agentbox-<hash>` pattern ensures per-project container isolation (separate caches and history, but shared tool authentication)

4. **Admin Mode**: `shell --admin` prints an admin banner before running the shell or command; it does not grant privileges.

## File Count
- Core files: 3 (Dockerfile, entrypoint.sh, agentbox)
- Documentation: 2 (README.md, DEVELOPMENT_NOTES.md)
- Other: .gitignore, LICENSE, CLAUDE.md
- Total: ~8 files (vs ClaudeBox's 20+)
