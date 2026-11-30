unit uBodyTest;
{ SM19 元素正文显示方案技术验证 —— 界面单元
  左侧  TMemo        （方案 A：纯文本，一定能用）
  右侧  TIpHtmlPanel （方案 C：Turbopower_ipro 纯 Pascal HTML 渲染器）
  方案 B（TEdgeBrowser / TWebBrowser）在 LCL 3.0 里没有对应单元，
  由 bodytest.lpr 在运行期探测并把结论写进报告与状态栏。
  本单元不改动 units/ 下任何现有文件。 }

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Types, Forms, Controls, StdCtrls, ExtCtrls, Graphics,
  LCLType, LCLIntf, IpHtml;

type
  TBodyTestForm = class(TForm)
  private
    FLeftHost: TPanel;
    FHtmlHost: TPanel;
    FSplit: TSplitter;
    FMemo: TMemo;
    FHtml: TIpHtmlPanel;
    FLblLeft: TLabel;
    FLblRight: TLabel;
    FStatus: TLabel;
    FCombo: TComboBox;
    FChkStrip: TCheckBox;
    FBtnSnap: TButton;
    FHtmlOk: Boolean;
    FHtmlError: string;
    FIds: array of Integer;
    FBodies: array of string;
    FRaw: array of Boolean;
    FCur: Integer;
    FLastHtml: string;
    procedure BuildUi;
    procedure BuildSamplePanel;
    procedure ShowIndex(AIdx: Integer);
    procedure ComboChanged(Sender: TObject);
    procedure StripChanged(Sender: TObject);
    procedure SnapClicked(Sender: TObject);
    procedure AddElementEx(AElemId: Integer; const ABody: string; ARaw: Boolean);
    function CurrentBody: string;
  public
    constructor CreateNew(AOwner: TComponent; Num: Integer); override;
    procedure AddElement(AElemId: Integer; const ABody: string);
    procedure AddRawHtmlElement(AElemId: Integer; const AHtml: string);
    procedure ShowHtmlEngineReport(const AEngine: string; ASupported: Boolean;
      const AReason: string);
    procedure RenderIndex(AIdx: Integer);
    function Snapshot(const AFileNameBase: string; out AInfo: string): Boolean;
    function PanelInkPixels: Integer;
    property HtmlEngineOk: Boolean read FHtmlOk;
    property HtmlError: string read FHtmlError;
    property LastHtml: string read FLastHtml;
    property HtmlPanel: TIpHtmlPanel read FHtml;
    property Memo: TMemo read FMemo;
    property Combo: TComboBox read FCombo;
  end;

function HtmlEscape(const S: string): string;
function StripTags(const S: string): string;
function NormalizeBody(const S: string): TStringList;
function BodyToHtmlDoc(const ATitle: string; AElemId: Integer; const ABody: string): string;
function BodyToHtmlDocEx(const ATitle: string; AElemId: Integer; const ABody: string;
  ARaw: Boolean): string;

implementation

function HtmlEscape(const S: string): string;
var
  i: Integer;
  c: Char;
begin
  Result := '';
  for i := 1 to Length(S) do
  begin
    c := S[i];
    case c of
      '&': Result := Result + '&amp;';
      '<': Result := Result + '&lt;';
      '>': Result := Result + '&gt;';
      '"': Result := Result + '&quot;';
    else
      Result := Result + c;
    end;
  end;
end;

function StripTags(const S: string): string;
var
  i: Integer;
  InTag: Boolean;
begin
  Result := '';
  InTag := False;
  for i := 1 to Length(S) do
  begin
    if S[i] = '<' then
      InTag := True
    else if S[i] = '>' then
      InTag := False
    else if not InTag then
      Result := Result + S[i];
  end;
end;

function NormalizeBody(const S: string): TStringList;
var
  Tmp: string;
  i: Integer;
begin
  Result := TStringList.Create;
  Tmp := StringReplace(S, #13#10, #10, [rfReplaceAll]);
  Tmp := StringReplace(Tmp, #13, #10, [rfReplaceAll]);
  Tmp := StringReplace(Tmp, #9, '    ', [rfReplaceAll]);
  i := Pos(#10, Tmp);
  while i > 0 do
  begin
    Result.Add(Copy(Tmp, 1, i - 1));
    Tmp := Copy(Tmp, i + 1, Length(Tmp));
    i := Pos(#10, Tmp);
  end;
  Result.Add(Tmp);
end;

{ 把 SM 元素正文转成 HTML 文档。
  正文里的 [...] 是 Cloze 挖空标记 —— 渲染成红色加粗下划线，
  顺便验证 ipro 处理字符实体与嵌套标签的能力。 }
function BodyToHtmlDoc(const ATitle: string; AElemId: Integer; const ABody: string): string;
var
  Lst: TStringList;
  i: Integer;
  Line, Esc: string;
begin
  Result := BodyToHtmlDocEx(ATitle, AElemId, ABody, False);
end;

{ ARaw = True 时正文本身就是 HTML，不再转义（用于对照：左侧原样显示标签，右侧真渲染） }
function BodyToHtmlDocEx(const ATitle: string; AElemId: Integer; const ABody: string;
  ARaw: Boolean): string;
var
  Lst: TStringList;
  i: Integer;
  Line, Esc: string;
begin
  Lst := NormalizeBody(ABody);
  try
    Result := '<html><body bgcolor="#FFFFFF" text="#101010">';
    Result := Result + '<h2><font color="#004080">' + HtmlEscape(ATitle) + '</font></h2>';
    Result := Result + '<hr>';
    for i := 0 to Lst.Count - 1 do
    begin
      Line := Lst[i];
      if Trim(Line) = '' then
        Continue;
      if ARaw then
        Esc := Line
      else
      begin
        Esc := HtmlEscape(Line);
        Esc := StringReplace(Esc, '[...]',
          '<font color="#B00020"><b><u>[...]</u></b></font>', [rfReplaceAll]);
      end;
      Result := Result + '<p>' + Esc + '</p>';
    end;
    Result := Result + '<hr>';
    Result := Result + '<p><font color="#008000"><b>渲染证明:</b></font> ';
    Result := Result + '<b>bold</b> <i>italic</i> <u>underline</u> ';
    Result := Result + '<font color="#8000C0">colored text</font> ';
    Result := Result + '中文渲染测试 甲乙丙</p>';
    Result := Result + '<table border="1" cellpadding="3" bgcolor="#F0F4FF">';
    Result := Result + '<tr><td><b>engine</b></td><td>TurboPower IPRO (TIpHtmlPanel)</td></tr>';
    Result := Result + '<tr><td><b>element</b></td><td>' + IntToStr(AElemId) + '</td></tr>';
    Result := Result + '<tr><td><b>bytes</b></td><td>' + IntToStr(Length(ABody)) + '</td></tr>';
    Result := Result + '</table>';
    Result := Result + '<ul><li>ul item 1</li><li>ul item 2</li></ul>';
    Result := Result + '</body></html>';
  finally
    Lst.Free;
  end;
end;

constructor TBodyTestForm.CreateNew(AOwner: TComponent; Num: Integer);
begin
  inherited CreateNew(AOwner, Num);
  FCur := -1;
  BuildUi;
end;

procedure TBodyTestForm.BuildUi;
var
  TopPanel: TPanel;
  LblElem: TLabel;
begin
  Name := 'BodyTestForm';
  Caption := 'SM19 元素正文显示验证 — 左 TMemo / 右 TIpHtmlPanel';
  SetBounds(70, 50, 1280, 780);
  Position := poDesigned;
  Color := clBtnFace;

  FStatus := TLabel.Create(Self);
  FStatus.Parent := Self;
  FStatus.Align := alBottom;
  FStatus.Height := 62;
  FStatus.WordWrap := True;
  FStatus.Font.Name := 'Consolas';
  FStatus.Font.Size := 9;
  FStatus.Layout := tlTop;
  FStatus.Caption := 'probing...';

  TopPanel := TPanel.Create(Self);
  TopPanel.Parent := Self;
  TopPanel.Align := alTop;
  TopPanel.Height := 34;
  TopPanel.Name := 'TopPanel';

  LblElem := TLabel.Create(Self);
  LblElem.Parent := TopPanel;
  LblElem.Left := 8;
  LblElem.Top := 9;
  LblElem.Caption := '元素:';

  FCombo := TComboBox.Create(Self);
  FCombo.Parent := TopPanel;
  FCombo.Left := 52;
  FCombo.Top := 6;
  FCombo.Width := 300;
  FCombo.Style := csDropDownList;
  FCombo.OnChange := @ComboChanged;

  FChkStrip := TCheckBox.Create(Self);
  FChkStrip.Parent := TopPanel;
  FChkStrip.Left := 366;
  FChkStrip.Top := 8;
  FChkStrip.Caption := '左侧剥掉 HTML 标签';
  FChkStrip.OnChange := @StripChanged;

  FBtnSnap := TButton.Create(Self);
  FBtnSnap.Parent := TopPanel;
  FBtnSnap.Left := 540;
  FBtnSnap.Top := 5;
  FBtnSnap.Width := 120;
  FBtnSnap.Caption := '保存截图';
  FBtnSnap.OnClick := @SnapClicked;

  { 左侧：方案 A }
  FLeftHost := TPanel.Create(Self);
  FLeftHost.Parent := Self;
  FLeftHost.Align := alLeft;
  FLeftHost.Width := 520;
  FLeftHost.BevelOuter := bvNone;
  FLeftHost.Caption := '';

  FLblLeft := TLabel.Create(Self);
  FLblLeft.Parent := FLeftHost;
  FLblLeft.Align := alTop;
  FLblLeft.Height := 22;
  FLblLeft.AutoSize := False;
  FLblLeft.Caption := '  方案 A: TMemo 纯文本';
  FLblLeft.Font.Style := [fsBold];
  FLblLeft.Color := clInfoBk;
  FLblLeft.Transparent := False;

  FMemo := TMemo.Create(Self);
  FMemo.Parent := FLeftHost;
  FMemo.Align := alClient;
  FMemo.ScrollBars := ssBoth;
  FMemo.WordWrap := False;
  FMemo.Font.Name := 'Consolas';
  FMemo.Font.Size := 10;

  FSplit := TSplitter.Create(Self);
  FSplit.Parent := Self;
  FSplit.Align := alLeft;
  FSplit.Width := 6;

  { 右侧：方案 C }
  FHtmlHost := TPanel.Create(Self);
  FHtmlHost.Parent := Self;
  FHtmlHost.Align := alClient;
  FHtmlHost.BevelOuter := bvNone;
  FHtmlHost.Caption := '';

  FLblRight := TLabel.Create(Self);
  FLblRight.Parent := FHtmlHost;
  FLblRight.Align := alTop;
  FLblRight.Height := 22;
  FLblRight.AutoSize := False;
  FLblRight.Caption := '  方案 C: TIpHtmlPanel (TurboPower IPRO)';
  FLblRight.Font.Style := [fsBold];
  FLblRight.Color := clInfoBk;
  FLblRight.Transparent := False;

  FHtmlOk := False;
  FHtmlError := 'not created';
  FHtml := nil;
  try
    FHtml := TIpHtmlPanel.Create(Self);
    FHtml.Parent := FHtmlHost;
    FHtml.Name := 'HtmlPanel';
    FHtml.Align := alClient;
    FHtml.Color := clWhite;
    FHtml.Font.Name := 'Segoe UI';
    FHtml.Font.Size := 10;
    FHtmlOk := True;
    FHtmlError := '';
  except
    on E: Exception do
    begin
      FHtmlOk := False;
      FHtmlError := E.ClassName + ': ' + E.Message;
    end;
  end;

  BuildSamplePanel;
end;

procedure TBodyTestForm.BuildSamplePanel;
begin
  if FHtmlOk and (FHtml <> nil) then
    FHtml.SetHtmlFromStr('<html><body bgcolor="#FFFFFF"><h2>TIpHtmlPanel 已创建</h2>' +
      '<p>等待载入元素正文…</p></body></html>');
end;

procedure TBodyTestForm.AddElement(AElemId: Integer; const ABody: string);
begin
  AddElementEx(AElemId, ABody, False);
end;

procedure TBodyTestForm.AddRawHtmlElement(AElemId: Integer; const AHtml: string);
begin
  AddElementEx(AElemId, AHtml, True);
end;

procedure TBodyTestForm.AddElementEx(AElemId: Integer; const ABody: string; ARaw: Boolean);
var
  n: Integer;
begin
  n := Length(FIds);
  SetLength(FIds, n + 1);
  SetLength(FBodies, n + 1);
  SetLength(FRaw, n + 1);
  FIds[n] := AElemId;
  FBodies[n] := ABody;
  FRaw[n] := ARaw;
  if ARaw then
    FCombo.Items.Add(Format('元素 %d  (raw HTML, %d 字节)', [AElemId, Length(ABody)]))
  else
    FCombo.Items.Add(Format('元素 %d  (%d 字节)', [AElemId, Length(ABody)]));
end;

function TBodyTestForm.CurrentBody: string;
begin
  if (FCur >= 0) and (FCur < Length(FBodies)) then
    Result := FBodies[FCur]
  else
    Result := '';
end;

procedure TBodyTestForm.ShowHtmlEngineReport(const AEngine: string; ASupported: Boolean;
  const AReason: string);
begin
  FLblRight.Caption := '  方案 C: TIpHtmlPanel (TurboPower IPRO) — ' +
    BoolToStr(FHtmlOk, '可用', '不可用');
  if not ASupported then
    FStatus.Caption := 'HTML 引擎探测: ' + AEngine + ' -> 不可用 (' + AReason + ')' +
      LineEnding + '实际使用引擎: TIpHtmlPanel(ipro)  HtmlEngineOk=' +
      BoolToStr(FHtmlOk, 'True', 'False');
end;

procedure TBodyTestForm.ShowIndex(AIdx: Integer);
var
  Body, Shown, Doc: string;
begin
  if (AIdx < 0) or (AIdx > High(FBodies)) then
    Exit;
  FCur := AIdx;
  Body := FBodies[AIdx];
  if FChkStrip.Checked then
    Shown := StripTags(Body)
  else
    Shown := Body;
  FMemo.Text := Shown;
  FLblLeft.Caption := Format('  方案 A: TMemo 纯文本 — 元素 %d / %d 字节',
    [FIds[AIdx], Length(Body)]);

  Doc := BodyToHtmlDocEx(Format('元素 %d 正文', [FIds[AIdx]]), FIds[AIdx], Body, FRaw[AIdx]);
  FLastHtml := Doc;
  if FHtmlOk and (FHtml <> nil) then
  begin
    try
      FHtml.SetHtmlFromStr(Doc);
    except
      on E: Exception do
      begin
        FHtmlOk := False;
        FHtmlError := E.ClassName + ': ' + E.Message;
      end;
    end;
  end;
  FLblRight.Caption := '  方案 C: TIpHtmlPanel (TurboPower IPRO) — SetHtmlFromStr ' +
    BoolToStr(FHtmlOk, 'OK', 'FAILED');
  FStatus.Caption := Format('元素 id=%d  正文 %d 字节  HtmlEngineOk=%s  HtmlError="%s"',
    [FIds[AIdx], Length(Body), BoolToStr(FHtmlOk, 'True', 'False'), FHtmlError]);
  if FCombo.ItemIndex <> AIdx then
    FCombo.ItemIndex := AIdx;
end;

procedure TBodyTestForm.RenderIndex(AIdx: Integer);
begin
  ShowIndex(AIdx);
end;

procedure TBodyTestForm.ComboChanged(Sender: TObject);
begin
  if (FCombo.ItemIndex >= 0) and (FCombo.ItemIndex < Length(FBodies)) then
    ShowIndex(FCombo.ItemIndex);
end;

procedure TBodyTestForm.StripChanged(Sender: TObject);
begin
  ShowIndex(FCur);
end;

procedure TBodyTestForm.SnapClicked(Sender: TObject);
var
  Info: string;
begin
  if Snapshot(ExtractFilePath(ParamStr(0)) + 'bodytest_shot', Info) then
    Caption := 'SM19 元素正文显示验证 — 截图已保存' + Info
  else
    Caption := 'SM19 元素正文显示验证 — 截图失败: ' + Info;
end;

function TBodyTestForm.Snapshot(const AFileNameBase: string; out AInfo: string): Boolean;
var
  Bmp: TBitmap;
  Png: TPortableNetworkGraphic;
begin
  Result := False;
  AInfo := '';
  Bmp := GetFormImage;
  if Bmp = nil then
  begin
    AInfo := 'GetFormImage returned nil';
    Exit;
  end;
  try
    Bmp.SaveToFile(AFileNameBase + '.bmp');
    Png := TPortableNetworkGraphic.Create;
    try
      Png.Assign(Bmp);
      Png.SaveToFile(AFileNameBase + '.png');
    finally
      Png.Free;
    end;
    AInfo := Format('%dx%d', [Bmp.Width, Bmp.Height]);
    Result := True;
  finally
    Bmp.Free;
  end;
end;

{ 统计右侧面板真正画出来的非白像素数 —— 用来证明不是一块空白框 }
function TBodyTestForm.PanelInkPixels: Integer;
var
  Bmp: TBitmap;
  x, y, W, H, bpp, c: Integer;
  Row: PByte;
begin
  Result := -1;
  if (not FHtmlOk) or (FHtml = nil) then
    Exit;
  W := FHtml.ClientWidth;
  H := FHtml.ClientHeight;
  if (W <= 0) or (H <= 0) then
    Exit;
  Bmp := TBitmap.Create;
  try
    Bmp.SetSize(W, H);
    Bmp.Canvas.Brush.Color := clWhite;
    Bmp.Canvas.FillRect(0, 0, W, H);
    FHtml.PaintTo(Bmp.Canvas, 0, 0);
    bpp := Bmp.RawImage.Description.BitsPerPixel div 8;
    Result := 0;
    for y := 0 to H - 1 do
    begin
      Row := Bmp.RawImage.GetLineStart(y);
      for x := 0 to W - 1 do
      begin
        c := x * bpp;
        if (Row[c] < 200) or (Row[c + 1] < 200) or (Row[c + 2] < 200) then
          Inc(Result);
      end;
    end;
  finally
    Bmp.Free;
  end;
end;

end.
