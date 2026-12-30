# A. Which packages can touchstone not benchmark today, and how does it fail?
source(file.path(Sys.getenv("EXP_DIR"), "common.R"))

for (pkg in c("pillar", "cli")) {
  heading("Benchmark of ", pkg, ", global installation present")
  show(run_touchstone(pkg, lib(paste0("ci-with-", pkg))))
  heading("Benchmark of ", pkg, ", global installation removed, as the action does")
  show(run_touchstone(pkg, lib(paste0("ci-without-", pkg))))
}

heading("Benchmark of gtable, which only the analysis needs, global installation removed")
show(run_touchstone("gtable", lib("ci-without-gtable")), 2)
show_table(repo("gtable"))

# Every package of the tree in turn: missing in the library of touchstone, as after `Remove global installation`,
# and present in the libraries of both branches. Building 49 packages twice would take too long,
# so branch_install() is told to skip the installation, and the rest of the script runs as usual.
heading("Every package of the dependency tree, global installation removed")
tree <- readLines(file.path(work, "tree.txt"))
all <- rownames(installed.packages(lib("touchstone")))
check <- function(pkg) {
  path <- each_repo(pkg)
  partial <- file.path(dirname(path), "lib")
  dir.create(partial)
  keep <- setdiff(all, pkg)
  file.symlink(file.path(lib("touchstone"), keep), file.path(partial, keep))
  res <- run_r('touchstone::run_script("touchstone/script.R")', partial, wd = path, env = refs)
  if (res$status == 0) return("")
  sub("^!? *", "", c(grep("no package called", res$out, value = TRUE), grep("^!|^Error", res$out, value = TRUE))[[1]])
}
res <- unlist(in_parallel(tree, check, "all"))
cat("Packages in the tree: ", length(tree), "\n\n", sep = "")
say("The run fails", tree[nzchar(res)])
say("The run succeeds", tree[!nzchar(res)])
cat("First error of each failure:\n\n")
cat(paste0("- ", tree, ": ", res)[nzchar(res)], sep = "\n")

# The one package that the skipped step needs itself
heading("Benchmark of remotes with a real installation, global installation removed")
partial <- file.path(work, "each", "remotes", "lib")
path <- file.path(work, "each", "remotes", "remotes")
script <- readLines(file.path(path, "touchstone", "script.R"))[-1]
writeLines(script, file.path(path, "touchstone", "script.R"))
show(run_touchstone("remotes", partial, path = path))
