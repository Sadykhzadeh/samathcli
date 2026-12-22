#!/bin/sh
# Stands in for curl while test/e2e.sh runs: answers the way SaMathAPI does,
# and writes the URL of every request to $CURL_LOG.
#
# Question n reads "<n>+1 <four options> <n+1>", and its answer sits in
# option n mod 4, so the right letters for a run are A B C D A B C D ...
# Without a seed n counts the questions served so far; with seed=S, task i of
# a request is n = S + i, as the real API does.
#
# Like curl without -f, it exits 0 whatever the status, and the body of an
# error is what the server said.
#
# The URL steers it: "down" fails to connect, "garbage" answers with a page
# that is not a question, "broken" answers every request with a 500,
# "timeout" runs out of time, "slow" answers after five seconds, "refuse-count"
# answers 400 to a request with count,
# "flaky" answers its first request with a 500 and the rest normally
# ("limited" with a 429, "hangs-up" by dropping the connection),
# and "drops-out" answers the first request and fails to connect after that.
# "send-fails" fails while sending the request, as curl does when the server
# cuts the connection before it has taken the request.
# "h2-resets" fails as curl does when an HTTP/2 server gives up on the request.
# "peer-verify" exits with 51, as curl before 7.62 does when the server's
# certificate fails verification.
# "old-curl" exits with 2 at once, as curl before 7.21 does for --proto.
# FAKE_IGNORE_COUNT=1 makes it an older server that does not know count and
# sends one question whatever is asked. "short" sends at most three questions
# to a request, as a server does when it has no new ones left to give, and
# "lone" sends one question to every request after the first. "few"
# knows only 150 tasks, n mod 150,
# and starts a request without a seed at half the number served so far, so
# the second request of a run repeats half of the first.

url=
writeout=
while [ $# -gt 0 ]; do
  case "$1" in
    --url) url=$2; shift ;;
    -w) writeout=$2; shift ;;
  esac
  shift
done
echo "$url" >> "$CURL_LOG"
# Descriptors above standard error that are open on /dev/null: curl is not
# meant to inherit any. Standard input and error are /dev/null on purpose.
ls -l /dev/fd/ | awk '$NF == "/dev/null" && $(NF - 2) > 2' > "$CURL_LOG.fds"

# Ends the way curl does: with -w, the HTTP status is printed after whatever
# was sent, 000 when there was no answer.
finish() {
  if [ -n "$writeout" ]; then printf '%s' "$1"; fi
  exit "$2"
}

case "$url" in
  *slow*) sleep 5 ;;
esac

case "$url" in
  *down*)
    echo "curl: (7) Failed to connect" >&2
    finish 000 7
    ;;
  *send-fails*)
    echo "curl: (55) Send failure: Connection reset by peer" >&2
    finish 000 55
    ;;
  *h2-resets*)
    echo "curl: (92) HTTP/2 stream 1 was not closed cleanly: INTERNAL_ERROR (err 2)" >&2
    finish 000 92
    ;;
  *peer-verify*)
    echo "curl: (51) SSL: no alternative certificate subject name matches target host name" >&2
    finish 000 51
    ;;
  *old-curl*)
    echo "curl: option --proto-redir: is unknown" >&2
    exit 2
    ;;
  *garbage*)
    echo "<html><body>502 Bad Gateway</body></html>"
    finish 200 0
    ;;
  *nul*)
    printf '1+1 2,3,4,5 2\n2+2 4,5,6,7 4\000\n3+3 9,8,7,6 6\n'
    finish 200 0
    ;;
  *timeout*)
    echo "curl: (28) Operation timed out after 10001 milliseconds" >&2
    finish 000 28
    ;;
  *broken*)
    echo "the server is broken"
    finish 500 0
    ;;
  *refuse-count*count=*)
    echo "count is not a thing here"
    finish 400 0
    ;;
  *jsonerr*)
    printf '%s\n' '{"error":"Too many \"x\" \u001b"}'
    finish 400 0
    ;;
  *jsonnl*)
    printf '%s\n' '{"error":"Too many\nquestions"}'
    finish 400 0
    ;;
  *flaky*|*limited*|*hangs-up*)
    if [ ! -f "$CURL_LOG.flaky" ]; then
      : > "$CURL_LOG.flaky"
      case "$url" in
        *limited*) echo "slow down"
                   finish 429 0 ;;
        *hangs-up*) echo "curl: (56) Recv failure: Connection reset by peer" >&2
                    finish 000 56 ;;
        *) echo "try again"
           finish 500 0 ;;
      esac
    fi
    ;;
esac

count=1
case "$url" in
  *count=*)
    count=${url#*count=}
    count=${count%%&*}
    ;;
esac
if [ -n "${FAKE_IGNORE_COUNT:-}" ]; then count=1; fi
case "$url" in
  *short*)
    if [ "$count" -gt 3 ]; then count=3; fi
    ;;
esac

seed=
case "$url" in
  *seed=*)
    seed=${url#*seed=}
    seed=${seed%%&*}
    ;;
esac

served=0
if [ -f "$CURL_LOG.served" ]; then served=$(cat "$CURL_LOG.served"); fi

case "$url" in
  *drops-out*)
    if [ "$served" -gt 0 ]; then
      echo "curl: (7) Failed to connect" >&2
      finish 000 7
    fi
    ;;
esac

case "$url" in
  *lone*)
    if [ "$served" -gt 0 ]; then count=1; fi
    ;;
esac

# With working=true it answers JSON, as SaMathAPI does: an array for a request
# with count, an object without one, each task's working being the task and
# its answer.
working=
case "$url" in
  *working=true*) working=1 ;;
esac
listed=
case "$url" in
  *count=*) listed=1 ;;
esac
if [ -n "$working" ] && [ -n "$listed" ]; then printf '['; fi
i=0
while [ "$i" -lt "$count" ]; do
  if [ -n "$seed" ]; then n=$((seed + i)); else n=$((served + i)); fi
  case "$url" in
    *few*)
      if [ -z "$seed" ]; then n=$((served / 2 + i)); fi
      n=$((n % 150))
      ;;
  esac
  answer=$((n + 1))
  place=$((n % 4))
  options=
  k=0
  while [ "$k" -lt 4 ]; do
    value=$((answer + (k - place + 4) % 4))
    if [ -z "$options" ]; then options=$value; else options=$options,$value; fi
    k=$((k + 1))
  done
  if [ -z "$working" ]; then
    echo "$n+1 $options $answer"
  else
    if [ "$i" -gt 0 ] && [ -n "$listed" ]; then printf ','; fi
    # oddmsg adds a field with escapes, oddvoid a working that is null, and
    # oddescape a working with an escape in it, which is not shown.
    extra=
    case "$url" in *oddmsg*) extra='"msg":"say \"hi\" \u00e9",' ;; esac
    work="[\"$n+1\",\"$answer\"]"
    case "$url" in
      *oddvoid*) work=null ;;
      *oddescape*) work="[\"$n+1\\u001b[2J\",\"$answer\"]" ;;
    esac
    printf '{%s"task":[%s,"+",1],"answer":%s,"quizOptions":[%s],"working":%s}' \
      "$extra" "$n" "$answer" "$options" "$work"
  fi
  i=$((i + 1))
done
if [ -n "$working" ]; then
  if [ -n "$listed" ]; then printf ']'; fi
  echo
fi
echo $((served + count)) > "$CURL_LOG.served"
finish 200 0
