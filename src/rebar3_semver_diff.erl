-module(rebar3_semver_diff).
-moduledoc """
Compares two APIs and classifies every difference as `major`, `minor`,
`patch` or `review`. The rules are in the Rules guide.
""".

-export([diff/2, required/1]).

-export_type([level/0, change/0]).

-doc "How much a change needs bumped. `review` means syntax cannot decide.".
-type level() :: major | minor | patch | review.
-doc """
One difference: its level, what kind it is, what it applies to and a
short description. `old` and `new` carry the spec or type text where
there is one.
""".
-type change() :: #{
    level := level(),
    kind := atom(),
    subject := binary(),
    detail := binary(),
    old => binary(),
    new => binary()
}.
-type polarity() :: function | callback.
-type verdict() :: same | widened | narrowed | unknown.

-doc "Lists the differences between two APIs, most severe first.".
-spec diff(rebar3_semver_api:api(), rebar3_semver_api:api()) -> [change()].
diff(#{modules := OldM, headers := OldH}, #{modules := NewM, headers := NewH}) ->
    Changes =
        keyed(OldM, NewM, fun module/3) ++ keyed(OldH, NewH, fun header/3),
    lists:sort(fun order/2, Changes).

-doc """
The bump a list of changes requires. `review` changes do not count, and a
release with no API change is still a patch.

```erlang
1> rebar3_semver_diff:required([]).
patch
```
""".
-spec required([change()]) -> major | minor | patch.
required(Changes) ->
    Levels = [L || #{level := L} <- Changes],
    case {lists:member(major, Levels), lists:member(minor, Levels)} of
        {true, _} -> major;
        {_, true} -> minor;
        _ -> patch
    end.

order(#{level := A, subject := S1}, #{level := B, subject := S2}) ->
    {rank(B), S1} =< {rank(A), S2}.

rank(major) -> 4;
rank(review) -> 3;
rank(minor) -> 2;
rank(patch) -> 1.

-spec keyed(#{K => V}, #{K => V}, fun((K, V | none, V | none) -> [change()])) ->
    [change()].
keyed(Old, New, Compare) ->
    Keys = lists:usort(maps:keys(Old) ++ maps:keys(New)),
    lists:append([
        Compare(K, maps:get(K, Old, none), maps:get(K, New, none))
     || K <- Keys
    ]).

module(M, _, none) ->
    [change(major, module_removed, name(M), ~"module removed")];
module(M, none, _) ->
    [change(minor, module_added, name(M), ~"module added")];
module(M, #{functions := F1, types := T1, callbacks := C1}, New) ->
    #{functions := F2, types := T2, callbacks := C2} = New,
    lists:append([
        keyed(F1, F2, fun(K, O, N) -> function(M, K, O, N) end),
        keyed(T1, T2, fun(K, O, N) -> type(M, K, O, N) end),
        keyed(C1, C2, fun(K, O, N) -> callback(M, K, O, N) end)
    ]).

function(M, FA, _, none) ->
    [change(major, function_removed, mfa(M, FA), ~"function removed")];
function(M, FA, none, _) ->
    [change(minor, function_added, mfa(M, FA), ~"function added")];
function(M, FA, #{spec := S1, deprecated := D1}, #{spec := S2, deprecated := D2}) ->
    Deprecated =
        [
            change(minor, function_deprecated, mfa(M, FA), ~"newly deprecated")
         || D2, not D1
        ],
    Deprecated ++ spec(function, spec_changed, mfa(M, FA), S1, S2).

type(M, FA, _, none) ->
    [change(major, type_removed, mfa(M, FA), ~"exported type removed")];
type(M, FA, none, _) ->
    [change(minor, type_added, mfa(M, FA), ~"exported type added")];
type(M, FA, #{opaque := false}, #{opaque := true}) ->
    [change(major, type_made_opaque, mfa(M, FA), ~"type made opaque")];
type(M, FA, #{opaque := true}, #{opaque := false} = New) ->
    [
        change(
            minor,
            type_made_transparent,
            mfa(M, FA),
            ~"opaque type made transparent",
            New
        )
    ];
type(_, _, #{def := D}, #{def := D}) ->
    [];
type(M, FA, #{opaque := true, text := Old}, #{text := New}) ->
    [
        (change(
            patch, opaque_changed, mfa(M, FA), ~"opaque definition changed"
        ))#{
            old => Old, new => New
        }
    ];
type(M, FA, #{def := D1, text := Old}, #{def := D2, text := New}) ->
    {Level, Detail} =
        case {rebar3_semver_type:sub(D1, D2), rebar3_semver_type:sub(D2, D1)} of
            {true, true} -> {patch, ~"definition rewritten, same values"};
            {true, _} -> {review, ~"type widened"};
            {false, true} -> {review, ~"type narrowed"};
            _ -> {review, ~"type definition changed"}
        end,
    [
        (change(Level, type_changed, mfa(M, FA), Detail))#{
            old => Old, new => New
        }
    ].

callback(M, FA, _, none) ->
    [change(major, callback_removed, mfa(M, FA), ~"callback removed")];
callback(M, FA, none, #{optional := true}) ->
    [change(minor, callback_added, mfa(M, FA), ~"optional callback added")];
callback(M, FA, none, _) ->
    [change(major, callback_added, mfa(M, FA), ~"required callback added")];
callback(M, FA, #{optional := O1, spec := S1}, #{optional := O2, spec := S2}) ->
    Optional =
        case {O1, O2} of
            {true, false} ->
                [
                    change(
                        major,
                        callback_made_required,
                        mfa(M, FA),
                        ~"callback made required"
                    )
                ];
            {false, true} ->
                [
                    change(
                        minor,
                        callback_made_optional,
                        mfa(M, FA),
                        ~"callback made optional"
                    )
                ];
            _ ->
                []
        end,
    Optional ++ spec(callback, callback_spec_changed, mfa(M, FA), S1, S2).

-spec spec(
    polarity(),
    atom(),
    binary(),
    rebar3_semver_api:spec() | none,
    rebar3_semver_api:spec() | none
) -> [change()].
spec(_, _, _, none, none) ->
    [];
spec(_, Kind, Subject, none, #{text := New}) ->
    [(change(patch, Kind, Subject, ~"spec added"))#{new => New}];
spec(_, Kind, Subject, #{text := Old}, none) ->
    [(change(patch, Kind, Subject, ~"spec removed"))#{old => Old}];
spec(_, _, _, #{clauses := C}, #{clauses := C}) ->
    [];
spec(Polarity, Kind, Subject, #{clauses := C1, text := Old}, #{
    clauses := C2, text := New
}) ->
    Findings =
        case length(C1) =:= length(C2) of
            true -> lists:append(lists:zipwith(fun clause/2, C1, C2));
            false -> [{argument, unknown, ~"clauses added or removed"}]
        end,
    Level = worst([level(Polarity, W, V) || {W, V, _} <- Findings]),
    Detail = detail([D || {_, V, D} <- Findings, V =/= same]),
    [(change(Level, Kind, Subject, Detail))#{old => Old, new => New}].

-spec clause(rebar3_semver_type:clause(), rebar3_semver_type:clause()) ->
    [{argument | return, verdict(), binary()}].
clause({A1, R1}, {A2, R2}) when
    is_list(A1), is_list(A2), length(A1) =:= length(A2)
->
    Args = lists:zipwith3(fun argument/3, lists:seq(1, length(A1)), A1, A2),
    Ret = verdict(R1, R2),
    Args ++ [{return, Ret, describe(~"return", Ret)}];
clause(_, _) ->
    [{argument, unknown, ~"spec not comparable"}].

argument(N, Old, New) ->
    V = verdict(Old, New),
    {argument, V, describe([~"argument ", integer_to_binary(N)], V)}.

-spec verdict(rebar3_semver_type:t(), rebar3_semver_type:t()) -> verdict().
verdict(Old, New) ->
    case {rebar3_semver_type:sub(Old, New), rebar3_semver_type:sub(New, Old)} of
        {true, true} -> same;
        {true, _} -> widened;
        {false, _} -> narrowed;
        {unknown, _} -> unknown
    end.

describe(What, same) -> iolist_to_binary([What, ~" unchanged"]);
describe(What, widened) -> iolist_to_binary([What, ~" widened"]);
describe(What, narrowed) -> iolist_to_binary([What, ~" narrowed"]);
describe(What, unknown) -> iolist_to_binary([What, ~" changed, not decidable"]).

-spec level(polarity(), argument | return, verdict()) -> level().
level(_, _, same) -> patch;
level(_, _, unknown) -> review;
level(function, argument, widened) -> minor;
level(function, argument, narrowed) -> major;
level(function, return, widened) -> major;
level(function, return, narrowed) -> patch;
level(callback, argument, widened) -> major;
level(callback, argument, narrowed) -> patch;
level(callback, return, widened) -> minor;
level(callback, return, narrowed) -> major.

worst(Levels) ->
    case [L || L <- [major, review, minor], lists:member(L, Levels)] of
        [L | _] -> L;
        [] -> patch
    end.

detail([]) -> ~"spec rewritten, same types";
detail(Parts) -> iolist_to_binary(lists:join(~", ", Parts)).

header(H, _, none) ->
    [change(major, header_removed, H, ~"public header removed")];
header(H, none, _) ->
    [change(minor, header_added, H, ~"public header added")];
header(H, #{records := R1, macros := M1}, #{records := R2, macros := M2}) ->
    keyed(R1, R2, fun(K, O, N) -> record(H, K, O, N) end) ++ macros(H, M1, M2).

record(H, R, _, none) ->
    [change(major, record_removed, rec(H, R), ~"record removed")];
record(H, R, none, _) ->
    [change(minor, record_added, rec(H, R), ~"record added")];
record(H, R, Old, New) ->
    Subject = rec(H, R),
    OldNames = [N || {N, _} <- Old],
    NewNames = [N || {N, _} <- New],
    Removed = [
        change(major, record_field_removed, Subject, field(N, ~" removed"))
     || N <- OldNames -- NewNames
    ],
    Common1 = [N || N <- OldNames, lists:member(N, NewNames)],
    Common2 = [N || N <- NewNames, lists:member(N, OldNames)],
    Reordered = [
        change(major, record_fields_reordered, Subject, ~"fields reordered")
     || Common1 =/= Common2
    ],
    Added = [
        added(Subject, N, NewNames, OldNames)
     || N <- NewNames -- OldNames
    ],
    Typed = [
        change(
            review,
            record_field_type_changed,
            Subject,
            field(N, ~" type changed")
        )
     || {N, T} <- Old, {N2, T2} <- New, N =:= N2, T =/= T2
    ],
    Removed ++ Reordered ++ Added ++ Typed.

added(Subject, N, NewNames, OldNames) ->
    After = lists:dropwhile(fun(X) -> X =/= N end, NewNames),
    case [X || X <- After, lists:member(X, OldNames)] of
        [] ->
            change(minor, record_field_added, Subject, field(N, ~" appended"));
        _ ->
            change(
                major,
                record_field_inserted,
                Subject,
                field(N, ~" inserted before existing fields")
            )
    end.

macros(H, Old, New) ->
    [
        change(major, macro_removed, macro(H, M), ~"macro removed")
     || M <- Old -- New
    ] ++
        [
            change(minor, macro_added, macro(H, M), ~"macro added")
         || M <- New -- Old
        ].

-spec change(level(), atom(), binary(), binary()) -> change().
change(Level, Kind, Subject, Detail) ->
    #{level => Level, kind => Kind, subject => Subject, detail => Detail}.

change(Level, Kind, Subject, Detail, #{text := New}) ->
    (change(Level, Kind, Subject, Detail))#{new => New}.

name(A) -> atom_to_binary(A).

field(N, What) -> iolist_to_binary([~"field ", name(N), What]).

mfa(M, {F, A}) ->
    iolist_to_binary([name(M), ~":", name(F), ~"/", integer_to_binary(A)]).

rec(H, R) -> iolist_to_binary([H, ~" #", name(R), ~"{}"]).

macro(H, {N, none}) ->
    iolist_to_binary([H, ~" ?", name(N)]);
macro(H, {N, A}) ->
    iolist_to_binary([H, ~" ?", name(N), ~"/", integer_to_binary(A)]).
