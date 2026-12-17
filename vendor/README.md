# vendor

ohmen carries its one dependency, Heddle (the terminal UI library it is
built on), in `vendor/heddle`, so a checkout runs with olang alone: no
shelf, and no Heddle checkout beside it. `olang.toml` names it as a path
dependency and `tools/self_contained.sh` (part of `tools/verify.sh`)
fails if any module comes from anywhere else.

## Where the copy came from

Repository: Heddle, the library's own git repository
Commit: 4ab50ab559e030f3c0bbf12794132978347b1951

It is `index.ol`, `test.ol`, `lib/`, `olang.toml`, `olang.lock` and
`LICENSE` (MIT) at that commit, nothing else. Heddle's tests, docs,
examples and tools are left out.

## Changing it

Don't edit anything under `vendor/` by hand. A fix belongs in Heddle;
then copy the new commit in:

    tools/vendor_heddle.sh <heddle checkout> <commit>

That replaces `vendor/heddle` with the commit's files, updates the commit
here and in `olang.toml`, re-locks, and runs `tools/verify.sh`.
