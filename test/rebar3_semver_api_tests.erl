-module(rebar3_semver_api_tests).
-include_lib("eunit/include/eunit.hrl").

functions_test() ->
    #{modules := #{lib_a := #{functions := F}}} = api(),
    ?assertEqual(
        [
            {arity, 1},
            {bounded, 1},
            {deprec, 0},
            {gone, 0},
            {keep, 1},
            {narrow, 1},
            {same, 1},
            {undecided, 1},
            {widen_arg, 1},
            {widen_ret, 1}
        ],
        lists:sort(maps:keys(F))
    ).

spec_test() ->
    #{modules := #{lib_a := #{functions := F}}} = api(),
    #{{keep, 1} := #{spec := #{text := Text, clauses := C}}} = F,
    ?assertEqual(~"-spec keep(atom()) -> ok.", Text),
    ?assertEqual([{[{type, atom, []}], {atom, ok}}], C),
    ?assertMatch(#{{gone, 0} := #{spec := none}}, F).

hidden_modules_test() ->
    #{modules := M} = api(),
    ?assertEqual(
        [lib_a, lib_b, lib_beh, lib_c, lib_impl], lists:sort(maps:keys(M))
    ).

implemented_callbacks_test() ->
    #{modules := #{lib_impl := #{functions := F}}} = api(),
    ?assertEqual([{start_link, 0}], maps:keys(F)).

types_test() ->
    #{modules := #{lib_a := #{types := T}}} = api(),
    ?assertEqual(
        [{gone_t, 0}, {o, 0}, {op, 0}, {t, 0}], lists:sort(maps:keys(T))
    ),
    ?assertMatch(
        #{{o, 0} := #{opaque := true}, {t, 0} := #{opaque := false}}, T
    ).

callbacks_test() ->
    #{modules := #{lib_beh := #{callbacks := C}}} = api(),
    ?assertMatch(
        #{
            {req, 1} := #{optional := false},
            {opt, 0} := #{optional := true},
            {args, 1} := #{optional := false}
        },
        C
    ).

deprecated_test() ->
    #{modules := #{lib_a := #{functions := F}}} =
        rebar3_semver_fixture:api("lib", "v2"),
    ?assertMatch(#{{deprec, 0} := #{deprecated := true}}, F),
    ?assertMatch(#{{keep, 1} := #{deprecated := false}}, F).

headers_test() ->
    #{headers := H} = api(),
    ?assertEqual(
        [~"lib/include/lib.hrl", ~"lib/include/old.hrl"],
        lists:sort(maps:keys(H))
    ),
    #{~"lib/include/lib.hrl" := #{records := R, macros := M}} = H,
    ?assertEqual([app, gone, ins, r, reord], lists:sort(maps:keys(R))),
    ?assertMatch(#{r := [{a, none}, {b, {type, integer, []}}, {c, none}]}, R),
    ?assertEqual([{'F', 1}, {'GONE', none}, {'M', none}], M).

no_debug_info_test() ->
    Out = rebar3_semver_fixture:tmp(),
    Src = filename:join([
        rebar3_semver_fixture:dir(), "lib", "v1", "src", "lib_b.erl"
    ]),
    {ok, _} = compile:file(Src, [{outdir, Out}, return_errors]),
    App = #{
        name => ~"lib", ebin => Out, include => filename:join(Out, "include")
    },
    ?assertMatch(
        #{modules := #{lib_b := #{functions := #{{f, 0} := #{spec := none}}}}},
        rebar3_semver_api:extract([App])
    ).

api() ->
    rebar3_semver_fixture:api("lib", "v1").
