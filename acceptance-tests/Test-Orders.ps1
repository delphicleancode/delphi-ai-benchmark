param([Parameter(Mandatory)][string]$Out,[int]$Port=19071,[string]$Isql=(Get-Command isql.exe).Source,
 [string]$Schema=(Join-Path (Split-Path $PSScriptRoot) 'scenarios/orders-api/schema.sql'))
$ErrorActionPreference='Stop'
$Out=(Resolve-Path -LiteralPath $Out).Path
$Base="http://127.0.0.1:$Port/api"
$Database=Join-Path $Out ('orders-'+[guid]::NewGuid().ToString('N')+'.fdb')
$Escaped=$Database.Replace("'","''")
$Sql="CREATE DATABASE '$Escaped' USER 'SYSDBA' PAGE_SIZE 16384 DEFAULT CHARACTER SET UTF8;"+[Environment]::NewLine+(Get-Content $Schema -Raw)
$Sql | & $Isql -bail -q | Out-Null
if($LASTEXITCODE){throw 'Schema creation failed'}
function Invoke-Api([string]$Path,$Payload=$null,[int]$Code=200){
 $Params=@{Uri="$Base/$Path";SkipHttpErrorCheck=$true;TimeoutSec=10}
 if($null -ne $Payload){
  $Params.Method='Post'
  $Params.ContentType='application/json'
  $Params.Body=ConvertTo-Json $Payload -Depth 6 -Compress
 }
 $Result=Invoke-WebRequest @Params
 if([int]$Result.StatusCode -ne $Code){throw "$Path returned $($Result.StatusCode) $($Result.Content)"}
 if($Code -eq 200){ConvertFrom-Json $Result.Content -NoEnumerate}
}
$Options=[Diagnostics.ProcessStartInfo]::new()
$Options.FileName=Join-Path $Out 'DelphiOrders.exe'
$Options.UseShellExecute=$false
$Options.CreateNoWindow=$true
$Options.Environment['ORDERS_CLIENT']=Join-Path (Split-Path $Isql) 'fbclient.dll'
$Options.Environment['ORDERS_DB']=$Database
$Options.Environment['ORDERS_USER']='SYSDBA'
$Options.Environment['ORDERS_PASSWORD']=''
$Options.Environment['ORDERS_PORT']="$Port"
$Options.Environment['PATH']=(Split-Path $Isql)+';'+$env:PATH
if(Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue){throw 'Port already in use'}
$Server=[Diagnostics.Process]::Start($Options)
try{
 for($i=0;$i -lt 50;$i++){
  if($Server.HasExited){throw "Server exited with $($Server.ExitCode)"}
  $Client=[Net.Sockets.TcpClient]::new()
  try{$Client.Connect('127.0.0.1',$Port);break}catch{Start-Sleep -Milliseconds 100}finally{$Client.Dispose()}
 }
 $Customer=Invoke-Api customers @{name='Alice';active=$true}
 $Blocked=Invoke-Api customers @{name='Bob';active=$false}
 $Product=Invoke-Api products @{name='Book';stock=2;price=12.50}
 $Line=@{productId=$Product.id;quantity=2}
 $Order=@{customerId=$Blocked.id;discount=10;items=@($Line)}
 Invoke-Api orders $Order 400
 $Order.customerId=$Customer.id
 $Order.discount=11
 Invoke-Api orders $Order 400
 $Order.discount=10.00001
 Invoke-Api orders $Order 400
 $Order.discount=10
 $Order.items=@()
 Invoke-Api orders $Order 400
 $Order.items=@($Line)
 $Line.quantity=1.5
 Invoke-Api orders $Order 400
 $Line.quantity=0
 Invoke-Api orders $Order 400
 $Line.quantity=2
 $Order.items=@($Line,$Line)
 Invoke-Api orders $Order 400
 $Order.items=@($Line)
 $Created=Invoke-Api orders $Order
 $Id=$Created.id
 $Detail=Invoke-Api "orders/$Id"
 if($Detail.total -ne 22.5 -or $Detail.cancelled){throw 'Total or status mismatch'}
 Invoke-Api orders $Order 400
 $Page=Invoke-Api 'orders?page=1&limit=1'
 if($Page.Count -ne 1 -or $Page[0].id -ne $Id){throw 'Invalid page'}
 Invoke-Api 'orders?page=0&limit=1' $null 400
 Invoke-Api 'orders?page=1&limit=101' $null 400
 Invoke-Api 'orders/9999999' $null 404
 $null=Invoke-Api "orders/$Id/cancel" @{}
 Invoke-Api "orders/$Id/cancel" @{} 400
 if(!(Invoke-Api "orders/$Id").cancelled){throw 'Cancellation was not persisted'}
 $null=Invoke-Api orders $Order
 Invoke-Api orders $Order 400
 Write-Output 'PASS registration, active customer, boundaries, rollback, total, pagination, cancellation and single restoration'
}finally{
 if(!$Server.HasExited){$Server.Kill();$Server.WaitForExit()}
 $Server.Dispose()
}
