![AgentBox Logo](media/logo-image-only-150.png)

# AgentBox

A container-based development environment for running agentic coding tools in a more safe, isolated fashion. This makes it less dangerous to give your agent full permissions (YOLO mode / `--dangerously-skip-permissions`), which is, in my opinion, the only way to use AI agents.

## Features

- **Shares project directory with host**: Maps a volume with the source code so that you can see and modify the agent's changes on the host machine - just like if you were running your tool without a container.
- **Multi-Tool Support**: All agentic coding tools are supported, some built-in, others [via prompt](#adding-tools).
- **Unified Development Environment**: Single container image with Python, Node.js, Java, .NET, Rust, and Shell support
- **Isolated SSH**: Dedicated SSH directory for secure Git operations
- **Automatic Builds**: Builds the image when missing or when `Dockerfile` or `entrypoint.sh` changes

## Requirements

- **Container Runtime**: Docker or Podman (only rootless podman has been tested)
- **Bash 4.0+**: macOS ships with Bash 3.2, I recommend upgrading via Homebrew (`brew install bash`).

## Container Runtime

AgentBox works with Docker or Podman. The runtime is automatically detected:
- Docker is used if available and running
- Podman is used if Docker is unavailable
- Error if neither is available

No configuration needed - just install either runtime.

## Installation and Quick Start

1. Clone AgentBox to your preferred location (e.g. `~/code/agentbox/agentbox`)
2. Ensure Docker or Podman is installed and running
3. Make the script executable: `chmod +x agentbox`
4. (Strongly recommended) add an alias for global access - e.g. alias `agentbox` to `~/code/agentbox/agentbox`.
5. Run `agentbox` from your desired working directory (wherever you would normally start your agentic coding tool).

## CLI Agent Support

- claude code: built-in
- opencode: built-in
- any other agents (copilot CLI, Aider, Cursor CLI...): easily add it yourself using the prompt at [docs/prompts/add-tool.md](docs/prompts/add-tool.md).

### Adding tools

Start your coding agent in the agentbox directory and issue this (example) prompt:
> Add support for Copilot CLI to this project using the instructions at @docs/prompts/add-tool.md.

Then you can go to your project directory and run (e.g.) `agentbox --tool copilot`. Thanks to [Felix Medam](https://github.com/SputnikTea) for this very cool idea.

## Helpful Commands

```bash
# Start Claude CLI in container (--dangerously-skip-permissions is automatically included)
agentbox

# Use OpenCode instead of Claude
agentbox --tool opencode

# Or set via environment variable
AGENTBOX_TOOL=opencode agentbox

# Show AgentBox options
agentbox --help

# Show OpenCode options
agentbox --tool opencode -- --help

# Continue the most recent Claude session (with the default tool)
agentbox -- -c

# Mount additional directories for multi-project access
agentbox --add-dir ~/proj1 --add-dir ~/proj2

# Start a container shell
agentbox shell

# Set up SSH keys for AgentBox
agentbox ssh-init
```

`--tool` takes precedence over `AGENTBOX_TOOL`. Put AgentBox options before `--`; the wrapper consumes the separator and sends everything after it to the selected tool. Without it, names like `--help`, `-p`, and `shell` are interpreted by AgentBox.

## How It Works

AgentBox creates ephemeral containers (with `--rm`) that are automatically removed when you exit. However, important data persists between sessions:

```
Single Dockerfile → Build once → agentbox:latest image
                                         ↓
                    ┌────────────────────┼────────────────────┐
                    ↓                    ↓                    ↓
          Container: project1    Container: project2    Container: project3
          (ephemeral, --rm)      (ephemeral, --rm)      (ephemeral, --rm)
          Mounts: ~/code/api    Mounts: ~/code/web     Mounts: ~/code/cli

Persistent data (survives container removal):
  Cache: ~/.cache/agentbox/agentbox-<hash>/
  History: ~/.agentbox/projects/agentbox-<hash>/history/
  Claude: ~/.claude
  OpenCode: shared config/data and per-project state (see below)
```

## Languages and Tools

The unified container image includes:

- **Python**: Latest version with `uv` for fast package management
- **Node.js**: Latest LTS via NVM with npm, yarn, and pnpm
- **Java**: Latest LTS via SDKMAN with Gradle
- **.NET**: Side-by-side SDK installs for major versions 6, 8, and 10
- **Rust**: Rust 1.99.1 by default; Rust 1.101.0 with rustfmt and Clippy is available via `rust-toolchain.toml` or `cargo +1.101.0`. Both include `x86_64-pc-windows-msvc`.
- **Headless GPUI**: Fontconfig, DejaVu, X11/Wayland development libraries, and Mesa Lavapipe for software Vulkan. Allow 15–25 GiB for GPUI builds and caches; start with `cargo test -j 4`.
- **Windows cross-compilation**: LLVM/Clang/LLD 19 and NSIS, with Windows SDK 10.0.26100 and MSVC CRT 14.44.17.14 prepared at `/opt/windows-sdk`. Target-specific compiler and linker settings allow `cargo build --target x86_64-pc-windows-msvc` without downloading the SDK. Project-specific Cargo/npm tools are installed separately.
- **Shell**: Zsh (default) and Bash with common utilities
- **Claude CLI**: Pre-installed with shared authentication
- **OpenCode**: Pre-installed as an alternative AI coding tool

## Authenticating to Git or other SCC Providers

### GitHub
The `gh` tool is included in the image and can be used for all GitHub operations. My recommendation:
- Visit this link to configure a [fine-grained access-token](https://github.com/settings/personal-access-tokens/new?name=MyRepo-AI&description=For%20AI%20Agent%20Usage&contents=write&pull_requests=write&issues=write) with a sensible set of permissions predefined.
- On that page, restrict the token to the project repository.
- Create a .env file at the root of your project repository with entry `GH_TOKEN=<token>`
- Add some instructions to the CLAUDE.md file, telling it to use the `gh` tool for Git operations. You can see a slightly more complicated example in this repo, there is a sub-agent for git operations in .claude/agents and instructions in CLAUDE.md to remember to use agents.

You or your agent should convert ssh git remotes to https, ssh remotes don't work with tokens.

### GitLab
 The `glab` tool is included in the image. You can use it with a GitLab token for API operations, but not for git operations as far as I know. So for GitLab I recommend the SSH configuration detailed below.

## Git Configuration

AgentBox copies your host `~/.gitconfig` into the container on each startup. If you don't have a host gitconfig, it uses `agent@agentbox` as the default identity.

## SSH Configuration

AgentBox uses a dedicated SSH directory (`~/.agentbox/ssh/`) isolated from your main SSH keys:

```bash
# Initialize SSH for AgentBox
agentbox ssh-init
```

This will:
1. Create ~/.agentbox/ssh/ directory
2. Copy your known_hosts for host verification
3. Generate a new Ed25519 key pair (if preferred, delete them and manually place your desired SSH keys in `~/.agentbox/ssh/`).

### Environment Variables
Environment variables are loaded from `.env` files in this order (later overrides earlier):
1. `~/.agentbox/.env` (global)
2. `<project-dir>/.env` (project-specific)

`AGENTBOX_EXTRA_HOSTS` (in `~/.agentbox/.env`) injects entries into the container's `/etc/hosts` via Docker's `--add-host`. Useful when the container needs to reach host-tunneled services:

```bash
AGENTBOX_EXTRA_HOSTS="gitlab.example.com:host-gateway"
```

AgentBox includes `direnv` support - `.envrc` files are evaluated if `direnv allow`ed on the host.

## MCP Server Configuration

Due to [Claude Code bug #6130](https://github.com/anthropics/claude-code/issues/6130), by default you won't be prompted to enable MCP servers when running `agentbox` directly.

**Workaround options:**

1. **Enable individual MCP servers interactively:**
   ```bash
   agentbox shell
   claude
   ```

2. **Enable all MCP servers by default** by adding `"enableAllProjectMcpServers": true` to your Claude project or user settings.

## Data Persistence

### Package Caches
Package manager caches are stored in `~/.cache/agentbox/<container-name>/`:
- npm packages: `~/.cache/agentbox/<container-name>/npm`
- pip packages: `~/.cache/agentbox/<container-name>/pip`
- Maven artifacts: `~/.cache/agentbox/<container-name>/maven`
- Gradle cache: `~/.cache/agentbox/<container-name>/gradle`
- NuGet packages: `~/.cache/agentbox/<container-name>/nuget`
- Cargo registry and Git dependencies: `~/.cache/agentbox/<container-name>/cargo`. For offline builds, run `cargo fetch --locked` in AgentBox, then verify with `cargo build --locked --offline`.

### Shell History
Zsh history is preserved in `~/.agentbox/projects/<container-name>/history`

### Tool Data

Claude shares `~/.claude` across AgentBox projects. OpenCode uses read-write bind mounts:

| Host source (defaults shown) | Container destination | Contents |
| --- | --- | --- |
| `~/.config/opencode` | `/home/agent/.config/opencode` | Shared server config, CLI settings, plugins, and service policy |
| `~/.local/share/opencode` | `/home/agent/.local/share/opencode` | Shared database, sessions, and credentials |
| `~/.agentbox/projects/<container-name>/opencode-state` | `/home/agent/.local/state/opencode` | Per-project prompt history and other runtime state |
| `~/.agentbox/context-mode` | `/home/agent/.context-mode` | Context Mode databases, policy, and setup backups |

Absolute host `XDG_CONFIG_HOME` and `XDG_DATA_HOME` override the first two sources. OpenCode's own cache is disposable.

To install [Context Mode](https://github.com/mksglu/context-mode/blob/main/docs/install/opencode.md), run `agentbox --tool opencode -- plugin add context-mode`. OpenCode can download the plugin again when its cache is empty. If you set `CONTEXT_MODE_DATA_DIR`, point it to a persistent mount inside the container.

AgentBox disables automatic use of the shared OpenCode service in the mounted config, so normal launches use a private server inside the container with no published port. That service setting also applies to a host CLI using the same config. An explicit `--server` can still select a different server.

On WSL2 with WSLg, AgentBox forwards audio to Windows for OpenCode by mounting `/mnt/wslg/PulseServer` when the socket exists. The container runtime must be able to bind-mount that socket. Enable `attention.sound` in `cli.json` to hear OpenCode alerts.

**Back up before upgrading from v1.** The v2 migrator writes to the shared host data directory. A downgrade requires restoring the matching pre-upgrade config and data from backup; do not open the migrated database with v1. See the [OpenCode migration guide](https://opencode.ai/docs/migrate-v1/).

## Advanced Usage

### Running One-Off Commands
If you need to run a single command in the containerized environment without starting Claude CLI or an interactive shell:

```bash
# Run any command
agentbox shell npm test
```

### Rebuild Control
```bash
# Force rebuild the container image
agentbox --rebuild
```

AgentBox rebuilds when the image is missing or its stored hash of `Dockerfile` and `entrypoint.sh` is missing or differs. `--rebuild` forces a build.

## Tool / Dependency Versions
Each AgentBox image build installs the latest OpenCode v2 release. Use `agentbox --rebuild` to refresh an existing image. For a manual image build, `--build-arg OPENCODE_VERSION=<version>` selects a specific release. To keep the runtime on the version installed in the image, disable OpenCode's own updater in the shared config (`"update": "disable"`, or `"autoupdate": false` in legacy config).

Other tools follow their Dockerfile pins or installer channels; rebuilding can pick up updates to unpinned tools.

The Windows build toolchain is pinned separately: Dockerfile build arguments `RUST_VERSION`, `XWIN_VERSION`, `WINDOWS_SDK_VERSION`, and `MSVC_CRT_VERSION` select its versions. Image builds accept Microsoft's SDK/CRT license through `xwin --accept-license` and verify Windows Rust/C linking, resource compilation, and NSIS packaging as the container user.

## Alternatives
### Anthropic DevContainer
Anthropic offers a [devcontainer](https://github.com/anthropics/claude-code/tree/main/.devcontainer) which achieves a similar goal. If you like devcontainers, that's a good option. Unfortunately, I find that devcontainers sometimes have weird bugs, problematic support in IntelliJ/Mac, or they are just more cumbersome to use (try switching to a recent project with a shortcut, for example). I don't want to force people to use a devcontainer if what they really want is safe YOLO-mode isolation - the simpler solution to the problem is just containers, hence, this project.

### Comparison with ClaudeBox
AgentBox began as a simplified replacement for [ClaudeBox](https://github.com/RchGrav/claudebox). I liked the ClaudeBox project, but its complexity caused a lot of bugs and I found myself maintaning my own fork with my not-yet-merged PRs. It became easier for me to build something leaner for my own needs. Comparison:

| Feature | AgentBox | ClaudeBox |
|---------|----------|-----------|
| Files | 3 core files | 20+ files |
| Profiles | Single unified image | 20+ language profiles |
| Container Management | Simple per-project | Advanced slot system |
| Setup | Automatic | Manual configuration |

## Support and Contributing
I make no guarantee to support this project in the future, however the history is positive: I've actively supported it since September 2025. Feel free to create issues and submit PRs. The project is designed to be understandable enough that if you need specific custom changes which we don't want centrally, you can fork or just make them locally for yourself.

If you do contribute, consider that AgentBox is designed to be simple and maintainable. The value of new features will always be weighed against the added complexity. Try to find the simplest possible way to get things done and control the AI's desire to write such bloated doco.
