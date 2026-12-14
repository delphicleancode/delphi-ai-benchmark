unit DelphiOrders.Domain.Orders.Contracts;

interface

uses System.SysUtils;

type
  EOrderRejected = class(Exception);
  EOrderMissing = class(Exception);
  TLine = record
    ProductId, Quantity: Integer;
    Price: Currency;
  end;
  TOrder = record
    Id, CustomerId: Integer;
    Total, Discount: Currency;
    Cancelled: Boolean;
    Items: TArray<TLine>;
  end;

  /// <summary>One transaction shared by all repositories for a request.</summary>
  IUnitOfWork = interface
    procedure BeginWork;
    procedure Commit;
    procedure Rollback;
  end;

  /// <summary>Register customers and check eligibility.</summary>
  ICustomerRepository = interface
    function AddCustomer(const AName: string; AActive: Boolean): Integer;
    function IsActive(AId: Integer): Boolean;
  end;

  /// <summary>Change stock atomically and return the current price.</summary>
  IProductRepository = interface
    function AddProduct(const AName: string; APrice: Currency; AStock: Integer): Integer;
    function Reserve(AProductId, AQuantity: Integer): Currency;
    procedure Restore(AProductId, AQuantity: Integer);
  end;

  /// <summary>Store orders and claim cancellation exactly once.</summary>
  IOrderRepository = interface
    function Insert(const AOrder: TOrder): Integer;
    function Find(AId: Integer): TOrder;
    function List(APage, ALimit: Integer): TArray<TOrder>;
    procedure ClaimCancellation(AId: Integer);
  end;

  /// <summary>Coordinate pricing, stock and cancellation.</summary>
  IOrderService = interface
    function AddCustomer(const AName: string; AActive: Boolean): Integer;
    function AddProduct(const AName: string; APrice: Currency; AStock: Integer): Integer;
    function Find(AId: Integer): TOrder;
    function List(APage, ALimit: Integer): TArray<TOrder>;
    function CreateOrder(const AOrder: TOrder): Integer;
    procedure CancelOrder(AId: Integer);
  end;

  TServiceFactory = reference to function: IOrderService;

implementation
end.
