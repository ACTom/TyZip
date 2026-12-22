program api_smart_extract;
{$mode objfpc}{$H+}
{ Smart extraction of a wrapper archive, and the staged-tree commit.

  A .tar.gz documented by api_formats extracts to ONE bare .tar file. Smart
  extraction must not do that: it lists and extracts through the inner tar and
  finally strips the single top-level folder while committing the staged tree.
  Everything here uses real archives on disk, no mocks. }
uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, Classes, Process, tzip.api, tzip.engine, tzip.extract,
  tzip.jobs, tzip.commands, tzip.batch;

var
  Fails, Passes: Integer;
  Root: string;

procedure Check(ACond: Boolean; const AMsg: string);
begin
  if ACond then Inc(Passes)
  else
  begin
    Inc(Fails);
    WriteLn('FAIL ', AMsg);
  end;
end;

procedure EqStr(const AGot, AWant, AMsg: string);
begin
  if AGot = AWant then Inc(Passes)
  else
  begin
    Inc(Fails);
    WriteLn(Format('FAIL %s: got [%s] want [%s]', [AMsg, AGot, AWant]));
  end;
end;

procedure DelTree(const P: string);
begin
  if P = '' then Exit;
  ExecuteProcess('/bin/rm', ['-rf', P]);
end;

function ReadText(const P: string): string;
var
  S: TStringList;
begin
  Result := '';
  if not FileExists(P) then Exit;
  S := TStringList.Create;
  try
    S.LoadFromFile(P);
    Result := S.Text;
  finally S.Free; end;
end;

procedure WriteText(const P, AText: string);
var
  S: TStringList;
begin
  ForceDirectories(ExtractFileDir(P));
  S := TStringList.Create;
  try
    S.Text := AText;
    S.SaveToFile(P);
  finally S.Free; end;
end;

function MakeSettings(const AFmt: string): TCreateSettings;
begin
  Result := Default(TCreateSettings);
  Result.FormatName := AFmt;
  Result.Level := 5;
end;

{ The wrapper every test works on: photos.tar.gz holding photos/a.txt and
  photos/sub/b.txt. Built through the same input collector the UI uses. }
function BuildWrapper(out AArchive: string): Boolean;
var
  S: TCreateSettings;
  Src: TStringList;
  Set1: TZInputSet;
  Err: string;
begin
  Result := False;
  AArchive := Root + '/photos.tar.gz';
  WriteText(Root + '/src/photos/a.txt', 'alpha');
  WriteText(Root + '/src/photos/sub/b.txt', 'beta');
  Src := TStringList.Create;
  Set1 := Default(TZInputSet);
  try
    Src.Add(Root + '/src/photos');
    Set1 := TzCollectInputs(Src, '');
    S := MakeSettings('gzip');
    Err := '';
    Result := TzCreateArchive(AArchive, S, Set1.Recs, Err) = TZ7Z_OK;
    if not Result then
      WriteLn('FAIL fixture: gzip archive (', Err, ')');
  finally
    TzInputSetFree(Set1);
    Src.Free;
  end;
end;

{ List the wrapper the way the batch flow does, and hand back entries plus the
  engine indices they came from. }
function ListWrapper(const AArchive: string; out AEntries: TExtractEntryArray;
  out AIndices: TLongWordArray): Boolean;
var
  Listing: TListing;
  I: Integer;
begin
  Result := TzListArchiveByPath(AArchive, '', Listing) = TZ7Z_OK;
  SetLength(AEntries, Length(Listing));
  SetLength(AIndices, Length(Listing));
  for I := 0 to High(Listing) do
  begin
    AEntries[I].Name := Listing[I].Name;
    AEntries[I].IsDir := Listing[I].IsDir;
    AIndices[I] := Listing[I].EntryIndex;
  end;
  Result := Result and (Length(Listing) > 0);
end;

function RunJob(J: TZJob): Boolean;
var
  R: Integer;
  Err: string;
begin
  J.Start;
  J.WaitFor;
  Result := J.TakeResult(R, Err) and (R = TZ7Z_OK);
  if not Result then WriteLn('job error: ', Err);
end;

procedure TestWrapperDestination;
var
  Archive, Err, Dest: string;
  Ctx: TArchiveContext;
begin
  Check(BuildWrapper(Archive), 'destination: create wrapper');
  Check(TzOpenContext(Archive, 'photos.tar.gz', '', nil, False, Root, Ctx, Err)
    = TZ7Z_OK, 'destination: open wrapper');
  if Ctx = nil then Exit;
  try
    Check(Ctx.TemporarySource, 'destination: the TAR is temporary');
    Dest := ResolveDialogExtractDir(ExtractFileDir(Ctx.OriginalPath),
      Root + '/configured', Root + '/home');
    EqStr(Dest, Root, 'destination: extract beside the original, outside the session');
  finally
    Ctx.Free;
  end;
end;

procedure TestExtractHere;
var
  Archive, Dest: string;
  OpenJob, ExtractJob, DialogJob, Retry: TZJob;
  Options: TExtractOptions;
begin
  Check(BuildWrapper(Archive), 'here: create wrapper');
  Dest := Root + '/here';
  ForceDirectories(Dest);
  OpenJob := TZJob.Create(jkOpen);
  try
    OpenJob.Path := Archive;
    OpenJob.DisplayName := 'photos.tar.gz';
    OpenJob.Dest := Dest;
    OpenJob.Password := 'saved';
    OpenJob.NameCodepage := 932;
    Check(RunJob(OpenJob), 'here: open wrapper');
    if OpenJob.Ctx = nil then Exit;
    Options := DefaultExtractOptions(Dest);
    Options.DeleteArchiveAfter := True;
    Options.OpenAfter := True;
    DialogJob := TzNewDialogExtractJob(OpenJob.Ctx, Options, '',
      TzAllIndices(OpenJob.Ctx));
    Retry := DialogJob.Clone;
    DialogJob.Free;
    try
      EqStr(Retry.DeleteArchivePath, Archive, 'retry targets the original wrapper');
      Check(Retry.OpenAfter, 'retry keeps its own open-after choice');
    finally Retry.Free; end;

    { A completely skipped request must not arm the next shortcut. }
    DialogJob := TzNewDialogExtractJob(OpenJob.Ctx, Options, '', nil);
    Check(DialogJob = nil, 'all skipped: no job or completion actions');
    DialogJob.Free;
    ExtractJob := TzNewExtractHereJob(OpenJob);
  finally
    OpenJob.Free;
  end;
  try
    EqStr(ExtractJob.Dest, Dest, 'here: destination survives the open job');
    EqStr(ExtractJob.DeleteArchivePath, '', 'here: no stale archive deletion');
    Check(not ExtractJob.OpenAfter, 'here: no stale open-after choice');
    EqStr(ExtractJob.Password, 'saved', 'here: password survives the open job');
    Check(ExtractJob.NameCodepage = 932, 'here: encoding survives the open job');
    Check(RunJob(ExtractJob), 'here: source survives the open job');
    EqStr(Trim(ReadText(Dest + '/photos/sub/b.txt')), 'beta', 'here: nested content');
  finally
    ExtractJob.Free;
  end;
end;

procedure TestListedBatch(Mode: TBatchMode);
var
  Archive, Dest: string;
  Entries: TExtractEntryArray;
  Indices: TLongWordArray;
  Paths: TStringList;
  Batch: TBatchRun;
  J: TZJob;
begin
  Check(BuildWrapper(Archive), 'plain batch: create wrapper');
  Check(ListWrapper(Archive, Entries, Indices), 'plain batch: list inner TAR');
  Dest := Root + '/batch-' + IntToStr(Ord(Mode));
  Paths := TStringList.Create;
  Paths.Add(Archive);
  Batch := TBatchRun.Create(Paths, Dest, ecSkip, Mode);
  try
    if Mode = bmFolder then Dest := Dest + '/photos';
    WriteText(Dest + '/photos/a.txt', 'existing');
    Check(Batch.Resolve(Batch.StartNext, Entries, Indices, ecSkip),
      'plain batch: keep unskipped inner indices');
    J := TzNewExtractJob(Archive, 'photos.tar.gz', '', Batch[0].Dest,
      Batch.CurrentIndices);
    try
      Check(RunJob(J), 'plain batch: indices match extracted archive');
      EqStr(Trim(ReadText(Dest + '/photos/a.txt')), 'existing', 'plain batch: skip');
      EqStr(Trim(ReadText(Dest + '/photos/sub/b.txt')), 'beta', 'plain batch: content');
    finally J.Free; end;
  finally
    Batch.Free;
    Paths.Free;
  end;
end;

procedure TestQuickBatch;
var
  Archive, Dest: string;
  J: TZJob;
begin
  Check(BuildWrapper(Archive), 'quick batch: create wrapper');
  Dest := Root + '/quick-batch';
  ForceDirectories(Dest);
  J := TzNewBatchExtractJob(Archive, Dest, '');
  try
    Check(RunJob(J), 'quick batch: extract whole wrapper');
    EqStr(Trim(ReadText(Dest + '/photos/sub/b.txt')), 'beta',
      'quick batch: same inner tree as the listed batch');
  finally J.Free; end;
end;

procedure TestWrapperExtractsInnerTree;
var
  Archive, Staging, Final, Err: string;
  Entries: TExtractEntryArray;
  Indices: TLongWordArray;
  Plan: TSmartPlan;
begin
  if not BuildWrapper(Archive) then Exit;
  Check(ListWrapper(Archive, Entries, Indices), 'wrapper: list through the inner tar');

  Plan := TzSmartPlan(Archive, Root + '/out', Entries);
  Check(Plan.Layout = slStripOneRoot, 'wrapper: one root folder strips');
  EqStr(Plan.Root, 'photos', 'wrapper: root is the tar folder');

  Staging := Root + '/staging';
  DelTree(Staging);
  ForceDirectories(Staging);
  Err := '';
  Check(TzExtractInContext(Archive, '', Indices, Staging, Err) = TZ7Z_OK,
    'wrapper: context extraction succeeds (' + Err + ')');
  Check(FileExists(Staging + '/photos/a.txt'),
    'wrapper: the inner tar tree is extracted');
  Check(FileExists(Staging + '/photos/sub/b.txt'),
    'wrapper: nested file inside the tar');
  { The whole point: no bare .tar file lands instead of the tree. }
  Check(not FileExists(Staging + '/photos.tar'),
    'wrapper: no bare .tar file');
  Check(not FileExists(Staging + '/' + ExtractFileName(Archive)),
    'wrapper: the wrapper itself was not unpacked as one stream');

  Final := Root + '/final';
  DelTree(Final);
  Check(TzCommitStagedTree(Staging, Final, Plan.Root, True),
    'wrapper: commit the staged tree');
  EqStr(Trim(ReadText(Final + '/a.txt')), 'alpha', 'wrapper: flattened file');
  EqStr(Trim(ReadText(Final + '/sub/b.txt')), 'beta',
    'wrapper: flattened nested file');
  Check(not DirectoryExists(Final + '/photos'),
    'wrapper: the stripped root folder is gone');
end;

procedure TestCommitRules;
var
  Staging, Dest: string;
begin
  { Replace is explicit: the caller resolved "overwrite" before extracting. }
  Staging := Root + '/stage-replace';
  Dest := Root + '/dest-replace';
  DelTree(Staging);
  DelTree(Dest);
  WriteText(Staging + '/a.txt', 'new');
  WriteText(Dest + '/a.txt', 'old');
  Check(TzCommitStagedTree(Staging, Dest, '', True), 'commit: replace succeeds');
  EqStr(Trim(ReadText(Dest + '/a.txt')), 'new', 'commit: existing file replaced');

  { Without replace, a collision fails instead of silently replacing. }
  Staging := Root + '/stage-keep';
  Dest := Root + '/dest-keep';
  DelTree(Staging);
  DelTree(Dest);
  WriteText(Staging + '/a.txt', 'new');
  WriteText(Dest + '/a.txt', 'old');
  Check(not TzCommitStagedTree(Staging, Dest, '', False),
    'commit: collision without replace fails');
  EqStr(Trim(ReadText(Dest + '/a.txt')), 'old', 'commit: existing file preserved');
end;

{ The production path: a real TZJob runs the whole worker branch (unwrap,
  staging, commit, cleanup). The helpers above passing is not enough -- the app
  never calls them directly. }
procedure TestSmartJob;
var
  Archive, Final, Err, StagingPattern: string;
  Entries: TExtractEntryArray;
  Indices: TLongWordArray;
  Plan: TSmartPlan;
  J: TZJob;
  R: Integer;
  Done: Boolean;
  Deadline: QWord;
  Found: TSearchRec;
begin
  if not BuildWrapper(Archive) then Exit;
  if not ListWrapper(Archive, Entries, Indices) then Exit;
  Plan := TzSmartPlan(Archive, Root + '/job-out', Entries);
  Final := Root + '/job-final';
  DelTree(Final);

  J := TzNewSmartExtractJob(Archive, ExtractFileName(Archive), '',
    Final, Plan.Root, Indices);
  try
    J.Start;
    Done := False;
    Deadline := GetTickCount64 + 30000;
    while (not Done) and (GetTickCount64 < Deadline) do
    begin
      Done := J.TakeResult(R, Err);
      if not Done then Sleep(10);
    end;
    Check(Done, 'job: finished in time');
    Check(R = TZ7Z_OK, 'job: extraction ok (' + Err + ')');
  finally
    J.Free;
  end;

  Check(FileExists(Final + '/a.txt'), 'job: flattened file exists');
  Check(FileExists(Final + '/sub/b.txt'), 'job: flattened nested file exists');
  Check(not DirectoryExists(Final + '/photos'), 'job: stripped root is gone');
  StagingPattern := Final + '/.tyzip-smart-*';
  Check(FindFirst(StagingPattern, faAnyFile, Found) <> 0,
    'job: no staging directory left behind');
  FindClose(Found);
end;

begin
  Fails := 0;
  Passes := 0;
  SetMultiByteConversionCodePage(CP_UTF8);
  DefaultSystemCodePage := CP_UTF8;
  if not TzLoadLibrary(ParamStr(0)) then
  begin
    WriteLn('FAIL engine library');
    Halt(2);
  end;

  Root := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'tyzip-smart-' +
    IntToStr(GetProcessID);
  DelTree(Root);
  ForceDirectories(Root);

  TestWrapperExtractsInnerTree;
  TestWrapperDestination;
  TestExtractHere;
  TestListedBatch(bmPlain);
  TestListedBatch(bmFolder);
  TestQuickBatch;
  TestCommitRules;
  TestSmartJob;

  DelTree(Root);

  WriteLn;
  WriteLn(Format('PASSED %d, FAILED %d', [Passes, Fails]));
  if Fails <> 0 then Halt(1);
end.
