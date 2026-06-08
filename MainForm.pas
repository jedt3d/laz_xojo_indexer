unit MainForm;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, ExtCtrls, Menus,
  StdCtrls, ComCtrls, LCLType, ParserTypes, XojoProject, XojoIndexer, fpjson, jsonparser;

type
  TfrmMain = class(TForm)
    pnlLeft: TPanel;
    pnlRight: TPanel;
    Splitter1: TSplitter;
    lbFiles: TListBox;
    tvDetails: TTreeView;
    pnlTop: TPanel;
    btnSelectProject: TButton;
    btnReindex: TButton;
    lblStats: TLabel;
    pnlSummary: TPanel;
    lblSummary: TLabel;
    TrayIcon1: TTrayIcon;
    PopupMenu1: TPopupMenu;
    miShowReport: TMenuItem;
    miReindex: TMenuItem;
    miDivider: TMenuItem;
    miAbout: TMenuItem;
    miExit: TMenuItem;
    
    procedure FormCreate(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure btnSelectProjectClick(Sender: TObject);
    procedure btnReindexClick(Sender: TObject);
    procedure lbFilesSelectionChange(Sender: TObject; User: Boolean);
    procedure TrayIcon1DblClick(Sender: TObject);
    procedure miShowReportClick(Sender: TObject);
    procedure miReindexClick(Sender: TObject);
    procedure miAboutClick(Sender: TObject);
    procedure miExitClick(Sender: TObject);
  private
    FProjectPath: string;
    FProjectFile: string;
    FRootPath: string;
    FIndexPath: string;
    FManifestJSON: TJSONData;
    FCodeTreeJSON: TJSONData;
    procedure LoadProjectIndex;
    procedure ClearReport;
    procedure UpdateSummary;
    procedure TriggerIndexing;
  public
  end;

var
  frmMain: TfrmMain;
  GlobalProjectPath: string = '';

implementation

{$R *.lfm}

procedure TfrmMain.FormCreate(Sender: TObject);
begin
  FProjectPath := '';
  FProjectFile := '';
  FRootPath := '';
  FIndexPath := '';
  FManifestJSON := Nil;
  FCodeTreeJSON := Nil;

  // Set up tray icon popup menu
  TrayIcon1.PopupMenu := PopupMenu1;
  TrayIcon1.ShowIcon := True;
  TrayIcon1.Visible := True;

  // Try to find project automatically from current directory or GlobalProjectPath
  if GlobalProjectPath <> '' then
  begin
    if DirectoryExists(GlobalProjectPath) then
      FProjectFile := FindXojoProject(GlobalProjectPath)
    else if FileExists(GlobalProjectPath) and (ExtractFileExt(GlobalProjectPath) = '.xojo_project') then
      FProjectFile := GlobalProjectPath;
  end;

  if FProjectFile = '' then
    FProjectFile := FindXojoProject('');

  if FProjectFile <> '' then
  begin
    FProjectPath := ExtractFilePath(FProjectFile);
    LoadProjectIndex;
  end
  else
  begin
    lblStats.Caption := 'No Xojo project found. Please select a project.';
  end;
end;

procedure TfrmMain.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  // Hide form instead of closing when clicking the [X] close button
  if Application.Terminated then
    CanClose := True
  else
  begin
    CanClose := False;
    Hide;
  end;
end;

procedure TfrmMain.btnSelectProjectClick(Sender: TObject);
var
  Dlg: TOpenDialog;
begin
  Dlg := TOpenDialog.Create(Self);
  try
    Dlg.Filter := 'Xojo Project (*.xojo_project)|*.xojo_project';
    Dlg.Title := 'Select Xojo Project File';
    if Dlg.Execute then
    begin
      FProjectFile := Dlg.FileName;
      FProjectPath := ExtractFilePath(FProjectFile);
      LoadProjectIndex;
    end;
  finally
    Dlg.Free;
  end;
end;

procedure TfrmMain.LoadProjectIndex;
var
  Items: TProjectItemList;
  MetaPath, ManifestPath, TreePath: string;
  I: Integer;
  MArr: TJSONArray;
  MObj: TJSONObject;
begin
  ClearReport;
  
  if not ParseXojoProject(FProjectFile, Items, FRootPath, FIndexPath) then
  begin
    lblStats.Caption := 'Failed to parse project file.';
    Exit;
  end;

  lblStats.Caption := 'Project: ' + ChangeFileExt(ExtractFileName(FProjectFile), '');

  ManifestPath := IncludeTrailingPathDelimiter(FIndexPath) + 'manifest.json';
  TreePath := IncludeTrailingPathDelimiter(FIndexPath) + 'codetree.json';

  if FileExists(ManifestPath) then
    FManifestJSON := ReadJSONFile(ManifestPath);

  if FileExists(TreePath) then
    FCodeTreeJSON := ReadJSONFile(TreePath);

  if FManifestJSON = Nil then
  begin
    lblStats.Caption := lblStats.Caption + ' (Not Indexed)';
    Exit;
  end;

  // Populate file list
  MArr := FManifestJSON as TJSONArray;
  lbFiles.Items.BeginUpdate;
  try
    for I := 0 to MArr.Count - 1 do
    begin
      MObj := MArr.Objects[I];
      lbFiles.Items.Add(MObj.Strings['path']);
    end;
  finally
    lbFiles.Items.EndUpdate;
  end;

  UpdateSummary;

  if lbFiles.Items.Count > 0 then
  begin
    lbFiles.ItemIndex := 0;
    lbFilesSelectionChange(lbFiles, True);
  end;
end;

procedure TfrmMain.ClearReport;
begin
  lbFiles.Clear;
  tvDetails.Items.Clear;
  if FManifestJSON <> Nil then
  begin
    FManifestJSON.Free;
    FManifestJSON := Nil;
  end;
  if FCodeTreeJSON <> Nil then
  begin
    FCodeTreeJSON.Free;
    FCodeTreeJSON := Nil;
  end;
end;

procedure TfrmMain.UpdateSummary;
var
  TotalFiles: Integer;
  TotalClasses: Integer;
  TotalWindows: Integer;
  TotalMethods: Integer;
  TotalProperties: Integer;
  TotalEvents: Integer;
  I: Integer;
  MArr: TJSONArray;
  MObj: TJSONObject;
  TreeObj: TJSONObject;
  FileKey: string;
  FileObj: TJSONObject;
begin
  TotalFiles := 0;
  TotalClasses := 0;
  TotalWindows := 0;
  TotalMethods := 0;
  TotalProperties := 0;
  TotalEvents := 0;

  if FManifestJSON <> Nil then
  begin
    MArr := FManifestJSON as TJSONArray;
    TotalFiles := MArr.Count;
    for I := 0 to MArr.Count - 1 do
    begin
      MObj := MArr.Objects[I];
      if (MObj.Strings['type'] = 'Class') or (MObj.Strings['type'] = 'Module') or (MObj.Strings['type'] = 'Interface') then
        Inc(TotalClasses)
      else if (MObj.Strings['type'] = 'DesktopWindow') or (MObj.Strings['type'] = 'MenuBar') then
        Inc(TotalWindows);
    end;
  end;

  if FCodeTreeJSON <> Nil then
  begin
    TreeObj := FCodeTreeJSON as TJSONObject;
    for I := 0 to TreeObj.Count - 1 do
    begin
      FileKey := TreeObj.Names[I];
      if TreeObj.Items[I].JSONType = jtObject then
      begin
        FileObj := TreeObj.Objects[FileKey];
        if FileObj.Find('methods') <> Nil then
          TotalMethods := TotalMethods + TJSONObject(FileObj.Find('methods')).Count;
        if FileObj.Find('properties') <> Nil then
          TotalProperties := TotalProperties + TJSONObject(FileObj.Find('properties')).Count;
        if FileObj.Find('events') <> Nil then
          TotalEvents := TotalEvents + TJSONObject(FileObj.Find('events')).Count;
      end;
    end;
  end;

  lblSummary.Caption := Format(
    'Summary: %d Files (%d Classes/Modules, %d Windows) | %d Methods | %d Properties | %d Events | Savings: 5-8x Tokens',
    [TotalFiles, TotalClasses, TotalWindows, TotalMethods, TotalProperties, TotalEvents]
  );
end;

procedure TfrmMain.lbFilesSelectionChange(Sender: TObject; User: Boolean);
var
  SelIndex: Integer;
  FilePath: string;
  FileObj: TJSONObject;
  RootNode, CatNode: TTreeNode;
  I, J: Integer;
  SectionKey: string;
  SectionObj: TJSONObject;
  ControlsArr: TJSONArray;
  CtrlObj: TJSONObject;
begin
  tvDetails.Items.BeginUpdate;
  try
    tvDetails.Items.Clear;
    SelIndex := lbFiles.ItemIndex;
    if (SelIndex < 0) or (FCodeTreeJSON = Nil) then
      Exit;

    FilePath := lbFiles.Items[SelIndex];
    FileObj := (FCodeTreeJSON as TJSONObject).Find(FilePath) as TJSONObject;
    if FileObj = Nil then
      Exit;

    // Root node
    RootNode := tvDetails.Items.Add(Nil, FileObj.Strings['entity'] + ' (' + FileObj.Strings['type'] + ')');
    RootNode.ImageIndex := 0;

    // Controls (Windows only)
    ControlsArr := FileObj.Find('controls') as TJSONArray;
    if (ControlsArr <> Nil) and (ControlsArr.Count > 0) then
    begin
      CatNode := tvDetails.Items.AddChild(RootNode, 'Controls');
      for I := 0 to ControlsArr.Count - 1 do
      begin
        CtrlObj := ControlsArr.Objects[I];
        tvDetails.Items.AddChild(CatNode, CtrlObj.Strings['name'] + ' : ' + CtrlObj.Strings['type']);
      end;
    end;

    // Other categories: Methods, Properties, Events, Constants, Enums, Hooks
    for I := 0 to FileObj.Count - 1 do
    begin
      SectionKey := FileObj.Names[I];
      if (SectionKey = 'type') or (SectionKey = 'entity') or (SectionKey = 'inherits') or
         (SectionKey = 'implements') or (SectionKey = 'controls') then
        Continue;

      SectionObj := FileObj.Items[I] as TJSONObject;
      if (SectionObj <> Nil) and (SectionObj.Count > 0) then
      begin
        CatNode := tvDetails.Items.AddChild(RootNode, SectionKey);
        for J := 0 to SectionObj.Count - 1 do
        begin
          tvDetails.Items.AddChild(
            CatNode,
            Format('%s (Line %d)', [SectionObj.Names[J], SectionObj.Integers[SectionObj.Names[J]]])
          );
        end;
      end;
    end;
    
    RootNode.Expand(True);
  finally
    tvDetails.Items.EndUpdate;
  end;
end;

procedure TfrmMain.btnReindexClick(Sender: TObject);
begin
  TriggerIndexing;
end;

procedure TfrmMain.TriggerIndexing;
var
  Msg: string;
  Count: Integer;
begin
  if FProjectFile = '' then
  begin
    ShowMessage('Please select a Xojo project first.');
    Exit;
  end;

  lblStats.Caption := 'Indexing...';
  Application.ProcessMessages;

  if CmdIndex(FProjectFile, '', Msg, Count) then
  begin
    LoadProjectIndex;
    TrayIcon1.BalloonTitle := 'Xojo Indexer';
    TrayIcon1.BalloonHint := Format('Indexing completed successfully!' + sLineBreak + 'Indexed %d files.', [Count]);
    TrayIcon1.BalloonFlags := bfInfo;
    TrayIcon1.BalloonTimeout := 3000;
    TrayIcon1.ShowBalloonHint;
  end;
end;

procedure TfrmMain.TrayIcon1DblClick(Sender: TObject);
begin
  if Visible then
    Hide
  else
  begin
    Show;
    WindowState := wsNormal;
    BringToFront;
  end;
end;

procedure TfrmMain.miShowReportClick(Sender: TObject);
begin
  Show;
  WindowState := wsNormal;
  BringToFront;
end;

procedure TfrmMain.miReindexClick(Sender: TObject);
begin
  TriggerIndexing;
end;

procedure TfrmMain.miAboutClick(Sender: TObject);
var
  AboutText: string;
begin
  AboutText := 'Xojo Project Indexer' + sLineBreak +
               'Version: ' + VERSION_STR + sLineBreak +
               'Built: ' + {$I %DATE%} + ' ' + {$I %TIME%} + sLineBreak +
               'Copyright (c) 2026 Worajedt Sitthidumrong' + sLineBreak + sLineBreak +
               'Optimizes Xojo codebase parsing and indexing for AI agent workflows.';
  Application.MessageBox(PChar(AboutText), 'About Xojo Indexer', MB_OK or MB_ICONINFORMATION);
end;

procedure TfrmMain.miExitClick(Sender: TObject);
begin
  Application.Terminate;
end;

end.
