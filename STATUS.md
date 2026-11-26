# Release verification

- Workflow backup: 8 complete workflow definitions, verified JSON and manifest before changes.
- Completed rows: 14 done rows archived privately and deleted with exact row/request/status filters. Remaining 11 rows preserved.
- Backend priority: constrained JSON schema + explicit prompt rules + deterministic owner-text validation saved in the existing Assistant ID and published.
- Local policy: 12 cases passed; real n8n validator: 4 isolated cases passed.
- Middleware: 7 mock/ASGI tests passed. Source includes ISO normalization, enum priority and service gating.
- Middleware deployment: BLOCKED in this agent session by Docker access and D: write restrictions. Existing runtime was preserved; use the included rollback-capable update installer.
- Backend read tests after priority publication: Gmail completed HTTP 200 in 5.60 s; Calendar completed HTTP 200 in 3.46 s; Drive completed HTTP 200 in 3.14 s; Classroom failed OAUTH_RECONNECT_REQUIRED. This is backend verification, not a new editor Chat execution.
- Live model short probe: qwen3:1.7b correctly returned low for routine reads in 16.13 s (includes load). Full classifier cases are separately recorded in tests/model-priority-results.json.
- Full published classifier payload: all four live Ollama cases passed (low, medium, high, not urgent). Timings 8.82 / 0.83 / 0.37 / 0.75 seconds respectively; the first includes prompt/model warmup.
- Publication status: see tests/publication-results.json. Six main workflows reviewed in dependency order; unchanged latest published versions were not needlessly republished.
- Windows PowerShell syntax: parsed successfully. Wizard Plan smoke tests run without side effects. Fresh Windows installation is not claimed tested.
- Prior real write lifecycle test execution evidence: README table. No additional Google mutations were run for release packaging.
- Open: deterministic Chat result gate, Classroom reconnect, genuine concurrent confirmation test and Trash restore verification. Existing live middleware requires deployment to receive the packaged changes.
