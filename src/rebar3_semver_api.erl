-module(rebar3_semver_api).
-moduledoc """
Reads the public API of compiled applications.

A module contributes its exported functions with their specs, its exported
types and its behaviour callbacks. Anything marked `-moduledoc false`,
`-doc false`, `@private` or `@hidden` is left out, and so are the callbacks
a module implements for a behaviour it declares. Every `.hrl` under the
application's `include` directory contributes its records and macros.
""".

-export([extract/1]).

-export_type([
    app/0,
    api/0,
    mod/0,
    func/0,
    typ/0,
    cb/0,
    spec/0,
    header/0,
    fa/0
]).

-doc "An application to read: its name, `ebin` and `include` directories.".
-type app() :: #{
    name := binary(),
    ebin := file:filename(),
    include := file:filename()
}.
-doc "A function, type or callback name with its arity.".
-type fa() :: {atom(), arity()}.
-doc "A spec as source text and as normalised clauses.".
-type spec() :: #{text := binary(), clauses := [rebar3_semver_type:clause()]}.
-doc "An exported function: its spec, or `none`, and whether it is deprecated.".
-type func() :: #{spec := spec() | none, deprecated := boolean()}.
-doc """
An exported type: whether it is opaque, its normalised definition and its
source text.
""".
-type typ() :: #{
    opaque := boolean(),
    def := rebar3_semver_type:t(),
    text := binary()
}.
-doc "A behaviour callback: whether it is optional, and its spec.".
-type cb() :: #{optional := boolean(), spec := spec()}.
-doc "The public API of one module, and the application it belongs to.".
-type mod() :: #{
    app := binary(),
    functions := #{fa() => func()},
    types := #{fa() => typ()},
    callbacks := #{fa() => cb()}
}.
-doc """
What a header contributes: its records, and its macros with their arity,
`none` for a macro without arguments.
""".
-type header() :: #{
    app := binary(),
    records := #{atom() => [field()]},
    macros := [{atom(), arity() | none}]
}.
-doc "A record field and its type, `none` when untyped.".
-type field() :: {atom(), rebar3_semver_type:t() | none}.
-doc """
The public API of a set of applications: its modules, and its headers keyed
`App/include/File`.
""".
-type api() :: #{
    modules := #{module() => mod()},
    headers := #{binary() => header()}
}.

-type beam() :: #{
    module := module(),
    app := binary(),
    forms := [term()],
    exports := [fa()],
    hidden := hidden(),
    source := file:filename() | none
}.
-type hidden() :: #{
    module := boolean(), entries := [{atom(), atom(), arity()}]
}.

-doc "Reads the public API of the given applications.".
-spec extract([app()]) -> api().
extract(Apps) ->
    Beams = lists:append([beams(A) || A <- Apps]),
    Local = #{M => callbacks(F) || #{module := M, forms := F} <- Beams},
    #{
        modules =>
            #{
                M => module(B, Local)
             || #{module := M, hidden := #{module := false}} = B <- Beams
            },
        headers => maps:from_list(lists:append([headers(A) || A <- Apps]))
    }.

-spec beams(app()) -> [beam()].
beams(#{name := App, ebin := Ebin}) ->
    Files = lists:sort(filelib:wildcard(filename:join(Ebin, "*.beam"))),
    [B || F <- Files, {ok, B} <- [beam(App, F)]].

-spec beam(binary(), file:filename()) -> {ok, beam()} | error.
beam(App, File) ->
    Chunks = [abstract_code, exports, compile_info, "Docs"],
    case beam_lib:chunks(File, Chunks, [allow_missing_chunks]) of
        {ok,
            {Mod, [
                {abstract_code, Code},
                {exports, Ex},
                {compile_info, Info},
                {"Docs", Docs}
            ]}} ->
            Forms = forms(Code),
            Exports = [FA || {F, _} = FA <- exports(Ex), not generated(F)],
            {ok, #{
                module => Mod,
                app => App,
                forms => Forms,
                exports => Exports,
                hidden => edoc(source(Info), Forms, hidden(Docs)),
                source => source(Info)
            }};
        _ ->
            error
    end.

forms({raw_abstract_v1, Forms}) when is_list(Forms) -> Forms;
forms(_) -> [].

-spec exports(term()) -> [fa()].
exports(Ex) when is_list(Ex) ->
    [{F, A} || {F, A} <- Ex, is_atom(F), is_integer(A), A >= 0];
exports(_) ->
    [].

generated(F) ->
    lists:member(F, [module_info, behaviour_info, '$handle_undefined_function']).

-spec source(dynamic()) -> file:filename() | none.
source([{source, Src} | _]) when is_list(Src) -> Src;
source([_ | Rest]) -> source(Rest);
source(_) -> none.

-spec hidden(term()) -> hidden().
hidden(Bin) when is_binary(Bin) ->
    docs(binary_to_term(Bin));
hidden(_) ->
    #{module => false, entries => []}.

-spec docs(dynamic()) -> hidden().
docs({docs_v1, _, _, _, ModDoc, _, Entries}) when is_list(Entries) ->
    #{
        module => ModDoc =:= hidden,
        entries => [{K, N, A} || {{K, N, A}, _, _, hidden, _} <- Entries]
    };
docs(_) ->
    #{module => false, entries => []}.

-spec edoc(file:filename() | none, [term()], hidden()) -> hidden().
edoc(none, _, Hidden) ->
    Hidden;
edoc(Src, Forms, #{module := M, entries := E}) ->
    Positions = positions(Forms),
    Next = [next(L, Positions) || L <- marks(Src)],
    #{
        module => M orelse lists:member(module, Next),
        entries => E ++ [{function, F, A} || {function, F, A} <- Next]
    }.

-spec marks(file:filename()) -> [integer()].
marks(Src) ->
    try erl_comment_scan:file(Src) of
        Comments -> [L || {L, _, _, Text} <- Comments, private(Text)]
    catch
        _:_ -> []
    end.

private(Lines) ->
    lists:any(
        fun(L) ->
            string:find(L, "@private") =/= nomatch orelse
                string:find(L, "@hidden") =/= nomatch
        end,
        Lines
    ).

positions(Forms) ->
    lists:sort([{line(F), position(F)} || F <- Forms, position(F) =/= other]).

line(Form) -> erl_anno:line(element(2, Form)).

position({attribute, _, module, _}) -> module;
position({attribute, _, spec, {{F, A}, _}}) -> {function, F, A};
position({function, _, F, A, _}) -> {function, F, A};
position(_) -> other.

next(Line, Positions) ->
    case [P || {L, P} <- Positions, L > Line] of
        [P | _] -> P;
        [] -> other
    end.

module(
    #{app := App, forms := Forms, exports := Exports, hidden := Hidden}, Local
) ->
    Hide = maps:get(entries, Hidden),
    Impl = implemented(Forms, Local),
    Specs =
        #{
            {F, A} => spec(spec, {F, A}, C)
         || {attribute, _, spec, {{F, A}, C}} <- Forms,
            is_atom(F),
            is_integer(A)
        },
    Deprecated = deprecated(Forms),
    #{
        app => App,
        functions =>
            #{
                FA => #{
                    spec => maps:get(FA, Specs, none),
                    deprecated => is_deprecated(FA, Deprecated)
                }
             || {F, A} = FA <- Exports,
                not lists:member(FA, Impl),
                not lists:member({function, F, A}, Hide)
            },
        types => types(Forms, Hide),
        callbacks =>
            #{
                {F, A} => CB
             || {F, A} := #{optional := O} = CB <- callbacks(Forms),
                not (O andalso lists:member({callback, F, A}, Hide))
            }
    }.

-spec spec(atom(), fa(), dynamic()) -> spec().
spec(Kind, {F, A}, Clauses) when is_list(Clauses) ->
    Form = {attribute, erl_anno:new(0), Kind, {{F, A}, Clauses}},
    #{
        text => text(erl_pp:attribute(Form)),
        clauses => rebar3_semver_type:clauses(Clauses)
    };
spec(_, _, Other) ->
    #{text => ~"", clauses => [{other, Other}]}.

deprecated(Forms) ->
    lists:append([list(D) || {attribute, _, deprecated, D} <- Forms]).

list(L) when is_list(L) -> L;
list(X) -> [X].

is_deprecated({F, A}, Deprecated) ->
    lists:any(
        fun
            (module) -> true;
            ({'_', '_'}) -> true;
            ({'_', '_', _}) -> true;
            ({F1, A1}) -> F1 =:= F andalso (A1 =:= A orelse A1 =:= '_');
            ({F1, A1, _}) -> F1 =:= F andalso (A1 =:= A orelse A1 =:= '_');
            (_) -> false
        end,
        Deprecated
    ).

types(Forms, Hide) ->
    Exported = lists:append([list(E) || {attribute, _, export_type, E} <- Forms]),
    #{
        {N, length(Ps)} => typ(K, N, Def, Ps)
     || {attribute, _, K, {N, Def, Ps}} <- Forms,
        K =:= type orelse K =:= opaque,
        is_atom(N),
        is_list(Ps),
        lists:member({N, length(Ps)}, Exported),
        not lists:member({type, N, length(Ps)}, Hide)
    }.

typ(Kind, Name, Def, Params) ->
    Form = {attribute, erl_anno:new(0), type, {Name, Def, Params}},
    #{
        opaque => Kind =:= opaque,
        def => rebar3_semver_type:norm(Def),
        text => text(erl_pp:attribute(Form))
    }.

-spec text(io_lib:chars()) -> binary().
text(Chars) ->
    case unicode:characters_to_binary(Chars) of
        Bin when is_binary(Bin) -> rstrip(oneline(Bin));
        _ -> ~""
    end.

-spec oneline(binary()) -> binary().
oneline(Bin) ->
    iolist_to_binary(
        re:replace(Bin, "\\s*\\n\\s*", " ", [global, unicode])
    ).

-spec rstrip(binary()) -> binary().
rstrip(<<>>) ->
    <<>>;
rstrip(Bin) ->
    Last = byte_size(Bin) - 1,
    case binary:at(Bin, Last) of
        C when C =:= $\n; C =:= $\s -> rstrip(binary:part(Bin, 0, Last));
        _ -> Bin
    end.

-spec callbacks([term()]) -> #{fa() => cb()}.
callbacks(Forms) ->
    Optional = lists:append([
        list(O)
     || {attribute, _, optional_callbacks, O} <- Forms
    ]),
    #{
        {F, A} => #{
            optional => lists:member({F, A}, Optional),
            spec => spec(callback, {F, A}, C)
        }
     || {attribute, _, callback, {{F, A}, C}} <- Forms,
        is_atom(F),
        is_integer(A)
    }.

-spec implemented([term()], #{module() => #{fa() => cb()}}) -> [fa()].
implemented(Forms, Local) ->
    Behaviours = [
        B
     || {attribute, _, K, B} <- Forms,
        K =:= behaviour orelse K =:= behavior,
        is_atom(B)
    ],
    lists:append([behaviour(B, Local) || B <- Behaviours]).

behaviour(B, Local) ->
    case Local of
        #{B := CBs} -> maps:keys(CBs);
        #{} -> loaded(B)
    end.

-spec loaded(module()) -> [fa()].
loaded(B) ->
    try
        Required = B:behaviour_info(callbacks),
        Optional =
            try B:behaviour_info(optional_callbacks) of
                O when is_list(O) -> O;
                _ -> []
            catch
                _:_ -> []
            end,
        [
            FA
         || {F, A} = FA <- list(Required) ++ Optional, is_atom(F), is_integer(A)
        ]
    catch
        _:_ -> []
    end.

-spec headers(app()) -> [{binary(), header()}].
headers(#{name := App, include := Dir}) ->
    Files = lists:sort(filelib:wildcard("**/*.hrl", Dir)),
    [
        {
            iolist_to_binary([App, ~"/include/", F]),
            header(App, filename:join(Dir, F), Dir)
        }
     || F <- Files
    ].

-spec header(binary(), file:filename(), file:filename()) -> header().
header(App, File, Dir) ->
    #{app => App, records => records(File, Dir), macros => macros(File)}.

records(File, Dir) ->
    Opts = [{includes, [Dir, filename:dirname(File)]}],
    case epp:parse_file(File, Opts) of
        {ok, Forms} -> maps:from_list(own_records(Forms, File, File));
        _ -> #{}
    end.

own_records([], _, _) ->
    [];
own_records([{attribute, _, file, {Current, _}} | Rest], File, _) ->
    own_records(Rest, File, Current);
own_records([{attribute, _, record, {Name, Fields}} | Rest], File, Current) when
    is_atom(Name), is_list(Fields)
->
    Own = [{Name, [field(F) || F <- Fields]} || same(File, Current)],
    Own ++ own_records(Rest, File, Current);
own_records([_ | Rest], File, Current) ->
    own_records(Rest, File, Current).

same(A, B) ->
    filename:absname(A) =:= filename:absname(B).

-spec field(term()) -> field().
field({typed_record_field, F, T}) ->
    {Name, _} = field(F),
    {Name, rebar3_semver_type:norm(T)};
field({record_field, _, {atom, _, Name}}) when is_atom(Name) ->
    {Name, none};
field({record_field, _, {atom, _, Name}, _}) when is_atom(Name) ->
    {Name, none};
field(_) ->
    {'?', none}.

-spec macros(file:filename()) -> [{atom(), arity() | none}].
macros(File) ->
    case file:read_file(File) of
        {ok, Bin} -> tokens(unicode:characters_to_list(Bin));
        _ -> []
    end.

tokens(Text) when is_list(Text) ->
    case erl_scan:string(Text) of
        {ok, Tokens, _} -> lists:usort(defines(Tokens));
        _ -> []
    end;
tokens(_) ->
    [].

defines([{'-', _}, {atom, _, define}, {'(', _}, {Kind, _, Name} | Rest]) when
    (Kind =:= var orelse Kind =:= atom), is_atom(Name)
->
    [{Name, arity(Rest)} | defines(Rest)];
defines([_ | Rest]) ->
    defines(Rest);
defines([]) ->
    [].

arity([{'(', _}, {')', _} | _]) -> 0;
arity([{'(', _} | Rest]) -> args(Rest, 0, 1);
arity(_) -> none.

args([{')', _} | _], 0, N) ->
    N;
args([{',', _} | Rest], 0, N) ->
    args(Rest, 0, N + 1);
args([{Open, _} | Rest], D, N) when Open =:= '('; Open =:= '['; Open =:= '{' ->
    args(Rest, D + 1, N);
args([{Close, _} | Rest], D, N) when
    Close =:= ')'; Close =:= ']'; Close =:= '}'
->
    args(Rest, D - 1, N);
args([_ | Rest], D, N) ->
    args(Rest, D, N);
args([], _, N) ->
    N.
