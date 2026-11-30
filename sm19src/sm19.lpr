program sm19;
{$mode objfpc}{$H+}

uses
  Interfaces, Forms, LResources, SysUtils, compat,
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
    ElWind.ShowElement(StrToIntDef(CmdOpt('slot', '2'), 2));
    if CmdOpt('select', '') <> '' then
      ApplySelect(ElWind, CmdOpt('select', ''));
    if CmdOpt('click', '') <> '' then
      ClickNavButton(ElWind, LowerCase(CmdOpt('click', '')));
    { no WriteLn here: a GUI program owns no console handle and WriteLn would
      raise EInOutError('File not open'). The navigation/selection trace goes to
      sm19nav.log instead. }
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
  Application.Run;
end.
