unit uPlanParamDlg;

{ SuperMemo 19 Activity Options (uPlanParamDlg)。

  原版的 Plan 参数存在 <SuperMemo>\bin\supermemo.ini 的 [Plan] 段（实测：
  Start/Length/ActLen/ActShift/Total/OptLen/OptStart/OptShift/Marg/Delay/%）。
  本复刻不做全局 ini 的静默改写：参数落自己的 sm19settings.ini [PlanParams]，
  「Length (min)」「Margin (%)」「Choice method」三项可编辑并保存。

  上面的网格列出当前日程里的活动（读 plans\<schedule>.txt 的 [Schedule] 段），
  作为活动清单展示；网格本身不写回（原版这里是“活动长度上限”表，未解出
  对应文件字段，所以不臆造写盘）。

  OK / Cancel / Save 三个按钮都是真实行为：Save 落盘，OK 落盘后关闭，
  Cancel 直接关闭。
}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, IniFiles, compat, smactions, smsettings;

type
  TPlanParamDlg = class(TForm)
    StringGrid1: TStringGrid;
    Panel1: TPanel;
    Label2: TLabel;
    Label3: TLabel;
    Save: TSpeedButton;
    LengthEdit: TEdit;
    MarginEdit: TEdit;
    RadioGroup1: TRadioGroup;
    OK: TBitBtn;
    Cancel: TBitBtn;
    procedure CancelClick(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
    procedure FormCreate(Sender: TObject);
    procedure FormDeactivate(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure OKClick(Sender: TObject);
    procedure SaveClick(Sender: TObject);
    procedure StringGrid1KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
  private
    FLoading: Boolean;
    FSchedulePath: string;
    procedure LoadParams;
    procedure SaveParams;
    procedure LoadActivities;
  end;

var
  PlanParamDlg: TPlanParamDlg;

implementation

{$R *.lfm}

function PlanFolder: string;
var
  d: string;
begin
  d := ExtractFilePath(ParamStr(0)) + 'plans';
  if DirectoryExists(d) then
    Exit(d);
  if DirectoryExists('C:\supermemo\plans') then
    Exit('C:\supermemo\plans');
  ForceDirectories(d);
  Result := d;
end;

function CurrentSchedulePath: string;
var
  ini: TIniFile;
  name, p: string;
begin
  p := 'C:\supermemo\bin\supermemo.ini';
  name := '';
  if FileExists(p) then
  begin
    ini := TIniFile.Create(p);
    try
      name := ChangeFileExt(ExtractFileName(
        ini.ReadString('Schedule', 'Last schedule', '')), '');
    finally
      ini.Free;
    end;
  end;
  if name = '' then
  begin
    ini := TIniFile.Create(SettingsFilePath);
    try
      name := ini.ReadString('Plan', 'LastSchedule', '');
    finally
      ini.Free;
    end;
  end;
  if name = '' then
    name := 'Default schedule';
  Result := PlanFolder + PathDelim + name + '.txt';
end;

procedure TPlanParamDlg.LoadParams;
var
  ini: TIniFile;
  v: Integer;
begin
  FLoading := True;
  ini := TIniFile.Create(SettingsFilePath);
  try
    v := ini.ReadInteger('PlanParams', 'Length', 60);
    LengthEdit.Text := IntToStr(v);
    v := ini.ReadInteger('PlanParams', 'Margin', 5);
    MarginEdit.Text := IntToStr(v);
    RadioGroup1.ItemIndex := ini.ReadInteger('PlanParams', 'Method', 0);
  finally
    ini.Free;
  end;
  FLoading := False;
end;

procedure TPlanParamDlg.SaveParams;
var
  ini: TIniFile;
begin
  ini := TIniFile.Create(SettingsFilePath);
  try
    ini.WriteInteger('PlanParams', 'Length', StrToIntDef(Trim(LengthEdit.Text), 60));
    ini.WriteInteger('PlanParams', 'Margin', StrToIntDef(Trim(MarginEdit.Text), 5));
    if RadioGroup1.ItemIndex < 0 then
      RadioGroup1.ItemIndex := 0;
    ini.WriteInteger('PlanParams', 'Method', RadioGroup1.ItemIndex);
  finally
    ini.Free;
  end;
  LogLine('plan params: saved length/margin/method');
end;

procedure TPlanParamDlg.LoadActivities;
var
  sl: TStringList;
  i, p, n: Integer;
  line, sec, key, val, txt: string;
  row: Integer;
begin
  Inc(SuppressActions);
  StringGrid1.BeginUpdate;
  try
    StringGrid1.ColCount := 3;
    StringGrid1.RowCount := 8;
    StringGrid1.Cells[0, 0] := 'No';
    StringGrid1.Cells[1, 0] := 'Activity';
    StringGrid1.Cells[2, 0] := 'Start';
    for i := 1 to StringGrid1.RowCount - 1 do
    begin
      StringGrid1.Cells[0, i] := '';
      StringGrid1.Cells[1, i] := '';
      StringGrid1.Cells[2, i] := '';
    end;
    FSchedulePath := CurrentSchedulePath;
    if not FileExists(FSchedulePath) then
    begin
      Caption := 'Activity Options - ' + ExtractFileName(FSchedulePath) + ' (not found)';
      Exit;
    end;
    sl := TStringList.Create;
    try
      sl.LoadFromFile(FSchedulePath);
      sec := '';
      row := 0;
      for i := 0 to sl.Count - 1 do
      begin
        line := Trim(sl[i]);
        if line = '' then
          Continue;
        if (line[1] = '[') and (line[Length(line)] = ']') then
        begin
          sec := LowerCase(Trim(Copy(line, 2, Length(line) - 2)));
          Continue;
        end;
        if sec <> 'schedule' then
          Continue;
        p := Pos('=', line);
        if p = 0 then
          Continue;
        key := Trim(Copy(line, 1, p - 1));
        if Copy(UpperCase(key), 1, 8) <> 'ACTIVITY' then
          Continue;
        val := Trim(Copy(line, p + 1, MaxInt));
        txt := val;
        n := Pos(' ', val);
        if n > 0 then
          val := Trim(Copy(val, n + 1, MaxInt));
        n := Pos(' ', val);
        if n > 0 then
          val := Trim(Copy(val, n + 1, MaxInt))
        else
          val := '';
        Inc(row);
        if row >= StringGrid1.RowCount then
          StringGrid1.RowCount := row + 4;
        StringGrid1.Cells[0, row] := IntToStr(row);
        StringGrid1.Cells[1, row] := val;
        StringGrid1.Cells[2, row] := txt;
      end;
    finally
      sl.Free;
    end;
    Caption := 'Activity Options - ' + ExtractFileName(FSchedulePath);
  finally
    StringGrid1.EndUpdate;
    Dec(SuppressActions);
  end;
end;

procedure TPlanParamDlg.FormCreate(Sender: TObject);
begin
  FLoading := False;
  StringGrid1.ColWidths[0] := 40;
  StringGrid1.ColWidths[1] := 320;
  StringGrid1.ColWidths[2] := 90;
  LogLine('plan params: form created');
end;

procedure TPlanParamDlg.FormShow(Sender: TObject);
begin
  LoadParams;
  LoadActivities;
end;

procedure TPlanParamDlg.FormActivate(Sender: TObject);
begin
end;

procedure TPlanParamDlg.FormDeactivate(Sender: TObject);
begin
end;

procedure TPlanParamDlg.FormResize(Sender: TObject);
begin
  if StringGrid1 <> nil then
    StringGrid1.Invalidate;
end;

procedure TPlanParamDlg.FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
begin
  ACanClose := True;
end;

procedure TPlanParamDlg.SaveClick(Sender: TObject);
begin
  if FLoading then
    Exit;
  SaveParams;
end;

procedure TPlanParamDlg.OKClick(Sender: TObject);
begin
  SaveParams;
  ModalResult := mrOk;
  Close;
end;

procedure TPlanParamDlg.CancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
  Close;
end;

procedure TPlanParamDlg.StringGrid1KeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
begin
  if AKey = VK_F5 then
  begin
    AKey := 0;
    LoadActivities;
  end;
end;

initialization
  if GetClass('TPlanParamDlg') = nil then
    RegisterClass(TPlanParamDlg);

end.
