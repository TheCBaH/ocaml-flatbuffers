// Copyright 2026 Vladimir N. Silyaev
// SPDX-License-Identifier: Apache-2.0

// What the upstream C++ reader sees in the buffer written by defaults.ml.

#include <cinttypes>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <iterator>
#include <vector>

#include "defaults_generated.h"

static void Print(const char *name, double x) {
  if (std::isnan(x)) {
    std::printf("%s nan\n", name);
    return;
  }
  uint64_t bits;
  std::memcpy(&bits, &x, sizeof(bits));
  std::printf("%s %016" PRIx64 "\n", name, bits);
}

static void Print(const char *name, const flatbuffers::String *s) {
  std::printf("%s ", name);
  if (!s) {
    std::printf("absent\n");
    return;
  }
  // Not size(): upstream stores a default's length in host byte order.
  for (const char c : std::string(s->c_str()))
    std::printf("%02x", static_cast<unsigned char>(c));
  std::printf("\n");
}

int main(int, char **argv) {
  std::ifstream file(argv[1], std::ios::binary);
  const std::vector<char> buf((std::istreambuf_iterator<char>(file)),
                              std::istreambuf_iterator<char>());
  const auto table = GetDefaults(buf.data());

  Print("f_zero", table->f_zero());
  Print("f_integral", table->f_integral());
  Print("f_small", table->f_small());
  Print("f_tenth", table->f_tenth());
  Print("f_large", table->f_large());
  Print("f_nan", table->f_nan());
  Print("f_inf", table->f_inf());
  Print("f_neg_inf", table->f_neg_inf());
  Print("d_zero", table->d_zero());
  Print("d_integral", table->d_integral());
  Print("d_small", table->d_small());
  Print("d_tenth", table->d_tenth());
  Print("d_full", table->d_full());
  Print("d_large", table->d_large());
  Print("d_huge", table->d_huge());
  Print("d_nan", table->d_nan());
  Print("d_inf", table->d_inf());
  Print("d_neg_inf", table->d_neg_inf());
  Print("s_word", table->s_word());
  Print("s_escapes", table->s_escapes());
  Print("s_null", table->s_null());
  Print("s_empty", table->s_empty());
  Print("s_none", table->s_none());
}
