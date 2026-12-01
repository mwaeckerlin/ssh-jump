# mwaeckerlin/ssh-jump architecture

| Entry | Value |
| --- | --- |
| Subject | Image `mwaeckerlin/ssh-jump`, its configuration and its build |
| Reader | Administrator, developer |
| Basis | Source, [FEATURES.md](FEATURES.md) and [TESTS.md](TESTS.md) of this repository |
| Date | 2026-10-30 |

## 1. Introduction and Goals

The image is an SSH jump host. It forwards a client's connection to a destination on its networks and refuses remote commands and terminal sessions.

### 1.1 Requirements overview

The jump host listens on port 2222 and forwards connections to destinations that authenticate the client themselves (F1). It refuses commands, terminals, remote forwarding, agent forwarding, X11 forwarding and tunnels (F2). It accepts only keys from the secret `authorized_keys` for `somebody` (F3), limits destinations (F4), reads configuration snippets (F5), keeps a stable host key (F6), validates variables (F7) and provides a health check (F8). The image is [headless](#headless) with a fixed user (F9, F10), published for amd64 and arm64 (F11), listens on IPv4, IPv6 or both (F12), checks idle clients (F13), and publishes its port on every host address unless `BIND_ADDRESS` selects one (F14).

### 1.2 Quality goals

| Priority | Goal | Meaning here |
| --- | --- | --- |
| 1 | Security | A login reaches the allowed destinations and nothing else; no key of a destination lies on the jump host |
| 2 | Stability of identity | The host key stays the same across restarts |
| 3 | Small surface | Only `sshd`, its session programs, `ssh-keygen` and the init are in the image |

### 1.3 Stakeholders

| Role | Expectation |
| --- | --- |
| Administrator | Provides the keys as a secret, limits the destinations, persists the host key |
| Client | Reaches the destination with `ProxyJump` and his own key |
| Destination | Authenticates the client itself, for example a git server |
| Developer | Changes the image and runs `npm test` |

## 2. Architecture Constraints

The constraints come from the image family and from the SSH server software.

### 2.1 Technical constraints

The [SSH server software](#ssh-server) is the package `openssh-server` of the [package distribution](#package-distribution), installed in a [build stage](#build-stage). The delivered image starts from the [runtime base](#runtime-base) and has no shell; the shell of `somebody` is the compiled init, which refuses every command, because `sshd` accepts only a user whose shell exists. `sshd` runs unprivileged and therefore listens on 2222.

### 2.2 Organisational constraints

The rules of the image family apply to every image of this repository: `master` is the only branch, a version number is never written into a Dockerfile, a setting of the operator is an environment variable with a default, and every image is built and published by the reusable workflow `docker-image.yml` of `mwaeckerlin/scratch`.

## 3. Context and Scope

The image is one container on two networks: the one the clients reach and the one of the destinations.

### 3.1 Business context

![Business context](architecture-context.svg)

<details>
<summary>PlantUML source</summary>

```plantuml
@startuml architecture-context
left to right direction
actor "Client" as client
actor "Administrator" as admin
package "mwaeckerlin" {
  component "mwaeckerlin/ssh-jump" as jump
  database "volume /var/lib/ssh-jump" as keys
}
package "Destinations" {
  node "Service behind the jump host" as dest
}
package "Container registry" {
  artifact "[[#container-registry mwaeckerlin/ssh-jump]]" as image
}
client --> jump : SSH, port 2222
jump --> dest : forwarded connection
admin --> jump : authorized_keys secret,\nSSH_* variables
jump --> keys : host key
image --> jump : docker pull
@enduml
```

</details>

### 3.2 Technical context

| Interface | Protocol or form | Direction | Features |
| --- | --- | --- | --- |
| Port 2222 | SSH | in | F1 to F3, F12, F13 |
| Destination | TCP, opened by `direct-tcpip` | out | F1, F4 |
| `/run/secrets/authorized_keys` | public keys | in | F3 |
| `/run/secrets/ssh_host_ed25519_key` | host key, optional | in | F6 |
| Volume `/var/lib/ssh-jump` | host key made at the first start | in and out | F6 |
| `/etc/ssh/sshd_config.d/*.conf` | snippets | in | F5 |
| Environment at start | `SSH_*` variables | in | F4, F7, F12, F13 |

## 4. Solution Strategy

- `init` validates the variables, makes sure a host key exists, writes `/run/ssh-jump/sshd_config` and starts `sshd` with `execv`.
- The configuration permits forwarding to the destinations of `SSH_PERMIT_OPEN` and forbids commands, terminals, agent and X11 forwarding, remote forwarding and tunnels.
- The destination checks the client's own key; the jump host holds none.

## 5. Building Block View

The building blocks are the stages of the Dockerfile and what they leave in the delivered image.

### 5.1 Whitebox of the image

![Building blocks](architecture-building-blocks.svg)

<details>
<summary>PlantUML source</summary>

```plantuml
@startuml architecture-building-blocks
package "mwaeckerlin" {
  package "Build stages" {
    component "stage init\ng++ init.cpp" as init
    component "stage build\n$PKG_INSTALL openssh-server" as stage
  }
  package "Delivered image" {
    component "/usr/bin/init\nshell of somebody" as rinit
    component "[[#ssh-server sshd]]\nssh-keygen" as sshd
    artifact "/run/ssh-jump/sshd_config" as conf
  }
}
package "Package distribution" {
  artifact "[[#package-distribution openssh-server]]" as pkg
}
pkg --> stage
init --> rinit
stage --> sshd
rinit --> conf : writes at start
rinit --> sshd : execv
@enduml
```

</details>

| Block | Responsibility | Source |
| --- | --- | --- |
| `init` | Validates the variables, provides the host key, writes `sshd_config`, starts `sshd`, refuses every command as login shell, answers the health check | `init.cpp` |
| `sshd`, `ssh-keygen` | Accept the login, forward the connection, make a host key | [SSH server software](#ssh-server) |

## 6. Runtime View

The runs below are the ones the e2e tests walk.

### 6.1 Start

1. `init` refuses a malformed `SSH_PERMIT_OPEN`, `SSH_ADDRESS_FAMILY` or `SSH_CLIENT_ALIVE_INTERVAL` with `invalid` and the name of the variable.
2. It copies the host key of the secret to `/run/ssh-jump`, or makes one in `/var/lib/ssh-jump` on the first start.
3. It writes `/run/ssh-jump/sshd_config` and starts `sshd`.

### 6.2 Jump

The client logs in as `somebody` with a key of `authorized_keys` and asks for a connection to `host:port`. `sshd` opens it when `SSH_PERMIT_OPEN` permits it, and the client authenticates at the destination with his own key.

## 7. Deployment View

The image is built and published by the workflow of the family and runs as one container.

### 7.1 Build and publication

A push to `master`, a manual start and the hourly check start `.github/workflows/docker.yml`, which calls the reusable workflow `docker-image.yml` of `mwaeckerlin/scratch`. The workflow builds every image of the compose file on one runner of the [source hosting and CI](#source-hosting) per architecture, amd64 and arm64, runs `npm test` there, pushes the tested image under an architecture tag to the [container registry](#container-registry) and then joins the architectures under the tags `latest`, `YYYYMMDD`, `<version>` and `<version>-YYYYMMDD`, the version read from `package.json`. The hourly check builds only when a parent image or a download changed, or when the published image is a week old.

Architecture tags include the GitHub run ID: `latest-run<run-id>-amd64` and `latest-run<run-id>-arm64`. Other image variants use the same pattern. These staging tags remain in the registry after publication; the published runtime tags keep their existing names.

![Build and publication](architecture-deployment.svg)

<details>
<summary>PlantUML source</summary>

```plantuml
@startuml architecture-deployment
left to right direction
package "mwaeckerlin" {
  artifact "Dockerfile\ndocker-compose.yml" as src
  component "docker-image.yml\nof mwaeckerlin/scratch" as wf
}
package "Source hosting and CI" {
  node "[[#source-hosting runner amd64]]" as amd64
  node "[[#source-hosting runner arm64]]" as arm64
}
package "Container registry" {
  artifact "[[#container-registry mwaeckerlin/ssh-jump]]\nlatest, <version>, YYYYMMDD" as img
}
src --> wf : push to master,\nhourly check
wf --> amd64 : build, npm test
amd64 --> img : latest-run<run-id>-amd64
wf --> arm64 : build, npm test
arm64 --> img : latest-run<run-id>-arm64
@enduml
```

</details>

### 7.2 Operation

| Element | Value |
| --- | --- |
| Port | 2222, published by the compose file on every address of the host, or on the one address `BIND_ADDRESS` names; in Docker Swarm on every address of the node |
| Volume | `/var/lib/ssh-jump`, owned by uid 100 |
| User | `somebody`, uid 100 |
| Networks | the network of the clients and the networks of the destinations |
| Secrets | `authorized_keys`, and optionally `ssh_host_ed25519_key` |

## 8. Cross-cutting Concepts

The concepts below apply to every building block.

### 8.1 Security

Login only with a key, only as `somebody`; after repeated failed logins `sshd` refuses the address for a while (`PerSourcePenalties`). The variables are validated before the configuration is written (F7), and the image carries no shell, no client and no sftp server.

### 8.2 Tests

`npm test` runs the docs contract, the compose contract, the image contract, the configuration validation and the e2e suite of `tests/run.sh` against a real git server on a network the client cannot reach directly. [TESTS.md](TESTS.md) lists every test with its feature.

## 9. Architecture Decisions

The decisions below shape the Dockerfile and the init.

### 9.1 Family run user as login

The login is `somebody`, uid 100, the run user of every image of the family, so a volume belongs to the same uid as everywhere else.

### 9.2 The init as login shell

The init refuses every command, so a login can never run anything, also when a snippet relaxes a setting.

## 10. Quality Requirements

The scenarios below are measured by the tests named.

### 10.1 Quality scenarios

| Scenario | Expected result | Test |
| --- | --- | --- |
| A command after login | refused | `tests/run.sh` |
| A destination outside `SSH_PERMIT_OPEN` | refused | `tests/run.sh` |
| The container restarts | the host key stays | `tests/run.sh` |
| `SSH_PERMIT_OPEN` with a line break | the container stops | `tests/config-validation.sh` |

## 11. Risks and Technical Debt

Where an operator decides a risk, the README names it as well.

### 11.1 Destinations open by default

`SSH_PERMIT_OPEN=any` leaves the boundary to the networks the container is attached to.

### 11.2 Ports in Docker Swarm

A port that Docker Swarm publishes has no bind address; the firewall of the node decides who reaches it.

## 12. Glossary

The terms of this document and the providers of its external dependencies.

### 12.1 Terms

| Term | Meaning |
| --- | --- |
| <a id="headless"></a>Headless | The delivered image carries no shell, no interpreter and no package manager, only the program it runs and its libraries |
| <a id="build-stage"></a>Build stage | A `FROM` stage of the Dockerfile that compiles or collects files and is not part of the delivered image |
| <a id="runtime-base"></a>Runtime base | `mwaeckerlin/scratch`, the empty image with the users of the family that every delivered image of the family starts from |

### 12.2 Logical designations

The external dependencies stand under their function in this document; the table names who provides them.

| Logical designation | Description | Company in the UK | Company in Switzerland |
| --- | --- | --- | --- |
| <a id="source-hosting"></a>Source hosting and CI | Holds the git repository and runs the workflow on its runners for amd64 and arm64 | GitHub, Inc. | GitHub, Inc. |
| <a id="container-registry"></a>Container registry | Serves the published images and the parent images a build pulls | Docker, Inc. | Docker, Inc. |
| <a id="ssh-server"></a>SSH server software | The programs `sshd`, its session programs and `ssh-keygen` | OpenBSD project, no company | OpenBSD project, no company |
| <a id="package-distribution"></a>Package distribution | Delivers the packages that `$PKG_INSTALL` installs in the build stages on `mwaeckerlin/very-base` | Alpine Linux project, no company | Alpine Linux project, no company |
