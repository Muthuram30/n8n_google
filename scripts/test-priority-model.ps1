param([string]$CasesPath)
$ErrorActionPreference='Stop'
$out=@()
foreach($c in Get-Content -LiteralPath $CasesPath -Raw|ConvertFrom-Json){
 $timer=[Diagnostics.Stopwatch]::StartNew()
 try{$r=Invoke-RestMethod 'http://127.0.0.1:11434/api/chat' -Method Post -ContentType 'application/json' -Body ($c.body|ConvertTo-Json -Depth 30 -Compress) -TimeoutSec 90;$p=$r.message.content|ConvertFrom-Json;$out+=[pscustomobject]@{Expected=$c.expected;ModelPriority=$p.priority;Passed=($p.priority -eq $c.expected);Seconds=[math]::Round($timer.Elapsed.TotalSeconds,2)}}
 catch{$out+=[pscustomobject]@{Expected=$c.expected;ModelPriority='unavailable';Passed=$false;Seconds=[math]::Round($timer.Elapsed.TotalSeconds,2)}}
}
$out
