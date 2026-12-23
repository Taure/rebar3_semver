-module(rebar3_semver_report_tests).
-include_lib("eunit/include/eunit.hrl").

text_test() ->
    Text = text(result()),
    ?assertEqual(
        ~"""
        v1.0.0 -> working tree
        Required bump: MAJOR (1.0.0 -> 2.0.0)

        MAJOR
          m:f/1: argument 1 narrowed
            was: -spec f(atom() | integer()) -> ok.
            now: -spec f(atom()) -> ok.

        MINOR
          m:g/0: function added

        """,
        Text
    ).

text_without_version_test() ->
    R = (result())#{
        base := ~"abc123", base_version := null, next_version := null
    },
    Text = text(R),
    ?assertMatch(
        {0, _},
        binary:match(Text, ~"abc123 -> working tree\nRequired bump: MAJOR\n")
    ).

json_test() ->
    Json = json:decode(
        iolist_to_binary(rebar3_semver_report:json(result(), minor))
    ),
    ?assertMatch(
        #{
            ~"required" := ~"major",
            ~"planned" := ~"minor",
            ~"ok" := false,
            ~"next_version" := ~"2.0.0",
            ~"changes" := [#{~"level" := ~"major", ~"subject" := ~"m:f/1"}, _]
        },
        Json
    ),
    Unplanned = json:decode(
        iolist_to_binary(rebar3_semver_report:json(result(), null))
    ),
    ?assertMatch(#{~"ok" := null, ~"planned" := null}, Unplanned).

text(Result) ->
    case unicode:characters_to_binary(rebar3_semver_report:text(Result)) of
        Bin when is_binary(Bin) -> Bin
    end.

result() ->
    #{
        base => ~"v1.0.0",
        head => ~"working tree",
        base_version => ~"1.0.0",
        next_version => ~"2.0.0",
        required => major,
        changes => [
            #{
                level => major,
                kind => spec_changed,
                subject => ~"m:f/1",
                detail => ~"argument 1 narrowed",
                old => ~"-spec f(atom() | integer()) -> ok.",
                new => ~"-spec f(atom()) -> ok."
            },
            #{
                level => minor,
                kind => function_added,
                subject => ~"m:g/0",
                detail => ~"function added"
            }
        ]
    }.
