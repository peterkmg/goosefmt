# goosefmt

`goosefmt` is a Goose command-line formatter and linter, implemented in Goose. It uses Goose's
standard `os` module for file access and has no third-party dependencies.

Build and run it with [Goose v2026.6](https://github.com/aardappel/goose/releases/tag/v2026.6).

## Run

Run directly through the Goose compiler:

```sh
goose run src/goosefmt.goose -- format .
goose run src/goosefmt.goose -- lint src/
goose run src/goosefmt.goose -- check .
```

Build a native executable with `goose build src/goosefmt.goose -o ./goosefmt`, then run `./goosefmt`
with the same commands. Running without arguments displays the help output. With no paths, the
current directory is scanned recursively for `.goose` files. `format` writes changes atomically;
`format --check` reports files that would change without writing them. `check` combines format
checking with linting. Pass `-` as the only path to read source from standard input.

The directory scan skips hidden entries, `.git`, `node_modules`, `target`, `build`, `dist`,
`vendor`, and `coverage`.

## Configuration

The CLI reads `.goosefmt.toml` from the current directory when present. Use `--config FILE` to select
another file. The supported settings are:

```toml
[format]
indent_width = 4
max_line_length = 120
final_newline = true
compact_empty_blocks = false
preserve_single_item_blocks = false
inline_struct_literals = false
consistent_branch_braces = false
consistent_if_branch_layout = false
match_arm_blank_lines = 0
break_boolean_operators = "preserve"
bin_pack_parameters = "bin_pack"
bin_pack_parameters_max = 4
bin_pack_arguments = "bin_pack"
bin_pack_arguments_max = 4

[lint]
max_line_length = 120
max_file_lines = 500
max_function_parameters = 6
max_function_returns = 3
max_function_lines = 70

# Individual checks can be disabled.
indentation = true
spacing = true
one_statement_per_line = true
line_length = true
final_newline = true
naming = true
signature_size = true
file_length = true
import_order = true
redundant_condition_parens = true
function_length = true
extern_const_slice = true
const_global_naming = true
reference_bind_push = true
split_compound_assert = true
bounded_control_flow = true
file_summary_only = true
consistent_branch_braces = false
strict_safety = false
```

The linter reports these rules:

- `G001`: indentation
- `G002`–`G004`: binary operator, comma, and colon spacing
- `G005`: multiple statements on one line
- `G006`–`G007`: line length and final newline
- `G008`–`G009`: positional parameter and return-value counts
- `G010`: file length
- `G011`: Goose naming conventions
- `G012`: import placement, grouping, ordering, and duplicates
- `G013`: redundant condition and return parentheses
- `G014`: configurable function length (`max_function_lines`, default 70)
- `G015`: non-const slices in `extern fn` parameters
- `G016`: top-level constant naming
- `G017`: reference bindings from `.push(...)` and `.alloc_ref(...)`
- `G018`: compound assertions
- `G019`: visible loop termination (recursive functions are checked when `strict_safety` is enabled)
- `G020`: only an optional, nonempty `//` file summary on physical line 1 is allowed
- `G021`: require braces on every `match` arm when any arm uses a block (`consistent_branch_braces`, disabled by default)

The formatter sorts imports into package, standard library, and project module groups. It keeps
file-local namespace aliases after the imports and preserves numeric separators and deprecation messages.
It keeps multi-value returns, multi-bindings, and `for` headers on one line, recognizes Goose generic and
prefix-reference syntax, and attaches `else` branches to the preceding closing brace. It treats `trusted`
and `coro` as function modifiers, keeps `yield`/`resume` clauses and `yield e as V` expressions spaced, and
handles `linear` types and `const assert` statements.

The formatter tokenizes Goose comments, strings, raw strings, and nested block comments before
changing whitespace. It expands blocks and statement separators vertically by default, uses
four-space indentation, and preserves literal contents.

Set `compact_empty_blocks = true` to write empty brace pairs as `{}`. Set
`preserve_single_item_blocks = true` to keep a code block with one statement or expression on
one line when it is already written that way. This setting preserves line breaks in multiline
bodies. Set `inline_struct_literals = true` to keep nonempty struct and variant literals on one
line when they fit within `max_line_length` and contain no comments, multiline literals, or
trailing commas. Set `consistent_branch_braces = true` under `[format]` to wrap braceless `match`
arms in `{ ... }` whenever another arm in the same `match` uses a block (single-line arms stay on
one line when `preserve_single_item_blocks = true`). Set `consistent_if_branch_layout = true` to
expand all branches of an `if` / `else if` / `else` chain to multiline whenever any branch in the
chain is multiline, while still allowing chains whose branches are all single-line to stay inline.
All five settings default to `false` and can be enabled independently.

`bin_pack_parameters` and `bin_pack_arguments` control wrapping for function parameter lists and
function call argument lists (default `"bin_pack"`), using `max_line_length` as the line budget
and block-style parentheses (breaking after `(` and placing `)` on its own line when multiline):

- `"bin_pack"` (or `true`): fit on one line if possible; otherwise bin-pack across indented lines
  when the item count is below `bin_pack_parameters_max` / `bin_pack_arguments_max` (default `4`,
  or `0` for no count cutoff), and place one item per line once the count reaches that threshold.
- `"one_per_line"` (or `false`): fit on one line if possible; otherwise place one item per line.
- `"always_one_per_line"`: place every item of a nonempty list on its own line.
- `"preserve"`: preserve existing source line breaks inside the list.

Lists containing comments or multiline brace blocks preserve their source line breaks. Trailing
commas are preserved and keep the list multiline.

Set `break_boolean_operators = "before"` (or `true`) to split boolean `&&` / `||` expressions
that exceed `max_line_length` onto continuation lines with each operator leading the next line,
or `"after"` to keep each operator at the end of the preceding line. The default `"preserve"`
leaves existing line breaks unchanged.

`match_arm_blank_lines` controls blank lines between `match` arms (default `0`, which removes
blank lines between arms while preserving blank lines inside arm bodies). Set it to a positive
integer (`1`–`8`) to enforce that many blank lines between arms, or `"preserve"` to keep
existing source blank lines.

`G014` counts physical lines from the opening body brace through the closing brace, including
comments and blank lines. `G017` is a local, syntax-based warning: it tracks direct pool-result
bindings and subsequent writes or links, respects local shadowing, and excludes recognized
variable-size values. It does not resolve types across modules. `G019` checks for visible exits
or a step counter with an asserted bound; it does not prove that a loop terminates.

`G020` is enabled by default through `file_summary_only`. The summary must precede all code;
leading spaces are allowed, but leading blank lines are not. All other comments are reported,
including trailing comments and block comments, with no exceptions for licenses or tool directives.
Files without comments are allowed. The rule checks placement and nonempty text, not summary accuracy.
Comment markers inside literals are ignored, and formatting continues to preserve comments.

Run `task test` for the Goose regression suite, `task build` to build the executable, and
`./goosefmt check src` to check this repository with its default limits. The regression runner
also accepts source file paths: `goose run src/tests.goose -- path/to/file.goose` verifies
formatting stability and preservation of code tokens outside sorted imports.

## License

goosefmt is licensed under the [Apache License, Version 2.0](LICENSE.md).
