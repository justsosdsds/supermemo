# -*- coding: utf-8 -*-
"""Add the main-window / menu hooks to sm19.lpr.

  --mainmenu=1          show the main window (the form that owns the 5 menus)
  --menutable=FILE      dump the whole menu tree (path|name|tag|enabled)
  --menuselftest=FILE   run the menu wiring self test and halt
  --menuclick=A,B,...   click real TMenuItems (via TMenuItem.Click) on a timer,
                        so modal handlers can be exercised from a script
"""
import io
import sys

LPR = r'F:\Projects\逆向\sm19src\sm19.lpr'

src = io.open(LPR, encoding='utf-8', errors='surrogateescape').read()


def sub_once(old, new, why):
    global src
    n = src.count(old)
    if n != 1:
        sys.exit('anchor %r found %d times (%s)' % (old[:60], n, why))
    src = src.replace(old, new)


sub_once(
    "  Interfaces, Forms, LResources, SysUtils, compat,",
    "  Interfaces, Forms, LResources, SysUtils, Classes, Menus, ExtCtrls, compat,",
    'uses')

sub_once(
    "    ElWind.LoadCollection(CmdOpt('open', ''));",
    "    ElWind.LoadCollection(CmdOpt('open', ''));\n"
    "    { 主窗口的菜单状态跟着走：开集合以后 Close / Learn / Contents 由灰变亮 }\n"
    "    SMMain.CollectionOpened(CmdOpt('open', ''));",
    'collection-opened hook')

sub_once(
    "begin\n  Application.Initialize;",
    """var
  GMenusLeft: TStringList = nil;
  GMenuTimer: TTimer = nil;

{ --menuclick=MIOpenContents,MIAbout 的调度：定时器每次点一个真实的 TMenuItem。
  TMenuItem.Click 自己会检查 Enabled，所以灰掉的项不会被点出去 —— 和用鼠标点
  完全同一条路径。模态对话框会在这里阻塞，正好让外面的脚本截图。 }
procedure MenuClickTick(Sender: TObject);
var
  nm: string;
  c: TComponent;
begin
  if (GMenusLeft = nil) or (GMenusLeft.Count = 0) then
  begin
    if GMenuTimer <> nil then
      GMenuTimer.Enabled := False;
    Exit;
  end;
  nm := Trim(GMenusLeft[0]);
  GMenusLeft.Delete(0);
  if GMenusLeft.Count = 0 then
    GMenuTimer.Enabled := False;
  c := SMMain.FindComponent(nm);
  if (c is TMenuItem) and TMenuItem(c).Enabled then
  begin
    LogLine('menuclick: ' + nm);
    TMenuItem(c).Click;
  end
  else if c is TMenuItem then
    LogLine('menuclick: ' + nm + ' is disabled')
  else
    LogLine('menuclick: ' + nm + ' not found');
end;

begin
  Application.Initialize;""",
    'globals')

sub_once(
    "  Application.Run;\nend.",
    """  { --mainmenu=1：把主窗口（五个菜单所在的那张窗体）真正显示出来。
    默认行为不变（只显示元素窗口），因为这个开关是给菜单接线/截图用的。 }
  if CmdOpt('mainmenu', '0') = '1' then
  begin
    SMMain.AlphaBlend := False;
    SMMain.Caption := 'SuperMemo 19 - main window';
    SMMain.Position := poDesigned;
    SMMain.Left := 20;
    SMMain.Top := 20;
    SMMain.Width := 1000;
    SMMain.Height := 600;
    SMMain.Show;
    SMMain.BringToFront;
  end;
  { --menutable=<file>：把整棵菜单树（路径|变量名|接线标记|启用状态）写出来 }
  if CmdOpt('menutable', '') <> '' then
    SMMain.DumpMenuTable(CmdOpt('menutable', ''));
  { --menuselftest=<file>：菜单接线自检，跑完直接退出（0 = 全过） }
  if CmdOpt('menuselftest', '') <> '' then
  begin
    if SMMain.RunMenuSelfTest(CmdOpt('open', ''), CmdOpt('menuselftest', '')) then
      Halt(0)
    else
      Halt(1);
  end;
  { --menuclick=ITEM[,ITEM...] [--menuclick-delay=MS]：定时点真实的菜单项 }
  if CmdOpt('menuclick', '') <> '' then
  begin
    GMenusLeft := TStringList.Create;
    GMenusLeft.Delimiter := ',';
    GMenusLeft.StrictDelimiter := True;
    GMenusLeft.DelimitedText := CmdOpt('menuclick', '');
    GMenuTimer := TTimer.Create(nil);
    GMenuTimer.Interval := StrToIntDef(CmdOpt('menuclick-delay', '1200'), 1200);
    GMenuTimer.OnTimer := @MenuClickTick;
    GMenuTimer.Enabled := True;
  end;
  Application.Run;
end.""",
    'hooks')

io.open(LPR, 'w', encoding='utf-8', errors='surrogateescape').write(src)
print('patched', LPR, len(src), 'chars')
