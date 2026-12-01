# -*- coding: utf-8 -*-
"""Self test: click *every* still-unwired menu item with DispatchAction muted.

All 350-odd remaining handlers are `DispatchAction(Sender, '...')` one-liners and
DispatchAction returns immediately while SuppressActions > 0, so a full sweep
proves "clicking them does not crash" without opening 350 message boxes.
"""
import io

P = r'F:\Projects\逆向\sm19src\units\uSMMain.pas'
s = io.open(P, encoding='utf-8', errors='surrogateescape').read()


def sub_once(old, new):
    global s
    assert s.count(old) == 1, (old[:60], s.count(old))
    s = s.replace(old, new)


# 1) nested sweep helper, declared after ClickQuiet
sub_once(
    """begin
  Result := False;
  if AFileName = '' then
    Exit;
  fails := 0;""",
    """begin
  { 把还没接线的菜单项全部点一遍（DispatchAction 被静音，不会弹框）。 }
  procedure SweepUnwired(AMenu: TMenuItem; var ACount, AFails: Integer);
  var
    i: Integer;
  begin
    for i := 0 to AMenu.Count - 1 do
    begin
      if (AMenu.Items[i].Tag = MENU_TAG_DISPATCH)
        and Assigned(AMenu.Items[i].OnClick) then
      begin
        Inc(ACount);
        try
          AMenu.Items[i].Click;
        except
          on E: Exception do
          begin
            Inc(AFails);
            sl.Add('FAIL  sweep-' + AMenu.Items[i].Name + '  '
              + E.ClassName + ': ' + E.Message);
          end;
        end;
      end;
      SweepUnwired(AMenu.Items[i], ACount, AFails);
    end;
  end;

begin
  Result := False;
  if AFileName = '' then
    Exit;
  fails := 0;""")

# 2) run the sweep after the sampled clicks
sub_once(
    """    sl.Add('');
    if fails = 0 then""",
    """    { 7. 剩下没接线的项（tag=0）全量点一遍：一个都不能崩 }
    swept := 0;
    sweepFails := 0;
    Inc(SuppressActions);
    try
      SweepUnwired(TheMainMenu.Items, swept, sweepFails);
    finally
      Dec(SuppressActions);
    end;
    Check('unwired-sweep', sweepFails = 0,
      Format('%d 个 tag=0 菜单项全部 Click 过，异常 %d 个', [swept, sweepFails]));
    Inc(fails, sweepFails);

    sl.Add('');
    if fails = 0 then""")

# 3) locals
sub_once(
    """  sl: TStringList;
  fails: Integer;

  procedure Check""",
    """  sl: TStringList;
  fails, swept, sweepFails: Integer;

  procedure Check""")

io.open(P, 'w', encoding='utf-8', errors='surrogateescape').write(s)
print('patched sweep')
