# -*- coding: utf-8 -*-
"""Wire the core entries of the main-window menus in uSMMain.pas.

Only units/uSMMain.pas is touched (plus sm19.lpr in a second script):
  * uses clause gains Clipbrd, smsettings, smextract, uElWind, uLearnForm
  * new private state + helpers at the end of the field/method blocks
  * the ~28 core handlers stop calling DispatchAction and call real code
  * a new implementation block at the end of the file (menu state machine,
    runtime menu items for the entries the .lfm does not have, menu dump and
    self test)
"""
import io
import re
import sys

PAS = r'F:\Projects\逆向\sm19src\units\uSMMain.pas'

src = io.open(PAS, encoding='utf-8', errors='surrogateescape').read()


def sub_once(old, new, why):
    global src
    n = src.count(old)
    if n != 1:
        sys.exit('anchor %r found %d times (%s)' % (old[:60], n, why))
    src = src.replace(old, new)


# ---------------------------------------------------------------- 1. uses
sub_once(
    "compat, smactions, smdemo;",
    "compat, smactions, smdemo,\n"
    "  { 主窗口菜单接线：ElWind(元素窗口) / TLearnForm(复习界面) / 集合默认根目录 /\n"
    "    TSMSelection(取选区文本) / Clipboard(Edit 菜单剪贴板) }\n"
    "  Clipbrd, smsettings, smextract, uElWind, uLearnForm;",
    'uses')

# ---------------------------------------------------------------- 2. fields
sub_once(
    "    AlarmFlicker: TTimer;\n    procedure ActAddTaskExecute(Sender: TObject);",
    "    AlarmFlicker: TTimer;\n"
    "    { --- 主窗口菜单接线（uSMMain 私有状态；新字段加在原字段块末尾）--- }\n"
    "    FMenuRoot: string;          { 当前集合根目录；'' = 没打开集合 }\n"
    "    FLearnForm: TLearnForm;     { Learn 菜单开出来的复习窗口（复用同一实例）}\n"
    "    FMICloseCollection: TMenuItem;\n"
    "    FMICutText: TMenuItem;\n"
    "    FMICopyText: TMenuItem;\n"
    "    FMIPasteText: TMenuItem;\n"
    "    FMIElementWindow: TMenuItem;\n"
    "    procedure ActAddTaskExecute(Sender: TObject);",
    'fields')

# ---------------------------------------------------------------- 3. declarations
sub_once(
    "    procedure WorkloadBtnClick(Sender: TObject);\n  end;",
    "    procedure WorkloadBtnClick(Sender: TObject);\n"
    "    { --- 主窗口菜单接线 --- }\n"
    "    procedure BuildMenuExtras;\n"
    "    procedure MarkWired;\n"
    "    procedure SyncMenuState;\n"
    "    procedure CollectionOpened(const ARoot: string);\n"
    "    procedure CloseCollectionRoot;\n"
    "    procedure LoadCollectionRoot(const ARoot: string);\n"
    "    function AskCollectionRoot(const ACaption: string): string;\n"
    "    procedure OpenMenuForm(const AKey, ATitle: string; ANeedsCollection: Boolean);\n"
    "    procedure DoLearn;\n"
    "    function NewRuntimeItem(const AName, ACaption: string;\n"
    "      AHandler: TNotifyEvent): TMenuItem;\n"
    "    procedure MICloseCollectionClick(Sender: TObject);\n"
    "    procedure MICutTextClick(Sender: TObject);\n"
    "    procedure MICopyTextClick(Sender: TObject);\n"
    "    procedure MIPasteTextClick(Sender: TObject);\n"
    "    procedure MIElementWindowClick(Sender: TObject);\n"
    "    procedure DumpMenuTable(const AFileName: string);\n"
    "    function RunMenuSelfTest(const ARoot, AFileName: string): Boolean;\n"
    "    property OpenCollectionRoot: string read FMenuRoot;\n"
    "  end;",
    'declarations')

# ---------------------------------------------------------------- 4. handlers
PLACEHOLDER = "  DispatchAction(Sender, '%s');"

WIRED = {
    # file
    'MIOpenClick': """  root := AskCollectionRoot('Open collection');
  if root <> '' then
    LoadCollectionRoot(root);""",
    'MIExitClick': """  LogLine('menu: File > Exit');
  Application.Terminate;""",
    # search
    'MIFindElementsClick': "  OpenMenuForm('find', 'Find elements', True);",
    'MIFindSubstringClick': "  OpenMenuForm('find', 'Find texts', True);",
    'MIFindInTextClick': "  OpenMenuForm('find', 'Find in article', True);",
    'MIFindSelectionClick': "  OpenMenuForm('find', 'Find selection', True);",
    'MIFindAndReplaceClick': "  OpenMenuForm('replace', 'Search and replace', True);",
    # learn
    'MILearnOutstandingClick': "  DoLearn;",
    'MILearnNewClick': "  DoLearn;",
    'MILearnDrillClick': "  DoLearn;",
    # view / window
    'MIBrowseAllClick': "  OpenMenuForm('browser', 'Browser - all', True);",
    'MIBrowseMemorizedClick': "  OpenMenuForm('browser', 'Browser - memorized', True);",
    'MIBrowseTopicsClick': "  OpenMenuForm('browser', 'Browser - topics', True);",
    'MIBrowseItemsClick': "  OpenMenuForm('browser', 'Browser - items', True);",
    'MIBrowseDismissedClick': "  OpenMenuForm('browser', 'Browser - dismissed', True);",
    'MIOpenContentsClick': "  OpenMenuForm('contents', 'Contents', True);",
    'MIAncestorsClick': "  OpenMenuForm('ancestor', 'Ancestors', True);",
    'MIElementStatisticsClick': "  OpenMenuForm('element', 'Element data', True);",
    # toolkit
    'MIOptionsClick': "  OpenMenuForm('options', 'Options', False);",
    'MIPlanClick': "  OpenMenuForm('plan', 'Plan', True);",
    'MIWorkloadClick': "  OpenMenuForm('workload', 'Workload', True);",
    'MIStatisticsClick': "  OpenMenuForm('statistic', 'Statistics', True);",
    'MISleepChartClick': "  OpenMenuForm('sleep', 'Sleep Chart', True);",
    'MICommanderClick': "  OpenMenuForm('commander', 'Commander', True);",
    'MITasklistClick': "  OpenMenuForm('task', 'Tasklist', True);",
    'MIMercyClick': "  OpenMenuForm('mercy', 'Mercy', True);",
    # help
    'MIAboutClick': "  OpenMenuForm('about', 'About', False);",
}

# handlers that need an extra local variable
EXTRA_VARS = {
    'MIOpenClick': 'var\n  root: string;\n',
}

for name, body in WIRED.items():
    old = ("procedure TSMMain.%s(Sender: TObject);\nbegin\n%s\nend;"
           % (name, PLACEHOLDER % name))
    head = 'procedure TSMMain.%s(Sender: TObject);\n' % name
    new = head + EXTRA_VARS.get(name, '') + 'begin\n' + body + '\nend;'
    sub_once(old, new, 'handler ' + name)

# FormCreate / FormDestroy become the wiring hooks
sub_once(
    "procedure TSMMain.FormCreate(Sender: TObject);\nbegin\nend;",
    "procedure TSMMain.FormCreate(Sender: TObject);\nbegin\n"
    "  { 主窗口一建立就把运行时补的菜单项插好，并把「没打开集合」的状态画上 }\n"
    "  BuildMenuExtras;\n"
    "  MarkWired;\n"
    "  SyncMenuState;\n"
    "  LogLine('menu: main window created');\nend;",
    'FormCreate')

sub_once(
    "procedure TSMMain.FormDestroy(Sender: TObject);\nbegin\nend;",
    "procedure TSMMain.FormDestroy(Sender: TObject);\nbegin\n"
    "  if FLearnForm <> nil then\n  begin\n    FLearnForm.Free;\n    FLearnForm := nil;\n  end;\nend;",
    'FormDestroy')

# ---------------------------------------------------------------- 5. new code
NEW_CODE = r'''
{ ================================================================ 主窗口菜单接线 }

{ 主窗口的五个菜单里真正能跑的核心入口接到实现上，其余菜单项继续走
  DispatchAction 占位。状态只有一个来源：FMenuRoot —— 当前集合的根目录，
  '' 表示没有打开集合。

  打开集合做两件事：
    1. ElWind.LoadCollection(ARoot)：元素窗口显示根元素；
    2. SetDefaultCollection(ARoot)：smactions.OpenRebuiltForm 放出来的 89 个
       重建对话框都按 CollectionRootFor() 取数据，这样菜单开出来的 Contents /
       Browser / Statistics 看到的就是当前集合，而不是写死的默认目录。
  关闭集合时两者一起复位，依赖集合的菜单项按 TMenuItem.Enabled 灰掉。

  .lfm 里没有 Close collection、文本 Cut/Copy/Paste、Element window 这几个
  入口（原始 SM19 的主菜单同样没有 Close collection），所以运行时补出来：
  只加 TMenuItem，不动 .lfm。Tag=1 是 .lfm 里接好的项，Tag=2 是运行时补的
  项，Tag=0 仍然走 DispatchAction —— DumpMenuTable 把这三档写进文件，
  报告里的接线表就是它生成的。 }

const
  MENU_TAG_DISPATCH = 0;
  MENU_TAG_WIRED    = 1;
  MENU_TAG_ADDED    = 2;

{ 焦点所在的可编辑控件（SMMain 上的 TEdit / TMaskEdit / TMemo）。
  Edit 菜单的 Cut/Copy/Paste 优先照顾它，没有它才去取元素窗口的选区。 }
function ActiveTextControl: TCustomEdit;
var
  c: TWinControl;
begin
  Result := nil;
  c := Screen.ActiveControl;
  if c is TCustomEdit then
    Result := TCustomEdit(c);
end;

function TSMMain.NewRuntimeItem(const AName, ACaption: string;
  AHandler: TNotifyEvent): TMenuItem;
begin
  Result := TMenuItem.Create(Self);
  Result.Name := AName;
  Result.Caption := ACaption;
  Result.OnClick := AHandler;
  Result.Tag := MENU_TAG_ADDED;
end;

procedure TSMMain.BuildMenuExtras;
var
  sep: TMenuItem;
  i: Integer;
begin
  if FMICloseCollection <> nil then
    Exit;
  { File > Close collection：紧跟在 Open collection 后面 }
  FMICloseCollection := NewRuntimeItem('FMICloseCollection', 'C&lose collection',
    @MICloseCollectionClick);
  i := MIFile.IndexOf(MIOpen);
  if i < 0 then
    MIFile.Add(FMICloseCollection)
  else
    MIFile.Insert(i + 1, FMICloseCollection);
  { Edit > Cut / Copy / Paste：放在 Edit 菜单最前面，和普通编辑器一致 }
  FMICutText := NewRuntimeItem('FMICutText', 'Cu&t', @MICutTextClick);
  FMICopyText := NewRuntimeItem('FMICopyText', '&Copy', @MICopyTextClick);
  FMIPasteText := NewRuntimeItem('FMIPasteText', '&Paste', @MIPasteTextClick);
  sep := NewRuntimeItem('FMIClipboardSep', '-', nil);
  MIEdit.Insert(0, FMICutText);
  MIEdit.Insert(1, FMICopyText);
  MIEdit.Insert(2, FMIPasteText);
  MIEdit.Insert(3, sep);
  { Window > Element window：把元素窗口叫回来 }
  FMIElementWindow := NewRuntimeItem('FMIElementWindow', '&Element window',
    @MIElementWindowClick);
  i := MIWindow.IndexOf(MIOpenContents);
  if i < 0 then
    MIWindow.Add(FMIElementWindow)
  else
    MIWindow.Insert(i + 1, FMIElementWindow);
  LogLine('menu: runtime items added (Close collection / Cut / Copy / Paste / Element window)');
end;

procedure TSMMain.MarkWired;

  procedure W(const AName: string);
  var
    c: TComponent;
  begin
    c := FindComponent(AName);
    if c is TMenuItem then
      TMenuItem(c).Tag := MENU_TAG_WIRED
    else
      LogLine('menu: WARN missing menu item ' + AName);
  end;

begin
  W('MIOpen'); W('MIExit');
  W('MIFindElements'); W('MIFindSubstring'); W('MIFindInText');
  W('MIFindSelection'); W('MIFindAndReplace');
  W('MILearnAll'); W('MILearnOutstanding'); W('MILearnNew'); W('MILearnDrill');
  W('MIBrowseAll'); W('MIBrowseMemorized'); W('MIBrowseTopics');
  W('MIBrowseItems'); W('MIBrowseDismissed');
  W('MIOpenContents'); W('MIAncestors');
  W('MIOptions'); W('MIPlan'); W('MIWorkload');
  W('MIStatistics'); W('MIStatistics1'); W('MIElementStatistics'); W('MIElementData1');
  W('MISleepChart'); W('MICommander'); W('MITasklist'); W('MIMercy');
  W('MIAbout');
end;

procedure TSMMain.SyncMenuState;
var
  open: Boolean;

  procedure SetItem(AMenu: TMenuItem; AValue: Boolean);
  begin
    if AMenu <> nil then
      AMenu.Enabled := AValue;
  end;

begin
  open := FMenuRoot <> '';
  { 需要集合数据才能工作的入口：没开集合时灰掉 }
  SetItem(FMICloseCollection, open);
  SetItem(MILearnAll, open);
  SetItem(MILearnOutstanding, open);
  SetItem(MILearnNew, open);
  SetItem(MILearnDrill, open);
  SetItem(MIOpenContents, open);
  SetItem(MIBrowseAll, open);
  SetItem(MIBrowseMemorized, open);
  SetItem(MIBrowseTopics, open);
  SetItem(MIBrowseItems, open);
  SetItem(MIBrowseDismissed, open);
  SetItem(MIFindElements, open);
  SetItem(MIFindSubstring, open);
  SetItem(MIFindInText, open);
  SetItem(MIFindSelection, open);
  SetItem(MIFindAndReplace, open);
  SetItem(MIStatistics, open);
  SetItem(MIStatistics1, open);
  SetItem(MIElementStatistics, open);
  SetItem(MIElementData1, open);
  SetItem(MIAncestors, open);
  SetItem(MIPlan, open);
  SetItem(MIWorkload, open);
  SetItem(MISleepChart, open);
  SetItem(MITasklist, open);
  SetItem(MIMercy, open);
  SetItem(MICommander, open);
  { 元素窗口只有在 ElWind 已经建好之后才叫得回来 }
  SetItem(FMIElementWindow, ElWind <> nil);
  { 不需要集合的入口始终可用 }
  SetItem(MIOpen, True);
  SetItem(MIOptions, True);
  SetItem(MIAbout, True);
  SetItem(MIExit, True);
  SetItem(FMICutText, True);
  SetItem(FMICopyText, True);
  SetItem(FMIPasteText, True);
end;

function TSMMain.AskCollectionRoot(const ACaption: string): string;
var
  s, startDir: string;
begin
  Result := '';
  startDir := FMenuRoot;
  if startDir = '' then
    startDir := CollectionRootFor(Self);
  { 一个集合就是一个目录（info\ + elements\ + registry\），所以这个 TOpenDialog
    只要路径存在：文件名框里敲目录名、或浏览到目录，FileName 拿到的就是目录。 }
  OpenDialog1.Title := ACaption;
  OpenDialog1.Options := [ofPathMustExist, ofEnableSizing];
  OpenDialog1.FileName := '';
  if DirectoryExists(startDir) then
    OpenDialog1.InitialDir := startDir
  else
    OpenDialog1.InitialDir := ExtractFileDir(ParamStr(0));
  if not OpenDialog1.Execute then
    Exit;
  s := ExcludeTrailingPathDelimiter(Trim(OpenDialog1.FileName));
  if s = '' then
    Exit;
  if not DirectoryExists(s) then
    s := ExcludeTrailingPathDelimiter(ExtractFileDir(s));
  if DirectoryExists(s) then
    Result := s
  else
    MessageDlg('Open collection',
      'Collection folder not found:' + LineEnding + s, mtError, [mbOK], 0);
end;

procedure TSMMain.LoadCollectionRoot(const ARoot: string);
begin
  if not DirectoryExists(ARoot) then
  begin
    MessageDlg('Open collection', 'Not a collection folder:' + LineEnding + ARoot,
      mtError, [mbOK], 0);
    Exit;
  end;
  if ElWind = nil then
    Exit;
  ElWind.LoadCollection(ARoot);
  ElWind.Show;
  ElWind.BringToFront;
  CollectionOpened(ARoot);
  LogLine(Format('menu: File > Open collection -> %s (slot=%d)',
    [FMenuRoot, ElWind.CurrentSlot]));
end;

procedure TSMMain.CollectionOpened(const ARoot: string);
begin
  FMenuRoot := ExcludeTrailingPathDelimiter(Trim(ARoot));
  if FMenuRoot = '' then
    Exit;
  SetDefaultCollection(FMenuRoot);
  SyncMenuState;
  LogLine('menu: collection is now ' + FMenuRoot);
end;

procedure TSMMain.CloseCollectionRoot;
begin
  if FMenuRoot = '' then
    Exit;
  { ElWind 里的 TSMCollection 是私有字段，外部没有 CloseCollection；
    窗口这一层能做的是把元素窗口收起来、标明「没有集合」，同时清掉默认集合，
    免得 89 个重建对话框还拿着旧目录去取数。 }
  if ElWind <> nil then
  begin
    ElWind.Hide;
    ElWind.Caption := 'Element Window - no collection';
  end;
  FMenuRoot := '';
  SetDefaultCollection('');
  SyncMenuState;
  LogLine('menu: File > Close collection');
end;

procedure TSMMain.OpenMenuForm(const AKey, ATitle: string; ANeedsCollection: Boolean);
begin
  if ANeedsCollection and (FMenuRoot = '') then
  begin
    MessageDlg(ATitle, 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if FMenuRoot <> '' then
    SetDefaultCollection(FMenuRoot);
  LogLine('menu: open ' + AKey + ' (' + ATitle + ')');
  OpenRebuiltForm(AKey);
end;

procedure TSMMain.DoLearn;
begin
  if FMenuRoot = '' then
  begin
    MessageDlg('Learn', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  try
    if FLearnForm = nil then
      FLearnForm := TLearnForm.Create(Application);
    FLearnForm.OpenCollection(FMenuRoot);
    FLearnForm.Show;
    FLearnForm.BringToFront;
    LogLine(Format('menu: Learn form on %s candidates=%d index=%d',
      [FMenuRoot, FLearnForm.CandidateCount, FLearnForm.CurrentIndex]));
  except
    on E: Exception do
      MessageDlg('Learn', E.ClassName + ': ' + E.Message, mtError, [mbOK], 0);
  end;
end;

procedure TSMMain.MICloseCollectionClick(Sender: TObject);
begin
  CloseCollectionRoot;
end;

procedure TSMMain.MIElementWindowClick(Sender: TObject);
begin
  if ElWind = nil then
    Exit;
  ElWind.Show;
  ElWind.BringToFront;
end;

procedure TSMMain.MICopyTextClick(Sender: TObject);
var
  e: TCustomEdit;
  sel: TSMSelection;
begin
  e := ActiveTextControl;
  if e <> nil then
  begin
    e.CopyToClipboard;
    LogLine('menu: Edit > Copy from ' + e.Name);
    Exit;
  end;
  if (ElWind <> nil) and (FMenuRoot <> '') and ElWind.CurrentSelection(sel)
    and (sel.Text <> '') then
  begin
    Clipboard.AsText := sel.Text;
    LogLine(Format('menu: Edit > Copy %d chars from the element body',
      [Length(sel.Text)]));
  end
  else
    MessageDlg('Copy', 'No text is selected in the element window.',
      mtInformation, [mbOK], 0);
end;

procedure TSMMain.MICutTextClick(Sender: TObject);
var
  e: TCustomEdit;
  sel: TSMSelection;
begin
  e := ActiveTextControl;
  if e <> nil then
  begin
    e.CutToClipboard;
    LogLine('menu: Edit > Cut from ' + e.Name);
    Exit;
  end;
  if (ElWind <> nil) and (FMenuRoot <> '') and ElWind.CurrentSelection(sel)
    and (sel.Text <> '') then
  begin
    Clipboard.AsText := sel.Text;
    MessageDlg('Cut', 'The selection was copied to the clipboard. Deleting text '
      + 'inside the element body is not reconstructed yet.',
      mtInformation, [mbOK], 0);
  end
  else
    MessageDlg('Cut', 'Nothing to cut: no text is selected.',
      mtInformation, [mbOK], 0);
end;

procedure TSMMain.MIPasteTextClick(Sender: TObject);
var
  e: TCustomEdit;
begin
  e := ActiveTextControl;
  if e <> nil then
  begin
    e.PasteFromClipboard;
    LogLine('menu: Edit > Paste into ' + e.Name);
    Exit;
  end;
  MessageDlg('Paste', 'Inserting into the element body is not reconstructed yet.'
    + LineEnding + 'Paste works in edit boxes (for example the Find dialog).',
    mtInformation, [mbOK], 0);
end;

procedure TSMMain.DumpMenuTable(const AFileName: string);
var
  sl: TStringList;

  procedure Walk(AMenu: TMenuItem; const APath: string);
  var
    i: Integer;
    cap, p: string;
  begin
    for i := 0 to AMenu.Count - 1 do
    begin
      cap := Trim(StringReplace(AMenu.Items[i].Caption, '&', '', [rfReplaceAll]));
      if cap = '-' then
        p := APath + ' > --'
      else
        p := APath + ' > ' + cap;
      sl.Add(Format('%s|%s|%d|%s', [p, AMenu.Items[i].Name, AMenu.Items[i].Tag,
        BoolToStr(AMenu.Items[i].Enabled, 'on', 'off')]));
      Walk(AMenu.Items[i], p);
    end;
  end;

begin
  if TheMainMenu = nil then
    Exit;
  sl := TStringList.Create;
  try
    sl.Add('# path|name|tag(1=wired 2=runtime-added 0=DispatchAction)|enabled');
    Walk(TheMainMenu.Items, 'TheMainMenu');
    sl.SaveToFile(AFileName);
  finally
    sl.Free;
  end;
  LogLine('menu: table -> ' + AFileName);
end;

function TSMMain.RunMenuSelfTest(const ARoot, AFileName: string): Boolean;
var
  sl: TStringList;
  fails: Integer;

  procedure Check(const AName: string; AOk: Boolean; const ADetail: string);
  begin
    if AOk then
      sl.Add('PASS  ' + AName + '  ' + ADetail)
    else
    begin
      sl.Add('FAIL  ' + AName + '  ' + ADetail);
      Inc(fails);
    end;
  end;

  function CountTag(AMenu: TMenuItem; ATag: Integer): Integer;
  var
    i: Integer;
  begin
    Result := 0;
    for i := 0 to AMenu.Count - 1 do
    begin
      if AMenu.Items[i].Tag = ATag then
        Inc(Result);
      Inc(Result, CountTag(AMenu.Items[i], ATag));
    end;
  end;

  { 真的去点一个菜单项。没接线的项会走到 DispatchAction，而 DispatchAction 在
    SuppressActions > 0 时立刻返回 —— 所以这里既能验证 OnClick 链没崩，又不会
    弹出「Not implemented yet」把自检卡死。 }
  procedure ClickQuiet(const AName: string);
  var
    c: TComponent;
  begin
    c := FindComponent(AName);
    if not (c is TMenuItem) then
    begin
      Check('click-' + AName, False, 'menu item not found');
      Exit;
    end;
    Inc(SuppressActions);
    try
      try
        TMenuItem(c).Click;
        Check('click-' + AName, True, 'OnClick ran, no exception');
      except
        on E: Exception do
          Check('click-' + AName, False, E.ClassName + ': ' + E.Message);
      end;
    finally
      Dec(SuppressActions);
    end;
  end;

begin
  Result := False;
  if AFileName = '' then
    Exit;
  fails := 0;
  sl := TStringList.Create;
  try
    sl.Add('# uSMMain 主窗口菜单接线自检  ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    sl.Add('# collection root argument: ' + ARoot);

    { 1. 运行时补的入口存在，而且插在正确的相对位置 }
    Check('extras-built',
      (FMICloseCollection <> nil) and (FMICutText <> nil) and (FMICopyText <> nil)
      and (FMIPasteText <> nil) and (FMIElementWindow <> nil),
      'Close collection / Cut / Copy / Paste / Element window 全部存在');
    Check('close-follows-open',
      MIFile.IndexOf(FMICloseCollection) = MIFile.IndexOf(MIOpen) + 1,
      Format('Open=%d Close=%d', [MIFile.IndexOf(MIOpen), MIFile.IndexOf(FMICloseCollection)]));
    Check('clipboard-on-top-of-edit',
      (MIEdit.IndexOf(FMICutText) = 0) and (MIEdit.IndexOf(FMICopyText) = 1)
      and (MIEdit.IndexOf(FMIPasteText) = 2),
      'Cut/Copy/Paste 在 Edit 菜单最前面');
    Check('wired-tag-count', CountTag(TheMainMenu.Items, MENU_TAG_WIRED) >= 25,
      Format('tag=1 的项 %d 个（.lfm 里接好的）',
        [CountTag(TheMainMenu.Items, MENU_TAG_WIRED)]));
    Check('added-tag-count', CountTag(TheMainMenu.Items, MENU_TAG_ADDED) = 6,
      Format('tag=2 的项 %d 个（运行时补的：5 个入口 + 1 个分隔符）',
        [CountTag(TheMainMenu.Items, MENU_TAG_ADDED)]));

    { 2. 没有集合时：依赖集合的项灰掉，通用项可用 }
    FMenuRoot := '';
    SyncMenuState;
    Check('no-coll-close', not FMICloseCollection.Enabled, 'File > Close collection = off');
    Check('no-coll-learn', not MILearnAll.Enabled, 'Learn > Learn = off');
    Check('no-coll-contents', not MIOpenContents.Enabled, 'Window > Contents = off');
    Check('no-coll-browser', not MIBrowseAll.Enabled, 'View > All = off');
    Check('no-coll-find', not MIFindElements.Enabled, 'Search > Find elements = off');
    Check('no-coll-options', MIOptions.Enabled, 'Toolkit > Options = on');
    Check('no-coll-about', MIAbout.Enabled, 'Help > About = on');
    Check('no-coll-open', MIOpen.Enabled, 'File > Open collection = on');

    { 3. 打开集合：走 File > Open collection 在对话框确定之后的那段代码 }
    if ARoot <> '' then
    begin
      LoadCollectionRoot(ARoot);
      Check('open-root', FMenuRoot = ExcludeTrailingPathDelimiter(ARoot),
        'FMenuRoot=' + FMenuRoot);
      Check('open-elwind', (ElWind <> nil) and (ElWind.CurrentSlot > 0),
        'ElWind.CurrentSlot=' + IntToStr(ElWind.CurrentSlot));
      Check('open-default-collection', CollectionRootFor(Self) = FMenuRoot,
        '重建对话框看到的是 ' + CollectionRootFor(Self));
      Check('open-close-enabled', FMICloseCollection.Enabled, 'Close collection = on');
      Check('open-learn-enabled', MILearnAll.Enabled, 'Learn = on');
      Check('open-contents-enabled', MIOpenContents.Enabled, 'Contents = on');
      Check('open-find-enabled', MIFindElements.Enabled, 'Find elements = on');

      { 4. Learn 菜单真的能开出复习界面 }
      try
        DoLearn;
        Check('learn-form', (FLearnForm <> nil) and FLearnForm.Visible,
          Format('TLearnForm candidates=%d', [FLearnForm.CandidateCount]));
      except
        on E: Exception do
          Check('learn-form', False, E.ClassName + ': ' + E.Message);
      end;

      { 5. 关闭集合：状态复位 }
      CloseCollectionRoot;
      Check('close-reset', (FMenuRoot = '') and not FMICloseCollection.Enabled
        and not MILearnAll.Enabled, '关掉后 Close / Learn 又灰了');
      { 复位后重新打开，好让后面的截图/日志处于有集合的状态 }
      LoadCollectionRoot(ARoot);
    end;

    { 6. 没接线的菜单项点下去不能崩（抽样 12 个，含带子菜单的父项） }
    ClickQuiet('MIFavorites');
    ClickQuiet('MIBackup');
    ClickQuiet('MICopy');
    ClickQuiet('MIRecover');
    ClickQuiet('MIImport');
    ClickQuiet('MIExport');
    ClickQuiet('MIAddItem');
    ClickQuiet('MIEditText');
    ClickQuiet('MIDeleteElement');
    ClickQuiet('MIWebSearch');
    ClickQuiet('MIGoNeural');
    ClickQuiet('MIThemes');
    ClickQuiet('MIHelpGuide');
    ClickQuiet('MIRandomize');
    ClickQuiet('MISimulation');

    sl.Add('');
    if fails = 0 then
      sl.Add('RESULT: ALL PASS')
    else
      sl.Add(Format('RESULT: %d FAILED', [fails]));
    sl.SaveToFile(AFileName);
    Result := fails = 0;
    LogLine(Format('menu: self test -> %s (%d failures)', [AFileName, fails]));
  finally
    sl.Free;
  end;
end;

'''

sub_once("\ninitialization\n  if GetClass('TSMMain') = nil then",
         NEW_CODE + "\ninitialization\n  if GetClass('TSMMain') = nil then",
         'append implementation')

io.open(PAS, 'w', encoding='utf-8', errors='surrogateescape').write(src)
print('patched', PAS, len(src), 'chars')
print('wired handlers:', len(WIRED))
