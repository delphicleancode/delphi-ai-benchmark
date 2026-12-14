unit Orders.Presentation;

interface

uses
  System.SysUtils, Horse;

type
  /// <summary>Registers the HTTP endpoints for customers, products and orders.</summary>
  TOrdersController = class
  private
    class procedure PostCustomer(AReq: THorseRequest; ARes: THorseResponse; ANext: TProc); static;
    class procedure PostProduct(AReq: THorseRequest; ARes: THorseResponse; ANext: TProc); static;
    class procedure PostOrder(AReq: THorseRequest; ARes: THorseResponse; ANext: TProc); static;
    class procedure GetOrder(AReq: THorseRequest; ARes: THorseResponse; ANext: TProc); static;
    class procedure GetOrders(AReq: THorseRequest; ARes: THorseResponse; ANext: TProc); static;
    class procedure PostCancel(AReq: THorseRequest; ARes: THorseResponse; ANext: TProc); static;
  public
    /// <summary>Maps validation, missing resources and stock conflicts to HTTP responses.</summary>
    class procedure HandleErrors(AReq: THorseRequest; ARes: THorseResponse; ANext: TProc); static;
    /// <summary>Registers the API routes with Horse.</summary>
    class procedure RegisterRoutes; static;
  end;

implementation

uses
  System.JSON, FireDAC.Stan.Error, FireDAC.Stan.Intf,
  Orders.Domain, Orders.Application, Orders.Infrastructure;

const
  MaxNameLength = 200;
  DefaultPage = 1;
  DefaultLimit = 20;
  MaxStoredAmount: Currency = 99999999999999.9999;

function JSONFormat: TFormatSettings;
begin
  Result := TFormatSettings.Invariant;
end;

procedure SendJSON(ARes: THorseResponse; AStatus: Integer; const ABody: string);
begin
  ARes.Status(AStatus).ContentType('application/json').Send(ABody);
end;

procedure SendError(ARes: THorseResponse; AStatus: Integer; const AMessage: string);
var
  LBody: TJSONObject;
begin
  LBody := TJSONObject.Create;
  try
    LBody.AddPair('error', AMessage);
    SendJSON(ARes, AStatus, LBody.ToJSON);
  finally
    LBody.Free;
  end;
end;

procedure SendId(ARes: THorseResponse; AStatus: Integer; AId: Int64);
begin
  SendJSON(ARes, AStatus, '{"id":' + IntToStr(AId) + '}');
end;

function ParseBody(AReq: THorseRequest): TJSONObject;
var
  LValue: TJSONValue;
begin
  LValue := TJSONObject.ParseJSONValue(AReq.Body, True, False);
  if LValue is TJSONObject then
    Exit(TJSONObject(LValue));
  LValue.Free;
  raise EOrderValidation.Create('A JSON object is required');
end;

function ReadInteger(const AText, AField: string; AMinimum: Int64;
  AMaximum: Int64): Int64;
var
  LChar: Char;
begin
  for LChar in AText do
    if not CharInSet(LChar, ['0'..'9']) then
      raise EOrderValidation.Create(AField + ' must be an integer in range');
  if not TryStrToInt64(AText, Result) then
    raise EOrderValidation.Create(AField + ' must be an integer in range');
  if (Result < AMinimum) or (Result > AMaximum) then
    raise EOrderValidation.Create(AField + ' must be an integer in range');
end;

function ReadJSONInteger(AObject: TJSONObject; const AField: string;
  AMinimum, AMaximum: Int64): Int64;
var
  LValue: TJSONValue;
begin
  LValue := AObject.GetValue(AField);
  if not (LValue is TJSONNumber) then
    raise EOrderValidation.Create(AField + ' must be an integer');
  Result := ReadInteger(LValue.Value, AField, AMinimum, AMaximum);
end;

function ReadMoney(AObject: TJSONObject; const AField: string;
  AMaximum: Currency): Currency;
var
  LValue: TJSONValue;
  LNumber: Extended;
begin
  LValue := AObject.GetValue(AField);
  if not (LValue is TJSONNumber) then
    raise EOrderValidation.Create(AField + ' must be a number');
  if not TryStrToFloat(LValue.Value, LNumber, JSONFormat) then
    raise EOrderValidation.Create(AField + ' must be a number');
  if (LNumber < 0) or (LNumber > Extended(AMaximum)) then
    raise EOrderValidation.Create(AField + ' is out of range');
  if not TryStrToCurr(LValue.Value, Result, JSONFormat) then
    raise EOrderValidation.Create(AField + ' cannot be represented as Currency');
end;

function ReadName(AObject: TJSONObject): string;
var
  LValue: TJSONValue;
begin
  LValue := AObject.GetValue('name');
  if not (LValue is TJSONString) or (LValue is TJSONNumber) then
    raise EOrderValidation.Create('name must be a string');
  Result := Trim(LValue.Value);
  if (Result = '') or (Length(Result) > MaxNameLength) then
    raise EOrderValidation.Create('name must contain 1 to 200 characters');
end;

function ReadActive(AObject: TJSONObject): Boolean;
var
  LValue: TJSONValue;
begin
  LValue := AObject.GetValue('active');
  if not (LValue is TJSONBool) then
    raise EOrderValidation.Create('active must be a boolean');
  Result := TJSONBool(LValue).AsBoolean;
end;

function ReadItem(AValue: TJSONValue): TOrderItem;
var
  LObject: TJSONObject;
begin
  if not (AValue is TJSONObject) then
    raise EOrderValidation.Create('Every order item must be an object');
  LObject := TJSONObject(AValue);
  Result.ProductId := ReadJSONInteger(LObject, 'productId', 1, High(Int64));
  Result.Quantity := Integer(ReadJSONInteger(LObject, 'quantity', 1, High(Integer)));
end;

function ReadOrder(AObject: TJSONObject): TNewOrder;
var
  LItems: TJSONValue;
  LIndex: Integer;
begin
  Result.CustomerId := ReadJSONInteger(AObject, 'customerId', 1, High(Int64));
  Result.Discount := ReadMoney(AObject, 'discount', 10);
  LItems := AObject.GetValue('items');
  if not (LItems is TJSONArray) then
    raise EOrderValidation.Create('items must be an array');
  SetLength(Result.Items, TJSONArray(LItems).Count);
  for LIndex := 0 to High(Result.Items) do
    Result.Items[LIndex] := ReadItem(TJSONArray(LItems).Items[LIndex]);
end;

function OrderJSON(const AOrder: TOrderSummary): string;
const
  JSONBoolean: array[Boolean] of string = ('false', 'true');
begin
  Result := '{"id":' + IntToStr(AOrder.Id) +
    ',"total":' + CurrToStr(AOrder.Total, JSONFormat) +
    ',"cancelled":' + JSONBoolean[AOrder.Cancelled] + '}';
end;

function ReadPageArgument(AReq: THorseRequest; const AName: string;
  ADefault: Integer): Integer;
begin
  if not AReq.Query.ContainsKey(AName) then
    Exit(ADefault);
  Result := Integer(ReadInteger(AReq.Query[AName], AName, 1, High(Integer)));
end;

function NewOrderService: TOrderService;
var
  LWork: IUnitOfWork;
begin
  LWork := TFirebirdSession.Create;
  Result := TOrderService.Create(LWork as ICustomerRepository,
    LWork as IProductRepository, LWork as IOrderRepository, LWork);
end;

class procedure TOrdersController.HandleErrors(AReq: THorseRequest;
  ARes: THorseResponse; ANext: TProc);
begin
  try
    ANext();
  except
    on E: EOrderValidation do SendError(ARes, 400, E.Message);
    on E: EJSONException do SendError(ARes, 400, 'Invalid JSON body');
    on E: EOrderNotFound do SendError(ARes, 404, E.Message);
    on E: EOrderConflict do SendError(ARes, 409, E.Message);
    on E: EFDDBEngineException do
      if E.Kind = ekRecordLocked then
        SendError(ARes, 409, 'Concurrent update conflict. Retry the request.')
      else
        raise;
  end;
end;

class procedure TOrdersController.RegisterRoutes;
begin
  THorse.Post('/api/customers', PostCustomer);
  THorse.Post('/api/products', PostProduct);
  THorse.Post('/api/orders', PostOrder);
  THorse.Get('/api/orders', GetOrders);
  THorse.Get('/api/orders/:id', GetOrder);
  THorse.Post('/api/orders/:id/cancel', PostCancel);
end;

class procedure TOrdersController.PostCustomer(AReq: THorseRequest;
  ARes: THorseResponse; ANext: TProc);
var
  LBody: TJSONObject;
  LRepo: ICustomerRepository;
  LName: string;
  LActive: Boolean;
begin
  LBody := ParseBody(AReq);
  try
    LName := ReadName(LBody);
    LActive := ReadActive(LBody);
    LRepo := TFirebirdSession.Create;
    SendId(ARes, 201, LRepo.InsertCustomer(LName, LActive));
  finally
    LBody.Free;
  end;
end;

class procedure TOrdersController.PostProduct(AReq: THorseRequest;
  ARes: THorseResponse; ANext: TProc);
var
  LBody: TJSONObject;
  LRepo: IProductRepository;
  LName: string;
  LPrice: Currency;
  LStock: Integer;
begin
  LBody := ParseBody(AReq);
  try
    LName := ReadName(LBody);
    LPrice := ReadMoney(LBody, 'price', MaxStoredAmount);
    LStock := Integer(ReadJSONInteger(LBody, 'stock', 0, High(Integer)));
    LRepo := TFirebirdSession.Create;
    SendId(ARes, 201, LRepo.InsertProduct(LName, LPrice, LStock));
  finally
    LBody.Free;
  end;
end;

class procedure TOrdersController.PostOrder(AReq: THorseRequest;
  ARes: THorseResponse; ANext: TProc);
var
  LBody: TJSONObject;
  LOrder: TNewOrder;
  LService: TOrderService;
begin
  LBody := ParseBody(AReq);
  try
    LOrder := ReadOrder(LBody);
  finally
    LBody.Free;
  end;
  LService := NewOrderService;
  try
    SendId(ARes, 201, LService.CreateOrder(LOrder));
  finally
    LService.Free;
  end;
end;

class procedure TOrdersController.GetOrder(AReq: THorseRequest;
  ARes: THorseResponse; ANext: TProc);
var
  LId: Int64;
  LRepo: IOrderRepository;
begin
  LId := ReadInteger(AReq.Params['id'], 'id', 1, High(Int64));
  LRepo := TFirebirdSession.Create;
  SendJSON(ARes, 200, OrderJSON(LRepo.FindOrder(LId)));
end;

function OrdersJSON(const AOrders: TArray<TOrderSummary>): string;
var
  LJSON: TStringBuilder;
  LIndex: Integer;
begin
  LJSON := TStringBuilder.Create;
  try
    LJSON.Append('[');
    for LIndex := 0 to High(AOrders) do
    begin
      if LIndex > 0 then
        LJSON.Append(',');
      LJSON.Append(OrderJSON(AOrders[LIndex]));
    end;
    LJSON.Append(']');
    Result := LJSON.ToString;
  finally
    LJSON.Free;
  end;
end;

class procedure TOrdersController.GetOrders(AReq: THorseRequest;
  ARes: THorseResponse; ANext: TProc);
var
  LPage, LLimit: Integer;
  LRepo: IOrderRepository;
begin
  LPage := ReadPageArgument(AReq, 'page', DefaultPage);
  LLimit := ReadPageArgument(AReq, 'limit', DefaultLimit);
  LRepo := TFirebirdSession.Create;
  SendJSON(ARes, 200, OrdersJSON(LRepo.ListOrders(Int64(LPage - 1) * LLimit, LLimit)));
end;

class procedure TOrdersController.PostCancel(AReq: THorseRequest;
  ARes: THorseResponse; ANext: TProc);
var
  LId: Int64;
  LService: TOrderService;
begin
  LId := ReadInteger(AReq.Params['id'], 'id', 1, High(Int64));
  LService := NewOrderService;
  try
    LService.CancelOrder(LId);
    SendId(ARes, 200, LId);
  finally
    LService.Free;
  end;
end;

end.
