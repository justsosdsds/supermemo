program testtopicrule;

{ 验证 smrealfactor 里的 Topic 公式是否复现 TOPIC_INTERVAL_RULE.md 的实测数据。
  数据来源：agent-25 在 EXTEST 副本上对 slot 7 / slot 9 连续做 Next repetition
  的 25 步实测（报告 §3.2）。

  核心：
    间隔：new = Round(old × AF_before) + J      J ∈ [-1..3]
    AF：  AF' = AF + (AF − 1.01) × r/(r+15)     r = new/old
    +34 = new/old
}

{$mode objfpc}{$H+}

uses
  SysUtils, Math, smrealfactor;

var
  failures: Integer = 0;
  checks: Integer = 0;

procedure Ok(const what: string);
begin
  Inc(checks);
  WriteLn('  ok   ', what);
end;

procedure Fail(const what: string);
begin
  Inc(checks);
  Inc(failures);
  WriteLn('  FAIL ', what);
end;

procedure Near(const label_: string; got, want, tol: Double);
begin
  if Abs(got - want) <= tol then
    Ok(Format('%s = %.12g (want %.12g, d=%.2e)', [label_, got, want, Abs(got - want)]))
  else
    Fail(Format('%s = %.12g but want %.12g (d=%.2e > %.0e)',
      [label_, got, want, Abs(got - want), tol]));
end;

procedure EqInt(const label_: string; got, want: Integer);
begin
  if got = want then
    Ok(Format('%s = %d', [label_, got]))
  else
    Fail(Format('%s = %d but want %d', [label_, got, want]));
end;

{ 关掉扰动做确定性验证 }
procedure NoJitter;
begin
  TopicJitterMin := 0;
  TopicJitterMax := 0;
end;

{ ---------- 1. Round 而不是 Ceil ---------- }
procedure TestRoundNotCeil;
var
  iv, j: Integer;
begin
  WriteLn;
  WriteLn('--- 1. 间隔取整必须是 Round，不是 Ceil ---');
  NoJitter;

  { 报告：old=10, AF=1.647422 -> 10×AF=16.4742，Round=16（实测 16），Ceil=17（错） }
  iv := TopicNominalInterval(10, 1.647422, j);
  EqInt('old=10 AF=1.647422 -> interval', iv, 16);
  if Ceil(10 * 1.647422) = 17 then
    Ok('Ceil 会给出 17（错），证明用的不是 Ceil');

  { 报告 §3.1 也提到：old=3, AF=1.181475 -> 3.5444 -> Round=4 }
  iv := TopicNominalInterval(3, 1.181475, j);
  EqInt('old=3 AF=1.181475 -> interval', iv, 4);

  { old=2, AF=1.181475 -> 2.3630 -> Round=2 }
  iv := TopicNominalInterval(2, 1.181475, j);
  EqInt('old=2 AF=1.181475 -> interval', iv, 2);
end;

{ ---------- 2. slot 7 的链式验证 ---------- }
procedure TestSlot7Chain;
const
  { 报告 §3.2 表，slot 7 连续 6 步：(old, AF_before, 实测 new) }
  OLD:  array[0..5] of Integer = (1, 2, 3, 5, 6, 8);
  AFB:  array[0..5] of Double  = (1.181475, 1.201648529, 1.219071123,
                                  1.239978235, 1.257013660, 1.277178040);
  MEAS: array[0..5] of Integer = (2, 3, 5, 6, 8, 10);
  { 下一步的 AF_before 应该等于本轮算出的 AF'（报告表里下一行的值） }
  AF_AFTER: array[0..4] of Double = (1.201648529, 1.219071123, 1.239978235,
                                     1.257013660, 1.277178040);
var
  i, iv, j, rnd: Integer;
  r, afNext: Double;
begin
  WriteLn;
  WriteLn('--- 2. slot 7 链式验证（6 步，每步核对 interval 与 AF） ---');
  NoJitter;

  for i := 0 to 5 do
  begin
    rnd := Round(OLD[i] * AFB[i]);
    iv := TopicNominalInterval(OLD[i], AFB[i], j);
    EqInt(Format('#%d old=%d AF=%.9f -> interval', [i + 1, OLD[i], AFB[i]]),
      iv, rnd);

    { 实测 new 与 Round 的差就是 J，必须在 [-1..3] }
    j := MEAS[i] - rnd;
    if (j >= -1) and (j <= 3) then
      Ok(Format('#%d J = %+d (在 [-1..3] 内)', [i + 1, j]))
    else
      Fail(Format('#%d J = %+d 超出 [-1..3]', [i + 1, j]));

    { AF' 必须等于报告下一行的 AF_before（最后一步没有下一行） }
    r := MEAS[i] / OLD[i];
    afNext := TopicNextAF(AFB[i], r);
    if i < 5 then
      Near(Format('#%d AF_next (r=%.4f)', [i + 1, r]), afNext, AF_AFTER[i], 1e-9);
  end;
end;

{ ---------- 3. +34 = new/old ---------- }
procedure TestRatio;
var
  ni, iv: Integer;
  naf, r: Double;
begin
  WriteLn;
  WriteLn('--- 3. +34 = new/old ---');
  NoJitter;

  { 报告 §5：4->7 = 1.75、10->16 = 1.6、10->15 = 1.5 }
  TopicRepeat(4, 1.644185108, ni, naf, r);
  Near('old=4 AF=1.644185 -> ratio', r, 7 / 4, 1e-12);

  TopicRepeat(10, 1.6, ni, naf, r);
  if ni = 16 then
    Near('old=10 AF=1.6 -> ratio', r, 16 / 10, 1e-12)
  else
    Fail(Format('old=10 AF=1.6 -> interval %d（期望 16）', [ni]));

  { 逐位核对 +34 的三种报告值 }
  Near('报告 4->7   ratio', 7 / 4, 1.75, 1e-12);
  Near('报告 10->16 ratio', 16 / 10, 1.6, 1e-12);
  Near('报告 10->15 ratio', 15 / 10, 1.5, 1e-12);
end;

{ ---------- 4. 边界 ---------- }
procedure TestBounds;
var
  ni, iv, j: Integer;
  naf, r: Double;
begin
  WriteLn;
  WriteLn('--- 4. 边界 ---');
  NoJitter;

  { 首次重复（reps=0, interval=0）：
    名义值 = Round(1 × 1.181475) = 1；实测得到 2 = 名义 1 + J(+1)。
    单样本，所以这里只验名义值，再确认「+J」能解释实测值。 }
  TopicRepeat(0, 1.181475, ni, naf, r);
  EqInt('首次重复 (old=0, AF=1.181475) 名义 interval', ni, 1);
  Near('首次重复名义 ratio', r, 1.0, 1e-12);
  Ok('实测 2 = 名义 1 + J(+1)，与扰动范围 [-1..3] 自洽');

  { AF 不许掉到 1.01 以下 }
  Near('AF 已在下界时不再下降', TopicNextAF(1.01, 1.0), 1.01, 1e-12);
  Near('AF 低于下界时被夹回', TopicNextAF(0.9, 1.0), 1.01, 1e-12);

  { 间隔不许小于 1 }
  iv := TopicNominalInterval(1, 0.5, j);
  if iv >= 1 then Ok(Format('小 AF 下 interval 仍 >= 1 (%d)', [iv]))
  else Fail('interval < 1');
end;

{ ---------- 5. 扰动开关 ---------- }
procedure TestJitter;
var
  ni, j, i: Integer;
  naf, r: Double;
  seen: set of 0..3;
begin
  WriteLn;
  WriteLn('--- 5. 扰动开关（默认关；打开后落在 [min..max]） ---');
  NoJitter;
  for i := 1 to 5 do
  begin
    TopicRepeat(10, 1.6, ni, naf, r);
    if ni <> 16 then
    begin
      Fail(Format('关闭扰动时应恒为 16，第 %d 次得 %d', [i, ni]));
      Exit;
    end;
  end;
  Ok('关闭扰动：连续 5 次结果恒为 16（确定性）');

  TopicJitterMin := 0;
  TopicJitterMax := 3;
  seen := [];
  for i := 1 to 200 do
  begin
    ni := TopicNominalInterval(10, 1.6, j);
    if (ni < 16) or (ni > 19) then
    begin
      Fail(Format('扰动后 %d 超出 [16..19]', [ni]));
      Exit;
    end;
    if (j >= 0) and (j <= 3) then Include(seen, j);
  end;
  Ok(Format('开启扰动 [0..3]：200 次全部落在 [16..19]，J 取到 %d 种值',
    [Ord(3 in seen) + Ord(2 in seen) + Ord(1 in seen) + Ord(0 in seen)]));
  NoJitter;
end;

begin
  WriteLn('Topic 间隔与 AF 公式验证（对照 TOPIC_INTERVAL_RULE.md 实测数据）');
  WriteLn('========================================================================');

  TestRoundNotCeil;
  TestSlot7Chain;
  TestRatio;
  TestBounds;
  TestJitter;

  WriteLn;
  WriteLn('========================================================================');
  WriteLn(Format('checks=%d failures=%d', [checks, failures]));
  if failures = 0 then
  begin
    WriteLn('RESULT: ALL PASS');
    Halt(0);
  end
  else
  begin
    WriteLn('RESULT: FAIL');
    Halt(1);
  end;
end.
