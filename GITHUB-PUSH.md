# Upload this source to your repository

Repository: https://github.com/Muthuram30/n8n_google.git

The ZIP is a transport archive. Extract its contents into the cloned repository; commit the source files, not z.zip. The archive includes complete sanitized workflow exports, credential references, middleware source, examples with blank secrets, setup scripts and tests. Actual .env, OAuth secrets, n8n API keys, volumes, virtual environments, logs and historical row archives are excluded.

This is an existing personal-installation snapshot. Workflow IDs, credential references, the Telegram owner ID and the authorized Drive root identify this installation. They are configuration, not secrets; review them before making the repository public. OAuth accounts must still be connected locally. The improved middleware source is staged and tested, but the running container has not yet been updated.

Open PowerShell and run:

```powershell
Set-Location 'D:\My Projects\n8n'
git clone https://github.com/Muthuram30/n8n_google.git
Expand-Archive -LiteralPath '.\z.zip' -DestinationPath '.\n8n_google' -Force
Set-Location '.\n8n_google'
git status --short
git add --all
git diff --cached --stat
git commit -m "Add n8n Google assistant workflows, middleware and setup wizard"
git push -u origin HEAD
```

If the directory already exists, do not overwrite it blindly: use that checkout, check git status, and preserve uncommitted work first. If a push is rejected because the remote changed, stop and inspect; do not force push. Git authentication belongs to Git Credential Manager or GitHub's normal sign-in flow; do not paste tokens into commands or save them in source.

If Git requests identity, set your own name and GitHub email locally in this checkout with `git config user.name` and `git config user.email`, then repeat the commit. No code upload was performed by the assistant.

See README.md for configuration, setup choices, deployment, security boundaries and end-to-end tests. See STATUS.md for what is deployed, tested, blocked and still open.
