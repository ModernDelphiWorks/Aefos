program dbgtarget;

{$mode objfpc}{$H+}

type
  TPoint = record
    X: Integer;
    Y: Integer;
    Name: string;
  end;

  TCounter = class
  public
    Value: Integer;
    Tag: string;
  end;

function Inner(AParam: Integer): Integer;
var
  LLocalInt: Integer;
  LFlag: Boolean;
  LStr: string;
  LRec: TPoint;
  LArr: array of Integer;
  LObj: TCounter;
begin
  LLocalInt := 42;
  LFlag := True;
  LStr := 'hello pascal';
  LRec.X := 10;
  LRec.Y := 20;
  LRec.Name := 'origin';
  SetLength(LArr, 3);
  LArr[0] := 100;
  LArr[1] := 200;
  LArr[2] := 300;
  LObj := TCounter.Create;
  LObj.Value := 999;
  LObj.Tag := 'ctr';
  Result := AParam + LLocalInt;   // <-- BREAKPOINT LINE (all vars populated)
  WriteLn(LStr, LFlag, LRec.Name, LArr[0], LObj.Value); // keep vars live
  LObj.Free;
end;

function Outer(AValue: Integer): Integer;
var
  LTmp: Integer;
begin
  LTmp := Inner(AValue);
  Result := LTmp * 2;
end;

begin
  WriteLn(Outer(7));
end.
