unit PCD.Output;

{ Ausgabe an die Hardware.

  Jedes Ausgabegerät läuft in einem eigenen Thread und bekommt vom Kernel nur
  Kopien der DMX-Werte. Blockiert ein Gerät oder fällt es aus, laufen Kernel,
  Oberfläche und alle anderen Ausgaben weiter. Nach einem Fehler wird die
  Verbindung automatisch neu aufgebaut. }

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.Generics.Collections,
  PCD.Types, PCD.Project;

type
  TOutputState = (osStopped, osConnecting, osRunning, osError);

  TOutputStatus = record
    State: TOutputState;
    Message: string;
    PacketsSent: Int64;
  end;

  TOutputDriver = class
  private type
    TWorker = class(TThread)
    private
      FDriver: TOutputDriver;
    protected
      procedure Execute; override;
      procedure TerminatedSet; override;
    public
      constructor Create(Driver: TOutputDriver);
    end;
  private
    FWorker: TWorker;
    FWake: TEvent;
    FLock: TCriticalSection;
    FRoutes: TArray<TOutputRoute>;
    FPending: TDmxFrame; // je Route ein Universum
    FStatus: TOutputStatus;
    procedure SetStatus(State: TOutputState; const Message: string);
    procedure Run;
  protected
    /// Alle drei Methoden laufen ausschließlich im Thread des Treibers und
    /// melden Fehler per Exception
    procedure Open; virtual; abstract;
    procedure Close; virtual; abstract;
    procedure Send(Port: Integer; const Data: TDmxUniverse); virtual; abstract;
    /// Unveränderte Universen werden in diesem Abstand wiederholt
    function RefreshIntervalMs: Integer; virtual;
    /// Pause vor einem neuen Verbindungsversuch
    function RetryDelayMs: Integer; virtual;
  public
    constructor Create(const Routes: TArray<TOutputRoute>);
    destructor Destroy; override;
    /// Beendet den Thread, bevor Destruktoren abgeleiteter Klassen laufen
    procedure BeforeDestruction; override;
    procedure Start;
    procedure Shutdown;
    /// Übernimmt einen Frame; blockiert nur für die Dauer des Kopierens
    procedure Submit(const Frame: TDmxFrame);
    function Status: TOutputStatus;
  end;

  TOutputDriverFactory = reference to function(Config: TOutputConfig): TOutputDriver;

  TOutputManager = class
  private type
    TItem = record
      ConfigId: string;
      Driver: TOutputDriver;
    end;
  private
    FLock: TCriticalSection;
    FItems: TArray<TItem>;
    procedure FreeItems(const Items: TArray<TItem>);
  public
    constructor Create;
    destructor Destroy; override;
    /// Startet die aktivierten Ausgaben des Projekts neu
    procedure Configure(Project: TProject; Messages: TMessageList);
    procedure StopAll;
    procedure Submit(const Frame: TDmxFrame);
    function Status(const ConfigId: string): TOutputStatus;
    class procedure RegisterDriver(const Name: string; const Factory: TOutputDriverFactory);
  end;

implementation

uses
  PCD.Lang, System.Math, System.Diagnostics;

var
  Factories: TDictionary<string, TOutputDriverFactory>;

{ TOutputDriver.TWorker }

constructor TOutputDriver.TWorker.Create(Driver: TOutputDriver);
begin
  FDriver := Driver;
  inherited Create(False);
end;

procedure TOutputDriver.TWorker.TerminatedSet;
begin
  inherited;
  FDriver.FWake.SetEvent;
end;

procedure TOutputDriver.TWorker.Execute;
begin
  NameThreadForDebugging('PCD Ausgabe ' + FDriver.ClassName);
  Priority := tpHighest;
  FDriver.Run;
end;

{ TOutputDriver }

constructor TOutputDriver.Create(const Routes: TArray<TOutputRoute>);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FWake := TEvent.Create(nil, False, False, '');
  FRoutes := Copy(Routes);
  SetLength(FPending, Length(FRoutes));
end;

destructor TOutputDriver.Destroy;
begin
  FWake.Free;
  FLock.Free;
  inherited;
end;

procedure TOutputDriver.BeforeDestruction;
begin
  Shutdown;
  inherited;
end;

function TOutputDriver.RefreshIntervalMs: Integer;
begin
  Result := 1000;
end;

function TOutputDriver.RetryDelayMs: Integer;
begin
  Result := 2000;
end;

procedure TOutputDriver.SetStatus(State: TOutputState; const Message: string);
begin
  FLock.Enter;
  try
    FStatus.State := State;
    FStatus.Message := Message;
  finally
    FLock.Leave;
  end;
end;

function TOutputDriver.Status: TOutputStatus;
begin
  FLock.Enter;
  try
    Result := FStatus;
  finally
    FLock.Leave;
  end;
end;

procedure TOutputDriver.Start;
begin
  if FWorker = nil then
    FWorker := TWorker.Create(Self);
end;

procedure TOutputDriver.Shutdown;
begin
  FreeAndNil(FWorker);
end;

procedure TOutputDriver.Submit(const Frame: TDmxFrame);
var
  I: Integer;
begin
  FLock.Enter;
  try
    for I := 0 to High(FRoutes) do
      if FRoutes[I].Universe <= High(Frame) then
        FPending[I] := Frame[FRoutes[I].Universe];
  finally
    FLock.Leave;
  end;
  FWake.SetEvent;
end;

procedure TOutputDriver.Run;
var
  Current: TDmxFrame;
  Last: TDmxFrame;
  LastSent: TArray<Int64>;
  I: Integer;
  Clock: TStopwatch;
  Now, RetryUntil: Int64;
begin
  SetLength(Last, Length(FRoutes));
  SetLength(LastSent, Length(FRoutes));
  Clock := TStopwatch.StartNew;
  while not TThread.CheckTerminated do
  begin
    SetStatus(osConnecting, '');
    try
      try
        Open;
        SetStatus(osRunning, '');
        for I := 0 to High(LastSent) do
          LastSent[I] := -1; // nach dem Verbinden alles senden
        while not TThread.CheckTerminated do
        begin
          FLock.Enter;
          try
            Current := Copy(FPending);
          finally
            FLock.Leave;
          end;
          for I := 0 to High(FRoutes) do
          begin
            Now := Clock.ElapsedMilliseconds;
            if (LastSent[I] < 0) or (Now - LastSent[I] >= RefreshIntervalMs) or
              not CompareMem(@Current[I], @Last[I], SizeOf(TDmxUniverse)) then
            begin
              Send(FRoutes[I].Port, Current[I]);
              Last[I] := Current[I];
              LastSent[I] := Now;
              FLock.Enter;
              Inc(FStatus.PacketsSent);
              FLock.Leave;
            end;
          end;
          FWake.WaitFor(Max(1, RefreshIntervalMs div 4));
        end;
      finally
        Close;
      end;
    except
      on E: Exception do
      begin
        SetStatus(osError, E.Message);
        RetryUntil := Clock.ElapsedMilliseconds + RetryDelayMs;
        while not TThread.CheckTerminated and (Clock.ElapsedMilliseconds < RetryUntil) do
          FWake.WaitFor(50);
      end;
    end;
  end;
  SetStatus(osStopped, '');
end;

{ TOutputManager }

constructor TOutputManager.Create;
begin
  inherited;
  FLock := TCriticalSection.Create;
end;

destructor TOutputManager.Destroy;
begin
  StopAll;
  FLock.Free;
  inherited;
end;

class procedure TOutputManager.RegisterDriver(const Name: string;
  const Factory: TOutputDriverFactory);
begin
  if Factories = nil then
    Factories := TDictionary<string, TOutputDriverFactory>.Create;
  Factories.AddOrSetValue(Name.ToLower, Factory);
end;

procedure TOutputManager.FreeItems(const Items: TArray<TItem>);
var
  Item: TItem;
begin
  for Item in Items do
    Item.Driver.Free;
end;

procedure TOutputManager.StopAll;
var
  Old: TArray<TItem>;
begin
  FLock.Enter;
  try
    Old := FItems;
    FItems := nil;
  finally
    FLock.Leave;
  end;
  // Außerhalb der Sperre beenden: Der Kernel darf nie auf ein Gerät warten
  FreeItems(Old);
end;

procedure TOutputManager.Configure(Project: TProject; Messages: TMessageList);
var
  C: TOutputConfig;
  Factory: TOutputDriverFactory;
  Item: TItem;
  NewItems: TArray<TItem>;
begin
  StopAll;
  NewItems := nil;
  for C in Project.Outputs do
  begin
    if not C.Enabled then
      Continue;
    if (Factories = nil) or not Factories.TryGetValue(C.Driver.ToLower, Factory) then
    begin
      Messages.Error(Format(Tr('Ausgabe "%s": Der Treiber "%s" ist unbekannt.'), [C.Name, C.Driver]));
      Continue;
    end;
    try
      Item.ConfigId := C.Id;
      Item.Driver := Factory(C);
      NewItems := NewItems + [Item];
      Item.Driver.Start;
    except
      on E: Exception do
        Messages.Error(Format(Tr('Ausgabe "%s": %s'), [C.Name, E.Message]));
    end;
  end;
  FLock.Enter;
  try
    FItems := NewItems;
  finally
    FLock.Leave;
  end;
end;

procedure TOutputManager.Submit(const Frame: TDmxFrame);
var
  Item: TItem;
begin
  FLock.Enter;
  try
    for Item in FItems do
      Item.Driver.Submit(Frame);
  finally
    FLock.Leave;
  end;
end;

function TOutputManager.Status(const ConfigId: string): TOutputStatus;
var
  Item: TItem;
begin
  Result := Default(TOutputStatus);
  FLock.Enter;
  try
    for Item in FItems do
      if Item.ConfigId = ConfigId then
        Exit(Item.Driver.Status);
  finally
    FLock.Leave;
  end;
end;

initialization

finalization
  Factories.Free;

end.
