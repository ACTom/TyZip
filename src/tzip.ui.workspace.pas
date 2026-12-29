{ Shared chrome and the two-pane welcome view. }
unit tzip.ui.workspace;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, Graphics, ExtCtrls, StdCtrls, Types,
  tyControls.Types, tyControls.Painter, tyControls.Panel, tyControls.Edit, tyControls.TyLabel, tyControls.ListBox,
  tyControls.Form, tyControls.TreeView, tyControls.GlyphButtons, tyControls.IconFont, tyControls.Icons.Lucide;

const
  WelcomeTitleHeight = 52;
  FlatPanel = 'border: none; border-radius: 0px; padding: 0px;';
  SoftPanel = FlatPanel + 'background: var(--surface-alt);';
  GhostPanel = FlatPanel + 'background: transparent;';
  PrimaryButton = 'border-radius: 9px; font-weight: 600;';

  { Keep TyControls' sizing and painting on the same metrics. Breadcrumb
    segments and popup rows resolve their own styles, including when measured. }
  WorkspaceStyle =
    ':root { --font-size-base: 11px; --font-size-title: 12px; --font-size-sm: 10px; ' +
    '--control-height: 34px; --item-height: 32px; --row-height: 34px; ' +
    '--titlebar-height: 46px; --titlebar-bg: var(--surface); --form-bg: var(--surface); ' +
    '--welcome-bg: mix(var(--surface), var(--accent), 6%); ' +
    '--surface-alt: mix(var(--surface), var(--accent), 4%); ' +
    '--secondary-ink: alpha(var(--on-surface), 0.68); ' +
    '--grid-header-bg: var(--surface); --grid-header-color: var(--secondary-ink); ' +
    '--grid-header-sorted-color: var(--on-surface); --grid-header-font-size: 10px; ' +
    '--grid-header-separator-color: mix(var(--surface), var(--on-surface), 14%); ' +
    '--caption-button-margin: 20px; --caption-button-margin-y: 0px; ' +
    '--pad-field: 5px 10px; --pad-button: 6px 10px; --pad-control: 5px; ' +
    '--pad-breadcrumb: 2px 4px; --pad-breadcrumb-item: 2px 5px; ' +
    '--checkbox-size: 17px; --checkbox-gap: 7px; --scrollbar-size: 13px; ' +
    '--menu-shortcut-gap: 26px; --menu-separator-height: 9px; } ' +
    'TyEdit, TyComboBox, TySpinEdit, TyMemo { border-radius: 8px; } ' +
    'TyButton { border-radius: 8px; } ' +
    'TyButton.zoom { background: transparent; border: none; color: #ffffff; padding: 2px; font-size: 10px; } ' +
    'TyButton.zoom:hover { background: #435978; } ' +
    'TyButton.zoom:active { background: #276dd5; } ' +
    'TyButton.range { background: var(--surface-alt); border: none; color: var(--secondary-ink); } ' +
    'TyButton.range:hover { background: var(--surface-hover); color: var(--on-surface); } ' +
    'TyButton.chosen { background: var(--surface); border-color: var(--border); font-weight: 600; } ' +
    'TyComboBox.preview, TyButton.preview { background: transparent; color: var(--secondary-ink); ' +
    'border: none; border-radius: 5px; padding: 2px 6px; font-size: 10px; } ' +
    'TyComboBox.preview:hover, TyButton.preview:hover { background: var(--surface-hover); } ' +
    'TyComboBox.preview:focus, TyButton.preview:focus { border: 1px solid var(--accent); } ' +
    'TyButton.preview:selected { background: mix(var(--surface), var(--accent), 12%); color: var(--accent); } ' +
    'TyBreadcrumbItem { color: alpha(var(--on-surface), 0.76); } ' +
    'TyBreadcrumbItem:hover { color: var(--accent); } ' +
    'TyBreadcrumbItem:selected { color: var(--on-surface); font-weight: 600; } ' +
    'TyMenuPopup, TyMenuView { padding: 5px; border-radius: 10px; } ' +
    'TyMenuItem { padding: 8px 10px; border-radius: 6px; } ' +
    'TyTreeNode:selected { font-weight: 700; } ' +
    'TyButton.primary { font-weight: 600; }';

type
  TWorkspaceTitleBar = class(TTyTitleBar)
  public
    function ControlAtPos(const Pos: TPoint; Flags: TControlAtPosFlags): TControl; override;
  end;

  TWorkspaceTree = class(TTyTreeView)
  private
    FScene: TImage;
    procedure PaintNodeText(Sender: TTyCustomTreeView; const TargetCanvas: TCanvas;
      Node: PTyTreeNode; Column: Integer; TextType: TTyVSTTextType);
    procedure PaintHighlight(Sender: TTyCustomTreeView; ACanvas: TCanvas;
      Node: PTyTreeNode; Column: Integer; const ACellRect: TRect);
  protected
    procedure Paint; override;
  public
    constructor Create(AOwner: TComponent); override;
  end;

  TWelcomePane = class(TTyPanel)
  private
    FIntro: TTyPanel;
    FScene, FLogo, FArchive: TImage;
    FBrand, FRecentTitle, FCount, FEmpty: TTyLabel;
    FSearch: TTyEdit;
    FRecent: TTyListBox;
    FOpen, FCreate, FBrowse, FBatch: TTyGlyphButton;
    FPaths: TStrings;
    FSizes, FLocations: array of string;
    procedure Filter(Sender: TObject);
    procedure DrawRecent(Sender: TObject; ACanvas: TCanvas; Index: Integer;
      ARect: TRect; AState: TOwnerDrawState);
    procedure Layout(Sender: TObject);
  public
    constructor Create(AWindow: TWinControl; ATitleBar: TTyTitleBar; APaths: TStrings;
      AOpen, ACreate, ABrowse, ABatch, ARecent: TNotifyEvent); reintroduce;
    procedure ShowWelcome(AVisible: Boolean);
    procedure RefreshRecent;
    function SelectedPath: string;
  end;

procedure PaintFileCell(P: TTyPainter; const ACell: TRect;
  var AStyle: TTyStyleSet; AStates: TTyStateSet; AReport, AAlternate: Boolean);
function WorkspaceButton(AOwner: TComponent; AParent: TWinControl;
  const ACaption, AGlyph, AHint: string; AClick: TNotifyEvent): TTyGlyphButton;
function WorkspaceLabel(AParent: TWinControl; const ACaption, AStyle: string): TTyLabel;
function WorkspaceRule(AParent: TWinControl; X, Y, W, H: Integer): TTyPanel;
function ArtworkPath(const AFileName: string): string;
function Artwork(AParent: TWinControl; const AFileName: string): TImage;

implementation

uses
  Math, LazUTF8, LCLType, tyControls.Base, tyControls.Controller, tzip.i18n, tzip.api;

function TWorkspaceTitleBar.ControlAtPos(const Pos: TPoint; Flags: TControlAtPosFlags): TControl;
begin
  Result := inherited ControlAtPos(Pos, Flags);
  { LCL dispatches mouse messages to a graphic child with Flags = []. Leave
    the caption and artwork to TyControls' window drag and double-click logic.
    Hint lookups use other flags and still find the full archive name. }
  if (Flags = []) and ((Result is TTyLabel) or (Result is TImage)) then Result := nil;
end;

procedure PaintFileCell(P: TTyPainter; const ACell: TRect;
  var AStyle: TTyStyleSet; AStates: TTyStateSet; AReport, AAlternate: Boolean);
var
  R: TRect;
  Fill: TTyFill;
  Dark: Boolean;
begin
  R := ACell;
  Dark := TyDefaultController.Mode = 'dark';
  Fill := Default(TTyFill);
  Fill.Kind := tfkSolid;
  if AReport then
  begin
    Inc(R.Left, 10);
    Dec(R.Right, 10);
  end;
  if tysSelected in AStates then
  begin
    if Dark then
    begin
      Fill.Color := TyRGB(40, 68, 105);
      AStyle.TextColor := TyRGB(167, 206, 255);
    end
    else
    begin
      Fill.Color := TyRGB(225, 237, 255);
      AStyle.TextColor := TyRGB(18, 91, 196);
    end;
    Include(AStyle.Present, tpTextColor);
    AStyle.FontWeight := 600;
    P.FillBackground(R, Fill, 8);
  end
  else if (tysHover in AStates) or (AAlternate and AReport) then
  begin
    if Dark then Fill.Color := TyRGBA(158, 190, 240, 5)
    else Fill.Color := TyRGBA(33, 85, 150, 2);
    if tysHover in AStates then
      Fill.Color := TyRGBA(100, 145, 207, 29);
    P.FillBackground(R, Fill, 7);
  end;
  if AReport and not (tysSelected in AStates) then
  begin
    if Dark then Fill.Color := TyRGBA(171, 197, 225, 26)
    else Fill.Color := TyRGBA(33, 64, 110, 16);
    P.FillBackground(Rect(R.Left + 12, R.Bottom - 1, R.Right - 12, R.Bottom), Fill, 0);
  end;
  Exclude(AStyle.Present, tpBackground);
end;

function WorkspaceButton(AOwner: TComponent; AParent: TWinControl;
  const ACaption, AGlyph, AHint: string; AClick: TNotifyEvent): TTyGlyphButton;
begin
  Result := TTyGlyphButton.Create(AOwner);
  Result.Parent := AParent;
  Result.AutoSize := False;
  Result.Caption := ACaption;
  Result.ShowCaption := ACaption <> '';
  Result.IconFont := TyLucideFont;
  Result.GlyphName := AGlyph;
  Result.GlyphSize := 19;
  Result.StyleOverride := 'font-size: 10px; color: alpha(var(--on-surface), 0.85);';
  if ACaption <> '' then
  begin
    Result.Alignment := taLeftJustify;
    Result.Spacing := 8;
    Result.StyleOverride := Result.StyleOverride + ' padding: 4px 10px;';
  end;
  Result.GlyphLayout := glLeft;
  Result.StyleClass := 'ghost';
  Result.Hint := AHint;
  Result.ShowHint := AHint <> '';
  Result.OnClick := AClick;
end;

function WorkspaceLabel(AParent: TWinControl; const ACaption, AStyle: string): TTyLabel;
begin
  Result := TTyLabel.Create(AParent);
  Result.Parent := AParent;
  Result.AutoSize := False;
  Result.Caption := ACaption;
  Result.EllipsisPosition := tepEndEllipsis;
  Result.StyleOverride := AStyle;
end;

function WorkspaceRule(AParent: TWinControl; X, Y, W, H: Integer): TTyPanel;
begin
  Result := TTyPanel.Create(AParent);
  Result.Parent := AParent;
  Result.Caption := '';
  Result.Enabled := False;
  Result.StyleOverride := FlatPanel + 'background: mix(var(--surface), var(--on-surface), 12%);';
  Result.SetBounds(X, Y, W, H);
end;

function ArtworkPath(const AFileName: string): string;
var
  Base: string;
begin
  Base := ExtractFilePath(ParamStr(0));
  Result := ExpandFileName(Base + '../Resources/' + AFileName);
  if FileExists(Result) then Exit;
  Result := ExpandFileName(Base + '../../assets/');
  if AFileName = 'TyZip.png' then Result := Result + 'TyZip.iconset/icon_128x128@2x.png'
  else Result := Result + AFileName;
end;

function Artwork(AParent: TWinControl; const AFileName: string): TImage;
var
  Path: string;
begin
  Result := TImage.Create(AParent);
  Result.Parent := AParent;
  Result.Stretch := True;
  Result.Proportional := True;
  Result.Center := True;
  Path := ArtworkPath(AFileName);
  if FileExists(Path) then Result.Picture.LoadFromFile(Path);
end;

constructor TWorkspaceTree.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Options := Options + [toFullRowSelect];
  DefaultNodeHeight := 37;
  FScene := Artwork(Self, 'sidebar.png');
  FScene.Visible := False;
  OnPaintText := @PaintNodeText;
  OnAfterCellPaint := @PaintHighlight;
end;

procedure TWorkspaceTree.Paint;
var
  H: Integer;
begin
  inherited Paint;
  { The landscape occupies unused space only, never a row or a scrollbar. }
  if (FScene = nil) or (FScene.Picture.Graphic = nil) then Exit;
  H := Min(ClientWidth * 4 div 5, 192);
  if ContentRect.Height - ContentHeight >= H then
    Canvas.StretchDraw(Rect(0, ContentRect.Bottom - H, ClientWidth, ContentRect.Bottom),
      FScene.Picture.Graphic);
end;

function SidebarSelectionInk: TTyColor;
begin
  if TyDefaultController.Mode = 'dark' then Result := TyRGB(157, 201, 255)
  else Result := TyRGB(15, 94, 211);
end;

procedure TWorkspaceTree.PaintNodeText(Sender: TTyCustomTreeView; const TargetCanvas: TCanvas;
  Node: PTyTreeNode; Column: Integer; TextType: TTyVSTTextType);
begin
  if odSelected in NodeDrawState(Node) then
    TargetCanvas.Font.Color := TyColorToLCL(SidebarSelectionInk)
  else if TyDefaultController.Mode <> 'dark' then
    TargetCanvas.Font.Color := RGBToColor(84, 99, 123);
end;

procedure TWorkspaceTree.PaintHighlight(Sender: TTyCustomTreeView; ACanvas: TCanvas;
  Node: PTyTreeNode; Column: Integer; const ACellRect: TRect);
var
  P: TTyPainter;
  Fill: TTyFill;
  State: TOwnerDrawState;
  Slots: TTyTreeCaptionSlots;
  R: TRect;
begin
  { TyTreeNode paints its full-width selection square. Replace that ground
    only on highlighted rows, keeping the tree's real expander hit area. }
  State := NodeDrawState(Node);
  if State * [odSelected, odHotLight] = [] then Exit;
  P := TTyPainter.Create;
  try
    P.BeginPaint(ACanvas, ACellRect, Font.PixelsPerInch);
    R := Rect(0, 0, ACellRect.Width, ACellRect.Height);
    TyFillParentBg(Self, P, R, CurrentStyle);
    Fill := Default(TTyFill);
    Fill.Kind := tfkSolid;
    if not (odSelected in State) then Fill.Color := TyRGBA(97, 149, 222, 31)
    else if TyDefaultController.Mode = 'dark' then Fill.Color := TyRGB(41, 71, 112)
    else Fill.Color := TyRGB(214, 231, 255);
    InflateRect(R, -12, 0);
    P.FillBackground(R, Fill, 8);
    if ShowButtons and HasChildren[Node] then
    begin
      Slots := TyTreeCaptionSlots(-ScrolledLeft, ACellRect.Width, P.PPI, Indent,
        GetNodeLevel(Node), StyleMetric('--treeview-margin', 0), 0,
        ShowRoot, False, True, True, IsRightToLeft);
      R := Bounds(Slots.ButtonSlotX, (ACellRect.Height - Slots.ButtonSlotW) div 2,
        Slots.ButtonSlotW, Slots.ButtonSlotW);
      if Expanded[Node] then TyDrawChevron(P, ActiveController, R, tgChevronDown, SidebarSelectionInk)
      else TyDrawChevron(P, ActiveController, R, tgChevronRight, SidebarSelectionInk);
    end;
    P.EndPaint;
  finally
    P.Free;
  end;
  { In a tree without columns the cell spans the viewport. DefaultDrawCell
    needs the scrolled content origin for both the image and the caption. }
  R := ACellRect;
  Dec(R.Left, ScrolledLeft);
  { Release the inset at the end so the last characters stay reachable. }
  if HScroll.Visible then Dec(R.Right, Min(14, HScroll.Max - ScrolledLeft));
  DefaultDrawCell(ACanvas, Node, Column, R);
end;

constructor TWelcomePane.Create(AWindow: TWinControl; ATitleBar: TTyTitleBar;
  APaths: TStrings; AOpen, ACreate, ABrowse, ABatch, ARecent: TNotifyEvent);
var
  Bar: TTyTitleBar;
begin
  inherited Create(AWindow);
  Name := 'Welcome';
  Caption := '';
  StyleOverride := FlatPanel;
  FPaths := APaths;
  FIntro := TTyPanel.Create(Self);
  { The intro occupies the full left edge. The recent list stays in the
    workspace, under its primary title bar and the opening-progress overlay. }
  FIntro.Parent := AWindow;
  FIntro.Align := alLeft;
  FIntro.Caption := '';
  FIntro.StyleOverride := FlatPanel + 'background: var(--welcome-bg); border-right: 1px solid var(--border);';
  Bar := TTyTitleBar.Create(Self);
  Bar.Name := 'WelcomeTitleBar';
  Bar.Parent := FIntro;
  Bar.Align := alTop;
  Bar.Height := WelcomeTitleHeight;
  Bar.ParentCaption := False;
  Bar.Caption := '';
  Bar.StyleOverride := FIntro.StyleOverride;
  FScene := Artwork(FIntro, 'welcome.png');
  FLogo := Artwork(FIntro, 'TyZip.png');
  FBrand := WorkspaceLabel(FIntro, rsAppName, 'font-size: 26px; font-weight: 700;');
  FBrand.Alignment := taCenter;
  FOpen := WorkspaceButton(Self, FIntro, rsOpenArchiveTitle, TyIconFolderOpen,
    rsMenuOpen, AOpen);
  FOpen.StyleClass := 'primary';
  FOpen.StyleOverride := PrimaryButton + 'padding: 6px 15px;';
  FCreate := WorkspaceButton(Self, FIntro, rsDlgNewArchive, TyIconSquarePlus,
    rsMenuNew, ACreate);
  FBrowse := WorkspaceButton(Self, FIntro, rsStartupBrowseFolder, TyIconFolder,
    rsStartupChooseFolder, ABrowse);
  FCreate.StyleClass := '';
  FBrowse.StyleClass := '';
  FCreate.GlyphColor := TyRGB(23, 111, 239);
  FBrowse.GlyphColor := FCreate.GlyphColor;
  FCreate.StyleOverride := 'border-radius: 9px; padding: 6px 15px;';
  FBrowse.StyleOverride := FCreate.StyleOverride;

  FRecentTitle := WorkspaceLabel(ATitleBar, rsRecentArchives, 'font-size: 13px; font-weight: 600;');
  FRecentTitle.SetBounds(30, 18, 196, 36);
  FSearch := TTyEdit.Create(Self);
  FSearch.Name := 'RecentSearch';
  FSearch.Parent := ATitleBar;
  FSearch.TextHint := rsRecentSearch;
  FSearch.Text := '';
  FSearch.StyleOverride := 'border-radius: 8px; background: var(--surface-alt);';
  FArchive := Artwork(Self, 'archive.png');
  FArchive.Visible := False;
  FRecent := TTyListBox.Create(Self);
  FRecent.Parent := Self;
  FRecent.Name := 'RecentList';
  FRecent.StyleOverride := FlatPanel + 'background: var(--surface);';
  WorkspaceRule(Self, 24, Height - 56, Width - 48, 1).Anchors := [akLeft, akRight, akBottom];
  FRecent.Style := tyControls.ListBox.lbOwnerDrawFixed;
  FRecent.ItemHeight := 68;
  FRecent.OnDrawItem := @DrawRecent;
  FRecent.OnDblClick := ARecent;
  FEmpty := WorkspaceLabel(Self, rsStartupHint, 'color: var(--secondary-ink); font-size: 11px;');
  FEmpty.Alignment := taCenter;
  FCount := WorkspaceLabel(Self, '', 'color: var(--secondary-ink); font-size: 10px;');
  FBatch := WorkspaceButton(Self, Self, rsBatchExtract, TyIconDownload, '', ABatch);
  FBatch.StyleOverride := 'font-size: 10px; color: var(--accent); padding: 4px 8px;';
  FBatch.GlyphSize := 16;
  FSearch.OnChange := @Filter;
  ShowWelcome(False);
  OnResize := @Layout;
end;

procedure TWelcomePane.ShowWelcome(AVisible: Boolean);
begin
  FIntro.Visible := AVisible;
  FRecentTitle.Visible := AVisible;
  FSearch.Visible := AVisible;
  Visible := AVisible;
  if AVisible then Layout(nil);
end;

procedure TWelcomePane.Layout(Sender: TObject);
var
  W, H, X, Y, Gap, BatchW, BatchH: Integer;
begin
  if not Visible then Exit;
  X := FIntro.Parent.ClientWidth * 43 div 100;
  FIntro.Width := X;
  H := FIntro.Height;
  if (X < 260) or (H < 400) then Exit;
  FScene.SetBounds(0, H - X * 3 div 4, X, X * 3 div 4);
  Y := Max(WelcomeTitleHeight, (H - 412) div 2);
  FLogo.SetBounds((X - 100) div 2, Y, 100, 100);
  FBrand.SetBounds(0, Y + 107, X, 48);
  Gap := Max(30, (X - 282) div 2);
  FOpen.SetBounds(Gap, Y + 184, X - 2 * Gap, 42);
  FCreate.SetBounds(Gap, Y + 238, X - 2 * Gap, 42);
  FBrowse.SetBounds(Gap, Y + 292, X - 2 * Gap, 42);

  W := ClientWidth;
  H := ClientHeight;
  FSearch.SetBounds(W - 186, 20, 156, 32);
  FRecent.SetBounds(24, 18, W - 48, H - 74);
  FEmpty.SetBounds(26, H div 2 - 44, W - 52, 40);
  FCount.SetBounds(30, H - 48, 185, 34);
  FBatch.GetPreferredSize(BatchW, BatchH);
  FBatch.SetBounds(W - BatchW - 24, H - 48, BatchW, 34);
end;

procedure TWelcomePane.Filter(Sender: TObject);
var
  I: Integer;
  Q, P: string;
  Info: TSearchRec;
begin
  Q := UTF8LowerCase(Trim(FSearch.Text));
  FRecent.Items.BeginUpdate;
  try
    FRecent.Items.Clear;
    SetLength(FSizes, FPaths.Count);
    SetLength(FLocations, FPaths.Count);
    for I := 0 to FPaths.Count - 1 do
    begin
      P := FPaths[I];
      if (Q <> '') and (Pos(Q, UTF8LowerCase(ExtractFileName(P))) = 0) then Continue;
      if FindFirst(P, faAnyFile and not faDirectory, Info) <> 0 then Continue;
      try
        FSizes[FRecent.Items.Count] := TzFormatSize(Info.Size);
        FLocations[FRecent.Items.Count] := ExtractFileName(ExtractFileDir(P)) +
          ' · ' + FormatDateTime('yyyy/mm/dd', Info.TimeStamp);
      finally
        FindClose(Info);
      end;
      FRecent.Items.Add(P);
    end;
  finally
    FRecent.Items.EndUpdate;
  end;
  FRecent.Visible := FRecent.Items.Count > 0;
  FCount.Caption := Format(rsRecentCountFmt, [FRecent.Items.Count]);
  if Q = '' then FEmpty.Caption := rsStartupHint else FEmpty.Caption := rsRecentEmpty;
  FEmpty.Visible := not FRecent.Visible;
end;

procedure TWelcomePane.RefreshRecent;
begin
  FSearch.Text := '';
  Filter(nil);
end;

function TWelcomePane.SelectedPath: string;
begin
  Result := '';
  if FRecent.ItemIndex >= 0 then Result := FRecent.Items[FRecent.ItemIndex];
end;

procedure TWelcomePane.DrawRecent(Sender: TObject; ACanvas: TCanvas;
  Index: Integer; ARect: TRect; AState: TOwnerDrawState);
var
  P: string;
  R: TRect;
  S: TTextStyle;
begin
  P := FRecent.Items[Index];
  if FArchive.Picture.Graphic <> nil then
    ACanvas.StretchDraw(Rect(ARect.Left + 8, ARect.Top + 14, ARect.Left + 44,
      ARect.Top + 50), FArchive.Picture.Graphic);
  S := ACanvas.TextStyle;
  S.EndEllipsis := True;
  S.SingleLine := True;
  S.Opaque := False;
  S.Layout := tlCenter;
  S.ShowPrefix := False;
  ACanvas.Brush.Style := bsClear;
  R := Rect(ARect.Left + 55, ARect.Top + 9, ARect.Right - 86, ARect.Top + 34);
  ACanvas.Font.Height := -14;
  ACanvas.Font.Style := [fsBold];
  ACanvas.TextRect(R, R.Left, R.Top, ExtractFileName(P), S);
  ACanvas.Font.Height := -12;
  ACanvas.Font.Style := [];
  R.Top := ARect.Top + 33;
  R.Bottom := ARect.Bottom - 7;
  if not (odSelected in AState) then
    if TyDefaultController.Mode = 'dark' then ACanvas.Font.Color := RGBToColor(172, 188, 211)
    else ACanvas.Font.Color := RGBToColor(97, 114, 141);
  ACanvas.TextRect(R, R.Left, R.Top, FLocations[Index], S);
  R := ARect;
  Dec(R.Right, 10);
  S.Alignment := taRightJustify;
  ACanvas.TextRect(R, R.Left, R.Top, FSizes[Index], S);
  if TyDefaultController.Mode = 'dark' then ACanvas.Pen.Color := RGBToColor(61, 73, 91)
  else ACanvas.Pen.Color := RGBToColor(228, 235, 245);
  ACanvas.Line(ARect.Left, ARect.Bottom - 1, ARect.Right, ARect.Bottom - 1);
end;

end.
