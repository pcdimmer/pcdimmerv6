program PCDimmer6;

{$R 'PCDimmer6.res'}

uses
  Winapi.Windows,
  Winapi.ShellAPI,
  System.SysUtils,
  Vcl.Forms,
  Vcl.Themes,
  Vcl.Styles,
  App.Theme in 'App.Theme.pas',
  App.Controller in 'App.Controller.pas',
  App.Controls in 'App.Controls.pas',
  App.StageView in 'App.StageView.pas',
  App.ControlPanel in 'App.ControlPanel.pas',
  App.Dialogs in 'App.Dialogs.pas',
  App.DeviceEditor in 'App.DeviceEditor.pas',
  PCD.Http in '../core/PCD.Http.pas',
  App.Midi in 'App.Midi.pas',
  App.Surface in 'App.Surface.pas',
  App.Xctl in 'App.Xctl.pas',
  App.StreamDeck in 'App.StreamDeck.pas',
  App.QrCode in 'App.QrCode.pas',
  App.Web in 'App.Web.pas',
  App.Api in 'App.Api.pas',
  App.Osc in 'App.Osc.pas',
  App.Remote in 'App.Remote.pas',
  App.RemoteDialog in 'App.RemoteDialog.pas',
  App.Flow in 'App.Flow.pas',
  App.Panel in 'App.Panel.pas',
  App.Moods in 'App.Moods.pas',
  App.Channels in 'App.Channels.pas',
  App.Calibration in 'App.Calibration.pas',
  App.BeamDialog in 'App.BeamDialog.pas',
  App.Stage3D in 'App.Stage3D.pas',
  App.Beat in 'App.Beat.pas',
  App.MainForm in 'App.MainForm.pas';

var
  Form: TMainForm;
begin
  ReportMemoryLeaksOnShutdown := FindCmdLineSwitch('leaks');
  Randomize;
  Application.Initialize;
  Application.Title := 'PC_DIMMER 6';
  TStyleManager.TrySetStyle('Windows10 Dark');
  Application.MainFormOnTaskbar := True;
  LoadLanguage;
  Application.CreateForm(TMainForm, Form);
  Application.Run;
  if Form.Restart then
  begin
    // Erst alle Ausgänge und Anschlüsse freigeben, dann das neue Programm starten
    FreeAndNil(Form);
    ShellExecute(0, nil, PChar(ParamStr(0)), nil, nil, SW_SHOWNORMAL);
  end;
end.
