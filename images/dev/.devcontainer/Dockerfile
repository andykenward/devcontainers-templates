# Prebuilt dev image: mise (Node.js + any other runtimes), GitHub CLI, zizmor,
# APM (Claude Code plugins and agent skills), Starship prompt.
# The Claude Code CLI is installed at create time by devcontainer-post-create.
# Built and published by .github/workflows/build-image.yaml.
# Base image is pinned to an exact version so Dependabot can bump it.
FROM mcr.microsoft.com/devcontainers/base:3.0.14-ubuntu24.04

ARG USERNAME=vscode
# Node major. Pinned so a weekly rebuild can't move projects to a new LTS line
# under the same image tag. Bump it in a feat(image)!: PR when the next LTS lands
# (even-numbered majors, each October); the rebuild still picks up 26.x patches.
ARG NODE_VERSION=26

# --- mise and the GitHub CLI (system installs from their official apt repos) --
# gh is here rather than a dev container feature so the build knows its version
# and can add the matching agent skill (below).
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends ca-certificates curl gpg; \
    install -dm 755 /etc/apt/keyrings; \
    curl -fsSL https://mise.jdx.dev/gpg-key.pub | gpg --dearmor -o /etc/apt/keyrings/mise-archive-keyring.gpg; \
    echo "deb [signed-by=/etc/apt/keyrings/mise-archive-keyring.gpg arch=$(dpkg --print-architecture)] https://mise.jdx.dev/deb stable main" \
      > /etc/apt/sources.list.d/mise.list; \
    curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg -o /etc/apt/keyrings/githubcli-archive-keyring.gpg; \
    chmod 644 /etc/apt/keyrings/githubcli-archive-keyring.gpg; \
    echo "deb [signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg arch=$(dpkg --print-architecture)] https://cli.github.com/packages stable main" \
      > /etc/apt/sources.list.d/github-cli.list; \
    apt-get update; \
    apt-get install -y --no-install-recommends mise gh jq zstd; \
    apt-get clean; rm -rf /var/lib/apt/lists/*; \
    gh --version

# --- One git ------------------------------------------------------------------
# The base image builds a newer git into /usr/local, but Ubuntu's git package
# (which gh's package needs) leaves an older /usr/bin/git that tools such as GitLens
# find instead. Divert it so /usr/bin/git is the newer one, and apt updates to
# Ubuntu's git don't overwrite the link.
RUN set -eux; \
    dpkg-divert --local --rename --add /usr/bin/git; \
    ln -s /usr/local/bin/git /usr/bin/git; \
    /usr/bin/git --version

# --- Environment ---------------------------------------------------------------
# CLAUDE_CONFIG_DIR moves ~/.claude.json into ~/.claude so a single volume
# persists Claude Code's login, settings and history across rebuilds.
ENV CLAUDE_CONFIG_DIR=/home/${USERNAME}/.claude \
    MISE_DATA_DIR=/home/${USERNAME}/.local/share/mise \
    PATH=/home/${USERNAME}/.local/bin:/home/${USERNAME}/.local/share/mise/shims:${PATH}

# Every directory that the template mounts a volume onto must exist in the image
# and be owned by the user. Docker copies image content (and ownership) into an
# empty named volume on first use; a missing directory would be created as root.
RUN set -eux; \
    mkdir -p /commandhistory; \
    chown ${USERNAME}:${USERNAME} /commandhistory; \
    su ${USERNAME} -c "mkdir -p \
      /home/${USERNAME}/.agents \
      /home/${USERNAME}/.apm \
      /home/${USERNAME}/.claude \
      /home/${USERNAME}/.config/gh \
      /home/${USERNAME}/.config/git \
      /home/${USERNAME}/.config/mise \
      /home/${USERNAME}/.local/bin \
      /home/${USERNAME}/.local/share/mise \
      /home/${USERNAME}/.vscode-server/extensions"

COPY --chmod=755 devcontainer-post-create.sh /usr/local/bin/devcontainer-post-create
COPY --chown=${USERNAME}:${USERNAME} shellrc.sh /home/${USERNAME}/.devcontainer-shellrc.sh
COPY --chown=${USERNAME}:${USERNAME} starship.toml /home/${USERNAME}/.config/starship.toml
USER ${USERNAME}

# Cooldown for what mise installs below by "latest" or a major (Node, Starship):
# "latest" and "26" only resolve to releases at least 7 days old, like
# Dependabot's and Renovate's, so a compromised or broken release has time to
# be pulled. An ARG, not ENV, so it applies to the build only and isn't left in
# users' containers.
ARG MISE_MINIMUM_RELEASE_AGE=7d

# Shell integration for bash and zsh: mise activation, persistent history and
# the Starship prompt.
RUN set -eux; \
    echo '. "$HOME/.devcontainer-shellrc.sh"' >> ~/.bashrc; \
    echo '. "$HOME/.devcontainer-shellrc.sh"' >> ~/.zshrc

# Global tools via mise (projects override with their own mise.toml/.nvmrc/.node-version):
# Node.js. It lives in ~/.config/mise/config.toml, so postCreate's
# `mise install` also puts it on the project's mise volume. ~/.config/mise/mise.lock
# locks it to the exact version installed here, for projects that set
# locked = true (see zizmor and APM below). Each image build writes a new one.
# Lock by tool name, not node@X.Y.Z: a lock entry only matches the specifier the
# config asks for ("26"). The build's release-age cooldown still applies.
#
# Hardening, in the same global config:
# - paranoid "plugins": refuse to install unregistered community plugins.
# - disable_backends: the asdf and vfox plugin backends run community install
#   scripts. A trusted project that needs them can set disable_backends = []
#   in its own mise.toml.
# No config path is trusted automatically: postCreate trusts the project's own
# config, and anything else (e.g. a repo cloned to look at) asks first.
RUN set -eux; \
    mise settings set paranoid plugins; \
    mise settings set disable_backends asdf,vfox; \
    mise settings set idiomatic_version_file_enable_tools node; \
    mise use --global "node@${NODE_VERSION}"; \
    mise lock --global node; \
    mise reshim; \
    mise cache clear; \
    node --version; npm --version

# Starship prompt (configured in ~/.config/starship.toml), in /usr/local/bin
# rather than the mise data dir. That dir is the shared mise volume, and an
# existing volume keeps its old content, so the prompt would only appear once
# postCreate's `mise install` had run. mise still downloads and verifies it,
# then forgets it so it isn't left in the image's copy of the volume.
RUN set -eux; \
    mise install starship@latest; \
    sudo install -m 755 "$(mise where starship@latest)/starship" /usr/local/bin/starship; \
    mise uninstall starship@latest; \
    starship --version

# zizmor (audits GitHub Actions workflows) and APM (Claude Code plugins and
# agent skills) in /usr/local, outside mise like Starship, so a project with
# locked = true or a failed `mise install` can't take them away. They come after
# mise's shims on PATH, so a project that pins its own zizmor gets that one.
# APM needs its _internal folder beside the binary. Renovate bumps each ARG
# under a "# renovate:" line, 7 days after a release.
# renovate: datasource=github-releases depName=zizmorcore/zizmor
ARG ZIZMOR_VERSION=1.33.1
# renovate: datasource=github-releases depName=microsoft/apm
ARG APM_VERSION=0.39.4
RUN set -eux; \
    mise install "zizmor@${ZIZMOR_VERSION}" "github:microsoft/apm@${APM_VERSION}"; \
    sudo install -m 755 "$(mise where "zizmor@${ZIZMOR_VERSION}")/zizmor" /usr/local/bin/zizmor; \
    sudo cp -R "$(mise where "github:microsoft/apm@${APM_VERSION}")" /usr/local/lib/apm; \
    sudo ln -s /usr/local/lib/apm/apm /usr/local/bin/apm; \
    mise uninstall "zizmor@${ZIZMOR_VERSION}" "github:microsoft/apm@${APM_VERSION}"; \
    mise cache clear; \
    zizmor --version; apm --version

# The GitHub CLI's own agent skill (cli/cli skills/gh) at the tag of the gh
# installed above, so its advice matches gh's commands. postCreate links
# ~/.claude/skills/gh to it. APM's working files go: ~/.apm is a volume mount
# point, and Docker would copy them into every new volume.
RUN set -eux; \
    dir=/usr/local/share/devcontainer/gh-skill; \
    sudo install -d -o "$(id -u)" "$dir"; \
    cd "$dir"; \
    apm install --target claude "cli/cli/skills/gh#v$(gh --version | awk 'NR == 1 { print $3 }')"; \
    test -s .claude/skills/gh/SKILL.md; \
    rm -rf apm_modules .apm-local ~/.cache/apm; \
    find ~/.apm -mindepth 1 -delete; \
    sudo chown -R root:root "$dir"

# The Claude Code CLI is not in the image: devcontainer-post-create installs the
# newest release into ~/.local/bin on every create, so projects never start on a
# stale version.

USER root

# The default APM list and its lockfile, which postCreate copies into a missing
# ~/.apm. Late, so a Dependabot bump to them doesn't rebuild the installs above.
COPY apm.yml apm.lock.yaml /usr/local/share/devcontainer/apm/

# Labels last: IMAGE_VERSION changes every release, and anything that uses a
# changed ARG (and every RUN after it) misses the layer cache. Here it only
# touches this metadata layer, so the cached installs above are reused.
# IMAGE_VERSION is passed by build-image.yaml; "dev" for local and test builds.
ARG IMAGE_VERSION=dev
LABEL org.opencontainers.image.title="devcontainer-dev" \
      org.opencontainers.image.description="Dev container image: mise, GitHub CLI, zizmor, APM, Starship; Claude Code installed on create" \
      org.opencontainers.image.source="https://github.com/andykenward/devcontainers-templates" \
      org.opencontainers.image.version="${IMAGE_VERSION}"
