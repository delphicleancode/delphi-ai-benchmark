param([Parameter(Mandatory)][string]$Source,[Parameter(Mandatory)][string]$Out)
$ErrorActionPreference='Stop'
# Replace the runner and original fixture only in an isolated evaluation copy.
$Root=Split-Path $PSScriptRoot
$Scratch=Join-Path $Out 'regression'
$Files=Join-Path $Scratch 'file-copy'
if(Test-Path -LiteralPath $Scratch){throw 'Use a fresh output directory'}
[void][IO.Directory]::CreateDirectory($Files)
Copy-Item "$Source/*.pas" -Destination $Files
Copy-Item "$Root/requirements/starter/FileCopy.Service.Copier.Tests.pas","$Root/requirements/starter/FileCopyTests.dpr" $Files -Force
& "$Root/scripts/Build.ps1" -Source $Scratch -Out $Scratch -Projects FileCopyTests -Test
$Cases=([xml](Get-Content "$Scratch/FileCopyTests.xml" -Raw)).SelectNodes('//test-case')
foreach($Entry in Import-Csv "$PSScriptRoot/FileCopy.csv"){
 $Match=@($Cases | Where-Object name -CEQ $Entry.Test)
 if($Match.Count -ne 1 -or $Match[0].executed -ne 'True' -or $Match[0].result -ne 'Success'){
  throw "Regression $($Entry.Id)"
 }
}
'PASS nine independent regression cases'
