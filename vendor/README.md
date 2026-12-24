# vendor

ohmen carries Heddle, the terminal UI library it is built on, in
`vendor/heddle`. `olang.toml` names it as a path dependency. The other
dependencies, orm, codec, fetch and mcp, come from
https://github.com/open-lang at the commits in `olang.lock`, and
`otc install` fetches them. `tools/self_contained.sh`
(part of `tools/verify.sh`) fails if any module comes from anywhere else.

## Where the copy came from

Repository: Heddle, the library's own git repository (the 0.2.0 release)
Commit: 83a644a18d3f13f7ab29211de38bf035ff370e2b

It is `index.ol`, `test.ol`, `lib/`, `olang.toml`, `olang.lock` and
`LICENSE` (MIT) at that commit, nothing else. Heddle's tests, docs,
examples and tools are left out.

## Changing it

Don't edit anything under `vendor/` by hand. A fix belongs in Heddle;
then copy the new commit in:

    tools/vendor_heddle.sh <heddle checkout> <commit>

That replaces `vendor/heddle` with the commit's files, updates the commit
here and in `olang.toml`, re-locks, and runs `tools/verify.sh`.
