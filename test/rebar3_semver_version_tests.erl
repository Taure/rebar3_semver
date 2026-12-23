-module(rebar3_semver_version_tests).
-include_lib("eunit/include/eunit.hrl").

parse_test() ->
    ?assertEqual({ok, {1, 2, 3}}, rebar3_semver_version:parse("v1.2.3")),
    ?assertEqual({ok, {0, 10, 0}}, rebar3_semver_version:parse(~"0.10.0")),
    ?assertEqual({ok, {2, 0, 0}}, rebar3_semver_version:parse("v2.0.0-rc.1")),
    ?assertEqual(error, rebar3_semver_version:parse("v2")),
    ?assertEqual(error, rebar3_semver_version:parse("v01.2.3")),
    ?assertEqual(error, rebar3_semver_version:parse("main")).

bump_test() ->
    ?assertEqual({2, 0, 0}, rebar3_semver_version:bump({1, 4, 2}, major)),
    ?assertEqual({1, 5, 0}, rebar3_semver_version:bump({1, 4, 2}, minor)),
    ?assertEqual({1, 4, 3}, rebar3_semver_version:bump({1, 4, 2}, patch)),
    ?assertEqual({1, 0, 0}, rebar3_semver_version:bump({0, 9, 1}, major)).

latest_test() ->
    Tags = [~"v1", ~"v1.9.0", ~"v1.10.0", ~"v1.2.0", ~"1.11.0", ~"nightly"],
    ?assertEqual({ok, "v1.10.0"}, rebar3_semver_version:latest(Tags)),
    ?assertEqual(none, rebar3_semver_version:latest([~"v1", ~"x"])).

level_test() ->
    ?assertEqual({ok, minor}, rebar3_semver_version:level("MINOR")),
    ?assertEqual(error, rebar3_semver_version:level("huge")).

title_test() ->
    T = fun rebar3_semver_version:title/1,
    ?assertEqual({ok, major}, T("feat!: drop foo/1")),
    ?assertEqual({ok, major}, T("fix(api)!: rename")),
    ?assertEqual({ok, major}, T("refactor: x BREAKING CHANGE: y")),
    ?assertEqual({ok, minor}, T("feat: add bar/2")),
    ?assertEqual({ok, minor}, T(~"feat(core): add bar/2")),
    ?assertEqual({ok, patch}, T("fix: typo")),
    ?assertEqual({ok, patch}, T("chore: deps")),
    ?assertEqual(error, T("Add a thing")).

enough_test() ->
    ?assert(rebar3_semver_version:enough(major, minor)),
    ?assert(rebar3_semver_version:enough(minor, minor)),
    ?assertNot(rebar3_semver_version:enough(patch, minor)).

format_test() ->
    ?assertEqual(~"1.2.3", rebar3_semver_version:format({1, 2, 3})).
