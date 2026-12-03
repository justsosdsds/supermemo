program sm19;
{$mode objfpc}{$H+}
{ Windows 视觉样式 manifest：外部 sm19.exe.manifest 文件，Windows 自动加载 }

uses
  Interfaces, Forms, Controls, LResources, SysUtils, Classes, Menus, ExtCtrls, Types, compat,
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
  smelwindcomp,
  smelwindtmpl,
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

{ --elclick=MIAddHTMLComponent,MITileComponents...：按名字点元素窗口里真实的
  TMenuItem（TMenuItem.Click 会检查 Enabled，和鼠标点同一条 OnClick 链）。
  --elmenu=component|add|templates|element|read|copy：在窗口左上弹出真实菜单，
  阻塞到菜单关闭，正好让外面的脚本截图。 }
procedure ClickElementMenuItem(AForm: TElWind; const AName: string);
var
  c: TComponent;
begin
  c := AForm.FindComponent(AName);
  if c is TMenuItem then
  begin
    TMenuItem(c).Click;
    Application.ProcessMessages;
  end;
end;

procedure RunElementClicks(AForm: TElWind; const AList: string; ADelay: Integer);
var
  rest, s: string;
  p: Integer;
begin
  rest := AList;
  while rest <> '' do
  begin
    p := Pos(',', rest);
    if p = 0 then
    begin
      s := rest;
      rest := '';
    end
    else
    begin
      s := Copy(rest, 1, p - 1);
      rest := Copy(rest, p + 1, MaxInt);
    end;
    s := Trim(s);
    if s <> '' then
    begin
      ClickElementMenuItem(AForm, s);
      if ADelay > 0 then
        Sleep(ADelay);
    end;
  end;
end;

{ --elpos=X,Y：把元素窗口摆到固定位置（截图用）。 }
procedure ApplyElPos(AForm: TElWind; const S: string);
var
  p: Integer;
begin
  p := Pos(',', S);
  if p = 0 then
    Exit;
  AForm.Left := StrToIntDef(Trim(Copy(S, 1, p - 1)), AForm.Left);
  AForm.Top := StrToIntDef(Trim(Copy(S, p + 1, MaxInt)), AForm.Top);
end;

procedure OpenElementMenu(AForm: TElWind; const AName: string);
var
  menu: TPopupMenu;
  pt: TPoint;
begin
  menu := nil;
  if AName = 'component' then
    menu := AForm.ComponentMenu
  else if AName = 'add' then
    menu := AForm.AddComponents
  else if AName = 'templates' then
    menu := AForm.Templates
  else if AName = 'element' then
    menu := AForm.ElementMenu
  else if AName = 'read' then
    menu := AForm.Read
  else if AName = 'copy' then
    menu := AForm.CopyMenu;
  if menu = nil then
    Exit;
  pt := AForm.ClientToScreen(Point(24, 120));
  menu.Popup(pt.X, pt.Y);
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
  { ★ 2026-12-03 把元素窗口嵌入主窗口，与原版一致：
    原版 TSMMain 和 TElWind 是**同一个窗口** —— 菜单栏在顶部，
    元素内容（工具栏 + 正文 + 状态栏）填满剩余区域。
    以前它们是两个独立窗口（ElWind fsStayOnTop 浮在 SMMain 上面）。 }
  ElWind.Parent := SMMain;
  ElWind.BorderStyle := bsNone;
  ElWind.Align := alClient;
  ElWind.FormStyle := fsNormal;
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
  { 主窗口始终显示（元素窗口已嵌入其中，与原版一致）。
    --mainmenu=1 保留兼容旧脚本。 }
  SMMain.AlphaBlend := False;
  SMMain.Caption := 'SuperMemo';
  SMMain.Position := poDesigned;
  SMMain.Left := 20;
  SMMain.Top := 20;
  SMMain.Width := 1240;
  SMMain.Height := 780;
  SMMain.Show;
  SMMain.BringToFront;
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
  { ---- 元素窗口组件菜单 / 模板菜单的自动化钩子 ----
    --auto-geometry=L,T,W,H   跳过「改组件大小」对话框
    --auto-order=up|down|...  跳过「组件顺序」对话框
    --auto-template=NAME      应用/添加模板时自动选模板
    --auto-save-template=NAME 保存模板时自动用这个名字
    --auto-file=PATH          保存/加载模板文件时自动用这个路径
    --elclick=NAME[,NAME...]  点元素窗口里真实的菜单项（走 OnClick）
    --elclick-delay=MS        每个菜单项之间等多久
    --elmenu=component|add|templates|element|read|copy
                              弹出真实菜单（阻塞到菜单关闭，给截图用） }
  ElWindAutoGeometry := CmdOpt('auto-geometry', '');
  ElWindAutoOrder := CmdOpt('auto-order', '');
  ElWindAutoTemplate := CmdOpt('auto-template', '');
  ElWindAutoSaveTemplate := CmdOpt('auto-save-template', '');
  ElWindAutoFile := CmdOpt('auto-file', '');
  { --eltop=1：窗口置顶。--elpos=X,Y：把窗口摆到固定位置。都只为截图。 }
  { --eltop=1 保留兼容，但嵌入模式下不需要置顶 }
  if CmdOpt('eltop', '0') = '1' then
    ElWind.FormStyle := fsNormal;   { 嵌入 SMMain 后不能 fsStayOnTop }
  if CmdOpt('elpos', '') <> '' then
    ApplyElPos(ElWind, CmdOpt('elpos', ''));
  if CmdOpt('elclick', '') <> '' then
    RunElementClicks(ElWind, CmdOpt('elclick', ''),
      StrToIntDef(CmdOpt('elclick-delay', '400'), 400));
  if CmdOpt('elmenu', '') <> '' then
  begin
    { --elmenu-delay=MS：先让窗口露脸（截图脚本要置顶/摆位置），再弹菜单。
      弹菜单会阻塞在它自己的消息循环里，所以延时必须发生在 Popup 之前。 }
    if StrToIntDef(CmdOpt('elmenu-delay', '0'), 0) > 0 then
    begin
      Application.ProcessMessages;
      Sleep(StrToIntDef(CmdOpt('elmenu-delay', '0'), 0));
      Application.ProcessMessages;
    end;
    OpenElementMenu(ElWind, LowerCase(CmdOpt('elmenu', '')));
  end;
  Application.Run;
end.
