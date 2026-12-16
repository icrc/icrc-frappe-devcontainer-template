# =============================================================================
# Frappe dev container.
#
# frappe/bench, the image frappe_docker develops on, with the tooling this
# repository's scripts need: zsh as the login shell, jq for apps.json, gh for
# pull requests, and a terminal editor that does not have to be learned.
#
# frappe/bench carries bench, and pyenv and nvm with the current and the
# previous Python and Node, so a bench on either major line of Frappe runs
# here. Pinned to a release, so a rebuild is the same container, and bumped by
# a pull request, so a new toolchain is a change that is reviewed before
# development meets it. The Frappe version and the default Python and Node
# are pinned in .env, by FRAPPE_VERSION, FRAPPE_PYTHON and FRAPPE_NODE.
# Everything else is pinned to a release.
# =============================================================================
FROM docker.io/frappe/bench:v5.31.1
# zsh-in-docker publishes no checksum, so the digest is that of the release's
# script, taken when it was pinned. Bumping the version means taking it again.
ARG ZSH_IN_DOCKER_VERSION=1.2.1
ARG ZSH_IN_DOCKER_SHA256=0cf15b6f9c63a8103eb33bad87dc4b43fed0e0ad5884dff90f943ee1e868796e

# GitHub CLI. Debian has no `gh` package, so the release tarball is fetched and
# checked against the sha256 that release publishes. Bumping GH_VERSION means
# bumping both digests, from
# https://github.com/cli/cli/releases/download/v<version>/gh_<version>_checksums.txt
ARG GH_VERSION=2.105.0
ARG GH_SHA256_AMD64=79e7ab5db738c48777b696e374f8b428f0647debfb424f44d2f426370407fe2f
ARG GH_SHA256_ARM64=b1278c75107423d818f1937fd92cafc9e5e9b606631568f68d7fb816f5885a02

# betterleaks, which the pre-commit hook runs on every commit. The successor to
# gitleaks, by the same author, which now takes security patches only; it reads
# the same config and gitleaks:allow comments. Fetched the same way as gh. The
# secret scan of the repository's CI reads the version and the amd64 digest
# here, so a bump here moves both. Digests from
# https://github.com/betterleaks/betterleaks/releases/download/v<version>/checksums.txt
ARG BETTERLEAKS_VERSION=1.10.1
ARG BETTERLEAKS_SHA256_AMD64=c174b42d7aa60caf58c0c3e555c0e4bed01fe6b0d99a412bce777b5af4ce913e
ARG BETTERLEAKS_SHA256_ARM64=62a63199f9f61a6b5e5a6f58f048493db20fbc8c770014f4d903a4d97886e1bf

# lazygit, a terminal UI for git, aliased `lg` in custom.zsh. Fetched the same
# way as gh. Digests from
# https://github.com/jesseduffield/lazygit/releases/download/v<version>/checksums.txt
ARG LAZYGIT_VERSION=0.66.3
ARG LAZYGIT_SHA256_AMD64=0a23f429a95f0d09db298b3c291536d818de066aa5a85c255806f0490ff6656b
ARG LAZYGIT_SHA256_ARM64=ac0b48237f3d0283813e7154ec063237e519532feb0470c0881a1793ee78fd42

USER root

#   jq        reads apps.json in get-apps.sh
#   micro     the editor EDITOR names below
#   chromium  the browser agent-browser drives: Debian's, built for both
#             architectures, rather than the Chrome for Testing download
#             agent-browser installs unchecked and only for amd64
#   bat       syntax-highlighted cat, aliased in custom.zsh
#   bubblewrap and socat, the Claude Code sandbox on Linux: when an
#             organisation requires the sandbox, Claude Code refuses to
#             start without them
#   zstd      restoring a bench backup compressed with it
#   iproute2  ss, which stop-bench.sh uses to find what holds a port, and
#             ip, which init-firewall.sh reads the Compose network from
#   iptables  the egress firewall, init-firewall.sh
#   fzf       loaded by the oh-my-zsh plugin below
#   ripgrep   `rg`, which Claude Code uses instead of its bundled copy
#             (USE_BUILTIN_RIPGREP=0 below), being faster
#   fd-find   Debian names the binary `fdfind`, so `fd` is symlinked
#   tree      directory listings
# build-essential, curl, git, less, sudo and wget are already in frappe/bench.
#
# The slim base excludes /usr/share/doc/* from every package, and that is where
# Debian ships fzf's key-bindings.zsh and completion.zsh, which the oh-my-zsh
# plugin sources. dpkg reads dpkg.cfg.d/ in order and the last match wins, so
# this file, sorting after `docker`, lets them back in.
#
# gh, betterleaks and lazygit come as release tarballs, each checked against
# its pinned digest. fetch takes the tool, the URL and the two digests; each
# names its amd64 build its own way. curl is held to HTTPS, redirects included.
RUN printf 'path-include /usr/share/doc/fzf/*\n' > /etc/dpkg/dpkg.cfg.d/fzf \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
    bat \
    bubblewrap \
    chromium \
    fd-find \
    fzf \
    gnupg \
    iproute2 \
    iptables \
    jq \
    lsb-release \
    micro \
    procps \
    ripgrep \
    socat \
    tree \
    zsh \
    zstd \
    && ln -s /usr/bin/fdfind /usr/local/bin/fd \
    && apt-get clean && rm -rf /var/lib/apt/lists/* \
    && arch="$(dpkg --print-architecture)" \
    && case "${arch}" in \
    amd64|arm64) ;; \
    *) echo "unsupported architecture ${arch}" >&2; exit 1 ;; \
    esac \
    && fetch() { \
    sha="$3"; [ "${arch}" = arm64 ] && sha="$4"; \
    curl -fsSL --proto '=https' --proto-redir '=https' --tlsv1.2 -o "/tmp/$1.tar.gz" "$2" \
    && echo "${sha}  /tmp/$1.tar.gz" | sha256sum -c - \
    && mkdir "/tmp/$1" && tar -xzf "/tmp/$1.tar.gz" --no-same-owner -C "/tmp/$1"; \
    } \
    && gh_dir="gh_${GH_VERSION}_linux_${arch}" \
    && fetch gh "https://github.com/cli/cli/releases/download/v${GH_VERSION}/${gh_dir}.tar.gz" \
    "${GH_SHA256_AMD64}" "${GH_SHA256_ARM64}" \
    && install -m 0755 "/tmp/gh/${gh_dir}/bin/gh" /usr/local/bin/gh \
    && asset="$([ "${arch}" = amd64 ] && echo x64 || echo arm64)" \
    && fetch betterleaks \
    "https://github.com/betterleaks/betterleaks/releases/download/v${BETTERLEAKS_VERSION}/betterleaks_${BETTERLEAKS_VERSION}_linux_${asset}.tar.gz" \
    "${BETTERLEAKS_SHA256_AMD64}" "${BETTERLEAKS_SHA256_ARM64}" \
    && install -m 0755 /tmp/betterleaks/betterleaks /usr/local/bin/betterleaks \
    && asset="$([ "${arch}" = amd64 ] && echo x86_64 || echo arm64)" \
    && fetch lazygit \
    "https://github.com/jesseduffield/lazygit/releases/download/v${LAZYGIT_VERSION}/lazygit_${LAZYGIT_VERSION}_linux_${asset}.tar.gz" \
    "${LAZYGIT_SHA256_AMD64}" "${LAZYGIT_SHA256_ARM64}" \
    && install -m 0755 /tmp/lazygit/lazygit /usr/local/bin/lazygit \
    && rm -rf /tmp/gh /tmp/gh.tar.gz /tmp/betterleaks /tmp/betterleaks.tar.gz \
    /tmp/lazygit /tmp/lazygit.tar.gz \
# git over https to GitHub, authenticated by gh, so it follows the proxy like
# every other call: a corporate proxy does not relay ssh on port 22. System
# scope, so the host's ~/.gitconfig, included below, is left alone. The
# rewrites turn ssh remotes into https ones for both fetch and push.
    && git config --system credential.https://github.com.helper \
    '!/usr/local/bin/gh auth git-credential' \
    && git config --system url.https://github.com/.insteadOf git@github.com: \
    && git config --system --add url.https://github.com/.insteadOf ssh://git@github.com/ \
# The workspace and the Claude config directory, created here so a volume
# mounted over either arrives frappe-owned: Docker initialises a fresh volume
# from the image content at its target, ownership included, and creates it
# root-owned when that target is missing. ~/.ssh likewise, for the
# allowed_signers file docker-compose.yml mounts into it.
#
# ~/.gitconfig is the container's own, writable, and includes the host's,
# mounted read-only at ~/.gitconfig-host. What the editor writes
# goes after the include, so it overrides the host's value and stays in the
# container instead of landing in the host file. Appended, so anything
# frappe/bench puts there is kept.
    && chsh -s /bin/zsh frappe \
    && mkdir -p /workspace /mnt/host /home/frappe/.claude/plugins /home/frappe/.config/gh \
    && install -d -m 0700 -o frappe -g frappe /home/frappe/.ssh \
    && printf '[include]\n\tpath = /home/frappe/.gitconfig-host\n' >>/home/frappe/.gitconfig \
    && chown -R frappe:frappe /workspace /home/frappe/.claude /home/frappe/.config \
    /home/frappe/.gitconfig \
# An editor's git credentials server may run `su frappe -c git config` from
# /root, and git 2.55 dies when it cannot stat /root/.git. Search-only (711),
# no listing.
    && chmod 0711 /root

USER frappe

# The Python and Node the bench runs on, those of frappe/base at
# FRAPPE_VERSION, installed next to the ones frappe/bench ships and made the
# default. Pinned to the patch release, so a bump of frappe/bench never
# moves the interpreter the bench's virtualenv points at. pyenv skips the
# build when frappe/bench already has that exact release. The names are not
# PYTHON_VERSION and NODE_VERSION: frappe/bench sets both with ENV, which
# would silently win over a build arg of the same name.
#
# ast-grep-cli, structural code search as `ast-grep` and `sg`, goes into that
# Python too: frappe/bench has no system pip. The pinned wheel is the upstream
# release binary, hash-checked by pip, with no per-architecture download to
# maintain. pyenv's shims find it because FRAPPE_PYTHON comes first in global.
#
# agent-browser, browser automation for agents, goes into that Node: it needs
# Node 22 or later. Pinned with yarn, checked by npm against the registry's
# integrity hash, and installed without lifecycle scripts: agent-browser's only
# sets the execute bit on the native binary its package ships, done here.
# 0.42.0 is the last release whose package ships the Linux binaries: from
# 0.43.0 its postinstall downloads them unchecked, which --ignore-scripts
# skips, so the chmod below would find none.
# virtualenv, which `bench migrate-env` runs, is pinned too.
ARG FRAPPE_PYTHON
ARG FRAPPE_NODE
ARG AST_GREP_VERSION=0.51.3
ARG VIRTUALENV_VERSION=21.15.12
ARG AGENT_BROWSER_VERSION=0.42.0
ARG YARN_VERSION=1.22.22
RUN pyenv install -s "${FRAPPE_PYTHON}" \
    && PYENV_VERSION="${FRAPPE_PYTHON}" pip install --no-cache-dir --only-binary :all: \
    "ast-grep-cli==${AST_GREP_VERSION}" "virtualenv==${VIRTUALENV_VERSION}" \
    && pyenv global "${FRAPPE_PYTHON}" "${PYTHON_VERSION_PREV}" \
    && . "${NVM_DIR}/nvm.sh" \
    && nvm install "${FRAPPE_NODE}" \
    && npm install -g --ignore-scripts "yarn@${YARN_VERSION}" \
    "agent-browser@${AGENT_BROWSER_VERSION}" \
    && chmod 0755 "$(npm root -g)"/agent-browser/bin/agent-browser-linux-* \
    && nvm alias default "${FRAPPE_NODE}" \
    && nvm use default \
    && rm -rf "${NVM_DIR}/.cache" \
    && pyenv rehash

# frappectl, a client for live Frappe sites, v16 and later. With no keyring in
# a container it reads FRAPPE_SITE, FRAPPE_API_KEY and FRAPPE_API_SECRET. In a
# virtualenv of its own, so its dependencies never reach the interpreter above,
# linked into ~/.local/bin, which frappe/bench puts on PATH. Pinned like
# ast-grep, and like it installed from wheels only, so no setup script runs.
#
# semgrep, static analysis with rules written as code patterns, the same way.
# Its wheel carries the semgrep-core binary for each architecture.
ARG FRAPPECTL_VERSION=0.27.1
ARG SEMGREP_VERSION=1.186.0
RUN PYENV_VERSION="${FRAPPE_PYTHON}" python -m venv /home/frappe/.local/share/frappectl \
    && /home/frappe/.local/share/frappectl/bin/pip install --no-cache-dir --only-binary :all: \
    "frappectl==${FRAPPECTL_VERSION}" \
    && PYENV_VERSION="${FRAPPE_PYTHON}" python -m venv /home/frappe/.local/share/semgrep \
    && /home/frappe/.local/share/semgrep/bin/pip install --no-cache-dir --only-binary :all: \
    "semgrep==${SEMGREP_VERSION}" \
    && mkdir -p /home/frappe/.local/bin \
    && ln -sf /home/frappe/.local/share/frappectl/bin/frappectl /home/frappe/.local/bin/frappectl \
    && ln -sf /home/frappe/.local/share/semgrep/bin/semgrep /home/frappe/.local/bin/semgrep

# semgrep sends no usage metrics and does not ask semgrep.dev for a newer
# release: the pin above moves by pull request.
ENV SEMGREP_SEND_METRICS=off
ENV SEMGREP_ENABLE_VERSION_CHECK=0

# agent-browser drives the Debian chromium installed above.
ENV AGENT_BROWSER_EXECUTABLE_PATH=/usr/bin/chromium

ENV SHELL=/bin/zsh

ENV USE_BUILTIN_RIPGREP=0

# frappe/bench exports this from ~/.bashrc, which zsh never reads. Here it
# reaches every process, the scripts in development/ included.
ENV BENCH_DEVELOPER=1

ENV EDITOR=micro
ENV VISUAL=micro

# zsh with the powerlevel10k theme. `-p fzf` only enables the oh-my-zsh plugin;
# the fzf it loads is the Debian package installed above. ADD fetches the script
# and refuses it unless it matches its digest; it stays root-owned and
# read-only, outside /tmp, where frappe could not remove a root-owned file.
ADD --chmod=0644 --checksum=sha256:${ZSH_IN_DOCKER_SHA256} \
    https://github.com/deluan/zsh-in-docker/releases/download/v${ZSH_IN_DOCKER_VERSION}/zsh-in-docker.sh \
    /usr/local/share/zsh-in-docker.sh
RUN sh /usr/local/share/zsh-in-docker.sh \
    -p git \
    -p fzf \
    -a "export PROMPT_COMMAND='history -a' && export HISTFILE=/commandhistory/.zsh_history" \
    -x

# Root-owned and read-only, so nothing in the container rewrites the shortcuts.
COPY --chmod=0644 zsh/custom.zsh /home/frappe/.zsh-custom.zsh
RUN printf '\n# Frappe shortcuts\nsource /home/frappe/.zsh-custom.zsh\n' >> /home/frappe/.zshrc

ENV CLAUDE_CONFIG_DIR=/home/frappe/.claude

# development/ on PATH, so the git-* wrappers there answer as `git repo-status`
# and `git pr-sync` in every shell, not only the interactive zsh that sources
# custom.zsh. APPENDED, never prepended: the directory is a bind mount the
# developer writes, and it must not shadow anything in /usr/local/bin.
ENV PATH="${PATH}:/workspace/development"

# The egress firewall, and sudo cut down to it. frappe/bench gives the frappe
# user sudo for everything, which would let any process in the container flush
# the rules; what is left is the one entry that applies them.
# Last, so nothing above loses a sudo it needs, and so an allowlist change
# rebuilds this layer alone. The build fails if a wider entry survives: a base
# image that grants sudo another way must not pass unnoticed.
USER root
COPY init-firewall.sh /usr/local/bin/init-firewall.sh
COPY egress-allowlist /etc/icrc-egress-allowlist
RUN command -v setpriv >/dev/null \
    && chmod 0755 /usr/local/bin/init-firewall.sh \
    && chmod 0644 /etc/icrc-egress-allowlist \
    && sed -i '/^frappe[[:space:]]/d' /etc/sudoers \
    && grep -rl '^frappe[[:space:]]' /etc/sudoers.d | xargs -r rm -f \
    && (gpasswd -d frappe sudo 2>/dev/null || true) \
    && echo "frappe ALL=(root) NOPASSWD: /usr/local/bin/init-firewall.sh" \
    >/etc/sudoers.d/frappe-firewall \
    && chmod 0440 /etc/sudoers.d/frappe-firewall \
    && visudo -c \
    && sudo -l -U frappe | grep -q '/usr/local/bin/init-firewall.sh' \
    && ! sudo -l -U frappe | grep -Eq '(NOPASSWD: *|\) *)ALL$'
USER frappe
