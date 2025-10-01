import argv
import gleam/erlang/atom
import gleam/erlang/process
import gleam/float
import gleam/int
import gleam/io
import gleam/list
import gleam/option
import gleam/otp/actor

// stasts related to time 

// os:timestamp() -> {MegaSecs, Secs, MicroSecs}
@external(erlang, "os", "timestamp")
fn os_timestamp() -> #(Int, Int, Int)

// erlang:statistics/1 for OS-style metrics
@external(erlang, "erlang", "statistics")
fn statistics(kind: atom.Atom) -> #(Int, Int)

// erlang:system_info/1 to detect core count/schedulers
@external(erlang, "erlang", "system_info")
fn system_info(kind: atom.Atom) -> Int

fn now_ms() -> Int {
  let #(mega, sec, micro) = os_timestamp()
  let micros = mega * 1_000_000 * 1_000_000 + sec * 1_000_000 + micro
  micros / 1000
}

//all math related functions here

fn sumsq_upto(n: Int) -> Int {
  case n <= 0 {
    True -> 0
    False -> n * { n + 1 } * { 2 * n + 1 } / 6
  }
}

fn isqrt(n: Int) -> Int {
  case n {
    0 -> 0
    1 -> 1
    _ -> isqrt_step(n, n)
  }
}

fn isqrt_step(n: Int, x: Int) -> Int {
  let y = { x + n / x } / 2
  case y >= x {
    True -> x
    False -> isqrt_step(n, y)
  }
}

fn is_square(n: Int) -> Bool {
  case n < 0 {
    True -> False
    False -> {
      let r = isqrt(n)
      r * r == n
    }
  }
}

// Sliding window approach (better tc)
fn scan_range(lo: Int, hi: Int, k: Int) -> List(Int) {
  case lo > hi {
    True -> []
    False -> {
      let s0 = sumsq_upto(lo + k - 1) - sumsq_upto(lo - 1)
      scan_loop(lo, hi, k, s0, [])
    }
  }
}

fn scan_loop(
  s: Int,
  hi: Int,
  k: Int,
  window_sum: Int,
  acc: List(Int),
) -> List(Int) {
  case s > hi {
    True -> list.reverse(acc)
    False -> {
      let acc2 = case is_square(window_sum) {
        True -> [s, ..acc]
        False -> acc
      }
      // Next window: replace s^2 with (s+k)^2
      let next_sum = window_sum + { 2 * s * k } + k * k
      scan_loop(s + 1, hi, k, next_sum, acc2)
    }
  }
}

//util funcs here

fn ceil_div(a: Int, b: Int) -> Int {
  case b <= 0 {
    True -> 0
    False -> { a + b - 1 } / b
  }
}

fn round_up_to(x: Int, step: Int) -> Int {
  case step <= 0 {
    True -> x
    False -> { { x + step - 1 } / step } * step
  }
}

fn append(a: List(a), b: List(a)) -> List(a) {
  case a {
    [] -> b
    [x, ..xs] -> [x, ..append(xs, b)]
  }
}

// Messages & states

pub type Task {
  Assign(start: Int, stop: Int)
  Stop
}

pub type BossMsg {
  AskWork(reply: process.Subject(Task))
  TaskDone(found: List(Int), work_ms: Int)
  WorkerExited
  Wait(reply: process.Subject(Nil))
}

pub type WorkerMsg {
  Boot(boss: process.Subject(BossMsg), k: Int)
}

type BossState {
  BossState(
    k: Int,
    queue: List(#(Int, Int)),
    leased: Int,
    finished: Int,
    total_workers: Int,
    results: List(Int),
    busy_ms: Int,
    // kept (not printed in OS metrics)
    t0_ms: Int,
    waiters: List(process.Subject(Nil)),
  )
}

fn make_chunks(n: Int, size: Int) -> List(#(Int, Int)) {
  build_chunks(1, n, size)
}

fn build_chunks(lo: Int, hi: Int, step: Int) -> List(#(Int, Int)) {
  case lo > hi {
    True -> []
    False -> {
      let end_ = int.min(lo + step - 1, hi)
      [#(lo, end_), ..build_chunks(end_ + 1, hi, step)]
    }
  }
}

//  aimig for ≈ (workers + 2) chunks; rounding to nearest 500 for stable computaton
fn choose_chunk(n: Int, workers: Int) -> Int {
  let target_chunks = workers + 2
  let base = ceil_div(n, target_chunks)
  let rounded = round_up_to(base, 500)
  case rounded < 1 {
    True -> 1
    False -> rounded
  }
}

// Auto workers = schedulers_online (fallback to logical_processors, then 8)
fn default_workers() -> Int {
  let sched = system_info(atom.create("schedulers_online"))

  let cores = case sched > 0 {
    True -> sched
    False -> system_info(atom.create("logical_processors"))
  }

  case cores > 0 {
    True -> cores
    False -> 8
  }
}

// ===== Boss actor =====

fn boss_handle(state: BossState, msg: BossMsg) -> actor.Next(BossState, BossMsg) {
  case msg {
    Wait(reply) ->
      actor.continue(BossState(..state, waiters: [reply, ..state.waiters]))

    AskWork(reply) ->
      case state.queue {
        [#(lo, hi), ..rest] -> {
          process.send(reply, Assign(lo, hi))
          actor.continue(
            BossState(..state, queue: rest, leased: state.leased + 1),
          )
        }
        [] -> {
          process.send(reply, Stop)
          actor.continue(state)
        }
      }

    TaskDone(found, work_ms) -> {
      let st1 =
        BossState(
          ..state,
          results: append(found, state.results),
          busy_ms: state.busy_ms + work_ms,
          leased: state.leased - 1,
        )
      finish_if_done(st1)
    }

    WorkerExited -> {
      let st1 = BossState(..state, finished: state.finished + 1)
      finish_if_done(st1)
    }
  }
}

fn finish_if_done(st: BossState) -> actor.Next(BossState, BossMsg) {
  let done = case st.queue {
    [] -> st.leased == 0 && st.finished == st.total_workers
    _ -> False
  }

  case done {
    True -> {
      emit_output(st)
      notify(st.waiters)
      actor.stop()
    }
    False -> actor.continue(st)
  }
}

fn notify(waiters: List(process.Subject(Nil))) {
  list.each(waiters, fn(w) { process.send(w, Nil) })
}

fn emit_output(st: BossState) {
  let sorted = list.sort(st.results, int.compare)
  case sorted {
    [] -> io.println("No solution found")
    _ -> list.each(sorted, fn(s) { io.println(int.to_string(s)) })
  }

  // ---- OS-style metrics ----

  let wall_clock = atom.create("wall_clock")
  let runtime = atom.create("runtime")
  let #(_, real_ms) = statistics(wall_clock)
  let #(_, cpu_ms) = statistics(runtime)

  let real_s = int.to_float(real_ms) /. 1000.0
  let cpu_s = int.to_float(cpu_ms) /. 1000.0
  let ratio = case real_s >. 0.0 {
    True -> cpu_s /. real_s
    False -> 0.0
  }
  let eff = case st.total_workers > 0 {
    True -> { ratio /. int.to_float(st.total_workers) } *. 100.0
    False -> 0.0
  }

  io.println("")
  io.println("=== METRICS (OS style) ===")
  io.println("Real Time: " <> float.to_string(real_s) <> " s")
  io.println("CPU Time: " <> float.to_string(cpu_s) <> " s")
  io.println("CPU/Real: " <> float.to_string(ratio))
  io.println("Efficiency: " <> float.to_string(eff) <> "%")
  io.println("Workers: " <> int.to_string(st.total_workers))
  io.println("==========================")
}

// ===== Worker actor =====

fn worker_handle(_state: Nil, msg: WorkerMsg) -> actor.Next(Nil, WorkerMsg) {
  case msg {
    Boot(boss, k) -> {
      worker_loop(boss, k)
      actor.stop()
    }
  }
}

fn worker_loop(boss: process.Subject(BossMsg), k: Int) {
  let task = actor.call(boss, 10_000, fn(reply) { AskWork(reply) })

  case task {
    Assign(lo, hi) -> {
      let t0 = now_ms()
      let hits = scan_range(lo, hi, k)
      let t1 = now_ms()
      process.send(boss, TaskDone(hits, t1 - t0))
      worker_loop(boss, k)
    }
    Stop -> {
      process.send(boss, WorkerExited)
      Nil
    }
  }
}

// ===== Boot & CLI =====

pub fn main() {
  // CLI: gleam --run <N> <K> [workers] [chunk]
  let args = argv.load().arguments
  case args {
    [n_s, k_s] ->
      start(parse_int(n_s), parse_int(k_s), option.None, option.None)

    [n_s, k_s, w_s] ->
      start(
        parse_int(n_s),
        parse_int(k_s),
        option.Some(parse_int(w_s)),
        option.None,
      )

    [n_s, k_s, w_s, c_s] ->
      start(
        parse_int(n_s),
        parse_int(k_s),
        option.Some(parse_int(w_s)),
        option.Some(parse_int(c_s)),
      )

    _ -> {
      io.println("usage: lukas <N> <K> [workers] [chunk]")
      Nil
    }
  }
}

fn parse_int(s: String) -> Int {
  case int.parse(s) {
    Ok(x) -> x
    Error(_) -> 0
  }
}

fn start(
  n: Int,
  k: Int,
  w_override: option.Option(Int),
  c_override: option.Option(Int),
) {
  case n > 0 && k > 0 {
    False -> {
      io.println("Error: N and K must be positive")
    }
    True -> {
      let workers = case w_override {
        option.Some(w) if w > 0 -> w
        _ -> default_workers()
      }

      let chunk_size = case c_override {
        option.Some(c) if c > 0 -> c
        _ -> choose_chunk(n, workers)
      }

      let chunks = make_chunks(n, chunk_size)
      let total = list.length(chunks)
      let used_workers = int.min(workers, int.max(1, total))

      io.println(
        "Using workers="
        <> int.to_string(used_workers)
        <> ", chunk="
        <> int.to_string(chunk_size)
        <> ", chunks="
        <> int.to_string(total),
      )

      // Reset OS-style counters for this run (call once before work)
      let _ = statistics(atom.create("wall_clock"))
      let _ = statistics(atom.create("runtime"))

      // Build boss
      let boss_state =
        BossState(
          k: k,
          queue: chunks,
          leased: 0,
          finished: 0,
          total_workers: used_workers,
          results: [],
          busy_ms: 0,
          t0_ms: now_ms(),
          waiters: [],
        )

      let assert Ok(actor.Started(_, boss)) =
        actor.new(boss_state) |> actor.on_message(boss_handle) |> actor.start

      // Start workers
      start_workers(boss, k, used_workers, 0)

      // Wait for completion
      let _ = actor.call(boss, 3_600_000, fn(reply) { Wait(reply) })
      Nil
    }
  }
}

fn start_workers(
  boss: process.Subject(BossMsg),
  k: Int,
  total: Int,
  i: Int,
) -> Nil {
  case i >= total {
    True -> Nil
    False -> {
      let assert Ok(actor.Started(_, wsubj)) =
        actor.new(Nil) |> actor.on_message(worker_handle) |> actor.start
      process.send(wsubj, Boot(boss, k))
      start_workers(boss, k, total, i + 1)
    }
  }
}
