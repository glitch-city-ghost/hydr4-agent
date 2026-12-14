# Agent Seam Contract

**Version:** 3.1
**Status:** Active
**Scope:** The interface every agent backend must implement.

The agent is an interchangeable container. One backend is active at a time. Each backend has its
own image, built on a shared runtime base; the contract below is what they share.

## 1. Images and files

| | In the repo | Image |
|---|---|---|
| Shared base | `docker/agents/base/` | `hydr4-agent-base:latest` |
| Backend image | `docker/agents/<name>/` | `hydr4-agent-<name>:latest` |
| Backend script | `docker/agents/<name>/backend.sh` | `/agent/backends/<name>.sh` |
| Backend config | `configs/backends/<name>/` | `/configs/backends/<name>/` (read-only) |
| Compose fragment | `compose/backends/<name>.yaml` | — |

The base image provides Debian, Node, Git, `gh`, `tini`, the agent user, the shared entrypoint, and
the `/agent/backends/` directory. It installs no agent CLI. A backend image installs exactly one agent
CLI and contains exactly one backend script.

## 2. Selection

`AGENT_BACKEND` is the single selector:

```ini
AGENT_BACKEND=opencode
```

`./hydra run <name>` overrides it for one command. `compose.yaml` includes the common service from
`compose/agents.yaml` and exactly one fragment from `compose/backends/${AGENT_BACKEND}.yaml`. There
are no Compose profiles and no second selector.

`./hydra restart` without a backend name recreates the backend recorded in the running
`hydr4-agent` container's `org.hydr4.backend` label, falling back to `AGENT_BACKEND`/`.env` when no
container exists. The same current-stack preference applies to `stop`, `logs`, `status`, `check`,
and `cli` when they are called without an explicit backend.

Only one backend runs at a time. Switching replaces the `hydr4-agent` container. Images can all be
built in advance with `./hydra build all`, so switching does not rebuild anything.

## 3. Runtime contract

| | Requirement |
|---|---|
| Service | `agent` |
| Container name | `hydr4-agent` |
| Port | `4096`, bound on an interface reachable from `agent-net`, `traefik-net`, and the published host port |
| Health endpoint | Default: `GET /global/health` answers 2xx without auth. A backend whose server cannot serve it overrides its compose healthcheck. |
| Protocol | HTTP |
| Lifecycle | `tini` is PID 1; the entrypoint `exec`s the backend script. Do not daemonize. |
| Exit code | The container exits with the agent's exit code |
| Runtime label | `org.hydr4.backend=<name>` |

`/global/health` is the default, not a universal route. A backend that cannot serve it (DSH rejects
wildcard binds and has no health route) must still expose port 4096 and declare its own healthcheck
in `compose/backends/<name>.yaml`; the container health status is the contract. See the backend
notes at the end.

`compose/agents.yaml` owns the shared parts of this contract: container name, user, capabilities,
ports, networks, resource limits, common environment, common mounts, healthcheck, and label. A
backend fragment adds only its image, build, backend-specific environment, state volume, and an
optional healthcheck override.

## 4. Inputs

| Variable | Meaning |
|---|---|
| `AGENT_BACKEND` | Backend name. Matches the image and the single script in `/agent/backends/`. |
| `HYDRA_API_KEY` | Bearer token for the model gateway. |
| `HTTP_PROXY`, `HTTPS_PROXY` | Optional egress proxy for HTTP(S) tools outside the Docker network. |
| `NO_PROXY` | Comma-separated bypass list: `gateway`, `hydr4-gateway`, `hydr4-agent`, loopback, and GitHub hosts. |

Common mounts are declared once in `compose/agents.yaml`: `/workspace`, `/configs`, `~/.config`, the
SSH key, and the GitHub token. A backend owns its state directory under `~/hydr4-data/agent/`, for
example `local-share` for OpenCode.

`/workspace` is the canonical workspace path for every backend: it is a host bind mount, not part
of the image, and the base image sets `WORKDIR /workspace`. Session and workspace state stores
absolute paths, so do not remount it elsewhere (for example under `$HOME`); that would strand
existing chats when switching or migrating.

Credential mounts are not part of this contract. The operator supplies whatever the chosen workflow
needs. A backend must not assume a particular Git provider, account model, remote layout, or
permission set.

## 5. Backend package checklist

A new backend consists of:

1. `docker/agents/<name>/Dockerfile`:
   - `FROM hydr4-agent-base:latest`;
   - install the agent CLI;
   - copy `backend.sh` to `/agent/backends/<name>.sh`;
   - set `LABEL org.hydr4.backend="<name>"`;
   - finish as `USER agent`.
2. `docker/agents/<name>/backend.sh`:
   - create any backend-owned scratch directories;
   - export the config path the CLI expects;
   - end with `exec <agent> ...`; do not daemonize.
3. `compose/backends/<name>.yaml`:
   - fixed `image: hydr4-agent-<name>:latest`;
   - `build.context` and `dockerfile` for the backend image;
   - backend-specific environment and state volume;
   - healthcheck override only if the standard `/global/health` check is not usable.
4. `configs/backends/<name>/` if the backend needs configuration.
5. `AGENT_BACKEND=<name>` in `.env` when it should be the default.

After that:

```bash
./hydra build <name>
./hydra run <name>
./hydra check <name>
```

No changes are required to `hydra`, `compose.yaml`, `compose/agents.yaml`,
`compose/gateway.yaml`, `scripts/hydra/check.sh`, or the host Traefik routes.

## 6. Host access is a debug fallback

The agent is served to the host by Traefik (`http://agent.localhost` → `hydr4-agent:4096` on
`traefik-net`). That is the supported path.

`compose/agents.yaml` also publishes the port on the host:

```yaml
ports:
  - "127.0.0.1:4096:4096"
```

This loopback binding is a **debug fallback only**. It exists so that the stack can be reached
directly at `http://127.0.0.1:4096` when Traefik is down, misconfigured, or not started, and it is
used by the check scripts. It is not part of the contract, it is not exposed to the network, and no
backend may depend on it.

It is expected to be removed once container-to-container access through Traefik is the only
supported path. See `docs/ROADMAP.md` (last item, lowest priority).

## 7. Compliance

A backend is compliant if:

1. its image contains exactly one script at `/agent/backends/<name>.sh`;
2. `AGENT_BACKEND` inside the container matches that script;
3. the agent answers HTTP on port 4096 and its compose healthcheck passes. The default health route
   is `GET /global/health` 2xx without auth; an override is allowed only when the backend server
   cannot serve it;
4. the process exits non-zero when the agent exits non-zero.

`./hydra check` verifies the label, the container environment, HTTP reachability on port 4096, and
that the image contains exactly the expected backend script. Log contents are not part of the
contract.

## 8. Backend notes

| Backend | Bind | Health probe | Auth |
|---|---|---|---|
| `opencode` | `0.0.0.0:4096` | `GET /global/health` 2xx | `OPENCODE_PASSWORD` Basic auth |
| `dsh` | loopback:3080, forwarded by `socat` to `0.0.0.0:4096` | root answers 2xx-4xx | launch-token URL printed at startup; browser cookie |

DSH rejects wildcard bind addresses and has no health route by design. Its backend script starts
`socat` on the contract port and keeps DSH itself on loopback. The launch token changes on every
restart; it is printed on the `dsh web:` line in `./hydra logs agent`. Existing browser cookies
survive restarts because the signing key lives in `DSH_HOME` (host:
`~/hydr4-data/agent/config/dsh`), so the token is only needed for a new browser.

DSH's Web UI starts with no workspace selected. The workspace itself is the common `/workspace` bind
mount (the same one OpenCode uses); on first launch, choose `/workspace` in the UI. The composer is
disabled until a workspace is selected.
