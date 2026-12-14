unit Orders.Application;

interface

uses
  Orders.Domain;

type
  /// <summary>Coordinates order validation, stock changes and transaction boundaries.</summary>
  TOrderService = class
  private
    FCustomers: ICustomerRepository;
    FProducts: IProductRepository;
    FOrders: IOrderRepository;
    FWork: IUnitOfWork;
    procedure ValidateOrder(const AOrder: TNewOrder);
    function SaveOrder(const AOrder: TNewOrder): Int64;
  public
    /// <summary>Uses repositories enlisted in the supplied unit of work.</summary>
    constructor Create(const ACustomers: ICustomerRepository;
      const AProducts: IProductRepository; const AOrders: IOrderRepository;
      const AWork: IUnitOfWork);
    /// <summary>Creates an order and reserves its stock in one transaction.</summary>
    function CreateOrder(const AOrder: TNewOrder): Int64;
    /// <summary>Cancels an order and restores its stock at most once.</summary>
    procedure CancelOrder(AOrderId: Int64);
  end;

implementation

uses
  System.SysUtils;

const
  MaxDiscountPercent = 10;
  FullPercent = 100;
  MaxStoredAmount: Currency = 99999999999999.9999;

constructor TOrderService.Create(const ACustomers: ICustomerRepository;
  const AProducts: IProductRepository; const AOrders: IOrderRepository;
  const AWork: IUnitOfWork);
begin
  inherited Create;
  FCustomers := ACustomers;
  FProducts := AProducts;
  FOrders := AOrders;
  FWork := AWork;
end;

procedure TOrderService.ValidateOrder(const AOrder: TNewOrder);
var
  LItem: TOrderItem;
begin
  if AOrder.CustomerId <= 0 then
    raise EOrderValidation.Create('customerId must be positive');
  if (AOrder.Discount < 0) or (AOrder.Discount > MaxDiscountPercent) then
    raise EOrderValidation.Create('discount must be between 0 and 10 percent');
  if Length(AOrder.Items) = 0 then
    raise EOrderValidation.Create('items must contain at least one entry');
  for LItem in AOrder.Items do
    if (LItem.ProductId <= 0) or (LItem.Quantity <= 0) then
      raise EOrderValidation.Create('productId and quantity must be positive');
end;

function TOrderService.SaveOrder(const AOrder: TNewOrder): Int64;
var
  LItem: TOrderItem;
  LPrice, LSubtotal: Currency;
begin
  if not FCustomers.IsActiveCustomer(AOrder.CustomerId) then
    raise EOrderValidation.Create('An active customer is required');
  Result := FOrders.InsertOrder(AOrder.CustomerId, AOrder.Discount);
  LSubtotal := 0;
  for LItem in AOrder.Items do
  begin
    LPrice := FProducts.ReserveStock(LItem.ProductId, LItem.Quantity);
    if Extended(LPrice) * LItem.Quantity > Extended(MaxStoredAmount - LSubtotal) then
      raise EOrderValidation.Create('Order amount is too large');
    LSubtotal := LSubtotal + LPrice * LItem.Quantity;
    FOrders.InsertItem(Result, LItem, LPrice);
  end;
  FOrders.SetTotal(Result, LSubtotal * (FullPercent - AOrder.Discount) / FullPercent);
end;

function TOrderService.CreateOrder(const AOrder: TNewOrder): Int64;
begin
  ValidateOrder(AOrder);
  FWork.BeginWork;
  try
    Result := SaveOrder(AOrder);
    FWork.Commit;
  except
    FWork.Rollback;
    raise;
  end;
end;

procedure TOrderService.CancelOrder(AOrderId: Int64);
var
  LItem: TOrderItem;
begin
  if AOrderId <= 0 then
    raise EOrderValidation.Create('Order id must be positive');
  FWork.BeginWork;
  try
    if FOrders.TryCancel(AOrderId) then
      for LItem in FOrders.ListItems(AOrderId) do
        FProducts.RestoreStock(LItem.ProductId, LItem.Quantity)
    else
      FOrders.FindOrder(AOrderId);
    FWork.Commit;
  except
    FWork.Rollback;
    raise;
  end;
end;

end.
