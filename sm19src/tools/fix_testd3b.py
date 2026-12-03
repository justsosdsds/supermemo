# -*- coding: utf-8 -*-
"""testd3: 每写一行就落盘，便于定位卡住的位置；并给 webdlg 静默。"""
p = r"F:\Projects\逆向\sm19src\tools\testd3.pas"
s = open(p, encoding="utf-8").read()

old = """var
  LogFile: TStringList;
  Failures: Integer = 0;
  Root: string;

procedure L(const S: string);
begin
  LogFile.Add(S);
end;"""
new = """var
  LogFile: TStringList;
  Failures: Integer = 0;
  Root: string;
  GLogPath: string = '';

procedure L(const S: string);
begin
  LogFile.Add(S);
  if GLogPath <> '' then
    try
      LogFile.SaveToFile(GLogPath);
    except
    end;
end;"""
assert old in s
s = s.replace(old, new, 1)

old = """    Root := ExcludeTrailingPathDelimiter(Opt('root', ''));
    logPath := Opt('log', '');"""
new = """    Root := ExcludeTrailingPathDelimiter(Opt('root', ''));
    logPath := Opt('log', '');
    GLogPath := logPath;"""
assert old in s
s = s.replace(old, new, 1)

# Head 也要立即落盘
old = """procedure Head(const S: string);
begin
  LogFile.Add('');
  LogFile.Add('=== ' + S + ' ===');
end;"""
new = """procedure Head(const S: string);
begin
  LogFile.Add('');
  LogFile.Add('=== ' + S + ' ===');
  if GLogPath <> '' then
    try
      LogFile.SaveToFile(GLogPath);
    except
    end;
end;"""
assert old in s
s = s.replace(old, new, 1)

open(p, "w", encoding="utf-8", newline="").write(s.replace("\r\n", "\n"))
print("ok")
