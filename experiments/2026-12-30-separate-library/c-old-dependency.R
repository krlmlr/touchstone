# C. The case of the issue: the packages come from a fixed snapshot, and cli is older than touchstone needs.
source(file.path(Sys.getenv("EXP_DIR"), "common.R"))

path <- repo("snapshot")
heading("Today: pak, with the repository of the snapshot, as setup-r-dependencies does")
dir.create(file.path(work, "lib", "pak-one"), showWarnings = FALSE)
res <- run_r(sprintf("pak::pkg_install('local::%s', lib = '%s', ask = FALSE)", file.path(work, "src", "touchstone"), lib("pak-one")),
  lib("tests"), repos = repos_snapshot)
show(res)

# Not a real installation: only cli is from the snapshot, to see what the minimum version protects.
heading("Today: benchmark of gtable, all packages current, but cli 3.6.0 forced into the one library")
one <- lib("forced-cli")
unlink(one, recursive = TRUE)
dir.create(one)
current <- setdiff(list.files(lib("ci-without-gtable")), "cli")
invisible(file.symlink(
  c(file.path(lib("ci-without-gtable"), current), file.path(lib("shared-snapshot"), "cli")), file.path(one, c(current, "cli"))
))
file <- file.path(work, "cli-version.txt")
res <- run_r(
  c(
    "touchstone::branch_install()",
    sprintf("invisible(touchstone::benchmark_run(x = writeLines(getNamespaceVersion('cli'), %s), n = 1))", deparse(file)),
    "cat('runner: cli', getNamespaceVersion('cli'), '\\n')"
  ),
  one,
  wd = { unlink(file.path(repo("gtable"), "touchstone", c("lib", "records")), recursive = TRUE); repo("gtable") },
  env = refs
)
show(res)
if (file.exists(file)) cat("    worker: cli ", readLines(file), "\n", sep = "")

heading("Today: touchstone from its own library, the snapshot in front of it")
show(run_touchstone("snapshot", c(lib("shared-snapshot"), lib("touchstone")), repos = repos_snapshot))

heading("Today: touchstone from its own library, the snapshot behind it")
res <- run_touchstone("snapshot", c(lib("touchstone"), lib("shared-snapshot")), repos = repos_snapshot)
show(res)

heading("Prototype, one shared library with the snapshot, touchstone in its own")
extra <- c(
  "runner <- c('cli', 'rlang', 'vctrs', 'pillar')",
  "cat('runner:', paste(runner, vapply(runner, getNamespaceVersion, '')), sep = '  ')",
  "ns <- getOption('touchstone.last_result')$namespaces",
  "ns <- ns[!startsWith(ns$path, .Library), ]",
  "cat('\\nworker:\\n'); cat(paste0('  ', ns$package, ' ', ns$version, ' from ', ns$path), sep = '\\n')"
)
res <- run_r(
  c('touchstone::run_script("touchstone/script.R")', extra), lib("touchstone"),
  wd = { unlink(file.path(path, "touchstone", c("lib", "records")), recursive = TRUE); path },
  prototype = TRUE, shared = lib("shared-snapshot"), env = refs, repos = repos_snapshot
)
from <- grep("^runner:", res$out)
if (length(from)) cat(paste0("    ", res$out[from:length(res$out)]), sep = "\n") else show(res, 20)
cat("    exit status: ", res$status, "\n", sep = "")
show_table(path)

heading("Which repositories do the branches need? Contents of the library of a branch, shared library with the snapshot")
for (name in c("snapshot", "current")) {
  unlink(file.path(path, "touchstone", "lib"), recursive = TRUE)
  res <- run_r("touchstone::branch_install()", lib("touchstone"), path, prototype = TRUE, shared = lib("shared-snapshot"), env = refs,
    repos = list(snapshot = repos_snapshot, current = repos_current)[[name]])
  ip <- installed.packages(file.path(path, "touchstone", "lib", "main"), noCache = TRUE)
  cat("- `repos` ", name, ", exit status ", res$status, ": ", paste(ip[, "Package"], ip[, "Version"], collapse = ", "), "\n", sep = "")
}
