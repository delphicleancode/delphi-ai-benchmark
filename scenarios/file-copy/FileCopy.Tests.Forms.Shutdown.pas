unit FileCopy.Tests.Forms.Shutdown;

interface

uses DUnitX.TestFramework;

type
  [TestFixture]
  TShutdownTests = class
  public
    [Test] procedure Close_DuringCopy_DefersUntilWorkerFinishes;
  end;

implementation

uses System.SysUtils, System.IOUtils, System.Diagnostics, System.Classes,
  Vcl.Forms, FileCopy.Main.View;

procedure ExerciseClose(AForm: TfrmMain; const ARoot: string);
const
  DeadlineMs = 5000;
var
  LWatch: TStopwatch;
begin
  AForm.edtSource.Text := ARoot + '\src';
  AForm.edtDest.Text := ARoot + '\dst';
  TDirectory.CreateDirectory(AForm.edtSource.Text);
  TFile.WriteAllText(ARoot + '\src\file.txt', 'sample');
  AForm.btnCopy.Click;
  Assert.IsTrue(AForm.tmrProgress.Enabled);
  Assert.IsFalse(AForm.CloseQuery);
  LWatch := TStopwatch.StartNew;
  while AForm.tmrProgress.Enabled and (LWatch.ElapsedMilliseconds < DeadlineMs) do
  begin
    TThread.Yield;
    AForm.tmrProgressTimer(AForm.tmrProgress);
  end;
  Assert.IsFalse(AForm.tmrProgress.Enabled);
  Assert.IsTrue(AForm.CloseQuery);
end;

procedure TShutdownTests.Close_DuringCopy_DefersUntilWorkerFinishes;
var
  LForm: TfrmMain;
  LRoot: string;
begin
  LRoot := TPath.Combine(TPath.GetTempPath, TPath.GetRandomFileName);
  LForm := TfrmMain.Create(nil);
  try
    ExerciseClose(LForm, LRoot);
  finally
    LForm.Free;
    if TDirectory.Exists(LRoot) then TDirectory.Delete(LRoot, True);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TShutdownTests);
end.
