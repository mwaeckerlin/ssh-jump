#!/usr/bin/env bash
# Helper contract: every helper image and container of tests/ runs unprivileged.
# A Dockerfile under tests/ ends with a USER that is not root, and a service of
# a test compose file sets a `user:`, builds an image whose last USER is not
# root, or runs an image that is known to start as an unprivileged user. The
# image under test (mwaeckerlin/ssh-jump) is exempt here, its user is the subject
# of its own image contract. The compose file is rendered by `docker compose
# config`, so the check reads what compose would start. A fixture with a root
# helper must fail the same evaluation, and one with an unprivileged helper
# must pass it.
#
# Usage: tests/helper-user-contract.sh

set -uo pipefail
ROOT="$(dirname "$(dirname "$(realpath "$0")")")"
cd "${ROOT}"
# the variables that the compose file requires
source tests/stack.sh

COMPOSE_FILES=(tests/docker-compose.yml)
PRODUCT="mwaeckerlin/ssh-jump"

PASS=0
FAIL=0
declare -a FAILED_NAMES

_pass() { PASS=$((PASS + 1)); echo "  PASS  $1"; }
_fail() { FAIL=$((FAIL + 1)); FAILED_NAMES+=("$1"); echo "  FAIL  $1: $2"; }

# a user is unprivileged when it is set and is neither root nor uid 0
_unprivileged() {
    local user="$1"
    [[ -n "${user}" && "${user}" != root && "${user}" != 0 && "${user}" != root:* && "${user}" != 0:* ]]
}

# _dockerfile_user <file>: the user that the last USER line of a Dockerfile sets
_dockerfile_user() {
    grep -E '^[[:space:]]*USER[[:space:]]' "$1" | tail -n 1 | awk '{ print $2 }'
}

# _services <rendered compose file as json>: one line per service, "ok <name>
# <reason>" for a service that runs unprivileged, "FAIL <name> <reason>" for one
# that does not
_services() {
    python3 - "$1" "${PRODUCT}" << 'PY'
import json
import os
import re
import sys

config = json.load(open(sys.argv[1]))
product = sys.argv[2]
# images that start as an unprivileged user themselves, as measured with
# `docker image inspect --format '{{.Config.User}}'`
known = {
    "gitea/gitea:latest-rootless": "1000:1000",
    "ghcr.io/berriai/litellm:main-latest": "65532:65532",
}


def unprivileged(user):
    user = str(user or "").strip()
    return user not in ("", "root", "0") and not user.startswith(("root:", "0:"))


for name, service in sorted(config["services"].items()):
    image = service.get("image", "")
    build = service.get("build")
    if image.startswith(product):
        print("ok", name, "image under test")
    elif str(service.get("user") or "").strip():
        # a user that the service sets is the user compose starts it as
        if unprivileged(service["user"]):
            print("ok", name, "user", service["user"])
        else:
            print("FAIL", name, "the service sets user %s, so compose starts it as root" % service["user"])
    elif build:
        if "dockerfile_inline" in build:
            text = build["dockerfile_inline"]
        else:
            text = open(os.path.join(build["context"], build.get("dockerfile", "Dockerfile"))).read()
        users = re.findall(r"^\s*USER\s+(\S+)", text, re.M)
        user = users[-1] if users else ""
        if unprivileged(user):
            print("ok", name, "build USER", user)
        else:
            print("FAIL", name, "its Dockerfile ends with USER «%s» and the service sets no user" % user)
    elif unprivileged(known.get(image)):
        print("ok", name, "image", image, "user", known[image])
    else:
        print("FAIL", name, "the image %s starts as root and the service sets no user" % image)
PY
}

WORK=$(mktemp -d)
trap 'rm -rf "${WORK}"' EXIT

echo "==> Helper contract: test helpers run unprivileged"

# every Dockerfile under tests/ ends with a USER that is not root
while IFS= read -r dockerfile; do
    user=$(_dockerfile_user "${dockerfile}")
    if _unprivileged "${user}"; then
        _pass "dockerfile_${dockerfile//[^A-Za-z0-9]/_}_ends_with_user_${user}"
    else
        _fail "dockerfile_${dockerfile//[^A-Za-z0-9]/_}_ends_with_an_unprivileged_user" "its last USER is «${user}»; the helper runs as root"
    fi
done < <(find tests -name 'Dockerfile*' -not -path '*/node_modules/*' | sort)

# every service of a test compose file
for compose in "${COMPOSE_FILES[@]}"; do
    if ! docker compose -f "${compose}" config --format json > "${WORK}/compose.json" 2> "${WORK}/compose.err"; then
        _fail "${compose//[^A-Za-z0-9]/_}_renders" "$(cat "${WORK}/compose.err")"
        continue
    fi
    if ! _services "${WORK}/compose.json" > "${WORK}/services.txt"; then
        _fail "${compose//[^A-Za-z0-9]/_}_evaluated" "the services could not be read"
        continue
    fi
    while read -r verdict name reason; do
        if [[ "${verdict}" == ok ]]; then
            _pass "${compose//[^A-Za-z0-9]/_}_service_${name}_runs_unprivileged"
        else
            _fail "${compose//[^A-Za-z0-9]/_}_service_${name}_runs_unprivileged" "${reason}"
        fi
    done < "${WORK}/services.txt"
done

# the controls: a fixture with a root helper fails, one with an unprivileged helper passes
CONTROL="${WORK}/control"
mkdir -p "${CONTROL}"
printf 'FROM alpine\nRUN true\n' > "${CONTROL}/Dockerfile"
printf 'FROM alpine\nRUN adduser -D tester\nUSER tester\n' > "${CONTROL}/Dockerfile.user"
cat > "${CONTROL}/docker-compose.yml" << 'YML'
services:
  root-built:
    build: .
  root-image:
    image: alpine
  root-user:
    image: alpine
    user: root
  user-set:
    image: alpine
    user: "65534:65534"
  user-built:
    build:
      context: .
      dockerfile: Dockerfile.user
  root-over-built-user:
    build:
      context: .
      dockerfile: Dockerfile.user
    user: root
  root-over-known-image:
    image: gitea/gitea:latest-rootless
    user: root
  root-uid-zero:
    image: alpine
    user: "0:0"
YML
if docker compose -f "${CONTROL}/docker-compose.yml" config --format json > "${CONTROL}/compose.json" 2> "${CONTROL}/compose.err" \
        && _services "${CONTROL}/compose.json" > "${CONTROL}/services.txt"; then
    if grep -q '^FAIL root-built ' "${CONTROL}/services.txt" && grep -q '^FAIL root-image ' "${CONTROL}/services.txt" \
            && grep -q '^FAIL root-user ' "${CONTROL}/services.txt" && grep -q '^FAIL root-uid-zero ' "${CONTROL}/services.txt"; then
        _pass "control_root_helpers_in_a_compose_fixture_fail"
    else
        _fail "control_root_helpers_in_a_compose_fixture_fail" "$(cat "${CONTROL}/services.txt")"
    fi
    if grep -q '^FAIL root-over-built-user ' "${CONTROL}/services.txt" && grep -q '^FAIL root-over-known-image ' "${CONTROL}/services.txt"; then
        _pass "control_explicit_root_user_overrules_the_dockerfile_and_the_known_image"
    else
        _fail "control_explicit_root_user_overrules_the_dockerfile_and_the_known_image" "$(cat "${CONTROL}/services.txt")"
    fi
    if grep -q '^ok user-set ' "${CONTROL}/services.txt" && grep -q '^ok user-built ' "${CONTROL}/services.txt"; then
        _pass "control_unprivileged_helpers_in_a_compose_fixture_pass"
    else
        _fail "control_unprivileged_helpers_in_a_compose_fixture_pass" "$(cat "${CONTROL}/services.txt")"
    fi
else
    _fail "control_compose_fixture_renders" "$(cat "${CONTROL}/compose.err")"
fi
if ! _unprivileged "$(_dockerfile_user "${CONTROL}/Dockerfile")" && _unprivileged "$(_dockerfile_user "${CONTROL}/Dockerfile.user")"; then
    _pass "control_dockerfile_without_user_fails_and_with_user_passes"
else
    _fail "control_dockerfile_without_user_fails_and_with_user_passes" "the Dockerfile fixtures are not told apart"
fi

echo ""
echo "==> Helper contract results: ${PASS} passed, ${FAIL} failed"
if [[ ${FAIL} -gt 0 ]]; then
    echo "==> Failed contracts: ${FAILED_NAMES[*]}"
    exit 1
fi
