unit WindowParser;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, ParserTypes, CodeParser, StrUtils, fpjson;

function ParseWindowFile(const FilePath: string): TWindowEntry;

implementation

// Split a line into whitespace-separated words
procedure SplitWords(const S: string; Words: TStringList);
var
  I, Start: Integer;
  InWord: Boolean;
begin
  Words.Clear;
  InWord := False;
  Start := 1;
  for I := 1 to Length(S) do
  begin
    if (S[I] = ' ') or (S[I] = #9) or (S[I] = #13) or (S[I] = #10) then
    begin
      if InWord then
      begin
        Words.Add(Copy(S, Start, I - Start));
        InWord := False;
      end;
    end
    else
    begin
      if not InWord then
      begin
        Start := I;
        InWord := True;
      end;
    end;
  end;
  if InWord then
    Words.Add(Copy(S, Start, Length(S) - Start + 1));
end;

function ParseWindowFile(const FilePath: string): TWindowEntry;
var
  List: TStringList;
  LineNum: Integer;
  Line, Trimmed, Lowered: string;
  State: string;
  PendingName: Boolean;
  PendingLineNum: Integer;
  CurrentControl: string;
  Depth: Integer;
  ControlList: TStringList; // Used for deduplication
  Entry: TWindowEntry;
  Words: TStringList;
  Ctrl: TWindowControl;
  Name, Key: string;
begin
  Result := nil;
  if not FileExists(FilePath) then
    Exit;

  List := TStringList.Create;
  Entry := TWindowEntry.Create;
  ControlList := TStringList.Create;
  ControlList.Sorted := True;
  ControlList.Duplicates := dupIgnore;
  Words := TStringList.Create;

  try
    List.LoadFromFile(FilePath);
    LineNum := 0;
    State := 'INIT';
    PendingName := False;
    PendingLineNum := 0;
    CurrentControl := '';
    Depth := 0;

    while LineNum < List.Count do
    begin
      Line := List[LineNum];
      Inc(LineNum);
      Trimmed := Trim(Line);
      Lowered := LowerCase(Trimmed);

      if State = 'INIT' then
      begin
        if AnsiStartsStr('#tag desktopwindow', Lowered) or AnsiStartsStr('#tag window', Lowered) then
        begin
          State := 'IN_WINDOW_DEF';
        end;
      end
      
      else if State = 'IN_WINDOW_DEF' then
      begin
        if (AnsiStartsStr('begin desktopwindow ', Lowered) or AnsiStartsStr('begin window ', Lowered)) and (Depth = 0) then
        begin
          SplitWords(Trimmed, Words);
          if Words.Count >= 3 then
          begin
            Entry.EntityType := Words[1];
            Entry.Entity := Words[2];
          end;
          Depth := 1;
        end
        else if (AnsiStartsStr('begin ', Lowered) or AnsiStartsStr('begin:', Lowered)) and (Depth > 0) then
        begin
          SplitWords(Trimmed, Words);
          if Words.Count >= 3 then
          begin
            // Direct child control (depth = 1)
            if Depth = 1 then
            begin
              Name := Words[2];
              if ControlList.IndexOf(Name) = -1 then
              begin
                ControlList.Add(Name);
                Ctrl.Name := Name;
                Ctrl.ControlType := Words[1];
                SetLength(Entry.Controls, Length(Entry.Controls) + 1);
                Entry.Controls[High(Entry.Controls)] := Ctrl;
              end;
            end;
          end;
          Inc(Depth);
        end;

        if Trimmed = 'End' then
        begin
          Dec(Depth);
          if Depth = 0 then
            State := 'AFTER_DEF';
        end;

        if AnsiStartsStr('#tag enddesktopwindow', Lowered) or AnsiStartsStr('#tag endwindow', Lowered) then
          State := 'AFTER_DEF';
      end
      
      else if State = 'AFTER_DEF' then
      begin
        if AnsiStartsStr('#tag windowcode', Lowered) then
          State := 'IN_WC'
        else if AnsiStartsStr('#tag events ', Lowered) then
        begin
          SplitWords(Trimmed, Words);
          if Words.Count >= 3 then
            CurrentControl := Words[2];
          State := 'IN_CE';
        end
        else if AnsiStartsStr('#tag viewbehavior', Lowered) then
          State := 'SKIP_VIEW';
      end
      
      else if State = 'IN_WC' then
      begin
        if AnsiStartsStr('#tag endwindowcode', Lowered) then
          State := 'AFTER_WC'
        else if AnsiStartsStr('#tag method', Lowered) or AnsiStartsStr('#tag menuhandler', Lowered) then
        begin
          State := 'IN_WC_METHOD';
          PendingName := True;
          PendingLineNum := LineNum;
        end
        else if AnsiStartsStr('#tag property', Lowered) or AnsiStartsStr('#tag computedproperty', Lowered) then
        begin
          State := 'IN_WC_PROPERTY';
          PendingName := True;
          PendingLineNum := LineNum;
        end
        else if AnsiStartsStr('#tag event', Lowered) then
        begin
          State := 'IN_WC_EVENT';
          PendingName := True;
          PendingLineNum := LineNum;
        end;
      end
      
      else if State = 'IN_WC_METHOD' then
      begin
        if PendingName and (Trimmed <> '') and (not AnsiStartsStr('#tag', Lowered)) then
        begin
          Name := ExtractSubFunctionName(Trimmed);
          if Name <> '' then
            Entry.Methods.Add(Name, PendingLineNum);
          PendingName := False;
        end;
        if AnsiStartsStr('#tag endmethod', Lowered) or AnsiStartsStr('#tag endmenuhandler', Lowered) then
          State := 'IN_WC';
      end
      
      else if State = 'IN_WC_PROPERTY' then
      begin
        if PendingName and (Trimmed <> '') and (not AnsiStartsStr('#tag', Lowered)) then
        begin
          Name := ExtractPropertyName(Trimmed);
          if Name <> '' then
            Entry.Properties.Add(Name, PendingLineNum);
          PendingName := False;
        end;
        if AnsiStartsStr('#tag endproperty', Lowered) or AnsiStartsStr('#tag endcomputedproperty', Lowered) then
          State := 'IN_WC';
      end
      
      else if State = 'IN_WC_EVENT' then
      begin
        if PendingName and (Trimmed <> '') and (not AnsiStartsStr('#tag', Lowered)) then
        begin
          Name := ExtractSubFunctionName(Trimmed);
          if Name <> '' then
            Entry.Events.Add(Name, PendingLineNum);
          PendingName := False;
        end;
        if AnsiStartsStr('#tag endevent', Lowered) then
          State := 'IN_WC';
      end
      
      else if State = 'AFTER_WC' then
      begin
        if AnsiStartsStr('#tag events ', Lowered) then
        begin
          SplitWords(Trimmed, Words);
          if Words.Count >= 3 then
            CurrentControl := Words[2];
          State := 'IN_CE';
        end
        else if AnsiStartsStr('#tag viewbehavior', Lowered) then
          State := 'SKIP_VIEW';
      end
      
      else if State = 'IN_CE' then
      begin
        if AnsiStartsStr('#tag endevents', Lowered) then
          State := 'AFTER_WC'
        else if AnsiStartsStr('#tag event', Lowered) then
        begin
          State := 'IN_CE_EVENT';
          PendingName := True;
          PendingLineNum := LineNum;
        end;
      end
      
      else if State = 'IN_CE_EVENT' then
      begin
        if PendingName and (Trimmed <> '') and (not AnsiStartsStr('#tag', Lowered)) then
        begin
          Name := ExtractSubFunctionName(Trimmed);
          if Name <> '' then
          begin
            Key := CurrentControl + '.' + Name;
            Entry.Events.Add(Key, PendingLineNum);
          end;
          PendingName := False;
        end;
        if AnsiStartsStr('#tag endevent', Lowered) then
          State := 'IN_CE';
      end
      
      else if State = 'SKIP_VIEW' then
      begin
        if AnsiStartsStr('#tag endviewbehavior', Lowered) then
          State := 'AFTER_WC';
      end;
    end;

    Result := Entry;
  except
    Entry.Free;
    raise;
  end;
  
  List.Free;
  ControlList.Free;
  Words.Free;
end;

end.
