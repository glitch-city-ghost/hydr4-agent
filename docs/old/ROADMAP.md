# hydr4-agent Roadmap & Deferred Work

This file tracks the architectural improvements we have deliberately deferred.

Legend: **Pending** — not started. **In Progress** — partially done. **Done** — completed,
kept here for history.

## 🚀 Upcoming & Deferred Work

### 1. Implement Agent Seam (AGENT_BACKEND)
- **Status:** Done (2026-12).
- **Context:** each backend is a separate image built on `hydr4-agent-base`; `compose/backends/<name>.yaml` is selected by `AGENT_BACKEND`. `hydra run/rebuild <name>` switches backends without editing shared files. The `opencode` and `dsh` backends are implemented.
- **Contract:** `docs/contracts/agent-seam.md` v4.0. See ADR-012 and ADR-013.

### 2. Monitoring and Observability
- **Status:** Pending
- **Context:** We only have Docker logs and the gateway dashboard.
- **Goal:** Deploy Prometheus + Grafana for LLM latency and token metrics.

### 3. Portable egress proxy address
- **Status:** Done (2026-12).
- **Context:** `UPSTREAM_PROXY` is a host-specific value. On WSL2 it resolves to a host address, because mihomo runs natively outside Docker.
- **Goal:** keep the address out of every tracked file. It lives in the gitignored `.env`. `.env.example` documents the shape, and scripts read it from the environment instead of hardcoding a copy.
- **Depends on:** mihomo staying outside Docker (a `l3rn4-nix` decision). It has no DNS name inside Docker, so `UPSTREAM_PROXY` can never use one.
