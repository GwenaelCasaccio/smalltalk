/* Assistant du FFI distant (plan des primitives distantes, étape 7).
 *
 * Un processus à part qui tient les objets d'une bibliothèque native décrite par GObject
 * Introspection (GTK 4, Gio…) et que la VM manipule par des handles : canal RPC sur l'entrée et la
 * sortie standard (trames de 4 octets puis Wire de base), protocole de st/kernel/88-ffi.st
 * (version 1). La sortie standard ne sert qu'au canal : les messages vont sur l'erreur standard.
 *
 *   st-ffi            sert le protocole jusqu'à la fin de l'entrée
 *   st-ffi --echo     relit chaque trame et la renvoie réencodée ({true. valeur} ou {false. erreur}) :
 *                     vérifie le codec contre celui de la VM
 *
 * Un seul fil : la boucle de GLib (GTK en a besoin) surveille l'entrée ; un signal appelle la VM par
 * une requête et attend sa réponse en servant, pendant ce temps, les requêtes qu'elle envoie
 * (appels emboîtés dans les deux sens). */
#include <girepository/girepository.h>
#include <glib-unix.h>
#include <glib-object.h>
#include <glib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "wire.h"

#define PROTOCOL_VERSION 1
#define IN_FD 0
#define OUT_FD 1

static GIRepository *repo;
static uint8_t frame[WIRE_FRAME_LIMIT];

/* --- erreurs : un message rendu à la VM */

typedef struct {
  char msg[512];
} err_t;

static int set_err(err_t *e, const char *fmt, ...) G_GNUC_PRINTF(2, 3);
static int set_err(err_t *e, const char *fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  vsnprintf(e->msg, sizeof e->msg, fmt, ap);
  va_end(ap);
  return -1;
}

/* --- handles : objets tenus pour la VM, comptés (chaque envoi + 1, release - n) */

typedef struct {
  int64_t id;
  GObject *obj;
  int64_t count;
} handle_t;

static GHashTable *by_id;  /* id -> handle_t* */
static GHashTable *by_obj; /* GObject* -> handle_t* */
static int64_t next_handle = 1;

static GIBaseInfo *info_for_gtype(GType t) {
  for (; t != 0; t = g_type_parent(t)) {
    GIBaseInfo *i = gi_repository_find_by_gtype(repo, t);
    if (i != NULL) return i;
  }
  return NULL;
}

static void type_name_of(GObject *o, char *out, size_t n) {
  GIBaseInfo *i = info_for_gtype(G_OBJECT_TYPE(o));
  if (i == NULL) {
    snprintf(out, n, "%s", G_OBJECT_TYPE_NAME(o));
    return;
  }
  snprintf(out, n, "%s.%s", gi_base_info_get_namespace(i), gi_base_info_get_name(i));
  gi_base_info_unref(i);
}

/* un objet envoyé à la VM : {#obj. id. 'Espace.Type'} ; owned : la référence reçue est à nous */
static void put_object(wbuf *b, GObject *o, gboolean owned) {
  char tn[256];
  if (o == NULL) {
    wire_nil(b);
    return;
  }
  handle_t *h = g_hash_table_lookup(by_obj, o);
  if (h != NULL) {
    if (owned) g_object_unref(o);
  } else {
    h = g_new0(handle_t, 1);
    h->id = next_handle++;
    if (g_object_is_floating(o))
      g_object_ref_sink(o);
    else if (!owned)
      g_object_ref(o);
    h->obj = o;
    g_hash_table_insert(by_id, &h->id, h);
    g_hash_table_insert(by_obj, o, h);
  }
  h->count++;
  type_name_of(o, tn, sizeof tn);
  wire_array(b, 3);
  wire_sym(b, "obj");
  wire_int(b, h->id);
  wire_str(b, tn);
}

static void release_handle(int64_t id, int64_t n) {
  handle_t *h = g_hash_table_lookup(by_id, &id);
  if (h == NULL) return;
  h->count -= n;
  if (h->count > 0) return;
  g_hash_table_remove(by_obj, h->obj);
  g_hash_table_remove(by_id, &h->id);
  g_object_unref(h->obj);
  g_free(h);
}

/* {#obj. id …} reçu -> l'objet ; nil -> NULL si permis */
static int get_object(const wval *v, GObject **out, gboolean nullable, err_t *e) {
  if (v->type == WV_NIL) {
    if (!nullable) return set_err(e, "object expected, got nil");
    *out = NULL;
    return 0;
  }
  if (v->type != WV_ARR || v->n < 2 || v->items[0].type != WV_SYM || strcmp(v->items[0].s, "obj") != 0 ||
      v->items[1].type != WV_INT)
    return set_err(e, "object expected");
  handle_t *h = g_hash_table_lookup(by_id, &v->items[1].i);
  if (h == NULL) return set_err(e, "unknown object %" G_GINT64_FORMAT, v->items[1].i);
  *out = h->obj;
  return 0;
}

static int get_string(const wval *v, const char **out, err_t *e) {
  if (v->type != WV_STR && v->type != WV_SYM) return set_err(e, "string expected");
  if (strlen(v->s) != v->len) return set_err(e, "string with a null byte");
  *out = v->s;
  return 0;
}

static int get_double(const wval *v, double *out, err_t *e) {
  if (v->type == WV_FLOAT) *out = v->f;
  else if (v->type == WV_INT) *out = (double)v->i;
  else if (v->type == WV_FRAC) *out = (double)v->i / (double)v->den;
  else return set_err(e, "number expected");
  return 0;
}

static int get_int(const wval *v, int64_t lo, int64_t hi, int64_t *out, err_t *e) {
  if (v->type != WV_INT) return set_err(e, "integer expected");
  if (v->i < lo || v->i > hi) return set_err(e, "integer out of range");
  *out = v->i;
  return 0;
}

/* --- types : 'Espace.Type' ou 'Espace' (fonctions de l'espace) */

static GIBaseInfo *find_info(const char *name, err_t *e) {
  const char *dot = strchr(name, '.');
  if (dot == NULL) {
    set_err(e, "type expected: Namespace.Name, got %s", name);
    return NULL;
  }
  char *ns = g_strndup(name, (gsize)(dot - name));
  GIBaseInfo *i = gi_repository_find_by_name(repo, ns, dot + 1);
  g_free(ns);
  if (i == NULL) set_err(e, "unknown type %s (namespace not required?)", name);
  return i;
}

/* méthode d'un objet : sa classe, ses interfaces, puis ses parents */
static GIFunctionInfo *find_method(GIBaseInfo *info, const char *name) {
  if (GI_IS_OBJECT_INFO(info)) {
    GIObjectInfo *oi = (GIObjectInfo *)gi_base_info_ref(info);
    while (oi != NULL) {
      GIFunctionInfo *f = gi_object_info_find_method_using_interfaces(oi, name, NULL);
      if (f != NULL) {
        gi_base_info_unref(oi);
        return f;
      }
      GIObjectInfo *p = gi_object_info_get_parent(oi);
      gi_base_info_unref(oi);
      oi = p;
    }
    return NULL;
  }
  if (GI_IS_INTERFACE_INFO(info)) return gi_interface_info_find_method((GIInterfaceInfo *)info, name);
  if (GI_IS_STRUCT_INFO(info)) return gi_struct_info_find_method((GIStructInfo *)info, name);
  return NULL;
}

/* a method of an interface the object's runtime type implements: a private class (GLocalFile)
   has no introspection data, its nearest described parent (GObject) does not list the interface
   (GFile), so its methods are found through the type system's list of interfaces */
static GIFunctionInfo *find_interface_method(GType t, const char *name) {
  guint n = 0;
  GType *ifaces = g_type_interfaces(t, &n);
  GIFunctionInfo *f = NULL;
  for (guint k = 0; k < n && f == NULL; k++) {
    GIBaseInfo *i = gi_repository_find_by_gtype(repo, ifaces[k]);
    if (i == NULL) continue;
    if (GI_IS_INTERFACE_INFO(i)) f = gi_interface_info_find_method((GIInterfaceInfo *)i, name);
    gi_base_info_unref(i);
  }
  g_free(ifaces);
  return f;
}

/* --- valeurs : Wire <-> GIArgument */

static int arg_from_wire(GITypeInfo *ti, GITransfer transfer, gboolean nullable, const wval *v, GIArgument *a,
                         err_t *e) {
  int64_t n;
  double d;
  const char *s;
  GITypeTag tag = gi_type_info_get_tag(ti);
  switch (tag) {
  case GI_TYPE_TAG_BOOLEAN:
    if (v->type != WV_TRUE && v->type != WV_FALSE) return set_err(e, "boolean expected");
    a->v_boolean = v->type == WV_TRUE;
    return 0;
  case GI_TYPE_TAG_INT8:
    if (get_int(v, INT8_MIN, INT8_MAX, &n, e)) return -1;
    a->v_int8 = (int8_t)n;
    return 0;
  case GI_TYPE_TAG_UINT8:
    if (get_int(v, 0, UINT8_MAX, &n, e)) return -1;
    a->v_uint8 = (uint8_t)n;
    return 0;
  case GI_TYPE_TAG_INT16:
    if (get_int(v, INT16_MIN, INT16_MAX, &n, e)) return -1;
    a->v_int16 = (int16_t)n;
    return 0;
  case GI_TYPE_TAG_UINT16:
    if (get_int(v, 0, UINT16_MAX, &n, e)) return -1;
    a->v_uint16 = (uint16_t)n;
    return 0;
  case GI_TYPE_TAG_INT32:
    if (get_int(v, INT32_MIN, INT32_MAX, &n, e)) return -1;
    a->v_int32 = (int32_t)n;
    return 0;
  case GI_TYPE_TAG_UINT32:
    if (get_int(v, 0, UINT32_MAX, &n, e)) return -1;
    a->v_uint32 = (uint32_t)n;
    return 0;
  case GI_TYPE_TAG_INT64:
    if (get_int(v, INT64_MIN, INT64_MAX, &n, e)) return -1;
    a->v_int64 = n;
    return 0;
  case GI_TYPE_TAG_UINT64:
    if (get_int(v, 0, INT64_MAX, &n, e)) return -1;
    a->v_uint64 = (uint64_t)n;
    return 0;
  case GI_TYPE_TAG_FLOAT:
    if (get_double(v, &d, e)) return -1;
    a->v_float = (float)d;
    return 0;
  case GI_TYPE_TAG_DOUBLE:
    if (get_double(v, &d, e)) return -1;
    a->v_double = d;
    return 0;
  case GI_TYPE_TAG_UNICHAR:
    if (v->type == WV_CHAR) a->v_uint32 = (uint32_t)v->i;
    else if (get_int(v, 0, 0x10FFFF, &n, e)) return -1;
    else a->v_uint32 = (uint32_t)n;
    return 0;
  case GI_TYPE_TAG_UTF8:
  case GI_TYPE_TAG_FILENAME:
    if (v->type == WV_NIL && nullable) {
      a->v_string = NULL;
      return 0;
    }
    if (get_string(v, &s, e)) return -1;
    a->v_string = transfer == GI_TRANSFER_NOTHING ? (char *)s : g_strdup(s);
    return 0;
  case GI_TYPE_TAG_GTYPE:
    if (get_string(v, &s, e)) return -1;
    a->v_size = g_type_from_name(s);
    if (a->v_size == 0) return set_err(e, "unknown GType %s", s);
    return 0;
  case GI_TYPE_TAG_INTERFACE: {
    GIBaseInfo *i = gi_type_info_get_interface(ti);
    int r = 0;
    if (v->type == WV_NIL && nullable && !GI_IS_ENUM_INFO(i) && !GI_IS_FLAGS_INFO(i)) {
      /* pointeur facultatif (objet, structure, rappel) : NULL */
      a->v_pointer = NULL;
    } else if (GI_IS_OBJECT_INFO(i) || GI_IS_INTERFACE_INFO(i)) {
      GObject *o;
      r = get_object(v, &o, nullable, e);
      if (r == 0) {
        GType want = gi_registered_type_info_get_g_type((GIRegisteredTypeInfo *)i);
        if (o != NULL && want != G_TYPE_NONE && want != 0 && !g_type_is_a(G_OBJECT_TYPE(o), want))
          r = set_err(e, "%s is not a %s", G_OBJECT_TYPE_NAME(o), g_type_name(want));
        else {
          if (o != NULL && transfer == GI_TRANSFER_EVERYTHING) g_object_ref(o);
          a->v_pointer = o;
        }
      }
    } else if (GI_IS_ENUM_INFO(i) || GI_IS_FLAGS_INFO(i)) {
      GITypeTag st = gi_enum_info_get_storage_type((GIEnumInfo *)i);
      if (get_int(v, INT32_MIN, UINT32_MAX, &n, e))
        r = -1;
      else if (st == GI_TYPE_TAG_UINT32)
        a->v_uint32 = (uint32_t)n;
      else
        a->v_int32 = (int32_t)n;
    } else if (GI_IS_CALLBACK_INFO(i)) {
      r = set_err(e, "callback arguments are not supported (connect a signal)");
    } else {
      r = set_err(e, "argument of type %s is not supported", gi_base_info_get_name(i));
    }
    gi_base_info_unref(i);
    return r;
  }
  default:
    return set_err(e, "argument of type %s is not supported", gi_type_tag_to_string(tag));
  }
}

/* résultat -> Wire ; transfer : à qui appartient la valeur rendue */
static int arg_to_wire(wbuf *b, GITypeInfo *ti, GITransfer transfer, GIArgument *a, err_t *e) {
  GITypeTag tag = gi_type_info_get_tag(ti);
  switch (tag) {
  case GI_TYPE_TAG_VOID: wire_nil(b); return 0;
  case GI_TYPE_TAG_BOOLEAN: wire_bool(b, a->v_boolean); return 0;
  case GI_TYPE_TAG_INT8: wire_int(b, a->v_int8); return 0;
  case GI_TYPE_TAG_UINT8: wire_int(b, a->v_uint8); return 0;
  case GI_TYPE_TAG_INT16: wire_int(b, a->v_int16); return 0;
  case GI_TYPE_TAG_UINT16: wire_int(b, a->v_uint16); return 0;
  case GI_TYPE_TAG_INT32: wire_int(b, a->v_int32); return 0;
  case GI_TYPE_TAG_UINT32: wire_int(b, a->v_uint32); return 0;
  case GI_TYPE_TAG_INT64: wire_int(b, a->v_int64); return 0;
  case GI_TYPE_TAG_UINT64: wire_uint(b, a->v_uint64); return 0;
  case GI_TYPE_TAG_FLOAT: wire_double(b, a->v_float); return 0;
  case GI_TYPE_TAG_DOUBLE: wire_double(b, a->v_double); return 0;
  case GI_TYPE_TAG_UNICHAR: wire_int(b, a->v_uint32); return 0;
  case GI_TYPE_TAG_GTYPE: {
    const char *n = g_type_name(a->v_size);
    if (n == NULL) wire_nil(b);
    else wire_str(b, n);
    return 0;
  }
  case GI_TYPE_TAG_UTF8:
  case GI_TYPE_TAG_FILENAME:
    if (a->v_string == NULL) wire_nil(b);
    else wire_str(b, a->v_string);
    if (transfer != GI_TRANSFER_NOTHING) g_free(a->v_string);
    return 0;
  case GI_TYPE_TAG_INTERFACE: {
    GIBaseInfo *i = gi_type_info_get_interface(ti);
    int r = 0;
    if (GI_IS_OBJECT_INFO(i) || GI_IS_INTERFACE_INFO(i)) {
      GObject *o = a->v_pointer;
      if (o != NULL && !G_IS_OBJECT(o)) {
        wire_nil(b);
      } else {
        put_object(b, o, transfer != GI_TRANSFER_NOTHING);
      }
    } else if (GI_IS_ENUM_INFO(i) || GI_IS_FLAGS_INFO(i)) {
      GITypeTag st = gi_enum_info_get_storage_type((GIEnumInfo *)i);
      wire_int(b, st == GI_TYPE_TAG_UINT32 ? (int64_t)a->v_uint32 : (int64_t)a->v_int32);
    } else {
      /* structure, union : pas de valeur côté VM ; rendue si elle nous appartient */
      if (transfer != GI_TRANSFER_NOTHING && a->v_pointer != NULL && GI_IS_REGISTERED_TYPE_INFO(i)) {
        GType t = gi_registered_type_info_get_g_type((GIRegisteredTypeInfo *)i);
        if (G_TYPE_IS_BOXED(t)) g_boxed_free(t, a->v_pointer);
      }
      wire_nil(b);
    }
    gi_base_info_unref(i);
    return r;
  }
  case GI_TYPE_TAG_ARRAY: {
    /* tableau de chaînes terminé par NULL (GStrv) */
    GITypeInfo *et = gi_type_info_get_param_type(ti, 0);
    GITypeTag etag = gi_type_info_get_tag(et);
    gi_base_info_unref(et);
    if (gi_type_info_get_array_type(ti) == GI_ARRAY_TYPE_C && gi_type_info_is_zero_terminated(ti) &&
        (etag == GI_TYPE_TAG_UTF8 || etag == GI_TYPE_TAG_FILENAME)) {
      char **v = a->v_pointer;
      size_t n = v == NULL ? 0 : g_strv_length(v);
      wire_array(b, n);
      for (size_t k = 0; k < n; k++) wire_str(b, v[k]);
      if (transfer == GI_TRANSFER_EVERYTHING) g_strfreev(v);
      else if (transfer == GI_TRANSFER_CONTAINER) g_free(v);
      return 0;
    }
    wire_nil(b);
    return set_err(e, "array results are not supported");
  }
  case GI_TYPE_TAG_GLIST:
  case GI_TYPE_TAG_GSLIST: {
    /* liste d'objets */
    GITypeInfo *et = gi_type_info_get_param_type(ti, 0);
    GIArgument item;
    GSList *l = a->v_pointer;
    wire_array(b, tag == GI_TYPE_TAG_GLIST ? g_list_length(a->v_pointer) : g_slist_length(a->v_pointer));
    for (; l != NULL; l = l->next) {
      item.v_pointer = l->data;
      arg_to_wire(b, et, transfer == GI_TRANSFER_EVERYTHING ? GI_TRANSFER_EVERYTHING : GI_TRANSFER_NOTHING, &item, e);
    }
    gi_base_info_unref(et);
    if (transfer != GI_TRANSFER_NOTHING) {
      if (tag == GI_TYPE_TAG_GLIST) g_list_free(a->v_pointer);
      else g_slist_free(a->v_pointer);
    }
    return 0;
  }
  default:
    wire_nil(b);
    return set_err(e, "result of type %s is not supported", gi_type_tag_to_string(tag));
  }
}

/* --- GValue (propriétés, signaux) */

static int gvalue_from_wire(GValue *gv, GType t, const wval *v, err_t *e) {
  int64_t n;
  double d;
  const char *s;
  GObject *o;
  g_value_init(gv, t);
  switch (G_TYPE_FUNDAMENTAL(t)) {
  case G_TYPE_BOOLEAN:
    if (v->type != WV_TRUE && v->type != WV_FALSE) return set_err(e, "boolean expected");
    g_value_set_boolean(gv, v->type == WV_TRUE);
    return 0;
  case G_TYPE_CHAR:
    if (get_int(v, G_MININT8, G_MAXINT8, &n, e)) return -1;
    g_value_set_schar(gv, (gint8)n);
    return 0;
  case G_TYPE_UCHAR:
    if (get_int(v, 0, G_MAXUINT8, &n, e)) return -1;
    g_value_set_uchar(gv, (guchar)n);
    return 0;
  case G_TYPE_INT:
    if (get_int(v, G_MININT, G_MAXINT, &n, e)) return -1;
    g_value_set_int(gv, (gint)n);
    return 0;
  case G_TYPE_UINT:
    if (get_int(v, 0, G_MAXUINT, &n, e)) return -1;
    g_value_set_uint(gv, (guint)n);
    return 0;
  case G_TYPE_LONG:
    if (get_int(v, G_MINLONG, G_MAXLONG, &n, e)) return -1;
    g_value_set_long(gv, (glong)n);
    return 0;
  case G_TYPE_ULONG:
    if (get_int(v, 0, G_MAXLONG, &n, e)) return -1;
    g_value_set_ulong(gv, (gulong)n);
    return 0;
  case G_TYPE_INT64:
    if (get_int(v, G_MININT64, G_MAXINT64, &n, e)) return -1;
    g_value_set_int64(gv, n);
    return 0;
  case G_TYPE_UINT64:
    if (get_int(v, 0, G_MAXINT64, &n, e)) return -1;
    g_value_set_uint64(gv, (guint64)n);
    return 0;
  case G_TYPE_FLOAT:
    if (get_double(v, &d, e)) return -1;
    g_value_set_float(gv, (gfloat)d);
    return 0;
  case G_TYPE_DOUBLE:
    if (get_double(v, &d, e)) return -1;
    g_value_set_double(gv, d);
    return 0;
  case G_TYPE_STRING:
    if (v->type == WV_NIL) {
      g_value_set_string(gv, NULL);
      return 0;
    }
    if (get_string(v, &s, e)) return -1;
    g_value_set_string(gv, s);
    return 0;
  case G_TYPE_ENUM:
    if (get_int(v, G_MININT, G_MAXINT, &n, e)) return -1;
    g_value_set_enum(gv, (gint)n);
    return 0;
  case G_TYPE_FLAGS:
    if (get_int(v, 0, G_MAXUINT, &n, e)) return -1;
    g_value_set_flags(gv, (guint)n);
    return 0;
  case G_TYPE_OBJECT:
  case G_TYPE_INTERFACE:
    if (get_object(v, &o, TRUE, e)) return -1;
    if (o != NULL && !g_type_is_a(G_OBJECT_TYPE(o), t))
      return set_err(e, "%s is not a %s", G_OBJECT_TYPE_NAME(o), g_type_name(t));
    g_value_set_object(gv, o);
    return 0;
  default:
    return set_err(e, "values of type %s are not supported", g_type_name(t));
  }
}

static void gvalue_to_wire(wbuf *b, const GValue *gv) {
  GType t = G_VALUE_TYPE(gv);
  switch (G_TYPE_FUNDAMENTAL(t)) {
  case G_TYPE_BOOLEAN: wire_bool(b, g_value_get_boolean(gv)); return;
  case G_TYPE_CHAR: wire_int(b, g_value_get_schar(gv)); return;
  case G_TYPE_UCHAR: wire_int(b, g_value_get_uchar(gv)); return;
  case G_TYPE_INT: wire_int(b, g_value_get_int(gv)); return;
  case G_TYPE_UINT: wire_int(b, g_value_get_uint(gv)); return;
  case G_TYPE_LONG: wire_int(b, g_value_get_long(gv)); return;
  case G_TYPE_ULONG: wire_uint(b, g_value_get_ulong(gv)); return;
  case G_TYPE_INT64: wire_int(b, g_value_get_int64(gv)); return;
  case G_TYPE_UINT64: wire_uint(b, g_value_get_uint64(gv)); return;
  case G_TYPE_FLOAT: wire_double(b, g_value_get_float(gv)); return;
  case G_TYPE_DOUBLE: wire_double(b, g_value_get_double(gv)); return;
  case G_TYPE_STRING: {
    const char *s = g_value_get_string(gv);
    if (s == NULL) wire_nil(b);
    else wire_str(b, s);
    return;
  }
  case G_TYPE_ENUM: wire_int(b, g_value_get_enum(gv)); return;
  case G_TYPE_FLAGS: wire_int(b, g_value_get_flags(gv)); return;
  case G_TYPE_OBJECT:
  case G_TYPE_INTERFACE: put_object(b, g_value_get_object(gv), FALSE); return;
  default: wire_nil(b); return;
  }
}

/* --- canal */

static int64_t next_request = 1;
static void serve(const wval *msg);

static void send_buf(wbuf *b) {
  if (b->failed || wire_write_frame(OUT_FD, b->p, b->len) != 0) {
    fprintf(stderr, "st-ffi: cannot write to the VM, leaving\n");
    exit(1);
  }
}

/* réponse {1. id. erreur. résultat} : résultat déjà écrit dans r (une valeur) */
static void send_reply(int64_t id, const char *error, wbuf *r) {
  wbuf b;
  wbuf_init(&b);
  wire_array(&b, 4);
  wire_int(&b, 1);
  wire_int(&b, id);
  if (error != NULL) {
    wire_str(&b, error);
    wire_nil(&b);
  } else {
    wire_nil(&b);
    if (r == NULL || r->len == 0) wire_nil(&b);
    else wire_raw(&b, r);
  }
  send_buf(&b);
  wbuf_free(&b);
}

/* lit et décode la trame suivante dans a ; 0, 1 à la fin de l'entrée, -1 si invalide */
static int next_message(warena *a, wval *msg) {
  size_t len;
  char err[128];
  int r = wire_read_frame(IN_FD, frame, &len);
  if (r == 0) return 1;
  if (r < 0) return -1;
  if (wire_decode(frame, len, a, msg, err, sizeof err) != 0) {
    fprintf(stderr, "st-ffi: %s\n", err);
    return -1;
  }
  return 0;
}

/* requête à la VM (un signal) : attend sa réponse en servant ce qu'elle demande pendant ce temps ;
 * rend la réponse décodée dans *a (à rendre par l'appelant), ou -1 */
static int call_vm(const char *method, wbuf *args, warena *a, wval *result) {
  int64_t id = next_request++;
  wbuf b;
  wbuf_init(&b);
  wire_array(&b, 4);
  wire_int(&b, 0);
  wire_int(&b, id);
  wire_str(&b, method);
  wire_raw(&b, args);
  send_buf(&b);
  wbuf_free(&b);
  for (;;) {
    wval msg;
    warena_init(a);
    int r = next_message(a, &msg);
    if (r != 0) {
      warena_free(a);
      if (r > 0) exit(0);
      fprintf(stderr, "st-ffi: invalid message, leaving\n");
      exit(1);
    }
    if (msg.type == WV_ARR && msg.n == 4 && msg.items[0].type == WV_INT && msg.items[0].i == 1 &&
        msg.items[1].type == WV_INT && msg.items[1].i == id) {
      if (msg.items[2].type != WV_NIL) {
        fprintf(stderr, "st-ffi: %s: error in the VM: %s\n", method, msg.items[2].type == WV_STR ? msg.items[2].s : "?");
        warena_free(a);
        return -1;
      }
      *result = msg.items[3];
      return 0;
    }
    serve(&msg);
    warena_free(a);
  }
}

/* --- signaux */

typedef struct {
  GClosure closure;
  int64_t conn;
} st_closure;

typedef struct {
  GObject *obj;
  gulong handler;
} conn_t;

static GHashTable *conns; /* numéro -> conn_t* */
static int64_t next_conn = 1;

static void marshal(GClosure *closure, GValue *ret, guint n, const GValue *params, gpointer hint, gpointer data) {
  (void)hint;
  (void)data;
  st_closure *c = (st_closure *)closure;
  wbuf args;
  warena a;
  wval result;
  err_t e;
  wbuf_init(&args);
  wire_array(&args, 3);
  wire_int(&args, c->conn);
  if (n > 0 && G_VALUE_HOLDS_OBJECT(&params[0])) put_object(&args, g_value_get_object(&params[0]), FALSE);
  else wire_nil(&args);
  wire_array(&args, n > 0 ? n - 1 : 0);
  for (guint k = 1; k < n; k++) gvalue_to_wire(&args, &params[k]);
  if (call_vm("signal", &args, &a, &result) == 0) {
    if (ret != NULL && G_VALUE_TYPE(ret) != G_TYPE_INVALID && G_VALUE_TYPE(ret) != G_TYPE_NONE) {
      GValue v = G_VALUE_INIT;
      if (gvalue_from_wire(&v, G_VALUE_TYPE(ret), &result, &e) == 0) g_value_copy(&v, ret);
      else fprintf(stderr, "st-ffi: signal answer: %s\n", e.msg);
      if (G_IS_VALUE(&v)) g_value_unset(&v);
    }
    warena_free(&a);
  }
  wbuf_free(&args);
}

/* --- requêtes */

static int do_invoke(GIFunctionInfo *fi, GObject *instance, const wval *args, wbuf *r, err_t *e) {
  unsigned n = gi_callable_info_get_n_args((GICallableInfo *)fi);
  gboolean method = gi_callable_info_is_method((GICallableInfo *)fi);
  GIArgument *in = g_new0(GIArgument, n + 1);
  GIArgument *out = g_new0(GIArgument, n);
  GIArgument *outv = g_new0(GIArgument, n);
  int *outidx = g_new0(int, n);
  unsigned nin = 0, nout = 0, next = 0;
  int rc = -1;
  GError *gerr = NULL;
  GIArgument ret;

  if (method) {
    if (instance == NULL) {
      set_err(e, "%s is a method: call it on an object", gi_base_info_get_name((GIBaseInfo *)fi));
      goto done;
    }
    in[nin++].v_pointer = instance;
  }
  for (unsigned k = 0; k < n; k++) {
    GIArgInfo *ai = gi_callable_info_get_arg((GICallableInfo *)fi, k);
    GIDirection dir = gi_arg_info_get_direction(ai);
    if (dir == GI_DIRECTION_IN) {
      if (next >= args->n) {
        gi_base_info_unref(ai);
        set_err(e, "%s: not enough arguments", gi_base_info_get_name((GIBaseInfo *)fi));
        goto done;
      }
      GITypeInfo *ti = gi_arg_info_get_type_info(ai);
      int x = arg_from_wire(ti, gi_arg_info_get_ownership_transfer(ai), gi_arg_info_may_be_null(ai),
                            &args->items[next++], &in[nin++], e);
      gi_base_info_unref(ti);
      gi_base_info_unref(ai);
      if (x) goto done;
    } else if (dir == GI_DIRECTION_OUT && !gi_arg_info_is_caller_allocates(ai)) {
      out[nout].v_pointer = &outv[nout];
      outidx[nout] = (int)k;
      nout++;
      gi_base_info_unref(ai);
    } else {
      gi_base_info_unref(ai);
      set_err(e, "%s: in-out and caller-allocated arguments are not supported", gi_base_info_get_name((GIBaseInfo *)fi));
      goto done;
    }
  }
  if (next != args->n) {
    set_err(e, "%s: %zu arguments given, %u expected", gi_base_info_get_name((GIBaseInfo *)fi), args->n, next);
    goto done;
  }
  if (!gi_function_info_invoke(fi, in, nin, out, nout, &ret, &gerr)) {
    set_err(e, "%s", gerr ? gerr->message : "call failed");
    g_clear_error(&gerr);
    goto done;
  }
  {
    GITypeInfo *rt = gi_callable_info_get_return_type((GICallableInfo *)fi);
    GITransfer rtr = gi_callable_info_get_caller_owns((GICallableInfo *)fi);
    /* un constructeur rend un objet à nous (même flottant) */
    if (gi_function_info_get_flags(fi) & GI_FUNCTION_IS_CONSTRUCTOR) rtr = GI_TRANSFER_EVERYTHING;
    if (nout > 0) wire_array(r, nout + 1);
    rc = arg_to_wire(r, rt, rtr, &ret, e);
    gi_base_info_unref(rt);
    for (unsigned k = 0; k < nout; k++) {
      GIArgInfo *ai = gi_callable_info_get_arg((GICallableInfo *)fi, (unsigned)outidx[k]);
      GITypeInfo *ti = gi_arg_info_get_type_info(ai);
      if (arg_to_wire(r, ti, gi_arg_info_get_ownership_transfer(ai), &outv[k], e)) rc = -1;
      gi_base_info_unref(ti);
      gi_base_info_unref(ai);
    }
  }
done:
  g_free(in);
  g_free(out);
  g_free(outv);
  g_free(outidx);
  return rc;
}

static void put_names(wbuf *r, GIBaseInfo **infos, unsigned n) {
  wire_array(r, n);
  for (unsigned k = 0; k < n; k++) {
    wire_str(r, gi_base_info_get_name(infos[k]));
    gi_base_info_unref(infos[k]);
  }
}

static int do_describe(const char *type, wbuf *r, err_t *e) {
  GIBaseInfo *i = find_info(type, e);
  if (i == NULL) return -1;
  if (!GI_IS_OBJECT_INFO(i)) {
    gi_base_info_unref(i);
    return set_err(e, "%s is not an object type", type);
  }
  GIObjectInfo *oi = (GIObjectInfo *)i;
  GIObjectInfo *p = gi_object_info_get_parent(oi);
  wire_array(r, 4);
  if (p == NULL) wire_nil(r);
  else {
    char *pn = g_strdup_printf("%s.%s", gi_base_info_get_namespace((GIBaseInfo *)p), gi_base_info_get_name((GIBaseInfo *)p));
    wire_str(r, pn);
    g_free(pn);
    gi_base_info_unref(p);
  }
  unsigned n = gi_object_info_get_n_methods(oi);
  GIBaseInfo **v = g_new(GIBaseInfo *, n + 1);
  for (unsigned k = 0; k < n; k++) v[k] = (GIBaseInfo *)gi_object_info_get_method(oi, k);
  put_names(r, v, n);
  g_free(v);
  n = gi_object_info_get_n_properties(oi);
  v = g_new(GIBaseInfo *, n + 1);
  for (unsigned k = 0; k < n; k++) v[k] = (GIBaseInfo *)gi_object_info_get_property(oi, k);
  put_names(r, v, n);
  g_free(v);
  n = gi_object_info_get_n_signals(oi);
  v = g_new(GIBaseInfo *, n + 1);
  for (unsigned k = 0; k < n; k++) v[k] = (GIBaseInfo *)gi_object_info_get_signal(oi, k);
  put_names(r, v, n);
  g_free(v);
  gi_base_info_unref(i);
  return 0;
}

static int do_new(const wval *a, wbuf *r, err_t *e) {
  const char *type;
  if (a->n != 2 || get_string(&a->items[0], &type, e) || a->items[1].type != WV_ARR || a->items[1].n % 2 != 0)
    return set_err(e, "new: {type. #(name value …)} expected");
  GIBaseInfo *i = find_info(type, e);
  if (i == NULL) return -1;
  if (!GI_IS_OBJECT_INFO(i)) {
    gi_base_info_unref(i);
    return set_err(e, "%s is not an object type", type);
  }
  GType t = gi_registered_type_info_get_g_type((GIRegisteredTypeInfo *)i);
  gi_base_info_unref(i);
  if (!G_TYPE_IS_OBJECT(t) || G_TYPE_IS_ABSTRACT(t)) return set_err(e, "%s cannot be instantiated", type);
  size_t np = a->items[1].n / 2;
  const char **names = g_new0(const char *, np + 1);
  GValue *values = g_new0(GValue, np + 1);
  GObjectClass *klass = g_type_class_ref(t);
  int rc = 0;
  size_t done = 0;
  for (size_t k = 0; k < np && rc == 0; k++) {
    const wval *pv = &a->items[1].items[2 * k];
    GParamSpec *ps;
    if (get_string(pv, &names[k], e)) rc = -1;
    else if ((ps = g_object_class_find_property(klass, names[k])) == NULL)
      rc = set_err(e, "%s has no property %s", type, names[k]);
    else if (gvalue_from_wire(&values[k], ps->value_type, pv + 1, e))
      rc = -1;
    done = k + 1;
  }
  if (rc == 0) {
    GObject *o = g_object_new_with_properties(t, (guint)np, names, values);
    put_object(r, o, TRUE);
  }
  for (size_t k = 0; k < done; k++)
    if (G_IS_VALUE(&values[k])) g_value_unset(&values[k]);
  g_type_class_unref(klass);
  g_free(names);
  g_free(values);
  return rc;
}

static int do_call(const wval *a, wbuf *r, err_t *e) {
  const char *method;
  if (a->n != 3 || get_string(&a->items[1], &method, e) || a->items[2].type != WV_ARR)
    return set_err(e, "call: {target. method. arguments} expected");
  GIFunctionInfo *fi = NULL;
  GObject *o = NULL;
  const wval *t = &a->items[0];
  if (t->type == WV_STR || t->type == WV_SYM) {
    /* 'Espace.Type' : fonction du type ; 'Espace' : fonction de l'espace */
    if (strchr(t->s, '.') == NULL) {
      GIBaseInfo *i = gi_repository_find_by_name(repo, t->s, method);
      if (i == NULL || !GI_IS_FUNCTION_INFO(i)) {
        if (i) gi_base_info_unref(i);
        return set_err(e, "no function %s in %s", method, t->s);
      }
      fi = (GIFunctionInfo *)i;
    } else {
      GIBaseInfo *i = find_info(t->s, e);
      if (i == NULL) return -1;
      fi = find_method(i, method);
      gi_base_info_unref(i);
      if (fi == NULL) return set_err(e, "no function %s in %s", method, t->s);
    }
  } else {
    if (get_object(t, &o, FALSE, e)) return -1;
    GIBaseInfo *i = info_for_gtype(G_OBJECT_TYPE(o));
    if (i == NULL) return set_err(e, "%s has no introspection data", G_OBJECT_TYPE_NAME(o));
    fi = find_method(i, method);
    gi_base_info_unref(i);
    if (fi == NULL) fi = find_interface_method(G_OBJECT_TYPE(o), method);
    if (fi == NULL) return set_err(e, "no method %s in %s", method, G_OBJECT_TYPE_NAME(o));
  }
  int rc = do_invoke(fi, o, &a->items[2], r, e);
  gi_base_info_unref(fi);
  return rc;
}

static GParamSpec *find_prop(GObject *o, const char *name, err_t *e) {
  GParamSpec *ps = g_object_class_find_property(G_OBJECT_GET_CLASS(o), name);
  if (ps == NULL) set_err(e, "%s has no property %s", G_OBJECT_TYPE_NAME(o), name);
  return ps;
}

static int handle(const char *m, const wval *a, wbuf *r, err_t *e) {
  GObject *o;
  const char *s;
  if (strcmp(m, "hello") == 0) {
    if (a->n != 1 || a->items[0].type != WV_INT || a->items[0].i != PROTOCOL_VERSION)
      return set_err(e, "protocol version %d expected", PROTOCOL_VERSION);
    wire_array(r, 2);
    wire_int(r, PROTOCOL_VERSION);
    wire_str(r, "st-ffi");
    return 0;
  }
  if (strcmp(m, "require") == 0) {
    const char *version = NULL;
    GError *gerr = NULL;
    if (a->n != 2 || get_string(&a->items[0], &s, e)) return set_err(e, "require: {namespace. version} expected");
    if (a->items[1].type != WV_NIL && get_string(&a->items[1], &version, e)) return -1;
    if (gi_repository_require(repo, s, version, 0, &gerr) == NULL) {
      set_err(e, "%s", gerr->message);
      g_error_free(gerr);
      return -1;
    }
    wire_bool(r, 1);
    return 0;
  }
  if (strcmp(m, "new") == 0) return do_new(a, r, e);
  if (strcmp(m, "call") == 0) return do_call(a, r, e);
  if (strcmp(m, "get") == 0 || strcmp(m, "set") == 0) {
    gboolean set = m[0] == 's';
    GParamSpec *ps;
    GValue v = G_VALUE_INIT;
    if (a->n != (set ? 3u : 2u) || get_object(&a->items[0], &o, FALSE, e) || get_string(&a->items[1], &s, e))
      return set_err(e, "%s: wrong arguments", m);
    if ((ps = find_prop(o, s, e)) == NULL) return -1;
    if (set) {
      if (gvalue_from_wire(&v, ps->value_type, &a->items[2], e)) {
        if (G_IS_VALUE(&v)) g_value_unset(&v);
        return -1;
      }
      g_object_set_property(o, s, &v);
      wire_nil(r);
    } else {
      g_value_init(&v, ps->value_type);
      g_object_get_property(o, s, &v);
      gvalue_to_wire(r, &v);
    }
    g_value_unset(&v);
    return 0;
  }
  if (strcmp(m, "connect") == 0) {
    guint sig;
    GQuark detail;
    if (a->n != 2 || get_object(&a->items[0], &o, FALSE, e) || get_string(&a->items[1], &s, e))
      return set_err(e, "connect: {object. signal} expected");
    if (!g_signal_parse_name(s, G_OBJECT_TYPE(o), &sig, &detail, TRUE))
      return set_err(e, "%s has no signal %s", G_OBJECT_TYPE_NAME(o), s);
    st_closure *c = (st_closure *)g_closure_new_simple(sizeof(st_closure), NULL);
    c->conn = next_conn++;
    g_closure_set_marshal(&c->closure, marshal);
    conn_t *k = g_new0(conn_t, 1);
    k->obj = o;
    k->handler = g_signal_connect_closure_by_id(o, sig, detail, &c->closure, FALSE);
    g_hash_table_insert(conns, g_memdup2(&c->conn, sizeof c->conn), k);
    wire_int(r, c->conn);
    return 0;
  }
  if (strcmp(m, "emit") == 0) {
    /* {objet. signal. arguments} : émis ici, la valeur rendue par ses gestionnaires */
    guint sig;
    GQuark detail;
    GSignalQuery q;
    if (a->n != 3 || get_object(&a->items[0], &o, FALSE, e) || get_string(&a->items[1], &s, e) || a->items[2].type != WV_ARR)
      return set_err(e, "emit: {object. signal. arguments} expected");
    if (!g_signal_parse_name(s, G_OBJECT_TYPE(o), &sig, &detail, TRUE))
      return set_err(e, "%s has no signal %s", G_OBJECT_TYPE_NAME(o), s);
    g_signal_query(sig, &q);
    if (a->items[2].n != q.n_params) return set_err(e, "%s: %u arguments expected", s, q.n_params);
    GValue *params = g_new0(GValue, q.n_params + 1);
    GValue ret = G_VALUE_INIT;
    int rc = 0;
    guint set = 1;
    g_value_init(&params[0], G_OBJECT_TYPE(o));
    g_value_set_object(&params[0], o);
    for (guint k = 0; k < q.n_params && rc == 0; k++) {
      rc = gvalue_from_wire(&params[k + 1], q.param_types[k] & ~G_SIGNAL_TYPE_STATIC_SCOPE, &a->items[2].items[k], e);
      set = k + 2;
    }
    if (rc == 0) {
      GType rt = q.return_type & ~G_SIGNAL_TYPE_STATIC_SCOPE;
      if (rt != G_TYPE_NONE) g_value_init(&ret, rt);
      g_signal_emitv(params, sig, detail, rt != G_TYPE_NONE ? &ret : NULL);
      if (rt != G_TYPE_NONE) {
        gvalue_to_wire(r, &ret);
        g_value_unset(&ret);
      } else
        wire_nil(r);
    }
    for (guint k = 0; k < set; k++)
      if (G_IS_VALUE(&params[k])) g_value_unset(&params[k]);
    g_free(params);
    return rc;
  }
  if (strcmp(m, "disconnect") == 0) {
    if (a->n != 2 || get_object(&a->items[0], &o, FALSE, e) || a->items[1].type != WV_INT)
      return set_err(e, "disconnect: {object. connection} expected");
    conn_t *k = g_hash_table_lookup(conns, &a->items[1].i);
    if (k == NULL || k->obj != o) return set_err(e, "unknown connection");
    if (g_signal_handler_is_connected(o, k->handler)) g_signal_handler_disconnect(o, k->handler);
    g_hash_table_remove(conns, &a->items[1].i);
    wire_nil(r);
    return 0;
  }
  if (strcmp(m, "describe") == 0) {
    if (a->n != 1 || get_string(&a->items[0], &s, e)) return set_err(e, "describe: {type} expected");
    return do_describe(s, r, e);
  }
  if (strcmp(m, "typeOf") == 0) {
    char tn[256];
    if (a->n != 1 || get_object(&a->items[0], &o, FALSE, e)) return set_err(e, "typeOf: {object} expected");
    type_name_of(o, tn, sizeof tn);
    wire_str(r, tn);
    return 0;
  }
  if (strcmp(m, "stats") == 0) {
    /* mise au point, tests : handles et connexions tenus */
    wire_array(r, 2);
    wire_int(r, g_hash_table_size(by_id));
    wire_int(r, g_hash_table_size(conns));
    return 0;
  }
  return set_err(e, "unknown request %s", m);
}

/* un message reçu (déjà décodé et dans son arène) */
static void serve(const wval *msg) {
  if (msg->type != WV_ARR || msg->n < 3 || msg->items[0].type != WV_INT) {
    fprintf(stderr, "st-ffi: invalid message, leaving\n");
    exit(1);
  }
  int64_t kind = msg->items[0].i;
  if (kind == 0 && msg->n == 4 && msg->items[1].type == WV_INT && msg->items[2].type == WV_STR &&
      msg->items[3].type == WV_ARR) {
    wbuf r;
    err_t e = {{0}};
    wbuf_init(&r);
    int rc = handle(msg->items[2].s, &msg->items[3], &r, &e);
    send_reply(msg->items[1].i, rc ? e.msg : NULL, &r);
    wbuf_free(&r);
    return;
  }
  if (kind == 2 && msg->n == 3 && msg->items[1].type == WV_STR && msg->items[2].type == WV_ARR) {
    const wval *a = &msg->items[2];
    if (strcmp(msg->items[1].s, "release") == 0 && a->n == 2 && a->items[0].type == WV_INT && a->items[1].type == WV_INT)
      release_handle(a->items[0].i, a->items[1].i);
    return;
  }
  if (kind == 1) {
    /* réponse sans demande en attente : ignorée */
    return;
  }
  fprintf(stderr, "st-ffi: invalid message, leaving\n");
  exit(1);
}

static gboolean on_input(gint fd, GIOCondition cond, gpointer data) {
  (void)fd;
  (void)cond;
  (void)data;
  warena a;
  wval msg;
  warena_init(&a);
  int r = next_message(&a, &msg);
  if (r > 0) exit(0);
  if (r < 0) {
    fprintf(stderr, "st-ffi: invalid frame, leaving\n");
    exit(1);
  }
  serve(&msg);
  warena_free(&a);
  return G_SOURCE_CONTINUE;
}

/* --- écho du codec */

static int echo(void) {
  for (;;) {
    size_t len;
    warena a;
    wval v;
    wbuf b;
    char err[128];
    int r = wire_read_frame(IN_FD, frame, &len);
    if (r == 0) return 0;
    if (r < 0) return 1;
    warena_init(&a);
    wbuf_init(&b);
    wire_array(&b, 2);
    if (wire_decode(frame, len, &a, &v, err, sizeof err) == 0) {
      wire_bool(&b, 1);
      wire_value(&b, &v);
    } else {
      wire_bool(&b, 0);
      wire_str(&b, err);
    }
    send_buf(&b);
    wbuf_free(&b);
    warena_free(&a);
  }
}

int main(int argc, char **argv) {
  if (argc > 1 && strcmp(argv[1], "--echo") == 0) return echo();
  if (argc > 1) {
    fprintf(stderr, "usage: st-ffi [--echo]\n");
    return 2;
  }
  /* un dépôt à soi (gi_repository_dup_default n'existe pas dans GLib 2.80, le minimum) : tout passe
     par repo (require, find_by_name, find_by_gtype) */
  repo = gi_repository_new();
  by_id = g_hash_table_new(g_int64_hash, g_int64_equal);
  by_obj = g_hash_table_new(g_direct_hash, g_direct_equal);
  conns = g_hash_table_new_full(g_int64_hash, g_int64_equal, g_free, g_free);
  g_unix_fd_add(IN_FD, G_IO_IN | G_IO_HUP | G_IO_ERR, on_input, NULL);
  for (;;) g_main_context_iteration(NULL, TRUE);
}
