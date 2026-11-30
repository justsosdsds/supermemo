{ Dump the element tree of a collection so the UI wiring test can pick
  meaningful navigation targets. Writes UTF-8 to dumptree_out.txt. }
{$mode objfpc}{$H+}

uses
  Classes, SysUtils, smcollection, smnav;

var
  C: TSMCollection;
  conts: TSMContents;
  order: TIntArray;
  out: TStringList;
  i, k: Integer;
  body: string;

function TypeNameOf(et: Byte): string;
begin
  case et of
    0: Result := 'Topic';
    1: Result := 'Item';
    4: Result := 'Concept';
  else
    Result := 'type' + IntToStr(et);
  end;
end;

begin
  if ParamCount < 1 then
  begin
    WriteLn('usage: dumptree <collection>');
    Halt(2);
  end;
  out := TStringList.Create;
  C := TSMCollection.Create(ParamStr(1));
  try
    C.Load;
    conts := C.Contents;
    order := FlattenTree(conts);
    out.Add(Format('elements=%d contents=%d flatten=%d',
      [Length(C.Elements), Length(conts), Length(order)]));
    out.Add('slot  ordinal type      parent first last prev next  childcnt  text');
    for i := 0 to High(conts) do
    begin
      body := C.ElementBodyBySlot(conts[i].Ordinal);
      body := StringReplace(body, #13, ' ', [rfReplaceAll]);
      body := StringReplace(body, #10, ' | ', [rfReplaceAll]);
      if Length(body) > 46 then
        body := Copy(body, 1, 46) + '...';
      out.Add(Format('%-5d %-7d %-9s %-6d %-5d %-4d %-4d %-4d %-9d %s',
        [conts[i].Ordinal, conts[i].Ordinal,
         TypeNameOf(C.Elements[conts[i].Ordinal - 1].ElementType),
         conts[i].Parent, conts[i].FirstChild, conts[i].LastChild,
         conts[i].PrevSibling, conts[i].NextSibling, conts[i].ChildCount, body]));
    end;
    out.Add('');
    out.Add('flatten order:');
    k := 0;
    for i := 0 to High(order) do
    begin
      Inc(k);
      out.Add(Format('  %2d. slot %d', [k, order[i]]));
    end;
    out.Add('');
    out.Add('nav from each slot:');
    for i := 0 to High(order) do
      out.Add(Format('  slot %-3d root=%-3d parent=%-3d prev=%-3d next=%-3d firstc=%-3d',
        [order[i],
         NavigateToRoot(conts, order[i]).Slot,
         NavigateParent(conts, order[i]).Slot,
         NavigatePrevInOrder(conts, order[i]).Slot,
         NavigateNextInOrder(conts, order[i]).Slot,
         NavigateFirstChild(conts, order[i]).Slot]));
  finally
    C.Free;
  end;
  out.SaveToFile(ExtractFilePath(ExpandFileName(ParamStr(0))) + 'dumptree_out.txt');
  out.Free;
  WriteLn('done -> dumptree_out.txt');
end.
