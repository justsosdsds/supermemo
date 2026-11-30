program bodytest;
{ SM19 元素正文显示方案并排验证程序（独立于 sm19.lpr，不改动 units/ 下任何文件）

  方案 A：TMemo 纯文本                      —— 左侧
  方案 B：TEdgeBrowser / TWebBrowser        —— 运行期探测（LCL 3.0 无该类）
  方案 C：TIpHtmlPanel (Turbopower_ipro)    —— 右侧，纯 Pascal HTML 渲染器

  用法：
    bodytest.exe                        交互模式（窗口常驻）
    bodytest.exe --auto                 自动模式：渲染元素 4 与元素 7，存截图与报告后退出
    bodytest.exe --collection=PATH      指定集合（默认 C:\supermemo\systems\EXTEST）
    bodytest.exe --shots=DIR            输出目录（默认 exe 所在目录）

  产物：DIR\bodytest_report.txt
        DIR\bodytest_shot_elem4.png / _elem7.png / _htmlsample.png
        DIR\bodytest_body.html }

{$mode objfpc}{$H+}
{$codepage utf8}

uses
  Interfaces, Classes, SysUtils, Forms, Controls, Graphics, StdCtrls, Registry,
  Windows, FileUtil, LCLType, uBodyTest, smcollection;

var
  C: TSMCollection;
  F: TBodyTestForm;
  Log: TStringList;
  CollPath, ShotDir, A: string;
  Auto, LoadOk: Boolean;
  Body4, Body7, BodyHtml: string;
  Idx4, Idx7, Off, Ink: Integer;
  ShotInfo: string;

procedure L(const S: string);
begin
  Log.Add(S);
  WriteLn(S);
end;

function PathExists(const P: string): Boolean;
begin
  Result := FileExists(P) or DirectoryExists(P);
end;

{ 读注册表拿 WebView2 运行时版本（32/64 位视图都试） }
function WebView2RuntimeVersion: string;
const
  Key = '\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}';
var
  R: TRegistry;
begin
  Result := '';
  R := TRegistry.Create(KEY_READ);
  try
    R.RootKey := HKEY_LOCAL_MACHINE;
    if R.KeyExists('\SOFTWARE\WOW6432Node' + Key) then
    if R.OpenKeyReadOnly('\SOFTWARE\WOW6432Node' + Key) then
    begin
      if R.ValueExists('pv') then
        Result := R.ReadString('pv');
      R.CloseKey;
    end;
    if Result = '' then
      if R.OpenKeyReadOnly('\SOFTWARE' + Key) then
      begin
        if R.ValueExists('pv') then
          Result := R.ReadString('pv');
        R.CloseKey;
      end;
  finally
    R.Free;
  end;
end;

{ 探测 LCL 里是否装了某个单元（找编译好的 ppu） }
function LclUnitExists(const AUnitName: string): Boolean;
const
  Roots: array[0..2] of string = (
    'C:\lazarus\lcl\units\x86_64-win64\win32\',
    'C:\lazarus\lcl\units\x86_64-win64\',
    'C:\lazarus\lcl\units\x86_64-win64\nogui\');
var
  i: Integer;
begin
  Result := False;
  for i := Low(Roots) to High(Roots) do
    if FileExists(Roots[i] + AUnitName + '.ppu') then
      Exit(True);
end;

procedure Wait(const AMs: Integer);
var
  t0: QWord;
begin
  t0 := GetTickCount64;
  while GetTickCount64 - t0 < QWord(AMs) do
  begin
    Application.ProcessMessages;
    Sleep(10);
  end;
end;

procedure ProbeEngines;
var
  Wv2: string;
begin
  L('==============================================================');
  L(' SM19 元素正文显示方案探测报告');
  L('==============================================================');
  L('');
  L('[方案 A] TMemo (LCL 标准控件)');
  L('  可用: 是（无外部依赖，纯文本，HTML 标签原样显示）');
  L('');
  L('[方案 B-1] TEdgeBrowser / WebView2 组件');
  L('  LCL 里 edgedyn.ppu / edgebrowser.ppu: ' +
    BoolToStr(LclUnitExists('edgedyn'), 'True', 'False') + ' / ' +
    BoolToStr(LclUnitExists('edgebrowser'), 'True', 'False'));
  Wv2 := WebView2RuntimeVersion;
  if Wv2 <> '' then
    L('  WebView2 运行时: 已安装 ' + Wv2)
  else
    L('  WebView2 运行时: 未检测到');
  L('  结论: 运行时在，但 Lazarus 3.0 没有 TEdgeBrowser 类/单元，无法直接实例化');
  L('');
  L('[方案 B-2] TWebBrowser (IE / MSHTML 内核)');
  L('  LCL 里 webbrowser.ppu / wsbrowser.ppu: ' +
    BoolToStr(LclUnitExists('webbrowser'), 'True', 'False') + ' / ' +
    BoolToStr(LclUnitExists('wsbrowser'), 'True', 'False'));
  L('  结论: LCL 3.0 win32 未提供 TWebBrowser 类');
  L('');
  L('[方案 B-3] ActiveX 容器 + MSHTML/WebView2 CLSID');
  L('  LazActiveX 源码: ' +
    BoolToStr(DirectoryExists('C:\lazarus\components\activex'), 'True', 'False') +
    '  已编译 ppu: ' + BoolToStr(FileExists(
      'C:\lazarus\components\activex\lib\x86_64-win64\activexcontainer.ppu'), 'True', 'False'));
  L('  结论: 包未编译，需要先 lazbuild 安装；本验证不依赖它');
  L('');
  L('[方案 C] TIpHtmlPanel (Turbopower_ipro，纯 Pascal)');
  L('  源码目录: ' +
    BoolToStr(DirectoryExists('C:\lazarus\components\turbopower_ipro'), 'True', 'False') +
    '  预编译 iphtml.ppu: ' + BoolToStr(FileExists(
      'C:\lazarus\components\turbopower_ipro\units\x86_64-win64\win32\iphtml.ppu'),
      'True', 'False'));
  L('');
end;

begin
  SetConsoleOutputCP(65001);

  Auto := False;
  CollPath := 'C:\supermemo\systems\EXTEST';
  ShotDir := ExtractFilePath(ParamStr(0));
  for Off := 1 to ParamCount do
  begin
    A := ParamStr(Off);
    if A = '--auto' then
      Auto := True
    else if Copy(A, 1, 13) = '--collection=' then
      CollPath := Copy(A, 14, Length(A))
    else if Copy(A, 1, 8) = '--shots=' then
      ShotDir := Copy(A, 9, Length(A));
  end;
  if ShotDir = '' then
    ShotDir := ExtractFilePath(ParamStr(0));
  ShotDir := IncludeTrailingPathDelimiter(ShotDir);

  Log := TStringList.Create;

  ProbeEngines;

  { ---- 数据层：读真实集合 ---- }
  L('[数据层] 集合: ' + CollPath);
  LoadOk := False;
  Body4 := '';
  Body7 := '';
  C := TSMCollection.Create(CollPath);
  try
    try
      LoadOk := C.Load;
    except
      on E: Exception do
        L('  Load 异常: ' + E.ClassName + ': ' + E.Message);
    end;
    L('  Load: ' + BoolToStr(LoadOk, 'True', 'False') +
      '   元素数: ' + IntToStr(Length(C.Elements)));
    Body4 := C.ElementBody(4);
    Body7 := C.ElementBody(7);
    L('  ElementBody(4) = ' + IntToStr(Length(Body4)) + ' 字节');
    L('  ElementBody(7) = ' + IntToStr(Length(Body7)) + ' 字节');
  finally
    C.Free;
  end;

  { ---- 界面 ---- }
  Application.Initialize;
  Application.Title := 'SM19 Body Display Test';

  F := TBodyTestForm.CreateNew(nil, 0);
  try
    F.Caption := 'SM19 元素正文显示验证 — 左 TMemo / 右 TIpHtmlPanel';
    L('');
    L('[运行期] TIpHtmlPanel 创建: ' + BoolToStr(F.HtmlEngineOk, '成功', '失败') +
      '  HtmlError="' + F.HtmlError + '"');

    Idx4 := -1;
    Idx7 := -1;
    if Body4 <> '' then
    begin
      F.AddElement(4, Body4);
      Idx4 := 0;
    end;
    if Body7 <> '' then
    begin
      F.AddElement(7, Body7);
      if Body4 <> '' then
        Idx7 := 1
      else
        Idx7 := 0;
    end;
    { 合成 HTML 样本：左侧原样显示标签，右侧真渲染 }
    BodyHtml := 'AAA <b>first</b> paragraph<br>BBB <font color="#B00020">[...]</font> ' +
      'paragraph<br>CCC <i>third</i> paragraph';
    F.AddRawHtmlElement(9999, BodyHtml);

    F.ShowHtmlEngineReport('TEdgeBrowser / TWebBrowser', False,
      'LCL 3.0 无该类；实际引擎为 ipro');
    F.Show;
    if Idx4 >= 0 then
      F.RenderIndex(Idx4)
    else
      F.RenderIndex(0);
    Wait(700);

    if Auto then
    begin
      if Idx4 >= 0 then
      begin
        F.RenderIndex(Idx4);
        Wait(500);
        if F.Snapshot(ShotDir + 'bodytest_shot_elem4', ShotInfo) then
          L('[截图] bodytest_shot_elem4.png  ' + ShotInfo)
        else
          L('[截图] elem4 失败: ' + ShotInfo);
        L('[像素] 元素4 右侧面板非白像素: ' + IntToStr(F.PanelInkPixels));
      end;

      if Idx7 >= 0 then
      begin
        F.RenderIndex(Idx7);
        Wait(500);
        if F.Snapshot(ShotDir + 'bodytest_shot_elem7', ShotInfo) then
          L('[截图] bodytest_shot_elem7.png  ' + ShotInfo)
        else
          L('[截图] elem7 失败: ' + ShotInfo);
        Ink := F.PanelInkPixels;
        L('[像素] 元素7 右侧面板非白像素: ' + IntToStr(Ink));
        if Ink > 500 then
          L('  结论: 面板确实渲染出内容（非空白）')
        else
          L('  警告: 面板几乎空白');
      end;

      F.RenderIndex(F.Combo.Items.Count - 1);
      Wait(500);
      if F.Snapshot(ShotDir + 'bodytest_shot_htmlsample', ShotInfo) then
        L('[截图] bodytest_shot_htmlsample.png  ' + ShotInfo);

      if F.LastHtml <> '' then
      begin
        with TStringList.Create do
        try
          Text := F.LastHtml;
          SaveToFile(ShotDir + 'bodytest_body.html');
        finally
          Free;
        end;
        L('[HTML] 已导出 bodytest_body.html');
      end;

      L('');
      L('[结论] 方案 A TMemo ................ 可用');
      L('[结论] 方案 B EdgeBrowser/TWebBrowser 不可用（LCL 3.0 无该类；WebView2 运行时版本: ' +
        WebView2RuntimeVersion + '）');
      L('[结论] 方案 C TIpHtmlPanel .......... ' +
        BoolToStr(F.HtmlEngineOk, '可用', '不可用'));
      Log.SaveToFile(ShotDir + 'bodytest_report.txt');
      WriteLn('report -> ', ShotDir, 'bodytest_report.txt');
    end
    else
    begin
      F.ShowModal;
      Log.SaveToFile(ShotDir + 'bodytest_report.txt');
    end;
  finally
    F.Free;
  end;

  if Auto then
    Halt(0);
end.
