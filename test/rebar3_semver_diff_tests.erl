-module(rebar3_semver_diff_tests).
-include_lib("eunit/include/eunit.hrl").

expected_test_() ->
    Changes = changes(),
    Found = [{L, K, S} || #{level := L, kind := K, subject := S} <- Changes],
    [
        {
            iolist_to_binary(io_lib:format("~p", [E])),
            ?_assert(lists:member(E, Found))
        }
     || E <- expected()
    ].

expected() ->
    [
        {major, module_removed, ~"lib_b"},
        {major, module_removed, ~"lib_c"},
        {minor, module_added, ~"lib_new"},
        {major, function_removed, ~"lib_a:gone/0"},
        {major, function_removed, ~"lib_a:arity/1"},
        {minor, function_added, ~"lib_a:arity/2"},
        {minor, function_added, ~"lib_a:new_fun/0"},
        {major, spec_changed, ~"lib_a:narrow/1"},
        {major, spec_changed, ~"lib_a:widen_ret/1"},
        {minor, spec_changed, ~"lib_a:widen_arg/1"},
        {review, spec_changed, ~"lib_a:undecided/1"},
        {minor, function_deprecated, ~"lib_a:deprec/0"},
        {review, type_changed, ~"lib_a:t/0"},
        {patch, opaque_changed, ~"lib_a:o/0"},
        {major, type_removed, ~"lib_a:gone_t/0"},
        {major, type_made_opaque, ~"lib_a:op/0"},
        {minor, type_added, ~"lib_a:new_t/0"},
        {major, callback_added, ~"lib_beh:new_req/0"},
        {minor, callback_added, ~"lib_beh:new_opt/0"},
        {major, callback_made_required, ~"lib_beh:opt/0"},
        {major, callback_spec_changed, ~"lib_beh:args/1"},
        {major, header_removed, ~"lib/include/old.hrl"},
        {major, record_removed, ~"lib/include/lib.hrl #gone{}"},
        {minor, record_added, ~"lib/include/lib.hrl #new{}"},
        {minor, record_field_added, ~"lib/include/lib.hrl #app{}"},
        {major, record_field_inserted, ~"lib/include/lib.hrl #ins{}"},
        {major, record_fields_reordered, ~"lib/include/lib.hrl #reord{}"},
        {review, record_field_type_changed, ~"lib/include/lib.hrl #r{}"},
        {major, macro_removed, ~"lib/include/lib.hrl ?GONE"},
        {major, macro_removed, ~"lib/include/lib.hrl ?F/1"},
        {minor, macro_added, ~"lib/include/lib.hrl ?F/2"},
        {minor, macro_added, ~"lib/include/lib.hrl ?NEW"}
    ].

unchanged_test() ->
    Subjects = [S || #{subject := S} <- changes()],
    [
        ?assertNot(lists:member(S, Subjects))
     || S <- [
            ~"lib_a:keep/1",
            ~"lib_a:same/1",
            ~"lib_a:bounded/1",
            ~"lib_a:private/0",
            ~"lib_a:hidden/0",
            ~"lib_hidden",
            ~"lib_impl:handle_info/2",
            ~"lib_impl:opt/0",
            ~"lib_impl:new_req/0",
            ~"lib/include/lib.hrl ?M"
        ]
    ].

no_unexpected_test() ->
    Expected = [{L, K, S} || {L, K, S} <- expected()],
    Found = [{L, K, S} || #{level := L, kind := K, subject := S} <- changes()],
    ?assertEqual([], Found -- Expected).

required_test() ->
    ?assertEqual(major, rebar3_semver_diff:required(changes())),
    ?assertEqual(patch, rebar3_semver_diff:required([])),
    Review = #{level => review, kind => k, subject => ~"s", detail => ~"d"},
    ?assertEqual(patch, rebar3_semver_diff:required([Review])),
    ?assertEqual(minor, rebar3_semver_diff:required([Review#{level => minor}])).

identical_test() ->
    Api = rebar3_semver_fixture:api("lib", "v1"),
    ?assertEqual([], rebar3_semver_diff:diff(Api, Api)).

order_test() ->
    Levels = [L || #{level := L} <- changes()],
    Rank = #{major => 4, review => 3, minor => 2, patch => 1},
    Ranks = [maps:get(L, Rank) || L <- Levels],
    ?assertEqual(lists:reverse(lists:sort(Ranks)), Ranks).

spec_detail_test() ->
    #{detail := D, old := O, new := N} = find(~"lib_a:narrow/1"),
    ?assertEqual(~"argument 1 narrowed", D),
    ?assertEqual(~"-spec narrow(atom() | integer()) -> ok.", O),
    ?assertEqual(~"-spec narrow(atom()) -> ok.", N).

find(Subject) ->
    [C] = [C || #{subject := S} = C <- changes(), S =:= Subject],
    C.

changes() ->
    rebar3_semver_diff:diff(
        rebar3_semver_fixture:api("lib", "v1"),
        rebar3_semver_fixture:api("lib", "v2")
    ).
