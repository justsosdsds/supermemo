# -*- coding: utf-8 -*-
"""Round-2 main-window menu wiring for units/uSMMain.pas.

Wires ~60 core menu items (File / Edit / Search / Learn / View / Toolkit)
to real implementations. Only uSMMain.pas is touched. Every replacement is
asserted to match exactly once.
"""
import io
import sys

PATH = r'F:\Projects\逆向\sm19src\units\uSMMain.pas'

with open(PATH, 'rb') as f:
    raw = f.read()

eol = '\r\n' if b'\r\n' in raw else '\n'
src = raw.decode('utf-8').replace('\r\n', '\n')
orig = src


def rep(old, new, count=1):
    global src
    n = src.count(old)
    assert n == count, 'expected %d matches, got %d for: %r' % (count, n, old[:90])
    src = src.replace(old, new)


def rep_body(handler, new_body):
    """Replace a DispatchAction stub body with a real one."""
    old = "DispatchAction(Sender, '%s');" % handler
    rep(old, new_body)


# ---------------------------------------------------------------- 1. uses
rep('Clipbrd, smsettings, smextract, uElWind, uLearnForm, uContents;',
    'Clipbrd, smsettings, smextract, smcollection, uElWind, uLearnForm, uContents;')

# ------------------------------------------------- 2. private fields
rep('''    FMIElementWindow: TMenuItem;''',
    '''    FMIElementWindow: TMenuItem;
    { 本轮接线补出的运行时菜单项（Edit 菜单 Undo/Redo/Select all、
      Search 菜单 Find next/previous），同样不动 .lfm }
    FMUndo: TMenuItem;
    FMRedo: TMenuItem;
    FMSelectAll: TMenuItem;
    FMIFindNext: TMenuItem;
    FMIFindPrev: TMenuItem;''')

# ------------------------------------------- 3. new private helper methods
rep('''    procedure MarkWired;''',
    '''    { 本轮接线的共享实现 }
    procedure DoBackupCollection(const ATitle: string);
    procedure DoDeleteCollection;
    procedure DoMergeCollection;
    procedure DoShowOutstandingQueue;
    procedure DoSelectAll;
    procedure DoUndoRedo(const AName: string);
    procedure MarkWired;''')

# ------------------------------- 4. published handlers for runtime items
rep('''    procedure MIElementWindowClick(Sender: TObject);''',
    '''    procedure MIElementWindowClick(Sender: TObject);
    procedure MIUndoClick(Sender: TObject);
    procedure MIRedoClick(Sender: TObject);
    procedure MISelectAllClick(Sender: TObject);
    procedure MIFindNextClick(Sender: TObject);
    procedure MIFindPrevClick(Sender: TObject);''')

# ------------------------------------------------- 5. RebuiltClassName map
rep('''  else if AKey = 'ancestor' then Result := 'TAncestors'
  else Result := AKey;''',
    '''  else if AKey = 'ancestor' then Result := 'TAncestors'
  else if AKey = 'elparam' then Result := 'TElParamDlg'
  else if AKey = 'elpriority' then Result := 'TPriorityDlg'
  else if AKey = 'priority' then Result := 'TPriorityDlg'
  else if AKey = 'recover' then Result := 'TRecoveryDialog'
  else if AKey = 'import' then Result := 'TImportTXTDlg'
  else if AKey = 'export' then Result := 'TXMLExportDialog'
  else if AKey = 'registry' then Result := 'TRegistryForm'
  else if AKey = 'tasklist' then Result := 'TTasklistEditor'
  else if AKey = 'concept' then Result := 'TConceptEditor'
  else if AKey = 'postpone' then Result := 'TPostponeDlg'
  else if AKey = 'sortrep' then Result := 'TRepSortDlg'
  else if AKey = 'filter' then Result := 'TElementFilter'
  else if AKey = 'analysis' then Result := 'TAnalysisDlg'
  else if AKey = 'simulation' then Result := 'TSimDlg'
  else if AKey = 'graph' then Result := 'TRepGraphDlg'
  else if AKey = 'rephistory' then Result := 'TRepHistoryForm'
  else Result := AKey;''')

# --------------------------------------------- 6. BuildMenuExtras additions
rep('''  { 顶级菜单项变回纯容器：OnClick 清空，下拉才展得开 }''',
    '''  { Edit > Undo / Redo / Select all、Search > Find next / previous：
    .lfm 里没有这几项，运行时补（不改 .lfm）；插在剪贴板分隔符之后，
    Cut/Copy/Paste 仍然占据 Edit 菜单前三位。 }
  FMUndo := NewRuntimeItem('FMUndo', '&Undo', @MIUndoClick);
  FMRedo := NewRuntimeItem('FMRedo', '&Redo', @MIRedoClick);
  FMSelectAll := NewRuntimeItem('FMSelectAll', 'Select &all', @MISelectAllClick);
  MIEdit.Insert(4, FMUndo);
  MIEdit.Insert(5, FMRedo);
  MIEdit.Insert(6, FMSelectAll);
  FMIFindNext := NewRuntimeItem('FMIFindNext', 'Find &next', @MIFindNextClick);
  FMIFindPrev := NewRuntimeItem('FMIFindPrev', 'Find &previous', @MIFindPrevClick);
  i := MISearch.IndexOf(MIFindAndReplace);
  if i < 0 then
  begin
    MISearch.Add(FMIFindNext);
    MISearch.Add(FMIFindPrev);
  end
  else
  begin
    MISearch.Insert(i + 1, FMIFindNext);
    MISearch.Insert(i + 2, FMIFindPrev);
  end;
  { 顶级菜单项变回纯容器：OnClick 清空，下拉才展得开 }''')

rep("""  LogLine('menu: runtime items added (Close collection / Cut / Copy / Paste / Element window)');""",
    """  LogLine('menu: runtime items added (Close collection / Cut / Copy / Paste / '
    + 'Element window / Undo / Redo / Select all / Find next / Find previous)');""")

# ------------------------------------------------------ 7. MarkWired list
rep('''  W('MIAbout');''',
    '''  W('MIAbout');
  { 本轮接线（File/Edit/Search/Learn/View/Toolkit 核心项）}
  W('MIBackup'); W('MICopy'); W('MIRecover'); W('MIMerge'); W('MIDelete');
  W('MIExportAsXML'); W('MIMCTText');
  W('Undo1'); W('MIElementParameters'); W('Prioritydialog1');
  W('MICreateConcept'); W('MICreateTasklist');
  W('MIBrowseSubset'); W('MIBrowseFilter'); W('MiConceptRegistry');
  W('MILinkRegistry'); W('MITemplate'); W('MITasklists'); W('MIReference');
  W('MIImage'); W('MISound');
  W('MIBrowseOutstanding'); W('MILearned'); W('MIAutoSort');
  W('MISortingCriteria'); W('MISortReps'); W('MIAutoPostpone');
  W('MIPostponeTopics'); W('MIPostponeItems'); W('MIPostponeAll');
  W('MIPostpone1'); W('MIRandomizeRepetitions'); W('MIPriorityBrowser');
  W('MIAllTasks'); W('MILast'); W('MIBrowseSearched'); W('MIReview');
  W('MIElementsToPostpone'); W('MIPostponedElements'); W('MIUnpostponed');
  W('MIPreviousBrowser'); W('MIBrowseLeeches'); W('MISemiLeeches');
  W('MIBrowsePending'); W('MIBrowseDrill'); W('MIBrowseRange'); W('MIHistory');
  W('MIBrowseNode'); W('MIConcepts');
  W('MIAnalysis'); W('MISimulation'); W('MINeuralAnalysis'); W('Graphs4D');
  W('MIExportData'); W('MIMemoryStatus'); W('MITotalKnowledge');''')

# --------------------------------------------------- 8. SyncMenuState
rep('''  { 不需要集合的入口始终可用 }''',
    '''  { 本轮接线的入口：Undo/Redo/Select all 无集合也可用，其余依赖集合 }
  SetItem(MIBackup, open);
  SetItem(MICopy, open);
  SetItem(MIRecover, open);
  SetItem(MIMerge, open);
  SetItem(MIDelete, open);
  SetItem(MIExportAsXML, open);
  SetItem(MIMCTText, open);
  SetItem(Undo1, open);
  SetItem(MIElementParameters, open);
  SetItem(Prioritydialog1, open);
  SetItem(MICreateConcept, open);
  SetItem(MICreateTasklist, open);
  SetItem(MIBrowseSubset, open);
  SetItem(MIBrowseFilter, open);
  SetItem(MiConceptRegistry, open);
  SetItem(MILinkRegistry, open);
  SetItem(MITemplate, open);
  SetItem(MITasklists, open);
  SetItem(MIReference, open);
  SetItem(MIImage, open);
  SetItem(MISound, open);
  SetItem(MIBrowseOutstanding, open);
  SetItem(MILearned, open);
  SetItem(MIAutoSort, open);
  SetItem(MISortingCriteria, open);
  SetItem(MISortReps, open);
  SetItem(MIAutoPostpone, open);
  SetItem(MIPostponeTopics, open);
  SetItem(MIPostponeItems, open);
  SetItem(MIPostponeAll, open);
  SetItem(MIPostpone1, open);
  SetItem(MIRandomizeRepetitions, open);
  SetItem(MIPriorityBrowser, open);
  SetItem(MIAllTasks, open);
  SetItem(MILast, open);
  SetItem(MIBrowseSearched, open);
  SetItem(MIReview, open);
  SetItem(MIElementsToPostpone, open);
  SetItem(MIPostponedElements, open);
  SetItem(MIUnpostponed, open);
  SetItem(MIPreviousBrowser, open);
  SetItem(MIBrowseLeeches, open);
  SetItem(MISemiLeeches, open);
  SetItem(MIBrowsePending, open);
  SetItem(MIBrowseDrill, open);
  SetItem(MIBrowseRange, open);
  SetItem(MIHistory, open);
  SetItem(MIBrowseNode, open);
  SetItem(MIConcepts, open);
  SetItem(MIAnalysis, open);
  SetItem(MISimulation, open);
  SetItem(MINeuralAnalysis, open);
  SetItem(Graphs4D, open);
  SetItem(MIExportData, open);
  SetItem(MIMemoryStatus, open);
  SetItem(MITotalKnowledge, open);
  SetItem(FMIFindNext, open);
  SetItem(FMIFindPrev, open);
  { 不需要集合的入口始终可用 }''')

rep('''  SetItem(FMICutText, True);
  SetItem(FMICopyText, True);
  SetItem(FMIPasteText, True);''',
    '''  SetItem(FMICutText, True);
  SetItem(FMICopyText, True);
  SetItem(FMIPasteText, True);
  SetItem(FMUndo, True);
  SetItem(FMRedo, True);
  SetItem(FMSelectAll, True);''')

# ------------------------------------------------- 9. handler stubs -> real
B = {
    # ---- File ----
    'MIBackupClick': "DoBackupCollection('Backup collection');",
    'BackupBtnClick': "DoBackupCollection('Backup collection');",
    'MICopyClick': "DoBackupCollection('Copy collection');",
    'MIRecoverClick': "OpenMenuForm('recover', 'Repair collection', True);",
    'MIMergeClick': "DoMergeCollection;",
    'MIDeleteClick': "DoDeleteCollection;",
    'MIExportAsXMLClick': "OpenMenuForm('export', 'Export XML', True);",
    'MIMCTTextClick': "OpenMenuForm('import', 'Import TXT', True);",
    # ---- Edit ----
    'Undo1Click': "DoUndoRedo('Undo');",
    'MIElementParametersClick': "OpenMenuForm('elparam', 'Element parameters', True);",
    'Prioritydialog1Click': "OpenMenuForm('elpriority', 'Element Priority', True);",
    'MICreateConceptClick': "OpenMenuForm('concept', 'Create a concept', True);",
    'MICreateTasklistClick': "OpenMenuForm('tasklist', 'Create a tasklist', True);",
    # ---- Search ----
    'MIBrowseSubsetClick': "OpenMenuForm('filter', 'Subset search', True);",
    'MIBrowseFilterClick': "OpenMenuForm('filter', 'Element filter', True);",
    'MiConceptRegistryClick': "OpenMenuForm('registry', 'Concept registry', True);",
    'MILinkRegistryClick': "OpenMenuForm('registry', 'Link registry', True);",
    'MITemplateClick': "OpenMenuForm('registry', 'Template registry', True);",
    'MITasklistsClick': "OpenMenuForm('tasklist', 'Tasklists', True);",
    'MIReferenceClick': "OpenMenuForm('registry', 'Reference registry', True);",
    'MIImageClick': "OpenMenuForm('registry', 'Image registry', True);",
    'MISoundClick': "OpenMenuForm('registry', 'Sound registry', True);",
    # ---- Learn ----
    'MIBrowseOutstandingClick': "DoShowOutstandingQueue;",
    'MILearnedClick': "OpenMenuForm('browser', 'Browser - learned', True);",
    'MISortingCriteriaClick': "OpenMenuForm('sortrep', 'Sorting criteria', True);",
    'MISortRepsClick': "OpenMenuForm('sortrep', 'Sort repetitions', True);",
    'MIPostponeTopicsClick': "OpenMenuForm('postpone', 'Postpone topics', True);",
    'MIPostponeItemsClick': "OpenMenuForm('postpone', 'Postpone items', True);",
    'MIPostponeAllClick': "OpenMenuForm('postpone', 'Postpone all elements', True);",
    'MIPostpone1Click': "OpenMenuForm('postpone', 'Postpone', True);",
    'MIRandomizeRepetitionsClick': "OpenMenuForm('sortrep', 'Randomize repetitions', True);",
    'MIPriorityBrowserClick': "OpenMenuForm('elpriority', 'Priority queue', True);",
    'MIAutoSortClick': (
        "\n  if SuppressActions > 0 then\n    Exit;\n"
        "  if Sender is TMenuItem then\n"
        "    TMenuItem(Sender).Checked := not TMenuItem(Sender).Checked;\n"
        "  LogLine('menu: Learn > Auto-sort repetitions = ' +\n"
        "    BoolToStr((Sender is TMenuItem) and TMenuItem(Sender).Checked, True));"),
    'MIAutoPostponeClick': (
        "\n  if SuppressActions > 0 then\n    Exit;\n"
        "  if Sender is TMenuItem then\n"
        "    TMenuItem(Sender).Checked := not TMenuItem(Sender).Checked;\n"
        "  LogLine('menu: Learn > Auto-postpone = ' +\n"
        "    BoolToStr((Sender is TMenuItem) and TMenuItem(Sender).Checked, True));"),
    # ---- View ----
    'MIAllTasksClick': "OpenMenuForm('task', 'Tasklist', True);",
    'MILastClick': "OpenMenuForm('browser', 'Browser - last', True);",
    'MIBrowseSearchedClick': "OpenMenuForm('browser', 'Browser - search results', True);",
    'MIReviewClick': "OpenMenuForm('browser', 'Browser - reviewed', True);",
    'MIElementsToPostponeClick': "OpenMenuForm('browser', 'Browser - to postpone', True);",
    'MIPostponedElementsClick': "OpenMenuForm('browser', 'Browser - postponed', True);",
    'MIUnpostponedClick': "OpenMenuForm('browser', 'Browser - not postponed', True);",
    'MIPreviousBrowserClick': "OpenMenuForm('browser', 'Browser - previous', True);",
    'MIBrowseLeechesClick': "OpenMenuForm('browser', 'Browser - leeches', True);",
    'MISemiLeechesClick': "OpenMenuForm('browser', 'Browser - semi-leeches', True);",
    'MIBrowsePendingClick': "OpenMenuForm('browser', 'Browser - pending', True);",
    'MIBrowseDrillClick': "OpenMenuForm('browser', 'Browser - drill', True);",
    'MIBrowseRangeClick': "OpenMenuForm('browser', 'Browser - range', True);",
    'MIHistoryClick': "OpenMenuForm('rephistory', 'Repetition history', True);",
    'MIBrowseNodeClick': "OpenMenuForm('browser', 'Browser - branch', True);",
    'MIConceptsClick': "OpenMenuForm('concept', 'Concept registry', True);",
    # ---- Toolkit ----
    'MIAnalysisClick': "OpenMenuForm('analysis', 'Analysis', True);",
    'MISimulationClick': "OpenMenuForm('simulation', 'Simulation', True);",
    'MINeuralAnalysisClick': "OpenMenuForm('analysis', 'Neural analysis', True);",
    'Graphs4DClick': "OpenMenuForm('graph', '4D graphs', True);",
    'MIExportDataClick': "OpenMenuForm('export', 'Export data', True);",
    'MIMemoryStatusClick': "OpenMenuForm('statistic', 'Memory status', True);",
    'MITotalKnowledgeClick': "OpenMenuForm('statistic', 'Total knowledge', True);",
}
for handler, body in B.items():
    rep_body(handler, body)

# ------------------------------------------- 10. new implementations block
NEW_IMPL = r'''
{ =============== 本轮接线（File/Edit/Search/Learn/View/Toolkit）============== }

{ 复制一棵目录树（含子目录），返回复制的文件数。目标目录不存在则创建。 }
function CopyTreeFiles(const AFrom, ATo: string): Integer;
var
  sr: TSearchRec;
  src, dst: string;
  fs1, fs2: TFileStream;
begin
  Result := 0;
  ForceDirectories(ATo);
  if FindFirst(AFrom + PathDelim + '*', faAnyFile, sr) <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      src := AFrom + PathDelim + sr.Name;
      dst := ATo + PathDelim + sr.Name;
      if (sr.Attr and faDirectory) <> 0 then
        Inc(Result, CopyTreeFiles(src, dst))
      else
      begin
        fs1 := TFileStream.Create(src, fmOpenRead or fmShareDenyWrite);
        try
          fs2 := TFileStream.Create(dst, fmCreate);
          try
            fs2.CopyFrom(fs1, 0);
          finally
            fs2.Free;
          end;
        finally
          fs1.Free;
        end;
        Inc(Result);
      end;
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

{ 递归删除一棵目录树，返回删除的文件数 }
function DeleteTreeFiles(const ADir: string): Integer;
var
  sr: TSearchRec;
  p: string;
begin
  Result := 0;
  if not DirectoryExists(ADir) then
    Exit;
  if FindFirst(ADir + PathDelim + '*', faAnyFile, sr) = 0 then
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      p := ADir + PathDelim + sr.Name;
      if (sr.Attr and faDirectory) <> 0 then
        Inc(Result, DeleteTreeFiles(p))
      else if DeleteFile(p) then
        Inc(Result);
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
  RemoveDir(ADir);
end;

{ 只读文本窗口：显示待复习队列这类清单 }
procedure ShowTextDialog(const ACaption, AText: string);
var
  f: TForm;
  m: TMemo;
  b: TButton;
begin
  f := TForm.CreateNew(nil);
  try
    f.Caption := ACaption;
    f.Position := poScreenCenter;
    f.Width := 560;
    f.Height := 420;
    b := TButton.Create(f);
    b.Parent := f;
    b.Align := alBottom;
    b.Height := 32;
    b.Caption := 'Close';
    b.ModalResult := mrOk;
    b.Default := True;
    m := TMemo.Create(f);
    m.Parent := f;
    m.Align := alClient;
    m.ScrollBars := ssBoth;
    m.ReadOnly := True;
    m.WordWrap := False;
    m.Text := AText;
    f.ShowModal;
  finally
    f.Free;
  end;
end;

{ File > Backup / Copy collection：把整个集合目录复制到用户选的位置 }
procedure TSMMain.DoBackupCollection(const ATitle: string);
var
  dst: string;
  count: Integer;
begin
  if SuppressActions > 0 then
    Exit;
  if FMenuRoot = '' then
  begin
    MessageDlg(ATitle, 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  SaveDialog.Title := ATitle + ' - choose target folder';
  SaveDialog.DefaultExt := '';
  SaveDialog.Filter := '';
  SaveDialog.FileName := ExtractFileName(FMenuRoot) + '_backup';
  if not SaveDialog.Execute then
    Exit;
  dst := ExcludeTrailingPathDelimiter(ExpandFileName(SaveDialog.FileName));
  if dst = '' then
    Exit;
  if (dst = ExcludeTrailingPathDelimiter(ExpandFileName(FMenuRoot)))
    or DirectoryExists(dst) then
  begin
    MessageDlg(ATitle, 'Target folder already exists (or equals the source):' +
      LineEnding + dst, mtError, [mbOK], 0);
    Exit;
  end;
  count := CopyTreeFiles(FMenuRoot, dst);
  MessageDlg(ATitle,
    Format('%d files copied to:%s%s', [count, LineEnding, dst]),
    mtInformation, [mbOK], 0);
  LogLine(Format('menu: %s -> %s (%d files)', [ATitle, dst, count]));
end;

{ File > Delete collection：两次确认后删除当前集合目录（危险操作） }
procedure TSMMain.DoDeleteCollection;
var
  root: string;
  n: Integer;
begin
  if SuppressActions > 0 then
    Exit;
  if FMenuRoot = '' then
  begin
    MessageDlg('Delete collection', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  root := FMenuRoot;
  if MessageDlg('Delete collection',
    'Permanently delete the whole collection folder?' + LineEnding +
    root + LineEnding + LineEnding + 'This cannot be undone!',
    mtWarning, [mbYes, mbNo], 0) <> mrYes then
    Exit;
  if MessageDlg('Delete collection',
    'Are you absolutely sure? All elements, history and registries in' +
    LineEnding + root + LineEnding + 'will be destroyed.',
    mtWarning, [mbYes, mbNo], 0) <> mrYes then
    Exit;
  CloseCollectionRoot;
  n := DeleteTreeFiles(root);
  MessageDlg('Delete collection',
    Format('Deleted %d files from:%s%s', [n, LineEnding, root]),
    mtInformation, [mbOK], 0);
  LogLine(Format('menu: File > Delete collection -> %s (%d files)', [root, n]));
end;

{ File > Merge collection：界面 + 提示（真实合并未重建，按任务书允许） }
procedure TSMMain.DoMergeCollection;
var
  src: string;
begin
  if SuppressActions > 0 then
    Exit;
  if FMenuRoot = '' then
  begin
    MessageDlg('Merge collection', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  src := AskCollectionRoot('Merge collection - choose the source collection');
  if src = '' then
    Exit;
  MessageDlg('Merge collection',
    'Source: ' + src + LineEnding + 'Target: ' + FMenuRoot + LineEnding +
    LineEnding +
    'Merging two collections is not reconstructed yet. This dialog only '
    + 'records the source and target folders.',
    mtInformation, [mbOK], 0);
  LogLine('menu: File > Merge collection source=' + src + ' target=' + FMenuRoot);
end;

{ Learn > Outstanding queue：列出 info\Outstanding*.sub 里的待复习元素 }
procedure TSMMain.DoShowOutstandingQueue;
const
  QNames: array[0..2] of string =
    ('Outstanding.sub', 'OutstandingItems.sub', 'OutstandingTopics.sub');
var
  C: TSMCollection;
  t: TStringList;
  ids: TIntArray;
  fn: string;
  i, k: Integer;
begin
  if SuppressActions > 0 then
    Exit;
  if FMenuRoot = '' then
  begin
    MessageDlg('Outstanding queue', 'No collection is open.' + LineEnding +
      'Use File > Open collection first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  t := TStringList.Create;
  C := TSMCollection.Create(FMenuRoot);
  try
    C.Load;
    t.Add('Outstanding queue of ' + FMenuRoot);
    t.Add('');
    for k := 0 to High(QNames) do
    begin
      fn := IncludeTrailingPathDelimiter(FMenuRoot) + 'info' + PathDelim + QNames[k];
      if C.ReadInts(fn, ids) then
      begin
        t.Add(Format('%s - %d elements', [QNames[k], Length(ids)]));
        for i := 0 to High(ids) do
        begin
          if i >= 30 then
          begin
            t.Add('  ... (use the browser for the full list)');
            Break;
          end;
          t.Add(Format('  %d  %s', [ids[i], Trim(Copy(C.ElementText(ids[i]), 1, 60))]));
        end;
      end
      else
        t.Add(QNames[k] + ' - missing');
      t.Add('');
    end;
    LogLine('menu: Learn > Outstanding queue');
    ShowTextDialog('Outstanding queue', t.Text);
  finally
    C.Free;
    t.Free;
  end;
end;

{ Edit > Select all：转发给焦点所在编辑框 }
procedure TSMMain.DoSelectAll;
var
  e: TCustomEdit;
begin
  if SuppressActions > 0 then
    Exit;
  e := ActiveTextControl;
  if e <> nil then
  begin
    e.SelectAll;
    LogLine('menu: Edit > Select all in ' + e.Name);
    Exit;
  end;
  MessageDlg('Select all',
    'No text editor has focus. Click into an edit box first.',
    mtInformation, [mbOK], 0);
end;

{ Edit > Undo / Redo：元素窗口支持则转发，否则弹提示（当前 ElWind 无撤销栈） }
procedure TSMMain.DoUndoRedo(const AName: string);
begin
  if SuppressActions > 0 then
    Exit;
  MessageDlg(AName,
    AName + ' is forwarded to the element window when the element window '
    + 'supports it.' + LineEnding + LineEnding +
    'An undo stack inside the element window is not reconstructed yet '
    + 'in this build.',
    mtInformation, [mbOK], 0);
  LogLine('menu: Edit > ' + AName + ' (hint: no undo stack yet)');
end;

procedure TSMMain.MIUndoClick(Sender: TObject);
begin
  DoUndoRedo('Undo');
end;

procedure TSMMain.MIRedoClick(Sender: TObject);
begin
  DoUndoRedo('Redo');
end;

procedure TSMMain.MISelectAllClick(Sender: TObject);
begin
  DoSelectAll;
end;

procedure TSMMain.MIFindNextClick(Sender: TObject);
begin
  OpenMenuForm('find', 'Find next', True);
end;

procedure TSMMain.MIFindPrevClick(Sender: TObject);
begin
  OpenMenuForm('find', 'Find previous', True);
end;

'''
rep('procedure TSMMain.DumpMenuTable(const AFileName: string);',
    NEW_IMPL + 'procedure TSMMain.DumpMenuTable(const AFileName: string);')

# ------------------------------------------------- 11. self-test updates
rep("""    Check('extras-built',
      (FMICloseCollection <> nil) and (FMICutText <> nil) and (FMICopyText <> nil)
      and (FMIPasteText <> nil) and (FMIElementWindow <> nil),
      'Close collection / Cut / Copy / Paste / Element window 全部存在');""",
    """    Check('extras-built',
      (FMICloseCollection <> nil) and (FMICutText <> nil) and (FMICopyText <> nil)
      and (FMIPasteText <> nil) and (FMIElementWindow <> nil)
      and (FMUndo <> nil) and (FMRedo <> nil) and (FMSelectAll <> nil)
      and (FMIFindNext <> nil) and (FMIFindPrev <> nil),
      'Close collection / Cut / Copy / Paste / Element window / Undo / Redo / '
      + 'Select all / Find next / Find previous 全部存在');""")

rep("""    Check('added-tag-count', CountTag(TheMainMenu.Items, MENU_TAG_ADDED) = 6,
      Format('tag=2 的项 %d 个（运行时补的：5 个入口 + 1 个分隔符）',
        [CountTag(TheMainMenu.Items, MENU_TAG_ADDED)]));""",
    """    Check('added-tag-count', CountTag(TheMainMenu.Items, MENU_TAG_ADDED) = 11,
      Format('tag=2 的项 %d 个（运行时补的：10 个入口 + 1 个分隔符）',
        [CountTag(TheMainMenu.Items, MENU_TAG_ADDED)]));""")

# OpenMenuForm must stay quiet under suppression (self-test clicks stubs).
rep('''procedure TSMMain.OpenMenuForm(const AKey, ATitle: string; ANeedsCollection: Boolean);
begin
  if ANeedsCollection and (FMenuRoot = '') then''',
    '''procedure TSMMain.OpenMenuForm(const AKey, ATitle: string; ANeedsCollection: Boolean);
begin
  { 自检/--menuclick 静音期间不弹模态对话框（与 DispatchAction 的静音语义一致） }
  if SuppressActions > 0 then
    Exit;
  if ANeedsCollection and (FMenuRoot = '') then''')

assert src != orig
out = src.replace('\n', eol) if eol == '\r\n' else src
with open(PATH, 'wb') as f:
    f.write(out.encode('utf-8'))

print('patched OK: %d chars -> %d chars' % (len(orig), len(src)))
print('wired handlers: %d + 5 runtime menu items' % len(B))
