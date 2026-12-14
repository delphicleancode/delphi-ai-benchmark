unit DelphiOrders.Application.Orders.Service;

interface

uses DelphiOrders.Domain.Orders.Contracts;

type
  TOrderService = class(TInterfacedObject, IOrderService)
  private
    FWork: IUnitOfWork;
    FCustomers: ICustomerRepository;
    FProducts: IProductRepository;
    FOrders: IOrderRepository;
    procedure PriceOrder(var AOrder: TOrder);
  public
    /// <summary>Use repositories participating in the same transaction.</summary>
    constructor Create(const AWork: IUnitOfWork; const ACustomers: ICustomerRepository;
      const AProducts: IProductRepository; const AOrders: IOrderRepository);
    function AddCustomer(const AName: string; AActive: Boolean): Integer;
    function AddProduct(const AName: string; APrice: Currency; AStock: Integer): Integer;
    function Find(AId: Integer): TOrder;
    function List(APage, ALimit: Integer): TArray<TOrder>;
    function CreateOrder(const AOrder: TOrder): Integer;
    procedure CancelOrder(AId: Integer);
  end;

implementation

uses System.SysUtils;

constructor TOrderService.Create(const AWork: IUnitOfWork; const ACustomers: ICustomerRepository;
  const AProducts: IProductRepository; const AOrders: IOrderRepository);
begin
  inherited Create;
  FWork := AWork;
  FCustomers := ACustomers;
  FProducts := AProducts;
  FOrders := AOrders;
end;

function TOrderService.AddCustomer(const AName: string; AActive: Boolean): Integer;
begin
  Result := FCustomers.AddCustomer(AName, AActive);
end;

function TOrderService.AddProduct(const AName: string; APrice: Currency; AStock: Integer): Integer;
begin
  if (AStock < 0) or (APrice < 0) then raise EOrderRejected.Create('Invalid product');
  Result := FProducts.AddProduct(AName, APrice, AStock);
end;

function TOrderService.Find(AId: Integer): TOrder;
begin
  Result := FOrders.Find(AId);
end;

function TOrderService.List(APage, ALimit: Integer): TArray<TOrder>;
begin
  Result := FOrders.List(APage, ALimit);
end;

procedure TOrderService.PriceOrder(var AOrder: TOrder);
var
  LIndex: Integer;
  LLine: TLine;
begin
  if not FCustomers.IsActive(AOrder.CustomerId) then
    raise EOrderRejected.Create('An active customer is required');
  AOrder.Total := 0;
  for LIndex := 0 to High(AOrder.Items) do
  begin
    LLine := AOrder.Items[LIndex];
    if LLine.Quantity <= 0 then raise EOrderRejected.Create('Quantity must be positive');
    LLine.Price := FProducts.Reserve(LLine.ProductId, LLine.Quantity);
    AOrder.Items[LIndex] := LLine;
    AOrder.Total := AOrder.Total + LLine.Price * LLine.Quantity;
  end;
  AOrder.Total := AOrder.Total * ((100 - AOrder.Discount) / 100);
end;

function TOrderService.CreateOrder(const AOrder: TOrder): Integer;
const
  MaxDiscount = 10;
var
  LOrder: TOrder;
begin
  if (Length(AOrder.Items) = 0) or (AOrder.Discount < 0) or (AOrder.Discount > MaxDiscount) then
    raise EOrderRejected.Create('Supply items and a discount between 0 and 10');
  LOrder := AOrder;
  LOrder.Items := Copy(AOrder.Items);
  FWork.BeginWork;
  try
    PriceOrder(LOrder);
    Result := FOrders.Insert(LOrder);
    FWork.Commit;
  except
    FWork.Rollback;
    raise;
  end;
end;

procedure TOrderService.CancelOrder(AId: Integer);
var
  LLine: TLine;
  LOrder: TOrder;
begin
  FWork.BeginWork;
  try
    FOrders.ClaimCancellation(AId);
    LOrder := FOrders.Find(AId);
    for LLine in LOrder.Items do FProducts.Restore(LLine.ProductId, LLine.Quantity);
    FWork.Commit;
  except
    FWork.Rollback;
    raise;
  end;
end;

end.
