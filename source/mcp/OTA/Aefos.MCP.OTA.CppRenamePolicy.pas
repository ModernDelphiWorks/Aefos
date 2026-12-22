unit Aefos.MCP.OTA.CppRenamePolicy;

{
  Pure text rules for renaming a C++Builder unit (no ToolsAPI, no disk). The
  same rules apply to the .cpp and to the .h of the unit.
}

interface

// Renames what names the unit itself: its include guard, the #include of its
// own header and a #pragma resource that names the design file.
function RenameCppUnitText(const ASource, AOldBase, ANewName: string): string;

// True when ASource includes the header of unit ABase.
function IncludesCppUnit(const ASource, ABase: string): Boolean;

implementation

uses
  System.RegularExpressions,
  Aefos.MCP.UnitGenerators;

function RenameCppUnitText(const ASource, AOldBase, ANewName: string): string;
begin
  Result := TRegEx.Replace(ASource,
    '(?m)^([ \t]*#[ \t]*(?:ifndef|define)[ \t]+)' +
    TRegEx.Escape(CppIncludeGuardName(AOldBase)) + '\b',
    '${1}' + CppIncludeGuardName(ANewName));
  Result := TRegEx.Replace(Result,
    '(?im)^([ \t]*#[ \t]*include[ \t]+")' + TRegEx.Escape(AOldBase) +
    '(\.(?:h|hpp)")', '${1}' + ANewName + '${2}');
  Result := TRegEx.Replace(Result,
    '(?im)^([ \t]*#[ \t]*pragma[ \t]+resource[ \t]+")' + TRegEx.Escape(AOldBase) +
    '(\.(?:dfm|fmx)")', '${1}' + ANewName + '${2}');
end;

function IncludesCppUnit(const ASource, ABase: string): Boolean;
begin
  Result := TRegEx.IsMatch(ASource,
    '(?im)^[ \t]*#[ \t]*include[ \t]+["<](?:[^">\r\n]*[/\\])?' +
    TRegEx.Escape(ABase) + '\.(?:h|hpp)[">]');
end;

end.
