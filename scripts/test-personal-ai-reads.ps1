[CmdletBinding()]
param(
    [switch]$BackendOnly,
    [ValidateSet('Gmail','Calendar','Drive','Classroom')][string[]]$Service,
    [string]$EnvFile = 'D:\My Projects\n8n\middleware\.env'
)

$ErrorActionPreference = 'Stop'
$runId = 'read-audit-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + ([guid]::NewGuid().ToString('N').Substring(0, 8))
$gmailKeyword = "n8n-no-match-$runId"
$cases = @(
    @{ service='Gmail'; path='personal-ai-assistant'; operation='gmail_read'; parameters=@{keyword=$gmailKeyword; unread=$false; limit=1} },
    @{ service='Calendar'; path='personal-ai-assistant'; operation='calendar_read'; parameters=@{range='today'; calendar_id='primary'; timezone='Asia/Kolkata'} },
    @{ service='Drive'; path='personal-ai-drive-v1'; operation='drive_list'; parameters=@{folder_id='CONFIGURE_N8N_DRIVE_ROOT_FOLDER_ID'; limit=1} },
    @{ service='Classroom'; path='personal-ai-classroom-v1'; operation='classroom_list_courses'; parameters=@{} }
)
if ($Service) { $cases = @($cases | Where-Object { $_.service -in $Service }) }
$envFile = $EnvFile
$keyName = if ($BackendOnly) { 'PERSONAL_AI_INTERNAL_TOKEN' } else { 'MIDDLEWARE_API_KEY' }
$token = $null
foreach ($line in Get-Content -LiteralPath $envFile) {
    if ($line -match ('^\s*' + $keyName + '\s*=\s*(.*)$')) {
        $token = $Matches[1].Trim().Trim('"').Trim("'")
    }
}
if (!$token) { throw ('Middleware configuration is missing ' + $keyName + '.') }

Write-Host ('Read-only test run ' + $runId)
if ($BackendOnly) {
    $headers = @{ 'X-Personal-AI-Token' = $token }
    try {
        foreach ($case in $cases) {
            $timer = [Diagnostics.Stopwatch]::StartNew()
            $url = 'http://localhost:5678/webhook/' + $case.path
            $body = @{operation=$case.operation; parameters=$case.parameters; session_id=($runId + '-' + $case.service)} | ConvertTo-Json -Depth 8
            try {
                $response = Invoke-RestMethod $url -Method Post -Headers $headers -ContentType 'application/json' -Body $body -TimeoutSec 55
                if ($response -is [array] -and $response.Count -eq 1) { $response = $response[0] }
                if ($response.json -and !$response.success) { $response = $response.json }
                $success = ($response.success -eq $true -and $null -ne $response.result -and !$response.error)
                $status = if ($success) { 'completed' } else { 'failed' }
                $errorCode = if ($success) { $null } elseif ($response.error_code -cmatch '^[A-Z_]{1,48}$') { $response.error_code } else { 'UNVERIFIED_RESULT' }
                [pscustomobject]@{Service=$case.service; HTTP=200; Seconds=[Math]::Round($timer.Elapsed.TotalSeconds,2); Status=$status; ErrorCode=$errorCode }
            }
            catch {
                $httpStatus = if ($_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { $null }
                [pscustomobject]@{Service=$case.service; HTTP=$httpStatus; Seconds=[Math]::Round($timer.Elapsed.TotalSeconds,2); Status='failed'; ErrorCode='REQUEST_FAILED' }
            }
        }
    }
    finally { $headers.Clear(); $token = $null }
    return
}

$probe = @'
const fs = require('fs');
const base = 'http://personal-ai-middleware:8088';
const print = value => console.log(JSON.stringify(value));

async function post(data, key) {
  const headers = {'Content-Type': 'application/json'};
  if (key) headers['X-Middleware-Key'] = key;
  return fetch(base + '/route', {
    method: 'POST', headers, body: JSON.stringify(data), signal: AbortSignal.timeout(55000),
  });
}

(async () => {
  const {key, cases, runId} = JSON.parse(fs.readFileSync(0, 'utf8').trim());
  const health = await fetch(base + '/health', {signal: AbortSignal.timeout(5000)});
  const missing = await post({});
  const invalid = await post({operation: 'invalid_operation', session_id: runId}, key);
  print({type: 'preflight', health: health.status, missingKey: missing.status, invalidOperation: invalid.status});
  if (health.status !== 200 || missing.status !== 401 || invalid.status !== 422) {
    process.exitCode = 1;
    return;
  }
  for (const test of cases) {
    const start = Date.now();
    try {
      const response = await post({operation: test.operation, parameters: test.parameters,
        session_id: runId + '-' + test.service}, key);
      const data = await response.json();
      const success = response.ok && data.status === 'completed' && data.result?.success === true;
      const errorCode = /^[A-Z_]{1,48}$/.test(data.error_code) ? data.error_code : 'UNVERIFIED_RESULT';
      print({type: 'service', service: test.service, http: response.status, seconds: (Date.now() - start) / 1000,
        status: success ? 'completed' : 'failed', errorCode: success ? null : errorCode});
      if (!success) process.exitCode = 1;
    } catch {
      print({type: 'service', service: test.service, seconds: (Date.now() - start) / 1000,
        status: 'failed', errorCode: 'REQUEST_FAILED'});
      process.exitCode = 1;
    }
  }
})().catch(() => { print({type: 'runner_failure'}); process.exitCode = 1; });
'@

$inputData = @{ key=$token; cases=$cases; runId=$runId } | ConvertTo-Json -Depth 8 -Compress
try {
    $output = & {
        $ErrorActionPreference = 'Continue'
        $OutputEncoding = [Text.UTF8Encoding]::new($false)
        $inputData | & docker exec -i n8n node -e $probe 2>&1
    }
    $dockerExit = $LASTEXITCODE
    $reports = @($output | Where-Object { $_ -is [string] -and $_.StartsWith('{') } | ConvertFrom-Json)
    if (!$reports.Count -or $reports.type -contains 'runner_failure') {
        throw 'Docker access or the private n8n-to-middleware connection failed.'
    }
    foreach ($report in $reports | Where-Object type -eq 'preflight') {
        Write-Host ('Private middleware HTTP checks: health={0}, missing key={1}, invalid operation={2}' -f $report.health, $report.missingKey, $report.invalidOperation)
    }
    $reports | Where-Object type -eq 'service' | Select-Object Service,HTTP,Seconds,Status,ErrorCode | Format-Table -AutoSize
    if ($dockerExit -ne 0) { exit 1 }
}
finally { $inputData = $null; $token = $null }
