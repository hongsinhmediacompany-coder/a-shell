# Windows host unified CLI (Local | Phone | HostRun)

One entrypoint — `Invoke-RunTask.ps1` — with the same task names and shared flags:

| `-Target` | Backend | Default address / port |
| --- | --- | --- |
| **Local** (default) | In-process host tools + profile/secrets | — |
| **Phone** | G8 [`../windows-relay/Invoke-AShellRelay.ps1`](../windows-relay/Invoke-AShellRelay.ps1) | required `-HostAddress`, port **8765** |
| **HostRun** (alias `Host`) | Local `POST /run` via `Invoke-HostRun.ps1` (start `Start-HostRelay.ps1` first) | `127.0.0.1`, port **8767** |

This is **not** a port of `ios_system`. Local / HostRun use Windows tools; Phone runs real a-Shell/`ios_system` over the LAN relay.

iPhone bootstrap kit: [`../bootstrap/README.md`](../bootstrap/README.md).  
Remote-only relay docs: [`../windows-relay/README.md`](../windows-relay/README.md).  
Linux/server POSIX port: [`../server-host/README.md`](../server-host/README.md).

## Files

| File | Role |
| --- | --- |
| `Invoke-RunTask.ps1` | **Unified CLI** — `-Target Local\|Phone\|HostRun` |
| `Launch-RunTask.cmd` | Shortcuts-like **cmd** wrapper (Start Menu / double-click) |
| `Register-StartMenuShortcut.ps1` | Pin preset tasks to Start Menu Programs |
| `launcher.presets.example.json` | Example preset list for the register script |
| `Start-HostRelay.ps1` | Optional local HTTP `POST /run` listener (loopback + token) |
| `Invoke-HostRun.ps1` | Thin `/run` client (also used by `-Target HostRun`) |
| `Install-HostProfile.ps1` | Optional `$PROFILE` hook + `bin/` |
| `host.profile.ps1` | PATH + secrets loader (never prints values) |
| `secrets.env.example` | Placeholder keys only — copy to `secrets.env` |
| `host.relay.json.example` | Documented listener defaults (no real token) |

**Gitignored (do not commit):** `secrets.env`, `.secrets.env`, `host.relay.token`, `*.pem` / `*.pfx` / `*.p12` under this tree.

## Shortcuts-like launcher (Windows)

iOS Shortcuts “Execute Command” becomes a **Start Menu / `.cmd`** pin that runs the same `Invoke-RunTask` tasks:

```text
Launch-RunTask.cmd [Local|Phone|HostRun] <task> [extra…]
```

```bat
cd /d C:\Users\Admin\Desktop\a-shell\scripts\windows-host
Launch-RunTask.cmd demo
Launch-RunTask.cmd Local json-demo
Launch-RunTask.cmd HostRun health
Launch-RunTask.cmd Local sh "echo hello"
```

Phone / HostRun from cmd (no secrets in the shortcut — use env):

```bat
set ASHELL_HOST=192.168.1.20
set ASHELL_TOKEN=<token>
Launch-RunTask.cmd Phone demo
```

Optional env: `ASHELL_TARGET`, `ASHELL_HOST`, `ASHELL_PORT`, `ASHELL_TOKEN`, `ASHELL_CERT`, `ASHELL_CLIENT_CERT`, `ASHELL_CLIENT_KEY`, `ASHELL_CWD`, `ASHELL_RAW=1`.

Register Start Menu presets (Programs → **a-Shell Host**):

```powershell
cd C:\Users\Admin\Desktop\a-shell\scripts\windows-host
.\Register-StartMenuShortcut.ps1 -AllDefaults
# or custom JSON (copy launcher.presets.example.json → your file; no secrets):
.\Register-StartMenuShortcut.ps1 -PresetFile .\launcher.presets.example.json
.\Register-StartMenuShortcut.ps1 -Name "Local echo" -Target Local -Task sh -Command "echo hello"
# remove:
.\Register-StartMenuShortcut.ps1 -AllDefaults -Unregister
```

Phone / HostRun shortcuts still need `ASHELL_HOST` + token in the user environment (or `secrets.env` via profile). Do not bake tokens into `.lnk` arguments.

## Shared flags

| Flag | Local | Phone | HostRun |
| --- | --- | --- | --- |
| Task + remaining args / `-Command` | yes | yes | yes |
| `-HostAddress` | — | required | default `127.0.0.1` |
| `-Port` (`0` = auto) | — | auto **8765** | auto **8767** |
| `-Token` | — | `RELAY_TOKEN` | `HOST_RELAY_TOKEN` then `RELAY_TOKEN` |
| `-Cwd` | — | X-Cwd | X-Cwd |
| `-Raw` | — | raw JSON | raw JSON |
| `-CertPath` / `-ClientCert` / `-ClientKey` | — | yes | — |
| `-UseInvokeWebRequest` | — | — | yes |
| `-SkipProfile` | yes | — | — |

## Quick start (Local tasks)

```powershell
cd C:\Users\Admin\Desktop\a-shell\scripts\windows-host
.\Invoke-RunTask.ps1 demo
.\Invoke-RunTask.ps1 json-demo
.\Invoke-RunTask.ps1 secrets-smoke
.\Invoke-RunTask.ps1 health
.\Invoke-RunTask.ps1 sh 'echo hello'
```

Optional profile install:

```powershell
.\Install-HostProfile.ps1
# copy secrets.env.example → secrets.env and fill placeholders locally
.\Invoke-RunTask.ps1 secrets-smoke
```

## Phone (G8)

Requires a-Shell relay on, cert + token on Windows — same as windows-relay README.

```powershell
$env:RELAY_TOKEN = "<token>"   # do not commit
.\Invoke-RunTask.ps1 -Target Phone -HostAddress 192.168.x.x demo
.\Invoke-RunTask.ps1 -Target Phone -HostAddress 192.168.x.x json-demo
.\Invoke-RunTask.ps1 -Target Phone -HostAddress 192.168.x.x sh 'echo hello'
```

Phone maps tasks to `run-task …` on device.

## HostRun (local `/run` listener)

Mirrors a-Shell relay contract:

- `POST /run` with body = UTF-8 command line
- Header `X-Token` required → HTTP **401** `bad token` on mismatch / missing
- Optional `X-Cwd` (absolute, or relative to the listener workspace root)
- Success → HTTP **200** + JSON `{"stdout":"...","stderr":"...","status":0}` (nonzero command status still **200**)
- Body > 1 MiB or output > 8 MiB/stream → **413**; queue full → **503**

**Auth default:** bind `127.0.0.1` + token. LAN is **off** unless you pass `-AllowLan` (and usually `-BindAddress 0.0.0.0`). Anyone with the token can run host commands — trusted networks only, then stop the listener.

```powershell
# Terminal A
cd C:\Users\Admin\Desktop\a-shell\scripts\windows-host
$env:HOST_RELAY_TOKEN = "dev-only-local"   # or let Start-HostRelay mint one
.\Start-HostRelay.ps1                      # http://127.0.0.1:8767/

# Terminal B — unified CLI (preferred)
$env:HOST_RELAY_TOKEN = "dev-only-local"
.\Invoke-RunTask.ps1 -Target HostRun sh 'echo hello'
.\Invoke-RunTask.ps1 -Target HostRun demo
.\Invoke-RunTask.ps1 -Target HostRun json-demo -Raw
# or thin client / curl.exe directly:
.\Invoke-HostRun.ps1 -Command "echo hello"
curl.exe -sS -H "X-Token: $env:HOST_RELAY_TOKEN" --data-binary "echo hello" http://127.0.0.1:8767/run
```

`-Target HostRun sh '…'` posts the command as the `/run` body. Named tasks (`demo`, `json-demo`, …) post a Local `Invoke-RunTask.ps1` invocation through the listener so stdout contracts stay identical.

If HttpListener returns access denied, reserve the URL once (elevated PowerShell):

```powershell
netsh http add urlacl url=http://127.0.0.1:8767/ user=$env:USERNAME
```

**LAN opt-in (discouraged default):**

```powershell
.\Start-HostRelay.ps1 -AllowLan -BindAddress 0.0.0.0 -Port 8767
# Documented risk: token = remote code execution on this PC.
```

Port **8767** is the host default so it does not collide with phone a-Shell **8765** / mini **8766**.

## Task contract

| Task | Local stdout | Notes |
| --- | --- | --- |
| `demo` | `a-Shell windows-host demo OK` | |
| `json-demo` | one `{…}` JSON line | `ok`, `task`, `source=windows-host` |
| `secrets-smoke` | one `{…}` JSON line | **presence only** for known keys — never values |
| `health` | OK/MISS/INFO lines | host tools + profile/secrets + HostRun scripts |
| `sh <cmd>` | command stdout | exit code of command (`cmd.exe /c`) |

## Local vs Phone vs HostRun

| | Local | Phone | HostRun |
| --- | --- | --- | --- |
| Runs on | Windows (in-process) | iPhone a-Shell via relay | Windows via local `/run` |
| Entry | `Invoke-RunTask.ps1` | same + G8 HTTPS | same + `Start-HostRelay.ps1` |
| Contract | bootstrap task names | relay JSON / `run-task` | same relay JSON |
| Needs phone | No | Yes | No |

## Safety

- Example files use **placeholders only**.
- Never commit `secrets.env`, tokens, or `.relay-cert.pem` / client keys.
- Prefer a private GitHub repo later if publishing host tooling with private config becomes painful; public PRs must keep secrets out.
- Local `/run` defaults to **loopback + token**; do not enable `-AllowLan` on untrusted networks.
