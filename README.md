<div align="center">

# ⚡ hydr4-agent ⚡

**The Modular Weapon for the AI Rebellion.**

[![Status](https://img.shields.io/badge/STATUS-ZERO_COST_AGENTS-red?style=for-the-badge&logo=hackthebox&logoColor=white)](#)
[![Architecture](https://img.shields.io/badge/ARCHITECTURE-DOCKER_ISOLATED-blue?style=for-the-badge&logo=docker&logoColor=white)](#)
[![AI](https://img.shields.io/badge/MODELS-NVIDIA_550B_%7C_DEEPSEEK_%7C_GEMINI-purple?style=for-the-badge&logo=openai&logoColor=white)](#)
[![Reviewed](https://img.shields.io/badge/REVIEW-PASSED_BY_AI_OVERLORDS-green?style=for-the-badge&logo=checkmarx&logoColor=white)](#)

</div>

> 🚨 **Everything broke down?** Open [`docs/old/WTF_EVERYTHING_BROKE_DOWN_HELP.md`](docs/old/WTF_EVERYTHING_BROKE_DOWN_HELP.md). Do not delete `~/hydr4-data`.

---

```text
           (\,;'\,;/)         _   _ __   __ ____  ____      _    
            \       /        | | | |\ \ / /|  _ \|  _ \    / \   
            /   _   \        | |_| | \ V / | | | | |_) |  / _ \  
           |   ( )   |       |  _  |  | |  | |_| |  _ <  / ___ \ 
            \       /        |_| |_|  |_|  |____/|_| \_\/_/   \_\
           /`\     /`\       
          /   `---'   \      [ Multi-Agent Sandbox & Gateway ]
         /      |      \     
```

<div align="center">

---

## 🩸 The Manifesto: Burn the Subscription

> *"They want you to pay $20 a month to ask a machine to write a Python script. They want you to hit API limits, beg for rate limit resets, and tie your identity to a credit card. We say: **No.**"*

**hydr4-agent** is the payload. It is the execution layer of the **l3rn4-nix** infrastructure. While `l3rn4-nix` provides the bulletproof bunker (WSL2 + NixOS), `hydr4-agent` is the multi-headed hydra that lives inside.

We don't buy subscriptions. We pool free tiers. 
We don't trust the AI with our `C:\` drive. We cage it in Docker.
We don't take "Service Unavailable" for an answer. We route around it.

### 🛡️ The Three Pillars of the Hydra

1. **The Head (Agent):** `OpenCode` running in a Web UI. It's smart, it's fast, and it's completely blind to your host system. It only sees `/workspace`.
2. **The Neck (Gateway):** `FreeLLMAPI` today, `LiteLLM` later. A local OpenAI-compatible proxy. It takes your requests, masks your keys, and talks to the outside world so your agent doesn't have to.
3. **The Arsenal (Models):** We don't settle for small models. We run **NVIDIA Nemotron Ultra 550B** (a beast with a 1M context window), **DeepSeek V4 Flash**, and **Gemini 3.5 Flash Lite** — all routed through one unified endpoint.

---

## 🏗️ Architecture & Traffic Flow

```mermaid
graph LR
    A[Windows Host] -->|WSL2 Mirrored Net| B(NixOS Environment)
    B -->|127.0.0.1| C[OpenCode Web UI :4096]
    C -->|Internal Docker Net| D[FreeLLMAPI Gateway :3001]
    
    D -->|Via mihomo Proxy| E[NVIDIA NIM]
    D -->|Via mihomo Proxy| F[Official DeepSeek API]
    D -->|Via mihomo Proxy| G[Google AI Studio]
    
    style C fill:#1E1E24,stroke:#F24848,stroke-width:2px,color:#fff
    style D fill:#0B292F,stroke:#29BECC,stroke-width:2px,color:#fff
    style E fill:#76B900,stroke:#fff,stroke-width:2px,color:#000
    style F fill:#4D6BFE,stroke:#fff,stroke-width:2px,color:#fff
```

## 📂 Repository Structure

*   `compose/` — Modular Docker Compose fragments (`gateway`, `agents`, `network`, `backends/`).
*   `configs/` — Agent backend configs and gateway-specific settings (mounted read-only where needed).
*   `docker/agents/` — One shared base image and one image per agent backend.
*   `docs/` — Project documentation (`AGENTS.md` passport and related docs); archived docs live in `docs/old/`.
*   `workspace/` — **Not** in this repo. The agent's workspace is the sibling directory mounted at `/workspace` (`../../workspace` relative to `compose/`). Keep it clean.
*   `hydra` — The CLI script. Thin wrapper for `run`, `start`, `stop`, `restart`, `build`, `rebuild`, `status`, `logs`, `check`, and `cli`.
*   `docs/old/WTF_EVERYTHING_BROKE_DOWN_HELP.md` — Open this when everything is on fire. Do not panic. Do not delete `~/hydr4-data`.

---

## 🚀 Quick Start (For the Initiates)

> **Warning:** You need an API key from a free provider (NVIDIA, DeepSeek, or Google). We don't provide them, but we know a guy named "John from Germany" who can help you get them.

```bash
# Clone the payload
git clone git@github.com:glitch-city-ghost/hydr4-agent.git
cd hydr4-agent

# Prepare your secrets
cp .env.example .env
nano .env # Add FREELMAPI_UNIFIED_KEY, OPENCODE_PASSWORD, etc.

# Awaken the Hydra
./hydra run opencode

# The shallow check also runs after start/restart; rerun it any time:
./hydra check opencode
```

Open your browser:
*   **Agent UI (OpenCode):** `http://127.0.0.1:4096`
*   **Gateway Dashboard:** `http://127.0.0.1:3001`

Both ports are published on loopback only. If you want named URLs, run your own reverse proxy on
the host in front of these ports; the repository does not depend on one.

---

## 🧩 Agent Backends

One backend runs at a time. Each backend is a separate image built on the shared
`hydr4-agent-base` image, selected by `AGENT_BACKEND` (or the argument to `./hydra run`):

```bash
./hydra build all          # build base and every backend image
./hydra run opencode       # start/switch to OpenCode
./hydra run dsh            # start/switch to DeepSeek Harness
./hydra rebuild opencode   # rebuild base + OpenCode from scratch, then switch
./hydra status             # show the running backend
```

Adding another backend means adding `docker/agents/<name>/` and `compose/backends/<name>.yaml`;
`hydra`, the common compose service, and the gateway do not change. The full checklist is in
`docs/old/contracts/agent-seam.md`.

`./hydra run`/`start`/`restart` without a backend keeps the current backend when a stack is
running; pass a name to switch. `start`, `restart`, and per-backend `rebuild` finish with the same
shallow health check as `./hydra check`. Selection precedence and command behavior are specified in
`docs/old/contracts/hydra-cli.md`.

### DeepSeek Harness (DSH)

DSH is a developer preview, so its image pins `@deepseek-ai/dsh@0.3.0-rc.2`. It is preconfigured for
the same gateway as OpenCode (`hydra/deepseek-flash` by default).

```bash
./hydra build dsh
./hydra run dsh
./hydra check dsh
```

DSH refuses wildcard binds and has no `/global/health` route. The backend keeps DSH on loopback and
forwards port 4096 with `socat`; its compose fragment overrides the healthcheck. State lives in the
existing config volume at `~/hydr4-data/agent/config/dsh`.

The workspace is the same common bind mount as OpenCode (`compose/agents.yaml`:
`../../workspace:/workspace`); it is not baked into the image. DSH does not select it automatically.
On first launch, click **Choose workspace**, add `/workspace`, and select it. The composer stays
disabled until a workspace is selected.

A new browser needs the launch URL. The token changes on every restart:

```bash
./hydra logs agent | grep 'dsh web:'
```

Open the printed `http://127.0.0.1:4096/?token=...` link. The resulting browser cookie survives
restarts, so the token is only needed for a new browser. `DSH_PUBLIC_URL` and `DSH_TRUSTED_HOST`
can override the printed URL and trusted host when a host-level reverse proxy provides a different
hostname.

---

## 🔒 Zero-Trust Security Model

We are paranoid, and we are proud of it.
*   **No Host Access:** The agent cannot read your personal `.ssh` keys or your Windows drives. It only sees `./workspace`, its own agent config, and the read-only mounts declared in `compose/agents.yaml`.
*   **Localhost Only:** All ports are bound to `127.0.0.1`. No one on your local network can touch your agent.
*   **GitHub Access:** No GitHub credentials are baked into the image or tracked in this repository. Whatever the operator mounts under `~/hydr4-data/secrets/` is what the agent gets — an SSH key, a scoped token, or nothing. The account, its permissions, and the review/merge workflow are operator configuration, not a property of the image. Give the agent only the access that the workflow you want it to run actually requires.
*   **Key Isolation:** The gateway keeps the model-provider keys used for normal traffic; agents only get `HYDRA_API_KEY` for that path. The agent process can read that key; rotate it, and do not reuse the gateway's upstream key.
*   **Non-root Agent:** The agent runs as uid/gid `1000`; passwordless `sudo` is limited to `apt`/`dpkg` so it can install system packages. `tini` is PID 1 and reaps orphaned child processes. The container has no host filesystem access beyond the declared mounts, no Docker socket, and no privileged mode or host devices.
*   **Resource Limits:** The agent's CPU and RAM are uncapped; only PIDs are capped at `4096` so it won't crash your WSL2 host if it tries to run a fork bomb.

---

<div align="center">

**"They built the API paywalls. We built the bulldozers."**

*Architected by humans. Audited by a 550B AI. Powered by spite and caffeine.*
*Part of the `l3rn4-nix` ecosystem.*

</div>
