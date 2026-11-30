[CmdletBinding()]
param([ValidateSet('Wizard','All','Plan','Install','Workflows','Publish','Verify','CleanCompleted')][string]$Mode='Wizard',
 [ValidateSet('gmail','calendar','drive','classroom')][string[]]$Services,
 [string]$ApiBase='http://localhost:5678/api/v1',[string]$ProjectDirectory=$PSScriptRoot,
 [switch]$ImportNew,[switch]$Gpu)
$ErrorActionPreference='Stop'
function Docker([string[]]$Arguments){ & docker @Arguments; if($LASTEXITCODE -ne 0){throw ('Docker failed: '+$Arguments[0])} }
function Yes([string]$Question){(Read-Host ($Question+' [yes/no]')) -ceq 'yes'}
function Api([string]$Path,[string]$Method='GET',$Body=$null){
 $args=@{Uri=$ApiBase.TrimEnd('/')+$Path;Method=$Method;Headers=$script:Headers;TimeoutSec=30}
 if($null -ne $Body){$args.ContentType='application/json; charset=utf-8';$args.Body=[Text.Encoding]::UTF8.GetBytes(($Body|ConvertTo-Json -Depth 100 -Compress))}
 Invoke-RestMethod @args
}
function Read-All([string]$Path){$out=@();$cursor=$null;do{$u=$Path+'?limit=100';if($cursor){$u+='&cursor='+[uri]::EscapeDataString($cursor)};$p=Api $u;$out+=@($p.data);$cursor=$p.nextCursor}while($cursor);return $out}
if(!$Services){
 Write-Host 'Personal AI setup: choose any combination of services.'
 Write-Host '1 Gmail | 2 Calendar/Meet | 3 Drive | 4 Classroom | A All'
 $pick=Read-Host 'Numbers separated by commas'
 if($pick -match '^(?i)a(ll)?$'){$Services=@('gmail','calendar','drive','classroom')}
 else{$map=@{'1'='gmail';'2'='calendar';'3'='drive';'4'='classroom'};$Services=@($pick.Split(',')|ForEach-Object{if(!$map.ContainsKey($_.Trim())){throw 'Invalid selection'};$map[$_.Trim()]}|Select-Object -Unique)}
}
Write-Host ('Selected: '+($Services -join ', '))
if($Mode -eq 'Wizard'){
 $choices=@{'1'='Plan';'2'='Install';'3'='Workflows';'4'='Verify';'5'='Publish';'6'='CleanCompleted';'7'='All'}
 Write-Host '1 Plan | 2 Containers | 3 Workflow drafts | 4 Read tests | 5 Publish | 6 Clear completed | 7 Sequential setup'
 $pick=Read-Host 'Choose a phase'
 if(!$choices.ContainsKey($pick)){throw 'Invalid phase'};$Mode=$choices[$pick]
}
if($Mode -eq 'All'){
 foreach($phase in @('Install','Workflows','Verify','Publish')){
  & $PSCommandPath -Mode $phase -Services $Services -ApiBase $ApiBase -ProjectDirectory $ProjectDirectory -ImportNew:$ImportNew -Gpu:$Gpu
  if($phase -eq 'Install' -and (![Environment]::GetEnvironmentVariable('N8N_API_KEY','User') -or !(Test-Path (Join-Path $ProjectDirectory 'middleware/.env')))){throw 'Complete owner, API-key and private .env setup before resuming Workflows'}
 }
 return
}
if($Mode -eq 'Plan'){Write-Host 'Plan only. Install sets up private containers; Workflows saves drafts; Publish asks again; Verify runs read-only checks. See README.md.';return}
if($Mode -eq 'Install'){
 if(!(Get-Command docker -ErrorAction SilentlyContinue)){
  if(!(Yes 'Docker Desktop is missing. Install the official Docker.DockerDesktop package with winget?')){throw 'Docker installation declined'}
  & winget install --exact --id Docker.DockerDesktop --source winget
  if($LASTEXITCODE -ne 0){throw 'Docker installation failed'}
  Write-Host 'Open Docker Desktop, complete its first-run requirements and restart this script. No volumes were changed.';return
 }
 Docker @('info','--format','{{.ServerVersion}}')
 $containers=@(& docker ps -a --format '{{.Names}}')
 if($containers -notcontains 'n8n'){
  if(!(Yes 'Create a local-only n8n container using n8n_data (preserving it if present)?')){throw 'Container creation declined'}
  Docker @('volume','create','n8n_data')
  Docker @('run','-d','--name','n8n','--restart','unless-stopped','-p','127.0.0.1:5678:5678','-e','TZ=Asia/Kolkata','-e','GENERIC_TIMEZONE=Asia/Kolkata','-v','n8n_data:/home/node/.n8n','docker.n8n.io/n8nio/n8n:2.44.6')
 } else {Docker @('start','n8n')}
 if(@(& docker network ls --format '{{.Name}}') -notcontains 'personal-ai-net'){Docker @('network','create','personal-ai-net')}
 $net=(& docker inspect n8n --format '{{json .NetworkSettings.Networks}}')|ConvertFrom-Json
 if($net.PSObject.Properties.Name -notcontains 'personal-ai-net'){Docker @('network','connect','personal-ai-net','n8n')}
 if($containers -notcontains 'ollama'){
  if(Yes 'Create Ollama with loopback port and persistent model storage?'){
   $args=@('run','-d','--name','ollama','--restart','unless-stopped','-p','127.0.0.1:11434:11434','-v','ollama_models:/root/.ollama','-e','OLLAMA_NUM_PARALLEL=1','-e','OLLAMA_MAX_LOADED_MODELS=1','-e','OLLAMA_KEEP_ALIVE=30m','-e','OLLAMA_FLASH_ATTENTION=1','-e','OLLAMA_KV_CACHE_TYPE=q8_0')
   if($Gpu){$args+=@('--gpus','all')}; $args+='ollama/ollama:latest';Docker $args
  }
 } else {Docker @('start','ollama')}
 if(Yes 'Check/download qwen3:1.7b and qwen3.5:4b local models (approximately 5 GB if both missing)?'){
  $models=(& docker exec ollama ollama list | Out-String)
  foreach($model in @('qwen3:1.7b','qwen3.5:4b')){if($models -notmatch [regex]::Escape($model)){Docker @('exec','ollama','ollama','pull',$model)}}
 }
 $envFile=Join-Path $ProjectDirectory 'middleware/.env'
 if(!(Test-Path -LiteralPath $envFile)){Copy-Item (Join-Path $ProjectDirectory 'middleware/.env.example') $envFile;Write-Host 'Created blank .env. Set the two secrets privately, create matching n8n credentials, then rerun Install.';return}
 $envLines=Get-Content -LiteralPath $envFile
 foreach($key in @('MIDDLEWARE_API_KEY','PERSONAL_AI_INTERNAL_TOKEN')){if(!($envLines -match ('^'+$key+'=.+$'))){throw ('Configure '+$key+' privately before installing middleware')}}
 $envLines=@($envLines|Where-Object{$_ -notmatch '^ENABLED_SERVICES='})+('ENABLED_SERVICES='+($Services -join ','))
 $envLines|Set-Content -LiteralPath $envFile -Encoding ascii
 if($containers -contains 'personal-ai-middleware'){
  if(!(Yes 'Replace/restart existing middleware using the tested update and rollback script?')){return}
  & "$PSScriptRoot/deploy-middleware-update.ps1" -Deploy
  return
 }
 Push-Location $ProjectDirectory
 try{Docker @('compose','build','personal-ai-middleware');Docker @('compose','up','-d','personal-ai-middleware')}finally{Pop-Location}
 Write-Host 'Containers prepared. Google OAuth, Header Auth and owner/API-key setup remain manual. Existing n8n encryption settings and Cloudflare were not changed.';return
}
$script:Headers=@{'X-N8N-API-KEY'=[Environment]::GetEnvironmentVariable('N8N_API_KEY','User')}
if(!$Headers['X-N8N-API-KEY']){throw 'Set the Windows user N8N_API_KEY privately first'}
try{
 if($Mode -eq 'CleanCompleted'){& "$PSScriptRoot/scripts/clear-completed.ps1" -ApiBase $ApiBase -Apply;return}
 if($Mode -eq 'Verify'){& "$PSScriptRoot/scripts/test-personal-ai-reads.ps1" -EnvFile (Join-Path $ProjectDirectory 'middleware/.env') -Service @($Services|ForEach-Object{(Get-Culture).TextInfo.ToTitleCase($_)});return}
 $all=@(Read-All '/workflows')
 $manifest=Get-Content "$PSScriptRoot/snapshot/manifest.json" -Raw|ConvertFrom-Json
 $names=@('Telegram Confirmation Listener','Local AI Telegram Assistant','Personal AI - n8n Chat Interface')
 foreach($s in $Services){$names+=@{gmail='Gmail Test-Telegram Confirmation Listener';calendar='Google Calendar & Meet - Integration';drive='Google Drive - n8n Workspace Only';classroom='Google Classroom - Integration'}[$s]}
 # Gmail Test is a test harness: never publish it as an entry point.
 $names=@('Google Calendar & Meet - Integration','Google Drive - n8n Workspace Only','Google Classroom - Integration','Telegram Confirmation Listener','Local AI Telegram Assistant','Personal AI - n8n Chat Interface')
 # All providers are shared workflow dependencies. Selection gates middleware;
 # existing Telegram branches are preserved, never silently disabled.
 if($Mode -eq 'Publish'){
  if(!(Yes 'Publish the selected reviewed workflows now (dependencies first)?')){return}
  $order=@('Google Calendar & Meet - Integration','Google Drive - n8n Workspace Only','Google Classroom - Integration','Telegram Confirmation Listener','Local AI Telegram Assistant','Personal AI - n8n Chat Interface')
  foreach($name in $order|Where-Object{$_ -in $names}){$w=@($all|Where-Object name -eq $name);if($w.Count -ne 1){throw ('Expected one workflow: '+$name)};$live=Api ('/workflows/'+$w[0].id);if($live.activeVersionId -ne $live.versionId){$null=Api ('/workflows/'+$live.id+'/publish') 'POST' @{versionId=$live.versionId}};Write-Host ('Published/current: '+$name)};return
 }
 $backup=& "$PSScriptRoot/scripts/backup-n8n-workflows.ps1" -ApiBaseUrl $ApiBase -BackupDirectory "$PSScriptRoot/backups" -PassThru
 if(!$backup.Verified){throw 'Verified backup required'}
 $idMap=@{};$selected=@($manifest.workflows|Where-Object{$_.name -in $names})
 foreach($def in $manifest.workflows){$match=@($all|Where-Object name -eq $def.name);if($match.Count -gt 1){throw 'Duplicate workflow names need manual resolution'};if($match.Count -eq 1){$idMap[$def.id]=$match[0].id}}
 # Resolve private settings before creating any workflow drafts.
 $draftSources=@{}
 $telegramChatId=([string]$env:N8N_TELEGRAM_CHAT_ID).Trim()
 $driveRootFolderId=([string]$env:N8N_DRIVE_ROOT_FOLDER_ID).Trim()
 foreach($def in $selected){
  if($idMap[$def.id]){
   $live=Api ('/workflows/'+$idMap[$def.id])
   if($live.nodes.Count -gt 0){Write-Host ('Preserved existing workflow: '+$def.name);continue}
  }elseif(!$ImportNew){
   throw ('Missing '+$def.name+'. Use -ImportNew only on a fresh installation.')
  }
  $sourceText=Get-Content (Join-Path "$PSScriptRoot/snapshot" $def.file) -Raw
  if($sourceText.Contains('CONFIGURE_TELEGRAM_CHAT_ID')){
   if($telegramChatId -notmatch '^-?[1-9][0-9]{0,15}$'){throw 'Set N8N_TELEGRAM_CHAT_ID in your PowerShell session before importing the Telegram drafts.'}
   $sourceText=$sourceText.Replace('CONFIGURE_TELEGRAM_CHAT_ID',$telegramChatId)
  }
  if($sourceText.Contains('CONFIGURE_N8N_DRIVE_ROOT_FOLDER_ID')){
   if($driveRootFolderId -notmatch '^[A-Za-z0-9_-]{10,}$'){throw 'Set N8N_DRIVE_ROOT_FOLDER_ID to your private n8n folder ID before importing the Drive draft.'}
   $sourceText=$sourceText.Replace('CONFIGURE_N8N_DRIVE_ROOT_FOLDER_ID',$driveRootFolderId)
  }
  $draftSources[$def.id]=$sourceText|ConvertFrom-Json
 }
 foreach($def in $selected){
  if(!$idMap[$def.id]){
   $n=Api '/workflows' 'POST' @{name=$def.name;nodes=@();connections=@{};settings=@{executionOrder='v1'}}
   $idMap[$def.id]=$n.id
  }
 }
 $tables=@(Read-All '/data-tables');$table=@($tables|Where-Object name -eq 'PendingConfirmations')
 if($table.Count -eq 0 -and $ImportNew){
  $cols=@('request_id','chat_id','task','priority','status','action','params_json','expires_at')|ForEach-Object{@{name=$_;type='string'}}
  $table=@(Api '/data-tables' 'POST' @{name='PendingConfirmations';columns=@($cols)})
 }
 if($table.Count -ne 1){throw 'Expected exactly one PendingConfirmations table. Resolve duplicates manually.'}
 foreach($def in $selected){
  if(!$draftSources.ContainsKey($def.id)){continue}
  $live=Api ('/workflows/'+$idMap[$def.id])
  if($live.nodes.Count -gt 0){Write-Host ('Preserved existing workflow: '+$def.name);continue}
  $json=$draftSources[$def.id]|ConvertTo-Json -Depth 100
  foreach($old in $idMap.Keys){$json=$json.Replace($old,$idMap[$old])};$json=$json.Replace('bqJFyooD3HYmCF5s',$table[0].id);$source=$json|ConvertFrom-Json
  foreach($node in $source.nodes){$node.PSObject.Properties.Remove('credentials')}
  $null=Api ('/workflows/'+$live.id+'?publishIfActive=false') 'PUT' @{name=$source.name;nodes=$source.nodes;connections=$source.connections;settings=$source.settings}
  Write-Host ('Imported inactive draft; attach credentials: '+$source.name)
 }
 Write-Host 'Draft import complete. Existing nonempty workflows were preserved. Review all dependency IDs and credentials before publishing.'
}finally{$Headers.Clear()}
