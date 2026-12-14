unit Orders.ServiceTests;

interface

uses
  DUnitX.TestFramework, Orders.Domain, Orders.Application;

type
  TFakeOrderStore = class(TInterfacedObject, ICustomerRepository,
    IProductRepository, IOrderRepository, IUnitOfWork)
  private
    FPreviousStock: Integer;
    FPreviousOrder: TOrderSummary;
    FPreviousItems: TArray<TOrderItem>;
  public
    Active: Boolean;
    Stock: Integer;
    Order: TOrderSummary;
    Items: TArray<TOrderItem>;
    CommitCount: Integer;
    RollbackCount: Integer;
    FailRestoreProduct: Int64;
    procedure BeginWork;
    procedure Commit;
    procedure Rollback;
    function InsertCustomer(const AName: string; AActive: Boolean): Int64;
    function IsActiveCustomer(ACustomerId: Int64): Boolean;
    function InsertProduct(const AName: string; APrice: Currency; AStock: Integer): Int64;
    function ReserveStock(AProductId: Int64; AQuantity: Integer): Currency;
    procedure RestoreStock(AProductId: Int64; AQuantity: Integer);
    function InsertOrder(ACustomerId: Int64; ADiscount: Currency): Int64;
    procedure InsertItem(AOrderId: Int64; const AItem: TOrderItem; AUnitPrice: Currency);
    procedure SetTotal(AOrderId: Int64; ATotal: Currency);
    function FindOrder(AOrderId: Int64): TOrderSummary;
    function ListOrders(AOffset: Int64; ALimit: Integer): TArray<TOrderSummary>;
    function ListItems(AOrderId: Int64): TArray<TOrderItem>;
    function TryCancel(AOrderId: Int64): Boolean;
  end;

  [TestFixture]
  TOrderServiceTests = class
  private
    FStore: TFakeOrderStore;
    FWork: IUnitOfWork;
    FService: TOrderService;
    FInput: TNewOrder;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure CreateOrder_WithTenPercentDiscount_CommitsCurrencyTotal;
    [Test] procedure CreateOrder_WithInactiveCustomer_RollsBack;
    [Test] procedure CreateOrder_WithEmptyItems_Rejects;
    [Test] procedure CreateOrder_WithZeroQuantity_Rejects;
    [Test] procedure CreateOrder_WithDiscountOverTen_Rejects;
    [Test] procedure CreateOrder_WithInsufficientStockOnSecondItem_RollsBack;
    [Test] procedure CancelOrder_WhenRepeated_RestoresStockOnce;
    [Test] procedure CancelOrder_WithSecondRestoreFailure_RollsBack;
    [Test] procedure CancelOrder_WithUnknownId_RaisesNotFound;
  end;

implementation

procedure TFakeOrderStore.BeginWork;
begin
  FPreviousStock := Stock;
  FPreviousOrder := Order;
  FPreviousItems := Copy(Items);
end;

procedure TFakeOrderStore.Commit;
begin
  Inc(CommitCount);
end;

procedure TFakeOrderStore.Rollback;
begin
  Inc(RollbackCount);
  Stock := FPreviousStock;
  Order := FPreviousOrder;
  Items := FPreviousItems;
end;

function TFakeOrderStore.InsertCustomer(const AName: string; AActive: Boolean): Int64;
begin
  Active := AActive;
  Result := 1;
end;

function TFakeOrderStore.IsActiveCustomer(ACustomerId: Int64): Boolean;
begin
  Result := (ACustomerId = 1) and Active;
end;

function TFakeOrderStore.InsertProduct(const AName: string; APrice: Currency;
  AStock: Integer): Int64;
begin
  Stock := AStock;
  Result := 1;
end;

function TFakeOrderStore.ReserveStock(AProductId: Int64; AQuantity: Integer): Currency;
begin
  if Stock < AQuantity then
    raise EOrderConflict.Create('Insufficient stock');
  Dec(Stock, AQuantity);
  Result := 12.3456;
end;

procedure TFakeOrderStore.RestoreStock(AProductId: Int64; AQuantity: Integer);
begin
  if AProductId = FailRestoreProduct then
    raise EOrderConflict.Create('Simulated restore failure');
  Inc(Stock, AQuantity);
end;

function TFakeOrderStore.InsertOrder(ACustomerId: Int64; ADiscount: Currency): Int64;
begin
  Order.Id := 1;
  Result := Order.Id;
end;

procedure TFakeOrderStore.InsertItem(AOrderId: Int64; const AItem: TOrderItem;
  AUnitPrice: Currency);
begin
  SetLength(Items, Length(Items) + 1);
  Items[High(Items)] := AItem;
end;

procedure TFakeOrderStore.SetTotal(AOrderId: Int64; ATotal: Currency);
begin
  Order.Total := ATotal;
end;

function TFakeOrderStore.FindOrder(AOrderId: Int64): TOrderSummary;
begin
  if (Order.Id = 0) or (Order.Id <> AOrderId) then
    raise EOrderNotFound.Create('Order not found');
  Result := Order;
end;

function TFakeOrderStore.ListOrders(AOffset: Int64;
  ALimit: Integer): TArray<TOrderSummary>;
begin
  Result := nil;
  if (Order.Id <> 0) and (AOffset = 0) and (ALimit > 0) then
  begin
    SetLength(Result, 1);
    Result[0] := Order;
  end;
end;

function TFakeOrderStore.ListItems(AOrderId: Int64): TArray<TOrderItem>;
begin
  Result := Copy(Items);
end;

function TFakeOrderStore.TryCancel(AOrderId: Int64): Boolean;
begin
  Result := (Order.Id <> 0) and (Order.Id = AOrderId) and not Order.Cancelled;
  if Result then
    Order.Cancelled := True;
end;

procedure TOrderServiceTests.Setup;
begin
  FStore := TFakeOrderStore.Create;
  FWork := FStore;
  FStore.Active := True;
  FStore.Stock := 5;
  FInput.CustomerId := 1;
  FInput.Discount := 0;
  SetLength(FInput.Items, 1);
  FInput.Items[0].ProductId := 1;
  FInput.Items[0].Quantity := 2;
  FService := TOrderService.Create(FStore, FStore, FStore, FWork);
end;

procedure TOrderServiceTests.TearDown;
begin
  FService.Free;
  FStore := nil;
  FWork := nil;
end;

procedure TOrderServiceTests.CreateOrder_WithTenPercentDiscount_CommitsCurrencyTotal;
begin
  FInput.Discount := 10;
  Assert.AreEqual<Int64>(1, FService.CreateOrder(FInput));
  Assert.IsTrue(FStore.Order.Total = Currency(22.2221));
  Assert.AreEqual(3, FStore.Stock);
  Assert.AreEqual(1, FStore.CommitCount);
  Assert.AreEqual(0, FStore.RollbackCount);
end;

procedure TOrderServiceTests.CreateOrder_WithInactiveCustomer_RollsBack;
begin
  FStore.Active := False;
  Assert.WillRaise(
    procedure
    begin
      FService.CreateOrder(FInput);
    end, EOrderValidation);
  Assert.AreEqual(5, FStore.Stock);
  Assert.AreEqual(0, FStore.CommitCount);
  Assert.AreEqual(1, FStore.RollbackCount);
end;

procedure TOrderServiceTests.CreateOrder_WithEmptyItems_Rejects;
begin
  FInput.Items := nil;
  Assert.WillRaise(
    procedure
    begin
      FService.CreateOrder(FInput);
    end, EOrderValidation);
  Assert.AreEqual(0, FStore.CommitCount);
end;

procedure TOrderServiceTests.CreateOrder_WithZeroQuantity_Rejects;
begin
  FInput.Items[0].Quantity := 0;
  Assert.WillRaise(
    procedure
    begin
      FService.CreateOrder(FInput);
    end, EOrderValidation);
  Assert.AreEqual(0, FStore.CommitCount);
end;

procedure TOrderServiceTests.CreateOrder_WithDiscountOverTen_Rejects;
begin
  FInput.Discount := 10.0001;
  Assert.WillRaise(
    procedure
    begin
      FService.CreateOrder(FInput);
    end, EOrderValidation);
  Assert.AreEqual(0, FStore.CommitCount);
end;

procedure TOrderServiceTests.CreateOrder_WithInsufficientStockOnSecondItem_RollsBack;
begin
  SetLength(FInput.Items, 2);
  FInput.Items[1] := FInput.Items[0];
  FInput.Items[1].Quantity := 4;
  Assert.WillRaise(
    procedure
    begin
      FService.CreateOrder(FInput);
    end, EOrderConflict);
  Assert.AreEqual(5, FStore.Stock);
  Assert.AreEqual<Int64>(0, FStore.Order.Id);
  Assert.AreEqual(0, Length(FStore.Items));
  Assert.AreEqual(0, FStore.CommitCount);
  Assert.AreEqual(1, FStore.RollbackCount);
end;

procedure TOrderServiceTests.CancelOrder_WhenRepeated_RestoresStockOnce;
var
  LId: Int64;
begin
  LId := FService.CreateOrder(FInput);
  FService.CancelOrder(LId);
  FService.CancelOrder(LId);
  Assert.IsTrue(FStore.Order.Cancelled);
  Assert.AreEqual(5, FStore.Stock);
  Assert.AreEqual(3, FStore.CommitCount);
end;

procedure TOrderServiceTests.CancelOrder_WithSecondRestoreFailure_RollsBack;
var
  LId: Int64;
begin
  SetLength(FInput.Items, 2);
  FInput.Items[1].ProductId := 2;
  FInput.Items[1].Quantity := 1;
  LId := FService.CreateOrder(FInput);
  FStore.FailRestoreProduct := 2;
  Assert.WillRaise(
    procedure
    begin
      FService.CancelOrder(LId);
    end, EOrderConflict);
  Assert.IsFalse(FStore.Order.Cancelled);
  Assert.AreEqual(2, FStore.Stock);
  Assert.AreEqual(1, FStore.CommitCount);
  Assert.AreEqual(1, FStore.RollbackCount);
end;

procedure TOrderServiceTests.CancelOrder_WithUnknownId_RaisesNotFound;
begin
  Assert.WillRaise(
    procedure
    begin
      FService.CancelOrder(42);
    end, EOrderNotFound);
  Assert.AreEqual(0, FStore.CommitCount);
  Assert.AreEqual(1, FStore.RollbackCount);
end;

initialization
  TDUnitX.RegisterTestFixture(TOrderServiceTests);

end.
