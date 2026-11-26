[CmdletBinding()]
param(
    [string]$ApiBaseUrl = 'http://localhost:5678/api/v1',
    [string]$BackupDirectory = 'C:\Users\Muthuram\n8n-backups',
    [switch]$PassThru
)

$ErrorActionPreference = 'Stop'

function Protect-WorkflowData {
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [object]$Value,

        [string]$PropertyName = '',

        [AllowNull()]
        [string]$ApiKey
    )

    $secretNamePattern = '(?i)(password|passwd|secret|token|api[-_]?key|authorization|cookie|client[-_]?secret|private[-_]?key)'

    if ($null -eq $Value) {
        return [pscustomobject]@{ Result = $null }
    }

    if ($PropertyName -match $secretNamePattern) {
        return [pscustomobject]@{ Result = '[REDACTED]' }
    }

    if ($Value -is [string]) {
        $protectedString = $Value
        if ($ApiKey -and $protectedString.Contains($ApiKey)) {
            $protectedString = $protectedString.Replace($ApiKey, '[REDACTED]')
        }

        return [pscustomobject]@{ Result = $protectedString }
    }

    if ($Value -is [System.Collections.IDictionary]) {
        $protectedDictionary = [ordered]@{}
        foreach ($key in $Value.Keys) {
            $keyText = [string]$key
            if ($keyText -match $secretNamePattern) {
                $protectedDictionary[$keyText] = '[REDACTED]'
            }
            else {
                $protectedDictionary[$keyText] = (Protect-WorkflowData -Value $Value[$key] -PropertyName $keyText -ApiKey $ApiKey).Result
            }
        }

        return [pscustomobject]@{ Result = $protectedDictionary }
    }

    if ($Value -is [pscustomobject]) {
        $protectedObject = [ordered]@{}
        $nameProperty = $Value.PSObject.Properties['name']
        $isSecretNameValueRecord = $nameProperty -and ([string]$nameProperty.Value -match $secretNamePattern)

        foreach ($property in $Value.PSObject.Properties) {
            $propertyName = $property.Name
            if (($isSecretNameValueRecord -and $propertyName -eq 'value') -or $propertyName -match $secretNamePattern) {
                $protectedObject[$propertyName] = '[REDACTED]'
            }
            else {
                $protectedObject[$propertyName] = (Protect-WorkflowData -Value $property.Value -PropertyName $propertyName -ApiKey $ApiKey).Result
            }
        }

        return [pscustomobject]@{ Result = [pscustomobject]$protectedObject }
    }

    if ($Value -is [System.Array]) {
        $protectedArray = [object[]]::new($Value.Count)
        for ($index = 0; $index -lt $Value.Count; $index++) {
            $protectedArray[$index] = [object](Protect-WorkflowData -Value $Value.GetValue($index) -PropertyName $PropertyName -ApiKey $ApiKey).Result
        }

        return [pscustomobject]@{ Result = $protectedArray }
    }

    if (($Value -is [System.Collections.IEnumerable]) -and -not ($Value -is [string])) {
        $items = @($Value)
        $protectedItems = [object[]]::new($items.Count)
        for ($index = 0; $index -lt $items.Count; $index++) {
            $protectedItems[$index] = [object](Protect-WorkflowData -Value $items[$index] -PropertyName $PropertyName -ApiKey $ApiKey).Result
        }

        return [pscustomobject]@{ Result = $protectedItems }
    }

    return [pscustomobject]@{ Result = $Value }
}

function ConvertTo-SafeFileName {
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )

    $invalidCharacters = [System.IO.Path]::GetInvalidFileNameChars()
    $safeName = $Name
    foreach ($character in $invalidCharacters) {
        $safeName = $safeName.Replace([string]$character, '_')
    }

    $safeName = $safeName.Trim().TrimEnd('.')
    if ([string]::IsNullOrWhiteSpace($safeName)) {
        return 'workflow'
    }

    return $safeName
}

function Assert-WorkflowStructure {
    param(
        [Parameter(Mandatory)]
        [object]$Original,

        [Parameter(Mandatory)]
        [object]$Saved
    )

    if (@($Saved.nodes).Count -ne @($Original.nodes).Count) {
        throw "Node count changed while exporting workflow $($Original.id)."
    }

    for ($nodeIndex = 0; $nodeIndex -lt @($Original.nodes).Count; $nodeIndex++) {
        $originalNode = @($Original.nodes)[$nodeIndex]
        $savedNode = @($Saved.nodes)[$nodeIndex]
        if ([string]$savedNode.id -ne [string]$originalNode.id -or
            [string]$savedNode.name -ne [string]$originalNode.name -or
            [string]$savedNode.type -ne [string]$originalNode.type) {
            throw "Node identity changed while exporting workflow $($Original.id)."
        }
    }

    $originalSources = @($Original.connections.PSObject.Properties)
    $savedSources = @($Saved.connections.PSObject.Properties)
    if ($savedSources.Count -ne $originalSources.Count) {
        throw "Connection source count changed while exporting workflow $($Original.id)."
    }

    foreach ($originalSource in $originalSources) {
        $savedSource = $Saved.connections.PSObject.Properties[$originalSource.Name]
        if (-not $savedSource) {
            throw "Connection source '$($originalSource.Name)' is missing from workflow $($Original.id)."
        }

        foreach ($originalType in $originalSource.Value.PSObject.Properties) {
            $savedType = $savedSource.Value.PSObject.Properties[$originalType.Name]
            if (-not $savedType) {
                throw "Connection type '$($originalType.Name)' is missing from workflow $($Original.id)."
            }

            $originalOutputs = $originalType.Value
            $savedOutputs = $savedType.Value
            if (-not ($savedOutputs -is [System.Array])) {
                throw "Connection outputs were flattened for node '$($originalSource.Name)' in workflow $($Original.id)."
            }
            if ($savedOutputs.Count -ne $originalOutputs.Count) {
                throw "Connection output count changed for node '$($originalSource.Name)' in workflow $($Original.id)."
            }

            for ($outputIndex = 0; $outputIndex -lt $originalOutputs.Count; $outputIndex++) {
                $originalEdges = $originalOutputs[$outputIndex]
                $savedEdges = $savedOutputs[$outputIndex]
                if (-not ($savedEdges -is [System.Array])) {
                    throw "Connection edge list was flattened for node '$($originalSource.Name)' output $outputIndex in workflow $($Original.id)."
                }
                if ($savedEdges.Count -ne $originalEdges.Count) {
                    throw "Connection edge count changed for node '$($originalSource.Name)' output $outputIndex in workflow $($Original.id)."
                }

                for ($edgeIndex = 0; $edgeIndex -lt $originalEdges.Count; $edgeIndex++) {
                    $originalEdge = $originalEdges[$edgeIndex]
                    $savedEdge = $savedEdges[$edgeIndex]
                    if ([string]$savedEdge.node -ne [string]$originalEdge.node -or
                        [string]$savedEdge.type -ne [string]$originalEdge.type -or
                        [int]$savedEdge.index -ne [int]$originalEdge.index) {
                        throw "Connection target changed for node '$($originalSource.Name)' in workflow $($Original.id)."
                    }
                }
            }
        }
    }
}

$apiKey = [Environment]::GetEnvironmentVariable('N8N_API_KEY', 'User')
if ([string]::IsNullOrWhiteSpace($apiKey)) {
    throw 'The Windows user environment variable N8N_API_KEY is unavailable.'
}

$headers = @{ 'X-N8N-API-KEY' = $apiKey }
$healthUri = $ApiBaseUrl.TrimEnd('/') + '/workflows?limit=1'

try {
    $null = Invoke-RestMethod -Method Get -Uri $healthUri -Headers $headers -TimeoutSec 15
}
catch {
    throw "Unable to access the n8n REST API at $ApiBaseUrl. $($_.Exception.Message)"
}

New-Item -ItemType Directory -Path $BackupDirectory -Force | Out-Null

$timestamp = Get-Date -Format 'yyyy-MM-dd-HHmm'
$archivePath = Join-Path $BackupDirectory "n8n-workflows-backup-$timestamp.zip"
if (Test-Path -LiteralPath $archivePath) {
    throw "Backup archive already exists: $archivePath"
}

$stagingPath = Join-Path $BackupDirectory "n8n-workflows-backup-$timestamp-staging"
if (Test-Path -LiteralPath $stagingPath) {
    throw "Backup staging directory already exists: $stagingPath"
}

$workflowDirectory = Join-Path $stagingPath 'workflows'
New-Item -ItemType Directory -Path $workflowDirectory -Force | Out-Null

try {
    $summaries = [System.Collections.Generic.List[object]]::new()
    $cursor = $null

    do {
        $listUri = $ApiBaseUrl.TrimEnd('/') + '/workflows?limit=100'
        if ($cursor) {
            $encodedCursor = [uri]::EscapeDataString([string]$cursor)
            $listUri += "&cursor=$encodedCursor"
        }

        $page = Invoke-RestMethod -Method Get -Uri $listUri -Headers $headers -TimeoutSec 30
        foreach ($workflow in @($page.data)) {
            $summaries.Add($workflow)
        }

        $cursor = $page.nextCursor
    } while ($cursor)

    $ids = @($summaries | ForEach-Object { [string]$_.id })
    $uniqueIds = @($ids | Sort-Object -Unique)
    if ($ids.Count -ne $uniqueIds.Count) {
        throw 'Pagination returned duplicate workflow IDs. No archive was created.'
    }

    $manifestWorkflows = [System.Collections.Generic.List[object]]::new()
    $fileNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    foreach ($summary in $summaries) {
        $workflowId = [string]$summary.id
        $detailUri = $ApiBaseUrl.TrimEnd('/') + '/workflows/' + [uri]::EscapeDataString($workflowId)
        $workflow = Invoke-RestMethod -Method Get -Uri $detailUri -Headers $headers -TimeoutSec 30

        if ([string]$workflow.id -ne $workflowId) {
            throw "Workflow ID mismatch while exporting $workflowId."
        }

        $safeWorkflow = (Protect-WorkflowData -Value $workflow -ApiKey $apiKey).Result
        $baseName = ConvertTo-SafeFileName -Name ([string]$workflow.name)
        $fileName = "$baseName--$workflowId.json"
        if (-not $fileNames.Add($fileName)) {
            throw "Duplicate workflow file name: $fileName"
        }

        $filePath = Join-Path $workflowDirectory $fileName
        $safeWorkflow | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $filePath -Encoding utf8

        # Parse the saved output immediately to verify that it is valid JSON.
        $parsed = Get-Content -LiteralPath $filePath -Raw | ConvertFrom-Json
        if ([string]$parsed.id -ne $workflowId) {
            throw "Saved workflow verification failed for $workflowId."
        }
        Assert-WorkflowStructure -Original $workflow -Saved $parsed

        $manifestWorkflows.Add([pscustomobject]@{
            id        = $workflowId
            name      = [string]$workflow.name
            active    = [bool]$workflow.active
            createdAt = $workflow.createdAt
            updatedAt = $workflow.updatedAt
            file      = "workflows/$fileName"
        })
    }

    $exportedFiles = @(Get-ChildItem -LiteralPath $workflowDirectory -File -Filter '*.json')
    if ($exportedFiles.Count -ne $summaries.Count) {
        throw "Export verification failed. API returned $($summaries.Count) workflows, but $($exportedFiles.Count) JSON files were created."
    }

    $manifest = [ordered]@{
        exportedAtUtc = (Get-Date).ToUniversalTime().ToString('o')
        apiBaseUrl     = $ApiBaseUrl
        workflowCount  = $manifestWorkflows.Count
        workflows      = $manifestWorkflows
    }

    $manifestPath = Join-Path $stagingPath 'manifest.json'
    $manifest | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $manifestPath -Encoding utf8
    $verifiedManifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    if ([int]$verifiedManifest.workflowCount -ne $exportedFiles.Count) {
        throw 'Manifest verification failed.'
    }

    Compress-Archive -Path (Join-Path $stagingPath '*') -DestinationPath $archivePath -CompressionLevel Optimal

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::OpenRead($archivePath)
    try {
        $jsonEntries = @($zip.Entries | Where-Object { $_.FullName -like '*.json' })
        $expectedJsonCount = $exportedFiles.Count + 1
        if ($jsonEntries.Count -ne $expectedJsonCount) {
            throw "ZIP verification failed. Expected $expectedJsonCount JSON entries, found $($jsonEntries.Count)."
        }

        foreach ($entry in $jsonEntries) {
            $reader = [System.IO.StreamReader]::new($entry.Open())
            try {
                $null = $reader.ReadToEnd() | ConvertFrom-Json
            }
            finally {
                $reader.Dispose()
            }
        }
    }
    finally {
        $zip.Dispose()
    }

    $backupResult = [pscustomobject]@{
        BackupPath   = $archivePath
        WorkflowCount = $exportedFiles.Count
        Verified     = $true
    }
    if ($PassThru) { $backupResult } else { $backupResult | Format-List }
}
catch {
    if (Test-Path -LiteralPath $archivePath) {
        Remove-Item -LiteralPath $archivePath -Force
    }
    throw
}
finally {
    if (Test-Path -LiteralPath $stagingPath) {
        Remove-Item -LiteralPath $stagingPath -Recurse -Force
    }
}
