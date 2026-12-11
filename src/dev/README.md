# Dev (mise, Claude Code, GitHub CLI) (dev)

A thin template on top of the prebuilt image `ghcr.io/andykenward/devcontainer-dev`, which includes:

- **mise**: manages Node.js (an LTS major pinned by the image, 26 in image `1`, with npm; pnpm or yarn when the project pins them, see [pnpm and yarn](#pnpm-and-yarn)) and any other runtime. A project's `mise.toml`, `.tool-versions`, `.nvmrc` or `.node-version` is installed on create.
- **Claude Code CLI** (`claude`), installed fresh on every create (see [Claude Code versions](#claude-code-versions)), and the Claude Code VS Code extension
- **GitHub CLI** (`gh`), with its agent skill for Claude Code at the matching version (see [The gh skill](#the-gh-skill))
- **zizmor**: audits GitHub Actions workflows for security problems (`zizmor .`)
- **APM** (`apm`): installs your Claude Code plugins and agent skills from one file, and keeps them updated (see [Plugins and skills](#plugins-and-skills))
- **Starship** prompt in bash and zsh (see [Prompt](#prompt))
- zsh with Oh My Zsh, git, and the usual base image tools
- VS Code extensions for GitHub pull requests, GitHub Actions and mise
- An init process (`init`) as PID 1, which reaps zombie processes and forwards signals

## Options

| Option | Description | Default |
| --- | --- | --- |
| `imageVariant` | Image tag. A major version (`1`) gets compatible releases and the weekly rebuilds, but no breaking changes. Also `1.2` or `1.2.3` to pin further, `latest`, or an exact build such as `1.2.3-2026-11-07` | `1` |
| `volumePrefix` | Prefix for the shared volumes. Projects with the same prefix share logins and git config | `devcontainer` |

## What persists across rebuilds

| Volume | Mounted at | Scope |
| --- | --- | --- |
| `<prefix>-claude` | `~/.claude` (`CLAUDE_CONFIG_DIR`, which includes `.claude.json`) | shared |
| `<prefix>-gh` | `~/.config/gh` | shared |
| `<prefix>-git` | `~/.config/git` (git's own config file, `~/.config/git/config`) | shared |
| `<prefix>-apm` | `~/.apm` (your plugins and skills list, `apm.yml`, and its lockfile) | shared |
| `<prefix>-agents` | `~/.agents` (the Claude Code plugins APM installs) | shared |
| `<devcontainerId>-mise` | `~/.local/share/mise` (installed runtimes and tools) | per project |
| `<devcontainerId>-history` | `/commandhistory` (bash and zsh history) | per project |
| `<devcontainerId>-vscode-extensions` | `~/.vscode-server/extensions` | per project |

Log in once (`claude`, `gh auth login`) and every container that uses the same prefix stays logged in.

mise installs are per project, so one project's runtimes and tools never show up in, or get in the way of, another's. A new volume starts with the image's global Node, and postCreate installs whatever the project's own config asks for.

Git settings work the same way. Write them to `~/.config/git/config` instead of `~/.gitconfig`, which the container recreates on every rebuild. For example, to sign commits with an SSH key from a forwarded agent (such as 1Password's):

```sh
git config --file ~/.config/git/config user.name "Your Name"
git config --file ~/.config/git/config user.email "you@example.com"
git config --file ~/.config/git/config gpg.format ssh
git config --file ~/.config/git/config user.signingkey "key::$(ssh-add -L | head -1)"
git config --file ~/.config/git/config commit.gpgsign true
```

`~/.gitconfig` is read after `~/.config/git/config`, so anything VS Code copies there from your host's `~/.gitconfig` wins. In particular, a host `gpg.ssh.program` that points at a macOS app breaks signing in the container. Remove it from the host config or override it in `~/.gitconfig`.

To start over, delete a volume, for example `docker volume rm devcontainer-claude`.

### Untrusted code

Every container with the same prefix gets your Claude Code login, GitHub CLI token, git config (including signing) and APM plugins and skills. Code that runs in the container, such as a cloned repo's install scripts, can use them. To open a repo you don't trust, give it its own `volumePrefix` (for example `untrusted`), so it starts logged out and its logins stay apart from your own.

### Cleaning up volumes

Removing a container leaves its volumes behind, and the per-project ones are named after a hash (`devcontainerId`), not the project folder. The mise volume holds every runtime the project installed, so it can be large. Run these on the host. To see which project each volume belongs to while its container still exists:

```sh
for c in $(docker ps -aq --filter label=devcontainer.local_folder); do
  docker inspect -f '{{index .Config.Labels "devcontainer.local_folder"}}' "$c"
  docker inspect -f '{{range .Mounts}}{{if eq .Type "volume"}}  {{.Name}}{{"\n"}}{{end}}{{end}}' "$c"
done
```

To list volumes that no container uses any more, such as a deleted project's:

```sh
docker volume ls --filter dangling=true
```

That list also has the shared volumes when no container uses them, and volumes from outside dev containers, so check names before removing any: `docker volume rm <name>`.

## Agent sandbox

VS Code's agent sandbox and Claude Code's sandbox run an agent's terminal commands in their own Linux namespaces. Inside the sandbox, a command can only write to the project and can only reach the network the way you allow. The image includes everything they need (bubblewrap, socat, slirp4netns, util-linux and iptables). But Docker's default settings stop a container from creating namespaces, so the sandboxes only work once you uncomment these two lines in `devcontainer.json`:

```jsonc
"runArgs": ["--device=/dev/net/tun"],
"securityOpt": ["seccomp=unconfined", "apparmor=unconfined", "systempaths=unconfined"],
```

Then run **Dev Containers: Rebuild Container**. On a Linux host running Ubuntu 23.10 or later, VS Code's sandbox also needs the host's AppArmor restriction on user namespaces turned off: `sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0` (that command lasts until reboot; add it to `/etc/sysctl.d/` to keep it). That turns the restriction off for the whole host. Claude Code's sandbox works without the change. Docker Desktop on macOS and Windows doesn't have this restriction.

These options are off by default because they loosen the container's isolation from the host for every process in it, not only for sandboxed commands. Turn them on in projects where you want the sandbox, and leave them off otherwise.

Then turn the sandbox on in whichever agent you use:

- **Claude Code:** add `"sandbox": { "enabled": true }` to the project's `.claude/settings.json`, or run `/sandbox`.
- **VS Code (Copilot):** set `chat.agent.sandbox.enabled` to `on`, or use **Sandboxing for terminal** in the chat permissions picker. Limit network access with `chat.agent.sandbox.network.allowedDomains`. VS Code won't fall back to running commands outside the sandbox, so with the sandbox on in a container started without the options above, every agent command fails.

The sandbox doesn't replace a separate `volumePrefix` for [untrusted code](#untrusted-code). Sandboxed commands can still read your logins unless you deny those paths, for example with `chat.agent.sandbox.fileSystem.userConfiguredPaths` in VS Code.

## Plugins and skills

[APM](https://microsoft.github.io/apm/) (Agent Package Manager) installs Claude Code plugins and agent skills from a list in `apm.yml`, and pins each one to a commit in `apm.lock.yaml`.

### Yours, in every project

Your list is `~/.apm/apm.yml`, on the shared `<prefix>-apm` volume. If you have no list yet, a create starts one from the image's default, which installs Anthropic's [`claude-md-management`](https://github.com/anthropics/claude-plugins-official/tree/main/plugins/claude-md-management) plugin (audits and improves `CLAUDE.md` files) and has examples to copy. After that the file is yours, and a rebuild never changes it. Add a skill repo or a plugin:

```yaml
dependencies:
  apm:
    - git: vercel-labs/agent-skills       # skills from a repo
      skills:
        - deploy-to-vercel                # or leave out `skills:` for all of them
    - git: https://github.com/anthropics/claude-plugins-official
      path: plugins/commit-commands       # a Claude Code plugin
```

Then run `apm install -g`. Each create also runs it, so a new machine or rebuild gets the same set. Skills go to `~/.claude/skills`. Plugins go to `~/.agents/plugins` and are turned on in `~/.claude/settings.json`. Removing an entry and running `apm install -g` again removes its files.

| Command | Does |
| --- | --- |
| `apm deps list -g` | What is installed, and at which version |
| `apm outdated -g` | What has moved upstream (each create prints this too) |
| `apm update -g` | Moves everything to the newest commits and rewrites the lockfile |

Each create installs the commits your lockfile pins, so nothing changes under you until you run `apm update -g`. The `apm` CLI itself is updated by the weekly image rebuild, so ignore its `apm self-update` hint.

APM's plugins are reported not to load in git worktrees or in non-interactive `claude -p` runs. Skills load everywhere.

### The gh skill

The image includes the GitHub CLI's own [`gh` skill](https://github.com/cli/cli/tree/trunk/skills/gh), from the release tag of its `gh` (`cli/cli/skills/gh#vX.Y.Z`). That way its advice matches the commands and flags you have. The weekly image rebuild moves `gh` and the skill together.

The skill isn't in your `apm.yml`. It lives in the image, and each create links the shared `~/.claude/skills/gh` to it, so containers on images with different `gh` versions each get their own version. It needs no network on create.

- **To leave it out of a project**, set `"DEVCONTAINER_GH_SKILL": "false"` in its `containerEnv`.
- **To use your own copy everywhere**, put a real directory at `~/.claude/skills/gh`. Creates then leave it alone.

### A project's own

A project can commit its own `apm.yml` and `apm.lock.yaml` at the repo root (`apm init`, then `apm install <package>`). Each create installs them into the project's `.claude/`, next to yours. Both sets load:

- Plugin skills are namespaced (`plugin:skill`), so yours and the project's never clash.
- A plugin turned on or off in the project's `.claude/settings.json` overrides your setting. Override it back for yourself in `.claude/settings.local.json`, which isn't committed.
- When a plain skill has the same name in both places, yours (`~/.claude/skills`) wins.

To have Dependabot open pull requests when a project's packages move upstream, add this to the project's `.github/dependabot.yml`. It needs a committed `apm.lock.yaml`:

```yaml
  - package-ecosystem: apm
    directory: /
    schedule:
      interval: weekly
```

Plugins and skills are instructions and scripts that Claude Code follows, fetched from their upstream repos. List only sources you trust, and read what an update changes before you take it.

## Prompt

bash and zsh both use the [Starship](https://starship.rs) prompt, configured by the image's `~/.config/starship.toml`. That config updates with image releases. On top of Starship's defaults (git branch and status, runtime versions, command duration), it shows the exit code of a failed command, mise's health and the lines changed in git. It uses symbols that every font has, so no Nerd Font is needed.

To change the prompt for a project, copy the image's config into the project and edit the copy:

```sh
cp ~/.config/starship.toml .devcontainer/starship.toml
```

The template sets `DEVCONTAINER_STARSHIP_CONFIG` to `.devcontainer/starship.toml`. Every new shell checks for that file and uses it (as `STARSHIP_CONFIG`) when it exists, so open a new terminal, or run `exec zsh`, to see changes; no rebuild needed. Starship reads only one config, so the project file replaces the image's instead of adding to it, and it no longer gets the image's updates. Delete it to go back to the image's config.

If your host terminal has a Nerd Font, `starship preset nerd-font-symbols` in the project file gives you the icon set.

## pnpm and yarn

Node comes with npm only: Node 25 and later don't include corepack, and the image doesn't add it. A project that uses pnpm or yarn pins it in its `mise.toml`, and create installs it:

```toml
[tools]
pnpm = "10.4.1"
# or: yarn = "4.9.1"
```

A `packageManager` field in `package.json` doesn't install anything on its own. Keep it matching the mise pin, so tools that read it agree.

## mise in terminals, tasks and tools

Terminal shells run `mise activate`, so the project's `[env]` and hooks apply as you `cd`. Everything else (VS Code tasks and extensions, `devcontainer exec`, scripts) uses mise's shims, which pick each tool's version for the folder it runs in, but don't set the `[env]` values. Use `mise exec --` or `mise run` when a command needs them.

## mise security

- **Trust:** on create, mise trusts the project's own config (its `mise.toml`, `.tool-versions` and so on). Any other config, such as a repo you clone inside the project, gets no trust until you run `mise trust` there. Until then, its env, hooks and tasks don't run.
- **No community plugins:** paranoid mode refuses to install unregistered community plugins, and the `asdf` and `vfox` plugin backends are off. A project that needs them can set `disable_backends = []` in its own `mise.toml`.
- **Verification:** mise checks checksums, GitHub attestations, SLSA, cosign and npm provenance where tools publish them. For pinned versions, commit a `mise.lock` (see `lockfile` and `locked` in the mise docs).

## Updating

The image is rebuilt every week from the newest release of its current and previous major, and the version tags move to the new build. Use **Dev Containers: Rebuild Container** to pull it. Pin an exact build with its dated tag (`1.2.3-2026-11-07`) if a rebuild ever breaks something; a rebuild of the same release on the same day replaces that tag. A breaking image change gets a new major version: switch `1` to `2` in `devcontainer.json` when you are ready. See the [image changelog](https://github.com/andykenward/devcontainers-templates/blob/main/images/dev/CHANGELOG.md).

### Claude Code versions

The Claude Code CLI isn't baked into the image. Each create or rebuild installs the newest release, and the CLI's auto-updater keeps it current while the container runs. Run `claude update` to update right away.

Each release downloads once per machine, as a 120 MB compressed build. Create keeps the binary in `~/.claude/devcontainer-cache` on the shared volume, checks it against the release's published checksum, and installs from there on later creates of that release. That check still needs a network connection. The cache keeps the two releases used most recently for each platform, about 310 MB each, and only one when the disk has less than 1 GB free before a download. Delete the folder to clear it.

To start a project on a specific version, set it in the project's `devcontainer.json`:

```jsonc
"containerEnv": {
  "CLAUDE_CODE_VERSION": "stable", // or an exact version such as "2.1.319"
  "DISABLE_AUTOUPDATER": "1"       // optional: stay on that version
}
```

The VS Code extension bundles its own copy of Claude Code and updates with the extension.
