-module(lib_a).
-export([
    keep/1,
    gone/0,
    arity/1,
    narrow/1,
    widen_ret/1,
    widen_arg/1,
    deprec/0,
    undecided/1,
    same/1,
    bounded/1,
    private/0,
    hidden/0
]).
-export_type([t/0, o/0, gone_t/0, op/0]).

-type t() :: atom().
-opaque o() :: {o, integer()}.
-type gone_t() :: integer().
-type op() :: integer().

-spec keep(atom()) -> ok.
keep(_) -> ok.

gone() -> ok.

arity(_) -> ok.

-spec narrow(atom() | integer()) -> ok.
narrow(_) -> ok.

-spec widen_ret(atom()) -> ok.
widen_ret(_) -> ok.

-spec widen_arg(atom()) -> ok.
widen_arg(_) -> ok.

deprec() -> ok.

-spec undecided(foo:bar()) -> ok.
undecided(_) -> ok.

-spec same(Name :: atom()) -> ok.
same(_) -> ok.

-spec bounded(T) -> ok when T :: atom().
bounded(_) -> ok.

%% @private
private() -> ok.

-doc false.
hidden() -> ok.
