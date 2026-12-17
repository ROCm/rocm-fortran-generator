// Copyright (C) 2026 Advanced Micro Devices, Inc. All rights reserved.
// SPDX-License-Identifier: MIT
/* A versioned config struct with an initializer macro, as RCCL's ncclConfig_t
 * and NCCL_CONFIG_INITIALIZER, and one without, which defaults to zeros. */
#include <limits.h>
#include <stddef.h>

#define INIT_MAGIC 0xcafebeef
#define INIT_VERSION 23207
#define INIT_UNDEF_INT INT_MIN
#define INIT_UNDEF_PTR NULL

typedef struct {
  size_t size;
  unsigned int magic;
  unsigned int version;
  int blocking;
  const char* name;
  float ratio;
  int last;
} init_config_t;

#define INIT_CONFIG_INITIALIZER { \
  sizeof(init_config_t),          \
  INIT_MAGIC,                     \
  INIT_VERSION,                   \
  INIT_UNDEF_INT,                 \
  INIT_UNDEF_PTR,                 \
  -1.5f,                          \
}

typedef struct {
  int count;
  double tol;
  void* data;
  void (*callback)(void);
  char tag[4];
} init_plain_t;

typedef struct {
  init_plain_t inner;
  init_plain_t items[2];
  int n;
} init_outer_t;

int init_use(init_config_t* config, init_plain_t* plain, init_outer_t* outer);
