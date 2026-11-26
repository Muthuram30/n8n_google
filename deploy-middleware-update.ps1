[CmdletBinding()]
param([switch]$Deploy)
$ErrorActionPreference='Stop'
$project='D:\My Projects\n8n\middleware'
$stage=Join-Path $PSScriptRoot 'middleware'
$files=@('router.py','schemas.py','main.py')
$baseline=Get-Content (Join-Path $stage 'source-hashes.json') -Raw|ConvertFrom-Json
function Docker-Checked([string[]]$DockerArguments){
 # Windows PowerShell 5.1 can turn native stderr into a terminating PowerShell
 # error even when Docker exits successfully. Use Docker's exit code here.
 $ErrorActionPreference='Continue'
 $output=& docker @DockerArguments 2>&1
 if($LASTEXITCODE -ne 0){throw ('Docker command failed: '+$DockerArguments[0]+'. Check Docker Desktop access.')}
 return $output
}
foreach($name in $files){
 if((Get-FileHash -LiteralPath (Join-Path $project $name) -Algorithm SHA256).Hash -ne $baseline.$name){throw 'Live middleware changed since inspection. Reinspect before installation.'}
}
if(!$Deploy){
 Write-Output 'Plan: test staged repair, build a private image, back up and replace three middleware files, retain the old container, verify health/401/422. No workflows published.'
 return
}
$null=Docker-Checked @('info','--format','{{.ServerVersion}}')
$null=Docker-Checked @('inspect','personal-ai-middleware','--format','{{.Id}}')
$networks=(Docker-Checked @('inspect','n8n','--format','{{json .NetworkSettings.Networks}}'))|ConvertFrom-Json
if($networks.PSObject.Properties.Name -notcontains 'personal-ai-net'){throw 'n8n is not attached to personal-ai-net.'}
$envPath=Join-Path $project '.env'
$config=@{}
foreach($line in Get-Content -LiteralPath $envPath){
 if($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$'){$config[$Matches[1]]=$Matches[2].Trim().Trim('"').Trim("'")}
}
foreach($entry in @{
 N8N_DRIVE_WEBHOOK_URL='http://n8n:5678/webhook/personal-ai-drive-v1'
 N8N_CLASSROOM_WEBHOOK_URL='http://n8n:5678/webhook/personal-ai-classroom-v1'
 N8N_ASSISTANT_WEBHOOK_URL='http://n8n:5678/webhook/personal-ai-assistant'
}.GetEnumerator()){
 if($config[$entry.Key] -ne $entry.Value){throw ('Set '+$entry.Key+' to the fixed internal webhook URL before deployment.')}
}
if(!$config.MIDDLEWARE_API_KEY -or !$config.PERSONAL_AI_INTERNAL_TOKEN){throw 'Existing middleware authentication configuration is incomplete.'}
$backupResult=& (Join-Path $PSScriptRoot 'scripts\backup-n8n-workflows.ps1') -BackupDirectory (Join-Path $PSScriptRoot 'current-backups') -PassThru
if(!$backupResult.Verified){throw 'Workflow backup verification is required.'}
Push-Location $PSScriptRoot
try{
 & (Join-Path $project '.venv\Scripts\python.exe') -B -m unittest discover -s $stage -p test_*.py -q
 if($LASTEXITCODE -ne 0){throw 'Staged middleware tests failed.'}
}finally{Pop-Location}
$stamp=Get-Date -Format 'yyyyMMdd-HHmmss'
$context=Join-Path $PSScriptRoot ('work\middleware-repair-'+$stamp)
$null=New-Item -ItemType Directory -Path $context
$image='personal-ai-middleware:repair-'+$stamp
try {
 foreach($name in $files){Copy-Item -LiteralPath (Join-Path $stage $name) -Destination (Join-Path $context $name)}
 foreach($name in @('requirements.txt','Dockerfile')){Copy-Item -LiteralPath (Join-Path $project $name) -Destination (Join-Path $context $name)}
 # The temporary build context contains source and build files only.
 Write-Host 'Building the middleware image. The existing container is still running.'
 $null=Docker-Checked @('build','-t',$image,$context)
} finally {
 $contextRoot=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot 'work')).Path
 $contextItem=Get-Item -LiteralPath $context
 if($contextItem.Parent.FullName -ne $contextRoot -or $contextItem.Name -cne ('middleware-repair-'+$stamp) -or ($contextItem.Attributes -band [IO.FileAttributes]::ReparsePoint)){
  throw 'Unexpected temporary build context path.'
 }
 Remove-Item -LiteralPath $contextItem.FullName -Recurse -Force
}
$backup=Join-Path 'D:\My Projects\n8n\middleware-backups' ('before-verified-repair-'+$stamp)
$null=New-Item -ItemType Directory -Path $backup
foreach($name in $files){Copy-Item -LiteralPath (Join-Path $project $name) -Destination (Join-Path $backup $name)}
$oldName='personal-ai-middleware-before-repair-'+$stamp
$renamed=$false
$newContainer=$null
try{
 foreach($name in $files){Copy-Item -LiteralPath (Join-Path $stage $name) -Destination (Join-Path $project $name) -Force}
 $null=Docker-Checked @('rename','personal-ai-middleware',$oldName)
 $renamed=$true
 $null=Docker-Checked @('stop',$oldName)
 $newContainer=Docker-Checked @('create','--name','personal-ai-middleware','--restart','unless-stopped','--network','personal-ai-net','--env-file',$envPath,$image)
 $null=Docker-Checked @('start','personal-ai-middleware')
 Write-Host 'Running private middleware checks from the n8n container.'
 $request=@{key=$config.MIDDLEWARE_API_KEY}|ConvertTo-Json -Compress
 $probe=@'
const fs=require('fs');
(async()=>{
 const config=JSON.parse(fs.readFileSync(0,'utf8').trim());
 const base='http://personal-ai-middleware:8088';
 const health=await fetch(base+'/health',{signal:AbortSignal.timeout(5000)});
 const unauthorized=await fetch(base+'/route',{method:'POST',headers:{'Content-Type':'application/json'},body:'{}',signal:AbortSignal.timeout(5000)});
 const invalid=await fetch(base+'/route',{method:'POST',headers:{'Content-Type':'application/json','X-Middleware-Key':config.key},body:JSON.stringify({operation:'invalid_operation',session_id:'validation-test',parameters:{}}),signal:AbortSignal.timeout(5000)});
 console.log(`From n8n: health=${health.status}, missing key=${unauthorized.status}, invalid operation=${invalid.status}`);
 if(health.status!==200||unauthorized.status!==401||invalid.status!==422)process.exitCode=1;
})().catch(()=>{console.log('Private middleware probe could not complete its requests.');process.exitCode=1});
'@
 $healthy=$false
 foreach($attempt in 1..15){
  $output=& {
   $ErrorActionPreference='Continue'
   $OutputEncoding=[Text.UTF8Encoding]::new($false)
   $request | & docker exec -i n8n node -e $probe 2>&1
  }
  if($LASTEXITCODE -eq 0){$healthy=$true;break}
  Start-Sleep -Seconds 1
 }
 if(!$healthy){
  $output | Where-Object {$_ -is [string] -and $_ -match '^(From n8n: health=\d{3}, missing key=\d{3}, invalid operation=\d{3}|Private middleware probe could not complete its requests\.)$'} | Write-Host
  throw 'Private middleware health/authentication checks failed.'
 }
 Write-Output $output
 Write-Output ('Middleware installed. Old container: '+$oldName)
 Write-Output ('Previous source: '+$backup)
 Write-Output ('Workflow backup: '+$backupResult.BackupPath)
 Write-Output 'Middleware is ready for the approved workflow publication step. No workflows were published by this script.'
}catch{
 if($newContainer){
  $null=Docker-Checked @('stop','personal-ai-middleware')
  $null=Docker-Checked @('rename','personal-ai-middleware',('personal-ai-middleware-failed-'+$stamp))
 }
 if($renamed){$null=Docker-Checked @('rename',$oldName,'personal-ai-middleware');$null=Docker-Checked @('start','personal-ai-middleware')}
 foreach($name in $files){
  $liveHash=(Get-FileHash -LiteralPath (Join-Path $project $name)).Hash
  $newHash=(Get-FileHash -LiteralPath (Join-Path $stage $name)).Hash
  if($liveHash -ne $newHash -and $liveHash -ne $baseline.$name){throw 'Intervening source changes detected. Restore source manually from the recorded backup.'}
  Copy-Item -LiteralPath (Join-Path $backup $name) -Destination (Join-Path $project $name) -Force
 }
 throw 'Middleware deployment failed; the original container and source were restored. Workflow publication has not begun.'
}finally{$config.Clear();$request=$null}

