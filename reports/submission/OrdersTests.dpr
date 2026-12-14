program OrdersTests;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  DUnitX.TestFramework,
  DUnitX.Loggers.Console,
  DUnitX.Loggers.Xml.NUnit,
  Orders.Domain in 'Orders.Domain.pas',
  Orders.Application in 'Orders.Application.pas',
  Orders.ServiceTests in 'Orders.ServiceTests.pas';

var
  LRunner: ITestRunner;
  LResults: IRunResults;
begin
  TDUnitX.CheckCommandLine;
  LRunner := TDUnitX.CreateRunner;
  LRunner.UseRTTI := True;
  LRunner.AddLogger(TDUnitXConsoleLogger.Create(True));
  LRunner.AddLogger(TDUnitXXMLNUnitFileLogger.Create(TDUnitX.Options.XMLOutputFile));
  LResults := LRunner.Execute;
  if not LResults.AllPassed then
    System.ExitCode := 1;
end.
