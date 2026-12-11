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
# Each release downloads once per machine (the 120 MB compressed build): its
# binary is cached on the shared ~/.claude volume and checked against the
# release's published checksum before each use. The official installer is the
# fallback. The cache keeps the two most recently used releases.
claude_releases=https://downloads.claude.ai/claude-code-releases
claude_cache="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/devcontainer-cache"
case "$(uname -m)" in
  x86_64) claude_platform=linux-x64 ;;
  aarch64) claude_platform=linux-arm64 ;;
  *) claude_platform=unsupported ;;
esac
# Prints release $1's published sha256 for this platform from manifest $2.
claude_checksum() {
  curl -fsSL "$claude_releases/$1/$2" | jq -er --arg p "$claude_platform" '.platforms[$p].checksum'
}
# Downloads release $1's compressed build into the cache, checking it and the
# binary it unpacks to, which is cut at the published size as the official
# installer does. zstd dies of SIGPIPE when that cut stops the stream early, so
# its exit status is ignored and the checksum decides. Under its own temporary
# name, as containers that share the volume can create at the same time.
cache_claude_code() {
  local tmp sum size ok=0
  read -r sum size < <(curl -fsSL "$claude_releases/$1/manifest.json" |
    jq -er --arg p "$claude_platform" '.platforms[$p] | "\(.checksum) \(.size)"') &&
    [[ "$size" =~ ^[0-9]+$ ]] || return 1
  mkdir -p "$claude_cache" && tmp="$(mktemp "$claude_cache/.download.XXXXXX")" || return 1
  curl -fsSL -o "$tmp.zst" "$claude_releases/$1/$claude_platform/claude.zst" &&
    sha256sum -c --status <<<"$(claude_checksum "$1" manifest.zst.json)  $tmp.zst" 2>/dev/null &&
    { zstd -dqc "$tmp.zst" || true; } | head -c "$size" >"$tmp" &&
    sha256sum -c --status <<<"$sum  $tmp" 2>/dev/null &&
    chmod 755 "$tmp" && mv "$tmp" "$claude_cache/claude-$1-$claude_platform" || ok=1
  rm -f "$tmp" "$tmp.zst"
  return "$ok"
}
# Keeps this platform's $1 most recently used releases (about 310 MB each).
prune_claude_cache() {
  find "$claude_cache" -maxdepth 1 -name "claude-*-$claude_platform" -printf '%T@ %p\n' 2>/dev/null |
    sort -rn | tail -n +"$(($1 + 1))" | cut -d' ' -f2- | xargs -r -d '\n' rm -f || true
}
install_claude_code() {
  local version="$1" cached
  case "$1" in
    latest | stable) version="$(curl -fsSL "$claude_releases/$1")" || version="" ;;
  esac
  cached="$claude_cache/claude-$version-$claude_platform"
  if [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]]; then
    if [ -f "$cached" ] && sha256sum -c --status <<<"$(claude_checksum "$version" manifest.json)  $cached" 2>/dev/null; then
      echo "Using Claude Code $version from the cache"
    else
      # A download needs about 450 MB (build and binary) beside the cache, and the
      # official installer, if it falls back to that, writes to this volume too.
      # So when space is short, keep only the newest release before downloading.
      if [ -d "$claude_cache" ] && [ "$(df --output=avail -m "$claude_cache" | tail -n 1)" -lt 1024 ]; then
        prune_claude_cache 1
      fi
      cache_claude_code "$version" || cached=""
    fi
    # Made readable and executable by all if it isn't (mktemp makes it 0600, and a
    # restored volume can lose the bits), and marked as just used, so another
    # container's cleanup keeps it. Both only work on a file this user owns, so a
    # release that a container running as another user cached is used as it is.
    # The check fails, and touch -c creates nothing, if that cleanup removed it
    # after the checksum check. Run from the cache folder, as the official
    # installer runs it from its own, with the target as given: "stable" also sets
    # the auto-updater's channel.
    if [ -n "$cached" ] && { { [ -r "$cached" ] && [ -x "$cached" ]; } || chmod 755 "$cached" 2>/dev/null; } &&
      { touch -c "$cached" 2>/dev/null || true; } &&
      (cd "$claude_cache" && "$cached" install "$1"); then
      return 0
    fi
  fi
  curl -fsSL https://claude.ai/install.sh | bash -s -- "$1"
}
echo "Installing Claude Code (${CLAUDE_CODE_VERSION:-latest})"
if install_claude_code "${CLAUDE_CODE_VERSION:-latest}"; then
  claude --version
else
  echo "WARNING: Claude Code install failed. Rerun devcontainer-post-create once online." >&2
fi
prune_claude_cache 2
# And downloads that a stopped create left behind.
find "$claude_cache" -maxdepth 1 -name '.download.*' -mmin +60 -delete 2>/dev/null || true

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

# The image's gh agent skill, which matches its gh (see "The gh skill" in the
# README). A real directory there is the user's own copy and is left alone.
gh_skill_link="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills/gh"
if [ "${DEVCONTAINER_GH_SKILL:-true}" != false ] &&
  { [ -L "$gh_skill_link" ] || [ ! -e "$gh_skill_link" ]; }; then
  mkdir -p "$(dirname "$gh_skill_link")" &&
    ln -sfn /usr/local/share/devcontainer/gh-skill/.claude/skills/gh "$gh_skill_link" ||
    echo "WARNING: could not link the gh agent skill into $gh_skill_link" >&2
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
