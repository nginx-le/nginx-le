#!/bin/sh

# tests for .github/scripts/nginx-bump-release.sh, run them on the host with git installed:
#   sh tests/nginx_bump_release_test.sh
# each case builds a throwaway repository with a v1.9.0 tag and checks the decision for HEAD

SCRIPT=$(cd "$(dirname "$0")/.." && pwd)/.github/scripts/nginx-bump-release.sh
FAILED=0
CASE=0
WORK=$(mktemp -d)
trap 'rm -rf "${WORK}"' EXIT

# new_repo <FROM image> creates a repository at v1.9.0 with that base image and cds into it
new_repo() {
    CASE=$((CASE + 1))
    dir="${WORK}/case${CASE}"
    mkdir -p "${dir}/conf" "${dir}/script" && cd "${dir}" || exit 1
    git init -q -b master .
    git config user.email test@example.com
    git config user.name test
    git config commit.gpgsign false
    git config tag.gpgsign false
    printf 'FROM %s\n\nADD conf/nginx.conf /etc/nginx/nginx.conf\nADD script/le.sh /le.sh\n\nRUN apk add --no-cache certbot\n' "$1" >Dockerfile
    echo 'events {}' >conf/nginx.conf
    echo '#!/bin/sh' >script/le.sh
    echo readme >README.md
    git add -A && git commit -q -m initial && git tag v1.9.0
}

bump_from() {
    sed -i.bak "s|^FROM .*|FROM $1|" Dockerfile && rm -f Dockerfile.bak
    git commit -q -am "bump nginx to $1"
}

# check <name> <expected tag or empty>
check() {
    out=$(sh "${SCRIPT}" 2>/dev/null)
    code=$?
    got=$(echo "${out}" | sed -n 's/^tag=//p')
    if [ ${code} -eq 0 ] && [ "${got}" = "$2" ]; then
        echo "ok   $1"
    else
        echo "FAIL $1: expected tag \"$2\", got \"${got}\" (exit ${code})"
        FAILED=1
    fi
}

new_repo nginx:1.30.8-alpine
bump_from nginx:1.30.9-alpine
check "FROM bump alone releases the next patch" v1.9.1
out=$(sh "${SCRIPT}" 2>/dev/null)
if echo "${out}" | grep -qx 'from=nginx:1.30.9-alpine' && echo "${out}" | grep -qx 'previous=nginx:1.30.8-alpine' &&
    echo "${out}" | grep -qx 'last=v1.9.0'; then
    echo "ok   decision names the new and previous base image and the last tag"
else
    echo "FAIL decision output: ${out}"
    FAILED=1
fi

new_repo nginx:1.30-alpine
bump_from nginx:1.30.8-alpine
check "moving minor tag pinned to a full version releases" v1.9.1

new_repo nginx:1.30.8-alpine
bump_from nginx:1.30.9-alpine
echo more >>README.md && git commit -q -am docs
check "FROM bump with a docs change releases" v1.9.1

new_repo nginx:1.30.8-alpine
echo more >>README.md && git commit -q -am docs
check "no FROM change since the tag skips" ""

new_repo nginx:1.30.8-alpine
bump_from nginx:1.30.9-alpine
echo 'events { worker_connections 512; }' >conf/nginx.conf && git commit -q -am conf
check "FROM bump with a change to an added file skips" ""

new_repo nginx:1.30.8-alpine
bump_from nginx:1.30.9-alpine
echo 'set -e' >>script/le.sh && git commit -q -am script
check "FROM bump with a change to an added script skips" ""

new_repo nginx:1.30.8-alpine
bump_from nginx:1.30.9-alpine
sed -i.bak 's/certbot/certbot tzdata/' Dockerfile && rm -f Dockerfile.bak && git commit -q -am apk
check "FROM bump with another Dockerfile change skips" ""

new_repo nginx:1.30.8-alpine
bump_from nginx:1.30.9-alpine
git tag v1.9.1
check "HEAD already tagged skips" ""

new_repo nginx:1.30.8-alpine
git tag -d v1.9.0 >/dev/null
bump_from nginx:1.30.9-alpine
check "no version tag skips" ""

new_repo nginx:1.30.8-alpine
bump_from nginx:1.30.9-alpine
git tag v1.9.1-rc.1
bump_from nginx:1.30.10-alpine
check "latest tag with a suffix skips" ""

new_repo nginx:1.30.8-alpine
echo more >>README.md && git commit -q -am docs && git tag v1.9.0.1
bump_from nginx:1.30.9-alpine
check "four-part latest tag skips" ""

new_repo nginx:1.30.8-alpine
bump_from nginx:1.30.9-alpine
older=$(git rev-parse HEAD)
bump_from nginx:1.30.10-alpine
git tag v1.9.1
git checkout -q "${older}"
check "older bump after a later one released the next version skips" ""

GUARD=$(dirname "${SCRIPT}")/tag-is-newest.sh

# guard <name> <tag> <expected exit: 0 or 1>, run in the current repository
guard() {
    sh "${GUARD}" "$2" 2>/dev/null
    code=$?
    if [ "${code}" -eq "$3" ]; then
        echo "ok   $1"
    else
        echo "FAIL $1: expected exit $3, got ${code}"
        FAILED=1
    fi
}

new_repo nginx:1.30.8-alpine
git init -q --bare "${WORK}/origin.git"
git remote add origin "${WORK}/origin.git"
git push -q origin master v1.9.0
guard "tag newer than every tag on origin passes" v1.9.1 0
guard "tag already on origin fails" v1.9.0 1
git tag v1.10.0 && git push -q origin v1.10.0
guard "tag older than the newest on origin fails" v1.9.1 1
git tag v1.11.0-rc.1 && git push -q origin v1.11.0-rc.1
guard "tags that are not vX.Y.Z are ignored" v1.10.1 0
git remote set-url origin "${WORK}/missing.git"
guard "origin that cannot be read fails" v1.10.1 1

if [ ${FAILED} -eq 0 ]; then
    echo "all tests passed"
else
    echo "some tests failed"
fi
exit ${FAILED}
