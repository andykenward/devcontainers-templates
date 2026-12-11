#!/usr/bin/env bash
# Run by the template's postCreateCommand after each (re)build.
set -euo pipefail

uid="$(id -u)"
gid="$(id -g)"

# Volumes created by an older image, or before updateRemoteUserUID changed the
# user's UID, may be owned by someone else. Fix ownership so tools can write.
for dir in \
  "${CLAUDE_CONFIG_DIR:-$HOME/.claude}" \
  "$HOME/.config/gh" \
  "$HOME/.config/git" \
  "${MISE_DATA_DIR:-$HOME/.local/share/mise}" \
  "$HOME/.vscode-server/extensions" \
  /commandhistory; do
  if [ -d "$dir" ] && [ "$(stat -c %u "$dir")" != "$uid" ]; then
    echo "Fixing ownership of $dir"
    sudo chown -R "$uid:$gid" "$dir"
  fi
done

# Install the global tools (e.g. a newer Node than the shared volume has)
# plus anything the project declares in mise.toml / .tool-versions / .nvmrc.
if command -v mise >/dev/null 2>&1; then
  # Trust only this project's own config (the workspace folder). Configs
  # anywhere else, such as other repos cloned into the container, still need
  # `mise trust` before their env, hooks and tasks run.
  mise trust --yes --quiet . 2>/dev/null || true
  # A failed install (offline, a tool with no build for this platform, a typo
  # in the project's config) must not stop the steps below: Claude Code and
  # git's credentials don't depend on the project's tools.
  if ! mise install --yes; then
    echo "WARNING: mise install failed. Fix the project's mise config, then run mise install." >&2
  fi
  # Older images installed zizmor as a global mise tool (see the Dockerfile):
  # drop those versions unless the project pins it, so their shim, ahead on
  # PATH, can't shadow /usr/local/bin. Only mise volumes created before that
  # change have them.
  if [ -d "${MISE_DATA_DIR:-$HOME/.local/share/mise}/installs/zizmor" ]; then
    mise prune --tools zizmor >/dev/null 2>&1 || true
  fi
  mise reshim || true
fi

# Claude Code CLI: installed here rather than in the image, so every create or
# rebuild starts on the newest release; the auto-updater keeps it current after
# that. Set CLAUDE_CODE_VERSION (containerEnv) to "stable" or an exact version
# to start on that instead (add DISABLE_AUTOUPDATER=1 to stay on it).
echo "Installing Claude Code (${CLAUDE_CODE_VERSION:-latest})"
if curl -fsSL https://claude.ai/install.sh | bash -s -- "${CLAUDE_CODE_VERSION:-latest}"; then
  claude --version
else
  echo "WARNING: Claude Code install failed. Rerun devcontainer-post-create once online." >&2
fi

# Let git use gh's credentials for HTTPS remotes when gh is logged in, unless
# an SSH agent with a key is forwarded (e.g. from 1Password): then git talks to
# GitHub over SSH and gh's token stays out of git.
if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
  if [ -n "${SSH_AUTH_SOCK:-}" ] && ssh-add -l >/dev/null 2>&1; then
    echo "SSH agent has a key: leaving git's credential helpers alone"
  else
    # Into ~/.gitconfig, which each rebuild recreates. Without it, git writes
    # --global to ~/.config/git/config when ~/.gitconfig doesn't exist: the
    # shared volume, where the helper would reach containers with an agent.
    GIT_CONFIG_GLOBAL="$HOME/.gitconfig" gh auth setup-git
  fi
fi
