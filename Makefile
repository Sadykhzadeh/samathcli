CC ?= gcc
CFLAGS ?= -std=c11 -O2 -Wall -Wextra -Wpedantic -Wshadow -Wstrict-prototypes
BIN = samath
LIB = getQuestion.o checkAnswer.o input.o mistakes.o options.o question.o report.o
OBJ = $(LIB) samath.o
UNIT = test/unit

PREFIX ?= /usr/local
MANDIR ?= $(PREFIX)/share/man
COMPLETIONDIR ?= $(PREFIX)/share/bash-completion/completions

.PHONY: all build check install uninstall clean

all: $(BIN)

build: $(BIN)

install: $(BIN)
	install -d "$(DESTDIR)$(PREFIX)/bin" "$(DESTDIR)$(MANDIR)/man1" "$(DESTDIR)$(COMPLETIONDIR)"
	install -m 755 $(BIN) "$(DESTDIR)$(PREFIX)/bin/$(BIN)"
	install -m 644 samathcli.1 "$(DESTDIR)$(MANDIR)/man1/$(BIN).1"
	install -m 644 contrib/$(BIN).bash "$(DESTDIR)$(COMPLETIONDIR)/$(BIN)"

uninstall:
	rm -f "$(DESTDIR)$(PREFIX)/bin/$(BIN)" "$(DESTDIR)$(MANDIR)/man1/$(BIN).1" "$(DESTDIR)$(COMPLETIONDIR)/$(BIN)"

$(BIN): $(OBJ)
	$(CC) $(CFLAGS) $(LDFLAGS) $(OBJ) -o $@ $(LDLIBS)
	@echo Done! I could build it! :3

%.o: %.c
	$(CC) $(CPPFLAGS) $(CFLAGS) -c $< -o $@

getQuestion.o: getQuestion.c getQuestion.h input.h options.h question.h
checkAnswer.o: checkAnswer.c checkAnswer.h
input.o: input.c input.h
mistakes.o: mistakes.c mistakes.h question.h
options.o: options.c options.h
question.o: question.c question.h
report.o: report.c report.h
samath.o: samath.c checkAnswer.h getQuestion.h input.h mistakes.h options.h question.h report.h

# Run `make clean check`: the objects are rebuilt with warnings as errors.
check: override CFLAGS += -Werror
check: $(BIN) $(UNIT)
	ASAN_OPTIONS=allocator_may_return_null=1 ./$(UNIT)
	sh test/docs.sh ./$(BIN)
	sh test/install.sh
	sh test/hostile.sh ./$(BIN)
	sh test/e2e.sh
	@if command -v python3 >/dev/null 2>&1; then python3 test/terminal.py ./$(BIN) && python3 test/realcurl.py ./$(BIN); else echo "python3 not found: the terminal and server checks were skipped"; fi

$(UNIT): test/unit.c $(LIB)
	$(CC) $(CPPFLAGS) $(CFLAGS) $(LDFLAGS) test/unit.c $(LIB) -o $@ $(LDLIBS)

clean:
	rm -f $(BIN) $(OBJ) $(UNIT)
	@echo Done! :3
