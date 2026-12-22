program ui_archive_workflow;
{$mode objfpc}{$H+}
{ Exercise the real form's event bindings, job timer and listing together.
  The runner supplies a private home for settings, recent files and icons. }
uses
  cthreads, Interfaces, Forms, SysUtils, Classes, Controls, LCLType, BGRABitmap,
  tyControls.TreeView, tyControls.Edit, tyControls.GlyphButtons,
  tzip.i18n, tzip.api, tzip.engine,
  tzip.commands, tzip.ui.arclist, tzip.main;

var
  Window: TMainForm;
  Tree: TTyTreeView;
  List: TArcListView;
  Filter: TTyEdit;
  Home: string;
  Passes: Integer;

procedure Check(ACond: Boolean; const AMsg: string);
begin
  if not ACond then raise Exception.Create(AMsg);
  Inc(Passes);
end;

function TestIcon(const APath, AExtension: string; ASize: Integer;
  AFolder: Boolean): TBGRABitmap;
begin
  Result := TBGRABitmap.Create(ASize, ASize);
end;

procedure WriteFile(const AName: string);
var
  Text: TStringList;
begin
  ForceDirectories(ExtractFileDir(Home + AName));
  Text := TStringList.Create;
  try
    Text.Add(AName);
    Text.SaveToFile(Home + AName);
  finally Text.Free; end;
end;

procedure MakeZip(const AName: string; const AFiles: array of string);
var
  Paths: TStringList;
  Inputs: TZInputSet;
  Err, P: string;
  R: Integer;
begin
  Paths := TStringList.Create;
  try
    for P in AFiles do Paths.Add(Home + P);
    Inputs := TzCollectInputs(Paths, '');
    try
      R := TzCreateArchive(Home + AName, TzCreateSettingsFor('zip'), Inputs.Recs, Err);
      Check(R = TZ7Z_OK, 'create ' + AName + ': ' + Err);
    finally TzInputSetFree(Inputs); end;
  finally Paths.Free; end;
end;

function Row(const AName: string): Integer;
var
  I: Integer;
begin
  for I := 0 to List.ItemCount - 1 do
    if List.Source.ArcCellText(I, Ord(ascName)) = AName then Exit(I);
  Result := -1;
end;

function Folder(const AName: string): TTyTreeNodeItem;
var
  I: Integer;
begin
  for I := 0 to Tree.Items.Count - 1 do
    if Tree.Items[I].Text = AName then Exit(Tree.Items[I]);
  raise Exception.Create('missing tree node ' + AName);
end;

procedure AwaitListing(const AName: string; ACount: Integer);
var
  Deadline: QWord;
begin
  Deadline := GetTickCount64 + 10000;
  repeat
    Application.ProcessMessages;
    if (List.ItemCount = ACount) and (Row(AName) >= 0) then Break;
    if GetTickCount64 >= Deadline then
      raise Exception.CreateFmt('waiting for %s in %d rows, got %d',
        [AName, ACount, List.ItemCount]);
    Sleep(5);
  until False;
  Check((Window.ListingCount = ACount) and (Row('..') = 0),
    'the list and its data source agree, with the parent first');
end;

procedure Activate(const AName: string);
var
  I: Integer;
begin
  I := Row(AName);
  Check(I >= 0, 'missing list item ' + AName);
  List.OnItemActivate(List, I);
end;

procedure ClickHistory(const AHint: string);
var
  I: Integer;
  Button: TTyGlyphButton;
begin
  for I := 0 to Window.ComponentCount - 1 do
    if Window.Components[I] is TTyGlyphButton then
    begin
      Button := TTyGlyphButton(Window.Components[I]);
      if Button.Hint <> AHint then Continue;
      Check(Button.Enabled, 'history button enabled: ' + AHint);
      Button.Click;
      Exit;
    end;
  raise Exception.Create('missing history button: ' + AHint);
end;

procedure NavigateSortFilter;
var
  Before: Integer;
  Key: Word;
begin
  Tree.FocusedNode := Folder('alpha').Node;
  AwaitListing('zebra.txt', 4);
  Before := Row('zebra.txt');
  List.ItemIndex := Before;
  List.OnColumnClick(List, Ord(ascName));
  Check((Row('zebra.txt') <> Before) and (List.ItemIndex = Row('zebra.txt')),
    'sorting moves the row but keeps the selected file');

  Filter.Text := 'apple';
  Filter.Text := 'zebra';
  AwaitListing('zebra.txt', 2);
  Check((Row('apple.txt') < 0) and (List.ItemIndex = Row('zebra.txt')),
    'the final filter wins and the selected file stays focused');
  Filter.Text := '';
  AwaitListing('apple.txt', 4);
  Check(List.ItemIndex = Row('zebra.txt'), 'clearing the filter restores the selected path');

  List.ItemIndex := Row('deep');
  Key := VK_RETURN;
  List.OnKeyDown(List, Key, []);
  Check(Key = 0, 'the list consumes Enter once');
  AwaitListing('leaf.txt', 2);
  Check(Tree.Selected = Folder('deep').Node, 'list activation synchronizes the tree');
  Key := VK_BACK;
  List.OnKeyDown(List, Key, []);
  Check(Key = 0, 'the list consumes Backspace once');
  AwaitListing('apple.txt', 4);
  Check(Tree.Selected = Folder('alpha').Node, 'going up selects the parent in the tree');
  Tree.FocusedNode := Folder('beta').Node;
  AwaitListing('other.txt', 2);
  Check(Row('zebra.txt') = -1, 'switching siblings leaves no previous rows');
  Activate('..');
  AwaitListing('inner.zip', 4);
end;

procedure NestedAndReopen;
begin
  Activate('inner.zip');
  AwaitListing('nested.txt', 2);
  Check(Row('alpha') < 0, 'opening a nested archive replaces the outer listing');
  Activate('..');
  AwaitListing('inner.zip', 4);
  Check(Row('nested.txt') < 0, 'up returns to the outer archive');
  ClickHistory(rsMenuBack);
  AwaitListing('nested.txt', 2);
  Check(Tree.Items.Count = 1, 'back restores the nested tree');
  ClickHistory(rsMenuForward);
  AwaitListing('inner.zip', 4);
  Check(Folder('alpha').Node <> nil, 'forward restores outer folders');
  Activate('..');
  Check(not List.Visible, 'up at the root returns to files');
  Application.OnDropFiles(Application, [Home + 'second.zip']);
  AwaitListing('second.txt', 2);
  Check((Row('inner.zip') < 0) and (Tree.Items.Count = 1),
    'a new archive replaces both the old list and the old tree');
end;

begin
  try
    SetMultiByteConversionCodePage(CP_UTF8);
    DefaultSystemCodePage := CP_UTF8;
    Home := IncludeTrailingPathDelimiter(GetUserDir);
    Check((ParamCount = 0) and
      (Pos('ui-home.', ExtractFileName(ExcludeTrailingPathDelimiter(Home))) = 1) and
      (Home = IncludeTrailingPathDelimiter(GetTempDir(False))) and
      (Pos(Home, TzConfigDir) = 1), 'run with a private HOME and TMPDIR');
    RequireDerivedFormResource := False;
    Application.Initialize;
    Check(TzLoadLibrary(ParamStr(0)), 'load the test engine');
    WriteFile('alpha/apple.txt');
    WriteFile('alpha/zebra.txt');
    WriteFile('alpha/deep/leaf.txt');
    WriteFile('beta/other.txt');
    WriteFile('nested.txt');
    WriteFile('second.txt');
    MakeZip('inner.zip', ['nested.txt']);
    MakeZip('first.zip', ['alpha', 'beta', 'inner.zip']);
    MakeZip('second.zip', ['second.txt']);

    TzInstallTestIconProvider(@TestIcon);
    Window := TMainForm.Create(nil);
    try
      Tree := Window.FindComponent('ArcNavTree') as TTyTreeView;
      List := Window.FindComponent('ArcList') as TArcListView;
      Filter := Window.FindComponent('FilterEdit') as TTyEdit;
      Check(not Window.Visible, 'the test runs without showing a window');
      Application.OnDropFiles(Application, [Home + 'first.zip']);
      Window.OnDropFiles(Window, [Home + 'first.zip']);
      AwaitListing('inner.zip', 4);
      NavigateSortFilter;
      NestedAndReopen;
      Check(not Window.Visible, 'navigation never requires a visible window');
    finally Window.Free; end;
    Check(not Assigned(Application.OnDropFiles), 'closing removes the file-open handler');
    Check(not DirectoryExists(Home + 'TyZip-' + IntToStr(GetProcessID)),
      'closing releases the nested archive and its session directory');
    Check(FileExists(Home + 'first.zip') and FileExists(Home + 'second.zip'),
      'both original archives survive closing the window');
    WriteLn(Format('PASSED %d, FAILED 0', [Passes]));
  except
    on E: Exception do
    begin
      WriteLn('FAIL ', E.Message);
      Halt(1);
    end;
  end;
end.
