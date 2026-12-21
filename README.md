# nix-ci

Reusable GitHub Actions workflows and composite actions for Nix flake repositories.

Three jobs, done once:

- **Test flake outputs** — evaluate the flake, then build every declared output on a runner that can
  actually build it.
- **Update flake inputs** — run `nix flake update` on a schedule and open a PR that shows what the
  update really changes, as a package diff, not just a lock-file hash bump.
- **Publish to a binary cache** — sign and push what was built, to any S3-compatible cache, and
  publish a [kasha] generation manifest for it.

Nothing here assumes a hosting provider or secrets layout, and every site-specific value arrives as
an input. One exception: `setup-nix` reads from the public Zebradil cache by default (see
[Zebradil cache](#zebradil-cache)).

## Quickstart

Pick the shape that matches your repository.

### A package or library flake

Everything under `checks.<system>` is built and published. Put your linters and tests in `checks`
and `nix flake check` reproduces CI exactly.

<!-- x-release-please-start-version -->
```yaml
# .github/workflows/ci.yaml
name: CI
on:
  pull_request:
  push:
    branches: [main]

jobs:
  ci:
    uses: zebradil/nix-ci/.github/workflows/ci.yaml@v6.3.0
    with:
      discovery-types: checks
      runner-mapping: |
        x86_64-linux:ubuntu-latest
        aarch64-darwin:macos-26
      cache-url: ${{ vars.NIX_CACHE_URL }}
      cache-public-key: ${{ vars.NIX_CACHE_PUBLIC_KEY }}
    secrets:
      cache-signing-key: ${{ secrets.CACHE_SIGNING_KEY }}
      cache-s3-url: ${{ vars.CACHE_S3_URL }}
      aws-access-key-id: ${{ secrets.AWS_ACCESS_KEY_ID }}
      aws-secret-access-key: ${{ secrets.AWS_SECRET_ACCESS_KEY }}
```
<!-- x-release-please-end -->

Put the cache URL and public key in repository **variables**, not secrets: `vars` are readable by
fork pull requests and `secrets` are not, so a fork still gets cache reads.

Every run that can read the secrets publishes — pushes to `main` and pull requests from the
repository itself — so a pull request's build is already in the cache when it merges. Fork pull
requests get no secrets and build without publishing.

Each system's `checks` set builds as one job, through nix-fast-build. Builds start without waiting
for `nix flake check`, so the job to mark as required is `result` (shown as `ci / result` for the
caller above), which passes only when the check, discovery and every build passed.

`check-flake-args` defaults to `--no-build`; add `--all-systems` to also evaluate systems the
runner mapping leaves out.

`cache-url` and `cache-public-key` are for caches other than the Zebradil one, which `setup-nix`
already adds.

### Self-hosted runners and a kasha box

`self-hosted-runner-mapping` routes systems to your own runners, for every run except a fork pull
request, which keeps the hosted runner from `runner-mapping`. A self-hosted leg publishes only from
runs that are not pull requests, to `box-url` with `box-token` (or to `cache-s3-url` when no box is
set); its pull-request builds stay warm in the runner's store, and the box token never reaches a
pull request job. Every self-hosted leg, pull requests included, also substitutes from the box, so
the runner downloads over the LAN. Routing forks away is not a security boundary, since a fork can
edit the caller; require approval for outside contributors' workflow runs.

```yaml
    with:
      runner-mapping: |
        x86_64-linux:ubuntu-latest
        aarch64-darwin:macos-26
      self-hosted-runner-mapping: |
        x86_64-linux:homelab
      self-hosted-check-runner: homelab
      box-url: ${{ vars.KASHA_BOX_URL }}
    secrets:
      box-token: ${{ secrets.KASHA_BOX_TOKEN }}
      # ...plus the S3 secrets above, for the hosted legs
```

`self-hosted-check-runner` moves the check, discover and result jobs the same way. A runner that
sets `NIX_CI_STORE` builds in that store (see [Remote store](#remote-store)).

`update-pr.yaml` runs only on schedule or dispatch, so it needs no fork fallback: set `runs-on` to
the self-hosted label directly, and pass the same `box-url` and `box-token` to substitute from the
box and push its post-update builds to it rather than to `cache-s3-url`.

### A devShell-only flake

Same as above with `discovery-types: devShells`. The shell's closure is what gets built and cached,
which is usually the point — contributors get a warm `nix develop`.

### A NixOS or nix-darwin configuration repository

System toplevels need `build-strategy: uncached-leaves`. A toplevel derivation compiles nothing; it
symlinks an already-substitutable runtime closure, so realizing one on a runner downloads gigabytes
and exhausts the disk while proving nothing. That strategy builds the genuinely uncached leaves
underneath instead — which is what proves the configuration compiles — and publishes the toplevel's
`.drv` recipe so the target host can realize it from the cache.

<!-- x-release-please-start-version -->
```yaml
jobs:
  ci:
    uses: zebradil/nix-ci/.github/workflows/ci.yaml@v6.3.0
    with:
      discovery-types: |
        nixosConfigurations
        darwinConfigurations
      build-strategy: uncached-leaves
      runner-mapping: |
        x86_64-linux:ubuntu-latest
        aarch64-linux:ubuntu-24.04-arm
        aarch64-darwin:macos-26
    secrets:
      # ...as above
```
<!-- x-release-please-end -->

`uncached-leaves` runs one build job per toplevel. Each job fetches the flake inputs and evaluates
its host, even when every leaf is already cached, which is the usual case for a pull request that
touches one host. `build-strategy: batched-leaves` instead runs one job per system. That job
evaluates all of the system's attributes in one process, plans each one as `uncached-leaves` would,
and builds the union of their leaves in a single `nix build`, so a leaf two hosts share builds once.
It still publishes a kasha manifest per attribute, under the same names. Set `max-jobs` with it:
a single job's parallelism is the whole system's, and a runner image that sets `max-jobs = 1`
would build the batch one derivation at a time. Per-attribute results go to the job summary
instead of separate jobs. `attr-filter` and `realize-filter` still match single attributes.

`check-system: x86_64-linux` moves the check job into that system's batched build job, after the
batch. That saves a runner and its input fetch, and the batch has already instantiated the checks it
builds, so only the ones `attr-filter` leaves out are instantiated again. The build job then takes
as long as the flake check on top: the two evaluations run one after the other, because side by
side they would need about twice the memory.

### Updating flake inputs

<!-- x-release-please-start-version -->
```yaml
# .github/workflows/update-pr.yaml
name: Update flake.lock
on:
  schedule:
    - cron: '0 0 * * *'
  workflow_dispatch:

jobs:
  update:
    permissions:
      contents: write
      pull-requests: write
    uses: zebradil/nix-ci/.github/workflows/update-pr.yaml@v6.3.0
    with:
      auto-merge: true
      diff-targets: |
        checks.x86_64-linux.default
    secrets:
      app-id: ${{ secrets.CI_APP_ID }}
      app-private-key: ${{ secrets.CI_APP_PRIVATE_KEY }}
```
<!-- x-release-please-end -->

Configure a GitHub App and pass its credentials. A PR created with `GITHUB_TOKEN` does not fire
`pull_request` events, so your own CI never runs on it — which defeats auto-merge and leaves the
update unverified. The workflow still works without an App and tells you, in the PR body, that it
is degraded.

Instead of App credentials, pass `octo-sts-domain` to get the token from an [octo-sts] trust
policy (`octo-sts-identity`, default `flake-update`) and grant the job `id-token: write`. The
workflow takes its token permissions from the calling job, which must grant `contents: write` and
`pull-requests: write` either way.

`diff-targets` are built before and after the update so the PR body can carry a `nix store
diff-closures` diff of what actually changed. Targets whose system does not match the runner are
skipped and gate nothing. A matching target that fails to build after the update fails the job
before any PR is opened or updated; when a cache and its credentials are configured, the builds that
did succeed are still pushed. A failed push does not block the PR. Pick targets your CI already
builds on `main` — usually its checks — so the pre-update build is a cache hit and the post-update
build is the one the update PR's CI would otherwise repeat. diff-closures rather than nvd or dix: it
reads closures through the store API, so it works in a [remote store](#remote-store), where those
tools look for the roots on the local filesystem and find nothing.

## Actions

The workflows above are wrappers. Call the actions directly when you need more control — in
particular, when you need to do something with the pushed closure that the wrapper cannot forward.

| Action | Purpose |
| --- | --- |
| `setup-nix` | Install Nix (or reuse one the runner image ships), add substituters, restore the two build caches, and register the signing key so builds sign themselves. |
| `discover` | Enumerate flake outputs into a build matrix. |
| `build` | Build one target or a batch of them, push it, publish its kasha manifest, and write a job summary of what was downloaded and built. Exposes `paths-file`. |
| `eval-memory` | Put `eval-memory.sh` on `PATH`: `run <label> -- <command>` records a command's peak resident memory, `report` summarises the peaks against the job's memory limit. |
| `update-lock-pr` | Update `flake.lock`, diff, push the post-update builds with their kasha manifest, and open or update the PR. Exposes `paths-file`, `gen`, `branch`. |

Call `setup-nix` at job level before the others. None of these actions installs Nix itself, because
a composite action cannot invoke a sibling action in the same repository — a relative `uses:`
resolves against *your* workspace rather than this one ([actions/runner#1348]).

Chaining example, notifying a mirror after the build:

<!-- x-release-please-start-version -->
```yaml
      - uses: zebradil/nix-ci/.github/actions/setup-nix@v6.3.0
        with:
          signing-key: ${{ secrets.CACHE_SIGNING_KEY }}
      - id: build
        uses: zebradil/nix-ci/.github/actions/build@v6.3.0
        with:
          attr: checks.x86_64-linux.myhost
          strategy: uncached-leaves
          cache-s3-url: ${{ vars.CACHE_S3_URL }}
      - uses: some-org/some-mirror/.github/actions/notify@v1
        with:
          paths-file: ${{ steps.build.outputs.paths-file }}
```
<!-- x-release-please-end -->

## Kasha manifests

`build` and `update-lock-pr` follow every successful push with a [kasha] generation manifest naming
exactly the paths pushed. A pushed path no manifest names is invisible to kasha's mirror-down and
retention, and its GC deletes it once it passes the 24h grace window, so this is not optional.

The manifest is filed under the repository as the flake id, `<host>/<owner>/<repo>` lowercased
(`github.com/zebradil/znix`), and the built attribute as the retention group. Override them with `kasha-flake` and `kasha-attr`. Jobs that push disjoint
closures — one per system, say — need distinct groups, or the newest job's generation evicts the
others'. `build` takes `attr` per job, so the default already keeps them apart; with
`batched-leaves` it files one manifest per attribute of the batch.

Manifests are best-effort, like the push itself: a broken cache slows CI down, it never fails it.

The `ci.yaml` workflow takes `kasha-attr` as a `format()` string (`{0}` the attribute, `{1}` its
system), to keep a retention group name a cache already holds generations under. With
`release-manifest: true`, a push that bumps `.release-please-manifest.json` also files its
manifests under the release tag; a tag's group never gets a newer generation, so consumers pinned
to that release keep hitting the cache. `kasha-manifest-source: workspace` publishes with
`./.github/actions/emit-manifest` from the caller's checkout instead of the pinned release, which is
how kasha tests that action in its own CI. The `build` action takes `kasha-release-branch` for the
same second manifest.

## Job summary

`build` ends with a job summary: how many paths each substituter served and how many compressed
bytes they took, the largest downloads, and every derivation built on the runner. It is rendered
from the structured log that `setup-nix` turns on with nix.conf's `json-log-path`. The daemon
writes it, so it costs no extra requests and covers every substitution and build in the job,
nix-fast-build's included. A job that set Nix up some other way gets no summary.

`check` ends with the peak resident memory of `Instantiate checks` and `Check flake`, sampled
from `/proc` by the `eval-memory` action (Linux runners only). Each evaluates in one process that
keeps every output it forced, so the peak grows with the flake: a NixOS configuration repository
adds every host to it. Where the job's cgroup has a memory limit, the summary shows each peak's
share of it and warns at 80%. An OOM kill takes the runner down with no log, so raise the limit
when the warning shows up.

## Compression

`build` and `update-lock-pr` publish with `compression=zstd&compression-level=6`, appended to
`cache-s3-url` as query parameters, instead of Nix's xz default. Measured on three NARs spanning the
compressibility range — a nixpkgs source tree, rustc, and already-compressed `linux-firmware`:

| rustc, 1.0 GB store path | xz | zstd:6 |
| --- | --- | --- |
| restore into a fresh store | 6.68 s | 1.52 s |
| push | 205.7 s | 4.3 s |
| stored | 221 MB | 301 MB |

Nix decompresses one NAR on one core, and decompression speed is identical at every zstd level, so a
higher level buys nothing for the machines substituting from the cache. Level 6 is the knee: 12 is 1%
smaller for twice the push time, and 19 costs as much as xz while still landing larger than it.

Override with the `store-params` input, or by naming a `compression` in `cache-s3-url` itself — a URL
that already sets one is left untouched. `--option compression zstd` is not an alternative: it is a
store setting rather than a global one, and Nix ignores it silently.

The push URL is not a secret — it is a bucket name and an endpoint, and writing to it takes the AWS
credentials, which are. Keeping it in `vars` leaves it readable after the fact and available to fork
pull requests, so the examples above use `vars.CACHE_S3_URL`.

## Signing

`setup-nix` registers the signing key as nix.conf `secret-key-files`, so a daemon that honours it
signs paths as it builds them. `build` also signs every path as it pushes, through the destination's
`secret-key` setting: a remote store's daemon, or a local one the runner is not trusted by, ignores
`secret-key-files`, and substituted paths would otherwise keep only their upstream signature. Every
pushed path therefore carries your signature. `setup-nix` still exposes `signing-key-file` for pushes
made outside `build`.

`setup-nix` fails the job when the signing key's public half is not among the trusted public keys.
Paths signed with a key nobody trusts are pushed fine and then rejected by every substituter, so
without the check a pasted wrong key only shows up as a cache that never hits.

## Remote store

A self-hosted runner can send builds to a shared remote store by setting `NIX_CI_STORE` in its
environment, for example `ssh-ng://nixci@builder?ssh-key=/etc/nixci/key`. `build` and
`update-lock-pr` then evaluate on the runner and build, query and push in that store; callers change nothing, and hosted legs of the
same matrix, which lack the variable, behave as before. The store user may be untrusted: only
content-addressed recipes and sources are uploaded to it. The store must build for the runner's own
system, since `uncached-leaves` filters derivations by it. Pushes are signed as described under
[Signing](#signing).

`setup-nix` turns on the build sandbox (`sandbox = true`), also on macOS, where Nix leaves it off,
so darwin builds are as pure as Linux ones. A build that needs `__noChroot` passes
`extra-conf: sandbox = relaxed`.

A runner image that ships Nix keeps it: `setup-nix` writes its settings to a job-scoped file that it
lists first in `NIX_USER_CONF_FILES`, so the runner's own configuration still applies. To push to
a kasha box rather than S3, pass its `https://` URL as `cache-s3-url` and its write token as
`cache-token`; the token goes only to that host, as the netrc password.

## Zebradil cache

`setup-nix` adds `https://znix.zebradil.dev` as a substituter and trusts both keys that sign into it,
`znix.zebradil.dev` and `kasha-ci-1`. The URL and keys live only in this action, so a key rotation is
a nix-ci release that Renovate rolls out, not a variable to edit in every repository. The cache is
publicly readable, so this needs no secrets and works on fork pull requests. Pass
`zebradil-cache: false` to opt out.

## Versioning

Current release: `v6.3.0` <!-- x-release-please-version -->

Released with [release-please] from Conventional Commits. Pin a full version and let Renovate raise
the bumps; it resolves the tag to a commit SHA in your repository. There is no floating major tag,
on purpose: a moving ref silently changes what a pinned workflow runs, which is the one thing
pinning exists to prevent.

Each reusable workflow calls its sibling actions at its own exact version, bumped by the release, so
a workflow and the actions it runs never drift apart.

[kasha]: https://github.com/Zebradil/kasha
[octo-sts]: https://github.com/octo-sts/app
[release-please]: https://github.com/googleapis/release-please
[actions/runner#1348]: https://github.com/actions/runner/issues/1348
