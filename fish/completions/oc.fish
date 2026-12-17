# `oc` is an alias for opencode. This file shadows fish's bundled oc.fish, which
# targets the OpenShift CLI and sources the output of `oc completion fish`.
# opencode answers that with help text, and fish runs it as code: the usage line
# `<subcommand> [flags] [<directory>]` creates files named `[flags]` and `]`.
complete -c oc -w opencode
