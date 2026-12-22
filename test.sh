#!/bin/bash
# Copyright (C) 2026 Alexander Wolz <mail@alexanderwolz.de>
#
# Smoke test for the letsencrypt container: starts it together with Pebble
# (Let's Encrypt's ACME test server) and exercises certificate creation and
# renewal in standalone mode end to end.
#
# Requires a local docker daemon and a free host port 80 (standalone mode).
#
# Usage:
#   ./test.sh [--build] [--keep]
#
#   --build  rebuild the image before starting the containers
#   --keep   do not stop/remove the containers after the test run

set -u
set -o pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMPOSE_FILE="$REPO_ROOT/test/docker-compose.yml"
SERVICE="letsencrypt"
PROJECT="letsencrypt-smoketest"
CERT_DIR="/etc/letsencrypt/live"

BUILD=0
KEEP=0

while [ $# -gt 0 ]; do
    case "$1" in
        --build) BUILD=1 ;;
        --keep) KEEP=1 ;;
        *) echo "Unknown argument: $1" >&2; exit 2 ;;
    esac
    shift
done

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

PASS=0
FAIL=0

function pass() { PASS=$((PASS + 1)); printf "${GREEN}PASS${NC}  %s\n" "$1"; }
function fail() { FAIL=$((FAIL + 1)); printf "${RED}FAIL${NC}  %s\n" "$1"; }
function info() { printf "${YELLOW}--${NC}    %s\n" "$1"; }

function compose() {
    docker compose -f "$COMPOSE_FILE" -p "$PROJECT" "$@"
}

# run a command inside the letsencrypt container (in its working dir)
function run() {
    compose exec -T "$SERVICE" "$@"
}

function cleanup() {
    if [ "$KEEP" -eq 0 ]; then
        info "Stopping containers and removing test volumes.."
        docker rm -f certbot-standalone >/dev/null 2>&1
        compose down -v >/dev/null 2>&1
    else
        info "Leaving containers running (--keep)"
    fi
}
trap cleanup EXIT

# assert that a command succeeds / matches a pattern
function assert_ok() {
    local DESC="$1"; shift
    local OUT
    if OUT=$("$@" 2>&1); then
        pass "$DESC"
    else
        fail "$DESC"; echo "$OUT" | sed 's/^/        /'
    fi
}

function assert_fails() {
    local DESC="$1"; shift
    if "$@" >/dev/null 2>&1; then
        fail "$DESC (expected failure, but succeeded)"
    else
        pass "$DESC"
    fi
}

function assert_match() {
    local DESC="$1" PATTERN="$2" TEXT="$3"
    if echo "$TEXT" | grep -qE "$PATTERN"; then
        pass "$DESC"
    else
        fail "$DESC (pattern '$PATTERN' not found in: '$TEXT')"
    fi
}

function cert_info() { run openssl x509 -in "$CERT_DIR/$1/fullchain.pem" -noout "${@:2}"; }

# ---------------------------------------------------------------- setup

if ! command -v docker >/dev/null || ! docker info >/dev/null 2>&1; then
    echo "docker is not available" >&2
    exit 2
fi

EXPECTED_VERSION=$(grep -m1 '^ARG CERTBOT_VERSION=' "$REPO_ROOT/build/Dockerfile" | sed -E 's/ARG CERTBOT_VERSION="?v?([^"]*)"?/\1/')

info "Starting pebble and letsencrypt container.."
UP_ARGS=(-d)
[ "$BUILD" -eq 1 ] && UP_ARGS+=(--build)
if ! compose up "${UP_ARGS[@]}"; then
    echo "Could not start containers" >&2
    exit 1
fi

info "Waiting for pebble.."
READY=0
for _ in $(seq 1 30); do
    if run wget -q --no-check-certificate -O /dev/null https://pebble:14000/dir 2>/dev/null; then
        READY=1
        break
    fi
    sleep 1
done
if [ "$READY" -ne 1 ]; then
    echo "Pebble did not become ready" >&2
    compose logs pebble
    exit 1
fi

# ---------------------------------------------------------------- container

echo
echo "Container"
assert_match "certbot version is $EXPECTED_VERSION" "^certbot $EXPECTED_VERSION\$" "$(run certbot --version 2>&1)"
assert_ok "crond is running" run pgrep crond
assert_match "cron job is installed with CRON_PATTERN" "^0 3 \* \* \* bash /home/letsencrypt/renew.sh" "$(run crontab -l 2>&1)"
assert_fails "create.sh fails without EMAIL" compose exec -T -e EMAIL= "$SERVICE" bash ./create.sh test.example.com

# ---------------------------------------------------------------- standalone

echo
echo "Standalone: create"
run rm -f /tmp/hooks.log
INIT_OUT=$(run bash ./init.sh 2>&1)
INIT_RC=$?
if [ "$INIT_RC" -eq 0 ]; then
    pass "init.sh finished"
else
    fail "init.sh finished (exit code $INIT_RC)"
    echo "$INIT_OUT" | sed 's/^/        /'
fi

for NAME in test.example.com single.example.com; do
    assert_ok "certificate exists for $NAME" run test -s "$CERT_DIR/$NAME/fullchain.pem"
done
assert_match "multi domain cert contains www.test.example.com" "DNS:www.test.example.com" "$(cert_info test.example.com -ext subjectAltName 2>&1)"
assert_match "default key type is ecdsa" "id-ecPublicKey" "$(cert_info test.example.com -text 2>&1)"
assert_match "cert was issued by pebble" "Pebble" "$(cert_info test.example.com -issuer 2>&1)"
assert_match "pre hook ran for create" "^pre create$" "$(run cat /tmp/hooks.log 2>&1)"
assert_match "post hook ran for create" "^post create success$" "$(run cat /tmp/hooks.log 2>&1)"
assert_fails "standalone container is gone after run" docker inspect certbot-standalone

echo
echo "Standalone: key type"
assert_ok "create.sh with KEY_TYPE=rsa and RSA_KEY_SIZE=3072" run env KEY_TYPE=rsa RSA_KEY_SIZE=3072 bash ./create.sh www.test.example.com
RSA_INFO=$(cert_info www.test.example.com -text 2>&1)
assert_match "rsa cert has key type rsa" "rsaEncryption" "$RSA_INFO"
assert_match "rsa cert has 3072 bit key" "Public-Key: \\(3072 bit\\)" "$RSA_INFO"
assert_fails "create.sh rejects invalid KEY_TYPE" run env KEY_TYPE=dsa bash ./create.sh single.example.com

echo
echo "Standalone: failure handling"
run rm -f /tmp/hooks.log
# no network alias for this domain -> validation fails
assert_fails "create.sh exits non-zero if certbot fails" run bash ./create.sh unknown.example.com
assert_match "post hook ran despite failure" "^post create failed$" "$(run cat /tmp/hooks.log 2>&1)"
run bash -c 'printf "unknown.example.com\n" > /tmp/domains.conf'
assert_fails "init.sh exits non-zero if creation fails" run bash -c 'sed "s#/config/domains.conf#/tmp/domains.conf#" init.sh > /tmp/init-fail.sh && bash /tmp/init-fail.sh'

echo
echo "Standalone: renew"
run rm -f /tmp/hooks.log
assert_ok "renew.sh -d (dry run)" run bash ./renew.sh -d
assert_match "pre hook ran for renew" "^pre renew$" "$(run cat /tmp/hooks.log 2>&1)"
assert_match "post hook ran for renew" "^post renew success$" "$(run cat /tmp/hooks.log 2>&1)"

SERIAL_BEFORE=$(cert_info single.example.com -serial 2>&1)
assert_ok "renew.sh with forced renewal" run bash -c 'CERTBOT_ARGS="$CERTBOT_ARGS --force-renewal" bash ./renew.sh'
SERIAL_AFTER=$(cert_info single.example.com -serial 2>&1)
if [ -n "$SERIAL_BEFORE" ] && [ "$SERIAL_BEFORE" != "$SERIAL_AFTER" ]; then
    pass "certificate was actually renewed (serial changed)"
else
    fail "certificate was actually renewed (before: '$SERIAL_BEFORE', after: '$SERIAL_AFTER')"
fi

# ---------------------------------------------------------------- result

echo
if [ "$FAIL" -eq 0 ]; then
    printf "${GREEN}All %d checks passed${NC}\n" "$PASS"
    exit 0
else
    printf "${RED}%d of %d checks failed${NC}\n" "$FAIL" "$((PASS + FAIL))"
    exit 1
fi
