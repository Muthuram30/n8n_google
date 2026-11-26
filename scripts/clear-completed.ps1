[CmdletBinding()]
param([switch]$Apply,[string]$ApiBase='http://localhost:5678/api/v1',[string]$TableId='bqJFyooD3HYmCF5s',[string]$ArchiveDirectory=(Join-Path $PSScriptRoot '../../row-archives'))
$ErrorActionPreference='Stop'
$h=@{'X-N8N-API-KEY'=[Environment]::GetEnvironmentVariable('N8N_API_KEY','User')}
try {
 $rows=@(); $cursor=$null
 do { $url="$ApiBase/data-tables/$TableId/rows?limit=100"; if($cursor){$url+='&cursor='+[uri]::EscapeDataString($cursor)}; $p=Invoke-RestMethod $url -Headers $h -TimeoutSec 20; $rows+=@($p.data); $cursor=$p.nextCursor } while($cursor)
 $done=@($rows|Where-Object {$_.status -cin @('done','finished','completed')})
 if(!$Apply){[pscustomobject]@{Mode='Plan';Completed=$done.Count;Preserved=$rows.Count-$done.Count};return}
 New-Item -ItemType Directory -Force $ArchiveDirectory|Out-Null
 $archive=Join-Path $ArchiveDirectory ('completed-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'.json')
 ConvertTo-Json -InputObject $done -Depth 80|Set-Content -LiteralPath $archive -Encoding utf8
 if(@(Get-Content $archive -Raw|ConvertFrom-Json).Count -ne $done.Count){throw 'Row archive verification failed'}
 foreach($row in $done){
  $filter=@{type='and';filters=@(@{columnName='id';condition='eq';value=$row.id},@{columnName='request_id';condition='eq';value=$row.request_id},@{columnName='status';condition='eq';value=$row.status})}|ConvertTo-Json -Depth 8 -Compress
  $null=Invoke-RestMethod ("$ApiBase/data-tables/$TableId/rows/delete?filter="+[uri]::EscapeDataString($filter)) -Method Delete -Headers $h -TimeoutSec 20
 }
 $remaining=Invoke-RestMethod "$ApiBase/data-tables/$TableId/rows?limit=100" -Headers $h -TimeoutSec 20
 if(@($remaining.data|Where-Object {$_.id -in $done.id}).Count){throw 'Deletion verification failed'}
 foreach($row in @($rows|Where-Object {$_.id -notin $done.id})){if($row.id -notin $remaining.data.id){throw 'A preserved row is missing'}}
 [pscustomobject]@{Removed=$done.Count;Preserved=$remaining.data.Count;Archive=$archive;Verified=$true}
} finally {$h.Clear()}
