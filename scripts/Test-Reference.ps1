param([string]$Horse=$env:HORSE_SOURCE,[int]$Port=19071)
$ErrorActionPreference='Stop'
$Root=Split-Path $PSScriptRoot
$Out=Join-Path $env:TEMP ('reference-'+[guid]::NewGuid().ToString('N'))
$Reports=Join-Path $Root 'reports/reference'
& "$PSScriptRoot/Build.ps1" -Horse $Horse -Out $Out -Test
& "$Root/acceptance-tests/Test-FileCopy.ps1" -Source "$Root/scenarios/file-copy" -Out $Out
$Result=& "$Root/acceptance-tests/Test-Orders.ps1" -Out $Out -Port $Port
if($Result -notmatch '^PASS'){throw 'HTTP checks did not complete'}
$Result
[void][IO.Directory]::CreateDirectory($Reports)
foreach($Runner in 'FileCopyTests','OrdersTests'){
    $Xml=Get-Content "$Out/$Runner.xml" -Raw
    $Expected=Import-Csv "$Root/acceptance-tests/$Runner.csv"
    $Executed=([xml]$Xml).SelectNodes('//test-case[@executed="True" and @result="Success"]')
    if(Compare-Object ($Expected.Test | Sort-Object) ($Executed.name | Sort-Object)){
        throw "Missing or unexpected cases in $Runner"
    }
    $Xml=$Xml.Replace("$Out\",'')
    $Xml.TrimEnd() | Set-Content "$Reports/$Runner.xml" -Encoding utf8
}
$Result | Set-Content "$Reports/http.txt"
Get-ChildItem "$Root/scenarios" -Recurse -File -Include '*.pas','*.dfm','*.dpr','*.sql' |
    Sort-Object FullName | ForEach-Object {
        '{0}  {1}' -f (Get-FileHash $_.FullName).Hash,$_.FullName.Substring($Root.Length+1).Replace('\','/')
    } | Set-Content "$Reports/SHA256SUMS.txt"
