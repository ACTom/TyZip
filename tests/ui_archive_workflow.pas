program ui_archive_workflow;
{$mode objfpc}{$H+}
{$modeswitch objectivec1}
{ Exercise the real form's event bindings, job timer and listing together.
  The runner supplies a private home for settings, recent files and icons. }
uses
  cthreads, Interfaces, CocoaAll, CocoaPrivate, Forms, Dialogs, tyControls.Dialogs, tyControls.Dialogs.FileDialog, SysUtils, Classes, Controls, ExtCtrls, Graphics, LCLType, LMessages, LCLIntf, BGRABitmap,
  tyControls.Form, tyControls.Types, tyControls.Controller, tyControls.Columns, tyControls.ListView.Layout, tyControls.TreeView, tyControls.Edit, tyControls.GlyphButtons,
  ComCtrls, tyControls.ProgressBar, SynEdit, SynEditTypes, SynHighlighterIni, tzip.i18n, tzip.api, tzip.engine,
  tyControls.Button, tyControls.ComboBox, tyControls.CheckBox, tyControls.TyLabel, tzip.dialogs, tzip.preview.pane,
  tzip.commands, tzip.ui.arclist, tzip.ui.workspace, tzip.settings, tzip.main;

type
  TArcListAccess = class(TArcListView);
  TComboAccess = class(TTyComboBox);
  TWinControlAccess = class(TWinControl);
  TTestWindow = class(TMainForm)
  protected
    procedure StartArchiveDragOut; override;
  public
    DragStarts: Integer;
    PaintedName: string;
    procedure ObserveDetailsPaint(Sender: TObject);
    property Engine: TTyChromeEngine read FEngine;
  end;

var
  Window: TTestWindow;
  Tree: TTyTreeView;
  List: TArcListView;
  Filter: TTyEdit;
  Home: string;
  Passes: Integer;

procedure TTestWindow.StartArchiveDragOut;
begin
  { Stop at the handoff to AppKit. The hidden window has no native mouse event. }
  Inc(DragStarts);
end;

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

procedure CheckWelcomeChrome;
var
  Welcome: TComponent;
  Bar: TTyTitleBar;
begin
  Welcome := Window.FindComponent('Welcome');
  Bar := Welcome.FindComponent('WelcomeTitleBar') as TTyTitleBar;
  Check(Assigned(Bar) and Bar.Secondary and (Bar.Top = 0) and
    (Bar.Parent.Top = 0) and (Bar.Parent.Parent = Window) and
    (Bar.Height = Window.TitleBar.Height) and (Bar.Parent.Align = alLeft) and
    (Window.TitleBar.Parent.Align = alClient) and Bar.Parent.Visible,
    'welcome left panel and both title bars start at the window top');
  Check(TyDefaultController.Metric('--caption-button-margin', 0) = 20,
    'the system buttons are inset from the window edge');
end;

procedure CheckOpeningView;
var
  Welcome: TControl;
  Title, Detail: TTyLabel;
  Bar: TTyProgressBar;
  Pause, Cancel: TTyButton;
begin
  Welcome := Window.FindComponent('Welcome') as TControl;
  Title := Window.FindComponent('BusyOverlayTitle') as TTyLabel;
  Detail := Window.FindComponent('BusyOverlayDetail') as TTyLabel;
  Bar := Window.FindComponent('BusyOverlayBar') as TTyProgressBar;
  Pause := Window.FindComponent('BusyOverlayPause') as TTyButton;
  Cancel := Window.FindComponent('BusyOverlayCancel') as TTyButton;
  Check(not Welcome.Visible and
    not (Welcome.FindComponent('WelcomeTitleBar') as TControl).Parent.Visible and
    not (Welcome.FindComponent('RecentSearch') as TControl).Visible,
    'opening replaces the welcome list, intro and search together');
  Check(Title.Parent.Visible and (Title.Caption = 'first.zip') and
    (Title.Alignment = taCenter) and (Title.EllipsisPosition = tepPathEllipsis),
    'opening keeps the archive name prominent, including its extension');
  Check(not (Window.FindComponent('BusyOverlayCurrent') as TControl).Visible and
    not (Window.FindComponent('BusyOverlayFiles') as TControl).Visible,
    'the first frame has no file statistics over the archive name');
  Check(Bar.Visible and (Bar.Style = pbstMarquee) and
    not (Window.FindComponent('BusyOverlaySpin') as TControl).Visible,
    'opening shows one moving bar until the entry count is known');
  Check(Pause.Visible and Cancel.Visible and (Pause.Top > Bar.Top) and
    (Cancel.Left > Pause.Left) and Title.Parent.ClientRect.Contains(Cancel.BoundsRect),
    'pause and cancel are available below the progress bar');
  Pause.Click;
  Check((Detail.Caption = rsDlgPaused) and not Bar.AnimationsEnabled,
    'pausing the open also stops the progress animation');
  Pause.Click;
  Check(Bar.AnimationsEnabled and (Detail.Caption <> rsDlgPaused),
    'resuming the open restores the running state');
end;

procedure CheckTitleBar;
var
  Bar, Side: TTyCustomTitleBar;
  Toggle: TTyGlyphButton;
  Heading, Icon, Extract: TControl;
  I: Integer;
  P: TPoint;

  procedure CheckDrag(ABar: TTyCustomTitleBar; AtPoint: TPoint; const AMessage: string);
  var
    Pos: LPARAM;
    Started: Boolean;
  begin
    Pos := MakeLParam(AtPoint.X, AtPoint.Y);
    ABar.Perform(LM_LBUTTONDOWN, MK_LBUTTON, Pos);
    Started := Window.Engine.Dragging;
    ABar.Perform(LM_LBUTTONUP, 0, Pos);
    Check(Started and not Window.Engine.Dragging, AMessage);
  end;

begin
  Bar := Window.TitleBar;
  Side := Window.FindComponent('SidebarTitleBar') as TTyTitleBar;
  Check(not (Window.FindComponent('Welcome').FindComponent('WelcomeTitleBar') as
    TTyTitleBar).Parent.Visible, 'opening an archive hides the entire welcome column');
  Check(Assigned(Side) and Side.Secondary and not Bar.Secondary and
    (Bar.Parent = List.Parent.Parent) and (Side.Parent = Tree.Parent) and
    (Side.Height = Bar.Height), 'the sidebar and workspace have separate, linked title bars');
  { The hidden form does not align its children until first show. }
  Bar.Align := alNone;
  Bar.Width := 1059;
  Bar.OnResize(Bar);
  Heading := Bar.FindComponent('WorkspaceTitle') as TTyLabel;
  Icon := nil;
  for I := 0 to Bar.ControlCount - 1 do
    if Bar.Controls[I] is TImage then Icon := Bar.Controls[I];
  Check(Assigned(Icon) and Icon.Visible and Heading.Visible and (Heading.Width > 0),
    'the open archive has a title and icon on the title bar');
  P := Heading.BoundsRect.CenterPoint;
  CheckDrag(Bar, P, 'the archive name starts a window drag');
  CheckDrag(Bar, Icon.BoundsRect.CenterPoint, 'the archive icon starts a window drag');
  CheckDrag(Bar, Point(Heading.Left - 3, P.Y), 'the gap between icon and name is draggable');
  CheckDrag(Side, Point(108, P.Y), 'the left title bar drags the same window');
  Check(Bar.ControlAtPos(P, [capfAllowDisabled, capfAllowWinControls]) = Heading,
    'the full archive name is still available on hover');
  Extract := Window.FindComponent('ExtractButton') as TTyGlyphButton;
  Check(Bar.ControlAtPos(Extract.BoundsRect.CenterPoint, [capfAllowWinControls]) = Extract,
    'the extract button remains interactive');
  Toggle := Window.FindComponent('ShowSidebar') as TTyGlyphButton;
  Check(not Toggle.Visible and Side.Parent.Visible and (Icon.Left < 40),
    'an open sidebar keeps the workspace title next to the divider');
  (Side.FindComponent('HideSidebar') as TTyGlyphButton).Click;
  Check(not Side.Parent.Visible and Toggle.Visible and (Icon.Left > Toggle.Left + Toggle.Width),
    'the folded title clears the sidebar button');
  CheckDrag(Bar, Heading.BoundsRect.CenterPoint, 'the folded title still starts a window drag');
  Toggle.Click;
  Check(Side.Parent.Visible and Side.Secondary and not Toggle.Visible,
    'reopening the sidebar restores its own title bar');
  Bar.Align := alTop;
end;

procedure CheckSidebarSelection;
var
  Shot: TBitmap;
  Inside, Edge: TColor;
begin
  Shot := TBitmap.Create;
  try
    Shot.SetSize(218, 130);
    Tree.RenderTo(Shot.Canvas, Rect(0, 0, Shot.Width, Shot.Height), 96);
    Inside := Shot.Canvas.Pixels[165, 18];
    Edge := Shot.Canvas.Pixels[7, 18];
    Check((Inside <> Edge) and (Blue(Inside) > Red(Inside)) and
      ((TyDefaultController.Mode = 'dark') or (Red(Inside) > 160)),
      'the folder highlight is inset and uses a pale blue in light mode');
  finally Shot.Free; end;
end;

procedure CheckSidebarScroll;
const
  Distance = 16;
  LongName = 'Horizontal scrolling in a folder with a long name';
var
  Sidebar: TWorkspaceTree;
  Shot: TBitmap;
  RootX, FolderX: Integer;

  function TextLeft(ARow: Integer): Integer;
  var
    X, Y, Middle: Integer;
    Background: TColor;
  begin
    Middle := ARow * Sidebar.DefaultNodeHeight + Sidebar.DefaultNodeHeight div 2;
    Background := Shot.Canvas.Pixels[20, Middle];
    for X := 21 to Shot.Width - 21 do
      for Y := Middle - 7 to Middle + 7 do
        if Shot.Canvas.Pixels[X, Y] <> Background then Exit(X);
    raise Exception.Create('missing sidebar caption');
  end;

begin
  Sidebar := TWorkspaceTree.Create(nil);
  Shot := TBitmap.Create;
  try
    Sidebar.Parent := Tree.Parent;
    Sidebar.StyleOverride := Tree.StyleOverride;
    Sidebar.SetBounds(0, 0, 218, 130);
    Sidebar.ShowRoot := False;
    Sidebar.ShowTreeLines := False;
    Sidebar.ShowButtons := False;
    Sidebar.HideSelection := False;
    Sidebar.Items.Add(nil, LongName + '.zip');
    Sidebar.Items.AddChild(Sidebar.Items[0], LongName);
    Sidebar.Items[0].Expanded := True;
    Sidebar.Selected := Sidebar.Items[1].Node;
    Shot.SetSize(Sidebar.Width, Sidebar.Height);
    Sidebar.RenderTo(Shot.Canvas, Sidebar.ClientRect, 96);
    RootX := TextLeft(0);
    FolderX := TextLeft(1);
    Sidebar.HScroll.Position := Distance;
    Sidebar.RenderTo(Shot.Canvas, Sidebar.ClientRect, 96);
    Check((Sidebar.ScrolledLeft = Distance) and (TextLeft(0) = RootX - Distance),
      'the archive caption tracks the horizontal scroll bar');
    Check(TextLeft(1) = FolderX - Distance,
      'the selected folder caption scrolls by the same distance as the archive');
  finally
    Shot.Free;
    Sidebar.Free;
  end;
end;

procedure CheckDialogLabels(Parent: TWinControl);
var
  I, W, H: Integer;
  L: TTyLabel;
begin
  for I := 0 to Parent.ControlCount - 1 do
    if Parent.Controls[I] is TTyLabel then
    begin
      L := TTyLabel(Parent.Controls[I]);
      if L.Caption = '' then Continue;
      L.MeasureCaption(96, L.Width, W, H);
      Check((W <= L.Width) and (H <= L.Height), 'dialog label fits: ' + L.Caption);
    end
    else if Parent.Controls[I] is TWinControl then
      CheckDialogLabels(TWinControl(Parent.Controls[I]));
end;

procedure CheckArchiveOptionSpacing(Parent: TWinControl);
var
  I, PreviousTop: Integer;
  C: TControl;
begin
  PreviousTop := -1;
  for I := 0 to Parent.ControlCount - 1 do
  begin
    C := Parent.Controls[I];
    if C is TWinControl then CheckArchiveOptionSpacing(TWinControl(C));
    if not C.Visible or not (C is TTyLabel) then Continue;
    if C.Caption = rsDlgThreads then PreviousTop := C.Top;
    if (C.Caption = rsDlgPasses) and (PreviousTop >= 0) then
      Check((C.Top > PreviousTop) and (C.Top - PreviousTop <= 48),
        'ZIP passes follows threads without leaving space for hidden LZMA controls');
  end;
end;

procedure CheckFileDialog(D: TTyCustomFileDialog);
var
  F: TTyFileDialogForm;
  I: Integer;
  Primary: Boolean;
begin
  try
    D.InitialDir := Home;
    F := D.BuildForm;
    try
      Primary := False;
      for I := 0 to F.ButtonCount - 1 do
        if F.Buttons[I].Default then
          Primary := (F.Buttons[I].StyleClass = 'primary') and (F.Buttons[I].ModalResult = mrOK);
      Check(Primary and (F.ShellList.Header.Height >= 32) and (F.ShellList.RowHeight >= 34),
        'file choosers have a primary action and a readable header and rows');
    finally F.Free; end;
  finally D.Free; end;
end;

procedure CheckWorkspaceStyles;
var
  Style: TTyStyleSet;
  Rule: TControl;
  Prompt: TTextPromptForm;
  MessageDlg: TTyDialog;
  CreateDlg: TNewArchiveDialog;
  SettingsDlg: TSettingsForm;
begin
  Rule := WorkspaceRule(Window, 0, 0, 200, 1);
  try
    Check(Rule.Height = 1, 'navigation and preview rules stay one pixel high');
  finally Rule.Free; end;
  Style := TyDefaultController.Model.ResolveStyle('TyBreadcrumbItem', '', []);
  Check(Style.FontSize >= 11, 'breadcrumb text is as legible as the file list');
  Style := TyDefaultController.Model.ResolveStyle('TyMenuItem', '', []);
  Check((Style.FontSize >= 11) and (Style.Padding.Top + Style.Padding.Bottom >= 14),
    'popup items have readable text and vertical space');
  Style := TyDefaultController.Model.ResolveStyle('TyLabel', '', []);
  Check(Style.FontSize >= 11, 'dialog text uses the workspace body size');
  Prompt := TTextPromptForm.Create(Window, 'Rename',
    'Name of the file in this archive' + LineEnding + 'A second line of instructions', 'example.txt');
  try
    Check((Prompt.TitleBar.Height >= Prompt.Px(40)) and
      (Prompt.Buttons[0].Height >= Prompt.Px(32)), 'dialog chrome has room for the larger type');
    Check(Prompt.Buttons[0].Default and (Prompt.Buttons[0].StyleClass = 'primary') and
      Prompt.Buttons[1].Cancel, 'the primary action matches the default and keeps Cancel');
    Check(Prompt.ActiveControl.Top >= Prompt.ActiveControl.Parent.Controls[0].BoundsRect.Bottom,
      'a multiline prompt fits above its input');
    CheckDialogLabels(Prompt);
  finally Prompt.Free; end;
  MessageDlg := TzBuildMessageDialog('Continue?', mtConfirmation, [mbYes, mbNo, mbCancel]);
  try
    Check(MessageDlg.Buttons[0].Default and (MessageDlg.Buttons[0].StyleClass = 'primary') and
      (MessageDlg.Buttons[0].ModalResult = mrYes) and (MessageDlg.Buttons[2].ModalResult = mrCancel),
      'confirmation dialogs share the primary action and keep their modal results');
  finally MessageDlg.Free; end;
  CheckFileDialog(TZipOpenDialog.Create(Window));
  CheckFileDialog(TZipSaveDialog.Create(Window));
  CreateDlg := TNewArchiveDialog.Create(Window, 2, Home + 'example.zip', 'zip');
  try
    Application.ProcessMessages;
    CheckDialogLabels(CreateDlg);
    CheckArchiveOptionSpacing(CreateDlg);
  finally CreateDlg.Free; end;
  SettingsDlg := TSettingsForm.Create(Window, DefaultSettings, Home);
  try
    Application.ProcessMessages;
    CheckDialogLabels(SettingsDlg);
  finally SettingsDlg.Free; end;
end;

procedure TTestWindow.ObserveDetailsPaint(Sender: TObject);
var
  L: TTyLabel;
begin
  { LCL also calls OnPaint when Cocoa clips the label out of a partial redraw. }
  L := Sender as TTyLabel;
  if NSView(L.Parent.Handle).lclContentView.needsToDrawRect(
    NSMakeRect(L.Left, L.Top, L.Width, L.Height)) then PaintedName := L.Caption;
end;

procedure CheckDetailsRepaint;
var
  Host: TForm;
  Pane: TPreviewPane;
  Details: TWinControl;
  View: NSView;
  Item: TListingItem;
begin
  Host := TForm.CreateNew(nil);
  try
    Host.SetBounds(0, 0, 400, 650);
    Pane := TPreviewPane.Create(Host);
    Pane.Align := alClient;
    Pane.Parent := Host;
    Details := Pane.FindComponent('ArchiveDetails') as TWinControl;
    Details.SetBounds(0, 0, Pane.Width, Details.Height);
    (Details.FindComponent('DetailsName') as TTyLabel).OnPaint := @Window.ObserveDetailsPaint;
    Pane.ShowArchive('sample.zip', 'zip', 101, 54, 2, False);
    { Draw into the hidden window's backing store. After the first frame only
      service redraws requested by the pane, never force a full repaint. }
    NSView(Pane.Handle).setHidden(False);
    NSView(Details.Handle).setHidden(False);
    View := NSView(Details.Handle).lclContentView;
    View.window.display;
    View.displayIfNeeded;
    Check(Window.PaintedName = 'sample.zip', 'the archive name is painted initially');
    Item := Default(TListingItem);
    Item.Name := 'first.txt';
    Pane.ClearDetails;
    Pane.ShowDetails(Item, '', '12345678');
    View.displayIfNeeded;
    Check(Window.PaintedName = Item.Name, 'selecting a file replaces the painted archive name');
    Item.Name := 'second.txt';
    Pane.ClearDetails;
    Pane.ShowDetails(Item, '', '87654321');
    View.displayIfNeeded;
    Check(Window.PaintedName = Item.Name, 'switching files repaints details without resizing');
    Pane.ClearDetails;
    Pane.ShowArchive('sample.zip', 'zip', 101, 54, 2, False);
    View.displayIfNeeded;
    Check(Window.PaintedName = 'sample.zip', 'clearing selection repaints the archive name');
  finally Host.Free; end;
end;

procedure CheckTextPreview;
var
  Pane: TPreviewPane;
  Normal, Wrapped: TSynEdit;
  Card, Details: TWinControl;
  OldMode: string;

  procedure CheckMode(const Mode: string);
  var
    Ink, Bg, Value: TColor;
  begin
    TyDefaultController.Mode := Mode;
    Pane.ApplyThemePalette;
    Bg := Normal.Color;
    Ink := Normal.Font.Color;
    Value := (Normal.Highlighter as TSynIniSyn).TextAttri.Foreground;
    Check((Normal.Gutter.Color = Bg) and (Wrapped.Color = Bg) and
      (Wrapped.Gutter.Parts[1].MarkupInfo.Background = Bg),
      Mode + ' preview has one surface behind text and line numbers');
    Check((Value = (Wrapped.Highlighter as TSynIniSyn).TextAttri.Foreground) and
      (Blue(Value) > Red(Value)) and (Value <> Ink) and
      ((Blue(Bg) < Blue(Ink)) = (Mode = 'dark')),
      Mode + ' INI values use a cool highlight in both editors');
  end;

  procedure CheckToolbar(W: Integer);
  begin
    { The hidden form does not automatically align its children. }
    Pane.Bar.Width := W;
    Pane.Bar.OnResize(Pane.Bar);
    Check((Pane.EncCombo.Left >= 0) and (Pane.EncCombo.BoundsRect.Right <= Pane.WrapButton.Left)
      and (Pane.WrapButton.BoundsRect.Right <= Pane.LangCombo.Left)
      and (Pane.LangCombo.BoundsRect.Right <= W), 'text tools fit at width ' + IntToStr(W));
  end;

begin
  OldMode := TyDefaultController.Mode;
  Pane := TPreviewPane.Create(nil);
  try
    Pane.Align := alNone;
    Pane.Parent := Window;
    Pane.SetBounds(0, 0, 316, 650);
    Pane.ShowText('sample.ini', TBytes.Create(65, 61, 66), 0, False);
    Normal := Pane.FindComponent('PreviewEdit') as TSynEdit;
    Wrapped := Pane.FindComponent('PreviewWrapEdit') as TSynEdit;
    Card := Pane.Bar.Parent;
    Check((Card <> Pane) and (Card = Normal.Parent) and (Card = Wrapped.Parent)
      and Card.Visible and (Card.BorderSpacing.Left = 20) and (Card.BorderSpacing.Right = 20),
      'both editors and their toolbar sit inside the inset preview');
    Check((Normal.ExtraLineSpacing > 0) and (Normal.ExtraLineSpacing = Wrapped.ExtraLineSpacing)
      and not (eoScrollPastEof in Normal.Options + Wrapped.Options),
      'short text has breathing room without scrolling past the last line');
    CheckMode('light');
    CheckMode('dark');
    CheckMode('light');
    Pane.Height := 460;
    Pane.Resize;
    Details := Pane.FindComponent('ArchiveDetails') as TWinControl;
    Check(Pane.ClientHeight - Pane.TitleLabel.Parent.Height - Details.Height -
      Card.BorderSpacing.Bottom - Pane.Bar.Height - Normal.BorderSpacing.Top -
      Normal.BorderSpacing.Bottom >= 70, 'short panes leave room for text and scrollbars');
    CheckToolbar(486);
    Check(Pane.WrapButton.ShowCaption, 'wide toolbars label the wrap icon');
    CheckToolbar(274);
    CheckToolbar(150);
    Check((Pane.EncCombo.Width >= TComboAccess(Pane.EncCombo).FieldWidthFor('UTF-8')) and
      (Pane.LangCombo.Width >= TComboAccess(Pane.LangCombo).FieldWidthFor('INI')),
      'the minimum preview width still shows UTF-8 and INI in full');
    Check((Pane.WrapButton.GlyphName <> '') and not Pane.WrapButton.ShowCaption,
      'a narrow toolbar retains the wrap icon');
    Pane.WrapButton.Click;
    Check(Wrapped.Visible and not Normal.Visible and (Wrapped.Lines.Text = Normal.Lines.Text),
      'the wrap button switches between identical text views');
    Pane.ShowHintText('loading');
    Check(not Card.Visible and not Pane.Bar.Visible, 'hints remove the entire text surface');
  finally
    Pane.Free;
    TyDefaultController.Mode := OldMode;
  end;
end;

procedure CheckImagePreview;
var
  Pane: TPreviewPane;
  Img: TImage;
  Bar, Details: TWinControl;
  Fit, ControlsAt: TRect;
  Handled: Boolean;
  Shot: TBitmap;
  Source: TBGRABitmap;
  ZoomIn, ZoomFit: TTyGlyphButton;
  Style: TTyStyleSet;
  Item: TListingItem;

  procedure PaintImage;
  begin
    Shot.SetSize(Img.Width, Img.Height);
    Shot.Canvas.Brush.Color := clLime;
    Shot.Canvas.FillRect(Img.ClientRect);
    Img.Perform(LM_PAINT, WPARAM(Shot.Canvas.Handle), 0);
  end;

  procedure CheckBarCorners(AColor: TColor);
  begin
    Shot.SetSize(Bar.Width, Bar.Height);
    Shot.Canvas.Brush.Color := clLime;
    Shot.Canvas.FillRect(Bar.ClientRect);
    TWinControlAccess(Bar).PaintWindow(Shot.Canvas.Handle);
    Check((Shot.Canvas.Pixels[0, 0] = AColor) and
      (Shot.Canvas.Pixels[Bar.Width - 1, 0] = AColor) and
      (Shot.Canvas.Pixels[0, Bar.Height - 1] = AColor) and
      (Shot.Canvas.Pixels[Bar.Width - 1, Bar.Height - 1] = AColor),
      'all four toolbar corners show the image at the current zoom');
  end;

begin
  Pane := TPreviewPane.Create(nil);
  Shot := TBitmap.Create;
  try
    Pane.Align := alNone;
    Pane.Parent := Window;
    Pane.SetBounds(0, 0, 316, 650);
    Details := Pane.FindComponent('ArchiveDetails') as TWinControl;
    Details.Width := Pane.ClientWidth;
    Item := Default(TListingItem);
    Item.Name := 'camp.png';
    Pane.ShowDetails(Item, '', '');
    { The toolbar corners are over red at Fit and over the blue band at 1:1. }
    Source := TBGRABitmap.Create(800, 600, clRed);
    Source.Canvas.Brush.Color := clBlue;
    Source.Canvas.FillRect(220, 0, 580, 600);
    Pane.ShowImage(Source, Item.Name);
    Img := Pane.FindComponent('PreviewImage') as TImage;
    Bar := Pane.FindComponent('PreviewZoomBar') as TWinControl;
    Fit := Img.BoundsRect;
    Check(not Pane.Bar.Visible and Assigned(Bar) and not Bar.Visible,
      'image preview has no permanent toolbar');
    Check((Fit.Top <= 56) and (Fit.Left = 20) and
      (Abs(Pane.ClientHeight - Details.Height - Fit.Bottom) <= 6),
      'the fitted 4:3 picture has no space reserved for the hidden toolbar');
    PaintImage;
    Check((Shot.Canvas.Pixels[0, 0] = clLime) and
      (Shot.Canvas.Pixels[Img.Width - 1, Img.Height - 1] = clLime) and
      (Shot.Canvas.Pixels[10, 10] = clRed), 'preview clips the corners of the displayed image');
    Img.Perform(CM_MOUSEENTER, 0, 0);
    Check(Bar.Visible and Fit.Contains(Bar.BoundsRect) and (Img.BoundsRect = Fit),
      'hover overlays zoom controls inside the picture without moving it');
    ZoomIn := Pane.FindComponent('PreviewZoomIn') as TTyGlyphButton;
    ZoomFit := Pane.FindComponent('PreviewZoomFit') as TTyGlyphButton;
    Style := TyDefaultController.Model.ResolveStyle('TyButton', ZoomIn.StyleClass, [tysHover]);
    Check((Red(TyColorToLCL(Style.Background.Color)) < 150) and
      (Red(TyColorToLCL(Style.TextColor)) > 200), 'hover keeps white zoom controls legible');
    ControlsAt := Bar.BoundsRect;
    ZoomIn.Perform(CM_MOUSEENTER, 0, 0);
    ZoomIn.Click;
    Pane.Resize;
    Check((Img.Width > Fit.Width) and Bar.Visible, 'hover controls zoom in');
    Check(Bar.BoundsRect = ControlsAt, 'buttons stay under the pointer for repeated clicks');
    PaintImage;
    Check((Shot.Canvas.Pixels[-Img.Left, 50 - Img.Top] = clLime) and
      (Shot.Canvas.Pixels[20 - Img.Left, 70 - Img.Top] = clRed),
      'zoom clips to the visible corners, leaving the original image intact');
    ZoomFit.Click;
    Check(Img.BoundsRect = Fit, 'fit ignores the floating controls');
    CheckBarCorners(clRed);
    (Pane.FindComponent('PreviewZoomOne') as TTyGlyphButton).Click;
    CheckBarCorners(clBlue);
    ZoomFit.Click;
    CheckBarCorners(clRed);
    Check(Assigned(ZoomIn.OnMouseWheel), 'wheel zoom is available over floating controls');
    Handled := False;
    ZoomIn.OnMouseWheel(ZoomIn, [], 120, Point(10, 10), Handled);
    Check(Handled and (Img.Width > Fit.Width), 'scrolling on the toolbar zooms the picture');
    ZoomFit.Click;
    ZoomIn.Perform(CM_MOUSELEAVE, 0, 0);
    Img.Perform(CM_MOUSELEAVE, 0, 0);
    Check(not Bar.Visible and (Img.BoundsRect = Fit), 'leaving hides zoom without moving the picture');
    Pane.Height := 460;
    Check(Img.Height >= 90, 'a short window leaves room to see the photo behind the controls');
    Pane.Height := 650;
    Pane.SetExpanded(True);
    { Hidden forms do not align the bottom panel automatically. }
    Pane.Width := 800;
    Details.Width := Pane.ClientWidth;
    Pane.Resize;
    Pane.SetExpanded(False);
    Pane.Width := 316;
    Details.Width := Pane.ClientWidth;
    Pane.Resize;
    Check(Details.ClientRect.Contains(Pane.ExtractButton.BoundsRect),
      'leaving expanded preview restores the width of the extract button');
    Pane.Width := 160;
    Img.Perform(CM_MOUSEENTER, 0, 0);
    Check(Bar.Visible and Pane.ClientRect.Contains(Bar.BoundsRect),
      'the zoom controls stay accessible in a narrow preview');
    Pane.ShowText('new.txt', TBytes.Create(65), 0, False);
    Check(not Bar.Visible and Pane.Bar.Visible and (Pane.Bar.Align = alBottom)
      and Pane.EncCombo.Visible and Pane.WrapButton.Visible, 'text keeps its own bottom toolbar');
    Pane.ShowImage(TBGRABitmap.Create(24, 32), 'small.png');
    Img.OnMouseMove(Img, [], 8, 8);
    Check(Bar.Visible, 'moving over the replacement image shows its controls');
    Pane.ClearImage;
    Check(not Bar.Visible and not Pane.Bar.Visible, 'clearing the preview hides both bars');
  finally
    Shot.Free;
    Pane.Free;
  end;
end;

procedure CheckWorkspace;
var
  I, VisibleCount: Integer;
  Grid, Report, Folders: TTyGlyphButton;
  Pane: TPreviewPane;
  L: TTyLabel;
begin
  VisibleCount := 0;
  for I := 0 to List.Header.Columns.Count - 1 do
    if TTyColumn(List.Header.Columns.Items[I]).Visible then Inc(VisibleCount);
  Check((VisibleCount = 4) and (List.Header.Columns.Count = 13),
    'compact view keeps all archive columns available');
  Folders := Window.FindComponent('ToggleArchiveFolders') as TTyGlyphButton;
  Check(Assigned(Folders) and Folders.Visible, 'archive sidebar offers a folder disclosure');
  Folders.Click;
  Check(not Tree.Expanded[Tree.Items[0].Node] and (Row('inner.zip') > 0),
    'collapsing the sidebar branch leaves the current listing open');
  Folders.Click;
  Check(Tree.Expanded[Tree.Items[0].Node], 'the sidebar branch opens again');
  CheckSidebarSelection;
  CheckSidebarScroll;
  CheckWorkspaceStyles;
  Check((List.RowHeight >= 46) and (List.Header.Height >= 39),
    'report rows and header leave space for the larger file icons and text');
  Grid := Window.FindComponent('GridView') as TTyGlyphButton;
  Report := Window.FindComponent('ListView') as TTyGlyphButton;
  Check(Assigned(Grid) and Assigned(Report), 'both view switches are present');
  Pane := List.Parent.FindChildControl('PreviewPanel') as TPreviewPane;
  Check(Assigned(Pane), 'preview pane available');
  L := Pane.FindComponent('ArchiveDetails').FindComponent('DetailsName') as TTyLabel;
  Check(Assigned(L) and (L.Caption = 'first.zip') and (Pane.ExtractButton.Caption = rsExtractAll),
    'the archive overview offers full extraction before selection');
  List.ItemIndex := Row('inner.zip');
  Check(L.Caption = 'inner.zip', 'details use current entry');
  Check(Pane.ExtractButton.Left + Pane.ExtractButton.Width <= Pane.Width,
    'extract stays inside the preview pane');
  Pane.ExpandButton.Click;
  Check(Pane.Expanded, 'preview expands');
  Pane.ExpandButton.Click;
  Check(not Pane.Expanded, 'preview returns to details');
  Grid.Click;
  Check((List.ViewStyle = lvsIcon) and (List.ItemIndex = Row('inner.zip')),
    'grid view preserves the selected archive entry');
  Report.Click;
  Check((List.ViewStyle = lvsReport) and (List.ItemIndex = Row('inner.zip')),
    'list view preserves the selected archive entry');
  List.Selected[Row('alpha')] := True;
  List.Selected[Row('inner.zip')] := False;
  Check((L.Caption = 'alpha') and (Pane.ExtractButton.Caption = rsExtractSelected),
    'deselecting the focused row still previews the remaining selection');
  List.ClearSelection;
  Check((L.Caption = 'first.zip') and (Pane.ExtractButton.Caption = rsExtractAll),
    'clearing selection restores the archive overview');
end;

procedure CheckArchiveDrag;
var
  View: TArcListAccess;
  Col: TTyColumn;
  WidthBefore, I: Integer;
  Divider, Entry: TPoint;
  OldBounds: TRect;

  function Drag(const AFrom, ATo: TPoint): Integer;
  begin
    Window.DragStarts := 0;
    List.Perform(LM_LBUTTONDOWN, MK_LBUTTON, MakeLParam(AFrom.X, AFrom.Y));
    List.Perform(LM_MOUSEMOVE, MK_LBUTTON, MakeLParam(ATo.X, ATo.Y));
    List.Perform(LM_LBUTTONUP, 0, MakeLParam(ATo.X, ATo.Y));
    Result := Window.DragStarts;
  end;

begin
  View := TArcListAccess(List);
  OldBounds := List.BoundsRect;
  List.SetBounds(0, 0, 800, 360);
  I := Row('inner.zip');
  List.ItemIndex := I;
  Col := List.Column[Ord(ascName)];
  WidthBefore := Col.Width;
  Divider := Point(Col.Span(View.ColumnAxis).Right, View.CurrentMetrics.HeaderH div 2);
  Check(Drag(Divider, Point(Divider.X - 20, Divider.Y)) = 0,
    'resizing a column must not drag the selected archive file');
  Check((Col.Width < WidthBefore) and List.Selected[I],
    'the divider resizes the column and preserves the selection');
  Col.Width := WidthBefore;

  Entry := View.ItemCellRect(I).CenterPoint;
  Check(Drag(Point(Divider.X div 2, Divider.Y), Point(Divider.X div 2, Entry.Y)) = 0,
    'a header press cannot become a file drag when it crosses a row');
  Check(Drag(Point(Entry.X, View.ItemCellRect(List.ItemCount - 1).Bottom + 10), Entry) = 0,
    'selecting from empty space does not start an archive drag');
  Check(Drag(View.ItemCellRect(0).CenterPoint, Entry) = 0,
    'the parent row cannot start an archive drag');
  Check(Drag(Entry, Divider) = 1, 'a file press can drag out across the header');
  (Window.FindComponent('GridView') as TTyGlyphButton).Click;
  Check(Drag(View.ItemCellRect(Row('alpha')).CenterPoint, Entry) = 1,
    'a folder in icon view can still be dragged out');
  (Window.FindComponent('ListView') as TTyGlyphButton).Click;
  List.ClearSelection;
  List.BoundsRect := OldBounds;
end;

procedure CheckExtractRange;
var
  Info: TExtractDialogInfo;
  D: TExtractDialogForm;
  Body: TComponent;
  Smart, Named: TTyCheckBox;
  Output: TTyLabel;
  Quick: TTyComboBox;
begin
  Info := Default(TExtractDialogInfo);
  Info.ArchiveName := 'first.zip';
  Info.DefaultDest := Home;
  Info.InitialDest := Home + 'Downloads';
  Info.SelectionCount := 1;
  Info.Count := 2;
  Info.SelectedBytes := 123;
  Info.TotalBytes := 456;
  SetLength(Info.Entries, 2);
  Info.Entries[0].Name := 'first.txt';
  Info.Entries[1].Name := 'other.txt';
  D := TExtractDialogForm.Create(Window, Info);
  try
    { A real ShowModal processes Cocoa's pending layout callbacks while the
      dialog and its controls are alive. This test never shows the dialog. }
    Application.ProcessMessages;
    Body := D.FindComponent('Body');
    Smart := Body.FindComponent('SmartExtract') as TTyCheckBox;
    Named := Body.FindComponent('SmartFolder') as TTyCheckBox;
    Output := Body.FindComponent('SummaryCard').FindComponent('OutputPath') as TTyLabel;
    Quick := Body.FindComponent('QuickDestination') as TTyComboBox;
    Check((Output.Hint = Info.InitialDest) and (Quick.ItemIndex = 2),
      'a drop on Downloads prefills the matching quick destination');
    Quick.ItemIndex := 4;
    Quick.OnChange(Quick);
    Check(Output.Hint = ExcludeTrailingPathDelimiter(Home),
      'beside the archive stays available after a sidebar drop');
    Check(D.Partial and not Smart.Enabled, 'selection starts without smart extraction');
    (Body.FindComponent('ExtractWhole') as TTyButton).Click;
    Check(not D.Partial and Smart.Enabled, 'whole archive allows smart extraction');
    Smart.Checked := True;
    Check(D.Options.SmartExtract and not Named.Enabled, 'smart excludes named folder');
    Check(Output.Hint = Home + 'first', 'preview follows multi-root smart output');
    (Body.FindComponent('ExtractSelected') as TTyButton).Click;
    Check(D.Partial and not D.Options.SmartExtract and Named.Enabled,
      'returning to selection clears smart extraction');
    Check(Output.Hint = ExcludeTrailingPathDelimiter(Home), 'partial output restored');
    Named.Checked := True;
    (Body.FindComponent('Destination') as TTyEdit).Text := Home + 'chosen';
    Check(Output.Hint = Home + 'chosen/first', 'manual path updates named output');
  finally
    D.Free;
  end;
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
  Check(not (Window.FindComponent('ToggleArchiveFolders') as TTyGlyphButton).Visible,
    'an archive without folders has no disclosure');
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
    { poMainFormCenter dialogs ask Application.MainForm for its monitor. }
    Application.ShowMainForm := False;
    Application.CreateForm(TTestWindow, Window);
    try
      Tree := Window.FindComponent('ArcNavTree') as TTyTreeView;
      List := Window.FindComponent('ArcList') as TArcListView;
      Filter := Window.FindComponent('FilterEdit') as TTyEdit;
      Check(not Window.Visible, 'the test runs without showing a window');
      Check(Assigned(Window.FindComponent('Welcome')) and
        Assigned(Window.FindComponent('Welcome').FindComponent('RecentSearch')), 'welcome offers recent search');
      CheckWelcomeChrome;
      Application.OnDropFiles(Application, [Home + 'first.zip']);
      CheckOpeningView;
      Window.OnDropFiles(Window, [Home + 'first.zip']);
      AwaitListing('inner.zip', 4);
      Check(not (Window.FindComponent('Welcome') as TControl).Visible and
        not (Window.FindComponent('BusyOverlayTitle') as TControl).Parent.Visible and
        (Window.Width > WelcomeWidth), 'a successful open expands to the archive workspace');
      CheckTitleBar;
      CheckWorkspace;
      CheckArchiveDrag;
      CheckDetailsRepaint;
      CheckTextPreview;
      CheckImagePreview;
      CheckExtractRange;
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
      DumpExceptionBackTrace(Output);
      Halt(1);
    end;
  end;
end.
