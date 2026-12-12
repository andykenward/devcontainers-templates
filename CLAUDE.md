# devcontainers-templates

## Layout

- `images/dev/.devcontainer/`: the prebuilt image. `Dockerfile` is build time; `devcontainer-post-create.sh` runs in users' containers on every create.
- `src/dev/`: the published template, a thin config that points at the image. Its `README.md` is the user documentation, so update it when behaviour changes.
- `test/dev/test.sh`: checks run inside a container made from the template. `.github/scripts/test-template.sh` drives it.
- `.devcontainer/`: this repo's own dev container, built from the same Dockerfile.

## Commits and PR titles

PRs are squash-merged with the PR title as the commit message, and release-please reads those titles to version and describe releases. Use [Conventional Commits](https://www.conventionalcommits.org) for every PR title and commit message: `<type>(<optional scope>)<optional !>: <description>`. The PR title check (`.github/workflows/pr-title.yaml`) blocks merging otherwise.

- `feat`: new behaviour (minor release). `fix`, `perf`, `deps`, `revert`: patch release. Add `!` after the type/scope, or a `BREAKING CHANGE:` footer, for a breaking change (major release).
- `docs`, `chore`, `refactor`, `test`, `build`, `ci`, `style`: no release.
- A change only releases the component whose files it touches: `images/dev/` (image) or `src/dev/` (template). Use scopes `image`, `template`, `ci`, `deps` or `repo` to say which part changed.
- Write the description in the imperative and lowercase, as it reads in the changelog: `feat(image): add zizmor`.
- No `<` or `>` in PR titles, even in backticks. release-please re-parses the Release PR body as HTML after decoding it, so `<X.Y.Z>` turns into a tag: it vanishes from the notes and can swallow the next component's section, which then isn't released (image 1.1.0 / template 1.2.0 hit this). Write `X.Y.Z-date` instead.
- A breaking image change (`feat(image)!:`) must also move the template's `imageVariant` default and proposals in `src/dev/devcontainer-template.json` to the new major, in the same PR. Release templates refuses to publish a template whose default is not the newest image major.

Never edit versions or changelogs by hand (`.release-please-manifest.json`, `version` in `src/dev/devcontainer-template.json`, `images/dev/CHANGELOG.md`, `docs/changelogs/`). Merging the Release PR updates them.

## Checks

Run `mise run lint` (ShellCheck, zizmor, dev container mounts match the template, image tag logic) before pushing, and `mise run test` (image build and template test, needs Docker) when the image, template or test scripts change.

## Image

- The weekly **Build image** run rebuilds the newest release of the current and previous major without the layer cache. That is how the base image's packages, mise, gh, Starship and Node patch releases update: they are unpinned in the Dockerfile on purpose, since Dependabot can't bump them. Don't pin them, and don't let the scheduled build use the cache.
- zizmor is the exception: an exact version in the Dockerfile (`ARG ZIZMOR_VERSION`) that Renovate bumps as `deps(image):` PRs. It installs outside mise, in `/usr/local`, because a project whose `mise.toml` sets `locked = true` refuses global mise tools its own lockfile doesn't list.
- The Node major is pinned (`ARG NODE_VERSION` in the Dockerfile) so a rebuild can't move projects to a new LTS line under the same tag. Move it to the next LTS in a `feat(image)!:` PR.
- A version tag is a release as last built, not fixed bytes; `<X.Y.Z>-<yyyy-mm-dd>` is that day's build of it, and a same-day rebuild replaces it.

## Volumes

- Docker copies image content into a named volume only while the volume is empty. Anything the image puts under a mounted path (`~/.claude`, `~/.config/gh`, `~/.local/share/mise`, ...) never reaches volumes that already have content. Install to `/usr/local` instead, or have `devcontainer-post-create.sh` put it in place.
- Post-create runs against volumes left by older images, and the shared ones are used by several containers at once. Keep it safe to rerun, and make a failed install warn rather than stop the later steps.
- To add a mount, change all of: both `devcontainer.json` files (`src/dev/` and the repo's own), the Dockerfile's `mkdir` list (or the folder is created as root), the ownership loop in `devcontainer-post-create.sh`, the writable checks in `test/dev/test.sh`, and the volume table in `src/dev/README.md`. Lint only compares the two `devcontainer.json` files.
