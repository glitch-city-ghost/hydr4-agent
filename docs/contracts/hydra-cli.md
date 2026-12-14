# Hydra CLI Contract

**Version:** 0.1 (draft)
**Status:** Proposed — target behavior, not yet implemented
**Scope:** Backend selection, command behavior, outputs, and failure modes of `./hydra`.

This document defines how the CLI should behave. It is allowed to differ from the current
implementation; the differences are listed at the end as an implementation plan.

For the container and backend-image interface, see `agent-seam.md`. For host prerequisites and
secrets, see `host.md`.

## 1. Model

Three different things are called "backend" in everyday speech. Keep them separate:

| Term | Meaning |
|---|---|
| Backend | One agent implementation (`opencode`, `dsh`, ...), discovered from `docker/agents/<name>/` and `compose/backends/<name>.yaml`. |
| Default backend | The backend named by `AGENT_BACKEND` in `.env`. Used when nothing more specific selects a backend. |
| Current backend | The backend recorded in the existing `hydr4-agent` container's `org.hydr4.backend` label. Observed state, not configuration. |

Only one backend runs at a time. Images are per-backend and fixed-tag
(`hydr4-agent-<name>:latest`); a backend is never selected by a Docker build argument.

## 2. One selector: `AGENT_BACKEND`

`AGENT_BACKEND` is the single backend selector at every layer:

1. `.env` holds the default: `AGENT_BACKEND=opencode`.
2. `hydra` resolves the backend for the command and exports `AGENT_BACKEND` before invoking
   Compose.
3. `compose.yaml` includes exactly one fragment: `compose/backends/${AGENT_BACKEND}.yaml`.
4. `compose/agents.yaml` passes `AGENT_BACKEND` into the container and writes it to the
   `org.hydr4.backend` label.
5. The base entrypoint runs `/agent/backends/${AGENT_BACKEND}.sh`.

There is no `AGENT_DEFAULT` variable and no second selector. The `.env` value is the default for a
fresh stack; the running container's label is the current backend. A separate default variable would
duplicate `AGENT_BACKEND` and break direct Compose interpolation without adding behavior.

`docker compose` called directly also reads `AGENT_BACKEND` from `.env`. `./hydra` is the supported
entry point because it resolves the selector and builds missing base images.

## 3. Resolution precedence

For every command that acts on a single backend:

| Priority | Source | Example | Meaning |
|---|---|---|---|
| 1 | CLI argument | `./hydra run dsh` | Explicit one-command request; also switches the stack. |
| 2 | Process environment | `AGENT_BACKEND=dsh ./hydra restart` | Explicit override for this invocation. |
| 3 | Existing container | `org.hydr4.backend` on `hydr4-agent` | Keep the current stack; works even when the container is stopped. |
| 4 | `.env` | `AGENT_BACKEND=opencode` | Default for a fresh stack. |
| 5 | None | — | Error listing available backends and how to select one. |

The key rule: **an explicit choice wins over the current stack; the current stack wins over the
`.env` default.** Starting or restarting a stack without a name must not silently switch it to the
`.env` backend. To switch, pass a backend name or set `AGENT_BACKEND` in the environment.

`build all` and `rebuild all` do not resolve a single backend. `web` and `help` do not need one.

## 4. Commands

| Command | Target | Build | Start / recreate | Auto check |
|---|---|---|---|---|
| `run [backend]` / `start [backend]` | resolved | build base + backend if missing | `up -d --wait --remove-orphans` | yes |
| `restart [backend]` | resolved | never; error if image is missing | `up -d --force-recreate --wait --remove-orphans` | yes |
| `rebuild [backend]` | resolved | base + backend, `--no-cache` | pull gateway, then `up -d --force-recreate --wait --remove-orphans` | yes |
| `rebuild all` | every backend | base + all backends, `--no-cache` | no | no |
| `build [backend]` | resolved | base + backend (Docker cache) | no | no |
| `build all` | every backend | base + all backends (Docker cache) | no | no |
| `stop` | resolved | no | `down --remove-orphans` | no |
| `status` | best effort | no | no | no |
| `logs [svc]` | resolved | no | no (attach to logs) | no |
| `check [backend]` | resolved | no | no | this is the check |
| `cli [backend]` | resolved | no | `exec agent bash` | no |
| `web` | none | no | no | no |
| `help` | none | no | no | no |

### 4.1 `run` / `start`

- Resolve the backend.
- Build the base image if missing, then the backend image if missing.
- Start the stack with `up -d --wait --remove-orphans`; Compose healthchecks are the readiness gate.
- Print the common summary and run the shallow check automatically.
- If the check fails, the command exits non-zero; containers stay up so the operator can inspect them.

### 4.2 `restart`

- Resolve the backend.
- Do not build. If the image is missing, fail with a message pointing at `./hydra run <backend>` or
  `./hydra build <backend>`.
- Recreate the containers with `up -d --force-recreate --wait --remove-orphans`.
- Print the same summary as `run` and run the shallow check.

### 4.3 `build`

- `build <backend>` / `build` (resolved): build the shared base and that backend with Docker cache,
  do not start, do not check.
- `build all`: build the shared base and every discovered backend, do not start, do not check.

### 4.4 `rebuild`

- `rebuild <backend>` / `rebuild` (resolved): rebuild base and backend with `--no-cache`, pull the
  gateway image, recreate the stack, print the summary, run the check.
- `rebuild all`: rebuild base and every backend with `--no-cache`, do not start, do not check.

### 4.5 `stop`

- Resolve the backend for the current stack.
- Stop and remove the stack (`down --remove-orphans`).
- If there is no container and no resolvable backend, print `No stack is running.` and exit 0.
  `stop` is idempotent.

### 4.6 `status`

- Read-only and always informational; it does not require a backend to be selected and never builds.
- Report the current backend from the `hydr4-agent` label, or `none (not created)`.
- Report the default from environment/`.env`, or `unset`.
- Report the current commit and whether the working tree is dirty.
- List `hydr4-agent-*` images.
- Include `docker compose ps --all` only when a backend is resolvable.

### 4.7 `logs`

- Args are Compose service names, not backend names.
- Resolve the backend for the current stack so the correct fragment is loaded.
- If no stack exists, fail clearly: `No stack is running.`
- Otherwise run `docker compose logs -f --tail=100 "$@"`.

### 4.8 `check`

- Resolve the backend using the same precedence (argument > environment > current container > `.env`).
- Read-only and token-free: no model-provider calls, no images built, no containers changed.
- Checks compose config, container health, backend label and container `AGENT_BACKEND`, HTTP
  reachability on port 4096, exactly one backend script, gateway, gateway model list, DNS from the
  agent, and Traefik ingress.
- Exit 0 when everything passes; exit 1 on any failure or pending check.

### 4.9 `cli`

- Resolve the backend for the current stack (optional argument may select another).
- If no stack exists, fail clearly: `No stack is running.`
- Open `docker compose exec agent bash`.

### 4.10 `web` / `help`

- `web` prints the canonical Agent UI URL (`http://agent.localhost`) and the direct fallback
  (`http://localhost:4096`). It does not inspect the backend; DSH token URLs stay in the logs.
- `help` prints usage, command descriptions, selection precedence, and available backends.

## 5. Composition

Commands are thin compositions of shared steps. No command should reimplement another.

The shared steps are shell functions in the Hydra library, not user-facing scripts. A command
script parses its own arguments, calls the steps in order, and exits; it does not `exec` another
command script. That keeps output, flags, and exit codes under the calling command's control and
avoids resolving the backend or printing the summary twice.

| Primitive (function) | Behavior |
|---|---|
| `resolve_backend [arg]` | Apply the precedence from §3 and validate the backend files. |
| `build_images X [--no-cache]` | Build the shared base and backend X. Docker cache unless `--no-cache`. |
| `build_all [--no-cache]` | Build the shared base and every discovered backend. |
| `ensure_images X` | `build_images X` only if the base or backend X image is missing. |
| `require_image X` | Fail with a hint if backend X's image is missing. Never builds. |
| `start_stack X [--force-recreate]` | `compose up -d --wait --remove-orphans`; add `--force-recreate` when requested. |
| `pull_gateway` | `compose pull --ignore-pull-failures gateway`. |
| `finish X` | Print the common summary and run the shallow check for X. |

| Command | Composition |
|---|---|
| `build X` | `build_images X` |
| `build all` | `build_all` |
| `run X` / `start X` | `ensure_images X` → `start_stack X` → `finish X` |
| `restart X` | `require_image X` → `start_stack X --force-recreate` → `finish X` |
| `rebuild X` | `build_images X --no-cache` → `pull_gateway` → `start_stack X --force-recreate` → `finish X` |
| `rebuild all` | `build_all --no-cache` |
| `stop` | `compose down --remove-orphans` |
| `check` | read-only checks |

`rebuild X` is therefore `build X` with `--no-cache`, followed by a forced start and the standard
finish (summary + check), plus a gateway refresh. `build` is the image-building primitive and
deliberately does not touch running containers. `rebuild all` is build-only because only one backend
can run at a time; it refreshes every image and leaves the current stack alone.

## 6. Missing images and missing selection

No image is built until a command that needs it runs. Never hardcode a fallback backend in `hydra`.

| State | `run` / `start` | `restart` | `build` | `rebuild` |
|---|---|---|---|---|
| No arg/env/container/`.env` | error with available backends | error with available backends | error for one backend; `build all` works | error for one backend; `rebuild all` works |
| Selection via env/`.env`, no images | build base + backend, start, check | error: image missing; point at `run`/`build` | build base + backend, no start | build base + backend, start, check |
| Existing container label, image missing | build base + backend, start, check | error: image missing | build base + backend, no start | build base + backend, start, check |

`stop` and `status` do not require an image. `check`, `logs`, and `cli` fail when there is no stack.

## 7. Output and exits

- `run`, `start`, `restart`, and per-backend `rebuild` print the same summary:

  ```text
  Done.
  • Agent UI:   http://agent.localhost
  • Gateway UI: http://api.localhost
  • Backend:    <name>

  Running health check...
  <check output>
  ```

- `build` and `rebuild all` print their own progress and do not print the start summary or check.
- Failing `check` after a successful start makes the start command exit non-zero. The containers
  remain running.
- Errors go to stderr; normal progress goes to stdout.

## 8. Invariants

- `hydra` is a thin Docker Compose wrapper. It does not touch Git, data, or secrets.
- `hydra` contains no backend names; available backends are discovered from
  `docker/agents/<name>/` and `compose/backends/<name>.yaml`.
- Images are fixed per backend (`hydr4-agent-<name>:latest`); no `ARG AGENT_BACKEND`.
- One backend runs at a time; switching replaces the single `hydr4-agent` container.
- The workspace mount is the canonical `/workspace` for every backend (see ADR-014).
- `AGENT_BACKEND` remains the single selector; there is no second backend variable.

## 9. Diagrams

Mermaid renders in GitHub, GitLab, and most Markdown previews. The ASCII block is the same model
for terminals and plain editors.

### 9.1 Quick reference (ASCII)

```text
./hydra <command> [backend]
  |
  +-- build all / rebuild all / web / help
  |     -> no single-backend resolution; run the command directly
  |
  +-- every other command
        -> resolve backend:
           CLI argument > process env AGENT_BACKEND
             > existing hydr4-agent label > .env AGENT_BACKEND
             > error with available backends
        |
        +-- run / start
        |     build base/backend if missing
        |     compose up -d --wait --remove-orphans
        |     summary -> shallow check
        |
        +-- restart
        |     image must exist (no build)
        |     compose up -d --force-recreate --wait --remove-orphans
        |     summary -> shallow check
        |
        +-- rebuild <backend>
        |     build base + backend --no-cache
        |     compose pull gateway
        |     compose up -d --force-recreate --wait --remove-orphans
        |     summary -> shallow check
        |
        +-- build [backend] / rebuild all
        |     build only; no start, no check
        |
        +-- stop
        |     no stack -> "No stack is running.", exit 0
        |     otherwise compose down --remove-orphans
        |
        +-- status
        |     read-only report; exit 0 even with no stack
        |
        +-- logs / cli
        |     no stack -> "No stack is running.", exit 1
        |     otherwise compose logs / compose exec
        |
        +-- check
              read-only checks; exit 0 pass, 1 fail or pending
```

### 9.2 Backend resolution flowchart

```mermaid
flowchart TD
    START["hydra command with optional backend"] --> NEED{"Needs one backend?"}
    NEED -->|No, build all, rebuild all, web, help| DIRECT["Run command directly"]
    NEED -->|Yes| ARG{"Backend argument?"}
    ARG -->|Yes| C1["Candidate = argument"]
    ARG -->|No| ENV{"AGENT_BACKEND in process env?"}
    ENV -->|Yes| C2["Candidate = env value"]
    ENV -->|No| CUR{"hydr4-agent exists with backend label?"}
    CUR -->|Yes| C3["Candidate = org.hydr4.backend label"]
    CUR -->|No| DOT{"AGENT_BACKEND in .env?"}
    DOT -->|Yes| C4["Candidate = .env value"]
    DOT -->|No| ERR["Error: list available backends<br/>exit 1"]
    C1 --> VALID{"Dockerfile, backend.sh and<br/>compose fragment exist?"}
    C2 --> VALID
    C3 --> VALID
    C4 --> VALID
    VALID -->|No| ERR2["Error: unknown backend<br/>list available, exit 1"]
    VALID -->|Yes| EXPORT["Export AGENT_BACKEND<br/>and run command"]
```

### 9.3 Start, restart, rebuild, build flowchart

```mermaid
flowchart TD
    RES["Resolved backend X"] --> CMD{"Command"}
    CMD -->|run or start| HAS{"hydr4-agent-X image exists?"}
    HAS -->|No| BASE{"Base image exists?"}
    BASE -->|No| BB["Build base"]
    BASE -->|Yes| BI["Build backend X"]
    BB --> BI
    BI --> UP["compose up -d --wait --remove-orphans"]
    HAS -->|Yes| UP
    UP --> PRINT["Print summary"]

    CMD -->|restart| RHAS{"hydr4-agent-X image exists?"}
    RHAS -->|No| RERR["Error: image missing<br/>hint run/build, exit 1"]
    RHAS -->|Yes| RUP["compose up -d --force-recreate --wait --remove-orphans"]
    RUP --> PRINT

    CMD -->|rebuild X| RB["Build base + X --no-cache"]
    RB --> PULL["compose pull gateway"]
    PULL --> RUP2["compose up -d --force-recreate --wait --remove-orphans"]
    RUP2 --> PRINT

    PRINT --> CHK["Run shallow check X"]
    CHK --> EXITOK{"Check exit 0?"}
    EXITOK -->|Yes| ZERO["exit 0"]
    EXITOK -->|No| ONE["exit 1<br/>containers stay up"]

    CMD -->|build X| BLD["Build base + X"]
    BLD --> NOSTART["exit 0, no start, no check"]

    CMD -->|build all or rebuild all| ALL["Build base + every backend<br/>--no-cache for rebuild all"]
    ALL --> NOSTART
```

### 9.4 Current-stack commands flowchart

```mermaid
flowchart TD
    START["hydra command"] --> CMD{"Command"}
    CMD -->|status| STAT["Best-effort read-only report:<br/>running label, default, commit, tree, images<br/>exit 0"]
    CMD -->|stop, logs, cli or check| RES["Resolve backend X<br/>(argument > env > container > .env)"]

    RES -->|stop| ST{"Container exists or<br/>backend resolvable?"}
    ST -->|No| STNO["Print No stack is running.<br/>exit 0"]
    ST -->|Yes| STDO["compose down --remove-orphans<br/>exit 0"]

    RES -->|logs| LOG{"Stack exists?"}
    LOG -->|No| LOGNO["Error: No stack is running.<br/>exit 1"]
    LOG -->|Yes| LOGDO["compose logs -f --tail=100 args"]

    RES -->|cli| CLI{"Stack exists?"}
    CLI -->|No| CLINO["Error: No stack is running.<br/>exit 1"]
    CLI -->|Yes| CLIDO["compose exec agent bash"]

    RES -->|check| CHK["Read-only checks<br/>exit 0 pass or 1 fail/pending"]
```

### 9.5 Stack lifecycle state diagram

```mermaid
stateDiagram-v2
    [*] --> NoContainer
    NoContainer: No hydr4-agent container
    NoContainer --> Running: run/start (build images if missing)
    NoContainer --> Running: restart (image must exist)
    NoContainer --> Running: rebuild backend
    NoContainer --> NoContainer: stop (no-op)
    NoContainer --> NoContainer: build (images only)

    Running: Running container, label records backend
    Running --> Running: run/start same backend (build if missing)
    Running --> Running: restart (no build)
    Running --> Running: build backend (no restart)
    Running --> Switching: run/start another backend
    Running --> Rebuilding: rebuild backend
    Running --> NoContainer: stop (down)
    Running --> Stopped: docker stop (external)
    Running --> Checking: automatic after start/restart/rebuild

    Stopped --> Running: run/start/restart
    Stopped --> NoContainer: stop (down)

    Switching --> Running: up --wait + check
    Rebuilding --> Running: build + up --wait + check
    Checking --> Running: check pass or fail, containers stay up
```

## 10. Implementation plan

Gaps between the current implementation and this design:

- Factor the shared steps (`build_images`, `start_stack`, `finish`, `require_image`, `pull_gateway`)
  and make `run`/`start`/`restart`/`rebuild` compose them instead of repeating the sequence.
- Collapse `select_backend` and `select_current_backend` into one resolver with precedence
  `argument > environment > existing container label > .env`, and use it for all single-backend
  commands (`run`, `start`, `restart`, `build`, `rebuild`, `stop`, `logs`, `status`, `check`, `cli`).
- Give `scripts/hydra/check.sh` the same precedence order (currently the current container is checked
  before the environment).
- Use the unified resolver in `rebuild.sh` (currently it uses the selection resolver, so `rebuild`
  without a name can switch away from the running backend).
- Make `restart` stop building: fail with a hint when the image is missing instead of calling
  `ensure_backend_image`.
- Make `stop` idempotent when no stack exists; make `status` best-effort without a selected backend
  and report the default backend; make `logs` and `cli` report a clear `No stack is running.` error.
- Keep the automatic check after `run`/`start`/`restart`/per-backend `rebuild`; keep the summary
  identical across those commands.
- Align `web.sh` with the canonical URL output (`agent.localhost` plus the direct host fallback).
- Update `help`, `README.md`, `WTF_EVERYTHING_BROKE_DOWN_HELP.md`, and `agent-seam.md` to match.
- Add a fake-`docker` test matrix for resolution precedence and the missing-image/missing-selection
  states.
