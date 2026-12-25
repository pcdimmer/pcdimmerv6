unit Tests.Kernel;

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, PCD.Types, PCD.Curves, PCD.Kernel;

type
  [TestFixture]
  TKernelTests = class
  private
    K: TKernel;
    /// 0: Dimmer 8 Bit, 1: Pan 16 Bit, 2: Gobo (Sprung), 3: virt. Dimmer, 4: Rot dazu
    procedure Go(const Id: string; const T: TArray<TKernelTarget>; Priority: Integer = PriorityNormal;
      Mode: TPlaybackMode = pmLatest; AutoStop: Boolean = True; ReleaseMs: Integer = 0);
    function Dmx(Address: Integer): Integer;
    function Value(Param: Integer): Single;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure FadeIstLinearUndPuenktlich;
    [Test] procedure SechzehnBitAusgabe;
    [Test] procedure SechzehnBitFadeOhneSpruenge;
    [Test] procedure VerzoegerungWirdEingehalten;
    [Test] procedure SprungkanalBlendetNicht;
    [Test] procedure NeuereSzeneUeberblendetUndBeendetAlte;
    [Test] procedure SzeneBeendenBlendetZurueckAufDarunterliegende;
    [Test] procedure ErneuterStartErzeugtKeinenSprung;
    [Test] procedure SzenenwechselImPlaybackGibtUebrigeKanaeleFrei;
    [Test] procedure HoechsterWertGewinnt;
    [Test] procedure SubmasterSkaliert;
    [Test] procedure GrandmasterUndBlackout;
    [Test] procedure VirtuellerDimmer;
    [Test] procedure DirekteBedienungHatVorrang;
    [Test] procedure PatchAendernErhaeltLaufendeSzene;
    [Test] procedure KurvenSindMonotonUndBegrenzt;
    [Test] procedure ZufallstestHaeltAlleGrenzenEin;
    [Test] procedure ThreadHaeltTakt;
    [Test] procedure GleichzeitigeZugriffeAusMehrerenThreads;
    [Test] procedure Geschwindigkeit;
  end;

implementation

uses
  System.Math, System.Diagnostics, System.Threading;

function T(Param: Integer; Value: Single; Fade: Integer = 0; Delay: Integer = 0): TKernelTarget;
begin
  Result := TKernelTarget.Create(Param, Value, Fade, Delay);
end;

procedure TKernelTests.Setup;
var
  P: TArray<TParamInfo>;
  I: Integer;
begin
  K := TKernel.Create;
  SetLength(P, 5);
  for I := 0 to 4 do
  begin
    P[I] := TParamInfo.Create;
    P[I].Universe := 0;
  end;
  P[0].Address := 0;
  P[0].IsIntensity := True;
  P[1].Address := 1;
  P[1].FineAddress := 2;
  P[1].Default := 0.5;
  P[2].Address := 3;
  P[2].Snap := True;
  P[3].Universe := -1;
  P[3].IsIntensity := True;
  P[3].Default := 1;
  P[4].Address := 4;
  P[4].IntensityParam := 3;
  K.SetPatch(P, 1);
  K.Tick(0);
end;

procedure TKernelTests.TearDown;
begin
  K.Free;
end;

procedure TKernelTests.Go(const Id: string; const T: TArray<TKernelTarget>; Priority: Integer;
  Mode: TPlaybackMode; AutoStop: Boolean; ReleaseMs: Integer);
var
  O: TPlaybackOptions;
begin
  O := TPlaybackOptions.Default;
  O.Priority := Priority;
  O.Mode := Mode;
  O.AutoStop := AutoStop;
  O.ReleaseMs := ReleaseMs;
  K.Play(Id, Id, T, O);
end;

function TKernelTests.Dmx(Address: Integer): Integer;
begin
  Result := K.GetFrame[0][Address];
end;

function TKernelTests.Value(Param: Integer): Single;
begin
  Result := K.GetValues[Param];
end;

procedure TKernelTests.FadeIstLinearUndPuenktlich;
begin
  Go('a', [T(0, 1, 1000)]);
  K.Tick(250);
  Assert.AreEqual(Single(0.25), Value(0), 1E-5);
  K.Tick(500);
  Assert.AreEqual(128, Dmx(0));
  K.Tick(999);
  Assert.IsTrue(Dmx(0) = 255); // 254,7 gerundet
  Assert.IsTrue(Value(0) < 1);
  K.Tick(5000); // ein ausgefallener Schritt darf nichts verfälschen
  Assert.AreEqual(Single(1), Value(0), 0);
end;

procedure TKernelTests.SechzehnBitAusgabe;
begin
  Assert.AreEqual($80, Dmx(1));
  Assert.AreEqual($00, Dmx(2));
  Go('a', [T(1, 1)]);
  K.Tick(1);
  Assert.AreEqual(255, Dmx(1));
  Assert.AreEqual(255, Dmx(2));
  Go('a', [T(1, 0.25)]);
  K.Tick(2);
  Assert.AreEqual(Round(0.25 * 65535), Dmx(1) * 256 + Dmx(2));
end;

procedure TKernelTests.SechzehnBitFadeOhneSpruenge;
var
  I, Last, Cur: Integer;
begin
  Go('a', [T(1, 0)]);
  K.Tick(1);
  Go('a', [T(1, 1, 60000)]);
  Last := 0;
  for I := 1 to 2400 do
  begin
    K.Tick(1 + I * 25);
    Cur := Dmx(1) * 256 + Dmx(2);
    Assert.IsTrue((Cur > Last) and (Cur - Last <= 29), Format('Schritt %d: %d -> %d', [I, Last, Cur]));
    Last := Cur;
  end;
end;

procedure TKernelTests.VerzoegerungWirdEingehalten;
begin
  Go('a', [T(0, 1, 100, 500)]);
  K.Tick(499);
  Assert.AreEqual(0, Dmx(0));
  K.Tick(550);
  Assert.AreEqual(Single(0.5), Value(0), 1E-4);
  K.Tick(600);
  Assert.AreEqual(255, Dmx(0));
end;

procedure TKernelTests.SprungkanalBlendetNicht;
begin
  Go('a', [T(2, 0.4, 1000)]);
  K.Tick(1);
  Assert.AreEqual(102, Dmx(3));
  Go('a', [T(2, 0.8, 1000, 200)]);
  K.Tick(150);
  Assert.AreEqual(102, Dmx(3));
  K.Tick(210);
  Assert.AreEqual(204, Dmx(3));
end;

procedure TKernelTests.NeuereSzeneUeberblendetUndBeendetAlte;
begin
  Go('a', [T(0, 1)]);
  K.Tick(10);
  Go('b', [T(0, 0.5, 1000)]);
  K.Tick(510);
  Assert.AreEqual(Single(0.75), Value(0), 1E-4);
  Assert.IsTrue(K.IsPlaying('a'));
  K.Tick(1010);
  Assert.AreEqual(Single(0.5), Value(0), 1E-6);
  Assert.IsFalse(K.IsPlaying('a'), 'a ist vollständig überdeckt');
  Assert.IsTrue(K.IsPlaying('b'));
end;

procedure TKernelTests.SzeneBeendenBlendetZurueckAufDarunterliegende;
begin
  Go('a', [T(0, 0.8)], PriorityNormal, pmLatest, False);
  K.Tick(1);
  Go('b', [T(0, 0.2)]);
  K.Tick(2);
  Assert.AreEqual(Single(0.2), Value(0), 1E-6);
  K.Stop('b', 1000);
  Assert.IsFalse(K.IsPlaying('b'));
  K.Tick(502);
  Assert.AreEqual(Single(0.5), Value(0), 1E-4);
  K.Tick(1002);
  Assert.AreEqual(Single(0.8), Value(0), 1E-6);
  Assert.AreEqual(1, Integer(Length(K.GetPlaybacks)));
  K.StopAll(0);
  K.Tick(1003);
  Assert.AreEqual(0, Dmx(0));
  Assert.AreEqual(0, Integer(Length(K.GetPlaybacks)));
end;

procedure TKernelTests.ErneuterStartErzeugtKeinenSprung;
begin
  Go('a', [T(0, 1), T(1, 0)], PriorityNormal, pmLatest, False);
  K.Tick(1);
  Go('b', [T(0, 0)], PriorityNormal, pmLatest, False);
  K.Tick(2);
  Assert.AreEqual(Single(0), Value(0), 1E-6);
  Go('a', [T(0, 1, 1000), T(1, 0, 1000)], PriorityNormal, pmLatest, False);
  K.Tick(3);
  Assert.IsTrue(Value(0) < 0.01, 'a darf nicht schlagartig sichtbar werden');
  K.Tick(502);
  Assert.AreEqual(Single(0.5), Value(0), 1E-3);
  K.Tick(1002);
  Assert.AreEqual(Single(1), Value(0), 1E-6);
end;

procedure TKernelTests.SzenenwechselImPlaybackGibtUebrigeKanaeleFrei;
begin
  Go('cue', [T(0, 1), T(1, 1)]);
  K.Tick(1);
  Go('cue', [T(0, 0.5, 100)], PriorityNormal, pmLatest, True, 100);
  K.Tick(51);
  Assert.AreEqual(Single(0.75), Value(0), 1E-3);
  Assert.AreEqual(Single(0.75), Value(1), 1E-3, 'Pan kehrt zum Grundwert zurück');
  K.Tick(101);
  Assert.AreEqual(Single(0.5), Value(1), 1E-6);
end;

procedure TKernelTests.HoechsterWertGewinnt;
begin
  Go('a', [T(0, 0.7)], PriorityNormal, pmHighest);
  Go('b', [T(0, 0.3)], PriorityNormal, pmHighest);
  K.Tick(1);
  Assert.AreEqual(Single(0.7), Value(0), 1E-6);
  Assert.IsTrue(K.IsPlaying('a'));
  K.Stop('a', 0);
  K.Tick(2);
  Assert.AreEqual(Single(0.3), Value(0), 1E-6);
end;

procedure TKernelTests.SubmasterSkaliert;
begin
  Go('a', [T(0, 1)]);
  K.SetLevel('a', 0.5);
  K.Tick(1);
  Assert.AreEqual(Single(0.5), Value(0), 1E-6);
  K.SetLevel('a', 0);
  K.Tick(2);
  Assert.AreEqual(0, Dmx(0));
  Assert.IsTrue(K.IsPlaying('a'));
end;

procedure TKernelTests.GrandmasterUndBlackout;
begin
  Go('a', [T(0, 1), T(1, 1), T(2, 1), T(4, 1)]);
  K.GrandMaster := 0.5;
  K.Tick(1);
  Assert.AreEqual(128, Dmx(0));
  Assert.AreEqual(255, Dmx(1), 'Pan bleibt unberührt');
  Assert.AreEqual(255, Dmx(3), 'Gobo bleibt unberührt');
  Assert.AreEqual(128, Dmx(4), 'Farbe über virtuellen Dimmer');
  Assert.AreEqual(Single(1), Value(0), 0, 'Anzeige zeigt den Szenenwert');
  K.Blackout := True;
  K.Tick(2);
  Assert.AreEqual(0, Dmx(0));
  Assert.AreEqual(0, Dmx(4));
  Assert.AreEqual(255, Dmx(1));
end;

procedure TKernelTests.VirtuellerDimmer;
begin
  Go('farbe', [T(4, 0.8, 1000)]);
  Go('dimmer', [T(3, 0.5, 1000)]);
  K.Tick(500);
  Assert.AreEqual(Round(0.4 * 0.75 * 255), Dmx(4));
  K.Tick(1000);
  Assert.AreEqual(Round(0.8 * 0.5 * 255), Dmx(4));
end;

procedure TKernelTests.DirekteBedienungHatVorrang;
begin
  Go('a', [T(0, 1)]);
  K.SetDirect([T(0, 0.2)]);
  K.Tick(1);
  Assert.AreEqual(51, Dmx(0));
  Go('b', [T(0, 0.9)]);
  K.Tick(2);
  Assert.AreEqual(51, Dmx(0));
  K.StopAll(0);
  K.Tick(3);
  Assert.AreEqual(51, Dmx(0), 'StopAll lässt die direkte Bedienung stehen');
  K.ClearDirect(0);
  K.Tick(4);
  Assert.AreEqual(0, Dmx(0));
end;

procedure TKernelTests.PatchAendernErhaeltLaufendeSzene;
var
  P: TArray<TParamInfo>;
begin
  Go('a', [T(0, 1, 1000), T(1, 1)]);
  K.Tick(500);
  SetLength(P, 2);
  P[0] := TParamInfo.Create;
  P[0].Universe := 0;
  P[0].Address := 100;
  P[1] := P[0];
  P[1].Address := 200;
  // alter Kanal 0 -> neu 1, der Rest entfällt
  K.SetPatch(P, 1, [1, -1, -1, -1, -1]);
  K.Tick(750);
  Assert.AreEqual(191, Dmx(200));
  Assert.AreEqual(0, Dmx(100));
  Assert.IsTrue(K.IsPlaying('a'));
end;

procedure TKernelTests.KurvenSindMonotonUndBegrenzt;
var
  C: TDimmerCurve;
  I: Integer;
  V, Last: Single;
begin
  for C := Low(TDimmerCurve) to High(TDimmerCurve) do
  begin
    Assert.AreEqual(Single(0), ApplyCurve(C, 0), 1E-3, CurveKeys[C]);
    Assert.AreEqual(Single(1), ApplyCurve(C, 1), 1E-6, CurveKeys[C]);
    Last := 0;
    for I := 0 to 5000 do
    begin
      V := ApplyCurve(C, I / 5000);
      Assert.IsTrue((V >= Last - 1E-6) and (V <= 1), Format('%s bei %d', [CurveKeys[C], I]));
      Last := V;
    end;
  end;
end;

procedure TKernelTests.ZufallstestHaeltAlleGrenzenEin;
var
  Now: Double;
  I, N: Integer;
  V: Single;
  Id: string;
  List: TArray<TKernelTarget>;
  O: TPlaybackOptions;
begin
  RandSeed := 1234;
  Now := 0;
  for I := 1 to 20000 do
  begin
    Now := Now + Random(60);
    Id := 'p' + Random(8).ToString;
    case Random(8) of
      0 .. 2:
        begin
          List := nil;
          for N := 0 to Random(6) do
            List := List + [T(Random(7) - 1, Random * 1.4 - 0.2, Random(300) - 20, Random(100) - 10)];
          O := TPlaybackOptions.Default;
          O.Priority := 100 + Random(3);
          O.Mode := TPlaybackMode(Random(2));
          O.ReleaseOthers := Random(2) = 0;
          O.AutoStop := Random(2) = 0;
          O.ReleaseMs := Random(200);
          K.Play(Id, Id, List, O);
        end;
      3: K.Stop(Id, Random(300));
      4: K.SetLevel(Id, Random * 1.2 - 0.1);
      5: K.SetDirect([T(Random(5), Random, Random(100))]);
      6: K.ReleaseDirect([Random(5)], Random(100));
      7: K.GrandMaster := Random;
    end;
    K.Tick(Now);
    for V in K.GetValues do
      if IsNan(V) or (V < -1E-5) or (V > 1.00001) then
        Assert.Fail(Format('Schritt %d: Wert %g', [I, V]));
  end;
  K.StopAll(0);
  K.ClearDirect(0);
  K.GrandMaster := 1;
  K.Tick(Now + 1);
  Assert.AreEqual(0, Integer(Length(K.GetPlaybacks)));
  Assert.AreEqual(0, Dmx(0));
  Assert.AreEqual($80, Dmx(1));
end;

procedure TKernelTests.ThreadHaeltTakt;
var
  S: TKernelStats;
begin
  K.Start(25);
  Sleep(200);
  K.ResetStats;
  Go('a', [T(0, 1, 1000)]);
  Sleep(1000 + 60);
  Assert.AreEqual(255, Dmx(0));
  Sleep(1940);
  S := K.GetStats;
  K.Shutdown;
  System.Writeln(Format('Takt: %d Schritte in 3 s, größter Abstand %.1f ms, längster Schritt %.3f ms',
    [S.TickCount, S.MaxIntervalMs, S.MaxTickMs]));
  Assert.IsTrue(Abs(S.TickCount - 120) <= 4, S.TickCount.ToString);
end;

procedure TKernelTests.GleichzeitigeZugriffeAusMehrerenThreads;
var
  Tasks: array [0 .. 3] of ITask;
  I: Integer;
  Errors: Integer;
begin
  Errors := 0;
  K.Start(1);
  for I := 0 to 3 do
    Tasks[I] := TTask.Run(
      procedure
      var
        W: TStopwatch;
        N: Integer;
        Id: string;
      begin
        W := TStopwatch.StartNew;
        N := 0;
        while W.ElapsedMilliseconds < 2000 do
          try
            Inc(N);
            Id := 'p' + (N mod 7).ToString;
            Go(Id, [T(N mod 5, 0.5, N mod 50)]);
            K.GetValues;
            K.GetPlaybacks;
            if N mod 3 = 0 then
              K.Stop(Id, 20);
          except
            AtomicIncrement(Errors);
          end;
      end);
  TTask.WaitForAll(Tasks);
  K.Shutdown;
  Assert.AreEqual(0, Errors);
end;

procedure TKernelTests.Geschwindigkeit;
const
  Channels = 32768;
var
  P: TArray<TParamInfo>;
  L: TArray<TKernelTarget>;
  I: Integer;
  W: TStopwatch;
  StartMs, TickMs: Double;
begin
  SetLength(P, Channels);
  SetLength(L, Channels);
  for I := 0 to Channels - 1 do
  begin
    P[I] := TParamInfo.Create;
    P[I].Universe := I div 512;
    P[I].Address := I mod 512;
    P[I].IsIntensity := True;
    P[I].Curve := dcGamma22;
    L[I] := T(I, Random, 1000000);
  end;
  K.SetPatch(P, 64);
  Go('unten', L);
  W := TStopwatch.StartNew;
  Go('oben', L);
  StartMs := W.Elapsed.TotalMilliseconds;
  W := TStopwatch.StartNew;
  for I := 1 to 200 do
    K.Tick(I * 25);
  TickMs := W.Elapsed.TotalMilliseconds / 200;
  System.Writeln(Format('%d Kanäle, zwei Fades gleichzeitig: Start %.1f ms, je Schritt %.2f ms',
    [Channels, StartMs, TickMs]));
  Assert.IsTrue(TickMs < 12, TickMs.ToString);
end;

initialization
  TDUnitX.RegisterTestFixture(TKernelTests);

end.
