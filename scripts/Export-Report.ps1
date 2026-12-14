param([Parameter(Mandatory)][string]$Batch,[string]$Output=(Join-Path (Split-Path $PSScriptRoot) 'reports'))
$ErrorActionPreference='Stop'
$Weights=Get-Content "$PSScriptRoot/../evaluation/weights.json" -Raw | ConvertFrom-Json -AsHashtable
$Matrix=Get-Content "$Batch/matrix.json" -Raw | ConvertFrom-Json
$Rows=foreach($Trial in $Matrix){
 $Dir=Join-Path $Batch $Trial.Name
 $Result=$null
 $Review=$null
 $Points=$null
 $Status='Pending'
 $Hash=$null
 if(Test-Path "$Dir/result.json"){
  $Result=Get-Content "$Dir/result.json" -Raw | ConvertFrom-Json
  if(Test-Path "$Dir/request.txt"){$Hash=(Get-FileHash "$Dir/request.txt").Hash}
  if($Trial.RequestHash -and $Hash -ne $Trial.RequestHash){$Status='Input mismatch'}
  elseif($Result.timedOut){$Status='Timeout'}
  elseif($Result.exitCode -ne 0){$Status='Agent failure'}
  elseif(!(Test-Path "$Dir/answer.txt") -or !(Get-Item "$Dir/answer.txt").Length){$Status='Missing output'}
  else{$Status='Unverified'}
 }
 if($Status -eq 'Unverified' -and (Test-Path "$Dir/review.json")){
  $Review=Get-Content "$Dir/review.json" -Raw | ConvertFrom-Json
  if($null -ne $Review.buildExitCode -and $Review.buildExitCode -ne 0){$Status='Build failed'}
  elseif(($null -ne $Review.runnerExitCode -and $Review.runnerExitCode -ne 0) -or ($Review.acceptancePassed -is [bool] -and !$Review.acceptancePassed)){$Status='Tests failed'}
  elseif($Review.buildExitCode -eq 0 -and $Review.runnerExitCode -eq 0 -and $Review.acceptancePassed -is [bool] -and $Review.acceptancePassed -and $Review.evidence){
   $Points=0
   foreach($Key in $Weights.Keys){
    $Value=$Review.points.$Key
    if($null -eq $Value){$Points=$null;break}
    if($Value -is [string] -or $Value -is [bool] -or $Value -lt 0 -or $Value -gt $Weights[$Key]){throw "Invalid $Key for $($Trial.Name)"}
    $Points+=$Value
   }
   if($null -ne $Points){$Status='Verified'}
  }
 }
 [pscustomobject]@{
  name=$Trial.Name; scenario=$Trial.Scenario; approach=$Trial.Kit; model=$Trial.Model; budgetSeconds=$Trial.Seconds
  status=$Status; score=$Points; durationSeconds=$Result.durationSeconds
  inputTokens=$Result.tokens.input_tokens; outputTokens=$Result.tokens.output_tokens; cost=$Review.cost
  compilationAttempts=($Result.compilationAttempts ?? 0)+($Review.compilationAttempts ?? 0)
  humanInterventions=($Result.humanInterventions ?? 0)+($Review.humanInterventions ?? 0)
  requestHash=$Hash
 }
}
[void][IO.Directory]::CreateDirectory($Output)
ConvertTo-Json -InputObject @($Rows) -Depth 6 | Set-Content "$Output/trials.json"
$Lines=@('# Comparative results','','A dash indicates unavailable evidence. A timeout gives no quality score. See [trial metrics](trials.json) for usage, duration and request hashes.','','| Trial | Outcome | Score / 100 |','|---|---|---|')
foreach($Row in $Rows){$Lines+="| $($Row.name) | $($Row.status) | $($Row.score ?? '-') |"}
$Lines+=@('','## Summary','','| Scenario | Approach | Verified | Timeouts | Median score |','|---|---|---|---|---|')
$ChangedInputs=@()
foreach($Group in $Rows | Group-Object scenario,approach){
 $Scores=@($Group.Group | Where-Object status -eq 'Verified' | Sort-Object score | ForEach-Object score)
 $Median='-'
 $Requests=@($Group.Group.requestHash | Where-Object {$_} | Sort-Object -Unique)
 if($Requests.Count -gt 1){$ChangedInputs+=$Group.Name}
 if($Scores.Count -eq 3 -and $Requests.Count -eq 1 -and @($Group.Group | Where-Object requestHash).Count -eq 3){$Median=$Scores[1]}
 $Timeouts=@($Group.Group | Where-Object status -eq 'Timeout').Count
 $Lines+="| $($Group.Group[0].scenario) | $($Group.Group[0].approach) | $($Scores.Count)/$($Group.Count) | $Timeouts | $Median |"
}
if(!@($Rows | Where-Object status -eq 'Verified').Count){
 $Lines+='','No submission has complete verification evidence. No quality ranking is available.'
}
if($ChangedInputs.Count){
 $Lines+='','## Input consistency','','The following groups had different request hashes across repetitions. Exclude them from quality comparisons.',''
 foreach($Name in $ChangedInputs){$Lines+="- $Name"}
}
$Lines | Set-Content "$Output/results.md"
$Rows | Group-Object status | Select-Object Name,Count
