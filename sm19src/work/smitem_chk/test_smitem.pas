program test_smitem;

{$mode objfpc}{$H+}

uses
  SysUtils, Classes, smitem;

var
  st, ns: TSMItemState;
  rep: TStringList;
  g: TSMGrade;
  ex: string;
  i: Integer;
  d: Double;
  ok: Boolean;

function GName(g: TSMGrade): string;
begin
  case g of
    gBad: Result := 'Bad';
    gFail: Result := 'Fail';
    gPass: Result := 'Pass';
    gGood: Result := 'Good';
    gBright: Result := 'Great';
  else
    Result := '?';
  end;
end;

begin
  rep := TStringList.Create;
  try
    WriteLn('=== LoadAlg17 ===');
    ok := LoadAlg17('C:\supermemo\systems\EXTEST', rep);
    for i := 0 to rep.Count - 1 do
      WriteLn('  ', rep[i]);
    WriteLn('  loaded=', ok);

    WriteLn;
    WriteLn('=== U-factor row R=0,S=1,D=0..4 (must be 13.822076 8.212571 ...) ===');
    for i := 0 to 4 do
      if LookupSInc(0, 1, i, d) then
        Write(Format('%.6f ', [d]));
    WriteLn;

    WriteLn;
    WriteLn('=== AF update: measured vs smitem (AF=3.92, interval=1, FI=10) ===');
    for g := gBad to gBright do
    begin
      st.Reps := 1;
      st.Interval := 1.0;
      st.AF := 3.92;
      st.ForgettingIndex := 10;
      if ScheduleNext(st, g, ns, ex) then
        WriteLn(Format('  %-6s -> AF %.9f  interval %.2f  reps %d',
          [GName(g), ns.AF, ns.Interval, ns.Reps]))
      else
        WriteLn('  ', GName(g), ' FAILED: ', ex);
    end;

    WriteLn;
    WriteLn('=== full trace for Great ===');
    st.Reps := 1; st.Interval := 1.0; st.AF := 3.92; st.ForgettingIndex := 10;
    if ScheduleNext(st, gBright, ns, ex) then
      WriteLn(ex);

    WriteLn('=== full trace for Bad ===');
    if ScheduleNext(st, gBad, ns, ex) then
      WriteLn(ex);

    WriteLn('=== sample SInc cells ===');
    for i := 0 to 3 do
    begin
      if LookupSInc(0, i, 0, d) then
        WriteLn(Format('  R=0 S=%d D=0 : %.6f', [i, d]));
    end;
  finally
    rep.Free;
  end;
end.
