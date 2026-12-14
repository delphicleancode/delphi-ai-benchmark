unit Orders.Domain;

interface

uses
  System.SysUtils;

type
  EOrderValidation = class(Exception);
  EOrderNotFound = class(Exception);
  EOrderConflict = class(Exception);

  TOrderItem = record
    ProductId: Int64;
    Quantity: Integer;
  end;

  TNewOrder = record
    CustomerId: Int64;
    Discount: Currency;
    Items: TArray<TOrderItem>;
  end;

  TOrderSummary = record
    Id: Int64;
    Total: Currency;
    Cancelled: Boolean;
  end;

  /// <summary>Persists customers and checks eligibility for a new order.</summary>
  ICustomerRepository = interface
    ['{6668BEB2-D253-4134-B78E-8ED436A43A97}']
    function InsertCustomer(const AName: string; AActive: Boolean): Int64;
    function IsActiveCustomer(ACustomerId: Int64): Boolean;
  end;

  /// <summary>Persists products and changes their available stock.</summary>
  IProductRepository = interface
    ['{07BC7D83-80AA-487C-AE70-FC36DD0D674E}']
    function InsertProduct(const AName: string; APrice: Currency;
      AStock: Integer): Int64;
    /// <summary>Atomically reserves stock and returns the current unit price.</summary>
    function ReserveStock(AProductId: Int64; AQuantity: Integer): Currency;
    procedure RestoreStock(AProductId: Int64; AQuantity: Integer);
  end;

  /// <summary>Persists order headers and the quantities reserved for each order.</summary>
  IOrderRepository = interface
    ['{66E1BF22-E7DF-40DB-82F0-DF78F0E4C713}']
    function InsertOrder(ACustomerId: Int64; ADiscount: Currency): Int64;
    procedure InsertItem(AOrderId: Int64; const AItem: TOrderItem;
      AUnitPrice: Currency);
    procedure SetTotal(AOrderId: Int64; ATotal: Currency);
    function FindOrder(AOrderId: Int64): TOrderSummary;
    function ListOrders(AOffset: Int64; ALimit: Integer): TArray<TOrderSummary>;
    function ListItems(AOrderId: Int64): TArray<TOrderItem>;
    /// <summary>Returns true only for the transaction that changes the order to cancelled.</summary>
    function TryCancel(AOrderId: Int64): Boolean;
  end;

  /// <summary>Controls the transaction shared by the repositories.</summary>
  IUnitOfWork = interface
    ['{FE44BDF3-0BDE-4EEA-902C-58FA2A849CFD}']
    procedure BeginWork;
    procedure Commit;
    procedure Rollback;
  end;

implementation

end.
