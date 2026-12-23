<br/>
<p align="center">
  <h3 align="center">SaMathCLI</h3>

  <p align="center">
    CLI-wrapper of SaMathGen, a great tool for educational purposes
    <br/>
    <a href="https://github.com/Sadykhzadeh/samathcli/issues">Report Bug</a>
    .
    <a href="https://github.com/Sadykhzadeh/samathcli/issues">Request Feature</a>
  </p>
</p>

![Downloads](https://img.shields.io/github/downloads/Sadykhzadeh/samathcli/total) ![Contributors](https://img.shields.io/github/contributors/Sadykhzadeh/samathcli?color=dark-green) ![Forks](https://img.shields.io/github/forks/Sadykhzadeh/samathcli?style=social) ![Stargazers](https://img.shields.io/github/stars/Sadykhzadeh/samathcli?style=social) ![Issues](https://img.shields.io/github/issues/Sadykhzadeh/samathcli) ![License](https://img.shields.io/github/license/Sadykhzadeh/samathcli) 

## Table Of Contents

* [Usage](#usage)
* [Contributing](#contributing)
* [Authors](#authors)
* [Acknowledgements](#acknowledgements)

## Usage

* Download repo
* run `make` (on the BSDs, `gmake`: the Makefile needs GNU make)
* Start a [SaMathAPI](https://github.com/Sadykhzadeh/samathapi): samath asks it for the questions at `http://localhost:3000/gen?c=true` unless `SAMATH_API_URL` says otherwise, see [Configuration](#configuration)
* That's it! Type `./samath 5` to get five questions

`make clean` removes the binary, the object files and the test program.

### Options

`./samath [options] QUESTIONS`, with the options before or after the number:

| Option | Meaning |
| --- | --- |
| `-t`, `--time SECONDS` | Give each question that long to answer, 1 to 3600. The seconds left count down on the prompt; a question that runs out counts as a mistake and is listed as `(time ran out)`. |
| `-T`, `--total SECONDS` | Give the whole run that many seconds of answering, 1 to 3600, as in `-T 300` for five minutes of answering. The time is counted as `-t` counts it, so the time spent waiting for the server is not used up, and the seconds left count down on the prompt. When it runs out the question on the screen counts as a mistake if it was not answered, the questions not reached are not asked, and the result says `Time is up after 7 of 10 questions`; practice does not run after that. With `-t` as well, each question gets the shorter of the two. |
| `-s`, `--seed NUMBER` | Ask the same questions every time, 0 to 4294967295: a class that runs `./samath -s 2024 10` gets the same ten questions. The seed goes to the API, so it has to be a [SaMathAPI](https://got.az/azer/samathapi) that takes `seed`; an older one ignores it. |
| `-p`, `--practice` | When the run is over and there are mistakes, ask them again, round after round, until each has been put right; the result then says how many rounds it took. `Q` stops the practice, and a run that was stopped does not go on to it. The score above it is still the first attempt. |
| `-l`, `--length N` | Ask for questions of `N` numbers each, 2 to 12. Without it the API picks a length from its own range. |
| `-b`, `--brackets` | Ask for questions with brackets. Without it the API's own setting decides. |
| `-B`, `--no-brackets` | Ask for questions that group nothing in brackets, for a class that has not met them: `12-5-3` rather than `12-(5+3)`. The API only leaves brackets out when asked to; without either option its own setting decides, and a question gets a group wherever the order of working needs one. The brackets round a negative number stay unless `-n` is given too. Of `-b` and `-B`, the one given last counts. |
| `-m`, `--max N` | Keep every number within `N`, 10 to 10000, and every step of working a question out and the answer as well: `-m 20` is for a class that counts within twenty. Without it the API's own limit decides. |
| `-o`, `--operators LIST` | Use only these operators, `add`, `subtract`, `multiply` and `divide` separated by commas, each once: `-o add,subtract` for a class that has not met multiplication yet. Without it a question may use all four. |
| `-r`, `--range LOW-HIGH` | Draw every answer from `LOW` to `HIGH`, the ends included, as in `-r 50-100` for a class that is further on than the 10 to 20 the API gives by default. Whole numbers from 0 to 10000 with at most 100 between them; `-m` bounds it from above, and a range with an answer above `-m` is refused before any question is asked for. Without it the API's own range decides, and an older API ignores it. |
| `-n`, `--no-negatives` | Ask for questions with no number below zero, in the question or on the way to its answer, for a class that has not met negative numbers yet: `-29+47` and `2-5+15` are left out, `20-5-3` is kept. Without it the API's own `negatives` setting decides. |
| `-N`, `--negatives` | Ask for questions that may have negative numbers, for an API that was started with `negatives=false` and so leaves them out unless told. Of `-n` and `-N`, the one given last counts. |
| `-f`, `--feedback` | Say after each answer whether it was right. The next question opens with `✅ Right: 13*1*2/2 = 13` or `❌ Wrong: 1*17*4/4 = 17 (you said 15)`, so the right answer is there while the question is still fresh. Without it nothing is said until the end. |
| `-w`, `--working` | Show under each mistake in the result how it is worked out, the task after each step down to the answer, as `14-3 = 11` or `2+3*4 = 2+12 = 14`. The API sends the working as JSON, so with this option a `c=true` in `SAMATH_API_URL` is left out of the request. An older SaMathAPI sends none, and then nothing is shown. |
| `-P`, `--print` | Print the questions with their answers instead of asking them, for a worksheet or a key: `./samath -P 20 > worksheet.txt`. The time limit, practice, feedback and working do nothing then. |
| `-h`, `--help` | Print the options. |
| `--version` | Print the version and exit. |

Short options can be joined, `-pf` for `-p -f`; one that takes a value goes
last and gets the rest of the word or the next word, so `-pt 30` and `-pt30`
both give a time limit of 30 seconds.

A long option that is not one but is near one is named back: `--practise` is
answered with `Did you mean --practice?`.

`./samath -t 10 20` is twenty questions with ten seconds each,
`./samath -l 6 -b 10` is ten harder ones, and
`./samath -m 20 -o add,subtract -n 10` is ten questions of adding and taking
away within twenty. `./samath -T 300 20` is twenty questions with five minutes
of answering between them, and `./samath -P 20 > worksheet.txt` prints twenty
questions with their answers for a worksheet.
Question `n` of a run is the one the
API gives for `seed + n - 1`, so the questions are the same however they were
fetched. Past 4294967295 the seed wraps to 0, as the API's does, so
`./samath -s 4294967295 3` asks for the seeds 4294967295, 0 and 1. The seed,
the length, brackets, `-m`, `-o`, `-r`, `-n`, `-N` and `-w` are passed on to
the API, which has to be a SaMathAPI that takes them; an older one ignores
them. A combination that no question can be built from is refused by the API,
and the run then says that it answered with an error, and what the API said
about it, as `It said: no task of 8 terms evaluating to an answer from 10 to 20
can be built from / without brackets`.

### Answering

Each question says how far into the run it is, as `3/10`. At a terminal one
key is one answer: `A`, `B`, `C` or `D`, in either case, with no Enter. `Q`
or Ctrl-D stops the run and shows the result so far; any other key, arrow
keys included, is ignored. Ctrl-C does the same, also while the questions are
being fetched, and then ends the run by SIGINT, so a shell sees it was
interrupted (status 130). For a quarter of a second after a question appears
no key answers it, so a key pressed twice does not answer the next question
before it has been seen. When the input is a pipe or a file the same
letters are read from it as they come, which makes a run scriptable:
`printf 'abcd' | ./samath 4`.

A terminal with `TERM=dumb`, as in Emacs's `M-x shell`, cannot clear the
screen or move the cursor, so it is written to the way a pipe is: a blank
line between questions, and a time limit that is shown on the prompt but not
counted down. Keys are still read one at a time.

### The result

When the run ends you get the mistakes, each with the right answer and the
one that was given, and a line with the score and the time:

```
Task 4. 2+3*4	= 14	(you said 20)
Task 9. 18/3-1	= 5	(time ran out)

📊 8 of 10 right (80%), 1 min 12 s, 7.2 s a question
🐢 Slowest: Task 4. 2+3*4 (21 s)
```

The time is the time spent over the questions, from showing one to the key
that answered it; waiting for the server is not counted, nor is a run that was
stopped with SIGTSTP, as a shell's job control does it. The Slowest line
names the question that took longest, but only in a run of three or more where it
took at least two seconds, so it is left out when nothing was slow.

With `-w`, each mistake is followed by a `working:` line that shows how it is
worked out, as described under [Options](#options).

### Printout

`-P` prints each question as `N. task`, then its options: `A)` and `B)` on
one line and `C)` and `D)` on the next, indented by a tab with two tabs between
them, and a blank line after the question. After the last one comes `Answers:`
and the right letter for each question as `1 C   2 A`, ten to a line, so a key
can be checked against the worksheet. A line that would wrap at a terminal
starts a new row of answers instead.

### Exit status

`0` when the run was finished or stopped with `Q`, whatever the score, and for
`--help` and `--version`. `2` when the command line is wrong, including no
number of questions at all. `3` when the server could not be reached, was too
slow, or dropped the connection, and `4` when it answered with an error or with
something that is not questions, whether at the start of the run or part of the
way through. `1` for the other failures: there is no `curl`, the address is not a
URL it can fetch from, there is not the memory to keep the mistakes or to
practise them, standard input cannot be read, as when it is a directory, or the
result cannot be written out, as to a full disk, which `--help` and `--version`
can hit too. A run ended by a signal, Ctrl-C
included, has the status of that signal: 130 for Ctrl-C.

### Requirements

* a POSIX system: it starts `curl` with `fork` and reads single keys with
  `termios`, so it builds on Linux and other Unix-like systems. On Windows,
  run it in WSL; a native build, with MinGW for one, is not supported
* a C11 compiler (`gcc` or `clang`) and GNU `make` (`gmake` on the BSDs)
* `curl` 7.21 or newer on `PATH`, the version that added `--proto-redir`
* a running [SaMathAPI](https://github.com/Sadykhzadeh/samathapi) instance

### Installing

`make install` copies `samath` to `$(PREFIX)/bin`, the manual page to
`$(PREFIX)/share/man/man1` and the bash completion to
`$(PREFIX)/share/bash-completion/completions`, which is `/usr/local` unless
`PREFIX` says otherwise: `make install PREFIX=$HOME/.local` for a single user.
`make uninstall` removes the three again, with the same `PREFIX`. Then
`man samath` shows the page, kept in step with `--help` by `test/docs.sh`.

### Shell completion

`contrib/samath.bash` completes the options, and the operator names after
`-o`. Source it from `~/.bashrc`, or copy it to bash-completion's directory.

### Configuration

| Variable | Default | Meaning |
| --- | --- | --- |
| `SAMATH_API_URL` | `http://localhost:3000/gen?c=true` | Where questions are fetched from, an `http://` or `https://` address; a file or another scheme is refused. The parameters samath passes on, such as `count` and `seed`, are added to its end, and with `-w` any `c` and `working` in it are replaced by `working=true`. `curl` is given the address and does not read its own configuration file (`~/.curlrc`), so nothing in it changes the request. |
| `http_proxy`, `https_proxy`, `all_proxy`, `no_proxy` | none | The proxy `curl` sends the request through, and the hosts it does not use it for. A run behind a proxy that asks an API on the same machine needs `no_proxy=localhost`. When a request that goes through a proxy fails, the run names the variable, as the trouble may be the proxy's. |
| `TERM` | as the terminal sets it | `dumb` writes the output as it is to a pipe, see [Answering](#answering). |

### How questions are fetched

The whole run is asked for in one request, `...&count=20` for twenty
questions and in batches of 100 past that, so a quiz costs one round
trip rather than one per question. Against a server on the same machine, twenty questions
went from 193 ms to 6 ms. A SaMathAPI that does not know `count` sends one
question back, and the run carries on with a request per question, as it
always did. Nothing is written to disk, and questions that are not
in the API's format are ignored. A server that stops answering partway
through ends the run there: the result covers the questions answered so
far, and `samath` exits with status 3 or 4, as at the start of a run.

A request that gets no connection within 4 seconds, or no answer within 10, is
given up on, and one that fails in a way that may pass (a 5xx, a 408 or 429,
a timeout, a dropped connection) is tried once more, a second later, so one
hiccup on a busy server does not end a class's run; a host that is dead still ends it
within about ten seconds, and one that connects but never answers within
about twenty. A refusal such as a 404 is not asked again. A URL that has moved
is followed, up to 5 times, so `http://` works against a server that
sends it on to `https://`. At a terminal a line
says that the questions are being asked for until each batch of them is there.

SaMathAPI asks no question twice in one request, and a longer run does not
either: a question that an earlier batch had is left out, and every batch
after the first is a full 100, so there are enough new ones to go on
with. A question only comes again once a whole batch has nothing new in it,
as when two-number questions run out somewhere past 550. A run with a seed
keeps the questions its seed gives, repeats and all, so that it stays the
same run.

## Development

`make clean check` rebuilds everything with warnings as errors and runs the
tests in `test/`: unit checks of the parser, then the program itself against a
stand-in for `curl`, then (when `python3` is there) on a pseudo-terminal, which
is the only way to see single-key input working, and against a small HTTP
server on this machine with the real `curl`, which shows what a server that
fails does to a run. `test/docs.sh` checks that `--help`, the manual page and
the options table name the same options, and `test/hostile.sh` checks that
hostile command lines and servers that send garbage end every run with the
status of its failure and no sanitizer report or curl message on standard error. No SaMathAPI is
needed. To check for memory errors as
well:

```sh
make clean check CFLAGS='-std=c11 -O1 -g -Wall -Wextra -Wpedantic -Wshadow -Wstrict-prototypes -fsanitize=address,undefined -fno-sanitize-recover=undefined'
```

The last flag makes an undefined behaviour report fail the run; without it
UBSan prints the report and the run still exits 0.

## Contributing

Contributions are what make the open source community such an amazing place to be learn, inspire, and create. Any contributions you make are **greatly appreciated**.
* If you have suggestions for adding or removing projects, feel free to [open an issue](https://github.com/Sadykhzadeh/samathcli/issues/new) to discuss it, or directly create a pull request after you edit the *README.md* file with necessary changes.
* Please make sure you check your spelling and grammar.
* Create individual PR for each suggestion.

### Creating A Pull Request

1. Fork the Project
2. Create your Feature Branch (`git checkout -b feature/AmazingFeature`)
3. Commit your Changes (`git commit -m 'Add some AmazingFeature'`)
4. Push to the Branch (`git push origin feature/AmazingFeature`)
5. Open a Pull Request

## Authors

[Azer Sadykhzadeh](https://github.com/Sadykhzadeh)

## Acknowledgements

* [SaMathAPI](https://github.com/Sadykhzadeh/samathapi)
* [SaMathGen](https://github.com/Sadykhzadeh/samathgen)
