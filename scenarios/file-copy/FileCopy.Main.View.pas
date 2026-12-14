/// <summary>
/// Main form of the file copy application.
/// Allows you to select source and destination folder, list and copy files.
/// </summary>
unit FileCopy.Main.View;

interface

uses
  Winapi.Windows,
  Winapi.Messages,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Types,
  Vcl.Graphics,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.Dialogs,
  Vcl.StdCtrls,
  Vcl.ComCtrls,
  Vcl.ExtCtrls,
  FileCopy.Application.Files.Operation,
  FileCopy.Service.Copier;

type
  TfrmMain = class(TForm)
    tmrProgress: TTimer;
    chkRecursive, chkReplace: TCheckBox;
    edtExtension: TEdit;
    pnlTop: TPanel;
    pnlCenter: TPanel;
    pnlBottom: TPanel;
    stbMain: TStatusBar;
    lblSource: TLabel;
    edtSource: TEdit;
    btnSelectSource: TButton;
    lblDest: TLabel;
    edtDest: TEdit;
    btnSelectDest: TButton;
    lblFiles: TLabel;
    lbxFiles: TListBox;
    btnCopy: TButton;
    prgCopy: TProgressBar;
    dlgSelectFolder: TFileOpenDialog;
    procedure tmrProgressTimer(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure btnSelectSourceClick(Sender: TObject);
    procedure btnSelectDestClick(Sender: TObject);
    procedure btnCopyClick(Sender: TObject);
  private
    FOperation: IFileCopyOperation;
    FClosing: Boolean;
    FCopierService: IFileCopierService;
    procedure BeginCopy;
    procedure FinishCopy(const AState: TCopyProgress);
    procedure LoadFileList;
    procedure SetStatus(const AMessage: string);
    function SelectFolder(const ATitle: string): string;
  public
    constructor Create(AOwner: TComponent); override;
  end;

var
  frmMain: TfrmMain;

implementation

{$R *.dfm}

{ TfrmMain }

constructor TfrmMain.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FCopierService := TFileCopierService.Create;
  SetStatus('Select the source and destination folders.');
end;

function TfrmMain.SelectFolder(const ATitle: string): string;
begin
  Result := '';
  dlgSelectFolder.Title := ATitle;
  if dlgSelectFolder.Execute then
    Result := dlgSelectFolder.FileName;
end;

procedure TfrmMain.btnSelectSourceClick(Sender: TObject);
var
  LFolder: string;
begin
  LFolder := SelectFolder('Select Source Folder');
  if LFolder.IsEmpty then
    Exit;

  edtSource.Text := LFolder;
  LoadFileList;
end;

procedure TfrmMain.btnSelectDestClick(Sender: TObject);
var
  LFolder: string;
begin
  LFolder := SelectFolder('Select Destination Folder');
  if LFolder.IsEmpty then
    Exit;

  edtDest.Text := LFolder;
  SetStatus('Destination folder selected.');
end;

procedure TfrmMain.LoadFileList;
var
  LFiles: TStringDynArray;
  LFile: string;
begin
  lbxFiles.Items.Clear;

  if edtSource.Text = '' then
    Exit;

  LFiles := FCopierService.ListFiles(edtSource.Text);

  for LFile in LFiles do
    lbxFiles.Items.Add(TPath.GetFileName(LFile));

  SetStatus(Format('%d file(s) found.', [Length(LFiles)]));
end;

procedure TfrmMain.BeginCopy;
var
  LOptions: TCopyOptions;
begin
  LOptions.Source := edtSource.Text;
  LOptions.Destination := edtDest.Text;
  LOptions.Extension := Trim(edtExtension.Text);
  LOptions.Recursive := chkRecursive.Checked;
  LOptions.ReplaceExisting := chkReplace.Checked;
  FOperation := TFileCopyOperation.Create(LOptions);
  FOperation.Start;
  pnlTop.Enabled := False;
  btnCopy.Caption := 'Cancel';
  prgCopy.Position := 0;
  tmrProgress.Enabled := True;
end;

procedure TfrmMain.btnCopyClick(Sender: TObject);
begin
  if Assigned(FOperation) then
    FOperation.Cancel
  else
    BeginCopy;
end;

procedure TfrmMain.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  CanClose := not Assigned(FOperation);
  if CanClose then Exit;
  FClosing := True;
  FOperation.Cancel;
end;

procedure TfrmMain.tmrProgressTimer(Sender: TObject);
var
  LState: TCopyProgress;
begin
  LState := FOperation.GetProgress;
  prgCopy.Max := LState.Total;
  prgCopy.Position := LState.Processed;
  SetStatus(Format('%d/%d processed, %d copied, %d skipped',
    [LState.Processed, LState.Total, LState.Copied, LState.Skipped]));
  if not LState.Finished then Exit;
  FinishCopy(LState);
end;

procedure TfrmMain.FinishCopy(const AState: TCopyProgress);
begin
  tmrProgress.Enabled := False;
  pnlTop.Enabled := True;
  btnCopy.Caption := 'Copy Files';
  if AState.Cancelled then SetStatus('Cancelled');
  if AState.Errors <> '' then lbxFiles.Items.Text := AState.Errors;
  try
    FOperation.Wait;
  finally
    FOperation := nil;
    if FClosing then Close;
  end;
end;

procedure TfrmMain.SetStatus(const AMessage: string);
begin
  stbMain.Panels[0].Text := AMessage;
end;

end.
