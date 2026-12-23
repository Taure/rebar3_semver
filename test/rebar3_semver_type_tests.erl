-module(rebar3_semver_type_tests).
-include_lib("eunit/include/eunit.hrl").

sub_test_() ->
    [
        {
            lists:flatten(io_lib:format("~ts <= ~ts: ~p", [A, B, R])),
            ?_assertEqual(R, rebar3_semver_type:sub(t(A), t(B)))
        }
     || {A, B, R} <- cases()
    ].

cases() ->
    [
        {"atom()", "atom()", true},
        {"ok", "atom()", true},
        {"atom()", "ok", false},
        {"ok", "error", false},
        {"true", "boolean()", true},
        {"nope", "boolean()", false},
        {"boolean()", "atom()", true},
        {"node()", "atom()", true},
        {"ok", "ok | error", true},
        {"ok | error", "ok", false},
        {"atom()", "integer()", false},
        {"1", "pos_integer()", true},
        {"0", "pos_integer()", false},
        {"pos_integer()", "non_neg_integer()", true},
        {"non_neg_integer()", "pos_integer()", false},
        {"neg_integer()", "integer()", true},
        {"-1", "neg_integer()", true},
        {"1..10", "0..255", true},
        {"byte()", "1..10", false},
        {"integer()", "number()", true},
        {"float()", "number()", true},
        {"number()", "integer()", false},
        {"term()", "any()", true},
        {"any()", "atom()", false},
        {"atom()", "term()", true},
        {"none()", "atom()", true},
        {"[]", "list()", true},
        {"[]", "[atom(), ...]", false},
        {"[ok]", "[atom()]", true},
        {"[atom()]", "[ok]", false},
        {"[atom(), ...]", "[atom()]", true},
        {"[atom()]", "[atom(), ...]", false},
        {"string()", "[char()]", true},
        {"{ok, atom()}", "tuple()", true},
        {"tuple()", "{ok, atom()}", false},
        {"{ok, true}", "{ok, boolean()}", true},
        {"{ok, atom()}", "{ok, atom(), atom()}", false},
        {"binary()", "bitstring()", true},
        {"bitstring()", "binary()", false},
        {"<<>>", "binary()", true},
        {"#{a => 1}", "map()", true},
        {"map()", "#{a => 1}", unknown},
        {"#{a => 1}", "#{a => 1, b => 2}", true},
        {"#{a => 1, b => 2}", "#{a => 1}", false},
        {"#{a := 1}", "#{a => 1}", true},
        {"#{a => 1}", "#{a := 1}", false},
        {"#{a := 1}", "#{a := 1, b := 2}", false},
        {"#{a := 1}", "#{a := pos_integer()}", true},
        {"#{}", "#{a => 1}", true},
        {"#{binary() => 1}", "#{a => 1}", unknown},
        {"fun((atom()) -> ok)", "fun()", true},
        {"pid()", "pid()", true},
        {"pid()", "port()", false},
        {"foo:bar()", "foo:baz()", unknown},
        {"foo:bar()", "foo:bar()", true},
        {"t()", "atom()", unknown},
        {"ok | t()", "ok", unknown},
        {"ok | t()", "error", false},
        {"#r{}", "#s{}", false}
    ].

norm_test() ->
    ?assertEqual(t("atom()"), t("Name :: atom()")),
    ?assertEqual(t("term()"), t("any()")),
    ?assertEqual(t("ok | error"), t("(ok | error)")).

clauses_test() ->
    ?assertEqual(
        clauses("f(atom()) -> ok"), clauses("f(T) -> ok when T :: atom()")
    ),
    ?assertEqual(
        [{[{var, 'T'}], {var, 'T'}}],
        clauses("f(T) -> T")
    ),
    ?assertMatch([{other, _}], rebar3_semver_type:clauses([weird])).

t(Text) ->
    {ok, Tokens, _} = erl_scan:string("-type t() :: " ++ Text ++ "."),
    {ok, {attribute, _, type, {t, Def, []}}} = erl_parse:parse_form(Tokens),
    rebar3_semver_type:norm(Def).

clauses(Text) ->
    {ok, Tokens, _} = erl_scan:string("-spec " ++ Text ++ "."),
    case erl_parse:parse_form(Tokens) of
        {ok, {attribute, _, spec, {_, Clauses}}} when is_list(Clauses) ->
            rebar3_semver_type:clauses(Clauses)
    end.
