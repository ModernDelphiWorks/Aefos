unit Aefos.Db.SqlGuard;

{
  Read-only SQL classifier for db_run_query (feat/ota-db-tools).

  THIS IS A SAFETY BOUNDARY, not a convenience. The MCP server talks to the
  CUSTOMER'S PRODUCTION DATABASE, and the caller is a language model. Default
  posture: a statement runs only if we can PROVE it is a read.

  Pure / RTL-only so it is exhaustively unit-testable with no driver present.

  Why the classifier is not "does it start with SELECT":
    - `SELECT 1; DROP TABLE customer` — a second statement smuggled in.
    - `WITH d AS (DELETE FROM orders RETURNING *) SELECT * FROM d` — legal
      PostgreSQL, starts with WITH, and DELETES. A prefix check waves it through.
    - `SELECT * FROM t -- ' \n ; DROP TABLE t` — comments/literals hide tokens.

  So: strip comments + string literals + quoted identifiers (they can contain
  anything), THEN require the first token to be SELECT/WITH, THEN reject any
  forbidden keyword appearing as a standalone token ANYWHERE. Defense in depth —
  the CTE case above is caught by the token scan even though its prefix is legal.

  A false NEGATIVE (refusing a legitimate read) is a nuisance. A false POSITIVE
  (running a write we thought was a read) can destroy a customer's data. The
  asymmetry is deliberate: when in doubt, refuse.

  TWO GUARD HOLES CLOSED (2026-07-21):
    1. TAUTOLOGICAL WHERE. `DELETE FROM t WHERE 1=1` has a WHERE, so the old mass
       guard treated it as scoped and let it wipe the whole table with only two
       keys. Now an UPDATE/DELETE whose top-level WHERE is a constant tautology
       (1=1, N=N, N<>M, N<M/N>M with constant operands, a bare TRUE/1, a string
       tautology such as 'a'='a', an OR-ed always-true disjunct, or any
       column-free predicate we cannot prove false) is treated as UNSCOPED —
       exactly like no WHERE — and needs the third key. See _PredicateIsTautology.
    2. MALFORMED SQL that crashes a native engine (the documented GDB-crash on a
       Firebird/InterBase embedded connection). We now reject, BEFORE connecting,
       any statement that is not well-formed at the lexer level — unterminated
       literal/quoted-identifier/block-comment, unbalanced parentheses, an
       embedded control character, or paren nesting past DB_MAX_PAREN_DEPTH. See
       _ValidateWellFormed. Fail-closed: a statement we cannot lex cleanly never
       reaches the driver.

  FOUR MORE HOLES CLOSED (2026-07-22):
    3. UNSCOPED CTE-WRITE. A read-shaped statement carrying a data-modifying CTE
       — `WITH d AS (DELETE FROM t RETURNING *) SELECT * FROM d` — was flagged a
       write by the forbidden-token scan but NEVER routed through the mass/
       tautology analysis, so an unscoped CTE-write slipped past the third key.
       The inner write is nested inside the read's parentheses, so the top-level
       (depth-0) WHERE extractor could not see it. Now the forbidden-token branch
       calls _AnyUnscopedWrite, which finds the inner DELETE/UPDATE/TRUNCATE/MERGE
       at ITS OWN paren depth and gates the third key on the inner clause's
       absence/tautology — exactly like a top-level unscoped write.
    4. MERGE. `MERGE INTO t ... WHEN MATCHED THEN DELETE` is a mass write that was
       not recognised as one, so it deleted/updated with only two keys. MERGE is
       now classified as a write whose scope is its ON join condition: a MERGE
       with no ON, or a tautological ON (ON 1=1), is UNSCOPED and needs the third
       key; a MERGE with a real column-referencing ON is scoped. See
       _WriteClauseUnscoped(..., 'ON', ...).

  A NOTE ON THE TWO HUMAN-KEY LIMITS (honesty, not a claim of safety):
    * A writing FUNCTION inside a SELECT (`select my_writing_func()`,
      `select nextval(...)`) cannot be statically proven side-effecting, so the
      read-only classifier CANNOT gate it. The defence is (a) a server-side READ
      ONLY transaction (best-effort; SQLite ignores it) and (b) FULL-STATEMENT
      AUDITING: when writes are enabled on the machine, EVERY executed statement
      — reads included — is recorded, so a side-effecting SELECT still leaves a
      trace. See Aefos.Db.Query / Aefos.Db.Audit.
    * KEY 1 (the human switch, [Permissions] AllowWrite=1 in aefos-db.ini) lives
      in a world-writable file. The SAME agent that calls db_run_query also drives
      the terminal (raw shell) and the chat (file Write), so a fully-capable,
      adversarial agent CAN rewrite that ini and self-grant. This write guard
      therefore prevents ACCIDENTAL writes; it is NOT a boundary against an
      adversary. The real boundary against a capable agent is the harness's
      filesystem-write policy (what the agent is allowed to write at all). An
      optional WriteToken (see Aefos.Db.Permissions) raises the bar — a write call
      must also echo a secret the human keeps out-of-band — but does not close the
      residual same-user gap. Do NOT claim the key is unreachable.
}

interface

uses
  System.SysUtils,
  System.Classes;

type
  TDbSqlKind = (skRead, skWrite, skEmpty, skMultiStatement, skMalformed);

  TDbSqlVerdict = record
    Kind: TDbSqlKind;
    Allowed: Boolean;   // True when the statement may run under the current mode
    Reason: string;     // English, agent-actionable; empty when Allowed
    Offender: string;   // the keyword that got it refused (empty if none)
    // A TABLE-WIDE write: UPDATE/DELETE with no top-level WHERE, or TRUNCATE.
    // These blow away or rewrite an entire table, so even with writes enabled
    // they need a THIRD deliberate key (allow_unscoped). Meaningful only when
    // Kind = skWrite.
    Unscoped: Boolean;
  end;

const
  // Kebab reason code the tool surfaces for a refused mass write. Kept here next
  // to the classifier that produces it.
  DB_REASON_UNSCOPED_WRITE = 'db-unscoped-write-refused';

  // Kebab reason for a statement the guard refuses as MALFORMED before it ever
  // reaches the engine (see the GDB-crash note in the header): an unterminated
  // string literal / quoted identifier / block comment, unbalanced parentheses,
  // an embedded control character, or pathologically deep paren nesting. A native
  // database parser (Firebird/InterBase embedded is the documented offender) can
  // AV or hang on such input; we fail CLOSED and never hand it over.
  DB_REASON_MALFORMED_SQL = 'db-malformed-sql';

  // Paren nesting past this is never a legitimate hand/agent-written query, but is
  // exactly the shape that overflows a recursive-descent SQL parser. Rejected.
  DB_MAX_PAREN_DEPTH = 64;

// Classifies AStatement. AAllowWrite mirrors the tool's `allow_write` argument
// (when False, anything not provably a read is refused). AAllowUnscoped mirrors
// `allow_unscoped`: even with writes allowed, a table-wide UPDATE/DELETE/TRUNCATE
// is refused unless this is also True.
function DbClassifySql(const AStatement: string;
  const AAllowWrite: Boolean;
  const AAllowUnscoped: Boolean = False): TDbSqlVerdict;

// Exposed for the test suite: the comment/literal-stripped, whitespace-collapsed
// form the classifier actually reasons about.
function DbStripSqlNoise(const AStatement: string): string;

implementation

const
  // Any of these appearing as a standalone token in a supposedly read-only
  // statement disqualifies it. INTO is here because `SELECT ... INTO newtable`
  // materialises a table in several dialects — it reads AND writes.
  CForbidden: array[0..24] of string = (
    'INSERT', 'UPDATE', 'DELETE', 'DROP', 'ALTER', 'TRUNCATE', 'MERGE',
    'CREATE', 'REPLACE', 'GRANT', 'REVOKE', 'EXEC', 'EXECUTE', 'CALL',
    'INTO', 'COMMIT', 'ROLLBACK', 'SAVEPOINT', 'VACUUM', 'ATTACH', 'DETACH',
    'PRAGMA', 'REINDEX', 'ANALYZE', 'COPY');

// Replaces comments, string literals and quoted identifiers with a single space.
// A space (not '') so that `a'x'b` cannot fuse into one token.
function DbStripSqlNoise(const AStatement: string): string;
var
  LBuilder: TStringBuilder;
  LIndex, LLen: Integer;
  LChar: Char;
begin
  LBuilder := TStringBuilder.Create;
  try
    LIndex := 1;
    LLen := Length(AStatement);
    while LIndex <= LLen do
    begin
      LChar := AStatement[LIndex];

      // -- line comment
      if (LChar = '-') and (LIndex < LLen) and (AStatement[LIndex + 1] = '-') then
      begin
        while (LIndex <= LLen) and not CharInSet(AStatement[LIndex], [#10, #13]) do
          Inc(LIndex);
        LBuilder.Append(' ');
      end
      // /* block comment */ (not nested — SQL standard)
      else if (LChar = '/') and (LIndex < LLen) and (AStatement[LIndex + 1] = '*') then
      begin
        Inc(LIndex, 2);
        while (LIndex < LLen) and
              not ((AStatement[LIndex] = '*') and (AStatement[LIndex + 1] = '/')) do
          Inc(LIndex);
        Inc(LIndex, 2);
        LBuilder.Append(' ');
      end
      // 'string literal' — '' is an escaped quote, so it does NOT end the literal
      else if LChar = '''' then
      begin
        Inc(LIndex);
        while LIndex <= LLen do
        begin
          if AStatement[LIndex] = '''' then
          begin
            if (LIndex < LLen) and (AStatement[LIndex + 1] = '''') then
              Inc(LIndex, 2)
            else
            begin
              Inc(LIndex);
              Break;
            end;
          end
          else
            Inc(LIndex);
        end;
        LBuilder.Append(' ');
      end
      // "quoted identifier" / `backtick` / [bracket] — can contain ANY keyword
      else if CharInSet(LChar, ['"', '`', '[']) then
      begin
        Inc(LIndex);
        while (LIndex <= LLen) and
              not (((LChar = '"') and (AStatement[LIndex] = '"')) or
                   ((LChar = '`') and (AStatement[LIndex] = '`')) or
                   ((LChar = '[') and (AStatement[LIndex] = ']'))) do
          Inc(LIndex);
        Inc(LIndex);
        LBuilder.Append(' ');
      end
      else
      begin
        LBuilder.Append(LChar);
        Inc(LIndex);
      end;
    end;
    Result := LBuilder.ToString;
  finally
    LBuilder.Free;
  end;
end;

// Lexes AStatement with the SAME state machine as DbStripSqlNoise, but instead
// of erasing noise it REJECTS anything that does not lex cleanly — the class of
// input a native engine parser can AV or hang on (the documented GDB-crash).
// Returns False and a reason when the statement is malformed. This is the
// fail-closed pre-flight: a statement we cannot lex is never handed to a driver.
function _ValidateWellFormed(const AStatement: string;
  out AReason: string): Boolean;
var
  LIndex, LLen, LDepth, LMaxDepth: Integer;
  LChar: Char;
begin
  AReason := '';
  LDepth := 0;
  LMaxDepth := 0;
  LIndex := 1;
  LLen := Length(AStatement);
  while LIndex <= LLen do
  begin
    LChar := AStatement[LIndex];

    // A NUL or other C0 control char (bar tab/newline/CR) has no place in SQL and
    // can confuse or crash a native prepare — reject outright.
    if (LChar < #32) and not CharInSet(LChar, [#9, #10, #13]) then
    begin
      AReason := DB_REASON_MALFORMED_SQL +
        ': the statement contains a control character and was refused.';
      Exit(False);
    end;

    // -- line comment: runs to end of line, always well-formed.
    if (LChar = '-') and (LIndex < LLen) and (AStatement[LIndex + 1] = '-') then
    begin
      while (LIndex <= LLen) and not CharInSet(AStatement[LIndex], [#10, #13]) do
        Inc(LIndex);
    end
    // /* block comment */ — MUST be closed.
    else if (LChar = '/') and (LIndex < LLen) and (AStatement[LIndex + 1] = '*') then
    begin
      Inc(LIndex, 2);
      while (LIndex < LLen) and
            not ((AStatement[LIndex] = '*') and (AStatement[LIndex + 1] = '/')) do
        Inc(LIndex);
      if (LIndex >= LLen) or (AStatement[LIndex] <> '*') then
      begin
        AReason := DB_REASON_MALFORMED_SQL +
          ': an unterminated /* block comment */ was refused.';
        Exit(False);
      end;
      Inc(LIndex, 2);
    end
    // 'string literal' — MUST be closed ('' is an escaped quote, not a terminator).
    else if LChar = '''' then
    begin
      Inc(LIndex);
      while LIndex <= LLen do
      begin
        if AStatement[LIndex] = '''' then
        begin
          if (LIndex < LLen) and (AStatement[LIndex + 1] = '''') then
            Inc(LIndex, 2)
          else
            Break;
        end
        else
          Inc(LIndex);
      end;
      if (LIndex > LLen) or (AStatement[LIndex] <> '''') then
      begin
        AReason := DB_REASON_MALFORMED_SQL +
          ': an unterminated string literal was refused.';
        Exit(False);
      end;
      Inc(LIndex);
    end
    // "quoted identifier" / `backtick` / [bracket] — MUST be closed.
    else if CharInSet(LChar, ['"', '`', '[']) then
    begin
      Inc(LIndex);
      while (LIndex <= LLen) and
            not (((LChar = '"') and (AStatement[LIndex] = '"')) or
                 ((LChar = '`') and (AStatement[LIndex] = '`')) or
                 ((LChar = '[') and (AStatement[LIndex] = ']'))) do
        Inc(LIndex);
      if LIndex > LLen then
      begin
        AReason := DB_REASON_MALFORMED_SQL +
          ': an unterminated quoted identifier was refused.';
        Exit(False);
      end;
      Inc(LIndex);
    end
    else
    begin
      if LChar = '(' then
      begin
        Inc(LDepth);
        if LDepth > LMaxDepth then
          LMaxDepth := LDepth;
        if LMaxDepth > DB_MAX_PAREN_DEPTH then
        begin
          AReason := DB_REASON_MALFORMED_SQL +
            ': parentheses are nested too deeply and the statement was refused.';
          Exit(False);
        end;
      end
      else if LChar = ')' then
      begin
        Dec(LDepth);
        if LDepth < 0 then
        begin
          AReason := DB_REASON_MALFORMED_SQL +
            ': unbalanced parentheses (a stray close paren) — refused.';
          Exit(False);
        end;
      end;
      Inc(LIndex);
    end;
  end;

  if LDepth <> 0 then
  begin
    AReason := DB_REASON_MALFORMED_SQL +
      ': unbalanced parentheses (a paren was never closed) — refused.';
    Exit(False);
  end;
  Result := True;
end;

// True when ADenoised holds a statement separator with real content after it.
// A trailing ';' (with only whitespace behind it) is normal and allowed.
function _HasTrailingStatement(const ADenoised: string): Boolean;
var
  LPos: Integer;
begin
  Result := False;
  LPos := Pos(';', ADenoised);
  if LPos = 0 then
    Exit;
  Result := Trim(Copy(ADenoised, LPos + 1, Length(ADenoised))) <> '';
end;

// Splits on anything that is not a word character. Underscores stay INSIDE the
// token, so a column named `update_date` never matches the UPDATE keyword.
procedure _Tokenize(const ADenoised: string; const AList: TStringList);
var
  LIndex, LLen: Integer;
  LCurrent: string;
  LChar: Char;
begin
  AList.Clear;
  LCurrent := '';
  LLen := Length(ADenoised);
  for LIndex := 1 to LLen do
  begin
    LChar := ADenoised[LIndex];
    if CharInSet(LChar, ['a'..'z', 'A'..'Z', '0'..'9', '_', '$', '#']) then
      LCurrent := LCurrent + LChar
    else
    begin
      if LCurrent <> '' then
      begin
        AList.Add(UpperCase(LCurrent));
        LCurrent := '';
      end;
    end;
  end;
  if LCurrent <> '' then
    AList.Add(UpperCase(LCurrent));
end;

function _IsForbidden(const AToken: string): Boolean;
var
  LIndex: Integer;
begin
  Result := False;
  for LIndex := Low(CForbidden) to High(CForbidden) do
    if AToken = CForbidden[LIndex] then
      Exit(True);
end;

// Finds the statement's OWN WHERE (paren depth 0, not one buried in a subquery)
// and returns the predicate text after it — up to the next top-level clause
// keyword (RETURNING/ORDER/LIMIT/OFFSET/GROUP/HAVING/WINDOW) or end of statement.
// Returns False when there is no top-level WHERE at all. `UPDATE t SET
// x=(SELECT.. WHERE..)` has its only WHERE at depth 1, so this returns False and
// the statement is correctly treated as unscoped. Operates on the already
// comment/literal-stripped text, so a `where` inside a string cannot fool it.
function _ExtractTopLevelWherePredicate(const ADenoised: string;
  out APredicate: string): Boolean;
var
  LIndex, LLen, LDepth: Integer;
  LWord, LUpper: string;
  LChar: Char;
  LCapturing: Boolean;
  LStart: Integer;
begin
  Result := False;
  APredicate := '';
  LDepth := 0;
  LWord := '';
  LCapturing := False;
  LStart := 0;
  LLen := Length(ADenoised);
  for LIndex := 1 to LLen do
  begin
    LChar := ADenoised[LIndex];
    if CharInSet(LChar, ['a'..'z', 'A'..'Z', '0'..'9', '_', '$', '#']) then
      LWord := LWord + LChar
    else
    begin
      if LWord <> '' then
      begin
        LUpper := UpperCase(LWord);
        if not LCapturing then
        begin
          if (LDepth = 0) and (LUpper = 'WHERE') then
          begin
            LCapturing := True;
            LStart := LIndex;   // predicate begins at the delimiter after WHERE
            Result := True;
          end;
        end
        else if (LDepth = 0) and
                ((LUpper = 'RETURNING') or (LUpper = 'ORDER') or
                 (LUpper = 'LIMIT') or (LUpper = 'OFFSET') or
                 (LUpper = 'GROUP') or (LUpper = 'HAVING') or
                 (LUpper = 'WINDOW')) then
        begin
          // Predicate ends just before this trailing clause word.
          APredicate := Copy(ADenoised, LStart, (LIndex - Length(LWord)) - LStart);
          Exit;
        end;
        LWord := '';
      end;
      if LChar = '(' then
        Inc(LDepth)
      else if LChar = ')' then
      begin
        Dec(LDepth);
        if LDepth < 0 then
          LDepth := 0;
      end;
    end;
  end;
  // Tail: a trailing WHERE keyword with nothing after it, or a predicate that
  // runs to the end of the statement.
  if (LWord <> '') and not LCapturing and (LDepth = 0) and
     (UpperCase(LWord) = 'WHERE') then
  begin
    Result := True;
    APredicate := '';   // `... WHERE` with no predicate = empty = tautology below
    Exit;
  end;
  if LCapturing then
    APredicate := Copy(ADenoised, LStart, Length(ADenoised) - LStart + 1);
end;

// Splits APredicate on the word OR at paren depth 0 into its disjuncts. `a=1 OR
// b=2` -> ['a=1', 'b=2']; an OR inside a subquery stays inside one disjunct.
procedure _SplitTopLevelOr(const APredicate: string; const AList: TStringList);
var
  LIndex, LLen, LDepth, LSegStart: Integer;
  LWord: string;
  LChar: Char;
begin
  AList.Clear;
  LDepth := 0;
  LWord := '';
  LSegStart := 1;
  LLen := Length(APredicate);
  for LIndex := 1 to LLen do
  begin
    LChar := APredicate[LIndex];
    if CharInSet(LChar, ['a'..'z', 'A'..'Z', '0'..'9', '_', '$', '#']) then
      LWord := LWord + LChar
    else
    begin
      if (LWord <> '') and (LDepth = 0) and (UpperCase(LWord) = 'OR') then
      begin
        AList.Add(Copy(APredicate, LSegStart,
          (LIndex - Length(LWord)) - LSegStart));
        LSegStart := LIndex;
      end;
      LWord := '';
      if LChar = '(' then
        Inc(LDepth)
      else if LChar = ')' then
      begin
        Dec(LDepth);
        if LDepth < 0 then
          LDepth := 0;
      end;
    end;
  end;
  if (LWord <> '') and (LDepth = 0) and (UpperCase(LWord) = 'OR') then
    AList.Add(Copy(APredicate, LSegStart, (LLen - Length(LWord) + 1) - LSegStart))
  else
    AList.Add(Copy(APredicate, LSegStart, LLen - LSegStart + 1));
end;

// Strips one or more layers of a fully-balanced outer parenthesis: `((1=1))` ->
// `1=1`. Leaves `(a) or (b)` untouched (the outer '(' does not match the last ')').
function _StripOuterParens(const AText: string): string;
var
  LTrim: string;
  LDepth, LIndex: Integer;
  LWraps: Boolean;
begin
  Result := Trim(AText);
  while (Length(Result) >= 2) and (Result[1] = '(') and
        (Result[Length(Result)] = ')') do
  begin
    LDepth := 0;
    LWraps := True;
    for LIndex := 1 to Length(Result) do
    begin
      if Result[LIndex] = '(' then
        Inc(LDepth)
      else if Result[LIndex] = ')' then
      begin
        Dec(LDepth);
        // If depth hits 0 before the very last char, the leading '(' does not
        // pair with the trailing ')', so it is not a wrapping paren.
        if (LDepth = 0) and (LIndex < Length(Result)) then
        begin
          LWraps := False;
          Break;
        end;
      end;
    end;
    if not LWraps then
      Break;
    LTrim := Trim(Copy(Result, 2, Length(Result) - 2));
    if LTrim = Result then
      Break;
    Result := LTrim;
  end;
end;

function _IsNumericLiteral(const AText: string): Boolean;
var
  LValue: Double;
  LText: string;
begin
  LText := Trim(AText);
  Result := (LText <> '') and
    TryStrToFloat(LText, LValue, TFormatSettings.Invariant);
end;

// A constant comparison of two numeric literals — evaluate it. Returns True when
// it is a recognised numeric comparison AND it is always true; AHandled tells the
// caller whether the pattern matched at all.
function _NumericComparisonAlwaysTrue(const AExpr: string;
  out AHandled: Boolean): Boolean;
const
  COps: array[0..7] of string = ('<=', '>=', '<>', '!=', '==', '=', '<', '>');
var
  LOpIndex, LPos, LBest, LBestOp: Integer;
  LLeft, LRight, LOp: string;
  LL, LR: Double;
begin
  AHandled := False;
  Result := False;
  LBest := MaxInt;
  LBestOp := -1;
  // Find the FIRST operator occurrence (multi-char before single-char handled by
  // checking longest at each position is unnecessary here: we scan all and keep
  // the earliest, preferring a 2-char op that starts at the same position).
  for LOpIndex := Low(COps) to High(COps) do
  begin
    LPos := Pos(COps[LOpIndex], AExpr);
    if (LPos > 0) and ((LPos < LBest) or
       ((LPos = LBest) and (Length(COps[LOpIndex]) > Length(COps[LBestOp])))) then
    begin
      LBest := LPos;
      LBestOp := LOpIndex;
    end;
  end;
  if LBestOp < 0 then
    Exit;
  LOp := COps[LBestOp];
  LLeft := Trim(Copy(AExpr, 1, LBest - 1));
  LRight := Trim(Copy(AExpr, LBest + Length(LOp), Length(AExpr)));
  if not (_IsNumericLiteral(LLeft) and _IsNumericLiteral(LRight)) then
    Exit;   // not a pure constant comparison — leave to the constant-only test
  LL := StrToFloat(LLeft, TFormatSettings.Invariant);
  LR := StrToFloat(LRight, TFormatSettings.Invariant);
  AHandled := True;
  if (LOp = '=') or (LOp = '==') then
    Result := LL = LR
  else if (LOp = '<>') or (LOp = '!=') then
    Result := LL <> LR
  else if LOp = '<=' then
    Result := LL <= LR
  else if LOp = '>=' then
    Result := LL >= LR
  else if LOp = '<' then
    Result := LL < LR
  else if LOp = '>' then
    Result := LL > LR;
end;

// True when AExpr references NO column/function — only numeric literals and the
// operator words we recognise. A column-free predicate is a constant expression:
// it matches either every row or no row, and we cannot always prove which (a
// string tautology like 'a'='a' is erased to spaces by the denoiser), so we treat
// it as always-true = mass. Fail-closed by design.
function _IsConstantOnly(const AExpr: string): Boolean;
const
  CKeywords: array[0..14] of string = (
    'TRUE', 'FALSE', 'NULL', 'AND', 'OR', 'NOT', 'IS', 'IN', 'BETWEEN', 'LIKE',
    'ESCAPE', 'MOD', 'DIV', 'UNKNOWN', 'DISTINCT');
var
  LTokens: TStringList;
  LIndex, LKw: Integer;
  LToken: string;
  LKnown: Boolean;
begin
  Result := True;
  LTokens := TStringList.Create;
  try
    _Tokenize(AExpr, LTokens);
    for LIndex := 0 to LTokens.Count - 1 do
    begin
      LToken := LTokens[LIndex];
      if _IsNumericLiteral(LToken) then
        Continue;
      LKnown := False;
      for LKw := Low(CKeywords) to High(CKeywords) do
        if LToken = CKeywords[LKw] then
        begin
          LKnown := True;
          Break;
        end;
      if not LKnown then
        Exit(False);   // a real identifier (column/function) — not constant-only
    end;
  finally
    LTokens.Free;
  end;
end;

// True when a single OR-disjunct is ALWAYS true (a tautology contribution).
function _DisjunctAlwaysTrue(const ADisjunct: string): Boolean;
var
  LExpr: string;
  LHandled: Boolean;
  LResult: Boolean;
begin
  LExpr := _StripOuterParens(ADisjunct);
  if LExpr = '' then
    Exit(True);   // empty disjunct (e.g. bare `WHERE`) — fail-closed
  if SameText(LExpr, 'TRUE') or (LExpr = '1') then
    Exit(True);
  if SameText(LExpr, 'FALSE') or (LExpr = '0') then
    Exit(False);
  LResult := _NumericComparisonAlwaysTrue(LExpr, LHandled);
  if LHandled then
    Exit(LResult);
  // Not a numeric comparison we could evaluate: if it references no column at
  // all it is a constant expression we cannot disprove -> treat as always-true.
  Result := _IsConstantOnly(LExpr);
end;

// True when a top-level WHERE predicate is a constant tautology — always matches
// every row, so an UPDATE/DELETE carrying it is effectively table-wide. Pragmatic
// (see header): catches 1=1 / N=N / N<>M / N<M / bare TRUE|1 / 'a'='a' (erased) /
// any column-free predicate / an OR-ed always-true disjunct. `a=1 AND 1=1` is NOT
// a tautology (the AND narrows it) and correctly stays scoped.
function _PredicateIsTautology(const APredicate: string): Boolean;
var
  LDisjuncts: TStringList;
  LIndex: Integer;
begin
  if Trim(_StripOuterParens(APredicate)) = '' then
    Exit(True);   // `... WHERE` with an empty predicate — fail-closed
  LDisjuncts := TStringList.Create;
  try
    _SplitTopLevelOr(_StripOuterParens(APredicate), LDisjuncts);
    for LIndex := 0 to LDisjuncts.Count - 1 do
      if _DisjunctAlwaysTrue(LDisjuncts[LIndex]) then
        Exit(True);
    Result := False;
  finally
    LDisjuncts.Free;
  end;
end;

// Depth-aware clause analysis for a write that may be NESTED (a data-modifying
// CTE) rather than top-level. Scans ADenoised from AFromIndex, treating ABaseDepth
// (the paren depth of the write keyword itself) as the write's own clause level,
// and asks whether the write is UNSCOPED:
//   * AClause = 'WHERE' (UPDATE/DELETE): unscoped when there is no WHERE at the
//     write's own depth before its scope closes, or that WHERE is a tautology.
//   * AClause = 'ON'    (MERGE): unscoped when there is no ON join condition, or
//     that ON condition is a tautology (ON 1=1) — a MERGE whose match scope is
//     effectively table-wide.
// The predicate ends at the next trailing clause keyword AT the write's depth, or
// when the paren depth drops BELOW it (the enclosing CTE paren closes), or at end
// of statement. A subquery inside the predicate stays at a deeper depth and does
// not terminate it. Fail-closed: a clause we cannot see is treated as absent.
function _WriteClauseUnscoped(const ADenoised, AClause: string;
  const ABaseDepth, AFromIndex: Integer): Boolean;

  function _IsTerminator(const AUpper: string): Boolean;
  begin
    if AClause = 'WHERE' then
      Result := (AUpper = 'RETURNING') or (AUpper = 'ORDER') or
                (AUpper = 'LIMIT') or (AUpper = 'OFFSET') or
                (AUpper = 'GROUP') or (AUpper = 'HAVING') or (AUpper = 'WINDOW')
    else   // 'ON' — the MERGE join condition ends at the first WHEN branch
      Result := AUpper = 'WHEN';
  end;

var
  LIndex, LLen, LDepth, LStart: Integer;
  LWord, LUpper: string;
  LChar: Char;
  LCapturing, LFound: Boolean;
begin
  LDepth := ABaseDepth;
  LWord := '';
  LStart := 0;
  LCapturing := False;
  LFound := False;
  LLen := Length(ADenoised);
  LIndex := AFromIndex;
  while LIndex <= LLen do
  begin
    LChar := ADenoised[LIndex];
    if CharInSet(LChar, ['a'..'z', 'A'..'Z', '0'..'9', '_', '$', '#']) then
      LWord := LWord + LChar
    else
    begin
      if LWord <> '' then
      begin
        LUpper := UpperCase(LWord);
        if not LCapturing then
        begin
          if (LDepth = ABaseDepth) and (LUpper = AClause) then
          begin
            LCapturing := True;
            LFound := True;
            LStart := LIndex;   // predicate begins at the delimiter after the clause
          end;
        end
        else if (LDepth = ABaseDepth) and _IsTerminator(LUpper) then
          Exit(_PredicateIsTautology(
            Copy(ADenoised, LStart, (LIndex - Length(LWord)) - LStart)));
        LWord := '';
      end;
      if LChar = '(' then
        Inc(LDepth)
      else if LChar = ')' then
      begin
        Dec(LDepth);
        // The write's own scope just closed (the enclosing CTE paren): whatever
        // clause we did or did not gather is final here.
        if LDepth < ABaseDepth then
        begin
          if LCapturing then
            Exit(_PredicateIsTautology(Copy(ADenoised, LStart, LIndex - LStart)));
          Exit(not LFound);   // clause never appeared in scope -> unscoped
        end;
      end;
    end;
    Inc(LIndex);
  end;
  // Ran to the end of the statement (a top-level write with no closing paren).
  if LCapturing then
    Exit(_PredicateIsTautology(Copy(ADenoised, LStart, LLen - LStart + 1)));
  Result := not LFound;   // no clause at all -> unscoped
end;

// Scans a read-shaped statement (one that begins SELECT/WITH but carries a
// forbidden write token) for a NESTED unscoped mass write — a data-modifying CTE
// whose inner UPDATE/DELETE has no WHERE (or a tautological one), a nested
// TRUNCATE, or a nested MERGE with no restricting ON. Returns True if ANY such
// write is table-wide, so the third key is required exactly as for a top-level
// unscoped write. INSERT (a forbidden token but not a mass overwrite) is ignored.
function _AnyUnscopedWrite(const ADenoised: string): Boolean;
var
  LIndex, LLen, LDepth: Integer;
  LWord, LUpper: string;
  LChar: Char;
begin
  Result := False;
  LDepth := 0;
  LWord := '';
  LLen := Length(ADenoised);
  LIndex := 1;
  while LIndex <= LLen do
  begin
    LChar := ADenoised[LIndex];
    if CharInSet(LChar, ['a'..'z', 'A'..'Z', '0'..'9', '_', '$', '#']) then
      LWord := LWord + LChar
    else
    begin
      if LWord <> '' then
      begin
        LUpper := UpperCase(LWord);
        // LDepth here is the paren depth AT the keyword (this delimiter's own
        // paren change is applied below), i.e. the write's own clause level.
        if LUpper = 'TRUNCATE' then
          Exit(True)
        else if (LUpper = 'DELETE') or (LUpper = 'UPDATE') then
        begin
          if _WriteClauseUnscoped(ADenoised, 'WHERE', LDepth, LIndex) then
            Exit(True);
        end
        else if LUpper = 'MERGE' then
        begin
          if _WriteClauseUnscoped(ADenoised, 'ON', LDepth, LIndex) then
            Exit(True);
        end;
        LWord := '';
      end;
      if LChar = '(' then
        Inc(LDepth)
      else if LChar = ')' then
      begin
        Dec(LDepth);
        if LDepth < 0 then
          LDepth := 0;
      end;
    end;
    Inc(LIndex);
  end;
  // A mass-write keyword as the very last token has no clause after it -> unscoped.
  if LWord <> '' then
  begin
    LUpper := UpperCase(LWord);
    if (LUpper = 'TRUNCATE') or (LUpper = 'DELETE') or (LUpper = 'UPDATE') or
       (LUpper = 'MERGE') then
      Result := True;
  end;
end;

// A table-wide write: TRUNCATE (always), an UPDATE/DELETE with no top-level WHERE
// — OR a top-level WHERE that is a constant tautology (WHERE 1=1), which is
// table-wide in effect — OR a MERGE with no ON join condition (or a tautological
// one), whose match scope is effectively the whole table. INSERT/DROP/ALTER/CREATE
// are NOT in scope here — INSERT adds rows (not a mass overwrite) and DDL is a
// separate concern owned elsewhere.
function _IsUnscopedWrite(const AFirstToken, ADenoised: string): Boolean;
var
  LPredicate: string;
begin
  if AFirstToken = 'TRUNCATE' then
    Result := True
  else if (AFirstToken = 'UPDATE') or (AFirstToken = 'DELETE') then
  begin
    if not _ExtractTopLevelWherePredicate(ADenoised, LPredicate) then
      Result := True   // no WHERE at all — table-wide
    else
      Result := _PredicateIsTautology(LPredicate);   // WHERE 1=1 etc. — table-wide
  end
  else if AFirstToken = 'MERGE' then
    // Scope of a MERGE is its ON join condition: no ON, or a tautological ON,
    // means the match is table-wide.
    Result := _WriteClauseUnscoped(ADenoised, 'ON', 0, 1)
  else
    Result := False;
end;

function DbClassifySql(const AStatement: string;
  const AAllowWrite: Boolean;
  const AAllowUnscoped: Boolean): TDbSqlVerdict;
var
  LDenoised: string;
  LTokens: TStringList;
  LIndex: Integer;
  LFirst: string;
  LMalformedReason: string;
begin
  Result.Kind := skEmpty;
  Result.Allowed := False;
  Result.Reason := '';
  Result.Offender := '';
  Result.Unscoped := False;

  LDenoised := DbStripSqlNoise(AStatement);
  if Trim(LDenoised) = '' then
  begin
    Result.Reason := 'the sql argument is empty.';
    Exit;
  end;

  // FAIL-CLOSED PRE-FLIGHT (the GDB-crash defense): reject anything that does not
  // lex cleanly — unterminated literal/quoted-id/block-comment, unbalanced or
  // pathologically deep parentheses, an embedded control character. Such input
  // can AV or hang a native engine parser, so it never reaches a driver.
  if not _ValidateWellFormed(AStatement, LMalformedReason) then
  begin
    Result.Kind := skMalformed;
    Result.Reason := LMalformedReason;
    Exit;
  end;

  // A batch is refused even under allow_write: we execute exactly one statement,
  // so silently running only the first (or all) would misrepresent what happened.
  if _HasTrailingStatement(LDenoised) then
  begin
    Result.Kind := skMultiStatement;
    Result.Reason := 'multiple statements in one call are refused; ' +
      'send exactly one statement (a trailing semicolon is fine).';
    Exit;
  end;

  LTokens := TStringList.Create;
  try
    _Tokenize(LDenoised, LTokens);
    if LTokens.Count = 0 then
    begin
      Result.Reason := 'the sql argument has no statement in it.';
      Exit;
    end;

    LFirst := LTokens[0];

    // Anything not starting SELECT/WITH is a write by definition here.
    if (LFirst <> 'SELECT') and (LFirst <> 'WITH') then
    begin
      Result.Kind := skWrite;
      Result.Offender := LFirst;
      Result.Unscoped := _IsUnscopedWrite(LFirst, LDenoised);
      if not AAllowWrite then
      begin
        Result.Reason := Format(
          'db_run_query is read-only by default and refused a %s statement. ' +
          'Only SELECT (and WITH ... SELECT) run without opt-in. ' +
          'If you really intend to modify this database, resend with ' +
          'allow_write: true.', [LFirst]);
        Exit;
      end;
      // Writes are enabled — but a table-wide UPDATE/DELETE/TRUNCATE needs the
      // separate allow_unscoped key so wiping a whole table is a deliberate act.
      if Result.Unscoped and not AAllowUnscoped then
      begin
        Result.Reason := Format(
          '%s: refused a %s with no WHERE clause (or a WHERE that is always true, ' +
          'e.g. 1=1) — it would affect EVERY row of the table. If that is truly ' +
          'intended, resend with allow_unscoped: true (in addition to ' +
          'allow_write). Otherwise add a real WHERE clause that selects rows.',
          [DB_REASON_UNSCOPED_WRITE, LFirst]);
        Exit;
      end;
      Result.Allowed := True;
      Exit;
    end;

    // Starts like a read — now prove no write hides inside it (data-modifying
    // CTE, SELECT ... INTO, a smuggled EXEC).
    for LIndex := 0 to LTokens.Count - 1 do
      if _IsForbidden(LTokens[LIndex]) then
      begin
        Result.Kind := skWrite;
        Result.Offender := LTokens[LIndex];
        // A read-shaped write is subject to the SAME mass guard as a top-level
        // write: a data-modifying CTE whose inner UPDATE/DELETE has no WHERE (or
        // a tautological one), a nested TRUNCATE, or a MERGE with no restricting
        // ON is table-wide and needs the third key. The inner write is nested in
        // the read's parentheses, so this depth-aware scan — not the depth-0
        // top-level extractor — is what sees it.
        Result.Unscoped := _AnyUnscopedWrite(LDenoised);
        if not AAllowWrite then
        begin
          Result.Reason := Format(
            'the statement begins as a read but contains the write keyword %s ' +
            '(a data-modifying CTE or SELECT ... INTO does write). Refused. ' +
            'Resend with allow_write: true if that is truly intended.',
            [LTokens[LIndex]]);
          Exit;
        end;
        // Writes are enabled — but a table-wide write hidden inside the read still
        // needs the separate allow_unscoped key, exactly like a top-level one.
        if Result.Unscoped and not AAllowUnscoped then
        begin
          Result.Reason := Format(
            '%s: refused a read-shaped statement whose inner write (%s) is ' +
            'table-wide — a data-modifying CTE with no WHERE (or a WHERE/ON that ' +
            'is always true, e.g. 1=1) affects EVERY row. If that is truly ' +
            'intended, resend with allow_unscoped: true (in addition to ' +
            'allow_write). Otherwise add a real WHERE/ON that selects rows.',
            [DB_REASON_UNSCOPED_WRITE, LTokens[LIndex]]);
          Exit;
        end;
        Result.Allowed := True;
        Exit;
      end;

    Result.Kind := skRead;
    Result.Allowed := True;
  finally
    LTokens.Free;
  end;
end;

end.
