unit FileCopy.Application.Files.Operation;

interface

uses
  System.SysUtils, System.Classes, System.Threading, System.SyncObjs, System.Types;

type
  TCopyOptions = record
    Source, Destination, Extension: string;
    Recursive, ReplaceExisting: Boolean;
  end;

  TCopyProgress = record
    Total, Processed, Copied, Skipped: Integer;
    Errors: string;
    Finished, Cancelled: Boolean;
  end;

  /// <summary>Copy a single selected file on the worker thread.</summary>
  IFileWriter = interface
    /// <summary>Write a file or raise a typed I/O error.</summary>
    procedure WriteFile(const ASource, ATarget: string; AReplace: Boolean);
  end;

  /// <summary>One asynchronous operation with a synchronized progress snapshot.</summary>
  IFileCopyOperation = interface
    /// <summary>Schedule the copy once.</summary>
    procedure Start;
    /// <summary>Stop before processing another file.</summary>
    procedure Cancel;
    /// <summary>Wait for the worker without dispatching VCL callbacks.</summary>
    procedure Wait;
    /// <summary>Read counters and errors atomically.</summary>
    function GetProgress: TCopyProgress;
  end;

  TFileCopyOperation = class(TInterfacedObject, IFileCopyOperation)
  private
    FOptions: TCopyOptions;
    FState: TCopyProgress;
    FTask: ITask;
    FWriter: IFileWriter;
    FStop: Integer;
    procedure Execute;
    procedure CopyOne(const AFile: string);
    procedure ProcessFiles;
    procedure ReportError(const AMessage: string);
    function ListFiles: TStringDynArray;
  public
    /// <summary>Capture options before scheduling any work.</summary>
    constructor Create(const AOptions: TCopyOptions; const AWriter: IFileWriter = nil);
    destructor Destroy; override;
    procedure Start;
    procedure Cancel;
    procedure Wait;
    function GetProgress: TCopyProgress;
  end;

implementation

uses
  System.IOUtils, System.StrUtils;

type
  TDiskWriter = class(TInterfacedObject, IFileWriter)
  public
    procedure WriteFile(const ASource, ATarget: string; AReplace: Boolean);
  end;

procedure TDiskWriter.WriteFile(const ASource, ATarget: string; AReplace: Boolean);
begin
  TDirectory.CreateDirectory(ExtractFileDir(ATarget));
  TFile.Copy(ASource, ATarget, AReplace);
end;

constructor TFileCopyOperation.Create(const AOptions: TCopyOptions; const AWriter: IFileWriter);
begin
  inherited Create;
  FWriter := AWriter;
  if not Assigned(FWriter) then FWriter := TDiskWriter.Create;
  FOptions := AOptions;
  if AOptions.Source.Trim.IsEmpty or AOptions.Destination.Trim.IsEmpty then
    raise EArgumentException.Create('Choose both folders.');
  FOptions.Source := IncludeTrailingPathDelimiter(ExpandFileName(AOptions.Source));
  FOptions.Destination := IncludeTrailingPathDelimiter(ExpandFileName(AOptions.Destination));
  if StartsText(FOptions.Source, FOptions.Destination) then
    raise EArgumentException.Create('Choose a destination outside the source.');
  if (FOptions.Extension <> '') and not FOptions.Extension.StartsWith('.') then
    FOptions.Extension := '.' + FOptions.Extension;
end;

destructor TFileCopyOperation.Destroy;
begin
  Cancel;
  if Assigned(FTask) and not GetProgress.Finished then Wait;
  inherited;
end;

procedure TFileCopyOperation.Start;
begin
  if Assigned(FTask) then
    raise EInvalidOpException.Create('Operation already started.');
  FTask := TTask.Run(procedure begin Execute; end);
end;

procedure TFileCopyOperation.Cancel;
begin
  TInterlocked.Exchange(FStop, 1);
end;

procedure TFileCopyOperation.Wait;
begin
  if Assigned(FTask) then FTask.Wait;
end;

function TFileCopyOperation.GetProgress: TCopyProgress;
begin
  TMonitor.Enter(Self);
  try
    Result := FState;
  finally
    TMonitor.Exit(Self);
  end;
end;

function TFileCopyOperation.ListFiles: TStringDynArray;
var
  LMode: TSearchOption;
begin
  LMode := TSearchOption.soTopDirectoryOnly;
  if FOptions.Recursive then
    LMode := TSearchOption.soAllDirectories;
  Result := TDirectory.GetFiles(FOptions.Source, '*', LMode,
    function(const APath: string; const ASearchRec: TSearchRec): Boolean
    begin
      Result := FOptions.Extension.IsEmpty or
        SameText(ExtractFileExt(ASearchRec.Name), FOptions.Extension);
    end);
end;

procedure TFileCopyOperation.ReportError(const AMessage: string);
begin
  TMonitor.Enter(Self);
  try
    FState.Errors := FState.Errors + AMessage + sLineBreak;
  finally
    TMonitor.Exit(Self);
  end;
end;

procedure TFileCopyOperation.CopyOne(const AFile: string);
var
  LTarget: string;
  LSkip: Boolean;
begin
  LTarget := FOptions.Destination + AFile.Substring(FOptions.Source.Length);
  LSkip := not FOptions.ReplaceExisting and TFile.Exists(LTarget);
  if not LSkip then
    FWriter.WriteFile(AFile, LTarget, FOptions.ReplaceExisting);
  TMonitor.Enter(Self);
  try
    if LSkip then Inc(FState.Skipped) else Inc(FState.Copied);
  finally
    TMonitor.Exit(Self);
  end;
end;

procedure TFileCopyOperation.ProcessFiles;
var
  LFiles: TStringDynArray;
  LFile: string;
begin
  LFiles := ListFiles;
  TMonitor.Enter(Self);
  try FState.Total := Length(LFiles); finally TMonitor.Exit(Self); end;
  for LFile in LFiles do
  begin
    if TInterlocked.CompareExchange(FStop, 0, 0) <> 0 then Break;
    try
      CopyOne(LFile);
    except
      on E: EInOutError do ReportError(LFile + ': ' + E.Message);
      on E: EOSError do ReportError(LFile + ': ' + E.Message);
      on E: EStreamError do ReportError(LFile + ': ' + E.Message);
    end;
    TMonitor.Enter(Self);
    try Inc(FState.Processed); finally TMonitor.Exit(Self); end;
  end;
end;

procedure TFileCopyOperation.Execute;
begin
  try
    try
      ProcessFiles;
    except
      on E: Exception do
      begin
        ReportError(E.ClassName + ': ' + E.Message);
        raise;
      end;
    end;
  finally
    TMonitor.Enter(Self);
    try
      FState.Cancelled := TInterlocked.CompareExchange(FStop, 0, 0) <> 0;
      FState.Finished := True;
    finally
      TMonitor.Exit(Self);
    end;
  end;
end;

end.
