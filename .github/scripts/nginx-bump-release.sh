#!/bin/sh
# decides whether HEAD is an nginx base image bump that should be released on its own.
# prints tag=, from=, previous= and last= lines when it is, nothing otherwise; the reason
# for a skip goes to stderr. Run from the repository root with the tags fetched.
#
# HEAD is released when the latest version tag reachable from it is vX.Y.Z, the FROM line
# changed since that tag, and nothing else that goes into the image did: no other
# Dockerfile line and no file the Dockerfile adds or copies. A tagged HEAD is its own
# latest tag, so it never changed since and is skipped.
# Anything else waits for a release cut by hand, with its own notes.
set -eu

skip() {
    echo "no release: $*" >&2
    exit 0
}

from_line() {
    git show "$1:Dockerfile" | grep -m1 '^FROM '
}

last=$(git describe --tags --abbrev=0 --match 'v[0-9]*.[0-9]*.[0-9]*' HEAD 2>/dev/null) ||
    skip "no version tag reachable from HEAD"
echo "$last" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$' || skip "latest tag $last is not vX.Y.Z"
patch=${last##*.}
next="${last%.*}.$((patch + 1))"
# a re-run of an older bump run, after a later bump already released the same version
if git rev-parse -q --verify "refs/tags/$next" >/dev/null; then
    skip "$next already exists"
fi

old_from=$(from_line "$last")
new_from=$(from_line HEAD)
[ "$old_from" != "$new_from" ] || skip "FROM line unchanged since $last"

old_rest=$(git show "$last:Dockerfile" | grep -v '^FROM ')
new_rest=$(git show HEAD:Dockerfile | grep -v '^FROM ')
[ "$old_rest" = "$new_rest" ] || skip "Dockerfile changed beyond the FROM line since $last"

# files the image is built from, as named by ADD and COPY at HEAD (the Dockerfile lines
# other than FROM are identical to the tag's, so the list is the same there)
inputs=$(git show HEAD:Dockerfile | awk '($1 == "ADD" || $1 == "COPY") && NF >= 3 { for (i = 2; i < NF; i++) if ($i !~ /^--/) print $i }')
for f in $inputs; do
    if [ -n "$(git diff --name-only "$last" HEAD -- "$f")" ]; then
        skip "$f changed since $last"
    fi
done

echo "tag=$next"
echo "from=${new_from#FROM }"
echo "previous=${old_from#FROM }"
echo "last=$last"
