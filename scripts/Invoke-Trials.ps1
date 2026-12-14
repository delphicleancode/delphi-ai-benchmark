# Requires PowerShell 7 and a signed-in Codex CLI. Each call consumes model quota.
[CmdletBinding()]
param([ValidatePattern('^[A-Za-z0-9][A-Za-z0-9._-]*$')][string]$Model='default',
      [ValidateRange(1,7200)][int]$Seconds=240,[ValidateRange(1,3)][int]$Workers=3,
      [string]$Kits=(Split-Path (Split-Path $PSScriptRoot)),[switch]$Run,[switch]$PrepareOnly)
$ErrorActionPreference='Stop'
$Root=Split-Path $PSScriptRoot
$Batch=Join-Path $Root ('.runs/'+[guid]::NewGuid().ToString('N'))
$Matrix=foreach($Round in 1..3){
 foreach($Scenario in 'file-copy','orders-api'){
  foreach($Kit in 'baseline','delphi-spec-kit','delphi-superpowers','delphi-spec-driven','delphi-openspec'){
   [pscustomobject]@{Name="$Scenario-$Kit-$Round";Scenario=$Scenario;Kit=$Kit;Model=$Model;Seconds=$Seconds}
  }
 }
}
if($Run -and $PrepareOnly){throw 'Select either Run or PrepareOnly'}
if(!$Run -and !$PrepareOnly){return $Matrix}
if($Run -and !(Get-Command codex.exe -ErrorAction SilentlyContinue)){throw 'Install Codex CLI before running generation trials'}
New-Item -ItemType Directory -Path $Batch | Out-Null
$Snapshot=Join-Path $Batch 'inputs'
[void][IO.Directory]::CreateDirectory($Snapshot)
Copy-Item "$Root/requirements" $Snapshot -Recurse
foreach($KitName in ($Matrix.Kit | Sort-Object -Unique)){
 if($KitName -eq 'baseline'){continue}
 $From=Join-Path $Kits $KitName
 if(!(Test-Path "$From/AGENTS.md")){throw "Missing instructions for $KitName"}
 [void][IO.Directory]::CreateDirectory("$Snapshot/$KitName")
 foreach($Item in 'AGENTS.md','.agents','.specify','.specs','templates','openspec','agents','skills'){
  if(Test-Path "$From/$Item"){Copy-Item "$From/$Item" "$Snapshot/$KitName" -Recurse}
 }
}
if($Run){& codex.exe --version | Set-Content "$Batch/cli-version.txt"}
Write-Output $Batch
foreach($Trial in $Matrix){
 $Dir=Join-Path $Batch $Trial.Name
 $Work="$Dir/work"
 New-Item -ItemType Directory -Path $Work | Out-Null
 if($Trial.Scenario -eq 'file-copy'){Copy-Item "$Snapshot/requirements/starter/*" $Work}
 $Request=Get-Content "$Snapshot/requirements/$($Trial.Scenario).md" -Raw
 if($Trial.Kit -ne 'baseline'){
  $Kit=Join-Path $Snapshot $Trial.Kit
  foreach($Item in 'AGENTS.md','.agents','.specify','.specs','templates','openspec','agents','skills'){
   if(Test-Path "$Kit/$Item"){Copy-Item "$Kit/$Item" $Work -Recurse}
  }
  $Request="Apply these local instructions to the request. $(Get-Content "$Kit/AGENTS.md" -Raw) Request follows. "+$Request
 }
 if($Trial.Scenario -eq 'file-copy'){
  foreach($File in Get-ChildItem "$Snapshot/requirements/starter" -File | Sort-Object Name){$Request+="`n@@ $($File.Name)`n"+(Get-Content $File.FullName -Raw)}
 }
 $Request+="`nSingle-turn source generation. Use English. No tools or file writes. The evaluator will compile and test after submission. Output ONLY complete new or changed files. Start each file with @@ filename.ext on its own line. Use flat ASCII names with extensions pas, dpr, dfm, sql or md. No fences. Include evidence.md with a brief plan and the cases to verify. Never claim tests ran."
 $Request | Set-Content "$Dir/request.txt"
 $Trial | Add-Member -NotePropertyName RequestHash -NotePropertyValue (Get-FileHash "$Dir/request.txt").Hash
}
foreach($Pair in $Matrix | Group-Object Scenario,Kit){
 if(@($Pair.Group.RequestHash | Sort-Object -Unique).Count -ne 1){throw "Inconsistent requests for $($Pair.Name)"}
}
$Matrix | ConvertTo-Json | Set-Content "$Batch/matrix.json"
if($PrepareOnly){return}
$Matrix | ForEach-Object -ThrottleLimit $Workers -Parallel {
 $ErrorActionPreference='Stop'
 $Trial=$_
 $Dir=Join-Path $using:Batch $Trial.Name
 $Work="$Dir/work"
 $Start=[datetime]::UtcNow
 $ModelArgs=if($Trial.Model -ne "default"){@("-m",$Trial.Model)}else{@()}
 $Process=Start-Process -FilePath (Get-Command codex.exe).Source -WorkingDirectory $Work -WindowStyle Hidden -PassThru -ArgumentList (@('exec')+@($ModelArgs)+@('--ignore-user-config','--skip-git-repo-check','--ephemeral','-s','read-only','-o','../answer.txt','--json','-')) -RedirectStandardInput "$Dir/request.txt" -RedirectStandardOutput "$Dir/events.jsonl" -RedirectStandardError "$Dir/diagnostic.txt"
 $Done=$Process.WaitForExit(1000*$Trial.Seconds)
 if(!$Done){$Process.Kill($true);$Process.WaitForExit()}
 if(Test-Path "$Dir/answer.txt"){
  $Answer=[string](Get-Content "$Dir/answer.txt" -Raw)
  foreach($Part in [regex]::Matches($Answer,'(?ms)^@@ ([A-Za-z][A-Za-z0-9._-]{0,100}\.(?:pas|dpr|dfm|sql|md))\s*?\r?\n(.*?)(?=^@@ |\z)')){
   $Name=$Part.Groups[1].Value
   if($Name -match '^(con|prn|aux|nul|com\d|lpt\d|agents)\.') {continue}
   Set-Content -LiteralPath "$Work/$Name" -Value $Part.Groups[2].Value.TrimEnd() -Encoding utf8BOM
  }
 }
 $Process.WaitForExit()
 $Events=Get-Content "$Dir/events.jsonl" | ForEach-Object {try {ConvertFrom-Json $_ -ErrorAction Stop}catch{}}
 $Usage=($Events | Where-Object type -eq 'turn.completed' | Select-Object -Last 1).usage
 $Record=[ordered]@{name=$Trial.Name;durationSeconds=([datetime]::UtcNow-$Start).TotalSeconds;exitCode=$Process.ExitCode;timedOut=(!$Done);tokens=$Usage;cost=$null;humanInterventions=0;compilationAttempts=@($Events | Where-Object {$_.type -eq 'item.completed' -and $_.item.command -match '\bdcc32\b'}).Count;status='Unverified'}
 $Record | ConvertTo-Json -Depth 6 | Set-Content "$Dir/result.json"
 Write-Output "$($Trial.Name) $($Process.ExitCode)"
 if($Process.ExitCode -ne 0 -and !$Usage -and $Done){throw 'Agent unavailable. Inspect diagnostic.txt.'}
}
