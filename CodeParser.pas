unit CodeParser;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, ParserTypes, StrUtils, fpjson;

function ParseCodeFile(const FilePath: string): TCodeEntry;
function ExtractSubFunctionName(const ALine: string): string;
function ExtractPropertyName(const ALine: string): string;
function ExtractAttrValue(const ALine, AttrName: string): string;

implementation

function ExtractLastWord(const S: string): string;
var
  Words: TStringList;
begin
  Result := '';
  Words := TStringList.Create;
  try
    Words.Delimiter := ' ';
    Words.DelimitedText := S;
    if Words.Count > 0 then
      Result := Trim(Words[Words.Count - 1]);
  finally
    Words.Free;
  end;
end;

function ExtractEntityName(const ALine: string): string;
begin
  Result := ExtractLastWord(ALine);
end;

function ExtractSubFunctionName(const ALine: string): string;
var
  Line: string;
  SubIdx, FuncIdx, StartIdx, EndIdx: Integer;
begin
  Result := '';
  Line := Trim(ALine);
  
  if AnsiStartsStr('//', Line) then
    Exit;

  // Remove common modifiers
  if AnsiStartsText('Private ', Line) then Line := Copy(Line, 9, Length(Line));
  if AnsiStartsText('Protected ', Line) then Line := Copy(Line, 11, Length(Line));
  if AnsiStartsText('Public ', Line) then Line := Copy(Line, 8, Length(Line));
  if AnsiStartsText('Static ', Line) then Line := Copy(Line, 8, Length(Line));
  if AnsiStartsText('Shared ', Line) then Line := Copy(Line, 8, Length(Line));
  if AnsiStartsText('Override ', Line) then Line := Copy(Line, 10, Length(Line));

  SubIdx := Pos('sub ', LowerCase(Line));
  FuncIdx := Pos('function ', LowerCase(Line));

  if SubIdx > 0 then
    StartIdx := SubIdx + 4
  else if FuncIdx > 0 then
    StartIdx := FuncIdx + 9
  else
    Exit;

  Line := Copy(Line, StartIdx, Length(Line));
  // Find first '(' or ' ' or tab
  EndIdx := 1;
  while (EndIdx <= Length(Line)) and (Line[EndIdx] <> '(') and (Line[EndIdx] <> ' ') and (Line[EndIdx] <> #9) do
    Inc(EndIdx);

  Result := Trim(Copy(Line, 1, EndIdx - 1));
end;

function ExtractPropertyName(const ALine: string): string;
var
  Words: TStringList;
begin
  Result := '';
  Words := TStringList.Create;
  try
    Words.Delimiter := ' ';
    Words.DelimitedText := ALine;
    if Words.Count > 0 then
      Result := Trim(Words[0]);
  finally
    Words.Free;
  end;
end;

function ExtractAttrValue(const ALine, AttrName: string): string;
var
  P, EqualsPos: Integer;
  Temp: string;
begin
  Result := '';
  P := Pos(LowerCase(AttrName), LowerCase(ALine));
  if P > 0 then
  begin
    Temp := Copy(ALine, P + Length(AttrName), Length(ALine));
    EqualsPos := Pos('=', Temp);
    if EqualsPos > 0 then
    begin
      Temp := Trim(Copy(Temp, EqualsPos + 1, Length(Temp)));
      P := 1;
      while (P <= Length(Temp)) and (Temp[P] <> ',') and (Temp[P] <> ' ') and (Temp[P] <> #9) do
        Inc(P);
      Result := Trim(Copy(Temp, 1, P - 1));
      
      // Strip outer quotes
      if (Length(Result) >= 2) and (Result[1] = '"') and (Result[Length(Result)] = '"') then
        Result := Copy(Result, 2, Length(Result) - 2);
        
      // Handle escaped quote prefix \"
      if (Length(Result) >= 2) and (Result[1] = '\') and (Result[2] = '"') then
        Result := Copy(Result, 3, Length(Result) - 3);
      if (Length(Result) >= 1) and (Result[Length(Result)] = '"') and (Result[Length(Result)-1] = '\') then
        Result := Copy(Result, 1, Length(Result) - 2);
    end;
  end;
end;

function ParseCodeFile(const FilePath: string): TCodeEntry;
var
  List: TStringList;
  LineNum: Integer;
  Line, Trimmed, Lowered: string;
  State: string;
  PendingName: Boolean;
  PendingLineNum: Integer;
  Entry: TCodeEntry;
  Name, Impl: string;
begin
  Result := nil;
  if not FileExists(FilePath) then
    Exit;

  List := TStringList.Create;
  Entry := TCodeEntry.Create;
  
  try
    List.LoadFromFile(FilePath);
    LineNum := 0;
    State := 'INIT';
    PendingName := False;
    PendingLineNum := 0;

    while LineNum < List.Count do
    begin
      Line := List[LineNum];
      Inc(LineNum);
      Trimmed := Trim(Line);
      Lowered := LowerCase(Trimmed);

      if State = 'INIT' then
      begin
        if AnsiStartsStr('#tag class', Lowered) then
        begin
          Entry.EntityType := 'Class';
          State := 'IN_ENTITY';
          PendingName := True;
          PendingLineNum := LineNum;
        end
        else if AnsiStartsStr('#tag module', Lowered) then
        begin
          Entry.EntityType := 'Module';
          State := 'IN_ENTITY';
          PendingName := True;
          PendingLineNum := LineNum;
        end
        else if AnsiStartsStr('#tag interface', Lowered) then
        begin
          Entry.EntityType := 'Interface';
          State := 'IN_ENTITY';
          PendingName := True;
          PendingLineNum := LineNum;
        end;
      end
      
      else if State = 'IN_ENTITY' then
      begin
        if PendingName and (Trimmed <> '') then
        begin
          Entry.Entity := ExtractEntityName(Trimmed);
          State := 'IN_CLASS';
          PendingName := False;
        end;
      end
      
      else if State = 'IN_CLASS' then
      begin
        if AnsiStartsStr('#tag endclass', Lowered) or 
           AnsiStartsStr('#tag endmodule', Lowered) or 
           AnsiStartsStr('#tag endinterface', Lowered) then
        begin
          State := 'DONE';
          Break;
        end;

        if AnsiStartsStr('#tag viewbehavior', Lowered) then
          State := 'SKIP_VIEW'
        else if AnsiStartsStr('#tag compatibilityflags', Lowered) then
          // Single line skip
        else if AnsiStartsStr('#tag instance', Lowered) and (Pos(' instance', Lowered) > 0) then
          // Single line skip
        else if AnsiStartsStr('#tag note', Lowered) then
          State := 'SKIP_NOTE'
        else if AnsiStartsStr('#tag method', Lowered) or AnsiStartsStr('#tag menuhandler', Lowered) then
        begin
          State := 'IN_METHOD';
          PendingName := True;
          PendingLineNum := LineNum;
        end
        else if AnsiStartsStr('#tag property', Lowered) or AnsiStartsStr('#tag computedproperty', Lowered) then
        begin
          State := 'IN_PROPERTY';
          PendingName := True;
          PendingLineNum := LineNum;
        end
        else if AnsiStartsStr('#tag event', Lowered) then
        begin
          State := 'IN_EVENT';
          PendingName := True;
          PendingLineNum := LineNum;
        end
        else if AnsiStartsStr('#tag constant', Lowered) then
        begin
          Name := ExtractAttrValue(Trimmed, 'Name');
          if Name <> '' then
            Entry.Constants.Add(Name, LineNum);
          State := 'IN_CONSTANT';
        end
        else if AnsiStartsStr('#tag enum', Lowered) then
        begin
          Name := ExtractAttrValue(Trimmed, 'Name');
          if Name <> '' then
            Entry.Enums.Add(Name, LineNum);
          State := 'IN_ENUM';
        end
        else if AnsiStartsStr('#tag hook', Lowered) then
        begin
          State := 'IN_HOOK';
          PendingName := True;
          PendingLineNum := LineNum;
        end
        else if AnsiStartsStr('inherits ', Lowered) then
        begin
          Entry.InheritsName := ExtractLastWord(Trimmed);
        end
        else if AnsiStartsStr('implements ', Lowered) then
        begin
          Impl := ExtractLastWord(Trimmed);
          if Impl <> '' then
            Entry.ImplementsList.Add(Impl);
        end;
      end
      
      else if State = 'IN_METHOD' then
      begin
        if PendingName and (Trimmed <> '') and (not AnsiStartsStr('#tag', Lowered)) then
        begin
          Name := ExtractSubFunctionName(Trimmed);
          if Name <> '' then
            Entry.Methods.Add(Name, PendingLineNum);
          PendingName := False;
        end;
        if AnsiStartsStr('#tag endmethod', Lowered) or AnsiStartsStr('#tag endmenuhandler', Lowered) then
          State := 'IN_CLASS';
      end
      
      else if State = 'IN_PROPERTY' then
      begin
        if PendingName and (Trimmed <> '') and (not AnsiStartsStr('#tag', Lowered)) then
        begin
          Name := ExtractPropertyName(Trimmed);
          if Name <> '' then
            Entry.Properties.Add(Name, PendingLineNum);
          PendingName := False;
        end;
        if AnsiStartsStr('#tag endproperty', Lowered) or AnsiStartsStr('#tag endcomputedproperty', Lowered) then
          State := 'IN_CLASS';
      end
      
      else if State = 'IN_EVENT' then
      begin
        if PendingName and (Trimmed <> '') and (not AnsiStartsStr('#tag', Lowered)) then
        begin
          Name := ExtractSubFunctionName(Trimmed);
          if Name <> '' then
            Entry.Events.Add(Name, PendingLineNum);
          PendingName := False;
        end;
        if AnsiStartsStr('#tag endevent', Lowered) then
          State := 'IN_CLASS';
      end
      
      else if State = 'IN_CONSTANT' then
      begin
        if AnsiStartsStr('#tag endconstant', Lowered) then
          State := 'IN_CLASS';
      end
      
      else if State = 'IN_ENUM' then
      begin
        if AnsiStartsStr('#tag endenum', Lowered) then
          State := 'IN_CLASS';
      end
      
      else if State = 'IN_HOOK' then
      begin
        if PendingName and (Trimmed <> '') and (not AnsiStartsStr('#tag', Lowered)) then
        begin
          Name := Trimmed;
          if AnsiStartsText('Event ', Name) then Name := Copy(Name, 7, Length(Name));
          Name := ExtractSubFunctionName(Name);
          if Name <> '' then
            Entry.Hooks.Add(Name, PendingLineNum);
          PendingName := False;
        end;
        if AnsiStartsStr('#tag endhook', Lowered) then
          State := 'IN_CLASS';
      end
      
      else if State = 'SKIP_VIEW' then
      begin
        if AnsiStartsStr('#tag endviewbehavior', Lowered) then
          State := 'IN_CLASS';
      end
      
      else if State = 'SKIP_NOTE' then
      begin
        if AnsiStartsStr('#tag endnote', Lowered) then
          State := 'IN_CLASS';
      end;
    end;

    Result := Entry;
  except
    Entry.Free;
    raise;
  end;
  
  List.Free;
end;

end.
