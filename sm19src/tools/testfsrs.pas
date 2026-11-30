program testfsrs;
{ FSRS 核心自测。

  编译：  cd tools
          fpc.exe -Mobjfpc -Fu"..\units" testfsrs.pas
  运行：  testfsrs.exe            （输出写到 exe 同目录的 testfsrs_out.txt，UTF-8）

  内容：
    1. 21 个默认参数按 %.17g 打印 + DECAY/FACTOR —— 供 python 侧逐位比对
    2. 对照 py-fsrs 6.3.4 的实测向量（四档评分、四条复习序列）
    3. 单调性：S0 递增、D0 递减、间隔 Again<Hard<Good<Easy
    4. 遗忘曲线：R(0)=1、R(S)=0.9、严格单调递减
    5. interval <-> stability 解析往返（I = 1..400 天）
    6. 边界：未初始化状态退化、lapses 累计、目标保留率的作用

  另外写一份机器可读的 testfsrs_vectors.txt（"tag;S;D;I"，%.17g），
  tools 外的 python 脚本拿它跟 py-fsrs 逐值比对。
}
{$mode objfpc}{$H+}

uses
  Classes, SysUtils, smfsrs;

var
  Report: TStringList;
  Vectors: TStringList;
  ok: Boolean;
  outDir: string;

procedure EmitUtf8(const FileName, Text: string);
var
  fs: TFileStream;
  s: RawByteString;
begin
  s := UTF8Encode(Text);
  fs := TFileStream.Create(FileName, fmCreate);
  try
    if Length(s) > 0 then
      fs.WriteBuffer(s[1], Length(s));
  finally
    fs.Free;
  end;
end;

function ReadUtf8File(const FileName: string): string;
var
  fs: TFileStream;
  s: RawByteString;
begin
  Result := '';
  if not FileExists(FileName) then
    Exit;
  fs := TFileStream.Create(FileName, fmOpenRead or fmShareDenyNone);
  try
    SetLength(s, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(s[1], fs.Size);
  finally
    fs.Free;
  end;
  Result := UTF8Decode(s);
end;

{ 把一条向量写成一行，给 python 对账 }
procedure Vector(const Tag: string; const St: TFSRSState;
  const W: array of Double);
begin
  Vectors.Add(Format('%s;%.17g;%.17g;%.17g',
    [Tag, St.Stability, St.Difficulty, FsrsNextInterval(St, W)]));
end;

procedure BuildVectors(const W: array of Double);
var
  st: TFSRSState;
  i: Integer;
  g: TFSRSGrade;
begin
  Vectors.Add('# tag;stability;difficulty;interval_days');
  for i := 0 to 3 do
    Vectors.Add(Format('w%d;%.17g', [i, W[i]]));
  for i := 4 to 20 do
    Vectors.Add(Format('w%d;%.17g', [i, W[i]]));
  Vectors.Add(Format('decay;%.17g', [FsrsDecay(W)]));
  Vectors.Add(Format('factor;%.17g', [FsrsFactor(W)]));

  { 初始四档 }
  for g := gAgain to gEasy do
  begin
    st := FsrsInitial(g, W);
    Vector('init_' + GradeName(g), st, W);
  end;

  { 序列：Good / +3 Good / +10 Good / +30 Good }
  st := FsrsInitial(gGood, W);
  Vector('seqA_0', st, W);
  st := FsrsReview(st, 3.0, gGood, W);
  Vector('seqA_1', st, W);
  st := FsrsReview(st, 10.0, gGood, W);
  Vector('seqA_2', st, W);
  st := FsrsReview(st, 30.0, gGood, W);
  Vector('seqA_3', st, W);

  { 序列：Again / +1 Good / +4 Easy }
  st := FsrsInitial(gAgain, W);
  Vector('seqB_0', st, W);
  st := FsrsReview(st, 1.0, gGood, W);
  Vector('seqB_1', st, W);
  st := FsrsReview(st, 4.0, gEasy, W);
  Vector('seqB_2', st, W);

  { 序列：Easy / +10 Hard / +12 Hard }
  st := FsrsInitial(gEasy, W);
  Vector('seqC_0', st, W);
  st := FsrsReview(st, 10.0, gHard, W);
  Vector('seqC_1', st, W);
  st := FsrsReview(st, 12.0, gHard, W);
  Vector('seqC_2', st, W);

  { 序列：Good / +2 Again / +2 Good }
  st := FsrsInitial(gGood, W);
  Vector('seqD_0', st, W);
  st := FsrsReview(st, 2.0, gAgain, W);
  Vector('seqD_1', st, W);
  st := FsrsReview(st, 2.0, gGood, W);
  Vector('seqD_2', st, W);

  { 可提取性曲线（用初始 Good 的 S） }
  st := FsrsInitial(gGood, W);
  Vectors.Add(Format('R_at_0S;%.17g', [FsrsRetrievability(st, 0.0)]));
  Vectors.Add(Format('R_at_0.5S;%.17g', [FsrsRetrievability(st, 0.5 * st.Stability)]));
  Vectors.Add(Format('R_at_1S;%.17g', [FsrsRetrievability(st, st.Stability)]));
  Vectors.Add(Format('R_at_2S;%.17g', [FsrsRetrievability(st, 2.0 * st.Stability)]));
  Vectors.Add(Format('R_at_10S;%.17g', [FsrsRetrievability(st, 10.0 * st.Stability)]));
end;

begin
  outDir := ExtractFileDir(ExpandFileName(ParamStr(0)));
  if outDir = '' then
    outDir := '.';

  Report := TStringList.Create;
  Vectors := TStringList.Create;
  try
    ok := SelfTest(Report);

    { 向量表（单独一份，给 python 对账） }
    BuildVectors(DefaultWeights);

    Report.Add('');
    Report.Add('-- machine readable vectors for the python cross check');
    Report.Add('   (written to testfsrs_vectors.txt)');
    Report.Add('   w[0..20], decay, factor, init_{Again,Hard,Good,Easy},');
    Report.Add('   seq{A,B,C,D}_{0,1,2,3}, R_at_{0,0.5,1,2,10}S');

    EmitUtf8(IncludeTrailingPathDelimiter(outDir) + 'testfsrs_out.txt',
      Report.Text);
    EmitUtf8(IncludeTrailingPathDelimiter(outDir) + 'testfsrs_vectors.txt',
      Vectors.Text);

    WriteLn(Report.Text);
    WriteLn('written: ', IncludeTrailingPathDelimiter(outDir), 'testfsrs_out.txt');
    WriteLn('written: ', IncludeTrailingPathDelimiter(outDir), 'testfsrs_vectors.txt');
  finally
    Vectors.Free;
    Report.Free;
  end;

  if ok then
    Halt(0)
  else
    Halt(1);
end.
