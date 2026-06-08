unit XojoProject;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, ParserTypes;

function FindXojoProject(StartPath: string): string;
function ParseXojoProject(const FilePath: string; out Items: TProjectItemList; out RootPath, IndexPath: string): Boolean;

implementation

function FindXojoProject(StartPath: string): string;
var
  CurrentDir, ParentDir: string;
  SR: TSearchRec;
  Found: Boolean;
begin
  Result := '';
  if StartPath = '' then
    CurrentDir := GetCurrentDir
  else
    CurrentDir := ExpandFileName(StartPath);

  Found := False;
  while not Found do
  begin
    CurrentDir := IncludeTrailingPathDelimiter(CurrentDir);
    if FindFirst(CurrentDir + '*.xojo_project', faAnyFile and not faDirectory, SR) = 0 then
    begin
      Result := CurrentDir + SR.Name;
      FindClose(SR);
      Found := True;
      Exit;
    end;
    FindClose(SR);

    // Move to parent directory
    ParentDir := ExcludeTrailingPathDelimiter(CurrentDir);
    ParentDir := ExtractFileDir(ParentDir);
    
    if (ParentDir = '') or (ParentDir = ExcludeTrailingPathDelimiter(CurrentDir)) then
      Break; // Reached root directory
      
    CurrentDir := ParentDir;
  end;
end;

function ParseXojoProject(const FilePath: string; out Items: TProjectItemList; out RootPath, IndexPath: string): Boolean;
var
  List: TStringList;
  I: Integer;
  Line: string;
  Parts, SemiParts: TStringList;
  ItemType, Rest: string;
  Name, RelPath, ID, ParentID: string;
  NewItem: TProjectItem;
  EqualsPos: Integer;
begin
  Result := False;
  SetLength(Items, 0);
  RootPath := ExtractFilePath(FilePath);
  IndexPath := IncludeTrailingPathDelimiter(RootPath) + '.xojo_index';

  if not FileExists(FilePath) then
    Exit;

  List := TStringList.Create;
  Parts := TStringList.Create;
  SemiParts := TStringList.Create;
  
  try
    List.LoadFromFile(FilePath);
    for I := 0 to List.Count - 1 do
    begin
      Line := Trim(List[I]);
      if (Line = '') or (Pos('=', Line) = 0) then
        Continue;

      Parts.Clear;
      // Split by '=': parts[0] is ItemType, parts[1] is rest
      // We do SplitN by splitting on first '='
      EqualsPos := Pos('=', Line);
      ItemType := Trim(Copy(Line, 1, EqualsPos - 1));
      Rest := Trim(Copy(Line, EqualsPos + 1, Length(Line)));

      // Skip non-file keys
      if (ItemType = 'Type') or (ItemType = 'RBProjectVersion') or 
         (ItemType = 'MinIDEVersion') or (ItemType = 'OrigIDEVersion') or 
         (ItemType = 'BuildSteps') then
        Continue;

      // Parse rest: Name;RelativePath;&hID;&hParentID;bool
      // Using TStringList to split by ';'
      SemiParts.Clear;
      SemiParts.Delimiter := ';';
      SemiParts.StrictDelimiter := True;
      SemiParts.DelimitedText := Rest;

      if SemiParts.Count < 5 then
        Continue;

      Name := SemiParts[0];
      RelPath := SemiParts[1];
      ID := SemiParts[2];
      ParentID := SemiParts[3];

      // Skip Folder and Library items (no files)
      if (ItemType = 'Folder') or (ItemType = 'Library') then
        Continue;

      if RelPath = '' then
        Continue;

      // Skip files without extensions
      if Pos('.', RelPath) = 0 then
        Continue;

      // Add to list
      NewItem.ItemType := ItemType;
      NewItem.DisplayName := Name;
      // Convert Unix paths in project to Windows paths if on Windows
      NewItem.RelativePath := SetDirSeparators(RelPath);
      NewItem.ID := ID;
      NewItem.ParentID := ParentID;

      SetLength(Items, Length(Items) + 1);
      Items[High(Items)] := NewItem;
    end;
    Result := True;
  finally
    List.Free;
    Parts.Free;
    SemiParts.Free;
  end;
end;

end.
