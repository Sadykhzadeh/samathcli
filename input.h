#ifndef SAMATH_INPUT_H
#define SAMATH_INPUT_H

#include <sys/types.h>

/* What readChoice gives back: 0 to 3 for A to D, or one of these. */
#define CHOICE_QUIT (-1)
#define CHOICE_TIMEOUT (-2)

/* Seconds on a clock that only runs forward, for timing how long answering
   takes. Only differences between two readings mean anything. */
double monotonicSeconds(void);

/* At a terminal, takes the keyboard over so that one key is one answer,
   with no Enter and nothing echoed. The terminal is handed back on the way
   out, also when the run is interrupted. Anywhere else, standard input is
   read as it comes, and only Ctrl-C is caught, as it is at a terminal. */
void inputStart(void);

/* Whether Ctrl-C, or an INT signal, has come in since inputStart. It makes
   readChoice give CHOICE_QUIT, so that the run can show its result; after
   that, inputDie ends the run the way the signal would have. */
int inputInterrupted(void);

/* Hands the terminal back and dies of SIGINT, as an interrupted run does. */
void inputDie(void);

/* Whether standard input failed to read, as a directory does, rather than
   ending or being closed: the run then stopped for want of answers, which
   the person did not ask for. */
int inputUnreadable(void);

/* Names a process that is sent SIGTERM when a signal ends the run, so that it
   does not outlive the run; 0 names none. Outside a terminal this also makes
   those signals end the run by the signal, as they would without it. */
void inputChild(pid_t pid);

/* Drops keys typed ahead of the question, so that a stray press while the
   questions were loading does not answer the first one, and at a terminal
   lets no answer through for a quarter of a second after: a key pressed
   twice would otherwise answer the next question unseen. */
void inputDiscard(void);

/* Waits for an answer: a to d in either case. Q, Ctrl-D and the end of the
   input all give CHOICE_QUIT. Every other key is ignored, arrow keys and
   other escape sequences included, whose last letter would otherwise be
   taken for an answer.

   With `seconds` above 0 it gives up after that long with CHOICE_TIMEOUT,
   and calls `tick` with the whole seconds that are left each time that
   number changes. After the run is stopped and continued, `tick` is called
   once more with `resumed` set to 1, so that the caller can show the prompt
   again where the cursor is now; `left` is then 0 when there is no limit.
   `tick` may be NULL. */
int readChoice(double seconds, void (*tick)(int left, int resumed));

/* The whole seconds in `seconds`, rounded up, as a countdown shows them. */
int secondsLeft(double seconds);

#endif
