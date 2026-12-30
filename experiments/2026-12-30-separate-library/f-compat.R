# F. What else changes for scripts? Every case runs with today's touchstone and with the prototype.
source(file.path(Sys.getenv("EXP_DIR"), "common.R"))

# A toy package, in a directory with a space, with a branch that has a slash
path <- file.path(work, "repo", "toy package")
unlink(path, recursive = TRUE)
dir.create(file.path(path, "R"), recursive = TRUE)
dir.create(file.path(path, "bench"))
writeLines(c("Package: toy", "Version: 1.0", "Title: Toy", "Description: Toy.", "License: MIT", "Author: A", "Maintainer: A <a@example.com>"), file.path(path, "DESCRIPTION"))
writeLines("export(f, version)", file.path(path, "NAMESPACE"))
writeLines(c("version <- function() 'main'", "f <- function(x) g(x)", "g <- function(x) stop('boom {braces}')"), file.path(path, "R", "toy.R"))
writeLines("asset_value <- 1", file.path(path, "bench", "setup.R"))
writeLines("inner <- readLines(path_pinned_asset('bench/setup.R'))", file.path(path, "bench", "bare.R"))
writeLines("inner <- readLines(touchstone::path_pinned_asset('bench/setup.R'))", file.path(path, "bench", "qualified.R"))
writeLines("touchstone", file.path(path, ".gitignore"))
git <- function(...) stopifnot(system2("git", c("-C", shQuote(path), ...), stdout = FALSE, stderr = FALSE) == 0)
git("init", "-b", "main")
git("config", "user.name", "experiment")
git("config", "user.email", "experiment@example.com")
git("add", "-A")
git("commit", "-m", "main")
git("checkout", "-b", "feature/x")
writeLines(sub("main", "feature", readLines(file.path(path, "R", "toy.R"))), file.path(path, "R", "toy.R"))
git("commit", "-a", "-m", "feature")
git("checkout", "main")

one_library <- lib("ci-without-gtable")
env <- c("GITHUB_BASE_REF=main", "GITHUB_HEAD_REF=feature/x", paste0("OUT=", shQuote(file.path(work, "out.txt"))))
prepare <- c(
  "library(touchstone)",
  "out <- Sys.getenv('OUT'); invisible(file.remove(out[file.exists(out)]))",
  "options(touchstone.git_root = getwd())",
  "touchstone:::local_asset_dir('main', 'feature/x', env = globalenv())",
  "run <- function(...) invisible(suppressMessages(benchmark_run(..., branches = 'feature/x', n = 1)))",
  "result <- function() cat('RESULT', if (file.exists(out)) paste(readLines(out), collapse = ', ') else 'nothing written', '\\n')"
)
# `code` ends by writing its finding with result(), or fails.
once <- function(label, code, n, ...) {
  res <- run_r(c(prepare, code), ..., wd = path, env = env)
  found <- sub("^RESULT ", "", grep("^RESULT", res$out, value = TRUE))
  if (length(found)) return(cat("- ", label, ": ", found, "\n", sep = ""))
  cat("- ", label, ":\n", sep = "")
  show(res, n)
}
case <- function(title, code, n = 6, setup = NULL) {
  heading(title)
  once("today", c(setup, code), n, one_library)
  once("prototype", c(setup, code), n, one_library, prototype = TRUE)
}

heading("Installation, directory with a space and branch with a slash")
unlink(file.path(path, "touchstone"), recursive = TRUE)
for (prototype in c(FALSE, TRUE)) {
  unlink(file.path(path, "touchstone"), recursive = TRUE)
  once(if (prototype) "prototype" else "today", c(
    "suppressMessages(branch_install())",
    "cat('RESULT', dir('touchstone/lib', recursive = TRUE, pattern = 'DESCRIPTION'), '\\n')"
  ), 6, one_library, prototype = prototype)
}
case("The benchmark sees the package of the branch", c("run(x = writeLines(toy::version(), !!out))", "result()"))
case("An R process that the benchmark starts sees it too", c(
  "run(x = writeLines(system2(file.path(R.home('bin'), 'Rscript'), c('-e', shQuote('cat(requireNamespace(\\\"toy\\\", quietly = TRUE))')), stdout = TRUE), !!out))", "result()"))

case("Quasiquotation: value, data frame, function", c(
  "d <- data.frame(a = 1:2); f <- function(x) sum(x$a) + !!10",
  "f <- function(x) sum(x$a) + 10",
  "run(x = writeLines(as.character((!!f)(!!d)), !!out))", "result()"))
case("Missing arguments and function definitions in the expression", c(
  "run(x = { m <- matrix(1:4, 2); g <- function(a, b = 2) a + b; writeLines(as.character(g(m[1, ])), !!out) })", "result()"))
case("Local variables of expr_before_benchmark are visible in the benchmark",
  c("run(expr_before_benchmark = { v <- 'visible' }, x = writeLines(v, !!out))", "result()"))
case("Variables of touchstone itself are visible in the benchmark",
  c("run(x = writeLines(paste(c('branch', 'block', 'dir_touchstone')[c(exists('branch'), exists('block'), exists('dir_touchstone'))], collapse = ' '), !!out))", "result()"))
case("Search path in the benchmark", c("run(x = writeLines(setdiff(search(), paste0('package:', c('stats', 'graphics', 'grDevices', 'utils', 'datasets', 'methods', 'base'))), !!out))", "result()"))

case("An option set in the script", c("options(my.option = 'passed on')", "run(x = writeLines(getOption('my.option', 'not passed on'), !!out))", "result()"))
case("An environment variable set in the script", c("Sys.setenv(MY_VAR = 'passed on')", "run(x = writeLines(Sys.getenv('MY_VAR', 'not passed on'), !!out))", "result()"))
writeLines("options(my.profile = 'read')", file.path(path, ".Rprofile"))
case(".Rprofile in the root of the package", c("run(x = writeLines(getOption('my.profile', 'not read'), !!out))", "result()"))
unlink(file.path(path, ".Rprofile"))
case("Records with another option touchstone.dir", c(
  "options(touchstone.dir = file.path(tempdir(), 'other')); dir.create(getOption('touchstone.dir'))",
  "unlink('touchstone/records', recursive = TRUE)",
  "try(run(x = NULL), silent = TRUE)",
  "cat('RESULT record in the chosen directory:', file.exists(file.path(getOption('touchstone.dir'), 'records', 'x')),",
  "  '; in ./touchstone:', file.exists('touchstone/records/x'), '\\n')"
))

case("Error in the benchmark", "run(x = toy::f(1))", 40)
case("Error in expr_before_benchmark", "run(expr_before_benchmark = library(notthere), x = 1)", 14)
case("Warning and output in the benchmark", c("run(x = { warning('a warning'); print('some output'); writeLines('finished', !!out) })", "result()"))
case("Output before an error", "run(x = { print('some output'); stop('boom') })", 25)
case("The process is killed", "run(x = tools::pskill(Sys.getpid(), 9))", 12)
case("The benchmark calls quit()", "run(x = quit())", 12)
heading("Timeout, only with the prototype")
once("prototype", c("options(touchstone.timeout = 2)", "run(x = Sys.sleep(20))"), 8, one_library, prototype = TRUE)

# path_pinned_asset(): three ways to provide it, and how the call may look
heading("path_pinned_asset() in the worker, separate libraries")
forms <- c(
  "path_pinned_asset(), in the expression" = "source(path_pinned_asset('bench/setup.R'))",
  "touchstone::path_pinned_asset(), in the expression" = "source(touchstone::path_pinned_asset('bench/setup.R'))",
  "path_pinned_asset(), in a file that is sourced" = "source(path_pinned_asset('bench/bare.R'))",
  "touchstone::path_pinned_asset(), in a file that is sourced" = "source(path_pinned_asset('bench/qualified.R'))"
)
ways <- c(
  rewrite = "(a) stand-in on the search path, `touchstone::` rewritten in the runner",
  stub = "(a') stub package without dependencies, called touchstone, behind the library of the branch",
  append = "(b) stand-in on the search path, library of touchstone at the end of the library path"
)
for (way in names(ways)) {
  cat(ways[[way]], "\n\n", sep = "")
  for (form in names(forms)) {
    res <- run_r(c(
      prepare, sprintf("options(touchstone.assets = '%s')", way),
      "suppressMessages(pin_assets('bench'))",
      sprintf("run(expr_before_benchmark = { %s }, x = writeLines(as.character(length(setdiff(loadedNamespaces(), c(%s)))), !!out))",
        forms[[form]], paste(deparse(base_pkgs), collapse = "")),
      "result()"
    ), lib("touchstone"), path, prototype = TRUE, shared = lib("shared-cli"), env = env)
    ok <- grep("^RESULT", res$out, value = TRUE)
    fail <- grep("no package called|could not find", res$out, value = TRUE)
    cat("- ", form, ": ", if (length(ok)) paste("works, namespaces loaded:", sub("RESULT ", "", ok)) else paste("fails,", trimws(fail[[1]])), "\n", sep = "")
  }
  cat("\n")
}
heading("path_pinned_asset() today")
for (form in names(forms)) {
  once(form, c("suppressMessages(pin_assets('bench'))", sprintf("run(expr_before_benchmark = { %s }, x = writeLines('works', !!out))", forms[[form]]), "result()"), 3, one_library)
}
heading("(b) with the snapshot in the shared library, where cli is older than touchstone needs")
once("prototype", c("options(touchstone.assets = 'append')", "suppressMessages(pin_assets('bench'))",
  "run(expr_before_benchmark = { library(cli); source(touchstone::path_pinned_asset('bench/setup.R')) }, ",
  "  x = writeLines(vapply(setdiff(loadedNamespaces(), rownames(installed.packages(.Library))), function(p)",
  "    paste(p, getNamespaceVersion(p), basename(dirname(getNamespaceInfo(p, 'path')))), ''), !!out))", "result()"),
  8, lib("touchstone"), prototype = TRUE, shared = lib("shared-snapshot"))

# The benchmarked package in the script itself, outside of benchmark_run()
heading("The script calls the benchmarked package outside of benchmark_run(), separate libraries")
script <- function(pkg, call) {
  file <- tempfile(fileext = ".R")
  writeLines(c("touchstone::branch_install()", call), file)
  c(sprintf("suppressMessages(touchstone::run_script(%s))", deparse(file)))
}
once("toy, not a dependency of touchstone, head branch is feature/x", script("toy", "cat('RESULT toy of branch', toy::version(), '\\n')"), 8,
  lib("touchstone"), prototype = TRUE, shared = lib("shared-cli"))
elsewhere <- function(title, pkg, ...) {
  unlink(file.path(repo(pkg), "touchstone", "lib"), recursive = TRUE)
  res <- run_r(script(pkg, sprintf("cat('RESULT', getNamespaceInfo('%s', 'path'), '\\n')", pkg)), ..., wd = repo(pkg), prototype = TRUE)
  cat("- ", title, ": ", sub("^RESULT ", "", grep("^RESULT", res$out, value = TRUE)), "\n", sep = "")
  from <- grep("^Warning", res$out)
  if (length(from)) cat(paste0("    ", res$out[from[[1]]:min(length(res$out), from[[1]] + 5)]), sep = "\n")
}
elsewhere("pillar, which touchstone loads", "pillar", lib("touchstone"), shared = lib("shared-pillar"), env = refs)
elsewhere("gtable, which touchstone has in its library", "gtable", lib("touchstone"), shared = lib("shared-pillar"), env = refs)

heading("The same with one library, head branch is slow")
elsewhere("pillar, global installation present, first step only", "pillar", lib("ci-with-pillar"), env = c(refs, "TOUCHSTONE_FIRST_STEP=true"))
elsewhere("gtable, global installation present, first step only", "gtable", lib("ci-with-gtable"), env = c(refs, "TOUCHSTONE_FIRST_STEP=true"))
