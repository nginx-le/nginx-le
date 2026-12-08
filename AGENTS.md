# AGENTS.md

Guidance for AI agents working in this repo.

## What this is

`nginx-le` is a Docker image: nginx plus Let's Encrypt (certbot) auto-provisioning
and renewal in one container. Published as `umputun/nginx-le` on Docker Hub and
`ghcr.io/umputun/nginx-le`. No application code - it is a Dockerfile plus two
POSIX shell scripts.

## Layout

- `Dockerfile` - based on `nginx:<ver>-alpine`, adds certbot, tzdata, openssl
- `conf/nginx.conf` - baked-in main nginx config
- `script/entrypoint.sh` - container entrypoint (`CMD`); sets TZ, assembles
  configs, starts the cert-renewal loop, then `exec nginx`
- `script/le.sh` - certbot wrapper; renews when the cert is within 30 days of
  expiry, misses an expected domain, doesn't match the installed key, or has no
  chain file
- `tests/le_test.sh` - regression tests for `le.sh`, certbot and `cp` stubbed
- `tests/entrypoint_test.sh` - tests for the renewal loop in `entrypoint.sh`,
  `le.sh`, nginx and `sleep` stubbed
- `tests/nginx_conf_test.sh` - tests for the request limits and TLS key exchange
  groups in `conf/nginx.conf`, against a real nginx
- `etc/`, `example/` - sample service configs and compose setups for users
- `docker-compose.yml` - reference compose file
- `.github/workflows/build.yml` - CI
- `.github/workflows/release-nginx-bump.yml` - releases an nginx base image
  bump on its own; `.github/scripts/nginx-bump-release.sh` decides,
  `.github/scripts/tag-is-newest.sh` guards the publish
- `tests/nginx_bump_release_test.sh` - tests for both scripts, run on the host

## Build and release

CI (`build.yml`) builds the multi-arch image on every push and pull request.
Branch pushes and pull requests run the `build` job, which builds without
logging in or pushing. A tag push runs the `publish` job in its place: it logs
in to ghcr.io and Docker Hub and pushes `:<tag>` and `:latest` to both. The
only other run that publishes is `release-nginx-bump.yml` calling `build.yml`
with a tag (below). Only `publish` gets `packages: write`. Both jobs wait for
the `test` job, so a tag with failing tests publishes nothing.

`release-nginx-bump.yml` releases an nginx base image bump without anyone
cutting a tag. On a push to master that changes `Dockerfile`,
`.github/scripts/nginx-bump-release.sh` checks that the `FROM` line changed
since the latest `vX.Y.Z` tag and nothing else the image is built from did (no
other `Dockerfile` line, no file it adds). If so, the workflow publishes the
next patch version (`v1.9.0` to `v1.9.1`) by calling `build.yml` with that tag,
then creates the tag and a GitHub release listing the commits since the last
one. Both the publish and the release step run `.github/scripts/tag-is-newest.sh`
first, which fails unless the new tag is newer than every version tag on
origin, so a re-run of an older bump never publishes over a later release. A
tag pushed by hand while the images build still races the automatic run: the
registries keep whichever push lands last, and the release step then stops
without a release. Do not push a tag by hand while this workflow runs. Any other change waits for a release cut by hand. A run started by
Dependabot merging its own PR gets no Actions secrets, so its Docker Hub login
fails before anything is pushed; start the workflow by hand on master then. On a pull request it
only reports the decision.

Publishing logs in to ghcr.io with the workflow's `GITHUB_TOKEN`: the package
belongs to the `umputun` user, not the `nginx-le` org, and grants this
repository Write under its "Manage Actions access" settings. Docker Hub needs
the `DOCKER_HUB_TOKEN` repo secret, an access token of the `umputun` account
with write scope.

All builds target `linux/amd64`, `linux/arm64`, `linux/arm/v7` via buildx.

Make targets for publishing by hand, from a workstation logged in to both
registries:

- `make release_master` - builds and pushes the current branch tag
- `make release_latest` - builds and pushes `:<git-tag>` and `:latest`; HEAD
  must carry the tag, otherwise it stops before building

### After tagging a release

Pushing a version tag starts the CI run that publishes it. Once it passes,
verify: `docker buildx imagetools inspect umputun/nginx-le:<tag>` shows the
three platforms, and `docker run --rm --entrypoint sh umputun/nginx-le:<tag>
-c 'nginx -v'` reports the expected version.

## Tests

`tests/le_test.sh` covers `le.sh`: certificate installation, the rollback of a
failed install, and the cases where renewal is skipped. It runs inside the image,
against the scripts in the working tree:

```
docker build -t nginx-le .
docker run --rm --entrypoint sh -v "${PWD}":/repo:ro nginx-le /repo/tests/le_test.sh
```

Nothing reaches the network, certbot and `cp` are stubbed. CI runs the same two
commands in the `test` job.

`tests/entrypoint_test.sh` covers the renewal loop: how long it waits after each
`le.sh` exit code (an hour after a certbot failure, ten days otherwise) and the
reload once a certificate is in place. Run it the same way, with
`/repo/tests/entrypoint_test.sh` as the script; CI runs it in the `test` job too.

`tests/nginx_conf_test.sh` starts nginx with `conf/nginx.conf` from the working
tree and checks that a 5 KB body, cookie and query string pass, a body over 1 MB
gets 413, and the limits can be set for all servers from a `conf.d` file. Over a
self-signed port 443 server it checks that X25519 (TLS 1.3, and TLS 1.2 with ECDHE
ciphers), X25519MLKEM768 and P-384 are negotiated, and that `ssl_ecdh_curve` can be
set for all servers from a `conf.d` file. Run it
the same way, with `/repo/tests/nginx_conf_test.sh` as the script; CI runs it in
the `test` job.

`tests/nginx_bump_release_test.sh` builds throwaway git repositories and checks
when `nginx-bump-release.sh` releases: a `FROM` bump alone, or with docs changes,
gets the next patch tag; no `FROM` change, a change to another `Dockerfile` line
or to a file the image adds, a tagged HEAD, a latest tag that is not `vX.Y.Z`,
an existing next tag, or no version tag gets none. It also checks that
`tag-is-newest.sh` accepts only a tag above every version tag on a local origin,
and fails when origin cannot be read. It
needs git and runs on the host, `sh tests/nginx_bump_release_test.sh`; CI runs it
in the `test` job.

## Conventions

- Shell scripts run under alpine's `/bin/sh` (busybox ash), not bash - they use
  a few ash extensions (`[[ ]]`, `${var:0:1}`), so test against busybox ash
- The `FROM` line in `Dockerfile` pins a full nginx version
  (`nginx:<major>.<minor>.<patch>-alpine`), so Dependabot's weekly check
  proposes new stable patch releases as PRs; merged on its own, a bump is
  released by `release-nginx-bump.yml`, otherwise it ships with the next
  release cut by hand (see Build and release)
- Update `README.md` when env vars, volumes, or behavior change
