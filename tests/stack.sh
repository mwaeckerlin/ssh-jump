# Sourced by the runners of tests/: every compose stack of a runner belongs to
# the checkout. Its project name carries the hash of the path of the checkout,
# the image under test and the image of the client carry it as their tag (the
# build of tests/docker-compose.yml gives the image under test that tag alone),
# each container carries it as the label
# ssh-jump.e2e-owner and the run of the machine queue as claude.machine-run,
# one command of a stack runs at a time under its flock, and a stack is removed
# only after its containers were listed and every one of them carries this
# checkout; a listing that fails keeps the stack.

SSH_JUMP_ROOT="$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")"
E2E_OWNER="$(printf '%s' "${SSH_JUMP_ROOT}" | sha256sum | cut -c1-8)"
export E2E_OWNER
# the images of tests/docker-compose.yml, one set per checkout
export E2E_IMAGE="mwaeckerlin/ssh-jump:e2e-${E2E_OWNER}"
export E2E_CLIENT_IMAGE="ssh-jump-test-client:${E2E_OWNER}"
STACK_IMAGES=("${E2E_IMAGE}" "${E2E_CLIENT_IMAGE}")

# stack_use <name> <compose file>: the project of the stack <name> of this
# checkout, under its lock, held until the runner ends
stack_use() {
    STACK_FILE="$2"
    export COMPOSE_PROJECT_NAME="$1-${E2E_OWNER}"
    local lock="${E2E_LOCK_DIR:-${SSH_JUMP_ROOT}/build}/e2e-$1.lock"
    STACK_LOCK="${lock}"
    mkdir -p "$(dirname "${lock}")"
    exec 9> "${lock}"
    if ! flock -n 9; then
        echo "FAIL  another command of the stack $1 of this checkout runs"
        exit 1
    fi
}

# _owned_containers: the containers of the stack were listed, and each one carries
# the owner label of this checkout
_owned_containers() {
    local listing line
    if ! listing=$(docker ps -a --filter "label=com.docker.compose.project=${COMPOSE_PROJECT_NAME}" --format '{{.ID}} {{.Label "ssh-jump.e2e-owner"}}'); then
        echo "the containers of the stack ${COMPOSE_PROJECT_NAME} could not be listed, so the stack stays" >&2
        return 1
    fi
    while IFS= read -r line; do
        [[ -z "${line}" ]] && continue
        if [[ "${line}" != *" "* || "${line#* }" != "${E2E_OWNER}" ]]; then
            echo "the stack ${COMPOSE_PROJECT_NAME} holds a container of another owner, or of none, and stays" >&2
            return 1
        fi
    done <<< "${listing}"
}

# _owned_resources <volume|network> <filter>: the volumes or networks that a
# listing names carry the owner label of this checkout, each of them; a listing
# that fails keeps everything. A listing by the name filter matches parts of
# names, so only the names that start with the project name and an underscore count.
_owned_resources() {
    local kind="$1" filter="$2" listing line name
    if ! listing=$(docker "${kind}" ls --filter "${filter}" --format '{{.Name}} {{.Label "ssh-jump.e2e-owner"}}'); then
        echo "the ${kind}s of the stack ${COMPOSE_PROJECT_NAME} could not be listed (${filter}), so the stack stays" >&2
        return 1
    fi
    while IFS= read -r line; do
        [[ -z "${line}" ]] && continue
        name="${line%% *}"
        if [[ "${filter}" == name=* && "${name}" != "${COMPOSE_PROJECT_NAME}_"* ]]; then
            continue
        fi
        if [[ "${line}" != *" "* || "${line#* }" != "${E2E_OWNER}" ]]; then
            echo "the ${kind} ${name} of the stack ${COMPOSE_PROJECT_NAME} is of another owner, or of none, and stays" >&2
            return 1
        fi
    done <<< "${listing}"
}

# stack_owned: nothing of the stack is of another owner: the containers, and the
# volumes and networks that Compose down would remove, found by the project label
# and by the name prefix of the project
stack_owned() {
    _owned_containers || return 1
    local kind
    for kind in volume network; do
        _owned_resources "${kind}" "label=com.docker.compose.project=${COMPOSE_PROJECT_NAME}" || return 1
        _owned_resources "${kind}" "name=${COMPOSE_PROJECT_NAME}_" || return 1
    done
}

# stack_images_down: removes the images of STACK_IMAGES that exist; an image is
# absent only when the listing succeeded and printed nothing, so a failed
# listing and a failed removal both fail
stack_images_down() {
    local image listing
    for image in "${STACK_IMAGES[@]}"; do
        if ! listing=$(docker image ls --quiet --filter "reference=${image}"); then
            echo "the image ${image} could not be looked up, so it stays" >&2
            return 1
        fi
        if [[ -n "${listing}" ]]; then
            docker image rm "${image}" > /dev/null || return 1
        fi
    done
    return 0
}

# stack_down: removes the stack of STACK_FILE with its volumes and then the
# images of this checkout, when the stack is this checkout's; a failed stack
# removal keeps the images, and a failed removal of the stack or of an image is
# the result
stack_down() {
    stack_owned || return 1
    docker compose -f "${STACK_FILE}" down --volumes --remove-orphans || return 1
    stack_images_down
}

# stack_exit: the EXIT trap of a runner; it removes the stack, a failed cleanup
# turns a green run red, and a red run keeps its status
stack_exit() {
    local status=$?
    # the cleanup is not ended half way by a second signal
    trap - EXIT
    trap '' INT TERM
    # a runner that sources tests/private-image.sh labels its transient containers
    # with the label of its run; those that are left are removed by checked id
    if declare -F container_sweep > /dev/null; then
        if ! container_sweep; then
            echo "FAIL  the containers of this run could not be removed" >&2
            [[ ${status} -ne 0 ]] || status=1
        fi
        rm -f "${CONTAINER_ERRORS:-}"
    fi
    if ! stack_down; then
        echo "FAIL  the cleanup of the stack ${COMPOSE_PROJECT_NAME} failed" >&2
        [[ ${status} -ne 0 ]] || status=1
    fi
    exit "${status}"
}
