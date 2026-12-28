program PCDTests;

{$APPTYPE CONSOLE}
{$STRONGLINKTYPES ON}

uses
  System.SysUtils,
  DUnitX.TestFramework,
  DUnitX.Loggers.Console,
  Tests.Files in 'Tests.Files.pas',
  Tests.Kernel in 'Tests.Kernel.pas',
  Tests.Output in 'Tests.Output.pas',
  Tests.Devices in 'Tests.Devices.pas',
  Tests.App in 'Tests.App.pas',
  Tests.Flow in 'Tests.Flow.pas',
  Tests.Remote in 'Tests.Remote.pas',
  Tests.Api in 'Tests.Api.pas',
  Tests.Aim in 'Tests.Aim.pas',
  Tests.Timeline in 'Tests.Timeline.pas',
  LegacyWriter in 'LegacyWriter.pas',
  Tests.Import in 'Tests.Import.pas',
  Tests.Serial in 'Tests.Serial.pas',
  Tests.Usb in 'Tests.Usb.pas',
  Tests.Lang in 'Tests.Lang.pas';

var
  Runner: ITestRunner;
  Results: IRunResults;
begin
  ReportMemoryLeaksOnShutdown := True;
  try
    TDUnitX.CheckCommandLine;
    Runner := TDUnitX.CreateRunner;
    Runner.UseRTTI := False;
    Runner.FailsOnNoAsserts := False;
    Runner.AddLogger(TDUnitXConsoleLogger.Create(True));
    Results := Runner.Execute;
    if not Results.AllPassed then
      ExitCode := 1;
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 2;
    end;
  end;
end.
