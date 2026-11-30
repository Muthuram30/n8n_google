# Personal AI — n8n Chat Agent and controlled Google workflows

## License and permissions

**Proprietary — all rights reserved.** Copying, cloning, modification,
redistribution, running/deployment, and other reuse require Muthuram30's prior
written permission, subject to applicable law and GitHub's platform terms.
Commercial or business use requires a separate written agreement or express
written commercial authorization. Attribution alone is not permission.

See [LICENSE](LICENSE) for the complete terms and permission contact.
This is not an open-source license. A public GitHub repository can still be
viewed and forked under GitHub's Terms of Service; this notice is not an access
control mechanism.

This package contains complete workflow exports, an interactive PowerShell setup wizard, private FastAPI routing source, tests, and maintenance tools. It extends the existing assistant; it does not rebuild a configured installation.

## Overview

Personal AI is a Windows/Docker self-hosted n8n assistant with Telegram and n8n Chat entry points. The Chat AI Agent uses local Ollama, short conversation memory and exactly one tool connected to a private FastAPI router. Controlled n8n workflows perform permitted Gmail, Calendar/Meet, folder-restricted Drive and read-only Classroom operations. Mutations covered by the approval policy are prepared as pending requests and executed by the Telegram Confirmation Listener only after approval; known gaps are listed below.

## Architecture

```mermaid
flowchart TD
    T["Telegram owner"] --> L["Confirmation Listener"]
    C["Private n8n Chat"] --> A["AI Agent: local model and memory"]
    A --> M["One tool: private middleware"]
    L --> W["Controlled n8n workflows"]
    M --> W
    W -->|"Permitted reads and approved writes"| G["Google APIs"]
    W -->|"Write request"| P["PendingConfirmations"]
    P --> R["Telegram Confirm or Cancel"]
    R --> L
```

The Telegram Listener is the only Telegram Trigger entry point. It delegates typed requests to the Assistant and validates callback approvals. Chat does not call Google's APIs directly. The middleware validates an allow-listed operation and calls a fixed controlled n8n webhook; it does not perform another LLM inference or permit arbitrary workflow execution.

**Read path:** request → validation → permitted provider read → verified result.

**Write path:** exact validated parameters → persisted PendingConfirmations row → Telegram approval → Listener authorization, expiry and claim checks → stored approved operation → persisted done/failed status. A confirmation request is not a completed action. Calendar and Drive perform their own boundary/conflict validation as applicable.

## AI Agent node: setup and verified snapshot

Reuse **Personal AI - n8n Chat Interface**. Do not create another workflow in an existing installation. These five nodes and their connections were checked against the repository's exported JSON on 27 November 2026; a snapshot is not proof of current runtime behavior.

| Node | Exported type | Connection / configuration |
|---|---|---|
| Chat Trigger | `@n8n/n8n-nodes-langchain.chatTrigger` | Main output → AI Agent; response mode `lastNode` |
| AI Agent | `@n8n/n8n-nodes-langchain.agent` | Explicit prompt `{{ $json.chatInput }}`; constrained tool-use system message |
| Ollama Chat Model | `@n8n/n8n-nodes-langchain.lmChatOllama` | Agent Chat Model port (`ai_languageModel`) |
| Simple Memory | `@n8n/n8n-nodes-langchain.memoryBufferWindow` | Agent Memory port (`ai_memory`); session key `{{ $json.sessionId }}`, window 3 |
| Personal AI Middleware Tool | `@n8n/n8n-nodes-langchain.toolHttpRequest`, version 1.1 | Agent Tool port (`ai_tool`); authenticated POST to the fixed private `/route` URL; `retryOnFail=false` |

1. Open the existing Chat workflow. Only on a fresh installation, create one Chat Trigger and keep Chat access private. The export does not explicitly establish public-chat authentication: actual reachability and access controls **require verification** before exposure.
2. Connect Chat Trigger → AI Agent using the main connection. Use the incoming `chatInput` as the user message.
3. Attach an **Ollama Chat Model** sub-node to the Agent's Chat Model input. In an Ollama credential use `http://host.docker.internal:11434` for a Docker container reaching the Windows host. `http://ollama:11434` is an alternative only when both containers share a network with working DNS. Leave the local Ollama API key blank. The saved model options are shown below; options may not all appear in this node version's UI, so inspect the saved export and outgoing request rather than inventing controls.
4. Attach **Simple Memory** to the Memory input. Keep the three-interaction window and use the Chat Trigger's session ID, not a model-generated identifier. This is process-local conversation history, not durable storage; do not use it across queue-mode workers.
5. Keep a short system message requiring the provided tool for supported service actions, rejecting invented identifiers, treating nested errors as failure, and describing `confirmation_required` as pending. Prompt rules alone are not a deterministic enforcement boundary.
6. Attach exactly **one HTTP Request Tool** to the Agent Tool input. Use `POST http://personal-ai-middleware:8088/route`, JSON body and **Generic Credential Type → Header Auth**. Select the credential whose header name is `X-Middleware-Key`; never type its value into the node. Preserve `retryOnFail=false`.
7. The tool exposes operation and parameters placeholders. Its saved body template is `{"operation":"{operation}","parameters":{parameters},"session_id":"n8n-chat"}`. This constant routing session identifier differs from Simple Memory's real session key; per-user/session isolation **requires verification** before multi-user use. Check `middleware/schemas.py` for the allowed fields. File IDs and event IDs must come from verified results, not guesses.
8. Start with read-only Chat prompts, inspect the actual tool/downstream output, then use an approved disposable write request and verify that it stops at Telegram confirmation. Publish reviewed dependencies only after testing; do not add another Telegram Trigger.

The system-message policy can be summarized as:

> Use only the provided middleware tool for supported operations. Never invent request IDs or provider identifiers. A write is pending only when the tool returns a persisted request ID. Report success only from a verified tool/provider result. Report errors and clarification requirements honestly.

The saved workflow execution timeout is **90 seconds**. An explicit timeout is not present in the HTTP Tool's exported parameters; a supported per-request timeout and its runtime behavior **require verification**. The exported workflow also has `availableInMCP=true`; review instance MCP authentication and exposure before enabling any additional clients. No MCP or access configuration was changed for this documentation update.

## Using Chat

| Example owner prompt | Expected behavior |
|---|---|
| List files in my configured n8n Drive folder. | Validated in-root read; concise result or a real error |
| List my Calendar events today. | Deterministic Asia/Kolkata date resolution and event results |
| Search my Gmail for a unique nonexistent subject. | Clean zero-match result when nothing matches |
| List the Classroom courses I can access. | Read-only result; honest OAuth failure if reconnect is required |
| Create a folder named Demo inside my n8n Drive folder. | Persisted request and Telegram approval; no claim of completed creation |
| Move this verified file into that verified in-root folder. | Source/destination ancestry checks and approval showing name/from-path/to-path |
| Create a 30-minute Demo Meet event tomorrow at 5 PM, with no attendees. | Resolve the date, validate conflicts and request approval before creation |
| Prepare an email to the recipient I specify. | Clarify missing recipient/subject/body and request approval before send |

Only provide real addresses or private content inside your own protected installation. A final Chat reply is not proof of a provider action: confirm the tool result, persisted request and downstream execution. Raw transport JSON such as an `action: sendMessage` object shown as the Chat answer is a **bug requiring verification**, not a successful response.

## Security model

- The agent has one allow-listed middleware tool; no admin API key, SQL, arbitrary URLs, arbitrary workflow execution or direct Google tools.
- `GET /health` returns health information. `POST /route` requires `X-Middleware-Key`, validates operation/parameters and rejects unsupported requests.
- Middleware uses a separate `X-Personal-AI-Token` for fixed internal n8n webhooks. These are separate secrets. `N8N_API_KEY` is only for owner-side maintenance and never substitutes for either.
- Gmail send/reply, Calendar writes and **every Drive write** require Telegram approval. Execute only the stored approved parameters; preserve expiry, owner authorization and claim checks.
- Drive normal operations stay inside one configured `n8n` root and descendants, with real ancestry validation that fails closed. Moving requires both source and destination inside the tree. Trash is used instead of permanent deletion; sharing and permission-management operations are not exposed.
- Classroom operations are read-only. Drive attachments require provenance from fetched authorized Classroom resources and a separate read-only Drive credential; they never inherit workspace write access.
- Calendar uses `sendUpdates=none`. Meet conference creation uses `conferenceDataVersion=1`; deleting its Calendar event is not proof the Meet URL has been revoked.
- No automatic retries on Gmail send/reply, Calendar writes or Drive writes. Bounded retries are suitable only for reviewed read-only calls.
- Retrieved email/Classroom content is untrusted data, not owner instructions. Summarization has no authority to initiate actions.
- Middleware and Ollama stay on private interfaces/networks. Never route them through Cloudflare. Keep PostgreSQL unimplemented until a separate reviewed integration.

These are intended architectural controls, not a claim of flawless security. See unresolved Chat, concurrency and deployment checks below.

## Models and performance

| Role | Model / settings recorded in the repository |
|---|---|
| Narrow intent and priority classification | `qwen3:1.7b`; strict action/priority JSON plus deterministic validation of the owner's request |
| Chat/tool calling | `qwen3.5:4b`; `think=false`, temperature `0.2`, `numCtx=2048`, `numPredict=384`, `keepAlive=30m` |
| Conversation memory | Simple Memory, last 3 interactions, actual incoming session key |
| Whole Chat workflow timeout | 90 seconds in the export |
| Middleware → n8n timeout | Source default `N8N_REQUEST_TIMEOUT_SECONDS=45`; running environment requires verification |

The saved Chat configuration has thinking off. Verify that the installed node passes the option to Ollama; a saved JSON property alone is not proof of its effect. Keep context and generated output bounded. A keep-alive setting reduces cold reloads but does not guarantee permanent GPU residency. There is no second inference implementation or automatic cloud-model fallback in Python.

Measure cold and warm latency using the same Chat prompt and route, separating model duration from middleware and provider duration. GPU placement, allocated VRAM and utilization are different measurements. No end-to-end Chat benchmark or fixed GPU-utilization guarantee is claimed.

## Current installation

| Component | Location / rule |
|---|---|
| n8n | http://localhost:5678, API `/api/v1`, v2.44.6 |
| Public n8n | https://n8n.myservs.in — existing tunnel only |
| Middleware source | `D:\My Projects\n8n\middleware` |
| Middleware runtime | `http://personal-ai-middleware:8088` on `personal-ai-net`, no published port |
| Ollama | `http://host.docker.internal:11434`, local host port bound to 127.0.0.1 |
| Chat model | Existing qwen3.5:4b, thinking off |
| Intent model | qwen3:1.7b, thinking off, strict action/priority JSON schema |
| Timezone | Asia/Kolkata |
| Drive boundary | One privately configured `n8n` root and verified descendants only |
| Approval table | PendingConfirmations; authorized owner IDs configured privately |

The current IDs and node counts are in `tests/publication-results.json`. All eight workflows are included in the snapshot. PostgreSQL remains unimplemented; the Gmail test harness is preserved and is not a new Telegram entry point.

## What is deployed versus staged

The priority prompt, constrained JSON schema, and deterministic priority validation were updated and published in the existing Assistant workflow. The existing listener, Google credentials, volume, encryption configuration and tunnel were preserved. Fourteen completed confirmation rows were archived privately outside this ZIP, then removed with ID + request_id + terminal-status filters. Eleven other rows were preserved.

The package records tested middleware changes that normalize unambiguous ISO Calendar timestamps, reject conflicting dates/timezones, validate optional priority and gate services with ENABLED_SERVICES. The packaged handoff marked them staged. **Current source/image/container parity requires verification**; neither historical deployment output nor a healthy endpoint alone proves that these exact changes are live. Use the deployment script below only after reviewing the source and deployment plan.

## Start the interactive wizard

Open PowerShell. Extract the package to a writable folder first; do not run directly inside a ZIP. Change to the folder containing this README and `setup-personal-ai.ps1`.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\setup-personal-ai.ps1
```

Choose any combination: `1` Gmail, `2` Calendar/Meet, `3` Drive, `4` Classroom, or `A` all. Combinations such as `3,4` and `1,3,4` work. Then choose Plan, Containers, Workflow drafts, Read tests, Publish, Clear completed, or Sequential setup.

Service choices set the middleware allow-list. They do **not** erase or disable working Telegram branches. The shared n8n dependency graph still includes the provider sub-workflows; service selection is a runtime routing choice, not Google OAuth isolation.

Commands for each phase:

```powershell
# No changes; show selected scope
.\setup-personal-ai.ps1 -Mode Plan -Services drive
.\setup-personal-ai.ps1 -Mode Plan -Services drive,classroom,gmail

# Container setup. Docker installation requires typing yes if Docker is missing.
.\setup-personal-ai.ps1 -Mode Install -Services gmail,calendar,drive,classroom

# Sequential setup; stops on errors and manual prerequisites.
# ImportNew is only for an empty/new target, never to overwrite existing workflows.
.\setup-personal-ai.ps1 -Mode All -Services drive,classroom -ImportNew

# Save inactive drafts on a new instance; preserve any nonempty existing workflows.
.\setup-personal-ai.ps1 -Mode Workflows -Services drive,classroom -ImportNew

# Read-only backend checks, including middleware health / 401 / 422 from n8n.
.\setup-personal-ai.ps1 -Mode Verify -Services gmail,calendar,drive,classroom -ProjectDirectory 'D:\My Projects\n8n'

# Asks for explicit publication approval, dependencies first.
.\setup-personal-ai.ps1 -Mode Publish -Services gmail,calendar,drive,classroom

# Plan or apply removal of terminal rows only; failed/cancelled/pending retained.
.\scripts\clear-completed.ps1
.\scripts\clear-completed.ps1 -Apply
```

The installer does not silently install software. If Docker Desktop is absent it asks before using the official `Docker.DockerDesktop` winget package, then pauses for Docker Desktop first-run setup/restart. It never deletes/replaces n8n_data, overwrites an encryption key or changes Cloudflare. Existing containers are started, not recreated; replacing middleware asks again and uses a rollback-capable deployment path.

Docker Desktop must be running before container setup. If the engine is unavailable, setup stops rather than changing host services or virtualization settings. Model download is a separate yes/no question and only missing models are pulled. Node.js is needed for the optional local JavaScript tests; Python tests use the existing venv. The installer never installs global Python packages.

Fresh n8n setup needs the owner account and API key created manually. Set `N8N_API_KEY` as a Windows **user** environment variable privately. Do not put it in `.env`, Chat tools, workflow nodes, screenshots, logs or this package. The scripts read it into memory and clear headers afterward.

The importer creates missing inactive workflow shells, remaps workflow references by name and creates PendingConfirmations only when absent with `-ImportNew`. It removes credential references from new imports so OAuth must be attached manually. Nonempty workflows are preserved. A partial import can leave inactive shells; rerun after prerequisites are complete. Review all references before publishing. Fresh installation is not yet tested on a second machine.

## Deploy the tested middleware update to this existing laptop

Use the release folder and existing private D: `.env`. The deployment script targets the current laptop, checks source hashes before replacement, builds a new image while the old container is running, retains the old image/container and source, then verifies health=200, missing key=401 and invalid operation=422 from the n8n container. On failure it restores the old container/source. No workflow publication happens inside this deployment script.

```powershell
# Review plan first; then apply the tested source update.
.\deploy-middleware-update.ps1
.\deploy-middleware-update.ps1 -Deploy

# Existing Docker access/status (no secrets)
docker context show
docker ps --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'
docker exec n8n wget -qO- http://personal-ai-middleware:8088/health
docker exec ollama ollama ps
```

Do not run both the old host uvicorn service and the container unnecessarily. Middleware and Ollama must never be routed through Cloudflare. For a new package installation, copy `middleware/.env.example` to `middleware/.env` and privately fill the two secrets. `.env` is excluded from Docker builds and from the backup ZIP. A host-only development alternative uses a venv and `uvicorn main:app --env-file .env --host 127.0.0.1 --port 8088`; the private container is the production path.

## Manual credentials and resources

Open n8n → Credentials → Create credential. Keep client secrets and tokens in n8n credentials, not node bodies. For generic Google OAuth2 use Authorization Code, authorization URL `https://accounts.google.com/o/oauth2/v2/auth`, access token URL `https://oauth2.googleapis.com/token`, and n8n's displayed redirect URL. Register that exact URL in the existing Google Cloud project. Enable each selected API. For a refresh token, add authorization query parameters `access_type=offline&prompt=consent`, reconnect and save. Account connected alone does not prove a refresh token exists. Do not grant write scopes for Classroom.

| Credential | Where to attach | Configuration |
|---|---|---|
| Telegram API | Existing Listener trigger and Telegram send nodes | Existing bot; retain only the established message/callback architecture |
| Ollama API | Chat → Ollama Chat Model | Base `http://host.docker.internal:11434`, API key blank, thinking off |
| Header Auth: middleware | Chat → Personal AI Middleware Tool | Header name `X-Middleware-Key`; value matches `.env` MIDDLEWARE_API_KEY |
| Header Auth: internal | Drive/Classroom/Assistant private Webhook nodes | `X-Personal-AI-Token`; matches `.env` PERSONAL_AI_INTERNAL_TOKEN |
| Gmail OAuth2 | Existing Gmail nodes | Existing working credential; readonly for reads, gmail.compose for drafts, gmail.send for sends; use gmail.modify only where existing native operation requires it. Do not add mail.google.com casually |
| Calendar OAuth2 | Calendar read, FreeBusy, lookup and write HTTP/native nodes | Existing calendar/events scopes; Calendar API creates Meet conferences, no separate Meet API credential needed |
| Drive workspace OAuth2 | Drive metadata/ancestry and authorized operations | Existing Drive scope; scope alone does not isolate the folder. drive.file only if all intended files are accessible through that grant |
| Google Classroom - Read Only | Classroom HTTP nodes | Classroom read-only scopes below; reconnect currently required |
| Classroom Attachments - Drive Read Only | Classroom → Read Classroom Drive Attachment ONLY | `https://www.googleapis.com/auth/drive.readonly`; attachment ID must originate from fetched authorized Classroom content |

Classroom scopes (space separated):

```text
https://www.googleapis.com/auth/classroom.courses.readonly
https://www.googleapis.com/auth/classroom.coursework.me.readonly
https://www.googleapis.com/auth/classroom.student-submissions.me.readonly
https://www.googleapis.com/auth/classroom.announcements.readonly
https://www.googleapis.com/auth/classroom.courseworkmaterials.readonly
```

Testing-mode Google consent apps may require periodic reconnects. Never paste refresh tokens into a node. Use the existing project and reconnect the saved credential. Configure course selection privately; list only courses the connected account may access.

PendingConfirmations columns: request_id, chat_id, task, priority, status, action, params_json, expires_at. Internal id/createdAt/updatedAt belong to n8n. Keep request_id in Values to Update alongside status. Expiry is 15 minutes. Claim pending→claimed before any mutation; execute only stored parameters. Failed/cancelled rows are useful audit records and are not deleted by routine cleanup.

## Priority policy

The model emits only low/medium/high in schema-constrained JSON. Deterministic JavaScript then evaluates the **owner's original request**, never retrieved email or Classroom content: explicit low/no-rush/not-urgent takes precedence, explicit urgent/ASAP/high is high, ordinary reads are low, ordinary work is medium. Contradictory phrases use this documented precedence. Private structured requests default to medium unless a valid priority is supplied. Priority never grants approval or changes security checks.

```powershell
node .\tests\priority.test.js
& 'D:\My Projects\n8n\middleware\.venv\Scripts\python.exe' -B -m unittest discover -s .\middleware -p 'test_*.py' -q
# Actual model-only classifier probe; no Google operation runs:
node .\tests\build-model-cases.js '.\snapshot\workflows\Local AI Telegram Assistant--q8Hl7Ba6n0kid8vn.json' .\model-cases.json
.\scripts\test-priority-model.ps1 -CasesPath .\model-cases.json
```

The model test results are in `tests/model-priority-results.json`. The deterministic policy has 12 cases; four tests execute the actual n8n action validator with linked source input. Middleware has seven mock/ASGI tests covering provider false-success, errors, timeout, auth, disabled service and Calendar date normalization.

## End-to-end verification and publication

Publish reviewed dependencies in this order: **Calendar → Drive → Classroom → Listener → Assistant → Chat**. Do not publish a duplicate Telegram trigger. Leave PostgreSQL untouched and keep the Gmail test harness out of automatic deployment. Publishing is a separate explicitly confirmed phase in the wizard.

1. Verify private health=200, unauthenticated route=401, authenticated invalid operation=422. The Verify phase performs these checks from n8n without printing secrets.
2. In the actual n8n Chat editor: list Drive root, list Calendar today, search Gmail with a unique nonexistent subject, then list Classroom courses after OAuth reconnect. Inspect actual tool/downstream results, not only the execution badge.
3. For writes, use a fresh disposable name. Approve in Telegram using your real ✔️ tap. Never fabricate callbacks or change a pending row to claimed manually.
4. Create a folder and disposable text file under n8n; verify parents; move it into the folder; rewrite/rename; verify metadata; Trash the test file and folder after approval. Do not permanently delete.
5. Create a primary-calendar test event with Meet, no attendees, sendUpdates=none and conferenceDataVersion=1; verify conference URL and assistant tag; approve a title/time edit; approve deletion; read the range again to prove absence.
6. Attempt a read outside the Drive root; verify ancestry denial. Attempt an expired/unauthorized request and verify no provider write. A real concurrent Confirm test requires two real taps on a disposable request; only one execution may proceed.
7. Record execution IDs, timings, approved request IDs, provider results and cleanup state. Do not send real mail for a read test. Draft/send/reply testing needs explicit separate authorization.

Latest completed lifecycle evidence:

| Operation | Evidence |
|---|---|
| Meet create / edit / cancel | 339 / 351 / 364 |
| Calendar absence after deletion | 388, zero events in test date range |
| Drive folder / file create | 341 / 353 |
| Move / verified destination | 363 / 366 |
| File rewrite + rename | done rows and fresh listing confirmed modified name |
| File / folder Trash | 380 / 384, provider trashed=true |
| Outside-root denial | 390, missing/ambiguous ancestry refused |
| Final Drive cleanup | 392, root empty |

These are prior completed tests; the setup wizard does not replay Google mutations. New backend read results are recorded in STATUS.md. Post-test completed rows were archived before deletion.

## Open fixes and next improvements

- Chat displayed raw `action: sendMessage`/session transport JSON in a reported screenshot; reproduce and fix answer serialization rather than treating the output as a completed request. **Requires verification.**
- Confirm that Chat remains private and review exported `availableInMCP=true` against actual instance permissions. Verify session isolation because the middleware tool body uses a constant routing session identifier.
- Configure and verify a supported explicit HTTP Tool timeout. The 90-second workflow timeout does not prove the tool has its own timeout.
- Chat sometimes invents approval IDs without invoking its tool. Current tests used new sessions and verified persisted IDs. Add a deterministic result gate using validated tool observations before trusting the final Chat reply; a prompt change alone is insufficient. This is still open.
- Calendar ISO parameter normalization is tested in this package; its presence in the running middleware requires verification.
- Reconnect Classroom OAuth and repeat read-only course/attachment tests.
- Restore-from-Trash and a genuine simultaneous double-tap claim test remain unverified. Do not claim atomicity from sequential mock tests.
- Improve friendly error text for Drive boundary denial (currently DOWNSTREAM_REJECTED), replacing corrupted emoji wording where observed.
- New-machine installation and all service subsets need an isolated acceptance run. Dependencies remain imported as safe drafts; selection gates middleware only.
- Measure actual warm/cold Chat latency. Keep thinking off for tool calling, one loaded model and one parallel request; do not try to force a GPU utilization percentage. No 27B cloud fallback is active without manual configuration.
- Add scheduled backup retention and disposable-test cleanup after policy review. A workflow ZIP is not full recovery: credentials, encrypted database, encryption configuration and a consistent Docker-supported persistent-data backup are separate. Never copy a live SQLite file as a guaranteed consistent snapshot; do not stop n8n without approval.
- PostgreSQL, additional AI providers and unrestricted administrative tools remain unimplemented.

## Backup, recovery and package contents

The public files in `snapshot/workflows` are import templates. They use placeholders for the Telegram owner chat ID, the private Drive root folder and the owner email in export metadata.

Before importing new or empty drafts with `setup-personal-ai.ps1`, set the private values in the current PowerShell session:

```powershell
$env:N8N_TELEGRAM_CHAT_ID = Read-Host 'Telegram owner chat ID'
$env:N8N_DRIVE_ROOT_FOLDER_ID = Read-Host 'ID of the private n8n Drive folder'
```

The setup script inserts these values into the draft it sends to the local n8n instance. For a manual import, replace `CONFIGURE_TELEGRAM_CHAT_ID` and `CONFIGURE_N8N_DRIVE_ROOT_FOLDER_ID` in a private copy before importing. Rebind credentials in n8n and clear the session variables after setup:

```powershell
Remove-Item Env:N8N_TELEGRAM_CHAT_ID, Env:N8N_DRIVE_ROOT_FOLDER_ID
```

Keep operational backup ZIPs private. They can contain instance-specific values in workflow parameters and code. Review exports and screenshots before publishing a new snapshot.

The release ZIP's top-level `workflows` contains the exported workflow definitions. Credential references are present where exported; credential secrets and the n8n API key are excluded. JSON schemas and middleware route contracts are code, not secrets. The ZIP includes setup scripts, documentation, middleware source, tests and SHA256SUMS.json; no `.env`, venv, logs, node_modules or row archives.

```powershell
# Standalone workflow backup
.\scripts\backup-n8n-workflows.ps1 -BackupDirectory 'C:\Users\Muthuram\n8n-backups'
# Review maintenance cleanup (do not clear the whole table)
.\scripts\clear-completed.ps1
# Review/reapply this laptop's priority policy; no-op if already configured
.\scripts\apply-priority-draft.ps1
.\scripts\apply-priority-draft.ps1 -Apply -Publish
# Rebuild the combined ZIP after an intentional documentation/source change
.\scripts\package-release.ps1 -BackupZip 'C:\path\to\latest-workflow-backup.zip'
```

For workflow rollback, import the verified previous definition into the same ID through the API as a draft (`publishIfActive=false`), check for intervening edits, review then publish with explicit approval. The middleware deployment script retains its previous source/container and attempts automatic rollback on verification failure. Do not delete retained containers or the model/n8n volumes during setup.

## Status and limitations

Recorded publication inventory (27 November 2026; recheck the live instance after any later edit):

| Workflow | Recorded nodes | Publication record |
|---|---:|---|
| Local AI Telegram Assistant | 32 | Published |
| Telegram Confirmation Listener | 35 | Published |
| Google Calendar & Meet - Integration | 35 | Published |
| Google Drive - n8n Workspace Only | 36 | Published |
| Google Classroom - Integration | 20 | Published; OAuth health is separate |
| Personal AI - n8n Chat Interface | 5 | Published |
| Gmail Test-Telegram Confirmation Listener | 16 | Existing published test harness; editor publication control was disabled |
| PostgreSQL - Assistant Memory | 0 | Empty, unimplemented, unpublished |

Required verification remains: deterministic validation of Chat approval IDs and success claims; Classroom refresh-token status; a genuine concurrent/double-tap approval test; Restore-from-Trash; staged source versus running middleware parity; actual end-to-end Chat latency; raw-JSON Chat replies; private Chat/MCP exposure; per-session routing; and a supported HTTP Tool timeout. An execution badge alone is insufficient evidence. A saved claim filter alone is insufficient proof of atomic behavior under concurrency.

This documentation update did not run provider mutations, reconnect OAuth, restart containers or change publication state. The existing installer and package tests are useful evidence, not a guarantee of fresh-machine installation or every possible service subset.

## Future PostgreSQL integration — not implemented

There are two separate possible uses; neither is active in this project:

1. **Durable Chat memory:** replace Simple Memory with the Postgres Chat Memory sub-node after a separate review. Use an n8n Postgres credential with a dedicated database/schema and the necessary limited permissions, a validated owner/session key, bounded history and a retention/deletion policy. Keep the existing one middleware tool. Do not give the Agent a general-purpose Postgres/SQL tool. Stored conversation history must never count as approval.
2. **n8n application database:** optionally migrate n8n's own SQLite data to PostgreSQL. This is an infrastructure migration, not merely adding a node. Typical settings include `DB_TYPE=postgresdb` and `DB_POSTGRESDB_HOST`, `DB_POSTGRESDB_PORT`, `DB_POSTGRESDB_DATABASE`, `DB_POSTGRESDB_USER`, `DB_POSTGRESDB_PASSWORD`. Store secret values privately and verify settings/version compatibility against the installed n8n release. Changing these variables does not migrate existing data automatically.

Keep both databases private with no published database port, use verified TLS for remote database connections, and separate application storage from conversation-memory credentials/schema. Preserve the existing n8n encryption configuration and persistent volume even when PostgreSQL is selected. Rehearse backup/restore, migration and rollback on a separate instance before any approved downtime. The existing PostgreSQL workflow stays empty; no database, migration or additional memory node was created here.

Official references: [Postgres Chat Memory](https://docs.n8n.io/integrations/builtin/cluster-nodes/sub-nodes/n8n-nodes-langchain.memorypostgreschat/) and [n8n database configuration](https://docs.n8n.io/hosting/configuration/supported-databases-settings/).

## Hosting and Cloudflare — deployment options

**Recommended next step for the current laptop:** keep Windows Docker as the compute host and retain the existing Cloudflare Tunnel for the n8n hostname. Cloudflare Tunnel provides connectivity to an origin; it does not run n8n, keep the laptop awake, or run the local Ollama model. Do not replace the existing working tunnel just to follow this section.

**Future always-on option:** run the reviewed n8n and middleware containers on a maintained private VM/VPS with persistent storage, backups, a pinned compatible n8n image and a Cloudflare Tunnel connector. Migrate only after a tested recovery plan. A CPU-only VM does not automatically replace the laptop's GPU inference. Either keep Ollama on the laptop behind an authenticated encrypted private connection with no public model endpoint, or choose suitable GPU compute separately; no new AI provider is configured here. Laptop-hosted inference still stops when the laptop is off.

Cloudflare/n8n checklist for a planned deployment:

1. Use a named Tunnel and a hostname such as `n8n.example.com`. The connector must reach the correct origin: `http://n8n:5678` works only with shared private Docker networking. `localhost` inside a connector container refers to that container, not Windows or n8n.
2. Keep n8n's owner authentication enabled. Protect editor/admin access with an appropriate Cloudflare Access policy or private access design. An interactive Access login must not inadvertently block legitimate Telegram webhooks or Google OAuth callbacks; design narrowly scoped routes and keep their application authentication. Never solve this by publicly exposing all private webhook paths.
3. Middleware's no-published-port setting does **not** alone make an n8n `/webhook/...` private if the tunnel proxies the entire n8n origin. Ensure internal service webhook paths are denied through public ingress/Access policies and remain authenticated. Verify this independently; do not assume the internal header makes a route network-private.
4. Configure the external editor/webhook URLs and proxy trust for the actual deployment. Current n8n documentation names `N8N_WEBHOOK_URL`; older releases use `WEBHOOK_URL`. Check the installed release/logs before changing the existing value. Set `N8N_EDITOR_BASE_URL` to the intended HTTPS editor URL and use a verified `N8N_PROXY_HOPS` value for the actual proxy chain. Do not blindly copy a hop count from a different topology.
5. Register n8n's exact displayed Google OAuth redirect URL in the existing Google Cloud project. Review Telegram webhook delivery after approved URL changes. Do not add another Telegram Trigger.
6. Never add Tunnel public hostnames for Ollama, FastAPI or PostgreSQL. Use fixed private middleware → n8n URLs; do not route those calls through the public hostname.
7. Validate editor login, OAuth callback and Telegram delivery after an approved deployment. Long local-model requests can still time out at an HTTP proxy: measure latency and use an appropriate response design instead of assuming the Tunnel makes inference faster.

No cloud resources, Tunnel routes, credentials or Access policies were created or changed by this README update. Hosting migration and PostgreSQL integration are proposals requiring separate review and configuration.

Official references: [Cloudflare Tunnel](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/), [n8n reverse-proxy webhook configuration](https://docs.n8n.io/hosting/configuration/configuration-examples/webhook-url/), [Ollama Chat Model](https://docs.n8n.io/integrations/builtin/cluster-nodes/sub-nodes/n8n-nodes-langchain.lmchatollama/) and [Simple Memory](https://docs.n8n.io/integrations/builtin/cluster-nodes/sub-nodes/n8n-nodes-langchain.memorybufferwindow/).

