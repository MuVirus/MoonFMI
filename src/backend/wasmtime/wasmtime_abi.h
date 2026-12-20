/*
 * Minimal ABI declarations for the parts of the wasmtime C API this shim uses.
 *
 * wasmtime ships its C API as headers plus wasmtime.dll / libwasmtime. The
 * build must not depend on those headers being installed, so the shim declares
 * the handful of opaque types and signatures it resolves at run time. Layouts
 * follow wasmtime 50.0.1:
 *   include/wasmtime/component/{component,linker,instance,func,val}.h
 *   include/wasmtime/component/types/func.h
 * Keep them in sync when the shipped wasmtime version changes.
 */

#ifndef MOONFMI_WASMTIME_ABI_H
#define MOONFMI_WASMTIME_ABI_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/* wasm_name_t / wasm_byte_vec_t: {size, data}. */
typedef struct mw_name {
  size_t size;
  uint8_t *data;
} mw_name;

/* wasmtime_component_valkind_t discriminants that matter here. */
#define MW_VAL_BOOL 0
#define MW_VAL_S8 1
#define MW_VAL_U8 2
#define MW_VAL_S16 3
#define MW_VAL_U16 4
#define MW_VAL_S64 7
#define MW_VAL_U64 8
#define MW_VAL_S32 5
#define MW_VAL_U32 6
#define MW_VAL_F32 9
#define MW_VAL_F64 10
#define MW_VAL_STRING 12
#define MW_VAL_LIST 13
#define MW_VAL_RECORD 14
#define MW_VAL_TUPLE 15
#define MW_VAL_ENUM 17
#define MW_VAL_OPTION 18
#define MW_VAL_RESULT 19
#define MW_VAL_RESOURCE 21

struct mw_val;

/* Largest union members are variant (16 + 8) and result (8 + 8). The union is
   therefore 24 bytes with 8-byte alignment, so struct mw_val is 32 bytes. */
typedef union {
  bool boolean;
  int8_t s8;
  uint8_t u8;
  int16_t s16;
  uint16_t u16;
  int32_t s32;
  uint32_t u32;
  int64_t s64;
  uint64_t u64;
  float f32;
  double f64;
  uint32_t character;
  mw_name string;
  struct {
    size_t size;
    void *data;
  } list;
  struct {
    size_t size;
    void *data;
  } record;
  struct {
    mw_name discriminant;
    struct mw_val *val;
  } variant;
  struct {
    bool is_ok;
    struct mw_val *val;
  } result;
  mw_name enumeration;
  struct mw_val *option;
  void *resource;
} mw_val_union;

typedef struct mw_val {
  uint8_t kind;
  mw_val_union of;
} mw_val;

/* wasmtime_component_instance_t: {uint64_t store_id; uint32_t __private;}. */
typedef struct mw_instance {
  uint64_t store_id;
  uint32_t private_index;
} mw_instance;

/* wasmtime_component_func_t: {store_id, private1, private2, private3}. */
typedef struct mw_func {
  struct {
    uint64_t store_id;
    uint32_t private1;
  };
  uint32_t private2;
  void *private3;
} mw_func;


/* wasmtime_component_valrecord_entry_t: {name, value}. */
typedef struct mw_record_entry {
  mw_name name;
  mw_val val;
} mw_record_entry;
typedef void *mw_error;
typedef void *mw_engine;
typedef void *mw_config;
typedef void *mw_store;
typedef void *mw_context;
typedef void *mw_component;
typedef void *mw_linker;
typedef void *mw_linker_instance;
typedef void *mw_export_index;

typedef mw_error (*mw_component_func_callback)(void *data, mw_context context,
                                               const void *type, mw_val *args,
                                               size_t nargs, mw_val *results,
                                               size_t nresults);

#endif /* MOONFMI_WASMTIME_ABI_H */
