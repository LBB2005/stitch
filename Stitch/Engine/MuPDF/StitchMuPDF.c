// See StitchMuPDF.h. Every MuPDF call in Stitch is in this file, inside fz_try/fz_catch.
// Locals written inside fz_try and read in fz_always/fz_catch are `volatile` (setjmp rules).

#include "StitchMuPDF.h"

#include <mupdf/fitz.h>
#include <mupdf/pdf.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

struct smu_doc {
    fz_context *ctx;
    pdf_document *pdf;
    int encrypted;   // opened with a password: saved copies keep that password
};

static void set_err(char *err, int errlen, const char *msg) {
    if (err && errlen > 0) snprintf(err, (size_t)errlen, "%s", msg && *msg ? msg : "Unknown PDF error");
}

static int caught(fz_context *ctx, char *err, int errlen) {
    set_err(err, errlen, fz_caught_message(ctx));
    return SMU_ERROR;
}

static void copy_str(char *dst, size_t cap, const char *src) {
    snprintf(dst, cap, "%s", src ? src : "");
}

// MARK: open / save / close

smu_doc *smu_open(const char *path, const char *password, int *status, char *err, int errlen) {
    *status = SMU_ERROR;
    fz_context *ctx = fz_new_context(NULL, NULL, FZ_STORE_DEFAULT);
    if (!ctx) {
        set_err(err, errlen, "Out of memory");
        return NULL;
    }
    pdf_document *volatile pdf = NULL;
    volatile int result = SMU_OK;
    volatile int encrypted = 0;
    fz_try(ctx) {
        pdf = pdf_open_document(ctx, path);
        if (pdf_needs_password(ctx, pdf)) {
            encrypted = 1;
            if (!password || !pdf_authenticate_password(ctx, pdf, password)) {
                result = SMU_NEEDS_PASSWORD;
                set_err(err, errlen, password ? "Wrong password" : "This PDF needs a password");
            }
        }
    }
    fz_catch(ctx) {
        result = caught(ctx, err, errlen);
    }
    if (result != SMU_OK) {
        fz_try(ctx) pdf_drop_document(ctx, pdf);
        fz_catch(ctx) {}
        fz_drop_context(ctx);
        *status = result;
        return NULL;
    }
    smu_doc *doc = calloc(1, sizeof(smu_doc));
    if (!doc) {
        fz_try(ctx) pdf_drop_document(ctx, pdf);
        fz_catch(ctx) {}
        fz_drop_context(ctx);
        set_err(err, errlen, "Out of memory");
        return NULL;
    }
    doc->ctx = ctx;
    doc->pdf = pdf;
    doc->encrypted = encrypted;
    *status = SMU_OK;
    return doc;
}

void smu_close(smu_doc *doc) {
    if (!doc) return;
    fz_try(doc->ctx) pdf_drop_document(doc->ctx, doc->pdf);
    fz_catch(doc->ctx) {}
    fz_drop_context(doc->ctx);
    free(doc);
}

int smu_page_count(smu_doc *doc) {
    volatile int n = 0;
    fz_try(doc->ctx) n = pdf_count_pages(doc->ctx, doc->pdf);
    fz_catch(doc->ctx) n = 0;
    return n;
}

int smu_save(smu_doc *doc, const char *path, char *err, int errlen) {
    fz_context *ctx = doc->ctx;
    pdf_write_options opts = pdf_default_write_options;
    opts.do_garbage = 1;
    opts.do_compress = 1;
    // A password-protected PDF stays protected with the same password; others are written unencrypted.
    opts.do_encrypt = doc->encrypted ? PDF_ENCRYPT_KEEP : PDF_ENCRYPT_NONE;
    fz_try(ctx) pdf_save_document(ctx, doc->pdf, path, &opts);
    fz_catch(ctx) return caught(ctx, err, errlen);
    return SMU_OK;
}

void smu_free(void *ptr) { free(ptr); }

// MARK: pages

int smu_page_info(smu_doc *doc, int page, float *ctm, float *size, int *rotation, char *err, int errlen) {
    fz_context *ctx = doc->ctx;
    fz_try(ctx) {
        pdf_obj *obj = pdf_lookup_page_obj(ctx, doc->pdf, page);
        fz_rect box;
        fz_matrix m;
        pdf_page_obj_transform(ctx, obj, &box, &m);
        fz_rect shown = fz_transform_rect(box, m);
        ctm[0] = m.a; ctm[1] = m.b; ctm[2] = m.c; ctm[3] = m.d; ctm[4] = m.e; ctm[5] = m.f;
        size[0] = shown.x1 - shown.x0;
        size[1] = shown.y1 - shown.y0;
        *rotation = pdf_dict_get_inheritable_int(ctx, obj, PDF_NAME(Rotate));
    }
    fz_catch(ctx) return caught(ctx, err, errlen);
    return SMU_OK;
}

// MARK: text

typedef struct {
    smu_char *items;
    int count;
    int cap;
    int block;
    int line;
    int failed;
} char_list;

static void push_char(fz_context *ctx, char_list *list, fz_stext_char *ch) {
    if (list->failed) return;
    if (list->count == list->cap) {
        int cap = list->cap ? list->cap * 2 : 512;
        smu_char *grown = realloc(list->items, (size_t)cap * sizeof(smu_char));
        if (!grown) {
            list->failed = 1;
            return;
        }
        list->items = grown;
        list->cap = cap;
    }
    smu_char *out = &list->items[list->count++];
    memset(out, 0, sizeof(*out));
    fz_rect r = fz_rect_from_quad(ch->quad);
    out->c = (uint32_t)ch->c;
    out->x0 = r.x0; out->y0 = r.y0; out->x1 = r.x1; out->y1 = r.y1;
    out->ox = ch->origin.x; out->oy = ch->origin.y;
    out->size = ch->size;
    out->argb = ch->argb;
    out->block = list->block;
    out->line = list->line;
    if (ch->font) {
        copy_str(out->font, sizeof(out->font), fz_font_name(ctx, ch->font));
        if (fz_font_is_bold(ctx, ch->font)) out->font_flags |= SMU_FONT_BOLD;
        if (fz_font_is_italic(ctx, ch->font)) out->font_flags |= SMU_FONT_ITALIC;
        if (fz_font_is_serif(ctx, ch->font)) out->font_flags |= SMU_FONT_SERIF;
        if (fz_font_is_monospaced(ctx, ch->font)) out->font_flags |= SMU_FONT_MONO;
    }
}

static void walk_blocks(fz_context *ctx, fz_stext_block *block, char_list *list) {
    for (; block; block = block->next) {
        if (block->type == FZ_STEXT_BLOCK_STRUCT) {
            if (block->u.s.down) walk_blocks(ctx, block->u.s.down->first_block, list);
        } else if (block->type == FZ_STEXT_BLOCK_TEXT) {
            for (fz_stext_line *line = block->u.t.first_line; line; line = line->next) {
                for (fz_stext_char *ch = line->first_char; ch; ch = ch->next) push_char(ctx, list, ch);
                list->line++;
            }
            list->block++;
        }
    }
}

int smu_page_chars(smu_doc *doc, int page, smu_char **chars, int *count, char *err, int errlen) {
    fz_context *ctx = doc->ctx;
    fz_page *volatile p = NULL;
    fz_stext_page *volatile text = NULL;
    // On the heap behind a volatile pointer: a local struct changed inside fz_try has no defined value
    // after MuPDF's longjmp lands in fz_catch, and its items would leak or be freed wrongly.
    char_list *volatile list = calloc(1, sizeof(*list));
    volatile int result = SMU_OK;
    *chars = NULL;
    *count = 0;
    if (!list) {
        set_err(err, errlen, "Out of memory");
        return SMU_ERROR;
    }
    fz_try(ctx) {
        p = (fz_page *)pdf_load_page(ctx, doc->pdf, page);
        fz_stext_options opts;
        fz_init_stext_options(ctx, &opts);
        text = fz_new_stext_page_from_page(ctx, p, &opts);
        walk_blocks(ctx, text->first_block, list);
    }
    fz_always(ctx) {
        fz_drop_stext_page(ctx, text);
        fz_drop_page(ctx, p);
    }
    fz_catch(ctx) result = caught(ctx, err, errlen);
    if (result == SMU_OK && list->failed) {
        set_err(err, errlen, "Out of memory");
        result = SMU_ERROR;
    }
    if (result != SMU_OK) {
        free(list->items);
        free(list);
        return result;
    }
    *chars = list->items;
    *count = list->count;
    free(list);
    return SMU_OK;
}

// MARK: images and drawings

typedef struct {
    smu_object *items;
    int count;
    int cap;
    int failed;
} object_list;

static void push_object(object_list *list, int type, fz_rect r) {
    if (list->failed || fz_is_empty_rect(r)) return;
    if (list->count == list->cap) {
        int cap = list->cap ? list->cap * 2 : 64;
        smu_object *grown = realloc(list->items, (size_t)cap * sizeof(smu_object));
        if (!grown) {
            list->failed = 1;
            return;
        }
        list->items = grown;
        list->cap = cap;
    }
    smu_object *out = &list->items[list->count++];
    out->type = type;
    out->x0 = r.x0; out->y0 = r.y0; out->x1 = r.x1; out->y1 = r.y1;
}

static void walk_objects(fz_stext_block *block, object_list *list) {
    for (; block; block = block->next) {
        if (block->type == FZ_STEXT_BLOCK_STRUCT) {
            if (block->u.s.down) walk_objects(block->u.s.down->first_block, list);
        } else if (block->type == FZ_STEXT_BLOCK_IMAGE) {
            push_object(list, SMU_OBJECT_IMAGE, block->bbox);
        } else if (block->type == FZ_STEXT_BLOCK_VECTOR) {
            push_object(list, SMU_OBJECT_DRAWING, block->bbox);
        }
    }
}

int smu_page_objects(smu_doc *doc, int page, smu_object **objects, int *count, char *err, int errlen) {
    fz_context *ctx = doc->ctx;
    fz_page *volatile p = NULL;
    fz_stext_page *volatile text = NULL;
    // On the heap behind a volatile pointer: a local struct changed inside fz_try has no defined value
    // after MuPDF's longjmp lands in fz_catch, and its items would leak or be freed wrongly.
    object_list *volatile list = calloc(1, sizeof(*list));
    volatile int result = SMU_OK;
    *objects = NULL;
    *count = 0;
    if (!list) {
        set_err(err, errlen, "Out of memory");
        return SMU_ERROR;
    }
    fz_try(ctx) {
        p = (fz_page *)pdf_load_page(ctx, doc->pdf, page);
        fz_stext_options opts;
        fz_init_stext_options(ctx, &opts);
        opts.flags |= FZ_STEXT_PRESERVE_IMAGES | FZ_STEXT_COLLECT_VECTORS;
        text = fz_new_stext_page_from_page(ctx, p, &opts);
        walk_objects(text->first_block, list);
    }
    fz_always(ctx) {
        fz_drop_stext_page(ctx, text);
        fz_drop_page(ctx, p);
    }
    fz_catch(ctx) result = caught(ctx, err, errlen);
    if (result == SMU_OK && list->failed) {
        set_err(err, errlen, "Out of memory");
        result = SMU_ERROR;
    }
    if (result != SMU_OK) {
        free(list->items);
        free(list);
        return result;
    }
    *objects = list->items;
    *count = list->count;
    free(list);
    return SMU_OK;
}

int smu_is_encrypted(smu_doc *doc) { return doc->encrypted; }

int smu_remove_text(smu_doc *doc, int page, const float *rects, int rect_count, char *err, int errlen) {
    return smu_redact(doc, page, rects, rect_count, 0, err, errlen);
}

// Puts back the Link and FreeText annotations (and their popups) that were in `before` and redaction took out.
static void restore_kept_annots(fz_context *ctx, pdf_page *p, pdf_obj *before) {
    pdf_obj *annots = pdf_dict_get(ctx, p->obj, PDF_NAME(Annots));
    int n = pdf_array_len(ctx, before);
    for (int i = 0; i < n; i++) {
        pdf_obj *annot = pdf_array_get(ctx, before, i);
        pdf_obj *type = pdf_dict_get(ctx, annot, PDF_NAME(Subtype));
        int keep = type == PDF_NAME(Link) || type == PDF_NAME(FreeText);
        if (!keep && type == PDF_NAME(Popup)) {
            pdf_obj *parent = pdf_dict_get(ctx, annot, PDF_NAME(Parent));
            keep = pdf_dict_get(ctx, parent, PDF_NAME(Subtype)) == PDF_NAME(FreeText);
        }
        if (!keep) continue;
        if (!pdf_is_array(ctx, annots)) annots = pdf_dict_put_array(ctx, p->obj, PDF_NAME(Annots), n);
        if (pdf_array_find(ctx, annots, annot) < 0) pdf_array_push(ctx, annots, annot);
    }
}

int smu_redact(smu_doc *doc, int page, const float *rects, int rect_count, int flags, char *err, int errlen) {
    fz_context *ctx = doc->ctx;
    pdf_page *volatile p = NULL;
    pdf_obj *volatile before = NULL;
    fz_try(ctx) {
        p = pdf_load_page(ctx, doc->pdf, page);
        // Removing an edited line's old text (no images or drawings) must not take the links and comment boxes
        // touching it, which MuPDF's redaction also deletes. A cover box (which does remove what's under it) can.
        pdf_obj *annots = pdf_dict_get(ctx, p->obj, PDF_NAME(Annots));
        if (flags == 0 && pdf_is_array(ctx, annots)) before = pdf_copy_array(ctx, annots);
        for (int i = 0; i < rect_count; i++) {
            pdf_annot *annot = pdf_create_annot(ctx, p, PDF_ANNOT_REDACT);
            fz_rect r = fz_make_rect(rects[i * 4], rects[i * 4 + 1], rects[i * 4 + 2], rects[i * 4 + 3]);
            pdf_set_annot_rect(ctx, annot, r);
            pdf_drop_annot(ctx, annot);
        }
        pdf_redact_options opts;
        opts.black_boxes = 0;
        opts.image_method = (flags & SMU_REDACT_IMAGES) ? PDF_REDACT_IMAGE_PIXELS : PDF_REDACT_IMAGE_NONE;
        opts.line_art = (flags & SMU_REDACT_LINE_ART) ? PDF_REDACT_LINE_ART_REMOVE_IF_COVERED : PDF_REDACT_LINE_ART_NONE;
        opts.text = PDF_REDACT_TEXT_REMOVE;
        pdf_redact_page(ctx, doc->pdf, p, &opts);
        if (before) restore_kept_annots(ctx, p, before);
    }
    fz_always(ctx) {
        pdf_drop_obj(ctx, before);
        fz_drop_page(ctx, (fz_page *)p);
    }
    fz_catch(ctx) return caught(ctx, err, errlen);
    return SMU_OK;
}

// MARK: stamps

static fz_buffer *page_contents(fz_context *ctx, pdf_obj *page) {
    fz_buffer *buf = fz_new_buffer(ctx, 1024);
    fz_try(ctx) {
        pdf_obj *contents = pdf_dict_get(ctx, page, PDF_NAME(Contents));
        if (pdf_is_array(ctx, contents)) {
            int n = pdf_array_len(ctx, contents);
            for (int i = 0; i < n; i++) {
                fz_buffer *part = pdf_load_stream(ctx, pdf_array_get(ctx, contents, i));
                fz_append_buffer(ctx, buf, part);
                fz_append_byte(ctx, buf, '\n');
                fz_drop_buffer(ctx, part);
            }
        } else if (pdf_is_stream(ctx, contents)) {
            fz_buffer *part = pdf_load_stream(ctx, contents);
            fz_append_buffer(ctx, buf, part);
            fz_drop_buffer(ctx, part);
        }
    }
    fz_catch(ctx) {
        fz_drop_buffer(ctx, buf);
        fz_rethrow(ctx);
    }
    return buf;
}

static fz_buffer *string_buffer(fz_context *ctx, const char *s) {
    fz_buffer *buf = fz_new_buffer(ctx, strlen(s) + 1);
    fz_try(ctx) fz_append_string(ctx, buf, s);
    fz_catch(ctx) {
        fz_drop_buffer(ctx, buf);
        fz_rethrow(ctx);
    }
    return buf;
}

// How the page's own content leaves the graphics state: `q` without a matching `Q`, or a text object left
// open. A page that leaves either behind would otherwise clip, move or hide a stamp drawn after it. Also how
// many `Q`s it does with nothing of its own saved: on its own page a viewer ignores those, but inside Stitch's
// q … Q wrapper each one would undo the wrapper's `q`, and the page's `cm` would move the stamp.
typedef struct {
    pdf_processor super;
    int depth;
    int in_text;
    int underflow;
    int final_depth;
    int final_in_text;
} depth_counter;

static void dc_q(fz_context *ctx, pdf_processor *p) { ((depth_counter *)p)->depth++; }
static void dc_Q(fz_context *ctx, pdf_processor *p) {
    depth_counter *d = (depth_counter *)p;
    if (d->depth > 0) d->depth--;
    else d->underflow++;
}
static void dc_BT(fz_context *ctx, pdf_processor *p) { ((depth_counter *)p)->in_text = 1; }
static void dc_ET(fz_context *ctx, pdf_processor *p) { ((depth_counter *)p)->in_text = 0; }
static void dc_EOD(fz_context *ctx, pdf_processor *p) {
    depth_counter *d = (depth_counter *)p;
    d->final_depth = d->depth;
    d->final_in_text = d->in_text;
}

// Throws on MuPDF errors; the caller is inside fz_try.
static void unclosed_state(fz_context *ctx, pdf_document *doc, pdf_obj *page, int *depth, int *in_text,
                           int *underflow) {
    depth_counter *volatile dc = NULL;
    *depth = 0;
    *in_text = 0;
    *underflow = 0;
    fz_try(ctx) {
        dc = pdf_new_processor(ctx, sizeof(depth_counter));
        dc->super.op_q = dc_q;
        dc->super.op_Q = dc_Q;
        dc->super.op_BT = dc_BT;
        dc->super.op_ET = dc_ET;
        dc->super.op_EOD = dc_EOD;
        pdf_process_contents(ctx, &dc->super, doc, pdf_dict_get_inheritable(ctx, page, PDF_NAME(Resources)),
                             pdf_dict_get(ctx, page, PDF_NAME(Contents)), NULL, NULL);
        pdf_close_processor(ctx, &dc->super);
        *depth = dc->final_depth;
        *in_text = dc->final_in_text;
        *underflow = dc->underflow;
    }
    fz_always(ctx) if (dc) pdf_drop_processor(ctx, (pdf_processor *)dc);
    fz_catch(ctx) fz_rethrow(ctx);
}

// Puts `xobj` in the page's XObject resources under a fresh name (`prefix` + a number), written to `name`.
// Throws on MuPDF errors; the caller is inside fz_try.
static void add_page_xobject(fz_context *ctx, pdf_document *dst, pdf_obj *target, pdf_obj *xobj, const char *prefix,
                             char *name, size_t cap) {
    pdf_obj *resources = pdf_dict_get(ctx, target, PDF_NAME(Resources));
    if (!resources) {
        pdf_obj *inherited = pdf_dict_get_inheritable(ctx, target, PDF_NAME(Resources));
        resources = inherited ? pdf_copy_dict(ctx, inherited) : pdf_new_dict(ctx, dst, 2);
        pdf_dict_put_drop(ctx, target, PDF_NAME(Resources), resources);
    }
    pdf_obj *xobjects = pdf_dict_get(ctx, resources, PDF_NAME(XObject));
    if (!xobjects) xobjects = pdf_dict_put_dict(ctx, resources, PDF_NAME(XObject), 4);
    for (int n = 1;; n++) {
        snprintf(name, cap, "%s%d", prefix, n);
        if (!pdf_dict_gets(ctx, xobjects, name)) break;
    }
    pdf_dict_puts(ctx, xobjects, name, xobj);
}

// Draws `ops` after the page's own content. That content is wrapped in q … Q so whatever state it leaves
// behind can't move what's drawn after it; first what it left open (a text object, unmatched q's) is
// closed, or one Q wouldn't be enough, and each Q it does with nothing saved gets a q of its own in front,
// so it can't undo the wrapper's. Throws on MuPDF errors; the caller is inside fz_try.
static void append_after_content(fz_context *ctx, pdf_document *dst, pdf_obj *target, fz_buffer *ops) {
    fz_buffer *volatile head = NULL;
    fz_buffer *volatile tail = NULL;
    pdf_obj *volatile head_ref = NULL;
    pdf_obj *volatile tail_ref = NULL;
    pdf_obj *volatile list = NULL;
    fz_try(ctx) {
        int depth = 0, in_text = 0, underflow = 0;
        fz_try(ctx) unclosed_state(ctx, dst, target, &depth, &in_text, &underflow);
        fz_catch(ctx) { depth = 0; in_text = 0; underflow = 0; }   // unreadable content: nothing to close
        if (underflow > 10000) underflow = 10000;   // a page of nothing but Q's: still a sane head
        head = fz_new_buffer(ctx, 2 * (size_t)(underflow + 1) + 1);
        for (int i = 0; i <= underflow; i++) fz_append_string(ctx, head, "q\n");
        tail = fz_new_buffer(ctx, 128);
        fz_append_string(ctx, tail, "\n");
        if (in_text) fz_append_string(ctx, tail, "ET\n");
        for (int i = 0; i < depth; i++) fz_append_string(ctx, tail, "Q\n");
        fz_append_string(ctx, tail, "Q\n");
        fz_append_buffer(ctx, tail, ops);
        head_ref = pdf_add_stream(ctx, dst, head, NULL, 0);
        tail_ref = pdf_add_stream(ctx, dst, tail, NULL, 0);
        list = pdf_new_array(ctx, dst, 4);
        pdf_array_push(ctx, list, head_ref);
        pdf_obj *contents = pdf_dict_get(ctx, target, PDF_NAME(Contents));
        if (pdf_is_array(ctx, contents)) {
            int n = pdf_array_len(ctx, contents);
            for (int i = 0; i < n; i++) pdf_array_push(ctx, list, pdf_array_get(ctx, contents, i));
        } else if (contents) {
            pdf_array_push(ctx, list, contents);
        }
        pdf_array_push(ctx, list, tail_ref);
        pdf_dict_put(ctx, target, PDF_NAME(Contents), list);
    }
    fz_always(ctx) {
        pdf_drop_obj(ctx, list);
        pdf_drop_obj(ctx, tail_ref);
        pdf_drop_obj(ctx, head_ref);
        fz_drop_buffer(ctx, tail);
        fz_drop_buffer(ctx, head);
    }
    fz_catch(ctx) fz_rethrow(ctx);
}

int smu_place_pdf(smu_doc *doc, int page, const char *stamp_path, const float *m, char *err, int errlen) {
    fz_context *ctx = doc->ctx;
    pdf_document *dst = doc->pdf;
    pdf_document *volatile src = NULL;
    pdf_graft_map *volatile map = NULL;
    fz_buffer *volatile content = NULL;
    fz_buffer *volatile ops = NULL;
    pdf_obj *volatile res = NULL;
    pdf_obj *volatile xobj = NULL;
    fz_try(ctx) {
        src = pdf_open_document(ctx, stamp_path);
        pdf_obj *stamp = pdf_lookup_page_obj(ctx, src, 0);
        fz_rect bbox = pdf_to_rect(ctx, pdf_dict_get_inheritable(ctx, stamp, PDF_NAME(MediaBox)));
        content = page_contents(ctx, stamp);
        map = pdf_new_graft_map(ctx, dst);
        res = pdf_graft_mapped_object(ctx, map, pdf_dict_get_inheritable(ctx, stamp, PDF_NAME(Resources)));
        xobj = pdf_new_xobject(ctx, dst, bbox, fz_identity, res, content);

        pdf_obj *target = pdf_lookup_page_obj(ctx, dst, page);
        char name[32];
        add_page_xobject(ctx, dst, target, xobj, "StitchStamp", name, sizeof(name));
        ops = fz_new_buffer(ctx, 64);
        fz_append_printf(ctx, ops, "q %g %g %g %g %g %g cm /%s Do Q\n", m[0], m[1], m[2], m[3], m[4], m[5], name);
        append_after_content(ctx, dst, target, ops);
    }
    fz_always(ctx) {
        pdf_drop_obj(ctx, xobj);
        pdf_drop_obj(ctx, res);
        fz_drop_buffer(ctx, ops);
        fz_drop_buffer(ctx, content);
        pdf_drop_graft_map(ctx, map);
        pdf_drop_document(ctx, src);
    }
    fz_catch(ctx) return caught(ctx, err, errlen);
    return SMU_OK;
}

// MARK: moving what's on a page

int smu_move_regions(smu_doc *doc, int page, const float *rects, const float *offsets, const int *flags, int count,
                     char *err, int errlen) {
    fz_context *ctx = doc->ctx;
    pdf_document *pdf = doc->pdf;
    pdf_page *volatile p = NULL;
    fz_buffer *volatile content = NULL;
    fz_buffer *volatile body = NULL;
    fz_buffer *volatile ops = NULL;
    pdf_obj *volatile snapshot = NULL;
    pdf_obj *volatile clips = NULL;
    pdf_obj *volatile cres = NULL;
    pdf_obj *volatile form = NULL;
    if (count <= 0) return SMU_OK;
    fz_try(ctx) {
        p = pdf_load_page(ctx, pdf, page);
        pdf_obj *target = p->obj;
        fz_rect box;
        fz_matrix ctm;
        pdf_page_obj_transform(ctx, target, &box, &ctm);
        fz_matrix inv = fz_invert_matrix(ctm);
        fz_rect media = pdf_to_rect(ctx, pdf_dict_get_inheritable(ctx, target, PDF_NAME(MediaBox)));
        if (fz_is_empty_rect(media)) media = box;

        // 1. The page as it is now, before anything is removed. Redaction gives the page new content and
        //    new resources and leaves the old objects alone, so this keeps drawing what was there.
        content = page_contents(ctx, target);
        snapshot = pdf_new_xobject(ctx, pdf, media, fz_identity,
                                   pdf_dict_get_inheritable(ctx, target, PDF_NAME(Resources)), content);

        // 2. One small form per region: the snapshot, clipped to the region by the form's BBox.
        clips = pdf_new_array(ctx, pdf, count);
        for (int i = 0; i < count; i++) {
            if (flags && (flags[i] & SMU_MOVE_DELETE)) {
                pdf_array_push(ctx, clips, PDF_NULL);
                continue;
            }
            fz_rect r = fz_make_rect(rects[i * 4], rects[i * 4 + 1], rects[i * 4 + 2], rects[i * 4 + 3]);
            cres = pdf_new_dict(ctx, pdf, 1);
            pdf_obj *xobjects = pdf_dict_put_dict(ctx, cres, PDF_NAME(XObject), 1);
            pdf_dict_puts(ctx, xobjects, "Page", snapshot);
            body = string_buffer(ctx, "/Page Do\n");
            form = pdf_new_xobject(ctx, pdf, fz_transform_rect(r, inv), fz_identity, cres, body);
            pdf_array_push(ctx, clips, form);
            pdf_drop_obj(ctx, form);
            form = NULL;
            pdf_drop_obj(ctx, cres);
            cres = NULL;
            fz_drop_buffer(ctx, body);
            body = NULL;
        }

        // 3. Remove text, image pixels and drawings under every region.
        for (int i = 0; i < count; i++) {
            pdf_annot *annot = pdf_create_annot(ctx, p, PDF_ANNOT_REDACT);
            pdf_set_annot_rect(ctx, annot, fz_make_rect(rects[i * 4], rects[i * 4 + 1], rects[i * 4 + 2], rects[i * 4 + 3]));
            pdf_drop_annot(ctx, annot);
        }
        pdf_redact_options opts;
        memset(&opts, 0, sizeof(opts));
        opts.black_boxes = 0;
        opts.image_method = PDF_REDACT_IMAGE_PIXELS;
        opts.line_art = PDF_REDACT_LINE_ART_REMOVE_IF_COVERED;
        opts.text = PDF_REDACT_TEXT_REMOVE;
        pdf_redact_page(ctx, pdf, p, &opts);

        // 4. Draw each region where it went.
        ops = fz_new_buffer(ctx, 256);
        for (int i = 0; i < count; i++) {
            pdf_obj *clip = pdf_array_get(ctx, clips, i);
            if (!pdf_is_indirect(ctx, clip)) continue;
            char name[32];
            add_page_xobject(ctx, pdf, target, clip, "StitchMove", name, sizeof(name));
            fz_point d = fz_transform_vector(fz_make_point(offsets[i * 2], offsets[i * 2 + 1]), inv);
            fz_append_printf(ctx, ops, "q 1 0 0 1 %g %g cm /%s Do Q\n", d.x, d.y, name);
        }
        if (fz_buffer_storage(ctx, ops, NULL) > 0) append_after_content(ctx, pdf, target, ops);
    }
    fz_always(ctx) {
        pdf_drop_obj(ctx, form);
        pdf_drop_obj(ctx, cres);
        pdf_drop_obj(ctx, clips);
        pdf_drop_obj(ctx, snapshot);
        fz_drop_buffer(ctx, ops);
        fz_drop_buffer(ctx, body);
        fz_drop_buffer(ctx, content);
        fz_drop_page(ctx, (fz_page *)p);
    }
    fz_catch(ctx) return caught(ctx, err, errlen);
    return SMU_OK;
}

// MARK: reordering, turning, dropping and duplicating pages

// Entries a field and its widget can share in one dictionary. When a duplicated page splits such a
// dictionary, these go to the new parent field and the rest stay with the widgets.
static const char *const field_keys[] = {"FT", "T", "TU", "TM", "Ff", "V", "DV", "Opt", "TI", "I", "MaxLen", "Lock", "SV", NULL};

// `widget` is on a page being duplicated and `copy` is its copy on the new page: both become widgets of
// the same field, so they show and take the same value. A widget that is its own field (it has /T) is split
// first: a new field takes the field entries and replaces the widget where the widget was listed.
// Throws on MuPDF errors; the caller is inside fz_try.
static void share_field(fz_context *ctx, pdf_document *pdf, pdf_obj *acroform, pdf_obj *widget, pdf_obj *copy) {
    pdf_obj *parent = pdf_dict_get(ctx, widget, PDF_NAME(Parent));
    if (!pdf_dict_get(ctx, widget, PDF_NAME(T))) {
        if (!pdf_is_dict(ctx, parent)) return;   // a widget outside any field: its copy is one too
        pdf_obj *kids = pdf_dict_get(ctx, parent, PDF_NAME(Kids));
        if (!pdf_is_array(ctx, kids)) kids = pdf_dict_put_array(ctx, parent, PDF_NAME(Kids), 2);
        int at = pdf_array_find(ctx, kids, widget);
        pdf_array_insert(ctx, kids, copy, at >= 0 ? at + 1 : pdf_array_len(ctx, kids));
        return;
    }
    pdf_obj *volatile field = pdf_add_new_dict(ctx, pdf, 8);
    fz_try(ctx) {
        for (int k = 0; field_keys[k]; k++) {
            pdf_obj *value = pdf_dict_gets(ctx, widget, field_keys[k]);
            if (value) pdf_dict_puts(ctx, field, field_keys[k], value);
            pdf_dict_dels(ctx, widget, field_keys[k]);
            pdf_dict_dels(ctx, copy, field_keys[k]);
        }
        pdf_obj *list;
        if (pdf_is_dict(ctx, parent)) {
            pdf_dict_put(ctx, field, PDF_NAME(Parent), parent);
            list = pdf_dict_get(ctx, parent, PDF_NAME(Kids));
        } else {
            list = pdf_dict_get(ctx, acroform, PDF_NAME(Fields));
        }
        int at = pdf_array_find(ctx, list, widget);
        if (at >= 0) pdf_array_put(ctx, list, at, field);
        pdf_obj *kids = pdf_dict_put_array(ctx, field, PDF_NAME(Kids), 2);
        pdf_array_push(ctx, kids, widget);
        pdf_array_push(ctx, kids, copy);
        pdf_dict_put(ctx, widget, PDF_NAME(Parent), field);
        pdf_dict_put(ctx, copy, PDF_NAME(Parent), field);
    }
    fz_always(ctx) pdf_drop_obj(ctx, field);
    fz_catch(ctx) fz_rethrow(ctx);
}

// Appends a copy of `page` to the page tree and returns its index. The copy is a new page object with its
// own annotations (pointing at it, popups and replies pointing at each other); content streams and
// resources stay shared. Throws on MuPDF errors; the caller is inside fz_try.
static int duplicate_page(fz_context *ctx, pdf_document *pdf, pdf_obj *acroform, pdf_obj *page) {
    pdf_obj *volatile dict = NULL;
    pdf_obj *volatile ref = NULL;
    pdf_obj *volatile annots = NULL;
    pdf_obj *volatile annot = NULL;
    fz_try(ctx) {
        pdf_flatten_inheritable_page_items(ctx, page);
        dict = pdf_deep_copy_obj(ctx, pdf_resolve_indirect(ctx, page));
        pdf_dict_del(ctx, dict, PDF_NAME(Annots));
        pdf_dict_del(ctx, dict, PDF_NAME(StructParents));   // the structure tree describes the original only
        ref = pdf_add_object(ctx, pdf, dict);

        pdf_obj *old = pdf_dict_get(ctx, page, PDF_NAME(Annots));
        int n = pdf_array_len(ctx, old);
        if (n > 0) {
            annots = pdf_new_array(ctx, pdf, n);
            for (int i = 0; i < n; i++) {
                annot = pdf_deep_copy_obj(ctx, pdf_resolve_indirect(ctx, pdf_array_get(ctx, old, i)));
                if (pdf_is_dict(ctx, annot)) {
                    pdf_dict_put(ctx, annot, PDF_NAME(P), ref);
                    pdf_dict_del(ctx, annot, PDF_NAME(StructParent));
                    pdf_array_push_drop(ctx, annots, pdf_add_object(ctx, pdf, annot));
                } else {
                    pdf_array_push(ctx, annots, PDF_NULL);   // keeps the copies at the originals' indexes
                }
                pdf_drop_obj(ctx, annot);
                annot = NULL;
            }
            for (int i = 0; i < n; i++) {
                pdf_obj *c = pdf_array_get(ctx, annots, i);
                if (!pdf_is_dict(ctx, c)) continue;
                int popup = pdf_name_eq(ctx, pdf_dict_get(ctx, c, PDF_NAME(Subtype)), PDF_NAME(Popup));
                pdf_obj *keys[3] = {PDF_NAME(Popup), PDF_NAME(IRT), popup ? PDF_NAME(Parent) : NULL};
                for (int k = 0; k < 3; k++) {
                    pdf_obj *target = keys[k] ? pdf_dict_get(ctx, c, keys[k]) : NULL;
                    if (!pdf_is_indirect(ctx, target)) continue;
                    int at = pdf_array_find(ctx, old, target);
                    if (at >= 0) pdf_dict_put(ctx, c, keys[k], pdf_array_get(ctx, annots, at));
                }
            }
            pdf_dict_put(ctx, ref, PDF_NAME(Annots), annots);
            for (int i = 0; i < n; i++) {
                pdf_obj *w = pdf_array_get(ctx, old, i);
                if (pdf_is_indirect(ctx, w) && pdf_name_eq(ctx, pdf_dict_get(ctx, w, PDF_NAME(Subtype)), PDF_NAME(Widget)))
                    share_field(ctx, pdf, acroform, w, pdf_array_get(ctx, annots, i));
            }
        }
        pdf_insert_page(ctx, pdf, -1, ref);
    }
    fz_always(ctx) {
        pdf_drop_obj(ctx, annot);
        pdf_drop_obj(ctx, annots);
        pdf_drop_obj(ctx, ref);
        pdf_drop_obj(ctx, dict);
    }
    fz_catch(ctx) fz_rethrow(ctx);
    return pdf_count_pages(ctx, pdf) - 1;
}

static int compare_ints(const void *a, const void *b) {
    int x = *(const int *)a, y = *(const int *)b;
    return (x > y) - (x < y);
}

static int has_num(const int *sorted, int count, int num) {
    return num > 0 && bsearch(&num, sorted, (size_t)count, sizeof(int), compare_ints) != NULL;
}

// 0 when `dest` (an explicit destination, a /D dictionary or a GoTo action) points at a page object that
// isn't one of `pages` (sorted object numbers); 1 when it points at a kept page or can't be told.
static int dest_is_kept(fz_context *ctx, pdf_obj *dest, const int *pages, int count) {
    if (pdf_is_dict(ctx, dest)) dest = pdf_dict_get(ctx, dest, PDF_NAME(D));
    pdf_obj *target = pdf_array_get(ctx, dest, 0);
    return !pdf_is_indirect(ctx, target) || has_num(pages, count, pdf_to_num(ctx, target));
}

// Sorted object numbers of annotations, for `prune_field`.
typedef struct {
    const int *nums;
    int count;
} num_set;

// Drops the widgets that were on a dropped page (`dropped`) and aren't on any page now (`kept`), and the
// fields that only had such widgets. Widgets that were never on a page (some form generators make them)
// stay. Returns 1 when `field` itself should go. Throws on MuPDF errors; the caller is inside fz_try.
static int prune_field(fz_context *ctx, pdf_obj *field, num_set dropped, num_set kept, int depth) {
    if (depth > 32) return 0;
    pdf_obj *kids = pdf_dict_get(ctx, field, PDF_NAME(Kids));
    int n = pdf_array_len(ctx, kids);
    if (n > 0) {
        for (int i = n - 1; i >= 0; i--)
            if (prune_field(ctx, pdf_array_get(ctx, kids, i), dropped, kept, depth + 1)) pdf_array_delete(ctx, kids, i);
        return pdf_array_len(ctx, kids) == 0;
    }
    if (!pdf_name_eq(ctx, pdf_dict_get(ctx, field, PDF_NAME(Subtype)), PDF_NAME(Widget))) return 0;
    int num = pdf_to_num(ctx, field);
    return has_num(dropped.nums, dropped.count, num) && !has_num(kept.nums, kept.count, num);
}

// Sorted object numbers of the annotations on the pages with these indexes. Free with fz_free.
// Throws on MuPDF errors; the caller is inside fz_try.
static int *page_annot_nums(fz_context *ctx, pdf_document *pdf, const int *indexes, int count, int *out_count) {
    int total = 0;
    for (int i = 0; i < count; i++)
        total += pdf_array_len(ctx, pdf_dict_get(ctx, pdf_lookup_page_obj(ctx, pdf, indexes[i]), PDF_NAME(Annots)));
    int *nums = fz_malloc_array(ctx, total > 0 ? total : 1, int);
    volatile int k = 0;
    fz_try(ctx) {
        for (int i = 0; i < count; i++) {
            pdf_obj *annots = pdf_dict_get(ctx, pdf_lookup_page_obj(ctx, pdf, indexes[i]), PDF_NAME(Annots));
            int n = pdf_array_len(ctx, annots);
            for (int j = 0; j < n && k < total; j++) nums[k++] = pdf_to_num(ctx, pdf_array_get(ctx, annots, j));
        }
    }
    fz_catch(ctx) {
        fz_free(ctx, nums);
        fz_rethrow(ctx);
    }
    qsort(nums, (size_t)k, sizeof(int), compare_ints);
    *out_count = k;
    return nums;
}

// pdf_rearrange_pages makes a new catalog with only /Pages, /Outlines, /StructTreeRoot, /OCProperties
// and named destinations. Puts back the old catalog's other entries (`old` is a copy of it), leaving out
// destinations that point at dropped pages, and /PageLabels unless the pages kept their order
// (`same_order`): labels are given by page index, so after a move or drop they'd name the wrong pages.
// `pages`: sorted object numbers of the pages now. Throws on MuPDF errors; the caller is inside fz_try.
static void restore_catalog(fz_context *ctx, pdf_document *pdf, pdf_obj *old, const int *pages, int count,
                            int same_order) {
    pdf_obj *root = pdf_dict_get(ctx, pdf_trailer(ctx, pdf), PDF_NAME(Root));
    pdf_obj *volatile dests = NULL;
    fz_try(ctx) {
        int n = pdf_dict_len(ctx, old);
        for (int i = 0; i < n; i++) {
            pdf_obj *key = pdf_dict_get_key(ctx, old, i);
            pdf_obj *val = pdf_dict_get_val(ctx, old, i);
            // MuPDF rebuilt these, or dropped them because they only pointed at dropped pages.
            if (pdf_name_eq(ctx, key, PDF_NAME(Pages)) || pdf_name_eq(ctx, key, PDF_NAME(Outlines)) ||
                pdf_name_eq(ctx, key, PDF_NAME(StructTreeRoot)) || pdf_name_eq(ctx, key, PDF_NAME(OCProperties)) ||
                pdf_name_eq(ctx, key, PDF_NAME(Type)))
                continue;
            if (pdf_name_eq(ctx, key, PDF_NAME(Names))) {
                // The new /Names holds only the kept /Dests; the other name trees (files, scripts, …) go back.
                pdf_obj *names = pdf_dict_get(ctx, root, PDF_NAME(Names));
                if (!names) {
                    pdf_dict_put(ctx, root, key, val);
                    continue;
                }
                int m = pdf_dict_len(ctx, val);
                for (int j = 0; j < m; j++) {
                    pdf_obj *tree = pdf_dict_get_key(ctx, val, j);
                    if (!pdf_name_eq(ctx, tree, PDF_NAME(Dests)) && !pdf_dict_get(ctx, names, tree))
                        pdf_dict_put(ctx, names, tree, pdf_dict_get_val(ctx, val, j));
                }
                continue;
            }
            if (pdf_dict_get(ctx, root, key)) continue;
            if (pdf_name_eq(ctx, key, PDF_NAME(PageLabels)) && !same_order) continue;
            if (!strcmp(pdf_to_name(ctx, key), "OpenAction") && !dest_is_kept(ctx, val, pages, count)) continue;
            if (pdf_name_eq(ctx, key, PDF_NAME(Dests))) {
                // Old-style named destinations (a plain dictionary), which MuPDF doesn't look at.
                int m = pdf_dict_len(ctx, val);
                dests = pdf_new_dict(ctx, pdf, m > 0 ? m : 1);
                for (int j = 0; j < m; j++) {
                    pdf_obj *dest = pdf_dict_get_val(ctx, val, j);
                    if (dest_is_kept(ctx, dest, pages, count)) pdf_dict_put(ctx, dests, pdf_dict_get_key(ctx, val, j), dest);
                }
                pdf_dict_put(ctx, root, key, dests);
                pdf_drop_obj(ctx, dests);
                dests = NULL;
                continue;
            }
            pdf_dict_put(ctx, root, key, val);
        }
    }
    fz_always(ctx) pdf_drop_obj(ctx, dests);
    fz_catch(ctx) fz_rethrow(ctx);
}

int smu_apply_plan(smu_doc *doc, const int *sources, const int *turns, int count, char *err, int errlen) {
    fz_context *ctx = doc->ctx;
    pdf_document *pdf = doc->pdf;
    int *volatile list = NULL;     // page indexes for pdf_rearrange_pages
    int *volatile used = NULL;     // original pages already listed once
    int *volatile before = NULL;   // object numbers of the original pages
    int *volatile after = NULL;    // object numbers of the pages now, sorted
    int *volatile annots = NULL;   // object numbers of every annotation on the pages now, sorted
    int *volatile gone = NULL;     // dropped original pages' indexes, then their annotations' object numbers
    pdf_obj *volatile catalog = NULL;
    pdf_obj *volatile husk = NULL;
    fz_try(ctx) {
        int pages = pdf_count_pages(ctx, pdf);
        if (count <= 0) fz_throw(ctx, FZ_ERROR_ARGUMENT, "A PDF needs at least one page");
        for (int i = 0; i < count; i++) {
            if (sources[i] < 0 || sources[i] >= pages) fz_throw(ctx, FZ_ERROR_ARGUMENT, "There's no page %d", sources[i] + 1);
            if (turns[i] % 90 != 0) fz_throw(ctx, FZ_ERROR_ARGUMENT, "Pages turn in quarter turns");
        }
        list = fz_malloc_array(ctx, count, int);
        used = fz_calloc(ctx, (size_t)pages, sizeof(int));
        before = fz_malloc_array(ctx, pages, int);
        for (int p = 0; p < pages; p++) before[p] = pdf_to_num(ctx, pdf_lookup_page_obj(ctx, pdf, p));
        pdf_obj *root = pdf_dict_get(ctx, pdf_trailer(ctx, pdf), PDF_NAME(Root));
        catalog = pdf_copy_dict(ctx, root);
        pdf_obj *acroform = pdf_dict_get(ctx, catalog, PDF_NAME(AcroForm));

        // 1. A page listed again becomes a new page object at the end of the tree, so each copy can be
        //    turned on its own and has its own annotations (pdf_rearrange_pages would list the same object).
        for (int i = 0; i < count; i++) {
            if (used[sources[i]]) {
                list[i] = duplicate_page(ctx, pdf, acroform, pdf_lookup_page_obj(ctx, pdf, sources[i]));
            } else {
                list[i] = sources[i];
                used[sources[i]] = 1;
            }
        }
        // The annotations of the pages that are dropped, before pdf_rearrange_pages forgets those pages.
        int gone_pages = 0;
        gone = fz_malloc_array(ctx, pages, int);
        for (int p = 0; p < pages; p++)
            if (!used[p]) gone[gone_pages++] = p;
        int gone_count = 0;
        int *gone_annots = page_annot_nums(ctx, pdf, gone, gone_pages, &gone_count);
        fz_free(ctx, gone);
        gone = gone_annots;
        int same_order = count == pages;
        for (int i = 0; i < count && same_order; i++) same_order = sources[i] == i;

        // Every annotation names its page: pdf_rearrange_pages drops widgets without /P from their fields.
        for (int i = 0; i < count; i++) {
            pdf_obj *page = pdf_lookup_page_obj(ctx, pdf, list[i]);
            pdf_obj *page_annots = pdf_dict_get(ctx, page, PDF_NAME(Annots));
            int n = pdf_array_len(ctx, page_annots);
            for (int j = 0; j < n; j++) {
                pdf_obj *a = pdf_array_get(ctx, page_annots, j);
                if (pdf_is_dict(ctx, a) && !pdf_dict_get(ctx, a, PDF_NAME(P))) pdf_dict_put(ctx, a, PDF_NAME(P), page);
            }
        }

        // 2. The new page tree. Outlines, named destinations and links to dropped pages go.
        pdf_rearrange_pages(ctx, pdf, count, list, PDF_CLEAN_STRUCTURE_KEEP);

        after = fz_malloc_array(ctx, count, int);
        for (int i = 0; i < count; i++) {
            after[i] = pdf_to_num(ctx, pdf_lookup_page_obj(ctx, pdf, i));
            list[i] = i;   // done with the rearrange list: now it numbers the new pages
        }
        qsort(after, (size_t)count, sizeof(int), compare_ints);
        int annot_count = 0;
        annots = page_annot_nums(ctx, pdf, list, count, &annot_count);

        // 3. The rest of the old catalog: the form, metadata, … (and page labels if the order is unchanged).
        restore_catalog(ctx, pdf, catalog, after, count, same_order);

        // 4. Nothing that's left may reach a dropped page: the form loses that page's widgets, and each dropped page
        //    object is emptied, so whatever still points at it (a structure tree, an article thread) can't
        //    keep its content in the file.
        pdf_obj *form_fields = pdf_dict_getp(ctx, pdf_trailer(ctx, pdf), "Root/AcroForm/Fields");
        for (int i = pdf_array_len(ctx, form_fields) - 1; i >= 0; i--)
            if (prune_field(ctx, pdf_array_get(ctx, form_fields, i), (num_set){gone, gone_count},
                            (num_set){annots, annot_count}, 0))
                pdf_array_delete(ctx, form_fields, i);
        for (int p = 0; p < pages; p++) {
            if (before[p] <= 0 || has_num(after, count, before[p])) continue;
            husk = pdf_new_dict(ctx, pdf, 1);
            pdf_update_object(ctx, pdf, before[p], husk);
            pdf_drop_obj(ctx, husk);
            husk = NULL;
        }

        // 5. Turns, on top of each page's own /Rotate.
        for (int i = 0; i < count; i++) {
            if (turns[i] == 0) continue;
            pdf_obj *page = pdf_lookup_page_obj(ctx, pdf, i);
            int rotate = pdf_dict_get_inheritable_int(ctx, page, PDF_NAME(Rotate)) + turns[i];
            rotate = ((rotate % 360) + 360) % 360;
            pdf_dict_put_int(ctx, page, PDF_NAME(Rotate), (rotate + 45) / 90 * 90 % 360);
        }
    }
    fz_always(ctx) {
        pdf_drop_obj(ctx, husk);
        pdf_drop_obj(ctx, catalog);
        fz_free(ctx, gone);
        fz_free(ctx, annots);
        fz_free(ctx, after);
        fz_free(ctx, before);
        fz_free(ctx, used);
        fz_free(ctx, list);
    }
    fz_catch(ctx) return caught(ctx, err, errlen);
    return SMU_OK;
}

// MARK: forms

static int is_on(fz_context *ctx, pdf_obj *widget) {
    const char *as = pdf_dict_get_name(ctx, widget, PDF_NAME(AS));
    return as && *as && strcmp(as, "Off") != 0;
}

int smu_list_fields(smu_doc *doc, smu_field **fields, int *count, char *err, int errlen) {
    fz_context *ctx = doc->ctx;
    smu_field *volatile items = NULL;
    volatile int n = 0;
    volatile int cap = 0;
    pdf_page *volatile p = NULL;
    char *volatile name = NULL;
    *fields = NULL;
    *count = 0;
    fz_try(ctx) {
        int pages = pdf_count_pages(ctx, doc->pdf);
        for (int i = 0; i < pages; i++) {
            p = pdf_load_page(ctx, doc->pdf, i);
            for (pdf_annot *w = pdf_first_widget(ctx, p); w; w = pdf_next_widget(ctx, w)) {
                if (n == cap) {
                    int grown_cap = cap ? cap * 2 : 32;
                    smu_field *grown = realloc(items, (size_t)grown_cap * sizeof(smu_field));
                    if (!grown) fz_throw(ctx, FZ_ERROR_SYSTEM, "Out of memory");
                    items = grown;
                    cap = grown_cap;
                }
                smu_field *f = &items[n];
                memset(f, 0, sizeof(*f));
                pdf_obj *obj = pdf_annot_obj(ctx, w);
                name = pdf_load_field_name(ctx, obj);
                copy_str(f->name, sizeof(f->name), name);
                fz_free(ctx, name);
                name = NULL;
                f->type = (int32_t)pdf_widget_type(ctx, w);
                f->page = i;
                fz_rect r = pdf_bound_widget(ctx, w);
                f->x0 = r.x0; f->y0 = r.y0; f->x1 = r.x1; f->y1 = r.y1;
                copy_str(f->value, sizeof(f->value), pdf_field_value(ctx, obj));
                if (f->type == SMU_FIELD_CHECKBOX || f->type == SMU_FIELD_RADIO) {
                    copy_str(f->on_state, sizeof(f->on_state), pdf_to_name(ctx, pdf_button_field_on_state(ctx, obj)));
                    if (!is_on(ctx, obj)) copy_str(f->value, sizeof(f->value), "Off");
                }
                n++;
            }
            fz_drop_page(ctx, (fz_page *)p);
            p = NULL;
        }
    }
    fz_always(ctx) {
        fz_free(ctx, name);
        fz_drop_page(ctx, (fz_page *)p);
    }
    fz_catch(ctx) {
        free(items);
        return caught(ctx, err, errlen);
    }
    *fields = items;
    *count = n;
    return SMU_OK;
}

int smu_set_field(smu_doc *doc, const char *name, const char *value, char *err, int errlen) {
    fz_context *ctx = doc->ctx;
    pdf_page *volatile p = NULL;
    char *volatile field_name = NULL;
    volatile int found = 0;
    fz_try(ctx) {
        int pages = pdf_count_pages(ctx, doc->pdf);
        for (int i = 0; i < pages; i++) {
            p = pdf_load_page(ctx, doc->pdf, i);
            int touched = 0;
            for (pdf_annot *w = pdf_first_widget(ctx, p); w; w = pdf_next_widget(ctx, w)) {
                pdf_obj *obj = pdf_annot_obj(ctx, w);
                field_name = pdf_load_field_name(ctx, obj);
                int match = field_name && strcmp(field_name, name) == 0;
                fz_free(ctx, field_name);
                field_name = NULL;
                if (!match) continue;
                found = 1;
                touched = 1;
                switch (pdf_widget_type(ctx, w)) {
                case PDF_WIDGET_TYPE_TEXT:
                    pdf_set_text_field_value(ctx, w, value);
                    break;
                case PDF_WIDGET_TYPE_COMBOBOX:
                case PDF_WIDGET_TYPE_LISTBOX:
                    pdf_set_choice_field_value(ctx, w, value);
                    break;
                case PDF_WIDGET_TYPE_CHECKBOX:
                case PDF_WIDGET_TYPE_RADIOBUTTON: {
                    const char *on = pdf_to_name(ctx, pdf_button_field_on_state(ctx, obj));
                    int want = strcmp(value, "Off") != 0;
                    if (pdf_widget_type(ctx, w) == PDF_WIDGET_TYPE_RADIOBUTTON) want = want && strcmp(value, on) == 0;
                    if (want != is_on(ctx, obj)) pdf_toggle_widget(ctx, w);
                    break;
                }
                default:
                    break;
                }
            }
            if (touched) pdf_update_page(ctx, p);
            fz_drop_page(ctx, (fz_page *)p);
            p = NULL;
        }
    }
    fz_always(ctx) {
        fz_free(ctx, field_name);
        fz_drop_page(ctx, (fz_page *)p);
    }
    fz_catch(ctx) return caught(ctx, err, errlen);
    if (!found) {
        set_err(err, errlen, "No form field with that name");
        return SMU_NOT_FOUND;
    }
    return SMU_OK;
}

int smu_doc_flags(smu_doc *doc) {
    fz_context *ctx = doc->ctx;
    volatile int flags = 0;
    pdf_page *volatile p = NULL;
    fz_try(ctx) {
        if (pdf_dict_getp(ctx, pdf_trailer(ctx, doc->pdf), "Root/AcroForm/XFA")) flags |= SMU_DOC_HAS_XFA;
        if (pdf_count_signatures(ctx, doc->pdf) > 0) {
            int pages = pdf_count_pages(ctx, doc->pdf);
            for (int i = 0; i < pages && !(flags & SMU_DOC_DIGITALLY_SIGNED); i++) {
                p = pdf_load_page(ctx, doc->pdf, i);
                for (pdf_annot *w = pdf_first_widget(ctx, p); w; w = pdf_next_widget(ctx, w)) {
                    if (pdf_widget_type(ctx, w) == PDF_WIDGET_TYPE_SIGNATURE && pdf_widget_is_signed(ctx, w)) {
                        flags |= SMU_DOC_DIGITALLY_SIGNED;
                        break;
                    }
                }
                fz_drop_page(ctx, (fz_page *)p);
                p = NULL;
            }
        }
    }
    fz_always(ctx) fz_drop_page(ctx, (fz_page *)p);
    fz_catch(ctx) {}
    return flags;
}

int smu_bake(smu_doc *doc, char *err, int errlen) {
    fz_context *ctx = doc->ctx;
    fz_try(ctx) pdf_bake_document(ctx, doc->pdf, 1, 1);
    fz_catch(ctx) return caught(ctx, err, errlen);
    return SMU_OK;
}
