[CmdletBinding()]
param([string]$ReleaseDirectory=(Split-Path $PSScriptRoot -Parent),[Parameter(Mandatory)][string]$BackupZip)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$root=(Resolve-Path -LiteralPath $ReleaseDirectory).Path
$files=@(Get-ChildItem -LiteralPath $root -File -Recurse|Where-Object{
 $rel=$_.FullName.Substring($root.Length+1)
 $rel -notmatch '^(backups|maintenance-runs|work|__pycache__)[\\/]' -and $rel -notmatch '[\\/](__pycache__|\.venv|logs)[\\/]' -and $_.Name -ne '.env' -and $_.Extension -notin @('.zip','.pyc') -and $_.Name -ne 'SHA256SUMS.json'
})
$hashes=@($files|ForEach-Object{@{file=$_.FullName.Substring($root.Length+1).Replace('\','/');sha256=(Get-FileHash -LiteralPath $_.FullName).Hash}})
$hashPath=Join-Path $root 'SHA256SUMS.json'; ConvertTo-Json -InputObject $hashes -Depth 5|Set-Content $hashPath -Encoding utf8
$files+=Get-Item $hashPath
# Check known local secrets without printing their values or matching lines.
$secrets=@([Environment]::GetEnvironmentVariable('N8N_API_KEY','User'))
$privateEnv='D:\My Projects\n8n\middleware\.env'
if(Test-Path $privateEnv){foreach($line in Get-Content $privateEnv){if($line -match '^(MIDDLEWARE_API_KEY|PERSONAL_AI_INTERNAL_TOKEN)=(.+)$'){$secrets+=$Matches[2].Trim().Trim('"').Trim("'")}}}
foreach($file in $files){$txt=Get-Content -LiteralPath $file.FullName -Raw; foreach($secret in $secrets){if($secret -and $secret.Length -ge 12 -and $txt.Contains($secret)){throw 'Secret scan failed; archive was not updated'}}}
$zip=[IO.Compression.ZipFile]::Open($BackupZip,[IO.Compression.ZipArchiveMode]::Update)
try{foreach($file in $files){$name=$file.FullName.Substring($root.Length+1).Replace('\','/');$entry=$zip.GetEntry($name);if($entry){$entry.Delete()};$null=[IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,$file.FullName,$name,[IO.Compression.CompressionLevel]::Optimal)}}finally{$zip.Dispose()}
$zip=[IO.Compression.ZipFile]::OpenRead($BackupZip)
try{
 $jsonCount=0
 foreach($entry in $zip.Entries){if($entry.FullName -match '(^|/)\.env$|\.pyc$|(^|/)\.venv/'){throw 'Private/runtime file in package'}; if($entry.FullName -like '*.json'){$reader=[IO.StreamReader]::new($entry.Open());try{$null=$reader.ReadToEnd()|ConvertFrom-Json;$jsonCount++}finally{$reader.Dispose()}}}
 foreach($record in $hashes){$entry=$zip.GetEntry($record.file);if(!$entry){throw 'Missing packaged file'};$stream=$entry.Open();$sha=[Security.Cryptography.SHA256]::Create();try{$actual=([BitConverter]::ToString($sha.ComputeHash($stream))).Replace('-','');if($actual -ne $record.sha256){throw 'Package hash mismatch'}}finally{$stream.Dispose();$sha.Dispose()}}
 $manifestEntry=$zip.GetEntry('manifest.json');$reader=[IO.StreamReader]::new($manifestEntry.Open());try{$manifest=$reader.ReadToEnd()|ConvertFrom-Json}finally{$reader.Dispose()}
 foreach($w in $manifest.workflows){if(!$zip.GetEntry($w.file)){throw 'Workflow missing'}}
 [pscustomobject]@{BackupZip=$BackupZip;Workflows=$manifest.workflowCount;PackageFiles=$files.Count;ValidJsonFiles=$jsonCount;SecretsExcluded=$true;Verified=$true}
}finally{$zip.Dispose();$secrets=$null}
