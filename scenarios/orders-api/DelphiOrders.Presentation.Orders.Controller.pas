unit DelphiOrders.Presentation.Orders.Controller;

interface

uses
  System.SysUtils, System.JSON, Horse, DelphiOrders.Domain.Orders.Contracts;

type
  TOrderController = class
  private
    class var FFactory: TServiceFactory;
    class procedure Handle(AReq: THorseRequest; ARes: THorseResponse; ANext: TProc);
    class function Execute(AReq: THorseRequest): TJSONValue;
    class function ReadOrder(ABody: TJSONObject): TOrder;
    class function ReadPage(AReq: THorseRequest; const AOrders: IOrderService): TJSONArray;
    class function Serialize(const AOrder: TOrder): TJSONObject;
  public
    /// <summary>Register JSON routes before starting the HTTP listener.</summary>
    class procedure RegisterRoutes(const AFactory: TServiceFactory);
  end;

implementation

uses
  System.StrUtils, FireDAC.Stan.Error, FireDAC.Stan.Intf, Horse.Jhonson, Horse.CORS;

function RequireObject(AValue: TJSONValue): TJSONObject;
begin
  if not (AValue is TJSONObject) then raise EOrderRejected.Create('Expected a JSON object');
  Result := TJSONObject(AValue);
end;

function ReadInteger(ABody: TJSONObject; const AKey: string): Integer;
var
  LValue: TJSONValue;
begin
  LValue := ABody.GetValue(AKey);
  if not (LValue is TJSONNumber) or not TryStrToInt(LValue.Value, Result) then
    raise EOrderRejected.Create('Expected integer ' + AKey);
end;

function ReadAmount(ABody: TJSONObject; const AKey: string): Currency;
var
  LValue: TJSONValue;
begin
  LValue := ABody.GetValue(AKey);
  if not (LValue is TJSONNumber) or not TryStrToCurr(LValue.Value, Result, TFormatSettings.Invariant)
    or (Result < 0) or (Pos('E', UpperCase(LValue.Value)) <> 0)
    or ((Pos('.', LValue.Value) > 0) and (LValue.Value.Length - Pos('.', LValue.Value) > 4)) then
    raise EOrderRejected.Create('Expected a nonnegative decimal with up to four places for ' + AKey);
end;

class function TOrderController.ReadOrder(ABody: TJSONObject): TOrder;
var
  LItems: TJSONValue;
  LItem: TJSONValue;
  LLine: TLine;
begin
  Result.CustomerId := ReadInteger(ABody, 'customerId');
  Result.Discount := ReadAmount(ABody, 'discount');
  LItems := ABody.GetValue('items');
  if not (LItems is TJSONArray) then raise EOrderRejected.Create('Expected items');
  for LItem in TJSONArray(LItems) do
  begin
    LLine.ProductId := ReadInteger(RequireObject(LItem), 'productId');
    LLine.Quantity := ReadInteger(RequireObject(LItem), 'quantity');
    LLine.Price := 0;
    Result.Items := Result.Items + [LLine];
  end;
end;

class function TOrderController.Serialize(const AOrder: TOrder): TJSONObject;
begin
  Result := TJSONObject.Create;
  try
    Result.AddPair('id', TJSONNumber.Create(AOrder.Id));
    Result.AddPair('total', TJSONNumber.Create(CurrToStr(AOrder.Total, TFormatSettings.Invariant)));
    Result.AddPair('cancelled', TJSONBool.Create(AOrder.Cancelled));
  except
    Result.Free;
    raise;
  end;
end;

function PageNumber(const AValue: string; ADefault: Integer): Integer;
begin
  if AValue.IsEmpty then Exit(ADefault);
  if not TryStrToInt(AValue, Result) or (Result < 1) then
    raise EOrderRejected.Create('Invalid pagination');
end;

class function TOrderController.ReadPage(AReq: THorseRequest; const AOrders: IOrderService): TJSONArray;
const
  MaxPageSize = 100;
var
  LOrder: TOrder;
  LPage, LLimit: Integer;
begin
  LPage := PageNumber(AReq.Query['page'], 1);
  LLimit := PageNumber(AReq.Query['limit'], 20);
  if LLimit > MaxPageSize then raise EOrderRejected.Create('Page limit exceeds 100');
  Result := TJSONArray.Create;
  try
    for LOrder in AOrders.List(LPage, LLimit) do Result.AddElement(Serialize(LOrder));
  except
    Result.Free;
    raise;
  end;
end;

function RegisterRecord(const APath: string; ABody: TJSONObject; const AStore: IOrderService): Integer;
var
  LName: string;
  LStock: Integer;
begin
  if not (ABody.GetValue('name') is TJSONString) then raise EOrderRejected.Create('Name required');
  LName := ABody.GetValue('name').Value.Trim;
  if LName.IsEmpty or (LName.Length > 100) then raise EOrderRejected.Create('Invalid name');
  if EndsText('/customers', APath) then
  begin
    if not (ABody.GetValue('active') is TJSONBool) then raise EOrderRejected.Create('Invalid active flag');
    Exit(AStore.AddCustomer(LName, ABody.GetValue<Boolean>('active')));
  end;
  LStock := ReadInteger(ABody, 'stock');
  if LStock < 0 then raise EOrderRejected.Create('Invalid stock');
  Result := AStore.AddProduct(LName, ReadAmount(ABody, 'price'), LStock);
end;

function WithId(AId: Integer): TJSONObject;
begin
  Result := TJSONObject.Create;
  try
    Result.AddPair('id', TJSONNumber.Create(AId));
  except
    Result.Free;
    raise;
  end;
end;

class function TOrderController.Execute(AReq: THorseRequest): TJSONValue;
var
  LService: IOrderService;
  LId: Integer;
  LPath: string;
begin
  LService := FFactory();
  LPath := AReq.RawWebRequest.PathInfo.TrimRight(['/']);
  LId := StrToIntDef(AReq.Params['id'], 0);
  if EndsText('/cancel', LPath) then LService.CancelOrder(LId)
  else if SameText(AReq.RawWebRequest.Method, 'GET') then
  begin
    if AReq.Params['id'] = '' then Exit(ReadPage(AReq, LService));
    Exit(Serialize(LService.Find(LId)));
  end
  else if EndsText('/orders', LPath) then
    LId := LService.CreateOrder(ReadOrder(RequireObject(AReq.Body<TJSONValue>)))
  else LId := RegisterRecord(LPath, RequireObject(AReq.Body<TJSONValue>), LService);
  Result := WithId(LId);
end;

class procedure TOrderController.Handle(AReq: THorseRequest; ARes: THorseResponse; ANext: TProc);
begin
  try
    ARes.Send<TJSONValue>(Execute(AReq));
  except
    on E: EOrderRejected do ARes.Status(400).Send(E.Message);
    on E: EOrderMissing do ARes.Status(404).Send(E.Message);
    on E: EFDDBEngineException do
      if E.Kind = ekRecordLocked then ARes.Status(409).Send('Concurrent update')
      else ARes.Status(500).Send('Database failure');
  end;
end;

class procedure TOrderController.RegisterRoutes(const AFactory: TServiceFactory);
begin
  FFactory := AFactory;
  THorse.Use(CORS);
  THorse.Use(Jhonson);
  THorse.Post('/api/customers', Handle);
  THorse.Post('/api/products', Handle);
  THorse.Post('/api/orders', Handle);
  THorse.Get('/api/orders/:id', Handle);
  THorse.Get('/api/orders', Handle);
  THorse.Post('/api/orders/:id/cancel', Handle);
end;

end.
