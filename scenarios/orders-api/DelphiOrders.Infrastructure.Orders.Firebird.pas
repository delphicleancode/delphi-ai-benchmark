unit DelphiOrders.Infrastructure.Orders.Firebird;

interface

uses
  System.SysUtils, Data.DB, FireDAC.Comp.Client, FireDAC.Comp.DataSet,
  DelphiOrders.Domain.Orders.Contracts;

type
  TOrderStore = class(TInterfacedObject, IUnitOfWork, ICustomerRepository,
    IProductRepository, IOrderRepository)
  private
    FConnection: TFDConnection;
    FQuery: TFDQuery;
    procedure Configure;
    function ReturningId(const ASql: string; const AValues: array of Variant): Integer;
    function ReadOrder: TOrder;
  public
    /// <summary>Open an isolated request connection using process configuration.</summary>
    constructor Create;
    destructor Destroy; override;
    procedure BeginWork;
    procedure Commit;
    procedure Rollback;
    function AddCustomer(const AName: string; AActive: Boolean): Integer;
    function IsActive(AId: Integer): Boolean;
    function AddProduct(const AName: string; APrice: Currency; AStock: Integer): Integer;
    function Reserve(AProductId, AQuantity: Integer): Currency;
    procedure Restore(AProductId, AQuantity: Integer);
    function Insert(const AOrder: TOrder): Integer;
    function Find(AId: Integer): TOrder;
    function List(APage, ALimit: Integer): TArray<TOrder>;
    procedure ClaimCancellation(AId: Integer);
  end;

implementation

uses
  FireDAC.Stan.Def, FireDAC.Stan.Async, FireDAC.Stan.Param, FireDAC.Stan.Option,
  FireDAC.Phys.FB, FireDAC.Phys.FBDef, FireDAC.DApt, FireDAC.ConsoleUI.Wait;

constructor TOrderStore.Create;
begin
  inherited Create;
  FConnection := TFDConnection.Create(nil);
  try
    Configure;
    FConnection.Open;
    FQuery := TFDQuery.Create(FConnection);
    FQuery.Connection := FConnection;
  except
    FreeAndNil(FConnection);
    raise;
  end;
end;

procedure TOrderStore.Configure;
begin
  FConnection.LoginPrompt := False;
  FConnection.DriverName := 'FB';
  FConnection.Params.Values['CharacterSet'] := 'UTF8';
  FConnection.Params.Values['SQLDialect'] := '3';
  FConnection.Params.Values['Protocol'] := 'Local';
  FConnection.Params.Values['PageSize'] := '16384';
  FConnection.Params.Database := GetEnvironmentVariable('ORDERS_DB');
  FConnection.Params.UserName := GetEnvironmentVariable('ORDERS_USER');
  FConnection.Params.Password := GetEnvironmentVariable('ORDERS_PASSWORD');
  FConnection.TxOptions.Isolation := xiReadCommitted;
end;

destructor TOrderStore.Destroy;
begin
  FConnection.Free;
  inherited;
end;

procedure TOrderStore.BeginWork;
begin
  FConnection.StartTransaction;
end;

procedure TOrderStore.Commit;
begin
  FQuery.Close;
  FConnection.Commit;
end;

procedure TOrderStore.Rollback;
begin
  if FConnection.InTransaction then FConnection.Rollback;
end;

function TOrderStore.ReturningId(const ASql: string; const AValues: array of Variant): Integer;
begin
  FQuery.Open(ASql, AValues);
  try
    Result := FQuery.Fields[0].AsInteger;
  finally
    FQuery.Close;
  end;
end;

function TOrderStore.AddCustomer(const AName: string; AActive: Boolean): Integer;
begin
  Result := ReturningId('insert into customers(customer_name,active) values(:n,:a) returning id',
    [AName, AActive]);
end;

function TOrderStore.AddProduct(const AName: string; APrice: Currency; AStock: Integer): Integer;
begin
  Result := ReturningId('insert into products(product_name,price,stock) values(:n,:p,:s) returning id',
    [AName, APrice, AStock]);
end;

function TOrderStore.IsActive(AId: Integer): Boolean;
begin
  FQuery.Open('select active from customers where id=:id', [AId]);
  Result := not FQuery.IsEmpty and FQuery.Fields[0].AsBoolean;
  FQuery.Close;
end;

function TOrderStore.Reserve(AProductId, AQuantity: Integer): Currency;
begin
  if FConnection.ExecSQL('update products set stock=stock-:q where id=:p and stock>=:minimum',
    [AQuantity, AProductId, AQuantity]) <> 1 then
    raise EOrderRejected.Create('Product unavailable or insufficient stock');
  FQuery.Open('select price from products where id=:p', [AProductId]);
  Result := FQuery.Fields[0].AsCurrency;
  FQuery.Close;
end;

procedure TOrderStore.Restore(AProductId, AQuantity: Integer);
begin
  if FConnection.ExecSQL('update products set stock=stock+:q where id=:p',
    [AQuantity, AProductId]) <> 1 then raise EOrderRejected.Create('Cannot restore stock');
end;

function TOrderStore.Insert(const AOrder: TOrder): Integer;
var
  LLine: TLine;
begin
  Result := ReturningId('insert into orders(customer_id,discount,total) values(:c,:d,:t) returning id',
    [AOrder.CustomerId, AOrder.Discount, AOrder.Total]);
  for LLine in AOrder.Items do
    FConnection.ExecSQL('insert into order_items(order_id,product_id,quantity,price) values(:o,:p,:q,:v)',
      [Result, LLine.ProductId, LLine.Quantity, LLine.Price]);
end;

function TOrderStore.ReadOrder: TOrder;
begin
  Result.Id := FQuery.Fields[0].AsInteger;
  Result.Total := FQuery.Fields[1].AsCurrency;
  Result.Cancelled := FQuery.Fields[2].AsBoolean;
  Result.CustomerId := FQuery.Fields[3].AsInteger;
  Result.Discount := FQuery.Fields[4].AsCurrency;
end;

function TOrderStore.Find(AId: Integer): TOrder;
var
  LItem: TLine;
begin
  FQuery.Open('select id,total,cancelled,customer_id,discount from orders where id=:id', [AId]);
  if FQuery.IsEmpty then raise EOrderMissing.Create('Order not found');
  Result := ReadOrder;
  FQuery.Close;
  FQuery.Open('select product_id,quantity,price from order_items where order_id=:id', [AId]);
  while not FQuery.Eof do
  begin
    LItem.ProductId := FQuery.Fields[0].AsInteger;
    LItem.Quantity := FQuery.Fields[1].AsInteger;
    LItem.Price := FQuery.Fields[2].AsCurrency;
    Result.Items := Result.Items + [LItem];
    FQuery.Next;
  end;
  FQuery.Close;
end;

function TOrderStore.List(APage, ALimit: Integer): TArray<TOrder>;
begin
  Result := nil;
  FQuery.Open('select id,total,cancelled,customer_id,discount from orders order by id rows :a to :b',
    [(Int64(APage)-1)*ALimit+1, Int64(APage)*ALimit]);
  while not FQuery.Eof do
  begin
    Result := Result + [ReadOrder];
    FQuery.Next;
  end;
  FQuery.Close;
end;

procedure TOrderStore.ClaimCancellation(AId: Integer);
begin
  if FConnection.ExecSQL('update orders set cancelled=true where id=:id and cancelled=false',
    [AId]) <> 1 then raise EOrderRejected.Create('Order missing or already cancelled');
end;

end.
