{ The preview pane: text editors with a fixed toolbar, the picture with floating
  zoom controls, and the file or archive details.

  Layer: LCL view. The preview session (decoding, limits, zoom arithmetic) is in
  tzip.preview.session; lifetime (workers, timers, temp files) stays in the window. }

unit tzip.preview.pane;

{$mode objfpc}{$H+}
{$WARN 5079 OFF} { SynEditWrappedView is experimental but is the supported wrap view }

interface

uses
  Classes, SysUtils, Graphics, Math, Clipbrd, Controls, StdCtrls, ExtCtrls, Forms,
  BGRABitmap, BGRABitmapTypes,
  SynEdit, SynEditTypes, SynEditHighlighter, SynEditWrappedView,
  tyControls.Types, tyControls.Controller, tyControls.Painter, tyControls.Panel, tyControls.TyLabel,
  tyControls.GlyphButtons, tyControls.ComboBox,
  tyControls.ProgressBar, tyControls.Icons.Lucide, tzip.ui.workspace,
  tzip.i18n, tzip.api, tzip.engine, tzip.preview, tzip.preview.session;

type
  TPreviewPane = class(TTyPanel)
  private
    FTitle: TTyLabel;
    FHead, FDetails, FInfoRule, FSizeRule: TTyPanel;
    FFileName, FFileType: TTyLabel;
    FKeys, FValues: array[0..5] of TTyLabel;
    FExpand, FCopy, FExtract: TTyGlyphButton;
    FRatio: TTyProgressBar;
    FExpanded, FFit: Boolean;
    FHint: TTyLabel;
    FEdit: TSynEdit;
    FWrapEdit: TSynEdit;
    FTextCard, FBar, FToolRule: TTyPanel;
    FEncCombo: TTyComboBox;
    FWrapBtn: TTyGlyphButton;
    FLangCombo: TTyComboBox;
    FRaw: TBytes;
    FName: string;
    FEncIndex: Integer;
    FEncGuard: Boolean;
    FLanguage: Integer;
    FLangGuard: Boolean;
    FHighlighter: TSynCustomHighlighter;
    FHighlighter2: TSynCustomHighlighter;
    FIsText: Boolean;
    { The image viewer: the picture control, the original pixels the zoom
      re-samples from, and the drag/zoom state. }
    FImage, FCover: TImage;
    FImageSource: TBGRABitmap;
    FImageZoom: Double;
    FImagePanX, FImagePanY: Integer;
    FDragActive: Boolean;
    FWheelAccum: Integer;
    FDragStart: TPoint;
    FZoomBar: TTyPanel;
    FZoomLabel: TTyLabel;
    procedure BuildDetails;
    procedure SizeImageDetails;
    procedure SizeTextDetails;
    procedure LayoutDetails(Sender: TObject);
    procedure CopyChecksum(Sender: TObject);
    procedure SetupEditor(AEdit: TSynEdit);
    procedure LayoutTextBar(Sender: TObject);
    procedure RefreshText;
    procedure SetHighlighter;
    procedure UpdateEditorVisibility;
    function  ActiveEditor: TSynEdit;
    procedure EncChange(Sender: TObject);
    procedure WrapClick(Sender: TObject);
    procedure LanguageChange(Sender: TObject);
    procedure SelectLanguage(AIndex: Integer);
    function VisibleImageRect: TRect;
    procedure LayoutZoomBar;
    procedure ImageMouseEnter(Sender: TObject);
    procedure ImageMouseLeave(Sender: TObject);
    procedure ApplyImageZoomCore(ACentre: Boolean);
    procedure ApplyImageZoom;
    procedure CentrePreviewImage;
    function  PreviewImageAreaW: Integer;
    function  PreviewImageAreaH: Integer;
    function  PreviewImageAreaTop: Integer;
    procedure SetImageZoomAt(AZoom: Double; AAnchorX, AAnchorY: Integer);
    procedure SetImageZoom(AZoom: Double);
    function  RestingImageX: Integer;
    function  RestingImageY: Integer;
    procedure ScaleImageZoom(AFactor: Double);
    function  ImageFitZoom: Double;
    procedure ZoomInClick(Sender: TObject);
    procedure ZoomOutClick(Sender: TObject);
    procedure ZoomOneClick(Sender: TObject);
    procedure ZoomFitClick(Sender: TObject);
    procedure ImageMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure ImageMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure ImageMouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure ImageWheel(Sender: TObject; Shift: TShiftState;
      WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
  public
    destructor Destroy; override;
    procedure Resize; override;
    constructor Create(AOwner: TComponent); reintroduce;
    { Show AName's already-read bytes. The caller keeps reading files and deciding
      whether text is worth showing; the pane decides how text is displayed.
      AEncIndex comes from the caller so the auto-detect happens once per file. }
    procedure ShowText(const AName: string; const ARaw: TBytes; AEncIndex: Integer;
      ATruncated: Boolean);
    { Nothing to show: hide the viewers and the bar, centre AText. }
    procedure ShowHintText(const AText: string);
    { Forget the current text and free its highlighters. }
    procedure ClearText;
    { Show a decoded picture. The pane takes ownership of ABitmap. }
    procedure ShowImage(ABitmap: TBGRABitmap; const AName: string);
    { Hide the picture and drop the decoded pixels. }
    procedure ClearImage;
    { True for the pane's own text controls, so the window can keep navigation
      shortcuts from stealing keystrokes meant for them. }
    function IsTextInput(AControl: TControl): Boolean;
    { Recolour the viewers and highlighters from the current theme. }
    procedure ApplyThemePalette;
    procedure ShowDetails(const AItem: TListingItem; const AModified, ACRC: string);
    procedure ShowArchive(const AName, AFormat: string; ASize, APacked: QWord;
      ACount: Integer; AEncrypted: Boolean);
    procedure ClearDetails;
    procedure SetExpanded(AValue: Boolean);
    property Expanded: Boolean read FExpanded;
    property ExpandButton: TTyGlyphButton read FExpand;
    property ExtractButton: TTyGlyphButton read FExtract;
    property Bar: TTyPanel read FBar;
    property HintLabel: TTyLabel read FHint;
    property TitleLabel: TTyLabel read FTitle;
    property EncCombo: TTyComboBox read FEncCombo;
    property WrapButton: TTyGlyphButton read FWrapBtn;
    property LangCombo: TTyComboBox read FLangCombo;
    property IsText: Boolean read FIsText;
  end;

implementation

uses tzip.platform;

const
  DetailsHeight = 334;
  PreviewInset = 20;

type
  TComboAccess = class(TTyComboBox);

  TPreviewImage = class(TImage)
  protected
    procedure Paint; override;
  end;

procedure TPreviewImage.Paint;
var
  Dest, Clip: TRect;
begin
  Dest := DestRect;
  Clip := TPreviewPane(Parent).VisibleImageRect;
  Clip.Offset(-Left, -Top);
  Clip := TRect.Intersect(Clip, Dest);
  if Clip.IsEmpty then Exit;
  { TImage.Canvas is the source bitmap. Clip the visible part of the picture
    on the control's own canvas so the corners stay put during zoom and pan. }
  TzDrawRoundedImage(TGraphicControl(Self).Canvas, Dest, Clip, Picture.Graphic,
    Min(10, Min(Clip.Width, Clip.Height) div 2));
end;

constructor TPreviewPane.Create(AOwner: TComponent);
var
  I: Integer;

  procedure AddZoomButton(const AName, ACaption: string; X, W: Integer;
    AClick: TNotifyEvent);
  var
    Btn: TTyGlyphButton;
  begin
    Btn := TTyGlyphButton.Create(Self);
    Btn.Name := AName;
    Btn.Parent := FZoomBar;
    Btn.Caption := ACaption;
    Btn.ShowCaption := True;
    Btn.AutoSize := False;
    Btn.StyleClass := 'zoom';
    Btn.SetBounds(X, 4, W, 26);
    Btn.OnClick := AClick;
    Btn.OnMouseLeave := @ImageMouseLeave;
    Btn.OnMouseWheel := @ImageWheel;
  end;

begin
  inherited Create(AOwner);
  Align := alRight;
  Width := 320;
  Name := 'PreviewPanel';
  { Clear the caption after naming the panel so the component name is not drawn. }
  Caption := '';

  FHead := TTyPanel.Create(Self);
  FHead.Parent := Self;
  FHead.Align := alTop;
  FHead.Height := 50;
  FHead.Caption := '';
  FHead.StyleOverride := GhostPanel;
  FTitle := WorkspaceLabel(FHead, rsFilePreview, 'font-size: 11px; font-weight: 600; color: alpha(var(--on-surface), 0.76);');
  FTitle.Name := 'PreviewTitle';
  FTitle.SetBounds(PreviewInset, 0, FHead.Width - 65, 50);
  FTitle.Anchors := [akLeft, akTop, akRight];
  FExpand := WorkspaceButton(Self, FHead, '', TyIconMaximize, rsExpandPreview, nil);
  FExpand.GlyphSize := 16;
  FExpand.SetBounds(FHead.Width - 50, 9, 32, 32);
  FExpand.Anchors := [akRight, akTop];

  FHint := TTyLabel.Create(Self);
  FHint.Parent := Self;
  FHint.Align := alClient;
  FHint.Alignment := taCenter;
  FHint.Layout := tlCenter;
  FHint.WordWrap := True;
  FHint.BorderSpacing.Around := 12;
  FHint.Caption := rsPreviewNoSelection;
  FHint.StyleClass := 'muted';
  FHint.StyleOverride := 'padding: 12px;';
  FHint.Name := 'PreviewHint';

  { The two read-only editors share the same surface and bottom toolbar. }
  FTextCard := TTyPanel.Create(Self);
  FTextCard.Parent := Self;
  FTextCard.Align := alClient;
  FTextCard.Caption := '';
  FTextCard.Visible := False;
  FTextCard.BorderSpacing.Left := PreviewInset;
  FTextCard.BorderSpacing.Right := PreviewInset;
  FTextCard.BorderSpacing.Bottom := 4;
  FTextCard.StyleOverride := 'background: var(--surface); border: 1px solid var(--border); ' +
    'border-radius: 10px; padding: 0px;';
  FEdit := TSynEdit.Create(Self);
  SetupEditor(FEdit);
  FEdit.Name := 'PreviewEdit';

  FWrapEdit := TSynEdit.Create(Self);
  SetupEditor(FWrapEdit);
  FWrapEdit.ScrollBars := ssAutoVertical;
  FWrapEdit.Name := 'PreviewWrapEdit';
  { Created once and kept for the editor's lifetime; the wrap toggle switches
    between the two viewers instead of adding/removing this view. }
  TLazSynEditLineWrapPlugin.Create(FWrapEdit);

  FBar := TTyPanel.Create(Self);
  FBar.Parent := FTextCard;
  FBar.Align := alBottom;
  FBar.Height := 39;
  FBar.BorderSpacing.Left := 1;
  FBar.BorderSpacing.Right := 1;
  FBar.BorderSpacing.Bottom := 1;
  FBar.Caption := '';
  FBar.Visible := False;
  FBar.StyleOverride := 'background: mix(var(--surface), var(--accent), 2%); ' +
    'border: none; border-radius: 0px 0px 9px 9px; padding: 0px;';
  WorkspaceRule(FBar, 0, 0, 1, 1).Align := alTop;

  FEncCombo := TTyComboBox.Create(Self);
  FEncCombo.Parent := FBar;
  FEncCombo.Style := csDropDownList;
  FEncCombo.StyleClass := 'preview';
  FEncCombo.ItemWidth := 160;
  FEncCombo.OnChange := @EncChange;
  FEncCombo.Name := 'PreviewEncCombo';
  for I := 0 to PreviewEncodingCount - 1 do
    FEncCombo.Items.Add(PreviewEncodings[I].LabelText);

  FLangCombo := TTyComboBox.Create(Self);
  FLangCombo.Parent := FBar;
  FLangCombo.Style := csDropDownList;
  FLangCombo.StyleClass := 'preview';
  FLangCombo.ItemWidth := 160;
  FLangCombo.Hint := rsPreviewSyntaxHint;
  FLangCombo.ShowHint := True;
  FLangCombo.OnChange := @LanguageChange;
  FLangCombo.Name := 'PreviewLangCombo';
  for I := 0 to TzPreviewLanguageCount - 1 do
    FLangCombo.Items.Add(TzPreviewLanguageName(I));

  FWrapBtn := WorkspaceButton(Self, FBar, rsPreviewWrap, TyIconWrapText,
    rsPreviewWrapHint, @WrapClick);
  FWrapBtn.Name := 'PreviewWrapBtn';
  FWrapBtn.StyleOverride := '';
  FWrapBtn.StyleClass := 'preview';
  FWrapBtn.GlyphSize := 16;
  FWrapBtn.Spacing := 6;
  FToolRule := WorkspaceRule(FBar, 0, 13, 1, 14);
  FBar.OnResize := @LayoutTextBar;

  FZoomBar := TTyPanel.Create(Self);
  FZoomBar.Name := 'PreviewZoomBar';
  FZoomBar.Visible := False;
  FZoomBar.Parent := Self;
  FZoomBar.Caption := '';
  FZoomBar.Height := 34;
  FZoomBar.StyleOverride := 'background: #23334b; border: none; border-radius: 10px; padding: 0px;';
  FZoomBar.OnMouseLeave := @ImageMouseLeave;
  FZoomBar.OnMouseWheel := @ImageWheel;
  AddZoomButton('PreviewZoomOut', '−', 6, 28, @ZoomOutClick);
  AddZoomButton('PreviewZoomIn', '+', 36, 28, @ZoomInClick);
  AddZoomButton('PreviewZoomFit', rsZoomFit, 66, 38, @ZoomFitClick);
  AddZoomButton('PreviewZoomOne', '1:1', 106, 36, @ZoomOneClick);
  FZoomLabel := WorkspaceLabel(FZoomBar, '', 'background: transparent; color: #d6e5fa; font-size: 9px;');
  FZoomLabel.Alignment := taCenter;
  FZoomLabel.Layout := tlCenter;
  FZoomLabel.SetBounds(146, 4, 48, 26);
  FZoomLabel.OnMouseLeave := @ImageMouseLeave;
  FZoomLabel.OnMouseWheel := @ImageWheel;

  FImage := TPreviewImage.Create(Self);
  { The image sits directly in the pane so it can be larger than the pane and be
    dragged around; TImage on its own can only scale to fit. }
  FImage.Parent := Self;
  { alNone with an explicit size, NOT alClient: the point of zooming is to see the
    image larger than the pane, and an aligned child is always clipped to its
    parent's client rect. Centred by hand whenever the pane or the zoom changes. }
  FImage.Align := alNone;
  FImage.Center := False;
  FImage.Proportional := True;
  { Stretch lets the control draw its picture into its own rectangle, so zooming is
    a resize plus one scaled paint -- no intermediate bitmap per step. }
  FImage.Stretch := True;
  FImage.Visible := False;
  FImage.Cursor := crSizeAll;
  FImage.OnMouseEnter := @ImageMouseEnter;
  FImage.OnMouseLeave := @ImageMouseLeave;
  FImage.OnMouseDown := @ImageMouseDown;
  FImage.OnMouseMove := @ImageMouseMove;
  FImage.OnMouseUp := @ImageMouseUp;
  FImage.OnMouseWheel := @ImageWheel;
  FImage.Name := 'PreviewImage';

  FCover := Artwork(Self, 'archive.png');
  FCover.Visible := False;
  FCover.Align := alClient;
  FCover.BorderSpacing.Around := 56;
  BuildDetails;
end;

procedure TPreviewPane.BuildDetails;
var
  I: Integer;
  Labels: array[0..5] of string;
begin
  FDetails := TTyPanel.Create(Self);
  FDetails.Name := 'ArchiveDetails';
  FDetails.Parent := Self;
  FDetails.Caption := '';
  FDetails.StyleOverride := GhostPanel;
  FDetails.Height := DetailsHeight;
  FDetails.Top := 2000;
  FDetails.Align := alBottom;
  FDetails.Visible := False;
  FInfoRule := WorkspaceRule(FDetails, PreviewInset, 68, FDetails.Width - 2 * PreviewInset, 1);
  FSizeRule := WorkspaceRule(FDetails, PreviewInset, 181, FDetails.Width - 2 * PreviewInset, 1);
  FFileName := WorkspaceLabel(FDetails, '', 'font-size: 13px; font-weight: 600;');
  FFileName.Name := 'DetailsName';
  FFileType := WorkspaceLabel(FDetails, '', 'color: var(--secondary-ink); font-size: 10px;');
  Labels[0] := rsOriginalSize;
  Labels[1] := rsColPacked;
  Labels[2] := rsColRatio;
  Labels[3] := rsColModified;
  Labels[4] := rsColMethod;
  Labels[5] := rsColCRC;
  for I := 0 to High(Labels) do
  begin
    FKeys[I] := WorkspaceLabel(FDetails, Labels[I], 'font-size: 10px; color: var(--secondary-ink);');
    FValues[I] := WorkspaceLabel(FDetails, '', 'font-size: 10px;');
    FValues[I].Alignment := taRightJustify;
    FValues[I].ShowHint := True;
  end;
  FValues[2].StyleOverride := 'font-size: 10px; color: var(--accent);';
  FCopy := WorkspaceButton(Self, FDetails, '', TyIconCopy, rsCopyCRC, @CopyChecksum);
  FCopy.GlyphSize := 15;
  FRatio := TTyProgressBar.Create(Self);
  FRatio.Parent := FDetails;
  FRatio.Max := 100;
  FExtract := WorkspaceButton(Self, FDetails, rsExtractSelected, TyIconDownload, '', nil);
  FExtract.StyleClass := '';
  FDetails.OnResize := @LayoutDetails;
  LayoutDetails(nil);
end;

procedure TPreviewPane.LayoutDetails(Sender: TObject);
var
  W, InnerW, I, X, Y, Gap, Tail, TextW, Inset, Tighten: Integer;
  S: TTyStyleSet;
begin
  W := FDetails.ClientWidth;
  if W < 100 then Exit;
  InnerW := W - 2 * PreviewInset;
  { Below the usual 310-point minimum the group gaps are already small.
    Share the remaining reduction across the six detail rows. }
  Tighten := Max(0, (310 - FDetails.Height + 5) div 6);
  Gap := (FDetails.Height + 6 * Tighten - DetailsHeight) div 5;
  FFileName.SetBounds(PreviewInset, 12, InnerW, 25);
  FFileType.SetBounds(PreviewInset, 40, InnerW, 22);
  FInfoRule.SetBounds(PreviewInset, 68 + Gap, InnerW, 1);
  FSizeRule.SetBounds(PreviewInset, 181 + 3 * Gap - 3 * Tighten, InnerW, 1);
  FRatio.SetBounds(PreviewInset, 165 + 2 * Gap - 3 * Tighten, InnerW, 6);
  FCopy.Visible := (W > 236) and FCopy.Enabled;
  X := Min(118, W div 3);
  for I := 0 to High(FValues) do
  begin
    Y := 77 + I * (28 - Tighten) + 2 * Gap;
    if I >= 3 then Inc(Y, 28 + 2 * Gap);
    FKeys[I].SetBounds(PreviewInset, Y, X - PreviewInset, 25 - Tighten);
    Tail := PreviewInset;
    if (I = High(FValues)) and FCopy.Visible then Inc(Tail, 28);
    FValues[I].SetBounds(X, Y, W - Tail - X, 25 - Tighten);
  end;
  FCopy.SetBounds(W - PreviewInset - 26, FValues[5].Top, 26, FValues[5].Height);
  { TyControls includes the padding in the minimum width. Recompute it from
    the available space before SetBounds, especially when leaving expanded view. }
  S := TyDefaultController.Model.ResolveStyle('TyButton', '', []);
  TextW := TyMeasureRenderedTextWidth(FExtract.Caption, S.FontName, S.FontSize, 600, Font.PixelsPerInch);
  Inset := Max(4, (InnerW - FExtract.GlyphSize - FExtract.Spacing - TextW) div 2);
  FExtract.StyleOverride := 'border-radius: 9px; color: var(--accent); font-weight: 600; ' +
    'padding: 4px ' + IntToStr(Inset) + 'px;';
  FExtract.SetBounds(PreviewInset, FDetails.Height - 52, InnerW, 36);
end;

procedure TPreviewPane.CopyChecksum(Sender: TObject);
begin
  if FCopy.Enabled then Clipboard.AsText := FValues[5].Caption;
end;

procedure TPreviewPane.ClearDetails;
begin
  FDetails.Visible := False;
  FCover.Visible := False;
  FFileName.Caption := '';
  FTitle.Caption := rsFilePreview;
  FKeys[3].Caption := rsColModified;
  FKeys[4].Caption := rsColMethod;
  FKeys[5].Caption := rsColCRC;
  FExtract.Caption := rsExtractSelected;
end;

procedure TPreviewPane.ShowDetails(const AItem: TListingItem;
  const AModified, ACRC: string);
var
  I: Integer;
  Ratio: Double;
begin
  FFileName.Caption := AItem.Name;
  FFileName.Hint := AItem.FullPath;
  FFileName.ShowHint := True;
  if AItem.IsDir then FFileType.Caption := rsTypeFolder
  else FFileType.Caption := UpperCase(Copy(ExtractFileExt(AItem.Name), 2, MaxInt));
  if FFileType.Caption = '' then FFileType.Caption := rsTypeFile;
  FValues[0].Caption := TzFormatSize(AItem.Size);
  FValues[1].Caption := TzFormatSize(AItem.PackedSize);
  Ratio := 0;
  if AItem.Size > 0 then Ratio := 100.0 * AItem.PackedSize / AItem.Size;
  FRatio.Position := Round(Min(100.0, Ratio));
  FValues[2].Caption := FormatFloat('0.#', Ratio) + '%';
  if AItem.Size = 0 then FValues[2].Caption := '';
  FValues[3].Caption := AModified;
  FValues[4].Caption := AItem.Method;
  FValues[5].Caption := ACRC;
  FCopy.Enabled := ACRC <> '';
  for I := 0 to High(FValues) do
  begin
    if FValues[I].Caption = '' then FValues[I].Caption := '—';
    FValues[I].Hint := FValues[I].Caption;
  end;
  FDetails.Visible := not FExpanded;
  LayoutDetails(nil);
  { LCL skips label invalidations while ClearDetails has the panel hidden.
    Cocoa can reuse its old contents when shown, so redraw all detail fields. }
  FDetails.Invalidate;
end;

procedure TPreviewPane.ShowArchive(const AName, AFormat: string;
  ASize, APacked: QWord; ACount: Integer; AEncrypted: Boolean);
var
  It: TListingItem;
begin
  It := Default(TListingItem);
  It.Name := AName;
  It.Size := ASize;
  It.PackedSize := APacked;
  ShowDetails(It, '', '');
  FHint.Visible := False;
  FCover.Visible := True;
  FTitle.Caption := rsDlgArchiveInfo;
  FFileType.Caption := rsWholeArchive;
  FKeys[3].Caption := rsInfoFormat;
  FValues[3].Caption := AFormat;
  FKeys[4].Caption := rsInfoEntries;
  FValues[4].Caption := IntToStr(ACount);
  FKeys[5].Caption := rsColEncrypted;
  if AEncrypted then FValues[5].Caption := rsYes else FValues[5].Caption := rsNo;
  FValues[3].Hint := AFormat;
  FValues[4].Hint := FValues[4].Caption;
  FValues[5].Hint := FValues[5].Caption;
  FExtract.Caption := rsExtractAll;
  LayoutDetails(nil);
end;

procedure TPreviewPane.SetExpanded(AValue: Boolean);
begin
  FExpanded := AValue;
  if AValue then FTextCard.BorderSpacing.Bottom := PreviewInset
  else FTextCard.BorderSpacing.Bottom := 4;
  FDetails.Visible := not AValue and (FFileName.Caption <> '');
  if AValue then
  begin
    FExpand.GlyphName := TyIconMinimize;
    FExpand.Hint := rsCollapsePreview;
  end
  else
  begin
    FExpand.GlyphName := TyIconMaximize;
    FExpand.Hint := rsExpandPreview;
  end;
  FZoomBar.Visible := False;
  if FImage.Visible then ZoomFitClick(nil);
end;

destructor TPreviewPane.Destroy;
begin
  FreeAndNil(FImageSource);
  inherited Destroy;
end;

procedure TPreviewPane.SizeImageDetails;
var
  H, FitH: Integer;
begin
  { Share spare height between the metadata groups instead of leaving an
    empty toolbar slot. Keep at least 100 points for the photo in short panes. }
  H := ClientHeight - PreviewImageAreaTop;
  FitH := Round(FImageSource.Height * ImageFitZoomFor(FImageSource.Width,
    FImageSource.Height, Max(1, ClientWidth - 2 * PreviewInset), Max(1, H)));
  FDetails.Height := EnsureRange(Min(H - 100, Max(DetailsHeight, H - FitH - 2)), 310, 390);
end;

procedure TPreviewPane.SizeTextDetails;
begin
  { Leave room for the toolbar, scrollbars and text at minimum window height. }
  FDetails.Height := EnsureRange(ClientHeight - FHead.Height - 136, 274, DetailsHeight);
end;

procedure TPreviewPane.Resize;
var
  Inset: Integer;
begin
  inherited Resize;
  if (FExtract <> nil) and (Width > 0) then
  begin
    Inset := EnsureRange((Width - 152) div 2, 4, PreviewInset);
    FTextCard.BorderSpacing.Left := Inset;
    FTextCard.BorderSpacing.Right := Inset;
    if FIsText then SizeTextDetails;
    LayoutDetails(nil);
  end;
  { Keep a zoomed picture centred/covered after the pane changes width. }
  if (FImageSource <> nil) and (FImage <> nil) and FImage.Visible then
  begin
    SizeImageDetails;
    if FFit then ZoomFitClick(nil) else CentrePreviewImage;
    if FZoomBar.Visible then LayoutZoomBar;
  end;
end;

procedure TPreviewPane.ShowImage(ABitmap: TBGRABitmap; const AName: string);
begin
  { The decoded pixels, kept as the zoom reference AND handed to the control once.
    The conversion to LCL's bitmap happens here, not per zoom step: that is the
    whole point of stretching in the paint. }
  FreeAndNil(FImageSource);
  FImageSource := ABitmap;
  FFileType.Caption := UpperCase(Copy(ExtractFileExt(AName), 2, MaxInt)) +
    '  ·  ' + IntToStr(ABitmap.Width) + ' × ' + IntToStr(ABitmap.Height);
  FImage.Picture.Bitmap.PixelFormat := pf32bit;
  FImage.Picture.Bitmap.SetSize(ABitmap.Width, ABitmap.Height);
  ABitmap.Draw(FImage.Picture.Bitmap.Canvas, 0, 0, False);
  FIsText := False;
  UpdateEditorVisibility;
  FZoomBar.Visible := False;
  if FHint <> nil then FHint.Visible := False;
  FImage.Visible := True;
  SizeImageDetails;
  ZoomFitClick(nil);
end;

procedure TPreviewPane.ClearImage;
begin
  FZoomBar.Visible := False;
  FDragActive := False;
  if FImage <> nil then
  begin
    FImage.Visible := False;
    FImage.Picture.Clear;
  end;
  FreeAndNil(FImageSource);
  FDetails.Height := DetailsHeight;
end;

function TPreviewPane.VisibleImageRect: TRect;
begin
  Result := TRect.Intersect(FImage.BoundsRect, Rect(0, PreviewImageAreaTop,
    ClientWidth, PreviewImageAreaTop + PreviewImageAreaH));
end;

procedure TPreviewPane.LayoutZoomBar;
var
  W, X, Y: Integer;
  R: TRect;
begin
  { A zoom step changes the picture bounds and can trigger another LCL
    layout. Keep the clicked button under the pointer for the next step. }
  if FZoomBar.Visible and FZoomBar.MouseInClient and
     ClientRect.Contains(FZoomBar.BoundsRect) then Exit;
  R := VisibleImageRect;
  FZoomLabel.Visible := ClientWidth >= 208;
  if FZoomLabel.Visible then W := 200 else W := 148;
  X := EnsureRange(R.CenterPoint.X - W div 2, 0, Max(0, ClientWidth - W));
  Y := Max(R.Top, R.Bottom - FZoomBar.Height - 8);
  { Leave a tiny image visible, with no gap to cross to reach the buttons. }
  if R.Height < FZoomBar.Height * 2 then
    Y := Min(R.Bottom, PreviewImageAreaTop + PreviewImageAreaH - FZoomBar.Height);
  FZoomBar.SetBounds(X, Y, W, FZoomBar.Height);
end;

procedure TPreviewPane.ImageMouseEnter(Sender: TObject);
begin
  if not FImage.Visible or FDragActive then Exit;
  LayoutZoomBar;
  { The cached corners depend on the photograph under this overlay. }
  FZoomBar.Invalidate;
  FZoomBar.Visible := True;
end;

procedure TPreviewPane.ImageMouseLeave(Sender: TObject);
var
  P: TPoint;
begin
  if not FZoomBar.Visible then Exit;
  { LCL reports a leave when crossing from the picture to a button. Treat the
    picture and its whole overlay as one hover target, even on a narrow photo. }
  if Showing then
  begin
    P := ScreenToClient(Mouse.CursorPos);
    if FZoomBar.BoundsRect.Contains(P) or VisibleImageRect.Contains(P) then Exit;
  end;
  FZoomBar.Visible := False;
end;

procedure TPreviewPane.ApplyImageZoomCore(ACentre: Boolean);
var
  W, H: Integer;
begin
  if (FImage = nil) or (FImageSource = nil) then Exit;
  W := Round(FImageSource.Width * FImageZoom);
  H := Round(FImageSource.Height * FImageZoom);
  if W < 1 then W := 1;
  if H < 1 then H := 1;
  FImage.Width := W;
  FImage.Height := H;
  if ACentre then CentrePreviewImage;
  FImage.Invalidate;
end;

procedure TPreviewPane.ApplyImageZoom;
begin
  ApplyImageZoomCore(True);
  if FZoomLabel <> nil then
    FZoomLabel.Caption := ZoomPercentText(FImageZoom);
end;

procedure TPreviewPane.CentrePreviewImage;
var
  AW, AH, W, H, X, Y: Integer;
begin
  if (FImage = nil) or (FImage.Parent = nil) then Exit;
  AW := PreviewImageAreaW;
  AH := PreviewImageAreaH;
  if (AW <= 0) or (AH <= 0) then Exit;
  W := FImage.Width;
  H := FImage.Height;
  X := ClampImagePos(W, AW, RestingImageX + FImagePanX);
  Y := ClampImagePos(H, AH, RestingImageY + FImagePanY);
  FImagePanX := X - RestingImageX;
  FImagePanY := Y - RestingImageY;
  FImage.Left := X;
  FImage.Top := PreviewImageAreaTop + Y;
  { TyControls caches the pixels behind the rounded corners. Zooming or
    panning changes them even when the toolbar stays in place. }
  if FZoomBar.Visible then FZoomBar.Invalidate;
end;

function TPreviewPane.PreviewImageAreaW: Integer;
begin
  Result := 0;
  if FImage = nil then Exit;
  Result := FImage.Parent.ClientWidth;
end;

function TPreviewPane.PreviewImageAreaH: Integer;
begin
  Result := ClientHeight - PreviewImageAreaTop;
  if FDetails.Visible then Dec(Result, FDetails.Height);
end;

function TPreviewPane.PreviewImageAreaTop: Integer;
begin
  Result := 0;
  if FHead <> nil then Result := FHead.Height;
end;

procedure TPreviewPane.SetImageZoomAt(AZoom: Double; AAnchorX, AAnchorY: Integer);
var
  Old: Double;
  CurX, CurY: Integer;
begin
  AZoom := ClampImageZoom(AZoom);
  if Abs(AZoom - FImageZoom) < 0.0005 then Exit;
  Old := FImageZoom;
  { Absolute top-left of the picture in pane coordinates, before the change. }
  CurX := FImage.Left;
  CurY := FImage.Top - PreviewImageAreaTop;
  FFit := False;
  FImageZoom := AZoom;
  ApplyImageZoomCore(False);
  FImagePanX := ZoomedAnchorPan(AAnchorX, CurX, RestingImageX, Old, AZoom);
  FImagePanY := ZoomedAnchorPan(AAnchorY, CurY, RestingImageY, Old, AZoom);
  CentrePreviewImage;
  FImage.Invalidate;
  if FZoomLabel <> nil then
    FZoomLabel.Caption := ZoomPercentText(FImageZoom);
end;

procedure TPreviewPane.SetImageZoom(AZoom: Double);
begin
  SetImageZoomAt(AZoom, PreviewImageAreaW div 2, PreviewImageAreaH div 2);
end;

function TPreviewPane.RestingImageX: Integer;
begin
  Result := ImageRestingPos(FImage.Width, PreviewImageAreaW);
end;

function TPreviewPane.RestingImageY: Integer;
begin
  Result := ImageRestingPos(FImage.Height, PreviewImageAreaH);
end;

procedure TPreviewPane.ScaleImageZoom(AFactor: Double);
begin
  SetImageZoom(FImageZoom * AFactor);
end;

function TPreviewPane.ImageFitZoom: Double;
var
  AW, AH: Integer;
begin
  Result := 1.0;
  if (FImageSource = nil) or (FImage = nil) then Exit;
  if (FImageSource.Width <= 0) or (FImageSource.Height <= 0) then Exit;
  { Fit to the PANE, not to the image control (which is about to be resized to the
    scaled picture and would otherwise feed its own size back in). A little air so
    the edges are visibly inside the pane rather than touching it. }
  if FImage.Parent <> nil then
  begin
    AW := Max(1, PreviewImageAreaW - 2 * PreviewInset);
    AH := PreviewImageAreaH;
    if FDetails.Visible then AH := Max(1, AH - 2)
    else AH := Max(1, AH - ImageFitMargin);
  end
  else
  begin
    AW := 0;
    AH := 0;
  end;
  Result := ImageFitZoomFor(FImageSource.Width, FImageSource.Height, AW, AH);
end;

procedure TPreviewPane.ZoomInClick(Sender: TObject);
begin
  ScaleImageZoom(ZoomButtonStep);
end;

procedure TPreviewPane.ZoomOutClick(Sender: TObject);
begin
  ScaleImageZoom(1 / ZoomButtonStep);
end;

procedure TPreviewPane.ZoomOneClick(Sender: TObject);
begin
  SetImageZoom(1.0);
end;

procedure TPreviewPane.ZoomFitClick(Sender: TObject);
begin
  FFit := True;
  FImageZoom := ImageFitZoom;
  FImagePanX := 0;
  FImagePanY := 0;
  ApplyImageZoom;
end;

procedure TPreviewPane.ImageMouseDown(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
begin
  if Button <> mbLeft then Exit;
  FDragActive := True;
  { Remember the pointer in PANE coordinates. Control coordinates move with the
    control, so a delta taken in them is measured from a frame that is itself
    moving -- the classic cause of an image that runs away from the cursor. }
  FDragStart := FImage.Parent.ScreenToClient(Mouse.CursorPos);
  FImage.Cursor := crHandPoint;
end;

procedure TPreviewPane.ImageMouseMove(Sender: TObject; Shift: TShiftState;
  X, Y: Integer);
var
  Now: TPoint;
begin
  if not FDragActive then
  begin
    if not FZoomBar.Visible then ImageMouseEnter(Sender);
    Exit;
  end;
  Now := FImage.Parent.ScreenToClient(Mouse.CursorPos);
  FImagePanX := FImagePanX + (Now.X - FDragStart.X);
  FImagePanY := FImagePanY + (Now.Y - FDragStart.Y);
  FDragStart := Now;
  CentrePreviewImage;
end;

procedure TPreviewPane.ImageMouseUp(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
begin
  FDragActive := False;
  if FImage <> nil then FImage.Cursor := crSizeAll;
end;

procedure TPreviewPane.ImageWheel(Sender: TObject; Shift: TShiftState;
  WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
var
  Anchor: TPoint;
begin
  { The pointer is the anchor: whatever pixel is under it stays under it as the
    picture grows. The coordinates come from Mouse.CursorPos, not from the event's
    MousePos: that one is expressed in the CONTROL's client area, and the control is
    the picture, so it moves with every zoom step -- feeding it back as an anchor
    made the image chase its own frame. CursorPos is in screen space and is the
    same for every event. }
  Anchor := ScreenToClient(Mouse.CursorPos);
  Dec(Anchor.Y, PreviewImageAreaTop);
  Inc(FWheelAccum, WheelDelta);
  while FWheelAccum >= 120 do
  begin
    Dec(FWheelAccum, 120);
    SetImageZoomAt(FImageZoom * ZoomWheelStep, Anchor.X, Anchor.Y);
  end;
  while FWheelAccum <= -120 do
  begin
    Inc(FWheelAccum, 120);
    SetImageZoomAt(FImageZoom / ZoomWheelStep, Anchor.X, Anchor.Y);
  end;
  Handled := True;
end;

procedure TPreviewPane.LayoutTextBar(Sender: TObject);
var
  W, Pad, Gap, WrapW, EncW, LangW, Available, LangX: Integer;
begin
  W := FBar.ClientWidth;
  if W < 100 then Exit;
  FToolRule.Visible := W >= 190;
  if FToolRule.Visible then
  begin
    Pad := 6;
    Gap := 12;
    WrapW := 28;
    FEncCombo.StyleOverride := '';
    FWrapBtn.StyleOverride := '';
  end
  else
  begin
    Pad := 1;
    Gap := 2;
    WrapW := 20;
    FEncCombo.StyleOverride := 'padding: 2px; font-size: 9px;';
    FWrapBtn.StyleOverride := 'padding: 2px;';
  end;
  FLangCombo.StyleOverride := FEncCombo.StyleOverride;
  EncW := TComboAccess(FEncCombo).FieldWidthFor(FEncCombo.Text);
  LangW := TComboAccess(FLangCombo).FieldWidthFor(FLangCombo.Text);
  { Keep both pickers accessible when the pane is narrow or the selected
    language has a long name. The dropdowns keep their full item width. }
  FWrapBtn.ShowCaption := EncW + LangW + 88 + 2 * Pad + Gap <= W;
  if FWrapBtn.ShowCaption then WrapW := 88;
  Available := W - 2 * Pad - Gap - WrapW;
  EncW := Min(EncW, Max(Available div 2, Available - LangW));
  LangW := Min(LangW, Available - EncW);
  LangX := W - Pad - LangW;
  FEncCombo.SetBounds(Pad, 6, EncW, 28);
  FWrapBtn.SetBounds(LangX - Gap - WrapW, 6, WrapW, 28);
  FToolRule.Left := LangX - Gap div 2;
  FLangCombo.SetBounds(LangX, 6, LangW, 28);
end;

{ Appearance and behaviour shared by both preview viewers. }
procedure TPreviewPane.SetupEditor(AEdit: TSynEdit);
begin
  AEdit.Parent := FTextCard;
  AEdit.Align := alClient;
  AEdit.BorderSpacing.Top := 11;
  AEdit.BorderSpacing.Left := 5;
  AEdit.BorderSpacing.Right := 5;
  AEdit.BorderSpacing.Bottom := 3;
  AEdit.BorderStyle := bsNone;
  AEdit.ReadOnly := True;
  AEdit.ScrollBars := ssAutoBoth;
  AEdit.TabWidth := 4;
  { A read-only VIEWER, not an editor.

    eoScrollPastEol is deliberately absent: it lets the caret, selection and
    horizontal scroll run past the end of the text into blank space, which in a
    viewer is just somewhere to get lost. Clicking at the end of a line still puts
    the caret at the end of that line; it simply stops there.

    eoKeepCaretX is what keeps the caret in its column while arrowing through
    lines of different lengths, which is worth having even here. }
  { eoScrollPastEof adds a screen of blank lines to the scroll range, which
    makes even short previews need a vertical scrollbar. }
  AEdit.Options := [eoKeepCaretX, eoHideRightMargin, eoBracketHighlight];
  AEdit.Options2 := [];
  AEdit.ExtraLineSpacing := 7;
  AEdit.Gutter.Visible := True;
  AEdit.Gutter.AutoSize := True;
  { SynEdit's gutter is sized from the digit count alone, so the numbers ended up
    touching the first character of a line. Give the column a little air. }
  AEdit.Gutter.LeftOffset := 6;
  AEdit.Gutter.RightOffset := 12;
  AEdit.Gutter.Parts[0].Visible := False;   { change marks }
  AEdit.Gutter.Parts[1].Visible := True;    { line numbers }
  { SynEdit ships SynDefaultFontQuality = fqNonAntialiased and copies it into the
    editor's Font, so the preview was the one place in the app with jagged text.
    Cocoa maps fqDefault/fqAntialiased to normal font smoothing. }
  AEdit.Font.Quality := fqDefault;
  AEdit.Visible := False;
end;

function TPreviewPane.ActiveEditor: TSynEdit;
begin
  if (FWrapBtn <> nil) and FWrapBtn.Down then
    Result := FWrapEdit
  else
    Result := FEdit;
end;

procedure TPreviewPane.RefreshText;
var
  Txt: string;
begin
  if FEdit = nil then Exit;
  Txt := TzDecodePreviewText(Pointer(FRaw), Length(FRaw), FEncIndex);
  FEdit.Lines.BeginUpdate;
  try
    FEdit.Lines.Text := Txt;
  finally
    FEdit.Lines.EndUpdate;
  end;
  if FWrapEdit <> nil then
  begin
    FWrapEdit.Lines.BeginUpdate;
    try
      FWrapEdit.Lines.Text := Txt;
    finally
      FWrapEdit.Lines.EndUpdate;
    end;
  end;
  { Start at the top-left corner like a fresh viewer, not where the previous
    file was scrolled to. }
  FEdit.CaretXY := Point(1, 1);
  FEdit.TopLine := 1;
  FEdit.LeftChar := 1;
  if FWrapEdit <> nil then
  begin
    FWrapEdit.CaretXY := Point(1, 1);
    FWrapEdit.TopLine := 1;
    FWrapEdit.LeftChar := 1;
  end;
end;

procedure TPreviewPane.ShowText(const AName: string; const ARaw: TBytes;
  AEncIndex: Integer; ATruncated: Boolean);
begin
  if FEdit = nil then Exit;
  FRaw := Copy(ARaw);
  FName := AName;
  FEncIndex := AEncIndex;
  FEncGuard := True;
  try
    if FEncCombo <> nil then FEncCombo.ItemIndex := FEncIndex;
  finally
    FEncGuard := False;
  end;
  { The extension is only a guess; the picker shows it and the user can change it
    for this file. A NEW file always starts from the guess, so switching files does
    not keep the previous file's manual choice. }
  { Decoding or SynEdit can still throw on hostile content; the preview is a
    convenience, so it must degrade to a hint instead of an unhandled exception. }
  try
    FLanguage := TzPreviewLanguageForFile(AName);
    SelectLanguage(FLanguage);
    SetHighlighter;
    RefreshText;
    if ATruncated then
    begin
      FEdit.Lines.Add('');
      FEdit.Lines.Add(rsPreviewTruncated);
      FWrapEdit.Lines.Add('');
      FWrapEdit.Lines.Add(rsPreviewTruncated);
    end;
  except
    on E: Exception do
    begin
      ClearText;
      ShowHintText(Format(rsPreviewLoadErrorFmt, [ExtractFileName(AName)]));
      Exit;
    end;
  end;
  FHint.Visible := False;
  FIsText := True;
  ClearImage;
  SizeTextDetails;
  UpdateEditorVisibility;
  FEdit.Invalidate;
  if FWrapEdit <> nil then FWrapEdit.Invalidate;
end;

procedure TPreviewPane.ShowHintText(const AText: string);
begin
  if (FHint = nil) or (FEdit = nil) then Exit;
  FIsText := False;
  UpdateEditorVisibility;
  ClearImage;
  FHint.Caption := AText;
  FHint.Visible := True;
  FHint.Invalidate;
end;

procedure TPreviewPane.ClearText;
begin
  FRaw := nil;
  FName := '';
  FIsText := False;
  UpdateEditorVisibility;
  if FEdit <> nil then
  begin
    FEdit.Highlighter := nil;
    if FHighlighter <> nil then FreeAndNil(FHighlighter);
    FEdit.Lines.Clear;
  end;
  if FWrapEdit <> nil then
  begin
    FWrapEdit.Highlighter := nil;
    FWrapEdit.Lines.Clear;
  end;
  if FHighlighter2 <> nil then FreeAndNil(FHighlighter2);
end;

function TPreviewPane.IsTextInput(AControl: TControl): Boolean;
begin
  Result := (AControl = FEncCombo) or (AControl = FLangCombo) or
    (AControl = FEdit) or (AControl = FWrapEdit);
end;

procedure TPreviewPane.UpdateEditorVisibility;
var
  Wrap: Boolean;
begin
  Wrap := (FWrapBtn <> nil) and FWrapBtn.Down;
  if FEdit <> nil then
    FEdit.Visible := FIsText and (not Wrap);
  if FWrapEdit <> nil then
    FWrapEdit.Visible := FIsText and Wrap;
  FBar.Visible := FIsText;
  FTextCard.Visible := FIsText;
end;

procedure TPreviewPane.ApplyThemePalette;
var
  St: TTyStyleSet;
  Bg, Ink: TColor;
  Pal: TZPreviewPalette;
begin
  if FEdit = nil then Exit;
  St := TyDefaultController.Model.ResolveStyle('TyPanel', '', []);
  if St.Background.Kind = tfkNone then
    Bg := clWindow
  else
    Bg := TyColorToLCL(St.Background.Color);
  if tpTextColor in St.Present then
    Ink := TyColorToLCL(St.TextColor)
  else
    Ink := clWindowText;
  Pal := TzMakePreviewPalette(Bg, Ink);
  TzPreviewStyleEditor(FEdit, Pal);
  if FWrapEdit <> nil then TzPreviewStyleEditor(FWrapEdit, Pal);
  if FHighlighter <> nil then
    TzPreviewTintHighlighter(FHighlighter, Pal);
  if FHighlighter2 <> nil then
    TzPreviewTintHighlighter(FHighlighter2, Pal);
  LayoutTextBar(nil);
end;

procedure TPreviewPane.SetHighlighter;
begin
  if FEdit = nil then Exit;
  if FHighlighter <> nil then
  begin
    FEdit.Highlighter := nil;
    FreeAndNil(FHighlighter);
  end;
  if FHighlighter2 <> nil then
  begin
    if FWrapEdit <> nil then FWrapEdit.Highlighter := nil;
    FreeAndNil(FHighlighter2);
  end;
  { FLanguage is the picker's current choice; PreviewLanguageNone builds no
    highlighter at all, which is what "None" (plain text) means. }
  FHighlighter := TzPreviewHighlighter(Self, FLanguage);
  FHighlighter2 := TzPreviewHighlighter(Self, FLanguage);
  if FHighlighter <> nil then
    FEdit.Highlighter := FHighlighter;
  if (FHighlighter2 <> nil) and (FWrapEdit <> nil) then
    FWrapEdit.Highlighter := FHighlighter2;
  ApplyThemePalette;
end;

procedure TPreviewPane.EncChange(Sender: TObject);
begin
  if FEncGuard or (FEncCombo = nil) then Exit;
  if (FEncCombo.ItemIndex < 0) or (FEncCombo.ItemIndex = FEncIndex) then Exit;
  FEncIndex := FEncCombo.ItemIndex;
  LayoutTextBar(nil);
  try
    RefreshText;
  except
    on E: Exception do
      ShowHintText(Format(rsPreviewLoadErrorFmt, [ExtractFileName(FName)]));
  end;
end;

procedure TPreviewPane.WrapClick(Sender: TObject);
var
  Src, Dst: TSynEdit;
  Row, TopRow: Integer;
begin
  if FWrapBtn = nil then Exit;
  Src := ActiveEditor;
  FWrapBtn.Down := not FWrapBtn.Down;
  Dst := ActiveEditor;
  { Switching viewers must not lose the reader's place. }
  if (Src <> nil) and (Dst <> nil) and (Src <> Dst) then
  begin
    Row := Src.CaretY;
    TopRow := Src.TopLine;
    UpdateEditorVisibility;
    Dst.CaretXY := Point(1, Row);
    Dst.TopLine := TopRow;
  end
  else
    UpdateEditorVisibility;
  if Dst <> nil then Dst.Invalidate;
end;

procedure TPreviewPane.LanguageChange(Sender: TObject);
begin
  { Ignore the programmatic write that shows the detected language. }
  if FLangGuard or (FLangCombo = nil) then Exit;
  if FLangCombo.ItemIndex < 0 then Exit;
  FLanguage := FLangCombo.ItemIndex;
  try
    SetHighlighter;
  except
    on E: Exception do
      ShowHintText(Format(rsPreviewLoadErrorFmt, [ExtractFileName(FName)]));
  end;
end;

procedure TPreviewPane.SelectLanguage(AIndex: Integer);
begin
  if FLangCombo = nil then Exit;
  FLangGuard := True;
  try
    if (AIndex < 0) or (AIndex >= FLangCombo.Items.Count) then AIndex := 0;
    FLangCombo.ItemIndex := AIndex;
  finally
    FLangGuard := False;
  end;
end;

end.
