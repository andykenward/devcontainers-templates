#!/usr/bin/env bash
# Run by the template's postCreateCommand after each (re)build.
set -euo pipefail

uid="$(id -u)"
gid="$(id -g)"

# Volumes created by an older image, or before updateRemoteUserUID changed the
# user's UID, may be owned by someone else. Fix ownership so tools can write.
for dir in \
  "${CLAUDE_CONFIG_DIR:-$HOME/.claude}" \
  "$HOME/.apm" \
  "$HOME/.agents" \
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

# Claude Code plugins and agent skills via APM: the user's own list in
# ~/.apm/apm.yml (shared volume, at the commits its lockfile pins), then the
# project's apm.yml if it has one. Outside CI a plain install also keeps the
# project's locked commits, and unlike --frozen works before a lockfile exists.
# Start a missing list from the image's default. The image keeps it outside
# the volume, so a volume that an older image first mounted (empty) gets it.
if [ ! -e "$HOME/.apm/apm.yml" ]; then
  echo "Starting your APM list from the image's default (~/.apm/apm.yml)"
  cp /usr/local/share/devcontainer/apm/apm.yml /usr/local/share/devcontainer/apm/apm.lock.yaml "$HOME/.apm/" ||
    echo "WARNING: could not create ~/.apm/apm.yml" >&2
fi

# The gh agent skill at this container's gh release, in a per-container
# folder that the shared ~/.claude/skills/gh links to, so containers with
# different gh versions each see their own (see "The gh skill" in the README).
gh_skill_link="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills/gh"
gh_skill_dir="$HOME/.local/share/devcontainer/gh-skill"
gh_version="$(gh --version 2>/dev/null | awk 'NR == 1 { print $3 }')" || true
if [ "${DEVCONTAINER_GH_SKILL:-true}" != false ] && [ -n "$gh_version" ] &&
  { [ -L "$gh_skill_link" ] || [ ! -e "$gh_skill_link" ]; }; then
  echo "Installing the gh agent skill (v$gh_version)"
  if mkdir -p "$gh_skill_dir" "$(dirname "$gh_skill_link")" &&
    (cd "$gh_skill_dir" && apm install --target claude "cli/cli/skills/gh#v$gh_version"); then
    ln -sfn "$gh_skill_dir/.claude/skills/gh" "$gh_skill_link"
  else
    echo "WARNING: gh skill install failed. Rerun devcontainer-post-create once online." >&2
  fi
fi

if [ -f "$HOME/.apm/apm.yml" ]; then
  echo "Installing your APM packages (~/.apm/apm.yml)"
  if apm install --global; then
    if [ -f "$HOME/.apm/apm.lock.yaml" ]; then apm outdated --global || true; fi
  else
    echo "WARNING: apm install -g failed. Fix ~/.apm/apm.yml, then run apm install -g." >&2
  fi
fi
if [ -f apm.yml ]; then
  echo "Installing the project's APM packages (apm.yml)"
  apm install || echo "WARNING: apm install failed. Fix apm.yml, then run apm install." >&2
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
