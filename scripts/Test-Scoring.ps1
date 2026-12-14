$ErrorActionPreference='Stop'
$Batch=Join-Path $env:TEMP ('scoring-'+[guid]::NewGuid().ToString('N'))
$Root=Split-Path $PSScriptRoot
$Weights=Get-Content "$Root/evaluation/weights.json" -Raw | ConvertFrom-Json
$Matrix=@(& "$PSScriptRoot/Invoke-Trials.ps1")
if($Matrix.Count -ne 30){throw 'Unexpected number of trials'}
$Types='Verified','Build failed','Tests failed','Missing output','Timeout','Unverified'
try{
    [void][IO.Directory]::CreateDirectory($Batch)
    $Matrix | ConvertTo-Json | Set-Content "$Batch/matrix.json"
    for($Index=0;$Index -lt $Types.Count;$Index++){
        $Dir=Join-Path $Batch $Matrix[$Index].Name
        [void][IO.Directory]::CreateDirectory($Dir)
        if($Index -ne 3){'Sample submission' | Set-Content "$Dir/answer.txt"}
        @{exitCode=0;timedOut=($Index -eq 4)} | ConvertTo-Json | Set-Content "$Dir/result.json"
        if($Index -eq 5){continue}
        @{buildExitCode=[int]($Index -eq 1);runnerExitCode=[int]($Index -eq 2)
          acceptancePassed=$true;evidence='Fixture';points=$Weights} | ConvertTo-Json | Set-Content "$Dir/review.json"
    }
    & "$PSScriptRoot/Export-Report.ps1" -Batch $Batch -Output $Batch | Out-Null
    $Rows=Get-Content "$Batch/trials.json" -Raw | ConvertFrom-Json
    if($Rows.Count -ne 30 -or $Rows[0].score -ne 100){throw 'Invalid report'}
    for($Index=0;$Index -lt $Types.Count;$Index++){
        if($Rows[$Index].status -ne $Types[$Index]){throw "Unexpected status for $Index"}
        if($Index -gt 0 -and $null -ne $Rows[$Index].score){throw 'Awarded points without evidence'}
    }
    if($Rows[6].status -ne 'Pending'){throw 'Missing result should remain pending'}
    'PASS scoring, failed builds, failed tests, timeouts and missing evidence'
}finally{
    if((Split-Path $Batch -Leaf) -match '^scoring-[0-9a-f]{32}$' -and (Test-Path -LiteralPath $Batch)){
        Remove-Item -LiteralPath $Batch -Recurse -Force
    }
}
