# Changelog

## [2.2.0](https://github.com/andykenward/devcontainers-templates/compare/template-v2.1.0...template-v2.2.0) (2026-12-12)


### Features

* **image:** manage claude plugins and agent skills with apm ([#60](https://github.com/andykenward/devcontainers-templates/issues/60)) ([b4dfad1](https://github.com/andykenward/devcontainers-templates/commit/b4dfad19fb5d2d227a955f33c216142877dcfda5))
* **image:** remove zizmor ([#70](https://github.com/andykenward/devcontainers-templates/issues/70)) ([6febf17](https://github.com/andykenward/devcontainers-templates/commit/6febf17b96d4c33a5862147b1ed2acc2bb2cbe1d))


### Bug Fixes

* **image:** drop the corepack setting that node 26 ignores ([#64](https://github.com/andykenward/devcontainers-templates/issues/64)) ([18ff6d4](https://github.com/andykenward/devcontainers-templates/commit/18ff6d45e66385fee8c18ca403e31b03c09ac6f6))
* **image:** make zizmor and node work in projects that lock mise ([#63](https://github.com/andykenward/devcontainers-templates/issues/63)) ([f10ce61](https://github.com/andykenward/devcontainers-templates/commit/f10ce61005673c5f621f6ddacdae7e0dd7324902))


### Performance Improvements

* **image:** cache claude code releases on the shared volume ([#68](https://github.com/andykenward/devcontainers-templates/issues/68)) ([84bff3f](https://github.com/andykenward/devcontainers-templates/commit/84bff3f0c67c3a374b04485145d19ff830e92e64))


### Reverts

* **image:** remove apm ([#69](https://github.com/andykenward/devcontainers-templates/issues/69)) ([f20b09f](https://github.com/andykenward/devcontainers-templates/commit/f20b09fdfb8a6ba6e5ac619d769207cf5f8911a3))

## [2.1.0](https://github.com/andykenward/devcontainers-templates/compare/template-v2.0.0...template-v2.1.0) (2026-12-02)


### Features

* **template:** add opt-in agent sandbox options ([#45](https://github.com/andykenward/devcontainers-templates/issues/45)) ([255df32](https://github.com/andykenward/devcontainers-templates/commit/255df32d86690090beae7dd7d4d1e93603a46750))

## [2.0.0](https://github.com/andykenward/devcontainers-templates/compare/template-v1.3.0...template-v2.0.0) (2026-11-08)


### ⚠ BREAKING CHANGES

* **template:** volumePrefix no longer covers mise installs; new projects no longer share runtimes and tools. Existing projects keep their copy of the template until they change the mount themselves.

### Features

* **template:** give each project its own mise volume ([#25](https://github.com/andykenward/devcontainers-templates/issues/25)) ([11ed3a1](https://github.com/andykenward/devcontainers-templates/commit/11ed3a1e80d96cefc323e69a654810669001050d))

## [1.3.0](https://github.com/andykenward/devcontainers-templates/compare/template-v1.2.1...template-v1.3.0) (2026-11-08)


### Features

* add the starship prompt with per-project config ([#22](https://github.com/andykenward/devcontainers-templates/issues/22)) ([b4d3a13](https://github.com/andykenward/devcontainers-templates/commit/b4d3a13d8f6f380904b1f2471a0d39eb0c45f9a0))

## [1.2.1](https://github.com/andykenward/devcontainers-templates/compare/template-v1.2.0...template-v1.2.1) (2026-11-07)


### Bug Fixes

* **image:** skip gh auth setup-git when an SSH agent has a key ([#21](https://github.com/andykenward/devcontainers-templates/issues/21)) ([38f1414](https://github.com/andykenward/devcontainers-templates/commit/38f14145f04f04f05140bfeaa68f9e7bd1e23f32))

## [1.2.0](https://github.com/andykenward/devcontainers-templates/compare/template-v1.1.0...template-v1.2.0) (2026-11-07)


### Features

* **image:** rebuild the previous major weekly, pin the Node major and tag exact builds &lt;X.Y.Z&gt;-&lt;date&gt; ([#12](https://github.com/andykenward/devcontainers-templates/issues/12)) ([3be9d75](https://github.com/andykenward/devcontainers-templates/commit/3be9d75645f0dbcfe78b87d141d7256a8cfc31dc))
* persist git config across container rebuilds ([#15](https://github.com/andykenward/devcontainers-templates/issues/15)) ([732279b](https://github.com/andykenward/devcontainers-templates/commit/732279b2e959f9953cab47755c7980ec9f0af6ff))

## [1.1.0](https://github.com/andykenward/devcontainers-templates/compare/template-v1.0.0...template-v1.1.0) (2026-11-07)


### Features

* **repo:** version releases with release-please and check PR titles ([#9](https://github.com/andykenward/devcontainers-templates/issues/9)) ([b09f851](https://github.com/andykenward/devcontainers-templates/commit/b09f85101e13266e4c263eed2dbda463b7f8bfc9))
