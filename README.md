# ohmen

A full-screen terminal app on Heddle: core/ and tui/.

```bash
olang main.ol      # run it
olang test             # run the tests
olang check .          # check the whole project
```

## Layout

```text
ohmen/
  olang.toml
  main.ol
  core/model.ol
  tui/app.ol
  tests/model_test.ol
  tools/verify.sh
  README.md
```

The project is layered: `core/` holds the model and its rules as pure functions (no I/O, nothing from the window), the window's code sits beside it, and `main.ol` only starts the program. Tests of `core/` need no window.
