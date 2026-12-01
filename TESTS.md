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

- **F11** `tests/workflow-contract.sh` of `mwaeckerlin/scratch` — the reusable workflow selects exactly the images a repository publishes; this repository calls it from `.github/workflows/docker.yml`.
