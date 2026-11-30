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
    AForm.EndB.Click;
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
  { --open=<collection> [--slot=N] [--click=home|parent|prev|next|last]
    Startup hook used to verify the element body viewer and the NavBar. }
  if CmdOpt('open', '') <> '' then
  begin
    ElWind.LoadCollection(CmdOpt('open', ''));
    ElWind.ShowElement(StrToIntDef(CmdOpt('slot', '2'), 2));
    if CmdOpt('click', '') <> '' then
      ClickNavButton(ElWind, LowerCase(CmdOpt('click', '')));
    { no WriteLn here: a GUI program owns no console handle and WriteLn would
      raise EInOutError('File not open'). The navigation trace goes to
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
  Application.Run;
end.
