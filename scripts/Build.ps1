param([string]$Horse=$env:HORSE_SOURCE,[string]$Source=(Join-Path (Split-Path $PSScriptRoot) 'scenarios'),
 [string]$Out=(Join-Path $env:TEMP ('delphi-'+[guid]::NewGuid().ToString('N'))),
 [string[]]$Projects=@('FileCopy','FileCopyTests','DelphiOrders','OrdersTests'),[switch]$Test)
$ErrorActionPreference='Stop'
$Source=(Resolve-Path -LiteralPath $Source).Path
$Out=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
if($Projects -contains 'DelphiOrders' -and !$Horse){
 throw 'Supply the Horse source folder with -Horse or HORSE_SOURCE'
}
if($Horse -and !(Test-Path "$Horse/Horse.Jhonson.pas")){throw 'Expected Horse, Jhonson and CORS in one source folder'}
[void][IO.Directory]::CreateDirectory($Out)
Write-Output "Output $Out"
if($Horse){
 $Vendor=Join-Path $Out 'horse'
 [void][IO.Directory]::CreateDirectory($Vendor)
 Copy-Item -Path "$Horse/Horse*.pas","$Horse/Horse*.dfm" -Destination $Vendor
}
foreach($Project in $Projects){
 $Folder=if($Project -like 'FileCopy*'){'file-copy'}else{'orders-api'}
 Push-Location (Join-Path $Source $Folder)
 try{
  $Options=@('-B','-DCI',"-E$Out","-N0$Out",'-NSSystem;System.Win;Winapi;Vcl;Data;Web;Xml;FireDAC;Data.Win')
  if($Horse){$Options+="-U$Vendor"}
  & dcc32 @Options "$Project.dpr"
  if($LASTEXITCODE){throw "Build failed for $Project"}
  if($Test -and $Project -like '*Tests'){
   $Report="$Out/$Project.xml"
   & "$Out/$Project.exe" "--xmlfile:$Report" --exitbehavior:Continue
   if($LASTEXITCODE){throw "Runner failed for $Project"}
   $Cases=([xml](Get-Content $Report -Raw)).SelectNodes('//test-case')
   if(!$Cases.Count -or $Cases.Where({$_.result -ne 'Success'}).Count){throw 'Missing or unsuccessful tests'}
  }
 }finally{Pop-Location}
}
