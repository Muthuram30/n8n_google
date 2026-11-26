[CmdletBinding()]
param([switch]$Apply,[switch]$Publish,[string]$Workspace=(Split-Path $PSScriptRoot -Parent))
$ErrorActionPreference='Stop'
$h=@{'X-N8N-API-KEY'=[Environment]::GetEnvironmentVariable('N8N_API_KEY','User')}
try {
 $base='http://localhost:5678/api/v1/workflows/q8Hl7Ba6n0kid8vn'
 if(!$Apply){Write-Output 'Plan: strengthen priority prompt/schema and validate priority deterministically. Use -Apply; publication requires -Publish.';return}
 $backup=& "$Workspace/scripts/backup-n8n-workflows.ps1" -BackupDirectory "$Workspace/backups" -PassThru
 if(!$backup.Verified){throw 'Backup required'}
 $live=Invoke-RestMethod $base -Headers $h -TimeoutSec 20
 $run=Join-Path $Workspace ('maintenance-runs/priority-'+(Get-Date -Format 'yyyyMMdd-HHmmss'))
 New-Item -ItemType Directory -Force $run|Out-Null
 $live|ConvertTo-Json -Depth 100|Set-Content (Join-Path $run 'q8Hl7Ba6n0kid8vn.json') -Encoding utf8
 & node (Join-Path $Workspace 'build-priority-fix.js') $run
 if($LASTEXITCODE -ne 0){throw 'Priority candidate validation failed'}
 $prior=$live
 $w=Get-Content (Join-Path $run 'assistant-candidate.json') -Raw|ConvertFrom-Json
 $current=Invoke-RestMethod $base -Headers $h -TimeoutSec 20
 if($current.versionId -ne $prior.versionId){throw 'Intervening edits detected'}
 if(($w|ConvertTo-Json -Depth 100 -Compress) -eq ($live|ConvertTo-Json -Depth 100 -Compress)){Write-Host 'Priority policy already configured; no workflow change.';return}
 $payload=@{name=$w.name;nodes=$w.nodes;connections=$w.connections;settings=$w.settings}|ConvertTo-Json -Depth 100 -Compress
 $after=Invoke-RestMethod ($base+'?publishIfActive=false') -Headers $h -Method Put -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($payload)) -TimeoutSec 30
 if($after.activeVersionId -ne $live.activeVersionId){throw 'Unexpected published-version change'}
 $saved=Invoke-RestMethod $base -Headers $h -TimeoutSec 20
 foreach($name in @('Validate Assistant Action','Ollama Action Classifier','Validate Private Assistant Input')){
  $a=$w.nodes|Where-Object name -eq $name;$b=$saved.nodes|Where-Object name -eq $name
  if(($a.parameters|ConvertTo-Json -Depth 50 -Compress) -ne ($b.parameters|ConvertTo-Json -Depth 50 -Compress)){throw 'Saved parameters differ'}
 }
 if($Publish){$null=Invoke-RestMethod ($base+'/publish') -Headers $h -Method Post -ContentType 'application/json' -Body (@{versionId=$saved.versionId}|ConvertTo-Json) -TimeoutSec 30}
 $check=Invoke-RestMethod $base -Headers $h -TimeoutSec 20
 [pscustomobject]@{Workflow=$check.name;Id=$check.id;Published=($check.versionId -eq $check.activeVersionId);Verified=$true;Backup=$backup.BackupPath}
} finally {$h.Clear()}
