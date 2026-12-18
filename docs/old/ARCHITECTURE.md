# Architecture

## Topology

```text
Host
├── optional egress proxy        host-owned (mihomo on l3rn4-nix), native service
├── optional host ingress        host-owned reverse proxy; not required by this repository
├── Docker network hydr4-agent-net
│   ├── hydr4-gateway :3001      published on host 127.0.0.1:3001
│   └── hydr4-agent   :4096      published on host 127.0.0.1:4096
├── ~/hydr4-data/                persistent state and credentials, outside the repository
└── sibling workspace/           mounted at /workspace inside the agent
```

## The networks, one by one

| Network | Created by | Purpose | Notes |
|---|---|---|---|
| `hydr4-agent-net` | `hydr4-agent`, `compose/network.yaml` | Agent <-> gateway traffic | `agent` resolves `gateway` by service name |
| default bridge (`docker0`) | Docker | Host <-> container | egress from the gateway/agent to an optional host proxy |

The project creates its own network and requires no external Docker network.

## Traffic & Network

### Agent -> gateway

Docker DNS, **service name, not container name**:

```text
agent: http://gateway:3001/v1   (OpenAI-compatible /chat/completions, /models)
```

- Container names (`hydr4-gateway`, `hydr4-agent`) are not registered in Docker DNS. They are only for `docker ps` and host-side `docker exec`.
- The agent uses the host proxy for HTTP(S) egress. `gateway` is in `NO_PROXY`, so model traffic still talks to Docker DNS directly. Git over SSH does not use an HTTP proxy.

### Host -> containers

Both services are published on host loopback only:

| Service | Address |
|---|---|
| `hydr4-agent` | `http://127.0.0.1:4096` |
| `hydr4-gateway` | `http://127.0.0.1:3001` |

These loopback bindings are the supported host access path and part of the contracts. They keep the
services unreachable from the LAN.

The project does not require or configure ingress and joins no ingress network. A host that wants a
named URL runs its own reverse proxy in front of these loopback ports; its routes are host
configuration. A containerised reverse proxy on a bridge network cannot reach host `127.0.0.1`: it
must run natively on the host or share the host network namespace.

### Gateway -> providers, agent -> web (egress)

- The gateway sends LLM provider traffic through a host proxy when `UPSTREAM_PROXY` is set in the
  root `.env`. `compose/gateway.yaml` maps it to `HTTP_PROXY` / `HTTPS_PROXY`.
- The agent sends HTTP(S) tool traffic through the same proxy. `compose/agents.yaml` maps
  `UPSTREAM_PROXY` to `HTTP_PROXY` / `HTTPS_PROXY` and sets `NO_PROXY` for `gateway`,
  `hydr4-gateway`, `hydr4-agent`, loopback, and GitHub HTTPS hosts.
- On l3rn4-nix the proxy is mihomo, a native systemd service (`l3rn4-nix/modules/mihomo.nix`), not a
  container. It stays there and will not move. Its config (`l3rn4-nix/mihomo-config.yaml`) binds `*`
  with `allow-lan: true` on `mixed-port: 7890`.
- Leave `UPSTREAM_PROXY` empty to egress directly.
- Git over SSH does not use the HTTP proxy.
- The gateway model path is direct Docker DNS (`gateway` is in `NO_PROXY`); only external HTTP(S)
  goes through the proxy.

Example on the host:

```bash
$ HOST_ADDR=$(ip -4 -br addr show docker0 | awk '{print $3}' | cut -d/ -f1)
$ curl -sSx "http://${HOST_ADDR}:7890" https://api.ipify.org
<exit IP>

$ curl -sS https://integrate.api.nvidia.com/v1/models      # without the proxy
451 Unavailable For Legal Reasons
```

Any address of the host works while mihomo has `bind-address: "*"` + `allow-lan: true`. Container-internal addresses (`127.0.0.1` inside the gateway) do not.

The compose files contain no IP. Only `UPSTREAM_PROXY` in the root `.env` does, and it is a host-specific value, not project config.

### Ingress

The repository does not run or configure a reverse proxy, joins no ingress network, and declares no
proxy labels. Hostnames, TLS, and routing are host configuration (ADR-015).

## Components

- **host**: OS, Docker, optional ingress and egress proxy. Unaware of hydr4 internals.
- **gateway**: OpenAI-compatible proxy, provider failover. Must adhere to `docs/contracts/gateway.md`.
- **agent**: Interchangeable container. Must adhere to `docs/contracts/agent-seam.md`.
  Each backend is a separate image built on the shared `hydr4-agent-base` image: Debian 12
  `bookworm-slim`, Node 24, `gh`, a build toolchain, and `tini` as PID 1. The active image is selected
  by `AGENT_BACKEND`; only one backend runs at a time. The agent runs as uid 1000; passwordless
  `sudo` is limited to `apt`/`dpkg`.

## Agent backend selection

Every backend is a separate image (`hydr4-agent-<name>:latest`) built from
`docker/agents/<name>/` on top of `hydr4-agent-base:latest`. The common service lives in
`compose/agents.yaml`; a small fragment in `compose/backends/<name>.yaml` adds the image, build,
environment, and state volume. The current backends are `opencode` and `dsh` (DeepSeek Harness).

`AGENT_BACKEND` selects the fragment. `./hydra run <name>` overrides it and replaces the single
`hydr4-agent` container. `./hydra build all` builds every backend in advance, so switching does not
rebuild. See ADR-012 and `docs/contracts/agent-seam.md`. The CLI command model (selection
precedence, build/restart behavior, checks) is specified in `docs/contracts/hydra-cli.md`; it is
currently a proposed target design.

## Contracts

All interfaces between these components are strictly defined in the `docs/contracts/` directory.
