# Exercise the four evidence validators against the same local reference reports.
param([string]$Kits=(Split-Path (Split-Path $PSScriptRoot)))
$ErrorActionPreference='Stop'
$Root=Split-Path $PSScriptRoot
$File=Join-Path $env:TEMP ('control-'+[guid]::NewGuid().ToString('N')+'.xml')
try{
 $Results=foreach($Kit in 'delphi-spec-kit','delphi-superpowers','delphi-spec-driven','delphi-openspec'){
  $Validator=Join-Path $Kits "$Kit/scripts/Test-Evidence.ps1"
  foreach($Scenario in 'FileCopyTests','OrdersTests'){
   $Path="$Root/reports/reference/$Scenario.xml"
   $Matrix="$Root/acceptance-tests/$Scenario.csv"
   $Ids=(Import-Csv $Matrix).Id
   $Params=@{Matrix=$Matrix;RequiredId=$Ids;StartedUtc=(Get-Item $Path).LastWriteTimeUtc.AddSeconds(-1);BuildExitCode=0}
   $Passed=@(& $Validator @Params -Report $Path)
   if($Passed.Count -ne $Ids.Count){throw 'Missing reference evidence'}
   foreach($Mutation in 'Failure','Ignored','Absent','Ambiguous','Stale','BuildFailure'){
    $Copy=$Params.Clone()
    $Xml=[xml](Get-Content $Path -Raw)
    $Case=$Xml.SelectSingleNode('//test-case')
    switch($Mutation){
     Failure {$Case.result='Failure'}
     Ignored {$Case.executed='False';$Case.result='Ignored'}
     Absent {[void]$Case.ParentNode.RemoveChild($Case)}
     Ambiguous {[void]$Case.ParentNode.AppendChild($Case.CloneNode($true))}
     Stale {$Copy.StartedUtc=[datetime]::UtcNow.AddDays(1)}
     BuildFailure {$Copy.BuildExitCode=1}
    }
    $Xml.Save($File)
    $Blocked=$false
    try{& $Validator @Copy -Report $File | Out-Null}
    catch{
     if($_.Exception.Message -notin 'Evidence incomplete or unsuccessful','Build failed','Report predates the build'){throw}
     $Blocked=$true
    }
    if(!$Blocked){throw "Unexpected success for $Kit / $Scenario / $Mutation"}
   }
   [pscustomobject]@{Kit=$Kit;Suite=$Scenario;Verified=$Passed.Count;RejectedControls=6}
  }
 }
 $Results | Export-Csv "$Root/reports/validators.csv" -NoTypeInformation
 $Results
}finally{
 if(Test-Path -LiteralPath $File){Remove-Item -LiteralPath $File}
}
