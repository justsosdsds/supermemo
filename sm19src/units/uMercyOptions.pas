unit uMercyOptions;
{$mode objfpc}{$H+}

{ 复习排序权重窗口（原版 TMercyOptions，"Repetition sorting parameters"）。

  五个 TrackBar（Priority / Lateness / Investment / Easiness / Recency，0..10）
  加一个 Sorting options 单选组（4 项）。

  本复刻接上的真实行为：
    * 权重百分比标签（ImportanceP … RecencyP）按  weight / Σweight × 100
      实时计算（ImportanceChange），不是 .lfm 里写死的 20%；
    * Default：五个权重复位成 5 / 5 / 5 / 5 / 5，模式复位成第 0 项，并刷新标签；
    * OK：真的落盘 —— 有集合时写集合根目录 collection.ini 的 [Mercy] 段
      （Priority/Lateness/Investment/Easiness/Recency/Mode），没有集合时写
      sm19settings.ini；写完 mrOk 关闭；
    * FormShow：从同一位置读回上次的权重和模式；
    * FormCreate：保证模式至少选中一项。

  说明：[Mercy] 段名与键名是本复刻自己的落盘约定（原版这一段没有实测到
  键名）；uRepSortDlg 用的三个滑块是另一组参数，两者各自持久化。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TMercyOptions = class(TForm)
    Bevel1: TBevel;
    Label1: TLabel;
    Label2: TLabel;
    Label3: TLabel;
    Label4: TLabel;
    Label5: TLabel;
    ImportanceP: TLabel;
    LatenessP: TLabel;
    InvestmentP: TLabel;
    EasinessP: TLabel;
    RecencyP: TLabel;
    OKBtn: TBitBtn;
    CancelBtn: TBitBtn;
    HelpBtn: TBitBtn;
    Default: TBitBtn;
    Importance: TTrackBar;
    Lateness: TTrackBar;
    Investment: TTrackBar;
    Easiness: TTrackBar;
    Recency: TTrackBar;
    ModeCheckBox: TRadioGroup;
    procedure DefaultClick(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure ImportanceChange(Sender: TObject);
    procedure OKBtnClick(Sender: TObject);
  private
    FLoaded: Boolean;
    FRoot: string;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function IniPath: string;
    procedure UpdatePercents;
    procedure LoadWeights;
    procedure SaveWeights;
    function TotalWeight: Integer;
    procedure MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
  end;

var
  MercyOptions: TMercyOptions;

implementation

uses
  IniFiles, smsettings, smcollection, uElParamDlg;

{$R *.lfm}

const
  MO_SECTION = 'Mercy';

procedure TMercyOptions.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TMercyOptions.MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
begin
  DlgNote(ATitle, AMsg);
  if not SMDlgSilent then
    MessageDlg(ATitle, AMsg, AKind, [mbOK], 0);
end;

function TMercyOptions.TotalWeight: Integer;
begin
  Result := Importance.Position + Lateness.Position + Investment.Position
    + Easiness.Position + Recency.Position;
end;

{ 集合存在 -> <root>\collection.ini；否则 -> sm19settings.ini }
function TMercyOptions.IniPath: string;
begin
  FRoot := DlgRoot;
  if FRoot <> '' then
    Result := IncludeTrailingPathDelimiter(FRoot) + 'collection.ini'
  else
    Result := SettingsFilePath;
end;

procedure TMercyOptions.UpdatePercents;
var
  total: Integer;

  function Pct(AValue: Integer): string;
  begin
    if total <= 0 then
      Result := '0%'
    else
      Result := FormatFloat('0.0', AValue * 100.0 / total) + '%';
  end;

begin
  total := TotalWeight;
  if ImportanceP <> nil then ImportanceP.Caption := Pct(Importance.Position);
  if LatenessP <> nil then LatenessP.Caption := Pct(Lateness.Position);
  if InvestmentP <> nil then InvestmentP.Caption := Pct(Investment.Position);
  if EasinessP <> nil then EasinessP.Caption := Pct(Easiness.Position);
  if RecencyP <> nil then RecencyP.Caption := Pct(Recency.Position);
end;

procedure TMercyOptions.LoadWeights;
var
  ini: TIniFile;
begin
  try
    ini := TIniFile.Create(IniPath);
    try
      Importance.Position := ini.ReadInteger(MO_SECTION, 'Priority', 5);
      Lateness.Position := ini.ReadInteger(MO_SECTION, 'Lateness', 5);
      Investment.Position := ini.ReadInteger(MO_SECTION, 'Investment', 5);
      Easiness.Position := ini.ReadInteger(MO_SECTION, 'Easiness', 5);
      Recency.Position := ini.ReadInteger(MO_SECTION, 'Recency', 5);
      ModeCheckBox.ItemIndex := ini.ReadInteger(MO_SECTION, 'Mode', 0);
      if (ModeCheckBox.ItemIndex < 0) or
         (ModeCheckBox.ItemIndex >= ModeCheckBox.Items.Count) then
        ModeCheckBox.ItemIndex := 0;
    finally
      ini.Free;
    end;
  except
    on E: Exception do
      DlgNote('Mercy options', 'weights not loaded: ' + E.Message);
  end;
  UpdatePercents;
end;

procedure TMercyOptions.SaveWeights;
var
  ini: TIniFile;
  path: string;
begin
  path := IniPath;
  try
    ini := TIniFile.Create(path);
    try
      ini.WriteInteger(MO_SECTION, 'Priority', Importance.Position);
      ini.WriteInteger(MO_SECTION, 'Lateness', Lateness.Position);
      ini.WriteInteger(MO_SECTION, 'Investment', Investment.Position);
      ini.WriteInteger(MO_SECTION, 'Easiness', Easiness.Position);
      ini.WriteInteger(MO_SECTION, 'Recency', Recency.Position);
      ini.WriteInteger(MO_SECTION, 'Mode', ModeCheckBox.ItemIndex);
    finally
      ini.Free;
    end;
    DlgNote('Mercy options', 'weights written to ' + path + ' [' + MO_SECTION + ']');
  except
    on E: Exception do
      MessageNote('Mercy options', 'Cannot write ' + path + ': ' + E.Message, mtError);
  end;
end;

procedure TMercyOptions.FormCreate(Sender: TObject);
begin
  FLoaded := False;
  FRoot := '';
  if (ModeCheckBox <> nil) and (ModeCheckBox.ItemIndex < 0) then
    ModeCheckBox.ItemIndex := 0;
end;

procedure TMercyOptions.FormShow(Sender: TObject);
begin
  StripSyntheticViewer(Self);
  if not FLoaded then
  begin
    FLoaded := True;
    LoadWeights;
  end;
  UpdatePercents;
end;

procedure TMercyOptions.ImportanceChange(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  UpdatePercents;
  WiredAction(Sender, 'ImportanceChange');
end;

procedure TMercyOptions.DefaultClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  Inc(SuppressActions);
  try
    Importance.Position := 5;
    Lateness.Position := 5;
    Investment.Position := 5;
    Easiness.Position := 5;
    Recency.Position := 5;
    ModeCheckBox.ItemIndex := 0;
  finally
    Dec(SuppressActions);
  end;
  UpdatePercents;
  WiredAction(Sender, 'DefaultClick');
end;

procedure TMercyOptions.OKBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  if TotalWeight <= 0 then
  begin
    MessageNote('Mercy options',
      'At least one criterion must have a non-zero weight.', mtWarning);
    Importance.SetFocus;
    Exit;
  end;
  SaveWeights;
  ModalResult := mrOk;
  Close;
  WiredAction(Sender, 'OKBtnClick');
end;

initialization
  if GetClass('TMercyOptions') = nil then
    RegisterClass(TMercyOptions);

end.
