# Host Contract

**Version:** 3.0
**Status:** Active
**Scope:** What this repository needs from the host.

The host runs Docker and the outside world. The repository brings the application. The boundary
between the two is small, and this is all of it: Docker with Compose, one directory tree outside the
repository, the credentials mounted there, and an optional egress proxy address.

## 1. Networks and host access

| Network | Created by | Used for |
|---|---|---|
| `hydr4-agent-net` | this repository (`compose/network.yaml`) | agent <-> gateway traffic, by service name |
| (any bridge) | Docker | egress from the gateway and agent to the host proxy |

The project creates its own internal network and requires no external Docker network.

Host access is loopback-only and part of the contract:

| Service | Address |
|---|---|
| `hydr4-agent` | `http://127.0.0.1:4096` |
| `hydr4-gateway` | `http://127.0.0.1:3001` |

The loopback bindings keep both services local to the host and unreachable from the LAN. The
project does not require or configure a reverse proxy and knows nothing about host ingress. A host
that wants named URLs runs its own ingress in front of these loopback ports; its routes are host
configuration. A containerised reverse proxy on a bridge network cannot reach host `127.0.0.1`: it
must run natively on the host or share the host network namespace.

## 2. Egress proxy (optional)

Outbound HTTP(S) can go through a host-side proxy, for example `mihomo` on `l3rn4-nix`. It runs as a
native service, not a container, and must be reachable from Docker. Leave `UPSTREAM_PROXY` empty to
egress directly.

The gateway and the agent reach the proxy through `HTTP_PROXY` / `HTTPS_PROXY`, both set from a
single `.env` value:

```ini
UPSTREAM_PROXY=http://<host-address>:7890
```

The address is host-specific; `<host-address>` is any address of the host that reaches mihomo (for
example the `docker0` bridge gateway). `127.0.0.1` inside the agent or gateway container is the
container, not the host, and does not reach mihomo. Both services get the proxy. The agent also gets
`NO_PROXY=gateway,gateway:3001,hydr4-gateway,hydr4-agent,localhost,.localhost,127.0.0.1,::1,`
`api.github.com,github.com,raw.githubusercontent.com,objects.githubusercontent.com,codeload.github.com`,
so model traffic, loopback, and GitHub stay direct. Git over SSH does not use the proxy.

## 3. Data on disk

Persistent state lives in `~/hydr4-data/`, outside the repository:

| Host path | Container path |
|---|---|
| `~/hydr4-data/gateway/` | `/app/server/data` |
| `~/hydr4-data/agent/config` | `/home/agent/.config` |
| `~/hydr4-data/agent/local-share` | `/home/agent/.local/share/opencode` (OpenCode; other backends own their state dirs) |
| `~/hydr4-data/secrets/ssh` | `/home/agent/.ssh` (read-only) |
| `~/hydr4-data/secrets/github` | `/home/agent/.secrets/github` (read-only) |

The credential mounts are operator configuration, not part of the agent contract. The current
compose file mounts `~/hydr4-data/secrets/ssh` and `~/hydr4-data/secrets/github` read-only; the
operator may remove either, leave them empty, or add another read-only mount for the workflow they
want the agent to run. The image carries no credentials, and this repository does not prescribe an
account model, remote topology, or review/merge process. Anything mounted must be readable by uid
1000.

The host creates these directories before the first start, owned by the user running Compose. If
Docker creates a missing directory itself, it belongs to root and the `user: "1000:1000"` of the
agent container cannot write to it (ADR-004, ADR-005). Create `secrets/github` before the first
start even if the token file is added later; the mount point itself must not be born root-owned.

The workspace is one more directory outside the repository, mounted at `/workspace`.

## 4. Secrets

All secrets are files supplied by the host. None of them is tracked in Git.

| Secret | Where |
|---|---|
| `FREELMAPI_UNIFIED_KEY` | root `.env`; exposed to the agent as `HYDRA_API_KEY` |
| `ENCRYPTION_KEY` | root `.env`; FreeLLMAPI database key |
| `OPENCODE_PASSWORD` | root `.env`; OpenCode Web UI |
| Provider keys | gateway dashboard or `.env`; stored under `~/hydr4-data/gateway/` |
| Git SSH key (optional) | `~/hydr4-data/secrets/ssh/`: `0700` on the directory, `0600` on the key, `0644` on `known_hosts` |
| GitHub API token (optional) | `~/hydr4-data/secrets/github/token`: `0600` on the file and `0700` on its directory; contents are a fine-grained or classic PAT owned by the bot account. Read-only at `/home/agent/.secrets/github/token` and exported by entrypoint as `GH_TOKEN`. Without it, `gh` runs unauthenticated; git still works. |

For a single-operator bot, a classic PAT with `repo` (private repositories) or `public_repo` (public
only) is the least-friction option: it is enough for PRs and CI, and branch protection, not the token
scope, remains the merge boundary. If the account or organization requires fine-grained tokens, grant
`Contents: read`, `Pull requests: read and write`, `Actions: read`, and `Commit statuses: read`
(`Metadata: read` is automatic); add `Issues: read and write` only if the agent must comment on PRs.
Do not grant `Administration`, `Secrets`, `Variables`, `Workflows`, or organization permissions.
Fine-grained PATs have no `Checks` permission, so `gh pr checks` may not read check runs; fall back to
`gh run` output.

## 5. Prerequisites

Before the first start, the host provides:

1. Docker Engine and Docker Compose v2.
2. The `~/hydr4-data/` tree from §3, owned by the user running Compose (`uid 1000`).
3. Optional: Git/GitHub credentials in `~/hydr4-data/secrets/`, with the permissions from §4. Without the relevant credential, Git over SSH or GitHub API operations do not work; the stack still starts.
4. Optional: a host egress proxy and `UPSTREAM_PROXY` in `.env` pointing at an address of the host that reaches it. Leave it empty to egress directly.
5. The agent's sibling `workspace/` directory, created outside this repository.

## 6. Compliance

`./hydra check` covers: compose config, both containers' health, the running backend label and
container environment, the agent contract port (any HTTP answer on `127.0.0.1:4096`), the gateway
health endpoint, and gateway DNS from the agent. It does not touch the host proxy or GitHub. GitHub
access is operator configuration, not a contract, so the checks below are examples: run them only
for the credentials you actually mounted.

These are the checks it does not cover; run them by hand on the host:

```bash
docker network inspect hydr4-agent-net
docker compose exec agent ssh -T git@github.com        # only with an SSH key mounted
docker compose exec agent gh auth status               # only with a GitHub token mounted
docker compose exec -T gateway bash -c 'curl -sS -x "$HTTP_PROXY" https://api.ipify.org'
```
