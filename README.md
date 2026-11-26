# Personal AI — Windows n8n setup and maintenance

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
| Drive boundary | `CONFIGURE_N8N_DRIVE_ROOT_FOLDER_ID` and descendants only |
| Approval table | PendingConfirmations; Telegram owner CONFIGURE_TELEGRAM_CHAT_ID |

The current IDs and node counts are in `tests/publication-results.json`. All eight workflows are included in the snapshot. PostgreSQL remains unimplemented; the Gmail test harness is preserved and is not a new Telegram entry point.

## What is deployed versus staged

The priority prompt, constrained JSON schema, and deterministic priority validation were updated and published in the existing Assistant workflow. The existing listener, Google credentials, volume, encryption configuration and tunnel were preserved. Fourteen completed confirmation rows were archived privately outside this ZIP, then removed with ID + request_id + terminal-status filters. Eleven other rows were preserved.

The middleware changes in this package are **tested but not installed in the running container**: this agent session could not access Docker or write to the D: source directory. Changes normalize unambiguous ISO Calendar timestamps, reject conflicting dates/timezones, validate optional priority and gate services with ENABLED_SERVICES. Existing source and runtime must be updated using the deployment script below before these changes become live.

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

Testing-mode Google consent apps may require periodic reconnects. Never paste refresh tokens into a node. Use the existing project and reconnect the saved credential. Course `899504033714` is the known course; list only courses the connected account may access.

PendingConfirmations columns: request_id, chat_id, task, priority, status, action, params_json, expires_at. Internal id/createdAt/updatedAt belong to n8n. Keep request_id in Values to Update alongside status. Expiry is 15 minutes. Claim pending→claimed before any mutation; execute only stored parameters. Failed/cancelled rows are useful audit records and are not deleted by routine cleanup.

## Priority policy

The model emits only low/medium/high in schema-constrained JSON. Deterministic JavaScript then evaluates the **owner's original request**, never retrieved email or Classroom content: explicit low/no-rush/not-urgent takes precedence, explicit urgent/ASAP/high is high, ordinary reads are low, ordinary work is medium. Contradictory phrases use this documented precedence. Private structured requests default to medium unless a valid priority is supplied. Priority never grants approval or changes security checks.

```powershell
node .\tests\priority.test.js
& 'D:\My Projects\n8n\middleware\.venv\Scripts\python.exe' -B -m unittest discover -s .\middleware -p 'test_*.py' -q
# Actual model-only classifier probe; no Google operation runs:
node .\tests\build-model-cases.js .\snapshot\workflows\Local AI Telegram Assistant--q8Hl7Ba6n0kid8vn.json .\model-cases.json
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

- Chat sometimes invents approval IDs without invoking its tool. Current tests used new sessions and verified persisted IDs. Add a deterministic result gate using validated tool observations before trusting the final Chat reply; a prompt change alone is insufficient. This is still open.
- Calendar ISO parameter normalization is tested in this package but requires middleware deployment to become live.
- Reconnect Classroom OAuth and repeat read-only course/attachment tests.
- Restore-from-Trash and a genuine simultaneous double-tap claim test remain unverified. Do not claim atomicity from sequential mock tests.
- Improve friendly error text for Drive boundary denial (currently DOWNSTREAM_REJECTED), replacing corrupted emoji wording where observed.
- New-machine installation and all service subsets need an isolated acceptance run. Dependencies remain imported as safe drafts; selection gates middleware only.
- Measure actual warm/cold Chat latency. Keep thinking off for tool calling, one loaded model and one parallel request; do not try to force a GPU utilization percentage. No 27B cloud fallback is active without manual configuration.
- Add scheduled backup retention and disposable-test cleanup after policy review. A workflow ZIP is not full recovery: credentials, encrypted database, encryption configuration and a consistent Docker-supported persistent-data backup are separate. Never copy a live SQLite file as a guaranteed consistent snapshot; do not stop n8n without approval.
- PostgreSQL, additional AI providers and unrestricted administrative tools remain unimplemented.

## Backup, recovery and package contents

`snapshot/workflows` and the ZIP's top-level `workflows` hold complete sanitized definitions. Credential references are present where exported; credential secrets and the n8n API key are excluded. JSON schemas and middleware route contracts are code, not secrets. The ZIP includes setup scripts, documentation, middleware source, tests and SHA256SUMS.json; no `.env`, venv, logs, node_modules or row archives.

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

