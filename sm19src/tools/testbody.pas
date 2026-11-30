program testbody;
{ 验证 smcollection.ElementBody 能读出元素正文。
  结果同时写到 testbody_out.txt（UTF-8），避开控制台编码问题。

用法：
  testbody.exe "C:\supermemo\systems\EXTEST"
}
{$mode objfpc}{$H+}

uses
  Classes, SysUtils, smcollection, smcompon;

var
  C: TSMCollection;
  out: TStringList;
  els: TSMElements;
  i, k, n: Integer;
  body: string;
  comp: TBytes;
  gs: TSMComponentGroups;

  procedure P(const S: string);
  begin
    out.Add(S);
  end;

begin
  if ParamCount < 1 then
  begin
    WriteLn('usage: testbody.exe <collection>');
    Halt(2);
  end;

  out := TStringList.Create;
  C := TSMCollection.Create(ParamStr(1));
  try
    try
      if not C.Load then
        P('WARN: Load 返回 False（可能缺 alg17 矩阵）');

      P('=== 元素与正文 ===');
      els := C.Elements;
      P(Format('共 %d 个元素', [Length(els)]));
      P('');
      for i := 0 to High(els) do
      begin
        if els[i].TitleId = -1 then
        begin
          P(Format('slot%-3d [空槽]', [i + 1]));
          Continue;
        end;
        body := C.ElementBody(els[i].TitleId);
        P(Format('slot%-3d type=%d titleId=%-4d componPos=%-6d 正文 %d 字节',
          [i + 1, els[i].ElementType, els[i].TitleId, els[i].ComponPos, Length(body)]));
        if body <> '' then
        begin
          if Length(body) > 100 then
            P('         ' + Copy(body, 1, 100) + '...')
          else
            P('         ' + body);
        end;
      end;

      P('');
      P('=== compon.dat 扫描 ===');
      comp := C.ComponData;
      P(Format('compon.dat %d 字节', [Length(comp)]));
      gs := ScanGroups(comp);
      P(Format('共 %d 组', [Length(gs)]));
      n := 0;
      for i := 0 to High(gs) do
        Inc(n, gs[i].Count);
      P(Format('共 %d 个组件', [n]));
      P('');
      P('前 12 组：');
      for i := 0 to High(gs) do
      begin
        if i >= 12 then
          Break;
        body := '';
        for k := 0 to High(gs[i].Components) do
        begin
          if k > 0 then
            body := body + ', ';
          body := body + gs[i].Components[k].TypeName;
        end;
        P(Format('  @%-5d slot=%-2d count=%-2d layout=%-12s [%s]',
          [gs[i].Pos, gs[i].Slot, gs[i].Count, gs[i].Layout, body]));
      end;

      P('');
      P('=== 阅读位置 ===');
      for i := 0 to High(gs) do
      begin
        if (gs[i].Count > 0) and (gs[i].ReadPointComponent > 0) then
          P(Format('  @%-5d Start=%-4d Len=%-3d Comp=%d Scroll=%d',
            [gs[i].Pos, gs[i].ReadPointStart, gs[i].ReadPointLength,
             gs[i].ReadPointComponent, gs[i].ReadPointScrollTop]));
      end;
    except
      on E: Exception do
        P('EXCEPTION: ' + E.ClassName + ': ' + E.Message);
    end;
  finally
    C.Free;
  end;

  out.SaveToFile(ExtractFilePath(ParamStr(0)) + 'testbody_out.txt');
  WriteLn('done -> testbody_out.txt');
  out.Free;
end.
