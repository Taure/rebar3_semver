-module(lib_a).
-export([
    keep/1,
    arity/2,
    narrow/1,
    widen_ret/1,
    widen_arg/1,
    deprec/0,
    undecided/1,
    same/1,
    bounded/1,
    new_fun/0
]).
-export_type([t/0, o/0, op/0, new_t/0]).
-deprecated([{deprec, 0, "use keep/1"}]).

-type t() :: atom() | binary().
-opaque o() :: {o, binary()}.
-opaque op() :: integer().
-type new_t() :: ok.

-spec keep(atom()) -> ok.
keep(_) -> ok.

arity(_, _) -> ok.

-spec narrow(atom()) -> ok.
narrow(_) -> ok.

-spec widen_ret(atom()) -> ok | error.
widen_ret(_) -> ok.

-spec widen_arg(atom() | binary()) -> ok.
widen_arg(_) -> ok.

deprec() -> ok.

-spec undecided(foo:baz()) -> ok.
undecided(_) -> ok.

-spec same(atom()) -> ok.
same(_) -> ok.

-spec bounded(atom()) -> ok.
bounded(_) -> ok.

new_fun() -> ok.
