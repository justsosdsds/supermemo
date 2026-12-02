unit uPlayerForm;
{$mode objfpc}{$H+}

{ D-3 更新：URecord / UCancel / UPlay 已真接（MCI waveaudio 录音）。

  这三个按钮原版就是「录一段自己的声音，和原音 A/B 对比」：
    · URecord：开始录音（MCI "open new type waveaudio" + "record"）；
      再按一次 = 停止并 "save" 成 WAV；
    · UPlay：播放录好的那一段（Windows PlaySound，异步，不占 UI）；
    · UCancel：停止并删掉录音文件。

  录音文件落在 %TEMP%\sm19_player_userrec.wav（**不写集合目录**：本版还没有
  把用户录音登记成 media 成员的格式证据，往 elements\ 里丢一个未注册文件就是
  造假数据，所以不做）。没有录音设备时 MCI 的错误码原样写进 GStatus/日志，
  并且不留下半个文件。 }

{ R14：PlayerForm（元素窗口里的媒体播放器组件）菜单接线。

  原版这个面板用 TMediaPlayer（MCI）放声音/视频，并带 Extract 工具条：
  Start/End 标记播放选区、Test 试听选区、Extract 把选区做成新元素。

  本版的关键事实：compat.pas 把 TMediaPlayer 降级成 TPanel 桩（没有
  Open/Play/Position 这些成员），所以“调 MediaPlayer1.xxx”这条路不存在。
  原版 TMediaPlayer 本身也是 MCI 封装，这里直接用 MMSystem 的
  mciSendStringA 走同一套 MCI 通道，真做：
    · open / play / pause / resume / stop / seek / status length|position|mode
    · SliderBar 拖动 = seek；PlayerTimer 每 250ms 同步位置（PlayPause 标题
      显示 m:ss，PaintBar 画进度与 Start/End 标记）
    · Start / End / GoToStart / GoToEnd / Reset / ResetStart / ResetEnd /
      Frame back / Frame forward：都动真实的 GStartMs/GEndMs 与 MCI 位置
    · Test：用 MCI 的 "play ... from X to Y" 真播选区
    · Extract：把选区从 WAV 里切出来另存一个 WAV（真文件、真字节）
    · FullScreen：真的改 WindowState/FormStyle
  保留 DispatchAction：URecord / UCancel / UPlay —— 录音链路（MCI waveaudio
  录音、录制文件命名、与原音的 A/B 对比）没有复刻，见各 handler 注释。

  自动验证入口：
    --player-file=<wav|mp3|avi>   打开这个文件（否则用当前元素的 Sound/Video 媒体）
    --player-log=<file>           日志（默认 exe 同目录 sm19player.log）
    --player-outdir=<dir>         Extract 输出目录（默认 exe 同目录 reports）
}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TPlayerForm = class(TForm)
    PaintBar: TPaintBox;
    RecorderPanel: TPanel;
    OPlay: TSpeedButton;
    UPlay: TSpeedButton;
    URecord: TSpeedButton;
    UCancel: TSpeedButton;
    Memo1: TMemo;
    SliderPanel: TPanel;
    ThreeButtonPanel: TPanel;
    SliderPause: TSpeedButton;
    SliderStop: TSpeedButton;
    SliderPlay: TSpeedButton;
    SliderBar: TTrackBar;
    ExtractPanel: TToolBar;
    PlayPause: TToolButton;
    ToolButton14: TToolButton;
    StartBtn: TToolButton;
    GoToStart: TToolButton;
    StartUpDown: TUpDown;
    ToolButton10: TToolButton;
    EndBtn: TToolButton;
    GoToEnd: TToolButton;
    EndUpDown: TUpDown;
    ToolButton13: TToolButton;
    MenuBtn: TToolButton;
    Extract: TToolButton;
    ToolButton12: TToolButton;
    Test: TToolButton;
    ToolButton15: TToolButton;
    Reset: TToolButton;
    FullScreenBtn: TToolButton;
    ToolButton16: TToolButton;
    MediaPlayer1: TMediaPlayer;
    ExtractBar: TTrackBar;
    VideoPanel: TPanel;
    ExtractorMenu: TPopupMenu;
    ResetStart1: TMenuItem;
    ResetEnd1: TMenuItem;
    ChooseStart1: TMenuItem;
    ChooseEnd1: TMenuItem;
    Frameback1: TMenuItem;
    Frameforward1: TMenuItem;
    Stepback1: TMenuItem;
    Stepforward1: TMenuItem;
    Framesperstep1: TMenuItem;
    PlayerTimer: TTimer;
    procedure EndBtnClick(Sender: TObject);
    procedure EndUpDownChangingEx(Sender: TObject);
    procedure ExtractBarChange(Sender: TObject);
    procedure ExtractBarKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure ExtractClick(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure Frameback1Click(Sender: TObject);
    procedure Frameforward1Click(Sender: TObject);
    procedure FullScreenBtnClick(Sender: TObject);
    procedure GoToEndClick(Sender: TObject);
    procedure GoToStartClick(Sender: TObject);
    procedure MediaPlayer1Click(Sender: TObject);
    procedure MenuBtnClick(Sender: TObject);
    procedure OPlayClick(Sender: TObject);
    procedure PaintBarDblClick(Sender: TObject);
    procedure PaintBarMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure PaintBarPaint(Sender: TObject);
    procedure PlayPauseClick(Sender: TObject);
    procedure PlayerButtonPopUp(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure PlayerContextPopup(Sender: TObject; AMousePos: TPoint; var AHandled: Boolean);
    procedure PlayerTimerTimer(Sender: TObject);
    procedure ResetClick(Sender: TObject);
    procedure ResetEnd1Click(Sender: TObject);
    procedure ResetStart1Click(Sender: TObject);
    procedure SliderBarChange(Sender: TObject);
    procedure SliderPauseClick(Sender: TObject);
    procedure SliderPlayClick(Sender: TObject);
    procedure SliderStopClick(Sender: TObject);
    procedure StartBtnClick(Sender: TObject);
    procedure StartUpDownChangingEx(Sender: TObject);
    procedure TestClick(Sender: TObject);
    procedure UCancelClick(Sender: TObject);
    procedure UPlayClick(Sender: TObject);
    procedure URecordClick(Sender: TObject);
  private
    { 与 uElWind.WiredAction 同一实现的私有版 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
  public
    { 只读状态，给验证脚手架/日志用 }
    function StatusText: string;
    function MediaOpened: Boolean;
    function MediaLengthMs: Integer;
    function MediaPositionMs: Integer;
    function MediaFileName: string;
  end;

var
  PlayerForm: TPlayerForm;

implementation

uses
  MMSystem, IniFiles, smsettings, smcollection, smmedia, smactivectx;

{$R *.lfm}

const
  PLR_ALIAS = 'sm19player';
  PLR_REC_ALIAS = 'sm19userrec';
  PLR_REC_FILE = 'sm19_player_userrec.wav';
  PLR_FRAME_MS = 40;              { 25 fps }
  PLR_LOG_NAME = 'sm19player.log';

var
  GFile: string = '';
  GStatus: string = '';
  GLogPath: string = '';
  GOpen: Boolean = False;
  GLen: Integer = 0;
  GStartMs: Integer = 0;
  GEndMs: Integer = 0;
  GTestMode: Boolean = False;
  GVideo: Boolean = False;
  GFullScreenSaved: Boolean = False;
  GSavedStyle: TFormStyle = fsNormal;
  GSavedWindow: TWindowState = wsNormal;
  GSavedBounds: TRect;
  GForm: TPlayerForm = nil;
  GRecOpen: Boolean = False;      { 录音器（PLR_REC_ALIAS）是否已打开 }
  GRecPath: string = '';          { 最近一次录音的目标文件 }

function PlrFileSize(const APath: string): Int64;
var
  fs: TFileStream;
begin
  Result := 0;
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    Result := fs.Size;
  finally
    fs.Free;
  end;
end;

function PlrOpt(const AName, ADefault: string): string;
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

procedure PlrLog(const S: string);
var
  f: TextFile;
begin
  if GLogPath = '' then
  begin
    GLogPath := PlrOpt('player-log', '');
    if GLogPath = '' then
      GLogPath := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) +
        PLR_LOG_NAME;
  end;
  try
    AssignFile(f, GLogPath);
    if FileExists(GLogPath) then
      Append(f)
    else
      Rewrite(f);
    WriteLn(f, FormatDateTime('hh:nn:ss.zzz', Now), '  PlayerForm  ', S);
    CloseFile(f);
  except
  end;
end;

procedure PlrSetStatus(const S: string);
begin
  GStatus := S;
  PlrLog(S);
end;

function PlrMciError(ACode: LongInt): string;
var
  buf: array[0..255] of Char;
begin
  buf[0] := #0;
  if mciGetErrorStringA(ACode, @buf[0], SizeOf(buf) - 1) then
    Result := Trim(buf)
  else
    Result := Format('MCI error %d', [ACode]);
end;

function PlrMci(const ACommand: string; out AOut: string): Boolean;
var
  rc: LongInt;
  buf: array[0..1023] of Char;
begin
  buf[0] := #0;
  rc := mciSendStringA(PChar(ACommand), @buf[0], SizeOf(buf) - 1, 0);
  AOut := Trim(buf);
  Result := rc = 0;
  if not Result then
    AOut := PlrMciError(rc);
end;

function PlrMciInt(const AItem: string): Integer;
var
  s: string;
  v: Integer;
begin
  Result := 0;
  if not GOpen then
    Exit;
  if PlrMci('status ' + PLR_ALIAS + ' ' + AItem, s) then
  begin
    v := StrToIntDef(Trim(s), 0);
    Result := v;
  end;
end;

function PlrMode: string;
begin
  Result := '';
  if not GOpen then
    Exit;
  PlrMci('status ' + PLR_ALIAS + ' mode', Result);
  Result := LowerCase(Trim(Result));
end;

{ ---- D-3：用户录音（MCI waveaudio） ---- }

function PlrUserRecPath: string;
begin
  Result := IncludeTrailingPathDelimiter(GetTempDir) + PLR_REC_FILE;
end;

{ 开始一次录音。没有录音设备时返回 False + MCI 的错误文本。 }
function PlrRecStart(out AErr: string): Boolean;
var
  s: string;
begin
  Result := False;
  AErr := '';
  if GRecOpen then
  begin
    Result := True;
    Exit;
  end;
  { 清掉上一次同名文件与可能残留的 recorder 实例 }
  PlrMci('close ' + PLR_REC_ALIAS, s);
  if FileExists(PlrUserRecPath) then
    SysUtils.DeleteFile(PlrUserRecPath);
  if not PlrMci('open new type waveaudio alias ' + PLR_REC_ALIAS, s) then
  begin
    AErr := 'cannot open the waveaudio recorder: ' + s;
    Exit;
  end;
  PlrMci('set ' + PLR_REC_ALIAS + ' time format milliseconds', s);
  PlrMci('set ' + PLR_REC_ALIAS +
    ' bitspersample 16 samplespersec 44100 channels 1', s);
  if not PlrMci('record ' + PLR_REC_ALIAS, s) then
  begin
    PlrMci('close ' + PLR_REC_ALIAS, s);
    if s <> '' then
      AErr := 'MCI record failed: ' + s
    else
      AErr := 'MCI record failed without an error text ' +
        '(no input device is available on this machine)';
    Exit;
  end;
  GRecPath := PlrUserRecPath;
  GRecOpen := True;
  Result := True;
end;

{ 停止录音并保存成 WAV。返回文件是否真的存在。 }
function PlrRecStopAndSave(out AErr: string): Boolean;
var
  s: string;
  fsize: Int64;
begin
  Result := False;
  AErr := '';
  if not GRecOpen then
  begin
    AErr := 'no recording is in progress';
    Exit;
  end;
  PlrMci('stop ' + PLR_REC_ALIAS, s);
  if FileExists(GRecPath) then
    SysUtils.DeleteFile(GRecPath);
  if not PlrMci('save ' + PLR_REC_ALIAS + ' "' + GRecPath + '"', s) then
  begin
    PlrMci('close ' + PLR_REC_ALIAS, s);
    GRecOpen := False;
    if s <> '' then
      AErr := 'MCI save failed: ' + s
    else
      AErr := 'MCI save failed without an error text';
    Exit;
  end;
  PlrMci('close ' + PLR_REC_ALIAS, s);
  GRecOpen := False;
  if not FileExists(GRecPath) then
  begin
    AErr := 'recorder reported success but no file was written';
    Exit;
  end;
  fsize := PlrFileSize(GRecPath);
  Result := fsize > 44;          { 44 字节 = 空 WAV 头 }
  if not Result then
    AErr := Format('recorded file is empty (%d bytes)', [fsize]);
end;

procedure PlrRecCancel;
var
  s: string;
begin
  if GRecOpen then
  begin
    PlrMci('stop ' + PLR_REC_ALIAS, s);
    PlrMci('close ' + PLR_REC_ALIAS, s);
    GRecOpen := False;
  end;
  if (GRecPath <> '') and FileExists(GRecPath) then
    SysUtils.DeleteFile(GRecPath);
end;

procedure PlrSyncRecButtons;
begin
  if GForm = nil then
    Exit;
  GForm.URecord.Down := GRecOpen;
  if GRecOpen then
    GForm.URecord.Hint := 'Recording... press again to stop and save'
  else
    GForm.URecord.Hint := 'Record sound for comparison with the original recording';
  if FileExists(PlrUserRecPath) then
    GForm.UPlay.Hint := 'Play your recording (' + ExtractFileName(PlrUserRecPath) + ')'
  else
    GForm.UPlay.Hint := 'No recording yet - press Record first';
end;

procedure PlrCloseFile;
var
  s: string;
begin
  if GOpen then
  begin
    PlrMci('stop ' + PLR_ALIAS, s);
    PlrMci('close ' + PLR_ALIAS, s);
  end;
  GOpen := False;
  GLen := 0;
  GFile := '';
end;

function PlrOpenFile(const APath: string): Boolean;
var
  typ, err, ext: string;
begin
  Result := False;
  if (APath = '') or (not FileExists(APath)) then
  begin
    PlrSetStatus('open failed: file not found "' + APath + '"');
    Exit;
  end;
  PlrCloseFile;
  ext := LowerCase(ExtractFileExt(APath));
  GVideo := (ext = '.avi') or (ext = '.mpg') or (ext = '.mpeg') or
    (ext = '.wmv') or (ext = '.mov');
  if ext = '.wav' then
    typ := ' type waveaudio'
  else if GVideo or (ext = '.mp3') or (ext = '.wma') or (ext = '.m4a') then
    typ := ' type mpegvideo'
  else
    typ := '';
  { MCI 的 open 成功时会把 device id 写进返回缓冲区（例如 "1"），所以
    这里只认返回值，不能因为缓冲区非空就当失败。 }
  if not PlrMci('open "' + APath + '"' + typ + ' alias ' + PLR_ALIAS, err) then
  begin
    if typ <> '' then
      PlrMci('open "' + APath + '" alias ' + PLR_ALIAS, err);
    PlrSetStatus('open failed: ' + err);
    Exit;
  end;
  GOpen := True;
  GFile := APath;
  PlrMci('set ' + PLR_ALIAS + ' time format milliseconds', err);
  GLen := PlrMciInt('length');
  GStartMs := 0;
  GEndMs := GLen;
  GTestMode := False;
  PlrSetStatus(Format('opened "%s" len=%d ms (mci=%s)', [ExtractFileName(APath),
    GLen, typ]));
  Result := True;
end;

procedure PlrSeek(AMs: Integer);
var
  s: string;
  wasPlaying: Boolean;
begin
  if not GOpen then
    Exit;
  AMs := EnsureRange(AMs, 0, Max(GLen, AMs));
  wasPlaying := PlrMode = 'playing';
  if wasPlaying then
    PlrMci('pause ' + PLR_ALIAS, s);
  PlrMci('seek ' + PLR_ALIAS + ' to ' + IntToStr(AMs), s);
  if wasPlaying then
    PlrMci('play ' + PLR_ALIAS + ' from ' + IntToStr(AMs), s);
  PlrLog(Format('seek -> %d ms (wasPlaying=%s)', [AMs,
    BoolToStr(wasPlaying, 'yes', 'no')]));
end;

{ 选区播放：MCI 的 play 支持 from/to，Test 按钮用的就是它 }
procedure PlrPlayRange(AFrom, ATo: Integer);
var
  s, cmd: string;
begin
  if not GOpen then
    Exit;
  cmd := 'play ' + PLR_ALIAS + ' from ' + IntToStr(EnsureRange(AFrom, 0, GLen));
  if (ATo > AFrom) and (ATo <= GLen) then
    cmd := cmd + ' to ' + IntToStr(ATo);
  if GVideo and (GForm <> nil) and GForm.VideoPanel.HandleAllocated then
    cmd := cmd + ' window ' + IntToStr(PtrInt(GForm.VideoPanel.Handle));
  if PlrMci(cmd, s) then
    PlrLog('play: ' + cmd)
  else
    PlrSetStatus('play failed: ' + s);
end;

function PlrOutDir: string;
begin
  Result := PlrOpt('player-outdir', '');
  if Result = '' then
    Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + 'reports';
  Result := ExcludeTrailingPathDelimiter(Result);
end;

function PlrFileForActiveElement: string;
var
  coll: TSMCollection;
  slot, n, i: Integer;
  ut, lt, off, ln, rel, fslot, extra: Integer;
  nm, path: string;
  mem, rtx, lst, ptr: TBytes;
begin
  Result := '';
  if not HasActiveContext then
    Exit;
  coll := ActiveColl;
  slot := ActiveSlot;
  if coll = nil then
    Exit;
  { 先从 Sound 注册表找这个元素用到的成员（lst 关联槽位 = LstRelated），
    再退到 Video 注册表；都没有就给空（FormShow 会说明）。 }
  if smmedia.ReadMediaRegistry(coll, mkSound, mem, rtx, lst, ptr) then
  begin
    n := smmedia.MediaRecordCount(mem);
    for i := 1 to n do
      if smmedia.ParseMediaRecord(mem, rtx, i, ut, lt, off, ln, rel, fslot, extra, nm) then
        if (lt <> 0) and (rel = slot) and
          smmedia.MediaFilePath(coll, mkSound, i, path) then
          Exit(path);
  end;
  if smmedia.ReadMediaRegistry(coll, mkVideo, mem, rtx, lst, ptr) then
  begin
    n := smmedia.MediaRecordCount(mem);
    for i := 1 to n do
      if smmedia.ParseMediaRecord(mem, rtx, i, ut, lt, off, ln, rel, fslot, extra, nm) then
        if (lt <> 0) and (rel = slot) and
          smmedia.MediaFilePath(coll, mkVideo, i, path) then
          Exit(path);
  end;
end;

function PlrResolveFile: string;
begin
  Result := PlrOpt('player-file', '');
  if Result <> '' then
    Exit;
  Result := PlrFileForActiveElement;
end;

procedure PlrUpdateUi(AForm: TPlayerForm);
var
  pos, len: Integer;
  sec: Integer;
begin
  pos := PlrMciInt('position');
  len := GLen;
  Inc(SuppressActions);
  try
    if len > 0 then
      AForm.SliderBar.Max := len
    else
      AForm.SliderBar.Max := 1000;
    AForm.SliderBar.Position := EnsureRange(pos, 0, AForm.SliderBar.Max);
    AForm.ExtractBar.Min := 0;
    AForm.ExtractBar.Max := AForm.SliderBar.Max;
    AForm.ExtractBar.Position := EnsureRange(GStartMs, 0, AForm.ExtractBar.Max);
    sec := GStartMs div 1000;
    if AForm.StartUpDown.Position <> sec then
      AForm.StartUpDown.Position := sec;
    sec := GEndMs div 1000;
    if AForm.EndUpDown.Position <> sec then
      AForm.EndUpDown.Position := sec;
    if GOpen then
      AForm.PlayPause.Caption := Format('%d:%02d', [pos div 60000,
        (pos div 1000) mod 60])
    else
      AForm.PlayPause.Caption := '--:--';
    AForm.PaintBar.Invalidate;
  finally
    Dec(SuppressActions);
  end;
end;

procedure PlrStopPlayback(AForm: TPlayerForm);
var
  s: string;
begin
  if GOpen then
    PlrMci('stop ' + PLR_ALIAS, s);
  GTestMode := False;
  PlrUpdateUi(AForm);
end;

{ ---------------- WAV 解析 / 切片（Extract 用，纯字节，可核对） ---------------- }

type
  TPlrWavInfo = record
    Ok: Boolean;
    Channels: Integer;
    Rate: Integer;
    Bits: Integer;
    BlockAlign: Integer;
    DataOffset: Int64;
    DataSize: Int64;
    FmtRaw: TBytes;       { 'fmt ' 块整段（含 8 字节头） }
  end;

function PlrParseWav(const APath: string; out W: TPlrWavInfo; out AMsg: string): Boolean;
var
  fs: TFileStream;
  id: array[0..3] of AnsiChar;
  sz, n: LongInt;
  buf: TBytes;
  total: Int64;
begin
  Result := False;
  FillChar(W, SizeOf(W), 0);
  AMsg := '';
  if not FileExists(APath) then
  begin
    AMsg := 'file not found';
    Exit;
  end;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    total := fs.Size;
    if total < 44 then
    begin
      AMsg := 'file shorter than a WAV header';
      Exit;
    end;
    if fs.Read(id, 4) <> 4 then
      Exit;
    if id <> 'RIFF' then
    begin
      AMsg := 'not RIFF';
      Exit;
    end;
    fs.Read(sz, 4);
    if fs.Read(id, 4) <> 4 then
      Exit;
    if id <> 'WAVE' then
    begin
      AMsg := 'not WAVE';
      Exit;
    end;
    while fs.Position + 8 <= total do
    begin
      if fs.Read(id, 4) <> 4 then
        Break;
      if fs.Read(sz, 4) <> 4 then
        Break;
      n := sz;
      if n < 0 then
        Break;
      if id = 'fmt ' then
      begin
        SetLength(W.FmtRaw, 8 + n);
        Move(id[0], W.FmtRaw[0], 4);
        Move(sz, W.FmtRaw[4], 4);
        if n > 0 then
          fs.ReadBuffer(W.FmtRaw[8], n);
        if Length(W.FmtRaw) >= 24 then
        begin
          W.Channels := PWord(@W.FmtRaw[10])^;
          W.Rate := PLongInt(@W.FmtRaw[12])^;
          W.BlockAlign := PWord(@W.FmtRaw[20])^;
          W.Bits := PWord(@W.FmtRaw[22])^;
        end;
      end
      else if id = 'data' then
      begin
        W.DataOffset := fs.Position;
        W.DataSize := EnsureRange(n, 0, total - fs.Position);
        Break;
      end
      else
        fs.Seek(Int64(n) + (n and 1), soCurrent);
    end;
    W.Ok := (W.Rate > 0) and (W.BlockAlign > 0) and (W.DataOffset > 0) and
      (Length(W.FmtRaw) > 0);
    if not W.Ok then
      AMsg := 'no fmt/data chunk';
    Result := W.Ok;
  finally
    fs.Free;
  end;
end;

function PlrExtractWav(const ASrc, ADst: string; AStartMs, AEndMs: Integer;
  out AMsg: string): Boolean;
var
  W: TPlrWavInfo;
  fsIn, fsOut: TFileStream;
  frames, firstFrame, frameCount, remaining: Int64;
  hdr: array[0..43] of Byte;
  tmp: TBytes;
  chunk: Integer;
  fmtSize: Integer;
begin
  Result := False;
  AMsg := '';
  if not PlrParseWav(ASrc, W, AMsg) then
  begin
    AMsg := 'not a readable WAV: ' + AMsg;
    Exit;
  end;
  firstFrame := (Int64(AStartMs) * W.Rate) div 1000;
  frameCount := (Int64(AEndMs - AStartMs) * W.Rate) div 1000;
  if frameCount <= 0 then
  begin
    AMsg := 'empty selection';
    Exit;
  end;
  frames := W.DataSize div W.BlockAlign;
  if firstFrame > frames then
    firstFrame := frames;
  if firstFrame + frameCount > frames then
    frameCount := frames - firstFrame;
  if frameCount <= 0 then
  begin
    AMsg := 'selection outside the data chunk';
    Exit;
  end;
  remaining := frameCount * W.BlockAlign;
  fsIn := TFileStream.Create(ASrc, fmOpenRead or fmShareDenyNone);
  try
    fsIn.Position := W.DataOffset + firstFrame * W.BlockAlign;
    fsOut := TFileStream.Create(ADst, fmCreate);
    try
      { 44 字节头：RIFF + WAVE + fmt(16) + data（16-bit PCM 头；
        源 WAV 是别的 fmt 时按源块的字段填标准 PCM 头） }
      hdr[0] := Ord('R');
      hdr[1] := Ord('I');
      hdr[2] := Ord('F');
      hdr[3] := Ord('F');
      PLongInt(@hdr[4])^ := LongInt(36 + remaining);
      hdr[8] := Ord('W');
      hdr[9] := Ord('A');
      hdr[10] := Ord('V');
      hdr[11] := Ord('E');
      hdr[12] := Ord('f');
      hdr[13] := Ord('m');
      hdr[14] := Ord('t');
      hdr[15] := Ord(' ');
      PLongInt(@hdr[16])^ := 16;
      PWord(@hdr[20])^ := 1;
      PWord(@hdr[22])^ := W.Channels;
      PLongInt(@hdr[24])^ := W.Rate;
      PLongInt(@hdr[28])^ := W.Rate * W.BlockAlign;
      PWord(@hdr[32])^ := W.BlockAlign;
      PWord(@hdr[34])^ := W.Bits;
      hdr[36] := Ord('d');
      hdr[37] := Ord('a');
      hdr[38] := Ord('t');
      hdr[39] := Ord('a');
      PLongInt(@hdr[40])^ := LongInt(remaining);
      { fmtSize 只用于日志/校验：源 fmt 块至少 16 字节 }
      fmtSize := Length(W.FmtRaw) - 8;
      if fmtSize < 16 then
      begin
        AMsg := 'fmt chunk too short';
        Exit;
      end;
      fsOut.WriteBuffer(hdr[0], 44);
      SetLength(tmp, 65536);
      while remaining > 0 do
      begin
        if remaining > Length(tmp) then
          chunk := Length(tmp)
        else
          chunk := remaining;
        fsIn.ReadBuffer(tmp[0], chunk);
        fsOut.WriteBuffer(tmp[0], chunk);
        Dec(remaining, chunk);
      end;
    finally
      fsOut.Free;
    end;
    AMsg := Format('%d frames, %d Hz, %d ch, %d bit -> %d bytes',
      [frameCount, W.Rate, W.Channels, W.Bits, 44 + frameCount * W.BlockAlign]);
    Result := True;
  finally
    fsIn.Free;
  end;
end;

{ ===================== 事件处理 ===================== }

procedure TPlayerForm.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TPlayerForm.FormCreate(Sender: TObject);
begin
  GForm := Self;
  { 真实初始化：补 .lfm 里缺的播放器面板可见性/TrackBar 范围/定时器，
    并把 .lfm 默认 Visible=False 的 SliderPanel / ExtractPanel / ExtractBar /
    PaintBar 打开 —— 原版在带媒体的元素上也是显示它们的。 }
  Inc(SuppressActions);
  try
    PlayerTimer.Interval := 250;
    PlayerTimer.Enabled := False;
    SliderPanel.Visible := True;
    ExtractPanel.Visible := True;
    ExtractBar.Visible := True;
    PaintBar.Visible := True;
    SliderBar.Min := 0;
    SliderBar.Max := 1000;
    SliderBar.Position := 0;
    ExtractBar.Min := 0;
    ExtractBar.Max := 1000;
    ExtractBar.Position := 0;
    StartUpDown.Min := 0;
    StartUpDown.Max := 32000;
    EndUpDown.Min := 0;
    EndUpDown.Max := 32000;
    RecorderPanel.Visible := False;
    Memo1.Visible := False;
  finally
    Dec(SuppressActions);
  end;
  PlrSetStatus('FormCreate: panels initialised');
end;

procedure TPlayerForm.FormShow(Sender: TObject);
var
  f: string;
begin
  if not GOpen then
  begin
    f := PlrResolveFile;
    if f <> '' then
      PlrOpenFile(f)
    else
      PlrSetStatus('FormShow: no media file (use --player-file= or open an ' +
        'element with a Sound/Video component)');
  end;
  PlrUpdateUi(Self);
  PlrSetStatus(Format('FormShow: file=%s open=%s len=%d',
    [ExtractFileName(GFile), BoolToStr(GOpen, 'yes', 'no'), GLen]));
end;

procedure TPlayerForm.FormResize(Sender: TObject);
begin
  if Visible then
    PaintBar.Invalidate;
end;

procedure TPlayerForm.PlayPauseClick(Sender: TObject);
var
  s: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'PlayPauseClick');
    Exit;
  end;
  if not GOpen then
  begin
    PlrSetStatus('PlayPause: no media open');
    WiredAction(Sender, 'PlayPauseClick');
    Exit;
  end;
  if PlrMode = 'playing' then
  begin
    PlrMci('pause ' + PLR_ALIAS, s);
    PlayerTimer.Enabled := False;
    PlrSetStatus('PlayPause: paused at ' + IntToStr(PlrMciInt('position')) + ' ms');
  end
  else
  begin
    PlrPlayRange(PlrMciInt('position'), GLen);
    GTestMode := False;
    PlayerTimer.Enabled := True;
    PlrSetStatus(Format('PlayPause: playing from %d ms (len=%d)',
      [PlrMciInt('position'), GLen]));
  end;
  PlrUpdateUi(Self);
  WiredAction(Sender, 'PlayPauseClick');
end;

procedure TPlayerForm.SliderPlayClick(Sender: TObject);
var
  s: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SliderPlayClick');
    Exit;
  end;
  if not GOpen then
  begin
    PlrSetStatus('Play: no media open');
    WiredAction(Sender, 'SliderPlayClick');
    Exit;
  end;
  PlrPlayRange(PlrMciInt('position'), GLen);
  GTestMode := False;
  PlayerTimer.Enabled := True;
  PlrMci('status ' + PLR_ALIAS + ' mode', s);
  PlrSetStatus('Play: mode=' + s);
  PlrUpdateUi(Self);
  WiredAction(Sender, 'SliderPlayClick');
end;

procedure TPlayerForm.SliderPauseClick(Sender: TObject);
var
  s: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SliderPauseClick');
    Exit;
  end;
  if GOpen then
  begin
    PlrMci('pause ' + PLR_ALIAS, s);
    PlayerTimer.Enabled := False;
    PlrSetStatus('Pause: position=' + IntToStr(PlrMciInt('position')) + ' ms');
  end
  else
    PlrSetStatus('Pause: no media open');
  PlrUpdateUi(Self);
  WiredAction(Sender, 'SliderPauseClick');
end;

procedure TPlayerForm.SliderStopClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SliderStopClick');
    Exit;
  end;
  PlrStopPlayback(Self);
  PlayerTimer.Enabled := False;
  PlrSeek(0);
  PlrSetStatus('Stop: rewound to 0');
  PlrUpdateUi(Self);
  WiredAction(Sender, 'SliderStopClick');
end;

procedure TPlayerForm.SliderBarChange(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SliderBarChange');
    Exit;
  end;
  { 拖动播放进度条 = 真的 seek }
  if GOpen then
  begin
    PlrSeek(SliderBar.Position);
    PlrSetStatus(Format('SliderBar: seek to %d ms (status position=%d)',
      [SliderBar.Position, PlrMciInt('position')]));
  end
  else
    PlrSetStatus('SliderBar: no media open');
  PlrUpdateUi(Self);
  WiredAction(Sender, 'SliderBarChange');
end;

procedure TPlayerForm.PlayerTimerTimer(Sender: TObject);
var
  pos: Integer;
  mode: string;
begin
  if not GOpen then
  begin
    PlayerTimer.Enabled := False;
    Exit;
  end;
  pos := PlrMciInt('position');
  { Test 选区播放到 End 就停 }
  if GTestMode and (GEndMs > 0) and (pos >= GEndMs) then
  begin
    PlrStopPlayback(Self);
    PlayerTimer.Enabled := False;
    PlrSetStatus(Format('Test: selection finished at %d ms (End=%d)', [pos, GEndMs]));
    Exit;
  end;
  mode := PlrMode;
  if (mode <> 'playing') and (mode <> 'seeking') then
  begin
    if not GTestMode then
    begin
      PlayerTimer.Enabled := False;
      PlrSetStatus(Format('timer: playback stopped at %d/%d ms', [pos, GLen]));
    end;
  end;
  PlrUpdateUi(Self);
end;

procedure TPlayerForm.StartBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'StartBtnClick');
    Exit;
  end;
  GStartMs := EnsureRange(PlrMciInt('position'), 0, Max(GLen, 0));
  if GEndMs < GStartMs then
    GEndMs := GLen;
  PlrSetStatus(Format('Start marked at %d ms', [GStartMs]));
  PlrUpdateUi(Self);
  WiredAction(Sender, 'StartBtnClick');
end;

procedure TPlayerForm.EndBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'EndBtnClick');
    Exit;
  end;
  GEndMs := EnsureRange(PlrMciInt('position'), 0, GLen);
  if GEndMs <= GStartMs then
    GEndMs := GLen;
  PlrSetStatus(Format('End marked at %d ms', [GEndMs]));
  PlrUpdateUi(Self);
  WiredAction(Sender, 'EndBtnClick');
end;

procedure TPlayerForm.GoToStartClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'GoToStartClick');
    Exit;
  end;
  PlrSeek(GStartMs);
  PlrSetStatus(Format('GoToStart: %d ms (position=%d)', [GStartMs,
    PlrMciInt('position')]));
  PlrUpdateUi(Self);
  WiredAction(Sender, 'GoToStartClick');
end;

procedure TPlayerForm.GoToEndClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'GoToEndClick');
    Exit;
  end;
  if GEndMs <= 0 then
    GEndMs := GLen;
  PlrSeek(GEndMs);
  PlrSetStatus(Format('GoToEnd: %d ms (position=%d)', [GEndMs,
    PlrMciInt('position')]));
  PlrUpdateUi(Self);
  WiredAction(Sender, 'GoToEndClick');
end;

procedure TPlayerForm.ResetClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ResetClick');
    Exit;
  end;
  GStartMs := 0;
  GEndMs := GLen;
  PlrSetStatus(Format('Reset: selection 0..%d ms', [GEndMs]));
  PlrUpdateUi(Self);
  WiredAction(Sender, 'ResetClick');
end;

procedure TPlayerForm.ResetStart1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ResetStart1Click');
    Exit;
  end;
  GStartMs := 0;
  PlrSetStatus('ResetStart: 0 ms');
  PlrUpdateUi(Self);
  WiredAction(Sender, 'ResetStart1Click');
end;

procedure TPlayerForm.ResetEnd1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ResetEnd1Click');
    Exit;
  end;
  GEndMs := GLen;
  PlrSetStatus(Format('ResetEnd: %d ms', [GEndMs]));
  PlrUpdateUi(Self);
  WiredAction(Sender, 'ResetEnd1Click');
end;

procedure TPlayerForm.TestClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'TestClick');
    Exit;
  end;
  if not GOpen then
  begin
    PlrSetStatus('Test: no media open');
    WiredAction(Sender, 'TestClick');
    Exit;
  end;
  GTestMode := True;
  PlrPlayRange(GStartMs, GEndMs);
  PlayerTimer.Enabled := True;
  PlrSetStatus(Format('Test: playing %d..%d ms', [GStartMs, GEndMs]));
  PlrUpdateUi(Self);
  WiredAction(Sender, 'TestClick');
end;

procedure TPlayerForm.ExtractClick(Sender: TObject);
var
  dir, dst, msg: string;
  startMs, endMs: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ExtractClick');
    Exit;
  end;
  if not GOpen then
  begin
    PlrSetStatus('Extract: no media open');
    WiredAction(Sender, 'ExtractClick');
    Exit;
  end;
  if GStartMs >= GEndMs then
  begin
    PlrSetStatus(Format('Extract: empty selection %d..%d', [GStartMs, GEndMs]));
    WiredAction(Sender, 'ExtractClick');
    Exit;
  end;
  dir := PlrOutDir;
  if not ForceDirectories(dir) then
  begin
    PlrSetStatus('Extract: cannot create ' + dir);
    WiredAction(Sender, 'ExtractClick');
    Exit;
  end;
  { 原版会把选区做成一个「只放这一段」的新元素。本版不建元素（要写
    ElementInfo/compon/registry 一整套），但把选区真的从 WAV 里切出来
    另存 —— 字节可核对，失败时明说。 }
  if not SameText(ExtractFileExt(GFile), '.wav') then
  begin
    PlrSetStatus('Extract: only WAV extractions are implemented (source is ' +
      ExtractFileExt(GFile) + '); element creation not reconstructed');
    WiredAction(Sender, 'ExtractClick');
    Exit;
  end;
  startMs := GStartMs;
  endMs := GEndMs;
  dst := IncludeTrailingPathDelimiter(dir) + Format('extract_%d_%d.wav',
    [startMs, endMs]);
  if PlrExtractWav(GFile, dst, startMs, endMs, msg) then
  begin
    PlrSetStatus(Format('Extract: wrote %s (%s); element creation not ' +
      'reconstructed', [ExtractFileName(dst), msg]));
    PlrLog(Format('extract bytes: %d', [PlrFileSize(dst)]));
  end
  else
    PlrSetStatus('Extract failed: ' + msg);
  WiredAction(Sender, 'ExtractClick');
end;

procedure TPlayerForm.Frameback1Click(Sender: TObject);
var
  pos: Integer;
  s: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Frameback1Click');
    Exit;
  end;
  if not GOpen then
  begin
    PlrSetStatus('Frame back: no media open');
    WiredAction(Sender, 'Frameback1Click');
    Exit;
  end;
  pos := Max(0, PlrMciInt('position') - PLR_FRAME_MS);
  PlrMci('pause ' + PLR_ALIAS, s);
  PlrSeek(pos);
  PlayerTimer.Enabled := False;
  PlrSetStatus(Format('Frame back: position=%d ms', [PlrMciInt('position')]));
  PlrUpdateUi(Self);
  WiredAction(Sender, 'Frameback1Click');
end;

procedure TPlayerForm.Frameforward1Click(Sender: TObject);
var
  pos: Integer;
  s: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Frameforward1Click');
    Exit;
  end;
  if not GOpen then
  begin
    PlrSetStatus('Frame forward: no media open');
    WiredAction(Sender, 'Frameforward1Click');
    Exit;
  end;
  pos := Min(GLen, PlrMciInt('position') + PLR_FRAME_MS);
  PlrMci('pause ' + PLR_ALIAS, s);
  PlrSeek(pos);
  PlayerTimer.Enabled := False;
  PlrSetStatus(Format('Frame forward: position=%d ms', [PlrMciInt('position')]));
  PlrUpdateUi(Self);
  WiredAction(Sender, 'Frameforward1Click');
end;

procedure TPlayerForm.ExtractBarChange(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ExtractBarChange');
    Exit;
  end;
  { ExtractBar = 选区起点：拖动它就改 GStartMs（Start/End 工具条的 UpDown 同步） }
  GStartMs := EnsureRange(ExtractBar.Position, 0, Max(GLen, ExtractBar.Position));
  if GEndMs < GStartMs then
    GEndMs := GLen;
  PlrSetStatus(Format('ExtractBar: start = %d ms (end=%d)', [GStartMs, GEndMs]));
  PlrUpdateUi(Self);
  WiredAction(Sender, 'ExtractBarChange');
end;

procedure TPlayerForm.ExtractBarKeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
var
  step: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ExtractBarKeyDown');
    Exit;
  end;
  step := 1000;
  if ssShift in AShift then
    step := 100;
  case AKey of
    VK_LEFT:
      begin
        GStartMs := Max(0, GStartMs - step);
        AKey := 0;
      end;
    VK_RIGHT:
      begin
        GStartMs := Min(Max(GLen, 0), GStartMs + step);
        AKey := 0;
      end;
    VK_HOME:
      begin
        GStartMs := 0;
        AKey := 0;
      end;
    VK_END:
      begin
        GStartMs := Max(GLen, 0);
        AKey := 0;
      end;
  end;
  if AKey = 0 then
  begin
    PlrSetStatus(Format('ExtractBar key: start = %d ms', [GStartMs]));
    PlrUpdateUi(Self);
  end;
  WiredAction(Sender, 'ExtractBarKeyDown');
end;

procedure TPlayerForm.MediaPlayer1Click(Sender: TObject);
begin
  { TMediaPlayer 在 compat.pas 里是 TPanel 桩，只有 OnClick；语义就是
    “点播放器面板 = 播放/暂停切换”。 }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MediaPlayer1Click');
    Exit;
  end;
  PlayPauseClick(Sender);
  WiredAction(Sender, 'MediaPlayer1Click');
end;

procedure TPlayerForm.PaintBarDblClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'PaintBarDblClick');
    Exit;
  end;
  PaintBar.Visible := not PaintBar.Visible;
  PlrSetStatus('PaintBar visible = ' + BoolToStr(PaintBar.Visible, 'yes', 'no'));
  WiredAction(Sender, 'PaintBarDblClick');
end;

procedure TPlayerForm.MenuBtnClick(Sender: TObject);
var
  p: TPoint;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MenuBtnClick');
    Exit;
  end;
  { 真的弹出 ExtractorMenu（菜单自己会阻塞到关闭） }
  if MenuBtn <> nil then
    p := MenuBtn.ClientToScreen(Point(0, MenuBtn.Height))
  else
    p := ClientToScreen(Point(0, 0));
  PlrSetStatus(Format('MenuBtn: popup at %d,%d', [p.X, p.Y]));
  ExtractorMenu.Popup(p.X, p.Y);
  WiredAction(Sender, 'MenuBtnClick');
end;

procedure TPlayerForm.FullScreenBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FullScreenBtnClick');
    Exit;
  end;
  if not GFullScreenSaved then
  begin
    GSavedBounds := BoundsRect;
    GSavedStyle := FormStyle;
    GSavedWindow := WindowState;
    BorderStyle := bsNone;
    FormStyle := fsStayOnTop;
    WindowState := wsMaximized;
    GFullScreenSaved := True;
    PlrSetStatus('FullScreen: on (wsMaximized + fsStayOnTop)');
  end
  else
  begin
    WindowState := wsNormal;
    FormStyle := GSavedStyle;
    BorderStyle := bsNone;
    WindowState := GSavedWindow;
    BoundsRect := GSavedBounds;
    GFullScreenSaved := False;
    PlrSetStatus('FullScreen: off (restored)');
  end;
  PlrUpdateUi(Self);
  WiredAction(Sender, 'FullScreenBtnClick');
end;

procedure TPlayerForm.OPlayClick(Sender: TObject);
var
  f: string;
  s: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'OPlayClick');
    Exit;
  end;
  { 录音面板被隐藏（录音未复刻），但这个按钮单独可用：播放原音 }
  f := GFile;
  if f = '' then
    f := PlrResolveFile;
  if (f = '') or (not FileExists(f)) then
  begin
    PlrSetStatus('OPlay: no original sound file');
    WiredAction(Sender, 'OPlayClick');
    Exit;
  end;
  if (not GOpen) or (not SameText(GFile, f)) then
    PlrOpenFile(f);
  PlrMci('stop ' + PLR_ALIAS, s);
  PlrMci('seek ' + PLR_ALIAS + ' to 0', s);
  GTestMode := False;
  PlrPlayRange(0, GLen);
  PlayerTimer.Enabled := True;
  PlrSetStatus('OPlay: playing original ' + ExtractFileName(f));
  PlrUpdateUi(Self);
  WiredAction(Sender, 'OPlayClick');
end;

procedure TPlayerForm.PaintBarPaint(Sender: TObject);
var
  c: TCanvas;
  w, h, px, sx, ex: Integer;
  pos: Integer;
begin
  if PaintBar = nil then
    Exit;
  c := PaintBar.Canvas;
  w := PaintBar.Width;
  h := PaintBar.Height;
  c.Brush.Color := clBlack;
  c.FillRect(Rect(0, 0, w, h));
  if (w < 8) or (h < 8) then
    Exit;
  pos := PlrMciInt('position');
  c.Pen.Color := clGray;
  c.Rectangle(0, 0, w, h);
  if GLen > 0 then
  begin
    px := (pos * (w - 2)) div GLen;
    c.Brush.Color := clNavy;
    c.FillRect(Rect(1, 1, 1 + px, h - 1));
    sx := (GStartMs * (w - 2)) div GLen;
    ex := (GEndMs * (w - 2)) div GLen;
    c.Pen.Color := clLime;
    c.MoveTo(sx + 1, 1);
    c.LineTo(sx + 1, h - 1);
    c.Pen.Color := clYellow;
    c.MoveTo(ex + 1, 1);
    c.LineTo(ex + 1, h - 1);
    c.Pen.Color := clWhite;
    c.MoveTo(px + 1, 1);
    c.LineTo(px + 1, h - 1);
    c.Font.Color := clWhite;
    c.Font.Size := 7;
    c.TextOut(4, 2, Format('%d/%d ms  [%d..%d]  %d..%d s',
      [pos, GLen, GStartMs, GEndMs, GStartMs div 1000, GEndMs div 1000]));
  end
  else
  begin
    c.Font.Color := clSilver;
    c.Font.Size := 7;
    c.TextOut(4, 2, 'no media');
  end;
end;

procedure TPlayerForm.PaintBarMouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
var
  ms: Integer;
begin
  { 点击倒带条 = seek（原版把 PaintBar 当 rewind bar 用） }
  if (AButton <> mbLeft) or (not GOpen) or (GLen <= 0) or
    (PaintBar.Width < 8) then
    Exit;
  ms := (X * GLen) div Max(1, PaintBar.Width - 2);
  PlrSeek(ms);
  PlrSetStatus(Format('PaintBar click: seek to %d ms', [ms]));
  PlrUpdateUi(Self);
end;

procedure TPlayerForm.StartUpDownChangingEx(Sender: TObject);
begin
  { .lfm 把 OnChangingEx 指到签名只有 (Sender) 的方法；LCL 的
    TUpDownChangingExEvent 还带 var NewValue/Direction，多出来的参数在
    Win64 ABI 下被忽略。这里只做「值被按过之后把选区同步到 UI」：
    TUpDown 自己已经把 Position 改好了（OnChangingEx 在改之前触发，所以
    用 Position 的当前值作为起点标记即可，差一步由 ExtractBar 兜底）。 }
  GStartMs := EnsureRange(StartUpDown.Position * 1000, 0, Max(GLen, 0));
  if GEndMs < GStartMs then
    GEndMs := GLen;
  PlrSetStatus(Format('StartUpDown: start = %d ms', [GStartMs]));
  PlrUpdateUi(Self);
end;

procedure TPlayerForm.EndUpDownChangingEx(Sender: TObject);
begin
  GEndMs := EnsureRange(EndUpDown.Position * 1000, 0, Max(GLen, 0));
  if GEndMs <= GStartMs then
    GEndMs := GLen;
  PlrSetStatus(Format('EndUpDown: end = %d ms', [GEndMs]));
  PlrUpdateUi(Self);
end;

procedure TPlayerForm.PlayerButtonPopUp(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
  { 工具条按钮的右键：把 ExtractorMenu 弹在该按钮位置（与原版一致） }
  if AButton = mbRight then
    MenuBtnClick(Sender);
end;

procedure TPlayerForm.PlayerContextPopup(Sender: TObject; AMousePos: TPoint;
  var AHandled: Boolean);
begin
  { 面板级右键：显示 Extract 菜单，并标记事件已处理 }
  if not GOpen then
    Exit;
  ExtractorMenu.Popup(AMousePos.X, AMousePos.Y);
  AHandled := True;
end;

procedure TPlayerForm.UPlayClick(Sender: TObject);
var
  p: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'UPlayClick');
    Exit;
  end;
  p := PlrUserRecPath;
  if (GRecOpen) or (not FileExists(p)) then
  begin
    PlrSetStatus('UPlay: no user recording yet - press Record first (' + p + ')');
    PlrSyncRecButtons;
    WiredAction(Sender, 'UPlayClick');
    Exit;
  end;
  { Windows 异步播放（SND_ASYNC）：不阻塞窗口，也不干扰主 MCI 通道 }
  if sndPlaySoundA(PChar(p), SND_FILENAME or SND_ASYNC or SND_NODEFAULT) then
    PlrSetStatus(Format('UPlay: playing %s (%d bytes)',
      [ExtractFileName(p), PlrFileSize(p)]))
  else
    PlrSetStatus('UPlay: the wave device refused to play ' + p);
  PlrSyncRecButtons;
  WiredAction(Sender, 'UPlayClick');
end;

procedure TPlayerForm.URecordClick(Sender: TObject);
var
  err, s: string;
  fsize: Int64;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'URecordClick');
    Exit;
  end;
  if GRecOpen then
  begin
    { 第二次按下 = 停止并保存 }
    if PlrRecStopAndSave(err) then
    begin
      fsize := PlrFileSize(GRecPath);
      PlrSetStatus(Format('URecord: saved %s (%d bytes)',
        [ExtractFileName(GRecPath), fsize]));
    end
    else
      PlrSetStatus('URecord: stop/save failed: ' + err);
  end
  else if PlrRecStart(err) then
    PlrSetStatus('URecord: recording to ' + GRecPath +
      ' (press Record again to stop and save)')
  else
  begin
    PlrMci('close ' + PLR_REC_ALIAS, s);
    PlrSetStatus('URecord: ' + err);
  end;
  PlrSyncRecButtons;
  WiredAction(Sender, 'URecordClick');
end;

procedure TPlayerForm.UCancelClick(Sender: TObject);
var
  had: Boolean;
  p: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'UCancelClick');
    Exit;
  end;
  p := GRecPath;
  if p = '' then
    p := PlrUserRecPath;
  had := GRecOpen or FileExists(p);
  PlrRecCancel;
  if had then
    PlrSetStatus('UCancel: discarded the user recording (' + ExtractFileName(p) + ')')
  else
    PlrSetStatus('UCancel: there was no user recording to discard');
  PlrSyncRecButtons;
  WiredAction(Sender, 'UCancelClick');
end;

function TPlayerForm.StatusText: string;
begin
  Result := GStatus;
end;

function TPlayerForm.MediaOpened: Boolean;
begin
  Result := GOpen;
end;

function TPlayerForm.MediaLengthMs: Integer;
begin
  Result := GLen;
end;

function TPlayerForm.MediaPositionMs: Integer;
begin
  Result := PlrMciInt('position');
end;

function TPlayerForm.MediaFileName: string;
begin
  Result := GFile;
end;

initialization
  if GetClass('TPlayerForm') = nil then
    RegisterClass(TPlayerForm);

end.
