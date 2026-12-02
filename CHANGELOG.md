- 2026-12-01 **1.0.8**
    - `npm test` no longer builds the product image before its checks, which build their own private test image; the extra build resolved the parent images again and could build the whole image a second time in the pipeline

- 2026-12-01 **1.0.7**
    - Runner contracts now cover INT during builds and probes, repeated INT during cleanup and preservation of an unrelated private tag. The signal checks also detect cleanup during their simulated command delay. Configuration-probe cases also require the diagnostic that Docker could not run the image for statuses `126` and `127`.

- 2026-12-01 **1.0.6**
    - Private-image cleanup records attempted tags before building, preserves unchanged pre-existing images and removes containers by run label and full ID. Lookup or removal failures make a successful check fail.
    - Test runners preserve INT status `130` and TERM status `143` through cleanup. Cleanup keeps its lock and finishes despite repeated signals; contract cases exercise TERM during builds, checks and removal, including the E2E health run and stack cleanup.
    - Configuration validation registers cleanup before building. Runner contracts cover failed and interrupted builds, cleanup after the script ends, the expected acceptance diagnostic and Docker probe statuses.
    - Test cleanup also verifies ownership of idle volumes and networks. Resources without matching ownership are retained and make the test run fail.
    - Publication diagrams show the run-specific architecture tags and explain that these staging tags remain in the registry. Runtime tags keep their existing names.
    - Test runners use private image tags and ownership-checked stacks, preserve foreign resources and report cleanup failures. Helper-user checks reject root overrides; validation acceptance requires the expected closed-port outcome, and image-file checks use owned container IDs.
    - The guide separates client configuration from administration and development, with host-key persistence and access restrictions explained together.

- 2026-12-01 **1.0.5**
    - The image contract reads the absence of `sh`, `bash`, `busybox`, `perl`, `ssh`, `scp` and `sftp-server` from the file list of the image and fails on a list it cannot read, where any non-zero exit of the attempted program passed before

- 2026-11-30 **1.0.4**
    - `BIND_ADDRESS` limits the port that the compose file of this repository publishes to one address of the host, `127.0.0.1` for the local machine alone; without it the port stays on every address, IPv4 and IPv6, as before
    - The architecture of the image is described in `ARCHITECTURE.md`, with diagrams of its context, its building blocks and its publication

- 2026-10-16 **1.0.3**
    - `SSH_ADDRESS_FAMILY` chooses IPv4 (`inet`, the default as before), IPv6 (`inet6`) or both (`any`); the health check follows it
    - `SSH_CLIENT_ALIVE_INTERVAL` sets the seconds after which an idle client is asked whether it is still there, 60 as before, `0` switches the check off
    - a malformed value of either variable stops the container with `invalid` and the name of the variable

- 2026-10-15 **1.0.2**
    - The jump host logs in as `somebody`, uid 100, the run user of every mwaeckerlin image, in place of a user `jump` of its own (uid 102): clients write `somebody@` in `ProxyJump`, and a volume for `/var/lib/ssh-jump` belongs to uid 100

- 2026-10-15 **1.0.1**
    - Test suite: the check that repeated failed logins block an address reads the log of sshd, so it gives the same result on every machine; the GitHub runners failed it on the message of the client

- 2026-10-15 **1.0.0**
    - Initial release: headless SSH jump host
        - forwards a client's connection to a destination behind it (`ssh -J`, `ProxyJump`); the destination checks the client's own key, so git over SSH reaches Gitea with the user's key
        - runs nothing: no command, no terminal, no remote forwarding, no agent forwarding, no X11, no tunnel
        - login only as `jump` and only with a key from the secret `authorized_keys`
        - `SSH_PERMIT_OPEN` limits the destinations; snippets in `/etc/ssh/sshd_config.d` change settings in `Match` blocks
        - host key from a secret, or created once in a volume and kept across restarts
        - health check in the image
        - no shell, no ssh client, no package manager; published for amd64 and arm64
    - Test suite (`npm test`)
        - image contract: the shipped image must be headless and carry no ssh client
        - config validation: malformed destinations are refused
        - functional end-to-end against a real Gitea: git through the jump host, every refused access, destination limits, host key, health check
