program sm19;
{$mode objfpc}{$H+}

uses
  Interfaces, Forms, LResources, SysUtils, Classes, Menus, ExtCtrls, compat,
  uAboutBox,
  uAddressDlg,
  uAddTranscription,
  uAlignDlg,
  uAnalysisDlg,
  uAncestors,
  uBack,
  uBrImp,
  uBrowser,
  uChangeCompSize,
  uChecksDlg,
  uChoicesDlg,
  uCommanderDlg,
  uComponentEditor,
  uConceptEditor,
  uConceptMapForm,
  uConceptSelectBox,
  uContents,
  uContributions,
  uElDataWind,
  uElementFilter,
  uElParamDlg,
  uElWind,
  uFAQDlg,
  uFileBrowser,
  uGetIntervalDlg,
  uHitEditor,
  uHTMLForm,
  uImgDown,
  uImgScaler,
  uImportMailDlg,
  uImportTXTDlg,
  uInputDlg,
  uLayoutDlg,
  uLeechManagerDlg,
  uLocalizationDlg,
  uLoginDialog,
  uMemForm,
  uMercyForm,
  uMercyOptions,
  uMsgDialog,
  uMyFindDlg,
  uMyReplaceDlg,
  uOptions,
  uOrderEditor,
  uPasswordDialog,
  uPasswordDlg,
  uPlanDlg,
  uPlanParamDlg,
  uPlayerForm,
  uPleaseDlg,
  uPostponeDlg,
  uPriorityDlg,
  uProgressBox,
  uQODDlg,
  uQuestions,
  uRecoveryDialog,
  uRegistrationForm,
  uRegistryForm,
  uRepGraphDlg,
  uRepHistoryForm,
  uRepSimDlg,
  uRepSortDlg,
  uRotateForm,
  uScriptEditor,
  uSetPendingDlg,
  uShowTimeDialog,
  uSimDlg,
  uSleepForm,
  uSleepGraph,
  uSMMain,
  uSpellDlg,
  uSpreadPrioritiesDlg,
  uStatBar,
  uStats,
  uStylesheetEditor,
  uTargetDlg,
  uTasklistEditor,
  uTaskManager,
  uThemeTestDlg,
  uTileDlg,
  uTitleEdit,
  uTranslationDlg,
  uURLOpenDlg,
  uVBrowser,
  uWebDlg,
  uWorkload,
  uWorkloadForm,
  uXMLExportDialog,
  uLearnForm,
  smsettings,
  smdemo;

{ Press one of the five NavBar buttons through its real OnClick, so the test
  proves the .lfm wiring and not just the navigation unit. }
procedure ClickNavButton(AForm: TElWind; const AKind: string);
begin
  if AKind = 'home' then
    AForm.HomeB.Click
  else if AKind = 'parent' then
    AForm.ParentB.Click
  else if AKind = 'prev' then
    AForm.PElementB.Click
  else if AKind = 'next' then
    AForm.NElementB.Click
  else if AKind = 'last' then
    AForm.EndB.Click
  { Extract / Cloze 也走真正的 OnClick：按钮接线 + 业务调用一起验 }
  else if AKind = 'extract' then
    AForm.ExtractButton.Click
  else if AKind = 'cloze' then
    AForm.ClozeButton.Click;
end;

{ --select=FROM,TO
  选中正文里第 FROM..TO 个非空白词（0-based）。选中动作走 TIpHtmlInternalPanel
  的真实鼠标路径（MouseDown / MouseMove / MouseUp），所以它既是给 Extract/Cloze
  准备选区的测试钩子，也是对「鼠标选区」这条链路的验证。
  IPRO 的 RectList 只在真正绘制时填充，所以先 Update + 抽一次消息让它布局。 }
procedure ApplySelect(AForm: TElWind; const AArg: string);
var
  p, a, b: Integer;
begin
  p := Pos(',', AArg);
  if p = 0 then
  begin
    a := StrToIntDef(Trim(AArg), -1);
    b := a;
  end
  else
  begin
    a := StrToIntDef(Trim(Copy(AArg, 1, p - 1)), -1);
    b := StrToIntDef(Trim(Copy(AArg, p + 1, MaxInt)), -1);
  end;
  if (a < 0) or (b < a) then
    Exit;
  AForm.Update;
  Application.ProcessMessages;
  AForm.SelectWordRange(a, b);
  Application.ProcessMessages;
end;

{ --name=value lookup over the raw command line. }
function CmdOpt(const AName, ADefault: string): string;
var
  i, p: Integer;
  s: string;
begin
  Result := ADefault;
  for i := 1 to ParamCount do
  begin
    s := ParamStr(i);
    p := Pos('--' + AName + '=', s);
    if p = 1 then
      Exit(Copy(s, Length(AName) + 4, MaxInt));
  end;
end;

{ --menuclick=MIOpenContents,MIAbout 的调度：真正的实现放在 uSMMain 里
  （SMMain.StartMenuClicks），因为 TTimer.OnTimer 要一个对象方法。
  定时器每次点一个真实的 TMenuItem：TMenuItem.Click 自己会检查 Enabled，
  所以灰掉的项不会被点出去 —— 和用鼠标点完全同一条路径。模态对话框会在这里
  阻塞，正好让外面的脚本截图。 }
begin
  Application.Initialize;
  Application.Title := 'SuperMemo 19';
  AboutBox := TAboutBox.Create(Application);   // image-list host, never shown
  AboutBox.Hide;
  Application.CreateForm(TSMMain, SMMain);
  Ancestors := TAncestors.Create(Application);
  Back := TBack.Create(Application);
  CommanderDlg := TCommanderDlg.Create(Application);
  Contents := TContents.Create(Application);
  ElDataWind := TElDataWind.Create(Application);
  StatBar := TStatBar.Create(Application);
  Stats := TStats.Create(Application);
  Application.CreateForm(TElWind, ElWind);   // element window: original startup screen
  ElWind.Show;
  { --open=<collection> [--slot=N] [--select=FROM,TO] [--click=...]
    Startup hooks: element body viewer, NavBar buttons, Extract / Cloze. }
  if CmdOpt('open', '') <> '' then
  begin
    ElWind.LoadCollection(CmdOpt('open', ''));
    { 主窗口的菜单状态跟着走：开集合以后 Close / Learn / Contents 由灰变亮 }
    SMMain.CollectionOpened(CmdOpt('open', ''));
    ElWind.ShowElement(StrToIntDef(CmdOpt('slot', '2'), 2));
    if CmdOpt('select', '') <> '' then
      ApplySelect(ElWind, CmdOpt('select', ''));
    if CmdOpt('click', '') <> '' then
      ClickNavButton(ElWind, LowerCase(CmdOpt('click', '')));
    { no WriteLn here: a GUI program owns no console handle and WriteLn would
      raise EInOutError('File not open'). The navigation/selection trace goes to
      sm19nav.log instead. }
  end;
  { --browser=<collection>  [--browser-filter=all|topics|items|memorized|unmemorized]
    [--browser-sort=reps[:desc]] [--browser-log=<file>]
    [--browser-selftest=<file>] [--browser-exit=1]
    Opens the element browser (uBrowser) on a collection and fills its
    TStringGrid. The filter/sort/log switches exist so the UI can be driven
    and verified without touching the mouse. }
  if CmdOpt('browser', '') <> '' then
  begin
    Browser := TBrowser.Create(Application);
    Browser.Position := poDesigned;
    Browser.Left := 40;
    Browser.Top := 40;
    Browser.Width := 1240;
    Browser.Height := 560;
    if CmdOpt('browser-menu', '') = '1' then
    begin
      { 复刻 smactions.OpenRebuiltForm 在 ShowModal 之前的全部动作：
        LoadFormFromIni -> WireOkButtons -> PopulateForm。
        这是「从菜单打开浏览器」那条路径会碰到的东西（PopulateForm 会重设
        网格的 Parent/Align 并用它自己的列填一遍），这里验证它不会把表搞坏。 }
      LoadFormFromIni(Browser, 'TBrowser');
      WireOkButtons(Browser);
      PopulateForm(Browser, CmdOpt('browser', ''));
    end;
    Browser.LoadCollectionRoot(CmdOpt('browser', ''));
    Browser.Show;
    Application.ProcessMessages;
    if CmdOpt('browser-filter', '') <> '' then
      Browser.SetFilter(FilterByName(CmdOpt('browser-filter', '')));
    if CmdOpt('browser-sort', '') <> '' then
      Browser.SortByColumnName(CmdOpt('browser-sort', ''));
    if CmdOpt('browser-log', '') <> '' then
      Browser.SaveGridDump(CmdOpt('browser-log', ''));
    if CmdOpt('browser-selftest', '') <> '' then
      Browser.RunSelfTest(CmdOpt('browser-selftest', ''));
    Browser.Show;
    Browser.BringToFront;
    Application.ProcessMessages;
    if CmdOpt('browser-exit', '') = '1' then
      Halt(0);
  end;
  if (ParamCount >= 1) and (Copy(ParamStr(1), 1, 9) = '--import=') then
  if (ParamCount >= 1) and (Copy(ParamStr(1), 1, 15) = '--test-settings') then
  begin
    SMTestSettings(0);
    Halt(0);
  end;
  if (ParamCount >= 1) and (Copy(ParamStr(1), 1, 7) = '--study') then
  begin
    SMStartupStudy(0);
    Halt(0);
  end;
  { --learn=<collection> [--learn-new=0|1] [--learn-pos=1]
    Opens the Learn window on a collection. --learn-new=1 also queues Items
    that were never reviewed (reps = 0); --learn-pos=N picks the N-th due card. }
  if CmdOpt('learn', '') <> '' then
  begin
    LearnForm := TLearnForm.Create(Application);
    LearnForm.IncludeNewItems := CmdOpt('learn-new', '1') = '1';
    LearnForm.OpenCollection(CmdOpt('learn', ''));
    LearnForm.Show;
    if CmdOpt('learn-log', '') <> '' then
      LearnForm.SaveLog(CmdOpt('learn-log', ''));
  end;
  { --mainmenu=1：把主窗口（五个菜单所在的那张窗体）真正显示出来。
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
    SMMain.StartMenuClicks(CmdOpt('menuclick', ''),
      StrToIntDef(CmdOpt('menuclick-delay', '1200'), 1200));
  Application.Run;
end.
