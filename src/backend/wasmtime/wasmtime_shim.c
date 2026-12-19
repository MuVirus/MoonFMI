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
  mw_val resource;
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
  state = 1;
  return &api;
}

static int32_t mw_take_error(mw_api *api, mw_error error, const char *prefix) {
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
  mw_component_handle *handle = (mw_component_handle *)data;
  /* LS-WASM: fmi3LogMessageCallback(instanceName, status, category, message) */
  if (handle != NULL && handle->log_thunk != NULL && nargs >= 4 &&
      args[3].kind == MW_VAL_STRING) {
    moonbit_bytes_t message =
        moonbit_make_bytes((int32_t)args[3].of.string.size, 0);
    if (args[3].of.string.size > 0) {
      memcpy(message, args[3].of.string.data, args[3].of.string.size);
    }
    int32_t status =
        nargs >= 2 && args[1].kind == MW_VAL_U32 ? (int32_t)args[1].of.u32 : 0;
    handle->log_thunk(handle->log_closure, status, message);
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
void *moonfmi_wasmtime_open(moonbit_bytes_t path, moonbit_bytes_t common_name,
                            moonbit_bytes_t cs_name,
                            moonbit_bytes_t callbacks_name,
                            void *log_closure, mw_log_thunk log_thunk) {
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
                                   handle, NULL);
      failed = mw_take_error(api, error,
                             "log-message callback could not be defined") != 0;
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
    mw_val args[7];
    memset(args, 0, sizeof(args));
    args[0] = mw_string_val("moonfmi");
    args[1] = mw_string_val("");
    args[2] = mw_string_val("");
    args[3].kind = MW_VAL_BOOL;
    args[4].kind = MW_VAL_BOOL;
    args[4].of.boolean = true;
    args[5].kind = MW_VAL_BOOL;
    args[6].kind = MW_VAL_BOOL;
    mw_val result;
    memset(&result, 0, sizeof(result));
    mw_error error = api->func_call(&handle->set_float64, handle->context, args,
                                    7, &result, 1);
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
  free(handle);
}

moonbit_bytes_t moonfmi_wasmtime_last_error(void) {
  return mw_bytes_from_text(mw_last_error);
}
