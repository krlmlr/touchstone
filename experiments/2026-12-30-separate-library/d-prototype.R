# D. The benchmarks that fail in A, with the prototype.
source(file.path(Sys.getenv("EXP_DIR"), "common.R"))

report <- function(pkg, name, libs, shared = NULL, env = character()) {
  path <- repo(pkg)
  res <- run_r(
    c(
      'touchstone::run_script("touchstone/script.R")',
      "ns <- getOption('touchstone.last_result')$namespaces",
      "cat('\\nLast iteration, worker:\\n'); ns <- ns[!startsWith(ns$path, .Library), ]",
      "cat(paste0('  ', ns$package, ' ', ns$version, ' from ', dirname(ns$path)), sep = '\\n')"
    ),
    libs,
    wd = { unlink(file.path(path, "touchstone", c("lib", "records", "pr-comment")), recursive = TRUE); path },
    prototype = TRUE, shared = shared, env = c(refs, env)
  )
  if (res$status != 0) return(show(res, 30))
  cat(paste0("    ", res$out[grep("^Last iteration", res$out):length(res$out)]), sep = "\n")
  cat("    exit status: ", res$status, "\n", sep = "")
  show_table(path)
  rec <- records(path, name)
  means <- tapply(rec$elapsed, rec$branch, mean)
  cat("    slow - main: ", ms(means[["slow"]] - means[["main"]]), " ms (50 ms were added)\n", sep = "")
}
for (pkg in c("pillar", "cli")) {
  name <- c(pillar = "pillar", cli = "nchar")[[pkg]]
  heading(pkg, ", first step only (worker and check, installation as today), one library, global installation present")
  report(pkg, name, lib(paste0("ci-with-", pkg)), env = "TOUCHSTONE_FIRST_STEP=true")
  heading(pkg, ", one library as in the action today, global installation present")
  report(pkg, name, lib(paste0("ci-with-", pkg)))
  heading(pkg, ", separate libraries")
  report(pkg, name, lib("touchstone"), lib(paste0("shared-", pkg)))
}

# The check in the worker: a package that is not installed in the library of the branch must not go unnoticed.
heading("pillar, not installed for the branches, global installation present")
path <- repo("pillar")
unlink(file.path(path, "touchstone", "lib"), recursive = TRUE)
script <- c("options(touchstone.skip_install = TRUE)", 'touchstone::run_script("touchstone/script.R")')
show(run_r(script, lib("ci-with-pillar"), path, prototype = TRUE, env = refs), 10)

# As in A, but with the prototype and the whole library of touchstone.
heading("Every package of the dependency tree, one library, global installation present")
tree <- readLines(file.path(work, "tree.txt"))
check <- function(pkg) {
  path <- each_repo(pkg)
  res <- run_r(
    c(
      'touchstone::run_script("touchstone/script.R")',
      "ns <- getOption('touchstone.last_result')$namespaces",
      sprintf("cat('\\nFROM', ns$path[ns$package == '%s'], '\\n')", pkg)
    ),
    lib("touchstone"), path, prototype = TRUE, env = refs
  )
  from <- trimws(sub("^FROM", "", grep("^FROM", res$out, value = TRUE)))
  res$status == 0 && startsWith(from, file.path(path, "touchstone", "lib"))
}
ok <- unlist(in_parallel(tree, check))
say("The run succeeds and the worker loaded the package from the library of the branch", tree[ok])
say("The run fails", tree[!ok])
