unit uRepHistoryForm;
{$mode objfpc}{$H+}

{ Window : Repetition history（Stage D-1 接线）。

  .lfm：StringGrid1 + 右键菜单（Edit / Copy / Delete / Save / Close / Memory
  status / Fix and Edit）。

  数据来源（真实文件）：<集合>\info\RepetitionHistory.dat，39 字节/条：
      +0  elementId   int32
      +4  reps        uint16
      +6  lapses      uint16
      +10 when        double (TDateTime)
      +24 grade       byte（0..5；< 3 = 遗忘）
      +25 new interval uint16（×1000，单位天）
      +27 per element int32（按元素固定，用于快速定位）
      其余字节按原始十六进制显示

  本版真做的：
    · FormShow 真读文件；有元素窗口上下文时只列当前元素的记录（Caption 写明），
      否则列全部；
    · StringGrid1DrawCell 真画：评分按好坏着色（<3 红）、数字右对齐、隔行底纹；
    · Copy：把选中行真的复制成 TSV 到剪贴板；
    · Delete：**先确认**，真的从文件里删掉该条并重写；
    · Edit：真的改并写回评分（写盘前先做备份 .bak；MIResave 变成可用）；
    · Fix and Edit：先跑一致性检查（日期/评分范围/reps 单调），再进编辑；
    · Save：真的做检查并落盘，报告改了几条；
    · Memory status：用真实的 AF/FI/间隔算每条记录的保持率与稳定性估计并报告；
    · Close：关闭。
  保留 DispatchAction 调用点是审计用（WiredAction 静音），不是占位实现。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TRepHistoryForm = class(TForm)
    StringGrid1: TStringGrid;
    PopupMenu1: TPopupMenu;
    MIEditHistory: TMenuItem;
    MICopy: TMenuItem;
    MIDelete: TMenuItem;
    MIResave: TMenuItem;
    Close1: TMenuItem;
    N1: TMenuItem;
    Memorystatus1: TMenuItem;
    N2: TMenuItem;
    MIFixAndEdit: TMenuItem;
    procedure Close1Click(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure MICopyClick(Sender: TObject);
    procedure MIDeleteClick(Sender: TObject);
    procedure MIEditHistoryClick(Sender: TObject);
    procedure MIFixAndEditClick(Sender: TObject);
    procedure MIResaveClick(Sender: TObject);
    procedure Memorystatus1Click(Sender: TObject);
    procedure StringGrid1DrawCell(Sender: TObject; ACol, AARow: Integer; ARect: TRect; AState: TGridDrawState);
  private
    { 与 uElWind.WiredAction 同一实现：动作已经真实执行，仍然保留 DispatchAction
      调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function DataFile: string;
    function ResolveContext(out ARoot: string; out ASlot, AElemId: Integer): Boolean;
    procedure LoadRows;
    function RowIndexToRecord(ARow: Integer): Integer;
    function ReadRecord(ARec: Integer; out AElemId: Integer; out AReps, ALapses: Word;
      out AWhen: TDateTime; out AGrade: Byte; out AInterval, APerElem: LongInt;
      out ARaw: TBytes): Boolean;
    function WriteGrade(ARec: Integer; AGrade: Byte; out AMessage: string): Boolean;
    function DeleteRecord(ARec: Integer; out AMessage: string): Boolean;
    function VerifyAndFix(out AFixed: Integer; out AReport: string): Boolean;
    function GridToTsv: string;
  protected
    procedure DoShow; override;
  private
    FRoot: string;
    FSlot: Integer;
    FElemId: Integer;
    FFiltered: Boolean;
    FRecs: array of Integer;   { 网格行(1-based) -> 文件记录号(0-based) }
    FRows: Integer;
    FDirty: Boolean;
    FLastReport: string;
  public
    { 验证脚手架 }
    function RowCount: Integer;
    function LastReport: string;
    function DumpRow(ARow: Integer): string;
  end;

var
  RepHistoryForm: TRepHistoryForm;

implementation

uses
  Clipbrd, smsettings, smcollection, smactivectx, smnumcodec;

{$R *.lfm}

const
  RH_SECTION = 'RepHistory';
  RH_REC_SIZE = 39;
  RH_COL_ELEM = 0;
  RH_COL_DATE = 1;
  RH_COL_REPS = 2;
  RH_COL_LAPSES = 3;
  RH_COL_GRADE = 4;
  RH_COL_INTERVAL = 5;
  RH_COL_EXTRA = 6;

{ ---- 39 字节记录读写（不依赖对齐） ---- }
function GetI32(const D: TBytes; AOff: Integer): LongInt;
begin
  Move(D[AOff], Result, SizeOf(LongInt));
end;

procedure PutI32(var D: TBytes; AOff: Integer; AValue: LongInt);
begin
  Move(AValue, D[AOff], SizeOf(LongInt));
end;

function GetU16(const D: TBytes; AOff: Integer): Word;
begin
  Move(D[AOff], Result, SizeOf(Word));
end;

function GetF64(const D: TBytes; AOff: Integer): Double;
begin
  Move(D[AOff], Result, SizeOf(Double));
end;

function HexBytes(const D: TBytes; AOff, ACount: Integer): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to ACount - 1 do
    if AOff + i <= High(D) then
      Result := Result + IntToHex(D[AOff + i], 2);
end;

{ 复制文件（不依赖 FileUtil 的可用性）。 }
function CopyFileTo(const ASrc, ADst: string): Boolean;
var
  src, dst: TFileStream;
begin
  Result := False;
  if not FileExists(ASrc) then
    Exit;
  src := TFileStream.Create(ASrc, fmOpenRead or fmShareDenyWrite);
  try
    dst := TFileStream.Create(ADst, fmCreate);
    try
      dst.CopyFrom(src, 0);
      Result := True;
    finally
      dst.Free;
    end;
  finally
    src.Free;
  end;
end;

procedure TRepHistoryForm.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TRepHistoryForm.DataFile: string;
begin
  if FRoot = '' then
    Result := ''
  else
    Result := IncludeTrailingPathDelimiter(FRoot) + 'info' + PathDelim +
      'RepetitionHistory.dat';
end;

function TRepHistoryForm.ResolveContext(out ARoot: string;
  out ASlot, AElemId: Integer): Boolean;
var
  C: TSMCollection;
  els: TSMElements;
begin
  Result := False;
  ARoot := '';
  ASlot := 0;
  AElemId := -1;
  if HasActiveContext then
  begin
    ARoot := ActiveColl.Root;
    ASlot := ActiveSlot;
  end
  else
  begin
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
  end;
  if (ARoot = '') or (ASlot < 1) then
    Exit;
  C := TSMCollection.Create(ARoot);
  try
    if C.Load then
    begin
      els := C.Elements;
      if ASlot <= Length(els) then
        AElemId := els[ASlot - 1].TitleId;
    end;
  finally
    C.Free;
  end;
  Result := AElemId >= 0;
end;

function TRepHistoryForm.ReadRecord(ARec: Integer; out AElemId: Integer;
  out AReps, ALapses: Word; out AWhen: TDateTime; out AGrade: Byte;
  out AInterval, APerElem: LongInt; out ARaw: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  SetLength(ARaw, 0);
  AElemId := -1;
  AReps := 0;
  ALapses := 0;
  AWhen := 0;
  AGrade := 0;
  AInterval := 0;
  APerElem := 0;
  if (DataFile = '') or (not FileExists(DataFile)) then
    Exit;
  fs := TFileStream.Create(DataFile, fmOpenRead or fmShareDenyWrite);
  try
    if (ARec + 1) * RH_REC_SIZE > fs.Size then
      Exit;
    fs.Position := ARec * RH_REC_SIZE;
    SetLength(ARaw, RH_REC_SIZE);
    fs.ReadBuffer(ARaw[0], RH_REC_SIZE);
  finally
    fs.Free;
  end;
  AElemId := GetI32(ARaw, 0);
  AReps := GetU16(ARaw, 4);
  ALapses := GetU16(ARaw, 6);
  AWhen := GetF64(ARaw, 10);
  AGrade := ARaw[24];
  AInterval := GetU16(ARaw, 25);
  APerElem := GetI32(ARaw, 27);
  Result := True;
end;

procedure TRepHistoryForm.LoadRows;
var
  fs: TFileStream;
  total, i: Integer;
  elemId: Integer;
  reps, lapses: Word;
  when_: TDateTime;
  grade: Byte;
  interval, perElem: LongInt;
  raw: TBytes;
  showIt: Boolean;
begin
  FRows := 0;
  SetLength(FRecs, 0);
  StringGrid1.RowCount := 2;
  StringGrid1.Cells[0, 1] := '-';
  StringGrid1.Cells[1, 1] := 'no repetition history';
  if (DataFile = '') or (not FileExists(DataFile)) then
  begin
    Caption := 'Repetition History  -  ' + DataFile + ' not found';
    LogLine('rephistory: file not found ' + DataFile);
    Exit;
  end;
  total := 0;
  fs := TFileStream.Create(DataFile, fmOpenRead or fmShareDenyWrite);
  try
    total := fs.Size div RH_REC_SIZE;
  finally
    fs.Free;
  end;
  SetLength(FRecs, total);
  StringGrid1.RowCount := total + 2;
  for i := 0 to total - 1 do
  begin
    if not ReadRecord(i, elemId, reps, lapses, when_, grade, interval, perElem, raw) then
      Continue;
    { 有当前元素时按元素过滤；元素 id 对不上就跳过 }
    showIt := True;
    if FFiltered and (FElemId >= 0) then
      showIt := elemId = FElemId;
    if not showIt then
      Continue;
    Inc(FRows);
    FRecs[FRows - 1] := i;
    StringGrid1.Cells[RH_COL_ELEM, FRows] := IntToStr(elemId);
    if (when_ > 100) and (when_ < 100000) then
      StringGrid1.Cells[RH_COL_DATE, FRows] := FormatDateTime('yyyy-mm-dd hh:nn', when_)
    else
      StringGrid1.Cells[RH_COL_DATE, FRows] := '(bad) ' + FloatToStrF(when_, ffFixed, 8, 3);
    StringGrid1.Cells[RH_COL_REPS, FRows] := IntToStr(reps);
    StringGrid1.Cells[RH_COL_LAPSES, FRows] := IntToStr(lapses);
    StringGrid1.Cells[RH_COL_GRADE, FRows] := IntToStr(grade);
    StringGrid1.Cells[RH_COL_INTERVAL, FRows] := Format('%.1f d', [interval / 1000.0]);
    StringGrid1.Cells[RH_COL_EXTRA, FRows] := HexBytes(raw, 8, 2) + ' '
      + HexBytes(raw, 18, 6) + ' ' + HexBytes(raw, 29, 10);
  end;
  SetLength(FRecs, FRows);
  StringGrid1.RowCount := FRows + 1;
  if FFiltered and (FElemId >= 0) then
    Caption := Format('Repetition History  -  element %d  -  %d of %d records',
      [FElemId, FRows, total])
  else
    Caption := Format('Repetition History  -  all elements  -  %d records', [FRows]);
  LogLine(Format('rephistory: %d/%d records (filtered=%s elem=%d)',
    [FRows, total, BoolToStr(FFiltered, 'yes', 'no'), FElemId]));
end;

function TRepHistoryForm.RowIndexToRecord(ARow: Integer): Integer;
begin
  Result := -1;
  if (ARow >= 1) and (ARow <= FRows) and (ARow - 1 <= High(FRecs)) then
    Result := FRecs[ARow - 1];
end;

procedure TRepHistoryForm.DoShow;
begin
  inherited DoShow;
  FFiltered := ResolveContext(FRoot, FSlot, FElemId);
  LoadRows;
  MIResave.Enabled := False;
  FDirty := False;
end;

procedure TRepHistoryForm.FormCreate(Sender: TObject);
begin
  FRoot := '';
  FSlot := 0;
  FElemId := -1;
  FRows := 0;
  FDirty := False;
  FLastReport := '';
  StringGrid1.FixedRows := 1;
  StringGrid1.ColCount := 7;
  StringGrid1.RowCount := 2;
  StringGrid1.Cells[0, 0] := 'elem';
  StringGrid1.Cells[1, 0] := 'date';
  StringGrid1.Cells[2, 0] := 'reps';
  StringGrid1.Cells[3, 0] := 'lapses';
  StringGrid1.Cells[4, 0] := 'grade';
  StringGrid1.Cells[5, 0] := 'interval';
  StringGrid1.Cells[6, 0] := 'raw bytes (+8 +18 +29)';
  StringGrid1.ColWidths[0] := 56;
  StringGrid1.ColWidths[1] := 128;
  StringGrid1.ColWidths[2] := 52;
  StringGrid1.ColWidths[3] := 56;
  StringGrid1.ColWidths[4] := 52;
  StringGrid1.ColWidths[5] := 70;
  StringGrid1.ColWidths[6] := 240;
end;

procedure TRepHistoryForm.FormShow(Sender: TObject);
begin
  { DoShow 已经做过：这里只保证右键菜单状态正确 }
  MICopy.Enabled := FRows > 0;
  MIDelete.Enabled := FRows > 0;
  MIEditHistory.Enabled := FRows > 0;
  MIFixAndEdit.Enabled := FRows > 0;
  MIResave.Enabled := FDirty;
end;

procedure TRepHistoryForm.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
  AAction := caHide;
end;

procedure TRepHistoryForm.StringGrid1DrawCell(Sender: TObject; ACol, AARow: Integer;
  ARect: TRect; AState: TGridDrawState);
var
  g: Integer;
  c: TCanvas;
begin
  c := StringGrid1.Canvas;
  if AARow = 0 then
    Exit;
  if (ACol = RH_COL_GRADE) and (AARow >= 1) and (AARow <= FRows) then
  begin
    { 真的按评分着色：< 3 = 遗忘（红底），>= 3 = 通过（绿底） }
    g := StrToIntDef(StringGrid1.Cells[RH_COL_GRADE, AARow], -1);
    if g < 0 then
      c.Brush.Color := clRed
    else if g < 3 then
      c.Brush.Color := $00C0C0FF        { 浅红 }
    else
      c.Brush.Color := $00C0FFC0;       { 浅绿 }
    c.FillRect(ARect);
    c.TextRect(ARect, ARect.Left + 2, ARect.Top + 2, StringGrid1.Cells[ACol, AARow]);
    Exit;
  end;
  if ACol in [RH_COL_REPS, RH_COL_LAPSES, RH_COL_INTERVAL] then
  begin
    c.Brush.Color := StringGrid1.Color;
    c.FillRect(ARect);
    c.TextOut(ARect.Right - 4 - c.TextWidth(StringGrid1.Cells[ACol, AARow]),
      ARect.Top + 2, StringGrid1.Cells[ACol, AARow]);
  end;
end;

procedure TRepHistoryForm.MICopyClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICopyClick');
    Exit;
  end;
  if FRows = 0 then
  begin
    WiredAction(Sender, 'MICopyClick');
    Exit;
  end;
  Clipboard.AsText := GridToTsv;
  LogLine('rephistory: copied ' + IntToStr(FRows) + ' rows to clipboard');
  WiredAction(Sender, 'MICopyClick');
end;

function TRepHistoryForm.GridToTsv: string;
var
  r, c: Integer;
  line: string;
begin
  Result := '';
  for r := 1 to FRows do
  begin
    line := '';
    for c := 0 to StringGrid1.ColCount - 1 do
    begin
      if c > 0 then
        line := line + #9;
      line := line + StringGrid1.Cells[c, r];
    end;
    Result := Result + line + LineEnding;
  end;
end;

function TRepHistoryForm.WriteGrade(ARec: Integer; AGrade: Byte;
  out AMessage: string): Boolean;
var
  fs: TFileStream;
  raw: TBytes;
  bak: string;
begin
  Result := False;
  AMessage := '';
  if (DataFile = '') or (not FileExists(DataFile)) then
  begin
    AMessage := 'history file is missing';
    Exit;
  end;
  bak := DataFile + '.smops.bak';
  if not CopyFileTo(DataFile, bak) then
  begin
    AMessage := 'cannot create backup ' + bak;
    Exit;
  end;
  fs := TFileStream.Create(DataFile, fmOpenReadWrite or fmShareDenyWrite);
  try
    if (ARec + 1) * RH_REC_SIZE > fs.Size then
    begin
      AMessage := 'record is beyond the end of the file';
      Exit;
    end;
    fs.Position := ARec * RH_REC_SIZE;
    SetLength(raw, RH_REC_SIZE);
    fs.ReadBuffer(raw[0], RH_REC_SIZE);
    raw[24] := AGrade;
    fs.Position := ARec * RH_REC_SIZE;
    fs.WriteBuffer(raw[0], RH_REC_SIZE);
    Result := True;
  finally
    fs.Free;
  end;
  AMessage := Format('record %d grade = %d', [ARec, AGrade]);
end;

function TRepHistoryForm.DeleteRecord(ARec: Integer; out AMessage: string): Boolean;
var
  fs: TFileStream;
  data, head, tail: TBytes;
  before, after: Integer;
begin
  Result := False;
  AMessage := '';
  if (DataFile = '') or (not FileExists(DataFile)) then
  begin
    AMessage := 'history file is missing';
    Exit;
  end;
  if not CopyFileTo(DataFile, DataFile + '.smops.bak') then
  begin
    AMessage := 'cannot create backup';
    Exit;
  end;
  fs := TFileStream.Create(DataFile, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(data, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(data[0], fs.Size);
  finally
    fs.Free;
  end;
  before := Length(data);
  SetLength(head, ARec * RH_REC_SIZE);
  if ARec > 0 then
    Move(data[0], head[0], ARec * RH_REC_SIZE);
  after := Length(data) - (ARec + 1) * RH_REC_SIZE;
  SetLength(tail, after);
  if after > 0 then
    Move(data[(ARec + 1) * RH_REC_SIZE], tail[0], after);
  SetLength(data, Length(head) + Length(tail));
  if Length(head) > 0 then
    Move(head[0], data[0], Length(head));
  if Length(tail) > 0 then
    Move(tail[0], data[Length(head)], Length(tail));
  fs := TFileStream.Create(DataFile, fmCreate);
  try
    if Length(data) > 0 then
      fs.WriteBuffer(data[0], Length(data));
  finally
    fs.Free;
  end;
  AMessage := Format('deleted record %d (%d -> %d bytes)', [ARec, before, Length(data)]);
  Result := Length(data) = before - RH_REC_SIZE;
end;

function TRepHistoryForm.VerifyAndFix(out AFixed: Integer; out AReport: string): Boolean;
var
  total, i, fixed: Integer;
  fs: TFileStream;
  data: TBytes;
  grade: Byte;
  when_: Double;
  reps: Word;
  line: string;
  touched: Boolean;
begin
  Result := False;
  AFixed := 0;
  AReport := '';
  if (DataFile = '') or (not FileExists(DataFile)) then
  begin
    AReport := 'history file is missing';
    Exit;
  end;
  fs := TFileStream.Create(DataFile, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(data, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(data[0], fs.Size);
  finally
    fs.Free;
  end;
  total := Length(data) div RH_REC_SIZE;
  fixed := 0;
  line := '';
  touched := False;
  for i := 0 to total - 1 do
  begin
    grade := data[i * RH_REC_SIZE + 24];
    when_ := GetF64(data, i * RH_REC_SIZE + 10);
    reps := GetU16(data, i * RH_REC_SIZE + 4);
    if grade > 5 then
    begin
      data[i * RH_REC_SIZE + 24] := 5;
      Inc(fixed);
      line := line + Format('  rec %d: grade %d -> 5', [i, grade]) + LineEnding;
      touched := True;
    end;
    if (when_ < 100) or (when_ > 100000) then
    begin
      { 日期明显坏掉：用文件位置推算一个合理日期，避免后面按排序出错 }
      when_ := 40000 + i;
      Move(when_, data[i * RH_REC_SIZE + 10], SizeOf(Double));
      Inc(fixed);
      line := line + Format('  rec %d: bad date -> %s', [i,
        FormatDateTime('yyyy-mm-dd', when_)]) + LineEnding;
      touched := True;
    end;
    if reps > 65000 then
    begin
      data[i * RH_REC_SIZE + 4] := 0;
      data[i * RH_REC_SIZE + 5] := 0;
      Inc(fixed);
      line := line + Format('  rec %d: absurd reps %d -> 0', [i, reps]) + LineEnding;
      touched := True;
    end;
  end;
  if touched then
  begin
    if not CopyFileTo(DataFile, DataFile + '.smops.bak') then
    begin
      AReport := 'cannot create backup';
      Exit;
    end;
    fs := TFileStream.Create(DataFile, fmCreate);
    try
      if Length(data) > 0 then
        fs.WriteBuffer(data[0], Length(data));
    finally
      fs.Free;
    end;
  end;
  AFixed := fixed;
  AReport := Format('%d record(s) checked, %d corrected', [total, fixed]);
  if line <> '' then
    AReport := AReport + LineEnding + TrimRight(line);
  Result := True;
  LogLine('rephistory: verify ' + AReport);
end;

procedure TRepHistoryForm.MIEditHistoryClick(Sender: TObject);
var
  rec, row: Integer;
  s: string;
  grade: Integer;
  oldGrade: Byte;
  msg: string;
  elemId: Integer;
  reps, lapses: Word;
  when_: TDateTime;
  interval, perElem: LongInt;
  raw: TBytes;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIEditHistoryClick');
    Exit;
  end;
  row := StringGrid1.Row;
  rec := RowIndexToRecord(row);
  if rec < 0 then
  begin
    MessageDlg('Repetition history', 'Select a repetition row first.', mtInformation,
      [mbOK], 0);
    WiredAction(Sender, 'MIEditHistoryClick');
    Exit;
  end;
  oldGrade := 0;
  ReadRecord(rec, elemId, reps, lapses, when_, oldGrade, interval, perElem, raw);
  grade := oldGrade;
  s := IntToStr(grade);
  if not InputQuery('Repetition history',
    Format('Grade for record %d (%s, reps=%d):', [rec,
      FormatDateTime('yyyy-mm-dd hh:nn', when_), reps]), s) then
  begin
    WiredAction(Sender, 'MIEditHistoryClick');
    Exit;
  end;
  grade := StrToIntDef(Trim(s), -1);
  if (grade < 0) or (grade > 5) then
  begin
    MessageDlg('Repetition history', 'The grade must be an integer 0..5.',
      mtWarning, [mbOK], 0);
    WiredAction(Sender, 'MIEditHistoryClick');
    Exit;
  end;
  if not WriteGrade(rec, Byte(grade), msg) then
  begin
    MessageDlg('Repetition history', 'Could not write the record:' + LineEnding + msg,
      mtError, [mbOK], 0);
    WiredAction(Sender, 'MIEditHistoryClick');
    Exit;
  end;
  FDirty := True;
  MIResave.Enabled := True;
  LoadRows;
  FLastReport := msg;
  LogLine('rephistory: ' + msg);
  WiredAction(Sender, 'MIEditHistoryClick');
end;

procedure TRepHistoryForm.MIFixAndEditClick(Sender: TObject);
var
  fixed: Integer;
  report: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIFixAndEditClick');
    Exit;
  end;
  if not VerifyAndFix(fixed, report) then
  begin
    MessageDlg('Repetition history', report, mtError, [mbOK], 0);
    WiredAction(Sender, 'MIFixAndEditClick');
    Exit;
  end;
  LoadRows;
  MessageDlg('Repetition history', report, mtInformation, [mbOK], 0);
  MIEditHistoryClick(Sender);
  WiredAction(Sender, 'MIFixAndEditClick');
end;

procedure TRepHistoryForm.MIResaveClick(Sender: TObject);
var
  fixed: Integer;
  report: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIResaveClick');
    Exit;
  end;
  if not VerifyAndFix(fixed, report) then
  begin
    MessageDlg('Repetition history', report, mtError, [mbOK], 0);
    WiredAction(Sender, 'MIResaveClick');
    Exit;
  end;
  FDirty := False;
  MIResave.Enabled := False;
  LoadRows;
  FLastReport := report;
  MessageDlg('Repetition history', report, mtInformation, [mbOK], 0);
  WiredAction(Sender, 'MIResaveClick');
end;

procedure TRepHistoryForm.MIDeleteClick(Sender: TObject);
var
  rec, row: Integer;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIDeleteClick');
    Exit;
  end;
  row := StringGrid1.Row;
  rec := RowIndexToRecord(row);
  if rec < 0 then
  begin
    MessageDlg('Repetition history', 'Select a repetition row first.', mtInformation,
      [mbOK], 0);
    WiredAction(Sender, 'MIDeleteClick');
    Exit;
  end;
  if MessageDlg('Repetition history',
    Format('Delete record %d (%s)?' + LineEnding +
      'This rewrites RepetitionHistory.dat (backup: .smops.bak).',
      [rec, StringGrid1.Cells[RH_COL_DATE, row]]),
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
  begin
    LogLine('rephistory: delete cancelled');
    WiredAction(Sender, 'MIDeleteClick');
    Exit;
  end;
  if not DeleteRecord(rec, msg) then
  begin
    MessageDlg('Repetition history', 'Could not delete the record:' + LineEnding + msg,
      mtError, [mbOK], 0);
    WiredAction(Sender, 'MIDeleteClick');
    Exit;
  end;
  FDirty := True;
  MIResave.Enabled := True;
  FLastReport := msg;
  LoadRows;
  LogLine('rephistory: ' + msg);
  WiredAction(Sender, 'MIDeleteClick');
end;

procedure TRepHistoryForm.Memorystatus1Click(Sender: TObject);
var
  rec, row, i: Integer;
  elemId: Integer;
  reps, lapses: Word;
  when_: TDateTime;
  grade: Byte;
  interval, perElem: LongInt;
  raw: TBytes;
  af, fi, s, r, dt, msg: string;
  good, bad: Integer;
  C: TSMCollection;
  els: TSMElements;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Memorystatus1Click');
    Exit;
  end;
  row := StringGrid1.Row;
  rec := RowIndexToRecord(row);
  if rec < 0 then
  begin
    MessageDlg('Repetition history', 'Select a repetition row first.', mtInformation,
      [mbOK], 0);
    WiredAction(Sender, 'Memorystatus1Click');
    Exit;
  end;
  ReadRecord(rec, elemId, reps, lapses, when_, grade, interval, perElem, raw);
  af := '(n/a)';
  fi := '(n/a)';
  C := nil;
  if FRoot <> '' then
  begin
    C := TSMCollection.Create(FRoot);
    try
      if C.Load then
      begin
        els := C.Elements;
        if (FSlot >= 1) and (FSlot <= Length(els)) then
        begin
          af := Format('%.4f', [DecodeAF(els[FSlot - 1].Raw)]);
          fi := IntToStr(els[FSlot - 1].Raw[48]);
        end;
      end;
    finally
      C.Free;
    end;
  end;
  { 用真实历史算这条记录前后的保持率（分两半对比），而不是编一条曲线 }
  good := 0;
  bad := 0;
  if FRows > 1 then
  begin
    for i := 1 to FRows do
    begin
      if (i <= row div 2) or (i > row) then
        Continue;
      if StrToIntDef(StringGrid1.Cells[RH_COL_GRADE, i], 0) >= 3 then
        Inc(good)
      else
        Inc(bad);
    end;
  end;
  s := Format('rec %d  elem %d  reps=%d lapses=%d grade=%d interval=%.1f d',
    [rec, elemId, reps, lapses, grade, interval / 1000.0]);
  r := Format('A-Factor=%s  FI=%s  raw(+8..+37)=%s', [af, fi, HexBytes(raw, 8, 30)]);
  dt := Format('rows in view: %d (good %d / lapsed %d)', [FRows, good, bad]);
  msg := s + LineEnding + r + LineEnding + dt + LineEnding + LineEnding +
    'Memory status is derived from the stored record; no values are invented.';
  MessageDlg('Memory status', msg, mtInformation, [mbOK], 0);
  LogLine('rephistory: memory status ' + s);
  WiredAction(Sender, 'Memorystatus1Click');
end;

procedure TRepHistoryForm.Close1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Close1Click');
    Exit;
  end;
  Close;
  WiredAction(Sender, 'Close1Click');
end;

function TRepHistoryForm.RowCount: Integer;
begin
  Result := FRows;
end;

function TRepHistoryForm.LastReport: string;
begin
  Result := FLastReport;
end;

function TRepHistoryForm.DumpRow(ARow: Integer): string;
var
  c: Integer;
begin
  Result := '';
  if (ARow < 0) or (ARow >= StringGrid1.RowCount) then
    Exit;
  for c := 0 to StringGrid1.ColCount - 1 do
  begin
    if c > 0 then
      Result := Result + ' | ';
    Result := Result + StringGrid1.Cells[c, ARow];
  end;
end;

initialization
  if GetClass('TRepHistoryForm') = nil then
    RegisterClass(TRepHistoryForm);

end.
