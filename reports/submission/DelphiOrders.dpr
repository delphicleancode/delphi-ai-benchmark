program DelphiOrders;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  Horse,
  Horse.Jhonson,
  Horse.CORS,
  Orders.Domain in 'Orders.Domain.pas',
  Orders.Application in 'Orders.Application.pas',
  Orders.Infrastructure in 'Orders.Infrastructure.pas',
  Orders.Presentation in 'Orders.Presentation.pas';

begin
  if (GetEnvironmentVariable('ORDERS_DB') = '') or
     (GetEnvironmentVariable('ORDERS_USER') = '') or
     (GetEnvironmentVariable('ORDERS_PASSWORD') = '') then
    raise EInvalidOpException.Create(
      'Set ORDERS_DB, ORDERS_USER and ORDERS_PASSWORD before starting the API');

  THorse.Use(CORS);
  THorse.Use(TOrdersController.HandleErrors);
  THorse.Use(Jhonson);
  TOrdersController.RegisterRoutes;
  THorse.Listen(9000);
end.
