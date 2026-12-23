-module(rebar3_semver_prv).
-moduledoc "The `rebar3 semver` provider.".

-export([init/1, do/1, format_error/1]).

-define(PROVIDER, semver).

-doc false.
init(State) ->
    Provider = providers:create([
        {name, ?PROVIDER},
        {module, ?MODULE},
        {bare, true},
        {deps, [compile]},
        {example, "rebar3 semver --title \"feat!: drop foo/1\""},
        {opts, [
            {base, $b, "base", string,
                "Git ref to compare against (default: the highest vX.Y.Z tag "
                "reachable from HEAD)"},
            {head, undefined, "head", string,
                "Git ref to compare (default: the compiled working tree)"},
            {expect, $e, "expect", string,
                "Bump the release is planned at: patch, minor or major; fail "
                "when the API change needs more"},
            {title, $t, "title", string,
                "Conventional-commit title to take the planned bump from, "
                "e.g. a pull request title"},
            {format, $f, "format", {string, "text"},
                "Output format: text, json"},
            {output, $o, "output", string,
                "Write the report to this file instead of stdout"}
        ]},
        {short_desc,
            "Tell which semver bump the API change since the last release needs"},
        {desc,
            "Builds the last release in a temporary git worktree, reads the\n"
            "public API of both versions from their compiled beams and public\n"
            "headers, and classifies every difference as major, minor or patch."}
    ]),
    {ok, rebar_state:add_provider(State, Provider)}.

-doc false.
do(State) ->
    {Args, _} = rebar_state:command_parsed_args(State),
    Opts = #{
        dir => rebar_state:dir(State),
        base => proplists:get_value(base, Args, latest),
        head => proplists:get_value(head, Args, current),
        current => [app(A) || A <- rebar_state:project_apps(State)]
    },
    maybe
        {ok, Planned} ?= planned(Args),
        {ok, Format} ?= format(proplists:get_value(format, Args, "text")),
        {ok, Result} ?= rebar3_semver_check:run(Opts),
        ok ?= emit(report(Format, Result, Planned), Args),
        ok ?= check(Result, Planned),
        {ok, State}
    else
        no_base ->
            rebar_api:info(
                "No vX.Y.Z tag reachable from HEAD; nothing to compare.", []
            ),
            {ok, State};
        {error, Reason} ->
            {error, {?MODULE, Reason}}
    end.

app(AppInfo) ->
    #{
        name => rebar_app_info:name(AppInfo),
        ebin => rebar_app_info:ebin_dir(AppInfo),
        include => filename:join(rebar_app_info:dir(AppInfo), "include")
    }.

planned(Args) ->
    case
        {proplists:get_value(expect, Args), proplists:get_value(title, Args)}
    of
        {undefined, undefined} ->
            {ok, null};
        {undefined, Title} ->
            case rebar3_semver_version:title(Title) of
                {ok, L} -> {ok, L};
                error -> {error, {bad_title, Title}}
            end;
        {Expect, _} ->
            case rebar3_semver_version:level(Expect) of
                {ok, L} -> {ok, L};
                error -> {error, {bad_expect, Expect}}
            end
    end.

format("text") -> {ok, text};
format("json") -> {ok, json};
format(Other) -> {error, {bad_format, Other}}.

report(text, Result, _) -> rebar3_semver_report:text(Result);
report(json, Result, Planned) -> rebar3_semver_report:json(Result, Planned).

emit(Report, Args) ->
    case proplists:get_value(output, Args) of
        undefined ->
            io:put_chars(Report);
        File ->
            case file:write_file(File, Report) of
                ok -> ok;
                {error, Reason} -> {error, {write, File, Reason}}
            end
    end.

check(_, null) -> ok;
check(Result, Planned) -> rebar3_semver_check:verdict(Result, Planned).

-doc false.
format_error({too_small, Planned, #{required := Required}}) ->
    io_lib:format(
        "The API change needs a ~ts release, but this one is planned as ~ts.",
        [Required, Planned]
    );
format_error({bad_title, Title}) ->
    io_lib:format("Not a conventional-commit title: ~ts", [Title]);
format_error({bad_expect, Expect}) ->
    io_lib:format("--expect takes patch, minor or major, not ~ts", [Expect]);
format_error({bad_format, Format}) ->
    io_lib:format("--format takes text or json, not ~ts", [Format]);
format_error({bad_ref, Ref}) ->
    io_lib:format("Not a git ref: ~ts", [Ref]);
format_error({git, Args, Out}) ->
    io_lib:format("git ~ts failed:~n~ts", [lists:join(" ", Args), Out]);
format_error({build_failed, Ref, Out}) ->
    io_lib:format("Could not build ~ts:~n~ts", [Ref, Out]);
format_error({write, File, Reason}) ->
    io_lib:format("Could not write ~ts: ~p", [File, Reason]);
format_error(Reason) ->
    io_lib:format("~p", [Reason]).
