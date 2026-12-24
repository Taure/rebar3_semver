-module(rebar3_semver_type).
-moduledoc """
Normalised type forms, and a syntactic answer to whether one type contains
another.

The answer is `true` or `false` only when the syntax decides it. Anything
that needs a type definition the forms do not carry, such as a user type,
a remote type or a map with different fields, answers `unknown`.
""".

-export([norm/1, clauses/1, sub/2]).

-export_type([t/0, clause/0, answer/0]).

-doc "A type form with annotations stripped, as returned by `norm/1`.".
-type t() ::
    {type, atom(), [t()] | any}
    | {user_type, atom(), [t()]}
    | {remote_type, atom(), atom(), [t()]}
    | {atom, atom()}
    | {integer, integer()}
    | {var, atom()}
    | {op, atom(), [t()]}
    | {other, term()}.
-doc """
A spec clause as `{Arguments, Return}`, or `{other, Form}` when it cannot be
normalised.
""".
-type clause() :: {[t()], t()} | {other, term()}.
-doc "`unknown` when the syntax does not decide.".
-type answer() :: true | false | unknown.
-type bound() :: integer() | ninf | inf.

-doc "Strips annotations, annotation variables and aliases from a type form.".
-spec norm(term()) -> t().
norm({ann_type, _, [_, T]}) ->
    norm(T);
norm({paren_type, _, [T]}) ->
    norm(T);
norm({type, _, any}) ->
    {type, '...', []};
norm({type, _, Name, any}) when is_atom(Name) ->
    {type, Name, any};
norm({type, _, Name, Args}) when is_atom(Name), is_list(Args) ->
    alias(Name, [norm(A) || A <- Args]);
norm({user_type, _, Name, Args}) when is_atom(Name), is_list(Args) ->
    {user_type, Name, [norm(A) || A <- Args]};
norm({remote_type, _, [{atom, _, M}, {atom, _, N}, Args]}) when
    is_atom(M), is_atom(N), is_list(Args)
->
    {remote_type, M, N, [norm(A) || A <- Args]};
norm({atom, _, A}) when is_atom(A) ->
    {atom, A};
norm({integer, _, I}) when is_integer(I) ->
    {integer, I};
norm({char, _, C}) when is_integer(C) ->
    {integer, C};
norm({var, _, V}) when is_atom(V) ->
    {var, V};
norm({op, _, '-', {integer, _, I}}) when is_integer(I) ->
    {integer, -I};
norm({op, _, Op, A}) when is_atom(Op) ->
    {op, Op, [norm(A)]};
norm({op, _, Op, A, B}) when is_atom(Op) ->
    {op, Op, [norm(A), norm(B)]};
norm(Other) ->
    {other, Other}.

alias(term, []) -> {type, any, []};
alias(node, []) -> {type, atom, []};
alias(module, []) -> {type, atom, []};
alias(no_return, []) -> {type, none, []};
alias(byte, []) -> range(0, 255);
alias(char, []) -> range(0, 16#10ffff);
alias(arity, []) -> range(0, 255);
alias(string, []) -> {type, list, [range(0, 16#10ffff)]};
alias(nonempty_string, []) -> {type, nonempty_list, [range(0, 16#10ffff)]};
alias(binary, []) -> {type, binary, [{integer, 0}, {integer, 8}]};
alias(bitstring, []) -> {type, binary, [{integer, 0}, {integer, 1}]};
alias(list, []) -> {type, list, [{type, any, []}]};
alias(nonempty_list, []) -> {type, nonempty_list, [{type, any, []}]};
alias(function, []) -> {type, 'fun', []};
alias(union, Ts) -> {type, union, lists:append([members(T) || T <- Ts])};
alias(Name, Args) -> {type, Name, Args}.

range(L, H) -> {type, range, [{integer, L}, {integer, H}]}.

-doc """
Normalises the clauses of a `-spec` or `-callback` to argument and return
types. A `when` constraint is substituted into the clause it bounds.
""".
-spec clauses([term()]) -> [clause()].
clauses(Clauses) ->
    [clause(C) || C <- Clauses].

clause({type, _, 'fun', [{type, _, product, Args}, Ret]}) when is_list(Args) ->
    {[norm(A) || A <- Args], norm(Ret)};
clause({type, _, bounded_fun, [Fun, Constraints]}) when is_list(Constraints) ->
    Bound = maps:from_list([constraint(C) || C <- Constraints]),
    case clause(Fun) of
        {Args, Ret} when is_list(Args) ->
            {[subst(A, Bound, 3) || A <- Args], subst(Ret, Bound, 3)};
        Other ->
            Other
    end;
clause(Other) ->
    {other, Other}.

constraint(
    {type, _, constraint, [{atom, _, is_subtype}, [{var, _, V}, T]]}
) when
    is_atom(V)
->
    {V, norm(T)};
constraint(Other) ->
    {'$other', {other, Other}}.

-spec subst(t(), #{atom() => t()}, non_neg_integer()) -> t().
subst(T, _, 0) ->
    T;
subst({var, V} = T, Bound, N) ->
    case Bound of
        #{V := B} -> subst(B, Bound, N - 1);
        #{} -> T
    end;
subst({type, Name, Args}, Bound, N) when is_list(Args) ->
    alias(Name, [subst(A, Bound, N) || A <- Args]);
subst({user_type, Name, Args}, Bound, N) ->
    {user_type, Name, [subst(A, Bound, N) || A <- Args]};
subst({remote_type, M, Name, Args}, Bound, N) ->
    {remote_type, M, Name, [subst(A, Bound, N) || A <- Args]};
subst(T, _, _) ->
    T.

-doc "Answers whether every value of `A` is a value of `B`.".
-spec sub(t(), t()) -> answer().
sub(A, B) ->
    every([some([leaf(X, Y) || Y <- members(B)]) || X <- members(A)]).

members({type, union, Ts}) -> Ts;
members(T) -> [T].

every(Rs) ->
    case {lists:member(false, Rs), lists:member(unknown, Rs)} of
        {true, _} -> false;
        {_, true} -> unknown;
        _ -> true
    end.

some(Rs) ->
    case {lists:member(true, Rs), lists:member(unknown, Rs)} of
        {true, _} -> true;
        {_, true} -> unknown;
        _ -> false
    end.

-spec leaf(t(), t()) -> answer().
leaf(A, A) ->
    true;
leaf({type, none, []}, _) ->
    true;
leaf(_, B) when B =:= {type, any, []}; element(1, B) =:= var ->
    true;
leaf(A, _) when A =:= {type, any, []}; element(1, A) =:= var ->
    false;
leaf(A, B) ->
    case {kind(A), kind(B)} of
        {unknown, _} -> unknown;
        {_, unknown} -> unknown;
        {K, K} -> within(K, A, B);
        {integer, number} -> true;
        {float, number} -> true;
        {_, _} -> false
    end.

kind({atom, _}) -> atom;
kind({integer, _}) -> integer;
kind({type, Name, _}) -> kind_of(Name);
kind(_) -> unknown.

kind_of(Name) ->
    Kinds = #{
        atom => atom,
        boolean => atom,
        integer => integer,
        pos_integer => integer,
        non_neg_integer => integer,
        neg_integer => integer,
        range => integer,
        float => float,
        number => number,
        list => list,
        nonempty_list => list,
        nil => list,
        maybe_improper_list => list,
        nonempty_maybe_improper_list => list,
        nonempty_improper_list => list,
        tuple => tuple,
        record => tuple,
        map => map,
        binary => binary,
        'fun' => function,
        pid => pid,
        port => port,
        reference => reference
    },
    maps:get(Name, Kinds, unknown).

-spec within(atom(), t(), t()) -> answer().
within(atom, A, B) ->
    atom(A, B);
within(integer, A, B) ->
    case {interval(A), interval(B)} of
        {{L1, H1}, {L2, H2}} -> ge(L1, L2) andalso ge(H2, H1);
        _ -> unknown
    end;
within(list, A, B) ->
    case {list(A), list(B)} of
        {{_, true}, {_, false}} -> false;
        {{none, _}, {_, _}} -> true;
        {{_, _}, {none, _}} -> false;
        {{EA, _}, {EB, _}} when is_tuple(EA), is_tuple(EB) -> sub(EA, EB);
        _ -> unknown
    end;
within(tuple, A, B) ->
    tuple(A, B);
within(binary, {type, binary, [{integer, M}, {integer, N}]}, B) ->
    case B of
        {type, binary, [{integer, P}, {integer, U}]} -> bits(M, N, P, U);
        _ -> unknown
    end;
within(map, _, {type, map, any}) ->
    true;
within(map, {type, map, As}, {type, map, Bs}) when is_list(As), is_list(Bs) ->
    case {fields(As), fields(Bs)} of
        {{ok, FA}, {ok, FB}} ->
            every(
                [field(F, FB) || F <- FA] ++
                    [lists:keymember(K, 1, FA) || {K, exact, _} <- FB]
            );
        _ ->
            unknown
    end;
within(function, _, {type, 'fun', []}) ->
    true;
within(K, _, _) when K =:= pid; K =:= port; K =:= reference; K =:= number ->
    true;
within(_, _, _) ->
    unknown.

atom(_, {type, atom, []}) -> true;
atom({type, atom, []}, _) -> false;
atom({atom, A}, {type, boolean, []}) -> lists:member(A, [true, false]);
atom({type, boolean, []}, {atom, _}) -> false;
atom({atom, _}, {atom, _}) -> false;
atom(_, _) -> unknown.

-spec interval(t()) -> {bound(), bound()} | unknown.
interval({integer, I}) -> {I, I};
interval({type, integer, []}) -> {ninf, inf};
interval({type, pos_integer, []}) -> {1, inf};
interval({type, non_neg_integer, []}) -> {0, inf};
interval({type, neg_integer, []}) -> {ninf, -1};
interval({type, range, [{integer, L}, {integer, H}]}) -> {L, H};
interval(_) -> unknown.

-spec ge(bound(), bound()) -> boolean().
ge(X, X) -> true;
ge(inf, _) -> true;
ge(_, inf) -> false;
ge(ninf, _) -> false;
ge(_, ninf) -> true;
ge(X, Y) -> X >= Y.

-spec list(t()) -> {t() | none, boolean()} | unknown.
list({type, nil, []}) -> {none, true};
list({type, list, [E]}) -> {E, true};
list({type, nonempty_list, [E]}) -> {E, false};
list(_) -> unknown.

tuple(_, {type, tuple, any}) ->
    true;
tuple({type, tuple, any}, _) ->
    false;
tuple({type, tuple, As}, {type, tuple, Bs}) when
    is_list(As), is_list(Bs), length(As) =/= length(Bs)
->
    false;
tuple({type, tuple, As}, {type, tuple, Bs}) when is_list(As), is_list(Bs) ->
    every(lists:zipwith(fun sub/2, As, Bs));
tuple({type, record, [N | _]}, {type, record, [M | _]}) when N =/= M ->
    false;
tuple(_, _) ->
    unknown.

-spec fields([t()]) -> {ok, [{t(), exact | assoc, t()}]} | error.
fields(Fs) ->
    Parsed = [field(F) || F <- Fs],
    case lists:member(error, Parsed) of
        true -> error;
        false -> {ok, [P || {_, _, _} = P <- Parsed]}
    end.

field({type, Kind, [{Lit, _} = K, V]}) when
    (Kind =:= map_field_exact orelse Kind =:= map_field_assoc),
    (Lit =:= atom orelse Lit =:= integer)
->
    {K, exact_or_assoc(Kind), V};
field(_) ->
    error.

exact_or_assoc(map_field_exact) -> exact;
exact_or_assoc(_) -> assoc.

field({K, Ka, Va}, FB) ->
    case lists:keyfind(K, 1, FB) of
        {K, exact, _} when Ka =:= assoc -> false;
        {K, _, Vb} -> sub(Va, Vb);
        false -> false
    end.

bits(M, N, P, U) when U =:= 0 ->
    M =:= P andalso N =:= 0;
bits(M, N, P, U) ->
    M >= P andalso (M - P) rem U =:= 0 andalso N rem U =:= 0.
