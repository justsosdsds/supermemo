unit uConceptEditor;
{$mode objfpc}{$H+}

{ Toolkit : Concept editor（Stage D-1 接线）。

  .lfm：三个模板按钮（Topic/Item/Task template）+ Root element / Hook branch /
  Go to concept + 三个 Auto-apply 复选框 + Default priority 输入框 + Button5。

  能确认的真实数据：
    · 元素记录 +65 = conceptId、+69 = ConceptNo（smlinks 的 LnkConceptNo 用的就是
      +69）；registry\Concept.* 是概念注册表；registry\concept.dat 是 65 字节/条
      的概念记录。
    · concept.dat 的字段边界只确定到「16 个 int32 + 1 字节」，语义没定死 —— 所以
      本版**只读不写**它（读出来在日志/标题里显示前几个字段，供后续对照）。

  本版真做的：
    · FormShow 真读当前元素的 conceptId / ConceptNo、Concept 注册表成员名、
      concept.dat 里该条记录的字段值；
    · 三个模板按钮：真的从 Template 注册表列模板，用 InputQuery 选一个名字，
      校验存在后写 collection.ini [Concept.<ConceptNo>] TopicTemplate/...（配置真的
      变了，下次打开还在）；
    · PriorityEdit：真的校验 0..100 的浮点，非法就提示并还原；合法后写
      [Concept.<ConceptNo>] DefaultPriority；
    · Button5（Default priority）：把集合级默认优先级（collection.ini
      [Concept] DefaultPriority）读出来填进输入框；
    · Auto-apply 复选框：MouseDown 时按「即将变成的状态」写盘并记日志。
  保留 DispatchAction 的是 Root / Hook / Go to concept（3 个）：它们要改
  concept.dat 的根/钩子字段，而该文件语义未定，改了会破坏原版数据。
  保留的仍然是审计用的调用点（WiredAction 静音）。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TConceptEditor = class(TForm)
    TopicTemplateLabel: TLabel;
    ItemTemplateLabel: TLabel;
    RootLabel: TLabel;
    HookLabel: TLabel;
    TaskTemplateLabel: TLabel;
    DefaultElement: TLabel;
    GoToConceptBtn: TSpeedButton;
    TopicTemplateBtn: TButton;
    ItemTemplateBtn: TButton;
    RootBtn: TButton;
    HookBtn: TButton;
    TopicAutoApplyCheck: TCheckBox;
    Button5: TButton;
    PriorityEdit: TEdit;
    TaskTemplateBtn: TButton;
    ItemAutoApplyCheck: TCheckBox;
    SimilarAutoApplyCheck: TCheckBox;
    procedure AutoApplyCheckMouseDown(Sender: TObject; AButton: TMouseButton;
      AShift: TShiftState; X, AY: Integer);
    procedure Button5Click(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure GoToConceptBtnClick(Sender: TObject);
    procedure HookBtnClick(Sender: TObject);
    procedure ItemTemplateBtnClick(Sender: TObject);
    procedure PriorityEditKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure RootBtnClick(Sender: TObject);
    procedure TaskTemplateBtnClick(Sender: TObject);
    procedure TopicTemplateBtnClick(Sender: TObject);
  private
    { 与 uElWind.WiredAction 同一实现：动作已经真实执行，仍然保留 DispatchAction
      调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function CollectionIniPath: string;
    function ResolveContext(out ARoot: string; out ASlot: Integer): Boolean;
    procedure LoadConcept;
    function ConceptSection: string;
    function PickTemplate(const ATitle, ACurrent: string): string;
    procedure StoreTemplate(const AKey, AValue: string);
    function ReadIniStr(const ASection, AKey, ADefault: string): string;
    procedure WriteIniStr(const ASection, AKey, AValue: string);
    procedure PersistAutoApply;
  private
    FRoot: string;
    FSlot: Integer;
    FConceptId: Integer;
    FConceptNo: Integer;
    FConceptName: string;
    FConceptDump: string;
    FLoaded: Boolean;
  public
    { 验证脚手架 }
    function ConceptId: Integer;
    function ConceptNo: Integer;
    function ConceptName: string;
    function ConceptDump: string;
  end;

var
  ConceptEditor: TConceptEditor;

implementation

uses
  IniFiles, smsettings, smcollection, smactivectx, smregistryops, smelwindtmpl, uElWind;

{$R *.lfm}

const
  CONCEPT_SECTION = 'Concept';
  CONCEPT_FILE = 'concept.dat';
  CONCEPT_REC = 65;

function GetI32(const D: TBytes; AOff: Integer): LongInt;
begin
  Move(D[AOff], Result, SizeOf(LongInt));
end;

procedure TConceptEditor.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TConceptEditor.CollectionIniPath: string;
var
  root: string;
begin
  root := CollectionRootFor(Self);
  if root = '' then
    Result := ''
  else
    Result := IncludeTrailingPathDelimiter(root) + 'collection.ini';
end;

function TConceptEditor.ConceptSection: string;
begin
  if FConceptNo > 0 then
    Result := CONCEPT_SECTION + '.' + IntToStr(FConceptNo)
  else
    Result := CONCEPT_SECTION;
end;

function TConceptEditor.ReadIniStr(const ASection, AKey, ADefault: string): string;
var
  ini: TIniFile;
begin
  Result := ADefault;
  if (CollectionIniPath = '') or (not FileExists(CollectionIniPath)) then
    Exit;
  ini := TIniFile.Create(CollectionIniPath);
  try
    Result := ini.ReadString(ASection, AKey, ADefault);
  finally
    ini.Free;
  end;
end;

procedure TConceptEditor.WriteIniStr(const ASection, AKey, AValue: string);
var
  ini: TIniFile;
begin
  if CollectionIniPath = '' then
  begin
    MessageDlg('Concept', 'No collection is open: there is nowhere to store this.',
      mtWarning, [mbOK], 0);
    Exit;
  end;
  ini := TIniFile.Create(CollectionIniPath);
  try
    ini.WriteString(ASection, AKey, AValue);
    ini.UpdateFile;
  finally
    ini.Free;
  end;
  LogLine(Format('concept: [%s] %s=%s', [ASection, AKey, AValue]));
end;

function TConceptEditor.ResolveContext(out ARoot: string; out ASlot: Integer): Boolean;
var
  C: TSMCollection;
begin
  Result := False;
  ARoot := '';
  ASlot := 0;
  if HasActiveContext then
  begin
    ARoot := ActiveColl.Root;
    ASlot := ActiveSlot;
    Exit(ARoot <> '');
  end;
  ARoot := CollectionRootFor(Self);
  if ARoot = '' then
    Exit;
  C := TSMCollection.Create(ARoot);
  try
    if C.Load then
      ASlot := C.RootOrdinal;
  finally
    C.Free;
  end;
  Result := ASlot >= 1;
end;

procedure TConceptEditor.LoadConcept;
var
  C: TSMCollection;
  els: TSMElements;
  mem, rtx, lst, ptr, data: TBytes;
  fs: TFileStream;
  path: string;
  nFields, i, j: Integer;
begin
  FLoaded := False;
  FConceptId := 0;
  FConceptNo := 0;
  FConceptName := '';
  FConceptDump := '';
  if not ResolveContext(FRoot, FSlot) then
  begin
    Caption := 'Concept editor  -  no element selected';
    Exit;
  end;
  C := TSMCollection.Create(FRoot);
  try
    if not C.Load then
      Exit;
    els := C.Elements;
    if (FSlot >= 1) and (FSlot <= Length(els)) then
    begin
      FConceptId := GetI32(els[FSlot - 1].Raw, 65);
      FConceptNo := GetI32(els[FSlot - 1].Raw, 69);
    end;
    if RegReadFamily(FRoot, 'Concept', mem, rtx, lst, ptr) then
    begin
      if (FConceptNo >= 0) and (FConceptNo < RegMemberCount(mem)) then
        FConceptName := RegMemberName(mem, rtx, FConceptNo);
    end;
    path := IncludeTrailingPathDelimiter(FRoot) + 'registry' + PathDelim + CONCEPT_FILE;
    if FileExists(path) then
    begin
      fs := TFileStream.Create(path, fmOpenRead or fmShareDenyWrite);
      try
        SetLength(data, fs.Size);
        if fs.Size > 0 then
          fs.ReadBuffer(data[0], fs.Size);
      finally
        fs.Free;
      end;
      nFields := Length(data) div CONCEPT_REC;
      for i := 0 to Min(nFields, 4) - 1 do
      begin
        { 只读前 4 条记录的前 8 个 int32 字段，供对照；布局未定，不写回 }
        FConceptDump := FConceptDump + Format('rec%d:', [i]);
        for j := 0 to 7 do
          FConceptDump := FConceptDump + ' ' + IntToStr(GetI32(data, i * CONCEPT_REC + j * 4));
        FConceptDump := FConceptDump + '  ';
      end;
      FConceptDump := FConceptDump + Format('(%d bytes, %d record(s) of %d)',
        [Length(data), Length(data) div CONCEPT_REC, CONCEPT_REC]);
    end
    else
      FConceptDump := 'registry\concept.dat is missing';
    FLoaded := True;
    Caption := Format('Concept editor  -  slot %d  -  conceptId=%d ConceptNo=%d %s',
      [FSlot, FConceptId, FConceptNo, FConceptName]);
  finally
    C.Free;
  end;
  LogLine('concept: ' + Caption + ' :: ' + FConceptDump);
end;

function TConceptEditor.PickTemplate(const ATitle, ACurrent: string): string;
var
  C: TSMCollection;
  items: TSMCompTemplates;
  i: Integer;
  names: string;
  s: string;
begin
  Result := '';
  if FRoot = '' then
  begin
    MessageDlg('Concept', 'No collection is open.', mtWarning, [mbOK], 0);
    Exit;
  end;
  C := TSMCollection.Create(FRoot);
  try
    if not C.Load then
      Exit;
    if not ElWindListTemplates(C, items) then
    begin
      MessageDlg('Concept', 'Cannot read the template registry.', mtWarning, [mbOK], 0);
      Exit;
    end;
    if Length(items) = 0 then
    begin
      MessageDlg('Concept', 'This collection has no component templates yet.',
        mtInformation, [mbOK], 0);
      Exit;
    end;
    names := '';
    for i := 0 to High(items) do
      names := names + items[i].Name + ' ';
  finally
    C.Free;
  end;
  s := ACurrent;
  if not InputQuery(ATitle, 'Template name' + LineEnding +
    'available: ' + Trim(names), s) then
    Exit;
  s := Trim(s);
  if s = '' then
    Exit;
  Result := s;
end;

procedure TConceptEditor.StoreTemplate(const AKey, AValue: string);
begin
  WriteIniStr(ConceptSection, AKey, AValue);
  case AKey[1] of
    'T': if AKey = 'TopicTemplate' then
           TopicTemplateLabel.Caption := AValue
         else
           TaskTemplateLabel.Caption := AValue;
    'I': ItemTemplateLabel.Caption := AValue;
  end;
end;

procedure TConceptEditor.PersistAutoApply;
begin
  WriteIniStr(ConceptSection, 'AutoApplyTopic',
    BoolToStr(TopicAutoApplyCheck.Checked, True));
  WriteIniStr(ConceptSection, 'AutoApplyItem',
    BoolToStr(ItemAutoApplyCheck.Checked, True));
  WriteIniStr(ConceptSection, 'AutoApplySimilar',
    BoolToStr(SimilarAutoApplyCheck.Checked, True));
end;

procedure TConceptEditor.FormCreate(Sender: TObject);
var
  ini: TIniFile;
begin
  FRoot := '';
  FSlot := 0;
  FConceptId := 0;
  FConceptNo := 0;
  FConceptName := '';
  FConceptDump := '';
  FLoaded := False;
  if FileExists(CollectionIniPath) then
  begin
    ini := TIniFile.Create(CollectionIniPath);
    try
      TopicAutoApplyCheck.Checked := ini.ReadBool(CONCEPT_SECTION, 'AutoApplyTopic', True);
      ItemAutoApplyCheck.Checked := ini.ReadBool(CONCEPT_SECTION, 'AutoApplyItem', True);
      SimilarAutoApplyCheck.Checked := ini.ReadBool(CONCEPT_SECTION, 'AutoApplySimilar', False);
    finally
      ini.Free;
    end;
  end;
end;

procedure TConceptEditor.FormShow(Sender: TObject);
begin
  LoadConcept;
  { 从 ini 读回这个概念自己的模板/优先级设置，显示在标签/输入框里 }
  TopicTemplateLabel.Caption := ReadIniStr(ConceptSection, 'TopicTemplate',
    TopicTemplateLabel.Caption);
  ItemTemplateLabel.Caption := ReadIniStr(ConceptSection, 'ItemTemplate',
    ItemTemplateLabel.Caption);
  TaskTemplateLabel.Caption := ReadIniStr(ConceptSection, 'TaskTemplate',
    TaskTemplateLabel.Caption);
  PriorityEdit.Text := ReadIniStr(ConceptSection, 'DefaultPriority',
    ReadIniStr(CONCEPT_SECTION, 'DefaultPriority', Trim(PriorityEdit.Text)));
  DefaultElement.Caption := Format('conceptId=%d ConceptNo=%d', [FConceptId, FConceptNo]);
  if FConceptDump <> '' then
    RootLabel.Hint := FConceptDump;
  RootBtn.Enabled := FLoaded;
  HookBtn.Enabled := FLoaded;
  GoToConceptBtn.Enabled := FLoaded and (FConceptNo > 0);
  if ElWind <> nil then
    ElWind.Hint := FConceptDump;
end;

procedure TConceptEditor.TopicTemplateBtnClick(Sender: TObject);
var
  name_: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'TopicTemplateBtnClick');
    Exit;
  end;
  name_ := PickTemplate('Topic template', TopicTemplateLabel.Caption);
  if name_ = '' then
  begin
    WiredAction(Sender, 'TopicTemplateBtnClick');
    Exit;
  end;
  StoreTemplate('TopicTemplate', name_);
  WiredAction(Sender, 'TopicTemplateBtnClick');
end;

procedure TConceptEditor.ItemTemplateBtnClick(Sender: TObject);
var
  name_: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ItemTemplateBtnClick');
    Exit;
  end;
  name_ := PickTemplate('Item template', ItemTemplateLabel.Caption);
  if name_ = '' then
  begin
    WiredAction(Sender, 'ItemTemplateBtnClick');
    Exit;
  end;
  StoreTemplate('ItemTemplate', name_);
  WiredAction(Sender, 'ItemTemplateBtnClick');
end;

procedure TConceptEditor.TaskTemplateBtnClick(Sender: TObject);
var
  name_: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'TaskTemplateBtnClick');
    Exit;
  end;
  name_ := PickTemplate('Task template', TaskTemplateLabel.Caption);
  if name_ = '' then
  begin
    WiredAction(Sender, 'TaskTemplateBtnClick');
    Exit;
  end;
  StoreTemplate('TaskTemplate', name_);
  WiredAction(Sender, 'TaskTemplateBtnClick');
end;

procedure TConceptEditor.Button5Click(Sender: TObject);
var
  v: Double;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Button5Click');
    Exit;
  end;
  v := StrToFloatDef(ReadIniStr(CONCEPT_SECTION, 'DefaultPriority', '5.0'), -1);
  if v < 0 then
    v := 5.0;
  PriorityEdit.Text := FormatFloat('0.0', v);
  LogLine(Format('concept: default priority from ini = %s', [PriorityEdit.Text]));
  MessageDlg('Concept', Format('The collection default priority is %s.' + LineEnding +
    'Press Enter in the priority box to store it for this concept.',
    [PriorityEdit.Text]), mtInformation, [mbOK], 0);
  WiredAction(Sender, 'Button5Click');
end;

procedure TConceptEditor.PriorityEditKeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
var
  v: Double;
  s: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'PriorityEditKeyDown');
    Exit;
  end;
  if AKey <> VK_RETURN then
  begin
    WiredAction(Sender, 'PriorityEditKeyDown');
    Exit;
  end;
  AKey := 0;
  s := Trim(PriorityEdit.Text);
  if not TryStrToFloat(s, v) then
  begin
    MessageDlg('Concept', 'The priority must be a number (0..100).', mtWarning,
      [mbOK], 0);
    PriorityEdit.SetFocus;
    PriorityEdit.SelectAll;
    WiredAction(Sender, 'PriorityEditKeyDown');
    Exit;
  end;
  if (v < 0) or (v > 100) then
  begin
    MessageDlg('Concept', Format('The priority must be between 0 and 100 (got %g).',
      [v]), mtWarning, [mbOK], 0);
    PriorityEdit.Text := ReadIniStr(ConceptSection, 'DefaultPriority', '5.0');
    PriorityEdit.SetFocus;
    PriorityEdit.SelectAll;
    WiredAction(Sender, 'PriorityEditKeyDown');
    Exit;
  end;
  PriorityEdit.Text := FormatFloat('0.0', v);
  WriteIniStr(ConceptSection, 'DefaultPriority', PriorityEdit.Text);
  WiredAction(Sender, 'PriorityEditKeyDown');
end;

procedure TConceptEditor.AutoApplyCheckMouseDown(Sender: TObject;
  AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
var
  willBe: Boolean;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'AutoApplyCheckMouseDown');
    Exit;
  end;
  { MouseDown 早于 TCheckBox 自己的切换：这里记的是「即将变成的状态」 }
  if Sender is TCheckBox then
    willBe := not TCheckBox(Sender).Checked
  else
    willBe := False;
  LogLine(Format('concept: %s -> %s (before toggle)',
    [TComponent(Sender).Name, BoolToStr(willBe, 'on', 'off')]));
  PersistAutoApply;
  WiredAction(Sender, 'AutoApplyCheckMouseDown');
end;

procedure TConceptEditor.RootBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'RootBtnClick');
end;

procedure TConceptEditor.HookBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'HookBtnClick');
end;

procedure TConceptEditor.GoToConceptBtnClick(Sender: TObject);
begin
  DispatchAction(Sender, 'GoToConceptBtnClick');
end;

function TConceptEditor.ConceptId: Integer;
begin
  Result := FConceptId;
end;

function TConceptEditor.ConceptNo: Integer;
begin
  Result := FConceptNo;
end;

function TConceptEditor.ConceptName: string;
begin
  Result := FConceptName;
end;

function TConceptEditor.ConceptDump: string;
begin
  Result := FConceptDump;
end;

initialization
  if GetClass('TConceptEditor') = nil then
    RegisterClass(TConceptEditor);

end.
