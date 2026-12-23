-module(rebar3_semver_SUITE).
-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").

-export([all/0, init_per_suite/1, end_per_suite/1]).
-export([refs/1, no_tag/1, bad_ref/1, plugin/1]).

all() -> [refs, no_tag, bad_ref, plugin].

init_per_suite(Config) ->
    case {os:find_executable("git"), os:find_executable("rebar3")} of
        {false, _} -> {skip, "git not on PATH"};
        {_, false} -> {skip, "rebar3 not on PATH"};
        _ -> Config
    end.

end_per_suite(_Config) ->
    ok.

refs(_Config) ->
    Repo = repo(true),
    {ok, Result} = rebar3_semver_check:run(#{
        dir => Repo, base => latest, head => "HEAD", current => []
    }),
    ?assertMatch(
        #{
            base := ~"v1.0.0",
            head := ~"HEAD",
            base_version := ~"1.0.0",
            next_version := ~"1.1.0",
            required := minor,
            changes := [
                #{
                    level := minor,
                    kind := function_added,
                    subject := ~"demo:greet/1"
                }
            ]
        },
        Result
    ),
    ?assertEqual(ok, rebar3_semver_check:verdict(Result, minor)),
    ?assertMatch(
        {error, {too_small, patch, _}},
        rebar3_semver_check:verdict(Result, patch)
    ),
    ?assertEqual(
        [], filelib:wildcard(filename:join([Repo, "_build", "semver", "*"]))
    ),
    {ok, Worktrees} = cmd(Repo, "git", ["worktree", "list"]),
    ?assertEqual(1, length(string:lexemes(Worktrees, "\n"))).

no_tag(_Config) ->
    Repo = repo(false),
    ?assertEqual(
        no_base,
        rebar3_semver_check:run(#{
            dir => Repo, base => latest, head => "HEAD", current => []
        })
    ).

bad_ref(_Config) ->
    Repo = repo(true),
    ?assertMatch(
        {error, {git, _, _}},
        rebar3_semver_check:run(#{
            dir => Repo, base => "nope", head => "HEAD", current => []
        })
    ),
    ?assertMatch(
        {error, {bad_ref, "--help"}},
        rebar3_semver_check:run(#{
            dir => Repo, base => "--help", head => "HEAD", current => []
        })
    ).

plugin(_Config) ->
    Repo = repo(true),
    ok = file:make_dir(filename:join(Repo, "_checkouts")),
    ok = file:make_symlink(
        root(), filename:join([Repo, "_checkouts", "rebar3_semver"])
    ),
    ok = file:write_file(
        filename:join(Repo, "rebar.config"),
        ~"{erl_opts, [debug_info]}.\n{project_plugins, [rebar3_semver]}.\n"
    ),
    {ok, Text} = cmd(Repo, "rebar3", ["semver"]),
    ?assertNotEqual(
        nomatch, string:find(Text, "Required bump: MINOR (1.0.0 -> 1.1.0)")
    ),
    ?assertNotEqual(nomatch, string:find(Text, "demo:greet/1: function added")),
    {error, Failed} = cmd(Repo, "rebar3", ["semver", "--title", "fix: greet"]),
    ?assertNotEqual(nomatch, string:find(Failed, "needs a minor release")),
    {ok, _} = cmd(Repo, "rebar3", ["semver", "--expect", "minor"]),
    {ok, _} = cmd(Repo, "rebar3", [
        "semver",
        "--title",
        "feat!: greet",
        "--format",
        "json",
        "--output",
        "out.json"
    ]),
    {ok, Json} = file:read_file(filename:join(Repo, "out.json")),
    ?assertMatch(
        #{~"required" := ~"minor", ~"planned" := ~"major", ~"ok" := true},
        json:decode(Json)
    ).

root() ->
    {source, Src} = lists:keyfind(
        source, 1, rebar3_semver:module_info(compile)
    ),
    filename:dirname(filename:dirname(Src)).

repo(Tag) ->
    Repo = rebar3_semver_fixture:tmp(),
    Demo = filename:join(rebar3_semver_fixture:dir(), "demo"),
    copy(filename:join(Demo, "v1"), Repo),
    {ok, _} = cmd(Repo, "git", ["init", "-q", "-b", "main"]),
    commit(Repo, "v1"),
    [{ok, _} = cmd(Repo, "git", ["tag", "v1.0.0"]) || Tag],
    copy(filename:join(Demo, "v2"), Repo),
    commit(Repo, "v2"),
    Repo.

commit(Repo, Message) ->
    {ok, _} = cmd(Repo, "git", ["add", "rebar.config", "src"]),
    {ok, _} = cmd(Repo, "git", [
        "-c",
        "user.name=test",
        "-c",
        "user.email=test@example.com",
        "commit",
        "-q",
        "-m",
        Message
    ]).

copy(From, To) ->
    [
        {ok, _} = file:copy(
            filename:join(From, F),
            ensure(filename:join(To, F))
        )
     || F <- filelib:wildcard("**/*.{config,erl,src}", From)
    ].

ensure(File) ->
    ok = filelib:ensure_dir(File),
    File.

cmd(Dir, Name, Args) ->
    Port = open_port(
        {spawn_executable, os:find_executable(Name)},
        [{args, Args}, {cd, Dir}, exit_status, stderr_to_stdout, binary, hide]
    ),
    collect(Port, []).

collect(Port, Acc) ->
    receive
        {Port, {data, Data}} ->
            collect(Port, [Data | Acc]);
        {Port, {exit_status, Status}} ->
            Out = unicode:characters_to_list(
                iolist_to_binary(lists:reverse(Acc))
            ),
            case Status of
                0 -> {ok, Out};
                _ -> {error, Out}
            end
    after 300000 ->
        ct:fail({timeout, erlang:port_info(Port)})
    end.
