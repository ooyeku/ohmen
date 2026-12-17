# vendor

ohmen carries its one dependency, Heddle (the terminal UI library it is
built on), in `vendor/heddle`, so a checkout runs with olang alone: no
shelf, and no Heddle checkout beside it. `olang.toml` names it as a path
dependency and `tools/self_contained.sh` (part of `tools/verify.sh`)
fails if any module comes from anywhere else.

## Where the copy came from

Repository: Heddle, the library's own git repository
Commit: 47f005cb536a2bf18db13a77721dca4ed2f96bf5

It is `index.ol`, `test.ol`, `lib/`, `olang.toml` and `olang.lock` at that
commit, nothing else. Heddle's tests, docs, examples and tools are left
out.

`vendor/heddle/LICENSE` (MIT, the same as ohmen's) is the one file that
isn't from that commit: Heddle's repository has no license file yet.
When the commit copied in has one, the refresh uses it instead.

## Changing it

Don't edit anything under `vendor/` by hand. A fix belongs in Heddle;
then copy the new commit in:

    tools/vendor_heddle.sh <heddle checkout> <commit>

That replaces `vendor/heddle` with the commit's files, updates the commit
here and in `olang.toml`, re-locks, and runs `tools/verify.sh`.
