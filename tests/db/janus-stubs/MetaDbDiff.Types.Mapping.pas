unit MetaDbDiff.Types.Mapping;

{
  COMPILE-ONLY STUB for the DB-tools test suite (feat/ota-db-tools).

  NOT the real MetaDbDiff. It exists solely so dcc32 can compile the entity that
  db_table_to_entity generates and PROVE the generated identifiers are valid
  Delphi — the actual ORM is not vendored into this repo. The enum names and
  values mirror the real MetaDbDiff.Types.Mapping so the generated attribute
  arguments resolve exactly as they would against the real unit.
}

interface

type
  TAutoIncType = (NotInc, AutoInc);
  TGeneratorType = (NoneInc, SequenceInc, TableInc, GuidInc);
  TSortingOrder = (NoSort, Ascending, Descending);
  TMultiplicity = (OneToOne, OneToMany, ManyToOne, ManyToMany);
  TRuleAction = (None, Cascade, SetNull, SetDefault);
  TRestriction = (NotNull, NoInsert, NoUpdate, NoValidate, Unique, Hidden,
    VirtualData);
  TRestrictions = set of TRestriction;

implementation

end.
