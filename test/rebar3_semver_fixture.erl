-module(rebar3_semver_fixture).
-moduledoc "Compiles the fixture applications under `test/fixtures`.".

-export([dir/0, tmp/0, app/2, api/2]).

-spec dir() -> file:filename().
dir() ->
    {source, Src} = lists:keyfind(source, 1, ?MODULE:module_info(compile)),
    filename:join(filename:dirname(Src), "fixtures").

-spec tmp() -> file:filename().
tmp() ->
    Base = filename:basedir(user_cache, "rebar3_semver_tests"),
    Name = io_lib:format("~s-~b", [
        os:getpid(), erlang:unique_integer([positive])
    ]),
    Dir = filename:join(Base, Name),
    _ = file:del_dir_r(Dir),
    ok = filelib:ensure_path(Dir),
    Dir.

-spec app(string(), string()) -> rebar3_semver_api:app().
app(Case, Version) ->
    Root = filename:join([dir(), Case, Version]),
    Include = filename:join(Root, "include"),
    Out = tmp(),
    Opts = [debug_info, return_errors, {outdir, Out}, {i, Include}],
    [
        {ok, _} = compile:file(F, Opts)
     || F <- filelib:wildcard(filename:join([Root, "src", "*.erl"]))
    ],
    #{name => list_to_binary(Case), ebin => Out, include => Include}.

-spec api(string(), string()) -> rebar3_semver_api:api().
api(Case, Version) ->
    rebar3_semver_api:extract([app(Case, Version)]).
