# Changelog

## [6.5.1](https://github.com/Zebradil/nix-ci/compare/v6.5.0...v6.5.1) (2026-12-26)


### Fixes

* publish every kasha manifest through one script ([#81](https://github.com/Zebradil/nix-ci/issues/81)) ([c79596e](https://github.com/Zebradil/nix-ci/commit/c79596e995e0e66972fd7fcd581765508e36544a))

## [6.5.0](https://github.com/Zebradil/nix-ci/compare/v6.4.0...v6.5.0) (2026-12-22)


### Features

* check-system runs the flake check inside a batched build job ([#79](https://github.com/Zebradil/nix-ci/issues/79)) ([919b153](https://github.com/Zebradil/nix-ci/commit/919b15329bdea4e66a1fcf956b6bc2d6621cf59f))

## [6.4.0](https://github.com/Zebradil/nix-ci/compare/v6.3.0...v6.4.0) (2026-12-21)


### Features

* batched-leaves build strategy, one build job per system ([#77](https://github.com/Zebradil/nix-ci/issues/77)) ([d898055](https://github.com/Zebradil/nix-ci/commit/d8980552a7b100f7fd16cb68740b4fa788bdce50))

## [6.3.0](https://github.com/Zebradil/nix-ci/compare/v6.2.0...v6.3.0) (2026-12-14)


### Features

* default kasha flake id to host/owner/repo ([#73](https://github.com/Zebradil/nix-ci/issues/73)) ([d8b8cb9](https://github.com/Zebradil/nix-ci/commit/d8b8cb9b653905cb71be47ae0f1e346f9523f959))

## [6.2.0](https://github.com/Zebradil/nix-ci/compare/v6.1.1...v6.2.0) (2026-12-10)


### Features

* **setup-nix:** let a job keep its own fetcher cache ([#68](https://github.com/Zebradil/nix-ci/issues/68)) ([8761dc0](https://github.com/Zebradil/nix-ci/commit/8761dc03f58cf86630a2082482cd15f8bd146a38))


### Fixes

* **update-lock-pr:** count targets correctly in the package diff table ([#71](https://github.com/Zebradil/nix-ci/issues/71)) ([b6653bb](https://github.com/Zebradil/nix-ci/commit/b6653bbe079aba6c231787f07eec59f88b92de44))

## [6.1.1](https://github.com/Zebradil/nix-ci/compare/v6.1.0...v6.1.1) (2026-12-09)


### Performance

* **update-lock-pr:** build diff targets in one nix build ([#66](https://github.com/Zebradil/nix-ci/issues/66)) ([1cce0e2](https://github.com/Zebradil/nix-ci/commit/1cce0e29a92c61d5000673e9a2cb267b0fe5cf3e))

## [6.1.0](https://github.com/Zebradil/nix-ci/compare/v6.0.0...v6.1.0) (2026-12-06)


### Features

* **build:** realize matching toplevels for hosts that pull them ([#62](https://github.com/Zebradil/nix-ci/issues/62)) ([b6fa145](https://github.com/Zebradil/nix-ci/commit/b6fa14509a1502377e21886c118b4a445b25f889))
* **ci:** report evaluation memory of the check job ([#64](https://github.com/Zebradil/nix-ci/issues/64)) ([a3434cf](https://github.com/Zebradil/nix-ci/commit/a3434cff23e65aaab330f1a10b7563467bc9691a))

## [6.0.0](https://github.com/Zebradil/nix-ci/compare/v5.0.0...v6.0.0) (2026-12-04)


### ⚠ BREAKING CHANGES

* **setup-nix:** darwin builds that rely on the missing sandbox (`__noChroot`, system tools outside the store, network access) now fail. Pass `extra-conf: sandbox = relaxed` to allow `__noChroot` derivations.

### Features

* **setup-nix:** build in the Nix sandbox on macOS too ([f9adccd](https://github.com/Zebradil/nix-ci/commit/f9adccda461c7084f81dcbcba6a4ecc5f0993f13))

## [5.0.0](https://github.com/Zebradil/nix-ci/compare/v4.4.2...v5.0.0) (2026-12-04)


### ⚠ BREAKING CHANGES

* **update-lock-pr:** open no PR when the updated flake fails to build ([#57](https://github.com/Zebradil/nix-ci/issues/57))

### Features

* **update-lock-pr:** open no PR when the updated flake fails to build ([#57](https://github.com/Zebradil/nix-ci/issues/57)) ([bf74d55](https://github.com/Zebradil/nix-ci/commit/bf74d55e8d6bcc17d538e579bd233f8e290bc24d))


### Fixes

* **update-lock-pr:** note a target whose closure diff is empty ([#58](https://github.com/Zebradil/nix-ci/issues/58)) ([308cf59](https://github.com/Zebradil/nix-ci/commit/308cf59565b97da89683a1a0779604f60036dea6))

## [4.4.2](https://github.com/Zebradil/nix-ci/compare/v4.4.1...v4.4.2) (2026-11-30)


### Fixes

* **build:** keep attr-set results in the remote store ([#52](https://github.com/Zebradil/nix-ci/issues/52)) ([1cf8e4b](https://github.com/Zebradil/nix-ci/commit/1cf8e4bfcdbca6abc1d9ddabb1ebc0d1eb88f996))

## [4.4.1](https://github.com/Zebradil/nix-ci/compare/v4.4.0...v4.4.1) (2026-11-29)


### Fixes

* substitute from the kasha box on self-hosted runners ([56f3db6](https://github.com/Zebradil/nix-ci/commit/56f3db60c5d00afd8451ecf2068d3d6b18ef5a5d))

## [4.4.0](https://github.com/Zebradil/nix-ci/compare/v4.3.0...v4.4.0) (2026-11-29)


### Features

* **update-lock-pr:** render package diff as one table across targets ([95f1f08](https://github.com/Zebradil/nix-ci/commit/95f1f0818ac0a3035af3b1abdd6e7e538ef8ef27))

## [4.3.0](https://github.com/Zebradil/nix-ci/compare/v4.2.0...v4.3.0) (2026-11-29)


### Features

* **update-lock-pr:** use nix store diff-closures on every runner ([40c020b](https://github.com/Zebradil/nix-ci/commit/40c020be2f8ec60b648a7995b4622e8edaf7adf7))

## [4.2.0](https://github.com/Zebradil/nix-ci/compare/v4.1.0...v4.2.0) (2026-11-29)


### Features

* **update-pr:** push post-update builds to a kasha box ([4a4f36f](https://github.com/Zebradil/nix-ci/commit/4a4f36f5b3bf6d8c5a228aeb42d623a902230e2f))


### Fixes

* **update-lock-pr:** diff closures in a remote build store ([7089bf1](https://github.com/Zebradil/nix-ci/commit/7089bf15e488915f0b264e30102300b050bd5718))

## [4.1.0](https://github.com/Zebradil/nix-ci/compare/v4.0.1...v4.1.0) (2026-11-29)


### Features

* run the flake update and check jobs on self-hosted runners ([#45](https://github.com/Zebradil/nix-ci/issues/45)) ([3b64800](https://github.com/Zebradil/nix-ci/commit/3b6480059310d56b3cf198416002548fed8abf1f))

## [4.0.1](https://github.com/Zebradil/nix-ci/compare/v4.0.0...v4.0.1) (2026-11-29)


### Fixes

* **build:** push a single derivation under attr-set, and fail on eval errors ([#43](https://github.com/Zebradil/nix-ci/issues/43)) ([e8cc7e1](https://github.com/Zebradil/nix-ci/commit/e8cc7e16f228d3d237f6aff242168496ba06008e))

## [4.0.0](https://github.com/Zebradil/nix-ci/compare/v3.2.1...v4.0.0) (2026-11-29)


### ⚠ BREAKING CHANGES

* make the reusable workflows cover every consumer ([#41](https://github.com/Zebradil/nix-ci/issues/41))

### Features

* make the reusable workflows cover every consumer ([#41](https://github.com/Zebradil/nix-ci/issues/41)) ([b99165f](https://github.com/Zebradil/nix-ci/commit/b99165f01ce97b9ee6c1dc33f18cc4fa943ba84d))

## [3.2.1](https://github.com/Zebradil/nix-ci/compare/v3.2.0...v3.2.1) (2026-11-26)


### Fixes

* **build:** derive the uncached-leaves push from the build, not the store ([#39](https://github.com/Zebradil/nix-ci/issues/39)) ([cb780a9](https://github.com/Zebradil/nix-ci/commit/cb780a93ff8ef3da00513a5f8e9e9e68f0ba97c0))

## [3.2.0](https://github.com/Zebradil/nix-ci/compare/v3.1.0...v3.2.0) (2026-11-25)


### Features

* build in a runner-declared remote store and push to a kasha box ([#37](https://github.com/Zebradil/nix-ci/issues/37)) ([d8b1275](https://github.com/Zebradil/nix-ci/commit/d8b12752b691579cec6ac22b48c31dde032bf91b))

## [3.1.0](https://github.com/Zebradil/nix-ci/compare/v3.0.0...v3.1.0) (2026-11-16)


### Features

* **build:** summarize Nix downloads and builds in the job summary ([#31](https://github.com/Zebradil/nix-ci/issues/31)) ([bdba665](https://github.com/Zebradil/nix-ci/commit/bdba665e3fc837920f8c97194ac598dc8afda299))

## [3.0.0](https://github.com/Zebradil/nix-ci/compare/v2.0.2...v3.0.0) (2026-11-15)


### ⚠ BREAKING CHANGES

* install upstream Nix instead of Determinate Nix ([#28](https://github.com/Zebradil/nix-ci/issues/28))

### Features

* install upstream Nix instead of Determinate Nix ([#28](https://github.com/Zebradil/nix-ci/issues/28)) ([10f9cb5](https://github.com/Zebradil/nix-ci/commit/10f9cb5609ea9f27f02149a8383260fcb0d29fb5))

## [2.0.2](https://github.com/Zebradil/nix-ci/compare/v2.0.1...v2.0.2) (2026-10-18)


### Fixes

* keep Determinate Nix from logging in to FlakeHub on every nix step ([#23](https://github.com/Zebradil/nix-ci/issues/23)) ([7414ca9](https://github.com/Zebradil/nix-ci/commit/7414ca9d852da2410860eb6bb8fedcacc9e5c432))

## [2.0.1](https://github.com/Zebradil/nix-ci/compare/v2.0.0...v2.0.1) (2026-10-02)


### Fixes

* file pull request manifests under kasha's shared pr branch ([#19](https://github.com/Zebradil/nix-ci/issues/19)) ([35809ac](https://github.com/Zebradil/nix-ci/commit/35809ac2483476a2c8f4e3afc03aa7583f9f8c69))

## [2.0.0](https://github.com/Zebradil/nix-ci/compare/v1.3.0...v2.0.0) (2026-10-02)


### ⚠ BREAKING CHANGES

* publish a kasha manifest after every push ([#17](https://github.com/Zebradil/nix-ci/issues/17))

### Features

* publish a kasha manifest after every push ([#17](https://github.com/Zebradil/nix-ci/issues/17)) ([a436e75](https://github.com/Zebradil/nix-ci/commit/a436e75222368ad2e11c43660ce3b2d239880513))

## [1.3.0](https://github.com/Zebradil/nix-ci/compare/v1.2.0...v1.3.0) (2026-10-01)


### Features

* **setup-nix:** disable determinate-nix job summary ([17f4755](https://github.com/Zebradil/nix-ci/commit/17f475597eac92de381bf96d87befee3d012d7c6))

## [1.2.0](https://github.com/Zebradil/nix-ci/compare/v1.1.0...v1.2.0) (2026-10-01)


### Features

* **setup-nix:** trust the Zebradil cache centrally ([#14](https://github.com/Zebradil/nix-ci/issues/14)) ([3c9f67e](https://github.com/Zebradil/nix-ci/commit/3c9f67e59991fb8147ea9d97c30c39c9cd0e4d65))

## [1.1.0](https://github.com/Zebradil/nix-ci/compare/v1.0.2...v1.1.0) (2026-09-06)


### Features

* publish to the cache with zstd instead of xz ([#11](https://github.com/Zebradil/nix-ci/issues/11)) ([73bcb59](https://github.com/Zebradil/nix-ci/commit/73bcb598508fb9a3ef15a3759367c52347bd4e5f))
* surface diff build failures in the PR body ([c89471b](https://github.com/Zebradil/nix-ci/commit/c89471b47f4dc5e257ac1465ff585ae83b53ad92))


### Refactoring

* drop the flake source store cache ([#12](https://github.com/Zebradil/nix-ci/issues/12)) ([b00986d](https://github.com/Zebradil/nix-ci/commit/b00986d1695c7a7297bc8228d5d8af3b79851660))

## [1.0.2](https://github.com/Zebradil/nix-ci/compare/v1.0.1...v1.0.2) (2026-09-01)


### Fixes

* push exactly the closure the build reports ([d0a1237](https://github.com/Zebradil/nix-ci/commit/d0a12374fa5f60f953c542fd0a2f4849eff6e997))


### Documentation

* describe paths-file as the pushed set ([cae03ac](https://github.com/Zebradil/nix-ci/commit/cae03ac90efaa4d00a72e7de7d7f31d49cdde66e))


### Refactoring

* keep cache credentials out of the step that no longer uploads ([0afa3ab](https://github.com/Zebradil/nix-ci/commit/0afa3ab54229436fa6aebc631edb089424deaccc))

## [1.0.1](https://github.com/Zebradil/nix-ci/compare/v1.0.0...v1.0.1) (2026-09-01)


### Fixes

* drop bash 4 constructs so the actions run on macOS runners ([1152b08](https://github.com/Zebradil/nix-ci/commit/1152b08b6a5ad0a94ad1a7a70fef9e863f79005e))
* use a redirect instead of xargs -a for the cache push ([e8ada2a](https://github.com/Zebradil/nix-ci/commit/e8ada2a0c8966c4528a648b9e57c9651be211e6d))


### Documentation

* keep the quickstart examples on the current release ([aa30d54](https://github.com/Zebradil/nix-ci/commit/aa30d54e2a9ffcc851c33e763b04446dbc2fd102))

## [1.0.0](https://github.com/Zebradil/nix-ci/compare/v0.1.0...v1.0.0) (2026-08-31)


### ⚠ BREAKING CHANGES

* pin exact versions instead of a floating major tag

### Features

* pin exact versions instead of a floating major tag ([da9935e](https://github.com/Zebradil/nix-ci/commit/da9935e44648bb3792ee4590ddf12c56a7a1b06b))


### Fixes

* **release:** point the major tag at the commit, not the tag object ([d8fb376](https://github.com/Zebradil/nix-ci/commit/d8fb3763ed8dd917273d6c6e4674a5477fbc7bfa))
