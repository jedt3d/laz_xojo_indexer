program laz_xojo_indexer;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}
  cthreads,
  {$ENDIF}
  Interfaces, // this includes the LCL widgetset
  Forms, Windows, SysUtils, Classes,
  MainForm, ParserTypes, XojoProject, XojoIndexer;

{$R *.res}

procedure PrintUsage;
begin
  WriteLn('laz_xojo_indexer v' + VERSION_STR + ' - Lazarus Xojo Project Indexer');
  WriteLn('Reduce AI agent token costs by 5-8x on large Xojo projects');
  WriteLn;
  WriteLn('USAGE:');
  WriteLn('  laz_xojo_indexer.exe <command> [options] [path]');
  WriteLn;
  WriteLn('COMMANDS:');
  WriteLn('  setup [PATH]              Configure a Xojo project for indexing');
  WriteLn('                            Creates CLAUDE.md, .xojo_index/, and hooks');
  WriteLn('  index [PATH]              Build or rebuild all indexes');
  WriteLn('    --file PATH             Re-index only a single file (incremental)');
  WriteLn('  check [PATH]              Check if indexes are fresh (exit code: 0 = fresh, 1 = stale)');
  WriteLn('  gui [PATH]                Launch directly in GUI Mode (shows report window)');
  WriteLn;
  WriteLn('If no commands are specified, the application launches in System Tray mode.');
end;

function IsConsoleAllocatedForUs: Boolean;
var
  ProcList: array[0..1] of DWORD;
  Count: DWORD;
begin
  Result := False;
  // GetConsoleProcessList is standard on Windows
  Count := GetConsoleProcessList(@ProcList[0], 2);
  if Count = 1 then
    Result := True;
end;

var
  I: Integer;
  Arg: string;
  Command: string;
  ProjectPath: string;
  FilePath: string;
  Msg: string;
  IsFresh: Boolean;
  Count: Integer;
begin
  Command := '';
  ProjectPath := '';
  FilePath := '';

  // Parse command line arguments
  I := 1;
  while I <= ParamCount do
  begin
    Arg := ParamStr(I);
    if (Arg = '--help') or (Arg = '-h') or (Arg = 'help') then
    begin
      PrintUsage;
      Halt(0);
    end
    else if (Arg = '--version') or (Arg = '-v') or (Arg = 'version') then
    begin
      WriteLn('laz_xojo_indexer v' + VERSION_STR);
      Halt(0);
    end
    else if (Arg = '--file') then
    begin
      Inc(I);
      if I <= ParamCount then FilePath := ParamStr(I);
    end
    else if (Arg = '--project') then
    begin
      Inc(I);
      if I <= ParamCount then ProjectPath := ParamStr(I);
    end
    else if (Command = '') and ((Arg = 'setup') or (Arg = 'index') or (Arg = 'check') or (Arg = 'gui')) then
    begin
      Command := Arg;
    end
    else if ProjectPath = '' then
    begin
      ProjectPath := Arg;
    end;
    Inc(I);
  end;

  if Command <> '' then
  begin
    // CLI Mode
    if Command = 'setup' then
    begin
      if CmdSetup(ProjectPath, Msg) then
      begin
        WriteLn(Msg);
        Halt(0);
      end
      else
      begin
        WriteLn('Error: ' + Msg);
        Halt(1);
      end;
    end
    
    else if Command = 'index' then
    begin
      if CmdIndex(ProjectPath, FilePath, Msg, Count) then
      begin
        if FilePath <> '' then
          WriteLn(Format('Successfully indexed changed file: %s', [FilePath]))
        else
          WriteLn(Format('Successfully built all indexes. Indexed %d files.', [Count]));
        Halt(0);
      end
      else
      begin
        WriteLn('Error: ' + Msg);
        Halt(1);
      end;
    end
    
    else if Command = 'check' then
    begin
      if CmdCheck(ProjectPath, IsFresh, Msg) then
      begin
        if IsFresh then
        begin
          WriteLn('Indexes are fresh.');
          Halt(0);
        end
        else
        begin
          WriteLn('Indexes are stale.');
          Halt(1);
        end;
      end
      else
      begin
        WriteLn('Error: ' + Msg);
        Halt(1);
      end;
    end
    
    else if Command = 'gui' then
    begin
      GlobalProjectPath := ProjectPath;
      if IsConsoleAllocatedForUs then
      begin
        ShowWindow(GetConsoleWindow, SW_HIDE);
      end;
      Application.Scaled := True;
      Application.Initialize;
      Application.ShowMainForm := True;
      Application.CreateForm(TfrmMain, frmMain);
      frmMain.Show;
      Application.Run;
      Halt(0);
    end;
  end;

  // GUI / Tray Mode (No arguments specified)
  // Hide console window if it was allocated specifically for us
  if IsConsoleAllocatedForUs then
  begin
    ShowWindow(GetConsoleWindow, SW_HIDE);
  end;

  Application.Scaled := True;
  Application.Initialize;
  Application.ShowMainForm := False;
  Application.CreateForm(TfrmMain, frmMain);
  Application.Run;
end.
