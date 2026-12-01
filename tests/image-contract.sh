#!/usr/bin/env bash
# Image contract: the shipped image must be headless.
#
# A production image must contain nothing that lets an attacker who
# reaches code execution pivot: no shell, no perl, no busybox. A jump host
# carries no ssh client either, nor scp or an sftp server: it forwards
# connections and runs nothing of its own. A headless image has no `ls`, so
# the absence of a program is read from the file list of the image, taken
# from outside with `docker export`. A list that lacks the init of the image
# is a failed probe and fails the contract; it never counts as absence.
#
# Usage: tests/image-contract.sh IMAGE...

set -uo pipefail
source "$(dirname "$0")/private-image.sh"
trap private_exit EXIT

PASS=0
FAIL=0
declare -a FAILED_NAMES

_pass() { PASS=$((PASS + 1)); echo "  PASS  ${1//:check-${PRIVATE_OWNER}/}"; }
_fail() { FAIL=$((FAIL + 1)); FAILED_NAMES+=("${1//:check-${PRIVATE_OWNER}/}"); echo "  FAIL  ${1//:check-${PRIVATE_OWNER}/}: $2"; }

CONTROL=/usr/bin/init

# the file list of the image, one path per line without the leading slash
_listing() {
    local image="$1" output container list status
    if ! output=$(docker create --pull=never --network none "${CONTAINER_LABELS[@]}" "${image}" 2>&1) || ! container_id "${output}"; then
        container_error "file list of ${image}: docker create did not create a container: ${output}"
        return 1
    fi
    container="${CONTAINER_ID}"
    list=$(docker export "${container}" | tar -t)
    status=$?
    container_remove "${container}" "file list of ${image}" || return 1
    [[ ${status} -eq 0 ]] || return 1
    echo "${list}"
}

# prints present, absent or probe-failed for a path in a file list
_presence() {
    local list="$1" path="$2"
    if ! grep -qxF "${CONTROL#/}" <<< "${list}"; then
        echo probe-failed
    elif grep -qxF "${path#/}" <<< "${list}"; then
        echo present
    else
        echo absent
    fi
}

_image_exists() {
    local image="$1"
    if docker image inspect "${image}" > /dev/null 2>&1; then
        return 0
    fi
    _fail "${image}_image_exists" "image not built — run 'npm run build' first"
    return 1
}

_no_program() {
    local image="$1" list="$2" path="$3" name="$4"
    shift 4
    local presence status
    presence=$(_presence "${list}" "${path}")
    case "${presence}" in
    present) _fail "${image}_no_${name}" "${path} exists — image is not headless" ; return ;;
    probe-failed) _fail "${image}_no_${name}" "the file list of the image lacks ${CONTROL}, so ${path} was not checked" ; return ;;
    esac
    docker run --rm --pull=never --network none "${CONTAINER_LABELS[@]}" --entrypoint "${path}" "${image}" "$@" > /dev/null 2>&1
    status=$?
    # docker reports 127 when the program cannot be found; 126 can mean a file
    # that exists but is not executable, and 125 a failure of docker itself, so
    # only 127 shows absence beside the file list of the image
    case "${status}" in
    0) _fail "${image}_no_${name}" "${path} runs — image is not headless" ;;
    127) _pass "${image}_no_${name}" ;;
    *) _fail "${image}_no_${name}" "docker run ended with status ${status}, so the absence of ${path} was not shown" ;;
    esac
}

echo "==> Image contract: headless images"

# the detection itself: a file in the list, a list without the init, and a list that lacks only the program
SAMPLE=$'usr/bin/init\nusr/sbin/sshd\nusr/bin/scp'
if [[ "$(_presence "${SAMPLE}" /usr/bin/scp)" == present && "$(_presence "${SAMPLE}" /usr/bin/ssh)" == absent \
    && "$(_presence "" /usr/bin/ssh)" == probe-failed && "$(_presence $'usr/bin/ssh' /usr/bin/ssh)" == probe-failed ]]; then
    _pass "selftest_presence_distinguishes_absent_from_failed_probe"
else
    _fail "selftest_presence_distinguishes_absent_from_failed_probe" "present, absent and failed probe are not told apart"
fi

# the product name is read under the tag of this checkout
IMAGES=()
for image in "$@"; do
    private_image "${image}" || { echo "FAIL  the image ${image} cannot be built"; exit 1; }
    IMAGES+=("${TESTED}")
done
for image in "${IMAGES[@]}"; do
    _image_exists "${image}" || continue
    if ! list=$(_listing "${image}"); then
        _fail "${image}_file_list" "the file list of the image cannot be read with docker create, export and tar"
        continue
    fi
    _no_program "${image}" "${list}" /bin/sh                   sh          -c :
    _no_program "${image}" "${list}" /bin/bash                 bash        -c :
    _no_program "${image}" "${list}" /bin/busybox              busybox     ls /
    _no_program "${image}" "${list}" /usr/bin/perl             perl        -e 1
    _no_program "${image}" "${list}" /usr/bin/ssh              ssh         -V
    _no_program "${image}" "${list}" /usr/bin/scp              scp         -h
    _no_program "${image}" "${list}" /usr/lib/ssh/sftp-server  sftp_server -h
done
container_errors

echo ""
echo "==> Image contract results: ${PASS} passed, ${FAIL} failed"
if [[ ${FAIL} -gt 0 ]]; then
    echo "==> Failed contracts: ${FAILED_NAMES[*]}"
    exit 1
fi
