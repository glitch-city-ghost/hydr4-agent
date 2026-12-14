# Hydra CLI Contract

**Version:** 0.2 (draft)
**Status:** Proposed — target behavior, not yet implemented
**Scope:** Backend selection, atomic operations, command compositions, and failure modes of `./hydra`.

For backend images and the container interface see `agent-seam.md`; for host setup see `host.md`.

## 1. Terms

| Term | Meaning |
|---|---|
| Backend | One agent implementation (`opencode`, `dsh`, ...), discovered from `docker/agents/<name>/` and `compose/backends/<name>.yaml`. |
| Default backend | `AGENT_BACKEND` in `.env`: used when nothing more specific selects a backend. |
| Current backend | `org.hydr4.backend` label on the existing `hydr4-agent` container. Observed state, not config. |

Only one backend runs at a time. Images are fixed per backend (`hydr4-agent-<name>:latest`); no
Docker build argument selects a backend.

## 2. Selector and precedence

`AGENT_BACKEND` is the single selector at every layer:

- `.env`: default (`AGENT_BACKEND=opencode`);
- `hydra`: resolved value exported before invoking Compose;
- `compose.yaml`: includes `compose/backends/${AGENT_BACKEND}.yaml`;
- `compose/agents.yaml`: passes `AGENT_BACKEND` into the container and writes `org.hydr4.backend`;
- base entrypoint: runs `/agent/backends/${AGENT_BACKEND}.sh`.

There is no `AGENT_DEFAULT` and no second selector: the `.env` value is the default, the container
label is the current backend.

Resolution for a single-backend command, highest first:

1. CLI argument (`./hydra run dsh`)
2. process environment (`AGENT_BACKEND=dsh ./hydra restart`)
3. existing `hydr4-agent` container label
4. `.env` `AGENT_BACKEND`
5. none: error listing available backends and how to select one

Explicit choice > current stack > `.env` default. `run`/`start` without a name keep the current
stack; to switch, pass a name or set `AGENT_BACKEND` in the environment. `build all` and `rebuild all`
do not resolve a single backend; `web` and `help` need none.

## 3. Atomic operations

These are shell functions in the Hydra library, not user-facing command scripts. Command scripts parse
their arguments, call these functions in order, and exit; they do not `exec` another command script.

### 3.1 State and selection

| Function | Behavior |
|---|---|
| `available_backends` | List discovered backends (sorted, newline-separated). |
| `current_backend` | Print the `org.hydr4.backend` label of an existing `hydr4-agent`; empty if none. |
| `stack_exists` | Exit 0 if the `hydr4-agent` container exists (running or stopped). |
| `image_exists X` | Exit 0 if `hydr4-agent-X:latest` exists. |
| `resolve_backend [X]` | Apply §2, validate the backend files, export `AGENT_BACKEND`. |

### 3.2 Images

| Function | Behavior |
|---|---|
| `build_base [--no-cache]` | Build `hydr4-agent-base:latest`. |
| `build_backend X [--no-cache]` | Build `hydr4-agent-X:latest`. |
| `ensure_images X` | Build the base if missing, then backend X if missing. |
| `require_image X` | Fail with a hint when backend X's image is missing; never builds. |

### 3.3 Stack

| Function | Behavior |
|---|---|
| `pull_gateway` | `docker compose pull --ignore-pull-failures gateway`. |
| `start_stack X [--force-recreate]` | `docker compose up -d --wait --remove-orphans`; add `--force-recreate` when requested. |
| `stop_stack X` | `docker compose down --remove-orphans`. |

### 3.4 Finish

| Function | Behavior |
|---|---|
| `print_summary X` | Print `Done`, Agent UI, Gateway UI, Backend. |
| `run_check X` | Run `scripts/hydra/check.sh X`; propagate its exit code. |
| `finish X` | `print_summary X` then `run_check X`. |

Leaf commands (`status`, `logs`, `cli`, `web`, `help`) are thin wrappers; `status`, `web`, and `help`
do not need a resolved backend.

## 4. Command compositions

| Command | Composition |
|---|---|
| `build X` | `resolve_backend X` → `build_base` → `build_backend X` |
| `build all` | `build_base` → `build_backend` for every backend |
| `run [X]` / `start [X]` | `resolve_backend X` → `ensure_images X` → `start_stack X` → `finish X` |
| `restart [X]` | `resolve_backend X` → `require_image X` → `start_stack X --force-recreate` → `finish X` |
| `rebuild X` | `resolve_backend X` → `build_base --no-cache` → `build_backend X --no-cache` → `pull_gateway` → `start_stack X --force-recreate` → `finish X` |
| `rebuild all` | `build_base --no-cache` → `build_backend` for every backend |
| `stop` | `resolve_backend` (or no-op if no stack) → `stop_stack` |
| `check [X]` | `resolve_backend X` → `run_check X` |
| `logs [svc...]` | `resolve_backend` → `compose logs -f --tail=100 "$@"` |
| `cli [X]` | `resolve_backend X` → `compose exec agent bash` |
| `status` | read-only report: running label, default, commit, working tree, images |
| `web` | print `http://agent.localhost` and `http://localhost:4096` |
| `help` | usage, selection precedence, available backends |

`rebuild X` is `build X --no-cache` + `start` + `finish`, plus `pull_gateway`. `build` is build-only
and never touches runtime containers. `rebuild all` is build-only because only one backend can run at
a time. No separate `stop`/`clean` runs inside `rebuild`: `start_stack --force-recreate` replaces the
containers without taking down the gateway or network, and `--no-cache` rebuilds images without
touching volumes or data.

## 5. Missing state, outputs, exits

| State | `run` / `start` | `restart` | `build` | `rebuild` |
|---|---|---|---|---|
| No arg/env/container/`.env` | error + available backends | error + available backends | error for one backend; `build all` works | error for one backend; `rebuild all` works |
| Selected via env/`.env`, no images | build base + backend, start, check | error: image missing, hint run/build | build, no start | build, start, check |
| Existing container label, image missing | build, start, check | error: image missing | build, no start | build, start, check |

- `stop`: idempotent; no stack → `No stack is running.`, exit 0.
- `status`: read-only, exit 0 even with no stack.
- `logs`, `cli`: no stack → `No stack is running.`, exit 1.
- `check`: read-only, token-free; exit 0 pass, 1 fail or pending.
- `run`, `start`, `restart`, per-backend `rebuild` print:

  ```text
  Done.
  • Agent UI:   http://agent.localhost
  • Gateway UI: http://api.localhost
  • Backend:    <name>

  Running health check...
  <check output>
  ```

- If the auto-check fails, the start command exits non-zero; containers stay up.
- `build`, `build all`, `rebuild all` do not start and do not run check.
- Errors go to stderr; progress goes to stdout.

## 6. Diagrams

### Backend resolution

```mermaid
flowchart TD
    A["hydra command"] --> B{"Needs one backend?"}
    B -->|No, build all / rebuild all / web / help| D["Run directly"]
    B -->|Yes| C{"CLI argument?"}
    C -->|Yes| R["Use argument"]
    C -->|No| E{"AGENT_BACKEND in env?"}
    E -->|Yes| R2["Use env value"]
    E -->|No| F{"hydr4-agent label exists?"}
    F -->|Yes| R3["Use container label"]
    F -->|No| G{"AGENT_BACKEND in .env?"}
    G -->|Yes| R4["Use .env value"]
    G -->|No| X["Error: list available backends, exit 1"]
    R --> V{"Backend files valid?"}
    R2 --> V
    R3 --> V
    R4 --> V
    V -->|No| Y["Error: unknown backend, exit 1"]
    V -->|Yes| Z["Export AGENT_BACKEND and run command"]
```

### Composition

```text
build X      = resolve → build_base → build_backend X
build all    = build_base → build_backend each

run/start X  = resolve → ensure_images X → start_stack X → finish X
restart X    = resolve → require_image X → start_stack X --force-recreate → finish X
rebuild X    = resolve → build_base --no-cache → build_backend X --no-cache
               → pull_gateway → start_stack X --force-recreate → finish X

rebuild all  = build_base --no-cache → build_backend each --no-cache
stop         = resolve (or no-op) → stop_stack X
check X      = resolve → run_check X
```

## 7. Invariants and implementation plan

- `hydra` is a thin Docker Compose wrapper: no Git/data/secret changes, no backend names in code;
  backends are discovered from `docker/agents/<name>/` and `compose/backends/<name>.yaml`.
- One backend runs at a time; images are fixed per backend (`hydr4-agent-<name>:latest`).
- Workspace mount is `/workspace` for every backend (ADR-014).
- Implement the atomic functions in `scripts/hydra/common.sh` (or split `steps.sh` if it grows);
  command scripts become thin compositions.
- Unify resolution: remove `select_current_backend`, use `resolve_backend` everywhere, and give
  `scripts/hydra/check.sh` the same precedence.
- `restart` uses `require_image` (no build); `stop` is idempotent; `status`, `logs`, `cli` and `web`
  follow §5; `pull_gateway` stays in `rebuild X` unless moved to its own command.
- Add a fake-`docker` test matrix for resolution, missing image, missing selection, and stop/status.
