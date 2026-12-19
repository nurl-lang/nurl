# chart

Terminal charts: sparklines, horizontal bar charts, histograms and line
plots, as a command that reads numbers and as a library that returns the
chart as a string.

**Status:** experimental. **Requires:** NURL 0.73.0 or later.

## Install

As a program:

```sh
nurlpkg install chart
```

As a library:

```toml
[dependencies]
chart = "^0.1"
```

```nurl
$ `deps/chart/src/chart.nu`
```

No dependencies beyond the standard library; no FFI.

## Example

```text
$ seq 1 20 | chart spark
▁▁▂▂▂▃▃▄▄▄▅▅▅▆▆▇▇▇██

$ printf '%s\n' 'apples 8.5' 'pears 6' 'cherries 2.1' | chart bar -w 30
apples   ██████████████████████████████ 8.5
pears    █████████████████████▏ 6
cherries ███████▍ 2.1
```

```nurl
$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `deps/chart/src/chart.nu`

@ main → i {
    : ( Vec f ) v ( vec_new [f] )
    ( vec_push [f] v 3.0 ) ( vec_push [f] v 7.0 ) ( vec_push [f] v 5.0 )
    : String s ( chart_sparkline v )      // ▁█▅
    ( nurl_print ( string_data s ) ) ( nurl_print `\n` )
    ^ 0
}
```

## CLI

```text
chart [spark|bar|hist|line|plot] [options]
```

The mode defaults to `spark`; `plot` is `line`.

| Mode | Draws |
| --- | --- |
| `spark` | one line of `▁▂▃▄▅▆▇█`, one glyph per number, scaled between the minimum and maximum |
| `bar` | one labelled horizontal bar per input line |
| `hist` | a histogram: the numbers in `--bins` equal-width buckets, one bar per bucket |
| `line` | a line plot on a character grid with the maximum and minimum on the y axis |

Input is read from standard input, or from `--file`. In `spark`, `hist` and
`line` it is a stream of whitespace-separated numbers; tokens that are not
numbers are skipped. In `bar` each line is `<label…> <value>`: the last token
is the value and the rest the label; a line holding only a number is labelled
by its 1-based position.

| Option | Applies to | Meaning |
| --- | --- | --- |
| `-w`, `--width N` | bar, hist, line | width in cells (default 40) |
| `-H`, `--height N` | line | height in rows (default 10) |
| `-b`, `--bins N` | hist | number of buckets (default 10) |
| `-f`, `--file PATH` | all | read from `PATH` instead of standard input |
| `-t`, `--title TEXT` | all | print `TEXT` on a line above the chart |
| `-h`, `--help` | | print the usage |

Exit codes: `0` success (`bar` with empty input draws an empty chart, after
the `--title` line if one is given, and exits `0`); `1` the file cannot be read, or no numbers in the input of another
mode (checked before the mode name, so an unknown mode with no numbers is
also `1`); `2` an unknown mode or option.

## API

| Call | Result |
| --- | --- |
| `( chart_sparkline values )` | `String`: one line of block glyphs |
| `( chart_bars labels values width )` | `String`: one row per value, `<label> <bar> <value>` |
| `( chart_hist values bins width )` | `String`: a binned histogram |
| `( chart_plot values width height )` | `String`: a line plot |
| `( chart_min values )`, `( chart_max values )`, `( chart_sum values )`, `( chart_mean values )` | `f` (0.0 for an empty series) |

`values` is a `( Vec f )`; `labels` is a `( Vec String )` the call only
reads. Widths and heights are in terminal cells. Every renderer returns an
owned `String`.

- In bars and histograms the largest value (or count) fills `width` cells and the rest
  scale linearly, drawn in whole cells plus one eighth-cell block, so 3.5
  cells reads `███▌`.
- The line plot resamples the series to `width` columns, maps each to a row
  (top is the maximum, bottom the minimum) and joins consecutive columns
  vertically. Negative values are drawn.
- A series whose values are all equal draws its sparkline at mid height.
- An empty series gives an empty string.

## Limits

- Bars assume values of 0 or more: a negative value draws an empty bar.
  Histograms bin over the series' minimum to maximum, so negative values
  are counted.
- Label widths are counted in bytes, so labels with multi-byte UTF-8
  characters misalign the bars.
- There are no tests in the package.
