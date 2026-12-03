# -*- coding: utf-8 -*-
"""D-3 第二批（B）：uPlayerForm 的用户录音 URecord / UCancel / UPlay 真实现。

文件 LF、无 BOM、UTF-8。MCI waveaudio 真录音；不写集合数据。
"""
import os

BASE = r"F:\Projects\逆向\sm19src\units"
path = os.path.join(BASE, "uPlayerForm.pas")
s = open(path, encoding="utf-8", newline="").read()
orig = s

# ---------------------------------------------------------------- 1. 头部说明
old_head = "unit uPlayerForm;\n{$mode objfpc}{$H+}\n"
assert old_head in s
new_head = """unit uPlayerForm;
{$mode objfpc}{$H+}

{ D-3 更新：URecord / UCancel / UPlay 已真接（MCI waveaudio 录音）。

  这三个按钮原版就是「录一段自己的声音，和原音 A/B 对比」：
    · URecord：开始录音（MCI "open new type waveaudio" + "record"）；
      再按一次 = 停止并 "save" 成 WAV；
    · UPlay：播放录好的那一段（Windows PlaySound，异步，不占 UI）；
    · UCancel：停止并删掉录音文件。

  录音文件落在 %TEMP%\\sm19_player_userrec.wav（**不写集合目录**：本版还没有
  把用户录音登记成 media 成员的格式证据，往 elements\\ 里丢一个未注册文件就是
  造假数据，所以不做）。没有录音设备时 MCI 的错误码原样写进 GStatus/日志，
  并且不留下半个文件。 }
"""
s = s.replace(old_head, new_head, 1)

# ---------------------------------------------------------------- 2. const + vars
old_const = """const
  PLR_ALIAS = 'sm19player';
  PLR_FRAME_MS = 40;              { 25 fps }
  PLR_LOG_NAME = 'sm19player.log';"""
new_const = """const
  PLR_ALIAS = 'sm19player';
  PLR_REC_ALIAS = 'sm19userrec';
  PLR_REC_FILE = 'sm19_player_userrec.wav';
  PLR_FRAME_MS = 40;              { 25 fps }
  PLR_LOG_NAME = 'sm19player.log';"""
assert old_const in s
s = s.replace(old_const, new_const, 1)

old_vars = """  GForm: TPlayerForm = nil;
"""
new_vars = """  GForm: TPlayerForm = nil;
  GRecOpen: Boolean = False;      { 录音器（PLR_REC_ALIAS）是否已打开 }
  GRecPath: string = '';          { 最近一次录音的目标文件 }
"""
assert old_vars in s
s = s.replace(old_vars, new_vars, 1)

# ---------------------------------------------------------------- 3. 录音辅助函数
anchor = "function PlrFileSize(const APath: string): Int64;"
assert anchor in s
helpers = r"""{ ---- D-3：用户录音（MCI waveaudio） ---- }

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
    AErr := 'MCI record failed: ' + s;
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
    AErr := 'MCI save failed: ' + s;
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

"""
s = s.replace(anchor, helpers + anchor, 1)

# ---------------------------------------------------------------- 4. 三个 handler
i = s.index("procedure TPlayerForm.UPlayClick(Sender: TObject);")
j = s.index("function TPlayerForm.StatusText: string;")
new_handlers = r"""procedure TPlayerForm.UPlayClick(Sender: TObject);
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

"""
s = s[:i] + new_handlers + s[j:]

open(path, "w", encoding="utf-8", newline="").write(s)
print("uPlayerForm.pas %d -> %d bytes" % (len(orig.encode()), len(s.encode())))
print("DispatchAction left:", s.count("DispatchAction("))
