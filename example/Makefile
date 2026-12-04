BUILD_DIR := build
SRC       := main.cpp

GCC       := g++
CLANG     := clang++

COMMON_FLAGS := -std=c++26 -O2 -Wall -Wextra -Wpedantic
GCC_FLAGS    := $(COMMON_FLAGS) -freflection
CLANG_FLAGS  := $(COMMON_FLAGS)

GCC_BIN   := $(BUILD_DIR)/main-gcc
CLANG_BIN := $(BUILD_DIR)/main-clang

.PHONY: all gcc clang run run-gcc run-clang check format clean

all: gcc clang

$(BUILD_DIR):
	@mkdir -p $(BUILD_DIR)

gcc: $(GCC_BIN)

$(GCC_BIN): $(SRC) | $(BUILD_DIR)
	$(GCC) $(GCC_FLAGS) $(SRC) -o $@

clang: $(CLANG_BIN)

$(CLANG_BIN): $(SRC) | $(BUILD_DIR)
	$(CLANG) $(CLANG_FLAGS) $(SRC) -o $@

run: run-gcc run-clang

run-gcc: gcc
	./$(GCC_BIN)

run-clang: clang
	./$(CLANG_BIN)

format:
	clang-format -i --style=LLVM $(SRC)

check: all
	clang-format --dry-run --Werror --style=LLVM $(SRC)
	clang-tidy --checks='bugprone-*,performance-*,modernize-*,-modernize-use-trailing-return-type,-bugprone-exception-escape' --warnings-as-errors='*' $(SRC) -- $(CLANG_FLAGS)
	cppcheck --enable=warning,style,performance,portability --std=c++26 --inline-suppr --error-exitcode=1 $(SRC)
	valgrind --leak-check=full --error-exitcode=1 ./$(GCC_BIN)
	valgrind --leak-check=full --error-exitcode=1 ./$(CLANG_BIN)

clean:
	rm -rf $(BUILD_DIR)
