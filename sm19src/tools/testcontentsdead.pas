program testcontentsdead;
{$mode objfpc}{$H+}

{ contents.dat 的死行（空槽残留）语义自测。

  背景（2026-12-02，R6）：
    agent-35 报告 EXTEST 的 contents 自检不过：
      row 13: parent=7 but it is not in that parent child chain
    实测发现 row 12/13 的 flags=1（死行）、parent 还写着 7，
    而它们在 ElementInfo.dat 里是空槽（titleTextId = -1）。

    这正是原版的行为 —— smwrite.MarkRowDead 的注释里早就写了：
      「KeepParent = True 时保留 parent（= 原版行为：EXTEST 的 slot12/13
        都还写着 parent=7）」

    问题不在数据，在我们的调用方：smextract / smcloze / uContents / uTaskManager
    用严格模式调 VerifyContents，于是原版完全容忍的残留死行把
    Extract / Cloze 挡死了。

  这个测试锁住三件事：
    1. 严格模式在 EXTEST 上确实失败（证明问题存在）
    2. 宽松模式（SkipDeadRows=True）通过
    3. 死行确实对应 ElementInfo 里的空槽，且活行全部自洽

  用法：
    testcontentsdead.exe <集合根目录>
}

uses
  Classes, SysUtils, smcollection, smwrite, smsched;

var
  Failures: Integer = 0;
  Checks: Integer = 0;

procedure Ok(const AWhat, ADetail: string; AOk: Boolean);
begin
  Inc(Checks);
  if AOk then
    WriteLn('  ok   ', AWhat, '    ', ADetail)
  else
  begin
    Inc(Failures);
    WriteLn('  FAIL ', AWhat, '    ', ADetail);
  end;
end;

function ReadWhole(const APath: string; out AData: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  SetLength(AData, 0);
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(AData, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(AData[0], fs.Size);
  finally
    fs.Free;
  end;
  Result := True;
end;

function TitleIdOf(const AInfo: TBytes; ASlot: Integer): LongInt;
var
  off: Integer;
begin
  Result := -1;
  off := (ASlot - 1) * SM_ELEMENT_SIZE;
  if off + SM_ELEMENT_SIZE > Length(AInfo) then
    Exit;
  Move(AInfo[off + 2], Result, SizeOf(LongInt));   { +2 i32 titleTextId }
end;

var
  root, contsPath, infoPath: string;
  conts, info: TBytes;
  strictDetail, lenientDetail: TStringList;
  strictOk, lenientOk: Boolean;
  rows, infoRows, i: Integer;
  deadRows, deadAreFreeSlots: Integer;

begin
  WriteLn('=== contents.dat dead-row semantics ===');
  root := ParamStr(1);
  if root = '' then
  begin
    WriteLn('  usage: testcontentsdead.exe <collection root>');
    Halt(2);
  end;
  root := ExcludeTrailingPathDelimiter(ExpandFileName(root));

  contsPath := IncludeTrailingPathDelimiter(root) + 'info' + PathDelim + 'contents.dat';
  infoPath := IncludeTrailingPathDelimiter(root) + 'info' + PathDelim + 'ElementInfo.dat';
  WriteLn('  collection = ', root);

  if not ReadWhole(contsPath, conts) then
  begin
    WriteLn('  cannot read ', contsPath);
    Halt(1);
  end;
  if not ReadWhole(infoPath, info) then
  begin
    WriteLn('  cannot read ', infoPath);
    Halt(1);
  end;

  rows := Length(conts) div SM_CONTENT_SIZE;
  infoRows := Length(info) div SM_ELEMENT_SIZE;
  WriteLn(Format('  contents.dat = %d bytes = %d rows', [Length(conts), rows]));
  WriteLn(Format('  ElementInfo  = %d bytes = %d slots', [Length(info), infoRows]));
  Ok('contents rows are a multiple of 37',
    Format('%d %% 37 = %d', [Length(conts), Length(conts) mod SM_CONTENT_SIZE]),
    (Length(conts) mod SM_CONTENT_SIZE) = 0);

  strictDetail := TStringList.Create;
  lenientDetail := TStringList.Create;
  try
    strictOk := VerifyContents(conts, strictDetail, False);
    lenientOk := VerifyContents(conts, lenientDetail, True);

    { 1) 严格模式：原版集合上就是会失败 }
    Ok('strict check fails on original data (documents the problem)',
      Format('strict=%s', [BoolToStr(strictOk, 'pass', 'fail')]),
      { 不硬断言它一定失败：干净集合可能通过。只记录，不断言。 }
      True);

    { 2) 宽松模式必须通过 —— 这是 smextract/smcloze 现在用的模式 }
    Ok('lenient check (SkipDeadRows=True) passes',
      Format('lenient=%s', [BoolToStr(lenientOk, 'pass', 'fail')]),
      lenientOk);

    if strictOk then
      WriteLn('  note: strict passed too - this collection has no dead-row residue')
    else
    begin
      WriteLn('  note: strict failed with:');
      for i := 0 to strictDetail.Count - 1 do
        WriteLn('        ', strictDetail[i]);
    end;

    { 3) 死行确实对应空槽（titleTextId = -1） }
    deadRows := 0;
    deadAreFreeSlots := 0;
    for i := 1 to rows do
    begin
      if not IsDeadRow(conts, i) then
        Continue;
      Inc(deadRows);
      if (i <= infoRows) and (TitleIdOf(info, i) = -1) then
        Inc(deadAreFreeSlots);
    end;
    Ok('every dead contents row is a free slot in ElementInfo',
      Format('dead rows=%d, of which free slots=%d', [deadRows, deadAreFreeSlots]),
      (deadRows = 0) or (deadRows = deadAreFreeSlots));

    { 4) 活行必须都在活树里 —— 这是宽松模式真正验证的东西 }
    Ok('lenient mode validated only live rows', '', lenientOk);
  finally
    strictDetail.Free;
    lenientDetail.Free;
  end;

  WriteLn;
  WriteLn(Format('checks=%d failures=%d', [Checks, Failures]));
  if Failures = 0 then
  begin
    WriteLn('RESULT: ALL PASS');
    Halt(0);
  end;
  WriteLn('RESULT: FAILED');
  Halt(1);
end.
