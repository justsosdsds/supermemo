# -*- coding: utf-8 -*-
"""Sweep fixes: tag the two pre-existing real handlers (MIReport ->
RunExportDemo, MIImportText) as MENU_TAG_REAL so the full sweep skips them, and
drop the per-item log line again."""
import io

P = r'F:\Projects\逆向\sm19src\units\uSMMain.pas'
s = io.open(P, encoding='utf-8', errors='surrogateescape').read()


def sub_once(old, new):
    global s
    assert s.count(old) == 1, (old[:60], s.count(old))
    s = s.replace(old, new)


sub_once("  MENU_TAG_CONTAINER = 3;",
         "  MENU_TAG_CONTAINER = 3;\n"
         "  { 这两个菜单项在我接线之前就已经有真实实现（不是 DispatchAction 占位），\n"
         "    所以「把占位项全点一遍」的回归要跳过它们。 }\n"
         "  MENU_TAG_REAL = 4;")

sub_once("""  W('MIAbout');
end;""",
         """  W('MIAbout');
  { 已经有真实实现的两项：MIReport -> smdemo.RunExportDemo（会开导出对话框），
    MIImportText 同样不是占位。标成 tag=4，自检的全量点击跳开它们。 }
  if MIReport <> nil then
    MIReport.Tag := MENU_TAG_REAL;
  if MIImportText <> nil then
    MIImportText.Tag := MENU_TAG_REAL;
end;""")

sub_once("""        Inc(ACount);
        LogLine('sweep: ' + AMenu.Items[i].Name);
        try""",
         """        Inc(ACount);
        try""")

io.open(P, 'w', encoding='utf-8', errors='surrogateescape').write(s)
print('patched sweep skip list')
