/*
 * Host-side driver for LS-WASM (FMI-LS-WASM) co-simulation components.
 *
 * The shim resolves the wasmtime C API at run time, so the build does not need
 * wasmtime headers or an import library. `MOONFMI_WASMTIME_DLL` (or a
 * wasmtime.dll on the loader search path) provides the runtime.
 *
 * The component ABI is the subset of modelica/fmi-ls-wasm @ 7ee00c5e00 used by
 * MoonFMI's tests: `fmi:fmi3/callbacks` imports and the `fmi:fmi3/common` /
 * `fmi:fmi3/co-simulation` exports.
 */

#include "moonbit.h"

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "wasmtime_abi.h"

#ifdef _WIN32
#include <windows.h>
#else
#include <dlfcn.h>
#endif

typedef void (*mw_log_thunk)(void *closure, int32_t level,
                             moonbit_bytes_t message);

typedef struct mw_log_sink {
  void *log_closure;
  mw_log_thunk log_thunk;
} mw_log_sink;

typedef struct mw_api {
  mw_config (*config_new)(void);
  void (*config_component_model)(mw_config, bool);
  mw_engine (*engine_new)(mw_config);
  void (*engine_delete)(mw_engine);
  mw_store (*store_new)(mw_engine, void *, void *);
  mw_context (*store_context)(mw_store);
  void (*store_delete)(mw_store);
  mw_error (*component_new)(mw_engine, const uint8_t *, size_t, mw_component *);
  void (*component_delete)(mw_component);
  mw_linker (*linker_new)(mw_engine);
  void (*linker_delete)(mw_linker);
  mw_linker_instance (*linker_root)(mw_linker);
  mw_error (*linker_add_instance)(mw_linker_instance, const char *, size_t,
                                  mw_linker_instance *);
  mw_error (*linker_add_func)(mw_linker_instance, const char *, size_t,
                              mw_component_func_callback, void *,
                              void (*)(void *));
  mw_error (*linker_trap_unknown)(mw_linker, mw_component);
  mw_error (*linker_instantiate)(const mw_linker, mw_context,
                                 const mw_component, mw_instance *);
  mw_export_index (*instance_export_index)(const mw_instance *, mw_context,
                                           const mw_export_index *,
                                           const char *, size_t);
  bool (*instance_func)(const mw_instance *, mw_context,
                        const mw_export_index *, mw_func *);
  mw_error (*func_call)(const mw_func *, mw_context, const mw_val *, size_t,
                        mw_val *, size_t);
  void (*error_message)(mw_error, mw_name *);
  void (*error_delete)(mw_error);
  void (*name_delete)(mw_name *);
  void (*val_delete)(mw_val *);
  void *(*resource_clone)(const void *);
  void (*resource_delete)(void *);
  mw_error (*resource_drop)(mw_context, const void *);
} mw_api;

typedef struct mw_component_handle {
  mw_api *api;
  mw_log_sink *log_sink;
  mw_engine engine;
  mw_store store;
  mw_context context;
  mw_component component;
  mw_linker linker;
  mw_instance instance;
  mw_func set_float64;
  mw_func get_float64;
  mw_func do_step;
  mw_func enter_initialization;
  mw_func exit_initialization;
  mw_func terminate;
  mw_func get_fmu_state;
  mw_func set_fmu_state;
  mw_func set_float32;
  mw_func get_float32;
  mw_func set_int8;
  mw_func get_int8;
  mw_func set_int16;
  mw_func get_int16;
  mw_func set_int64;
  mw_func get_int64;
  mw_func set_uint8;
  mw_func get_uint8;
  mw_func set_uint16;
  mw_func get_uint16;
  mw_func set_uint32;
  mw_func get_uint32;
  mw_func set_uint64;
  mw_func get_uint64;
  mw_func enter_configuration;
  mw_func exit_configuration;
  double next_event_time;
  mw_func set_clock;
  mw_func get_clock;
  mw_func get_dependency_count;
  mw_func set_interval_decimal;
  mw_func get_interval_decimal;
  mw_func get_variable_dependencies;
  mw_func set_shift_decimal;
  mw_func get_shift_decimal;
  mw_func get_directional_derivative;
  mw_func set_interval_fraction;
  mw_func get_interval_fraction;
  double last_f64;
  uint32_t last_value;
  uint32_t last_resolution;
  int32_t last_qualifier;
  mw_func set_input_derivatives;
  mw_func get_output_derivatives;
  uint64_t cached_resolution;
  mw_func set_shift_fraction;
  mw_func get_shift_fraction;
  mw_func get_adjoint_derivative;
  mw_func set_int32;
  mw_func get_int32;
  mw_func set_boolean;
  mw_func get_boolean;
  mw_func set_string;
  mw_func get_string;
  mw_func set_binary;
  mw_func get_binary;
  mw_func enter_event_mode;
  mw_func enter_step_mode;
  mw_func update_discrete_states;
  mw_func evaluate_discrete_states;
  mw_func reset;
  mw_func set_debug_logging;
  mw_val resource;
  int32_t intermediate_updates;
  int32_t clock_updates;
  int32_t lock_count;
  int32_t unlock_count;
  void *log_closure;
  mw_log_thunk log_thunk;
} mw_component_handle;

static char mw_last_error[1024];

static void mw_set_error(const char *text) {
  snprintf(mw_last_error, sizeof(mw_last_error), "%s", text == NULL ? "" : text);
}

static void mw_set_errorf(const char *prefix, const char *detail) {
  snprintf(mw_last_error, sizeof(mw_last_error), "%s: %s", prefix,
           detail == NULL ? "" : detail);
}

/* Real wasmtime entry point, kept behind the guard below so every component
 * call can be inspected first. */
static mw_error (*mw_real_func_call)(const mw_func *, mw_context,
                                     const mw_val *, size_t, mw_val *, size_t);
/* Set when the guard refuses a call, so mw_take_error reports a failure
 * instead of reading a result that was never written. */
static int mw_call_guard_failed;

/* A method discovery never resolved has a zeroed mw_func. Calling it traps
 * inside wasmtime with "object used with the wrong store", which is both
 * misleading and unrecoverable, so refuse it here. */
static mw_error mw_func_call_guarded(const mw_func *func, mw_context context,
                                     const mw_val *args, size_t nargs,
                                     mw_val *results, size_t nresults) {
  if (func == NULL || func->private3 == NULL) {
    mw_set_error("component does not export this method; the driver and the "
                 "component disagree about the interface");
    mw_call_guard_failed = 1;
    return NULL;
  }
  return mw_real_func_call(func, context, args, nargs, results, nresults);
}

static char *mw_copy_bytes(moonbit_bytes_t bytes) {
  int32_t len = Moonbit_array_length(bytes);
  char *copy = (char *)malloc((size_t)len + 1);
  if (copy == NULL) {
    return NULL;
  }
  memcpy(copy, bytes, (size_t)len);
  copy[len] = '\0';
  return copy;
}

static moonbit_bytes_t mw_bytes_from_text(const char *text) {
  size_t len = text == NULL ? 0 : strlen(text);
  moonbit_bytes_t bytes = moonbit_make_bytes((int32_t)len, 0);
  if (len > 0) {
    memcpy(bytes, text, len);
  }
  return bytes;
}

#ifdef _WIN32

static wchar_t *mw_utf8_to_wide(const char *text) {
  int len = MultiByteToWideChar(CP_UTF8, 0, text, -1, NULL, 0);
  if (len <= 0) {
    return NULL;
  }
  wchar_t *wide = (wchar_t *)malloc((size_t)len * sizeof(wchar_t));
  if (wide == NULL) {
    return NULL;
  }
  if (MultiByteToWideChar(CP_UTF8, 0, text, -1, wide, len) <= 0) {
    free(wide);
    return NULL;
  }
  return wide;
}

static void *mw_open_library(const char *path) {
  wchar_t *wide = mw_utf8_to_wide(path);
  if (wide == NULL) {
    return NULL;
  }
  HMODULE module = LoadLibraryExW(wide, NULL, LOAD_WITH_ALTERED_SEARCH_PATH);
  free(wide);
  return (void *)module;
}

static void *mw_symbol(void *library, const char *name) {
  return (void *)GetProcAddress((HMODULE)library, name);
}

#else

static void *mw_open_library(const char *path) {
  return dlopen(path, RTLD_NOW | RTLD_LOCAL);
}

static void *mw_symbol(void *library, const char *name) {
  return dlsym(library, name);
}

#endif

static void *mw_resolve(void *library, const char *name) {
  void *symbol = mw_symbol(library, name);
  if (symbol == NULL) {
    mw_set_errorf("wasmtime symbol is missing", name);
  }
  return symbol;
}

static mw_api *mw_api_load(void) {
  static mw_api api;
  static int32_t state = 0; /* 0 = not tried, 1 = ready, -1 = failed */
  if (state != 0) {
    if (state == -1) {
      mw_set_error(
          "wasmtime runtime not found; set MOONFMI_WASMTIME_DLL to wasmtime.dll");
    }
    return state == 1 ? &api : NULL;
  }
  const char *from_env = getenv("MOONFMI_WASMTIME_DLL");
  const char *candidates[2];
  candidates[0] = from_env != NULL && from_env[0] != '\0' ? from_env : NULL;
#ifdef _WIN32
  candidates[1] = "wasmtime.dll";
#else
  candidates[1] = "libwasmtime.so";
#endif
  void *library = NULL;
  for (int32_t i = 0; i < 2 && library == NULL; i++) {
    if (candidates[i] != NULL) {
      library = mw_open_library(candidates[i]);
    }
  }
  if (library == NULL) {
    mw_set_error(
        "wasmtime runtime not found; set MOONFMI_WASMTIME_DLL to wasmtime.dll");
    state = -1;
    return NULL;
  }
#define MW_LOAD(field, symbol)                                                 \
  api.field = (void *)mw_resolve(library, symbol);                             \
  if (api.field == NULL) {                                                     \
    state = -1;                                                                \
    return NULL;                                                               \
  }
  MW_LOAD(config_new, "wasm_config_new")
  MW_LOAD(config_component_model, "wasmtime_config_wasm_component_model_set")
  MW_LOAD(engine_new, "wasm_engine_new_with_config")
  MW_LOAD(engine_delete, "wasm_engine_delete")
  MW_LOAD(store_new, "wasmtime_store_new")
  MW_LOAD(store_context, "wasmtime_store_context")
  MW_LOAD(store_delete, "wasmtime_store_delete")
  MW_LOAD(component_new, "wasmtime_component_new")
  MW_LOAD(component_delete, "wasmtime_component_delete")
  MW_LOAD(linker_new, "wasmtime_component_linker_new")
  MW_LOAD(linker_delete, "wasmtime_component_linker_delete")
  MW_LOAD(linker_root, "wasmtime_component_linker_root")
  MW_LOAD(linker_add_instance, "wasmtime_component_linker_instance_add_instance")
  MW_LOAD(linker_add_func, "wasmtime_component_linker_instance_add_func")
  MW_LOAD(linker_trap_unknown,
          "wasmtime_component_linker_define_unknown_imports_as_traps")
  MW_LOAD(linker_instantiate, "wasmtime_component_linker_instantiate")
  MW_LOAD(instance_export_index,
          "wasmtime_component_instance_get_export_index")
  MW_LOAD(instance_func, "wasmtime_component_instance_get_func")
  MW_LOAD(func_call, "wasmtime_component_func_call")
  MW_LOAD(error_message, "wasmtime_error_message")
  MW_LOAD(error_delete, "wasmtime_error_delete")
  MW_LOAD(name_delete, "wasm_byte_vec_delete")
  MW_LOAD(val_delete, "wasmtime_component_val_delete")
  MW_LOAD(resource_clone, "wasmtime_component_resource_any_clone")
  MW_LOAD(resource_delete, "wasmtime_component_resource_any_delete")
  MW_LOAD(resource_drop, "wasmtime_component_resource_any_drop")
#undef MW_LOAD
  mw_real_func_call = api.func_call;
  api.func_call = mw_func_call_guarded;
  state = 1;
  return &api;
}

static int32_t mw_take_error(mw_api *api, mw_error error, const char *prefix) {
  if (mw_call_guard_failed) {
    mw_call_guard_failed = 0;
    return -1;
  }
  if (error == NULL) {
    return 0;
  }
  mw_name message = { 0, NULL };
  api->error_message(error, &message);
  char detail[900];
  size_t len = message.size < sizeof(detail) - 1 ? message.size
                                                 : sizeof(detail) - 1;
  if (message.data != NULL) {
    memcpy(detail, message.data, len);
  }
  detail[len] = '\0';
  if (message.data != NULL) {
    api->name_delete(&message);
  }
  api->error_delete(error);
  mw_set_errorf(prefix, detail);
  return -1;
}

static mw_val mw_string_val(const char *text) {
  mw_val value;
  memset(&value, 0, sizeof(value));
  value.kind = MW_VAL_STRING;
  value.of.string.size = strlen(text);
  value.of.string.data = (uint8_t *)text;
  return value;
}

/* Same as mw_string_val for bytes that are already counted (MoonBit Bytes).
 * The pointer stays owned by the caller and must outlive the call. */
static mw_val mw_string_val_bytes(const moonbit_bytes_t text) {
  mw_val value;
  memset(&value, 0, sizeof(value));
  value.kind = MW_VAL_STRING;
  value.of.string.size = text == NULL ? 0 : (size_t)Moonbit_array_length(text);
  value.of.string.data = (uint8_t *)text;
  return value;
}

static mw_export_index mw_lookup(mw_component_handle *handle,
                                 mw_export_index parent, const char *name) {
  return handle->api->instance_export_index(&handle->instance, handle->context,
                                            parent, name, strlen(name));
}

static int32_t mw_find_func(mw_component_handle *handle, mw_export_index parent,
                            const char *name, mw_func *out) {
  mw_export_index index = mw_lookup(handle, parent, name);
  if (index == NULL) {
    char detail[256];
    snprintf(detail, sizeof(detail), "export '%s' was not found", name);
    mw_set_error(detail);
    return -1;
  }
  if (!handle->api->instance_func(&handle->instance, handle->context, index,
                                  out)) {
    char detail[256];
    snprintf(detail, sizeof(detail), "export '%s' is not a function", name);
    mw_set_error(detail);
    return -1;
  }
  return 0;
}

static mw_error mw_log_callback(void *data, mw_context context, const void *type,
                                mw_val *args, size_t nargs, mw_val *results,
                                size_t nresults) {
  (void)context;
  (void)type;
  (void)results;
  (void)nresults;
  mw_log_sink *sink = (mw_log_sink *)data;
  /* LS-WASM: fmi3LogMessageCallback(instanceName, status, category, message) */
  if (sink != NULL && sink->log_thunk != NULL && nargs >= 4 &&
      args[3].kind == MW_VAL_STRING) {
    moonbit_bytes_t message =
        moonbit_make_bytes((int32_t)args[3].of.string.size, 0);
    if (args[3].of.string.size > 0) {
      memcpy(message, args[3].of.string.data, args[3].of.string.size);
    }
    int32_t status =
        nargs >= 2 && args[1].kind == MW_VAL_U32 ? (int32_t)args[1].of.u32 : 0;
    sink->log_thunk(sink->log_closure, status, message);
  }
  return NULL;
}

static mw_error mw_intermediate_update_callback(void *data,
                                                mw_context context,
                                                const void *type, mw_val *args,
                                                size_t nargs, mw_val *results,
                                                size_t nresults) {
  ((mw_component_handle *)data)->intermediate_updates++;
  mw_val *tuple = (mw_val *)calloc(2, sizeof(mw_val));
  if (tuple != NULL && nresults >= 1) {
    tuple[0].kind = MW_VAL_BOOL;
    tuple[0].of.boolean = false;
    tuple[1].kind = MW_VAL_F64;
    tuple[1].of.f64 = 0.0;
    results[0].kind = MW_VAL_TUPLE;
    results[0].of.list.size = 2;
    results[0].of.list.data = tuple;
  }
  return NULL;
}

static int32_t mw_status_ok(mw_api *api, mw_val *status, const char *what) {
  if (status->kind != MW_VAL_ENUM) {
    mw_set_errorf(what, "did not return a status enum");
    return -1;
  }
  const char *text = (const char *)status->of.enumeration.data;
  size_t len = status->of.enumeration.size;
  if (len == 2 && memcmp(text, "ok", 2) == 0) {
    api->val_delete(status);
    return 0;
  }
  if (len == 7 && memcmp(text, "warning", 7) == 0) {
    api->val_delete(status);
    return 0;
  }
  char detail[64];
  size_t copy = len < sizeof(detail) - 1 ? len : sizeof(detail) - 1;
  memcpy(detail, text, copy);
  detail[copy] = '\0';
  mw_set_errorf(what, detail);
  api->val_delete(status);
  return -1;
}

/// Opens an LS-WASM component and instantiates a co-simulation instance.
static mw_error mw_cs_clock_update_callback(void *data, mw_context context,
                                            const void *type, mw_val *args,
                                            size_t nargs, mw_val *results,
                                            size_t nresults) {
  (void)context; (void)type; (void)args; (void)nargs; (void)results;
  (void)nresults;
  ((mw_component_handle *)data)->clock_updates++;
  return NULL;
}

static mw_error mw_cs_lock_callback(void *data, mw_context context,
                                    const void *type, mw_val *args,
                                    size_t nargs, mw_val *results,
                                    size_t nresults) {
  (void)context; (void)type; (void)args; (void)nargs; (void)results;
  (void)nresults;
  ((mw_component_handle *)data)->lock_count++;
  return NULL;
}

static mw_error mw_cs_unlock_callback(void *data, mw_context context,
                                      const void *type, mw_val *args,
                                      size_t nargs, mw_val *results,
                                      size_t nresults) {
  (void)context; (void)type; (void)args; (void)nargs; (void)results;
  (void)nresults;
  ((mw_component_handle *)data)->unlock_count++;
  return NULL;
}
void *moonfmi_wasmtime_open(moonbit_bytes_t path, moonbit_bytes_t common_name,
                            moonbit_bytes_t cs_name,
                            moonbit_bytes_t callbacks_name,
                            void *log_closure, mw_log_thunk log_thunk,
                            moonbit_bytes_t instantiation_token) {
  mw_last_error[0] = '\0';
  mw_api *api = mw_api_load();
  if (api == NULL) {
    return NULL;
  }
  char *component_path = mw_copy_bytes(path);
  char *common_iface = mw_copy_bytes(common_name);
  char *cs_iface = mw_copy_bytes(cs_name);
  char *callbacks_iface = mw_copy_bytes(callbacks_name);
  if (component_path == NULL || common_iface == NULL || cs_iface == NULL ||
      callbacks_iface == NULL) {
    mw_set_error("out of memory");
    free(component_path);
    free(common_iface);
    free(cs_iface);
    free(callbacks_iface);
    return NULL;
  }

  FILE *file = fopen(component_path, "rb");
  if (file == NULL) {
    mw_set_errorf("component could not be opened", component_path);
    free(component_path);
    free(common_iface);
    free(cs_iface);
    free(callbacks_iface);
    return NULL;
  }
  fseek(file, 0, SEEK_END);
  long length = ftell(file);
  fseek(file, 0, SEEK_SET);
  uint8_t *buffer = (uint8_t *)malloc((size_t)length);
  if (buffer == NULL ||
      fread(buffer, 1, (size_t)length, file) != (size_t)length) {
    mw_set_error("component could not be read");
    free(buffer);
    fclose(file);
    free(component_path);
    free(common_iface);
    free(cs_iface);
    free(callbacks_iface);
    return NULL;
  }
  fclose(file);
  free(component_path);

  mw_component_handle *handle =
      (mw_component_handle *)calloc(1, sizeof(mw_component_handle));
  if (handle == NULL) {
    mw_set_error("out of memory");
    free(buffer);
    free(common_iface);
    free(cs_iface);
    free(callbacks_iface);
    return NULL;
  }
  handle->api = api;
  handle->log_sink = (mw_log_sink *)calloc(1, sizeof(mw_log_sink));
  if (handle->log_sink != NULL) {
    handle->log_sink->log_closure = log_closure;
    handle->log_sink->log_thunk = log_thunk;
  }
  handle->log_thunk = log_thunk;
  handle->log_closure = log_closure;

  int32_t failed = 0;
  mw_config config = api->config_new();
  if (config == NULL) {
    mw_set_error("wasmtime config could not be created");
    failed = 1;
  }
  if (!failed) {
    api->config_component_model(config, true);
    handle->engine = api->engine_new(config);
    if (handle->engine == NULL) {
      mw_set_error("wasmtime engine could not be created");
      failed = 1;
    }
  }
  if (!failed) {
    handle->component = NULL;
    mw_error error = api->component_new(handle->engine, buffer, (size_t)length,
                                        &handle->component);
    failed = mw_take_error(api, error, "component could not be compiled") != 0;
  }
  free(buffer);
  if (!failed) {
    handle->store = api->store_new(handle->engine, NULL, NULL);
    if (handle->store == NULL) {
      mw_set_error("wasmtime store could not be created");
      failed = 1;
    } else {
      handle->context = api->store_context(handle->store);
    }
  }
  if (!failed) {
    handle->linker = api->linker_new(handle->engine);
    if (handle->linker == NULL) {
      mw_set_error("wasmtime linker could not be created");
      failed = 1;
    }
  }
  if (!failed) {
    mw_linker_instance callbacks = NULL;
    mw_error error = api->linker_add_instance(
        api->linker_root(handle->linker), callbacks_iface,
        strlen(callbacks_iface), &callbacks);
    if (mw_take_error(api, error, "callbacks instance could not be defined") !=
        0) {
      failed = 1;
    } else {
      error = api->linker_add_func(callbacks, "log-message", 11, mw_log_callback,
                                   handle->log_sink, NULL);
      failed = mw_take_error(api, error,
                             "log-message callback could not be defined") != 0;
      if (!failed) {
        error = api->linker_add_func(callbacks, "clock-update", 12,
                                     mw_cs_clock_update_callback, handle, NULL);
        failed = mw_take_error(api, error,
                               "clock-update callback could not be defined") != 0;
      }
      if (!failed) {
        error = api->linker_add_func(callbacks, "lock-preemption", 15,
                                     mw_cs_lock_callback, handle, NULL);
        failed =
            mw_take_error(api, error,
                          "lock-preemption callback could not be defined") != 0;
      }
      if (!failed) {
        error = api->linker_add_func(callbacks, "unlock-preemption", 17,
                                     mw_cs_unlock_callback, handle, NULL);
        failed =
            mw_take_error(api, error,
                          "unlock-preemption callback could not be defined") != 0;
      }
    }
  }
  if (!failed) {
    mw_linker_instance intermediate = NULL;
    mw_error error = api->linker_add_instance(
        api->linker_root(handle->linker),
        "fmi:fmi3/intermediate-update-callbacks@3.0.0",
        strlen("fmi:fmi3/intermediate-update-callbacks@3.0.0"), &intermediate);
    if (mw_take_error(api, error,
                      "intermediate-update instance could not be defined") != 0) {
      failed = 1;
    } else {
      error = api->linker_add_func(intermediate, "intermediate-update", 19,
                                   mw_intermediate_update_callback, handle, NULL);
      failed = mw_take_error(api, error,
                             "intermediate-update callback could not be defined") != 0;
    }
  }
  if (!failed) {
    mw_error error = api->linker_trap_unknown(handle->linker, handle->component);
    failed = mw_take_error(api, error, "unknown imports could not be trapped") !=
             0;
  }
  if (!failed) {
    mw_error error = api->linker_instantiate(handle->linker, handle->context,
                                             handle->component,
                                             &handle->instance);
    failed = mw_take_error(api, error, "component could not be instantiated") !=
             0;
  if (!failed) {
    mw_linker_instance types_instance = NULL;
    mw_error error = api->linker_add_instance(
        api->linker_root(handle->linker), "fmi:fmi3/types@3.0.0",
        strlen("fmi:fmi3/types@3.0.0"), &types_instance);
    if (mw_take_error(api, error, "types instance could not be defined") != 0) {
      failed = 1;
    }
  }
  }

  mw_export_index cs = NULL;
  if (!failed) {
    cs = mw_lookup(handle, NULL, cs_iface);
    if (cs == NULL) {
      mw_set_errorf("co-simulation interface was not found", cs_iface);
      failed = 1;
    }
  }
  if (!failed) {
    failed = mw_find_func(handle, cs, "[static]co-simulation-instance.instantiate-co-simulation", &handle->set_float64) != 0;
  }
  if (!failed) {
    /* Instantiate first; the remaining methods come from the same interface. */
    mw_val args[8];
    memset(args, 0, sizeof(args));
    args[0] = mw_string_val("moonfmi");
    args[1] = mw_string_val_bytes(instantiation_token);
    args[2] = mw_string_val("");
    args[3].kind = MW_VAL_BOOL;
    args[4].kind = MW_VAL_BOOL;
    args[4].of.boolean = true;
    args[5].kind = MW_VAL_BOOL;
    args[6].kind = MW_VAL_BOOL;
    /* required-intermediate-variables: the host asks for none. */
    args[7].kind = MW_VAL_LIST;
    args[7].of.list.size = 0;
    args[7].of.list.data = args;
    mw_val result;
    memset(&result, 0, sizeof(result));
    mw_error error = api->func_call(&handle->set_float64, handle->context, args,
                                    8, &result, 1);
    failed = mw_take_error(api, error, "instantiate-co-simulation failed") != 0;
    if (!failed) {
      if (result.kind != MW_VAL_OPTION || result.of.option == NULL ||
          result.of.option->kind != MW_VAL_RESOURCE) {
        mw_set_error("instantiate-co-simulation returned no instance");
        failed = 1;
      } else {
        /* val_delete owns the option payload, so keep a clone. */
        memset(&handle->resource, 0, sizeof(handle->resource));
        handle->resource.kind = MW_VAL_RESOURCE;
        handle->resource.of.resource =
            api->resource_clone(result.of.option->of.resource);
      }
      api->val_delete(&result);
    }
  }
  if (!failed) {
    failed =
        mw_find_func(handle, cs, "[method]co-simulation-instance.set-float64",
                     &handle->set_float64) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.get-float64",
                     &handle->get_float64) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.do-step",
                     &handle->do_step) != 0 ||
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.enter-initialization-mode",
                     &handle->enter_initialization) != 0 ||
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.exit-initialization-mode",
                     &handle->exit_initialization) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.terminate",
                     &handle->terminate) != 0;
  }
  if (!failed) {
    failed =
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.get-fmu-state",
                     &handle->get_fmu_state) != 0 ||
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.set-fmu-state",
                     &handle->set_fmu_state) != 0;
  }
  if (!failed) {
    failed =
        mw_find_func(handle, cs, "[method]co-simulation-instance.set-int8",
                     &handle->set_int8) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.get-int8",
                     &handle->get_int8) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.set-int16",
                     &handle->set_int16) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.get-int16",
                     &handle->get_int16) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.set-int64",
                     &handle->set_int64) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.get-int64",
                     &handle->get_int64) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.set-uint8",
                     &handle->set_uint8) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.get-uint8",
                     &handle->get_uint8) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.set-uint16",
                     &handle->set_uint16) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.get-uint16",
                     &handle->get_uint16) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.set-uint32",
                     &handle->set_uint32) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.get-uint32",
                     &handle->get_uint32) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.set-uint64",
                     &handle->set_uint64) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.get-uint64",
                     &handle->get_uint64) != 0;
        mw_find_func(handle, cs, "[method]co-simulation-instance.set-float32",
                     &handle->set_float32) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.get-float32",
                     &handle->get_float32) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.set-int32",
                     &handle->set_int32) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.get-int32",
                     &handle->get_int32) != 0;
  }
  if (!failed) {
    failed =
        mw_find_func(handle, cs, "[method]co-simulation-instance.set-boolean",
                     &handle->set_boolean) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.get-boolean",
                     &handle->get_boolean) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.set-string",
                     &handle->set_string) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.get-string",
                     &handle->get_string) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.set-binary",
                     &handle->set_binary) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.get-binary",
                     &handle->get_binary) != 0;
  }
  if (!failed) {
    failed =
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.enter-event-mode",
                     &handle->enter_event_mode) != 0 ||
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.enter-step-mode",
                     &handle->enter_step_mode) != 0 ||
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.update-discrete-states",
                     &handle->update_discrete_states) != 0 ||
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.evaluate-discrete-states",
                     &handle->evaluate_discrete_states) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.reset",
                     &handle->reset) != 0 ||
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.set-debug-logging",
                     &handle->set_debug_logging) != 0;
  }
  if (!failed) {
    failed =
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.get-number-of-variable-dependencies",
                     &handle->get_dependency_count) != 0 ||
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.get-variable-dependencies",
                     &handle->get_variable_dependencies) != 0 ||
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.get-directional-derivative",
                     &handle->get_directional_derivative) != 0 ||
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.get-adjoint-derivative",
                     &handle->get_adjoint_derivative) != 0;
  }
  if (!failed) {
    failed =
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.enter-configuration-mode",
                     &handle->enter_configuration) != 0 ||
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.exit-configuration-mode",
                     &handle->exit_configuration) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.set-clock",
                     &handle->set_clock) != 0 ||
        mw_find_func(handle, cs, "[method]co-simulation-instance.get-clock",
                     &handle->get_clock) != 0;
  }
  if (!failed) {
    failed =
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.set-interval-decimal",
                     &handle->set_interval_decimal) != 0 ||
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.get-interval-decimal",
                     &handle->get_interval_decimal) != 0;
  }
  if (!failed) {
    failed =
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.set-shift-decimal",
                     &handle->set_shift_decimal) != 0 ||
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.get-shift-decimal",
                     &handle->get_shift_decimal) != 0;
  }
  if (!failed) {
    failed =
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.set-shift-fraction",
                     &handle->set_shift_fraction) != 0 ||
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.get-shift-fraction",
                     &handle->get_shift_fraction) != 0;
  }
  if (!failed) {
    failed =
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.set-interval-fraction",
                     &handle->set_interval_fraction) != 0 ||
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.get-interval-fraction",
                     &handle->get_interval_fraction) != 0 ||
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.set-input-derivatives",
                     &handle->set_input_derivatives) != 0 ||
        mw_find_func(handle, cs,
                     "[method]co-simulation-instance.get-output-derivatives",
                     &handle->get_output_derivatives) != 0;
  }
  /* `common.get-version` is optional for the driver; ignore failures here. */
  mw_export_index common = mw_lookup(handle, NULL, common_iface);
  if (common != NULL) {
    mw_func get_version;
    if (mw_find_func(handle, common, "get-version", &get_version) == 0) {
      mw_val version;
      memset(&version, 0, sizeof(version));
      mw_error error =
          api->func_call(&get_version, handle->context, NULL, 0, &version, 1);
      if (error == NULL) {
        api->val_delete(&version);
      } else {
        api->error_delete(error);
      }
    }
  }

  free(common_iface);
  free(cs_iface);
  free(callbacks_iface);
  if (failed) {
    if (handle->linker != NULL) {
      api->linker_delete(handle->linker);
    }
    if (handle->store != NULL) {
      api->store_delete(handle->store);
    }
    if (handle->component != NULL) {
      api->component_delete(handle->component);
    }
    if (handle->engine != NULL) {
      api->engine_delete(handle->engine);
    }
    free(handle->log_sink);
  free(handle);
    return NULL;
  }
  return handle;
}

static int32_t mw_call(mw_component_handle *handle, mw_func *func, mw_val *args,
                       size_t nargs, mw_val *results, size_t nresults,
                       const char *what) {
  if (handle == NULL) {
    mw_set_error("component handle is null");
    return -1;
  }
  mw_error error = handle->api->func_call(func, handle->context, args, nargs,
                                          results, nresults);
  return mw_take_error(handle->api, error, what);
}

int32_t moonfmi_wasmtime_enter_initialization(void *raw, double start,
                                              double stop) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val args[4];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_OPTION;
  args[2].kind = MW_VAL_F64;
  args[2].of.f64 = start;
  args[3].kind = MW_VAL_OPTION;
  mw_val stop_value;
  memset(&stop_value, 0, sizeof(stop_value));
  stop_value.kind = MW_VAL_F64;
  stop_value.of.f64 = stop;
  args[3].of.option = &stop_value;
  mw_val status;
  memset(&status, 0, sizeof(status));
  int32_t failed = mw_call(handle, &handle->enter_initialization, args, 4, &status, 1,
                           "enter-initialization-mode failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed =
        mw_status_ok(handle->api, &status, "enter-initialization-mode failed");
  }
  return failed;
}

int32_t moonfmi_wasmtime_exit_initialization(void *raw) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  mw_val status;
  memset(&status, 0, sizeof(status));
  int32_t failed = mw_call(handle, &handle->exit_initialization, &arg, 1, &status,
                           1, "exit-initialization-mode failed");
  handle->api->resource_delete(arg.of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "exit-initialization-mode failed");
  }
  return failed;
}
int32_t moonfmi_wasmtime_set_real(void *raw, uint32_t reference, double value) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val values[1];
  memset(values, 0, sizeof(values));
  values[0].kind = MW_VAL_F64;
  values[0].of.f64 = value;
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = 1;
  args[2].of.list.data = values;
  mw_val status;
  memset(&status, 0, sizeof(status));
  int32_t failed = mw_call(handle, &handle->set_float64, args, 3, &status, 1,
                           "set-float64 failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "set-float64 failed");
  }
  return failed;
}

double moonfmi_wasmtime_get_real(void *raw, uint32_t reference) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  int32_t failed = mw_call(handle, &handle->get_float64, args, 2, &result, 1,
                           "get-float64 failed");
  handle->api->resource_delete(args[0].of.resource);
  double value = 0.0;
  if (failed == 0) {
    if (result.kind != MW_VAL_RESULT || !result.of.result.is_ok ||
        result.of.result.val == NULL ||
        result.of.result.val->kind != MW_VAL_LIST ||
        result.of.result.val->of.list.size < 1) {
      mw_set_error("get-float64 returned no value");
    } else {
      mw_val *values = (mw_val *)result.of.result.val->of.list.data;
      if (values[0].kind == MW_VAL_F64) {
        value = values[0].of.f64;
      } else {
        mw_set_error("get-float64 returned a non-f64 value");
      }
    }
  }
  handle->api->val_delete(&result);
  return value;
}

int32_t moonfmi_wasmtime_do_step(void *raw, double current, double step) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val args[4];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_F64;
  args[1].of.f64 = current;
  args[2].kind = MW_VAL_F64;
  args[2].of.f64 = step;
  args[3].kind = MW_VAL_BOOL;
  mw_val result;
  memset(&result, 0, sizeof(result));
  int32_t failed = mw_call(handle, &handle->do_step, args, 4, &result, 1,
                           "do-step failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    if (result.kind != MW_VAL_RESULT || !result.of.result.is_ok) {
      mw_set_error("do-step returned an error");
      failed = -1;
    }
  }
  handle->api->val_delete(&result);
  return failed;
}

int32_t moonfmi_wasmtime_terminate(void *raw) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  mw_val status;
  memset(&status, 0, sizeof(status));
  int32_t failed =
      mw_call(handle, &handle->terminate, &arg, 1, &status, 1,
              "terminate failed");
  handle->api->resource_delete(arg.of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "terminate failed");
  }
  return failed;
}

void moonfmi_wasmtime_close(void *raw) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  if (handle == NULL) {
    return;
  }
  mw_api *api = handle->api;
  if (handle->resource.of.resource != NULL) {
    api->resource_drop(handle->context, handle->resource.of.resource);
    api->resource_delete(handle->resource.of.resource);
  }
  if (handle->linker != NULL) {
    api->linker_delete(handle->linker);
  }
  if (handle->store != NULL) {
    api->store_delete(handle->store);
  }
  if (handle->component != NULL) {
    api->component_delete(handle->component);
  }
  if (handle->engine != NULL) {
    api->engine_delete(handle->engine);
  }
  free(handle->log_sink);
  free(handle);
}

moonbit_bytes_t moonfmi_wasmtime_last_error(void) {
  return mw_bytes_from_text(mw_last_error);
}

void moonfmi_wasmtime_clear_error(void) {
  mw_last_error[0] = '\0';
}

/* ---- Model exchange ---------------------------------------------------- */

typedef struct mw_me_handle mw_me_handle;

struct mw_me_handle {
  mw_api *api;
  mw_log_sink *log_sink;
  mw_engine engine;
  mw_store store;
  mw_context context;
  mw_component component;
  mw_linker linker;
  mw_instance instance;
  mw_func set_time;
  mw_func set_states;
  mw_func get_states;
  mw_func get_derivatives;
  mw_func get_indicators;
  mw_func get_nominals;
  mw_func completed_step;
  mw_func enter_event;
  mw_func enter_continuous;
  mw_func update_discrete;
  mw_func set_float64;
  mw_func get_float64;
  mw_func enter_initialization;
  mw_func set_int32;
  mw_func get_int32;
  mw_func exit_initialization;
  mw_func set_boolean;
  mw_func get_boolean;
  mw_func set_debug_logging;
  mw_func set_string;
  mw_func get_string;
  mw_func set_binary;
  mw_func get_binary;
  mw_func reset;
  mw_func set_int8;
  mw_func get_int8;
  mw_func enter_configuration;
  mw_func set_int16;
  mw_func get_int16;
  mw_func exit_configuration;
  mw_func set_int64;
  mw_func get_int64;
  mw_func enter_step;
  mw_func set_uint8;
  mw_func get_uint8;
  mw_func evaluate_discrete;
  mw_func set_uint16;
  mw_func get_uint16;
  mw_func terminate;
  mw_func set_uint32;
  mw_func get_uint32;
  mw_func set_uint64;
  mw_func get_uint64;
  mw_func set_float32;
  mw_func get_float32;
  mw_func set_clock;
  mw_func get_clock;
  mw_val resource;
  mw_func get_dependency_count;
  mw_func get_directional_derivative;
  mw_func get_adjoint_derivative;
  double next_event_time;
  mw_func count_states;
  mw_func count_indicators;
  mw_func set_shift_fraction;
  mw_func get_variable_dependencies;
  mw_func get_shift_fraction;
  mw_func set_interval_fraction;
  mw_func get_interval_fraction;
  double last_f64;
  uint32_t last_value;
  uint32_t last_resolution;
  int32_t last_qualifier;
  uint64_t cached_resolution;
  mw_func get_output_derivatives;
  int32_t clock_updates;
  mw_func get_fmu_state;
  mw_func set_fmu_state;
  int32_t lock_count;
  mw_func set_shift_decimal;
  mw_func get_shift_decimal;
  int32_t unlock_count;
  mw_func set_interval_decimal;
  mw_func get_interval_decimal;
  void *log_closure;
  mw_log_thunk log_thunk;
};

static mw_error mw_me_clock_callback(void *data, mw_context context, const void *type, mw_val *args, size_t nargs, mw_val *results, size_t nresults) {
  (void)context; (void)type; (void)args; (void)nargs; (void)results; (void)nresults;
  ((mw_me_handle *)data)->clock_updates++;
  return NULL;
}

static mw_error mw_me_lock_callback(void *data, mw_context context, const void *type, mw_val *args, size_t nargs, mw_val *results, size_t nresults) {
  (void)context; (void)type; (void)args; (void)nargs; (void)results; (void)nresults;
  ((mw_me_handle *)data)->lock_count++;
  return NULL;
}

static mw_error mw_me_unlock_callback(void *data, mw_context context, const void *type, mw_val *args, size_t nargs, mw_val *results, size_t nresults) {
  (void)context; (void)type; (void)args; (void)nargs; (void)results; (void)nresults;
  ((mw_me_handle *)data)->unlock_count++;
  return NULL;
}

static int32_t mw_call_status_1(mw_me_handle *handle, mw_func *func,
                                mw_val *args, size_t nargs, const char *what) {
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = handle->api->func_call(func, handle->context, args, nargs,
                                          &status, 1);
  int32_t failed = mw_take_error(handle->api, error, what);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, what);
  }
  return failed;
}

void *moonfmi_wasmtime_open_me(moonbit_bytes_t path, moonbit_bytes_t common_name,
                               moonbit_bytes_t me_name,
                               moonbit_bytes_t callbacks_name, void *log_closure,
                               mw_log_thunk log_thunk,
                               moonbit_bytes_t instantiation_token) {
  mw_last_error[0] = '\0';
  mw_api *api = mw_api_load();
  if (api == NULL) {
    return NULL;
  }
  char *component_path = mw_copy_bytes(path);
  char *common_iface = mw_copy_bytes(common_name);
  char *me_iface = mw_copy_bytes(me_name);
  char *callbacks_iface = mw_copy_bytes(callbacks_name);
  if (component_path == NULL || common_iface == NULL || me_iface == NULL ||
      callbacks_iface == NULL) {
    mw_set_error("out of memory");
    free(component_path);
    free(common_iface);
    free(me_iface);
    free(callbacks_iface);
    return NULL;
  }
  FILE *file = fopen(component_path, "rb");
  if (file == NULL) {
    mw_set_errorf("component could not be opened", component_path);
    free(component_path);
    free(common_iface);
    free(me_iface);
    free(callbacks_iface);
    return NULL;
  }
  fseek(file, 0, SEEK_END);
  long length = ftell(file);
  fseek(file, 0, SEEK_SET);
  uint8_t *buffer = (uint8_t *)malloc((size_t)length);
  if (buffer == NULL ||
      fread(buffer, 1, (size_t)length, file) != (size_t)length) {
    mw_set_error("component could not be read");
    free(buffer);
    fclose(file);
    free(component_path);
    free(common_iface);
    free(me_iface);
    free(callbacks_iface);
    return NULL;
  }
  fclose(file);
  free(component_path);

  mw_me_handle *handle = (mw_me_handle *)calloc(1, sizeof(mw_me_handle));
  if (handle == NULL) {
    mw_set_error("out of memory");
    free(buffer);
    free(common_iface);
    free(me_iface);
    free(callbacks_iface);
    return NULL;
  }
  handle->api = api;
  handle->log_sink = (mw_log_sink *)calloc(1, sizeof(mw_log_sink));
  if (handle->log_sink != NULL) {
    handle->log_sink->log_closure = log_closure;
    handle->log_sink->log_thunk = log_thunk;
  }
  handle->log_thunk = log_thunk;
  handle->log_closure = log_closure;

  int32_t failed = 0;
  mw_config config = api->config_new();
  if (config == NULL) {
    mw_set_error("wasmtime config could not be created");
    failed = 1;
  }
  if (!failed) {
    api->config_component_model(config, true);
    handle->engine = api->engine_new(config);
    if (handle->engine == NULL) {
      mw_set_error("wasmtime engine could not be created");
      failed = 1;
    }
  }
  if (!failed) {
    mw_error error = api->component_new(handle->engine, buffer, (size_t)length,
                                        &handle->component);
    failed = mw_take_error(api, error, "component could not be compiled") != 0;
  }
  free(buffer);
  if (!failed) {
    handle->store = api->store_new(handle->engine, NULL, NULL);
    if (handle->store == NULL) {
      mw_set_error("wasmtime store could not be created");
      failed = 1;
    } else {
      handle->context = api->store_context(handle->store);
    }
  }
  if (!failed) {
    handle->linker = api->linker_new(handle->engine);
    if (handle->linker == NULL) {
      mw_set_error("wasmtime linker could not be created");
      failed = 1;
    }
  }
  if (!failed) {
    mw_linker_instance callbacks = NULL;
    mw_error error = api->linker_add_instance(
        api->linker_root(handle->linker), callbacks_iface,
        strlen(callbacks_iface), &callbacks);
    if (mw_take_error(api, error, "callbacks instance could not be defined") !=
        0) {
      failed = 1;
    } else {
      error = api->linker_add_func(callbacks, "log-message", 11, mw_log_callback,
                                   handle->log_sink, NULL);
      failed = mw_take_error(api, error,
                             "log-message callback could not be defined") != 0;

      if (!failed) {
        error = api->linker_add_func(callbacks, "clock-update", 12,
                                     mw_me_clock_callback, handle, NULL);
        failed = mw_take_error(api, error,
                               "clock-update callback could not be defined") != 0;
      }
      if (!failed) {
        error = api->linker_add_func(callbacks, "lock-preemption", 15,
                                     mw_me_lock_callback, handle, NULL);
        failed =
            mw_take_error(api, error,
                          "lock-preemption callback could not be defined") != 0;
      }
      if (!failed) {
        error = api->linker_add_func(callbacks, "unlock-preemption", 17,
                                     mw_me_unlock_callback, handle, NULL);
        failed =
            mw_take_error(api, error,
                          "unlock-preemption callback could not be defined") != 0;
      }
    }
  }
  if (!failed) {
    mw_error error = api->linker_trap_unknown(handle->linker, handle->component);
    failed = mw_take_error(api, error, "unknown imports could not be trapped") !=
             0;
  }
  if (!failed) {
    mw_error error = api->linker_instantiate(handle->linker, handle->context,
                                             handle->component,
                                             &handle->instance);
    failed = mw_take_error(api, error, "component could not be instantiated") !=
             0;
  }

  mw_export_index me = NULL;
  if (!failed) {
    me = api->instance_export_index(&handle->instance, handle->context, NULL,
                                    me_iface, strlen(me_iface));
    if (me == NULL) {
      mw_set_errorf("model-exchange interface was not found", me_iface);
      failed = 1;
    }
  }
  if (!failed) {
    mw_func ctor;
    if (mw_find_func((mw_component_handle *)handle, me,
                     "[static]model-exchange-instance.instantiate-model-exchange",
                     &ctor) != 0) {
      failed = 1;
    } else {
      mw_val args[5];
      memset(args, 0, sizeof(args));
      args[0] = mw_string_val("moonfmi");
    args[1] = mw_string_val_bytes(instantiation_token);
      args[2] = mw_string_val("");
      args[3].kind = MW_VAL_BOOL;
      args[4].kind = MW_VAL_BOOL;
      args[4].of.boolean = true;
      mw_val result;
      memset(&result, 0, sizeof(result));
      mw_error error =
          api->func_call(&ctor, handle->context, args, 5, &result, 1);
      failed = mw_take_error(api, error, "instantiate-model-exchange failed") !=
               0;
      if (!failed) {
        if (result.kind != MW_VAL_OPTION || result.of.option == NULL ||
            result.of.option->kind != MW_VAL_RESOURCE) {
          mw_set_error("instantiate-model-exchange returned no instance");
          failed = 1;
        } else {
          handle->resource.kind = MW_VAL_RESOURCE;
          handle->resource.of.resource =
              api->resource_clone(result.of.option->of.resource);
        }
        api->val_delete(&result);
      }
    }
  }
  if (!failed) {
    failed =
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-time",
                     &handle->set_time) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-continuous-states",
                     &handle->set_states) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-continuous-states",
                     &handle->get_states) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, me,
            "[method]model-exchange-instance.get-continuous-state-derivatives",
            &handle->get_derivatives) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-event-indicators",
                     &handle->get_indicators) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, me,
            "[method]model-exchange-instance.get-nominals-of-continuous-states",
            &handle->get_nominals) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.completed-integrator-step",
                     &handle->completed_step) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.enter-event-mode",
                     &handle->enter_event) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.enter-continuous-time-mode",
                     &handle->enter_continuous) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.update-discrete-states",
                     &handle->update_discrete) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-float64",
                     &handle->set_float64) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-float64",
                     &handle->get_float64) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-clock",
                     &handle->set_clock) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-clock",
                     &handle->get_clock) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, me,
            "[method]model-exchange-instance.enter-initialization-mode",
            &handle->enter_initialization) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, me,
            "[method]model-exchange-instance.exit-initialization-mode",
            &handle->exit_initialization) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.terminate",
                     &handle->terminate) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-int32",
                     &handle->set_int32) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-int32",
                     &handle->get_int32) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-debug-logging",
                     &handle->set_debug_logging) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.reset",
                     &handle->reset) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.enter-configuration-mode",
                     &handle->enter_configuration) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.exit-configuration-mode",
                     &handle->exit_configuration) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.enter-step-mode",
                     &handle->enter_step) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.evaluate-discrete-states",
                     &handle->evaluate_discrete) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-boolean",
                     &handle->set_boolean) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-boolean",
                     &handle->get_boolean) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-string",
                     &handle->set_string) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-string",
                     &handle->get_string) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-binary",
                     &handle->set_binary) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-binary",
                     &handle->get_binary) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-int8",
                     &handle->set_int8) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-int8",
                     &handle->get_int8) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-int16",
                     &handle->set_int16) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-int16",
                     &handle->get_int16) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-int64",
                     &handle->set_int64) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-int64",
                     &handle->get_int64) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-uint8",
                     &handle->set_uint8) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-uint8",
                     &handle->get_uint8) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-uint16",
                     &handle->set_uint16) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-uint16",
                     &handle->get_uint16) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-uint32",
                     &handle->set_uint32) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-uint32",
                     &handle->get_uint32) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-uint64",
                     &handle->set_uint64) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-uint64",
                     &handle->get_uint64) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-float32",
                     &handle->set_float32) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-float32",
                     &handle->get_float32) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-number-of-variable-dependencies",
                     &handle->get_dependency_count) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-directional-derivative",
                     &handle->get_directional_derivative) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-adjoint-derivative",
                     &handle->get_adjoint_derivative) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-number-of-continuous-states",
                     &handle->count_states) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-number-of-event-indicators",
                     &handle->count_indicators) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-output-derivatives",
                     &handle->get_output_derivatives) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-fmu-state",
                     &handle->get_fmu_state) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-fmu-state",
                     &handle->set_fmu_state) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-shift-decimal",
                     &handle->set_shift_decimal) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-shift-decimal",
                     &handle->get_shift_decimal) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-interval-decimal",
                     &handle->set_interval_decimal) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-interval-decimal",
                     &handle->get_interval_decimal) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-shift-fraction",
                     &handle->set_shift_fraction) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-shift-fraction",
                     &handle->get_shift_fraction) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.set-interval-fraction",
                     &handle->set_interval_fraction) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-interval-fraction",
                     &handle->get_interval_fraction) != 0 ||
        mw_find_func((mw_component_handle *)handle, me,
                     "[method]model-exchange-instance.get-variable-dependencies",
                     &handle->get_variable_dependencies) != 0;
  }
  free(common_iface);
  free(me_iface);
  free(callbacks_iface);
  if (failed) {
    if (handle->linker != NULL) {
      api->linker_delete(handle->linker);
    }
    if (handle->store != NULL) {
      api->store_delete(handle->store);
    }
    if (handle->component != NULL) {
      api->component_delete(handle->component);
    }
    if (handle->engine != NULL) {
      api->engine_delete(handle->engine);
    }
    free(handle->log_sink);
  free(handle);
    return NULL;
  }
  return handle;
}

static int32_t mw_me_status(mw_me_handle *handle, mw_func *func, mw_val *args,
                            size_t nargs, const char *what) {
  return mw_call_status_1(handle, func, args, nargs, what);
}

int32_t moonfmi_wasmtime_me_initialize(void *raw, double start, double stop) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  mw_val args[4];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_OPTION;
  args[2].kind = MW_VAL_F64;
  args[2].of.f64 = start;
  mw_val stop_value;
  memset(&stop_value, 0, sizeof(stop_value));
  stop_value.kind = MW_VAL_F64;
  stop_value.of.f64 = stop;
  args[3].kind = MW_VAL_OPTION;
  args[3].of.option = &stop_value;
  int32_t failed =
      mw_me_status(handle, &handle->enter_initialization, args, 4,
                   "enter-initialization-mode failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed != 0) {
    return failed;
  }
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  failed = mw_me_status(handle, &handle->exit_initialization, &arg, 1,
                        "exit-initialization-mode failed");
  handle->api->resource_delete(arg.of.resource);
  if (failed != 0) {
    return failed;
  }
  return failed;
}

int32_t moonfmi_wasmtime_me_set_time(void *raw, double time) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_F64;
  args[1].of.f64 = time;
  int32_t failed =
      mw_me_status(handle, &handle->set_time, args, 2, "set-time failed");
  handle->api->resource_delete(args[0].of.resource);
  return failed;
}

static int32_t mw_me_list_call(mw_me_handle *handle, mw_func *func,
                               mw_val *values, size_t count, mw_val *result,
                               const char *what) {
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = count;
  args[1].of.list.data = values;
  int32_t failed = mw_call((mw_component_handle *)handle, func, args, 2, result, 1, what);
  handle->api->resource_delete(args[0].of.resource);
  return failed;
}

int32_t moonfmi_wasmtime_me_set_states(void *raw, moonbit_bytes_t bytes,
                                       int32_t count) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  const double *values = (const double *)bytes;
  mw_val *vals = (mw_val *)calloc((size_t)count, sizeof(mw_val));
  if (vals == NULL) {
    mw_set_error("out of memory");
    return -1;
  }
  for (int32_t i = 0; i < count; i++) {
    vals[i].kind = MW_VAL_F64;
    vals[i].of.f64 = values[i];
  }
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = (size_t)count;
  args[1].of.list.data = vals;
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = handle->api->func_call(&handle->set_states, handle->context,
                                          args, 2, &status, 1);
  int32_t failed = mw_take_error(handle->api, error, "set-continuous-states failed");
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "set-continuous-states failed");
  }
  handle->api->resource_delete(args[0].of.resource);
  free(vals);
  return failed;
}

static int32_t mw_me_copy_list(mw_me_handle *handle, mw_func *func,
                               moonbit_bytes_t out, int32_t count,
                               const char *what) {
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  mw_error error =
      handle->api->func_call(func, handle->context, &arg, 1, &result, 1);
  int32_t failed = mw_take_error(handle->api, error, what);
  handle->api->resource_delete(arg.of.resource);
  if (failed == 0) {
    if (result.kind != MW_VAL_RESULT || !result.of.result.is_ok ||
        result.of.result.val == NULL ||
        result.of.result.val->kind != MW_VAL_LIST) {
      mw_set_errorf(what, "did not return a list");
      failed = -1;
    } else {
      mw_val *values = (mw_val *)result.of.result.val->of.list.data;
      size_t available = result.of.result.val->of.list.size;
      double *target = (double *)out;
      for (int32_t i = 0; i < count; i++) {
        target[i] = (size_t)i < available && values[i].kind == MW_VAL_F64
                        ? values[i].of.f64
                        : 0.0;
      }
    }
  }
  handle->api->val_delete(&result);
  return failed;
}

int32_t moonfmi_wasmtime_me_get_states(void *raw, moonbit_bytes_t out,
                                       int32_t count) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  return mw_me_copy_list(handle, &handle->get_states, out, count,
                         "get-continuous-states failed");
}

int32_t moonfmi_wasmtime_me_get_derivatives(void *raw, moonbit_bytes_t out,
                                            int32_t count) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  return mw_me_copy_list(handle, &handle->get_derivatives, out, count,
                         "get-continuous-state-derivatives failed");
}

int32_t moonfmi_wasmtime_me_get_indicators(void *raw, moonbit_bytes_t out,
                                           int32_t count) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  return mw_me_copy_list(handle, &handle->get_indicators, out, count,
                         "get-event-indicators failed");
}

int32_t moonfmi_wasmtime_me_get_nominals(void *raw, moonbit_bytes_t out,
                                         int32_t count) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  return mw_me_copy_list(handle, &handle->get_nominals, out, count,
                         "get-nominals-of-continuous-states failed");
}

int32_t moonfmi_wasmtime_me_enter_event_mode(void *raw) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  int32_t failed = mw_me_status(handle, &handle->enter_event, &arg, 1,
                                "enter-event-mode failed");
  handle->api->resource_delete(arg.of.resource);
  return failed;
}

int32_t moonfmi_wasmtime_me_completed_step(void *raw, int32_t no_state) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_BOOL;
  args[1].of.boolean = no_state != 0;
  mw_val result;
  memset(&result, 0, sizeof(result));
  int32_t failed = mw_call((mw_component_handle *)handle, &handle->completed_step, args, 2, &result, 1,
                           "completed-integrator-step failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed != 0) {
    return failed;
  }
  if (result.kind != MW_VAL_RESULT || !result.of.result.is_ok ||
      result.of.result.val == NULL ||
      result.of.result.val->kind != MW_VAL_RECORD) {
    mw_set_error("completed-integrator-step returned no record");
    handle->api->val_delete(&result);
    return -1;
  }
  mw_record_entry *entries =
      (mw_record_entry *)result.of.result.val->of.record.data;
  size_t count = result.of.result.val->of.record.size;
  int32_t flags = 0;
  if (count >= 2 && entries[0].val.kind == MW_VAL_BOOL &&
      entries[1].val.kind == MW_VAL_BOOL) {
    if (entries[0].val.of.boolean) {
      flags |= 1;
    }
    if (entries[1].val.of.boolean) {
      flags |= 2;
    }
  }
  handle->api->val_delete(&result);
  return flags;
}

int32_t moonfmi_wasmtime_me_update_discrete(void *raw) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  mw_val result;
  memset(&result, 0, sizeof(result));
  int32_t failed = mw_call((mw_component_handle *)handle, &handle->update_discrete, &arg, 1, &result, 1,
                           "update-discrete-states failed");
  handle->api->resource_delete(arg.of.resource);
  if (failed != 0) {
    return failed;
  }
  if (result.kind != MW_VAL_RESULT || !result.of.result.is_ok ||
      result.of.result.val == NULL ||
      result.of.result.val->kind != MW_VAL_RECORD) {
    mw_set_error("update-discrete-states returned no record");
    handle->api->val_delete(&result);
    return -1;
  }
  mw_record_entry *entries =
      (mw_record_entry *)result.of.result.val->of.record.data;
  size_t count = result.of.result.val->of.record.size;
  int32_t flags = 0;
  handle->next_event_time = 0.0;
  if (count >= 6) {
    if (entries[0].val.of.boolean) {
      flags |= 1;
    }
    if (entries[1].val.of.boolean) {
      flags |= 2;
    }
    if (entries[2].val.of.boolean) {
      flags |= 4;
    }
    if (entries[3].val.of.boolean) {
      flags |= 8;
    }
    if (entries[4].val.of.boolean) {
      flags |= 16;
    }
    if (entries[5].val.kind == MW_VAL_F64) {
      handle->next_event_time = entries[5].val.of.f64;
    }
  }
  handle->api->val_delete(&result);
  return flags;
}

double moonfmi_wasmtime_me_next_event_time(void *raw) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  return handle->next_event_time;
}

int32_t moonfmi_wasmtime_me_set_real(void *raw, uint32_t reference, double value) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val vals[1];
  memset(vals, 0, sizeof(vals));
  vals[0].kind = MW_VAL_F64;
  vals[0].of.f64 = value;
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = 1;
  args[2].of.list.data = vals;
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = handle->api->func_call(&handle->set_float64, handle->context,
                                          args, 3, &status, 1);
  int32_t failed = mw_take_error(handle->api, error, "set-float64 failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "set-float64 failed");
  }
  return failed;
}

double moonfmi_wasmtime_me_get_real(void *raw, uint32_t reference) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = handle->api->func_call(&handle->get_float64, handle->context,
                                          args, 2, &result, 1);
  int32_t failed = mw_take_error(handle->api, error, "get-float64 failed");
  handle->api->resource_delete(args[0].of.resource);
  double value = 0.0;
  if (failed == 0) {
    if (result.kind != MW_VAL_RESULT || !result.of.result.is_ok ||
        result.of.result.val == NULL ||
        result.of.result.val->kind != MW_VAL_LIST ||
        result.of.result.val->of.list.size < 1) {
      mw_set_error("get-float64 returned no value");
    } else {
      mw_val *values = (mw_val *)result.of.result.val->of.list.data;
      if (values[0].kind == MW_VAL_F64) {
        value = values[0].of.f64;
      } else {
        mw_set_error("get-float64 returned a non-f64 value");
      }
    }
  }
  handle->api->val_delete(&result);
  return value;
}

int32_t moonfmi_wasmtime_me_terminate(void *raw) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  int32_t failed =
      mw_me_status(handle, &handle->terminate, &arg, 1, "terminate failed");
  handle->api->resource_delete(arg.of.resource);
  return failed;
}

void moonfmi_wasmtime_me_close(void *raw) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  if (handle == NULL) {
    return;
  }
  mw_api *api = handle->api;
  if (handle->resource.of.resource != NULL) {
    api->resource_drop(handle->context, handle->resource.of.resource);
    api->resource_delete(handle->resource.of.resource);
  }
  if (handle->linker != NULL) {
    api->linker_delete(handle->linker);
  }
  if (handle->store != NULL) {
    api->store_delete(handle->store);
  }
  if (handle->component != NULL) {
    api->component_delete(handle->component);
  }
  if (handle->engine != NULL) {
    api->engine_delete(handle->engine);
  }
  free(handle->log_sink);
  free(handle);
}

int32_t moonfmi_wasmtime_me_set_state(void *raw, int32_t index, double value) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  mw_val vals[1];
  memset(vals, 0, sizeof(vals));
  vals[0].kind = MW_VAL_F64;
  vals[0].of.f64 = value;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vals;
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = handle->api->func_call(&handle->set_states, handle->context,
                                          args, 2, &status, 1);
  int32_t failed = mw_take_error(handle->api, error, "set-continuous-states failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "set-continuous-states failed");
  }
  (void)index;
  return failed;
}

static double mw_me_list_at(mw_me_handle *handle, mw_func *func, int32_t index,
                            const char *what, int32_t *failed) {
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error =
      handle->api->func_call(func, handle->context, &arg, 1, &result, 1);
  *failed = mw_take_error(handle->api, error, what);
  handle->api->resource_delete(arg.of.resource);
  double value = 0.0;
  if (*failed == 0) {
    if (result.kind != MW_VAL_RESULT || !result.of.result.is_ok ||
        result.of.result.val == NULL ||
        result.of.result.val->kind != MW_VAL_LIST ||
        (size_t)index >= result.of.result.val->of.list.size) {
      mw_set_errorf(what, "no value at that index");
      *failed = -1;
    } else {
      mw_val *values = (mw_val *)result.of.result.val->of.list.data;
      if (values[index].kind == MW_VAL_F64) {
        value = values[index].of.f64;
      } else {
        mw_set_errorf(what, "returned a non-f64 value");
        *failed = -1;
      }
    }
  }
  handle->api->val_delete(&result);
  return value;
}

double moonfmi_wasmtime_me_get_state(void *raw, int32_t index) {
  int32_t failed = 0;
  return mw_me_list_at((mw_me_handle *)raw, &((mw_me_handle *)raw)->get_states,
                       index, "get-continuous-states failed", &failed);
}

double moonfmi_wasmtime_me_get_derivative(void *raw, int32_t index) {
  int32_t failed = 0;
  return mw_me_list_at((mw_me_handle *)raw,
                       &((mw_me_handle *)raw)->get_derivatives, index,
                       "get-continuous-state-derivatives failed", &failed);
}

double moonfmi_wasmtime_me_get_indicator(void *raw, int32_t index) {
  int32_t failed = 0;
  return mw_me_list_at((mw_me_handle *)raw,
                       &((mw_me_handle *)raw)->get_indicators, index,
                       "get-event-indicators failed", &failed);
}

double moonfmi_wasmtime_me_get_nominal(void *raw, int32_t index) {
  int32_t failed = 0;
  return mw_me_list_at((mw_me_handle *)raw, &((mw_me_handle *)raw)->get_nominals,
                       index, "get-nominals-of-continuous-states failed", &failed);
}

int32_t moonfmi_wasmtime_me_enter_continuous(void *raw) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  int32_t failed = mw_me_status(handle, &handle->enter_continuous, &arg, 1,
                                "enter-continuous-time-mode failed");
  handle->api->resource_delete(arg.of.resource);
  return failed;
}

/* ---- Scheduled execution ---------------------------------------------- */

typedef struct mw_se_handle mw_se_handle;

struct mw_se_handle {
  mw_api *api;
  mw_log_sink *log_sink;
  mw_engine engine;
  mw_store store;
  mw_context context;
  mw_component component;
  mw_linker linker;
  mw_instance instance;
  mw_func set_clock;
  mw_func get_clock;
  mw_func get_interval;
  mw_func activate;
  mw_func set_float64;
  mw_func set_debug_logging;
  mw_func reset;
  mw_func enter_event;
  mw_func update_discrete;
  mw_func evaluate_discrete;
  mw_func enter_configuration;
  mw_func exit_configuration;
  mw_func set_shift_decimal;
  mw_func get_shift_decimal;
  mw_func set_interval_decimal;
  mw_func set_boolean;
  mw_func get_boolean;
  mw_func set_int32;
  mw_func get_int32;
  mw_func set_int64;
  mw_func get_int64;
  mw_func set_uint32;
  mw_func get_uint32;
  mw_func set_uint64;
  mw_func get_uint64;
  mw_func set_float32;
  mw_func get_float32;
  mw_func set_int8;
  mw_func get_int8;
  mw_func set_uint8;
  mw_func get_uint8;
  mw_func set_int16;
  mw_func get_int16;
  mw_func set_uint16;
  mw_func get_uint16;
  mw_func set_string;
  mw_func get_string;
  mw_func set_binary;
  mw_func get_binary;
  mw_func get_dependency_count;
  mw_func get_directional_derivative;
  mw_func get_adjoint_derivative;
  mw_func get_fmu_state;
  mw_func set_fmu_state;
  mw_func count_states;
  mw_func get_output_derivatives;
  mw_func get_variable_dependencies;
  mw_func set_shift_fraction;
  mw_func get_shift_fraction;
  mw_func set_interval_fraction;
  mw_func get_interval_fraction;
  double last_f64;
  uint32_t last_value;
  uint32_t last_resolution;
  int32_t last_qualifier;
  int64_t last_s64;
  uint64_t last_u64;
  double next_event_time;
  mw_func get_float64;
  mw_func enter_initialization;
  mw_func exit_initialization;
  mw_func terminate;
  mw_val resource;
  double interval;
  int32_t interval_qualifier;
  int32_t clock_updates;
  int32_t lock_count;
  int32_t unlock_count;
  void *log_closure;
  mw_log_thunk log_thunk;
};

static mw_error mw_clock_update_callback(void *data, mw_context context,
                                         const void *type, mw_val *args,
                                         size_t nargs, mw_val *results,
                                         size_t nresults) {
  (void)context; (void)type; (void)args; (void)nargs; (void)results;
  (void)nresults;
  ((mw_se_handle *)data)->clock_updates++;
  return NULL;
}

static mw_error mw_lock_preemption_callback(void *data, mw_context context,
                                            const void *type, mw_val *args,
                                            size_t nargs, mw_val *results,
                                            size_t nresults) {
  (void)context; (void)type; (void)args; (void)nargs; (void)results;
  (void)nresults;
  ((mw_se_handle *)data)->lock_count++;
  return NULL;
}

static mw_error mw_unlock_preemption_callback(void *data, mw_context context,
                                              const void *type, mw_val *args,
                                              size_t nargs, mw_val *results,
                                              size_t nresults) {
  (void)context; (void)type; (void)args; (void)nargs; (void)results;
  (void)nresults;
  ((mw_se_handle *)data)->unlock_count++;
  return NULL;
}
void *moonfmi_wasmtime_open_se(moonbit_bytes_t path, moonbit_bytes_t common_name,
                               moonbit_bytes_t se_name,
                               moonbit_bytes_t callbacks_name, void *log_closure,
                               mw_log_thunk log_thunk,
                               moonbit_bytes_t instantiation_token) {
  mw_last_error[0] = '\0';
  mw_api *api = mw_api_load();
  if (api == NULL) {
    return NULL;
  }
  char *component_path = mw_copy_bytes(path);
  char *common_iface = mw_copy_bytes(common_name);
  char *se_iface = mw_copy_bytes(se_name);
  char *callbacks_iface = mw_copy_bytes(callbacks_name);
  if (component_path == NULL || common_iface == NULL || se_iface == NULL ||
      callbacks_iface == NULL) {
    mw_set_error("out of memory");
    free(component_path);
    free(common_iface);
    free(se_iface);
    free(callbacks_iface);
    return NULL;
  }
  FILE *file = fopen(component_path, "rb");
  if (file == NULL) {
    mw_set_errorf("component could not be opened", component_path);
    free(component_path);
    free(common_iface);
    free(se_iface);
    free(callbacks_iface);
    return NULL;
  }
  fseek(file, 0, SEEK_END);
  long length = ftell(file);
  fseek(file, 0, SEEK_SET);
  uint8_t *buffer = (uint8_t *)malloc((size_t)length);
  if (buffer == NULL ||
      fread(buffer, 1, (size_t)length, file) != (size_t)length) {
    mw_set_error("component could not be read");
    free(buffer);
    fclose(file);
    free(component_path);
    free(common_iface);
    free(se_iface);
    free(callbacks_iface);
    return NULL;
  }
  fclose(file);
  free(component_path);

  mw_se_handle *handle = (mw_se_handle *)calloc(1, sizeof(mw_se_handle));
  if (handle == NULL) {
    mw_set_error("out of memory");
    free(buffer);
    free(common_iface);
    free(se_iface);
    free(callbacks_iface);
    return NULL;
  }
  handle->api = api;
  handle->log_sink = (mw_log_sink *)calloc(1, sizeof(mw_log_sink));
  if (handle->log_sink != NULL) {
    handle->log_sink->log_closure = log_closure;
    handle->log_sink->log_thunk = log_thunk;
  }
  handle->log_thunk = log_thunk;
  handle->log_closure = log_closure;

  int32_t failed = 0;
  mw_config config = api->config_new();
  if (config == NULL) {
    mw_set_error("wasmtime config could not be created");
    failed = 1;
  }
  if (!failed) {
    api->config_component_model(config, true);
    handle->engine = api->engine_new(config);
    if (handle->engine == NULL) {
      mw_set_error("wasmtime engine could not be created");
      failed = 1;
    }
  }
  if (!failed) {
    mw_error error = api->component_new(handle->engine, buffer, (size_t)length,
                                        &handle->component);
    failed = mw_take_error(api, error, "component could not be compiled") != 0;
  }
  free(buffer);
  if (!failed) {
    handle->store = api->store_new(handle->engine, NULL, NULL);
    if (handle->store == NULL) {
      mw_set_error("wasmtime store could not be created");
      failed = 1;
    } else {
      handle->context = api->store_context(handle->store);
    }
  }
  if (!failed) {
    handle->linker = api->linker_new(handle->engine);
    if (handle->linker == NULL) {
      mw_set_error("wasmtime linker could not be created");
      failed = 1;
    }
  }
  if (!failed) {
    mw_linker_instance callbacks = NULL;
    mw_error error = api->linker_add_instance(
        api->linker_root(handle->linker), callbacks_iface,
        strlen(callbacks_iface), &callbacks);
    if (mw_take_error(api, error, "callbacks instance could not be defined") !=
        0) {
      failed = 1;
    } else {
      error = api->linker_add_func(callbacks, "log-message", 11, mw_log_callback,
                                   handle->log_sink, NULL);
      failed = mw_take_error(api, error,
                             "log-message callback could not be defined") != 0;

      if (!failed) {
        error = api->linker_add_func(callbacks, "clock-update", 12,
                                     mw_clock_update_callback, handle, NULL);
        failed = mw_take_error(api, error,
                               "clock-update callback could not be defined") != 0;
      }
      if (!failed) {
        error = api->linker_add_func(callbacks, "lock-preemption", 15,
                                     mw_lock_preemption_callback, handle, NULL);
        failed =
            mw_take_error(api, error,
                          "lock-preemption callback could not be defined") != 0;
      }
      if (!failed) {
        error = api->linker_add_func(callbacks, "unlock-preemption", 17,
                                     mw_unlock_preemption_callback, handle, NULL);
        failed =
            mw_take_error(api, error,
                          "unlock-preemption callback could not be defined") != 0;
      }
    }
  }
  if (!failed) {
    mw_error error = api->linker_trap_unknown(handle->linker, handle->component);
    failed = mw_take_error(api, error, "unknown imports could not be trapped") !=
             0;
  }
  if (!failed) {
    mw_error error = api->linker_instantiate(handle->linker, handle->context,
                                             handle->component,
                                             &handle->instance);
    failed = mw_take_error(api, error, "component could not be instantiated") !=
             0;
  }

  mw_export_index se = NULL;
  if (!failed) {
    se = api->instance_export_index(&handle->instance, handle->context, NULL,
                                    se_iface, strlen(se_iface));
    if (se == NULL) {
      mw_set_errorf("scheduled-execution interface was not found", se_iface);
      failed = 1;
    }
  }
  if (!failed) {
    mw_func ctor;
    if (mw_find_func((mw_component_handle *)handle, se,
                     "[static]scheduled-execution-instance.instantiate-scheduled-execution",
                     &ctor) != 0) {
      failed = 1;
    } else {
      mw_val args[5];
      memset(args, 0, sizeof(args));
      args[0] = mw_string_val("moonfmi");
    args[1] = mw_string_val_bytes(instantiation_token);
      args[2] = mw_string_val("");
      args[3].kind = MW_VAL_BOOL;
      args[4].kind = MW_VAL_BOOL;
      args[4].of.boolean = true;
      mw_val result;
      memset(&result, 0, sizeof(result));
      mw_error error =
          api->func_call(&ctor, handle->context, args, 5, &result, 1);
      failed = mw_take_error(api, error,
                             "instantiate-scheduled-execution failed") != 0;
      if (!failed) {
        if (result.kind != MW_VAL_OPTION || result.of.option == NULL ||
            result.of.option->kind != MW_VAL_RESOURCE) {
          mw_set_error("instantiate-scheduled-execution returned no instance");
          failed = 1;
        } else {
          handle->resource.kind = MW_VAL_RESOURCE;
          handle->resource.of.resource =
              api->resource_clone(result.of.option->of.resource);
        }
        api->val_delete(&result);
      }
    }
  }
  if (!failed) {
    failed =
        mw_find_func((mw_component_handle *)handle, se,
                     "[method]scheduled-execution-instance.set-clock",
                     &handle->set_clock) != 0 ||
        mw_find_func((mw_component_handle *)handle, se,
                     "[method]scheduled-execution-instance.get-clock",
                     &handle->get_clock) != 0 ||
        mw_find_func((mw_component_handle *)handle, se,
                     "[method]scheduled-execution-instance.get-interval-decimal",
                     &handle->get_interval) != 0 ||
        mw_find_func((mw_component_handle *)handle, se,
                     "[method]scheduled-execution-instance.activate-model-partition",
                     &handle->activate) != 0 ||
        mw_find_func((mw_component_handle *)handle, se,
                     "[method]scheduled-execution-instance.set-float64",
                     &handle->set_float64) != 0 ||
        mw_find_func((mw_component_handle *)handle, se,
                     "[method]scheduled-execution-instance.get-float64",
                     &handle->get_float64) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.enter-initialization-mode",
            &handle->enter_initialization) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.exit-initialization-mode",
            &handle->exit_initialization) != 0 ||
        mw_find_func((mw_component_handle *)handle, se,
                     "[method]scheduled-execution-instance.terminate",
                     &handle->terminate) != 0 ||
        mw_find_func((mw_component_handle *)handle, se,
                     "[method]scheduled-execution-instance.set-debug-logging",
                     &handle->set_debug_logging) != 0 ||
        mw_find_func((mw_component_handle *)handle, se,
                     "[method]scheduled-execution-instance.reset",
                     &handle->reset) != 0 ||
        mw_find_func((mw_component_handle *)handle, se,
                     "[method]scheduled-execution-instance.enter-event-mode",
                     &handle->enter_event) != 0 ||
        mw_find_func((mw_component_handle *)handle, se,
                     "[method]scheduled-execution-instance.update-discrete-states",
                     &handle->update_discrete) != 0 ||
        mw_find_func((mw_component_handle *)handle, se,
                     "[method]scheduled-execution-instance.evaluate-discrete-states",
                     &handle->evaluate_discrete) != 0 ||
        mw_find_func((mw_component_handle *)handle, se,
                     "[method]scheduled-execution-instance.enter-configuration-mode",
                     &handle->enter_configuration) != 0 ||
        mw_find_func((mw_component_handle *)handle, se,
                     "[method]scheduled-execution-instance.exit-configuration-mode",
                     &handle->exit_configuration) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.set-shift-decimal",
            &handle->set_shift_decimal) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.set-boolean",
            &handle->set_boolean) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.get-boolean",
            &handle->get_boolean) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.set-int32",
            &handle->set_int32) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.get-int32",
            &handle->get_int32) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.set-int64",
            &handle->set_int64) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.get-int64",
            &handle->get_int64) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.set-uint32",
            &handle->set_uint32) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.get-uint32",
            &handle->get_uint32) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.set-uint64",
            &handle->set_uint64) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.get-uint64",
            &handle->get_uint64) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.set-float32",
            &handle->set_float32) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.get-float32",
            &handle->get_float32) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.set-int8",
            &handle->set_int8) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.get-int8",
            &handle->get_int8) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.set-uint8",
            &handle->set_uint8) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.get-uint8",
            &handle->get_uint8) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.set-int16",
            &handle->set_int16) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.get-int16",
            &handle->get_int16) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.set-uint16",
            &handle->set_uint16) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.get-uint16",
            &handle->get_uint16) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.set-string",
            &handle->set_string) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.get-string",
            &handle->get_string) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.set-binary",
            &handle->set_binary) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.get-binary",
            &handle->get_binary) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.get-number-of-variable-dependencies",
            &handle->get_dependency_count) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.get-directional-derivative",
            &handle->get_directional_derivative) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.get-adjoint-derivative",
            &handle->get_adjoint_derivative) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.get-fmu-state",
            &handle->get_fmu_state) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.set-fmu-state",
            &handle->set_fmu_state) != 0;
  }
  /* get-number-of-continuous-states and get-output-derivatives are not part
   * of the scheduled-execution interface; leave them unresolved (the call
   * guard reports a clear error) so a conforming component still opens. */
  if (!failed) {
    mw_find_func(
        (mw_component_handle *)handle, se,
        "[method]scheduled-execution-instance.get-number-of-continuous-states",
        &handle->count_states);
    mw_find_func(
        (mw_component_handle *)handle, se,
        "[method]scheduled-execution-instance.get-output-derivatives",
        &handle->get_output_derivatives);
    moonfmi_wasmtime_clear_error();
    failed =
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.get-variable-dependencies",
            &handle->get_variable_dependencies) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.get-shift-decimal",
            &handle->get_shift_decimal) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.set-interval-decimal",
            &handle->set_interval_decimal) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.set-shift-fraction",
            &handle->set_shift_fraction) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.get-shift-fraction",
            &handle->get_shift_fraction) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.set-interval-fraction",
            &handle->set_interval_fraction) != 0 ||
        mw_find_func(
            (mw_component_handle *)handle, se,
            "[method]scheduled-execution-instance.get-interval-fraction",
            &handle->get_interval_fraction) != 0;
  }
  free(common_iface);
  free(se_iface);
  free(callbacks_iface);
  if (failed) {
    if (handle->linker != NULL) {
      api->linker_delete(handle->linker);
    }
    if (handle->store != NULL) {
      api->store_delete(handle->store);
    }
    if (handle->component != NULL) {
      api->component_delete(handle->component);
    }
    if (handle->engine != NULL) {
      api->engine_delete(handle->engine);
    }
    free(handle->log_sink);
  free(handle);
    return NULL;
  }
  return handle;
}

static int32_t mw_se_call(mw_se_handle *handle, mw_func *func, mw_val *args,
                          size_t nargs, mw_val *results, size_t nresults,
                          const char *what) {
  mw_error error = handle->api->func_call(func, handle->context, args, nargs,
                                          results, nresults);
  return mw_take_error(handle->api, error, what);
}

int32_t moonfmi_wasmtime_se_initialize(void *raw, double start, double stop) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val args[4];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_OPTION;
  args[2].kind = MW_VAL_F64;
  args[2].of.f64 = start;
  mw_val stop_value;
  memset(&stop_value, 0, sizeof(stop_value));
  stop_value.kind = MW_VAL_F64;
  stop_value.of.f64 = stop;
  args[3].kind = MW_VAL_OPTION;
  args[3].of.option = &stop_value;
  mw_val status;
  memset(&status, 0, sizeof(status));
  int32_t failed = mw_se_call(handle, &handle->enter_initialization, args, 4,
                              &status, 1, "enter-initialization-mode failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "enter-initialization-mode failed");
  }
  if (failed != 0) {
    return failed;
  }
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  memset(&status, 0, sizeof(status));
  failed = mw_se_call(handle, &handle->exit_initialization, &arg, 1, &status, 1,
                      "exit-initialization-mode failed");
  handle->api->resource_delete(arg.of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "exit-initialization-mode failed");
  }
  return failed;
}

int32_t moonfmi_wasmtime_se_set_clock(void *raw, uint32_t reference,
                                      int32_t active) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val values[1];
  memset(values, 0, sizeof(values));
  values[0].kind = MW_VAL_BOOL;
  values[0].of.boolean = active != 0;
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = 1;
  args[2].of.list.data = values;
  mw_val status;
  memset(&status, 0, sizeof(status));
  int32_t failed =
      mw_se_call(handle, &handle->set_clock, args, 3, &status, 1, "set-clock failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "set-clock failed");
  }
  return failed;
}

int32_t moonfmi_wasmtime_se_get_clock(void *raw, uint32_t reference) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  int32_t failed =
      mw_se_call(handle, &handle->get_clock, args, 2, &result, 1, "get-clock failed");
  handle->api->resource_delete(args[0].of.resource);
  int32_t value = -1;
  if (failed == 0) {
    if (result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
        result.of.result.val != NULL &&
        result.of.result.val->kind == MW_VAL_LIST &&
        result.of.result.val->of.list.size >= 1) {
      mw_val *values = (mw_val *)result.of.result.val->of.list.data;
      value = values[0].kind == MW_VAL_BOOL && values[0].of.boolean ? 1 : 0;
    } else {
      mw_set_error("get-clock returned no value");
    }
  }
  handle->api->val_delete(&result);
  return value;
}

int32_t moonfmi_wasmtime_se_activate(void *raw, uint32_t reference,
                                     double activation_time) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_U32;
  args[1].of.u32 = reference;
  args[2].kind = MW_VAL_F64;
  args[2].of.f64 = activation_time;
  mw_val status;
  memset(&status, 0, sizeof(status));
  int32_t failed = mw_se_call(handle, &handle->activate, args, 3, &status, 1,
                              "activate-model-partition failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "activate-model-partition failed");
  }
  return failed;
}

int32_t moonfmi_wasmtime_se_interval(void *raw, uint32_t reference) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  int32_t failed = mw_se_call(handle, &handle->get_interval, args, 2, &result, 1,
                              "get-interval-decimal failed");
  handle->api->resource_delete(args[0].of.resource);
  handle->interval = 0.0;
  handle->interval_qualifier = 0;
  if (failed == 0) {
    if (result.kind != MW_VAL_RESULT || !result.of.result.is_ok ||
        result.of.result.val == NULL ||
        result.of.result.val->kind != MW_VAL_LIST ||
        result.of.result.val->of.list.size < 1) {
      mw_set_error("get-interval-decimal returned no value");
      failed = -1;
    } else {
      mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
      mw_val *fields = NULL;
      size_t field_count = 0;
      if (entries[0].kind == MW_VAL_TUPLE) {
        fields = (mw_val *)entries[0].of.list.data;
        field_count = entries[0].of.list.size;
      } else if (entries[0].kind == MW_VAL_RECORD) {
        mw_record_entry *raw = (mw_record_entry *)entries[0].of.record.data;
        static mw_val tuple_values[2];
        if (entries[0].of.record.size >= 2) {
          tuple_values[0] = raw[0].val;
          tuple_values[1] = raw[1].val;
          fields = tuple_values;
          field_count = 2;
        }
      }
      if (fields != NULL && field_count >= 2) {
        if (fields[0].kind == MW_VAL_F64) {
          handle->interval = fields[0].of.f64;
        }
        if (fields[1].kind == MW_VAL_ENUM) {
          const char *name = (const char *)fields[1].of.enumeration.data;
          size_t len = fields[1].of.enumeration.size;
          if (len == 16 && memcmp(name, "interval-changed", 16) == 0) {
            handle->interval_qualifier = 2;
          } else if (len == 18 && memcmp(name, "interval-unchanged", 18) == 0) {
            handle->interval_qualifier = 1;
          } else {
            handle->interval_qualifier = 0;
          }
        }
      } else {
        mw_set_error("get-interval-decimal returned no tuple");
        failed = -1;
      }
    }
  }
  handle->api->val_delete(&result);
  return failed;
}

double moonfmi_wasmtime_se_interval_value(void *raw) {
  return ((mw_se_handle *)raw)->interval;
}

int32_t moonfmi_wasmtime_se_interval_qualifier(void *raw) {
  return ((mw_se_handle *)raw)->interval_qualifier;
}

int32_t moonfmi_wasmtime_se_set_real(void *raw, uint32_t reference,
                                     double value) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val values[1];
  memset(values, 0, sizeof(values));
  values[0].kind = MW_VAL_F64;
  values[0].of.f64 = value;
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = 1;
  args[2].of.list.data = values;
  mw_val status;
  memset(&status, 0, sizeof(status));
  int32_t failed = mw_se_call(handle, &handle->set_float64, args, 3, &status, 1,
                              "set-float64 failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "set-float64 failed");
  }
  return failed;
}

double moonfmi_wasmtime_se_get_real(void *raw, uint32_t reference) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  int32_t failed = mw_se_call(handle, &handle->get_float64, args, 2, &result, 1,
                              "get-float64 failed");
  handle->api->resource_delete(args[0].of.resource);
  double value = 0.0;
  if (failed == 0) {
    if (result.kind != MW_VAL_RESULT || !result.of.result.is_ok ||
        result.of.result.val == NULL ||
        result.of.result.val->kind != MW_VAL_LIST ||
        result.of.result.val->of.list.size < 1) {
      mw_set_error("get-float64 returned no value");
    } else {
      mw_val *values = (mw_val *)result.of.result.val->of.list.data;
      if (values[0].kind == MW_VAL_F64) {
        value = values[0].of.f64;
      } else {
        mw_set_error("get-float64 returned a non-f64 value");
      }
    }
  }
  handle->api->val_delete(&result);
  return value;
}

int32_t moonfmi_wasmtime_se_terminate(void *raw) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  mw_val status;
  memset(&status, 0, sizeof(status));
  int32_t failed =
      mw_se_call(handle, &handle->terminate, &arg, 1, &status, 1,
                 "terminate failed");
  handle->api->resource_delete(arg.of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "terminate failed");
  }
  return failed;
}

void moonfmi_wasmtime_se_close(void *raw) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  if (handle == NULL) {
    return;
  }
  mw_api *api = handle->api;
  if (handle->resource.of.resource != NULL) {
    api->resource_drop(handle->context, handle->resource.of.resource);
    api->resource_delete(handle->resource.of.resource);
  }
  if (handle->linker != NULL) {
    api->linker_delete(handle->linker);
  }
  if (handle->store != NULL) {
    api->store_delete(handle->store);
  }
  if (handle->component != NULL) {
    api->component_delete(handle->component);
  }
  if (handle->engine != NULL) {
    api->engine_delete(handle->engine);
  }
  free(handle->log_sink);
  free(handle);
}


int32_t moonfmi_wasmtime_se_clock_updates(void *raw) {
  return ((mw_se_handle *)raw)->clock_updates;
}

int32_t moonfmi_wasmtime_se_lock_count(void *raw) {
  return ((mw_se_handle *)raw)->lock_count;
}

int32_t moonfmi_wasmtime_se_unlock_count(void *raw) {
  return ((mw_se_handle *)raw)->unlock_count;
}

int32_t moonfmi_wasmtime_intermediate_updates(void *raw) {
  return ((mw_component_handle *)raw)->intermediate_updates;
}

int32_t moonfmi_wasmtime_save_state(void *raw, moonbit_bytes_t out,
                                    int32_t capacity) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  if (handle == NULL || handle->get_fmu_state.private3 == NULL) {
    mw_set_error("state capture is not supported by this component");
    return -1;
  }
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = handle->api->func_call(&handle->get_fmu_state,
                                          handle->context, &arg, 1, &result, 1);
  int32_t failed = mw_take_error(handle->api, error, "get-fmu-state failed");
  handle->api->resource_delete(arg.of.resource);
  int32_t length = -1;
  if (failed == 0) {
    if (result.kind != MW_VAL_RESULT || !result.of.result.is_ok ||
        result.of.result.val == NULL ||
        result.of.result.val->kind != MW_VAL_LIST) {
      mw_set_error("get-fmu-state returned no bytes");
    } else {
      size_t size = result.of.result.val->of.list.size;
      mw_val *values = (mw_val *)result.of.result.val->of.list.data;
      if (size > (size_t)capacity) {
        mw_set_error("state buffer is too small");
      } else {
        uint8_t *target = (uint8_t *)out;
        for (size_t i = 0; i < size; i++) {
          target[i] = values[i].kind == MW_VAL_U8 ? values[i].of.u8 : 0;
        }
        length = (int32_t)size;
      }
    }
  }
  handle->api->val_delete(&result);
  return length;
}

int32_t moonfmi_wasmtime_restore_state(void *raw, moonbit_bytes_t data,
                                       int32_t length) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  if (handle == NULL || handle->set_fmu_state.private3 == NULL) {
    mw_set_error("state restore is not supported by this component");
    return -1;
  }
  mw_val *values = (mw_val *)calloc((size_t)length, sizeof(mw_val));
  if (values == NULL) {
    mw_set_error("out of memory");
    return -1;
  }
  const uint8_t *bytes = (const uint8_t *)data;
  for (int32_t i = 0; i < length; i++) {
    values[i].kind = MW_VAL_U8;
    values[i].of.u8 = bytes[i];
  }
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = (size_t)length;
  args[1].of.list.data = values;
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = handle->api->func_call(&handle->set_fmu_state, handle->context,
                                          args, 2, &status, 1);
  int32_t failed = mw_take_error(handle->api, error, "set-fmu-state failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "set-fmu-state failed");
  }
  free(values);
  return failed;
}

int32_t moonfmi_wasmtime_set_int32(void *raw, uint32_t reference, int32_t value) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val values[1];
  memset(values, 0, sizeof(values));
  values[0].kind = MW_VAL_S32;
  values[0].of.s32 = value;
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = 1;
  args[2].of.list.data = values;
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = handle->api->func_call(&handle->set_int32, handle->context,
                                          args, 3, &status, 1);
  int32_t failed = mw_take_error(handle->api, error, "set-int32 failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "set-int32 failed");
  }
  return failed;
}

int32_t moonfmi_wasmtime_get_int32(void *raw, uint32_t reference) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = handle->api->func_call(&handle->get_int32, handle->context,
                                          args, 2, &result, 1);
  int32_t failed = mw_take_error(handle->api, error, "get-int32 failed");
  handle->api->resource_delete(args[0].of.resource);
  int32_t value = 0;
  if (failed == 0) {
    if (result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
        result.of.result.val != NULL &&
        result.of.result.val->kind == MW_VAL_LIST &&
        result.of.result.val->of.list.size >= 1) {
      mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
      if (entries[0].kind == MW_VAL_S32) {
        value = entries[0].of.s32;
      } else {
        mw_set_error("get-int32 returned a non-s32 value");
      }
    } else {
      mw_set_error("get-int32 returned no value");
    }
  }
  handle->api->val_delete(&result);
  return value;
}

static int32_t mw_cs_list_op(mw_component_handle *handle, mw_func *func,
                             uint32_t reference, mw_val *input,
                             mw_val *output) {
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[3];
  size_t nargs = 2;
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  if (input != NULL) {
    args[2].kind = MW_VAL_LIST;
    args[2].of.list.size = 1;
    args[2].of.list.data = input;
    nargs = 3;
  }
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = handle->api->func_call(func, handle->context, args, nargs,
                                          &result, 1);
  int32_t failed = mw_take_error(handle->api, error, "typed call failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    if (input != NULL) {
      failed = mw_status_ok(handle->api, &result, "typed call failed");
    } else if (result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
               result.of.result.val != NULL &&
               result.of.result.val->kind == MW_VAL_LIST &&
               result.of.result.val->of.list.size >= 1) {
      mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
      *output = entries[0];
    } else {
      mw_set_error("typed call returned no value");
      failed = -1;
    }
  }
  if (input == NULL) {
    /* Keep the payload alive by copying it before deleting the result. */
    handle->api->val_delete(&result);
  } else {
    handle->api->val_delete(&result);
  }
  return failed;
}

int32_t moonfmi_wasmtime_set_boolean(void *raw, uint32_t reference,
                                     int32_t value) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val input;
  memset(&input, 0, sizeof(input));
  input.kind = MW_VAL_BOOL;
  input.of.boolean = value != 0;
  return mw_cs_list_op(handle, &handle->set_boolean, reference, &input, NULL);
}

int32_t moonfmi_wasmtime_get_boolean(void *raw, uint32_t reference) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val output;
  memset(&output, 0, sizeof(output));
  int32_t failed =
      mw_cs_list_op(handle, &handle->get_boolean, reference, NULL, &output);
  if (failed != 0 || output.kind != MW_VAL_BOOL) {
    mw_set_error("get-boolean returned no value");
    return -1;
  }
  return output.of.boolean ? 1 : 0;
}

int32_t moonfmi_wasmtime_set_string(void *raw, uint32_t reference,
                                    moonbit_bytes_t text) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  int32_t length = Moonbit_array_length(text);
  uint8_t *copy = (uint8_t *)malloc((size_t)(length > 0 ? length : 1));
  if (copy == NULL) {
    mw_set_error("out of memory");
    return -1;
  }
  if (length > 0) {
    memcpy(copy, text, (size_t)length);
  }
  mw_val input;
  memset(&input, 0, sizeof(input));
  input.kind = MW_VAL_STRING;
  input.of.string.size = (size_t)length;
  input.of.string.data = copy;
  int32_t failed =
      mw_cs_list_op(handle, &handle->set_string, reference, &input, NULL);
  free(copy);
  return failed;
}

moonbit_bytes_t moonfmi_wasmtime_get_string(void *raw, uint32_t reference) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = handle->api->func_call(&handle->get_string, handle->context,
                                          args, 2, &result, 1);
  int32_t failed = mw_take_error(handle->api, error, "get-string failed");
  handle->api->resource_delete(args[0].of.resource);
  moonbit_bytes_t bytes = moonbit_make_bytes(0, 0);
  if (failed == 0 && result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_LIST &&
      result.of.result.val->of.list.size >= 1) {
    mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
    if (entries[0].kind == MW_VAL_STRING) {
      bytes = moonbit_make_bytes((int32_t)entries[0].of.string.size, 0);
      if (entries[0].of.string.size > 0) {
        memcpy(bytes, entries[0].of.string.data, entries[0].of.string.size);
      }
    } else {
      mw_set_error("get-string returned a non-string value");
    }
  } else if (failed == 0) {
    mw_set_error("get-string returned no value");
  }
  handle->api->val_delete(&result);
  return bytes;
}
int32_t moonfmi_wasmtime_set_binary(void *raw, uint32_t reference,
                                    moonbit_bytes_t data) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  int32_t length = Moonbit_array_length(data);
  mw_val *bytes = (mw_val *)calloc((size_t)(length > 0 ? length : 1),
                                   sizeof(mw_val));
  if (bytes == NULL) {
    mw_set_error("out of memory");
    return -1;
  }
  const uint8_t *source = (const uint8_t *)data;
  for (int32_t i = 0; i < length; i++) {
    bytes[i].kind = MW_VAL_U8;
    bytes[i].of.u8 = source[i];
  }
  mw_val inner;
  memset(&inner, 0, sizeof(inner));
  inner.kind = MW_VAL_LIST;
  inner.of.list.size = (size_t)length;
  inner.of.list.data = bytes;
  int32_t failed =
      mw_cs_list_op(handle, &handle->set_binary, reference, &inner, NULL);
  free(bytes);
  return failed;
}

moonbit_bytes_t moonfmi_wasmtime_get_binary(void *raw, uint32_t reference) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = handle->api->func_call(&handle->get_binary, handle->context,
                                          args, 2, &result, 1);
  int32_t failed = mw_take_error(handle->api, error, "get-binary failed");
  handle->api->resource_delete(args[0].of.resource);
  moonbit_bytes_t bytes = moonbit_make_bytes(0, 0);
  if (failed == 0 && result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_LIST &&
      result.of.result.val->of.list.size >= 1) {
    mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
    if (entries[0].kind == MW_VAL_LIST) {
      size_t size = entries[0].of.list.size;
      mw_val *values = (mw_val *)entries[0].of.list.data;
      bytes = moonbit_make_bytes((int32_t)size, 0);
      uint8_t *target = (uint8_t *)bytes;
      for (size_t i = 0; i < size; i++) {
        target[i] = values[i].kind == MW_VAL_U8 ? values[i].of.u8 : 0;
      }
    } else {
      mw_set_error("get-binary returned a non-list value");
    }
  } else if (failed == 0) {
    mw_set_error("get-binary returned no value");
  }
  handle->api->val_delete(&result);
  return bytes;
}


static int32_t mw_cs_status0(mw_component_handle *handle, mw_func *func,
                             const char *what) {
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error =
      handle->api->func_call(func, handle->context, &arg, 1, &status, 1);
  int32_t failed = mw_take_error(handle->api, error, what);
  handle->api->resource_delete(arg.of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, what);
  }
  return failed;
}

int32_t moonfmi_wasmtime_enter_event_mode(void *raw) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  return mw_cs_status0(handle, &handle->enter_event_mode,
                       "enter-event-mode failed");
}

int32_t moonfmi_wasmtime_enter_step_mode(void *raw) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  return mw_cs_status0(handle, &handle->enter_step_mode,
                       "enter-step-mode failed");
}

int32_t moonfmi_wasmtime_evaluate_discrete_states(void *raw) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  return mw_cs_status0(handle, &handle->evaluate_discrete_states,
                       "evaluate-discrete-states failed");
}

int32_t moonfmi_wasmtime_reset(void *raw) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  return mw_cs_status0(handle, &handle->reset, "reset failed");
}

int32_t moonfmi_wasmtime_set_debug_logging(void *raw, int32_t logging_on,
                                           moonbit_bytes_t categories,
                                           int32_t count) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  return mw_g_debug_logging(handle->api, handle->context, &handle->resource,
                            &handle->set_debug_logging, logging_on, categories,
                            count, "set-debug-logging failed");
}

int32_t moonfmi_wasmtime_update_discrete_states(void *raw) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = handle->api->func_call(&handle->update_discrete_states,
                                          handle->context, &arg, 1, &result, 1);
  int32_t failed = mw_take_error(handle->api, error,
                                 "update-discrete-states failed");
  handle->api->resource_delete(arg.of.resource);
  int32_t flags = -1;
  if (failed == 0) {
    if (result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
        result.of.result.val != NULL &&
        result.of.result.val->kind == MW_VAL_RECORD &&
        result.of.result.val->of.record.size >= 6) {
      mw_record_entry *entries =
          (mw_record_entry *)result.of.result.val->of.record.data;
      flags = 0;
      if (entries[0].val.of.boolean) {
        flags |= 1;
      }
      if (entries[1].val.of.boolean) {
        flags |= 2;
      }
      if (entries[2].val.of.boolean) {
        flags |= 4;
      }
      if (entries[3].val.of.boolean) {
        flags |= 8;
      }
      if (entries[4].val.of.boolean) {
        flags |= 16;
      }
    } else {
      mw_set_error("update-discrete-states returned no record");
    }
  }
  handle->api->val_delete(&result);
  return flags;
}


int32_t moonfmi_wasmtime_set_float32(void *raw, uint32_t reference, float value) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val values[1];
  memset(values, 0, sizeof(values));
  values[0].kind = MW_VAL_F32;
  values[0].of.f32 = value;
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = 1;
  args[2].of.list.data = values;
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = handle->api->func_call(&handle->set_float32, handle->context,
                                          args, 3, &status, 1);
  int32_t failed = mw_take_error(handle->api, error, "set-float32 failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "set-float32 failed");
  }
  return failed;
}

float moonfmi_wasmtime_get_float32(void *raw, uint32_t reference) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = handle->api->func_call(&handle->get_float32, handle->context,
                                          args, 2, &result, 1);
  int32_t failed = mw_take_error(handle->api, error, "get-float32 failed");
  handle->api->resource_delete(args[0].of.resource);
  float value = 0.0f;
  if (failed == 0) {
    if (result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
        result.of.result.val != NULL &&
        result.of.result.val->kind == MW_VAL_LIST &&
        result.of.result.val->of.list.size >= 1) {
      mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
      if (entries[0].kind == MW_VAL_F32) {
        value = entries[0].of.f32;
      } else {
        mw_set_error("get-float32 returned a non-f32 value");
      }
    } else {
      mw_set_error("get-float32 returned no value");
    }
  }
  handle->api->val_delete(&result);
  return value;
}

static void mw_int_assign(mw_val *val, uint8_t kind, int64_t value) {
  val->kind = kind;
  switch (kind) {
    case MW_VAL_S8: val->of.s8 = (int8_t)value; break;
    case MW_VAL_S16: val->of.s16 = (int16_t)value; break;
    case MW_VAL_S32: val->of.s32 = (int32_t)value; break;
    case MW_VAL_S64: val->of.s64 = (int64_t)value; break;
    case MW_VAL_U8: val->of.u8 = (uint8_t)value; break;
    case MW_VAL_U16: val->of.u16 = (uint16_t)value; break;
    case MW_VAL_U32: val->of.u32 = (uint32_t)value; break;
    case MW_VAL_U64: val->of.u64 = (uint64_t)value; break;
    default: break;
  }
}

static int64_t mw_int_read(const mw_val *val) {
  switch (val->kind) {
    case MW_VAL_S8: return val->of.s8;
    case MW_VAL_S16: return val->of.s16;
    case MW_VAL_S32: return val->of.s32;
    case MW_VAL_S64: return val->of.s64;
    case MW_VAL_U8: return val->of.u8;
    case MW_VAL_U16: return val->of.u16;
    case MW_VAL_U32: return val->of.u32;
    case MW_VAL_U64: return (int64_t)val->of.u64;
    default: return 0;
  }
}

static int32_t mw_cs_int_set(mw_component_handle *handle, mw_func *func,
                             uint32_t reference, uint8_t kind, int64_t value) {
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val values[1];
  memset(values, 0, sizeof(values));
  mw_int_assign(&values[0], kind, value);
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = 1;
  args[2].of.list.data = values;
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = handle->api->func_call(func, handle->context, args, 3,
                                          &status, 1);
  int32_t failed = mw_take_error(handle->api, error, "integer set failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "integer set failed");
  }
  return failed;
}

static int64_t mw_cs_int_get(mw_component_handle *handle, mw_func *func,
                             uint32_t reference, int32_t *failed) {
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = handle->api->func_call(func, handle->context, args, 2,
                                          &result, 1);
  *failed = mw_take_error(handle->api, error, "integer get failed");
  handle->api->resource_delete(args[0].of.resource);
  int64_t value = 0;
  if (*failed == 0) {
    if (result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
        result.of.result.val != NULL &&
        result.of.result.val->kind == MW_VAL_LIST &&
        result.of.result.val->of.list.size >= 1) {
      mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
      value = mw_int_read(&entries[0]);
    } else {
      mw_set_error("integer get returned no value");
      *failed = -1;
    }
  }
  handle->api->val_delete(&result);
  return value;
}

#define MW_INT_FUNCS(name, kind)                                               \
  int32_t moonfmi_wasmtime_set_##name(void *raw, uint32_t reference,           \
                                      int64_t value) {                          \
    mw_component_handle *handle = (mw_component_handle *)raw;                   \
    return mw_cs_int_set(handle, &handle->set_##name, reference, kind, value);  \
  }                                                                             \
  int64_t moonfmi_wasmtime_get_##name(void *raw, uint32_t reference) {          \
    mw_component_handle *handle = (mw_component_handle *)raw;                   \
    int32_t failed = 0;                                                         \
    return mw_cs_int_get(handle, &handle->get_##name, reference, &failed);      \
  }

MW_INT_FUNCS(int8, MW_VAL_S8)
MW_INT_FUNCS(int16, MW_VAL_S16)
MW_INT_FUNCS(int64, MW_VAL_S64)
MW_INT_FUNCS(uint8, MW_VAL_U8)
MW_INT_FUNCS(uint16, MW_VAL_U16)
MW_INT_FUNCS(uint32, MW_VAL_U32)
MW_INT_FUNCS(uint64, MW_VAL_U64)

uint64_t moonfmi_wasmtime_dependency_count(void *raw, uint32_t reference) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_U32;
  args[1].of.u32 = reference;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = handle->api->func_call(&handle->get_dependency_count,
                                          handle->context, args, 2, &result, 1);
  uint64_t value = 0;
  if (mw_take_error(handle->api, error, "dependency count failed") == 0 &&
      result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL && result.of.result.val->kind == MW_VAL_U64) {
    value = result.of.result.val->of.u64;
  } else if (result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
             result.of.result.val != NULL) {
    /* u64 may be lifted as U64; keep a defensive read. */
    value = (uint64_t)result.of.result.val->of.u64;
  }
  handle->api->resource_delete(args[0].of.resource);
  handle->api->val_delete(&result);
  return value;
}

static int32_t mw_cs_derivative_values(
    mw_component_handle *handle, mw_func *func, const uint32_t *unknowns,
    int32_t n_unknowns, const uint32_t *knowns, int32_t n_knowns,
    const double *seed, int32_t n_seed, double *out, int32_t capacity,
    int32_t *count) {
  return mw_g_derivative(handle->api, handle->context, &handle->resource, func,
                         unknowns, n_unknowns, knowns, n_knowns, seed, n_seed,
                         out, capacity, count, "derivative failed");
}

int32_t moonfmi_wasmtime_directional_derivative_values(
    void *raw, const uint32_t *unknowns, int32_t n_unknowns,
    const uint32_t *knowns, int32_t n_knowns, const double *seed,
    int32_t n_seed, double *out, int32_t capacity) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  int32_t count = 0;
  int32_t failed =
      mw_cs_derivative_values(handle, &handle->get_directional_derivative,
                              unknowns, n_unknowns, knowns, n_knowns, seed,
                              n_seed, out, capacity, &count);
  return failed == 0 ? count : -1;
}

int32_t moonfmi_wasmtime_adjoint_derivative_values(
    void *raw, const uint32_t *unknowns, int32_t n_unknowns,
    const uint32_t *knowns, int32_t n_knowns, const double *seed,
    int32_t n_seed, double *out, int32_t capacity) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  int32_t count = 0;
  int32_t failed = mw_cs_derivative_values(
      handle, &handle->get_adjoint_derivative, unknowns, n_unknowns, knowns,
      n_knowns, seed, n_seed, out, capacity, &count);
  return failed == 0 ? count : -1;
}

double moonfmi_wasmtime_directional_derivative(void *raw, double seed) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  uint32_t unknown = 2;
  uint32_t known = 0;
  double out[1] = {0.0};
  int32_t count = 0;
  if (mw_cs_derivative_values(handle, &handle->get_directional_derivative,
                              &unknown, 1, &known, 1, &seed, 1, out, 1,
                              &count) != 0 ||
      count < 1) {
    return 0.0;
  }
  return out[0];
}

double moonfmi_wasmtime_adjoint_derivative(void *raw, double seed) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  uint32_t unknown = 2;
  uint32_t known = 0;
  double out[1] = {0.0};
  int32_t count = 0;
  if (mw_cs_derivative_values(handle, &handle->get_adjoint_derivative, &unknown,
                              1, &known, 1, &seed, 1, out, 1, &count) != 0 ||
      count < 1) {
    return 0.0;
  }
  return out[0];
}

moonbit_bytes_t moonfmi_wasmtime_first_dependency(void *raw, uint32_t reference) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_U32;
  args[1].of.u32 = reference;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = handle->api->func_call(&handle->get_variable_dependencies,
                                          handle->context, args, 2, &result, 1);
  char text[192];
  text[0] = '\0';
  if (mw_take_error(handle->api, error, "get-variable-dependencies failed") == 0 &&
      result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_LIST &&
      result.of.result.val->of.list.size >= 1) {
    mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
    if (entries[0].kind == MW_VAL_RECORD &&
        entries[0].of.record.size >= 5) {
      mw_record_entry *fields = (mw_record_entry *)entries[0].of.record.data;
      uint32_t dependent = fields[0].val.of.u32;
      uint32_t dep_index = fields[1].val.of.u32;
      uint32_t independent = fields[2].val.of.u32;
      uint32_t indep_index = fields[3].val.of.u32;
      const char *kind =
          (const char *)fields[4].val.of.enumeration.data;
      int kind_len = (int)fields[4].val.of.enumeration.size;
      snprintf(text, sizeof(text), "%u,%u,%u,%u,%.*s", dependent, dep_index,
               independent, indep_index, kind_len, kind);
    }
  }
  handle->api->resource_delete(args[0].of.resource);
  handle->api->val_delete(&result);
  size_t len = strlen(text);
  moonbit_bytes_t bytes = moonbit_make_bytes((int32_t)len, 0);
  if (len > 0) {
    memcpy(bytes, text, len);
  }
  return bytes;
}

int32_t moonfmi_wasmtime_cs_clock_updates(void *raw) {
  return ((mw_component_handle *)raw)->clock_updates;
}

int32_t moonfmi_wasmtime_cs_lock_count(void *raw) {
  return ((mw_component_handle *)raw)->lock_count;
}

int32_t moonfmi_wasmtime_cs_unlock_count(void *raw) {
  return ((mw_component_handle *)raw)->unlock_count;
}

int32_t moonfmi_wasmtime_me_clock_updates(void *raw) {
  return ((mw_me_handle *)raw)->clock_updates;
}

int32_t moonfmi_wasmtime_me_lock_count(void *raw) {
  return ((mw_me_handle *)raw)->lock_count;
}

int32_t moonfmi_wasmtime_me_unlock_count(void *raw) {
  return ((mw_me_handle *)raw)->unlock_count;
}

int32_t moonfmi_wasmtime_enter_configuration(void *raw) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  return mw_cs_status0(handle, &handle->enter_configuration,
                       "enter-configuration-mode failed");
}

int32_t moonfmi_wasmtime_exit_configuration(void *raw) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  return mw_cs_status0(handle, &handle->exit_configuration,
                       "exit-configuration-mode failed");
}

int32_t moonfmi_wasmtime_set_clock(void *raw, uint32_t reference, int32_t active) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val values[1];
  memset(values, 0, sizeof(values));
  values[0].kind = MW_VAL_BOOL;
  values[0].of.boolean = active != 0;
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = 1;
  args[2].of.list.data = values;
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = handle->api->func_call(&handle->set_clock, handle->context,
                                          args, 3, &status, 1);
  int32_t failed = mw_take_error(handle->api, error, "set-clock failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "set-clock failed");
  }
  return failed;
}

int32_t moonfmi_wasmtime_get_clock(void *raw, uint32_t reference) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = handle->api->func_call(&handle->get_clock, handle->context,
                                          args, 2, &result, 1);
  int32_t failed = mw_take_error(handle->api, error, "get-clock failed");
  handle->api->resource_delete(args[0].of.resource);
  int32_t value = -1;
  if (failed == 0 && result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_LIST &&
      result.of.result.val->of.list.size >= 1) {
    mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
    value = entries[0].kind == MW_VAL_BOOL && entries[0].of.boolean ? 1 : 0;
  }
  handle->api->val_delete(&result);
  return value;
}

int32_t moonfmi_wasmtime_set_interval_decimal(void *raw, uint32_t reference,
                                              double interval) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val values[1];
  memset(values, 0, sizeof(values));
  values[0].kind = MW_VAL_F64;
  values[0].of.f64 = interval;
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = 1;
  args[2].of.list.data = values;
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = handle->api->func_call(&handle->set_interval_decimal,
                                          handle->context, args, 3, &status, 1);
  int32_t failed = mw_take_error(handle->api, error, "set-interval-decimal failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "set-interval-decimal failed");
  }
  return failed;
}

double moonfmi_wasmtime_get_interval_decimal(void *raw, uint32_t reference,
                                             int32_t *qualifier) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = handle->api->func_call(&handle->get_interval_decimal,
                                          handle->context, args, 2, &result, 1);
  int32_t failed = mw_take_error(handle->api, error, "get-interval-decimal failed");
  handle->api->resource_delete(args[0].of.resource);
  double value = 0.0;
  if (qualifier != NULL) {
    *qualifier = 0;
  }
  if (failed == 0 && result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_LIST &&
      result.of.result.val->of.list.size >= 1) {
    mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
    if (entries[0].kind == MW_VAL_TUPLE && entries[0].of.list.size >= 2) {
      mw_val *fields = (mw_val *)entries[0].of.list.data;
      if (fields[0].kind == MW_VAL_F64) {
        value = fields[0].of.f64;
      }
      if (qualifier != NULL && fields[1].kind == MW_VAL_ENUM) {
        const char *name = (const char *)fields[1].of.enumeration.data;
        size_t len = fields[1].of.enumeration.size;
        if (len == 17 && memcmp(name, "interval-changed", 16) == 0) {
          *qualifier = 2;
        } else if (len == 19) {
          *qualifier = 1;
        } else {
          *qualifier = 0;
        }
      }
    }
  }
  handle->api->val_delete(&result);
  return value;
}

double moonfmi_wasmtime_interval_decimal(void *raw, uint32_t reference) {
  return moonfmi_wasmtime_get_interval_decimal(raw, reference, NULL);
}

int32_t moonfmi_wasmtime_set_shift_decimal(void *raw, uint32_t reference,
                                           double shift) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val values[1];
  memset(values, 0, sizeof(values));
  values[0].kind = MW_VAL_F64;
  values[0].of.f64 = shift;
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = 1;
  args[2].of.list.data = values;
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = handle->api->func_call(&handle->set_shift_decimal,
                                          handle->context, args, 3, &status, 1);
  int32_t failed = mw_take_error(handle->api, error, "set-shift-decimal failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "set-shift-decimal failed");
  }
  return failed;
}

double moonfmi_wasmtime_shift_decimal(void *raw, uint32_t reference) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = handle->api->func_call(&handle->get_shift_decimal,
                                          handle->context, args, 2, &result, 1);
  int32_t failed = mw_take_error(handle->api, error, "get-shift-decimal failed");
  handle->api->resource_delete(args[0].of.resource);
  double value = 0.0;
  if (failed == 0 && result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_LIST &&
      result.of.result.val->of.list.size >= 1) {
    mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
    if (entries[0].kind == MW_VAL_F64) {
      value = entries[0].of.f64;
    }
  }
  handle->api->val_delete(&result);
  return value;
}

uint64_t moonfmi_wasmtime_shift_fraction(void *raw, uint32_t reference) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = handle->api->func_call(&handle->get_shift_fraction,
                                          handle->context, args, 2, &result, 1);
  int32_t failed = mw_take_error(handle->api, error, "get-shift-fraction failed");
  handle->api->resource_delete(args[0].of.resource);
  uint64_t counter = 0;
  if (failed == 0 && result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_LIST &&
      result.of.result.val->of.list.size >= 1) {
    mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
    if (entries[0].kind == MW_VAL_RECORD && entries[0].of.record.size >= 2) {
      mw_record_entry *fields = (mw_record_entry *)entries[0].of.record.data;
      if (fields[0].val.kind == MW_VAL_U64) {
        counter = fields[0].val.of.u64;
      }
    }
  }
  handle->api->val_delete(&result);
  return counter;
}

int32_t moonfmi_wasmtime_set_shift_fraction(void *raw, uint32_t reference,
                                            uint64_t counter,
                                            uint64_t resolution) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_record_entry fields[2];
  memset(fields, 0, sizeof(fields));
  fields[0].name.size = 7;
  fields[0].name.data = (uint8_t *)"counter";
  fields[0].val.kind = MW_VAL_U64;
  fields[0].val.of.u64 = counter;
  fields[1].name.size = 10;
  fields[1].name.data = (uint8_t *)"resolution";
  fields[1].val.kind = MW_VAL_U64;
  fields[1].val.of.u64 = resolution;
  mw_val values[1];
  memset(values, 0, sizeof(values));
  values[0].kind = MW_VAL_RECORD;
  values[0].of.record.size = 2;
  values[0].of.record.data = fields;
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = 1;
  args[2].of.list.data = values;
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = handle->api->func_call(&handle->set_shift_fraction,
                                          handle->context, args, 3, &status, 1);
  int32_t failed = mw_take_error(handle->api, error, "set-shift-fraction failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "set-shift-fraction failed");
  }
  return failed;
}

static int32_t mw_cs_set_fraction(mw_component_handle *handle, mw_func *func,
                                  uint32_t reference, uint64_t counter,
                                  uint64_t resolution) {
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_record_entry fields[2];
  memset(fields, 0, sizeof(fields));
  fields[0].name.size = 7;
  fields[0].name.data = (uint8_t *)"counter";
  fields[0].val.kind = MW_VAL_U64;
  fields[0].val.of.u64 = counter;
  fields[1].name.size = 10;
  fields[1].name.data = (uint8_t *)"resolution";
  fields[1].val.kind = MW_VAL_U64;
  fields[1].val.of.u64 = resolution;
  mw_val values[1];
  memset(values, 0, sizeof(values));
  values[0].kind = MW_VAL_RECORD;
  values[0].of.record.size = 2;
  values[0].of.record.data = fields;
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = 1;
  args[2].of.list.data = values;
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = handle->api->func_call(func, handle->context, args, 3,
                                          &status, 1);
  int32_t failed = mw_take_error(handle->api, error, "fraction set failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "fraction set failed");
  }
  return failed;
}

int32_t moonfmi_wasmtime_set_interval_fraction(void *raw, uint32_t reference,
                                               uint64_t counter,
                                               uint64_t resolution) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  return mw_cs_set_fraction(handle, &handle->set_interval_fraction, reference,
                            counter, resolution);
}

uint64_t moonfmi_wasmtime_interval_fraction(void *raw, uint32_t reference) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = handle->api->func_call(&handle->get_interval_fraction,
                                          handle->context, args, 2, &result, 1);
  int32_t failed = mw_take_error(handle->api, error, "get-interval-fraction failed");
  handle->api->resource_delete(args[0].of.resource);
  uint64_t counter = 0;
  handle->cached_resolution = 0;
  if (failed == 0 && result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_LIST &&
      result.of.result.val->of.list.size >= 1) {
    mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
    mw_val *fields = NULL;
    size_t count = 0;
    if (entries[0].kind == MW_VAL_TUPLE) {
      fields = (mw_val *)entries[0].of.list.data;
      count = entries[0].of.list.size;
    }
    if (fields != NULL && count >= 1 && fields[0].kind == MW_VAL_RECORD &&
        fields[0].of.record.size >= 2) {
      mw_record_entry *record = (mw_record_entry *)fields[0].of.record.data;
      if (record[0].val.kind == MW_VAL_U64) {
        counter = record[0].val.of.u64;
      }
      if (record[1].val.kind == MW_VAL_U64) {
        handle->cached_resolution = record[1].val.of.u64;
      }
    }
  }
  handle->api->val_delete(&result);
  return counter;
}

int32_t moonfmi_wasmtime_set_input_derivative(void *raw, uint32_t reference,
                                              uint32_t order, double value) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val tuple[2];
  memset(tuple, 0, sizeof(tuple));
  tuple[0].kind = MW_VAL_U32;
  tuple[0].of.u32 = reference;
  tuple[1].kind = MW_VAL_U32;
  tuple[1].of.u32 = order;
  mw_val requests[1];
  memset(requests, 0, sizeof(requests));
  requests[0].kind = MW_VAL_TUPLE;
  requests[0].of.list.size = 2;
  requests[0].of.list.data = tuple;
  mw_val seeds[1];
  memset(seeds, 0, sizeof(seeds));
  seeds[0].kind = MW_VAL_F64;
  seeds[0].of.f64 = value;
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = requests;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = 1;
  args[2].of.list.data = seeds;
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = handle->api->func_call(&handle->set_input_derivatives,
                                          handle->context, args, 3, &status, 1);
  int32_t failed = mw_take_error(handle->api, error, "set-input-derivatives failed");
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "set-input-derivatives failed");
  }
  return failed;
}

double moonfmi_wasmtime_output_derivative(void *raw, uint32_t reference,
                                          uint32_t order) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  mw_val tuple[2];
  memset(tuple, 0, sizeof(tuple));
  tuple[0].kind = MW_VAL_U32;
  tuple[0].of.u32 = reference;
  tuple[1].kind = MW_VAL_U32;
  tuple[1].of.u32 = order;
  mw_val requests[1];
  memset(requests, 0, sizeof(requests));
  requests[0].kind = MW_VAL_TUPLE;
  requests[0].of.list.size = 2;
  requests[0].of.list.data = tuple;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = requests;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = handle->api->func_call(&handle->get_output_derivatives,
                                          handle->context, args, 2, &result, 1);
  int32_t failed = mw_take_error(handle->api, error, "get-output-derivatives failed");
  handle->api->resource_delete(args[0].of.resource);
  double value = 0.0;
  if (failed == 0 && result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_LIST &&
      result.of.result.val->of.list.size >= 1) {
    mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
    if (entries[0].kind == MW_VAL_F64) {
      value = entries[0].of.f64;
    }
  }
  handle->api->val_delete(&result);
  return value;
}

/* ---- Handle-agnostic helpers ------------------------------------------ */

static int32_t mw_g_status(mw_api *api, mw_context context, mw_val *resource,
                           mw_func *func, const char *what) {
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = api->resource_clone(resource->of.resource);
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = api->func_call(func, context, &arg, 1, &status, 1);
  int32_t failed = mw_take_error(api, error, what);
  api->resource_delete(arg.of.resource);
  if (failed == 0) {
    failed = mw_status_ok(api, &status, what);
  }
  return failed;
}

/* List-shaped channel marshalling shared by the ME and SE drivers. The WIT
   takes list<value-reference> plus list<T> and returns list<T>; one
   reference may cover several values (array variables), so the value count
   is independent of the reference count. */
static int32_t mw_g_batch_set(mw_api *api, mw_context context,
                              mw_val *resource, mw_func *func,
                              const uint32_t *references, int32_t n_references,
                              mw_val *values, int32_t n_values,
                              const char *what) {
  if (references == NULL || values == NULL || n_references <= 0 ||
      n_values <= 0) {
    mw_set_error(what);
    return -1;
  }
  mw_val *vrs = (mw_val *)calloc((size_t)n_references, sizeof(mw_val));
  if (vrs == NULL) {
    mw_set_error("out of memory");
    return -1;
  }
  for (int32_t i = 0; i < n_references; i++) {
    vrs[i].kind = MW_VAL_U32;
    vrs[i].of.u32 = references[i];
  }
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = api->resource_clone(resource->of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = (size_t)n_references;
  args[1].of.list.data = vrs;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = (size_t)n_values;
  args[2].of.list.data = values;
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = api->func_call(func, context, args, 3, &status, 1);
  int32_t failed = mw_take_error(api, error, what);
  api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(api, &status, what);
  }
  free(vrs);
  return failed;
}

static int32_t mw_g_batch_read(mw_api *api, mw_context context,
                               mw_val *resource, mw_func *func,
                               const uint32_t *references, int32_t n_references,
                               mw_val *out, int32_t capacity, int32_t *count_out,
                               const char *what) {
  *count_out = 0;
  if (references == NULL || out == NULL || n_references <= 0 || capacity <= 0) {
    mw_set_error(what);
    return -1;
  }
  mw_val *vrs = (mw_val *)calloc((size_t)n_references, sizeof(mw_val));
  if (vrs == NULL) {
    mw_set_error("out of memory");
    return -1;
  }
  for (int32_t i = 0; i < n_references; i++) {
    vrs[i].kind = MW_VAL_U32;
    vrs[i].of.u32 = references[i];
  }
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = api->resource_clone(resource->of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = (size_t)n_references;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = api->func_call(func, context, args, 2, &result, 1);
  int32_t failed = mw_take_error(api, error, what);
  api->resource_delete(args[0].of.resource);
  free(vrs);
  if (failed != 0) {
    api->val_delete(&result);
    return -1;
  }
  if (result.kind != MW_VAL_RESULT || !result.of.result.is_ok ||
      result.of.result.val == NULL ||
      result.of.result.val->kind != MW_VAL_LIST) {
    mw_set_error(what);
    api->val_delete(&result);
    return -1;
  }
  size_t size = result.of.result.val->of.list.size;
  mw_val *items = (mw_val *)result.of.result.val->of.list.data;
  int32_t copied = (int32_t)(size < (size_t)capacity ? size : (size_t)capacity);
  for (int32_t i = 0; i < copied; i++) {
    out[i] = items[i];
  }
  *count_out = copied;
  api->val_delete(&result);
  return 0;
}

/* Debug logging carries a list<string> of categories. MoonBit packs them as
   repeated [u32 little-endian length][UTF-8 bytes] so no per-string FFI type
   is needed; the guest copies the strings during the call. */
static int32_t mw_g_debug_logging(mw_api *api, mw_context context,
                                  mw_val *resource, mw_func *func,
                                  int32_t logging_on, moonbit_bytes_t packed,
                                  int32_t count, const char *what) {
  mw_val *items = NULL;
  if (count > 0) {
    items = (mw_val *)calloc((size_t)count, sizeof(mw_val));
    if (items == NULL) {
      mw_set_error("out of memory");
      return -1;
    }
    const uint8_t *cursor = (const uint8_t *)packed;
    size_t remaining =
        packed == NULL ? 0 : (size_t)Moonbit_array_length(packed);
    for (int32_t i = 0; i < count; i++) {
      if (remaining < 4) {
        mw_set_error("debug logging categories are truncated");
        free(items);
        return -1;
      }
      uint32_t length = (uint32_t)cursor[0] | ((uint32_t)cursor[1] << 8) |
                        ((uint32_t)cursor[2] << 16) |
                        ((uint32_t)cursor[3] << 24);
      cursor += 4;
      remaining -= 4;
      if ((size_t)length > remaining) {
        mw_set_error("debug logging categories are truncated");
        free(items);
        return -1;
      }
      items[i].kind = MW_VAL_STRING;
      items[i].of.string.data = (void *)cursor;
      items[i].of.string.size = (size_t)length;
      cursor += length;
      remaining -= length;
    }
  }
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = api->resource_clone(resource->of.resource);
  args[1].kind = MW_VAL_BOOL;
  args[1].of.boolean = logging_on != 0;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = (size_t)(count > 0 ? count : 0);
  args[2].of.list.data = items;
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = api->func_call(func, context, args, 3, &status, 1);
  int32_t failed = mw_take_error(api, error, what);
  api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(api, &status, what);
  }
  free(items);
  return failed;
}
/* Directional/adjoint derivatives: list<value-reference> unknowns, list<value-reference> knowns
   and list<f64> seed in, list<f64> out. The single-seed entry points below
   are shortcuts over this helper. */
static int32_t mw_g_derivative(mw_api *api, mw_context context,
                               mw_val *resource, mw_func *func,
                               const uint32_t *unknowns, int32_t n_unknowns,
                               const uint32_t *knowns, int32_t n_knowns,
                               const double *seed, int32_t n_seed, double *out,
                               int32_t capacity, int32_t *count_out,
                               const char *what) {
  *count_out = 0;
  if (unknowns == NULL || seed == NULL || out == NULL || n_unknowns <= 0 ||
      n_seed <= 0 || capacity <= 0 || n_knowns < 0) {
    mw_set_error(what);
    return -1;
  }
  mw_val *unknown_items =
      (mw_val *)calloc((size_t)n_unknowns, sizeof(mw_val));
  mw_val *known_items =
      n_knowns > 0 ? (mw_val *)calloc((size_t)n_knowns, sizeof(mw_val)) : NULL;
  mw_val *seed_items = (mw_val *)calloc((size_t)n_seed, sizeof(mw_val));
  if (unknown_items == NULL || (n_knowns > 0 && known_items == NULL) ||
      seed_items == NULL) {
    mw_set_error("out of memory");
    free(unknown_items);
    free(known_items);
    free(seed_items);
    return -1;
  }
  for (int32_t i = 0; i < n_unknowns; i++) {
    unknown_items[i].kind = MW_VAL_U32;
    unknown_items[i].of.u32 = unknowns[i];
  }
  for (int32_t i = 0; i < n_knowns; i++) {
    known_items[i].kind = MW_VAL_U32;
    known_items[i].of.u32 = knowns[i];
  }
  for (int32_t i = 0; i < n_seed; i++) {
    seed_items[i].kind = MW_VAL_F64;
    seed_items[i].of.f64 = seed[i];
  }
  mw_val args[4];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = api->resource_clone(resource->of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = (size_t)n_unknowns;
  args[1].of.list.data = unknown_items;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = (size_t)(n_knowns > 0 ? n_knowns : 0);
  args[2].of.list.data = known_items;
  args[3].kind = MW_VAL_LIST;
  args[3].of.list.size = (size_t)n_seed;
  args[3].of.list.data = seed_items;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = api->func_call(func, context, args, 4, &result, 1);
  int32_t failed = mw_take_error(api, error, what);
  api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    if (result.kind != MW_VAL_RESULT || !result.of.result.is_ok ||
        result.of.result.val == NULL ||
        result.of.result.val->kind != MW_VAL_LIST) {
      mw_set_error(what);
      failed = -1;
    } else {
      size_t size = result.of.result.val->of.list.size;
      mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
      int32_t copied =
          (int32_t)(size < (size_t)capacity ? size : (size_t)capacity);
      for (int32_t i = 0; i < copied; i++) {
        if (entries[i].kind != MW_VAL_F64) {
          mw_set_error(what);
          failed = -1;
          break;
        }
        out[i] = entries[i].of.f64;
      }
      if (failed == 0) {
        *count_out = copied;
      }
    }
  }
  api->val_delete(&result);
  free(unknown_items);
  free(known_items);
  free(seed_items);
  return failed;
}
/* Clock intervals and shifts. The WIT takes list<value-reference> plus either
   list<f64> (decimal) or list<interval-fraction> (counter/resolution) and
   returns the same shapes, with a qualifier on the interval getters. */
static void mw_g_fill_fraction(mw_record_entry *entries, uint64_t counter,
                               uint64_t resolution) {
  memset(entries, 0, 2 * sizeof(mw_record_entry));
  entries[0].name.data = "counter";
  entries[0].name.size = 7;
  entries[0].val.kind = MW_VAL_U64;
  entries[0].val.of.u64 = counter;
  entries[1].name.data = "resolution";
  entries[1].name.size = 10;
  entries[1].val.kind = MW_VAL_U64;
  entries[1].val.of.u64 = resolution;
}

static int32_t mw_g_parse_fraction(mw_val *entry, uint64_t *counter,
                                   uint64_t *resolution) {
  mw_val *value = entry;
  if (entry->kind == MW_VAL_TUPLE && entry->of.list.size >= 1) {
    value = (mw_val *)entry->of.list.data;
  }
  if (value->kind != MW_VAL_RECORD) {
    return -1;
  }
  mw_record_entry *fields = (mw_record_entry *)value->of.record.data;
  size_t count = value->of.record.size;
  int32_t found = 0;
  for (size_t i = 0; i < count; i++) {
    if (fields[i].val.kind != MW_VAL_U64) {
      continue;
    }
    if (fields[i].name.size == 7) {
      *counter = fields[i].val.of.u64;
      found |= 1;
    } else if (fields[i].name.size == 10) {
      *resolution = fields[i].val.of.u64;
      found |= 2;
    }
  }
  return found == 3 ? 0 : -1;
}

/* 0 = not-yet-known, 1 = unchanged, 2 = changed. */
static int32_t mw_g_qualifier(const mw_val *val) {
  if (val == NULL || val->kind != MW_VAL_ENUM) {
    return 0;
  }
  const char *name = (const char *)val->of.enumeration.data;
  size_t len = val->of.enumeration.size;
  if (len >= 16 && memcmp(name, "interval-changed", 16) == 0) {
    return 2;
  }
  if (len >= 18 && memcmp(name, "interval-unchanged", 18) == 0) {
    return 1;
  }
  return 0;
}

static mw_val *mw_g_qualifier_of(mw_val *entry) {
  if (entry->kind == MW_VAL_TUPLE && entry->of.list.size >= 2) {
    mw_val *tuple = (mw_val *)entry->of.list.data;
    return &tuple[1];
  }
  return NULL;
}

static int32_t mw_g_decimal_batch_read(
    mw_api *api, mw_context context, mw_val *resource, mw_func *func,
    const uint32_t *references, int32_t n_references, double *values,
    int32_t *qualifiers, int32_t capacity, int32_t *count_out,
    const char *what) {
  *count_out = 0;
  if (references == NULL || values == NULL || n_references <= 0 ||
      capacity <= 0) {
    mw_set_error(what);
    return -1;
  }
  mw_val *vrs = (mw_val *)calloc((size_t)n_references, sizeof(mw_val));
  if (vrs == NULL) {
    mw_set_error("out of memory");
    return -1;
  }
  for (int32_t i = 0; i < n_references; i++) {
    vrs[i].kind = MW_VAL_U32;
    vrs[i].of.u32 = references[i];
  }
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = api->resource_clone(resource->of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = (size_t)n_references;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = api->func_call(func, context, args, 2, &result, 1);
  int32_t failed = mw_take_error(api, error, what);
  api->resource_delete(args[0].of.resource);
  free(vrs);
  if (failed != 0) {
    api->val_delete(&result);
    return -1;
  }
  if (result.kind != MW_VAL_RESULT || !result.of.result.is_ok ||
      result.of.result.val == NULL ||
      result.of.result.val->kind != MW_VAL_LIST) {
    mw_set_error(what);
    api->val_delete(&result);
    return -1;
  }
  size_t size = result.of.result.val->of.list.size;
  mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
  int32_t copied = (int32_t)(size < (size_t)capacity ? size : (size_t)capacity);
  for (int32_t i = 0; i < copied; i++) {
    mw_val *value = &entries[i];
    mw_val *owner = mw_g_qualifier_of(value);
    if (value->kind == MW_VAL_TUPLE && value->of.list.size >= 1) {
      value = (mw_val *)value->of.list.data;
    }
    if (value->kind != MW_VAL_F64) {
      mw_set_error(what);
      failed = -1;
      break;
    }
    values[i] = value->of.f64;
    if (qualifiers != NULL) {
      qualifiers[i] = mw_g_qualifier(owner);
    }
  }
  if (failed == 0) {
    *count_out = copied;
  }
  api->val_delete(&result);
  return failed;
}

static int32_t mw_g_fraction_batch_set(
    mw_api *api, mw_context context, mw_val *resource, mw_func *func,
    const uint32_t *references, int32_t n_references, const uint64_t *counters,
    const uint64_t *resolutions, int32_t n_values, const char *what) {
  if (references == NULL || counters == NULL || resolutions == NULL ||
      n_references <= 0 || n_values <= 0) {
    mw_set_error(what);
    return -1;
  }
  mw_val *vrs = (mw_val *)calloc((size_t)n_references, sizeof(mw_val));
  mw_val *items = (mw_val *)calloc((size_t)n_values, sizeof(mw_val));
  mw_record_entry *records =
      (mw_record_entry *)calloc((size_t)n_values * 2, sizeof(mw_record_entry));
  if (vrs == NULL || items == NULL || records == NULL) {
    mw_set_error("out of memory");
    free(vrs);
    free(items);
    free(records);
    return -1;
  }
  for (int32_t i = 0; i < n_references; i++) {
    vrs[i].kind = MW_VAL_U32;
    vrs[i].of.u32 = references[i];
  }
  for (int32_t i = 0; i < n_values; i++) {
    mw_g_fill_fraction(&records[i * 2], counters[i], resolutions[i]);
    items[i].kind = MW_VAL_RECORD;
    items[i].of.record.data = &records[i * 2];
    items[i].of.record.size = 2;
  }
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = api->resource_clone(resource->of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = (size_t)n_references;
  args[1].of.list.data = vrs;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = (size_t)n_values;
  args[2].of.list.data = items;
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = api->func_call(func, context, args, 3, &status, 1);
  int32_t failed = mw_take_error(api, error, what);
  api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(api, &status, what);
  }
  free(vrs);
  free(items);
  free(records);
  return failed;
}

static int32_t mw_g_fraction_batch_read(
    mw_api *api, mw_context context, mw_val *resource, mw_func *func,
    const uint32_t *references, int32_t n_references, uint64_t *counters,
    uint64_t *resolutions, int32_t *qualifiers, int32_t capacity,
    int32_t *count_out, const char *what) {
  *count_out = 0;
  if (references == NULL || counters == NULL || resolutions == NULL ||
      n_references <= 0 || capacity <= 0) {
    mw_set_error(what);
    return -1;
  }
  mw_val *vrs = (mw_val *)calloc((size_t)n_references, sizeof(mw_val));
  if (vrs == NULL) {
    mw_set_error("out of memory");
    return -1;
  }
  for (int32_t i = 0; i < n_references; i++) {
    vrs[i].kind = MW_VAL_U32;
    vrs[i].of.u32 = references[i];
  }
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = api->resource_clone(resource->of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = (size_t)n_references;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = api->func_call(func, context, args, 2, &result, 1);
  int32_t failed = mw_take_error(api, error, what);
  api->resource_delete(args[0].of.resource);
  free(vrs);
  if (failed != 0) {
    api->val_delete(&result);
    return -1;
  }
  if (result.kind != MW_VAL_RESULT || !result.of.result.is_ok ||
      result.of.result.val == NULL ||
      result.of.result.val->kind != MW_VAL_LIST) {
    mw_set_error(what);
    api->val_delete(&result);
    return -1;
  }
  size_t size = result.of.result.val->of.list.size;
  mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
  int32_t copied = (int32_t)(size < (size_t)capacity ? size : (size_t)capacity);
  for (int32_t i = 0; i < copied; i++) {
    uint64_t counter = 0;
    uint64_t resolution = 1;
    if (mw_g_parse_fraction(&entries[i], &counter, &resolution) != 0) {
      mw_set_error(what);
      failed = -1;
      break;
    }
    counters[i] = counter;
    resolutions[i] = resolution;
    if (qualifiers != NULL) {
      qualifiers[i] = mw_g_qualifier(mw_g_qualifier_of(&entries[i]));
    }
  }
  if (failed == 0) {
    *count_out = copied;
  }
  api->val_delete(&result);
  return failed;
}
static int32_t mw_g_int(mw_api *api, mw_context context, mw_val *resource,
                        mw_func *func, uint32_t reference, uint8_t kind,
                        int64_t value, int64_t *out) {
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = api->resource_clone(resource->of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  if (out == NULL) {
    mw_val values[1];
    memset(values, 0, sizeof(values));
    mw_int_assign(&values[0], kind, value);
    mw_val args3[3];
    args3[0] = args[0];
    args3[1] = args[1];
    args3[2].kind = MW_VAL_LIST;
    args3[2].of.list.size = 1;
    args3[2].of.list.data = values;
    mw_val status;
    memset(&status, 0, sizeof(status));
    mw_error error = api->func_call(func, context, args3, 3, &status, 1);
    int32_t failed = mw_take_error(api, error, "int set failed");
    api->resource_delete(args3[0].of.resource);
    if (failed == 0) {
      failed = mw_status_ok(api, &status, "int set failed");
    }
    return failed;
  }
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = api->func_call(func, context, args, 2, &result, 1);
  int32_t failed = mw_take_error(api, error, "int get failed");
  api->resource_delete(args[0].of.resource);
  if (failed == 0 && result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_LIST &&
      result.of.result.val->of.list.size >= 1) {
    mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
    *out = mw_int_read(&entries[0]);
  }
  api->val_delete(&result);
  return failed;
}

static int32_t mw_g_str(mw_api *api, mw_context context, mw_val *resource,
                        mw_func *func, uint32_t reference, uint8_t kind,
                        moonbit_bytes_t text, moonbit_bytes_t *out) {
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  int32_t length = text == NULL ? 0 : Moonbit_array_length(text);
  uint8_t *copy = (uint8_t *)malloc((size_t)(length > 0 ? length : 1));
  if (copy == NULL) {
    mw_set_error("out of memory");
    return -1;
  }
  if (length > 0) {
    memcpy(copy, text, (size_t)length);
  }
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = api->resource_clone(resource->of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  if (out == NULL) {
    mw_val value;
    memset(&value, 0, sizeof(value));
    value.kind = kind;
    if (kind == MW_VAL_STRING) {
      value.of.string.size = (size_t)length;
      value.of.string.data = copy;
      args[2].kind = MW_VAL_LIST;
      args[2].of.list.size = 1;
      args[2].of.list.data = &value;
      mw_val status;
      memset(&status, 0, sizeof(status));
      mw_error error = api->func_call(func, context, args, 3, &status, 1);
      int32_t failed = mw_take_error(api, error, "string set failed");
      api->resource_delete(args[0].of.resource);
      free(copy);
      if (failed == 0) {
        failed = mw_status_ok(api, &status, "string set failed");
      }
      return failed;
    }
    /* Binary: list of u8 inside a list. */
    mw_val *bytes = (mw_val *)calloc((size_t)(length > 0 ? length : 1),
                                     sizeof(mw_val));
    if (bytes == NULL) {
      free(copy);
      api->resource_delete(args[0].of.resource);
      mw_set_error("out of memory");
      return -1;
    }
    for (int32_t i = 0; i < length; i++) {
      bytes[i].kind = MW_VAL_U8;
      bytes[i].of.u8 = copy[i];
    }
    mw_val inner;
    memset(&inner, 0, sizeof(inner));
    inner.kind = MW_VAL_LIST;
    inner.of.list.size = (size_t)length;
    inner.of.list.data = bytes;
    args[2].kind = MW_VAL_LIST;
    args[2].of.list.size = 1;
    args[2].of.list.data = &inner;
    mw_val status;
    memset(&status, 0, sizeof(status));
    mw_error error = api->func_call(func, context, args, 3, &status, 1);
    int32_t failed = mw_take_error(api, error, "binary set failed");
    api->resource_delete(args[0].of.resource);
    free(bytes);
    free(copy);
    if (failed == 0) {
      failed = mw_status_ok(api, &status, "binary set failed");
    }
    return failed;
  }
  free(copy);
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = api->func_call(func, context, args, 2, &result, 1);
  int32_t failed = mw_take_error(api, error, "string get failed");
  api->resource_delete(args[0].of.resource);
  *out = moonbit_make_bytes(0, 0);
  if (failed == 0 && result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_LIST &&
      result.of.result.val->of.list.size >= 1) {
    mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
    if (kind == MW_VAL_STRING && entries[0].kind == MW_VAL_STRING) {
      moonbit_bytes_t bytes =
          moonbit_make_bytes((int32_t)entries[0].of.string.size, 0);
      if (entries[0].of.string.size > 0) {
        memcpy(bytes, entries[0].of.string.data, entries[0].of.string.size);
      }
      *out = bytes;
    } else if (kind == MW_VAL_LIST && entries[0].kind == MW_VAL_LIST) {
      size_t size = entries[0].of.list.size;
      mw_val *values = (mw_val *)entries[0].of.list.data;
      moonbit_bytes_t bytes = moonbit_make_bytes((int32_t)size, 0);
      uint8_t *target = (uint8_t *)bytes;
      for (size_t i = 0; i < size; i++) {
        target[i] = values[i].kind == MW_VAL_U8 ? values[i].of.u8 : 0;
      }
      *out = bytes;
    }
  }
  api->val_delete(&result);
  return failed;
}

int32_t moonfmi_wasmtime_me_set_int32(void *raw, uint32_t reference,
                                      int32_t value) {
  mw_me_handle *h = (mw_me_handle *)raw;
  return mw_g_int(h->api, h->context, &h->resource, &h->set_int32, reference,
                  MW_VAL_S32, value, NULL);
}

int32_t moonfmi_wasmtime_me_get_int32(void *raw, uint32_t reference) {
  mw_me_handle *h = (mw_me_handle *)raw;
  int64_t value = 0;
  if (mw_g_int(h->api, h->context, &h->resource, &h->get_int32, reference,
               MW_VAL_S32, 0, &value) != 0) {
    return 0;
  }
  return (int32_t)value;
}


int32_t moonfmi_wasmtime_me_set_debug_logging(void *raw, int32_t logging_on,
                                              moonbit_bytes_t categories,
                                              int32_t count) {
  mw_me_handle *h = (mw_me_handle *)raw;
  return mw_g_debug_logging(h->api, h->context, &h->resource,
                            &h->set_debug_logging, logging_on, categories,
                            count, "set-debug-logging failed");
}

int32_t moonfmi_wasmtime_me_reset(void *raw) {
  mw_me_handle *h = (mw_me_handle *)raw;
  return mw_g_status(h->api, h->context, &h->resource, &h->reset, "reset failed");
}

int32_t moonfmi_wasmtime_me_enter_configuration(void *raw) {
  mw_me_handle *h = (mw_me_handle *)raw;
  return mw_g_status(h->api, h->context, &h->resource,
                     &h->enter_configuration,
                     "enter-configuration-mode failed");
}

int32_t moonfmi_wasmtime_me_exit_configuration(void *raw) {
  mw_me_handle *h = (mw_me_handle *)raw;
  return mw_g_status(h->api, h->context, &h->resource, &h->exit_configuration,
                     "exit-configuration-mode failed");
}

int32_t moonfmi_wasmtime_me_enter_step(void *raw) {
  mw_me_handle *h = (mw_me_handle *)raw;
  return mw_g_status(h->api, h->context, &h->resource, &h->enter_step,
                     "enter-step-mode failed");
}

int32_t moonfmi_wasmtime_me_evaluate_discrete(void *raw) {
  mw_me_handle *h = (mw_me_handle *)raw;
  return mw_g_status(h->api, h->context, &h->resource, &h->evaluate_discrete,
                     "evaluate-discrete-states failed");
}


/* Generic list-of-one call with a caller-built value, mirroring the CS path
   that is known to work for booleans. */
static int32_t mw_g_val_list(mw_api *api, mw_context context, mw_val *resource,
                             mw_func *func, uint32_t reference, mw_val *input,
                             mw_val *output) {
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = api->resource_clone(resource->of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  size_t nargs = 2;
  if (input != NULL) {
    args[2].kind = MW_VAL_LIST;
    args[2].of.list.size = 1;
    args[2].of.list.data = input;
    nargs = 3;
  }
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = api->func_call(func, context, args, nargs, &result, 1);
  int32_t failed = mw_take_error(api, error, "list call failed");
  api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    if (input != NULL) {
      failed = mw_status_ok(api, &result, "list call failed");
    } else if (result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
               result.of.result.val != NULL &&
               result.of.result.val->kind == MW_VAL_LIST &&
               result.of.result.val->of.list.size >= 1) {
      mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
      *output = entries[0];
    } else {
      mw_set_error("list call returned no value");
      failed = -1;
    }
  }
  api->val_delete(&result);
  return failed;
}

int32_t moonfmi_wasmtime_me_set_boolean(void *raw, uint32_t reference,
                                        int32_t value) {
  mw_me_handle *h = (mw_me_handle *)raw;
  mw_val input;
  memset(&input, 0, sizeof(input));
  input.kind = MW_VAL_BOOL;
  input.of.boolean = value != 0;
  return mw_g_val_list(h->api, h->context, &h->resource, &h->set_boolean,
                       reference, &input, NULL);
}

int32_t moonfmi_wasmtime_me_get_boolean(void *raw, uint32_t reference) {
  mw_me_handle *h = (mw_me_handle *)raw;
  mw_val output;
  memset(&output, 0, sizeof(output));
  int32_t failed = mw_g_val_list(h->api, h->context, &h->resource,
                                 &h->get_boolean, reference, NULL, &output);
  if (failed != 0 || output.kind != MW_VAL_BOOL) {
    mw_set_error("get-boolean returned no value");
    return -1;
  }
  return output.of.boolean ? 1 : 0;
}


int32_t moonfmi_wasmtime_me_set_string(void *raw, uint32_t reference,
                                       moonbit_bytes_t text) {
  mw_me_handle *h = (mw_me_handle *)raw;
  return mw_g_str(h->api, h->context, &h->resource, &h->set_string, reference,
                  MW_VAL_STRING, text, NULL);
}

moonbit_bytes_t moonfmi_wasmtime_me_get_string(void *raw, uint32_t reference) {
  mw_me_handle *h = (mw_me_handle *)raw;
  moonbit_bytes_t out = moonbit_make_bytes(0, 0);
  mw_g_str(h->api, h->context, &h->resource, &h->get_string, reference,
           MW_VAL_STRING, NULL, &out);
  return out;
}

int32_t moonfmi_wasmtime_me_set_binary(void *raw, uint32_t reference,
                                       moonbit_bytes_t data) {
  mw_me_handle *h = (mw_me_handle *)raw;
  return mw_g_str(h->api, h->context, &h->resource, &h->set_binary, reference,
                  MW_VAL_LIST, data, NULL);
}

moonbit_bytes_t moonfmi_wasmtime_me_get_binary(void *raw, uint32_t reference) {
  mw_me_handle *h = (mw_me_handle *)raw;
  moonbit_bytes_t out = moonbit_make_bytes(0, 0);
  mw_g_str(h->api, h->context, &h->resource, &h->get_binary, reference,
           MW_VAL_LIST, NULL, &out);
  return out;
}


int32_t moonfmi_wasmtime_me_set_int8(void *raw, uint32_t reference,
                                     int32_t value) {
  mw_me_handle *h = (mw_me_handle *)raw;
  return mw_g_int(h->api, h->context, &h->resource, &h->set_int8, reference,
                  MW_VAL_S8, value, NULL);
}

int32_t moonfmi_wasmtime_me_get_int8(void *raw, uint32_t reference) {
  mw_me_handle *h = (mw_me_handle *)raw;
  int64_t value = 0;
  if (mw_g_int(h->api, h->context, &h->resource, &h->get_int8, reference,
               MW_VAL_S8, 0, &value) != 0) {
    return 0;
  }
  return (int32_t)value;
}


int32_t moonfmi_wasmtime_me_set_int16(void *raw, uint32_t reference,
                                      int32_t value) {
  mw_me_handle *h = (mw_me_handle *)raw;
  return mw_g_int(h->api, h->context, &h->resource, &h->set_int16, reference,
                  MW_VAL_S16, value, NULL);
}

int32_t moonfmi_wasmtime_me_get_int16(void *raw, uint32_t reference) {
  mw_me_handle *h = (mw_me_handle *)raw;
  int64_t value = 0;
  if (mw_g_int(h->api, h->context, &h->resource, &h->get_int16, reference,
               MW_VAL_S16, 0, &value) != 0) {
    return 0;
  }
  return (int32_t)value;
}

int32_t moonfmi_wasmtime_me_set_int64(void *raw, uint32_t reference,
                                      int64_t value) {
  mw_me_handle *h = (mw_me_handle *)raw;
  return mw_g_int(h->api, h->context, &h->resource, &h->set_int64, reference,
                  MW_VAL_S64, value, NULL);
}

int64_t moonfmi_wasmtime_me_get_int64(void *raw, uint32_t reference) {
  mw_me_handle *h = (mw_me_handle *)raw;
  int64_t value = 0;
  if (mw_g_int(h->api, h->context, &h->resource, &h->get_int64, reference,
               MW_VAL_S64, 0, &value) != 0) {
    return 0;
  }
  return value;
}

int32_t moonfmi_wasmtime_me_set_uint8(void *raw, uint32_t reference,
                                      int32_t value) {
  mw_me_handle *h = (mw_me_handle *)raw;
  return mw_g_int(h->api, h->context, &h->resource, &h->set_uint8, reference,
                  MW_VAL_U8, value, NULL);
}

int32_t moonfmi_wasmtime_me_get_uint8(void *raw, uint32_t reference) {
  mw_me_handle *h = (mw_me_handle *)raw;
  int64_t value = 0;
  if (mw_g_int(h->api, h->context, &h->resource, &h->get_uint8, reference,
               MW_VAL_U8, 0, &value) != 0) {
    return 0;
  }
  return (int32_t)value;
}

int32_t moonfmi_wasmtime_me_set_uint16(void *raw, uint32_t reference,
                                       int32_t value) {
  mw_me_handle *h = (mw_me_handle *)raw;
  return mw_g_int(h->api, h->context, &h->resource, &h->set_uint16, reference,
                  MW_VAL_U16, value, NULL);
}

int32_t moonfmi_wasmtime_me_get_uint16(void *raw, uint32_t reference) {
  mw_me_handle *h = (mw_me_handle *)raw;
  int64_t value = 0;
  if (mw_g_int(h->api, h->context, &h->resource, &h->get_uint16, reference,
               MW_VAL_U16, 0, &value) != 0) {
    return 0;
  }
  return (int32_t)value;
}

int32_t moonfmi_wasmtime_me_set_uint32(void *raw, uint32_t reference,
                                       int64_t value) {
  mw_me_handle *h = (mw_me_handle *)raw;
  return mw_g_int(h->api, h->context, &h->resource, &h->set_uint32, reference,
                  MW_VAL_U32, value, NULL);
}

int64_t moonfmi_wasmtime_me_get_uint32(void *raw, uint32_t reference) {
  mw_me_handle *h = (mw_me_handle *)raw;
  int64_t value = 0;
  if (mw_g_int(h->api, h->context, &h->resource, &h->get_uint32, reference,
               MW_VAL_U32, 0, &value) != 0) {
    return 0;
  }
  return value;
}

int32_t moonfmi_wasmtime_me_set_uint64(void *raw, uint32_t reference,
                                       uint64_t value) {
  mw_me_handle *h = (mw_me_handle *)raw;
  return mw_g_int(h->api, h->context, &h->resource, &h->set_uint64, reference,
                  MW_VAL_U64, (int64_t)value, NULL);
}

uint64_t moonfmi_wasmtime_me_get_uint64(void *raw, uint32_t reference) {
  mw_me_handle *h = (mw_me_handle *)raw;
  int64_t value = 0;
  if (mw_g_int(h->api, h->context, &h->resource, &h->get_uint64, reference,
               MW_VAL_U64, 0, &value) != 0) {
    return 0;
  }
  return (uint64_t)value;
}

int32_t moonfmi_wasmtime_me_set_float32(void *raw, uint32_t reference,
                                        float value) {
  mw_me_handle *h = (mw_me_handle *)raw;
  mw_val input;
  memset(&input, 0, sizeof(input));
  input.kind = MW_VAL_F32;
  input.of.f32 = value;
  return mw_g_val_list(h->api, h->context, &h->resource, &h->set_float32,
                       reference, &input, NULL);
}

float moonfmi_wasmtime_me_get_float32(void *raw, uint32_t reference) {
  mw_me_handle *h = (mw_me_handle *)raw;
  mw_val output;
  memset(&output, 0, sizeof(output));
  if (mw_g_val_list(h->api, h->context, &h->resource, &h->get_float32,
                    reference, NULL, &output) != 0 ||
      output.kind != MW_VAL_F32) {
    return 0.0f;
  }
  return output.of.f32;
}


uint64_t moonfmi_wasmtime_me_dependency_count(void *raw, uint32_t reference) {
  mw_me_handle *h = (mw_me_handle *)raw;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = h->api->resource_clone(h->resource.of.resource);
  args[1].kind = MW_VAL_U32;
  args[1].of.u32 = reference;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = h->api->func_call(&h->get_dependency_count, h->context, args,
                                     2, &result, 1);
  uint64_t value = 0;
  if (mw_take_error(h->api, error, "dependency count failed") == 0 &&
      result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_U64) {
    value = result.of.result.val->of.u64;
  }
  h->api->resource_delete(args[0].of.resource);
  h->api->val_delete(&result);
  return value;
}

static int32_t mw_me_derivative_values(
    mw_me_handle *handle, mw_func *func, const uint32_t *unknowns,
    int32_t n_unknowns, const uint32_t *knowns, int32_t n_knowns,
    const double *seed, int32_t n_seed, double *out, int32_t capacity,
    int32_t *count) {
  return mw_g_derivative(handle->api, handle->context, &handle->resource, func,
                         unknowns, n_unknowns, knowns, n_knowns, seed, n_seed,
                         out, capacity, count, "derivative failed");
}

int32_t moonfmi_wasmtime_me_directional_derivative_values(
    void *raw, const uint32_t *unknowns, int32_t n_unknowns,
    const uint32_t *knowns, int32_t n_knowns, const double *seed,
    int32_t n_seed, double *out, int32_t capacity) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  int32_t count = 0;
  int32_t failed =
      mw_me_derivative_values(handle, &handle->get_directional_derivative,
                              unknowns, n_unknowns, knowns, n_knowns, seed,
                              n_seed, out, capacity, &count);
  return failed == 0 ? count : -1;
}

int32_t moonfmi_wasmtime_me_adjoint_derivative_values(
    void *raw, const uint32_t *unknowns, int32_t n_unknowns,
    const uint32_t *knowns, int32_t n_knowns, const double *seed,
    int32_t n_seed, double *out, int32_t capacity) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  int32_t count = 0;
  int32_t failed = mw_me_derivative_values(
      handle, &handle->get_adjoint_derivative, unknowns, n_unknowns, knowns,
      n_knowns, seed, n_seed, out, capacity, &count);
  return failed == 0 ? count : -1;
}

double moonfmi_wasmtime_me_directional_derivative(void *raw, double seed) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  uint32_t unknown = 2;
  uint32_t known = 0;
  double out[1] = {0.0};
  int32_t count = 0;
  if (mw_me_derivative_values(handle, &handle->get_directional_derivative,
                              &unknown, 1, &known, 1, &seed, 1, out, 1,
                              &count) != 0 ||
      count < 1) {
    return 0.0;
  }
  return out[0];
}

double moonfmi_wasmtime_me_adjoint_derivative(void *raw, double seed) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  uint32_t unknown = 2;
  uint32_t known = 0;
  double out[1] = {0.0};
  int32_t count = 0;
  if (mw_me_derivative_values(handle, &handle->get_adjoint_derivative, &unknown,
                              1, &known, 1, &seed, 1, out, 1, &count) != 0 ||
      count < 1) {
    return 0.0;
  }
  return out[0];
}

static uint64_t mw_me_count(mw_me_handle *h, mw_func *func, const char *what) {
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = h->api->resource_clone(h->resource.of.resource);
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = h->api->func_call(func, h->context, &arg, 1, &result, 1);
  uint64_t value = 0;
  if (mw_take_error(h->api, error, what) == 0 &&
      result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_U64) {
    value = result.of.result.val->of.u64;
  }
  h->api->resource_delete(arg.of.resource);
  h->api->val_delete(&result);
  return value;
}

uint64_t moonfmi_wasmtime_me_count_states(void *raw) {
  mw_me_handle *h = (mw_me_handle *)raw;
  return mw_me_count(h, &h->count_states, "get-number-of-continuous-states failed");
}

uint64_t moonfmi_wasmtime_me_count_indicators(void *raw) {
  mw_me_handle *h = (mw_me_handle *)raw;
  return mw_me_count(h, &h->count_indicators, "get-number-of-event-indicators failed");
}

double moonfmi_wasmtime_me_output_derivative(void *raw, uint32_t reference,
                                             uint32_t order) {
  mw_me_handle *h = (mw_me_handle *)raw;
  mw_val tuple[2];
  memset(tuple, 0, sizeof(tuple));
  tuple[0].kind = MW_VAL_U32;
  tuple[0].of.u32 = reference;
  tuple[1].kind = MW_VAL_U32;
  tuple[1].of.u32 = order;
  mw_val requests[1];
  memset(requests, 0, sizeof(requests));
  requests[0].kind = MW_VAL_TUPLE;
  requests[0].of.list.size = 2;
  requests[0].of.list.data = tuple;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = h->api->resource_clone(h->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = requests;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = h->api->func_call(&h->get_output_derivatives, h->context, args,
                                     2, &result, 1);
  double value = 0.0;
  if (mw_take_error(h->api, error, "get-output-derivatives failed") == 0 &&
      result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_LIST &&
      result.of.result.val->of.list.size >= 1) {
    mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
    if (entries[0].kind == MW_VAL_F64) {
      value = entries[0].of.f64;
    }
  }
  h->api->resource_delete(args[0].of.resource);
  h->api->val_delete(&result);
  return value;
}


int32_t moonfmi_wasmtime_me_save_state(void *raw, moonbit_bytes_t out,
                                       int32_t capacity) {
  mw_me_handle *h = (mw_me_handle *)raw;
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = h->api->resource_clone(h->resource.of.resource);
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error =
      h->api->func_call(&h->get_fmu_state, h->context, &arg, 1, &result, 1);
  int32_t failed = mw_take_error(h->api, error, "get-fmu-state failed");
  h->api->resource_delete(arg.of.resource);
  int32_t length = -1;
  if (failed == 0 && result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_LIST &&
      result.of.result.val->of.list.size <= (size_t)capacity) {
    size_t size = result.of.result.val->of.list.size;
    mw_val *values = (mw_val *)result.of.result.val->of.list.data;
    uint8_t *target = (uint8_t *)out;
    for (size_t i = 0; i < size; i++) {
      target[i] = values[i].kind == MW_VAL_U8 ? values[i].of.u8 : 0;
    }
    length = (int32_t)size;
  } else if (failed == 0) {
    mw_set_error("get-fmu-state returned no bytes");
  }
  h->api->val_delete(&result);
  return length;
}

int32_t moonfmi_wasmtime_me_restore_state(void *raw, moonbit_bytes_t data,
                                          int32_t length) {
  mw_me_handle *h = (mw_me_handle *)raw;
  mw_val *values = (mw_val *)calloc((size_t)(length > 0 ? length : 1),
                                    sizeof(mw_val));
  if (values == NULL) {
    mw_set_error("out of memory");
    return -1;
  }
  const uint8_t *bytes = (const uint8_t *)data;
  for (int32_t i = 0; i < length; i++) {
    values[i].kind = MW_VAL_U8;
    values[i].of.u8 = bytes[i];
  }
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = h->api->resource_clone(h->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = (size_t)length;
  args[1].of.list.data = values;
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = h->api->func_call(&h->set_fmu_state, h->context, args, 2,
                                     &status, 1);
  int32_t failed = mw_take_error(h->api, error, "set-fmu-state failed");
  h->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(h->api, &status, "set-fmu-state failed");
  }
  free(values);
  return failed;
}


int32_t moonfmi_wasmtime_me_set_shift_decimal(void *raw, uint32_t reference,
                                              double shift) {
  mw_me_handle *h = (mw_me_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val values[1];
  memset(values, 0, sizeof(values));
  values[0].kind = MW_VAL_F64;
  values[0].of.f64 = shift;
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = h->api->resource_clone(h->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = 1;
  args[2].of.list.data = values;
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = h->api->func_call(&h->set_shift_decimal, h->context, args, 3,
                                     &status, 1);
  int32_t failed = mw_take_error(h->api, error, "set-shift-decimal failed");
  h->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(h->api, &status, "set-shift-decimal failed");
  }
  return failed;
}

double moonfmi_wasmtime_me_shift_decimal(void *raw, uint32_t reference) {
  mw_me_handle *h = (mw_me_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = h->api->resource_clone(h->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = h->api->func_call(&h->get_shift_decimal, h->context, args, 2,
                                     &result, 1);
  double value = 0.0;
  if (mw_take_error(h->api, error, "get-shift-decimal failed") == 0 &&
      result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_LIST &&
      result.of.result.val->of.list.size >= 1) {
    mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
    if (entries[0].kind == MW_VAL_F64) {
      value = entries[0].of.f64;
    }
  }
  h->api->resource_delete(args[0].of.resource);
  h->api->val_delete(&result);
  return value;
}


int32_t moonfmi_wasmtime_me_set_interval_decimal(void *raw, uint32_t reference,
                                                 double interval) {
  mw_me_handle *h = (mw_me_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val values[1];
  memset(values, 0, sizeof(values));
  values[0].kind = MW_VAL_F64;
  values[0].of.f64 = interval;
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = h->api->resource_clone(h->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = 1;
  args[2].of.list.data = values;
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = h->api->func_call(&h->set_interval_decimal, h->context, args,
                                     3, &status, 1);
  int32_t failed = mw_take_error(h->api, error, "set-interval-decimal failed");
  h->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(h->api, &status, "set-interval-decimal failed");
  }
  return failed;
}

double moonfmi_wasmtime_me_interval_decimal(void *raw, uint32_t reference) {
  mw_me_handle *h = (mw_me_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = h->api->resource_clone(h->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = h->api->func_call(&h->get_interval_decimal, h->context, args,
                                     2, &result, 1);
  double value = 0.0;
  if (mw_take_error(h->api, error, "get-interval-decimal failed") == 0 &&
      result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_LIST &&
      result.of.result.val->of.list.size >= 1) {
    mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
    if (entries[0].kind == MW_VAL_TUPLE && entries[0].of.list.size >= 1) {
      mw_val *fields = (mw_val *)entries[0].of.list.data;
      if (fields[0].kind == MW_VAL_F64) {
        value = fields[0].of.f64;
      }
    }
  }
  h->api->resource_delete(args[0].of.resource);
  h->api->val_delete(&result);
  return value;
}


int32_t moonfmi_wasmtime_me_set_shift_fraction(void *raw, uint32_t reference,
                                               uint64_t counter,
                                               uint64_t resolution) {
  mw_me_handle *h = (mw_me_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_record_entry fields[2];
  memset(fields, 0, sizeof(fields));
  fields[0].name.size = 7;
  fields[0].name.data = (uint8_t *)"counter";
  fields[0].val.kind = MW_VAL_U64;
  fields[0].val.of.u64 = counter;
  fields[1].name.size = 10;
  fields[1].name.data = (uint8_t *)"resolution";
  fields[1].val.kind = MW_VAL_U64;
  fields[1].val.of.u64 = resolution;
  mw_val values[1];
  memset(values, 0, sizeof(values));
  values[0].kind = MW_VAL_RECORD;
  values[0].of.record.size = 2;
  values[0].of.record.data = fields;
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = h->api->resource_clone(h->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = 1;
  args[2].of.list.data = values;
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = h->api->func_call(&h->set_shift_fraction, h->context, args, 3,
                                     &status, 1);
  int32_t failed = mw_take_error(h->api, error, "set-shift-fraction failed");
  h->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(h->api, &status, "set-shift-fraction failed");
  }
  return failed;
}

uint64_t moonfmi_wasmtime_me_shift_fraction(void *raw, uint32_t reference) {
  mw_me_handle *h = (mw_me_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = h->api->resource_clone(h->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = h->api->func_call(&h->get_shift_fraction, h->context, args, 2,
                                     &result, 1);
  uint64_t counter = 0;
  h->cached_resolution = 0;
  if (mw_take_error(h->api, error, "get-shift-fraction failed") == 0 &&
      result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_LIST &&
      result.of.result.val->of.list.size >= 1) {
    mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
    if (entries[0].kind == MW_VAL_RECORD && entries[0].of.record.size >= 2) {
      mw_record_entry *fields = (mw_record_entry *)entries[0].of.record.data;
      if (fields[0].val.kind == MW_VAL_U64) {
        counter = fields[0].val.of.u64;
      }
      if (fields[1].val.kind == MW_VAL_U64) {
        h->cached_resolution = fields[1].val.of.u64;
      }
    }
  }
  h->api->resource_delete(args[0].of.resource);
  h->api->val_delete(&result);
  return counter;
}

uint64_t moonfmi_wasmtime_me_shift_resolution(void *raw) {
  return ((mw_me_handle *)raw)->cached_resolution;
}

static int32_t mw_me_set_interval_fraction_impl(mw_me_handle *h,
                                                uint32_t reference,
                                                uint64_t counter,
                                                uint64_t resolution) {
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_record_entry fields[2];
  memset(fields, 0, sizeof(fields));
  fields[0].name.size = 7;
  fields[0].name.data = (uint8_t *)"counter";
  fields[0].val.kind = MW_VAL_U64;
  fields[0].val.of.u64 = counter;
  fields[1].name.size = 10;
  fields[1].name.data = (uint8_t *)"resolution";
  fields[1].val.kind = MW_VAL_U64;
  fields[1].val.of.u64 = resolution;
  mw_val values[1];
  memset(values, 0, sizeof(values));
  values[0].kind = MW_VAL_RECORD;
  values[0].of.record.size = 2;
  values[0].of.record.data = fields;
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = h->api->resource_clone(h->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = 1;
  args[2].of.list.data = values;
  mw_val status;
  memset(&status, 0, sizeof(status));
  mw_error error = h->api->func_call(&h->set_interval_fraction, h->context,
                                     args, 3, &status, 1);
  int32_t failed = mw_take_error(h->api, error, "set-interval-fraction failed");
  h->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(h->api, &status, "set-interval-fraction failed");
  }
  return failed;
}

int32_t moonfmi_wasmtime_me_set_interval_fraction(void *raw, uint32_t reference,
                                                  uint64_t counter,
                                                  uint64_t resolution) {
  return mw_me_set_interval_fraction_impl((mw_me_handle *)raw, reference,
                                          counter, resolution);
}

uint64_t moonfmi_wasmtime_me_interval_fraction(void *raw, uint32_t reference) {
  mw_me_handle *h = (mw_me_handle *)raw;
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = h->api->resource_clone(h->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = h->api->func_call(&h->get_interval_fraction, h->context, args,
                                     2, &result, 1);
  uint64_t counter = 0;
  h->cached_resolution = 0;
  if (mw_take_error(h->api, error, "get-interval-fraction failed") == 0 &&
      result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_LIST &&
      result.of.result.val->of.list.size >= 1) {
    mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
    mw_val *fields = NULL;
    size_t count = 0;
    if (entries[0].kind == MW_VAL_TUPLE) {
      fields = (mw_val *)entries[0].of.list.data;
      count = entries[0].of.list.size;
    }
    if (fields != NULL && count >= 1 && fields[0].kind == MW_VAL_RECORD &&
        fields[0].of.record.size >= 2) {
      mw_record_entry *record = (mw_record_entry *)fields[0].of.record.data;
      if (record[0].val.kind == MW_VAL_U64) {
        counter = record[0].val.of.u64;
      }
      if (record[1].val.kind == MW_VAL_U64) {
        h->cached_resolution = record[1].val.of.u64;
      }
    }
  }
  h->api->resource_delete(args[0].of.resource);
  h->api->val_delete(&result);
  return counter;
}

moonbit_bytes_t moonfmi_wasmtime_me_first_dependency(void *raw,
                                                    uint32_t reference) {
  mw_me_handle *h = (mw_me_handle *)raw;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = h->api->resource_clone(h->resource.of.resource);
  args[1].kind = MW_VAL_U32;
  args[1].of.u32 = reference;
  mw_val result;
  memset(&result, 0, sizeof(result));
  mw_error error = h->api->func_call(&h->get_variable_dependencies, h->context,
                                     args, 2, &result, 1);
  char text[192];
  text[0] = '\0';
  if (mw_take_error(h->api, error, "get-variable-dependencies failed") == 0 &&
      result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_LIST &&
      result.of.result.val->of.list.size >= 1) {
    mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
    if (entries[0].kind == MW_VAL_RECORD && entries[0].of.record.size >= 5) {
      mw_record_entry *fields = (mw_record_entry *)entries[0].of.record.data;
      snprintf(text, sizeof(text), "%u,%u,%u,%u,%.*s",
               fields[0].val.of.u32, fields[1].val.of.u32, fields[2].val.of.u32,
               fields[3].val.of.u32, (int)fields[4].val.of.enumeration.size,
               (const char *)fields[4].val.of.enumeration.data);
    }
  }
  h->api->resource_delete(args[0].of.resource);
  h->api->val_delete(&result);
  size_t len = strlen(text);
  moonbit_bytes_t bytes = moonbit_make_bytes((int32_t)len, 0);
  if (len > 0) {
    memcpy(bytes, text, len);
  }
  return bytes;
}

int32_t moonfmi_wasmtime_se_set_debug_logging(void *raw, int32_t logging_on,
                                              moonbit_bytes_t categories,
                                              int32_t count) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  return mw_g_debug_logging(handle->api, handle->context, &handle->resource,
                            &handle->set_debug_logging, logging_on, categories,
                            count, "set-debug-logging failed");
}

int32_t moonfmi_wasmtime_se_reset(void *raw) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  mw_val status;
  memset(&status, 0, sizeof(status));
  int32_t failed = mw_se_call(handle, &handle->reset, &arg, 1, &status, 1,
                              "reset failed");
  handle->api->resource_delete(arg.of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "reset failed");
  }
  return failed;
}

int32_t moonfmi_wasmtime_se_enter_event(void *raw) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  mw_val status;
  memset(&status, 0, sizeof(status));
  int32_t failed = mw_se_call(handle, &handle->enter_event, &arg, 1, &status,
                              1, "enter-event-mode failed");
  handle->api->resource_delete(arg.of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "enter-event-mode failed");
  }
  return failed;
}

int32_t moonfmi_wasmtime_se_update_discrete(void *raw) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  mw_val result;
  memset(&result, 0, sizeof(result));
  int32_t failed = mw_se_call(handle, &handle->update_discrete, &arg, 1,
                              &result, 1, "update-discrete-states failed");
  handle->api->resource_delete(arg.of.resource);
  handle->next_event_time = 0.0;
  if (failed != 0) {
    return failed;
  }
  if (result.kind != MW_VAL_RESULT || !result.of.result.is_ok ||
      result.of.result.val == NULL ||
      result.of.result.val->kind != MW_VAL_RECORD) {
    mw_set_error("update-discrete-states returned no record");
    handle->api->val_delete(&result);
    return -1;
  }
  mw_record_entry *entries = (mw_record_entry *)result.of.result.val->of.record.data;
  size_t count = result.of.result.val->of.record.size;
  int32_t flags = 0;
  if (count >= 6) {
    if (entries[0].val.of.boolean) {
      flags |= 1;
    }
    if (entries[1].val.of.boolean) {
      flags |= 2;
    }
    if (entries[2].val.of.boolean) {
      flags |= 4;
    }
    if (entries[3].val.of.boolean) {
      flags |= 8;
    }
    if (entries[4].val.of.boolean) {
      flags |= 16;
    }
    if (entries[5].val.kind == MW_VAL_F64) {
      handle->next_event_time = entries[5].val.of.f64;
    }
  }
  handle->api->val_delete(&result);
  return flags;
}

double moonfmi_wasmtime_se_next_event_time(void *raw) {
  return ((mw_se_handle *)raw)->next_event_time;
}

int32_t moonfmi_wasmtime_se_evaluate_discrete(void *raw) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  mw_val status;
  memset(&status, 0, sizeof(status));
  int32_t failed = mw_se_call(handle, &handle->evaluate_discrete, &arg, 1,
                              &status, 1, "evaluate-discrete-states failed");
  handle->api->resource_delete(arg.of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, "evaluate-discrete-states failed");
  }
  return failed;
}

int32_t moonfmi_wasmtime_se_enter_configuration(void *raw) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  mw_val status;
  memset(&status, 0, sizeof(status));
  int32_t failed = mw_se_call(handle, &handle->enter_configuration, &arg, 1,
                              &status, 1, "enter-configuration-mode failed");
  handle->api->resource_delete(arg.of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status,
                          "enter-configuration-mode failed");
  }
  return failed;
}

int32_t moonfmi_wasmtime_se_exit_configuration(void *raw) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  mw_val status;
  memset(&status, 0, sizeof(status));
  int32_t failed = mw_se_call(handle, &handle->exit_configuration, &arg, 1,
                              &status, 1, "exit-configuration-mode failed");
  handle->api->resource_delete(arg.of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status,
                          "exit-configuration-mode failed");
  }
  return failed;
}
/* ---- SE clock intervals and shifts (decimal and fraction) -------------- */

static int32_t mw_se_put_f64(mw_se_handle *handle, mw_func *func,
                             uint32_t reference, double value,
                             const char *message) {
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val values[1];
  memset(values, 0, sizeof(values));
  values[0].kind = MW_VAL_F64;
  values[0].of.f64 = value;
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = 1;
  args[2].of.list.data = values;
  mw_val status;
  memset(&status, 0, sizeof(status));
  int32_t failed = mw_se_call(handle, func, args, 3, &status, 1, message);
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, message);
  }
  return failed;
}

/* Single-reference read for a list<f64> result; stores into last_f64. */
static int32_t mw_se_read_f64(mw_se_handle *handle, mw_func *func,
                              uint32_t reference, const char *message) {
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  int32_t failed = mw_se_call(handle, func, args, 2, &result, 1, message);
  handle->api->resource_delete(args[0].of.resource);
  handle->last_f64 = 0.0;
  if (failed == 0) {
    if (result.kind != MW_VAL_RESULT || !result.of.result.is_ok ||
        result.of.result.val == NULL ||
        result.of.result.val->kind != MW_VAL_LIST ||
        result.of.result.val->of.list.size < 1) {
      mw_set_error(message);
      failed = -1;
    } else {
      mw_val *values = (mw_val *)result.of.result.val->of.list.data;
      if (values[0].kind == MW_VAL_F64) {
        handle->last_f64 = values[0].of.f64;
      } else {
        mw_set_error(message);
        failed = -1;
      }
    }
  }
  handle->api->val_delete(&result);
  return failed;
}

static void mw_se_fill_fraction(mw_record_entry *entries, uint32_t value,
                                uint32_t resolution) {
  memset(entries, 0, 2 * sizeof(mw_record_entry));
  entries[0].name.data = "counter";
  entries[0].name.size = 7;
  entries[0].val.kind = MW_VAL_U64;
  entries[0].val.of.u64 = (uint64_t)value;
  entries[1].name.data = "resolution";
  entries[1].name.size = 10;
  entries[1].val.kind = MW_VAL_U64;
  entries[1].val.of.u64 = (uint64_t)resolution;
}

static int32_t mw_se_put_fraction(mw_se_handle *handle, mw_func *func,
                                  uint32_t reference, uint32_t value,
                                  uint32_t resolution, const char *message) {
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_record_entry entries[2];
  mw_se_fill_fraction(entries, value, resolution);
  mw_val values[1];
  memset(values, 0, sizeof(values));
  values[0].kind = MW_VAL_RECORD;
  values[0].of.record.data = entries;
  values[0].of.record.size = 2;
  mw_val args[3];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  args[2].kind = MW_VAL_LIST;
  args[2].of.list.size = 1;
  args[2].of.list.data = values;
  mw_val status;
  memset(&status, 0, sizeof(status));
  int32_t failed = mw_se_call(handle, func, args, 3, &status, 1, message);
  handle->api->resource_delete(args[0].of.resource);
  if (failed == 0) {
    failed = mw_status_ok(handle->api, &status, message);
  }
  return failed;
}

/* One record -> value/resolution, keyed by field-name length. */
static int32_t mw_se_parse_fraction(mw_val *entry, uint32_t *value,
                                    uint32_t *resolution) {
  if (entry->kind != MW_VAL_RECORD) {
    return -1;
  }
  mw_record_entry *fields = (mw_record_entry *)entry->of.record.data;
  size_t count = entry->of.record.size;
  int32_t found = 0;
  for (size_t i = 0; i < count; i++) {
    if (fields[i].val.kind != MW_VAL_U64) {
      continue;
    }
    if (fields[i].name.size == 7) {
      *value = (uint32_t)fields[i].val.of.u64;
      found |= 1;
    } else if (fields[i].name.size == 10) {
      *resolution = (uint32_t)fields[i].val.of.u64;
      found |= 2;
    }
  }
  return found == 3 ? 0 : -1;
}

/* list<interval-fraction> or list<tuple<interval-fraction, qualifier>>. */
static int32_t mw_se_read_fraction(mw_se_handle *handle, mw_func *func,
                                   uint32_t reference, int32_t with_qualifier,
                                   const char *message) {
  mw_val vrs[1];
  memset(vrs, 0, sizeof(vrs));
  vrs[0].kind = MW_VAL_U32;
  vrs[0].of.u32 = reference;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = vrs;
  mw_val result;
  memset(&result, 0, sizeof(result));
  int32_t failed = mw_se_call(handle, func, args, 2, &result, 1, message);
  handle->api->resource_delete(args[0].of.resource);
  handle->last_value = 0;
  handle->last_resolution = 1;
  handle->last_qualifier = 0;
  if (failed == 0) {
    if (result.kind != MW_VAL_RESULT || !result.of.result.is_ok ||
        result.of.result.val == NULL ||
        result.of.result.val->kind != MW_VAL_LIST ||
        result.of.result.val->of.list.size < 1) {
      mw_set_error(message);
      failed = -1;
    } else {
      mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
      mw_val *fraction = &entries[0];
      mw_val *owner = NULL;
      if (entries[0].kind == MW_VAL_TUPLE && entries[0].of.list.size >= 2) {
        mw_val *tuple = (mw_val *)entries[0].of.list.data;
        fraction = &tuple[0];
        owner = &tuple[1];
      }
      if (mw_se_parse_fraction(fraction, &handle->last_value,
                               &handle->last_resolution) != 0) {
        mw_set_error(message);
        failed = -1;
      } else if (with_qualifier && owner != NULL &&
                 owner->kind == MW_VAL_ENUM) {
        const char *name = (const char *)owner->of.enumeration.data;
        size_t len = owner->of.enumeration.size;
        if (len == 17 && memcmp(name, "interval-changed", 16) == 0) {
          handle->last_qualifier = 2;
        } else if (len == 19) {
          handle->last_qualifier = 1;
        } else {
          handle->last_qualifier = 0;
        }
      }
    }
  }
  handle->api->val_delete(&result);
  return failed;
}

int32_t moonfmi_wasmtime_se_set_shift_decimal(void *raw, uint32_t reference,
                                              double shift) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  return mw_se_put_f64(handle, &handle->set_shift_decimal, reference, shift,
                       "set-shift-decimal failed");
}

int32_t moonfmi_wasmtime_se_get_shift_decimal(void *raw, uint32_t reference) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  return mw_se_read_f64(handle, &handle->get_shift_decimal, reference,
                        "get-shift-decimal failed");
}

int32_t moonfmi_wasmtime_se_set_interval_decimal(void *raw, uint32_t reference,
                                                 double interval) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  return mw_se_put_f64(handle, &handle->set_interval_decimal, reference,
                       interval, "set-interval-decimal failed");
}

int32_t moonfmi_wasmtime_se_set_shift_fraction(void *raw, uint32_t reference,
                                               uint32_t value,
                                               uint32_t resolution) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  return mw_se_put_fraction(handle, &handle->set_shift_fraction, reference,
                            value, resolution, "set-shift-fraction failed");
}

int32_t moonfmi_wasmtime_se_get_shift_fraction(void *raw, uint32_t reference) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  return mw_se_read_fraction(handle, &handle->get_shift_fraction, reference, 0,
                             "get-shift-fraction failed");
}

int32_t moonfmi_wasmtime_se_set_interval_fraction(void *raw, uint32_t reference,
                                                  uint32_t value,
                                                  uint32_t resolution) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  return mw_se_put_fraction(handle, &handle->set_interval_fraction, reference,
                            value, resolution, "set-interval-fraction failed");
}

int32_t moonfmi_wasmtime_se_get_interval_fraction(void *raw,
                                                  uint32_t reference) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  return mw_se_read_fraction(handle, &handle->get_interval_fraction, reference,
                             1, "get-interval-fraction failed");
}

double moonfmi_wasmtime_se_last_f64(void *raw) {
  return ((mw_se_handle *)raw)->last_f64;
}

uint32_t moonfmi_wasmtime_se_last_value(void *raw) {
  return ((mw_se_handle *)raw)->last_value;
}

uint32_t moonfmi_wasmtime_se_last_resolution(void *raw) {
  return ((mw_se_handle *)raw)->last_resolution;
}

int32_t moonfmi_wasmtime_se_last_qualifier(void *raw) {
  return ((mw_se_handle *)raw)->last_qualifier;
}

/* ---- SE typed variable channels ---------------------------------------- */

int32_t moonfmi_wasmtime_se_set_boolean(void *raw, uint32_t reference,
                                        int32_t value) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val input;
  memset(&input, 0, sizeof(input));
  input.kind = MW_VAL_BOOL;
  input.of.boolean = value != 0;
  return mw_g_val_list(handle->api, handle->context, &handle->resource,
                       &handle->set_boolean, reference, &input, NULL);
}

int32_t moonfmi_wasmtime_se_get_boolean(void *raw, uint32_t reference) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val output;
  memset(&output, 0, sizeof(output));
  int32_t failed = mw_g_val_list(handle->api, handle->context,
                                 &handle->resource, &handle->get_boolean,
                                 reference, NULL, &output);
  if (failed != 0) {
    return -1;
  }
  int32_t value = output.kind == MW_VAL_BOOL && output.of.boolean ? 1 : 0;
  handle->api->val_delete(&output);
  return value;
}

int32_t moonfmi_wasmtime_se_set_int32(void *raw, uint32_t reference,
                                      int32_t value) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val input;
  memset(&input, 0, sizeof(input));
  input.kind = MW_VAL_S32;
  input.of.s32 = value;
  return mw_g_val_list(handle->api, handle->context, &handle->resource,
                       &handle->set_int32, reference, &input, NULL);
}

int32_t moonfmi_wasmtime_se_get_int32(void *raw, uint32_t reference,
                                      int32_t *out) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val output;
  memset(&output, 0, sizeof(output));
  int32_t failed =
      mw_g_val_list(handle->api, handle->context, &handle->resource,
                    &handle->get_int32, reference, NULL, &output);
  if (failed != 0) {
    return -1;
  }
  handle->last_value = (uint32_t)(output.kind == MW_VAL_S32 ? output.of.s32 : 0);
  handle->api->val_delete(&output);
  return 0;
}

int32_t moonfmi_wasmtime_se_last_int32(void *raw) {
  return (int32_t)((mw_se_handle *)raw)->last_value;
}

/* ---- SE wide numeric channels ------------------------------------------ */

int32_t moonfmi_wasmtime_se_set_int64(void *raw, uint32_t reference,
                                      int64_t value) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val input;
  memset(&input, 0, sizeof(input));
  input.kind = MW_VAL_S64;
  input.of.s64 = value;
  return mw_g_val_list(handle->api, handle->context, &handle->resource,
                       &handle->set_int64, reference, &input, NULL);
}

int32_t moonfmi_wasmtime_se_get_int64(void *raw, uint32_t reference) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val output;
  memset(&output, 0, sizeof(output));
  int32_t failed =
      mw_g_val_list(handle->api, handle->context, &handle->resource,
                    &handle->get_int64, reference, NULL, &output);
  if (failed != 0) {
    return -1;
  }
  handle->last_s64 = output.kind == MW_VAL_S64 ? output.of.s64 : 0;
  handle->api->val_delete(&output);
  return 0;
}

int64_t moonfmi_wasmtime_se_last_s64(void *raw) {
  return ((mw_se_handle *)raw)->last_s64;
}

int32_t moonfmi_wasmtime_se_set_uint32(void *raw, uint32_t reference,
                                       uint32_t value) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val input;
  memset(&input, 0, sizeof(input));
  input.kind = MW_VAL_U32;
  input.of.u32 = value;
  return mw_g_val_list(handle->api, handle->context, &handle->resource,
                       &handle->set_uint32, reference, &input, NULL);
}

int32_t moonfmi_wasmtime_se_get_uint32(void *raw, uint32_t reference) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val output;
  memset(&output, 0, sizeof(output));
  int32_t failed =
      mw_g_val_list(handle->api, handle->context, &handle->resource,
                    &handle->get_uint32, reference, NULL, &output);
  if (failed != 0) {
    return -1;
  }
  handle->last_value = output.kind == MW_VAL_U32 ? output.of.u32 : 0;
  handle->api->val_delete(&output);
  return 0;
}

int32_t moonfmi_wasmtime_se_set_uint64(void *raw, uint32_t reference,
                                       uint64_t value) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val input;
  memset(&input, 0, sizeof(input));
  input.kind = MW_VAL_U64;
  input.of.u64 = value;
  return mw_g_val_list(handle->api, handle->context, &handle->resource,
                       &handle->set_uint64, reference, &input, NULL);
}

int32_t moonfmi_wasmtime_se_get_uint64(void *raw, uint32_t reference) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val output;
  memset(&output, 0, sizeof(output));
  int32_t failed =
      mw_g_val_list(handle->api, handle->context, &handle->resource,
                    &handle->get_uint64, reference, NULL, &output);
  if (failed != 0) {
    return -1;
  }
  handle->last_u64 = output.kind == MW_VAL_U64 ? output.of.u64 : 0;
  handle->api->val_delete(&output);
  return 0;
}

uint64_t moonfmi_wasmtime_se_last_u64(void *raw) {
  return ((mw_se_handle *)raw)->last_u64;
}

int32_t moonfmi_wasmtime_se_set_float32(void *raw, uint32_t reference,
                                        double value) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val input;
  memset(&input, 0, sizeof(input));
  input.kind = MW_VAL_F32;
  input.of.f32 = (float)value;
  return mw_g_val_list(handle->api, handle->context, &handle->resource,
                       &handle->set_float32, reference, &input, NULL);
}

int32_t moonfmi_wasmtime_se_get_float32(void *raw, uint32_t reference) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val output;
  memset(&output, 0, sizeof(output));
  int32_t failed =
      mw_g_val_list(handle->api, handle->context, &handle->resource,
                    &handle->get_float32, reference, NULL, &output);
  if (failed != 0) {
    return -1;
  }
  handle->last_f64 = output.kind == MW_VAL_F32 ? (double)output.of.f32 : 0.0;
  handle->api->val_delete(&output);
  return 0;
}

/* ---- SE small integer channels ----------------------------------------- */

int32_t moonfmi_wasmtime_se_set_int8(void *raw, uint32_t reference,
                                     int32_t value) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val input;
  memset(&input, 0, sizeof(input));
  input.kind = MW_VAL_S8;
  input.of.s8 = (int8_t)value;
  return mw_g_val_list(handle->api, handle->context, &handle->resource,
                       &handle->set_int8, reference, &input, NULL);
}

int32_t moonfmi_wasmtime_se_get_int8(void *raw, uint32_t reference) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val output;
  memset(&output, 0, sizeof(output));
  int32_t failed =
      mw_g_val_list(handle->api, handle->context, &handle->resource,
                    &handle->get_int8, reference, NULL, &output);
  if (failed != 0) {
    return -1;
  }
  handle->last_value = (uint32_t)(output.kind == MW_VAL_S8 ? output.of.s8 : 0);
  handle->api->val_delete(&output);
  return 0;
}

int32_t moonfmi_wasmtime_se_set_uint8(void *raw, uint32_t reference,
                                      uint32_t value) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val input;
  memset(&input, 0, sizeof(input));
  input.kind = MW_VAL_U8;
  input.of.u8 = (uint8_t)value;
  return mw_g_val_list(handle->api, handle->context, &handle->resource,
                       &handle->set_uint8, reference, &input, NULL);
}

int32_t moonfmi_wasmtime_se_get_uint8(void *raw, uint32_t reference) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val output;
  memset(&output, 0, sizeof(output));
  int32_t failed =
      mw_g_val_list(handle->api, handle->context, &handle->resource,
                    &handle->get_uint8, reference, NULL, &output);
  if (failed != 0) {
    return -1;
  }
  handle->last_value = output.kind == MW_VAL_U8 ? output.of.u8 : 0;
  handle->api->val_delete(&output);
  return 0;
}

int32_t moonfmi_wasmtime_se_set_int16(void *raw, uint32_t reference,
                                      int32_t value) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val input;
  memset(&input, 0, sizeof(input));
  input.kind = MW_VAL_S16;
  input.of.s16 = (int16_t)value;
  return mw_g_val_list(handle->api, handle->context, &handle->resource,
                       &handle->set_int16, reference, &input, NULL);
}

int32_t moonfmi_wasmtime_se_get_int16(void *raw, uint32_t reference) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val output;
  memset(&output, 0, sizeof(output));
  int32_t failed =
      mw_g_val_list(handle->api, handle->context, &handle->resource,
                    &handle->get_int16, reference, NULL, &output);
  if (failed != 0) {
    return -1;
  }
  handle->last_value =
      (uint32_t)(output.kind == MW_VAL_S16 ? output.of.s16 : 0);
  handle->api->val_delete(&output);
  return 0;
}

int32_t moonfmi_wasmtime_se_set_uint16(void *raw, uint32_t reference,
                                       uint32_t value) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val input;
  memset(&input, 0, sizeof(input));
  input.kind = MW_VAL_U16;
  input.of.u16 = (uint16_t)value;
  return mw_g_val_list(handle->api, handle->context, &handle->resource,
                       &handle->set_uint16, reference, &input, NULL);
}

int32_t moonfmi_wasmtime_se_get_uint16(void *raw, uint32_t reference) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val output;
  memset(&output, 0, sizeof(output));
  int32_t failed =
      mw_g_val_list(handle->api, handle->context, &handle->resource,
                    &handle->get_uint16, reference, NULL, &output);
  if (failed != 0) {
    return -1;
  }
  handle->last_value = output.kind == MW_VAL_U16 ? output.of.u16 : 0;
  handle->api->val_delete(&output);
  return 0;
}/* ---- SE string and binary channels ------------------------------------- */

int32_t moonfmi_wasmtime_se_set_string(void *raw, uint32_t reference,
                                       moonbit_bytes_t text) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  return mw_g_str(handle->api, handle->context, &handle->resource,
                  &handle->set_string, reference, MW_VAL_STRING, text, NULL);
}

moonbit_bytes_t moonfmi_wasmtime_se_get_string(void *raw, uint32_t reference) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  moonbit_bytes_t out = moonbit_make_bytes(0, 0);
  mw_g_str(handle->api, handle->context, &handle->resource, &handle->get_string,
           reference, MW_VAL_STRING, NULL, &out);
  return out;
}

int32_t moonfmi_wasmtime_se_set_binary(void *raw, uint32_t reference,
                                       moonbit_bytes_t data) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  return mw_g_str(handle->api, handle->context, &handle->resource,
                  &handle->set_binary, reference, MW_VAL_LIST, data, NULL);
}

moonbit_bytes_t moonfmi_wasmtime_se_get_binary(void *raw, uint32_t reference) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  moonbit_bytes_t out = moonbit_make_bytes(0, 0);
  mw_g_str(handle->api, handle->context, &handle->resource, &handle->get_binary,
           reference, MW_VAL_LIST, NULL, &out);
  return out;
}
/* ---- SE dependencies and derivatives ----------------------------------- */

uint64_t moonfmi_wasmtime_se_dependency_count(void *raw, uint32_t reference) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_U32;
  args[1].of.u32 = reference;
  mw_val result;
  memset(&result, 0, sizeof(result));
  int32_t failed = mw_se_call(handle, &handle->get_dependency_count, args, 2,
                              &result, 1, "dependency count failed");
  uint64_t value = 0;
  if (failed == 0 && result.kind == MW_VAL_RESULT &&
      result.of.result.is_ok && result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_U64) {
    value = result.of.result.val->of.u64;
  }
  handle->api->resource_delete(args[0].of.resource);
  handle->api->val_delete(&result);
  return value;
}

static int32_t mw_se_derivative_values(
    mw_se_handle *handle, mw_func *func, const uint32_t *unknowns,
    int32_t n_unknowns, const uint32_t *knowns, int32_t n_knowns,
    const double *seed, int32_t n_seed, double *out, int32_t capacity,
    int32_t *count) {
  return mw_g_derivative(handle->api, handle->context, &handle->resource, func,
                         unknowns, n_unknowns, knowns, n_knowns, seed, n_seed,
                         out, capacity, count, "derivative failed");
}

int32_t moonfmi_wasmtime_se_directional_derivative_values(
    void *raw, const uint32_t *unknowns, int32_t n_unknowns,
    const uint32_t *knowns, int32_t n_knowns, const double *seed,
    int32_t n_seed, double *out, int32_t capacity) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  int32_t count = 0;
  int32_t failed =
      mw_se_derivative_values(handle, &handle->get_directional_derivative,
                              unknowns, n_unknowns, knowns, n_knowns, seed,
                              n_seed, out, capacity, &count);
  return failed == 0 ? count : -1;
}

int32_t moonfmi_wasmtime_se_adjoint_derivative_values(
    void *raw, const uint32_t *unknowns, int32_t n_unknowns,
    const uint32_t *knowns, int32_t n_knowns, const double *seed,
    int32_t n_seed, double *out, int32_t capacity) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  int32_t count = 0;
  int32_t failed = mw_se_derivative_values(
      handle, &handle->get_adjoint_derivative, unknowns, n_unknowns, knowns,
      n_knowns, seed, n_seed, out, capacity, &count);
  return failed == 0 ? count : -1;
}

double moonfmi_wasmtime_se_directional_derivative(void *raw, double seed) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  uint32_t unknown = 2;
  uint32_t known = 0;
  double out[1] = {0.0};
  int32_t count = 0;
  if (mw_se_derivative_values(handle, &handle->get_directional_derivative,
                              &unknown, 1, &known, 1, &seed, 1, out, 1,
                              &count) != 0 ||
      count < 1) {
    return 0.0;
  }
  return out[0];
}

double moonfmi_wasmtime_se_adjoint_derivative(void *raw, double seed) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  uint32_t unknown = 2;
  uint32_t known = 0;
  double out[1] = {0.0};
  int32_t count = 0;
  if (mw_se_derivative_values(handle, &handle->get_adjoint_derivative, &unknown,
                              1, &known, 1, &seed, 1, out, 1, &count) != 0 ||
      count < 1) {
    return 0.0;
  }
  return out[0];
}
/* ---- SE FMU state and counts ------------------------------------------- */

int32_t moonfmi_wasmtime_se_save_state(void *raw, moonbit_bytes_t out,
                                       int32_t capacity) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  mw_val result;
  memset(&result, 0, sizeof(result));
  int32_t failed = mw_se_call(handle, &handle->get_fmu_state, &arg, 1, &result,
                              1, "get-fmu-state failed");
  handle->api->resource_delete(arg.of.resource);
  int32_t length = -1;
  if (failed == 0 && result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_LIST &&
      result.of.result.val->of.list.size <= (size_t)capacity) {
    size_t size = result.of.result.val->of.list.size;
    mw_val *values = (mw_val *)result.of.result.val->of.list.data;
    uint8_t *target = (uint8_t *)out;
    for (size_t i = 0; i < size; i++) {
      target[i] = values[i].kind == MW_VAL_U8 ? values[i].of.u8 : 0;
    }
    length = (int32_t)size;
  } else if (failed == 0) {
    mw_set_error("get-fmu-state returned no bytes");
  }
  handle->api->val_delete(&result);
  return length;
}

int32_t moonfmi_wasmtime_se_restore_state(void *raw, moonbit_bytes_t data,
                                          int32_t length) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val *values =
      (mw_val *)calloc((size_t)(length > 0 ? length : 1), sizeof(mw_val));
  if (values == NULL) {
    mw_set_error("out of memory");
    return -1;
  }
  const uint8_t *bytes = (const uint8_t *)data;
  for (int32_t i = 0; i < length; i++) {
    values[i].kind = MW_VAL_U8;
    values[i].of.u8 = bytes[i];
  }
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = (size_t)length;
  args[1].of.list.data = values;
  mw_val status;
  memset(&status, 0, sizeof(status));
  int32_t failed = mw_se_call(handle, &handle->set_fmu_state, args, 2, &status,
                              1, "set-fmu-state failed");
  handle->api->resource_delete(args[0].of.resource);
  free(values);
  return failed;
}

uint64_t moonfmi_wasmtime_se_count_states(void *raw) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val arg;
  memset(&arg, 0, sizeof(arg));
  arg.kind = MW_VAL_RESOURCE;
  arg.of.resource = handle->api->resource_clone(handle->resource.of.resource);
  mw_val result;
  memset(&result, 0, sizeof(result));
  int32_t failed = mw_se_call(handle, &handle->count_states, &arg, 1, &result,
                              1, "get-number-of-continuous-states failed");
  uint64_t value = 0;
  if (failed == 0 && result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_U64) {
    value = result.of.result.val->of.u64;
  }
  handle->api->resource_delete(arg.of.resource);
  handle->api->val_delete(&result);
  return value;
}
double moonfmi_wasmtime_se_output_derivative(void *raw, uint32_t reference,
                                             uint32_t order) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  mw_val tuple_values[2];
  memset(tuple_values, 0, sizeof(tuple_values));
  tuple_values[0].kind = MW_VAL_U32;
  tuple_values[0].of.u32 = reference;
  tuple_values[1].kind = MW_VAL_U32;
  tuple_values[1].of.u32 = order;
  mw_val requests[1];
  memset(requests, 0, sizeof(requests));
  requests[0].kind = MW_VAL_TUPLE;
  requests[0].of.list.size = 2;
  requests[0].of.list.data = tuple_values;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_LIST;
  args[1].of.list.size = 1;
  args[1].of.list.data = requests;
  mw_val result;
  memset(&result, 0, sizeof(result));
  int32_t failed = mw_se_call(handle, &handle->get_output_derivatives, args, 2,
                              &result, 1, "get-output-derivatives failed");
  double value = 0.0;
  if (failed == 0 && result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_LIST &&
      result.of.result.val->of.list.size >= 1) {
    mw_val *values = (mw_val *)result.of.result.val->of.list.data;
    if (values[0].kind == MW_VAL_F64) {
      value = values[0].of.f64;
    }
  }
  handle->api->resource_delete(args[0].of.resource);
  handle->api->val_delete(&result);
  return value;
}
uint64_t moonfmi_wasmtime_se_first_dependency(void *raw, uint32_t reference) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  handle->last_value = 0;
  handle->last_qualifier = 0;
  mw_val args[2];
  memset(args, 0, sizeof(args));
  args[0].kind = MW_VAL_RESOURCE;
  args[0].of.resource = handle->api->resource_clone(handle->resource.of.resource);
  args[1].kind = MW_VAL_U32;
  args[1].of.u32 = reference;
  mw_val result;
  memset(&result, 0, sizeof(result));
  int32_t failed = mw_se_call(handle, &handle->get_variable_dependencies, args,
                              2, &result, 1,
                              "get-variable-dependencies failed");
  uint64_t count = 0;
  if (failed == 0 && result.kind == MW_VAL_RESULT && result.of.result.is_ok &&
      result.of.result.val != NULL &&
      result.of.result.val->kind == MW_VAL_LIST) {
    size_t size = result.of.result.val->of.list.size;
    count = (uint64_t)size;
    if (size >= 1) {
      mw_val *entries = (mw_val *)result.of.result.val->of.list.data;
      if (entries[0].kind == MW_VAL_RECORD) {
        mw_record_entry *fields = (mw_record_entry *)entries[0].of.record.data;
        size_t field_count = entries[0].of.record.size;
        for (size_t i = 0; i < field_count; i++) {
          if (fields[i].name.size == 29 &&
              fields[i].val.kind == MW_VAL_U32) {
            handle->last_value = fields[i].val.of.u32;
          } else if (fields[i].name.size == 4 &&
                     fields[i].val.kind == MW_VAL_ENUM) {
            const char *name = (const char *)fields[i].val.of.enumeration.data;
            size_t len = fields[i].val.of.enumeration.size;
            if (len == 9) {
              handle->last_qualifier = 0;
            } else if (len == 8) {
              handle->last_qualifier = 1;
            } else if (len == 5) {
              handle->last_qualifier = 2;
            } else if (len == 7) {
              handle->last_qualifier = 3;
            } else {
              handle->last_qualifier = 4;
            }
          }
        }
      }
    }
  }
  handle->api->resource_delete(args[0].of.resource);
  handle->api->val_delete(&result);
  return count;
}

/* ---- SE list-shaped channels --------------------------------------------
   The scheduled-execution WIT takes list<value-reference> plus list<T> and
   returns list<T>. These entry points marshal whole lists; upstream lets one
   reference cover several values (array variables), so the value count is
   independent of the reference count. */

/* ---- SE list-shaped channels --------------------------------------------
   The scheduled-execution WIT takes list<value-reference> plus list<T> and
   returns list<T>. These entry points marshal whole lists through the
   shared mw_g_batch_* helpers. */

static int32_t mw_se_batch_set(mw_se_handle *handle, mw_func *func,
                               const uint32_t *references,
                               int32_t n_references, mw_val *values,
                               int32_t n_values, const char *what) {
  return mw_g_batch_set(handle->api, handle->context, &handle->resource, func,
                        references, n_references, values, n_values, what);
}

static int32_t mw_se_batch_get(mw_se_handle *handle, mw_func *func,
                               const uint32_t *references,
                               int32_t n_references, mw_val *out,
                               int32_t capacity, int32_t *count_out,
                               const char *what) {
  return mw_g_batch_read(handle->api, handle->context, &handle->resource,
                         func, references, n_references, out, capacity,
                         count_out, what);
}

/* Fixed-width integer channels share one marshalling shape; the value kind
   and the target field differ per type. */
#define MW_SE_BATCH_INT(suffix, mwkind, field, ctype)                          \
  int32_t moonfmi_wasmtime_se_set_##suffix##_values(                           \
      void *raw, const uint32_t *references, int32_t n_references,             \
      const ctype *values, int32_t n_values) {                                 \
    mw_se_handle *handle = (mw_se_handle *)raw;                                \
    if (values == NULL || n_values <= 0) {                                     \
      mw_set_error("set-" #suffix " failed");                                  \
      return -1;                                                               \
    }                                                                          \
    mw_val *items =                                                            \
        (mw_val *)calloc((size_t)n_values, sizeof(mw_val));                    \
    if (items == NULL) {                                                       \
      mw_set_error("out of memory");                                           \
      return -1;                                                               \
    }                                                                          \
    for (int32_t i = 0; i < n_values; i++) {                                   \
      items[i].kind = mwkind;                                                  \
      items[i].of.field = values[i];                                           \
    }                                                                          \
    int32_t failed =                                                           \
        mw_se_batch_set(handle, &handle->set_##suffix, references,             \
                        n_references, items, n_values, "set-" #suffix " failed");\
    free(items);                                                               \
    return failed;                                                             \
  }                                                                            \
  int32_t moonfmi_wasmtime_se_get_##suffix##_values(                           \
      void *raw, const uint32_t *references, int32_t n_references,             \
      ctype *out, int32_t capacity) {                                          \
    mw_se_handle *handle = (mw_se_handle *)raw;                                \
    if (out == NULL || capacity <= 0) {                                        \
      mw_set_error("get-" #suffix " failed");                                  \
      return -1;                                                               \
    }                                                                          \
    mw_val *items = (mw_val *)calloc((size_t)capacity, sizeof(mw_val));        \
    if (items == NULL) {                                                       \
      mw_set_error("out of memory");                                           \
      return -1;                                                               \
    }                                                                          \
    int32_t count = 0;                                                         \
    int32_t failed =                                                           \
        mw_se_batch_get(handle, &handle->get_##suffix, references,             \
                        n_references, items, capacity, &count,                 \
                        "get-" #suffix " failed");                             \
    if (failed == 0) {                                                         \
      for (int32_t i = 0; i < count; i++) {                                    \
        if (items[i].kind != mwkind) {                                         \
          mw_set_error("get-" #suffix " returned an unexpected value kind");   \
          failed = -1;                                                         \
          break;                                                               \
        }                                                                      \
        out[i] = (ctype)items[i].of.field;                                     \
      }                                                                        \
    }                                                                          \
    free(items);                                                               \
    return failed == 0 ? count : -1;                                           \
  }

MW_SE_BATCH_INT(int8, MW_VAL_S8, s8, int32_t)
MW_SE_BATCH_INT(int16, MW_VAL_S16, s16, int32_t)
MW_SE_BATCH_INT(int32, MW_VAL_S32, s32, int32_t)
MW_SE_BATCH_INT(int64, MW_VAL_S64, s64, int64_t)
MW_SE_BATCH_INT(uint8, MW_VAL_U8, u8, uint32_t)
MW_SE_BATCH_INT(uint16, MW_VAL_U16, u16, uint32_t)
MW_SE_BATCH_INT(uint32, MW_VAL_U32, u32, uint32_t)
MW_SE_BATCH_INT(uint64, MW_VAL_U64, u64, uint64_t)

#undef MW_SE_BATCH_INT

#define MW_SE_BATCH_REAL(suffix, mwkind, field, ctype, cast)                   \
  int32_t moonfmi_wasmtime_se_set_##suffix##_values(                           \
      void *raw, const uint32_t *references, int32_t n_references,             \
      const double *values, int32_t n_values) {                                \
    mw_se_handle *handle = (mw_se_handle *)raw;                                \
    if (values == NULL || n_values <= 0) {                                     \
      mw_set_error("set-" #suffix " failed");                                  \
      return -1;                                                               \
    }                                                                          \
    mw_val *items =                                                            \
        (mw_val *)calloc((size_t)n_values, sizeof(mw_val));                    \
    if (items == NULL) {                                                       \
      mw_set_error("out of memory");                                           \
      return -1;                                                               \
    }                                                                          \
    for (int32_t i = 0; i < n_values; i++) {                                   \
      items[i].kind = mwkind;                                                  \
      items[i].of.field = cast;                                                \
    }                                                                          \
    int32_t failed =                                                           \
        mw_se_batch_set(handle, &handle->set_##suffix, references,             \
                        n_references, items, n_values, "set-" #suffix " failed");\
    free(items);                                                               \
    return failed;                                                             \
  }                                                                            \
  int32_t moonfmi_wasmtime_se_get_##suffix##_values(                           \
      void *raw, const uint32_t *references, int32_t n_references,             \
      double *out, int32_t capacity) {                                         \
    mw_se_handle *handle = (mw_se_handle *)raw;                                \
    if (out == NULL || capacity <= 0) {                                        \
      mw_set_error("get-" #suffix " failed");                                  \
      return -1;                                                               \
    }                                                                          \
    mw_val *items = (mw_val *)calloc((size_t)capacity, sizeof(mw_val));        \
    if (items == NULL) {                                                       \
      mw_set_error("out of memory");                                           \
      return -1;                                                               \
    }                                                                          \
    int32_t count = 0;                                                         \
    int32_t failed =                                                           \
        mw_se_batch_get(handle, &handle->get_##suffix, references,             \
                        n_references, items, capacity, &count,                 \
                        "get-" #suffix " failed");                             \
    if (failed == 0) {                                                         \
      for (int32_t i = 0; i < count; i++) {                                    \
        if (items[i].kind != mwkind) {                                         \
          mw_set_error("get-" #suffix " returned an unexpected value kind");   \
          failed = -1;                                                         \
          break;                                                               \
        }                                                                      \
        out[i] = (double)items[i].of.field;                                    \
      }                                                                        \
    }                                                                          \
    free(items);                                                               \
    return failed == 0 ? count : -1;                                           \
  }

MW_SE_BATCH_REAL(float32, MW_VAL_F32, f32, float, (float)values[i])
MW_SE_BATCH_REAL(float64, MW_VAL_F64, f64, double, values[i])
MW_SE_BATCH_REAL(shift_decimal, MW_VAL_F64, f64, double, values[i])

#undef MW_SE_BATCH_REAL

int32_t moonfmi_wasmtime_se_set_boolean_values(
    void *raw, const uint32_t *references, int32_t n_references,
    const int32_t *values, int32_t n_values) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  if (values == NULL || n_values <= 0) {
    mw_set_error("set-boolean failed");
    return -1;
  }
  mw_val *items = (mw_val *)calloc((size_t)n_values, sizeof(mw_val));
  if (items == NULL) {
    mw_set_error("out of memory");
    return -1;
  }
  for (int32_t i = 0; i < n_values; i++) {
    items[i].kind = MW_VAL_BOOL;
    items[i].of.boolean = values[i] != 0;
  }
  int32_t failed =
      mw_se_batch_set(handle, &handle->set_boolean, references, n_references,
                      items, n_values, "set-boolean failed");
  free(items);
  return failed;
}

int32_t moonfmi_wasmtime_se_get_boolean_values(void *raw,
                                               const uint32_t *references,
                                               int32_t n_references,
                                               int32_t *out, int32_t capacity) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  if (out == NULL || capacity <= 0) {
    mw_set_error("get-boolean failed");
    return -1;
  }
  mw_val *items = (mw_val *)calloc((size_t)capacity, sizeof(mw_val));
  if (items == NULL) {
    mw_set_error("out of memory");
    return -1;
  }
  int32_t count = 0;
  int32_t failed = mw_se_batch_get(handle, &handle->get_boolean, references,
                                   n_references, items, capacity, &count,
                                   "get-boolean failed");
  if (failed == 0) {
    for (int32_t i = 0; i < count; i++) {
      if (items[i].kind != MW_VAL_BOOL) {
        mw_set_error("get-boolean returned an unexpected value kind");
        failed = -1;
        break;
      }
      out[i] = items[i].of.boolean ? 1 : 0;
    }
  }
  free(items);
  return failed == 0 ? count : -1;
}

int32_t moonfmi_wasmtime_se_set_clock_values(
    void *raw, const uint32_t *references, int32_t n_references,
    const int32_t *values, int32_t n_values) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  if (values == NULL || n_values <= 0) {
    mw_set_error("set-clock failed");
    return -1;
  }
  mw_val *items = (mw_val *)calloc((size_t)n_values, sizeof(mw_val));
  if (items == NULL) {
    mw_set_error("out of memory");
    return -1;
  }
  for (int32_t i = 0; i < n_values; i++) {
    items[i].kind = MW_VAL_BOOL;
    items[i].of.boolean = values[i] != 0;
  }
  int32_t failed = mw_se_batch_set(handle, &handle->set_clock, references,
                                   n_references, items, n_values,
                                   "set-clock failed");
  free(items);
  return failed;
}

int32_t moonfmi_wasmtime_se_get_clock_values(void *raw,
                                             const uint32_t *references,
                                             int32_t n_references,
                                             int32_t *out, int32_t capacity) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  if (out == NULL || capacity <= 0) {
    mw_set_error("get-clock failed");
    return -1;
  }
  mw_val *items = (mw_val *)calloc((size_t)capacity, sizeof(mw_val));
  if (items == NULL) {
    mw_set_error("out of memory");
    return -1;
  }
  int32_t count = 0;
  int32_t failed = mw_se_batch_get(handle, &handle->get_clock, references,
                                   n_references, items, capacity, &count,
                                   "get-clock failed");
  if (failed == 0) {
    for (int32_t i = 0; i < count; i++) {
      if (items[i].kind != MW_VAL_BOOL) {
        mw_set_error("get-clock returned an unexpected value kind");
        failed = -1;
        break;
      }
      out[i] = items[i].of.boolean ? 1 : 0;
    }
  }
  free(items);
  return failed == 0 ? count : -1;
}

/* ---- ME list-shaped channels --------------------------------------------
   Same WIT shape as SE (list<value-reference> + list<T>), so the entry points
   reuse the shared mw_g_batch_* helpers. */

#define MW_ME_BATCH_INT(suffix, mwkind, field, ctype)                          \
  int32_t moonfmi_wasmtime_me_set_##suffix##_values(                           \
      void *raw, const uint32_t *references, int32_t n_references,             \
      const ctype *values, int32_t n_values) {                                 \
    mw_me_handle *handle = (mw_me_handle *)raw;                                \
    if (values == NULL || n_values <= 0) {                                     \
      mw_set_error("set-" #suffix " failed");                                  \
      return -1;                                                               \
    }                                                                          \
    mw_val *items =                                                            \
        (mw_val *)calloc((size_t)n_values, sizeof(mw_val));                    \
    if (items == NULL) {                                                       \
      mw_set_error("out of memory");                                           \
      return -1;                                                               \
    }                                                                          \
    for (int32_t i = 0; i < n_values; i++) {                                   \
      items[i].kind = mwkind;                                                  \
      items[i].of.field = values[i];                                           \
    }                                                                          \
    int32_t failed = mw_g_batch_set(                                           \
        handle->api, handle->context, &handle->resource,                       \
        &handle->set_##suffix, references, n_references, items, n_values,       \
        "set-" #suffix " failed");                                             \
    free(items);                                                               \
    return failed;                                                             \
  }                                                                            \
  int32_t moonfmi_wasmtime_me_get_##suffix##_values(                           \
      void *raw, const uint32_t *references, int32_t n_references,             \
      ctype *out, int32_t capacity) {                                          \
    mw_me_handle *handle = (mw_me_handle *)raw;                                \
    if (out == NULL || capacity <= 0) {                                        \
      mw_set_error("get-" #suffix " failed");                                  \
      return -1;                                                               \
    }                                                                          \
    mw_val *items = (mw_val *)calloc((size_t)capacity, sizeof(mw_val));        \
    if (items == NULL) {                                                       \
      mw_set_error("out of memory");                                           \
      return -1;                                                               \
    }                                                                          \
    int32_t count = 0;                                                         \
    int32_t failed = mw_g_batch_read(                                          \
        handle->api, handle->context, &handle->resource,                       \
        &handle->get_##suffix, references, n_references, items, capacity,       \
        &count, "get-" #suffix " failed");                                     \
    if (failed == 0) {                                                         \
      for (int32_t i = 0; i < count; i++) {                                    \
        if (items[i].kind != mwkind) {                                         \
          mw_set_error("get-" #suffix " returned an unexpected value kind");   \
          failed = -1;                                                         \
          break;                                                               \
        }                                                                      \
        out[i] = (ctype)items[i].of.field;                                     \
      }                                                                        \
    }                                                                          \
    free(items);                                                               \
    return failed == 0 ? count : -1;                                           \
  }

MW_ME_BATCH_INT(int8, MW_VAL_S8, s8, int32_t)
MW_ME_BATCH_INT(int16, MW_VAL_S16, s16, int32_t)
MW_ME_BATCH_INT(int32, MW_VAL_S32, s32, int32_t)
MW_ME_BATCH_INT(int64, MW_VAL_S64, s64, int64_t)
MW_ME_BATCH_INT(uint8, MW_VAL_U8, u8, uint32_t)
MW_ME_BATCH_INT(uint16, MW_VAL_U16, u16, uint32_t)
MW_ME_BATCH_INT(uint32, MW_VAL_U32, u32, uint32_t)
MW_ME_BATCH_INT(uint64, MW_VAL_U64, u64, uint64_t)

#undef MW_ME_BATCH_INT

#define MW_ME_BATCH_REAL(suffix, mwkind, field, cast)                          \
  int32_t moonfmi_wasmtime_me_set_##suffix##_values(                           \
      void *raw, const uint32_t *references, int32_t n_references,             \
      const double *values, int32_t n_values) {                                \
    mw_me_handle *handle = (mw_me_handle *)raw;                                \
    if (values == NULL || n_values <= 0) {                                     \
      mw_set_error("set-" #suffix " failed");                                  \
      return -1;                                                               \
    }                                                                          \
    mw_val *items =                                                            \
        (mw_val *)calloc((size_t)n_values, sizeof(mw_val));                    \
    if (items == NULL) {                                                       \
      mw_set_error("out of memory");                                           \
      return -1;                                                               \
    }                                                                          \
    for (int32_t i = 0; i < n_values; i++) {                                   \
      items[i].kind = mwkind;                                                  \
      items[i].of.field = cast;                                                \
    }                                                                          \
    int32_t failed = mw_g_batch_set(                                           \
        handle->api, handle->context, &handle->resource,                       \
        &handle->set_##suffix, references, n_references, items, n_values,       \
        "set-" #suffix " failed");                                             \
    free(items);                                                               \
    return failed;                                                             \
  }                                                                            \
  int32_t moonfmi_wasmtime_me_get_##suffix##_values(                           \
      void *raw, const uint32_t *references, int32_t n_references,             \
      double *out, int32_t capacity) {                                         \
    mw_me_handle *handle = (mw_me_handle *)raw;                                \
    if (out == NULL || capacity <= 0) {                                        \
      mw_set_error("get-" #suffix " failed");                                  \
      return -1;                                                               \
    }                                                                          \
    mw_val *items = (mw_val *)calloc((size_t)capacity, sizeof(mw_val));        \
    if (items == NULL) {                                                       \
      mw_set_error("out of memory");                                           \
      return -1;                                                               \
    }                                                                          \
    int32_t count = 0;                                                         \
    int32_t failed = mw_g_batch_read(                                          \
        handle->api, handle->context, &handle->resource,                       \
        &handle->get_##suffix, references, n_references, items, capacity,       \
        &count, "get-" #suffix " failed");                                     \
    if (failed == 0) {                                                         \
      for (int32_t i = 0; i < count; i++) {                                    \
        if (items[i].kind != mwkind) {                                         \
          mw_set_error("get-" #suffix " returned an unexpected value kind");   \
          failed = -1;                                                         \
          break;                                                               \
        }                                                                      \
        out[i] = (double)items[i].of.field;                                    \
      }                                                                        \
    }                                                                          \
    free(items);                                                               \
    return failed == 0 ? count : -1;                                           \
  }

MW_ME_BATCH_REAL(float32, MW_VAL_F32, f32, (float)values[i])
MW_ME_BATCH_REAL(float64, MW_VAL_F64, f64, values[i])
MW_ME_BATCH_REAL(shift_decimal, MW_VAL_F64, f64, values[i])

#undef MW_ME_BATCH_REAL

#define MW_ME_BATCH_FLAG(suffix, field)                                        \
  int32_t moonfmi_wasmtime_me_set_##suffix##_values(                           \
      void *raw, const uint32_t *references, int32_t n_references,             \
      const int32_t *values, int32_t n_values) {                               \
    mw_me_handle *handle = (mw_me_handle *)raw;                                \
    if (values == NULL || n_values <= 0) {                                     \
      mw_set_error("set-" #suffix " failed");                                  \
      return -1;                                                               \
    }                                                                          \
    mw_val *items =                                                            \
        (mw_val *)calloc((size_t)n_values, sizeof(mw_val));                    \
    if (items == NULL) {                                                       \
      mw_set_error("out of memory");                                           \
      return -1;                                                               \
    }                                                                          \
    for (int32_t i = 0; i < n_values; i++) {                                   \
      items[i].kind = MW_VAL_BOOL;                                             \
      items[i].of.boolean = values[i] != 0;                                    \
    }                                                                          \
    int32_t failed = mw_g_batch_set(                                           \
        handle->api, handle->context, &handle->resource,                       \
        &handle->set_##field, references, n_references, items, n_values,        \
        "set-" #suffix " failed");                                             \
    free(items);                                                               \
    return failed;                                                             \
  }                                                                            \
  int32_t moonfmi_wasmtime_me_get_##suffix##_values(                           \
      void *raw, const uint32_t *references, int32_t n_references,             \
      int32_t *out, int32_t capacity) {                                        \
    mw_me_handle *handle = (mw_me_handle *)raw;                                \
    if (out == NULL || capacity <= 0) {                                        \
      mw_set_error("get-" #suffix " failed");                                  \
      return -1;                                                               \
    }                                                                          \
    mw_val *items = (mw_val *)calloc((size_t)capacity, sizeof(mw_val));        \
    if (items == NULL) {                                                       \
      mw_set_error("out of memory");                                           \
      return -1;                                                               \
    }                                                                          \
    int32_t count = 0;                                                         \
    int32_t failed = mw_g_batch_read(                                          \
        handle->api, handle->context, &handle->resource,                       \
        &handle->get_##field, references, n_references, items, capacity,        \
        &count, "get-" #suffix " failed");                                     \
    if (failed == 0) {                                                         \
      for (int32_t i = 0; i < count; i++) {                                    \
        if (items[i].kind != MW_VAL_BOOL) {                                    \
          mw_set_error("get-" #suffix " returned an unexpected value kind");   \
          failed = -1;                                                         \
          break;                                                               \
        }                                                                      \
        out[i] = items[i].of.boolean ? 1 : 0;                                  \
      }                                                                        \
    }                                                                          \
    free(items);                                                               \
    return failed == 0 ? count : -1;                                           \
  }

MW_ME_BATCH_FLAG(boolean, boolean)
MW_ME_BATCH_FLAG(clock, clock)

#undef MW_ME_BATCH_FLAG

/* ---- CS list-shaped channels -------------------------------------------
   Same WIT shape as ME/SE (list<value-reference> + list<T>), so the entry
   points reuse the shared mw_g_batch_* helpers. */

#define MW_CS_BATCH_INT(suffix, mwkind, field, ctype)                          \
  int32_t moonfmi_wasmtime_set_##suffix##_values(                              \
      void *raw, const uint32_t *references, int32_t n_references,             \
      const ctype *values, int32_t n_values) {                                 \
    mw_component_handle *handle = (mw_component_handle *)raw;                  \
    if (values == NULL || n_values <= 0) {                                     \
      mw_set_error("set-" #suffix " failed");                                  \
      return -1;                                                               \
    }                                                                          \
    mw_val *items =                                                            \
        (mw_val *)calloc((size_t)n_values, sizeof(mw_val));                    \
    if (items == NULL) {                                                       \
      mw_set_error("out of memory");                                           \
      return -1;                                                               \
    }                                                                          \
    for (int32_t i = 0; i < n_values; i++) {                                   \
      items[i].kind = mwkind;                                                  \
      items[i].of.field = values[i];                                           \
    }                                                                          \
    int32_t failed = mw_g_batch_set(                                           \
        handle->api, handle->context, &handle->resource,                       \
        &handle->set_##suffix, references, n_references, items, n_values,       \
        "set-" #suffix " failed");                                             \
    free(items);                                                               \
    return failed;                                                             \
  }                                                                            \
  int32_t moonfmi_wasmtime_get_##suffix##_values(                              \
      void *raw, const uint32_t *references, int32_t n_references,             \
      ctype *out, int32_t capacity) {                                          \
    mw_component_handle *handle = (mw_component_handle *)raw;                  \
    if (out == NULL || capacity <= 0) {                                        \
      mw_set_error("get-" #suffix " failed");                                  \
      return -1;                                                               \
    }                                                                          \
    mw_val *items = (mw_val *)calloc((size_t)capacity, sizeof(mw_val));        \
    if (items == NULL) {                                                       \
      mw_set_error("out of memory");                                           \
      return -1;                                                               \
    }                                                                          \
    int32_t count = 0;                                                         \
    int32_t failed = mw_g_batch_read(                                          \
        handle->api, handle->context, &handle->resource,                       \
        &handle->get_##suffix, references, n_references, items, capacity,       \
        &count, "get-" #suffix " failed");                                     \
    if (failed == 0) {                                                         \
      for (int32_t i = 0; i < count; i++) {                                    \
        if (items[i].kind != mwkind) {                                         \
          mw_set_error("get-" #suffix " returned an unexpected value kind");   \
          failed = -1;                                                         \
          break;                                                               \
        }                                                                      \
        out[i] = (ctype)items[i].of.field;                                     \
      }                                                                        \
    }                                                                          \
    free(items);                                                               \
    return failed == 0 ? count : -1;                                           \
  }

MW_CS_BATCH_INT(int8, MW_VAL_S8, s8, int32_t)
MW_CS_BATCH_INT(int16, MW_VAL_S16, s16, int32_t)
MW_CS_BATCH_INT(int32, MW_VAL_S32, s32, int32_t)
MW_CS_BATCH_INT(int64, MW_VAL_S64, s64, int64_t)
MW_CS_BATCH_INT(uint8, MW_VAL_U8, u8, uint32_t)
MW_CS_BATCH_INT(uint16, MW_VAL_U16, u16, uint32_t)
MW_CS_BATCH_INT(uint32, MW_VAL_U32, u32, uint32_t)
MW_CS_BATCH_INT(uint64, MW_VAL_U64, u64, uint64_t)

#undef MW_CS_BATCH_INT

#define MW_CS_BATCH_REAL(suffix, mwkind, field, cast)                          \
  int32_t moonfmi_wasmtime_set_##suffix##_values(                              \
      void *raw, const uint32_t *references, int32_t n_references,             \
      const double *values, int32_t n_values) {                                \
    mw_component_handle *handle = (mw_component_handle *)raw;                  \
    if (values == NULL || n_values <= 0) {                                     \
      mw_set_error("set-" #suffix " failed");                                  \
      return -1;                                                               \
    }                                                                          \
    mw_val *items =                                                            \
        (mw_val *)calloc((size_t)n_values, sizeof(mw_val));                    \
    if (items == NULL) {                                                       \
      mw_set_error("out of memory");                                           \
      return -1;                                                               \
    }                                                                          \
    for (int32_t i = 0; i < n_values; i++) {                                   \
      items[i].kind = mwkind;                                                  \
      items[i].of.field = cast;                                                \
    }                                                                          \
    int32_t failed = mw_g_batch_set(                                           \
        handle->api, handle->context, &handle->resource,                       \
        &handle->set_##suffix, references, n_references, items, n_values,       \
        "set-" #suffix " failed");                                             \
    free(items);                                                               \
    return failed;                                                             \
  }                                                                            \
  int32_t moonfmi_wasmtime_get_##suffix##_values(                              \
      void *raw, const uint32_t *references, int32_t n_references,             \
      double *out, int32_t capacity) {                                         \
    mw_component_handle *handle = (mw_component_handle *)raw;                  \
    if (out == NULL || capacity <= 0) {                                        \
      mw_set_error("get-" #suffix " failed");                                  \
      return -1;                                                               \
    }                                                                          \
    mw_val *items = (mw_val *)calloc((size_t)capacity, sizeof(mw_val));        \
    if (items == NULL) {                                                       \
      mw_set_error("out of memory");                                           \
      return -1;                                                               \
    }                                                                          \
    int32_t count = 0;                                                         \
    int32_t failed = mw_g_batch_read(                                          \
        handle->api, handle->context, &handle->resource,                       \
        &handle->get_##suffix, references, n_references, items, capacity,       \
        &count, "get-" #suffix " failed");                                     \
    if (failed == 0) {                                                         \
      for (int32_t i = 0; i < count; i++) {                                    \
        if (items[i].kind != mwkind) {                                         \
          mw_set_error("get-" #suffix " returned an unexpected value kind");   \
          failed = -1;                                                         \
          break;                                                               \
        }                                                                      \
        out[i] = (double)items[i].of.field;                                    \
      }                                                                        \
    }                                                                          \
    free(items);                                                               \
    return failed == 0 ? count : -1;                                           \
  }

MW_CS_BATCH_REAL(float32, MW_VAL_F32, f32, (float)values[i])
MW_CS_BATCH_REAL(float64, MW_VAL_F64, f64, values[i])
MW_CS_BATCH_REAL(shift_decimal, MW_VAL_F64, f64, values[i])

#undef MW_CS_BATCH_REAL

#define MW_CS_BATCH_FLAG(suffix, field)                                        \
  int32_t moonfmi_wasmtime_set_##suffix##_values(                              \
      void *raw, const uint32_t *references, int32_t n_references,             \
      const int32_t *values, int32_t n_values) {                               \
    mw_component_handle *handle = (mw_component_handle *)raw;                  \
    if (values == NULL || n_values <= 0) {                                     \
      mw_set_error("set-" #suffix " failed");                                  \
      return -1;                                                               \
    }                                                                          \
    mw_val *items =                                                            \
        (mw_val *)calloc((size_t)n_values, sizeof(mw_val));                    \
    if (items == NULL) {                                                       \
      mw_set_error("out of memory");                                           \
      return -1;                                                               \
    }                                                                          \
    for (int32_t i = 0; i < n_values; i++) {                                   \
      items[i].kind = MW_VAL_BOOL;                                             \
      items[i].of.boolean = values[i] != 0;                                    \
    }                                                                          \
    int32_t failed = mw_g_batch_set(                                           \
        handle->api, handle->context, &handle->resource,                       \
        &handle->set_##field, references, n_references, items, n_values,        \
        "set-" #suffix " failed");                                             \
    free(items);                                                               \
    return failed;                                                             \
  }                                                                            \
  int32_t moonfmi_wasmtime_get_##suffix##_values(                              \
      void *raw, const uint32_t *references, int32_t n_references,             \
      int32_t *out, int32_t capacity) {                                        \
    mw_component_handle *handle = (mw_component_handle *)raw;                  \
    if (out == NULL || capacity <= 0) {                                        \
      mw_set_error("get-" #suffix " failed");                                  \
      return -1;                                                               \
    }                                                                          \
    mw_val *items = (mw_val *)calloc((size_t)capacity, sizeof(mw_val));        \
    if (items == NULL) {                                                       \
      mw_set_error("out of memory");                                           \
      return -1;                                                               \
    }                                                                          \
    int32_t count = 0;                                                         \
    int32_t failed = mw_g_batch_read(                                          \
        handle->api, handle->context, &handle->resource,                       \
        &handle->get_##field, references, n_references, items, capacity,        \
        &count, "get-" #suffix " failed");                                     \
    if (failed == 0) {                                                         \
      for (int32_t i = 0; i < count; i++) {                                    \
        if (items[i].kind != MW_VAL_BOOL) {                                    \
          mw_set_error("get-" #suffix " returned an unexpected value kind");   \
          failed = -1;                                                         \
          break;                                                               \
        }                                                                      \
        out[i] = items[i].of.boolean ? 1 : 0;                                  \
      }                                                                        \
    }                                                                          \
    free(items);                                                               \
    return failed == 0 ? count : -1;                                           \
  }

MW_CS_BATCH_FLAG(boolean, boolean)
MW_CS_BATCH_FLAG(clock, clock)

#undef MW_CS_BATCH_FLAG
/* ---- clock interval/shift batch: mw_component_handle ---------------------------------- */

int32_t moonfmi_wasmtime_set_interval_decimal_values(void *raw, const uint32_t *references,
                                     int32_t n_references,
                                     const double *values, int32_t n_values) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  if (values == NULL || n_values <= 0) {
    mw_set_error("set-interval-decimal failed");
    return -1;
  }
  mw_val *items = (mw_val *)calloc((size_t)n_values, sizeof(mw_val));
  if (items == NULL) {
    mw_set_error("out of memory");
    return -1;
  }
  for (int32_t i = 0; i < n_values; i++) {
    items[i].kind = MW_VAL_F64;
    items[i].of.f64 = values[i];
  }
  int32_t failed = mw_g_batch_set(
      handle->api, handle->context, &handle->resource,
      &handle->set_interval_decimal, references, n_references, items, n_values,
      "set-interval-decimal failed");
  free(items);
  return failed;
}

int32_t moonfmi_wasmtime_get_interval_decimal_values(void *raw, const uint32_t *references,
                                     int32_t n_references, double *values,
                                     int32_t *qualifiers, int32_t capacity) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  int32_t count = 0;
  int32_t failed = mw_g_decimal_batch_read(
      handle->api, handle->context, &handle->resource,
      &handle->get_interval_decimal, references, n_references, values,
      qualifiers, capacity, &count, "get-interval-decimal failed");
  return failed == 0 ? count : -1;
}

int32_t moonfmi_wasmtime_set_shift_fraction_values(void *raw, const uint32_t *references,
                                   int32_t n_references,
                                   const uint64_t *counters,
                                   const uint64_t *resolutions,
                                   int32_t n_values) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  return mw_g_fraction_batch_set(
      handle->api, handle->context, &handle->resource,
      &handle->set_shift_fraction, references, n_references, counters,
      resolutions, n_values, "set-shift-fraction failed");
}

int32_t moonfmi_wasmtime_get_shift_fraction_values(void *raw, const uint32_t *references,
                                   int32_t n_references, uint64_t *counters,
                                   uint64_t *resolutions, int32_t capacity) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  int32_t count = 0;
  int32_t failed = mw_g_fraction_batch_read(
      handle->api, handle->context, &handle->resource,
      &handle->get_shift_fraction, references, n_references, counters,
      resolutions, NULL, capacity, &count, "get-shift-fraction failed");
  return failed == 0 ? count : -1;
}

int32_t moonfmi_wasmtime_set_interval_fraction_values(
    void *raw, const uint32_t *references, int32_t n_references,
    const uint64_t *counters, const uint64_t *resolutions, int32_t n_values) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  return mw_g_fraction_batch_set(
      handle->api, handle->context, &handle->resource,
      &handle->set_interval_fraction, references, n_references, counters,
      resolutions, n_values, "set-interval-fraction failed");
}

int32_t moonfmi_wasmtime_get_interval_fraction_values(
    void *raw, const uint32_t *references, int32_t n_references,
    uint64_t *counters, uint64_t *resolutions, int32_t *qualifiers,
    int32_t capacity) {
  mw_component_handle *handle = (mw_component_handle *)raw;
  int32_t count = 0;
  int32_t failed = mw_g_fraction_batch_read(
      handle->api, handle->context, &handle->resource,
      &handle->get_interval_fraction, references, n_references, counters,
      resolutions, qualifiers, capacity, &count,
      "get-interval-fraction failed");
  return failed == 0 ? count : -1;
}
/* ---- clock interval/shift batch: mw_me_handle ---------------------------------- */

int32_t moonfmi_wasmtime_me_set_interval_decimal_values(void *raw, const uint32_t *references,
                                     int32_t n_references,
                                     const double *values, int32_t n_values) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  if (values == NULL || n_values <= 0) {
    mw_set_error("set-interval-decimal failed");
    return -1;
  }
  mw_val *items = (mw_val *)calloc((size_t)n_values, sizeof(mw_val));
  if (items == NULL) {
    mw_set_error("out of memory");
    return -1;
  }
  for (int32_t i = 0; i < n_values; i++) {
    items[i].kind = MW_VAL_F64;
    items[i].of.f64 = values[i];
  }
  int32_t failed = mw_g_batch_set(
      handle->api, handle->context, &handle->resource,
      &handle->set_interval_decimal, references, n_references, items, n_values,
      "set-interval-decimal failed");
  free(items);
  return failed;
}

int32_t moonfmi_wasmtime_me_get_interval_decimal_values(void *raw, const uint32_t *references,
                                     int32_t n_references, double *values,
                                     int32_t *qualifiers, int32_t capacity) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  int32_t count = 0;
  int32_t failed = mw_g_decimal_batch_read(
      handle->api, handle->context, &handle->resource,
      &handle->get_interval_decimal, references, n_references, values,
      qualifiers, capacity, &count, "get-interval-decimal failed");
  return failed == 0 ? count : -1;
}

int32_t moonfmi_wasmtime_me_set_shift_fraction_values(void *raw, const uint32_t *references,
                                   int32_t n_references,
                                   const uint64_t *counters,
                                   const uint64_t *resolutions,
                                   int32_t n_values) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  return mw_g_fraction_batch_set(
      handle->api, handle->context, &handle->resource,
      &handle->set_shift_fraction, references, n_references, counters,
      resolutions, n_values, "set-shift-fraction failed");
}

int32_t moonfmi_wasmtime_me_get_shift_fraction_values(void *raw, const uint32_t *references,
                                   int32_t n_references, uint64_t *counters,
                                   uint64_t *resolutions, int32_t capacity) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  int32_t count = 0;
  int32_t failed = mw_g_fraction_batch_read(
      handle->api, handle->context, &handle->resource,
      &handle->get_shift_fraction, references, n_references, counters,
      resolutions, NULL, capacity, &count, "get-shift-fraction failed");
  return failed == 0 ? count : -1;
}

int32_t moonfmi_wasmtime_me_set_interval_fraction_values(
    void *raw, const uint32_t *references, int32_t n_references,
    const uint64_t *counters, const uint64_t *resolutions, int32_t n_values) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  return mw_g_fraction_batch_set(
      handle->api, handle->context, &handle->resource,
      &handle->set_interval_fraction, references, n_references, counters,
      resolutions, n_values, "set-interval-fraction failed");
}

int32_t moonfmi_wasmtime_me_get_interval_fraction_values(
    void *raw, const uint32_t *references, int32_t n_references,
    uint64_t *counters, uint64_t *resolutions, int32_t *qualifiers,
    int32_t capacity) {
  mw_me_handle *handle = (mw_me_handle *)raw;
  int32_t count = 0;
  int32_t failed = mw_g_fraction_batch_read(
      handle->api, handle->context, &handle->resource,
      &handle->get_interval_fraction, references, n_references, counters,
      resolutions, qualifiers, capacity, &count,
      "get-interval-fraction failed");
  return failed == 0 ? count : -1;
}
/* ---- clock interval/shift batch: mw_se_handle ---------------------------------- */

int32_t moonfmi_wasmtime_se_set_interval_decimal_values(void *raw, const uint32_t *references,
                                     int32_t n_references,
                                     const double *values, int32_t n_values) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  if (values == NULL || n_values <= 0) {
    mw_set_error("set-interval-decimal failed");
    return -1;
  }
  mw_val *items = (mw_val *)calloc((size_t)n_values, sizeof(mw_val));
  if (items == NULL) {
    mw_set_error("out of memory");
    return -1;
  }
  for (int32_t i = 0; i < n_values; i++) {
    items[i].kind = MW_VAL_F64;
    items[i].of.f64 = values[i];
  }
  int32_t failed = mw_g_batch_set(
      handle->api, handle->context, &handle->resource,
      &handle->set_interval_decimal, references, n_references, items, n_values,
      "set-interval-decimal failed");
  free(items);
  return failed;
}

int32_t moonfmi_wasmtime_se_get_interval_decimal_values(void *raw, const uint32_t *references,
                                     int32_t n_references, double *values,
                                     int32_t *qualifiers, int32_t capacity) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  int32_t count = 0;
  int32_t failed = mw_g_decimal_batch_read(
      handle->api, handle->context, &handle->resource, &handle->get_interval,
      references, n_references, values, qualifiers, capacity, &count,
      "get-interval-decimal failed");
  return failed == 0 ? count : -1;
}

int32_t moonfmi_wasmtime_se_set_shift_fraction_values(void *raw, const uint32_t *references,
                                   int32_t n_references,
                                   const uint64_t *counters,
                                   const uint64_t *resolutions,
                                   int32_t n_values) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  return mw_g_fraction_batch_set(
      handle->api, handle->context, &handle->resource,
      &handle->set_shift_fraction, references, n_references, counters,
      resolutions, n_values, "set-shift-fraction failed");
}

int32_t moonfmi_wasmtime_se_get_shift_fraction_values(void *raw, const uint32_t *references,
                                   int32_t n_references, uint64_t *counters,
                                   uint64_t *resolutions, int32_t capacity) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  int32_t count = 0;
  int32_t failed = mw_g_fraction_batch_read(
      handle->api, handle->context, &handle->resource,
      &handle->get_shift_fraction, references, n_references, counters,
      resolutions, NULL, capacity, &count, "get-shift-fraction failed");
  return failed == 0 ? count : -1;
}

int32_t moonfmi_wasmtime_se_set_interval_fraction_values(
    void *raw, const uint32_t *references, int32_t n_references,
    const uint64_t *counters, const uint64_t *resolutions, int32_t n_values) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  return mw_g_fraction_batch_set(
      handle->api, handle->context, &handle->resource,
      &handle->set_interval_fraction, references, n_references, counters,
      resolutions, n_values, "set-interval-fraction failed");
}

int32_t moonfmi_wasmtime_se_get_interval_fraction_values(
    void *raw, const uint32_t *references, int32_t n_references,
    uint64_t *counters, uint64_t *resolutions, int32_t *qualifiers,
    int32_t capacity) {
  mw_se_handle *handle = (mw_se_handle *)raw;
  int32_t count = 0;
  int32_t failed = mw_g_fraction_batch_read(
      handle->api, handle->context, &handle->resource,
      &handle->get_interval_fraction, references, n_references, counters,
      resolutions, qualifiers, capacity, &count,
      "get-interval-fraction failed");
  return failed == 0 ? count : -1;
}
