unit uElementFilter;
{$mode objfpc}{$H+}

{ R12: Element filter dialog - real implementation.

  What the dialog does (verified against the element record layout documented
  in smwrite.pas / smsched.pas):

    element record 118 B
      +0     u8   element type (0=Topic 1=Item 4=Concept)
      +1     u8   schedule state (0=pending, 1=scheduled/memorized)
      +2     i32  titleTextId (-1 = free slot)
      +12    u16  reps
      +16    u16  interval (days)
      +20    f64  created / last repeat stamp
      +28    6B   A-Factor   (Real48, exponent first - smnumcodec.DecodeAF)
      +34    6B   ratio / U-Factor (last new/old multiplier, same codec)
      +44    i32  ReferenceNo
      +48    u8   Forgetting index (single byte!)
      +49    i32  TotalPostpones
      +53    i32  RecentPostpones
      +61    i32  templateId
      +73    i32  LinkNo
      +103   6B   ordinal (smnumcodec.DecodeOrdinal)

    info\RepetitionHistory.dat   39 B/record: +0 element id, +6 u16 lapses,
                                +10 f64 when
    info\priority.sub            int32 queue of element ids = slot numbers
    registry\Tasklist.*          task registry

  The filter itself is pure data code (FilterElements) so it can be verified
  without any window; the handlers only move control values in and out of it.
  Apply (OK) writes the matching slot ids to subsets\<name>.sub, the same
  4-byte little-endian int32 layout that TBrowser reads, so the subset is a
  real, usable artifact of the collection. }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, IniFiles, compat, smactions, smcollection;

type
  { one filterable numeric field }
  TFilterField = (ffReps, ffLapses, ffInterval, ffLastRep, ffNextRep,
    ffAF, ffFI, ffOrdinal, ffUF, ffPostpones, ffPriority);

  TFilterRange = record
    On: Boolean;
    HasLo: Boolean;
    HasHi: Boolean;
    Lo: Double;
    Hi: Double;
    LoStrict: Boolean;
    HiStrict: Boolean;
  end;

  { type bits: bit0 Topic, bit1 Item, bit2 Concept; 0 = any }
  { status bits: bit0 pending, bit1 memorized, bit2 dismissed, bit3 task }
  TFilterSpec = record
    Ranges: array[TFilterField] of TFilterRange;
    TypeMask: Integer;
    StatusMask: Integer;
    Name: string;
  end;

  TFilterIntArray = array of Integer;
  TFilterDblArray = array of Double;
  TFilterBoolArray = array of Boolean;

  { per-collection side data the filter needs (read once, reused) }
  TFilterIndex = record
    Root: string;
    Slots: Integer;                { element record count }
    Lapses: TFilterIntArray;       { [slot] max lapses in RepetitionHistory }
    LastWhen: TFilterDblArray;     { [slot] last history timestamp, 0 = none }
    HistCount: TFilterIntArray;    { [slot] number of history records }
    InTasklist: TFilterBoolArray;  { [slot] }
    QueuePos: TFilterIntArray;     { [slot] 1-based position in priority.sub, 0 = none }
    QueueLen: Integer;
  end;

  TFilterValues = record
    Slot: Integer;
    ElementType: Byte;
    StateByte: Integer;
    Reps: Integer;
    Interval: Integer;
    Lapses: Integer;
    LastRep: Double;
    NextRep: Double;
    AF: Double;
    UF: Double;
    FI: Integer;
    Ordinal: Double;
    Postpones: Integer;
    Priority: Double;
    HasPriority: Boolean;
    InTasklist: Boolean;
    Live: Boolean;
  end;

  TElementFilter = class(TForm)
    Bevel1: TBevel;
    Bevel2: TBevel;
    Label1: TLabel;
    Label2: TLabel;
    SaveFilterBtn: TSpeedButton;
    DeleteFilterBtn: TSpeedButton;
    SetMinLastRep: TSpeedButton;
    SetMinNextRep: TSpeedButton;
    SetMaxLastRep: TSpeedButton;
    SetMaxNextRep: TSpeedButton;
    RepBox: TCheckBox;
    LapBox: TCheckBox;
    IntBox: TCheckBox;
    LastRepBox: TCheckBox;
    NextRepBox: TCheckBox;
    AFBox: TCheckBox;
    FIBox: TCheckBox;
    RadioGroup1: TRadioGroup;
    RadioGroup2: TRadioGroup;
    RepMinE: TEdit;
    RepMaxE: TEdit;
    LapMinE: TEdit;
    LapMaxE: TEdit;
    IntMinE: TEdit;
    IntMaxE: TEdit;
    LastRepMinE: TEdit;
    NextRepMinE: TEdit;
    AFMinE: TEdit;
    FIMinE: TEdit;
    LastRepMaxE: TEdit;
    NextRepMaxE: TEdit;
    AFMaxE: TEdit;
    FIMaxE: TEdit;
    OrdBox: TCheckBox;
    OrdMinE: TEdit;
    OrdMaxE: TEdit;
    ItemBox: TCheckBox;
    TopicBox: TCheckBox;
    MemorizedBox: TCheckBox;
    PendingBox: TCheckBox;
    DismissedBox: TCheckBox;
    OK: TButton;
    Cancel: TButton;
    TaskBox: TCheckBox;
    Help: TBitBtn;
    UFBox: TCheckBox;
    PostBox: TCheckBox;
    FilterCombo: TComboBox;
    UFMinE: TEdit;
    UFMaxE: TEdit;
    PostMinE: TEdit;
    PostMaxE: TEdit;
    PriorityBox: TCheckBox;
    PriorityMinE: TEdit;
    PriorityMaxE: TEdit;
    procedure AFBoxClick(Sender: TObject);
    procedure CancelClick(Sender: TObject);
    procedure DeleteFilterBtnClick(Sender: TObject);
    procedure FIBoxClick(Sender: TObject);
    procedure FilterComboChange(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure IntBoxClick(Sender: TObject);
    procedure LapBoxClick(Sender: TObject);
    procedure LastRepBoxClick(Sender: TObject);
    procedure NextRepBoxClick(Sender: TObject);
    procedure OKClick(Sender: TObject);
    procedure OrdBoxClick(Sender: TObject);
    procedure PostBoxClick(Sender: TObject);
    procedure PriorityBoxClick(Sender: TObject);
    procedure RepBoxClick(Sender: TObject);
    procedure SaveFilterBtnClick(Sender: TObject);
    procedure SetMaxLastRepClick(Sender: TObject);
    procedure SetMaxNextRepClick(Sender: TObject);
    procedure SetMinLastRepClick(Sender: TObject);
    procedure SetMinNextRepClick(Sender: TObject);
    procedure UFBoxClick(Sender: TObject);
  private
    FRoot: string;
    FStatus: string;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure UpdateEnables;
    procedure NoteStatus(const S: string);
    function ResolveRoot: string;
    procedure SetRoot(const ARoot: string);
    function LoadColl(out AColl: TSMCollection; out AMsg: string): Boolean;
    function SpecFromControls(out ASpec: TFilterSpec): Boolean;
    procedure ApplySpecToControls(const ASpec: TFilterSpec);
    function FilterName: string;
    procedure LoadFilterNames;
    function DateBound(const AText: string; AIsNext: Boolean; out AValue: Double): Boolean;
    procedure SetRepBound(AIsNext, AIsMax: Boolean);
    function SavedFilterText(const AName: string): string;
    procedure SaveFilterText(const AName, AText: string);
  public
    property Root: string read FRoot write SetRoot;
    property Status: string read FStatus;
    function RunFilterToFile(const AName: string; out AIds: TFilterIntArray;
      out APath, AMsg: string): Boolean;
  end;

var
  ElementFilter: TElementFilter;

  { test / automation: handlers do not pop modal boxes when this is set }
  ElementFilterQuiet: Boolean = False;

{ ---- filter data model (no UI; used by the dialog and by the R12 probe) ---- }

function DefaultFilterSpec: TFilterSpec;
function EmptyFilterRange: TFilterRange;
function FilterSpecFromText(const AText: string; out ASpec: TFilterSpec;
  out AMsg: string): Boolean;
function FilterSpecToText(const ASpec: TFilterSpec): string;
function BuildFilterIndex(AColl: TSMCollection; out AIndex: TFilterIndex;
  out AMsg: string): Boolean;
function FilterValuesOf(AColl: TSMCollection; const AIndex: TFilterIndex;
  ASlot: Integer; out AV: TFilterValues): Boolean;
function MatchFilter(const ASpec: TFilterSpec; const AV: TFilterValues): Boolean;
function FilterElements(AColl: TSMCollection; const ASpec: TFilterSpec;
  out AIds: TFilterIntArray; out AEvaluated, AMatched: Integer): Boolean;
function FilterElementsInRoot(const ARoot: string; const ASpec: TFilterSpec;
  out AIds: TFilterIntArray; out AEvaluated, AMatched: Integer;
  out AMsg: string): Boolean;
function SubsetsDirOf(const ARoot: string): string;
function CleanSubsetName(const AName: string): string;
function WriteSubsetFile(const ARoot, AName: string; const AIds: TFilterIntArray;
  out APath, AMsg: string): Boolean;
function ReadSubsetFile(const ARoot, AName: string; out AIds: TFilterIntArray;
  out APath: string): Boolean;

implementation

{$R *.lfm}

uses
  DateUtils, smsettings, smnumcodec, smpriority, smregistryops;

const
  EF_ELEMENT_SIZE = 118;
  EF_HISTORY_SIZE = 39;
  EF_HISTORY_ID = 0;
  EF_HISTORY_LAPSES = 6;
  EF_HISTORY_WHEN = 10;
  EF_OFF_REPS = 12;
  EF_OFF_INTERVAL = 16;
  EF_OFF_CREATED = 20;
  EF_OFF_AF = 28;
  EF_OFF_RATIO = 34;
  EF_OFF_TOTALPOST = 49;
  EF_OFF_FI = 48;
  EF_OFF_ORDINAL = 103;
  EF_OFF_STATE = 1;
  EF_OFF_TITLE = 2;
  EF_FILTER_INI_SECTION = 'ElementFilter';
  EF_DATE_FMT = 'yyyy-mm-dd';

  EF_TYPE_NAMES: array[0..3] of string =
    ('all', 'topic', 'item', 'concept');
  EF_STATUS_NAMES: array[0..4] of string =
    ('all', 'pending', 'memorized', 'dismissed', 'task');

{ ------------------------------------------------------------------ bytes }

function EFGetI32(const D: TBytes; Off: Integer): LongInt;
begin
  Result := 0;
  if (Off < 0) or (Off + 4 > Length(D)) then
    Exit;
  Result := LongInt(D[Off]) or (LongInt(D[Off + 1]) shl 8) or
    (LongInt(D[Off + 2]) shl 16) or (LongInt(D[Off + 3]) shl 24);
end;

function EFGetU16(const D: TBytes; Off: Integer): Word;
begin
  Result := 0;
  if (Off < 0) or (Off + 2 > Length(D)) then
    Exit;
  Result := Word(D[Off]) or (Word(D[Off + 1]) shl 8);
end;

function EFGetF64(const D: TBytes; Off: Integer): Double;
var
  tmp: array[0..7] of Byte;
begin
  Result := 0;
  if (Off < 0) or (Off + 8 > Length(D)) then
    Exit;
  Move(D[Off], tmp[0], 8);
  Move(tmp[0], Result, 8);
end;

function EFReadFile(const APath: string; out AData: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  SetLength(AData, 0);
  if not FileExists(APath) then
    Exit;
  try
    fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      SetLength(AData, fs.Size);
      if fs.Size > 0 then
        fs.ReadBuffer(AData[0], fs.Size);
      Result := True;
    finally
      fs.Free;
    end;
  except
    Result := False;
  end;
end;

function EFInfoPath(const ARoot, AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ARoot) + 'info' + PathDelim + AName;
end;

{ ------------------------------------------------------------------ ranges }

function EmptyFilterRange: TFilterRange;
begin
  Result.On := False;
  Result.HasLo := False;
  Result.HasHi := False;
  Result.Lo := 0;
  Result.Hi := 0;
  Result.LoStrict := False;
  Result.HiStrict := False;
end;

function DefaultFilterSpec: TFilterSpec;
var
  f: TFilterField;
begin
  Result.Name := '';
  Result.TypeMask := 0;
  Result.StatusMask := 0;
  for f := Low(TFilterField) to High(TFilterField) do
    Result.Ranges[f] := EmptyFilterRange;
end;

function RangeMatches(const R: TFilterRange; V: Double): Boolean;
begin
  Result := True;
  if not R.On then
    Exit;
  if R.HasLo then
  begin
    if R.LoStrict then
      Result := V > R.Lo
    else
      Result := V >= R.Lo;
  end;
  if not Result then
    Exit;
  if R.HasHi then
  begin
    if R.HiStrict then
      Result := Result and (V < R.Hi)
    else
      Result := Result and (V <= R.Hi);
  end;
end;

{ ------------------------------------------------------------------ text <-> spec }

function FieldByName(const AName: string; out AField: TFilterField): Boolean;
begin
  Result := True;
  if AName = 'reps' then
    AField := ffReps
  else if AName = 'lapses' then
    AField := ffLapses
  else if AName = 'interval' then
    AField := ffInterval
  else if AName = 'lastrep' then
    AField := ffLastRep
  else if AName = 'nextrep' then
    AField := ffNextRep
  else if AName = 'af' then
    AField := ffAF
  else if AName = 'fi' then
    AField := ffFI
  else if AName = 'ordinal' then
    AField := ffOrdinal
  else if AName = 'uf' then
    AField := ffUF
  else if AName = 'postpones' then
    AField := ffPostpones
  else if AName = 'priority' then
    AField := ffPriority
  else
    Result := False;
end;

function FieldName(AField: TFilterField): string;
begin
  case AField of
    ffReps: Result := 'reps';
    ffLapses: Result := 'lapses';
    ffInterval: Result := 'interval';
    ffLastRep: Result := 'lastrep';
    ffNextRep: Result := 'nextrep';
    ffAF: Result := 'af';
    ffFI: Result := 'fi';
    ffOrdinal: Result := 'ordinal';
    ffUF: Result := 'uf';
    ffPostpones: Result := 'postpones';
    ffPriority: Result := 'priority';
  else
    Result := '?';
  end;
end;

{ dates: a plain number is read as "days relative to today" (negative = past),
  anything else must parse as a date. Both ends of a range are normalised to a
  TDateTime so the comparison is a plain double comparison. }
function ParseDateValue(const S: string; out AValue: Double): Boolean;
var
  t: string;
  d: TDateTime;
  n: Double;
begin
  Result := False;
  t := Trim(S);
  if t = '' then
    Exit;
  if TryStrToFloat(t, n) then
  begin
    AValue := Double(Trunc(Now)) + n;
    Exit(True);
  end;
  if TryStrToDate(t, d) then
  begin
    AValue := Double(Trunc(d));
    Exit(True);
  end;
  if TryStrToDate(t, d, 'yyyy-mm-dd') then
  begin
    AValue := Double(Trunc(d));
    Exit(True);
  end;
end;

function ParseRangeValue(AField: TFilterField; const S: string; out AValue: Double): Boolean;
begin
  if (AField = ffLastRep) or (AField = ffNextRep) then
    Result := ParseDateValue(S, AValue)
  else
    Result := TryStrToFloat(Trim(S), AValue);
end;

function FilterSpecFromText(const AText: string; out ASpec: TFilterSpec;
  out AMsg: string): Boolean;
var
  tokens: TStringList;
  i, p, q: Integer;
  key, rest, op, lo, hi: string;
  fld: TFilterField;
  f, parts: TStringList;
  loV, hiV: Double;
  n: Integer;
  typ: string;

  function SplitList(const S: string): TStringList;
  var
    j: Integer;
    cur: string;
  begin
    Result := TStringList.Create;
    cur := '';
    for j := 1 to Length(S) do
      if (S[j] = ',') or (S[j] = '|') then
      begin
        if Trim(cur) <> '' then
          Result.Add(LowerCase(Trim(cur)));
        cur := '';
      end
      else
        cur := cur + S[j];
    if Trim(cur) <> '' then
      Result.Add(LowerCase(Trim(cur)));
  end;

begin
  Result := False;
  AMsg := '';
  ASpec := DefaultFilterSpec;
  tokens := TStringList.Create;
  try
    tokens.Delimiter := ';';
    tokens.StrictDelimiter := True;
    tokens.DelimitedText := StringReplace(AText, LineEnding, ';', [rfReplaceAll]);
    for i := 0 to tokens.Count - 1 do
    begin
      key := Trim(tokens[i]);
      if key = '' then
        Continue;
      { operator: the first of > < = wins }
      p := 0;
      for q := 1 to Length(key) do
        if (key[q] = '>') or (key[q] = '<') or (key[q] = '=') then
        begin
          p := q;
          Break;
        end;
      if p = 0 then
      begin
        AMsg := 'missing operator in "' + key + '"';
        Exit;
      end;
      if (p < Length(key)) and (key[p + 1] = '=') then
      begin
        op := key[p] + '=';
        rest := Trim(Copy(key, p + 2, MaxInt));
      end
      else
      begin
        op := key[p];
        rest := Trim(Copy(key, p + 1, MaxInt));
      end;
      fld := ffReps;
      if FieldByName(LowerCase(Trim(Copy(key, 1, p - 1))), fld) then
      begin
        if rest = '' then
        begin
          AMsg := 'missing value in "' + key + '"';
          Exit;
        end;
        parts := SplitList(rest);
        try
          if parts.Count = 0 then
          begin
            AMsg := 'missing value in "' + key + '"';
            Exit;
          end;
          if op = '=' then
          begin
            { "3..5" is a range, "3" is the single value 3 }
            q := Pos('..', rest);
            if q > 0 then
            begin
              lo := Trim(Copy(rest, 1, q - 1));
              hi := Trim(Copy(rest, q + 2, MaxInt));
            end
            else
            begin
              lo := Trim(rest);
              hi := '';
            end;
            if lo = '' then
            begin
              AMsg := 'missing value in "' + key + '"';
              Exit;
            end;
            if not ParseRangeValue(fld, lo, loV) then
            begin
              AMsg := 'bad value "' + lo + '"';
              Exit;
            end;
            ASpec.Ranges[fld].On := True;
            ASpec.Ranges[fld].HasLo := True;
            ASpec.Ranges[fld].Lo := loV;
            if hi <> '' then
            begin
              if not ParseRangeValue(fld, hi, hiV) then
              begin
                AMsg := 'bad value "' + hi + '"';
                Exit;
              end;
              ASpec.Ranges[fld].HasHi := True;
              ASpec.Ranges[fld].Hi := hiV;
            end
            else
            begin
              { single value == that value (dates: the whole day) }
              ASpec.Ranges[fld].HasHi := True;
              if (fld = ffLastRep) or (fld = ffNextRep) then
                ASpec.Ranges[fld].Hi := loV + 1.0 - 1e-9
              else
                ASpec.Ranges[fld].Hi := loV;
            end;
          end
          else
          begin
            if parts.Count <> 1 then
            begin
              AMsg := '"' + op + '" needs exactly one value';
              Exit;
            end;
            if not ParseRangeValue(fld, parts[0], loV) then
            begin
              AMsg := 'bad value "' + parts[0] + '"';
              Exit;
            end;
            ASpec.Ranges[fld].On := True;
            if op = '>=' then
            begin
              ASpec.Ranges[fld].HasLo := True;
              ASpec.Ranges[fld].Lo := loV;
            end
            else if op = '>' then
            begin
              ASpec.Ranges[fld].HasLo := True;
              ASpec.Ranges[fld].Lo := loV;
              ASpec.Ranges[fld].LoStrict := True;
            end
            else if op = '<=' then
            begin
              ASpec.Ranges[fld].HasHi := True;
              ASpec.Ranges[fld].Hi := loV;
            end
            else if op = '<' then
            begin
              ASpec.Ranges[fld].HasHi := True;
              ASpec.Ranges[fld].Hi := loV;
              ASpec.Ranges[fld].HiStrict := True;
            end;
          end;
        finally
          parts.Free;
        end;
        Continue;
      end;

      if (LowerCase(Trim(Copy(key, 1, p - 1))) = 'type') or
         (LowerCase(Trim(Copy(key, 1, p - 1))) = 'types') then
      begin
        f := SplitList(rest);
        try
          for n := 0 to f.Count - 1 do
          begin
            if f[n] = 'topic' then
              ASpec.TypeMask := ASpec.TypeMask or 1
            else if f[n] = 'item' then
              ASpec.TypeMask := ASpec.TypeMask or 2
            else if f[n] = 'concept' then
              ASpec.TypeMask := ASpec.TypeMask or 4
            else if f[n] = 'all' then
              ASpec.TypeMask := 0
            else
            begin
              AMsg := 'unknown type "' + f[n] + '"';
              Exit;
            end;
          end;
        finally
          f.Free;
        end;
      end
      else if (LowerCase(Trim(Copy(key, 1, p - 1))) = 'status') or
              (LowerCase(Trim(Copy(key, 1, p - 1))) = 'state') then
      begin
        f := SplitList(rest);
        try
          for n := 0 to f.Count - 1 do
          begin
            if f[n] = 'pending' then
              ASpec.StatusMask := ASpec.StatusMask or 1
            else if f[n] = 'memorized' then
              ASpec.StatusMask := ASpec.StatusMask or 2
            else if f[n] = 'dismissed' then
              ASpec.StatusMask := ASpec.StatusMask or 4
            else if f[n] = 'task' then
              ASpec.StatusMask := ASpec.StatusMask or 8
            else if f[n] = 'all' then
              ASpec.StatusMask := 0
            else
            begin
              AMsg := 'unknown status "' + f[n] + '"';
              Exit;
            end;
          end;
        finally
          f.Free;
        end;
      end
      else if LowerCase(Trim(Copy(key, 1, p - 1))) = 'name' then
        ASpec.Name := CleanSubsetName(rest)
      else
      begin
        AMsg := 'unknown key "' + Copy(key, 1, p - 1) + '"';
        Exit;
      end;
    end;
    Result := True;
  finally
    tokens.Free;
  end;
end;

function FilterSpecToText(const ASpec: TFilterSpec): string;
var
  f: TFilterField;
  r: TFilterRange;
  types, stats: string;
  part: string;
begin
  Result := '';
  types := '';
  if (ASpec.TypeMask and 1) <> 0 then
    types := types + 'topic,';
  if (ASpec.TypeMask and 2) <> 0 then
    types := types + 'item,';
  if (ASpec.TypeMask and 4) <> 0 then
    types := types + 'concept,';
  if types <> '' then
    Result := Result + 'types=' + Copy(types, 1, Length(types) - 1) + ';';
  stats := '';
  if (ASpec.StatusMask and 1) <> 0 then
    stats := stats + 'pending,';
  if (ASpec.StatusMask and 2) <> 0 then
    stats := stats + 'memorized,';
  if (ASpec.StatusMask and 4) <> 0 then
    stats := stats + 'dismissed,';
  if (ASpec.StatusMask and 8) <> 0 then
    stats := stats + 'task,';
  if stats <> '' then
    Result := Result + 'status=' + Copy(stats, 1, Length(stats) - 1) + ';';
  for f := Low(TFilterField) to High(TFilterField) do
  begin
    r := ASpec.Ranges[f];
    if not r.On then
      Continue;
    part := '';
    if r.HasLo and r.HasHi and (not r.LoStrict) and (not r.HiStrict) then
    begin
      if Abs(r.Hi - r.Lo) < 1e-9 then
        part := FormatFloat('0.######', r.Lo)
      else
        part := FormatFloat('0.######', r.Lo) + '..' + FormatFloat('0.######', r.Hi);
    end
    else
    begin
      if r.HasLo then
      begin
        if r.LoStrict then
          part := '>' + FormatFloat('0.######', r.Lo)
        else
          part := '>=' + FormatFloat('0.######', r.Lo);
      end;
      if r.HasHi then
      begin
        if r.HiStrict then
          part := part + '<' + FormatFloat('0.######', r.Hi)
        else
          part := part + '<=' + FormatFloat('0.######', r.Hi);
      end;
    end;
    if (part <> '') and ((part[1] = '>') or (part[1] = '<')) then
      Result := Result + FieldName(f) + part + ';'
    else
      Result := Result + FieldName(f) + '=' + part + ';';
  end;
  if ASpec.Name <> '' then
    Result := Result + 'name=' + ASpec.Name + ';';
end;

{ ------------------------------------------------------------------ index }

function BuildFilterIndex(AColl: TSMCollection; out AIndex: TFilterIndex;
  out AMsg: string): Boolean;
var
  elems: TSMElements;
  hist: TBytes;
  i, slot, n, id, laps: Integer;
  when_: Double;
  qIds: TIntArray;
  mem, rtx, lst, ptr: TBytes;
  member, mcount: Integer;
begin
  Result := False;
  AMsg := '';
  AIndex.Root := AColl.Root;
  AIndex.QueueLen := 0;
  if not AColl.Loaded then
  begin
    AMsg := 'collection is not loaded: ' + AColl.Root;
    Exit;
  end;
  elems := AColl.Elements;
  AIndex.Slots := Length(elems);
  SetLength(AIndex.Lapses, AIndex.Slots + 1);
  SetLength(AIndex.LastWhen, AIndex.Slots + 1);
  SetLength(AIndex.HistCount, AIndex.Slots + 1);
  SetLength(AIndex.InTasklist, AIndex.Slots + 1);
  SetLength(AIndex.QueuePos, AIndex.Slots + 1);
  for i := 0 to AIndex.Slots do
  begin
    AIndex.Lapses[i] := 0;
    AIndex.LastWhen[i] := 0;
    AIndex.HistCount[i] := 0;
    AIndex.InTasklist[i] := False;
    AIndex.QueuePos[i] := 0;
  end;

  { lapses / last repeat: info\RepetitionHistory.dat, 39 B per record }
  if EFReadFile(EFInfoPath(AColl.Root, 'RepetitionHistory.dat'), hist) then
  begin
    n := Length(hist) div EF_HISTORY_SIZE;
    for i := 0 to n - 1 do
    begin
      id := EFGetI32(hist, i * EF_HISTORY_SIZE + EF_HISTORY_ID);
      if (id < 1) or (id > AIndex.Slots) then
        Continue;
      laps := EFGetU16(hist, i * EF_HISTORY_SIZE + EF_HISTORY_LAPSES);
      if laps > AIndex.Lapses[id] then
        AIndex.Lapses[id] := laps;
      when_ := EFGetF64(hist, i * EF_HISTORY_SIZE + EF_HISTORY_WHEN);
      if when_ > AIndex.LastWhen[id] then
        AIndex.LastWhen[id] := when_;
      Inc(AIndex.HistCount[id]);
    end;
  end;

  { task membership: registry\Tasklist.* - any task element is listed there }
  rtx := nil;
  lst := nil;
  ptr := nil;
  if RegReadFamily(AColl.Root, 'Tasklist', mem, rtx, lst, ptr) then
  begin
    mcount := RegMemberCount(mem);
    for member := 1 to mcount do
      if RegIsLiveMember(mem, member, True) then
      begin
        { the 30-byte member record keeps the element slot at +22 }
        slot := RegGetI32(mem, (member - 1) * 30 + 22);
        if (slot >= 1) and (slot <= AIndex.Slots) then
          AIndex.InTasklist[slot] := True;
      end;
  end;

  { priority: info\priority.sub int32 queue }
  if SMPReadQueue(AColl, qIds) then
  begin
    AIndex.QueueLen := Length(qIds);
    for i := 0 to High(qIds) do
      if (qIds[i] >= 1) and (qIds[i] <= AIndex.Slots) then
        if AIndex.QueuePos[qIds[i]] = 0 then
          AIndex.QueuePos[qIds[i]] := i + 1;
  end;
  Result := True;
end;

function FilterValuesOf(AColl: TSMCollection; const AIndex: TFilterIndex;
  ASlot: Integer; out AV: TFilterValues): Boolean;
var
  elems: TSMElements;
  e: TSMElement;
  created: Double;
begin
  Result := False;
  AV.Slot := ASlot;
  AV.ElementType := 0;
  AV.StateByte := 0;
  AV.Reps := 0;
  AV.Interval := 0;
  AV.Lapses := 0;
  AV.LastRep := 0;
  AV.NextRep := 0;
  AV.AF := 0;
  AV.UF := 0;
  AV.FI := 0;
  AV.Ordinal := 0;
  AV.Postpones := 0;
  AV.Priority := 100;
  AV.HasPriority := False;
  AV.InTasklist := False;
  AV.Live := False;
  if (ASlot < 1) or (ASlot > AIndex.Slots) then
    Exit;
  elems := AColl.Elements;
  e := elems[ASlot - 1];
  AV.Live := e.TitleId <> -1;
  AV.ElementType := e.ElementType;
  AV.StateByte := e.Unknown1;
  AV.Reps := EFGetU16(e.Raw, EF_OFF_REPS);
  AV.Interval := EFGetU16(e.Raw, EF_OFF_INTERVAL);
  AV.AF := 0;
  AV.UF := 0;
  try
    AV.AF := DecodeAF(e.Raw[EF_OFF_AF..EF_OFF_AF + 5]);
  except
    AV.AF := 0;
  end;
  try
    AV.UF := DecodeAF(e.Raw[EF_OFF_RATIO..EF_OFF_RATIO + 5]);
  except
    AV.UF := 0;
  end;
  try
    AV.Ordinal := DecodeOrdinal(e.Raw[EF_OFF_ORDINAL..EF_OFF_ORDINAL + 5]);
  except
    AV.Ordinal := 0;
  end;
  AV.FI := e.Raw[EF_OFF_FI];
  AV.Postpones := EFGetI32(e.Raw, EF_OFF_TOTALPOST);
  AV.Lapses := AIndex.Lapses[ASlot];
  AV.LastRep := AIndex.LastWhen[ASlot];
  if AV.LastRep <= 0 then
  begin
    created := EFGetF64(e.Raw, EF_OFF_CREATED);
    if created > 0 then
      AV.LastRep := created;
  end;
  AV.NextRep := AV.LastRep + AV.Interval;
  AV.InTasklist := AIndex.InTasklist[ASlot];
  if AIndex.QueuePos[ASlot] > 0 then
  begin
    AV.HasPriority := True;
    AV.Priority := SMPQueuePercentOfPosition(AIndex.QueuePos[ASlot], AIndex.QueueLen);
  end;
  Result := True;
end;

{ "dismissed" = the element is scheduled so far out that it is out of the
  study stream. SM itself implements Dismiss by stretching the interval
  (smelwindlearn.LrnDismiss), so interval is the only durable marker we have;
  1000 days is the threshold used here. }
function StatusMatches(const ASpec: TFilterSpec; const AV: TFilterValues): Boolean;
var
  isPending, isMemorized, isDismissed, isTask: Boolean;
begin
  if ASpec.StatusMask = 0 then
    Exit(True);
  isPending := AV.StateByte = 0;
  { 1 = scheduled/memorized; 2 also occurs on live elements (concept slot 1 in
    the EXTEST fixture), 3 is the free-slot marker - free slots are excluded
    by AV.Live anyway }
  isMemorized := (AV.StateByte = 1) or (AV.StateByte = 2);
  isDismissed := AV.Interval >= 1000;
  isTask := AV.InTasklist;
  Result := ((ASpec.StatusMask and 1) <> 0) and isPending;
  Result := Result or (((ASpec.StatusMask and 2) <> 0) and isMemorized);
  Result := Result or (((ASpec.StatusMask and 4) <> 0) and isDismissed);
  Result := Result or (((ASpec.StatusMask and 8) <> 0) and isTask);
end;

function TypeMatches(const ASpec: TFilterSpec; const AV: TFilterValues): Boolean;
begin
  Result := True;
  if ASpec.TypeMask = 0 then
    Exit;
  case AV.ElementType of
    0: Result := (ASpec.TypeMask and 1) <> 0;
    1: Result := (ASpec.TypeMask and 2) <> 0;
    4: Result := (ASpec.TypeMask and 4) <> 0;
  else
    Result := False;
  end;
end;

function MatchFilter(const ASpec: TFilterSpec; const AV: TFilterValues): Boolean;
begin
  Result := False;
  if not AV.Live then
    Exit;
  if not TypeMatches(ASpec, AV) then
    Exit;
  if not StatusMatches(ASpec, AV) then
    Exit;
  if not RangeMatches(ASpec.Ranges[ffReps], AV.Reps) then
    Exit;
  if not RangeMatches(ASpec.Ranges[ffLapses], AV.Lapses) then
    Exit;
  if not RangeMatches(ASpec.Ranges[ffInterval], AV.Interval) then
    Exit;
  if not RangeMatches(ASpec.Ranges[ffLastRep], AV.LastRep) then
    Exit;
  if not RangeMatches(ASpec.Ranges[ffNextRep], AV.NextRep) then
    Exit;
  if not RangeMatches(ASpec.Ranges[ffAF], AV.AF) then
    Exit;
  if not RangeMatches(ASpec.Ranges[ffFI], AV.FI) then
    Exit;
  if not RangeMatches(ASpec.Ranges[ffOrdinal], AV.Ordinal) then
    Exit;
  if not RangeMatches(ASpec.Ranges[ffUF], AV.UF) then
    Exit;
  if not RangeMatches(ASpec.Ranges[ffPostpones], AV.Postpones) then
    Exit;
  if not RangeMatches(ASpec.Ranges[ffPriority], AV.Priority) then
    Exit;
  Result := True;
end;

function FilterElements(AColl: TSMCollection; const ASpec: TFilterSpec;
  out AIds: TFilterIntArray; out AEvaluated, AMatched: Integer): Boolean;
var
  idx: TFilterIndex;
  msg: string;
  slot: Integer;
  v: TFilterValues;
begin
  AIds := nil;
  AEvaluated := 0;
  AMatched := 0;
  Result := BuildFilterIndex(AColl, idx, msg);
  if not Result then
    Exit;
  for slot := 1 to idx.Slots do
  begin
    if not FilterValuesOf(AColl, idx, slot, v) then
      Continue;
    if not v.Live then
      Continue;
    Inc(AEvaluated);
    if MatchFilter(ASpec, v) then
    begin
      SetLength(AIds, Length(AIds) + 1);
      AIds[High(AIds)] := slot;
      Inc(AMatched);
    end;
  end;
  Result := True;
end;

function FilterElementsInRoot(const ARoot: string; const ASpec: TFilterSpec;
  out AIds: TFilterIntArray; out AEvaluated, AMatched: Integer;
  out AMsg: string): Boolean;
var
  coll: TSMCollection;
begin
  Result := False;
  AIds := nil;
  AEvaluated := 0;
  AMatched := 0;
  AMsg := '';
  if not DirectoryExists(ARoot) then
  begin
    AMsg := 'collection folder does not exist: ' + ARoot;
    Exit;
  end;
  coll := TSMCollection.Create(ARoot);
  try
    if not coll.Load then
    begin
      AMsg := 'cannot load collection: ' + ARoot;
      Exit;
    end;
    Result := FilterElements(coll, ASpec, AIds, AEvaluated, AMatched);
  finally
    coll.Free;
  end;
end;

{ ------------------------------------------------------------------ subset file }

function SubsetsDirOf(const ARoot: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ARoot) + 'subsets';
end;

function CleanSubsetName(const AName: string): string;
var
  i: Integer;
  c: Char;
begin
  Result := '';
  for i := 1 to Length(AName) do
  begin
    c := AName[i];
    if (c in ['a'..'z', 'A'..'Z', '0'..'9', '_', '-', '.']) then
      Result := Result + c
    else if c = ' ' then
      Result := Result + '_';
  end;
  if Result = '' then
    Result := 'filter';
  if ExtractFileExt(Result) = '' then
    Result := Result + '.sub';
end;

function WriteSubsetFile(const ARoot, AName: string; const AIds: TFilterIntArray;
  out APath, AMsg: string): Boolean;
var
  fn, dir: string;
  data: TBytes;
  i: Integer;
  fs: TFileStream;
begin
  Result := False;
  AMsg := '';
  fn := CleanSubsetName(AName);
  dir := SubsetsDirOf(ARoot);
  APath := IncludeTrailingPathDelimiter(dir) + fn;
  if not DirectoryExists(dir) then
    if not ForceDirectories(dir) then
    begin
      AMsg := 'cannot create folder ' + dir;
      Exit;
    end;
  SetLength(data, Length(AIds) * 4);
  for i := 0 to High(AIds) do
  begin
    data[i * 4] := Byte(AIds[i] and $FF);
    data[i * 4 + 1] := Byte((AIds[i] shr 8) and $FF);
    data[i * 4 + 2] := Byte((AIds[i] shr 16) and $FF);
    data[i * 4 + 3] := Byte((AIds[i] shr 24) and $FF);
  end;
  try
    fs := TFileStream.Create(APath, fmCreate);
    try
      if Length(data) > 0 then
        fs.WriteBuffer(data[0], Length(data));
    finally
      fs.Free;
    end;
    Result := True;
  except
    on E: Exception do
    begin
      AMsg := 'cannot write ' + APath + ': ' + E.Message;
      Result := False;
    end;
  end;
end;

function ReadSubsetFile(const ARoot, AName: string; out AIds: TFilterIntArray;
  out APath: string): Boolean;
var
  fn: string;
  data: TBytes;
  i, n: Integer;
begin
  Result := False;
  AIds := nil;
  fn := CleanSubsetName(AName);
  APath := IncludeTrailingPathDelimiter(SubsetsDirOf(ARoot)) + fn;
  if not EFReadFile(APath, data) then
    Exit;
  n := Length(data) div 4;
  SetLength(AIds, n);
  for i := 0 to n - 1 do
    AIds[i] := EFGetI32(data, i * 4);
  Result := True;
end;

{ ------------------------------------------------------------------ dialog }

function TElementFilter.ResolveRoot: string;
begin
  if FRoot <> '' then
    Result := FRoot
  else
    Result := CollectionRootFor(Self);
end;

procedure TElementFilter.SetRoot(const ARoot: string);
begin
  FRoot := ExcludeTrailingPathDelimiter(ARoot);
end;

function TElementFilter.LoadColl(out AColl: TSMCollection; out AMsg: string): Boolean;
var
  cr: string;
begin
  Result := False;
  AColl := nil;
  AMsg := '';
  cr := ResolveRoot;
  if (cr = '') or (not DirectoryExists(cr)) then
  begin
    AMsg := 'no collection is open (root="' + cr + '")';
    Exit;
  end;
  AColl := TSMCollection.Create(cr);
  if not AColl.Load then
  begin
    AMsg := 'cannot load collection: ' + cr;
    AColl.Free;
    AColl := nil;
    Exit;
  end;
  Result := True;
end;

procedure TElementFilter.NoteStatus(const S: string);
begin
  FStatus := S;
  LogLine('elementfilter: ' + S);
end;

procedure TElementFilter.WiredAction(Sender: TObject; const AHandler: string);
begin
  { the action already ran for real; keep the DispatchAction call site but do
    not let the placeholder message box block the dialog }
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TElementFilter.UpdateEnables;
begin
  RepMinE.Enabled := RepBox.Checked;
  RepMaxE.Enabled := RepBox.Checked;
  LapMinE.Enabled := LapBox.Checked;
  LapMaxE.Enabled := LapBox.Checked;
  IntMinE.Enabled := IntBox.Checked;
  IntMaxE.Enabled := IntBox.Checked;
  LastRepMinE.Enabled := LastRepBox.Checked;
  LastRepMaxE.Enabled := LastRepBox.Checked;
  NextRepMinE.Enabled := NextRepBox.Checked;
  NextRepMaxE.Enabled := NextRepBox.Checked;
  AFMinE.Enabled := AFBox.Checked;
  AFMaxE.Enabled := AFBox.Checked;
  FIMinE.Enabled := FIBox.Checked;
  FIMaxE.Enabled := FIBox.Checked;
  OrdMinE.Enabled := OrdBox.Checked;
  OrdMaxE.Enabled := OrdBox.Checked;
  UFMinE.Enabled := UFBox.Checked;
  UFMaxE.Enabled := UFBox.Checked;
  PostMinE.Enabled := PostBox.Checked;
  PostMaxE.Enabled := PostBox.Checked;
  PriorityMinE.Enabled := PriorityBox.Checked;
  PriorityMaxE.Enabled := PriorityBox.Checked;
end;

function TElementFilter.SavedFilterText(const AName: string): string;
var
  ini: TIniFile;
begin
  Result := '';
  ini := TIniFile.Create(SettingsFilePath);
  try
    Result := ini.ReadString(EF_FILTER_INI_SECTION, 'Filter_' + AName, '');
  finally
    ini.Free;
  end;
end;

procedure TElementFilter.SaveFilterText(const AName, AText: string);
var
  ini: TIniFile;
  i, n: Integer;
  found: Boolean;
  nm: string;
begin
  ini := TIniFile.Create(SettingsFilePath);
  try
    n := ini.ReadInteger(EF_FILTER_INI_SECTION, 'Count', 0);
    found := False;
    for i := 1 to n do
    begin
      nm := ini.ReadString(EF_FILTER_INI_SECTION, 'Name_' + IntToStr(i), '');
      if SameText(nm, AName) then
        found := True;
    end;
    if not found then
    begin
      Inc(n);
      ini.WriteInteger(EF_FILTER_INI_SECTION, 'Count', n);
      ini.WriteString(EF_FILTER_INI_SECTION, 'Name_' + IntToStr(n), AName);
    end;
    ini.WriteString(EF_FILTER_INI_SECTION, 'Filter_' + AName, AText);
  finally
    ini.Free;
  end;
end;

procedure TElementFilter.LoadFilterNames;
var
  ini: TIniFile;
  i, n: Integer;
  nm, sel: string;
begin
  sel := FilterCombo.Text;
  FilterCombo.Items.BeginUpdate;
  try
    FilterCombo.Items.Clear;
    ini := TIniFile.Create(SettingsFilePath);
    try
      n := ini.ReadInteger(EF_FILTER_INI_SECTION, 'Count', 0);
      for i := 1 to n do
      begin
        nm := ini.ReadString(EF_FILTER_INI_SECTION, 'Name_' + IntToStr(i), '');
        if (nm <> '') and (FilterCombo.Items.IndexOf(nm) < 0) then
          FilterCombo.Items.Add(nm);
      end;
    finally
      ini.Free;
    end;
  finally
    FilterCombo.Items.EndUpdate;
  end;
  if (sel <> '') and (FilterCombo.Items.IndexOf(sel) >= 0) then
    FilterCombo.ItemIndex := FilterCombo.Items.IndexOf(sel);
end;

function TElementFilter.FilterName: string;
var
  n: string;
begin
  n := Trim(FilterCombo.Text);
  if n = '' then
  begin
    n := 'filter';
    if not ElementFilterQuiet then
      if not InputQuery('Element filter', 'Save the hits as subset (subsets\*.sub):', n) then
        n := 'filter';
  end;
  Result := CleanSubsetName(n);
end;

function TElementFilter.DateBound(const AText: string; AIsNext: Boolean;
  out AValue: Double): Boolean;
begin
  if Trim(AText) = '' then
  begin
    AValue := 0;
    if AIsNext then
      AValue := Trunc(Now);   { empty max: no upper bound }
    Result := True;
    Exit;
  end;
  Result := ParseDateValue(AText, AValue);
end;

procedure TElementFilter.SetRepBound(AIsNext, AIsMax: Boolean);
var
  coll: TSMCollection;
  idx: TFilterIndex;
  msg: string;
  slot, first, last, mid: Integer;
  v: TFilterValues;
  bound: Double;
  tmp: TSMCollection;
  edit: TEdit;
  sn, sx: string;
begin
  if AIsNext then
    sn := 'next'
  else
    sn := 'last';
  if AIsMax then
    sx := 'max'
  else
    sx := 'min';
  if not LoadColl(tmp, msg) then
  begin
    NoteStatus('SetRepBound: ' + msg);
    if not ElementFilterQuiet then
      MessageDlg('Element filter', msg, mtWarning, [mbOK], 0);
    Exit;
  end;
  coll := tmp;
  try
    if not BuildFilterIndex(coll, idx, msg) then
    begin
      NoteStatus('SetRepBound: ' + msg);
      Exit;
    end;
    { min = earliest repetition date in the collection,
      max = latest next-repetition date }
    first := 0;
    last := 0;
    for slot := 1 to idx.Slots do
    begin
      if not FilterValuesOf(coll, idx, slot, v) then
        Continue;
      if not v.Live then
        Continue;
      bound := v.NextRep;
      if AIsNext then
        bound := v.NextRep
      else
        bound := v.LastRep;
      if bound <= 0 then
        Continue;
      if (first = 0) or (bound < first) then
        first := Round(bound);
      if (last = 0) or (bound > last) then
        last := Round(bound);
    end;
    if AIsMax then
      mid := last
    else
      mid := first;
    if AIsNext then
    begin
      if AIsMax then
        edit := NextRepMaxE
      else
        edit := NextRepMinE;
    end
    else
    begin
      if AIsMax then
        edit := LastRepMaxE
      else
        edit := LastRepMinE;
    end;
    if mid > 0 then
      edit.Text := FormatDateTime(EF_DATE_FMT, TDateTime(mid))
    else
      edit.Text := '';
    NoteStatus(Format('SetRepBound(%s,%s) -> %s', [sn, sx, edit.Text]));
  finally
    coll.Free;
  end;
end;

function TElementFilter.SpecFromControls(out ASpec: TFilterSpec): Boolean;
var
  buf: string;
  n: Integer;
  v: Double;

  procedure AddRange(const AName, ALo, AHi: string);
  var
    hasLo, hasHi: Boolean;
    loV, hiV: Double;
  begin
    hasLo := Trim(ALo) <> '';
    hasHi := Trim(AHi) <> '';
    if not (hasLo or hasHi) then
      Exit;
    if hasLo and (not TryStrToFloat(Trim(ALo), loV)) then
    begin
      { dates are allowed for the two repetition-date fields }
      if not ParseDateValue(ALo, loV) then
      begin
        FStatus := 'not a number: ' + ALo;
        buf := '';
        Exit;
      end;
    end;
    if hasHi and (not TryStrToFloat(Trim(AHi), hiV)) then
    begin
      if not ParseDateValue(AHi, hiV) then
      begin
        FStatus := 'not a number: ' + AHi;
        buf := '';
        Exit;
      end;
    end;
    if hasLo and hasHi then
      buf := buf + AName + '=' + FormatFloat('0.######', loV) + '..' +
        FormatFloat('0.######', hiV) + ';'
    else if hasLo then
      buf := buf + AName + '>=' + FormatFloat('0.######', loV) + ';'
    else
      buf := buf + AName + '<=' + FormatFloat('0.######', hiV) + ';';
  end;

var
  msg: string;
  typ, sta: string;
begin
  Result := False;
  ASpec := DefaultFilterSpec;
  buf := '';
  FStatus := '';

  if RepBox.Checked then
    AddRange('reps', RepMinE.Text, RepMaxE.Text);
  if LapBox.Checked then
    AddRange('lapses', LapMinE.Text, LapMaxE.Text);
  if IntBox.Checked then
    AddRange('interval', IntMinE.Text, IntMaxE.Text);
  if LastRepBox.Checked then
    AddRange('lastrep', LastRepMinE.Text, LastRepMaxE.Text);
  if NextRepBox.Checked then
    AddRange('nextrep', NextRepMinE.Text, NextRepMaxE.Text);
  if AFBox.Checked then
    AddRange('af', AFMinE.Text, AFMaxE.Text);
  if FIBox.Checked then
    AddRange('fi', FIMinE.Text, FIMaxE.Text);
  if OrdBox.Checked then
    AddRange('ordinal', OrdMinE.Text, OrdMaxE.Text);
  if UFBox.Checked then
    AddRange('uf', UFMinE.Text, UFMaxE.Text);
  if PostBox.Checked then
    AddRange('postpones', PostMinE.Text, PostMaxE.Text);
  if PriorityBox.Checked then
    AddRange('priority', PriorityMinE.Text, PriorityMaxE.Text);
  if FStatus <> '' then
  begin
    Result := False;
    Exit;
  end;

  { type: the radio group wins when it names something specific, otherwise the
    Item / Topic check boxes are used }
  typ := '';
  case RadioGroup1.ItemIndex of
    1: typ := 'types=topic;';
    2: typ := 'types=item;';
    3: typ := 'types=concept;';
  end;
  if typ = '' then
  begin
    if TopicBox.Checked then
      typ := typ + 'topic,';
    if ItemBox.Checked then
      typ := typ + 'item,';
    if typ <> '' then
      typ := 'types=' + Copy(typ, 1, Length(typ) - 1) + ';';
  end;
  buf := buf + typ;

  sta := '';
  if PendingBox.Checked then
    sta := sta + 'pending,';
  if MemorizedBox.Checked then
    sta := sta + 'memorized,';
  if DismissedBox.Checked then
    sta := sta + 'dismissed,';
  if TaskBox.Checked then
    sta := sta + 'task,';
  if sta <> '' then
    buf := buf + 'status=' + Copy(sta, 1, Length(sta) - 1) + ';';

  if not FilterSpecFromText(buf, ASpec, msg) then
  begin
    FStatus := 'filter not accepted: ' + msg + ' (spec: ' + buf + ')';
    Exit;
  end;
  ASpec.Name := FilterCombo.Text;
  Result := True;
  NoteStatus('spec: ' + FilterSpecToText(ASpec));
end;

procedure TElementFilter.ApplySpecToControls(const ASpec: TFilterSpec);
var
  msg: string;

  procedure Put(const AOn: Boolean; AEditLo, AEditHi: TEdit; const R: TFilterRange;
    const AIsDate: Boolean);
  begin
    AEditLo.Text := '';
    AEditHi.Text := '';
    if not AOn then
      Exit;
    if R.HasLo then
      if AIsDate and (R.Lo > 1000) then
        AEditLo.Text := FormatDateTime(EF_DATE_FMT, TDateTime(R.Lo))
      else
        AEditLo.Text := FormatFloat('0.######', R.Lo);
    if R.HasHi then
      if AIsDate and (R.Hi > 1000) then
        AEditHi.Text := FormatDateTime(EF_DATE_FMT, TDateTime(R.Hi))
      else
        AEditHi.Text := FormatFloat('0.######', R.Hi);
  end;

begin
  RepBox.Checked := ASpec.Ranges[ffReps].On;
  LapBox.Checked := ASpec.Ranges[ffLapses].On;
  IntBox.Checked := ASpec.Ranges[ffInterval].On;
  LastRepBox.Checked := ASpec.Ranges[ffLastRep].On;
  NextRepBox.Checked := ASpec.Ranges[ffNextRep].On;
  AFBox.Checked := ASpec.Ranges[ffAF].On;
  FIBox.Checked := ASpec.Ranges[ffFI].On;
  OrdBox.Checked := ASpec.Ranges[ffOrdinal].On;
  UFBox.Checked := ASpec.Ranges[ffUF].On;
  PostBox.Checked := ASpec.Ranges[ffPostpones].On;
  PriorityBox.Checked := ASpec.Ranges[ffPriority].On;

  Put(RepBox.Checked, RepMinE, RepMaxE, ASpec.Ranges[ffReps], False);
  Put(LapBox.Checked, LapMinE, LapMaxE, ASpec.Ranges[ffLapses], False);
  Put(IntBox.Checked, IntMinE, IntMaxE, ASpec.Ranges[ffInterval], False);
  Put(LastRepBox.Checked, LastRepMinE, LastRepMaxE, ASpec.Ranges[ffLastRep], True);
  Put(NextRepBox.Checked, NextRepMinE, NextRepMaxE, ASpec.Ranges[ffNextRep], True);
  Put(AFBox.Checked, AFMinE, AFMaxE, ASpec.Ranges[ffAF], False);
  Put(FIBox.Checked, FIMinE, FIMaxE, ASpec.Ranges[ffFI], False);
  Put(OrdBox.Checked, OrdMinE, OrdMaxE, ASpec.Ranges[ffOrdinal], False);
  Put(UFBox.Checked, UFMinE, UFMaxE, ASpec.Ranges[ffUF], False);
  Put(PostBox.Checked, PostMinE, PostMaxE, ASpec.Ranges[ffPostpones], False);
  Put(PriorityBox.Checked, PriorityMinE, PriorityMaxE, ASpec.Ranges[ffPriority], False);

  ItemBox.Checked := (ASpec.TypeMask and 2) <> 0;
  TopicBox.Checked := (ASpec.TypeMask and 1) <> 0;
  RadioGroup1.ItemIndex := 0;
  if (ASpec.TypeMask = 1) then
    RadioGroup1.ItemIndex := 1
  else if (ASpec.TypeMask = 2) then
    RadioGroup1.ItemIndex := 2
  else if (ASpec.TypeMask = 4) then
    RadioGroup1.ItemIndex := 3;
  PendingBox.Checked := (ASpec.StatusMask and 1) <> 0;
  MemorizedBox.Checked := (ASpec.StatusMask and 2) <> 0;
  DismissedBox.Checked := (ASpec.StatusMask and 4) <> 0;
  TaskBox.Checked := (ASpec.StatusMask and 8) <> 0;
  RadioGroup2.ItemIndex := 0;
  if ASpec.StatusMask = 1 then
    RadioGroup2.ItemIndex := 1
  else if ASpec.StatusMask = 2 then
    RadioGroup2.ItemIndex := 2
  else if ASpec.StatusMask = 4 then
    RadioGroup2.ItemIndex := 3
  else if ASpec.StatusMask = 8 then
    RadioGroup2.ItemIndex := 4;
  if ASpec.Name <> '' then
    FilterCombo.Text := ASpec.Name;
  UpdateEnables;
  msg := FilterSpecToText(ASpec);
  NoteStatus('loaded filter: ' + msg);
end;

function TElementFilter.RunFilterToFile(const AName: string;
  out AIds: TFilterIntArray; out APath, AMsg: string): Boolean;
var
  spec: TFilterSpec;
  eval, matched: Integer;
begin
  Result := False;
  AIds := nil;
  APath := '';
  AMsg := '';
  if not SpecFromControls(spec) then
  begin
    AMsg := FStatus;
    Exit;
  end;
  spec.Name := AName;
  if not FilterElementsInRoot(ResolveRoot, spec, AIds, eval, matched, AMsg) then
    Exit;
  Result := WriteSubsetFile(ResolveRoot, AName, AIds, APath, AMsg);
end;

procedure TElementFilter.AFBoxClick(Sender: TObject);
begin
  UpdateEnables;
  WiredAction(Sender, 'AFBoxClick');
end;

procedure TElementFilter.CancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
  WiredAction(Sender, 'CancelClick');
  Close;
end;

procedure TElementFilter.DeleteFilterBtnClick(Sender: TObject);
var
  ini: TIniFile;
  nm: string;
begin
  nm := Trim(FilterCombo.Text);
  if nm = '' then
  begin
    NoteStatus('DeleteFilter: no filter selected');
    if not ElementFilterQuiet then
      MessageDlg('Element filter', 'Select a saved filter first.', mtInformation, [mbOK], 0);
  end
  else
  begin
    ini := TIniFile.Create(SettingsFilePath);
    try
      ini.DeleteKey(EF_FILTER_INI_SECTION, 'Filter_' + nm);
      ini.WriteString(EF_FILTER_INI_SECTION, 'Deleted_' + nm,
        FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    finally
      ini.Free;
    end;
    NoteStatus('deleted saved filter "' + nm + '"');
    LoadFilterNames;
  end;
  WiredAction(Sender, 'DeleteFilterBtnClick');
end;

procedure TElementFilter.FIBoxClick(Sender: TObject);
begin
  UpdateEnables;
  WiredAction(Sender, 'FIBoxClick');
end;

procedure TElementFilter.FilterComboChange(Sender: TObject);
var
  nm, txt, msg: string;
  spec: TFilterSpec;
begin
  nm := Trim(FilterCombo.Text);
  if nm = '' then
  begin
    WiredAction(Sender, 'FilterComboChange');
    Exit;
  end;
  txt := SavedFilterText(nm);
  if txt = '' then
  begin
    NoteStatus('no saved filter named "' + nm + '"');
    WiredAction(Sender, 'FilterComboChange');
    Exit;
  end;
  if FilterSpecFromText(txt, spec, msg) then
  begin
    ApplySpecToControls(spec);
    NoteStatus('restored filter "' + nm + '": ' + txt);
  end
  else
    NoteStatus('saved filter "' + nm + '" is unreadable: ' + msg);
  WiredAction(Sender, 'FilterComboChange');
end;

procedure TElementFilter.FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
begin
  ACanClose := True;
end;

procedure TElementFilter.FormCreate(Sender: TObject);
begin
  RadioGroup1.Items.Clear;
  RadioGroup1.Items.Add('All types');
  RadioGroup1.Items.Add('Topic');
  RadioGroup1.Items.Add('Item');
  RadioGroup1.Items.Add('Concept');
  RadioGroup1.ItemIndex := 0;
  RadioGroup2.Items.Clear;
  RadioGroup2.Items.Add('Any status');
  RadioGroup2.Items.Add('Pending');
  RadioGroup2.Items.Add('Memorized');
  RadioGroup2.Items.Add('Dismissed');
  RadioGroup2.Items.Add('Task');
  RadioGroup2.ItemIndex := 0;
  UpdateEnables;
end;

procedure TElementFilter.FormShow(Sender: TObject);
begin
  LoadFilterNames;
  UpdateEnables;
  NoteStatus('shown; root="' + ResolveRoot + '"');
end;

procedure TElementFilter.IntBoxClick(Sender: TObject);
begin
  UpdateEnables;
  WiredAction(Sender, 'IntBoxClick');
end;

procedure TElementFilter.LapBoxClick(Sender: TObject);
begin
  UpdateEnables;
  WiredAction(Sender, 'LapBoxClick');
end;

procedure TElementFilter.LastRepBoxClick(Sender: TObject);
begin
  UpdateEnables;
  WiredAction(Sender, 'LastRepBoxClick');
end;

procedure TElementFilter.NextRepBoxClick(Sender: TObject);
begin
  UpdateEnables;
  WiredAction(Sender, 'NextRepBoxClick');
end;

procedure TElementFilter.OKClick(Sender: TObject);
var
  spec: TFilterSpec;
  ids: TFilterIntArray;
  eval, matched: Integer;
  path, msg, nm: string;
  i, shown: Integer;
  listing: string;
begin
  if not SpecFromControls(spec) then
  begin
    NoteStatus('OK rejected: ' + FStatus);
    if not ElementFilterQuiet then
      MessageDlg('Element filter', FStatus, mtWarning, [mbOK], 0);
    WiredAction(Sender, 'OKClick');
    Exit;
  end;
  nm := FilterName;
  spec.Name := nm;
  if not FilterElementsInRoot(ResolveRoot, spec, ids, eval, matched, msg) then
  begin
    NoteStatus('OK failed: ' + msg);
    if not ElementFilterQuiet then
      MessageDlg('Element filter', msg, mtError, [mbOK], 0);
    WiredAction(Sender, 'OKClick');
    Exit;
  end;
  if not WriteSubsetFile(ResolveRoot, nm, ids, path, msg) then
  begin
    NoteStatus('subset write failed: ' + msg);
    if not ElementFilterQuiet then
      MessageDlg('Element filter', msg, mtError, [mbOK], 0);
    WiredAction(Sender, 'OKClick');
    Exit;
  end;
  listing := '';
  shown := 0;
  for i := 0 to High(ids) do
  begin
    if shown >= 20 then
    begin
      listing := listing + '...';
      Break;
    end;
    if shown > 0 then
      listing := listing + ', ';
    listing := listing + IntToStr(ids[i]);
    Inc(shown);
  end;
  NoteStatus(Format('OK: evaluated=%d matched=%d subset=%s ids=[%s]',
    [eval, matched, path, listing]));
  if not ElementFilterQuiet then
    MessageDlg('Element filter',
      Format('%d of %d elements matched.' + LineEnding + LineEnding +
        'Subset written to:' + LineEnding + '%s' + LineEnding + LineEnding +
        'Element ids: %s', [matched, eval, path, listing]),
      mtInformation, [mbOK], 0);
  ModalResult := mrOk;
  WiredAction(Sender, 'OKClick');
  Close;
end;

procedure TElementFilter.OrdBoxClick(Sender: TObject);
begin
  UpdateEnables;
  WiredAction(Sender, 'OrdBoxClick');
end;

procedure TElementFilter.PostBoxClick(Sender: TObject);
begin
  UpdateEnables;
  WiredAction(Sender, 'PostBoxClick');
end;

procedure TElementFilter.PriorityBoxClick(Sender: TObject);
begin
  UpdateEnables;
  WiredAction(Sender, 'PriorityBoxClick');
end;

procedure TElementFilter.RepBoxClick(Sender: TObject);
begin
  UpdateEnables;
  WiredAction(Sender, 'RepBoxClick');
end;

procedure TElementFilter.SaveFilterBtnClick(Sender: TObject);
var
  spec: TFilterSpec;
  nm: string;
begin
  if not SpecFromControls(spec) then
  begin
    NoteStatus('SaveFilter rejected: ' + FStatus);
    if not ElementFilterQuiet then
      MessageDlg('Element filter', FStatus, mtWarning, [mbOK], 0);
    WiredAction(Sender, 'SaveFilterBtnClick');
    Exit;
  end;
  nm := Trim(FilterCombo.Text);
  if nm = '' then
  begin
    nm := 'filter';
    if not ElementFilterQuiet then
      if not InputQuery('Save filter', 'Filter name:', nm) then
      begin
        WiredAction(Sender, 'SaveFilterBtnClick');
        Exit;
      end;
  end;
  nm := CleanSubsetName(nm);
  spec.Name := nm;
  SaveFilterText(nm, FilterSpecToText(spec));
  FilterCombo.Text := nm;
  LoadFilterNames;
  NoteStatus('saved filter "' + nm + '": ' + FilterSpecToText(spec));
  WiredAction(Sender, 'SaveFilterBtnClick');
end;

procedure TElementFilter.SetMaxLastRepClick(Sender: TObject);
begin
  SetRepBound(False, True);
  WiredAction(Sender, 'SetMaxLastRepClick');
end;

procedure TElementFilter.SetMaxNextRepClick(Sender: TObject);
begin
  SetRepBound(True, True);
  WiredAction(Sender, 'SetMaxNextRepClick');
end;

procedure TElementFilter.SetMinLastRepClick(Sender: TObject);
begin
  SetRepBound(False, False);
  WiredAction(Sender, 'SetMinLastRepClick');
end;

procedure TElementFilter.SetMinNextRepClick(Sender: TObject);
begin
  SetRepBound(True, False);
  WiredAction(Sender, 'SetMinNextRepClick');
end;

procedure TElementFilter.UFBoxClick(Sender: TObject);
begin
  UpdateEnables;
  WiredAction(Sender, 'UFBoxClick');
end;

initialization
  if GetClass('TElementFilter') = nil then
    RegisterClass(TElementFilter);

end.
