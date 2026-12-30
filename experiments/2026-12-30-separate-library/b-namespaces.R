# B. How many namespaces are loaded in the measured process before the benchmark loads any, and what does an iteration cost?
source(file.path(Sys.getenv("EXP_DIR"), "common.R"))

path <- repo("pillar")
n <- 20
code <- function(expr, n) c(
  "options(touchstone.skip_install = TRUE)",
  "library(touchstone)",
  "run <- function(...) suppressMessages(touchstone:::benchmark_run_iteration(...))",
  sprintf("seconds <- replicate(%d, system.time(run(dots = list(b = quote(%s)), branch = 'main', block = 1L, n_blocks = 1L))[['elapsed']])", n, expr),
  'cat("seconds", seconds, "\\n")'
)
designs <- list(
  today = list(libs = lib("ci-without-gtable"), prototype = FALSE),
  prototype = list(libs = lib("ci-without-gtable"), prototype = TRUE)
)
for (name in names(designs)) {
  d <- designs[[name]]
  unlink(file.path(path, "touchstone", c("lib", "records")), recursive = TRUE)
  file <- file.path(work, "namespaces.rds")
  res <- run_r(code(sprintf("saveRDS(loadedNamespaces(), %s)", deparse(file)), 1), d$libs, path, d$prototype)
  must(res)
  loaded <- setdiff(readRDS(file), base_pkgs)
  heading(name)
  cat("Namespaces beyond base R in the measured process: ", length(loaded), "\n", sep = "")
  if (length(loaded)) cat(strwrap(paste(sort(loaded), collapse = ", "), 120), sep = "\n")
  # Seconds of a whole iteration with an empty benchmark; the first one also loads packages in the runner.
  res <- run_r(code("NULL", n + 1), d$libs, path, d$prototype) |> must()
  seconds <- as.numeric(strsplit(sub("^seconds ", "", grep("^seconds", res$out, value = TRUE)), " ")[[1]])[-1]
  cat("Seconds for an iteration with an empty benchmark, median (range) of ", n, ": ",
    sprintf("%.2f (%.2f to %.2f)", median(seconds), min(seconds), max(seconds)), "\n", sep = "")
}

# The alternative that keeps callr: a function that uses base R only
heading("callr::r() with a function that uses base R only")
res <- run_r(c(
  "f <- function() list(ns = loadedNamespaces(), search = search())",
  "x <- callr::r(f)",
  sprintf("cat('namespaces:', setdiff(x$ns, %s), '\\n')", paste(deparse(base_pkgs), collapse = "")),
  "cat('attached:', grep('callr', x$search, value = TRUE), '\\n')",
  "cat('seconds:', sprintf('%.2f', median(replicate(20, system.time(callr::r(function() NULL))[['elapsed']]))), '\\n')"
), lib("ci-without-gtable"), path) |> must()
cat(res$out, sep = "\n")
