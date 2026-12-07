---
worth: maybe
where: .github/workflows/build.yml
added: 2026-11-18
---
# published images get nginx base patches only when a release is cut

`Dockerfile` pins a full nginx version and Dependabot proposes new patch releases as PRs, but merging
one publishes nothing until a release is cut, and nothing rebuilds the published image when upstream
rebuilds that tag.
v1.8.0 kept shipping nginx 1.30.5 after 1.30.6 and 1.30.7 fixed a batch of CVEs (nginx2root), until
issue #109 asked for a bump and v1.9.0 was cut.

A scheduled workflow that rebuilds the latest tag and pushes `:<tag>` and `:latest` would close the
second gap: upstream rebuilds of the pinned tag, with alpine package fixes or an arm/v7 build that
lagged the other platforms by hours. From the first release with the pinned version on, it cannot ship a
newer nginx patch; that still needs a release after the Dependabot PR is merged. v1.9.0, the latest
release, still builds on the moving `1.30-alpine`, so a rebuild of it does pick up a newer patch. The
workflow needs the same `PKG_TOKEN` and `DOCKER_HUB_TOKEN` repo secrets the tag publish in `build.yml`
needs, and the repo has neither: the v1.9.0 tag run failed at the ghcr.io login, and the images went out
through `make release_latest`.
