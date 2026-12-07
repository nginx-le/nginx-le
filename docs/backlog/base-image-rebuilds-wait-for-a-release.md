---
worth: maybe
where: .github/workflows/build.yml
added: 2026-11-18
---
# published images miss upstream rebuilds of the pinned nginx tag

`Dockerfile` pins a full nginx version, and `release-nginx-bump.yml` releases a Dependabot bump of it.
Nothing rebuilds the published image when upstream rebuilds that same tag, with alpine package fixes
or an arm/v7 build that lagged the other platforms by hours.

A scheduled workflow that rebuilds the latest tag would push a fresh `:<tag>` and `:latest`. It has
to build the tagged commit: `build.yml` builds the commit its caller runs on, which for a schedule is
master HEAD, so calling it with the tag as `release-nginx-bump.yml` does would ship unreleased master
changes under the old tag; it needs a `ref` input or a build step of its own, and `build.yml`'s check
that the tag does not exist yet has to allow it. It needs the `PKG_TOKEN` and `DOCKER_HUB_TOKEN` repo
secrets, which the repo does not have yet: the v1.9.0 tag run failed at the ghcr.io login, and the
images went out through `make release_latest`.
