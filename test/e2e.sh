#!/bin/sh
# Runs the samath binary the way a person would, against a stand-in for curl
# (test/fakecurl.sh), and checks what it prints and what it asks the server.
# Needs ./samath built; `make check` does that first.

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

mkdir "$work/bin" "$work/cwd"
cp "$root/test/fakecurl.sh" "$work/bin/curl"
chmod +x "$work/bin/curl"
PATH="$work/bin:$PATH"
export PATH
CURL_LOG="$work/requests"
export CURL_LOG
default_api="http://api.test/gen?c=true"
SAMATH_API_URL=$default_api
export SAMATH_API_URL

# How long standard input stays open after the answers; a question left alone
# can only run out of time while someone might still type.
hold=0
# What samath finds on its PATH, when that is not the same as the rest of this
# script; empty for all of it.
samath_path=
passed=0
failed=0

fail() {
  failed=$((failed + 1))
  echo "FAIL: $name: $1"
}

ok() { passed=$((passed + 1)); }

# run NAME ARGS... : runs samath in an empty directory with $input on stdin,
# leaving stdout in $out, stderr in $err, the exit status in $status and the
# URLs it asked for in $requests.
run() {
  name=$1
  shift
  rm -f "$CURL_LOG" "$CURL_LOG.served" "$CURL_LOG.fds" "$CURL_LOG.flaky"
  : > "$CURL_LOG"
  (cd "$work/cwd" && { printf '%s' "$input"; sleep "$hold"; } | env PATH="${samath_path:-$PATH}" "$root/samath" "$@" > "$work/out" 2> "$work/err")
  status=$?
  out=$(cat "$work/out")
  err=$(cat "$work/err")
  requests=$(wc -l < "$CURL_LOG" | tr -d ' ')
}

# run_at URL NAME ARGS... : the same, against another SAMATH_API_URL.
run_at() {
  SAMATH_API_URL=$1
  shift
  run "$@"
  SAMATH_API_URL=$default_api
}

expect_status() {
  if [ "$status" = "$1" ]; then ok; else fail "exit status $status, wanted $1"; fi
}

expect_requests() {
  if [ "$requests" = "$1" ]; then ok; else fail "$requests requests, wanted $1"; fi
}

expect_out() {
  case "$out" in *"$1"*) ok ;; *) fail "output lacks \"$1\"" ;; esac
}

expect_no_out() {
  case "$out" in *"$1"*) fail "output has \"$1\"" ;; *) ok ;; esac
}

expect_err() {
  case "$err" in *"$1"*) ok ;; *) fail "stderr lacks \"$1\"" ;; esac
}

expect_no_err() {
  case "$err" in *"$1"*) fail "stderr has \"$1\"" ;; *) ok ;; esac
}

expect_url() {
  if grep -qF -- "$1" "$CURL_LOG"; then ok; else fail "no request for $1"; fi
}

# The right letters for the next $1 questions, which are numbered from $2 (0
# unless there is a seed): A B C D A B C D ...
right() {
  i=${2:-0}
  end=$((i + $1))
  while [ "$i" -lt "$end" ]; do
    case $((i % 4)) in 0) echo a ;; 1) echo b ;; 2) echo c ;; 3) echo D ;; esac
    i=$((i + 1))
  done
}

input=$(right 10)
run "a quiz of ten is one request" 10
expect_status 0
expect_requests 1
expect_url "http://api.test/gen?c=true&count=10"
expect_out "Fantastic"
expect_no_out "You have"
if [ -s "$CURL_LOG.fds" ]; then fail "curl inherited a descriptor on /dev/null: $(cat "$CURL_LOG.fds")"; else ok; fi

input=$(right 1)
run "one question is the plain request" 1
expect_status 0
expect_requests 1
if [ "$(cat "$CURL_LOG")" = "http://api.test/gen?c=true" ]; then ok; else fail "asked for $(cat "$CURL_LOG")"; fi
expect_out "Fantastic"

input=$(right 250)
run "more than a hundred questions come in batches of a hundred" 250
expect_status 0
expect_requests 3
if [ "$(grep -c 'count=100$' "$CURL_LOG")" = 3 ]; then ok; else fail "$(cat "$CURL_LOG")"; fi
expect_out "Fantastic"

# questions N : how many questions the run asked, and how many of them differ.
questions() {
  asked=$(printf '%s\n' "$out" | grep -c 'Solve this expression')
  different=$(printf '%s\n' "$out" | grep 'Solve this expression' | sed 's/.*: //' | sort -u | wc -l | tr -d ' ')
}

input=$(right 250 | tr -d '\n')
run_at "http://api.test/few?c=true" "a later batch does not ask a question again" 150
questions
if [ "$asked" = 150 ] && [ "$different" = 150 ]; then ok; else fail "$different different of $asked"; fi
expect_out "$(printf '101/150\t🤔 Solve this expression: 100+1')"
expect_requests 2

input=$(right 250 | tr -d '\n')
run_at "http://api.test/few?c=true" "one question left is asked for with a full batch" 101
expect_out "$(printf '101/101\t🤔 Solve this expression: 100+1')"
expect_url "few?c=true&count=100"
if [ "$(grep -c 'count=100$' "$CURL_LOG")" = 2 ]; then ok; else fail "$(cat "$CURL_LOG")"; fi

input=$(right 250 | tr -d '\n')
run_at "http://api.test/few?c=true" "a server out of new questions repeats them" 250
expect_status 0
questions
if [ "$asked" = 250 ] && [ "$different" = 150 ]; then ok; else fail "$different different of $asked"; fi
expect_out "$(printf '150/250\t🤔 Solve this expression: 149+1')"
expect_requests 3

input=$(right 200 | tr -d '\n')
run_at "http://api.test/few?c=true" "a run with a seed keeps the questions of its seed" -s 0 200
questions
if [ "$asked" = 200 ] && [ "$different" = 150 ]; then ok; else fail "$different different of $asked"; fi
expect_out "$(printf '151/200\t🤔 Solve this expression: 0+1')"
expect_url "count=100&seed=100"
expect_requests 2

input=$(printf 'b\nb\nb\nb\n')
run "wrong answers are listed with the right ones" 4
expect_status 0
expect_out "You have 3 mistakes!"
expect_out "Task 1. 0+1	= 1	(you said 2)"
expect_out "Task 3. 2+1	= 3	(you said 6)"
expect_out "Task 4. 3+1	= 4	(you said 6)"
expect_no_out "Task 2."
expect_out "1 of 4 right (25%)"
expect_out "1/4	🤔 Solve this expression: 0+1"
expect_out "4/4	🤔 Solve this expression: 3+1"

input=$(right 10)
run_at "http://api.test/short?c=true" "a server that sends fewer questions than asked is still asked in batches" 10
expect_status 0
expect_requests 4
expect_out "Fantastic"

input=$(right 10)
run_at "http://api.test/short&lone?c=true" "a batch that comes back with one question is kept" 10
expect_status 0
expect_requests 8
if [ "$(grep -c 'count=100$' "$CURL_LOG")" = 7 ]; then ok; else fail "$(cat "$CURL_LOG")"; fi
expect_out "Fantastic"

input=$(right 3)
FAKE_IGNORE_COUNT=1
export FAKE_IGNORE_COUNT
run "a server that ignores count is asked one question at a time" 3
unset FAKE_IGNORE_COUNT
expect_status 0
expect_requests 3
expect_url "count=3"
expect_out "Fantastic"

input=$(right 3)
run_at "http://api.test/refuse-count?c=true" "a server that refuses count gets plain requests" 3
expect_status 0
expect_requests 4
expect_out "Fantastic"

input=$(right 3)
run_at "http://api.test/flaky?c=true" "one error on a batch is tried again, batching stays on" 3
expect_status 0
expect_requests 2
expect_url "count=3"
expect_out "Fantastic"

input=$(right 3)
run_at "http://api.test/limited?c=true" "a server that is busy once keeps batching" 3
expect_status 0
expect_requests 2
expect_url "count=3"
expect_out "Fantastic"

input=$(right 1)
run_at "http://api.test/flaky?c=true" "one error on a single question is tried again" 1
expect_status 0
expect_requests 2
expect_out "Fantastic"

input=$(right 3)
run_at "http://api.test/hangs-up?c=true" "a dropped connection is tried again" 3
expect_status 0
expect_requests 2
expect_url "count=3"
expect_out "Fantastic"

input=$(right 3)
run_at "http://api.test/send-fails?c=true" "a connection dropped while sending is tried again and named" 3
expect_status 3
expect_requests 2
expect_err "SaMathAPI dropped the connection"
case "$err" in *"could not reach"*) fail "blamed the server being down" ;; *) ok ;; esac

input=$(right 3)
run_at "http://api.test/h2-resets?c=true" "a request an HTTP/2 server gives up on is tried again and named" 3
expect_status 3
expect_requests 2
expect_err "SaMathAPI dropped the connection"
case "$err" in *"could not reach"*) fail "blamed the server being down" ;; *) ok ;; esac

input=$(right 3)
run_at "http://api.test/peer-verify?c=true" "a peer certificate that fails verification is a certificate problem" 3
expect_status 3
expect_requests 1
expect_err "certificate could not be checked"
case "$err" in *"could not reach"*) fail "blamed the server" ;; *) ok ;; esac

input=$(right 3)
run_at "http://api.test/old-curl?c=true" "a curl too old for --proto-redir is said so" 3
expect_status 1
expect_requests 1
expect_err "samath needs curl 7.21 or newer"
case "$err" in *"could not reach"*) fail "blamed the server" ;; *) ok ;; esac

input=$(right 3)
run_at "http://api.test/down?c=true" "an unreachable server is one clear message" 3
expect_status 3
expect_requests 1
expect_err "could not reach SaMathAPI at http://api.test/down?c=true. Is it running"
expect_no_out "Fantastic"

input=$(right 3)
run_at "http://user:secret@api.test/down?c=true" "a user name and password are not shown" 3
expect_status 3
expect_err "could not reach SaMathAPI at http://api.test/down?c=true. Is it running"
case "$err" in *secret*) fail "showed the password of the address" ;; *) ok ;; esac

input=$(right 3)
run_at "user:secret@api.test/down?next=http://x" "a scheme-less address loses its password too" 3
expect_status 3
expect_err "could not reach SaMathAPI at api.test/down?next=http://x. Is it running"
case "$err" in *secret*) fail "showed the password of a scheme-less address" ;; *) ok ;; esac

# curl reads both of these as it reads the address with two slashes.
for slashes in / ///; do
  input=$(right 3)
  run_at "http:${slashes}user:secret@api.test/down" "an address with $slashes after the scheme loses its password" 3
  expect_status 3
  expect_err "could not reach SaMathAPI at http:${slashes}api.test/down. Is it running"
  expect_no_err "secret"
done

input=$(right 2)
run_at "http://api.test/nul?c=true" "a reply with a NUL byte is not read past it" 2
expect_status 4
expect_err "answered, but not with questions"
expect_no_out "Fantastic"

input=$(right 3)
run_at "http://api.test/garbage?c=true" "a reply that is not a question says so" 3
expect_status 4
expect_err "answered, but not with questions"
expect_err "gen?c=true"
case "$err" in *"could not reach"*) fail "said the server was not there" ;; *) ok ;; esac

input=$(right 3)
run_at "http://api.test/garbage" "with -w, a reply that is not a question asks for JSON, not c=true" -w 3
expect_status 4
expect_err "answered, but not with questions"
expect_err "as JSON"
expect_no_err "c=true"

input=$(right 3)
samath_path=$work/cwd
run "a missing curl is said to be missing, not the server" 3
samath_path=
expect_status 1
expect_requests 0
expect_err "need curl"
case "$err" in *"could not reach"*) fail "blamed the server" ;; *) ok ;; esac

input=$(right 3)
# With four file descriptors open, samath has no room for the pipe curl's
# answer comes through, so it cannot start curl: the server is not to blame.
input=$(right 3)
name="a pipe that cannot be made is not blamed on the server"
(cd "$work/cwd" && printf '%s' "$input" | sh -c 'ulimit -n 4; exec "$0" 3' "$root/samath") > "$work/out" 2> "$work/err"
status=$?
out=$(cat "$work/out")
err=$(cat "$work/err")
requests=0
expect_status 1
expect_requests 0
expect_err "could not start curl"
case "$err" in *"could not reach"*) fail "blamed the server" ;; *) ok ;; esac

run_at "http://api.test/timeout?c=true" "a server that is too slow is said to be slow" 3
expect_status 3
expect_requests 2
expect_err "did not answer in time"
case "$err" in *"Is it running"*) fail "said the server was not there" ;; *) ok ;; esac

input=$(right 3)
run_at "http://api.test/broken?c=true" "a server that answers with an error says so" 3
expect_status 4
expect_requests 2
expect_err "answered with an error"
expect_err "It said: the server is broken"
case "$err" in *"could not reach"*) fail "said the server was not there" ;; *) ok ;; esac

input=$(right 100)
run_at "http://api.test/drops-out?c=true" "a server that goes down mid-run" 150
expect_status 3
expect_requests 2
expect_out "SaMathAPI stopped answering after 100 of 150 questions."
expect_out "100 of 100 right (100%)"
expect_no_out "You stopped"
expect_err "could not reach SaMathAPI"

input=$(printf 'b')
FAKE_IGNORE_COUNT=1
export FAKE_IGNORE_COUNT
run_at "http://api.test/drops-out?c=true" "the questions answered so far are kept" -p 4
unset FAKE_IGNORE_COUNT
expect_status 3
expect_out "SaMathAPI stopped answering after 1 of 4 questions."
expect_out "Task 1. 0+1"
expect_out "0 of 1 right (0%)"
expect_no_out "Practice"
expect_err "could not reach SaMathAPI"

input=$(right 1)
run "input that ends early ends the quiz, not the server" 3
expect_status 0
expect_requests 1
expect_out "Fantastic"
case "$err" in *"could not reach"*) fail "blamed the server" ;; *) ok ;; esac

# Standard input closed cannot answer anything: the run stops at once, instead
# of every question running out of time while the input refuses to be read.
name="closed standard input"
(cd "$work/cwd" && "$root/samath" -t 1 2 <&- > "$work/out" 2> "$work/err")
status=$?
out=$(cat "$work/out")
err=$(cat "$work/err")
expect_status 0
expect_out "You stopped after 0 of 2 questions."
expect_no_out "mistake"

# A result that cannot be written out is not a finished run.
if [ -w /dev/full ]; then
  name="result on a full disk"
  (cd "$work/cwd" && "$root/samath" 2 < /dev/null > /dev/full 2> "$work/err")
  status=$?
  err=$(cat "$work/err")
  expect_status 1
  expect_err "could not write the result"
  name="a printout on a full disk stops asking for questions"
  : > "$CURL_LOG"
  (cd "$work/cwd" && "$root/samath" -P 1000 < /dev/null > /dev/full 2> "$work/err")
  status=$?
  err=$(cat "$work/err")
  requests=$(wc -l < "$CURL_LOG" | tr -d ' ')
  expect_status 1
  expect_err "could not write the result"
  if [ "$requests" -eq 1 ]; then ok; else fail "asked the server $requests times"; fi
  for flag in --help --version; do
    name="$flag on a full disk"
    "$root/samath" $flag > /dev/full 2> "$work/err"
    status=$?
    err=$(cat "$work/err")
    expect_status 1
    expect_err "could not write the result"
  done
fi

input=$(printf 'abcD')
run "an answer is one letter, no Enter" 4
expect_status 0
expect_out "Fantastic"
expect_out "4 of 4 right (100%)"

input=$(printf 'x\n 1 ??\n a\n\tb\n')
run "keys that are not answers are ignored" 2
expect_status 0
expect_out "Fantastic"

# Arrow keys end in the letters A to D, which are answers if let through.
input=$(printf 'a\033[Ab\033OB')
run "arrow keys are not answers" 2
expect_status 0
expect_out "Fantastic"

# The Linux console sends F1 to F4 as ESC [ [ A to ESC [ [ D.
input=$(printf 'a\033[[A\033[[Bb\033[[C\033[[D\033[[Ec')
run "function keys on the Linux console are not answers" 3
expect_status 0
expect_out "Fantastic"

input=$(printf 'abq')
run "q stops the quiz and shows the result" 5
expect_status 0
expect_out "You stopped after 2 of 5 questions."
expect_out "2 of 2 right (100%)"
expect_out "Fantastic"

input=$(printf 'a\004')
run "Ctrl-D stops it too" 3
expect_status 0
expect_out "You stopped after 1 of 3 questions."

input=$(printf 'q')
run "stopping at once is not a perfect score" 3
expect_status 0
expect_out "You stopped after 0 of 3 questions."
expect_no_out "Fantastic"
expect_no_out "right ("
expect_no_out "You have"

run "one question stopped at once is one question" 1
expect_status 0
expect_out "You stopped after 0 of 1 question."

name="standard input that is a directory"
(cd "$work/cwd" && "$root/samath" 2 < "$work" > "$work/out" 2> "$work/err")
status=$?
out=$(cat "$work/out")
err=$(cat "$work/err")
expect_status 1
expect_out "I could not read your answers after 0 of 2 questions."
expect_no_out "You stopped"
expect_err "could not read your answers from standard input"

name="standard input that is a directory, with a time limit"
(cd "$work/cwd" && "$root/samath" -t 5 2 < "$work" > "$work/out" 2> "$work/err")
status=$?
out=$(cat "$work/out")
err=$(cat "$work/err")
expect_status 1
expect_err "could not read your answers from standard input"
expect_no_out "You stopped"

input=$(right 5)
run "nothing is left behind in the directory" 5
if [ -z "$(ls -A "$work/cwd")" ]; then ok; else fail "left $(ls -A "$work/cwd")"; fi

input=$(right 1)
run_at "http://api.test/gen?c=true&x='\$(touch pwned)';touch pwned2" "the URL is never read by a shell" 1
if [ ! -e "$work/cwd/pwned" ] && [ ! -e "$work/cwd/pwned2" ]; then ok; else fail "a command in the URL ran"; fi
expect_url "\$(touch pwned)"

input=$(right 1)
run_at "" "an empty SAMATH_API_URL asks the default address" 1
expect_status 0
if [ "$(cat "$CURL_LOG")" = "http://localhost:3000/gen?c=true" ]; then ok; else fail "asked for $(cat "$CURL_LOG")"; fi

input=$(right 3)
run "a time limit that is kept changes nothing" -t 5 3
expect_status 0
expect_out "Fantastic"
run "the limit may come after the number" 3 --time=5
expect_status 0
expect_out "Fantastic"

# The input stays open and says nothing, so the second question runs out.
hold=2
input=$(printf 'a')
run "a question left alone runs out of time" -t 1 2
hold=0
expect_status 0
expect_out "You have 1 mistake!"
expect_out "Task 2. 1+1	= 2	(time ran out)"
expect_no_out "you said"
expect_no_out "Task 1."
expect_out "1 of 2 right (50%)"

# Questions 1 and 2 are answered at once and the third runs out its two
# seconds, so it is the slowest.
hold=3
input=$(printf 'ab')
run "the slowest question is named" -t 2 3
hold=0
expect_status 0
expect_out "2 of 3 right (67%)"
expect_out "Slowest: Task 3. 2+1 (2."

input=$(right 3)
run "a run that went by quickly names none" 3
expect_out "Fantastic"
expect_no_out "Slowest"

input=$(right 3)
run "a run that is quick enough for its whole time is not cut" -T 60 3
expect_status 0
expect_out "Fantastic"
expect_no_out "Time is up"

# The first question is answered at once and the second runs out the whole
# second, so the third is not asked; the run is not practised either.
hold=2
input=$(printf 'a')
run "a run that runs out of its whole time stops there" -p -T 1 3
hold=0
expect_status 0
expect_out "Time is up after 2 of 3 questions."
expect_out "(time ran out)"
expect_no_out "Task 3."
expect_no_out "Practice"
expect_out "1 of 2 right (50%)"
expect_no_out "Fantastic"

hold=2
input=$(printf 'a')
run "a question cut short by the whole run is counted as one that ran out" -t 5 -T 1 3
hold=0
expect_status 0
expect_out "Time is up after 2 of 3 questions."
expect_out "(time ran out)"

hold=2
input=$(printf 'a')
run "running out of the whole time on the last question is not a stop" -T 1 2
hold=0
expect_status 0
expect_out "You have 1 mistake!"
expect_out "(time ran out)"
expect_no_out "Time is up"
expect_no_out "You stopped"

# The only question runs out, so the mistake is listed and practice is skipped.
hold=2
input=
run "running out of the whole time on the last question skips practice" -p -T 1 1
hold=0
expect_status 0
expect_out "(time ran out)"
expect_no_out "Practice"
expect_no_out "Time is up"

run "a printout ignores the whole run's time limit" -P -T 1 3
expect_status 0
expect_out "Answers:"
expect_no_out "Time is up"

# With a seed, question n of the stand-in is seed + n - 1.
input=$(right 3 42)
run "a seed is passed on with the count" -s 42 3
expect_status 0
expect_requests 1
expect_url "http://api.test/gen?c=true&count=3&seed=42"
expect_out "Fantastic"

input=$(right 1 7)
run "one question with a seed is the plain request and the seed" -s 7 1
expect_status 0
if [ "$(cat "$CURL_LOG")" = "http://api.test/gen?c=true&seed=7" ]; then ok; else fail "asked for $(cat "$CURL_LOG")"; fi
expect_out "Fantastic"

input=$(right 250 10)
run "each batch starts where the last one ended" --seed=10 250
expect_status 0
expect_requests 3
expect_url "count=100&seed=10"
expect_url "count=100&seed=110"
expect_url "count=50&seed=210"
expect_out "Fantastic"

input=$(right 150 4294967295)
run "the seed wraps at 32 bits, as the API's does" -s 4294967295 150
expect_status 0
expect_url "count=100&seed=4294967295"
expect_url "count=50&seed=99"
expect_out "Fantastic"

input=$(right 3 5)
FAKE_IGNORE_COUNT=1
export FAKE_IGNORE_COUNT
run "a server that ignores count still gets each question's seed" -s 5 3
unset FAKE_IGNORE_COUNT
expect_status 0
expect_requests 3
expect_url "count=3&seed=5"
expect_url "c=true&seed=6"
expect_url "c=true&seed=7"
expect_out "Fantastic"

input=$(printf 'b')
run "the same seed is the same questions" -s 100 3
first=$(printf '%s\n' "$out" | grep '^Task')
run "the same seed, again" -s 100 3
if [ "$(printf '%s\n' "$out" | grep '^Task')" = "$first" ]; then ok; else fail "two runs differed"; fi
run "another seed" -s 101 3
if [ "$(printf '%s\n' "$out" | grep '^Task')" != "$first" ]; then ok; else fail "two seeds gave one run"; fi

for bad in -s -m -o -r -l -t; do
  input=
  run "$bad with no value is said to need one" 5 "$bad"
  expect_status 2
  expect_requests 0
  expect_err "\"$bad\" needs a value after it"
done

for bad in "-s -1 5" "-s 4294967296 5" "-s many 5"; do
  input=
  # shellcheck disable=SC2086
  run "\"$bad\" is not a seed" $bad
  expect_status 2
  expect_requests 0
  expect_err "seed"
done

input=$(right 3)
run "a length and brackets are passed on with the count" -l 6 -b 3
expect_status 0
expect_requests 1
expect_url "http://api.test/gen?c=true&count=3&length=6&brackets=true"
expect_out "Fantastic"

input=$(right 3)
run "no brackets is passed on as never" -B -l 4 3
expect_status 0
expect_requests 1
expect_url "http://api.test/gen?c=true&count=3&length=4&brackets=never"

input=$(right 3)
run "the later of -b and -B counts" -b --no-brackets 3
expect_url "http://api.test/gen?c=true&count=3&brackets=never"

input=$(right 1)
run "one question asks for its length alone" --length=4 1
expect_status 0
if [ "$(cat "$CURL_LOG")" = "http://api.test/gen?c=true&length=4" ]; then ok; else fail "asked for $(cat "$CURL_LOG")"; fi

input=$(right 2 9)
run "a length goes with a seed" -s 9 -l 3 2
expect_url "http://api.test/gen?c=true&count=2&seed=9&length=3"

input=$(right 3)
FAKE_IGNORE_COUNT=1
export FAKE_IGNORE_COUNT
run "a server that ignores count gets the length every time" -l 5 --brackets 3
unset FAKE_IGNORE_COUNT
expect_status 0
expect_requests 3
if [ "$(grep -c 'length=5&brackets=true' "$CURL_LOG")" = 3 ]; then ok; else fail "$(cat "$CURL_LOG")"; fi

input=$(right 3)
run "no negatives is passed on with the count" -n 3
expect_status 0
expect_requests 1
expect_url "http://api.test/gen?c=true&count=3&negatives=false"
expect_out "Fantastic"

input=$(right 3)
run "short options may be joined" -bn 3
expect_status 0
expect_url "http://api.test/gen?c=true&count=3&brackets=true&negatives=false"
run "a joined option may end in one that takes a value" 3 -fl4
expect_url "http://api.test/gen?c=true&count=3&length=4"

input=$(right 1)
run "one question asks for no negatives alone" --no-negatives 1
if [ "$(cat "$CURL_LOG")" = "http://api.test/gen?c=true&negatives=false" ]; then ok; else fail "asked for $(cat "$CURL_LOG")"; fi

input=$(right 2 4294967295)
run "no negatives goes last, after everything else" -n -b -l 12 -s 4294967295 2
expect_url "http://api.test/gen?c=true&count=2&seed=4294967295&length=12&brackets=true&negatives=false"

input=$(right 3)
FAKE_IGNORE_COUNT=1
export FAKE_IGNORE_COUNT
run "a server that ignores count is asked for no negatives every time" -n 3
unset FAKE_IGNORE_COUNT
expect_requests 3
if [ "$(grep -c 'negatives=false' "$CURL_LOG")" = 3 ]; then ok; else fail "$(cat "$CURL_LOG")"; fi

input=
run "help mentions no negatives" --help
expect_out "--no-negatives"

input=$(right 3)
run "negatives are asked for when the server leaves them out" -N 3
expect_status 0
expect_requests 1
expect_url "http://api.test/gen?c=true&count=3&negatives=true"

input=$(right 3)
run "the later of -n and -N counts" -N --no-negatives 3
expect_url "http://api.test/gen?c=true&count=3&negatives=false"

input=
run "help mentions negatives" --help
expect_out "--negatives"

input=$(right 3)
run "max and operators are passed on with the count" -m 20 -o add,subtract 3
expect_status 0
expect_requests 1
expect_url "http://api.test/gen?c=true&count=3&max=20&operators=add,subtract"

input=$(right 2 7)
run "they go after the brackets and before no negatives" -n -o divide -m 10000 -b -l 5 -s 7 2
expect_url "http://api.test/gen?c=true&count=2&seed=7&length=5&brackets=true&max=10000&operators=divide&negatives=false"

input=$(right 1)
run "one question asks for max and operators alone" --max=15 --operators=multiply,divide 1
if [ "$(cat "$CURL_LOG")" = "http://api.test/gen?c=true&max=15&operators=multiply,divide" ]; then ok; else fail "asked for $(cat "$CURL_LOG")"; fi

input=$(right 3)
FAKE_IGNORE_COUNT=1
export FAKE_IGNORE_COUNT
run "a server that ignores count gets them every time" -m 30 -o add 3
unset FAKE_IGNORE_COUNT
expect_requests 3
if [ "$(grep -c 'max=30&operators=add$' "$CURL_LOG")" = 3 ]; then ok; else fail "$(cat "$CURL_LOG")"; fi

input=
run "all four operators, the longest query there is" -n -b -l 12 -s 4294967295 -m 10000 -o add,subtract,multiply,divide 100
expect_url "http://api.test/gen?c=true&count=100&seed=4294967295&length=12&brackets=true&max=10000&operators=add,subtract,multiply,divide&negatives=false"

input=
run "help mentions no brackets" --help
expect_out "--no-brackets"

input=
run "help mentions max and operators" --help
expect_out "--max"
expect_out "--operators"

for bad in "-m 9 5" "-m 10001 5" "-m big 5"; do
  input=
  # shellcheck disable=SC2086
  run "\"$bad\" is not a largest number" $bad
  expect_status 2
  expect_requests 0
  expect_err "largest number"
done

for bad in "-o plus 5" "-o add,add 5" "-o add, 5"; do
  input=
  # shellcheck disable=SC2086
  run "\"$bad\" is not a list of operators" $bad
  expect_status 2
  expect_requests 0
  expect_err "Operators are some of"
done

for bad in "-r 20-10 5" "-r 0-101 5" "-r 10 5" "-r a-b 5"; do
  input=
  # shellcheck disable=SC2086
  run "\"$bad\" is not an answer range" $bad
  expect_status 2
  expect_requests 0
  expect_err "answer range"
done

input=
run "a range that starts above -m has no question" -m 20 -r 50-100 5
expect_status 2
expect_requests 0
expect_err "Every answer from -r 50-100 is above the largest number, -m 20"

input=
run "a range that ends above -m has answers too big" -m 20 -r 15-30 5
expect_status 2
expect_requests 0
expect_err "-m 20, so -r 15-30 cannot be asked for"

input=$(right 3)
run "an answer range is passed on with the count" -r 50-100 3
expect_status 0
expect_requests 1
expect_url "http://api.test/gen?c=true&count=3&answerMin=50&answerMax=100"

input=$(right 2 7)
run "the range goes after the operators and before no negatives" -n -o add -m 10000 -r 0-100 -l 5 -s 7 2
expect_url "http://api.test/gen?c=true&count=2&seed=7&length=5&max=10000&operators=add&answerMin=0&answerMax=100&negatives=false"

input=$(right 100)
run "the longest query there is still fits" -n -B -l 12 -s 4294967295 -m 10000 -r 9900-10000 -o add,subtract,multiply,divide 100
expect_url "http://api.test/gen?c=true&count=100&seed=4294967295&length=12&brackets=never&max=10000&operators=add,subtract,multiply,divide&answerMin=9900&answerMax=10000&negatives=false"

input=
run "help mentions the answer range" --help
expect_out "--range"

for bad in "-l 1 5" "-l 13 5" "-l hard 5"; do
  input=
  # shellcheck disable=SC2086
  run "\"$bad\" is not a length" $bad
  expect_status 2
  expect_requests 0
  expect_err "2 to 12 numbers"
done

# Questions 1 and 3 are answered wrong, so they come back: the first is wrong
# again, then right, and the third is right at once.
input=$(printf 'b\nb\na\nb\nc\na\n')
run "practice asks the mistakes again until each is right" -p 3
expect_status 0
expect_requests 1
expect_out "You have 2 mistakes!"
expect_out "1 of 3 right (33%)"
expect_out "Practice, round 1: 2 to go"
expect_out "Practice, round 2: 1 to go"
expect_out "$(printf 'round 1: 2 to go\n\n1\t🤔 Solve this expression: 0+1')"
expect_out "Practice: every mistake put right, in 2 rounds."

input=$(printf 'b\nb\na\n')
run "a mistake put right at once is one round" -p 2
expect_out "in 1 round."
expect_no_out "rounds"

input=$(printf 'b\na\nq')
run "q stops the practice with what is left" -p 2
expect_status 0
expect_out "Practice stopped with 2 of 2 still to put right."
expect_no_out "put right, in"
expect_out "0 of 2 right (0%)"

input=$(printf 'bq')
run "a run that was stopped does not go on to practise" -p 3
expect_out "You stopped after 1 of 3 questions."
expect_no_out "Practice"

input=$(right 3)
run "nothing to practise is not mentioned" -p 3
expect_out "Fantastic"
expect_no_out "Practice"

input=$(printf 'b\nb\nb\nb\n')
run "without -p the mistakes are only listed" 4
expect_no_out "Practice"

# Question 1 is answered right, 2 wrong, and 3 and 4 are left to run out;
# each answer is spoken of above the next question.
hold=3
input=$(printf 'ac')
run "feedback says how each answer went" -f -t 1 4
hold=0
expect_status 0
expect_out "$(printf '✅ Right: 0+1 = 1\n\n2/4\t🤔 Solve this expression: 1+1')"
expect_out "$(printf '❌ Wrong: 1+1 = 2 (you said 3)\n\n3/4\t🤔 Solve this expression: 2+1')"
expect_out "$(printf '❌ Wrong: 2+1 = 3 (time ran out)\n\n4/4\t🤔 Solve this expression: 3+1')"
expect_out "You have 3 mistakes!"

input=$(printf 'b\na\n')
run "feedback goes on into the practice" --feedback -p 1
expect_out "$(printf '❌ Wrong: 0+1 = 1 (you said 2)\n\n🔁 Practice, round 1: 1 to go')"
expect_out "Practice: every mistake put right, in 1 round."

input=$(printf 'bb')
run "without -f nothing is said until the end" 2
run "a printout asks for no answer and gives the answers after the questions" -P 3
expect_status 0
expect_requests 1
expect_out "1. 0+1"
expect_out "A) 1		B) 2"
expect_no_out "Answer ("
expect_no_out "Welcome"
expect_out "Answers:
1 A   2 B   3 C"
run "a printout of a seeded run follows the seed" -P -s 40 2
expect_out "2. 41+1"
expect_out "Answers:
1 A   2 B"
run "a printout to a file does not say it is asking" -P 2
expect_no_out "Asking"

run "a printout is laid out as the manual describes" -P 2
expect_status 0
expected=$(printf '1. 0+1\n\tA) 1\t\tB) 2\n\tC) 3\t\tD) 4\n\n2. 1+1\n\tA) 5\t\tB) 2\n\tC) 3\t\tD) 4\n\nAnswers:\n1 A   2 B')
if [ "$out" = "$expected" ]; then ok; else fail "the printout is $out"; fi

run "a printout is the same with a time limit, practice and feedback" -P 3
plain=$out
run "a printout ignores a time limit, practice and feedback" -P -t 5 -p -f 3
expect_status 0
if [ "$out" = "$plain" ]; then ok; else fail "the printout changed: $out"; fi
expect_no_out "left"

run "a printout ignores the time for the whole run" -P -T 1 3
expect_status 0
if [ "$out" = "$plain" ]; then ok; else fail "the printout changed: $out"; fi
expect_no_out "Time is up"
run_at "http://api.test/down?c=true" "a printout says when the server cannot be reached" -P 2
expect_status 3
expect_err "could not reach"
expect_no_out "Wrong:"
expect_no_out "Right:"

# -w asks for JSON, without the c=true of the address, so that the working
# comes back; the questions are the ones a plain run asks.
input=$(printf 'bbb')
run "a run with -w asks for the working as JSON" -w 3
expect_status 0
expect_requests 1
expect_url "http://api.test/gen?count=3&working=true"
expect_no_out "c=true"
expect_out "$(printf '\tworking: 0+1 = 1\n')"
expect_out "$(printf '\tworking: 2+1 = 3\n')"
expect_no_out "working: 1+1"
expect_out "You have 2 mistakes!"
run "the questions of a run with -w are the ones of a seeded run" -s 40 -w 2
expect_url "http://api.test/gen?count=2&seed=40&working=true"
expect_out "$(printf '\tworking: 40+1 = 41\n')"
run_at "http://api.test/gen?c=true&working=true" "the address does not repeat working or c" -w 1
expect_status 0
expect_url "http://api.test/gen?working=true"
expect_no_out "Wrong"
input=$(right 2)
run "a run that gets everything right has no working to show" -w 2
expect_out "Fantastic"
expect_no_out "working:"
input=$(printf 'bb')
run "one question is asked for as an object with -w" -w 1
expect_status 0
expect_url "http://api.test/gen?working=true"
expect_out "$(printf '\tworking: 0+1 = 1\n')"
# Fields the run does not use are skipped, escapes and all, and a working that
# is null or has an escape in it is left out: the questions are still asked.
input=$(printf 'bb')
run_at "http://api.test/oddmsg?c=true" "a field with escapes in it does not cost a question" -w 2
expect_status 0
questions
if [ "$asked" = 2 ]; then ok; else fail "asked $asked questions, wanted 2"; fi
expect_out "$(printf '\tworking: 0+1 = 1\n')"
run_at "http://api.test/oddvoid?c=true" "a working that is null is left out, and the question kept" -w 2
expect_status 0
questions
if [ "$asked" = 2 ]; then ok; else fail "asked $asked questions, wanted 2"; fi
expect_out "You have 1 mistake!"
expect_no_out "working:"
run_at "http://api.test/oddescape?c=true" "a working with an escape in it is left out, and nothing escapes to the terminal" -w 2
expect_status 0
questions
if [ "$asked" = 2 ]; then ok; else fail "asked $asked questions, wanted 2"; fi
expect_no_out "working:"
expect_no_out "$(printf '\033')"

# Without -w a refusal is shown as the server sent it; with it, its message.
run_at "http://api.test/jsonerr?c=true" "without -w a JSON refusal is shown as it came" 1
expect_status 4
expect_err 'It said: {"error":"Too many \"x\" \u001b"}'
run_at "http://api.test/jsonerr?c=true" "with -w a JSON refusal shows its message" -w 1
expect_status 4
expect_err 'It said: Too many "x"'
expect_no_err '{"error"'
run_at "http://api.test/jsonnl?c=true" "with -w a JSON refusal ends its message at an escaped newline" -w 1
expect_status 4
expect_err 'It said: Too many'
expect_no_err 'Too manyquestions'

run "without -w no working is shown and the request is plain" 2
expect_no_out "working"
expect_no_out "working=true"
input=$(printf 'bbbb')
run_at "http://api.test/gen?c=true" "a printout ignores -w" -P -w 2
expect_no_out "working"
expect_no_out "working=true"

run_at "http://api.test/drops-out?c=true" "a printout keeps the questions before a failure" -P 150
expect_status 3
expect_requests 2
expect_out "100. 99+1"
expect_out "99 C   100 D"
expect_no_out "101. "
expect_err "could not reach"

input=
run "help says how to use it" --help
expect_status 0
expect_requests 0
expect_out "usage: samath"
expect_out "--time"
case "$out" in "usage: samath"*) ok ;; *) fail "the help does not start with the usage" ;; esac

for bad in "-t 0 5" "-t 3601 5" "-t soon 5" "-T 0 5" "-T 3601 5" "-T soon 5"; do
  input=
  # shellcheck disable=SC2086
  run "\"$bad\" is not a time limit" $bad
  expect_status 2
  expect_requests 0
  expect_err "time limit"
done

input=
run "an option that does not exist" -x 5
expect_status 2
expect_requests 0
expect_err "do not know the option \"-x\""

input=
run "a bidi override in an unknown option is shown as a question mark" "--x$(printf '\342\200\256')"
expect_status 2
expect_requests 0
expect_err 'do not know the option "--x?"'
case "$err" in *"$(printf '\342\200\256')"*) fail "showed the bidi override" ;; *) ok ;; esac

input=
run "an Arabic letter mark in an unknown option is shown as a question mark" "--x$(printf '\330\234')"
expect_status 2
expect_requests 0
expect_err 'do not know the option "--x?"'
case "$err" in *"$(printf '\330\234')"*) fail "showed the Arabic letter mark" ;; *) ok ;; esac

input=
run "--version prints the version and exits 0" --version
expect_status 0
expect_requests 0
expect_out "samath 1."
run "help mentions the version" --help
expect_out "--version"

run "a misspelt long option names the one meant" --practise 5
expect_status 2
expect_requests 0
expect_err "Did you mean --practice?"
run "a flag given a value says it takes none" --practice=yes 5
expect_status 2
expect_requests 0
expect_err "\"--practice=yes\" does not take a value"
case "$err" in *"Did you mean"*) fail "suggested an option for a flag given a value" ;; *) ok ;; esac
run "a short option that does not exist is not guessed at" -x 5
case "$err" in *"Did you mean"*) fail "guessed at a short option" ;; *) ok ;; esac
if [ -z "$out" ]; then ok; else fail "said hello to a wrong command line"; fi

run "two numbers of questions" 5 6
expect_status 2
expect_requests 0
expect_err "\"6\" is a second one"

input=
run "no arguments is a mistake with a hint"
expect_status 2
expect_requests 0
expect_err "provide me a number"
expect_err "samath --help"
if [ -z "$out" ]; then ok; else fail "said hello to a wrong command line"; fi

for bad in 0 -3 abc 2.5 ""; do
  input=
  run "\"$bad\" is not a number of questions" "$bad"
  expect_status 2
  expect_requests 0
  expect_err "whole number"
done

input=
run "a count past the largest is named with its limit" 2147483648
expect_status 2
expect_requests 0
expect_err "a whole number from 1 to 2147483647, not \"2147483648\""

# Standard output and error going to one file, as a log does: the welcome is
# written before the failure it comes before.
name="welcome before a failure in one file"
(cd "$work/cwd" && SAMATH_API_URL=http://api.test/down?c=true "$root/samath" 2 > "$work/both" 2>&1)
first=$(head -n 1 "$work/both")
case "$first" in *Welcome*) ok ;; *) fail "the first line is \"$first\"" ;; esac

run "help names the default address" --help
expect_status 0
expect_out "The default is http://localhost:3000/gen?c=true."

# What the completion script offers for the words given, the last of them
# being the one completed.
complete_words() {
  bash -c '. "$1"; shift; COMP_WORDS=(samath "$@"); COMP_CWORD=$#; _samath; echo "${COMPREPLY[*]}"' _ "$root/contrib/samath.bash" "$@"
}

# The completion script offers every long option the help lists, and the
# names of operators after -o.
if command -v bash >/dev/null 2>&1; then
  input=
  run "help for the completion check" --help
  for option in $(printf '%s\n' "$out" | grep -o -e '--[a-z-]*' | sort -u); do
    case "$(complete_words "$option")" in
      *"$option"*) ok ;;
      *) name="completion"; fail "$option is not completed" ;;
    esac
  done
  operators=$(complete_words -o add,su)
  if [ "$operators" = "add,subtract" ]; then ok; else name="completion"; fail "-o add,su completed to \"$operators\""; fi
  # After --operators= the words are split at the equals sign, as bash splits them.
  operators=$(complete_words --operators = add,su)
  if [ "$operators" = "add,subtract" ]; then ok; else name="completion"; fail "--operators=add,su completed to \"$operators\""; fi
  operators=$(complete_words --operators =)
  if [ "$operators" = "add subtract multiply divide" ]; then ok; else name="completion"; fail "--operators= completed to \"$operators\""; fi
  # Each name is given once, so one already in the list is not offered again.
  operators=$(complete_words -o add,)
  if [ "$operators" = "add,subtract add,multiply add,divide" ]; then ok; else name="completion"; fail "-o add, completed to \"$operators\""; fi
  operators=$(complete_words -oadd,su)
  if [ "$operators" = "-oadd,subtract" ]; then ok; else name="completion"; fail "-oadd,su completed to \"$operators\""; fi
  operators=$(complete_words -oadd,)
  if [ "$operators" = "-oadd,subtract -oadd,multiply -oadd,divide" ]; then ok; else name="completion"; fail "-oadd, completed to \"$operators\""; fi
  # The same after switches joined to the -o, and no option is offered where
  # the value of a joined -t goes.
  operators=$(complete_words -po add,su)
  if [ "$operators" = "add,subtract" ]; then ok; else name="completion"; fail "-po add,su completed to \"$operators\""; fi
  operators=$(complete_words -pfoadd,su)
  if [ "$operators" = "-pfoadd,subtract" ]; then ok; else name="completion"; fail "-pfoadd,su completed to \"$operators\""; fi
  offered=$(complete_words -pt -)
  if [ -z "$offered" ]; then ok; else name="completion"; fail "the value of -pt completed to \"$offered\""; fi
fi

echo "$passed checks passed, $failed failed"
[ "$failed" = 0 ]
