program DelphiOrders;

{$APPTYPE CONSOLE}

uses
  System.SysUtils, Horse, FireDAC.Comp.Client, FireDAC.Phys.FB,
  DelphiOrders.Domain.Orders.Contracts, DelphiOrders.Application.Orders.Service,
  DelphiOrders.Infrastructure.Orders.Firebird, DelphiOrders.Presentation.Orders.Controller;

function NewService: IOrderService;
var
  LStore: TOrderStore;
  LWork: IUnitOfWork;
begin
  LStore := TOrderStore.Create;
  LWork := LStore;
  Result := TOrderService.Create(LWork, LStore, LStore, LStore);
end;

procedure Run;
var
  LDriver: TFDPhysFBDriverLink;
begin
  LDriver := TFDPhysFBDriverLink.Create(nil);
  try
    LDriver.Embedded := True;
    LDriver.VendorLib := GetEnvironmentVariable('ORDERS_CLIENT');
    FDManager.Active := True;
    TOrderController.RegisterRoutes(NewService);
    THorse.Listen(StrToIntDef(GetEnvironmentVariable('ORDERS_PORT'), 9000), '127.0.0.1');
  finally
    LDriver.Free;
  end;
end;

begin
  Run;
end.
