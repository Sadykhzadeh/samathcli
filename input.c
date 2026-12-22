#define _POSIX_C_SOURCE 200809L

#include <ctype.h>
#include <errno.h>
#include <signal.h>
#include <stdlib.h>
#include <sys/select.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>
#include "input.h"

#define CTRL_D 4
#define ESCAPE 27
/* How long the rest of an escape sequence is waited for. A terminal sends it
   in one piece, so this only has to outlast the wire. */
#define SEQUENCE_WAIT_MS 30
/* How long after a question is shown a key does not answer it. Nobody reads
   a sum this fast, but a key pressed twice comes this soon. */
#define SETTLE_SECONDS 0.25

/* What readByte gives besides a byte. */
#define BYTE_END (-1)
#define BYTE_NONE (-2)

static struct termios original;
static struct termios takeover; /* the settings a run takes the keyboard with */
static int taking = 0;          /* whether the run has taken the keyboard over */
static volatile sig_atomic_t taken = 0;
static volatile sig_atomic_t interrupted = 0;
static volatile sig_atomic_t child = 0; /* a process the run stops with it */
static int unreadable = 0; /* standard input failed, rather than ended */
static double settled = 0; /* when keys start to answer the question */
static volatile double stopped = 0; /* seconds the run has been stopped for */
static volatile sig_atomic_t resumed = 0; /* a stop has been continued */

static void giveBack(void) {
  if (taken) {
    taken = 0;
    tcsetattr(STDIN_FILENO, TCSANOW, &original);
  }
}

static void onStop(int signal);

/* Stops the run on SIGTSTP unless that is ignored already. */
static void catchStop(void) {
  struct sigaction current;
  if (sigaction(SIGTSTP, NULL, &current) || current.sa_handler != SIG_DFL) return;
  struct sigaction handler;
  handler.sa_handler = onStop;
  sigemptyset(&handler.sa_mask);
  handler.sa_flags = 0;
  sigaction(SIGTSTP, &handler, NULL);
}

/* Hands the terminal back to the shell and stops, as a shell's Ctrl-Z does. The
   time stopped is left out of monotonicSeconds, so that a question does not run
   out while nobody is there to answer it. Taking the keyboard over again once
   the run is continued. */
static void onStop(int signal) {
  double began = monotonicSeconds();
  giveBack();
  struct sigaction fallback;
  fallback.sa_handler = SIG_DFL;
  sigemptyset(&fallback.sa_mask);
  fallback.sa_flags = 0;
  sigaction(signal, &fallback, NULL);
  sigset_t unblock;
  sigemptyset(&unblock);
  sigaddset(&unblock, signal);
  sigprocmask(SIG_UNBLOCK, &unblock, NULL);
  raise(signal);
  catchStop();
  if (taking) {
    tcsetattr(STDIN_FILENO, TCSANOW, &takeover);
    taken = 1;
  }
  stopped += monotonicSeconds() - began;
  resumed = 1;
}

/* Leaves the terminal as it was, then dies of the same signal as it would
   have. Only calls that are safe inside a handler. */
static void onSignal(int signal) {
  if (child > 0) kill((pid_t)child, SIGTERM);
  giveBack();
  struct sigaction fallback;
  fallback.sa_handler = SIG_DFL;
  sigemptyset(&fallback.sa_mask);
  fallback.sa_flags = 0;
  sigaction(signal, &fallback, NULL);
  raise(signal);
}

/* Ctrl-C ends the run like Q does, and is a signal only in the end, so that
   the result gets printed first. A second one does not wait for that. */
static void onInterrupt(int signal) {
  if (interrupted) onSignal(signal);
  interrupted = 1;
}

int inputInterrupted(void) { return interrupted; }

int inputUnreadable(void) { return unreadable; }

void inputDie(void) { onSignal(SIGINT); }

double monotonicSeconds(void) {
  struct timespec time;
  clock_gettime(CLOCK_MONOTONIC, &time);
  return (double)time.tv_sec + (double)time.tv_nsec / 1e9 - stopped;
}

/* Outside a terminal Ctrl-C is caught as it is at one, so that the result is
   still shown, unless it is ignored already, as in a shell's background job. */
static void catchInterrupt(void) {
  struct sigaction current;
  if (sigaction(SIGINT, NULL, &current) || current.sa_handler != SIG_DFL) return;
  struct sigaction handler;
  handler.sa_handler = onInterrupt;
  sigemptyset(&handler.sa_mask);
  handler.sa_flags = 0;
  sigaction(SIGINT, &handler, NULL);
  catchStop();
}

void inputStart(void) {
  if (taken) return;
  if (!isatty(STDIN_FILENO) || tcgetattr(STDIN_FILENO, &original)) {
    catchInterrupt();
    return;
  }

  struct termios keys = original;
  keys.c_lflag &= (tcflag_t) ~(ICANON | ECHO);
  /* Ctrl-S would freeze the screen while keys still answered questions that
     could not be seen; it is one more key to ignore. */
  keys.c_iflag &= (tcflag_t) ~IXON;
  keys.c_cc[VMIN] = 1;
  keys.c_cc[VTIME] = 0;
#if defined(VSUSP) && defined(_POSIX_VDISABLE)
  /* A suspended run would leave the terminal as it is now. */
  keys.c_cc[VSUSP] = _POSIX_VDISABLE;
#endif
  if (tcsetattr(STDIN_FILENO, TCSANOW, &keys)) return;
  takeover = keys;
  taking = 1;
  taken = 1;
  atexit(giveBack);

  struct sigaction handler;
  handler.sa_handler = onSignal;
  sigemptyset(&handler.sa_mask);
  handler.sa_flags = 0;
  sigaction(SIGTERM, &handler, NULL);
  sigaction(SIGHUP, &handler, NULL);
  sigaction(SIGQUIT, &handler, NULL);
  /* Output piped into something that exits first, as in `samath 10 | head`. */
  sigaction(SIGPIPE, &handler, NULL);

  /* No SA_RESTART: the wait for a key has to end when this arrives. */
  handler.sa_handler = onInterrupt;
  sigaction(SIGINT, &handler, NULL);
  catchStop();
}

void inputChild(pid_t pid) {
  child = pid;
  if (taken) return;
  /* Outside a terminal the signals are only caught here, and only when they
     are not ignored already, so that nohup and a shell's background jobs keep
     their dispositions. */
  static const int stops[] = {SIGTERM, SIGHUP, SIGQUIT, SIGINT};
  struct sigaction handler;
  handler.sa_handler = onSignal;
  sigemptyset(&handler.sa_mask);
  handler.sa_flags = 0;
  for (size_t i = 0; i < sizeof stops / sizeof stops[0]; i++) {
    struct sigaction current;
    if (sigaction(stops[i], NULL, &current) == 0 && current.sa_handler == SIG_DFL)
      sigaction(stops[i], &handler, NULL);
  }
}

void inputDiscard(void) {
  if (!taken) return;
  tcflush(STDIN_FILENO, TCIFLUSH);
  settled = monotonicSeconds() + SETTLE_SECONDS;
}

/* Waits until there is input, `waitMs` have gone by, or, when that is negative,
   for as long as it takes. Returns what select() does. Ctrl-C is let through
   only while it waits, and one that came before ends the wait before it starts:
   looked at outside, it could still come between the look and the wait, which
   would then go on until the next key. */
static int waitForInput(int waitMs) {
  sigset_t hold, before;
  sigemptyset(&hold);
  sigaddset(&hold, SIGINT);
  sigprocmask(SIG_BLOCK, &hold, &before);
  int ready = -1;
  int failure = EINTR;
  if (!interrupted) {
    fd_set readable;
    FD_ZERO(&readable);
    FD_SET(STDIN_FILENO, &readable);
    struct timespec timeout = {waitMs / 1000, (waitMs % 1000) * 1000000L};
    ready = pselect(STDIN_FILENO + 1, &readable, NULL, NULL,
                    waitMs < 0 ? NULL : &timeout, &before);
    failure = errno;
  }
  sigprocmask(SIG_SETMASK, &before, NULL);
  errno = failure;
  return ready;
}

/* One byte of input, BYTE_END at the end of it or after Ctrl-C, or BYTE_NONE
   when nothing came in `waitMs`, or, when that is negative, before the run was
   stopped and continued. */
static int readByte(int waitMs) {
  unsigned char byte;
  for (;;) {
    int ready = waitForInput(waitMs);
    /* A standard input that cannot be waited on, as when it is closed, is
       no input: answering it with BYTE_NONE would wait out the time limit
       again and again. */
    if (interrupted || (ready < 0 && errno != EINTR)) return BYTE_END;
    if (ready <= 0) {
      if (waitMs >= 0 || resumed) return BYTE_NONE;
      continue;
    }
    ssize_t got = read(STDIN_FILENO, &byte, 1);
    if (got == 1) return byte;
    /* A non-blocking standard input can have nothing in it after all, as when
       another process read it first: that is waited for again. */
    if (got < 0 && !interrupted &&
        (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK)) {
      if (waitMs >= 0) return BYTE_NONE;
      continue;
    }
    /* A closed standard input is no input, as the wait above has it; any
       other failure to read is said, as the input could not be used. */
    if (got < 0 && errno != EBADF && !interrupted) unreadable = 1;
    return BYTE_END;
  }
}

/* The rest of a key such as an arrow, which arrives as ESC [ A or ESC O A.
   The Linux console sends F1 to F5 as ESC [ [ A to ESC [ [ E, where the
   second [ is not the end of the sequence. */
static void skipEscapeSequence(void) {
  int next = readByte(SEQUENCE_WAIT_MS);
  if (next != '[' && next != 'O') return;
  int opener = next;
  next = readByte(SEQUENCE_WAIT_MS);
  if (opener == '[' && next == '[') next = readByte(SEQUENCE_WAIT_MS);
  while (next >= 0 && (next < 0x40 || next > 0x7e))
    next = readByte(SEQUENCE_WAIT_MS);
}

int secondsLeft(double seconds) {
  int whole = (int)seconds;
  return (double)whole < seconds ? whole + 1 : whole;
}

int readChoice(double seconds, void (*tick)(int left, int resumed)) {
  double deadline = monotonicSeconds() + seconds;
  int shown = secondsLeft(seconds);
  resumed = 0;

  for (;;) {
    int continued = resumed;
    resumed = 0;
    int waitMs = -1;
    if (seconds > 0) {
      double remaining = deadline - monotonicSeconds();
      if (remaining <= 0) return CHOICE_TIMEOUT;
      int left = secondsLeft(remaining);
      if (left != shown || continued) {
        shown = left;
        if (tick) tick(left, continued);
      }
      waitMs = (int)((remaining - (double)(left - 1)) * 1000) + 1;
    } else if (continued && tick) {
      tick(0, 1);
    }

    int key = readByte(waitMs);
    if (key == BYTE_NONE) continue;
    if (key == BYTE_END || key == CTRL_D) return CHOICE_QUIT;
    if (key == ESCAPE) {
      skipEscapeSequence();
      continue;
    }
    if (tolower(key) != 'q' && monotonicSeconds() < settled) continue;
    switch (tolower(key)) {
      case 'a':
        return 0;
      case 'b':
        return 1;
      case 'c':
        return 2;
      case 'd':
        return 3;
      case 'q':
        return CHOICE_QUIT;
    }
  }
}
