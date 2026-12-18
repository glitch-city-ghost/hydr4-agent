# Decisions (Architectural Decision Records)

## ADR-001 — Gateway runs in Docker (Variant A)

**Status:** Accepted.

**Context:** Two options were proposed — Docker (A) or native systemd via a Nix module (B).

**Decision:** Variant A.

**Rationale:**
- `l3rn4-nix` explicitly does not want ownership of the gateway.
- Swapping gateways must not require `nix-rebuild`.
- Gateway is application logic, not infrastructure.
- Agents and gateway share one Docker network; no host-loopback ambiguity.
- Secrets live in `.env` (gitignored) for development, with a clear path to Docker secrets later.

**Consequences:**
- mihomo must accept connections from the Docker bridge (see prerequisites in README). It does so via `bind-address: "*"` + `allow-lan: true` in `l3rn4-nix/mihomo-config.yaml`.
- Gateway image pinning becomes part of the repo.

---

## ADR-002 — Resolving WSL2 Mirrored Network Issues

**Status:** Accepted.

**Context:** 
In WSL2 with `networkingMode=mirrored`, Docker's default `userland-proxy` conflicted with the host's NAT rules. This caused external POST requests (like those to the gateway) to be silently dropped or time out.

**Decision:**
Change the Docker daemon settings inside `l3rn4-nix`:

- keep `userland-proxy = true`, so port publishing does not rely on `iptables` DNAT alone;
- disable Docker's `iptables` management (`iptables = false`), so Docker does not install NAT/filter rules that clash with WSL2 mirrored mode.

This is what the host currently runs (`l3rn4-nix/modules/docker.nix`). It also means Docker does **not** firewall or rewrite traffic between bridge networks — containers can reach any address the host owns, as described in ADR-003.

**Consequences:**
- Host-to-container networking works reliably in mirrored mode.
- Docker does not manage `iptables`. Any packet filtering is the host's (Windows/`nftables`) responsibility.
- Network routing is documented in `l3rn4-nix` configuration.

---

## ADR-003 — Agent Network Access & Egress Proxy Address

**Status:** Accepted. Amended 2026-11 (agent egress).

**Context:**
The code reviewer flagged two things: `agent-net` is not `internal: true`, and the egress proxy address is environment-specific.

Both have to be read together with how the host actually runs Docker (`l3rn4-nix/modules/docker.nix`):

- `iptables = false` — Docker does not manage `iptables` rules. This is required by WSL2 `networkingMode=mirrored`, whose NAT rules clash with Docker's.
- `userland-proxy = true` — the userland proxy is kept for port publishing.

With `iptables = false`, Docker does not filter or rewrite traffic between bridge networks and the host. A container can therefore reach any address the host owns, whichever Docker network that address belongs to. That is why "the address is the host and it must be the right network" is not a problem here.

**Decision:**

1. We keep standard bridge networking, so agents can run `git clone`, `npm install`, and web search.
2. The egress proxy address is **not hardcoded in this repository**. It is a host-specific value set in the root `.env` and passed to the gateway and the agent:
   ```ini
   UPSTREAM_PROXY=http://<host-address>:7890
   ```
3. `<host-address>` is any address of the host that reaches mihomo, for example the `docker0` bridge gateway on a default Docker install. It is an example, not a requirement. Any host address that mihomo listens on works, because mihomo uses `bind-address: "*"` with `allow-lan: true`.
4. The agent receives the same proxy as `HTTP_PROXY` / `HTTPS_PROXY`, plus a `NO_PROXY` list for `gateway`, `gateway:3001`, `hydr4-gateway`, `hydr4-agent`, `localhost`, `.localhost`, `127.0.0.1`, `::1`, and the GitHub HTTPS hosts. Git over SSH does not use an HTTP proxy, so it is unaffected.

**Consequences:**
- Agent HTTP(S) egress goes through mihomo; Docker DNS and SSH Git stay direct. To mitigate key leakage, agents only receive `HYDRA_API_KEY` (gateway key) for model traffic, not the raw model provider keys. Search keys are separate.
- Moving to a different host, or changing `docker0`'s subnet, requires editing `UPSTREAM_PROXY` in `.env` — nothing else changes.
- If mihomo ever stops binding `*`, `UPSTREAM_PROXY` must point at the interface mihomo actually binds.

**Correction (2026-11):** The original decision kept the agent off the proxy. Cloudflare in front of
Exa rejects the container's direct egress with a 403 HTML page, even without an API key; the same
request through mihomo returns 200. The agent now receives the proxy and the `NO_PROXY` list above. Model traffic to `gateway` and
git over SSH are unaffected. If mihomo is down, the agent's HTTP(S) tools (web search, `gh`, npm/pip,
HTTPS git) fail, but the model path to `gateway` still works. mihomo sees the agent's HTTP(S)
destinations; the host is the trust boundary.

---

## ADR-004 — UID/GID Alignment for Universal Agent Image

**Status:** Resolved.

**Context:**
The base image `node:22-slim` comes with a pre-existing `node` user that occupies UID 1000. Our Dockerfile originally created an `agent` user, which received UID 1001. However, the `compose.yaml` runs the container as `user: "1000:1000"`. This UID mismatch caused `Permission denied` errors when trying to write to volumes or bind mounts.

**Decision:**
Modify the agent image Dockerfile (now `docker/agents/base/Dockerfile`) to explicitly align the internal UID with the host:
1. Remove the default user: `RUN userdel -r node || true`
2. Create the `agent` user with explicit UID 1000: `RUN useradd -u 1000 -U -m -s /bin/bash agent`
3. Set ownership of home directories before switching users.

**Consequences:**
- Manual `chown` workarounds are no longer needed.
- Volumes and bind mounts created by Docker automatically inherit the correct UID 1000, matching the host user.
- The image is fully portable and works out-of-the-box on WSL2.

**Amendment (2026-12):** The base image is now `debian:bookworm-slim` (ADR-011), which has no
pre-existing uid 1000 user. The `userdel`/`useradd` workaround is gone; `agent` is created directly
with `groupadd --gid 1000` and `useradd --uid 1000`.

---

## ADR-005 — Centralized Data Storage (Bind Mounts instead of Named Volumes)

**Status:** Accepted.

**Context:**
Initially, the project used Docker Named Volumes (`agent-data`, `opencode-data`, etc.) for persistent storage. While convenient, it makes backups and data inspection difficult because the data is hidden inside Docker's system directories (`/var/lib/docker/volumes/`).

**Decision:**
Migrate all persistent storage to explicit **Bind Mounts** located in a centralized directory outside the Git repository: `~/hydr4-data/`.

**Structure:**
- `~/hydr4-data/gateway/` — FreeLLMAPI database.
- `~/hydr4-data/agent/config/` — Agent configurations (`.config`).
- `~/hydr4-data/agent/local-share/` — OpenCode chat history and sessions.
- `~/hydr4-data/secrets/` — mounted credentials (SSH keys, tokens, and the like). Which ones exist is operator configuration; see ADR-007.

**Consequences:**
- **Pros:** Easy backups (just copy the folder), transparent data access, strict separation of code (Git) and state (Disk).
- **Cons:** Users must manually ensure the directory exists and has the correct UID/GID permissions (`1000:1000`).

## ADR-006 — External Traefik Gateway on l3rn4-nix

**Status:** Accepted. Amended 2026-11 (file provider, no Docker provider). Amended 2026-12
(project-side `traefik-net`/label coupling removed, see ADR-015).

**Context:**
Initially, `hydr4-agent` ran its own Traefik instance to provide local domains. However, Traefik is an infrastructure gateway, not application logic.

**Decision:**
Migrate Traefik to the `l3rn4-nix` infrastructure layer. `hydr4-agent` joins the external `traefik-net` network and is reachable through it.

**Correction (2026-11):** The wording above used to say the services are declared via Docker labels. That is no longer true and was never true after the migration:

- `l3rn4-nix/modules/traefik.nix` disables the Docker provider entirely;
- Traefik uses the **file provider** only, with `--providers.file.directory=/etc/traefik/dynamic`;
- routes are declared by hand in `l3rn4-nix/traefik-dynamic/routes.yaml`, against container names and internal ports;
- Traefik has no access to `/var/run/docker.sock`, and there is no `docker-socket-proxy` container;
- `mihomo` is a **native host service** (systemd), not a container. Its dashboard is published through `host.docker.internal:9090` from `routes.yaml`.

Consequences for `hydr4-agent`:

- `traefik.*` labels in `compose/*.yaml` are inert. They document intent, nothing more.
- A new container is unreachable until an entry is added to `routes.yaml`.
- Renaming a service or a container requires a matching edit in `routes.yaml`. Otherwise ingress returns `502` while containers stay healthy.
- The `traefik-net` network itself is created by `l3rn4-nix` (`systemd.services.traefik-network`).

**Amendment (2026-12):** The project-side coupling above is superseded by ADR-015. `hydr4-agent`
no longer joins `traefik-net` and no longer declares `traefik.*` labels; it exposes loopback ports
only. The host may still run Traefik as an optional reverse proxy in front of
`127.0.0.1:3001` / `127.0.0.1:4096`, but that is host configuration and not part of this repository.

---

## ADR-007 — Git and GitHub access are operator configuration

**Status:** Accepted. Supersedes the credential and Git-workflow claims previously made in README § Zero-Trust Security Model, `docs/contracts/host.md`, and `docs/contracts/agent-seam.md`.

**Context:**
The earlier docs prescribed one deployment shape: a dedicated bot account, an SSH-only key, no PAT, pushes only to the bot's fork, and a human opening every pull request. That is a valid shape, but it is not a property of the container. It became wrong as soon as the agent worked in a clone of the primary repository, used its own GitHub account as a collaborator with branch-protection limits, or needed `gh` to open PRs. Writing a policy into the architecture docs makes the docs lie about what the image enforces and prevents operators from choosing a stricter or looser workflow.

**Decision:**
The repository owns the mechanism, not the Git workflow:

- the image carries tools, not credentials;
- credentials are supplied by the host as read-only mounts or environment variables;
- the operator decides which account, which key or token, which permissions, which remotes, and whether the agent may push, open PRs, or merge;
- docs may show the currently wired mounts as examples, with the blast radius, but must not claim that the image guarantees a fork-only, SSH-only, or PAT-free workflow;
- enforcement belongs to GitHub (account permissions, collaborator role, branch protection) and to the agent configuration (permissions, skills), not to prose.

**Consequences:**
- "No PAT in the container" is no longer an invariant. "No credential in the image or the repository" is.
- The operator must scope mounted credentials, protect `~/hydr4-data/secrets/`, and rotate them. `./hydra check` cannot verify GitHub permissions.
- Permission rules and prompt rules are guardrails, not a sandbox: the real boundary is what the credential can do.
- Changes to Git/GitHub integration do not require editing the architecture contract; they are configuration plus, at most, a tool mounted in the image.

---

## ADR-008 — GitHub CLI in the agent image

**Status:** Accepted.

**Context:**
Opening a pull request is a GitHub API operation, not a git operation. `git push` uploads refs; the
PR, its body, reviews, and CI results live on the platform. The agent already has an SSH key for the
data plane. Adding pull requests means adding a separate client for the control plane.

Alternatives considered:

- **GitHub MCP server.** Same API plus a large tool surface, another process, and a second auth path.
  Rejected for this scope.
- **Hand-written `curl` calls to the REST API.** More parsing and error handling in the model, less
  deterministic. Rejected.
- **Host-side `gh` only.** The agent has no access to the host. Rejected.
- **GitHub App installation tokens.** Correct for multi-tenant or short-lived credentials, but adds
  a private key, JWT signing, and a token-refresh helper. Kept as a future option if PAT policy or
  rotation becomes a problem.

**Decision:**
Ship the official GitHub CLI (`gh`) in the agent base image (`docker/agents/base`), pinned by `ARG GH_VERSION` and
verified against the release checksum. Authenticate it only from an optional read-only token file
mounted at `/home/agent/.secrets/github/token` and exported as `GH_TOKEN` by `entrypoint.sh`.

- No token is baked into the image or written to the repository.
- `gh` is a GitHub API client. Git commit and push remain on the SSH key; `gh auth setup-git` is not
  called, and the existing removal of `credential.helper` stays.
- The token's scope is operator configuration, not an image invariant (ADR-007). The repository
  documents a minimal scope, but does not enforce account model, remotes, or review policy.
- Merge stays a human action. Tool permissions deny `gh pr merge` and `gh pr review`; GitHub branch
  protection is the actual boundary.
- A missing or rejected token must not prevent the container from starting. It disables gh operations
  and logs a warning.

**Consequences:**
- The agent can create and update PRs directly, without a human writing the title or body.
- Two credentials live in the same container: an SSH key with git write access and a GitHub token with
  API access. Compromise of the agent exposes both; scope and lifetime limit the token, branch
  protection limits the repository.
- Fine-grained PATs do not expose a `Checks` permission. `gh pr checks` may be unable to read check
  runs with such a token; classic `repo` or `public_repo` works. The skill must verify this per token
  and fall back to `gh run` output.
- Token rotation is manual: replace the file and recreate the container. Expiry is deliberate.

---

## ADR-009 — Exa as the web search provider

**Status:** Superseded (2026-12) — the Exa provider wiring was removed. Kept for history.

**Context:**
OpenCode V2 ships a `websearch` tool but no built-in search engine. It can route that tool to a
provider with a key. The agent needs current pages for code, docs, and release checks; the model
provider's own knowledge is not enough.

**Decision:**
Use Exa as the provider in `configs/backends/opencode/config.json`:

```json
"websearch": { "provider": "exa" }
```

Pass `EXA_API_KEY` from the host `.env` to the agent container in `compose/agents.yaml`, and allow the
`websearch` permission action. A missing key is reported by the tool; it does not affect the model
path or container startup.

**Egress:** Cloudflare in front of Exa rejects the container's direct HTTP(S) egress with a 403 HTML
page, even when the request has no API key. The same request through `UPSTREAM_PROXY` returns 200.
The agent therefore receives `HTTP_PROXY` / `HTTPS_PROXY` and keeps `gateway`, loopback, and GitHub in
`NO_PROXY` (ADR-003 correction). Without the proxy, Exa is not usable.

**Provider count:** OpenCode V2 accepts one provider ID, or `random`. `random` selects a provider per
session and re-rolls only on HTTP 429; it is not an ordered TinyFish-primary/Exa-fallback. TinyFish is
not configured: `agent.tinyfish.ai/mcp` returns 401 without `TINYFISH_API_KEY` or OAuth, and neither is
present. Exa remains active. If TinyFish credentials are added, the options are `random` with both,
TinyFish as the native provider plus Exa over MCP as an explicit alternative, or a plugin for ordered
fallback.

**Consequences:**
- Exa is a separate dependency and a separate billable account, but the Starter plan needs no card.
- The key is visible to the agent process and its shell. It is a search credential, not a model
  provider credential, so it does not widen access to NVIDIA, Google, or the gateway.
- The root `.env` is also loaded by the gateway container via `env_file`, so `EXA_API_KEY` is present
  in that process environment too. The gateway has no code path that reads it; splitting the secret
  files is a future cleanup.
- Rotating the key is a `.env` edit plus `./hydra restart`; no image rebuild.
- The keyless Exa MCP server remains an alternative, but it adds a second tool surface and does not
  replace `websearch`. This repository prefers the native provider.

---

## ADR-010 — Model-specific prompts are agent-level

**Status:** Superseded (2026-12) — the direct `nvidia-nim` provider was removed. Kept for history.

**Context:**
The stack can use DeepSeek V4.1 Flash or Nemotron 3 Ultra 550B. OpenCode V2 has no prompt field on a
model definition. An agent carries both `model` and `system`, so the prompt follows the agent, not the
model. Changing the model inside a session keeps the current agent's prompt.

FreeLLMAPI accepts unknown thinking fields with HTTP 200 but does not apply them. On a fixed simple
probe at temperature 0, the same request with `chat_template_kwargs`, `enable_thinking`,
`medium_effort`, `thinking_token_budget`, and `reasoning_budget` returned the same content, reasoning
text, and token usage as the baseline, and `enable_thinking: false` still returned the reasoning. On a
hard probe at temperature 1.0 with `max_tokens: 8192`, the full Gemini payload returned 1741 reasoning
tokens against 1718 for the baseline; that is sampling noise, not a budget increase, and 1741 is far
below the cap.

A direct probe against `integrate.api.nvidia.com` with the same model at temperature 0 is decisive.
The model returns 1181 reasoning tokens with no fields, 693 with the full Gemini payload, and 0 with
`enable_thinking: false` / `low_effort: true` / `reasoning_effort: low`. The fields work directly, and
"high" is below the default, not the maximum. Through FreeLLMAPI the same three payloads return 1003,
916, and 1072. The gateway drops the fields; from the agent side they are not a usable control.

OpenCode V2 can express these knobs through `providers.*.models.*.capabilities.reasoning` and named
variants. We wire them into a separate `nvidia-nim` provider instead of the `hydr4` gateway provider,
because the gateway drops the fields. The gateway path keeps the prompt-only settings.

**Decision:**
`engineer` stays on DeepSeek and remains `default_agent`. Add a second primary agent,
`engineer-nemotron`, on a direct provider:

```jsonc
"providers": {
  "nvidia-nim": {
    "env": ["NVIDIA_API_KEY"],
    "package": "@opencode/ai/providers/openai-compatible",
    "settings": { "baseURL": "https://integrate.api.nvidia.com/v1" },
    "models": {
      "nemotron-3-ultra-550b": {
        "modelID": "nvidia/nemotron-3-ultra-550b-a55b",
        "capabilities": { "reasoning": { "supported": true } },
        "body": {
          "temperature": 1.0,
          "top_p": 0.95,
          "max_tokens": 32768,
          "reasoning_effort": "high",
          "reasoning_budget": -1,
          "chat_template_kwargs": {
            "enable_thinking": true,
            "force_nonempty_content": true
          }
        }
      }
    }
  }
}
```

`reasoning_budget: -1` disables the hard ceiling. `max_tokens: 32768` is the cloud maximum and still
caps total output, so the model must leave room for the answer. `force_nonempty_content` is required
for tool calls with reasoning on. Do not send `low_effort` to Ultra; use `reasoning_effort` for the
level. There are no variants: the body is the fixed default for this model.

**Consequences:**
- Two prompts to maintain. The copy is deliberate until Nemotron proves better; a shared template is
  a later refactor.
- No automatic quota fallback from DeepSeek to Nemotron.
- `NVIDIA_API_KEY` is visible to the agent process and its shell. It is a separate, narrowly scoped key,
  not the gateway's upstream key; rotate it and cap it at the provider if the console allows that.
- The root `.env` is also loaded by the gateway container via `env_file`, so the variable is present
  there too. The gateway has no code path that reads it.
- The direct agent bypasses FreeLLMAPI's routing and failover. If NVIDIA is down, the backup agent is
  down; the primary `engineer` is unaffected.
- `reasoning_effort: high` is the full mode, but it is not a target: the model may close the trace
  earlier. `-1` removes the cap, it does not force the maximum. The prompt has to demand depth.
- The backup agent uses `temperature: 1.0` and `top_p: 0.95`. That follows the model card and adds
  exploration variance, but it is not a correctness guarantee; lower it if code quality degrades.

---

## ADR-011 — Agent image: Debian bookworm-slim, Node 24, tini

**Status:** Accepted.

**Context:**
The image used `node:22-slim`, which is Debian 12 slim plus a pre-installed `node` user on uid 1000.
That forced the `userdel`/`useradd` workaround in ADR-004, and OpenCode was installed on top of a base
we did not control. The agent also had no build toolchain, no init process, and carried an unused
`ttyd` binary.

**Decision:**
- Build from `debian:bookworm-slim` directly.
- Install the latest patch of Node.js 24 LTS from the official tarball, checksum-verified at build time.
- Keep OpenCode intentionally unpinned: `npm install -g @opencode/cli@latest`. It updates only on
  `./hydra rebuild` (`--no-cache`); rollback is a manual Dockerfile edit or `git revert`.
- Remove `ttyd`; it was never started.
- Use `tini -s` as PID 1; the entrypoint still `exec`s the backend.
- Ship a build toolchain (`build-essential`, `cmake`, autotools, Python headers, `jq`, `unzip`,
  network diagnostics, `shellcheck`, `sqlite3`, `git-lfs`) so the agent does not fail on common
  native builds.
- Run as uid/gid 1000. Passwordless `sudo` is limited to `apt`/`dpkg`, so the agent can install
  system packages without a general root shell.
- Drop all capabilities, then add back Docker's default set. `no-new-privileges` is off because it
  blocks setuid `sudo`.

**Consequences:**
- The image is larger and the toolchain has to be maintained; that is the cost of a usable dev box.
- Node patches move only on a no-cache rebuild. OpenCode can break on any rebuild; the operator
  accepts manual rollback.
- `tini` makes the agent a child of PID 1 rather than PID 1 itself; the agent seam contract reflects
  this.
- `sudo` is limited to `apt`/`dpkg`. Package maintainer scripts run as root, so this is convenience,
  not a security boundary: the agent can effectively gain root inside the container. That is accepted
  because the container has no host access beyond the declared mounts, no Docker socket, and only
  Docker's default capability set.
- Programs that refuse to run as root still work normally: the agent is uid 1000 unless it explicitly
  invokes `sudo` for package management.

**Amendment (2026-12):** The base image no longer installs OpenCode. The OpenCode backend image
(`docker/agents/opencode/Dockerfile`) installs it on top; the rest of this ADR still applies to the
base. See ADR-012.

---

## ADR-012 — One image per agent backend on a shared base

**Status:** Accepted.

**Context:**
`hydra` was a thin wrapper, but the agent backend had already leaked into shared infrastructure:
`hydra` hardcoded `--profile opencode`, `compose/agents.yaml` carried OpenCode environment, state
volume, and healthcheck, and the Dockerfile installed only OpenCode. Adding another backend meant
editing the wrapper, the common compose service, and the only Dockerfile.

Two alternatives were rejected:

- **One image with `ARG AGENT_BACKEND` and conditional `RUN` steps.** The image contents would vary
  by build argument, cache behavior would be hard to reason about, and each backend would still be
  coupled to the shared Dockerfile.
- **Separate Compose services per backend.** That breaks the single `agent` service name used by
  `logs`, `exec`, and the runtime contract, and reintroduces a second selector next to
  `AGENT_BACKEND`.

**Decision:**
Each backend is a separate image built from its own Dockerfile on top of the shared
`hydr4-agent-base:latest` image:

- `docker/agents/base/` — OS, Node, Git, `gh`, `tini`, user, entrypoint, `/agent/backends/`;
- `docker/agents/<name>/` — one backend CLI and one `backend.sh`;
- `compose/agents.yaml` — the common runtime contract and the single `agent` service;
- `compose/backends/<name>.yaml` — fixed image tag, build context, backend environment, state volume;
- `compose.yaml` — merges the common service with the fragment selected by `AGENT_BACKEND`;
- `hydra` — builds the base before the selected backend, and supports `build`, `run`, `rebuild`, and
  `status` with an optional backend name.

Only one backend runs at a time. All images can be built in advance with `./hydra build all`.

**Consequences:**
- `hydra` contains no backend names; it discovers backends from `docker/agents/*/` and
  `compose/backends/*.yaml`.
- Adding a backend requires a Dockerfile, a `backend.sh`, a compose fragment, and optionally a config
  directory. It does not require editing the wrapper, the common service, or the gateway.
- `hydra rebuild <name>` rebuilds the shared base with `--no-cache` as well, so a base change
  propagates. `./hydra build all` builds every backend image without starting anything.
- Old backend images remain on disk until pruned; tags are stable (`hydr4-agent-<name>:latest`).
- `docker compose` used directly requires the base image to exist. `./hydra` is the supported entry
  point because it builds the base first.
- The runtime contract is defined in `docs/contracts/agent-seam.md` v4.0 and checked by
  `./hydra check`.

---

## ADR-013 — DSH backend: pinned preview, loopback plus socat

**Status:** Accepted.

**Context:**
DeepSeek Harness (`@deepseek-ai/dsh`) is a developer preview. Its `web` server:

- rejects wildcard bind addresses by design (`--host 0.0.0.0` exits non-zero) and accepts one
  concrete local address;
- has no `/global/health` route;
- authenticates browsers with a per-process launch token in the URL, then a signed cookie.

The agent container is attached to `hydr4-agent-net` and publishes `127.0.0.1:4096` (it previously
also joined `traefik-net`, removed by ADR-015). Binding DSH to one concrete interface would make it
unreachable on the container network or the published host port. Forcing the shared
`/global/health` route would require a custom HTTP/WebSocket proxy.

**Decision:**
- Pin `@deepseek-ai/dsh@0.3.0-rc.2` in its image. Preview releases may change the profile format,
  CLI flags, or Node engine range; bumping is a deliberate change, unlike OpenCode's `latest`.
- Keep DSH on `127.0.0.1:3080` and forward the contract port with `socat`:
  `0.0.0.0:4096 -> 127.0.0.1:3080`. This covers the container network and the published host
  loopback port.
- Override the healthcheck in `compose/backends/dsh.yaml`: the root must answer any 2xx-4xx. DSH has
  no health route, so the container health status is the contract; this is the escape hatch already
  allowed by the seam contract.
- Store `DSH_HOME` at `/home/agent/.config/dsh`, inside the existing
  `~/hydr4-data/agent/config` mount, so no extra host directory is needed and switching backends
  preserves sessions.
- Supply the gateway provider through the deployment-owned home patch
  (`configs/backends/dsh/cordis.patch.yml`, copied to `$DSH_HOME/cordis.patch.yml`). UI changes go
  to the profile patch and are not overwritten.
- Print the launch URL in the normal logs; `scripts/hydra/check.sh` probes the published port 4096
  over loopback instead of `/global/health` so it stays backend-agnostic.
- Default the DSH public URL and trusted host to the direct loopback URL; allow override with
  `DSH_PUBLIC_URL` / `DSH_TRUSTED_HOST` when a host-level reverse proxy provides a hostname.

**Consequences:**
- DSH's token changes on every restart. Existing browser cookies survive because the signing key is
  in `DSH_HOME`; a new browser needs `./hydra logs agent | grep 'dsh web:'`.
- The `socat` process is a child of the backend process; if it dies, the healthcheck marks the
  container unhealthy. No supervisor is added.
- The contract is now v4.0: port 4096 is fixed; `/global/health` is the default health route, and a
  backend may override its healthcheck when its server cannot serve it.

---

## ADR-014 — Workspace stays mounted at /workspace

**Status:** Accepted.

**Context:**
DSH's Web UI starts its directory picker in `$HOME`, and a fresh home has no selected workspace. A
tempting fix is to mount the host workspace at `/home/agent/workspace` (or add a symlink) so it is
closer to the picker. Agent backends do not share a single workspace lookup directory: CLI agents
use the process cwd, while web UIs may browse from `$HOME`. DSH uses the invoking directory as its
default filesystem location but persists the chosen workspace by canonical absolute path in
`DSH_HOME`.

**Decision:**
- Keep one canonical workspace bind mount at `/workspace`, declared once in `compose/agents.yaml`.
- Start every backend with `/workspace` as cwd; the base image sets `WORKDIR /workspace`, and DSH's
  backend script also `cd`s there explicitly.
- Keep `$HOME` for agent config, credentials, and tool state. Do not add a second mount at
  `/home/agent/workspace`; if a shortcut is ever needed, a symlink to `/workspace` is enough, since
  DSH canonicalizes it back to `/workspace`.

**Consequences:**
- OpenCode and DSH refer to the same files by the same path, so switching backends does not split
  session/workspace history.
- DSH needs one first-use selection of `/workspace`; the choice persists in the config volume.
- Moving the mount later would strand existing session headers and workspace records, which store
  absolute paths. Treat `/workspace` as part of the persistent contract.

---

## ADR-015 — Loopback-only host access; ingress is host-owned

**Status:** Accepted.

**Context:**
`hydr4-agent` and `hydr4-gateway` used to join an external `traefik-net` network and declare
`traefik.*` labels so the host Traefik could route to them by container name (ADR-006). Those labels
were inert under the host's file provider, the external network was a hard prerequisite even when no
ingress was used, and the project could not start on a host without that pre-created network.

**Decision:**
- The project owns one Docker network, `hydr4-agent-net`, for agent <-> gateway traffic.
- Host access is loopback-only: `compose/agents.yaml` publishes `127.0.0.1:4096:4096` and
  `compose/gateway.yaml` publishes `127.0.0.1:3001:3001`. These bindings are the supported host
  access path and part of the contracts.
- No external Docker network is required. The project does not join `traefik-net`, declares no
  `traefik.*` labels, and does not depend on any reverse proxy.
- A host that wants named URLs runs its own ingress in front of the loopback ports; it must be able
  to reach host loopback (native process or host-network container), and its routes are host
  configuration.
- DSH's public URL and trusted host default to the direct loopback URL and can be overridden with
  `DSH_PUBLIC_URL` / `DSH_TRUSTED_HOST` when a host proxy provides a name.
- `./hydra check` no longer checks host ingress; it verifies the containers and the direct loopback
  ports.

**Consequences:**
- Standalone `docker compose up` works on any Docker host without provisioning an external network.
- The host contracts (`agent-seam.md` v4.0, `gateway.md` v3.0, `host.md` v3.0) describe loopback
  publication as the supported path.
- The roadmap items for a configurable agent port and for removing host port publishing are
  removed: fixed loopback ports are now the project's host interface.
- The `traefik-net`/label coupling in ADR-006 is superseded for this repository; Traefik remains a
  host concern.
