program testtopicjitter;
{$mode objfpc}{$H+}

{ P5 回归测试：默认 jitter (Min=Max=1) 下 Topic 的 interval 必须真的能涨。

  背景（研究任务 C2 的 P5）：
    默认值从 (0,0) 改成 (1,1) 之后，smrealfactor.TopicNominalInterval 里
    原来的条件 `if TopicJitterMax > TopicJitterMin` 恒为假，
    于是 J 恒等于 0 -> Topic 的 new = Round(old x AF)，
    而 AF 每轮只把超出 1.01 的部分乘 1.0625，涨得极慢，
    实测连续 3 次重复 interval 一直是 1（文章永远每天到期）。
    修法：条件改 `>=`，且 Min=Max 时直接取该定值。

  这个程序锁住：用**库的默认值**（不手工设 jitter）跑一条 Topic 链，
  interval 必须按 1 -> 2 -> 3 -> 5 那样涨起来。
}

uses
  SysUtils, smrealfactor;

var
  Fails: Integer = 0;
  Checks: Integer = 0;

procedure Ok(const AWhat, ADetail: string; AOk: Boolean);
begin
  Inc(Checks);
  if AOk then
    WriteLn('  ok   ', AWhat, '    ', ADetail)
  else
  begin
    Inc(Fails);
    WriteLn('  FAIL ', AWhat, '    ', ADetail);
  end;
end;

var
  iv, newIv, i: Integer;
  af, newAf, ratio: Double;
  chain: string;
  okRes: Boolean;

begin
  WriteLn('=== Topic jitter default (P5) ===');
  WriteLn(Format('  library defaults: TopicJitterMin=%d TopicJitterMax=%d',
    [TopicJitterMin, TopicJitterMax]));

  Ok('default jitter is 1..1 (measured value)',
    Format('%d..%d', [TopicJitterMin, TopicJitterMax]),
    (TopicJitterMin = 1) and (TopicJitterMax = 1));

  { 直接验 TopicNominalInterval：old=1, AF=1.181475 -> Round(1.181475)=1，+1 = 2 }
  { 注意签名：function TopicNominalInterval(AOldInterval, AAfBefore,
       out AJitter): Integer —— **返回值才是 interval**，第三个参数是 jitter。 }
  newIv := TopicNominalInterval(1, 1.181475, iv);
  Ok('old=1 AF=1.181475 -> interval 2 (Round(1.18) + J(1))',
    Format('interval=%d jitter=%d', [newIv, iv]), (newIv = 2) and (iv = 1));

  { 再验 old=2：Round(2 x 1.2016) = 2，+1 = 3 }
  newIv := TopicNominalInterval(2, 1.201648529413433, iv);
  Ok('old=2 AF=1.2016 -> interval 3',
    Format('interval=%d jitter=%d', [newIv, iv]), newIv = 3);

  { 再验 old=3：Round(3 x 1.2191) = 4，+1 = 5 }
  newIv := TopicNominalInterval(3, 1.219071123, iv);
  Ok('old=3 AF=1.2191 -> interval 5 (matches the 1->2->3->5 chain)',
    Format('interval=%d jitter=%d', [newIv, iv]), newIv = 5);

  { 连跑 6 次完整 TopicRepeat，确认链在涨、且 AF 也在涨 }
  iv := 1;
  af := 1.181475;
  chain := IntToStr(iv);
  for i := 1 to 6 do
  begin
    okRes := TopicRepeat(iv, af, newIv, newAf, ratio);
    if not okRes then
    begin
      Ok('TopicRepeat run #' + IntToStr(i), 'returned False', False);
      Break;
    end;
    chain := chain + ' -> ' + IntToStr(newIv);
    iv := newIv;
    af := newAf;
  end;
  WriteLn('  chain: ', chain);
  Ok('6 steps grew past interval 1', chain,
    iv > 1);
  Ok('AF also grew', Format('AF=%.9f', [af]), af > 1.181475);

  { ── 上界 44600（研究任务 A3 的实测结果） ──
    原版实测：old=30000 AF=1.5 开始被夹，old=32766 AF=6.0 仍然是 ~44500；
    17 个样本 44437..44603。原来的 36500 是我们自己编的，没有依据。 }
  Ok('library interval max is the static 44530 (f32 @0xa8e9a8)',
    Format('%d', [SM_TOPIC_INTERVAL_MAX]), SM_TOPIC_INTERVAL_MAX = 44530);
  Ok('compute-time AF cap is 3.0 (af write-back cap is still 6.0)',
    Format('computeMax=%.4g writeMax=%.4g', [SM_TOPIC_AF_COMPUTE_MAX, SM_TOPIC_AF_MAX]),
    (SM_TOPIC_AF_COMPUTE_MAX = 3.0) and (SM_TOPIC_AF_MAX = 6.0));

  newIv := TopicNominalInterval(10000, 1.5, iv);
  Ok('old=10000 AF=1.5 is NOT clamped (~15000)',
    Format('got %d', [newIv]), (newIv > 14990) and (newIv < 15010));

  { 32766 x 3.0(AF 计算上限) = 98298 -> 名义值夹 44530，再 +J(1) = 44531 }
  newIv := TopicNominalInterval(32766, 6.0, iv);
  Ok('old=32766 AF=6.0 -> AF capped at 3.0, nominal clamped to 44530, +jitter',
    Format('got %d', [newIv]), (newIv >= 44530) and (newIv <= 44533));

  { 32766 x 1.5 = 49149 -> 同样夹 }
  newIv := TopicNominalInterval(32766, 1.5, iv);
  Ok('old=32766 AF=1.5 clamps too (49149 > 44530)',
    Format('got %d', [newIv]), (newIv >= 44530) and (newIv <= 44533));

  { 保增长**故意没实现**：静态有 `if new<=old then new:=old+1`，
    但加上后 5 条原版交叉验证过的断言立刻变红（old=2 AF=1.181 实测是 2 不是 3）。
    这条断言改成「锁住当前行为 + 指向 Open 项」。 }
  newIv := TopicNominalInterval(10, 1.01, iv);
  Ok('NO growth guarantee; nominal 10 + J(1) = 11',
    Format('old=10 AF=1.01 -> %d (nominal Round(10.1)=10, +jitter 1)', [newIv]),
    newIv = 11);
  { ★ 顺带一个观察，值得记下来：
      默认 J = +1 是**恒定**的，所以「保增长 new>=old+1」在小间隔上
      与抖动**完全不可区分** —— nominal 算出来等于 old 时，+J(1) 就已经给出 old+1。
      这就是为什么 agent-58 的「Case J 7/7 保增长」既不能证实也不能证伪它：
      在 old=100/AF=1.01 那种区间，100×1.01=101 本来 > old，保增长不触发；
      在 old 很小、AF 贴近锚点时，J=+1 又会掩盖掉它。
      要真正分开，需要一个 J 可以为 0 或负的配置再测一次。 }

  WriteLn;
  WriteLn(Format('checks=%d failures=%d', [Checks, Fails]));
  if Fails = 0 then
  begin
    WriteLn('RESULT: ALL PASS');
    Halt(0);
  end;
  WriteLn('RESULT: FAILED');
  Halt(1);
end.
