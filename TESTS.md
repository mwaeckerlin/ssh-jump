# Tests

Register of all tests, sorted by the [FEATURES.md](FEATURES.md) number each test covers. `npm test` runs everything; the guard `tests/docs-contract.sh` fails when a feature has no test entry here.

## E2E (`tests/run.sh` against `tests/docker-compose.yml`)

The stack runs a real Gitea on the network `inner` and the client on the network `outer`; the jump hosts sit on both.

- **F1** git_ls_remote_through_jump, git_clone_and_push_through_jump, gitea_unreachable_without_jump — `git ls-remote`, `git clone` and `git push` reach Gitea through the jump host with the user's own key; without the jump host the client does not reach Gitea.
- **F2** command_refused, terminal_refused, remote_forwarding_refused — a command, a terminal and a remote forwarding are refused.
- **F3** password_refused, unknown_key_refused, user_root_refused, user_git_refused, user_tester_refused, user_jump_refused — the server offers only `publickey`, refuses a key outside `authorized_keys` and every user other than `somebody`; these run against `jump-refusals`, whose snippet switches `PerSourcePenalties` off, so that each refusal is measured on its own.
- **F3** repeated_failures_block_source — after five failed logins the client is refused also with the right key: ssh fails, sshd logs no further «Accepted publickey» and logs the penalty (regression: the check read the client's message, which the GitHub runners do not print).
- **F4** restricted_allows_gitea_ssh, restricted_refuses_other_destination, default_allows_any_destination — with `SSH_PERMIT_OPEN=gitea:2222` git works and `gitea:3000` is refused as «administratively prohibited»; with the default, an HTTP request to `gitea:3000` through the jump host gets Gitea's answer.
- **F5** snippet_allows_gitea_ssh, snippet_refuses_other_destination — a snippet with `Match all` and `PermitOpen gitea:2222` limits the destinations the same way.
- **F6** host_key_kept_across_restart, host_key_from_secret — the generated host key stays the same across a restart; with the secret the server shows exactly that key; the test hands the secret over without a final line break (regression: sshd refused such a key with «error in libcrypto»).
- **F8** image_healthcheck_healthy, healthcheck_fails_without_server — the container turns healthy from the image's `HEALTHCHECK`; the check fails where no sshd answers.
- **F10** run_user_somebody_uid_100 — `/etc/passwd` of the image gives `somebody` uid 100 and the init as its shell, and carries no user `jump` (regression: 1.0.1 logged in as a user `jump` of its own, uid 102).
- **F3** no_bind_mounts — the secrets and the snippet reach the containers without a host bind mount.

## Config validation (`tests/config-validation.sh`)

- **F7** reject_permit_open_injection, reject_permit_open_no_port, reject_permit_open_bad_port, reject_permit_open_port_range, reject_permit_open_bad_host, reject_permit_open_space — every malformed value stops the container with `invalid SSH_PERMIT_OPEN`.
- **F7, F12** reject_address_family_injection, reject_address_family_unknown — a value with a line break and an unknown family stop the container with `invalid SSH_ADDRESS_FAMILY`.
- **F7, F13** reject_client_alive_interval_injection, reject_client_alive_interval_not_number, reject_client_alive_interval_negative — a value with a line break, a time with a unit and a negative number stop the container with `invalid SSH_CLIENT_ALIVE_INTERVAL`.
- **F7** accept_defaults, accept_permit_open_list, accept_permit_open_none — the default, a list of host, IPv4, IPv6 and wildcard destinations, and `none` pass.
- **F12** accept_address_family_any, config_address_family_default, config_address_family_override — `any` passes; the `sshd_config` the started container writes carries `AddressFamily inet` without the variable and `AddressFamily inet6` with `SSH_ADDRESS_FAMILY=inet6`.
- **F13** accept_client_alive_interval_off, config_client_alive_interval_default, config_client_alive_interval_override — `0` passes; the `sshd_config` the started container writes carries `ClientAliveInterval 60` without the variable and `ClientAliveInterval 300` with `SSH_CLIENT_ALIVE_INTERVAL=300`.
- **F2** shell_command_refused — started as `init -c id`, the way sshd starts a session, the start program refuses and runs nothing.

## Compose contract (`tests/compose-contract.sh`)

- **F14** docker-compose_ports_bind_address, selftest_fixed_address_detected — every port published in `docker-compose.yml` starts with `${BIND_ADDRESS:+${BIND_ADDRESS:-}:}`, and an entry without it or with a fixed default address is detected.
- **F14** docker-compose_rendered_every_address, docker-compose_renders_without_warning, docker-compose_rendered_bind_address — `docker compose config` renders without a warning, and it renders every port of `docker-compose.yml` without a host address when `BIND_ADDRESS` is unset or empty, which Docker publishes on every IPv4 and IPv6 address, and with exactly the address that `BIND_ADDRESS` names when it is set.

## Docs contract (`tests/docs-contract.sh`)

- **F4, F12, F13** readme_documents_SSH_PERMIT_OPEN, readme_documents_SSH_ADDRESS_FAMILY, readme_documents_SSH_CLIENT_ALIVE_INTERVAL, dockerfile_env_SSH_PERMIT_OPEN, dockerfile_env_SSH_ADDRESS_FAMILY, dockerfile_env_SSH_CLIENT_ALIVE_INTERVAL — every variable the start program reads stands in the README table and in the `ENV` of the Dockerfile with the default the start program falls back to.

## Image contract

- **F9** `tests/image-contract.sh` › no sh, no bash, no busybox, no perl, no ssh, no scp, no sftp_server — the image is headless: each program is missing from the file list that `docker export` reads from outside, and its start fails.
- **F9** `tests/image-contract.sh` › selftest_presence_distinguishes_absent_from_failed_probe — a file list that holds the program, one that lacks it and one that lacks `/usr/bin/init` are told apart as present, absent and failed probe (regression: any non-zero exit of the attempted program counted as absence).

## Workflow contract

- **F11** `tests/pipeline-contract.sh` › test_reads_built_image — no npm script named `test` or `test:*`, no pre or post script and no script they call with `npm run` builds an image, so the test step of the pipeline tests the image of its build step (regression: `npm run build` inside `test:image` built the image a second time and resolved its parent images again).
- **F11** `tests/workflow-contract.sh` of `mwaeckerlin/scratch` — the reusable workflow selects exactly the images a repository publishes; this repository calls it from `.github/workflows/docker.yml`.

## Runner contracts

These contracts check the test tools with synthetic Docker results; they do not replace the real image and E2E checks. Run them with `npm run test:ownership`.

### Stack cleanup

- `tests/stack-ownership.sh` checks the actual runner and cleanup helpers with a fake Docker command. Failed container, volume or network listings, foreign owners, missing owner labels and mixed ownership leave the stack untouched. The volume/network cases include stacks with no containers and a successful cleanup control for owned resources. A held lock prevents a second invocation from changing the stack.
- `tests/stack-ownership.sh` checks that failed initial cleanup stops startup, successful cleanup preserves a successful result, failed final cleanup makes a successful run fail, and an existing failure keeps its exit status. Image lookup failure is distinct from a successful empty listing; cleanup removes only the test image tags it owns.
- `a_signal_during_the_health_run_of_the_e2e_runner_sweeps_its_containers_and_removes_the_stack` checks TERM during the health check through the real E2E runner. `a_second_signal_during_the_cleanup_of_a_stack_runner_does_not_end_it_and_keeps_the_lock_and_the_status` checks that removal completes despite a second TERM, the stack lock stays held during cleanup and becomes free afterwards, and exit `143` is preserved.
- `an_int_during_the_health_run_of_the_e2e_runner_sweeps_its_containers_and_removes_the_stack` requires the health probe's start marker, exit `130`, a sweep by the invocation's label and stack cleanup after INT. `a_second_int_during_the_cleanup_of_a_stack_runner_does_not_end_it_and_keeps_the_lock_and_the_status` sources the real helpers in an isolated shell and checks completed removal, a held stack lock before and after the second INT, its release afterwards and exit `130`.

### Private image checks

- `tests/private-image.sh` builds the product under a private tag derived from the checkout path and holds a lock from build through contract execution and cleanup. Contract commands inspect, create and run that tag. The ownership suite checks the selected image identity, cleanup failures and lock contention; the E2E stack uses its own private images.
- `a_failed_build_that_created_the_tag_removes_it` and `a_failed_lookup_before_the_build_builds_nothing` check registration of the attempted tag before the build. `a_tag_that_existed_before_with_the_same_id_stays` and `a_tag_that_the_build_changed_is_removed` distinguish an unchanged pre-existing image from a tag changed by the build.
- `every_transient_container_carries_the_owner_the_machine_and_the_run_label` checks container commands in the image contract and E2E health run. `a_signal_during_the_contract_removes_the_containers_of_the_run_by_label_and_id_and_the_image` checks that cleanup selects the invocation's containers by their unique run label and removes them by full container ID, then removes the private image.
- `a_failed_lookup_at_the_cleanup_fails_a_green_script_and_removes_nothing` and `a_failed_lookup_at_the_cleanup_keeps_the_status_of_a_red_script` check lookup failures and result preservation. `a_sweep_that_cannot_list_the_containers_fails_a_green_script` and `a_sweep_whose_removal_fails_fails_a_green_script` cover failed container listing and removal.
- `a_signal_during_the_build_removes_the_private_image_and_keeps_the_status` checks TERM during a running build. `a_second_signal_during_the_cleanup_does_not_end_it_and_keeps_the_lock_and_the_status` uses nested timeouts to send TERM during a contract and another TERM during removal. It requires completed removal, the image lock held before and after the second signal, the lock free afterwards and exit `143`.
- `an_int_during_the_build_removes_the_private_image_and_exits_with_130` and `an_int_during_the_contract_removes_the_containers_of_the_run_and_the_image_and_exits_with_130` require exit `130` and private-image cleanup after INT during a build or a selected `--entrypoint` probe. The contract case also requires a sweep by the invocation's label and removal by full container ID.
- `a_second_int_during_the_cleanup_does_not_end_it_and_keeps_the_lock_and_the_status` sends INT during a contract and another INT during removal. It requires completed removal, the image lock held before and after the second INT, the lock free afterwards and exit `130`.
- `a_foreign_tag_of_the_same_family_is_neither_looked_up_nor_removed_while_the_own_tag_is_removed` retains the synthetic `:check-0000beef` tag, records no lookup or removal of that reference and requires removal of the invocation's own private tag.

The private-image and stack handlers exit `130` for INT and `143` for TERM after the running foreground command returns. Cleanup ignores both signals until it finishes. The signal cases exercise TERM and INT with synthetic Docker commands. Image lookup or removal during the controlled build delay leaves an `early` marker and fails the case. The contract cases require the delayed probe's start marker; a container sweep before its `FAKE_RUN_DONE` marker also fails. Each `_wrapped` invocation uses a separate lock directory.

### Helper users

- `tests/helper-user-contract.sh`, run by `npm run test:helpers`, checks the final Dockerfile user and configured Compose user values of helper services. Fixtures prove that a missing user or an explicit root override fails and an explicit unprivileged user passes; the product images remain outside the helper-only rule.

### Configuration and image probes

- The ownership contract checks configuration acceptance through the real validation script: the probe must exit `1`, contain `health check: nothing listens on port 2222` and contain no `invalid ` diagnostic. Statuses `0`, `124`, `125`, `126`, `127`, `137` and `139`, and exit `1` without the diagnostic, fail. `accept_fails_after_status_126_as_a_run_that_could_not_start` and `accept_fails_after_status_127_as_a_run_that_could_not_start` also require the diagnostic that Docker could not run the image. Container creation, copying and cleanup use successful container IDs; a failed create or name conflict removes no pre-existing container.
- `config_validation_removes_a_private_tag_that_a_failed_build_created`, `config_validation_removes_the_private_image_after_a_signal_during_its_build` and `config_validation_removes_its_container_and_the_private_image_after_a_normal_run` check that the real validation script registers cleanup before building. The last case checks cleanup after the script ends; its synthetic Docker results do not establish a successful product validation.
- **F9** `probe_with_status_127_shows_absence` and `probe_with_status_126_shows_no_absence`, `probe_with_status_125_shows_no_absence` and `probe_with_status_0_shows_no_absence` exercise interpreter probes through the real image contract. Only `127` proves absence in these probes; the image-file checks above remain required.

Run the full regression with `npm test`; individual groups have their own package.json scripts.
