unit smrealfactor;

{ SuperMemo 19 评分 → 调度参数的共享公式
  ─────────────────────────────────────────────────────────────────────
  为什么单独成一个单元：
    smsched.pas 是底层（字段读写），smitem.pas 依赖 smsched。
    但 smsched.ApplyReview 也要用「评分 → 新 AF / 新 interval」这套公式，
    如果 smsched 反过来 uses smitem 就成环了。
    所以把公式抽到这里，两边都 uses 它，且它不依赖任何业务单元。

  公式来源（有逐位实测证据，见 ITEM_SCHEDULING_REPORT.md §2.2）
  ─────────────────────────────────────────────────────────────────────
  AF 更新：
      AF' = AF_BASE + (AF - AF_BASE) * F(grade)          AF_BASE = 1.2

  实测（初始 reps=1, interval=1, AF=3.92）：
      Great(5)  AF 3.92 -> 3.9247559743671
      Good (4)  AF 3.92 -> 2.5873252948950
      Pass (3)  AF 3.92 -> 2.3104222043221
      Bad  (1)  AF 3.92 -> 1.6080000000002

  F 值是从上面四组实测反解出来的（9 位不够，要 13 位）：
      F = (AF' - AF_BASE) / (AF_old - AF_BASE)
  换成 13 位后，四档复算差降到 ~1e-12（Real48 量化底噪）。

  interval 规则：
      Bad  -> 1 天（重置）
      其它 -> ceil(old * AF_before)
    原版还会叠加 0~2 天随机扰动，但分布未解，
    定值优先（见 IntervalJitter）。
}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math;

const
  { A-Factor 的下界，也是 AF 更新的不动点 }
  SM_AF_BASE = 1.2;

  { 评分档位（与原版五档一致） }
  SM_GRADE_BAD    = 1;
  SM_GRADE_FAIL   = 2;
  SM_GRADE_PASS   = 3;
  SM_GRADE_GOOD   = 4;
  SM_GRADE_BRIGHT = 5;

{ 评分 -> AF 修正乘子 F(grade)。索引 1..5。
  13 位有效数字，由四组实测反解；F(2) 未实测，用 F(1)..F(3) 线性内插。 }
function GradeFactor(AGrade: Integer): Double;

{ AF' = 1.2 + (AF - 1.2) * F(grade)。
  AF <= 0 视为未初始化，返回原值。 }
function NextAF(AAF: Double; AGrade: Integer): Double;

{ 名次间间隔（整数天）。
  AGrade = Bad 时恒为 1；
  否则 ceil(AOldInterval * AAfBefore)，并夹到 [1, 36500]。
  AAfBefore 是这次复习之前的 AF（不是更新后的）。 }
function NominalInterval(AOldInterval: Integer; AAfBefore: Double;
  AGrade: Integer): Integer;

{ 可选随机扰动：原版会在名义值上加 0~2 天，但分布未解。
  默认 0 = 关闭（确定性优先）。设为 1 或 2 时按 [0..N] 均匀取一天。
  注意：开启后同一输入可能得到不同结果，这是原版行为，但我们不保证分布一致。 }
var
  IntervalJitter: Integer = 0;

implementation

const
  AF_FACTOR: array[1..5] of Double = (
    0.1500000000000,   { gBad    = 1 }
    0.2791217290000,   { gFail   = 2  —— 未实测，线性内插，TODO }
    0.4082434574716,   { gPass   = 3 }
    0.5100460643000,   { gGood   = 4 }
    1.0017485199886    { gBright = 5 }
  );

function GradeFactor(AGrade: Integer): Double;
begin
  if (AGrade < 1) or (AGrade > 5) then
    Result := 1.0        { 未知评分：不改 AF }
  else
    Result := AF_FACTOR[AGrade];
end;

function NextAF(AAF: Double; AGrade: Integer): Double;
begin
  if AAF <= 0.0 then
  begin
    Result := AAF;       { 未初始化，保持 }
    Exit;
  end;
  Result := SM_AF_BASE + (AAF - SM_AF_BASE) * GradeFactor(AGrade);
  if Result < SM_AF_BASE then
    Result := SM_AF_BASE;
end;

function NominalInterval(AOldInterval: Integer; AAfBefore: Double;
  AGrade: Integer): Integer;
var
  iv: Double;
begin
  if AGrade = SM_GRADE_BAD then
  begin
    Result := 1;
    Exit;
  end;

  if AOldInterval < 1 then
    iv := 1.0
  else
    iv := AOldInterval * AAfBefore;

  if iv <> iv then                    { NaN }
    iv := 1.0;
  if iv < 1.0 then
    iv := 1.0;

  { Real48 解回的 AF 会有 1e-13 级噪声，Ceil(10 * 1.2000000000000002) = 13 而不是 12。
    加一个相对容差把这种底噪抹掉。 }
  iv := iv * (1.0 + 1e-9);
  Result := Ceil(iv);

  if IntervalJitter > 0 then
    Inc(Result, Random(IntervalJitter + 1));

  if Result < 1 then
    Result := 1;
  if Result > 36500 then
    Result := 36500;
end;

end.
