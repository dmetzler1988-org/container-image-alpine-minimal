#!/bin/sh
# Smoke tests for alpine-minimal. Expects the image reference in $IMAGE.
set -eu

: "${IMAGE:?IMAGE must be set to the image under test}"

readonly EXPECTED_UID=10001
readonly EXPECTED_GID=10001
readonly CA_BUNDLE=/etc/ssl/certs/ca-certificates.crt
readonly ZONEINFO_SAMPLE=/usr/share/zoneinfo/Europe/Zurich
readonly FINALIZE=/usr/local/sbin/finalize
readonly BASE_NAME_LABEL=org.opencontainers.image.base.name
readonly BASE_DIGEST_LABEL=org.opencontainers.image.base.digest
# What the Dockerfile puts into the base labels when no build arg is given.
readonly UNSET_LABEL=unknown

fail() {
  echo "FAIL (smoke): $*" >&2
  exit 1
}

pass() {
  echo "ok (smoke): $*"
}

run() {
  docker run --rm "$IMAGE" "$@"
}

uid=$(run id -u)
[ "$uid" = "$EXPECTED_UID" ] || fail "runs as uid $uid, expected $EXPECTED_UID"
gid=$(run id -g)
[ "$gid" = "$EXPECTED_GID" ] || fail "runs as gid $gid, expected $EXPECTED_GID"
pass "runs as $EXPECTED_UID:$EXPECTED_GID"

run test -s "$CA_BUNDLE" || fail "CA bundle $CA_BUNDLE missing"
pass "CA bundle present"

run test -f "$ZONEINFO_SAMPLE" || fail "time zone data missing ($ZONEINFO_SAMPLE)"
pass "time zone data present"

docker run --rm --user 0 "$IMAGE" apk info -e ca-certificates tzdata > /dev/null || fail "apk cannot read its package database"
pass "apk works as root"

run test -x "$FINALIZE" || fail "$FINALIZE missing or not executable"
pass "finalize installed"

# CI passes the base image as build args. A local build keeps "unknown" and skips this check; in CI
# (GitHub Actions sets CI=true) "unknown" means the build args never arrived.
base_name=$(docker inspect --format "{{ index .Config.Labels \"$BASE_NAME_LABEL\" }}" "$IMAGE")
base_digest=$(docker inspect --format "{{ index .Config.Labels \"$BASE_DIGEST_LABEL\" }}" "$IMAGE")
alpine_release=$(run cat /etc/alpine-release)
if [ "$base_name" = "$UNSET_LABEL" ] && [ "$base_digest" = "$UNSET_LABEL" ] && [ "${CI:-}" != true ]; then
  pass "base image labels not set (local build), check skipped"
else
  printf '%s\n' "$base_digest" | grep -Eq '^sha256:[0-9a-f]{64}$' \
    || fail "label $BASE_DIGEST_LABEL=$base_digest is not a sha256 digest"
  # The base tag is the full Alpine version (alpine-minimal) or its minor version (images built on it).
  base_tag=${base_name##*:}
  case "$alpine_release" in
    "$base_tag" | "$base_tag".*) ;;
    *) fail "label $BASE_NAME_LABEL=$base_name but /etc/alpine-release is $alpine_release" ;;
  esac
  pass "base image labels set and matching Alpine $alpine_release"
fi
