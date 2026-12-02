program r14h;
{$mode objfpc}{$H+}

{ R14 外部验证脚手架：直接实例化四个重建窗口，调用真实 handler，
  把结果（含 PASS/FAIL）写进日志文件（GUI 程序没有控制台句柄，不能用 WriteLn）。 }

uses
  Interfaces, Forms, Controls, LResources, SysUtils, Classes, Graphics,
  Dialogs, StdCtrls, ExtCtrls, ComCtrls, LCLType, LCLIntf, Math,
  uAboutBox, uWebDlg, uFileBrowser, uPlayerForm, uRotateForm, smsettings,
  smcollection;

var
  GLog: TStringList = nil;
  GLogPath: string = '';
  GPass: Integer = 0;
  GFail: Integer = 0;

procedure L(const S: string);
begin
  if GLog = nil then
    GLog := TStringList.Create;
  GLog.Add(FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + S);
  { 立刻落盘：测试中途卡住（模态框/慢 IO）时也能看到走到哪一步 }
  try
    GLog.SaveToFile(GLogPath);
  except
  end;
end;

procedure Check(const AName: string; AOk: Boolean; const ADetail: string);
begin
  if AOk then
    Inc(GPass)
  else
    Inc(GFail);
  if AOk then
    L('PASS  ' + AName + '  ' + ADetail)
  else
    L('FAIL  ' + AName + '  ' + ADetail);
end;

procedure SaveLog;
begin
  if GLog = nil then
    Exit;
  L(Format('RESULT: %d passed, %d failed', [GPass, GFail]));
  try
    GLog.SaveToFile(GLogPath);
  except
  end;
end;

function Opt(const AName, ADefault: string): string;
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

function LiveElementCount(const ARoot: string): Integer;
var
  coll: TSMCollection;
  els: TSMElements;
  i: Integer;
begin
  Result := 0;
  coll := TSMCollection.Create(ARoot);
  try
    if not coll.Load then
      Exit;
    els := coll.Elements;
    for i := 0 to High(els) do
      if els[i].TitleId >= 0 then
        Inc(Result);
  finally
    coll.Free;
  end;
end;

function ElementTextFound(const ARoot, ANeedle: string): Boolean;
var
  coll: TSMCollection;
  els: TSMElements;
  i: Integer;
begin
  Result := False;
  coll := TSMCollection.Create(ARoot);
  try
    if not coll.Load then
      Exit;
    els := coll.Elements;
    for i := 0 to High(els) do
      if (els[i].TitleId >= 0) and
        (Pos(ANeedle, coll.ElementText(els[i].TitleId)) > 0) then
        Exit(True);
  finally
    coll.Free;
  end;
end;

function FileBytes(const APath: string): Int64;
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

{ 两张 BMP 逐像素比较（每 4 像素采样一次），返回不同的采样点数 }
function CompareBmp(const A, B: string; out ASamples, ADiff: Integer;
  out AMaxDelta: Integer): Boolean;
var
  b1, b2: TBitmap;
  x, y: Integer;
  c1, c2: TColor;
  d, i: Integer;
begin
  Result := False;
  ASamples := 0;
  ADiff := 0;
  AMaxDelta := 0;
  if not (FileExists(A) and FileExists(B)) then
    Exit;
  b1 := TBitmap.Create;
  b2 := TBitmap.Create;
  try
    try
      b1.LoadFromFile(A);
      b2.LoadFromFile(B);
    except
      Exit;
    end;
    if (b1.Width <> b2.Width) or (b1.Height <> b2.Height) then
    begin
      AMaxDelta := 255;
      Result := True;
      Exit;
    end;
    y := 0;
    while y < b1.Height do
    begin
      x := 0;
      while x < b1.Width do
      begin
        Inc(ASamples);
        c1 := b1.Canvas.Pixels[x, y];
        c2 := b2.Canvas.Pixels[x, y];
        d := Abs(Red(c1) - Red(c2));
        i := Abs(Green(c1) - Green(c2));
        if i > d then
          d := i;
        i := Abs(Blue(c1) - Blue(c2));
        if i > d then
          d := i;
        if d > 0 then
          Inc(ADiff);
        if d > AMaxDelta then
          AMaxDelta := d;
        Inc(x, 4);
      end;
      Inc(y, 4);
    end;
    Result := True;
  finally
    b1.Free;
    b2.Free;
  end;
end;

procedure TestRotate(const ARoot: string);
var
  f: TRotateForm;
  outDir, beforeBmp, afterBmp: string;
  label0, label1, st0, st1: string;
  pos0, pos1, d0, d1: Integer;
  key: Word;
  ch: Char;
  samples, diff, maxd: Integer;

  function ExportedBmp(APitch, AYaw, ASlice: Integer): string;
  begin
    Result := IncludeTrailingPathDelimiter(outDir) + Format('rotate_p%d_y%d_s%d.bmp',
      [APitch, AYaw, ASlice]);
  end;

begin
  L('--- TRotateForm ---');
  smsettings.SetDefaultCollection(ARoot);
  outDir := Opt('rotate-outdir', 'C:\sm19probe\r14harness\out_rotate');
  f := TRotateForm.Create(Application);
  try
    st0 := f.StatusText;
    L('created: ' + st0);
    L('labels: [' + f.CasesLabel.Caption + '] [' + f.DifficultyLabel.Caption +
      '] [' + f.SliceLabel.Caption + ']');
    Check('rotate-create', f.PaintBox1 <> nil, 'PaintBox1 exists');
    Check('rotate-formcreate',
      (f.TrackBar1.Position = 120) and (f.TrackBar2.Position = 40) and
      (f.SliceBar.Position = 10),
      Format('track1=%d track2=%d slice=%d',
        [f.TrackBar1.Position, f.TrackBar2.Position, f.SliceBar.Position]));

    f.FormShow(nil);
    st1 := f.StatusText;
    L('after FormShow: ' + st1);
    L('data: ' + f.DataSummary);
    Check('rotate-load', f.DataLoaded, f.DataSummary);
    Check('rotate-load-cells', Pos('cells=9261', f.DataSummary) > 0,
      f.DataSummary);

    { 1) TrackBar2Change 真的改变状态与标签 }
    label0 := f.CasesLabel.Caption;
    f.CasesBar.Position := 7;
    f.CasesBarChange(nil);
    label1 := f.CasesLabel.Caption;
    Check('rotate-casesbar', (label1 = 'Cases >= 7') and (label0 <> label1),
      label0 + ' -> ' + label1);
    Check('rotate-casesbar-status', Pos('min cases = 7', f.StatusText) > 0,
      f.StatusText);

    { 2) 导出两张不同旋转角的图，做前后 diff }
    f.TrackBar1.Position := 120;
    f.TrackBar2.Position := 40;
    f.TrackBar1Change(nil);
    f.TrackBar2Change(nil);
    f.ExportBtnClick(nil);
    beforeBmp := ExportedBmp(120, 40, 10);
    Check('rotate-export-before', FileBytes(beforeBmp) > 1000,
      Format('%s = %d bytes', [ExtractFileName(beforeBmp),
        FileBytes(beforeBmp)]));

    pos0 := f.TrackBar2.Position;
    f.TrackBar2.Position := 160;
    f.TrackBar2Change(nil);
    pos1 := f.TrackBar2.Position;
    Check('rotate-yaw-changed', (pos0 = 40) and (pos1 = 160),
      Format('yaw %d -> %d; %s', [pos0, pos1, f.StatusText]));
    f.ExportBtnClick(nil);
    afterBmp := ExportedBmp(120, 160, 10);
    Check('rotate-export-after', FileBytes(afterBmp) > 1000,
      Format('%s = %d bytes', [ExtractFileName(afterBmp),
        FileBytes(afterBmp)]));
    Check('rotate-bmp-diff', CompareBmp(beforeBmp, afterBmp, samples, diff, maxd),
      Format('samples=%d differing=%d maxChannelDelta=%d', [samples, diff, maxd]));
    Check('rotate-bmp-diff-real', (diff > 100) and (maxd > 10),
      Format('pixel diff %d > 100, maxdelta %d > 10', [diff, maxd]));

    { 3) Export 按钮：真写 BMP + CSV }
    f.ExportBtnClick(nil);
    Check('rotate-exportbtn-bmp',
      FileExists(IncludeTrailingPathDelimiter(outDir) + 'rotate_p120_y160_s10.bmp'),
      f.StatusText);
    Check('rotate-exportbtn-csv',
      FileExists(IncludeTrailingPathDelimiter(outDir) + 'rotate_p120_y160_s10.csv'),
      f.StatusText);

    { 4) Compute 重新读矩阵 }
    f.ComputeBtnClick(nil);
    Check('rotate-compute', Pos('loaded=yes', f.StatusText) > 0, f.StatusText);

    { 5) Parameter optimization 移动 DiffBar }
    d0 := f.DiffBar.Position;
    f.MIParameteroptimizationClick(nil);
    d1 := f.DiffBar.Position;
    Check('rotate-optimize',
      (Pos('optimum D=', f.StatusText) > 0) and (f.DifficultyLabel.Caption =
        Format('Difficulty %d', [d1])),
      Format('DiffBar %d -> %d; %s', [d0, d1, f.StatusText]));

    { 6) Smoothing 真算平均（均值应改变） }
    f.SmoothingClick(nil);
    Check('rotate-smoothing', Pos('Smoothing: mean', f.StatusText) > 0,
      f.StatusText);

    { 7) Average 复选框 }
    f.AverageBox.Checked := True;
    f.AverageBoxClick(nil);
    Check('rotate-average', Pos('Average = on', f.StatusText) > 0, f.StatusText);
    f.AverageBox.Checked := False;

    { 8) 页签切换 }
    f.TheMatrices.TabIndex := 9;
    f.TheMatricesChange(nil);
    Check('rotate-matrix-tab', Pos('backing file StabilityIncreaseCases.dat',
      f.StatusText) > 0, f.StatusText);
    f.TheMatrices.TabIndex := 0;
    f.TheMatricesChange(nil);
    f.TheGraphs.TabIndex := 1;
    f.TheGraphsChange(nil);
    Check('rotate-graph-tab', (Pos('graph tab = 1', f.StatusText) > 0) and
      (not f.TheMatrices.Visible), f.StatusText);
    f.TheGraphs.TabIndex := 0;
    f.TheGraphsChange(nil);

    { 9) 键盘：TrackBar1 方向键 / TrackBar2 数字键 }
    f.TrackBar1.Position := 120;
    key := VK_RIGHT;
    f.TrackBar1KeyDown(nil, key, []);
    Check('rotate-key-pitch', (key = 0) and (f.TrackBar1.Position = 121),
      Format('position=%d', [f.TrackBar1.Position]));
    ch := '5';
    f.TrackBar2KeyPress(nil, ch);
    Check('rotate-key-yaw', (ch = #0) and (f.TrackBar2.Position = 180),
      Format('position=%d', [f.TrackBar2.Position]));

    { 10) 鼠标拖动旋转 }
    f.TrackBar1.Position := 120;
    f.TrackBar2.Position := 40;
    f.PaintBox1MouseDown(nil, mbLeft, [], 100, 100);
    f.PaintBox1MouseMove(nil, [], 130, 80);
    f.PaintBox1MouseUp(nil, mbLeft, [], 130, 80);
    Check('rotate-drag', (f.TrackBar2.Position = 70) and
      (f.TrackBar1.Position = 140),
      Format('after drag rot=(%d,%d)', [f.TrackBar1.Position,
        f.TrackBar2.Position]));

    { 11) Reset 复位 }
    f.ResetClick(nil);
    Check('rotate-reset', (f.TrackBar1.Position = 120) and
      (f.TrackBar2.Position = 40) and (f.SliceBar.Position = 10) and
      (f.CasesBar.Position = 0), f.StatusText);

    { 12) Reset Cases }
    f.CasesBar.Position := 33;
    f.ResetCasesClick(nil);
    Check('rotate-resetcases', (f.CasesBar.Position = 0) and
      (f.CasesLabel.Caption = 'Cases >= 0'), f.StatusText);

    { 13) Cancel 设置模态结果 }
    f.CancelClick(nil);
    Check('rotate-cancel', f.ModalResult = mrCancel,
      Format('ModalResult=%d', [Ord(f.ModalResult)]));
  finally
    f.Free;
  end;
  L('TRotateForm done');
end;

procedure TestPlayer(const AWav: string);
var
  f: TPlayerForm;
  beforeCaption: string;
  posA, len1, len2: Integer;
  outWav: string;
  bytes: Int64;
begin
  L('--- TPlayerForm ---');
  f := TPlayerForm.Create(Application);
  try
    L('created, status=' + f.StatusText);
    L(Format('created: compcount=%d controlcount=%d', [f.ComponentCount,
      f.ControlCount]));
    L('oncreate assigned=' + BoolToStr(Assigned(f.OnCreate), 'yes', 'no'));
    L('paintbar assigned=' + BoolToStr(f.PaintBar <> nil, 'yes', 'no'));
    if f.PaintBar <> nil then
      L('paintbar visible=' + BoolToStr(f.PaintBar.Visible, 'yes', 'no'));
    L('sliderpanel assigned=' + BoolToStr(f.SliderPanel <> nil, 'yes', 'no'));
    L('timer assigned=' + BoolToStr(f.PlayerTimer <> nil, 'yes', 'no'));
    try
      f.FormShow(nil);              { 手动走 OnShow -> FormShow 打开 --player-file }
      L('FormShow ok: ' + f.StatusText);
    except
      on E: Exception do
        L('FormShow EXCEPTION ' + E.ClassName + ': ' + E.Message);
    end;
    try
      f.Show;                       { 真显示：会跑 PaintBarPaint 等绘制 }
      Application.ProcessMessages;
      L('Show ok: ' + f.StatusText);
    except
      on E: Exception do
        L('Show EXCEPTION ' + E.ClassName + ': ' + E.Message);
    end;
    Check('player-formcreate', f.SliderBar.Max >= 1000,
      Format('SliderBar.Max=%d ExtractPanel.Visible=%s PaintBar.Visible=%s',
        [f.SliderBar.Max, BoolToStr(f.ExtractPanel.Visible, 'yes', 'no'),
         BoolToStr(f.PaintBar.Visible, 'yes', 'no')]));
    Check('player-open', f.MediaOpened,
      Format('file=%s len=%d status=%s', [f.MediaFileName,
        f.MediaLengthMs, f.StatusText]));
    Check('player-length', f.MediaLengthMs = 2000,
      Format('MCI length=%d ms (source sample is 2.000 s)', [f.MediaLengthMs]));

    { 1) 播放：位置必须真的前进 }
    len1 := f.MediaPositionMs;
    f.PlayPauseClick(nil);
    Sleep(500);
    f.PlayerTimerTimer(nil);
    len2 := f.MediaPositionMs;
    beforeCaption := f.PlayPause.Caption;
    Check('player-play', (len2 > len1) and (f.StatusText <> ''),
      Format('position %d -> %d ms; PlayPause.Caption=%s', [len1, len2,
        beforeCaption]));

    { 2) 暂停 }
    f.SliderPauseClick(nil);
    Sleep(120);
    posA := f.MediaPositionMs;
    Sleep(250);
    Check('player-pause', Abs(f.MediaPositionMs - posA) < 60,
      Format('paused at %d, still %d', [posA, f.MediaPositionMs]));

    { 3) 拖动进度条 = 真 seek }
    f.SliderBar.Position := 1000;
    f.SliderBarChange(nil);
    Check('player-seek', Abs(f.MediaPositionMs - 1000) < 60,
      Format('seek to 1000 -> %d ms; %s', [f.MediaPositionMs, f.StatusText]));

    { 4) 选区 + Extract：真写 WAV }
    f.SliderBar.Position := 1200;
    f.SliderBarChange(nil);
    f.StartBtnClick(nil);
    f.SliderBar.Position := 1700;
    f.SliderBarChange(nil);
    f.EndBtnClick(nil);
    outWav := IncludeTrailingPathDelimiter(Opt('player-outdir',
      'C:\sm19probe\r14harness\out_player')) + 'extract_1200_1700.wav';
    DeleteFile(outWav);
    f.ExtractClick(nil);
    bytes := FileBytes(outWav);
    L('extract status: ' + f.StatusText);
    Check('player-extract', bytes > 44, Format('%s = %d bytes (expect 8044: ' +
      '500 ms * 8000 Hz * 2 bytes + 44)', [ExtractFileName(outWav), bytes]));
    Check('player-extract-status', Pos('wrote extract_1200_1700.wav',
      f.StatusText) > 0, f.StatusText);

    { 5) Reset / ResetStart / ResetEnd }
    f.ResetClick(nil);
    Check('player-reset', (f.ExtractBar.Position = 0) and
      (f.EndUpDown.Position = 2), Format('ExtractBar=%d EndUpDown=%d s',
        [f.ExtractBar.Position, f.EndUpDown.Position]));
    f.SliderBar.Position := 700;
    f.SliderBarChange(nil);
    f.ExtractBarChange(nil);           { ExtractBar.Position = 700 同步为起点 }
    Check('player-extractbar', Pos('ExtractBar: start =', f.StatusText) > 0,
      f.StatusText);
    f.ResetStart1Click(nil);
    Check('player-resetstart', f.ExtractBar.Position = 0, f.StatusText);
    f.ResetEnd1Click(nil);
    Check('player-resetend', f.EndUpDown.Position = 2, f.StatusText);

    { 6) 逐帧步进 }
    f.SliderBar.Position := 1000;
    f.SliderBarChange(nil);
    f.Frameforward1Click(nil);
    Check('player-frame', f.MediaPositionMs = 1040,
      Format('frame forward 40 ms -> %d ms', [f.MediaPositionMs]));

    { 7) Test 选区播放 }
    f.TestClick(nil);
    Sleep(80);
    Check('player-test', Pos('Test: playing', f.StatusText) > 0,
      f.StatusText);
    f.SliderStopClick(nil);
    Check('player-stop', f.MediaPositionMs = 0,
      Format('after stop position=%d', [f.MediaPositionMs]));

    { 8) PaintBar 双击切换 + 绘制不崩 }
    f.PaintBar.Visible := True;
    f.PaintBarDblClick(nil);
    Check('player-paintbar-toggle', not f.PaintBar.Visible, f.StatusText);
    f.PaintBar.Visible := True;
    f.PaintBarPaint(nil);
    f.PaintBarMouseDown(nil, mbLeft, [], 100, 5);
    Check('player-paintbar', Pos('PaintBar click: seek', f.StatusText) > 0,
      f.StatusText);

    { 9) FullScreen 切换 }
    f.FullScreenBtnClick(nil);
    Check('player-fullscreen', (f.WindowState = wsMaximized) and
      (f.FormStyle = fsStayOnTop), f.StatusText);
    f.FullScreenBtnClick(nil);
    Check('player-fullscreen-off', Pos('FullScreen: off', f.StatusText) > 0,
      f.StatusText);
  finally
    f.Free;
  end;
  L('TPlayerForm done');
end;

procedure TestFileBrowser(const ADir: string);
var
  f: TFileBrowser;
  n0, n1: Integer;
  subIdx: Integer;
  found: Boolean;
  i: Integer;
  keyW: Word;
  keyC: Char;
begin
  L('--- TFileBrowser ---');
  f := TFileBrowser.Create(Application);
  try
    L('created: dir=' + f.CurrentDir + ' status=' + f.StatusText);
    L(Format('lists: files=%d dirs=%d drives=%d', [f.FileBox.Items.Count,
      f.DirBox.Items.Count, f.DriveBox.Items.Count]));
    Check('fb-create', ExtractFileName(f.CurrentDir) = 'fbdir',
      'CurrentDir=' + f.CurrentDir);
    Check('fb-filelist', f.FileBox.Items.Count >= 4,
      Format('%d files listed', [f.FileBox.Items.Count]));
    found := False;
    for i := 0 to f.DirBox.Items.Count - 1 do
      if f.DirBox.Items[i] = 'sub1' then
        found := True;
    Check('fb-dirlist', found and (f.DirBox.Items[0] = '..'),
      Format('%d dirs, sub1 found=%s', [f.DirBox.Items.Count,
        BoolToStr(found, 'yes', 'no')]));
    Check('fb-drivelist', f.DriveBox.Items.Count >= 1,
      Format('%d drives: %s', [f.DriveBox.Items.Count, f.DriveBox.Items.Text]));

    { 1) 图片预览 }
    f.FileNameEdit.Text := 'b.bmp';
    f.FileBoxChange(nil);
    Check('fb-preview-image', f.Image1.Visible and
      (Pos('preview image', f.StatusText) > 0),
      Format('Image1 vis=%s %dx%d status=%s',
        [BoolToStr(f.Image1.Visible, 'yes', 'no'),
         f.Image1.Picture.Width, f.Image1.Picture.Height, f.StatusText]));

    { 2) 文本预览 }
    f.FileNameEdit.Text := 'a.txt';
    f.FileBoxChange(nil);
    Check('fb-preview-text', f.FBrowseEdit.Visible and
      (f.FBrowseEdit.Lines.Count >= 2) and (Pos('preview text', f.StatusText) > 0),
      Format('%d lines, status=%s', [f.FBrowseEdit.Lines.Count, f.StatusText]));

    { 3) 隐藏文件 }
    n0 := f.FileBox.Items.Count;
    f.HiddenBox.Checked := True;
    f.HiddenBoxClick(nil);
    n1 := f.FileBox.Items.Count;
    Check('fb-hidden', (n1 > n0) and (Pos('hidden files shown', f.StatusText) > 0),
      Format('files %d -> %d after showing hidden; %s', [n0, n1, f.StatusText]));

    { 4) 目录切换：进 sub1 再回上级 }
    subIdx := f.DirBox.Items.IndexOf('sub1');
    f.DirBox.ItemIndex := subIdx;
    f.DirBoxChange(nil);
    Check('fb-enter-subdir', ExtractFileName(f.CurrentDir) = 'sub1',
      'CurrentDir=' + f.CurrentDir);
    f.DirBox.ItemIndex := f.DirBox.Items.IndexOf('..');
    f.DirBoxChange(nil);
    Check('fb-updir', ExtractFileName(f.CurrentDir) = 'fbdir',
      'CurrentDir=' + f.CurrentDir);

    { 5) 盘符切换（然后重新用 FormShow 回到 --fb-dir） }
    f.DriveBox.ItemIndex := f.DriveBox.Items.IndexOf('C:');
    f.DriveBoxChange(nil);
    Check('fb-drive', f.CurrentDir = 'C:\', 'CurrentDir=' + f.CurrentDir);
    f.FormShow(nil);
    Check('fb-formshow-redir', ExtractFileName(f.CurrentDir) = 'fbdir',
      'CurrentDir=' + f.CurrentDir);

    { 6) 搜索（子目录里的 d.txt） }
    f.SearchEdit.Text := 'd.txt';
    f.FindBtnClick(nil);
    Check('fb-search', (Pos('hit(s)', f.StatusText) > 0) and
      (Pos('first=d.txt', f.StatusText) > 0), f.StatusText);

    { 7) 重命名（--fb-rename=new.txt） }
    f.FileNameEdit.Text := 'ren.txt';
    f.MIRenameClick(nil);
    Check('fb-rename', FileExists(IncludeTrailingPathDelimiter(ADir) + 'new.txt'),
      f.StatusText);

    { 8) 删除（--fb-answer=yes，先确认分支） }
    f.FileNameEdit.Text := 'del.txt';
    f.MIDeleteClick(nil);
    Check('fb-delete', (not FileExists(IncludeTrailingPathDelimiter(ADir) +
      'del.txt')) and (Pos('Delete: removed', f.StatusText) > 0), f.StatusText);

    { 9) 媒体预览：Play / Stop（MCI） }
    f.FileNameEdit.Text := 'c.wav';
    f.PlayBtnClick(nil);
    Sleep(200);
    Check('fb-media-play', f.MediaOpened and (Pos('Play: c.wav', f.StatusText) > 0),
      f.StatusText);
    f.MediaTimerTimer(nil);
    Check('fb-media-progress', f.ProgressBar.Position >= 0,
      Format('progress=%d%%', [f.ProgressBar.Position]));
    f.StopBtnClick(nil);
    Check('fb-media-stop', (not f.MediaOpened) and
      (Pos('Stop: media closed', f.StatusText) > 0), f.StatusText);

    { 10) Stretch / Preview 开关 }
    f.StretchChk.Checked := False;
    f.StretchChkClick(nil);
    Check('fb-stretch', (not f.Image1.Stretch) and
      (Pos('stretch = no', f.StatusText) > 0), f.StatusText);
    f.PreviewBox.Checked := False;
    f.PreviewBoxClick(nil);
    Check('fb-preview-off', (not f.Image1.Visible) and
      (Pos('preview off', f.StatusText) > 0), f.StatusText);
    f.PreviewBox.Checked := True;
    f.PreviewBoxClick(nil);

    { 11) 右键菜单状态 }
    f.BrowserMenuPopup(nil);
    Check('fb-menu', f.MIDelete.Enabled and f.MIRename.Enabled and
      f.MIView.Enabled and (Pos('menu: file=', f.StatusText) > 0), f.StatusText);

    { 12) 键盘：Backspace 回上级 }
    f.FileNameEdit.Text := 'a.txt';
    keyW := VK_BACK;
    f.FileBoxKeyDown(nil, keyW, []);
    Check('fb-backspace', ExtractFileName(f.CurrentDir) = 'r14harness',
      'CurrentDir=' + f.CurrentDir);
    f.FormShow(nil);

    { 13) Enter in filename edit = OK }
    f.FileNameEdit.Text := 'a.txt';
    keyC := #13;
    f.FileNameEditKeyPress(nil, keyC);
    Check('fb-ok', (f.ModalResult = mrOk) and
      (ExtractFileName(f.SelectedFile) = 'a.txt'),
      Format('ModalResult=%d selected=%s', [Ord(f.ModalResult),
        f.SelectedFile]));

    { 14) Cancel }
    f.CancelClick(nil);
    Check('fb-cancel', f.ModalResult = mrCancel,
      Format('ModalResult=%d', [Ord(f.ModalResult)]));
  finally
    f.Free;
  end;
  L('TFileBrowser done');
end;

procedure TestWebDlg(const ARoot: string);
var
  f: TWebDlg;
  n0, n1: Integer;
  bytes0, bytes1: Int64;
  keyW: Word;
begin
  L('--- TWebDlg ---');
  smsettings.SetDefaultCollection(ARoot);
  bytes0 := FileBytes(IncludeTrailingPathDelimiter(ARoot) + 'info\ElementInfo.dat');
  n0 := LiveElementCount(ARoot);
  f := TWebDlg.Create(Application);
  try
    L('created: root/status=' + f.StatusText);
    L('concepts: ' + f.ConceptNames);
    Check('web-create', Pos('root=' + ARoot, f.StatusText) > 0, f.StatusText);

    f.FormShow(nil);
    Check('web-load', (f.ArticleCount = 5) and (f.ListBox1.Items.Count = 5),
      Format('articles=%d list=%d path=%s', [f.ArticleCount,
        f.ListBox1.Items.Count, f.ListPath]));
    Check('web-titles', Pos('One doc', f.ListBox1.Items.Text) > 0,
      f.ListBox1.Items.Text);
    Check('web-checked-all', f.CheckedCount = 5,
      Format('%d checked', [f.CheckedCount]));

    { 1) 过滤：YouTube 0 条 / Wikipedia 1 条 / All 5 条 }
    f.Filter.ItemIndex := 3;
    f.FilterClick(nil);
    Check('web-filter-youtube', f.ListBox1.Items.Count = 0, f.StatusText);
    f.Filter.ItemIndex := 2;
    f.FilterClick(nil);
    Check('web-filter-wiki', f.ListBox1.Items.Count = 1, f.StatusText);
    f.Filter.ItemIndex := 0;
    f.FilterClick(nil);
    Check('web-filter-all', f.ListBox1.Items.Count = 5, f.StatusText);

    { 2) Swap / Check all }
    f.MISwapClick(nil);
    Check('web-swap', f.CheckedCount = 0, f.StatusText);
    f.CheckAllClick(nil);
    Check('web-checkall', f.CheckedCount = 5, f.StatusText);

    { 3) 勾选重复项 → Sift 移除 }
    f.MICheckDuplicatesClick(nil);
    Check('web-checkdup', Pos('duplicate', f.StatusText) > 0, f.StatusText);
    f.SiftBtnClick(nil);
    Check('web-sift', (f.ArticleCount = 4) and
      (Pos('removed 1 duplicate', f.StatusText) > 0), f.StatusText);

    { 4) 导入模式控制图片参数可用性 }
    f.ImportMode.ItemIndex := 3;
    f.ImportModeClick(nil);
    Check('web-mode-3', f.MinSizeEdit.Enabled and f.MaxPicsEdit.Enabled and
      (not f.ImageLocation.Visible), f.StatusText);
    f.ImportMode.ItemIndex := 5;
    f.ImportModeClick(nil);
    Check('web-mode-5', f.ImageLocation.Visible, f.StatusText);
    f.ImportMode.ItemIndex := 0;
    f.ImportModeClick(nil);
    Check('web-mode-0', (not f.MinSizeEdit.Enabled) and
      (Pos('-> link', f.StatusText) > 0), f.StatusText);

    { 5) 优先级按钮 }
    f.MaxPriorEdit.Text := '50';
    f.MaxPriorityButtonClick(nil);
    Check('web-maxprio', f.MaxPriorEdit.Text = '55', f.StatusText);
    f.MinPriorEdit.Text := '10';
    f.MinPriorityButtonClick(nil);
    Check('web-minprio', f.MinPriorEdit.Text = '15', f.StatusText);

    { 6) 页签切换 / 位置 / 概念 }
    f.InvChangeTab1Click(nil);
    Check('web-tab', f.PageControl1.ActivePageIndex = 1, f.StatusText);
    f.InvChangeTab1Click(nil);
    f.IELocation.ItemIndex := 2;
    f.IELocationClick(nil);
    Check('web-location', Pos('location 2', f.StatusText) > 0, f.StatusText);
    f.ConceptEditClick(nil);
    L('concept after click: "' + f.ConceptEdit.Text + '"');

    { 7) 空格勾选 }
    f.ListBox1.ItemIndex := 0;
    keyW := VK_SPACE;
    f.ListBox1KeyDown(nil, keyW, []);
    Check('web-space', Pos('space toggled', f.StatusText) > 0, f.StatusText);

    { 8) 真导入：勾上的本地 HTML 建成元素 }
    f.CheckAllClick(nil);
    f.TitleEdit.Text := 'R14 web import';
    f.ImportPagesClick(nil);
    L('import status: ' + f.StatusText);
    Check('web-import', Pos('element(s) created', f.StatusText) > 0,
      f.StatusText);
    bytes1 := FileBytes(IncludeTrailingPathDelimiter(ARoot) + 'info\ElementInfo.dat');
    n1 := LiveElementCount(ARoot);
    Check('web-import-grown', n1 > n0,
      Format('live elements %d -> %d (file %d -> %d bytes; empty slots are ' +
        'reused, so count elements not bytes)', [n0, n1, bytes0, bytes1]));
    Check('web-import-content', ElementTextFound(ARoot, 'One again'),
      'the surviving one.html entry ("One again") is now in the collection');
    Check('web-import-content2', ElementTextFound(ARoot, 'Second doc'),
      'the <title> "Second doc" is now in the collection element text');

    { 9) 关闭 }
    f.MICloseClick(nil);
    Check('web-close', f.ModalResult = mrCancel,
      Format('ModalResult=%d', [Ord(f.ModalResult)]));
  finally
    f.Free;
  end;
  L('TWebDlg done');
end;

begin
  GLogPath := Opt('r14-log', 'C:\sm19probe\r14harness\r14harness.log');
  L('harness start, exe=' + ParamStr(0));
  Application.Initialize;
  Application.Title := 'R14 harness';
  try
    AboutBox := TAboutBox.Create(Application);
    AboutBox.Hide;
    L('AboutBox created (image list host)');
    if Opt('which', 'all') = 'rotate' then
      TestRotate(Opt('root', 'C:\sm19probe\R14_ROT'));
    if Opt('which', 'all') = 'webdlg' then
      TestWebDlg(Opt('root', 'C:\sm19probe\R14_WEB'));
    if Opt('which', 'all') = 'filebrowser' then
      TestFileBrowser(Opt('fb-dir', 'C:\sm19probe\r14harness\fbdir'));
    if Opt('which', 'all') = 'player' then
      TestPlayer(Opt('player-file', 'C:\sm19probe\r14harness\sample.wav'));
    if Opt('batch', '') = 'all' then
    begin
      TestRotate(Opt('root', 'C:\sm19probe\R14_ROT'));
      TestPlayer(Opt('player-file', 'C:\sm19probe\r14harness\sample.wav'));
      TestFileBrowser(Opt('fb-dir', 'C:\sm19probe\r14harness\fbdir'));
      TestWebDlg(Opt('webroot', 'C:\sm19probe\R14_WEB'));
    end;
    L('harness done');
  except
    on E: Exception do
    begin
      L('EXCEPTION ' + E.ClassName + ': ' + E.Message);
      Inc(GFail);
    end;
  end;
  SaveLog;
  Halt(0);
end.
