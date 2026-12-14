unit Orders.Infrastructure;

interface

uses
  System.Classes,
  FireDAC.Comp.Client,
  Orders.Domain;

type
  /// <summary>Provides repositories and a unit of work on one request-local connection.</summary>
  TFirebirdSession = class(TInterfacedObject, ICustomerRepository,
    IProductRepository, IOrderRepository, IUnitOfWork)
  private
    FOwner: TComponent;
    FConnection: TFDConnection;
    function NewQuery(const ASQL: string): TFDQuery;
    function ReadSummary(AQuery: TFDQuery): TOrderSummary;
  public
    /// <summary>Opens a Firebird connection using the ORDERS environment variables.</summary>
    constructor Create;
    destructor Destroy; override;

    procedure BeginWork;
    procedure Commit;
    procedure Rollback;
    function InsertCustomer(const AName: string; AActive: Boolean): Int64;
    function IsActiveCustomer(ACustomerId: Int64): Boolean;
    function InsertProduct(const AName: string; APrice: Currency;
      AStock: Integer): Int64;
    function ReserveStock(AProductId: Int64; AQuantity: Integer): Currency;
    procedure RestoreStock(AProductId: Int64; AQuantity: Integer);
    function InsertOrder(ACustomerId: Int64; ADiscount: Currency): Int64;
    procedure InsertItem(AOrderId: Int64; const AItem: TOrderItem;
      AUnitPrice: Currency);
    procedure SetTotal(AOrderId: Int64; ATotal: Currency);
    function FindOrder(AOrderId: Int64): TOrderSummary;
    function ListOrders(AOffset: Int64; ALimit: Integer): TArray<TOrderSummary>;
    function ListItems(AOrderId: Int64): TArray<TOrderItem>;
    function TryCancel(AOrderId: Int64): Boolean;
  end;

implementation

uses
  System.SysUtils, System.Generics.Collections,
  FireDAC.Stan.Intf, FireDAC.Stan.Option, FireDAC.Stan.Param,
  FireDAC.Stan.Def, FireDAC.Stan.Async, FireDAC.DApt,
  FireDAC.Phys.FB, FireDAC.UI.Intf, FireDAC.ConsoleUI.Wait;

constructor TFirebirdSession.Create;
begin
  inherited Create;
  FOwner := TComponent.Create(nil);
  try
    FConnection := TFDConnection.Create(FOwner);
    FConnection.LoginPrompt := False;
    FConnection.DriverName := 'FB';
    FConnection.Params.Database := GetEnvironmentVariable('ORDERS_DB');
    FConnection.Params.UserName := GetEnvironmentVariable('ORDERS_USER');
    FConnection.Params.Password := GetEnvironmentVariable('ORDERS_PASSWORD');
    FConnection.Params.Values['CharacterSet'] := 'UTF8';
    FConnection.Params.Values['SQLDialect'] := '3';
    FConnection.Params.Values['Protocol'] := 'TCPIP';
    FConnection.Params.Values['PageSize'] := '16384';
    FConnection.TxOptions.Isolation := xiReadCommitted;
    FConnection.Open;
  except
    FreeAndNil(FOwner);
    raise;
  end;
end;

destructor TFirebirdSession.Destroy;
begin
  FOwner.Free;
  inherited;
end;

function TFirebirdSession.NewQuery(const ASQL: string): TFDQuery;
begin
  Result := TFDQuery.Create(nil);
  try
    Result.Connection := FConnection;
    Result.SQL.Text := ASQL;
  except
    Result.Free;
    raise;
  end;
end;

procedure TFirebirdSession.BeginWork;
begin
  FConnection.StartTransaction;
end;

procedure TFirebirdSession.Commit;
begin
  FConnection.Commit;
end;

procedure TFirebirdSession.Rollback;
begin
  if FConnection.InTransaction then
    FConnection.Rollback;
end;

function TFirebirdSession.InsertCustomer(const AName: string;
  AActive: Boolean): Int64;
var
  LQuery: TFDQuery;
begin
  LQuery := NewQuery('insert into customers (name, active) ' +
    'values (:name, :active) returning id');
  try
    LQuery.ParamByName('name').AsWideString := AName;
    LQuery.ParamByName('active').AsSmallInt := Ord(AActive);
    LQuery.Open;
    Result := LQuery.Fields[0].AsLargeInt;
  finally
    LQuery.Free;
  end;
end;

function TFirebirdSession.IsActiveCustomer(ACustomerId: Int64): Boolean;
var
  LQuery: TFDQuery;
begin
  LQuery := NewQuery('select id from customers where id = :id and active = 1');
  try
    LQuery.ParamByName('id').AsLargeInt := ACustomerId;
    LQuery.Open;
    Result := not LQuery.Eof;
  finally
    LQuery.Free;
  end;
end;

function TFirebirdSession.InsertProduct(const AName: string; APrice: Currency;
  AStock: Integer): Int64;
var
  LQuery: TFDQuery;
begin
  LQuery := NewQuery('insert into products (name, price, stock) ' +
    'values (:name, :price, :stock) returning id');
  try
    LQuery.ParamByName('name').AsWideString := AName;
    LQuery.ParamByName('price').AsCurrency := APrice;
    LQuery.ParamByName('stock').AsInteger := AStock;
    LQuery.Open;
    Result := LQuery.Fields[0].AsLargeInt;
  finally
    LQuery.Free;
  end;
end;

function TFirebirdSession.ReserveStock(AProductId: Int64;
  AQuantity: Integer): Currency;
var
  LQuery: TFDQuery;
begin
  LQuery := NewQuery('update products set stock = stock - :quantity ' +
    'where id = :id and stock >= :required');
  try
    LQuery.ParamByName('quantity').AsInteger := AQuantity;
    LQuery.ParamByName('required').AsInteger := AQuantity;
    LQuery.ParamByName('id').AsLargeInt := AProductId;
    LQuery.ExecSQL;
    if LQuery.RowsAffected <> 1 then
      raise EOrderConflict.Create('Product does not exist or has insufficient stock');
    LQuery.SQL.Text := 'select price from products where id = :id';
    LQuery.ParamByName('id').AsLargeInt := AProductId;
    LQuery.Open;
    Result := LQuery.Fields[0].AsCurrency;
  finally
    LQuery.Free;
  end;
end;

procedure TFirebirdSession.RestoreStock(AProductId: Int64; AQuantity: Integer);
var
  LQuery: TFDQuery;
begin
  LQuery := NewQuery('update products set stock = stock + :quantity where id = :id');
  try
    LQuery.ParamByName('quantity').AsInteger := AQuantity;
    LQuery.ParamByName('id').AsLargeInt := AProductId;
    LQuery.ExecSQL;
    if LQuery.RowsAffected <> 1 then
      raise EOrderConflict.Create('Order product is unavailable');
  finally
    LQuery.Free;
  end;
end;

function TFirebirdSession.InsertOrder(ACustomerId: Int64;
  ADiscount: Currency): Int64;
var
  LQuery: TFDQuery;
begin
  LQuery := NewQuery('insert into orders (customer_id, discount) ' +
    'values (:customer_id, :discount) returning id');
  try
    LQuery.ParamByName('customer_id').AsLargeInt := ACustomerId;
    LQuery.ParamByName('discount').AsCurrency := ADiscount;
    LQuery.Open;
    Result := LQuery.Fields[0].AsLargeInt;
  finally
    LQuery.Free;
  end;
end;

procedure TFirebirdSession.InsertItem(AOrderId: Int64;
  const AItem: TOrderItem; AUnitPrice: Currency);
var
  LQuery: TFDQuery;
begin
  LQuery := NewQuery('insert into order_items (order_id, product_id, quantity, unit_price) ' +
    'values (:order_id, :product_id, :quantity, :unit_price)');
  try
    LQuery.ParamByName('order_id').AsLargeInt := AOrderId;
    LQuery.ParamByName('product_id').AsLargeInt := AItem.ProductId;
    LQuery.ParamByName('quantity').AsInteger := AItem.Quantity;
    LQuery.ParamByName('unit_price').AsCurrency := AUnitPrice;
    LQuery.ExecSQL;
  finally
    LQuery.Free;
  end;
end;

procedure TFirebirdSession.SetTotal(AOrderId: Int64; ATotal: Currency);
var
  LQuery: TFDQuery;
begin
  LQuery := NewQuery('update orders set total = :total where id = :id');
  try
    LQuery.ParamByName('total').AsCurrency := ATotal;
    LQuery.ParamByName('id').AsLargeInt := AOrderId;
    LQuery.ExecSQL;
  finally
    LQuery.Free;
  end;
end;

function TFirebirdSession.ReadSummary(AQuery: TFDQuery): TOrderSummary;
begin
  Result.Id := AQuery.FieldByName('id').AsLargeInt;
  Result.Total := AQuery.FieldByName('total').AsCurrency;
  Result.Cancelled := AQuery.FieldByName('cancelled').AsInteger <> 0;
end;

function TFirebirdSession.FindOrder(AOrderId: Int64): TOrderSummary;
var
  LQuery: TFDQuery;
begin
  LQuery := NewQuery('select id, total, cancelled from orders where id = :id');
  try
    LQuery.ParamByName('id').AsLargeInt := AOrderId;
    LQuery.Open;
    if LQuery.Eof then
      raise EOrderNotFound.Create('Order not found');
    Result := ReadSummary(LQuery);
  finally
    LQuery.Free;
  end;
end;

function TFirebirdSession.ListOrders(AOffset: Int64;
  ALimit: Integer): TArray<TOrderSummary>;
var
  LQuery: TFDQuery;
  LOrders: TList<TOrderSummary>;
begin
  LOrders := TList<TOrderSummary>.Create;
  try
    LQuery := NewQuery('select first (:lim) skip (:off) id, total, cancelled ' +
      'from orders order by id');
    try
      LQuery.ParamByName('lim').AsInteger := ALimit;
      LQuery.ParamByName('off').AsLargeInt := AOffset;
      LQuery.Open;
      while not LQuery.Eof do
      begin
        LOrders.Add(ReadSummary(LQuery));
        LQuery.Next;
      end;
      Result := LOrders.ToArray;
    finally
      LQuery.Free;
    end;
  finally
    LOrders.Free;
  end;
end;

function TFirebirdSession.ListItems(AOrderId: Int64): TArray<TOrderItem>;
var
  LQuery: TFDQuery;
  LItems: TList<TOrderItem>;
  LItem: TOrderItem;
begin
  LItems := TList<TOrderItem>.Create;
  try
    LQuery := NewQuery('select product_id, quantity from order_items ' +
      'where order_id = :id order by product_id, id');
    try
      LQuery.ParamByName('id').AsLargeInt := AOrderId;
      LQuery.Open;
      while not LQuery.Eof do
      begin
        LItem.ProductId := LQuery.Fields[0].AsLargeInt;
        LItem.Quantity := LQuery.Fields[1].AsInteger;
        LItems.Add(LItem);
        LQuery.Next;
      end;
      Result := LItems.ToArray;
    finally
      LQuery.Free;
    end;
  finally
    LItems.Free;
  end;
end;

function TFirebirdSession.TryCancel(AOrderId: Int64): Boolean;
var
  LQuery: TFDQuery;
begin
  LQuery := NewQuery('update orders set cancelled = 1 where id = :id and cancelled = 0');
  try
    LQuery.ParamByName('id').AsLargeInt := AOrderId;
    LQuery.ExecSQL;
    Result := LQuery.RowsAffected = 1;
  finally
    LQuery.Free;
  end;
end;

end.
