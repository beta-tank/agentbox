# AgentBox - Simplified multi-language development environment for Claude
FROM debian:trixie

# Prevent interactive prompts during installation
ENV DEBIAN_FRONTEND=noninteractive
ENV LANG=en_US.UTF-8
ENV LANGUAGE=en_US:en
ENV LC_ALL=en_US.UTF-8

# Bootstrap HTTPS before Debian's ca-certificates package is installed.
COPY --from=buildpack-deps:trixie-curl /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/ca-certificates.crt

# Install system dependencies and essential tools
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean && \
    echo 'Binary::apt::APT::Keep-Downloaded-Packages "true";' > /etc/apt/apt.conf.d/keep-cache && \
    sed -i '/^URIs:/s|http://|https://|g' /etc/apt/sources.list.d/debian.sources && \
    export SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt && \
    apt-get -o APT::Update::Error-Mode=any update && \
    apt-get install -y --no-install-recommends \
        # Essential tools
        ca-certificates curl wget gnupg lsb-release sudo \
        # Development tools
        git vim nano tmux htop tree direnv \
        # Build tools
        build-essential gcc g++ make cmake pkg-config \
        clang-19 lld-19 llvm-19 nsis file \
        # Shell and utilities
        zsh bash-completion locales \
        # Network tools
        openssh-client netcat-openbsd socat dnsutils iputils-ping \
        # Archive tools
        zip unzip tar gzip bzip2 xz-utils \
        # JSON/YAML tools
        jq yq \
        # Process management
        procps psmisc \
        # Python build dependencies
        python3-dev python3-pip python3-venv \
        libssl-dev libffi-dev libzstd-dev \
        # GPUI and headless rendering via Mesa Lavapipe
        libfontconfig-dev libfreetype-dev libxkbcommon-dev libxkbcommon-x11-dev \
        libx11-dev libx11-xcb-dev libxcb1-dev libwayland-dev libasound2-dev \
        fontconfig fonts-dejavu-core libvulkan1 mesa-vulkan-drivers vulkan-tools \
        # Java dependencies
        default-jdk maven gradle \
        # ICU is required by .NET (globalization) and libunwind for stack unwinding
        libicu-dev libunwind8 \
        # OpenCode audio over WSLg
        libpulse0 \
        # Search tools
        ripgrep fd-find && \
    # Setup locale
    echo "en_US.UTF-8 UTF-8" > /etc/locale.gen && \
    locale-gen && \
    # Cleanup
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

ENV PATH="/usr/lib/llvm-19/bin:${PATH}"
RUN ln -s clang /usr/lib/llvm-19/bin/clang-cl

ARG XWIN_VERSION=0.10.0
ARG WINDOWS_SDK_VERSION=10.0.26100
ARG MSVC_CRT_VERSION=14.44.17.14
RUN set -eu; \
    case "$(dpkg --print-architecture)" in \
        amd64) XWIN_ARCH=x86_64 ;; \
        arm64) XWIN_ARCH=aarch64 ;; \
        *) echo 'Windows SDK preparation requires an amd64 or arm64 host' >&2; exit 1 ;; \
    esac; \
    XWIN_PREFIX="xwin-${XWIN_VERSION}-${XWIN_ARCH}-unknown-linux-musl"; \
    XWIN_URL="https://github.com/Jake-Shadle/xwin/releases/download/${XWIN_VERSION}/${XWIN_PREFIX}.tar.gz"; \
    curl -fsSL "$XWIN_URL" -o /tmp/xwin.tar.gz; \
    printf '%s  %s\n' "$(curl -fsSL "${XWIN_URL}.sha256")" /tmp/xwin.tar.gz | sha256sum -c -; \
    tar -xzf /tmp/xwin.tar.gz -C /tmp; \
    /tmp/${XWIN_PREFIX}/xwin --accept-license --arch x86_64 \
        --sdk-version "$WINDOWS_SDK_VERSION" --crt-version "$MSVC_CRT_VERSION" \
        --cache-dir /tmp/xwin-cache splat --output /opt/windows-sdk; \
    chmod -R a+rX /opt/windows-sdk; \
    rm -rf /tmp/xwin.tar.gz /tmp/${XWIN_PREFIX} /tmp/xwin-cache

# Scope cross-compilation settings to Windows so host build scripts still use Linux tools.
ENV CC_x86_64_pc_windows_msvc="clang-cl" \
    CXX_x86_64_pc_windows_msvc="clang-cl" \
    AR_x86_64_pc_windows_msvc="llvm-lib" \
    CFLAGS_x86_64_pc_windows_msvc="--target=x86_64-pc-windows-msvc -Wno-unused-command-line-argument /vctoolsdir /opt/windows-sdk/crt /winsdkdir /opt/windows-sdk/sdk" \
    CXXFLAGS_x86_64_pc_windows_msvc="--target=x86_64-pc-windows-msvc -Wno-unused-command-line-argument /vctoolsdir /opt/windows-sdk/crt /winsdkdir /opt/windows-sdk/sdk" \
    CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_LINKER="lld-link" \
    CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_RUSTFLAGS="-Lnative=/opt/windows-sdk/crt/lib/x86_64 -Lnative=/opt/windows-sdk/sdk/lib/um/x86_64 -Lnative=/opt/windows-sdk/sdk/lib/ucrt/x86_64"

# Install GitHub CLI
RUN curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | \
    gpg --dearmor -o /usr/share/keyrings/githubcli-archive-keyring.gpg && \
    chmod 644 /usr/share/keyrings/githubcli-archive-keyring.gpg && \
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
    > /etc/apt/sources.list.d/github-cli.list && \
    apt-get update && \
    apt-get install -y gh && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

# Install GitLab CLI
RUN ARCH=$(dpkg --print-architecture) && \
    GLAB_VERSION=$(curl -sL "https://gitlab.com/api/v4/projects/34675721/releases/permalink/latest" | sed -n 's/.*"tag_name":"v\?\([^"]*\)".*/\1/p') && \
    echo "Installing glab version ${GLAB_VERSION} for ${ARCH}" && \
    curl -fsSL -o /tmp/glab.deb \
        "https://gitlab.com/gitlab-org/cli/-/releases/v${GLAB_VERSION}/downloads/glab_${GLAB_VERSION}_linux_${ARCH}.deb" && \
    dpkg -i /tmp/glab.deb || apt-get install -f -y && \
    rm /tmp/glab.deb && \
    glab --version

# Create non-root user
ARG USER_ID=1000
ARG GROUP_ID=1000
ARG USERNAME=agent
ENV XDG_RUNTIME_DIR="/run/user/${USER_ID}"

RUN groupadd -g ${GROUP_ID} ${USERNAME} || true && \
    useradd -m -u ${USER_ID} -g ${GROUP_ID} -s /bin/zsh ${USERNAME} && \
    echo "${USERNAME} ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/${USERNAME} && \
    chmod 0440 /etc/sudoers.d/${USERNAME} && \
    install -d -m 0700 -o "${USER_ID}" -g "${GROUP_ID}" "$XDG_RUNTIME_DIR" /tmp/opencode

# Switch to user for language installations
USER ${USERNAME}
WORKDIR /home/${USERNAME}

ARG RUST_VERSION=1.99.1
ENV CARGO_HOME="/home/${USERNAME}/.cargo" \
    RUSTUP_HOME="/home/${USERNAME}/.rustup"
ENV PATH="${CARGO_HOME}/bin:${PATH}"
RUN curl -fsSL https://sh.rustup.rs -o /tmp/rustup-init.sh && \
    sh /tmp/rustup-init.sh -y --no-modify-path --profile minimal \
        --default-toolchain "$RUST_VERSION" --target x86_64-pc-windows-msvc && \
    rm /tmp/rustup-init.sh && \
    rustc --version && cargo --version && rustup target list --installed

RUN rustup toolchain install 1.101.0 --profile minimal \
        --component rustfmt,clippy --target x86_64-pc-windows-msvc && \
    rustup component list --toolchain 1.101.0 --installed && \
    rustup target list --toolchain 1.101.0 --installed

RUN <<'EOF'
set -eu
SMOKE_DIR=$(mktemp -d)
cd "$SMOKE_DIR"
cat > native.c <<'C'
#include <windows.h>
#include <stdio.h>
int native_check(void) {
    puts("Windows MSVC toolchain");
    return GetCurrentProcessId() == 0;
}
C
cat > main.rs <<'RS'
extern "C" { fn native_check() -> i32; }
fn main() { std::process::exit(unsafe { native_check() }); }
RS
cat > smoke.rc <<'RC'
1 RCDATA { 1, 2, 3 }
RC
clang-cl $CFLAGS_x86_64_pc_windows_msvc /c native.c /Fonative.obj
llvm-lib /out:native.lib native.obj
llvm-rc /fo smoke.res smoke.rc
rustc --target x86_64-pc-windows-msvc -C linker=lld-link \
    $CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_RUSTFLAGS \
    -L native=. -l static=native -C link-arg=smoke.res main.rs -o smoke.exe
file smoke.exe
llvm-readobj --file-headers smoke.exe
cat > smoke.nsi <<'NSI'
Name "Toolchain smoke test"
OutFile "smoke-setup.exe"
InstallDir "$TEMP\agentbox-toolchain"
Section
SetOutPath "$INSTDIR"
File "smoke.exe"
nsExec::Exec '"$SYSDIR\cmd.exe" /c exit 0'
SectionEnd
NSI
makensis -V2 smoke.nsi
file smoke-setup.exe
cd /
rm -rf "$SMOKE_DIR"
EOF

# Install uv for Python package management
RUN curl -LsSf https://astral.sh/uv/install.sh | sh && \
    echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc && \
    echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc

# Install Node.js via NVM
ENV NVM_DIR="/home/${USERNAME}/.nvm"
RUN NVM_VERSION=$(curl -s https://api.github.com/repos/nvm-sh/nvm/releases/latest | grep '"tag_name"' | sed -E 's/.*"([^"]+)".*/\1/') && \
    echo "Installing nvm version ${NVM_VERSION}" && \
    curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/${NVM_VERSION}/install.sh | bash && \
    . "$NVM_DIR/nvm.sh" && \
    nvm install --lts && \
    nvm alias default node && \
    nvm use default

# Setup NVM in bash only (zsh will be set up after oh-my-zsh)
RUN echo 'export NVM_DIR="$HOME/.nvm"' >> ~/.bashrc && \
    echo '[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"' >> ~/.bashrc && \
    echo '[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"' >> ~/.bashrc

# Install Node.js global packages
RUN bash -c "source $NVM_DIR/nvm.sh && \
    npm install -g \
        typescript \
        @types/node \
        ts-node \
        eslint \
        prettier \
        nodemon \
        yarn \
        pnpm \
        @playwright/cli@latest"

# Install SDKMAN for Java toolchain management
RUN curl -s "https://get.sdkman.io?rcupdate=false" | bash && \
    echo 'source "$HOME/.sdkman/bin/sdkman-init.sh"' >> ~/.bashrc && \
    echo 'source "$HOME/.sdkman/bin/sdkman-init.sh"' >> ~/.zshrc && \
    bash -c "source $HOME/.sdkman/bin/sdkman-init.sh && \
        sdk install java 21.0.9-tem && \
        sdk install gradle"

# Install .NET SDKs side by side
ENV DOTNET_ROOT="/home/${USERNAME}/.dotnet"
ENV PATH="${DOTNET_ROOT}:${DOTNET_ROOT}/tools:${PATH}"
RUN curl -fsSL https://dot.net/v1/dotnet-install.sh -o /tmp/dotnet-install.sh && \
    chmod +x /tmp/dotnet-install.sh && \
    /tmp/dotnet-install.sh --channel 6.0 --install-dir "$DOTNET_ROOT" && \
    /tmp/dotnet-install.sh --channel 8.0 --install-dir "$DOTNET_ROOT" && \
    /tmp/dotnet-install.sh --channel 10.0 --install-dir "$DOTNET_ROOT" && \
    rm /tmp/dotnet-install.sh && \
    echo 'export DOTNET_ROOT="$HOME/.dotnet"' >> ~/.bashrc && \
    echo 'export PATH="$DOTNET_ROOT:$DOTNET_ROOT/tools:$PATH"' >> ~/.bashrc && \
    echo 'export DOTNET_ROOT="$HOME/.dotnet"' >> ~/.zshrc && \
    echo 'export PATH="$DOTNET_ROOT:$DOTNET_ROOT/tools:$PATH"' >> ~/.zshrc && \
    mkdir -p /home/${USERNAME}/.nuget && \
    dotnet --list-sdks

# Setup Python tools
RUN /home/${USERNAME}/.local/bin/uv tool install black && \
    /home/${USERNAME}/.local/bin/uv tool install ruff && \
    /home/${USERNAME}/.local/bin/uv tool install mypy && \
    /home/${USERNAME}/.local/bin/uv tool install pytest && \
    /home/${USERNAME}/.local/bin/uv tool install ipython && \
    /home/${USERNAME}/.local/bin/uv tool install poetry && \
    /home/${USERNAME}/.local/bin/uv tool install pipenv

# Setup Playwright skills
RUN bash -c "source $NVM_DIR/nvm.sh && playwright-cli install --skills agents"

# Install oh-my-zsh for better shell experience and setup NVM for zsh
RUN sh -c "$(wget -O- https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended && \
    sed -i 's/ZSH_THEME=".*"/ZSH_THEME="robbyrussell"/' ~/.zshrc && \
    echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc && \
    echo 'export NVM_DIR="$HOME/.nvm"' >> ~/.zshrc && \
    echo '[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"' >> ~/.zshrc && \
    echo '[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"' >> ~/.zshrc

# Setup direnv hooks for automatic .envrc loading
RUN echo 'eval "$(direnv hook bash)"' >> ~/.bashrc && \
    echo 'eval "$(direnv hook zsh)"' >> ~/.zshrc

# Add terminal size handling for better TTY support (from ClaudeBox)
RUN cat >> ~/.zshrc <<'EOF'

if [[ -o interactive && -t 0 && -t 1 ]] && command -v stty >/dev/null; then
  function _update_size {
    local rows cols
    { stty size } 2>/dev/null | read rows cols
    ((rows)) && export LINES=$rows COLUMNS=$cols
  }
  TRAPWINCH() { _update_size }
  _update_size
fi
EOF

# Configure git
RUN git config --global init.defaultBranch main && \
    git config --global pull.rebase false

# Setup tmux configuration
RUN cat > ~/.tmux.conf <<'EOF'
# Enable mouse support
set -g mouse on

# Better colors
set -g default-terminal "screen-256color"
set -ga terminal-overrides ",xterm-256color:Tc"

# Increase history
set -g history-limit 50000

# Better window/pane management
bind | split-window -h
bind - split-window -v
unbind '"'
unbind %

# Reload config
bind r source-file ~/.tmux.conf \; display-message "Config reloaded!"

# Status bar
set -g status-bg black
set -g status-fg white
set -g status-left '#[fg=green]#H '
set -g status-right '#[fg=yellow]%Y-%m-%d %H:%M'
EOF

# Switch back to root for entrypoint setup
USER root

# Copy entrypoint script
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

# Set the user for runtime
USER ${USERNAME}

# AgentBox changes BUILD_TIMESTAMP on each build to refresh the Claude and OpenCode install layers.
ARG BUILD_TIMESTAMP=unknown
RUN curl -fsSL https://claude.ai/install.sh | bash -s stable && \
    zsh -i -c 'which claude && claude --version'

ARG OPENCODE_VERSION=""
RUN bash -o pipefail -c 'curl -fsSL https://opencode.ai/v2/install | VERSION="$1" bash -s -- --no-modify-path' _ "$OPENCODE_VERSION" && \
    "$HOME/.opencode/bin/opencode" --version

# Entrypoint
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["/bin/zsh"]
