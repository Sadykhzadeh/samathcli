#ifndef SAMATH_GET_QUESTION_H
#define SAMATH_GET_QUESTION_H

#include <stddef.h>
#include "options.h"
#include "question.h"

/* Whether the character at `text`, `size` bytes long as utf8Length gives it,
   is a bidirectional control character. A size of 0 is never one. */
int isBidiControl(const unsigned char* text, size_t size);

/* The length, 2 to 4, of the well-formed UTF-8 character that starts at
   `text`, or 0 when the bytes there are not one, ASCII included. Overlong
   forms, surrogates and code points past U+10FFFF are not well formed. Reads
   no further than the first byte that is not part of a character, so a NUL
   ends it. */
size_t utf8Length(const unsigned char* text);

/* The most bytes of what a refusing server said that are kept. */
#define REFUSAL_MAX 160

/* A run of 100 questions is a few kilobytes; a server that sends more than
   RESPONSE_MAX_MB megabytes is not sending questions. */
#define RESPONSE_MAX_MB 1
#define RESPONSE_MAX (RESPONSE_MAX_MB << 20)
/* The address the questions come from when SAMATH_API_URL is not set. */
#define apiUrlDefault "http://localhost:3000/gen?c=true"
/* The longest URL that is asked of, with the query added. */
#define URL_MAX 2048
/* How long curl waits to connect and for the whole answer, in seconds, and
   how many redirects it follows. */
#define CONNECT_SECONDS 4
#define ANSWER_SECONDS 10
#define REDIRECTS_MAX 5

/* The most questions asked for in one request: SaMathAPI's limit on `count`. */
#define QUIZ_BATCH_MAX 100

/* The questions of one run, fetched a batch at a time. */
typedef struct {
  long total;       /* how many questions the run has */
  long long seed;   /* what to ask the server to seed with, or -1 */
  int length;       /* how many numbers to ask for, or 0 */
  int brackets;     /* BRACKETS_ASK or BRACKETS_NEVER, or 0 */
  int noNegatives;  /* 1 to ask for no number below zero, NEGATIVES_ASK to ask for them */
  int max;          /* the furthest from zero a number may be, or 0 */
  char operators[OPERATORS_SIZE]; /* the operators to use, or "" */
  int ranged;       /* the answers come from rangeLow to rangeHigh */
  int rangeLow;
  int rangeHigh;
  int working;      /* 1 to ask for the working of each task, as JSON */
  long asked;       /* how many quizNext has handed out */
  const char* url;
  int batched;      /* the server has answered `count` with that many */
  int size;         /* questions fetched into `batch` */
  int next;         /* the first of them not handed out yet */
  Question batch[QUIZ_BATCH_MAX];
  /* Without a seed, a hash of each expression fetched so far, so that a
     later batch does not ask one again: open addressing, 0 for a free slot. */
  unsigned long long* seen;
  size_t seenRoom;  /* slots in `seen`, a power of two, or 0 */
  size_t seenCount;
  /* The variable that names the proxy a request that failed went through, as
     what failed may be the proxy, or NULL when it went through none or the
     refusal is SaMathAPI's own. */
  const char* proxy;
  /* What the server said when it refused a request, as one line of text, or
     "" when it said nothing. */
  char said[REFUSAL_MAX];
} Quiz;

/* Starts a run of `options->questions` questions from SAMATH_API_URL, or
   from http://localhost:3000/gen?c=true when that is not set. A seed of 0 or
   more is passed on to the server, which then sends the same questions each
   time; -1 leaves it out. A length, brackets, a largest number, the
   operators and no negative numbers are passed on when asked for, and left to
   the server otherwise. Nothing is
   fetched until the first question is asked for. */
void quizOpen(Quiz* quiz, const Options* options);

/* Lets go of what quizOpen and quizNext took; no question can be asked for
   after it. */
void quizClose(Quiz* quiz);

/* What quizNext gives back when there is no next question to hand out. */
#define QUIZ_UNREACHABLE (-1)   /* the server could not be reached */
#define QUIZ_REFUSED (-2)       /* it answered with an HTTP error; what it
                                   said, if anything, is in quiz->said */
#define QUIZ_NOT_QUESTIONS (-3) /* it answered, but not with a question */
#define QUIZ_NO_CURL (-4)       /* there is no curl to ask with */
#define QUIZ_TIMED_OUT (-5)     /* it was there, but did not answer in time */
#define QUIZ_TOO_BIG (-6)       /* it answered with more text than a run of
                                   questions can be */
#define QUIZ_BAD_URL (-7)       /* the URL is not one it can fetch from */
#define QUIZ_NO_PROCESS (-8)    /* curl could not be started, as there is no
                                   room left for another process or file */
#define QUIZ_NO_HOST (-9)       /* the host in the URL does not resolve */
#define QUIZ_NO_TLS (-10)       /* no secure connection could be made to it,
                                   or its certificate could not be checked */
#define QUIZ_TOO_MANY_REDIRECTS (-11) /* it redirects more often than the
                                         run follows */
#define QUIZ_NO_PROXY (-12)     /* the proxy the request goes through, as
                                   http_proxy names it, does not resolve */
#define QUIZ_CUT_SHORT (-13)    /* it answered, but stopped part of the way
                                   through its answer */
#define QUIZ_REDIRECTED_AWAY (-14) /* it redirected to an address that is not
                                      http or https */
#define QUIZ_CURL_FAILED (-15)  /* curl could not start the request, as it
                                   does not know an option it was given */
#define QUIZ_DROPPED (-16)      /* it dropped the connection with no answer,
                                   or part of one, or the connection failed
                                   while its answer was received */
#define QUIZ_NOT_HTTP (-17)     /* something answered, but not in HTTP that
                                   curl can read, as an SSH server does */
#define QUIZ_REDIRECTED_LOST (-18) /* it redirected to an address that could
                                      not be reached, or is not one */

/* Hands out the next question. Returns 1 and fills `out`, 0 once all `total`
   have been handed out, and one of the QUIZ_ codes above otherwise.

   The first call asks for the whole run in one request, `count` questions at a
   time. A server that does not know `count` sends one question back, and from
   then on every question is its own request, as it always was.

   Without a seed a question that an earlier batch held is left out, so a run
   longer than one batch asks each question once, as one batch does, until
   the server has no new one to give; one asked a question at a time can
   still repeat one. With a seed, question n is always the one for
   seed + n - 1. */
int quizNext(Quiz* quiz, Question* out);

/* Writes `url` with `query` ("count=20") added to its query string into
   `out`; an empty `query` leaves the URL as it is, but for a fragment, which
   is dropped. Returns 0 when the result does not fit in `capacity`. */
int urlWithQuery(const char* url, const char* query, char* out,
                 size_t capacity);

/* Writes `url` with each parameter named `name` left out of its query, as
   "c" for the c=true that makes SaMathAPI answer in plain text, and the rest
   of the URL as it was. Returns 0 when the result does not fit in `capacity`. */
int urlWithoutParameter(const char* url, const char* name, char* out,
                        size_t capacity);

/* The name of the environment variable whose proxy curl sends a request for
   `url` through, or NULL when it asks the host itself, as it does for one that
   no_proxy names. A network in no_proxy, as 10.0.0.0/8, is not looked at. */
const char* urlProxy(const char* url);

#endif
