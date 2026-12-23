-module(rebar3_semver_git).
-moduledoc """
Builds a git ref of the project in a temporary worktree under
`_build/semver`, so its API can be read next to the working tree's.
""".

-export([latest_tag/1, build/2, remove/2]).

-doc "The highest `vX.Y.Z` tag reachable from `HEAD`.".
-spec latest_tag(file:filename()) ->
    {ok, string()} | none | {error, term()}.
latest_tag(Dir) ->
    case git(Dir, ["tag", "--merged", "HEAD", "--list", "v*"]) of
        {ok, Out} -> rebar3_semver_version:latest(lines(Out));
        Error -> Error
    end.

-doc """
Checks `Ref` out in a worktree and compiles it with rebar3. Returns the
worktree and the applications in it. `warnings_as_errors` is dropped from
the worktree's `erl_opts`: an old release need not compile warning-free on
a newer OTP to have its API read.
""".
-spec build(file:filename(), string()) ->
    {ok, file:filename(), [rebar3_semver_api:app()]} | {error, term()}.
build(_, "-" ++ _ = Ref) ->
    {error, {bad_ref, Ref}};
build(Dir, Ref) ->
    Tree = filename:join([Dir, "_build", "semver", safe(Ref)]),
    _ = remove(Dir, Tree),
    maybe
        {ok, _} ?=
            git(Dir, ["rev-parse", "--verify", "--quiet", Ref ++ "^{commit}"]),
        ok ?= filelib:ensure_dir(Tree),
        {ok, _} ?=
            git(Dir, ["worktree", "add", "--detach", "--force", Tree, Ref]),
        ok ?= relax(Tree),
        {ok, _} ?= compiled(Dir, Tree, compile(Tree, Ref)),
        {ok, Tree, apps(Tree)}
    else
        {error, {git, _, _} = Reason} ->
            {error, Reason};
        {error, {build_failed, _, _} = Reason} ->
            {error, Reason};
        {error, Reason} ->
            {error, {build_failed, Ref, io_lib:format("~tp", [Reason])}}
    end.

compiled(Dir, Tree, {error, _} = Error) ->
    ok = remove(Dir, Tree),
    Error;
compiled(_, _, Ok) ->
    Ok.

relax(Tree) ->
    Config = filename:join(Tree, "rebar.config"),
    case file:consult(Config) of
        {ok, Terms} ->
            file:write_file(Config, [
                io_lib:format("~tp.~n", [relax_term(T)])
             || T <- Terms
            ]);
        {error, _} ->
            ok
    end.

relax_term({erl_opts, Opts}) when is_list(Opts) ->
    {erl_opts, [O || O <- Opts, O =/= warnings_as_errors]};
relax_term(Term) ->
    Term.

-doc "Removes a worktree made by `build/2`.".
-spec remove(file:filename(), file:filename()) -> ok.
remove(Dir, Tree) ->
    _ = git(Dir, ["worktree", "remove", "--force", Tree]),
    _ = file:del_dir_r(Tree),
    _ = git(Dir, ["worktree", "prune"]),
    ok.

-spec apps(file:filename()) -> [rebar3_semver_api:app()].
apps(Dir) ->
    Patterns = ["apps/*/src/*.app.src", "lib/*/src/*.app.src", "src/*.app.src"],
    Found = lists:append([filelib:wildcard(P, Dir) || P <- Patterns]),
    [
        #{
            name => Name,
            ebin => filename:join([
                Dir,
                "_build",
                "default",
                "lib",
                name(F),
                "ebin"
            ]),
            include => filename:join([
                Dir, filename:dirname(filename:dirname(F)), "include"
            ])
        }
     || F <- Found,
        Name <- [unicode:characters_to_binary(name(F))],
        is_binary(Name)
    ].

name(AppSrc) ->
    filename:rootname(filename:basename(AppSrc), ".app.src").

lines(Out) ->
    binary:split(Out, [~"\n", ~"\r"], [global, trim_all]).

safe(Ref) ->
    [safe_char(C) || C <- Ref].

safe_char(C) when C >= $a, C =< $z; C >= $A, C =< $Z; C >= $0, C =< $9 -> C;
safe_char(C) when C =:= $.; C =:= $-; C =:= $_ -> C;
safe_char(_) -> $_.

compile(Tree, Ref) ->
    case rebar3() of
        {ok, Exe, Args} ->
            case run(Exe, Args ++ ["compile"], Tree) of
                {0, Out} -> {ok, Out};
                {_, Out} -> {error, {build_failed, Ref, Out}}
            end;
        error ->
            {error, {build_failed, Ref, ~"rebar3 not found on PATH"}}
    end.

rebar3() ->
    case os:find_executable("rebar3") of
        false -> script();
        Exe -> {ok, Exe, []}
    end.

script() ->
    case {os:find_executable("escript"), escript:script_name()} of
        {false, _} -> error;
        {Escript, Script} -> {ok, Escript, [Script]}
    end.

-spec git(file:filename(), [string()]) -> {ok, binary()} | {error, term()}.
git(Dir, Args) ->
    case os:find_executable("git") of
        false ->
            {error, {git, Args, ~"git not found on PATH"}};
        Git ->
            case run(Git, ["-C", Dir | Args], Dir) of
                {0, Out} -> {ok, Out};
                {_, Out} -> {error, {git, Args, Out}}
            end
    end.

-spec run(file:filename(), [string()], file:filename()) ->
    {integer(), binary()}.
run(Exe, Args, Cwd) ->
    Port = open_port(
        {spawn_executable, Exe},
        [{args, Args}, {cd, Cwd}, exit_status, stderr_to_stdout, binary, hide]
    ),
    collect(Port, []).

collect(Port, Acc) ->
    receive
        {Port, {data, Data}} when is_binary(Data) ->
            collect(Port, [Data | Acc]);
        {Port, {exit_status, Status}} when is_integer(Status) ->
            {Status, iolist_to_binary(lists:reverse(Acc))}
    end.
