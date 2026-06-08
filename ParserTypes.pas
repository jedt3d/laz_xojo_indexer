unit ParserTypes;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson;

type
  // ProjectItem represents a single item in a .xojo_project file
  TProjectItem = record
    ItemType: string;     // Class, Module, Interface, DesktopWindow, etc.
    DisplayName: string;
    RelativePath: string;
    ID: string;
    ParentID: string;
  end;

  TProjectItemList = array of TProjectItem;

  // CodeEntry represents a parsed .xojo_code file
  TCodeEntry = class
  public
    EntityType: string;   // Class, Module, Interface
    Entity: string;
    InheritsName: string;
    ImplementsList: TStringList;
    Methods: TJSONObject;
    Properties: TJSONObject;
    Events: TJSONObject;
    Constants: TJSONObject;
    Enums: TJSONObject;
    Hooks: TJSONObject;
    
    constructor Create;
    destructor Destroy; override;
    function ToJSONObject: TJSONObject;
  end;

  // WindowControl represents a control in a window file
  TWindowControl = record
    Name: string;
    ControlType: string;
  end;

  // WindowEntry represents a parsed .xojo_window file
  TWindowEntry = class
  public
    EntityType: string;   // DesktopWindow, Window
    Entity: string;
    Controls: array of TWindowControl;
    Methods: TJSONObject;
    Events: TJSONObject;
    Properties: TJSONObject;
    
    constructor Create;
    destructor Destroy; override;
    function ToJSONObject: TJSONObject;
  end;

  // ManifestEntry represents a single file in manifest.json
  TManifestEntry = record
    Path: string;
    ItemType: string;
    Entity: string;
    Size: Int64;
    ModTime: string;
  end;

  TManifest = array of TManifestEntry;

  // FileMeta stores mtime and size for a single file
  TFileMeta = record
    MTime: string;
    Size: Int64;
  end;

  // MetaFile represents meta.json
  TMetaFile = class
  public
    Version: string;
    IndexedAt: string;
    ProjectHash: string;
    Files: TJSONObject;
    
    constructor Create;
    destructor Destroy; override;
    function ToJSONObject: TJSONObject;
  end;

  // ClassDeps represents dependencies for a single class
  TClassDeps = record
    Inherits: string;
    Implements: TStringList;
  end;

implementation

{ TCodeEntry }

constructor TCodeEntry.Create;
begin
  inherited Create;
  EntityType := '';
  Entity := '';
  InheritsName := '';
  ImplementsList := TStringList.Create;
  Methods := TJSONObject.Create;
  Properties := TJSONObject.Create;
  Events := TJSONObject.Create;
  Constants := TJSONObject.Create;
  Enums := TJSONObject.Create;
  Hooks := TJSONObject.Create;
end;

destructor TCodeEntry.Destroy;
begin
  ImplementsList.Free;
  Methods.Free;
  Properties.Free;
  Events.Free;
  Constants.Free;
  Enums.Free;
  Hooks.Free;
  inherited Destroy;
end;

function TCodeEntry.ToJSONObject: TJSONObject;
var
  JSON: TJSONObject;
  ImplArray: TJSONArray;
  I: Integer;
begin
  JSON := TJSONObject.Create;
  JSON.Add('type', EntityType);
  JSON.Add('entity', Entity);
  if InheritsName <> '' then
    JSON.Add('inherits', InheritsName);
    
  if ImplementsList.Count > 0 then
  begin
    ImplArray := TJSONArray.Create;
    for I := 0 to ImplementsList.Count - 1 do
      ImplArray.Add(ImplementsList[I]);
    JSON.Add('implements', ImplArray);
  end;
  
  JSON.Add('methods', Methods.Clone as TJSONObject);
  JSON.Add('properties', Properties.Clone as TJSONObject);
  JSON.Add('events', Events.Clone as TJSONObject);
  JSON.Add('constants', Constants.Clone as TJSONObject);
  JSON.Add('enums', Enums.Clone as TJSONObject);
  JSON.Add('hooks', Hooks.Clone as TJSONObject);
  
  Result := JSON;
end;

{ TWindowEntry }

constructor TWindowEntry.Create;
begin
  inherited Create;
  EntityType := '';
  Entity := '';
  SetLength(Controls, 0);
  Methods := TJSONObject.Create;
  Events := TJSONObject.Create;
  Properties := TJSONObject.Create;
end;

destructor TWindowEntry.Destroy;
begin
  Methods.Free;
  Events.Free;
  Properties.Free;
  inherited Destroy;
end;

function TWindowEntry.ToJSONObject: TJSONObject;
var
  JSON: TJSONObject;
  CtrlArray: TJSONArray;
  CtrlObj: TJSONObject;
  I: Integer;
begin
  JSON := TJSONObject.Create;
  JSON.Add('type', EntityType);
  JSON.Add('entity', Entity);
  
  CtrlArray := TJSONArray.Create;
  for I := 0 to High(Controls) do
  begin
    CtrlObj := TJSONObject.Create;
    CtrlObj.Add('name', Controls[I].Name);
    CtrlObj.Add('type', Controls[I].ControlType);
    CtrlArray.Add(CtrlObj);
  end;
  JSON.Add('controls', CtrlArray);
  
  JSON.Add('methods', Methods.Clone as TJSONObject);
  JSON.Add('events', Events.Clone as TJSONObject);
  JSON.Add('properties', Properties.Clone as TJSONObject);
  
  Result := JSON;
end;

{ TMetaFile }

constructor TMetaFile.Create;
begin
  inherited Create;
  Version := '';
  IndexedAt := '';
  ProjectHash := '';
  Files := TJSONObject.Create;
end;

destructor TMetaFile.Destroy;
begin
  Files.Free;
  inherited Destroy;
end;

function TMetaFile.ToJSONObject: TJSONObject;
var
  JSON: TJSONObject;
begin
  JSON := TJSONObject.Create;
  JSON.Add('version', Version);
  JSON.Add('indexedAt', IndexedAt);
  JSON.Add('projectHash', ProjectHash);
  JSON.Add('files', Files.Clone as TJSONObject);
  Result := JSON;
end;

end.
