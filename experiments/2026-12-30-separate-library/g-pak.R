# G. Can the action fill two libraries from two repository settings? What does pak do with `lib`?
source(file.path(Sys.getenv("EXP_DIR"), "common.R"))

packages <- function(path) {
  ip <- installed.packages(path, noCache = TRUE)
  ip <- ip[ip[, "Package"] != "_cache", , drop = FALSE]
  cat("    ", length(rownames(ip)), " packages: ", paste(ip[, "Package"], ip[, "Version"], collapse = ", "), "\n", sep = "")
}
target <- function(name) {
  unlink(lib(name), recursive = TRUE)
  dir.create(lib(name))
  lib(name)
}
# A library with pak alone, last on the path
only_pak <- target("pak-only")
invisible(file.symlink(file.path(lib("tests"), "pak"), only_pak))
pak <- function(call, libs, repos) must(run_r(c("library(pak)", call), c(libs, only_pak), repos = repos))

heading("pkg_install(lib = ), the snapshot: glue and lifecycle into the shared library")
shared <- target("pak-shared")
pak(sprintf("pkg_install(c('glue', 'lifecycle'), lib = '%s', ask = FALSE)", shared), shared, repos_snapshot)
packages(shared)

heading("pkg_install(lib = ), current packages: lifecycle into a second library, the shared one also on the path")
own <- target("pak-own")
pak(sprintf("pkg_install('lifecycle', lib = '%s', ask = FALSE)", own), c(own, shared), repos_current)
packages(own)
cat("The shared library afterwards:\n")
packages(shared)

heading("lockfile_create() and lockfile_install(lib = ), current packages, the shared library first on the path")
own <- target("pak-own")
lock <- tempfile()
pak(sprintf("lockfile_create('lifecycle', '%s', lib = NULL); lockfile_install('%s', lib = '%s')", lock, lock, own), c(shared, own), repos_current)
packages(own)
