unit smregistryops;
{ R11-B：注册表族的通用字节层（registry\<族>.mem / .rtx / .lst / .ptr）。

  这是 smtextreg（Text 族）与 smrefs（Reference 族）已经验证过的写入约定
  的「族名参数化」版本，供 uRegistryForm 的注册表编辑器菜单使用。族名只是
  文件名前缀，四件套的记录布局完全一样：

    .mem  30 字节/条：
        +0   i32  useCount
        +4   byte linkType      （0 = 墓碑）
        +10  i32  rtxOffset     （一基）
        +14  i32  rtxLength     （删除时保留，不清零）
        +18  i32  lstRelated    （一基节点号，0 = 无引用链）
        +22  i32  fileSlot / componPos
        +26  i32  unknown
    .rtx  <text> #0 <i32 成员号> #1；墓碑/空洞填 0x02
    .lst  8 字节/节点：(引用者槽位, 下一节点号)，节点号一基，0 = 链尾
    .ptr  i32 成员号数组，按成员文本的字节序排列

  删除（墓碑化）与原版实测一致：
    use=0、linkType=0、rtxOffset=0、lstRelated=0、+26=0，rtxLength 保留，
    rtx 该段填 0x02，.ptr 移除成员号；+22 由调用方指定（Text/媒体=0，Template=-1）。

    唯一按族不同的地方是「rtx 段落填多少」：
      · 随机访问的族（Text / Image / Sound / Video / Reference …）整条填 0x02
        —— 成员文本只经 mem 的 +10/+14 定位，顺序无所谓；EXTEST 的 Text.rtx
        里 1918 字节长的 0x02 游程就是这么来的。
      · Template 族整条填会把下一条记录的分隔符 #0 也吃掉，smtextreg /
        smtemplate 的顺序解析会错位，所以只填「名字字节」（rtxLength-6），
        NUL + i32 + 0x01 尾巴保留 —— 与 uRegistryForm.OpDeleteTemplate 一致。

  所有写操作都先在内存里算完，再两阶段落盘（.r11tmp → 换名，旧的留成
  .r11bak 直到新文件就位），失败时磁盘上的文件不动。

  另外这里放自动化/自测用的开关（RegAutoSilent / RegAutoYes / RegAutoNumbers /
  RegAutoText / RegAutoFile / RegLog）和命令行解析。默认全关，交互路径不受影响，
  与 smrefs 的 --auto-silent / --auto-refyes 是同一套约定。 }
{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, smtextreg;

const
  SM_REG_MEMREC  = 30;      { .mem 记录长度 }
  SM_REG_LSTREC  = 8;       { .lst 节点长度 }
  SM_REG_PTRREC  = 4;       { .ptr 条目长度 }
  SM_REG_TRAIL   = 6;       { rtx 记录尾部：NUL + i32 成员号 + 0x01 }
  SM_REG_FILL    = $02;     { 墓碑 / 空洞填充字节 }

type
  TSMRegPaths = record
    Mem, Rtx, Lst, Ptr: string;
  end;

var
  { 自动化 / 自测开关：命令行 --auto-reg* 或 tools 里的测试程序直接设置。 }
  RegAutoSilent: Boolean = False;   { 不弹任何对话框，只写日志 }
  RegAutoYes: Boolean = False;      { 确认框自动 Yes }
  RegAutoNumbers: string = '';      { 逗号分隔，依次供给输入框（整数） }
  RegAutoText: string = '';         { '|' 分隔，依次供给输入框（文本） }
  RegAutoFile: string = '';         { 文件对话框的自动路径 }
  RegLog: TStringList = nil;        { 动作日志（由调用方创建/保存） }

{ ---- 字节工具 ---- }
function RegGetI32(const D: TBytes; Off: Integer): LongInt; inline;
procedure RegPutI32(var D: TBytes; Off: Integer; Value: LongInt); inline;

{ ---- 路径与读写 ---- }
function RegFamilyPath(const ARoot, AFamily, AExt: string): string;
function RegPathsOf(const ARoot, AFamily: string): TSMRegPaths;
function RegReadFile(const APath: string; out Data: TBytes): Boolean;
function RegWriteFile(const APath: string; const Data: TBytes; out Err: string): Boolean;
function RegReadFamily(const ARoot, AFamily: string;
  out Mem, Rtx, Lst, Ptr: TBytes): Boolean;
{ 只写内容真的变了的文件；返回 True 时 AChanged 里是以逗号分隔的已写扩展名。 }
function RegWriteFamily(const ARoot, AFamily: string;
  const Mem, Rtx, Lst, Ptr: TBytes; out AChanged, Err: string): Boolean;

{ ---- 记录 ---- }
function RegMemberCount(const Mem: TBytes): Integer;
function RegMemberText(const Mem, Rtx: TBytes; Member: Integer): TBytes;
function RegMemberName(const Mem, Rtx: TBytes; Member: Integer): string;
function RegIsLive(const Mem: TBytes; Member: Integer): Boolean;

{ 按族选判据的判活函数（**Link / Reference 族必须用这个**）。

  AUseRtxOffset = True  -> 看 rtxOffset(+10) > 0  （Link / Reference 族）
  AUseRtxOffset = False -> 看 linkType(+4) <> 0   （Text / 媒体 / Template 等）

  原因：Link / Reference 族的**活记录 linkType 就是 0**，墓碑标志是 rtxOffset=0。
  证据见实现处的注释（agent-42 的 R12-L 逆向 + 原版实测）。 }
function RegIsLiveMember(const Mem: TBytes; Member: Integer;
  AUseRtxOffset: Boolean): Boolean;

{ 墓碑化一个成员（原地改 Mem/Rtx/Ptr）。
  SlotValue：写进 +22 的值（Text/媒体=0，Template=-1）。
  ScrubNameOnly：True = 只把名字字节填 0x02（Template，顺序解析要尾巴）；
                 False = 整条记录填 0x02（随机访问的族）。 }
procedure RegTombstone(var Mem, Rtx, Ptr: TBytes; Member, SlotValue: Integer;
  ScrubNameOnly: Boolean);

{ 追加一个「还没有元素引用」的新成员（useCount=0、lstRelated=0），
  rtx 记录 = <Text> #0 <i32 成员号> #1，.ptr 按排序键插入。
  失败时 var 参数一个字节不动。 }
function RegAddTextMember(var Mem, Rtx, Lst, Ptr: TBytes; const Text: TBytes;
  LinkType: Integer; out Member: Integer; out Err: string): Boolean;

{ ---- 自动化 ---- }
procedure RegLogLine(const S: string);
function  RegNextNumber(ADefault: Integer): Integer;
function  RegNextText(const ADefault: string): string;
function  RegOpt(const AName, ADefault: string): string;
procedure RegInitFromCommandLine;

implementation

{ ------------------------------------------------------------------ 字节工具 }

function RegGetI32(const D: TBytes; Off: Integer): LongInt; inline;
var
  u: LongWord;
begin
  u := LongWord(D[Off]) or (LongWord(D[Off + 1]) shl 8) or
       (LongWord(D[Off + 2]) shl 16) or (LongWord(D[Off + 3]) shl 24);
  Result := LongInt(u);
end;

procedure RegPutI32(var D: TBytes; Off: Integer; Value: LongInt); inline;
var
  u: LongWord;
begin
  u := LongWord(Value);
  D[Off] := Byte(u and $FF);
  D[Off + 1] := Byte((u shr 8) and $FF);
  D[Off + 2] := Byte((u shr 16) and $FF);
  D[Off + 3] := Byte((u shr 24) and $FF);
end;

function RegConcat(const A, B: TBytes): TBytes;
var
  na, nb: Integer;
begin
  na := Length(A);
  nb := Length(B);
  SetLength(Result, na + nb);
  if na > 0 then
    Move(A[0], Result[0], na);
  if nb > 0 then
    Move(B[0], Result[na], nb);
end;

function RegBytesEqual(const A, B: TBytes): Boolean;
begin
  Result := (Length(A) = Length(B)) and
    ((Length(A) = 0) or CompareMem(@A[0], @B[0], Length(A)));
end;

{ ------------------------------------------------------------------ 路径读写 }

function RegFamilyPath(const ARoot, AFamily, AExt: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ARoot) + 'registry' + PathDelim +
    AFamily + '.' + AExt;
end;

function RegPathsOf(const ARoot, AFamily: string): TSMRegPaths;
begin
  Result.Mem := RegFamilyPath(ARoot, AFamily, 'mem');
  Result.Rtx := RegFamilyPath(ARoot, AFamily, 'rtx');
  Result.Lst := RegFamilyPath(ARoot, AFamily, 'lst');
  Result.Ptr := RegFamilyPath(ARoot, AFamily, 'ptr');
end;

function RegReadFile(const APath: string; out Data: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  SetLength(Data, 0);
  if not FileExists(APath) then
    Exit;
  try
    fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      SetLength(Data, fs.Size);
      if fs.Size > 0 then
        fs.ReadBuffer(Data[0], fs.Size);
      Result := True;
    finally
      fs.Free;
    end;
  except
    Result := False;
  end;
end;

{ 两阶段落盘：先写 <file>.r11tmp；成功后把旧文件改名成 .r11bak，
  再把 .r11tmp 顶上去，最后删掉 .r11bak。任何一步失败都回滚。 }
function RegWriteFile(const APath: string; const Data: TBytes; out Err: string): Boolean;
var
  tmp, bak: string;
  fs: TFileStream;
  n: Integer;
begin
  Result := False;
  Err := '';
  tmp := APath + '.r11tmp';
  bak := APath + '.r11bak';
  try
    fs := TFileStream.Create(tmp, fmCreate);
    try
      n := Length(Data);
      if n > 0 then
        fs.WriteBuffer(Data[0], n);
    finally
      fs.Free;
    end;
    if FileExists(bak) then
      SysUtils.DeleteFile(bak);
    if FileExists(APath) then
      if not RenameFile(APath, bak) then
      begin
        Err := 'cannot move aside ' + APath;
        SysUtils.DeleteFile(tmp);
        Exit;
      end;
    if not RenameFile(tmp, APath) then
    begin
      if FileExists(bak) then
        RenameFile(bak, APath);          { 回滚 }
      SysUtils.DeleteFile(tmp);
      Err := 'cannot install ' + APath;
      Exit;
    end;
    if FileExists(bak) then
      SysUtils.DeleteFile(bak);
    Result := True;
  except
    on E: Exception do
    begin
      Err := E.ClassName + ': ' + E.Message;
      if FileExists(tmp) then
        SysUtils.DeleteFile(tmp);
      if FileExists(bak) and (not FileExists(APath)) then
        RenameFile(bak, APath);
    end;
  end;
end;

function RegReadFamily(const ARoot, AFamily: string;
  out Mem, Rtx, Lst, Ptr: TBytes): Boolean;
var
  P: TSMRegPaths;
begin
  P := RegPathsOf(ARoot, AFamily);
  Result := RegReadFile(P.Mem, Mem);
  RegReadFile(P.Rtx, Rtx);
  RegReadFile(P.Lst, Lst);
  RegReadFile(P.Ptr, Ptr);
end;

function RegWriteFamily(const ARoot, AFamily: string;
  const Mem, Rtx, Lst, Ptr: TBytes; out AChanged, Err: string): Boolean;
var
  P: TSMRegPaths;
  curM, curR, curL, curP: TBytes;
  e2: string;
begin
  Result := False;
  AChanged := '';
  Err := '';
  P := RegPathsOf(ARoot, AFamily);

  RegReadFile(P.Mem, curM);
  if not RegBytesEqual(curM, Mem) then
  begin
    if not RegWriteFile(P.Mem, Mem, e2) then
    begin
      Err := 'mem: ' + e2;
      Exit;
    end;
    AChanged := AChanged + 'mem,';
  end;

  RegReadFile(P.Rtx, curR);
  if not RegBytesEqual(curR, Rtx) then
  begin
    if not RegWriteFile(P.Rtx, Rtx, e2) then
    begin
      Err := 'rtx: ' + e2;
      Exit;
    end;
    AChanged := AChanged + 'rtx,';
  end;

  RegReadFile(P.Lst, curL);
  if not RegBytesEqual(curL, Lst) then
  begin
    if not RegWriteFile(P.Lst, Lst, e2) then
    begin
      Err := 'lst: ' + e2;
      Exit;
    end;
    AChanged := AChanged + 'lst,';
  end;

  RegReadFile(P.Ptr, curP);
  if not RegBytesEqual(curP, Ptr) then
  begin
    if not RegWriteFile(P.Ptr, Ptr, e2) then
    begin
      Err := 'ptr: ' + e2;
      Exit;
    end;
    AChanged := AChanged + 'ptr,';
  end;

  if AChanged <> '' then
    AChanged := Copy(AChanged, 1, Length(AChanged) - 1);
  Result := True;
end;

{ ------------------------------------------------------------------ 记录 }

function RegMemberCount(const Mem: TBytes): Integer;
begin
  Result := Length(Mem) div SM_REG_MEMREC;
end;

function RegMemberText(const Mem, Rtx: TBytes; Member: Integer): TBytes;
begin
  Result := MemberTextById(Mem, Rtx, Member);
end;

function RegMemberName(const Mem, Rtx: TBytes; Member: Integer): string;
var
  b: TBytes;
  n: Integer;
begin
  b := MemberTextById(Mem, Rtx, Member);
  n := Length(b);
  SetLength(Result, n);
  if n > 0 then
    Move(b[0], Result[1], n);
end;

function RegIsLive(const Mem: TBytes; Member: Integer): Boolean;
var
  base: Integer;
begin
  base := (Member - 1) * SM_REG_MEMREC;
  Result := (Member >= 1) and (base + SM_REG_MEMREC <= Length(Mem)) and
    (Mem[base + 4] <> 0);
end;

{ 2026-12-02 补充：**不是所有族都能用 linkType 判活**。

  Text / Image / Sound / Video / Template 等族：linkType <> 0 表示活（Text 是 3，媒体是 2）。
  **但 Link / Reference 族的活记录 linkType = 0** ——
  它们的墓碑标志是 **rtxOffset = 0**（不是 linkType）。

  证据（agent-42 的 R12-L 逆向 + 原版实测）：
    · Link.mem 活记录：use=1, linkType=0, off>=1, len=71（文本是元素标题）
    · 墓碑化后：      use=0, linkType=0, off=0,  len 保留，那段 rtx 填 0x02
  如果对 Link/Reference 族误用 RegIsLive（linkType<>0），
  会把刚建好的成员当成死记录 —— agent-42 第一版就踩了这个坑。

  所以判活请用这个函数，按族选判据。 }
function RegIsLiveMember(const Mem: TBytes; Member: Integer;
  AUseRtxOffset: Boolean): Boolean;
var
  base: Integer;
begin
  base := (Member - 1) * SM_REG_MEMREC;
  Result := (Member >= 1) and (base + SM_REG_MEMREC <= Length(Mem));
  if not Result then
    Exit;
  if AUseRtxOffset then
    { Link / Reference 族：活记录的 linkType 恒为 0，只能看 rtxOffset }
    Result := RegGetI32(Mem, base + 10) > 0
  else
    { 其它族：linkType <> 0 表示活 }
    Result := Mem[base + 4] <> 0;
end;

procedure RegTombstone(var Mem, Rtx, Ptr: TBytes; Member, SlotValue: Integer;
  ScrubNameOnly: Boolean);
var
  base, off, len, n, i, k, scrubLen: Integer;
  newPtr: TBytes;
begin
  base := (Member - 1) * SM_REG_MEMREC;
  if (Member < 1) or (base + SM_REG_MEMREC > Length(Mem)) then
    Exit;
  off := RegGetI32(Mem, base + 10);
  len := RegGetI32(Mem, base + 14);

  if (off >= 1) and (len > 0) then
  begin
    scrubLen := len;
    if ScrubNameOnly then
    begin
      { Template：保留 NUL + i32 + 0x01 尾巴，顺序解析才走得下去 }
      scrubLen := len - SM_REG_TRAIL;
      if scrubLen < 0 then
        scrubLen := 0;
    end;
    if off - 1 + scrubLen > Length(Rtx) then
      scrubLen := Length(Rtx) - (off - 1);
    if scrubLen > 0 then
      FillChar(Rtx[off - 1], scrubLen, SM_REG_FILL);
  end;

  RegPutI32(Mem, base + 0, 0);                 { useCount }
  Mem[base + 4] := 0;                          { linkType = 0 = 墓碑 }
  RegPutI32(Mem, base + 10, 0);                { rtxOffset }
  RegPutI32(Mem, base + 18, 0);                { lstRelated }
  RegPutI32(Mem, base + 22, SlotValue);        { fileSlot / componPos }
  RegPutI32(Mem, base + 26, 0);
  { +14 rtxLength 故意保留：原版删除时不清零（R8B 证据 rec2 len=45） }

  { .ptr 去掉这个成员号，其余顺序不变 }
  n := Length(Ptr) div SM_REG_PTRREC;
  SetLength(newPtr, 0);
  k := 0;
  for i := 0 to n - 1 do
    if RegGetI32(Ptr, i * SM_REG_PTRREC) <> Member then
    begin
      SetLength(newPtr, (k + 1) * SM_REG_PTRREC);
      RegPutI32(newPtr, k * SM_REG_PTRREC, RegGetI32(Ptr, i * SM_REG_PTRREC));
      Inc(k);
    end;
  Ptr := newPtr;
end;

function RegInsertBytes(const Src, Ins: TBytes; At: Integer): TBytes;
var
  n, m: Integer;
begin
  n := Length(Src);
  m := Length(Ins);
  if (At < 0) or (At > n) then
    At := n;
  SetLength(Result, n + m);
  if At > 0 then
    Move(Src[0], Result[0], At);
  if m > 0 then
    Move(Ins[0], Result[At], m);
  if n - At > 0 then
    Move(Src[At], Result[At + m], n - At);
end;

function RegAddTextMember(var Mem, Rtx, Lst, Ptr: TBytes; const Text: TBytes;
  LinkType: Integer; out Member: Integer; out Err: string): Boolean;
var
  textLen, newId, i, offset, blobLen, insertAt: Integer;
  blob, rec, ptrEntry: TBytes;
  memParsed: TSMTextMem;
begin
  Result := False;
  Member := 0;
  Err := '';

  textLen := Length(Text);
  for i := 0 to textLen - 1 do
    if Text[i] = 0 then
    begin
      Err := 'text must not contain 0x00 (rtx record separator)';
      Exit;
    end;
  if Length(Mem) mod SM_REG_MEMREC <> 0 then
  begin
    Err := Format('mem length %d is not a multiple of %d', [Length(Mem), SM_REG_MEMREC]);
    Exit;
  end;
  if Length(Lst) mod SM_REG_LSTREC <> 0 then
  begin
    Err := Format('lst length %d is not a multiple of %d', [Length(Lst), SM_REG_LSTREC]);
    Exit;
  end;
  if Length(Ptr) mod SM_REG_PTRREC <> 0 then
  begin
    Err := Format('ptr length %d is not a multiple of %d', [Length(Ptr), SM_REG_PTRREC]);
    Exit;
  end;

  newId := Length(Mem) div SM_REG_MEMREC + 1;
  offset := Length(Rtx) + 1;
  blobLen := textLen + SM_REG_TRAIL;
  if (newId < 1) or (offset < 1) then
  begin
    Err := 'registry too large (member id / rtx offset overflow)';
    Exit;
  end;

  { rtx 记录：<text> #0 <i32 成员号> #1 }
  SetLength(blob, blobLen);
  if textLen > 0 then
    Move(Text[0], blob[0], textLen);
  blob[textLen] := $00;
  RegPutI32(blob, textLen + 1, newId);
  blob[textLen + 5] := $01;

  { mem 记录：useCount=0（还没有元素引用）、没有引用链 }
  SetLength(rec, SM_REG_MEMREC);
  FillChar(rec[0], SM_REG_MEMREC, 0);
  RegPutI32(rec, 0, 0);
  rec[4] := Byte(LinkType);
  RegPutI32(rec, 10, offset);
  RegPutI32(rec, 14, blobLen);
  RegPutI32(rec, 18, 0);
  RegPutI32(rec, 22, 0);
  RegPutI32(rec, 26, 0);

  { .ptr：按成员文本的排序键插入（与 smtextreg 的规则一致） }
  memParsed := ParseMem(Mem);
  insertAt := PtrInsertPosition(Ptr, memParsed, Rtx, Text);
  SetLength(ptrEntry, SM_REG_PTRREC);
  RegPutI32(ptrEntry, 0, newId);

  Mem := RegConcat(Mem, rec);
  Rtx := RegConcat(Rtx, blob);
  Ptr := RegInsertBytes(Ptr, ptrEntry, insertAt);
  Member := newId;
  Result := True;
end;

{ ------------------------------------------------------------------ 自动化 }

procedure RegLogLine(const S: string);
begin
  if RegLog <> nil then
    RegLog.Add(FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + S);
end;

function RegOpt(const AName, ADefault: string): string;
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

function RegNextNumber(ADefault: Integer): Integer;
var
  p: Integer;
  f: string;
begin
  Result := ADefault;
  if Trim(RegAutoNumbers) = '' then
    Exit;
  p := Pos(',', RegAutoNumbers);
  if p = 0 then
  begin
    f := RegAutoNumbers;
    RegAutoNumbers := '';
  end
  else
  begin
    f := Copy(RegAutoNumbers, 1, p - 1);
    RegAutoNumbers := Copy(RegAutoNumbers, p + 1, MaxInt);
  end;
  if not TryStrToInt(Trim(f), Result) then
    Result := ADefault;
end;

function RegNextText(const ADefault: string): string;
var
  p: Integer;
begin
  Result := ADefault;
  if RegAutoText = '' then
    Exit;
  p := Pos('|', RegAutoText);
  if p = 0 then
  begin
    Result := RegAutoText;
    RegAutoText := '';
  end
  else
  begin
    Result := Copy(RegAutoText, 1, p - 1);
    RegAutoText := Copy(RegAutoText, p + 1, MaxInt);
  end;
end;

procedure RegInitFromCommandLine;
begin
  RegAutoSilent := RegOpt('auto-silent', '0') = '1';
  RegAutoYes := RegOpt('auto-regyes', '0') = '1';
  if RegOpt('auto-regnumbers', '') <> '' then
    RegAutoNumbers := RegOpt('auto-regnumbers', '');
  if RegOpt('auto-regtext', '') <> '' then
    RegAutoText := RegOpt('auto-regtext', '');
  if RegOpt('auto-regfile', '') <> '' then
    RegAutoFile := RegOpt('auto-regfile', '');
end;

end.
