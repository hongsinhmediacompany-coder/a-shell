# Server host (POSIX) — Local + HostRun

Linux/server terminal parity with [`../windows-host/`](../windows-host/): same task names and the same relay `POST /run` JSON contract. This is **not** a port of `ios_system`.

| Mode | Backend | Default address / port |
| --- | --- | --- |
| **Local** (default) | In-process `sh` + profile/secrets | — |
| **HostRun** (`TARGET=hostrun`) | Local `POST /run` via `invoke-host-run.sh` (start `start-host-relay.sh` first) | `127.0.0.1`, port **8767** |

iPhone bootstrap kit: [`../bootstrap/README.md`](../bootstrap/README.md).  
Windows unified CLI (`Local|Phone|HostRun`): [`../windows-host/README.md`](../windows-host/README.md).  
Remote phone relay (G8): [`../windows-relay/README.md`](../windows-relay/README.md).

## Files

| File | Role |
| --- | --- |
| `run-task.sh` | Local tasks + `TARGET=hostrun` |
| `start-host-relay.sh` | Optional local HTTP `POST /run` listener (loopback + token; needs python3) |
| `invoke-host-run.sh` | Thin `/run` client (curl) |
| `install-profile.sh` | Optional `~/.profile` hook + `bin/` |
| `host.profile.sh` | PATH + secrets loader (never prints values) |
| `secrets.env.example` | Placeholder keys only — copy to `secrets.env` |
| `host.relay.json.example` | Documented listener defaults (no real token) |

**Gitignored (do not commit):** `secrets.env`, `.secrets.env`, `host.relay.token`, `.host-relay-token`, `host.relay.json`, `*.pem` / `*.pfx` / `*.p12` under this tree.

## Quick start (Local tasks)

```sh
cd /path/to/a-shell/scripts/server-host
chmod +x *.sh
./run-task.sh demo
./run-task.sh json-demo
./run-task.sh secrets-smoke
./run-task.sh health
./run-task.sh sh 'echo hello'
```

Optional profile install:

```sh
./install-profile.sh
# copy secrets.env.example → secrets.env and fill placeholders locally
./run-task.sh secrets-smoke
```

## HostRun (local `/run` listener)

Mirrors a-Shell relay contract:

- `POST /run` with body = UTF-8 command line
- Header `X-Token` required → HTTP **401** `bad token` on mismatch / missing
- Optional `X-Cwd` (absolute, or relative to the listener workspace root)
- Success → HTTP **200** + JSON `{"stdout":"...","stderr":"...","status":0}` (nonzero command status still **200**)
- Body > 1 MiB or output > 8 MiB/stream → **413**; queue full → **503**

**Auth default:** bind `127.0.0.1` + token. LAN is **off** unless you pass `--allow-lan` (and usually `--bind 0.0.0.0`). Anyone with the token can run host commands — trusted networks only, then stop the listener.

```sh
# Terminal A
cd /path/to/a-shell/scripts/server-host
export HOST_RELAY_TOKEN=dev-only-local   # or let start-host-relay.sh mint one
./start-host-relay.sh                    # http://127.0.0.1:8767/

# Terminal B
export HOST_RELAY_TOKEN=dev-only-local
TARGET=hostrun ./run-task.sh sh 'echo hello'
TARGET=hostrun ./run-task.sh demo
TARGET=hostrun RAW=1 ./run-task.sh json-demo
# or thin client / curl directly:
./invoke-host-run.sh --command 'echo hello'
curl -sS -H "X-Token: $HOST_RELAY_TOKEN" --data-binary 'echo hello' http://127.0.0.1:8767/run
```

`TARGET=hostrun ./run-task.sh sh '…'` posts the command as the `/run` body. Named tasks (`demo`, `json-demo`, …) post a Local `run-task.sh` invocation through the listener so stdout contracts stay identical.

**LAN opt-in (discouraged default):**

```sh
./start-host-relay.sh --allow-lan --bind 0.0.0.0 --port 8767
# Documented risk: token = remote code execution on this host.
```

Port **8767** matches windows-host so it does not collide with phone a-Shell **8765** / mini **8766**.

## Task contract

| Task | Local stdout | Notes |
| --- | --- | --- |
| `demo` | `a-Shell server-host demo OK` | |
| `json-demo` | one `{…}` JSON line | `ok`, `task`, `source=server-host` |
| `secrets-smoke` | one `{…}` JSON line | **presence only** for known keys — never values |
| `health` | OK/MISS/INFO lines | host tools + profile/secrets + HostRun scripts |
| `sh <cmd>` | command stdout | exit code of command (`sh -c`) |

## Local vs HostRun vs Phone (Windows)

| | Local (server-host) | HostRun (server-host) | Phone (windows-host) |
| --- | --- | --- | --- |
| Runs on | Linux/server (`sh`) | same via local `/run` | iPhone a-Shell via G8 |
| Entry | `./run-task.sh` | `TARGET=hostrun` + `start-host-relay.sh` | `Invoke-RunTask.ps1 -Target Phone` |
| Contract | bootstrap task names | same relay JSON | relay JSON / `run-task` |
| Needs phone | No | No | Yes |

## Acceptance checklist

- [ ] `./run-task.sh json-demo` → one JSON line with `source=server-host`
- [ ] `./run-task.sh secrets-smoke` → presence-only keys (no secret values)
- [ ] `./run-task.sh sh 'echo hello'` → `hello`
- [ ] `./start-host-relay.sh` listens on `http://127.0.0.1:8767/`
- [ ] `./invoke-host-run.sh --command 'echo hello'` → `hello` (with matching token)
- [ ] Bad/missing `X-Token` → HTTP 401 `bad token`
- [ ] Cross-links: bootstrap ↔ windows-host ↔ windows-relay ↔ **server-host**

## Safety

- Example files use **placeholders only**.
- Never commit `secrets.env`, tokens, or PEM/P12 material under this tree.
- Local `/run` defaults to **loopback + token**; do not enable `--allow-lan` on untrusted networks.
- Public PRs must keep secrets out (private-safe).
