# -*- coding: utf-8 -*-
"""uChangeCompSize: "No change" 必须按组件各自保留（同类型多组件时不能串值）。"""
import os

p = os.path.join(r"F:\Projects\逆向\sm19src\units", "uChangeCompSize.pas")
raw = open(p, "rb").read().decode("utf-8")
nl = "\r\n" if "\r\n" in raw else "\n"
s = raw.replace("\r\n", "\n")

# 1) 加 EditIsNoChange 助手
old = """{ 一个编辑框：空 / "No change" = 保持旧值；否则必须是区间内的整数。 }
function ParseGeoEdit(AEdit: TEdit; AOld, AMin, AMax: Integer;"""
new = """function EditIsNoChange(AEdit: TEdit): Boolean;
var
  t: string;
begin
  t := Trim(AEdit.Text);
  Result := (t = '') or SameText(t, 'No change');
end;

{ 一个编辑框：空 / "No change" = 保持旧值；否则必须是区间内的整数。 }
function ParseGeoEdit(AEdit: TEdit; AOld, AMin, AMax: Integer;"""
assert old in s
s = s.replace(old, new, 1)

# 2) 变量区加 hasX/hasY/hasW/hasH
old = """  g: TSMComponentGroup;
  x, y, w, h: Integer;
  didChange: Boolean;"""
new = """  g: TSMComponentGroup;
  x, y, w, h, nx, ny, nw, nh: Integer;
  hasX, hasY, hasW, hasH: Boolean;
  didChange: Boolean;"""
assert old in s
s = s.replace(old, new, 1)

# 3) 解析后记录哪些字段是「要改的」
old = """    if not ParseGeoEdit(HEdit, h, 1, 32000, h, err) then
    begin
      AMsg := err;
      Exit;
    end;

    curPos := g.Pos + 11 + g.Skip;"""
new = """    if not ParseGeoEdit(HEdit, h, 1, 32000, h, err) then
    begin
      AMsg := err;
      Exit;
    end;
    hasX := not EditIsNoChange(XEdit);
    hasY := not EditIsNoChange(YEdit);
    hasW := not EditIsNoChange(WEdit);
    hasH := not EditIsNoChange(HEdit);

    curPos := g.Pos + 11 + g.Skip;"""
assert old in s
s = s.replace(old, new, 1)

# 4) 写盘循环：每个匹配组件保留自己没被指定的字段
old = """      if SameText(g.Components[i].TypeName, typeKey) then
      begin
        if (GetU16(data, curPos + 3) <> Word(x)) or
           (GetU16(data, curPos + 5) <> Word(y)) or
           (GetU16(data, curPos + 7) <> Word(w)) or
           (GetU16(data, curPos + 9) <> Word(h)) then
          didChange := True;
        PutU16(data, curPos + 3, Word(x));
        PutU16(data, curPos + 5, Word(y));
        PutU16(data, curPos + 7, Word(w));
        PutU16(data, curPos + 9, Word(h));
      end;"""
new = """      if SameText(g.Components[i].TypeName, typeKey) then
      begin
        { "No change" 按每个组件自己的旧值保留（同类型有多个组件时不能串值） }
        nx := x;
        ny := y;
        nw := w;
        nh := h;
        if not hasX then
          nx := g.Components[i].Left;
        if not hasY then
          ny := g.Components[i].Top;
        if not hasW then
          nw := g.Components[i].Width;
        if not hasH then
          nh := g.Components[i].Height;
        if (GetU16(data, curPos + 3) <> Word(nx)) or
           (GetU16(data, curPos + 5) <> Word(ny)) or
           (GetU16(data, curPos + 7) <> Word(nw)) or
           (GetU16(data, curPos + 9) <> Word(nh)) then
          didChange := True;
        PutU16(data, curPos + 3, Word(nx));
        PutU16(data, curPos + 5, Word(ny));
        PutU16(data, curPos + 7, Word(nw));
        PutU16(data, curPos + 9, Word(nh));
      end;"""
assert old in s
s = s.replace(old, new, 1)

# 5) 成功消息也按「实际指定的字段」表述
old = """      AMsg := Format('element %d: %d %s component(s) -> x=%d y=%d %dx%d',
        [slot, matched, typeKey, x, y, w, h]);"""
new = """      AMsg := Format('element %d: %d %s component(s) -> x=%s y=%s w=%s h=%s',
        [slot, matched, typeKey,
         BoolToStr(hasX, IntToStr(x), 'No change'),
         BoolToStr(hasY, IntToStr(y), 'No change'),
         BoolToStr(hasW, IntToStr(w), 'No change'),
         BoolToStr(hasH, IntToStr(h), 'No change')]);"""
assert old in s
s = s.replace(old, new, 1)

open(p, "wb").write(s.replace("\n", nl).encode("utf-8"))
print("uChangeCompSize per-component No-change ok")
