# -*- coding: utf-8 -*-
"""smactions.OpenRebuiltForm takes a CLASS NAME, not the FormMap short key.
The menu wiring keeps short keys; resolve them here before calling it."""
import io

PAS = r'F:\Projects\逆向\sm19src\units\uSMMain.pas'
s = io.open(PAS, encoding='utf-8', errors='surrogateescape').read()


def sub_once(old, new):
    global s
    assert s.count(old) == 1, (old[:70], s.count(old))
    s = s.replace(old, new)


sub_once(
    "    function AskCollectionRoot(const ACaption: string): string;",
    "    function AskCollectionRoot(const ACaption: string): string;\n"
    "    function RebuiltClassName(const AKey: string): string;")

sub_once(
    "procedure TSMMain.OpenMenuForm(const AKey, ATitle: string; ANeedsCollection: Boolean);",
    """{ smactions.OpenRebuiltForm 收的是**类名**（'TOptions'），不是 FormMap 里那些
  短键（'options'）——FormMap 只在 DispatchAction 里按 Caption 反查类名时用。
  菜单这边保留短键写法，落到 OpenRebuiltForm 之前先换成类名；直接传类名也照收。 }
function TSMMain.RebuiltClassName(const AKey: string): string;
begin
  if AKey = 'options' then Result := 'TOptions'
  else if AKey = 'contents' then Result := 'TContents'
  else if AKey = 'browser' then Result := 'TBrowser'
  else if AKey = 'find' then Result := 'TMyFindDlg'
  else if AKey = 'replace' then Result := 'TMyReplaceDlg'
  else if AKey = 'statistic' then Result := 'TStats'
  else if AKey = 'about' then Result := 'TAboutBox'
  else if AKey = 'plan' then Result := 'TPlanDlg'
  else if AKey = 'workload' then Result := 'TWorkloadForm'
  else if AKey = 'sleep' then Result := 'TSleepForm'
  else if AKey = 'commander' then Result := 'TCommanderDlg'
  else if AKey = 'task' then Result := 'TTaskManager'
  else if AKey = 'mercy' then Result := 'TMercyOptions'
  else if AKey = 'element' then Result := 'TElDataWind'
  else if AKey = 'ancestor' then Result := 'TAncestors'
  else Result := AKey;
end;

procedure TSMMain.OpenMenuForm(const AKey, ATitle: string; ANeedsCollection: Boolean);""")

sub_once(
    """  LogLine('menu: open ' + AKey + ' (' + ATitle + ')');
  if not OpenRebuiltForm(AKey) then
    LogLine('menu: OpenRebuiltForm(' + AKey + ') returned False '
      + '(class not in the registration list, or the dialog raised)');""",
    """  LogLine('menu: open ' + AKey + ' -> ' + RebuiltClassName(AKey) + ' (' + ATitle + ')');
  if not OpenRebuiltForm(RebuiltClassName(AKey)) then
    LogLine('menu: OpenRebuiltForm(' + RebuiltClassName(AKey) + ') returned False '
      + '(class not in the registration list, or the dialog raised)');""")

sub_once(
    "  if not OpenRebuiltForm('contents') then",
    "  if not OpenRebuiltForm(RebuiltClassName('contents')) then")

io.open(PAS, 'w', encoding='utf-8', errors='surrogateescape').write(s)
print('patched RebuiltClassName')
