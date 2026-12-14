unit DelphiOrders.Tests.Orders.Service;

interface

uses System.SysUtils, DUnitX.TestFramework, DelphiOrders.Domain.Orders.Contracts;

type
  TFakeStore = class(TInterfacedObject, IUnitOfWork, ICustomerRepository,
    IProductRepository, IOrderRepository)
  public
    Stock, OriginalStock, Rollbacks, Commits: Integer;
    Active: Boolean;
    Saved: TOrder;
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

  [TestFixture]
  TServiceTests = class
  private
    FFake: TFakeStore;
    FService: IOrderService;
    FOrder: TOrder;
    procedure AssertRejected;
  public
    [Setup] procedure Setup;
    [Test] procedure CreateOrder_MaximumDiscount_CommitsDiscountedTotal;
    [Test] procedure CreateOrder_TooMuchDiscount_Rejects;
    [Test] procedure CreateOrder_NegativeDiscount_Rejects;
    [Test] procedure CreateOrder_NoItems_Rejects;
    [Test] procedure CreateOrder_ZeroQuantity_Rejects;
    [Test] procedure CreateOrder_InactiveCustomer_Rejects;
    [Test] procedure CreateOrder_InsufficientSecondItem_RollsBack;
    [Test] procedure CancelOrder_Repeated_RestoresOnce;
  end;

implementation

uses DelphiOrders.Application.Orders.Service;

procedure TFakeStore.BeginWork;
begin
  OriginalStock := Stock;
end;

procedure TFakeStore.Commit;
begin
  Inc(Commits);
end;

procedure TFakeStore.Rollback;
begin
  Inc(Rollbacks);
  Stock := OriginalStock;
end;

function TFakeStore.AddCustomer(const AName: string; AActive: Boolean): Integer;
begin
  raise ENotImplemented.Create('Unexpected customer registration');
end;

function TFakeStore.AddProduct(const AName: string; APrice: Currency; AStock: Integer): Integer;
begin
  raise ENotImplemented.Create('Unexpected product registration');
end;

function TFakeStore.IsActive(AId: Integer): Boolean;
begin
  Result := Active;
end;

function TFakeStore.Reserve(AProductId, AQuantity: Integer): Currency;
begin
  if AQuantity > Stock then raise EOrderRejected.Create('Out of stock');
  Dec(Stock, AQuantity);
  Result := 12.50;
end;

procedure TFakeStore.Restore(AProductId, AQuantity: Integer);
begin
  Inc(Stock, AQuantity);
end;

function TFakeStore.Insert(const AOrder: TOrder): Integer;
begin
  Saved := AOrder;
  Result := 1;
end;

function TFakeStore.Find(AId: Integer): TOrder;
begin
  Result := Saved;
end;

function TFakeStore.List(APage, ALimit: Integer): TArray<TOrder>;
begin
  raise ENotImplemented.Create('Unexpected listing');
end;

procedure TFakeStore.ClaimCancellation(AId: Integer);
begin
  if Saved.Cancelled then raise EOrderRejected.Create('Already cancelled');
  Saved.Cancelled := True;
end;

procedure TServiceTests.Setup;
begin
  FFake := TFakeStore.Create;
  FService := TOrderService.Create(FFake, FFake, FFake, FFake);
  FFake.Active := True;
  FFake.Stock := 2;
  FOrder := Default(TOrder);
  SetLength(FOrder.Items, 1);
  FOrder.Items[0].Quantity := 2;
  FOrder.Items[0].ProductId := 1;
  FOrder.CustomerId := 1;
end;

procedure TServiceTests.AssertRejected;
begin
  Assert.WillRaise(procedure begin FService.CreateOrder(FOrder); end, EOrderRejected);
  Assert.AreEqual(0, FFake.Commits);
  Assert.AreEqual(2, FFake.Stock);
end;

procedure TServiceTests.CreateOrder_MaximumDiscount_CommitsDiscountedTotal;
begin
  FOrder.Discount := 10;
  FService.CreateOrder(FOrder);
  Assert.IsTrue(FFake.Saved.Total = 22.5);
  Assert.AreEqual(0, FFake.Stock);
  Assert.AreEqual(1, FFake.Commits);
end;

procedure TServiceTests.CreateOrder_TooMuchDiscount_Rejects;
begin
  FOrder.Discount := 10.01;
  AssertRejected;
end;

procedure TServiceTests.CreateOrder_NegativeDiscount_Rejects;
begin
  FOrder.Discount := -1;
  AssertRejected;
end;

procedure TServiceTests.CreateOrder_NoItems_Rejects;
begin
  FOrder.Items := nil;
  AssertRejected;
end;

procedure TServiceTests.CreateOrder_ZeroQuantity_Rejects;
begin
  FOrder.Items[0].Quantity := 0;
  AssertRejected;
end;

procedure TServiceTests.CreateOrder_InactiveCustomer_Rejects;
begin
  FFake.Active := False;
  AssertRejected;
end;

procedure TServiceTests.CreateOrder_InsufficientSecondItem_RollsBack;
begin
  FOrder.Items := FOrder.Items + [FOrder.Items[0]];
  AssertRejected;
  Assert.AreEqual(1, FFake.Rollbacks);
end;

procedure TServiceTests.CancelOrder_Repeated_RestoresOnce;
begin
  FService.CreateOrder(FOrder);
  FService.CancelOrder(1);
  Assert.WillRaise(procedure begin FService.CancelOrder(1); end, EOrderRejected);
  Assert.AreEqual(2, FFake.Stock);
  Assert.AreEqual(2, FFake.Commits);
end;

initialization
  TDUnitX.RegisterTestFixture(TServiceTests);
end.
