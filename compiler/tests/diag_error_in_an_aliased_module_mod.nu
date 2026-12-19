// fixture: module
// A module with an unknown type in a struct field, imported under an
// alias by diag_error_in_an_aliased_module (AGORA-1372).
: Base { i v }
: Thing { Base b i n Zz q }
