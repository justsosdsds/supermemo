# -*- coding: utf-8 -*-
"""Fix: TSMCollection.ReadInts is private -> use a local stream reader."""
p = r'F:\Projects\逆向\sm19src\units\uSMMain.pas'
raw = open(p, 'rb').read()
eol = '\r\n' if b'\r\n' in raw else '\n'
src = raw.decode('utf-8').replace('\r\n', '\n')

old = """procedure TSMMain.DoShowOutstandingQueue;
const
  QNames: array[0..2] of string =
    ('Outstanding.sub', 'OutstandingItems.sub', 'OutstandingTopics.sub');
var
  C: TSMCollection;
  t: TStringList;
  ids: TIntArray;
  fn: string;
  i, k: Integer;
begin
  if SuppressActions > 0 then
    Exit;
  if FMenuRoot = '' then
  begin
    MessageDlg('Outstanding queue', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  t := TStringList.Create;
  C := TSMCollection.Create(FMenuRoot);
  try
    C.Load;
    t.Add('Outstanding queue of ' + FMenuRoot);
    t.Add('');
    for k := 0 to High(QNames) do
    begin
      fn := IncludeTrailingPathDelimiter(FMenuRoot) + 'info' + PathDelim + QNames[k];
      if C.ReadInts(fn, ids) then
      begin
        t.Add(Format('%s - %d elements', [QNames[k], Length(ids)]));
        for i := 0 to High(ids) do
        begin
          if i >= 30 then
          begin
            t.Add('  ... (use the browser for the full list)');
            Break;
          end;
          t.Add(Format('  %d  %s', [ids[i], Trim(Copy(C.ElementText(ids[i]), 1, 60))]));
        end;
      end
      else
        t.Add(QNames[k] + ' - missing');
      t.Add('');
    end;
    LogLine('menu: Learn > Outstanding queue');
    ShowTextDialog('Outstanding queue', t.Text);
  finally
    C.Free;
    t.Free;
  end;
end;"""

new = """{ info\\*.sub = 4 字节小端 int32 元素 id 数组（与 priority.sub 同形）。
  TSMCollection.ReadInts 是私有成员，这里直接用文件流读。 }
procedure TSMMain.DoShowOutstandingQueue;
const
  QNames: array[0..2] of string =
    ('Outstanding.sub', 'OutstandingItems.sub', 'OutstandingTopics.sub');
  MAX_SHOW = 30;
var
  C: TSMCollection;
  t: TStringList;
  ids: array[0..255] of Integer;
  fn: string;
  i, k, got, total: Integer;
  fs: TFileStream;
begin
  if SuppressActions > 0 then
    Exit;
  if FMenuRoot = '' then
  begin
    MessageDlg('Outstanding queue', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  t := TStringList.Create;
  C := TSMCollection.Create(FMenuRoot);
  try
    C.Load;
    t.Add('Outstanding queue of ' + FMenuRoot);
    t.Add('');
    for k := 0 to High(QNames) do
    begin
      fn := IncludeTrailingPathDelimiter(FMenuRoot) + 'info' + PathDelim + QNames[k];
      if not FileExists(fn) then
      begin
        t.Add(QNames[k] + ' - missing');
        t.Add('');
        Continue;
      end;
      got := 0;
      total := 0;
      fs := TFileStream.Create(fn, fmOpenRead or fmShareDenyWrite);
      try
        total := fs.Size div SizeOf(Integer);
        got := total;
        if got > Length(ids) then
          got := Length(ids);
        for i := 0 to got - 1 do
          fs.ReadBuffer(ids[i], SizeOf(Integer));
      finally
        fs.Free;
      end;
      t.Add(Format('%s - %d elements', [QNames[k], total]));
      for i := 0 to got - 1 do
      begin
        if i >= MAX_SHOW then
        begin
          t.Add('  ... (use the browser for the full list)');
          Break;
        end;
        t.Add(Format('  %d  %s',
          [ids[i], Trim(Copy(C.ElementText(ids[i]), 1, 60))]));
      end;
      t.Add('');
    end;
    LogLine('menu: Learn > Outstanding queue');
    ShowTextDialog('Outstanding queue', t.Text);
  finally
    C.Free;
    t.Free;
  end;
end;"""

assert src.count(old) == 1, 'anchor not found'
src = src.replace(old, new)
if eol == '\r\n':
    src = src.replace('\n', '\r\n')
open(p, 'wb').write(src.encode('utf-8'))
print('fixed ReadInts -> local stream reader')
