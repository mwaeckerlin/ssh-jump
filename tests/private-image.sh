# Sourced by the contract scripts of tests/ that read the image of this
# repository: private_image builds the image once more from the compose file of
# the repository, under a tag of this checkout (tests/check-image.yml), and the
# script reads that tag in every inspect, create and run. Another checkout that
# builds the product name meanwhile cannot replace the image under check, and
# the lock of this checkout, held from the build to the end of the cleanup,
# keeps another script of this checkout from building, reading or removing the
# same tag meanwhile. The build for publication stays `npm run build`; a build
# of the same sources comes from the cache and is the same image. Names in the
# output keep the product name.
#
# The cleanup is registered before anything is built or started: the tag is
# recorded before the build starts, so an interrupted or failed build is
# cleaned up as well; INT and TERM end the script after the command that runs,
# and the EXIT trap of the script removes the containers of this run, found by
# the label of the run, and the private image. A tag that existed before the
# build with the same image id stays.

PRIVATE_ROOT="$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")"
PRIVATE_OWNER="$(printf '%s' "${PRIVATE_ROOT}" | sha256sum | cut -c1-8)"
PRIVATE_PRODUCT="mwaeckerlin/ssh-jump"
PRIVATE_COMPOSE="docker-compose.yml"
export CHECK_OWNER="${PRIVATE_OWNER}"
# the private tags that this script tried to build, and the id each of them had before
PRIVATE_BUILT=()
PRIVATE_PRIOR=()
PRIVATE_LOCKED=""
# the label of this run, and the labels of every container that it creates
PRIVATE_RUN_LABEL="ssh-jump.e2e-run=${PRIVATE_OWNER}-$$-${RANDOM}${RANDOM}"
CONTAINER_LABELS=(--label "claude.machine-run=${PACTA_LOCK_HOLDER_MACHINE:-}" --label "ssh-jump.e2e-owner=${PRIVATE_OWNER}" --label "${PRIVATE_RUN_LABEL}")

# a signal ends the script, with the usual status, after the command that runs;
# the EXIT trap of the script does the cleanup
trap 'exit 130' INT
trap 'exit 143' TERM

# A container of a contract script is addressed by the 64-digit id that the
# command which created it printed, never by a name: a container that already
# existed under some name is none of ours. A failed create or run removes
# nothing, and a failed removal is recorded in CONTAINER_ERRORS, which
# container_errors reports as failures before the result of the script.
CONTAINER_ID=""
CONTAINER_ERRORS="$(mktemp)"

# container_error <text>: records a failure of a container command
container_error() {
    echo "$1" >> "${CONTAINER_ERRORS}"
}

# container_id <output>: sets CONTAINER_ID to the id on the last line of the
# output of a command that created a container; any other output is no id
container_id() {
    local last="${1##*$'\n'}"
    if [[ "${last}" =~ ^[0-9a-f]{64}$ ]]; then
        CONTAINER_ID="${last}"
    else
        CONTAINER_ID=""
        return 1
    fi
}

# container_remove <id> <what>: removes a container this script created, by its
# id; a failure is recorded and is the result
container_remove() {
    local output
    if ! output=$(docker rm -fv "$1" 2>&1); then
        container_error "$2: the container $1 could not be removed: ${output}"
        return 1
    fi
}

# container_errors: reports the recorded failures of container commands through
# _fail of the script, and clears them
container_errors() {
    local line
    while IFS= read -r line; do
        [[ -z "${line}" ]] || _fail "container_commands" "${line}"
    done < "${CONTAINER_ERRORS}"
    : > "${CONTAINER_ERRORS}"
}

# private_lock: takes the lock of the check images of this checkout, waits for
# another script of this checkout up to PRIVATE_LOCK_WAIT seconds, and holds it
# until the script ends
private_lock() {
    [[ -z "${PRIVATE_LOCKED}" ]] || return 0
    local lock="${E2E_LOCK_DIR:-${PRIVATE_ROOT}/build}/check-image.lock"
    PRIVATE_LOCK="${lock}"
    mkdir -p "$(dirname "${lock}")"
    exec 7> "${lock}"
    if ! flock -w "${PRIVATE_LOCK_WAIT:-1800}" 7; then
        echo "FAIL  another check of the image of this checkout holds the lock ${lock}" >&2
        return 1
    fi
    PRIVATE_LOCKED=1
}

# private_reference <tag>: records a tag that this script is about to build, before
# the build starts, with the id that the tag has now (empty for none); the cleanup
# removes it again, newest first, unless the build left the id as it was
private_reference() {
    local prior
    if ! prior=$(docker image ls --quiet --filter "reference=$1"); then
        echo "FAIL  the image $1 could not be looked up before its build" >&2
        return 1
    fi
    PRIVATE_BUILT+=("$1")
    PRIVATE_PRIOR+=("${prior%%$'\n'*}")
}

# private_image <image>: sets TESTED to the tag of this checkout when <image>
# is the product name of this repository, built now; another image stays as given
private_image() {
    TESTED="$1"
    [[ "$1" == "${PRIVATE_PRODUCT}" ]] || return 0
    private_lock || return 1
    TESTED="${PRIVATE_PRODUCT}:check-${PRIVATE_OWNER}"
    private_reference "${TESTED}" || return 1
    docker compose -f "${PRIVATE_ROOT}/${PRIVATE_COMPOSE}" -f "${PRIVATE_ROOT}/tests/check-image.yml" build --quiet || return 1
}

# private_name <text>: the text with the tag of this checkout removed again
private_name() {
    echo "${1//:check-${PRIVATE_OWNER}/}"
}

# container_sweep: removes the containers of this run that are still there, found
# by the label of the run and removed by their checked 64-digit ids; a listing
# that fails, an output that is no id and a removal that fails are failures
container_sweep() {
    local listing id status=0
    if ! listing=$(docker ps -a --quiet --no-trunc --filter "label=${PRIVATE_RUN_LABEL}"); then
        echo "FAIL  the containers of this run could not be looked up, so they stay" >&2
        return 1
    fi
    while IFS= read -r id; do
        [[ -z "${id}" ]] && continue
        if [[ ! "${id}" =~ ^[0-9a-f]{64}$ ]]; then
            echo "FAIL  the listing of the containers of this run printed no id: ${id}" >&2
            status=1
            continue
        fi
        if ! docker rm -fv "${id}" > /dev/null; then
            echo "FAIL  the container ${id} of this run could not be removed" >&2
            status=1
        fi
    done <<< "${listing}"
    return ${status}
}

# private_image_remove: removes the private images that private_image tried to
# build, each after a checked lookup (only a successful empty listing means that
# it is absent); a tag that existed before with the same id stays; a failed
# lookup or removal is the result
private_image_remove() {
    local index tag now status=0
    for ((index = ${#PRIVATE_BUILT[@]} - 1; index >= 0; index--)); do
        tag="${PRIVATE_BUILT[${index}]}"
        if ! now=$(docker image ls --quiet --filter "reference=${tag}"); then
            echo "FAIL  the image ${tag} could not be looked up, so it stays" >&2
            status=1
            continue
        fi
        now="${now%%$'\n'*}"
        [[ -n "${now}" ]] || continue
        if [[ -n "${PRIVATE_PRIOR[${index}]}" && "${now}" == "${PRIVATE_PRIOR[${index}]}" ]]; then
            continue
        fi
        if ! docker image rm "${tag}" > /dev/null; then
            echo "FAIL  the image ${tag} could not be removed" >&2
            status=1
        fi
    done
    return ${status}
}

# private_finish <status>: removes the containers of this run and the images,
# and ends the script; a failed removal turns a green script red, and a red
# script keeps its status
private_finish() {
    local status="$1"
    # the EXIT trap is dropped so that the cleanup does not run twice; INT and TERM
    # are ignored until it is over, so that a second signal cannot end it half way
    # and release the locks while a removal still runs
    trap - EXIT
    trap '' INT TERM
    rm -f "${CONTAINER_ERRORS}"
    if ! container_sweep; then
        [[ ${status} -ne 0 ]] || status=1
    fi
    if ! private_image_remove; then
        echo "FAIL  the cleanup of the image ${PRIVATE_PRODUCT}:check-${PRIVATE_OWNER} failed" >&2
        [[ ${status} -ne 0 ]] || status=1
    fi
    exit "${status}"
}

# private_exit: the EXIT trap of a script that uses private_image
private_exit() {
    private_finish "$?"
}
