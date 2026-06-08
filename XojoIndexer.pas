unit XojoIndexer;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, ParserTypes, XojoProject, CodeParser, WindowParser, sha1, fpjson, jsonparser;

const
  VERSION_STR = '1.0.0';

function ComputeProjectHash(const FilePath: string): string;
function BuildFullIndex(const ProjectFile: string; out CodeTree, ManifestJSON, DependenciesJSON, MetaJSON: TJSONData; out IndexedCount: Integer): Boolean;
function BuildIncrementalIndex(const ProjectFile, ChangedFile: string; out CodeTree, ManifestJSON, DependenciesJSON, MetaJSON: TJSONData): Boolean;
function WriteIndexOutput(const IndexPath: string; CodeTree, ManifestJSON, DependenciesJSON, MetaJSON: TJSONData): Boolean;

function CmdCheck(const ProjectPath: string; out IsFresh: Boolean; out Msg: string): Boolean;
function CmdIndex(const ProjectPath, FilePath: string; out Msg: string; out IndexedCount: Integer): Boolean;
function CmdSetup(const ProjectPath: string; out Msg: string): Boolean;
function ReadJSONFile(const FilePath: string): TJSONData;

implementation

function FormatISO8601(DT: TDateTime): string;
begin
  Result := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss"Z"', DT);
end;

function GetFileModTimeISO(const FilePath: string): string;
var
  Age: LongInt;
begin
  Age := FileAge(FilePath);
  if Age > -1 then
    Result := FormatISO8601(FileDateToDateTime(Age))
  else
    Result := FormatISO8601(Now);
end;

function ComputeProjectHash(const FilePath: string): string;
var
  FS: TFileStream;
  Context: TSHA1Context;
  Digest: TSHA1Digest;
  Buffer: array[0..4095] of Byte;
  BytesRead: Integer;
begin
  Result := '';
  if not FileExists(FilePath) then Exit;
  FS := TFileStream.Create(FilePath, fmOpenRead or fmShareDenyWrite);
  try
    SHA1Init(Context);
    repeat
      BytesRead := FS.Read(Buffer, SizeOf(Buffer));
      if BytesRead > 0 then
        SHA1Update(Context, Buffer[0], BytesRead);
    until BytesRead = 0;
    SHA1Final(Context, Digest);
    Result := SHA1Print(Digest);
  finally
    FS.Free;
  end;
end;

function BuildDependencies(CodeTree: TJSONObject): TJSONObject;
var
  Graph, ClassesObj, ReverseObj: TJSONObject;
  Key: string;
  I, J: Integer;
  EntryObj, ClassDeps: TJSONObject;
  InheritsName: string;
  ImplArray: TJSONArray;
  RevArray: TJSONArray;
begin
  Graph := TJSONObject.Create;
  ClassesObj := TJSONObject.Create;
  ReverseObj := TJSONObject.Create;
  
  Graph.Add('classes', ClassesObj);
  Graph.Add('reverse', ReverseObj);

  for I := 0 to CodeTree.Count - 1 do
  begin
    Key := CodeTree.Names[I];
    if CodeTree.Items[I].JSONType <> jtObject then
      Continue;
      
    EntryObj := CodeTree.Objects[Key];
    if EntryObj.Strings['entity'] = '' then
      Continue;
      
    ClassDeps := TJSONObject.Create;
    InheritsName := '';
    if EntryObj.Find('inherits') <> Nil then
      InheritsName := EntryObj.Strings['inherits'];
    if InheritsName <> '' then
      ClassDeps.Add('inherits', InheritsName);
      
    ImplArray := EntryObj.Find('implements') as TJSONArray;
    if ImplArray <> Nil then
      ClassDeps.Add('implements', ImplArray.Clone as TJSONArray);
      
    ClassesObj.Add(EntryObj.Strings['entity'], ClassDeps);

    // Build reverse map
    if InheritsName <> '' then
    begin
      RevArray := ReverseObj.Find(InheritsName) as TJSONArray;
      if RevArray = Nil then
      begin
        RevArray := TJSONArray.Create;
        ReverseObj.Add(InheritsName, RevArray);
      end;
      RevArray.Add(EntryObj.Strings['entity']);
    end;
  end;

  Result := Graph;
end;

function BuildFullIndex(const ProjectFile: string; out CodeTree, ManifestJSON, DependenciesJSON, MetaJSON: TJSONData; out IndexedCount: Integer): Boolean;
var
  Items: TProjectItemList;
  RootPath, IndexPath: string;
  I: Integer;
  Item: TProjectItem;
  FilePath: string;
  SR: TSearchRec;
  CodeTreeObj: TJSONObject;
  ManifestArr: TJSONArray;
  MetaObj, MetaFiles: TJSONObject;
  FileMeta: TJSONObject;
  CodeEntry: TCodeEntry;
  WindowEntry: TWindowEntry;
  EntryObj: TJSONObject;
  Ext: string;
  EntityName: string;
  PCodeTreeItem: TJSONData;
begin
  Result := False;
  CodeTree := Nil;
  ManifestJSON := Nil;
  DependenciesJSON := Nil;
  MetaJSON := Nil;
  IndexedCount := 0;

  if not ParseXojoProject(ProjectFile, Items, RootPath, IndexPath) then
    Exit;

  CodeTreeObj := TJSONObject.Create;
  ManifestArr := TJSONArray.Create;
  MetaObj := TJSONObject.Create;
  MetaFiles := TJSONObject.Create;

  MetaObj.Add('version', VERSION_STR);
  MetaObj.Add('indexedAt', FormatISO8601(Now));
  MetaObj.Add('projectHash', ComputeProjectHash(ProjectFile));
  MetaObj.Add('files', MetaFiles);

  for I := 0 to High(Items) do
  begin
    Item := Items[I];
    FilePath := RootPath + Item.RelativePath;

    if not FileExists(FilePath) then
      Continue;

    // Stat the file
    if FindFirst(FilePath, faAnyFile, SR) = 0 then
    begin
      FileMeta := TJSONObject.Create;
      FileMeta.Add('mtime', FormatISO8601(FileDateToDateTime(SR.Time)));
      FileMeta.Add('size', TJSONInt64Number.Create(SR.Size));
      MetaFiles.Add(Item.RelativePath, FileMeta);
      
      EntryObj := Nil;
      Ext := LowerCase(ExtractFileExt(FilePath));

      if (Item.ItemType = 'Class') or (Item.ItemType = 'Module') or (Item.ItemType = 'Interface') then
      begin
        if Ext = '.xojo_code' then
        begin
          CodeEntry := ParseCodeFile(FilePath);
          if CodeEntry <> Nil then
          begin
            EntryObj := CodeEntry.ToJSONObject;
            CodeEntry.Free;
          end;
        end;
      end
      else if (Item.ItemType = 'DesktopWindow') or (Item.ItemType = 'MenuBar') or (Item.ItemType = 'DesktopToolbar') then
      begin
        if Ext = '.xojo_window' then
        begin
          WindowEntry := ParseWindowFile(FilePath);
          if WindowEntry <> Nil then
          begin
            EntryObj := WindowEntry.ToJSONObject;
            WindowEntry.Free;
          end;
        end;
      end;

      if EntryObj <> Nil then
      begin
        CodeTreeObj.Add(Item.RelativePath, EntryObj);
        
        // Add to manifest
        EntryObj := TJSONObject.Create;
        EntryObj.Add('path', Item.RelativePath);
        EntryObj.Add('type', Item.ItemType);
        
        // Find entity name
        EntityName := '';
        PCodeTreeItem := CodeTreeObj.Find(Item.RelativePath);
        if PCodeTreeItem <> Nil then
          EntityName := (PCodeTreeItem as TJSONObject).Strings['entity'];
          
        EntryObj.Add('entity', EntityName);
        EntryObj.Add('size', TJSONInt64Number.Create(SR.Size));
        EntryObj.Add('modTime', FormatISO8601(FileDateToDateTime(SR.Time)));
        EntryObj.Add('sizeBytes', TJSONInt64Number.Create(SR.Size));
        ManifestArr.Add(EntryObj);
        
        Inc(IndexedCount);
      end;
    end;
    FindClose(SR);
  end;

  CodeTree := CodeTreeObj;
  ManifestJSON := ManifestArr;
  DependenciesJSON := BuildDependencies(CodeTreeObj);
  MetaJSON := MetaObj;
  Result := True;
end;

function BuildIncrementalIndex(const ProjectFile, ChangedFile: string; out CodeTree, ManifestJSON, DependenciesJSON, MetaJSON: TJSONData): Boolean;
var
  Items: TProjectItemList;
  RootPath, IndexPath: string;
  I: Integer;
  Item: TProjectItem;
  FoundItem: Boolean;
  FilePath: string;
  SR: TSearchRec;
  CodeTreeObj: TJSONObject;
  ManifestArr: TJSONArray;
  MetaObj, MetaFiles: TJSONObject;
  FileMeta: TJSONObject;
  CodeEntry: TCodeEntry;
  WindowEntry: TWindowEntry;
  EntryObj, ExistingM: TJSONObject;
  Ext: string;
  FoundManifest: Boolean;
begin
  Result := False;
  CodeTreeObj := CodeTree as TJSONObject;
  ManifestArr := ManifestJSON as TJSONArray;
  MetaObj := MetaJSON as TJSONObject;

  if (CodeTreeObj = Nil) or (ManifestArr = Nil) or (MetaObj = Nil) then
    Exit;

  if not ParseXojoProject(ProjectFile, Items, RootPath, IndexPath) then
    Exit;

  FoundItem := False;
  for I := 0 to High(Items) do
  begin
    if Items[I].RelativePath = ChangedFile then
    begin
      Item := Items[I];
      FoundItem := True;
      Break;
    end;
  end;

  if not FoundItem then
    Exit;

  FilePath := RootPath + Item.RelativePath;
  if not FileExists(FilePath) then
    Exit;

  MetaFiles := MetaObj.Objects['files'];
  if FindFirst(FilePath, faAnyFile, SR) = 0 then
  begin
    // Update Meta Files
    MetaFiles.Delete(Item.RelativePath);
    FileMeta := TJSONObject.Create;
    FileMeta.Add('mtime', FormatISO8601(FileDateToDateTime(SR.Time)));
    FileMeta.Add('size', TJSONInt64Number.Create(SR.Size));
    MetaFiles.Add(Item.RelativePath, FileMeta);

    MetaObj.Delete('indexedAt');
    MetaObj.Add('indexedAt', FormatISO8601(Now));

    EntryObj := Nil;
    Ext := LowerCase(ExtractFileExt(FilePath));

    if (Item.ItemType = 'Class') or (Item.ItemType = 'Module') or (Item.ItemType = 'Interface') then
    begin
      if Ext = '.xojo_code' then
      begin
        CodeEntry := ParseCodeFile(FilePath);
        if CodeEntry <> Nil then
        begin
          EntryObj := CodeEntry.ToJSONObject;
          CodeEntry.Free;
        end;
      end;
    end
    else if (Item.ItemType = 'DesktopWindow') or (Item.ItemType = 'MenuBar') or (Item.ItemType = 'DesktopToolbar') then
    begin
      if Ext = '.xojo_window' then
      begin
        WindowEntry := ParseWindowFile(FilePath);
        if WindowEntry <> Nil then
        begin
          EntryObj := WindowEntry.ToJSONObject;
          WindowEntry.Free;
        end;
      end;
    end;

    if EntryObj <> Nil then
    begin
      CodeTreeObj.Delete(Item.RelativePath);
      CodeTreeObj.Add(Item.RelativePath, EntryObj);

      // Update Manifest
      FoundManifest := False;
      for I := 0 to ManifestArr.Count - 1 do
      begin
        ExistingM := ManifestArr.Objects[I];
        if ExistingM.Strings['path'] = Item.RelativePath then
        begin
          ExistingM.Delete('entity');
          ExistingM.Add('entity', EntryObj.Strings['entity']);
          ExistingM.Delete('size');
          ExistingM.Add('size', TJSONInt64Number.Create(SR.Size));
          ExistingM.Delete('modTime');
          ExistingM.Add('modTime', FormatISO8601(FileDateToDateTime(SR.Time)));
          ExistingM.Delete('sizeBytes');
          ExistingM.Add('sizeBytes', TJSONInt64Number.Create(SR.Size));
          FoundManifest := True;
          Break;
        end;
      end;

      if not FoundManifest then
      begin
        EntryObj := TJSONObject.Create;
        EntryObj.Add('path', Item.RelativePath);
        EntryObj.Add('type', Item.ItemType);
        EntryObj.Add('entity', (CodeTreeObj.Find(Item.RelativePath) as TJSONObject).Strings['entity']);
        EntryObj.Add('size', TJSONInt64Number.Create(SR.Size));
        EntryObj.Add('modTime', FormatISO8601(FileDateToDateTime(SR.Time)));
        EntryObj.Add('sizeBytes', TJSONInt64Number.Create(SR.Size));
        ManifestArr.Add(EntryObj);
      end;
      
      // Rebuild dependencies
      if DependenciesJSON <> Nil then
        DependenciesJSON.Free;
      DependenciesJSON := BuildDependencies(CodeTreeObj);
      Result := True;
    end;
  end;
  FindClose(SR);
end;

function WriteJSONFile(const FilePath: string; JSON: TJSONData): Boolean;
var
  S: string;
  FS: TFileStream;
  TempPath: string;
begin
  Result := False;
  S := JSON.FormatJSON;
  TempPath := FilePath + '.tmp';
  try
    FS := TFileStream.Create(TempPath, fmCreate);
    try
      if Length(S) > 0 then
        FS.Write(S[1], Length(S));
      Result := True;
    finally
      FS.Free;
    end;
    
    if Result then
    begin
      if FileExists(FilePath) then
        DeleteFile(FilePath);
      Result := RenameFile(TempPath, FilePath);
    end;
  except
    if FileExists(TempPath) then
      DeleteFile(TempPath);
  end;
end;

function WriteIndexOutput(const IndexPath: string; CodeTree, ManifestJSON, DependenciesJSON, MetaJSON: TJSONData): Boolean;
begin
  Result := False;
  if not DirectoryExists(IndexPath) then
  begin
    if not ForceDirectories(IndexPath) then
      Exit;
  end;

  if not WriteJSONFile(IncludeTrailingPathDelimiter(IndexPath) + 'codetree.json', CodeTree) then Exit;
  if not WriteJSONFile(IncludeTrailingPathDelimiter(IndexPath) + 'manifest.json', ManifestJSON) then Exit;
  if not WriteJSONFile(IncludeTrailingPathDelimiter(IndexPath) + 'dependencies.json', DependenciesJSON) then Exit;
  if not WriteJSONFile(IncludeTrailingPathDelimiter(IndexPath) + 'meta.json', MetaJSON) then Exit;
  Result := True;
end;

function ReadJSONFile(const FilePath: string): TJSONData;
var
  FS: TFileStream;
  S: string;
  Parser: TJSONParser;
begin
  Result := Nil;
  if not FileExists(FilePath) then Exit;
  try
    FS := TFileStream.Create(FilePath, fmOpenRead or fmShareDenyWrite);
    try
      SetLength(S, FS.Size);
      if FS.Size > 0 then
        FS.Read(S[1], FS.Size);
    finally
      FS.Free;
    end;
    
    Parser := TJSONParser.Create(S);
    try
      Result := Parser.Parse;
    finally
      Parser.Free;
    end;
  except
    // Parse error
  end;
end;

function CmdCheck(const ProjectPath: string; out IsFresh: Boolean; out Msg: string): Boolean;
var
  ProjFile: string;
  Items: TProjectItemList;
  RootPath, IndexPath: string;
  MetaPath: string;
  MetaJSON: TJSONData;
  MetaObj, MetaFiles, FileMeta: TJSONObject;
  I: Integer;
  Item: TProjectItem;
  FilePath: string;
  SR: TSearchRec;
  CurrentTime: string;
  IndexedFiles: TStringList;
begin
  IsFresh := False;
  Msg := '';
  ProjFile := FindXojoProject(ProjectPath);
  if ProjFile = '' then
  begin
    Msg := 'Error: no .xojo_project file found';
    Exit(False);
  end;

  if not ParseXojoProject(ProjFile, Items, RootPath, IndexPath) then
  begin
    Msg := 'Error: failed to parse project';
    Exit(False);
  end;

  MetaPath := IncludeTrailingPathDelimiter(IndexPath) + 'meta.json';
  MetaJSON := ReadJSONFile(MetaPath);
  if MetaJSON = Nil then
  begin
    IsFresh := False; // No meta.json -> stale
    Exit(True);
  end;

  try
    MetaObj := MetaJSON as TJSONObject;
    MetaFiles := MetaObj.Objects['files'];
    
    // Check if files have changed
    for I := 0 to MetaFiles.Count - 1 do
    begin
      Item.RelativePath := MetaFiles.Names[I];
      FilePath := RootPath + Item.RelativePath;
      FileMeta := MetaFiles.Objects[Item.RelativePath];
      
      if not FileExists(FilePath) then
      begin
        IsFresh := False; // Deleted file -> stale
        Exit(True);
      end;
      
      if FindFirst(FilePath, faAnyFile, SR) = 0 then
      begin
        CurrentTime := FormatISO8601(FileDateToDateTime(SR.Time));
        if (CurrentTime <> FileMeta.Strings['mtime']) or (SR.Size <> FileMeta.Integers['size']) then
        begin
          IsFresh := False; // Changed file -> stale
          FindClose(SR);
          Exit(True);
        end;
      end;
      FindClose(SR);
    end;
    
    // Check for newly added files
    IndexedFiles := TStringList.Create;
    IndexedFiles.Sorted := True;
    for I := 0 to MetaFiles.Count - 1 do
      IndexedFiles.Add(MetaFiles.Names[I]);
      
    for I := 0 to High(Items) do
    begin
      if IndexedFiles.IndexOf(Items[I].RelativePath) = -1 then
      begin
        IsFresh := False; // New file -> stale
        IndexedFiles.Free;
        Exit(True);
      end;
    end;
    IndexedFiles.Free;

    IsFresh := True;
    Result := True;
  finally
    MetaJSON.Free;
  end;
end;

function CmdIndex(const ProjectPath, FilePath: string; out Msg: string; out IndexedCount: Integer): Boolean;
var
  ProjFile: string;
  Items: TProjectItemList;
  RootPath, IndexPath: string;
  CodeTree, ManifestJSON, DependenciesJSON, MetaJSON: TJSONData;
  MetaPath, TreePath, ManifestPath, DepsPath: string;
begin
  Result := False;
  Msg := '';
  IndexedCount := 0;
  ProjFile := FindXojoProject(ProjectPath);
  if ProjFile = '' then
  begin
    Msg := 'Error: no .xojo_project file found';
    Exit;
  end;

  if not ParseXojoProject(ProjFile, Items, RootPath, IndexPath) then
  begin
    Msg := 'Error: failed to parse project';
    Exit;
  end;

  if FilePath <> '' then
  begin
    // Incremental index
    MetaPath := IncludeTrailingPathDelimiter(IndexPath) + 'meta.json';
    TreePath := IncludeTrailingPathDelimiter(IndexPath) + 'codetree.json';
    ManifestPath := IncludeTrailingPathDelimiter(IndexPath) + 'manifest.json';
    DepsPath := IncludeTrailingPathDelimiter(IndexPath) + 'dependencies.json';
    
    MetaJSON := ReadJSONFile(MetaPath);
    CodeTree := ReadJSONFile(TreePath);
    ManifestJSON := ReadJSONFile(ManifestPath);
    DependenciesJSON := ReadJSONFile(DepsPath);
    
    if (MetaJSON <> Nil) and (CodeTree <> Nil) and (ManifestJSON <> Nil) then
    begin
      if BuildIncrementalIndex(ProjFile, FilePath, CodeTree, ManifestJSON, DependenciesJSON, MetaJSON) then
      begin
        Result := WriteIndexOutput(IndexPath, CodeTree, ManifestJSON, DependenciesJSON, MetaJSON);
        IndexedCount := 1;
      end
      else
        Msg := 'Incremental build failed';
    end
    else
    begin
      // Fallback to full build
      if MetaJSON <> Nil then MetaJSON.Free;
      if CodeTree <> Nil then CodeTree.Free;
      if ManifestJSON <> Nil then ManifestJSON.Free;
      if DependenciesJSON <> Nil then DependenciesJSON.Free;
      
      if BuildFullIndex(ProjFile, CodeTree, ManifestJSON, DependenciesJSON, MetaJSON, IndexedCount) then
        Result := WriteIndexOutput(IndexPath, CodeTree, ManifestJSON, DependenciesJSON, MetaJSON);
    end;
    
    if CodeTree <> Nil then CodeTree.Free;
    if ManifestJSON <> Nil then ManifestJSON.Free;
    if DependenciesJSON <> Nil then DependenciesJSON.Free;
    if MetaJSON <> Nil then MetaJSON.Free;
  end
  else
  begin
    // Full index
    if BuildFullIndex(ProjFile, CodeTree, ManifestJSON, DependenciesJSON, MetaJSON, IndexedCount) then
    begin
      Result := WriteIndexOutput(IndexPath, CodeTree, ManifestJSON, DependenciesJSON, MetaJSON);
      CodeTree.Free;
      ManifestJSON.Free;
      DependenciesJSON.Free;
      MetaJSON.Free;
    end
    else
      Msg := 'Full build failed';
  end;
end;

function CmdSetup(const ProjectPath: string; out Msg: string): Boolean;
var
  ProjFile: string;
  Items: TProjectItemList;
  RootPath, IndexPath: string;
  ClaudeMdPath: string;
  List: TStringList;
  Content: string;
  XojiInstructions: string;
  HooksDir, HookPath: string;
begin
  Result := False;
  Msg := '';
  ProjFile := FindXojoProject(ProjectPath);
  if ProjFile = '' then
  begin
    Msg := 'Error: no .xojo_project file found';
    Exit;
  end;

  if not ParseXojoProject(ProjFile, Items, RootPath, IndexPath) then
  begin
    Msg := 'Error: failed to parse project';
    Exit;
  end;

  ClaudeMdPath := IncludeTrailingPathDelimiter(RootPath) + 'CLAUDE.md';
  List := TStringList.Create;
  try
    if FileExists(ClaudeMdPath) then
    begin
      List.LoadFromFile(ClaudeMdPath);
      Content := List.Text;
    end
    else
    begin
      Content := '# CLAUDE.md' + sLineBreak + sLineBreak + 
                 'This file provides guidance to Claude Code when working with this Xojo project.' + sLineBreak + sLineBreak;
    end;

    if Pos('## Using laz_xojo_indexer for token-efficient indexing', Content) > 0 then
    begin
      Msg := '✓ laz_xojo_indexer instructions already present in CLAUDE.md';
      Result := True;
      Exit;
    end;

    XojiInstructions := 
      '## Using laz_xojo_indexer for token-efficient indexing' + sLineBreak + sLineBreak +
      '### Before starting any task:' + sLineBreak +
      '```bash' + sLineBreak +
      '# From project root, run freshness check' + sLineBreak +
      'laz_xojo_indexer check || laz_xojo_indexer index' + sLineBreak +
      '```' + sLineBreak + sLineBreak +
      '### Index files in .xojo_index/:' + sLineBreak +
      '- **codetree.json** — Maps file paths to {entity, methods, properties, events, line numbers}' + sLineBreak +
      '- **manifest.json** — All files with their types and entity names' + sLineBreak +
      '- **dependencies.json** — Class inheritance and interface relationships' + sLineBreak +
      '- **meta.json** — Project hash and file modification times (for freshness)' + sLineBreak + sLineBreak +
      '### How to use them:' + sLineBreak + sLineBreak +
      '1. **Find a method/property**: Query codetree.json' + sLineBreak +
      '   ```bash' + sLineBreak +
      '   cat .xojo_index/codetree.json | grep -A 20 "MainWindow.xojo_window"' + sLineBreak +
      '   ```' + sLineBreak +
      '   Returns: "Button1.Pressed": 78 → method at line 78' + sLineBreak + sLineBreak +
      '2. **Read only what''s needed**:' + sLineBreak +
      '   ```bash' + sLineBreak +
      '   sed -n ''70,90p'' AppSrc/MainWindow.xojo_window' + sLineBreak +
      '   ```' + sLineBreak +
      '   Skip scanning the entire 3000-line file' + sLineBreak + sLineBreak +
      '3. **Understand relationships**: Query dependencies.json' + sLineBreak +
      '   ```bash' + sLineBreak +
      '   cat .xojo_index/dependencies.json | grep -A 5 "OrderForm"' + sLineBreak +
      '   ```' + sLineBreak +
      '   See what OrderForm inherits from and which classes depend on it' + sLineBreak + sLineBreak +
      '### Why this saves tokens:' + sLineBreak +
      '- Instead of reading entire 3KB–50KB files, read only 20–50 lines' + sLineBreak +
      '- Instead of blindly scanning all classes, query the dependency graph' + sLineBreak +
      '- Instead of re-parsing file structure, use pre-computed line numbers' + sLineBreak +
      '- **Result**: 5–8× fewer tokens per task' + sLineBreak;

    Content := Content + sLineBreak + XojiInstructions;
    List.Text := Content;
    List.SaveToFile(ClaudeMdPath);
    Msg := '✓ Updated CLAUDE.md with laz_xojo_indexer instructions';

    // Copy pre-task hook
    HooksDir := IncludeTrailingPathDelimiter(RootPath) + '.claude' + PathDelim + 'hooks';
    if not DirectoryExists(HooksDir) then
      ForceDirectories(HooksDir);

    HookPath := IncludeTrailingPathDelimiter(HooksDir) + 'pre-task.sh';
    if not FileExists(HookPath) then
    begin
      List.Clear;
      List.Add('#!/bin/bash');
      List.Add('# laz_xojo_indexer pre-task hook: Auto-refresh indexes before each Claude Code task');
      List.Add('set -e');
      List.Add('PROJECT_ROOT=$(git rev-parse --show-toplevel 2>/dev/null || pwd)');
      List.Add('cd "$PROJECT_ROOT"');
      List.Add('INDEXER="${PROJECT_ROOT}/laz_xojo_indexer.exe"');
      List.Add('if [ ! -f "$INDEXER" ]; then');
      List.Add('    INDEXER=$(command -v laz_xojo_indexer || echo "")');
      List.Add('    if [ -z "$INDEXER" ]; then');
      List.Add('        exit 0');
      List.Add('    fi');
      List.Add('fi');
      List.Add('if ! "$INDEXER" check 2>/dev/null; then');
      List.Add('    echo "[laz_xojo_indexer] Index stale, rebuilding..." >&2');
      List.Add('    "$INDEXER" index >/dev/null 2>&1');
      List.Add('    echo "[laz_xojo_indexer] Indexes refreshed" >&2');
      List.Add('fi');
      List.Add('exit 0');
      List.SaveToFile(HookPath);
      Msg := Msg + sLineBreak + '✓ Created .claude/hooks/pre-task.sh';
    end;

    Result := True;
  finally
    List.Free;
  end;
end;

end.
