unit FileCopy.Tests.Files.Operation;

interface

uses
  System.IOUtils, System.SysUtils, DUnitX.TestFramework,
  FileCopy.Application.Files.Operation;

type
  [TestFixture]
  TOperationTests = class
  private
    FRoot: string;
    FOptions: TCopyOptions;
    function Run(ACancel: Boolean = False): TCopyProgress;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure Start_RecursiveFilter_PreservesPath;
    [Test] procedure Start_ExistingTarget_RespectsPolicy;
    [Test] procedure Cancel_BeforeStart_CopiesNothing;
    [Test] procedure Start_BlockedFile_Continues;
    [Test] procedure Create_NestedTarget_RejectsPath;
  end;

implementation

procedure TOperationTests.Setup;
begin
  FRoot := TPath.Combine(TPath.GetTempPath, TPath.GetRandomFileName);
  FOptions.Source := FRoot + '\from';
  FOptions.Destination := FRoot + '\to';
  FOptions.Recursive := False;
  FOptions.ReplaceExisting := False;
  FOptions.Extension := '';
  TDirectory.CreateDirectory(FOptions.Source + '\child');
  TDirectory.CreateDirectory(FOptions.Destination);
  TFile.WriteAllText(FOptions.Source + '\child\a.TXT', 'child');
  TFile.WriteAllText(FOptions.Source + '\a.bin', 'new');
  TFile.WriteAllText(FOptions.Source + '\b.bin', 'b');
end;

procedure TOperationTests.TearDown;
begin
  TDirectory.Delete(FRoot, True);
end;

function TOperationTests.Run(ACancel: Boolean): TCopyProgress;
var
  LOperation: IFileCopyOperation;
begin
  LOperation := TFileCopyOperation.Create(FOptions);
  if ACancel then LOperation.Cancel;
  LOperation.Start;
  LOperation.Wait;
  Result := LOperation.GetProgress;
  Assert.IsTrue(Result.Finished);
end;

procedure TOperationTests.Start_RecursiveFilter_PreservesPath;
begin
  FOptions.Recursive := True;
  FOptions.Extension := 'txt';
  Assert.AreEqual(1, Run.Total);
  Assert.AreEqual('child', TFile.ReadAllText(FOptions.Destination + '\child\a.TXT'));
end;

procedure TOperationTests.Start_ExistingTarget_RespectsPolicy;
var
  LTarget: string;
begin
  LTarget := FOptions.Destination + '\a.bin';
  TFile.WriteAllText(LTarget, 'old');
  Assert.AreEqual(1, Run.Skipped);
  Assert.AreEqual('old', TFile.ReadAllText(LTarget));
  FOptions.ReplaceExisting := True;
  Assert.AreEqual(2, Run.Copied);
  Assert.AreEqual('new', TFile.ReadAllText(LTarget));
end;

procedure TOperationTests.Cancel_BeforeStart_CopiesNothing;
var
  LProgress: TCopyProgress;
begin
  LProgress := Run(True);
  Assert.IsTrue(LProgress.Cancelled);
  Assert.AreEqual(0, LProgress.Processed);
  Assert.IsFalse(TFile.Exists(FOptions.Destination + '\b.bin'));
end;

procedure TOperationTests.Start_BlockedFile_Continues;
var
  LProgress: TCopyProgress;
begin
  TDirectory.CreateDirectory(FOptions.Destination + '\a.bin');
  LProgress := Run;
  Assert.AreEqual(2, LProgress.Processed);
  Assert.AreEqual(1, LProgress.Copied);
  Assert.Contains(LProgress.Errors, 'a.bin');
end;

procedure TOperationTests.Create_NestedTarget_RejectsPath;
begin
  FOptions.Destination := FOptions.Source + '\child';
  Assert.WillRaise(procedure begin Run; end, EArgumentException);
end;

initialization
  TDUnitX.RegisterTestFixture(TOperationTests);
end.
