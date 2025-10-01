-module(lukas).
-compile([no_auto_import, nowarn_unused_vars, nowarn_unused_function, nowarn_nomatch, inline]).
-define(FILEPATH, "src/lukas.gleam").
-export([main/0]).
-export_type([task/0, boss_msg/0, worker_msg/0, boss_state/0]).

-type task() :: {assign, integer(), integer()} | stop.

-type boss_msg() :: {ask_work, gleam@erlang@process:subject(task())} |
    {task_done, list(integer()), integer()} |
    worker_exited |
    {wait, gleam@erlang@process:subject(nil)}.

-type worker_msg() :: {boot,
        gleam@erlang@process:subject(boss_msg()),
        integer()}.

-type boss_state() :: {boss_state,
        integer(),
        list({integer(), integer()}),
        integer(),
        integer(),
        integer(),
        list(integer()),
        integer(),
        integer(),
        list(gleam@erlang@process:subject(nil))}.

-file("src/lukas.gleam", 25).
-spec now_ms() -> integer().
now_ms() ->
    {Mega, Sec, Micro} = os:timestamp(),
    Micros = (((Mega * 1000000) * 1000000) + (Sec * 1000000)) + Micro,
    Micros div 1000.

-file("src/lukas.gleam", 33).
-spec sumsq_upto(integer()) -> integer().
sumsq_upto(N) ->
    case N =< 0 of
        true ->
            0;

        false ->
            ((N * (N + 1)) * ((2 * N) + 1)) div 6
    end.

-file("src/lukas.gleam", 48).
-spec isqrt_step(integer(), integer()) -> integer().
isqrt_step(N, X) ->
    Y = (X + (case X of
        0 -> 0;
        Gleam@denominator -> N div Gleam@denominator
    end)) div 2,
    case Y >= X of
        true ->
            X;

        false ->
            isqrt_step(N, Y)
    end.

-file("src/lukas.gleam", 40).
-spec isqrt(integer()) -> integer().
isqrt(N) ->
    case N of
        0 ->
            0;

        1 ->
            1;

        _ ->
            isqrt_step(N, N)
    end.

-file("src/lukas.gleam", 56).
-spec is_square(integer()) -> boolean().
is_square(N) ->
    case N < 0 of
        true ->
            false;

        false ->
            R = isqrt(N),
            (R * R) =:= N
    end.

-file("src/lukas.gleam", 77).
-spec scan_loop(integer(), integer(), integer(), integer(), list(integer())) -> list(integer()).
scan_loop(S, Hi, K, Window_sum, Acc) ->
    case S > Hi of
        true ->
            lists:reverse(Acc);

        false ->
            Acc2 = case is_square(Window_sum) of
                true ->
                    [S | Acc];

                false ->
                    Acc
            end,
            Next_sum = (Window_sum + ((2 * S) * K)) + (K * K),
            scan_loop(S + 1, Hi, K, Next_sum, Acc2)
    end.

-file("src/lukas.gleam", 67).
-spec scan_range(integer(), integer(), integer()) -> list(integer()).
scan_range(Lo, Hi, K) ->
    case Lo > Hi of
        true ->
            [];

        false ->
            S0 = sumsq_upto((Lo + K) - 1) - sumsq_upto(Lo - 1),
            scan_loop(Lo, Hi, K, S0, [])
    end.

-file("src/lukas.gleam", 100).
-spec ceil_div(integer(), integer()) -> integer().
ceil_div(A, B) ->
    case B =< 0 of
        true ->
            0;

        false ->
            case B of
                0 -> 0;
                Gleam@denominator -> ((A + B) - 1) div Gleam@denominator
            end
    end.

-file("src/lukas.gleam", 107).
-spec round_up_to(integer(), integer()) -> integer().
round_up_to(X, Step) ->
    case Step =< 0 of
        true ->
            X;

        false ->
            (case Step of
                0 -> 0;
                Gleam@denominator -> ((X + Step) - 1) div Gleam@denominator
            end) * Step
    end.

-file("src/lukas.gleam", 114).
-spec append(list(YH), list(YH)) -> list(YH).
append(A, B) ->
    case A of
        [] ->
            B;

        [X | Xs] ->
            [X | append(Xs, B)]
    end.

-file("src/lukas.gleam", 158).
-spec build_chunks(integer(), integer(), integer()) -> list({integer(),
    integer()}).
build_chunks(Lo, Hi, Step) ->
    case Lo > Hi of
        true ->
            [];

        false ->
            End_ = gleam@int:min((Lo + Step) - 1, Hi),
            [{Lo, End_} | build_chunks(End_ + 1, Hi, Step)]
    end.

-file("src/lukas.gleam", 154).
-spec make_chunks(integer(), integer()) -> list({integer(), integer()}).
make_chunks(N, Size) ->
    build_chunks(1, N, Size).

-file("src/lukas.gleam", 169).
-spec choose_chunk(integer(), integer()) -> integer().
choose_chunk(N, Workers) ->
    Target_chunks = Workers + 2,
    Base = ceil_div(N, Target_chunks),
    Rounded = round_up_to(Base, 500),
    case Rounded < 1 of
        true ->
            1;

        false ->
            Rounded
    end.

-file("src/lukas.gleam", 180).
-spec default_workers() -> integer().
default_workers() ->
    Sched = erlang:system_info(
        erlang:binary_to_atom(<<"schedulers_online"/utf8>>)
    ),
    Cores = case Sched > 0 of
        true ->
            Sched;

        false ->
            erlang:system_info(
                erlang:binary_to_atom(<<"logical_processors"/utf8>>)
            )
    end,
    case Cores > 0 of
        true ->
            Cores;

        false ->
            8
    end.

-file("src/lukas.gleam", 249).
-spec notify(list(gleam@erlang@process:subject(nil))) -> nil.
notify(Waiters) ->
    gleam@list:each(Waiters, fun(W) -> gleam@erlang@process:send(W, nil) end).

-file("src/lukas.gleam", 253).
-spec emit_output(boss_state()) -> nil.
emit_output(St) ->
    Sorted = gleam@list:sort(erlang:element(7, St), fun gleam@int:compare/2),
    case Sorted of
        [] ->
            gleam_stdlib:println(<<"No solution found"/utf8>>);

        _ ->
            gleam@list:each(
                Sorted,
                fun(S) -> gleam_stdlib:println(erlang:integer_to_binary(S)) end
            )
    end,
    Wall_clock = erlang:binary_to_atom(<<"wall_clock"/utf8>>),
    Runtime = erlang:binary_to_atom(<<"runtime"/utf8>>),
    {_, Real_ms} = erlang:statistics(Wall_clock),
    {_, Cpu_ms} = erlang:statistics(Runtime),
    Real_s = erlang:float(Real_ms) / 1000.0,
    Cpu_s = erlang:float(Cpu_ms) / 1000.0,
    Ratio = case Real_s > +0.0 of
        true ->
            case Real_s of
                +0.0 -> +0.0;
                -0.0 -> -0.0;
                Gleam@denominator -> Cpu_s / Gleam@denominator
            end;

        false ->
            +0.0
    end,
    Eff = case erlang:element(6, St) > 0 of
        true ->
            (case erlang:float(erlang:element(6, St)) of
                +0.0 -> +0.0;
                -0.0 -> -0.0;
                Gleam@denominator@1 -> Ratio / Gleam@denominator@1
            end) * 100.0;

        false ->
            +0.0
    end,
    gleam_stdlib:println(<<""/utf8>>),
    gleam_stdlib:println(<<"=== METRICS (OS style) ==="/utf8>>),
    gleam_stdlib:println(
        <<<<"Real Time: "/utf8, (gleam_stdlib:float_to_string(Real_s))/binary>>/binary,
            " s"/utf8>>
    ),
    gleam_stdlib:println(
        <<<<"CPU Time: "/utf8, (gleam_stdlib:float_to_string(Cpu_s))/binary>>/binary,
            " s"/utf8>>
    ),
    gleam_stdlib:println(
        <<"CPU/Real: "/utf8, (gleam_stdlib:float_to_string(Ratio))/binary>>
    ),
    gleam_stdlib:println(
        <<<<"Efficiency: "/utf8, (gleam_stdlib:float_to_string(Eff))/binary>>/binary,
            "%"/utf8>>
    ),
    gleam_stdlib:println(
        <<"Workers: "/utf8,
            (erlang:integer_to_binary(erlang:element(6, St)))/binary>>
    ),
    gleam_stdlib:println(<<"=========================="/utf8>>).

-file("src/lukas.gleam", 233).
-spec finish_if_done(boss_state()) -> gleam@otp@actor:next(boss_state(), boss_msg()).
finish_if_done(St) ->
    Done = case erlang:element(3, St) of
        [] ->
            (erlang:element(4, St) =:= 0) andalso (erlang:element(5, St) =:= erlang:element(
                6,
                St
            ));

        _ ->
            false
    end,
    case Done of
        true ->
            emit_output(St),
            notify(erlang:element(10, St)),
            gleam@otp@actor:stop();

        false ->
            gleam@otp@actor:continue(St)
    end.

-file("src/lukas.gleam", 196).
-spec boss_handle(boss_state(), boss_msg()) -> gleam@otp@actor:next(boss_state(), boss_msg()).
boss_handle(State, Msg) ->
    case Msg of
        {wait, Reply} ->
            gleam@otp@actor:continue(
                {boss_state,
                    erlang:element(2, State),
                    erlang:element(3, State),
                    erlang:element(4, State),
                    erlang:element(5, State),
                    erlang:element(6, State),
                    erlang:element(7, State),
                    erlang:element(8, State),
                    erlang:element(9, State),
                    [Reply | erlang:element(10, State)]}
            );

        {ask_work, Reply@1} ->
            case erlang:element(3, State) of
                [{Lo, Hi} | Rest] ->
                    gleam@erlang@process:send(Reply@1, {assign, Lo, Hi}),
                    gleam@otp@actor:continue(
                        {boss_state,
                            erlang:element(2, State),
                            Rest,
                            erlang:element(4, State) + 1,
                            erlang:element(5, State),
                            erlang:element(6, State),
                            erlang:element(7, State),
                            erlang:element(8, State),
                            erlang:element(9, State),
                            erlang:element(10, State)}
                    );

                [] ->
                    gleam@erlang@process:send(Reply@1, stop),
                    gleam@otp@actor:continue(State)
            end;

        {task_done, Found, Work_ms} ->
            St1 = {boss_state,
                erlang:element(2, State),
                erlang:element(3, State),
                erlang:element(4, State) - 1,
                erlang:element(5, State),
                erlang:element(6, State),
                append(Found, erlang:element(7, State)),
                erlang:element(8, State) + Work_ms,
                erlang:element(9, State),
                erlang:element(10, State)},
            finish_if_done(St1);

        worker_exited ->
            St1@1 = {boss_state,
                erlang:element(2, State),
                erlang:element(3, State),
                erlang:element(4, State),
                erlang:element(5, State) + 1,
                erlang:element(6, State),
                erlang:element(7, State),
                erlang:element(8, State),
                erlang:element(9, State),
                erlang:element(10, State)},
            finish_if_done(St1@1)
    end.

-file("src/lukas.gleam", 299).
-spec worker_loop(gleam@erlang@process:subject(boss_msg()), integer()) -> nil.
worker_loop(Boss, K) ->
    Task = gleam@otp@actor:call(
        Boss,
        10000,
        fun(Reply) -> {ask_work, Reply} end
    ),
    case Task of
        {assign, Lo, Hi} ->
            T0 = now_ms(),
            Hits = scan_range(Lo, Hi, K),
            T1 = now_ms(),
            gleam@erlang@process:send(Boss, {task_done, Hits, T1 - T0}),
            worker_loop(Boss, K);

        stop ->
            gleam@erlang@process:send(Boss, worker_exited),
            nil
    end.

-file("src/lukas.gleam", 290).
-spec worker_handle(nil, worker_msg()) -> gleam@otp@actor:next(nil, worker_msg()).
worker_handle(_, Msg) ->
    case Msg of
        {boot, Boss, K} ->
            worker_loop(Boss, K),
            gleam@otp@actor:stop()
    end.

-file("src/lukas.gleam", 349).
-spec parse_int(binary()) -> integer().
parse_int(S) ->
    case gleam_stdlib:parse_int(S) of
        {ok, X} ->
            X;

        {error, _} ->
            0
    end.

-file("src/lukas.gleam", 421).
-spec start_workers(
    gleam@erlang@process:subject(boss_msg()),
    integer(),
    integer(),
    integer()
) -> nil.
start_workers(Boss, K, Total, I) ->
    case I >= Total of
        true ->
            nil;

        false ->
            Wsubj@1 = case begin
                _pipe = gleam@otp@actor:new(nil),
                _pipe@1 = gleam@otp@actor:on_message(_pipe, fun worker_handle/2),
                gleam@otp@actor:start(_pipe@1)
            end of
                {ok, {started, _, Wsubj}} -> Wsubj;
                _assert_fail ->
                    erlang:error(#{gleam_error => let_assert,
                                message => <<"Pattern match failed, no pattern matched the value."/utf8>>,
                                file => <<?FILEPATH/utf8>>,
                                module => <<"lukas"/utf8>>,
                                function => <<"start_workers"/utf8>>,
                                line => 430,
                                value => _assert_fail,
                                start => 9446,
                                'end' => 9559,
                                pattern_start => 9457,
                                pattern_end => 9484})
            end,
            gleam@erlang@process:send(Wsubj@1, {boot, Boss, K}),
            start_workers(Boss, K, Total, I + 1)
    end.

-file("src/lukas.gleam", 356).
-spec start(
    integer(),
    integer(),
    gleam@option:option(integer()),
    gleam@option:option(integer())
) -> nil.
start(N, K, W_override, C_override) ->
    case (N > 0) andalso (K > 0) of
        false ->
            gleam_stdlib:println(<<"Error: N and K must be positive"/utf8>>);

        true ->
            Workers = case W_override of
                {some, W} when W > 0 ->
                    W;

                _ ->
                    default_workers()
            end,
            Chunk_size = case C_override of
                {some, C} when C > 0 ->
                    C;

                _ ->
                    choose_chunk(N, Workers)
            end,
            Chunks = make_chunks(N, Chunk_size),
            Total = erlang:length(Chunks),
            Used_workers = gleam@int:min(Workers, gleam@int:max(1, Total)),
            gleam_stdlib:println(
                <<<<<<<<<<"Using workers="/utf8,
                                    (erlang:integer_to_binary(Used_workers))/binary>>/binary,
                                ", chunk="/utf8>>/binary,
                            (erlang:integer_to_binary(Chunk_size))/binary>>/binary,
                        ", chunks="/utf8>>/binary,
                    (erlang:integer_to_binary(Total))/binary>>
            ),
            _ = erlang:statistics(erlang:binary_to_atom(<<"wall_clock"/utf8>>)),
            _ = erlang:statistics(erlang:binary_to_atom(<<"runtime"/utf8>>)),
            Boss_state = {boss_state,
                K,
                Chunks,
                0,
                0,
                Used_workers,
                [],
                0,
                now_ms(),
                []},
            Boss@1 = case begin
                _pipe = gleam@otp@actor:new(Boss_state),
                _pipe@1 = gleam@otp@actor:on_message(_pipe, fun boss_handle/2),
                gleam@otp@actor:start(_pipe@1)
            end of
                {ok, {started, _, Boss}} -> Boss;
                _assert_fail ->
                    erlang:error(#{gleam_error => let_assert,
                                message => <<"Pattern match failed, no pattern matched the value."/utf8>>,
                                file => <<?FILEPATH/utf8>>,
                                module => <<"lukas"/utf8>>,
                                function => <<"start"/utf8>>,
                                line => 408,
                                value => _assert_fail,
                                start => 8982,
                                'end' => 9099,
                                pattern_start => 8993,
                                pattern_end => 9019})
            end,
            start_workers(Boss@1, K, Used_workers, 0),
            _ = gleam@otp@actor:call(
                Boss@1,
                3600000,
                fun(Reply) -> {wait, Reply} end
            ),
            nil
    end.

-file("src/lukas.gleam", 319).
-spec main() -> nil.
main() ->
    Args = erlang:element(4, argv:load()),
    case Args of
        [N_s, K_s] ->
            start(parse_int(N_s), parse_int(K_s), none, none);

        [N_s@1, K_s@1, W_s] ->
            start(
                parse_int(N_s@1),
                parse_int(K_s@1),
                {some, parse_int(W_s)},
                none
            );

        [N_s@2, K_s@2, W_s@1, C_s] ->
            start(
                parse_int(N_s@2),
                parse_int(K_s@2),
                {some, parse_int(W_s@1)},
                {some, parse_int(C_s)}
            );

        _ ->
            gleam_stdlib:println(
                <<"usage: lukas <N> <K> [workers] [chunk]"/utf8>>
            ),
            nil
    end.
