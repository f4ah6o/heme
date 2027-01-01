///|
/// Test-only native CLI runner `heme-test262` directly targeting `f4ah6o/heme/engine`.

///|
fn parse_u64_arg(s : String) -> UInt64? {
  if s.length() == 0 {
    return None
  }
  let mut acc = 0UL
  let max_u64 = 0xffff_ffff_ffff_ffffUL
  for ch in s {
    let cp = ch.to_int()
    if cp < '0'.to_int() || cp > '9'.to_int() {
      return None
    }
    let d = (cp - '0'.to_int()).to_uint64()
    if acc > (max_u64 - d) / 10UL {
      return None
    }
    acc = acc * 10UL + d
  }
  Some(acc)
}

///|
fn json_escape(s : String) -> String {
  let sb = StringBuilder()
  sb.write_char('"')
  for ch in s {
    match ch {
      '"' => sb.write_string("\\\"")
      '\\' => sb.write_string("\\\\")
      '\n' => sb.write_string("\\n")
      '\r' => sb.write_string("\\r")
      '\t' => sb.write_string("\\t")
      _ => {
        let cp = ch.to_int()
        if cp < 0x20 {
          let hex = "0123456789abcdef"
          sb.write_string("\\u00")
          sb.write_char(
            Int::unsafe_to_char(hex.code_unit_at((cp >> 4) & 0xf).to_int()),
          )
          sb.write_char(Int::unsafe_to_char(hex.code_unit_at(cp & 0xf).to_int()))
        } else {
          sb.write_char(ch)
        }
      }
    }
  }
  sb.write_char('"')
  sb.to_string()
}

///|
fn error_kind_str(kind : @engine.JsErrorKind) -> String {
  match kind {
    SyntaxError => "SyntaxError"
    ReferenceError => "ReferenceError"
    TypeError => "TypeError"
    RangeError => "RangeError"
    EvalError => "EvalError"
    URIError => "URIError"
    AggregateError => "AggregateError"
    TimeoutError => "TimeoutError"
    HeapLimitError => "HeapLimitError"
    DisposedError => "DisposedError"
    OwnerThreadError => "OwnerThreadError"
    RuntimeError => "RuntimeError"
  }
}

///|
fn exit_code_for_error(kind : @engine.JsErrorKind) -> Int {
  match kind {
    SyntaxError => 2
    TimeoutError | HeapLimitError => 3
    _ => 1
  }
}

///|
fn print_usage() -> Unit {
  host_write_stdout_line(
    "Usage: heme-test262 [options] [file | -]\n" +
    "Options:\n" +
    "  -e, --eval <code>      Evaluate JavaScript source string\n" +
    "  -p, --print            Print evaluation result to stdout\n" +
    "  --json-result          Emit structured JSON result/error\n" +
    "  --timeout-ms <ms>      Enforce wall-clock execution timeout (ms)\n" +
    "  --budget <ticks>       Enforce deterministic poll/instruction budget\n" +
    "  --heap-limit <bytes>   Enforce JS heap limit in bytes\n" +
    "  --test262              Install minimal Test262 host hooks ($262, print)\n" +
    "  -v, --version          Print version and exit\n" +
    "  -h, --help             Show this help message",
  )
}

///|
fn main {
  let args = host_get_args()
  let mut eval_code : String? = None
  let mut file_path : String? = None
  let mut read_stdin = false
  let mut print_result = false
  let mut json_result = false
  let mut timeout_ms = 0UL
  let mut instruction_budget = 0UL
  let mut heap_limit_bytes = 268_435_456UL
  let mut test262_mode = false
  let mut i = 1
  while i < args.length() {
    let a = args[i]
    if a == "-v" || a == "--version" {
      host_write_stdout_line("heme-test262 " + @engine.engine_version())
      host_exit(0)
      return
    } else if a == "-h" || a == "--help" {
      print_usage()
      host_exit(0)
      return
    } else if a == "-e" || a == "--eval" {
      if read_stdin || file_path is Some(_) || eval_code is Some(_) {
        host_write_stderr_line("heme-test262: conflicting input sources")
        host_exit(64)
        return
      }
      if i + 1 >= args.length() {
        host_write_stderr_line("heme-test262: missing argument for " + a)
        host_exit(64)
        return
      }
      eval_code = Some(args[i + 1])
      i = i + 2
    } else if a == "-p" || a == "--print" {
      print_result = true
      i = i + 1
    } else if a == "--json-result" {
      json_result = true
      i = i + 1
    } else if a == "--test262" {
      test262_mode = true
      i = i + 1
    } else if a == "--timeout-ms" {
      if i + 1 >= args.length() {
        host_write_stderr_line("heme-test262: missing argument for --timeout-ms")
        host_exit(64)
        return
      }
      match parse_u64_arg(args[i + 1]) {
        Some(v) => timeout_ms = v
        None => {
          host_write_stderr_line(
            "heme-test262: invalid --timeout-ms value: " + args[i + 1],
          )
          host_exit(64)
          return
        }
      }
      i = i + 2
    } else if a == "--budget" {
      if i + 1 >= args.length() {
        host_write_stderr_line("heme-test262: missing argument for --budget")
        host_exit(64)
        return
      }
      match parse_u64_arg(args[i + 1]) {
        Some(v) => instruction_budget = v
        None => {
          host_write_stderr_line(
            "heme-test262: invalid --budget value: " + args[i + 1],
          )
          host_exit(64)
          return
        }
      }
      i = i + 2
    } else if a == "--heap-limit" {
      if i + 1 >= args.length() {
        host_write_stderr_line("heme-test262: missing argument for --heap-limit")
        host_exit(64)
        return
      }
      match parse_u64_arg(args[i + 1]) {
        Some(v) => heap_limit_bytes = v
        None => {
          host_write_stderr_line(
            "heme-test262: invalid --heap-limit value: " + args[i + 1],
          )
          host_exit(64)
          return
        }
      }
      i = i + 2
    } else if a == "-" {
      if read_stdin || file_path is Some(_) || eval_code is Some(_) {
        host_write_stderr_line("heme-test262: conflicting input sources")
        host_exit(64)
        return
      }
      read_stdin = true
      i = i + 1
    } else if a.has_prefix("-") {
      host_write_stderr_line("heme-test262: unknown option: " + a)
      host_exit(64)
      return
    } else {
      if read_stdin || file_path is Some(_) || eval_code is Some(_) {
        host_write_stderr_line("heme-test262: conflicting input sources")
        host_exit(64)
        return
      }
      file_path = Some(a)
      i = i + 1
    }
  }

  let (source, filename, default_print) = match eval_code {
    Some(code) => (code, "<eval>", true)
    None =>
      match file_path {
        Some(path) =>
          match host_read_file(path) {
            Ok(content) => (content, path, false)
            Err(msg) => {
              host_write_stderr_line(
                "heme-test262: cannot read '" + path + "': " + msg,
              )
              host_exit(64)
              return
            }
          }
        None => {
          let _ = read_stdin
          (host_read_stdin(), "<stdin>", false)
        }
      }
  }

  if timeout_ms > 0UL {
    @engine.set_clock_provider(Some(host_monotonic_ns))
  } else {
    @engine.set_clock_provider(None)
  }

  let config : @engine.EngineConfig = {
    heap_limit_bytes,
    instruction_budget,
    timeout_ms,
    enable_console: true,
  }
  let engine = @engine.Engine::new(config~)
  let ctx = engine.create_context()
  ctx.set_console_handler(
    Some(fn(level, msg) {
      match level {
        Log | Info => host_write_stdout_line(msg)
        Warn | Error => host_write_stderr_line(msg)
      }
    }),
  )

  if test262_mode {
    let host_prelude = "(function(g){" +
      "g.print=function(x){console.log(String(x));};" +
      "g.$262={" +
      "global:g," +
      "evalScript:function(code){return (0,eval)(code);}," +
      "gc:function(){}," +
      "createRealm:function(){throw new Error('heme-test262 host: $262.createRealm unsupported');}," +
      "detachArrayBuffer:function(){throw new Error('heme-test262 host: $262.detachArrayBuffer unsupported');}" +
      "};" +
      "})(typeof globalThis!=='undefined'?globalThis:this);"
    try {
      ignore(ctx.eval(host_prelude, filename="<test262-host>"))
    } catch {
      @engine.EngineError(err) => {
        host_write_stderr_line(
          "heme-test262: failed to initialize --test262 host hooks: \{err.message}",
        )
        host_exit(1)
      }
    }
  }

  try {
    let val = ctx.eval_and_drain(source, filename~)
    if json_result {
      let payload = ctx.to_json_string(val)
      host_write_stdout_line("{\"ok\":true,\"result\":" + payload + "}")
    } else if print_result || (default_print && val != @engine.JsValue::Undefined) {
      host_write_stdout_line(ctx.format_value(val))
    }
    ctx.dispose()
    host_exit(0)
  } catch {
    @engine.EngineError(err) => {
      let code = exit_code_for_error(err.kind)
      if json_result {
        let body = "{\"ok\":false,\"error\":{\"kind\":" +
          json_escape(error_kind_str(err.kind)) +
          ",\"name\":" +
          json_escape(err.name) +
          ",\"message\":" +
          json_escape(err.message) +
          ",\"filename\":" +
          json_escape(err.filename) +
          ",\"line\":" +
          err.line.to_string() +
          ",\"column\":" +
          err.column.to_string() +
          "}}"
        host_write_stderr_line(body)
      } else {
        let loc = if err.line > 0 {
          err.filename +
          ":" +
          err.line.to_string() +
          ":" +
          err.column.to_string()
        } else {
          err.filename
        }
        host_write_stderr_line(
          error_kind_str(err.kind) +
          ": " +
          err.message +
          " (" +
          loc +
          ")",
        )
      }
      ctx.dispose()
      host_exit(code)
    }
  }
}
