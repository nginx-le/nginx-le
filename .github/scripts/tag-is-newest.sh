#!/bin/sh
# exits 0 only when the version tag given as $1 is newer than every vX.Y.Z tag on origin,
# so an automatic release never publishes over an existing or later release. A failed
# lookup fails too.
set -eu

tag=$1
tags=$(git ls-remote --tags --refs origin 'v*') || {
    echo "cannot list the tags on origin" >&2
    exit 1
}
newest=$(printf '%s\n' "$tags" | sed -n 's|.*refs/tags/\(v[0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)$|\1|p' | sort -V | tail -n 1)
[ -n "$newest" ] || exit 0
if [ "$newest" = "$tag" ]; then
    echo "$tag is already released" >&2
    exit 1
fi
if [ "$(printf '%s\n%s\n' "$newest" "$tag" | sort -V | tail -n 1)" != "$tag" ]; then
    echo "$newest on origin is newer than $tag" >&2
    exit 1
fi
