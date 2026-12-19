# Testing

A test is a Neno program. Its file name ends in `.test.neno`.

## Write a test

Save this as `sum.test.neno`:

```
use the test plugin

when the program starts
  calculate 2 plus 2 as sum
  do "test.same" with "two plus two", the sum and 4 as x
  do "test.done" as x
```

Each check starts with a name of your choice, so you can find it again when it fails.

| Check | Passes when |
|---|---|
| `do "test.same" with NAME, GOT and WANT as x` | the two values are the same |
| `do "test.not same" with NAME, GOT and OTHER as x` | the two values are different |
| `do "test.missing" with NAME and GOT as x` | there is no value |
| `do "test.true" with NAME and GOT as x` | the value is 1 |

End every test with `do "test.done" as x`. It shows that the test reached its end.

## Run it

```
neno test                    every test in this folder and the folders in it
neno test sum.test.neno      one test
neno test tests --time 10    every test in a folder, at most 10 seconds each
```

A test that passes:

```
ok   sum.test.neno: 1 passed, 0 failed
1 files, 1 passed, 0 failed
```

A check that fails shows both values:

```
FAIL sum.test.neno: 0 passed, 1 failed
       two plus two
         got 3
         want 4
1 files, 0 passed, 1 failed
```

A test also fails when it cannot be built, crashes, runs out of time, stops before `test.done`, or makes no checks.

## Compare the whole output

Without the test plugin, put the output you want in a file beside the test: `sum.expect` for `sum.test.neno`.
Every line must be the same.

## Test a plugin

Put the plugin in a `plugins` folder beside the test, and start the test with two lines:

```
use the test plugin
use the NAME plugin
```

To use another folder, add `--plugins FOLDER` or set `NENO_PLUGINS`. That folder is searched first, then `plugins` beside
the program, then `~/.neno/plugins`.

Then call its phrases and check what they give back.

## Use it in a build

`neno test` ends with 0 when every test passes, 1 when one fails or no tests were found, and 2 when the command is wrong.
