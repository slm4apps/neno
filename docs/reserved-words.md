# Reserved words

These words belong to the language, so a program cannot use one as the name of a table, a field or a held value. They are fine inside quoted text and as keys of the JSON a program reads or writes.

If you need one of them as a name, pick a close word instead: `link_path` or `target` for `path`, `amount` for `number`, `content` for `body`. The compiler and `neno lint` read this same list.

This list is the same everywhere it appears (this page, the language guide, the reference, the model paper and the linter): all copies are written from the grammar by one tool, and the release checks fail when any copy differs.

<!-- reserved-words:begin -->
<!-- generated from the `reserved` line of lang/grammar by tools/docs/reserved_words.neno; do not edit by hand -->
78 reserved words. None of them can be the name of a table, a field or a held value; inside a quoted string, or as a key of the JSON a program reads or writes, they are ordinary text.

- `a`, `address`, `all`, `among`, `an`, `and`, `argument`, `as`, `at`
- `background`, `bearer`, `bits`, `body`, `buffer`, `byte`, `bytes`
- `caller`, `connection`, `contains`, `current`
- `defaulting`, `descending`
- `each`, `empty`, `error`, `everything`
- `false`, `field`, `file`, `files`, `first`, `followed`, `for`, `from`
- `have`, `header`
- `if`, `in`, `is`, `it`
- `kept`
- `least`, `length`, `less`
- `matches`, `memory`, `missing`, `more`, `most`, `must`
- `new`, `none`, `not`, `number`
- `of`, `or`, `otherwise`
- `part`, `path`, `position`, `program`
- `query`
- `repeat`
- `setting`, `stack`, `starts`, `system`
- `than`, `the`, `there`, `time`, `to`, `token`, `true`
- `unique`
- `while`, `whose`, `with`
<!-- reserved-words:end -->
