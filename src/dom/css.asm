; src/dom/css.asm - Pure x86-64 CSS4 Parser, Cascade, Colors & Style Engine (v0.7.0)
; Zero libc, zero external libraries.

%include "syscall.inc"
%include "abi.inc"

extern dom_get_attr, dom_tag_from_name, data_uri_decode
extern dom_get_shadow_root, dom_get_shadow_host
extern mem_alloc_pages, mem_free_pages
extern arena_strdup, arena_alloc, arena_alloc_unaligned, mem_copy, mem_zero
extern str_casecmp, str_eq, str_eq_ci, str_find_substr_ci, dec_to_i64, hex_to_u64

; Reserved slot in DomDoc (bytes 152..255, after DOC_SHADOW_MAP_PTR/DOC_SHADOW_HOST_PTR)
%define DOC_EXT_CSS_COUNT   152

; CssRule struct (96 bytes each, stored in DOC_CSS_RULES_PTR, up to DOM_MAX_CSS_RULES=16384)
%define RULE_SEL_PTR        0       ; qword
%define RULE_SEL_LEN        8       ; dword
%define RULE_SPEC           12      ; dword: (layer<<24)|(id<<16)|(cls<<8)|tag
%define RULE_DECL_PTR       16      ; qword
%define RULE_DECL_LEN       24      ; dword
%define RULE_ORDER          28      ; dword
%define RULE_PSEUDO         32      ; dword: bit0..1=0/1(::before)/2(::after), bit2=4(implied desc)
%define RULE_CLS_MASK       40      ; qword: 64-bit bloom mask of rightmost compound classes
%define RULE_TAG_REQ        48      ; dword: required rightmost TAG_ID (0=any)
%define RULE_FLAGS          52      ; dword: RFLAG_*
%define RULE_SIZE           96

%define RFLAG_HAS_IMP       0x01
%define RFLAG_REQ_ID        0x02

; Dynamic mmap-backed CssExt arena (CE_* and CE_SIZE=320 come from include/abi.inc!)
%define CSS_EXT_MAX_NODES   32768
%define CSS_EXT_BYTES       (CSS_EXT_MAX_NODES * CE_SIZE)

; CE_POS_MASK bits (matching src/render/layout.asm)
%define CEPM_TOP            0x00000001
%define CEPM_LEFT           0x00000002
%define CEPM_RIGHT          0x00000004
%define CEPM_BOTTOM         0x00000008
%define CEPM_MARGIN_AUTO    0x00000010
%define CEPM_HEIGHT_ZERO    0x00000020
%define CEPM_VIS_HIDDEN     0x00000040
%define CEPM_LIST_NONE      0x00000080
%define CEPM_BG_FIXED       0x00000100
%define CEPM_BG_NOREPEAT    0x00000200
%define CEPM_BEF_BOX        0x00000400
%define CEPM_AFT_BOX        0x00000800
%define CEPM_WS_PRE         0x00001000
%define CEPM_WS_NOWRAP      0x00002000
%define CEPM_WIDTH_ZERO     0x00004000
%define CEPM_MT_SET         0x00008000
%define CEPM_MB_SET         0x00010000
%define CEPM_PT_SET         0x00020000
%define CEPM_PB_SET         0x00040000
%define CEPM_PL_SET         0x00080000
%define CEPM_PR_SET         0x00100000
%define CEPM_LH_SET         0x00200000
%define CEPM_FS_SET         0x00400000
%define CEPM_LEFT_PCT       0x00800000
%define CEPM_TOP_PCT        0x01000000
%define CEPM_SHADOW_INSET   0x02000000
%define CEPM_HAS_MASK       0x04000000
%define CEPM_SERIF          0x08000000
%define CEPM_BASIS_ZERO     0x10000000
%define CEPM_ROTATED        0x20000000
%define CEPM_ALIGN_START    0x40000000

; Dynamic mmap-backed CSS Custom Properties (--var: val), 4096 entries * 256 bytes = 1 MB virtual
%define CSS_MAX_VARS        8192
%define CSS_VAR_BUCKETS     1024
%define CVAR_NAME_LEN       0       ; dword
%define CVAR_VAL_LEN        4       ; dword
%define CVAR_NODE_IDX       8       ; dword (-1=global, >=0=scoped node)
%define CVAR_BUCKET         12      ; dword (0..1023)
%define CVAR_PREV           16      ; dword (previous entry idx in bucket, -1=end)
%define CVAR_NAME           20      ; 60 bytes
%define CVAR_VAL            80      ; 176 bytes
%define CVAR_SIZE           256
%define CSS_VARS_BYTES      (CSS_MAX_VARS * CVAR_SIZE)

; CSS Cascade 5 @layer table & @import table
%define CSS_MAX_LAYERS      64
%define CSS_LAYER_UNLAYERED 127
%define CSS_MAX_IMPORTS     16
%define CSS_IMPORT_STRIDE   512

section .bss
align 8
g_css_ext_ptr:      resq 1
g_css_vars_ptr:     resq 1
g_css_var_count:    resd 1
g_css_var_inited:   resd 1
g_css_var_buckets:  resd CSS_VAR_BUCKETS
g_css_parse_depth:  resd 1
g_css_nest_depth:   resd 1
g_css_sel_depth:    resd 1
g_css_math_depth:   resd 1
g_css_sup_depth:    resd 1
g_css_mix_depth:    resd 1
g_css_has_budget:   resd 1
g_css_cur_node:     resd 1
g_css_cur_node_ptr: resq 1
g_css_cur_ext:      resq 1
g_css_cur_parent:   resq 1
g_css_cur_pext:     resq 1
g_css_rule_start:   resd 1
g_css_shadow_host:  resd 1
g_css_vp_width:     resd 1
g_css_vp_height:    resd 1
g_css_root_font_px: resd 1
g_css_keyframes:    resd 1
g_cur_layer:        resd 1
g_layer_count:      resd 1
g_ext_layer_count:  resd 1
g_layer_lens:       resd CSS_MAX_LAYERS
g_layer_names:      resb (CSS_MAX_LAYERS * 64)
g_import_count:     resd 1
g_ext_import_count: resd 1
g_import_lens:      resd CSS_MAX_IMPORTS
g_import_urls:      resb (CSS_MAX_IMPORTS * CSS_IMPORT_STRIDE)
g_fontface_url_len: resd 1
g_fontface_url:     resb 512
g_grid_area_cnt:    resd 1
alignb 8
g_grid_areas:       resb (64 * 24)      ; (dword node_idx, dword pad, qword ptr, qword len)
g_content_esc_pos:  resd 1
g_content_esc_buf:  resb 4096           ; decoded UTF-8 strings for CSS content:"\xxxx" escapes
g_mask_url_pos:     resd 1
g_mask_url_pool:    resb 65536          ; persistent pool for var()-expanded mask-image URLs

section .rodata

; IEEE-754 double constants for HSL, Oklab, Oklch, color-mix, sRGB gamma
align 8
f64_zero:           dq 0.0
f64_half:           dq 0.5
f64_one:            dq 1.0
f64_two:            dq 2.0
f64_three:          dq 3.0
f64_six:            dq 6.0
f64_ten:            dq 10.0
f64_sixty:          dq 60.0
f64_ninety:         dq 90.0
f64_hundred:        dq 100.0
f64_180:            dq 180.0
f64_255:            dq 255.0
f64_360:            dq 360.0
f64_0_004:          dq 0.004
f64_2_55:           dq 2.55
f64_deg_to_rad:     dq 0.017453292519943295
f64_rad_to_deg:     dq 57.29577951308232
f64_grad_to_deg:    dq 0.9
f64_srgb_thresh:    dq 0.0031308
f64_srgb_12_92:     dq 12.92
f64_srgb_1_055:     dq 1.055
f64_srgb_0_055:     dq 0.055
f64_srgb_inv_gam:   dq 0.4166666666666667      ; 1 / 2.4
f64_srgb_gam:       dq 2.4
f64_srgb_lin_th:    dq 0.04045
f64_cbrt_exp:       dq 0.3333333333333333
; Oklab -> LMS' matrix
f64_ok_la:          dq 0.3963377774
f64_ok_lb:          dq 0.2158037573
f64_ok_ma:          dq -0.1055613458
f64_ok_mb:          dq -0.0638541728
f64_ok_sa:          dq -0.0894841775
f64_ok_sb:          dq -1.2914855480
; LMS -> linear sRGB matrix
f64_lms_rl:         dq 4.0767416621
f64_lms_rm:         dq -3.3077115913
f64_lms_rs:         dq 0.2309699292
f64_lms_gl:         dq -1.2684380046
f64_lms_gm:         dq 2.6097574011
f64_lms_gs:         dq -0.3413193965
f64_lms_bl:         dq -0.0041960863
f64_lms_bm:         dq -0.7034186147
f64_lms_bs:         dq 1.7076147010
; Linear sRGB -> LMS matrix (for color-mix in oklch/oklab)
f64_rgb_lr:         dq 0.4122214708
f64_rgb_lg:         dq 0.5363325363
f64_rgb_lb:         dq 0.0514459929
f64_rgb_mr:         dq 0.2119034982
f64_rgb_mg:         dq 0.6806995451
f64_rgb_mb:         dq 0.1073969566
f64_rgb_sr:         dq 0.0883024619
f64_rgb_sg:         dq 0.2817188376
f64_rgb_sb:         dq 0.6299787005
; LMS' -> Oklab matrix
f64_lms_Ll:         dq 0.2104542553
f64_lms_Lm:         dq 0.7936177850
f64_lms_Ls:         dq -0.0040720468
f64_lms_al:         dq 1.9779984951
f64_lms_am:         dq -2.4285922050
f64_lms_as:         dq 0.4505937099
f64_lms_bl2:        dq 0.0259040371
f64_lms_bm2:        dq 0.7827717662
f64_lms_bs2:        dq -0.8086757660
align 16
f64_abs_mask:       dq 0x7FFFFFFFFFFFFFFF, 0x7FFFFFFFFFFFFFFF

; Attribute names
cs_attr_style:      db "style", 0
cs_attr_bgcolor:    db "bgcolor", 0
cs_attr_align:      db "align", 0
cs_attr_type:       db "type", 0
cs_attr_hidden:     db "hidden", 0
cs_attr_open:       db "open", 0
cs_attr_checked:    db "checked", 0
cs_attr_disabled:   db "disabled", 0
cs_attr_id:         db "id", 0
cs_attr_class:      db "class", 0
cs_val_hidden:      db "hidden", 0
cs_val_submit:      db "submit", 0
cs_val_button:      db "button", 0
cs_attr_rel:        db "rel", 0
cs_attr_href:       db "href", 0
cs_stylesheet:      db "stylesheet", 0
cs_data_css:        db "data:text/css", 0

; CSS property names
cp_color:           db "color", 0
cp_bg:              db "background", 0
cp_bg_color:        db "background-color", 0
cp_bg_image:        db "background-image", 0
cp_bg_pos:          db "background-position", 0
cp_bg_repeat:       db "background-repeat", 0
cp_bg_attach:       db "background-attachment", 0
cp_display:         db "display", 0
cp_margin:          db "margin", 0
cp_m_top:           db "margin-top", 0
cp_m_bot:           db "margin-bottom", 0
cp_m_left:          db "margin-left", 0
cp_m_right:         db "margin-right", 0
cp_m_inline:        db "margin-inline", 0
cp_m_inline_s:      db "margin-inline-start", 0
cp_m_inline_e:      db "margin-inline-end", 0
cp_m_block:         db "margin-block", 0
cp_m_block_s:       db "margin-block-start", 0
cp_m_block_e:       db "margin-block-end", 0
cp_padding:         db "padding", 0
cp_p_top:           db "padding-top", 0
cp_p_bot:           db "padding-bottom", 0
cp_p_left:          db "padding-left", 0
cp_p_right:         db "padding-right", 0
cp_p_inline:        db "padding-inline", 0
cp_p_inline_s:      db "padding-inline-start", 0
cp_p_inline_e:      db "padding-inline-end", 0
cp_p_block:         db "padding-block", 0
cp_p_block_s:       db "padding-block-start", 0
cp_p_block_e:       db "padding-block-end", 0
cp_font:            db "font", 0
cp_font_size:       db "font-size", 0
cp_line_height:     db "line-height", 0
cp_font_weight:     db "font-weight", 0
cp_font_style:      db "font-style", 0
cp_font_family:     db "font-family", 0
cp_text_align:      db "text-align", 0
cp_text_dec:        db "text-decoration", 0
cp_text_dec_line:   db "text-decoration-line", 0
cp_text_transform:  db "text-transform", 0
cp_text_overflow:   db "text-overflow", 0
cp_letter_spacing:  db "letter-spacing", 0
cp_border:          db "border", 0
cp_border_top:      db "border-top", 0
cp_border_right:    db "border-right", 0
cp_border_bot:      db "border-bottom", 0
cp_border_left:     db "border-left", 0
cp_border_col:      db "border-color", 0
cp_border_tc:       db "border-top-color", 0
cp_border_rc:       db "border-right-color", 0
cp_border_bc:       db "border-bottom-color", 0
cp_border_lc:       db "border-left-color", 0
cp_border_style:    db "border-style", 0
cp_border_ts:       db "border-top-style", 0
cp_border_rs:       db "border-right-style", 0
cp_border_bs:       db "border-bottom-style", 0
cp_border_ls:       db "border-left-style", 0
cp_border_tw:       db "border-top-width", 0
cp_border_rw:       db "border-right-width", 0
cp_border_bw:       db "border-bottom-width", 0
cp_border_lw:       db "border-left-width", 0
cp_border_rad:      db "border-radius", 0
cp_border_tl_rad:   db "border-top-left-radius", 0
cp_border_tr_rad:   db "border-top-right-radius", 0
cp_border_bl_rad:   db "border-bottom-left-radius", 0
cp_border_br_rad:   db "border-bottom-right-radius", 0
cv_round:           db "round", 0
cp_flex_dir:        db "flex-direction", 0
cp_flex_flow:       db "flex-flow", 0
cp_mask:            db "mask", 0
cp_mask_image:      db "mask-image", 0
cp_webkit_mask:     db "-webkit-mask", 0
cp_webkit_mask_img: db "-webkit-mask-image", 0
cp_just_cont:       db "justify-content", 0
cp_align_items:     db "align-items", 0
cp_align_self:      db "align-self", 0
cp_flex_wrap:       db "flex-wrap", 0
cp_flex_grow:       db "flex-grow", 0
cp_flex_shrink:     db "flex-shrink", 0
cp_flex_basis:      db "flex-basis", 0
cp_flex:            db "flex", 0
cp_order:           db "order", 0
cp_gap:             db "gap", 0
cp_col_gap:         db "column-gap", 0
cp_row_gap:         db "row-gap", 0
cp_grid_cols:       db "grid-template-columns", 0
cp_grid_template:   db "grid-template", 0
cp_grid_areas:      db "grid-template-areas", 0
cp_grid_area:       db "grid-area", 0
cp_grid_col:        db "grid-column", 0
cp_grid_row:        db "grid-row", 0
cp_position:        db "position", 0
cp_top:             db "top", 0
cp_left:            db "left", 0
cp_right:           db "right", 0
cp_bottom:          db "bottom", 0
cp_inset:           db "inset", 0
cp_inset_inline:    db "inset-inline", 0
cp_inset_block:     db "inset-block", 0
cp_inset_block_start:db "inset-block-start", 0
cp_inset_block_end: db "inset-block-end", 0
cp_inset_inline_start:db "inset-inline-start", 0
cp_inset_inline_end:db "inset-inline-end", 0
cp_width:           db "width", 0
cp_inline_size:     db "inline-size", 0
cp_min_width:       db "min-width", 0
cp_max_width:       db "max-width", 0
cp_height:          db "height", 0
cp_block_size:      db "block-size", 0
cp_min_height:      db "min-height", 0
cp_aspect_ratio:    db "aspect-ratio", 0
cp_max_height:      db "max-height", 0
cp_overflow:        db "overflow", 0
cp_overflow_x:      db "overflow-x", 0
cp_overflow_y:      db "overflow-y", 0
cp_visibility:      db "visibility", 0
cp_white_space:     db "white-space", 0
cp_list_style:      db "list-style", 0
cp_list_style_type: db "list-style-type", 0
cp_border_w:        db "border-width", 0
cp_z_index:         db "z-index", 0
cp_opacity:         db "opacity", 0
cp_box_shadow:      db "box-shadow", 0
cp_box_sizing:      db "box-sizing", 0
cp_transform:       db "transform", 0
cp_float:           db "float", 0
cp_clear:           db "clear", 0
cp_content:         db "content", 0
cp_clip:            db "clip", 0
cp_clip_path:       db "clip-path", 0

; CSS3/CSS4 keywords, functions & at-rules
cv_border_box:      db "border-box", 0
cv_content_box:     db "content-box", 0
cv_both:            db "both", 0
cv_calc_lp:         db "calc(", 0
cv_min_lp:          db "min(", 0
cv_max_lp:          db "max(", 0
cv_clamp_lp:        db "clamp(", 0
cv_mod_lp:          db "mod(", 0
cv_minmax_lp:       db "minmax(", 0
cv_var_lp:          db "var(", 0
cv_translate_lp:    db "translate(", 0
cv_translate3d_lp:  db "translate3d(", 0
cv_translatex_lp:   db "translatex(", 0
cv_translatey_lp:   db "translatey(", 0
cv_scale_lp:        db "scale(", 0
cv_scalex_lp:       db "scalex(", 0
cv_scaley_lp:       db "scaley(", 0
cv_rotate_lp:       db "rotate(", 0
cv_unset:           db "unset", 0
cv_serif:           db "serif", 0
cv_georgia:         db "georgia", 0
cv_times:           db "times", 0
cv_garamond:        db "garamond", 0
cv_display_font:    db "display", 0
cv_wrap_reverse:    db "wrap-reverse", 0
cv_lin_grad_lp:     db "linear-gradient(", 0
cv_rad_grad_lp:     db "radial-gradient(", 0
cv_rep_lin_grad_lp: db "repeating-linear-gradient(", 0
cv_rep_rad_grad_lp: db "repeating-radial-gradient(", 0
cv_rect_lp:         db "rect(", 0
cv_inset_lp:        db "inset(", 0
cv_at_media:        db "@media", 0
cv_at_layer:        db "@layer", 0
cv_at_supports:     db "@supports", 0
cv_at_container:    db "@container", 0
cv_at_scope:        db "@scope", 0
cv_at_import:       db "@import", 0
cv_at_fontface:     db "@font-face", 0
cv_at_keyframes:    db "@keyframes", 0
cv_max_width_c:     db "max-width", 0
cv_min_width_c:     db "min-width", 0
cv_max_height_c:    db "max-height", 0
cv_min_height_c:    db "min-height", 0
cv_prefers_cs:      db "prefers-color-scheme", 0
cv_prefers_rm:      db "prefers-reduced-motion", 0
cv_orientation:     db "orientation", 0
cv_landscape:       db "landscape", 0
cv_portrait:        db "portrait", 0
cv_reduce:          db "reduce", 0
cv_dark:            db "dark", 0
cv_light:           db "light", 0
cv_print:           db "print", 0
cv_speech:          db "speech", 0
cv_screen:          db "screen", 0
cv_all:             db "all", 0
cv_not:             db "not", 0
cv_and:             db "and", 0
cv_or:              db "or", 0
cv_selector_lp:     db "selector(", 0
cv_url_lp:          db "url(", 0
cv_root:            db ":root", 0
cv_before2:         db "::before", 0
cv_before1:         db ":before", 0
cv_after2:          db "::after", 0
cv_after1:          db ":after", 0

; CSS keyword values
cv_none:            db "none", 0
cv_block:           db "block", 0
cv_inline:          db "inline", 0
cv_inline_block:    db "inline-block", 0
cv_flex:            db "flex", 0
cv_inline_flex:     db "inline-flex", 0
cv_grid:            db "grid", 0
cv_inline_grid:     db "inline-grid", 0
cv_contents:        db "contents", 0
cv_repeat_lp:       db "repeat(", 0
cv_auto_fit:        db "auto-fit", 0
cv_auto_fill:       db "auto-fill", 0
cv_span:            db "span", 0
cv_fixed:           db "fixed", 0
cv_sticky:          db "sticky", 0
cv_static:          db "static", 0
cv_relative:        db "relative", 0
cv_absolute:        db "absolute", 0
cv_row:             db "row", 0
cv_column:          db "column", 0
cv_row_reverse:     db "row-reverse", 0
cv_col_reverse:     db "column-reverse", 0
cv_max_content:     db "max-content", 0
cv_min_content:     db "min-content", 0
cv_fit_content:     db "fit-content", 0
cv_flex_start:      db "flex-start", 0
cv_start:           db "start", 0
cv_flex_end:        db "flex-end", 0
cv_end:             db "end", 0
cv_space_between:   db "space-between", 0
cv_space_around:    db "space-around", 0
cv_space_evenly:    db "space-evenly", 0
cv_stretch:         db "stretch", 0
cv_wrap:            db "wrap", 0
cv_nowrap:          db "nowrap", 0
cv_bold:            db "bold", 0
cv_bolder:          db "bolder", 0
cv_lighter:         db "lighter", 0
cv_normal:          db "normal", 0
cv_italic:          db "italic", 0
cv_oblique:         db "oblique", 0
cv_left:            db "left", 0
cv_center:          db "center", 0
cv_right:           db "right", 0
cv_top:             db "top", 0
cv_bottom:          db "bottom", 0
cv_underline:       db "underline", 0
cv_line_through:    db "line-through", 0
cv_uppercase:       db "uppercase", 0
cv_lowercase:       db "lowercase", 0
cv_capitalize:      db "capitalize", 0
cv_ellipsis:        db "ellipsis", 0
cv_clip:            db "clip", 0
cv_mono:            db "mono", 0
cv_consolas:        db "consolas", 0
cv_menlo:           db "menlo", 0
cv_courier:         db "courier", 0
cv_important:       db "!important", 0
cv_rgb:             db "rgb(", 0
cv_rgba:            db "rgba(", 0
cv_hsl:             db "hsl(", 0
cv_hsla:            db "hsla(", 0
cv_oklch:           db "oklch(", 0
cv_oklab:           db "oklab(", 0
cv_color_mix:       db "color-mix(", 0
cv_currentcolor:    db "currentcolor", 0
cv_em:              db "em", 0
cv_ex:              db "ex", 0
cv_ch:              db "ch", 0
cv_rem:             db "rem", 0
cv_px:              db "px", 0
cv_pt:              db "pt", 0
cv_mm:              db "mm", 0
cv_cm:              db "cm", 0
cv_in:              db "in", 0
cv_vw:              db "vw", 0
cv_vh:              db "vh", 0
cv_dvh:             db "dvh", 0
cv_svh:             db "svh", 0
cv_lvh:             db "lvh", 0
cv_vmin:            db "vmin", 0
cv_vmax:            db "vmax", 0
cv_deg:             db "deg", 0
cv_rad:             db "rad", 0
cv_grad:            db "grad", 0
cv_turn:            db "turn", 0
cv_table:           db "table", 0
cv_table_row:       db "table-row", 0
cv_table_cell:      db "table-cell", 0
cv_list_item:       db "list-item", 0
cv_auto:            db "auto", 0
cv_initial:         db "initial", 0
cv_inherit:         db "inherit", 0
cv_hidden:          db "hidden", 0
cv_visible:         db "visible", 0
cv_pre:             db "pre", 0
cv_pre_wrap:        db "pre-wrap", 0
cv_solid:           db "solid", 0
cv_dashed:          db "dashed", 0
cv_dotted:          db "dotted", 0
cv_double:          db "double", 0
cv_thin:            db "thin", 0
cv_medium:          db "medium", 0
cv_thick:           db "thick", 0
cv_no_repeat:       db "no-repeat", 0
cv_imp_word:        db "important", 0
cv_inset_kw:        db "inset", 0
cv_to_sp:           db "to ", 0
cv_in_sp:           db "in ", 0
cv_oklch_kw:        db "oklch", 0
cv_oklab_kw:        db "oklab", 0
cv_odd:             db "odd", 0
cv_even:            db "even", 0
cv_subgrid:         db "subgrid", 0

; Pseudo-class names
cv_ps_link:         db "link", 0
cv_ps_any_link:     db "any-link", 0
cv_ps_fchild:       db "first-child", 0
cv_ps_lchild:       db "last-child", 0
cv_ps_ochild:       db "only-child", 0
cv_ps_nth_child:    db "nth-child", 0
cv_ps_nth_lchild:   db "nth-last-child", 0
cv_ps_ftype:        db "first-of-type", 0
cv_ps_ltype:        db "last-of-type", 0
cv_ps_otype:        db "only-of-type", 0
cv_ps_nth_type:     db "nth-of-type", 0
cv_ps_root:         db "root", 0
cv_ps_host:         db "host", 0
cv_ps_empty:        db "empty", 0
cv_ps_checked:      db "checked", 0
cv_ps_disabled:     db "disabled", 0
cv_ps_enabled:      db "enabled", 0
cv_ps_open:         db "open", 0
cv_ps_is:           db "is", 0
cv_ps_where:        db "where", 0
cv_ps_not:          db "not", 0
cv_ps_has:          db "has", 0
cv_ps_hover:        db "hover", 0
cv_ps_active:       db "active", 0
cv_ps_focus:        db "focus", 0
cv_ps_focus_vis:    db "focus-visible", 0
cv_ps_focus_in:     db "focus-within", 0
cv_ps_visited:      db "visited", 0
cv_ps_target:       db "target", 0
cv_ps_ph_shown:     db "placeholder-shown", 0
cv_ps_invalid:      db "invalid", 0
cv_ps_indet:        db "indeterminate", 0
cv_ps_autofill:     db "autofill", 0

; Named colors (CSS4 standard palette)
cn_black:           db "black", 0
cn_white:           db "white", 0
cn_red:             db "red", 0
cn_green:           db "green", 0
cn_blue:            db "blue", 0
cn_yellow:          db "yellow", 0
cn_cyan:            db "cyan", 0
cn_magenta:         db "magenta", 0
cn_gray:            db "gray", 0
cn_grey:            db "grey", 0
cn_lightgray:       db "lightgray", 0
cn_lightgrey:       db "lightgrey", 0
cn_darkgray:        db "darkgray", 0
cn_darkgrey:        db "darkgrey", 0
cn_dimgray:         db "dimgray", 0
cn_dimgrey:         db "dimgrey", 0
cn_gainsboro:       db "gainsboro", 0
cn_whitesmoke:      db "whitesmoke", 0
cn_orange:          db "orange", 0
cn_darkorange:      db "darkorange", 0
cn_orangered:       db "orangered", 0
cn_tomato:          db "tomato", 0
cn_purple:          db "purple", 0
cn_rebeccapurple:   db "rebeccapurple", 0
cn_violet:          db "violet", 0
cn_plum:            db "plum", 0
cn_orchid:          db "orchid", 0
cn_lavender:        db "lavender", 0
cn_pink:            db "pink", 0
cn_hotpink:         db "hotpink", 0
cn_deeppink:        db "deeppink", 0
cn_brown:           db "brown", 0
cn_saddlebrown:     db "saddlebrown", 0
cn_sienna:          db "sienna", 0
cn_chocolate:       db "chocolate", 0
cn_tan:             db "tan", 0
cn_wheat:           db "wheat", 0
cn_beige:           db "beige", 0
cn_ivory:           db "ivory", 0
cn_linen:           db "linen", 0
cn_snow:            db "snow", 0
cn_navy:            db "navy", 0
cn_darkblue:        db "darkblue", 0
cn_mediumblue:      db "mediumblue", 0
cn_royalblue:       db "royalblue", 0
cn_dodgerblue:      db "dodgerblue", 0
cn_cornflowerblue:  db "cornflowerblue", 0
cn_steelblue:       db "steelblue", 0
cn_skyblue:         db "skyblue", 0
cn_deepskyblue:     db "deepskyblue", 0
cn_lightblue:       db "lightblue", 0
cn_aliceblue:       db "aliceblue", 0
cn_midnightblue:    db "midnightblue", 0
cn_slateblue:       db "slateblue", 0
cn_slategray:       db "slategray", 0
cn_slategrey:       db "slategrey", 0
cn_lightslategray:  db "lightslategray", 0
cn_darkslategray:   db "darkslategray", 0
cn_teal:            db "teal", 0
cn_darkcyan:        db "darkcyan", 0
cn_turquoise:       db "turquoise", 0
cn_aquamarine:      db "aquamarine", 0
cn_olive:           db "olive", 0
cn_darkgreen:       db "darkgreen", 0
cn_forestgreen:     db "forestgreen", 0
cn_seagreen:        db "seagreen", 0
cn_mediumseagreen:  db "mediumseagreen", 0
cn_limegreen:       db "limegreen", 0
cn_lightgreen:      db "lightgreen", 0
cn_springgreen:     db "springgreen", 0
cn_yellowgreen:     db "yellowgreen", 0
cn_maroon:          db "maroon", 0
cn_darkred:         db "darkred", 0
cn_firebrick:       db "firebrick", 0
cn_indianred:       db "indianred", 0
cn_salmon:          db "salmon", 0
cn_silver:          db "silver", 0
cn_gold:            db "gold", 0
cn_goldenrod:       db "goldenrod", 0
cn_khaki:           db "khaki", 0
cn_indigo:          db "indigo", 0
cn_blueviolet:      db "blueviolet", 0
cn_coral:           db "coral", 0
cn_crimson:         db "crimson", 0
cn_aqua:            db "aqua", 0
cn_lime:            db "lime", 0
cn_fuchsia:         db "fuchsia", 0
cn_azure:           db "azure", 0
cn_mintcream:       db "mintcream", 0
cn_ghostwhite:      db "ghostwhite", 0
cn_transparent:     db "transparent", 0

; Color table entry (16 bytes): {qword name_ptr, dword argb, dword name_len}
align 8
named_colors:
    dq cn_black
    dd 0xFF000000, 5
    dq cn_white
    dd 0xFFFFFFFF, 5
    dq cn_red
    dd 0xFFFF0000, 3
    dq cn_green
    dd 0xFF008000, 5
    dq cn_blue
    dd 0xFF0000FF, 4
    dq cn_yellow
    dd 0xFFFFFF00, 6
    dq cn_cyan
    dd 0xFF00FFFF, 4
    dq cn_magenta
    dd 0xFFFF00FF, 7
    dq cn_gray
    dd 0xFF808080, 4
    dq cn_grey
    dd 0xFF808080, 4
    dq cn_lightgray
    dd 0xFFD3D3D3, 9
    dq cn_lightgrey
    dd 0xFFD3D3D3, 9
    dq cn_darkgray
    dd 0xFFA9A9A9, 8
    dq cn_darkgrey
    dd 0xFFA9A9A9, 8
    dq cn_dimgray
    dd 0xFF696969, 7
    dq cn_dimgrey
    dd 0xFF696969, 7
    dq cn_gainsboro
    dd 0xFFDCDCDC, 9
    dq cn_whitesmoke
    dd 0xFFF5F5F5, 10
    dq cn_orange
    dd 0xFFFFA500, 6
    dq cn_darkorange
    dd 0xFFFF8C00, 10
    dq cn_orangered
    dd 0xFFFF4500, 9
    dq cn_tomato
    dd 0xFFFF6347, 6
    dq cn_purple
    dd 0xFF800080, 6
    dq cn_rebeccapurple
    dd 0xFF663399, 13
    dq cn_violet
    dd 0xFFEE82EE, 6
    dq cn_plum
    dd 0xFFDDA0DD, 4
    dq cn_orchid
    dd 0xFFDA70D6, 6
    dq cn_lavender
    dd 0xFFE6E6FA, 8
    dq cn_pink
    dd 0xFFFFC0CB, 4
    dq cn_hotpink
    dd 0xFFFF69B4, 7
    dq cn_deeppink
    dd 0xFFFF1493, 8
    dq cn_brown
    dd 0xFFA52A2A, 5
    dq cn_saddlebrown
    dd 0xFF8B4513, 11
    dq cn_sienna
    dd 0xFFA0522D, 6
    dq cn_chocolate
    dd 0xFFD2691E, 9
    dq cn_tan
    dd 0xFFD2B48C, 3
    dq cn_wheat
    dd 0xFFF5DEB3, 5
    dq cn_beige
    dd 0xFFF5F5DC, 5
    dq cn_ivory
    dd 0xFFFFFFF0, 5
    dq cn_linen
    dd 0xFFFAF0E6, 5
    dq cn_snow
    dd 0xFFFFFAFA, 4
    dq cn_navy
    dd 0xFF000080, 4
    dq cn_darkblue
    dd 0xFF00008B, 8
    dq cn_mediumblue
    dd 0xFF0000CD, 10
    dq cn_royalblue
    dd 0xFF4169E1, 9
    dq cn_dodgerblue
    dd 0xFF1E90FF, 10
    dq cn_cornflowerblue
    dd 0xFF6495ED, 14
    dq cn_steelblue
    dd 0xFF4682B4, 9
    dq cn_skyblue
    dd 0xFF87CEEB, 7
    dq cn_deepskyblue
    dd 0xFF00BFFF, 11
    dq cn_lightblue
    dd 0xFFADD8E6, 9
    dq cn_aliceblue
    dd 0xFFF0F8FF, 9
    dq cn_midnightblue
    dd 0xFF191970, 12
    dq cn_slateblue
    dd 0xFF6A5ACD, 9
    dq cn_slategray
    dd 0xFF708090, 9
    dq cn_slategrey
    dd 0xFF708090, 9
    dq cn_lightslategray
    dd 0xFF778899, 14
    dq cn_darkslategray
    dd 0xFF2F4F4F, 13
    dq cn_teal
    dd 0xFF008080, 4
    dq cn_darkcyan
    dd 0xFF008B8B, 8
    dq cn_turquoise
    dd 0xFF40E0D0, 9
    dq cn_aquamarine
    dd 0xFF7FFFD4, 10
    dq cn_olive
    dd 0xFF808000, 5
    dq cn_darkgreen
    dd 0xFF006400, 9
    dq cn_forestgreen
    dd 0xFF228B22, 11
    dq cn_seagreen
    dd 0xFF2E8B57, 8
    dq cn_mediumseagreen
    dd 0xFF3CB371, 14
    dq cn_limegreen
    dd 0xFF32CD32, 9
    dq cn_lightgreen
    dd 0xFF90EE90, 10
    dq cn_springgreen
    dd 0xFF00FF7F, 11
    dq cn_yellowgreen
    dd 0xFF9ACD32, 11
    dq cn_maroon
    dd 0xFF800000, 6
    dq cn_darkred
    dd 0xFF8B0000, 7
    dq cn_firebrick
    dd 0xFFB22222, 9
    dq cn_indianred
    dd 0xFFCD5C5C, 9
    dq cn_salmon
    dd 0xFFFA8072, 6
    dq cn_silver
    dd 0xFFC0C0C0, 6
    dq cn_gold
    dd 0xFFFFD700, 4
    dq cn_goldenrod
    dd 0xFFDAA520, 9
    dq cn_khaki
    dd 0xFFF0E68C, 5
    dq cn_indigo
    dd 0xFF4B0082, 6
    dq cn_blueviolet
    dd 0xFF8A2BE2, 10
    dq cn_coral
    dd 0xFFFF7F50, 5
    dq cn_crimson
    dd 0xFFDC143C, 7
    dq cn_aqua
    dd 0xFF00FFFF, 4
    dq cn_lime
    dd 0xFF00FF00, 4
    dq cn_fuchsia
    dd 0xFFFF00FF, 7
    dq cn_azure
    dd 0xFFF0FFFF, 5
    dq cn_mintcream
    dd 0xFFF5FFFA, 9
    dq cn_ghostwhite
    dd 0xFFF8F8FF, 10
    dq cn_transparent
    dd 0x00000000, 11
%define NAMED_COLOR_COUNT 91

section .text

global css_apply_document, css_parse_inline_prop, css_parse_color, css_parse_external_sheet
global css_get_ext, css_get_fontface_url, css_get_import_url, css_set_viewport

; ============================================================================
; css_set_viewport(edi=w, esi=h)
; Configures active viewport dimensions for @media / @container / vw / vh.
; ============================================================================
css_set_viewport:
    test edi, edi
    jle .chk_h
    mov [rel g_css_vp_width], edi
.chk_h:
    test esi, esi
    jle .done
    mov [rel g_css_vp_height], esi
.done:
    ret

; ============================================================================
; Internal: _css_vp_w() -> eax, _css_vp_h() -> eax
; ============================================================================
_css_vp_w:
    mov eax, [rel g_css_vp_width]
    test eax, eax
    jg .ret
    mov eax, ASSEMBLIUM_DEFAULT_W
.ret:
    ret

_css_vp_h:
    mov eax, [rel g_css_vp_height]
    test eax, eax
    jg .ret
    mov eax, ASSEMBLIUM_DEFAULT_H
.ret:
    ret

; ============================================================================
; Internal: _css_ensure_ext() -> rax = g_css_ext_ptr (or 0 on OOM)
; ============================================================================
_css_ensure_ext:
    mov rax, [rel g_css_ext_ptr]
    test rax, rax
    jnz .ok
    mov rdi, CSS_EXT_BYTES
    call mem_alloc_pages
    mov [rel g_css_ext_ptr], rax
.ok:
    ret

; ============================================================================
; Internal: _css_ensure_vars() -> rax = g_css_vars_ptr (or 0 on OOM)
; ============================================================================
_css_ensure_vars:
    mov rax, [rel g_css_vars_ptr]
    test rax, rax
    jnz .chk_init
    mov rdi, CSS_VARS_BYTES
    call mem_alloc_pages
    mov [rel g_css_vars_ptr], rax
    test rax, rax
    jz .ret
.chk_init:
    cmp dword [rel g_css_var_inited], 0
    jne .ret
    push rax
    call css_vars_reset
    pop rax
.ret:
    ret

; ============================================================================
; css_get_ext(edi=node_idx) -> rax = CssExt* (or 0 if unallocated or out of range)
; ============================================================================
css_get_ext:
    test edi, edi
    js .null
    cmp edi, CSS_EXT_MAX_NODES
    jae .null
    mov rcx, [rel g_css_ext_ptr]
    test rcx, rcx
    jz .null
    movsxd rax, edi
    imul rax, rax, CE_SIZE      ; CE_SIZE = 320 (NOT power of 2!)
    add rax, rcx
    ret
.null:
    xor eax, eax
    ret

; ============================================================================
; css_get_fontface_url(rdi=out_ptr, rsi=out_len) -> eax = length (0 if none)
; ============================================================================
css_get_fontface_url:
    mov eax, [rel g_fontface_url_len]
    test eax, eax
    jle .none
    test rdi, rdi
    jz .ret_len
    cmp rsi, 2
    jb .none
    dec rsi
    mov ecx, eax
    cmp rcx, rsi
    jbe .cp
    mov ecx, esi
.cp:
    push rcx
    push rdi
    lea rsi, [rel g_fontface_url]
    mov edx, ecx
    call mem_copy
    pop rdi
    pop rcx
    mov byte [rdi + rcx], 0
    mov eax, ecx
    ret
.ret_len:
    ret
.none:
    xor eax, eax
    ret

; ============================================================================
; css_get_import_url(edi=idx, rsi=out_ptr, rdx=out_len) -> eax = 1 ok, 0 none
; ============================================================================
css_get_import_url:
    test edi, edi
    js .none
    cmp edi, [rel g_import_count]
    jae .none
    test rsi, rsi
    jz .none
    cmp rdx, 2
    jb .none
    lea rax, [rel g_import_lens]
    movsxd rcx, edi
    mov r8d, [rax + rcx*4]
    test r8d, r8d
    jle .none
    dec rdx                     ; room for NUL
    cmp r8, rdx
    jbe .cp_ok
    mov r8, rdx
.cp_ok:
    imul rax, rcx, CSS_IMPORT_STRIDE
    lea r9, [rel g_import_urls]
    add r9, rax
    push rsi
    push r8
    mov rdi, rsi
    mov rsi, r9
    mov rdx, r8
    call mem_copy
    pop r8
    pop rsi
    mov byte [rsi + r8], 0
    mov eax, 1
    ret
.none:
    xor eax, eax
    ret

; ============================================================================
; Internal: css_add_import_url(rdi=ptr, rsi=len)
; Stores up to CSS_MAX_IMPORTS=16 unique @import URLs.
; ============================================================================
css_add_import_url:
    push rbx
    push r12
    push r13
    call trim_ws
    mov r12, rax
    mov r13, rdx
    test r13, r13
    jz .done
    cmp r13, CSS_IMPORT_STRIDE - 1
    jbe .len_ok
    mov r13, CSS_IMPORT_STRIDE - 1
.len_ok:
    ; Deduplicate
    xor ebx, ebx
.dup_loop:
    cmp ebx, [rel g_import_count]
    jae .insert
    lea rax, [rel g_import_lens]
    cmp [rax + rbx*4], r13d
    jne .dup_next
    imul rax, rbx, CSS_IMPORT_STRIDE
    lea rdx, [rel g_import_urls]
    add rdx, rax
    mov rdi, r12
    mov rsi, r13
    mov rcx, r13
    call str_eq
    test eax, eax
    jnz .done
.dup_next:
    inc ebx
    jmp .dup_loop
.insert:
    mov ebx, [rel g_import_count]
    cmp ebx, CSS_MAX_IMPORTS
    jae .done
    imul rax, rbx, CSS_IMPORT_STRIDE
    lea rdi, [rel g_import_urls]
    add rdi, rax
    push rdi
    mov rsi, r12
    mov rdx, r13
    call mem_copy
    pop rdi
    mov byte [rdi + r13], 0
    lea rax, [rel g_import_lens]
    mov [rax + rbx*4], r13d
    inc dword [rel g_import_count]
.done:
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _css_hash_ci(rdi=ptr, rsi=len) -> eax = FNV-1a 32-bit hash (ASCII CI)
; ============================================================================
_css_hash_ci:
    mov eax, 0x811C9DC5
    xor ecx, ecx
.loop:
    cmp rcx, rsi
    jae .done
    movzx edx, byte [rdi + rcx]
    cmp dl, 'A'
    jb .mix
    cmp dl, 'Z'
    ja .mix
    add dl, 32
.mix:
    xor eax, edx
    imul eax, eax, 0x01000193
    inc rcx
    jmp .loop
.done:
    ret

; ============================================================================
; Internal: _css_hash_exact(rdi=ptr, rsi=len) -> eax = FNV-1a 32-bit hash (exact)
; ============================================================================
_css_hash_exact:
    mov eax, 0x811C9DC5
    xor ecx, ecx
.loop:
    cmp rcx, rsi
    jae .done
    movzx edx, byte [rdi + rcx]
    xor eax, edx
    imul eax, eax, 0x01000193
    inc rcx
    jmp .loop
.done:
    ret

; ============================================================================
; Internal: css_vars_reset()
; Resets scoped CSS custom properties table & 1024 hash buckets to -1.
; ============================================================================
css_vars_reset:
    mov dword [rel g_css_var_count], 0
    mov dword [rel g_css_var_inited], 1
    lea rdi, [rel g_css_var_buckets]
    mov eax, -1
    mov ecx, CSS_VAR_BUCKETS
    cld
    rep stosd
    ret

; ============================================================================
; Internal: css_vars_unwind(edi=target_count)
; Unwinds scoped custom properties added by a subtree back to target_count.
; ============================================================================
css_vars_unwind:
    mov r8, [rel g_css_vars_ptr]
    test r8, r8
    jz .done
    mov ecx, [rel g_css_var_count]
    lea r9, [rel g_css_var_buckets]
.loop:
    cmp ecx, edi
    jbe .store
    dec ecx
    movsxd rax, ecx
    shl rax, 8                  ; * CVAR_SIZE (256)
    mov edx, [r8 + rax + CVAR_BUCKET]
    and edx, CSS_VAR_BUCKETS - 1
    mov r10d, [r8 + rax + CVAR_PREV]
    mov [r9 + rdx*4], r10d
    jmp .loop
.store:
    mov [rel g_css_var_count], edi
.done:
    ret

; ============================================================================
; Internal: css_set_var(rdi=name, rsi=name_len, rdx=val, rcx=val_len)
; Stores or updates a CSS custom property (--foo: bar) in mmap-backed 4096-entry
; hash-indexed table with current node scope affinity.
; ============================================================================
css_set_var:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16                 ; [rsp]=bucket, [rsp+8]=vars_base
    mov r12, rdi                ; name
    mov r13, rsi                ; name_len
    mov r14, rdx                ; val
    mov r15, rcx                ; val_len
    call _css_ensure_vars
    test rax, rax
    jz .done
    mov [rsp + 8], rax

    cmp r13, 59
    jbe .nl_ok
    mov r13, 59
.nl_ok:
    cmp r15, 175
    jbe .vl_ok
    mov r15, 175
.vl_ok:
    mov rdi, r12
    mov rsi, r13
    call _css_hash_ci
    and eax, CSS_VAR_BUCKETS - 1
    mov [rsp], eax

    ; Check if this exact (name, cur_node) already exists in bucket chain -> update in-place
    lea r8, [rel g_css_var_buckets]
    mov ebx, [r8 + rax*4]
    mov r9d, [rel g_css_cur_node]
.find_loop:
    test ebx, ebx
    js .add_new
    mov r10, [rsp + 8]
    movsxd rax, ebx
    shl rax, 8
    add r10, rax
    cmp [r10 + CVAR_NODE_IDX], r9d
    jne .f_next
    cmp [r10 + CVAR_NAME_LEN], r13d
    jne .f_next
    push r9
    push r10
    mov rdi, r12
    mov rsi, r13
    lea rdx, [r10 + CVAR_NAME]
    mov rcx, r13
    call str_eq_ci
    pop r10
    pop r9
    test eax, eax
    jnz .update_r10
.f_next:
    mov ebx, [r10 + CVAR_PREV]
    jmp .find_loop

.update_r10:
    mov [r10 + CVAR_VAL_LEN], r15d
    lea rdi, [r10 + CVAR_VAL]
    mov rsi, r14
    mov rdx, r15
    call mem_copy
    jmp .done

.add_new:
    mov ebx, [rel g_css_var_count]
    cmp ebx, CSS_MAX_VARS
    jae .done
    mov r10, [rsp + 8]
    movsxd rax, ebx
    shl rax, 8
    add r10, rax
    mov eax, [rsp]              ; bucket
    lea r8, [rel g_css_var_buckets]
    mov ecx, [r8 + rax*4]       ; old_head
    mov [r10 + CVAR_PREV], ecx
    mov [r10 + CVAR_BUCKET], eax
    mov ecx, [rel g_css_cur_node]
    mov [r10 + CVAR_NODE_IDX], ecx
    mov [r10 + CVAR_NAME_LEN], r13d
    mov [r10 + CVAR_VAL_LEN], r15d
    mov [r8 + rax*4], ebx
    inc dword [rel g_css_var_count]
    push r10
    lea rdi, [r10 + CVAR_NAME]
    mov rsi, r12
    mov rdx, r13
    call mem_copy
    pop r10
    lea rdi, [r10 + CVAR_VAL]
    mov rsi, r14
    mov rdx, r15
    call mem_copy

.done:
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: css_lookup_var(rdi=name, rsi=name_len, rdx=out_val_ptr) -> eax = val_len (-1 miss)
; O(1) hash bucket lookup returning innermost active scoped definition.
; ============================================================================
css_lookup_var:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, [rel g_css_vars_ptr]
    test r15, r15
    jz .miss
    cmp dword [rel g_css_var_inited], 0
    je .miss
    cmp dword [rel g_css_var_count], 0
    je .miss
    cmp r13, 59
    ja .miss

    mov rdi, r12
    mov rsi, r13
    call _css_hash_ci
    and eax, CSS_VAR_BUCKETS - 1
    lea r8, [rel g_css_var_buckets]
    mov ebx, [r8 + rax*4]
.loop:
    test ebx, ebx
    js .miss
    movsxd rax, ebx
    shl rax, 8
    lea r9, [r15 + rax]
    cmp [r9 + CVAR_NAME_LEN], r13d
    jne .next
    push r9
    mov rdi, r12
    mov rsi, r13
    lea rdx, [r9 + CVAR_NAME]
    mov rcx, r13
    call str_eq_ci
    pop r9
    test eax, eax
    jnz .hit
.next:
    mov ebx, [r9 + CVAR_PREV]
    jmp .loop
.hit:
    lea rax, [r9 + CVAR_VAL]
    mov [r14], rax
    mov eax, [r9 + CVAR_VAL_LEN]
    jmp .ret
.miss:
    mov eax, -1
.ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: css_expand_vars_depth(rdi=src, rsi=src_len, rdx=dst, rcx=dst_cap, r8d=depth) -> rax=out_len
; Expands nested var(--a, var(--b, fallback)) recursively up to depth 8!
; Respects balanced parentheses inside fallback expressions (e.g. var(--c, rgb(1 2 3))).
; ============================================================================
css_expand_vars:
    xor r8d, r8d
css_expand_vars_depth:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32                 ; [rsp+0]=dst_cap, [rsp+8]=tmp_val_ptr, [rsp+16]=depth
    mov r12, rdi                ; src
    mov r13, rsi                ; src_len
    mov r14, rdx                ; dst
    mov [rsp + 0], rcx          ; dst_cap
    mov [rsp + 16], r8d         ; depth
    xor r15, r15                ; out_len = 0
    xor rbx, rbx                ; i = 0

    cmp r8d, 12
    jae .raw_copy               ; depth cap reached -> copy raw safely

.loop:
    cmp rbx, r13
    jae .done
    ; Check for "var(" (4 chars remaining)
    lea rax, [rbx + 4]
    cmp rax, r13
    ja .copy_byte
    lea rdi, [r12 + rbx]
    lea rsi, [rel cv_var_lp]
    mov edx, 4
    call str_casecmp
    test rax, rax
    jnz .copy_byte

    ; Find matching ')' tracking balanced parens!
    lea r8, [rbx + 4]           ; inner_start
    mov r9, r8
    mov ecx, 1                  ; paren_depth = 1
    mov r10, -1                 ; top-level comma pos (-1 = none)
.find_rp:
    cmp r9, r13
    jae .copy_byte              ; unbalanced -> copy literal 'v'
    movzx eax, byte [r12 + r9]
    cmp al, '('
    jne .chk_rp
    inc ecx
    jmp .frp_inc
.chk_rp:
    cmp al, ')'
    jne .chk_cm
    dec ecx
    jz .got_rp
    jmp .frp_inc
.chk_cm:
    cmp al, ','
    jne .frp_inc
    cmp ecx, 1
    jne .frp_inc
    cmp r10, -1
    jne .frp_inc
    mov r10, r9                 ; record FIRST top-level comma
.frp_inc:
    inc r9
    jmp .find_rp

.got_rp:
    ; var name is [r8 .. (r10 if >=0 else r9))
    mov rdx, r9
    cmp r10, -1
    je .no_fb_len
    mov rdx, r10
.no_fb_len:
    push r9
    push r10
    lea rdi, [r12 + r8]
    mov rsi, rdx
    sub rsi, r8
    call trim_ws
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [rsp + 8 + 16]
    call css_lookup_var
    pop r10
    pop r9
    test eax, eax
    jns .emit_recursive         ; hit! [rsp+8]=val_ptr, eax=val_len

    ; Miss -> use fallback if r10 != -1
    cmp r10, -1
    je .skip_var
    lea rdi, [r12 + r10 + 1]
    mov rsi, r9
    sub rsi, r10
    dec rsi
    push r9
    call trim_ws
    pop r9
    mov [rsp + 8], rax
    mov eax, edx

.emit_recursive:
    ; Recursively expand [rsp+8] (len eax) directly into dst + r15!
    mov rcx, [rsp + 0]
    sub rcx, r15
    test rcx, rcx
    jz .skip_var
    push r9
    mov rdi, [rsp + 8 + 8]
    mov rsi, rax
    lea rdx, [r14 + r15]
    ; rcx = remaining cap
    mov r8d, [rsp + 16 + 8]
    inc r8d
    call css_expand_vars_depth
    pop r9
    add r15, rax
.skip_var:
    lea rbx, [r9 + 1]
    jmp .loop

.copy_byte:
    cmp r15, [rsp + 0]
    jae .cb_inc
    mov al, [r12 + rbx]
    mov [r14 + r15], al
    inc r15
.cb_inc:
    inc rbx
    jmp .loop

.raw_copy:
    mov rax, r13
    cmp rax, [rsp + 0]
    jbe .rc_ok
    mov rax, [rsp + 0]
.rc_ok:
    mov r15, rax
    test rax, rax
    jz .done
    mov rdi, r14
    mov rsi, r12
    mov rdx, rax
    call mem_copy

.done:
    mov rax, r15
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: trim_ws(rdi=ptr, rsi=len) -> rax=new_ptr, rdx=new_len
; ============================================================================
trim_ws:
.l:
    test rsi, rsi
    jz .done
    cmp byte [rdi], ' '
    ja .r
    inc rdi
    dec rsi
    jmp .l
.r:
    test rsi, rsi
    jz .done
    cmp byte [rdi + rsi - 1], ' '
    ja .done
    dec rsi
    jmp .r
.done:
    mov rax, rdi
    mov rdx, rsi
    ret

; ============================================================================
; Internal: strip_important_strict(rdi=ptr, rsi=len) -> rax=ptr, rdx=new_len, ecx=status
; status: 0=normal, 1=!important, -1=INVALID (e.g. "! error" -> reject decl!)
; ============================================================================
strip_important_strict:
    push rbx
    push r12
    push r13
    call trim_ws
    mov r12, rax
    mov r13, rdx
    xor rbx, rbx
    xor r8d, r8d                ; quote char
    xor r9d, r9d                ; paren depth
.scan:
    cmp rbx, r13
    jae .no_bang
    movzx eax, byte [r12 + rbx]
    test r8d, r8d
    jnz .in_q
    cmp al, '"'
    je .set_q
    cmp al, "'"
    je .set_q
    cmp al, '('
    je .inc_p
    cmp al, ')'
    je .dec_p
    test r9d, r9d
    jnz .next
    cmp al, '!'
    je .got_bang
    jmp .next
.set_q:
    mov r8d, eax
    jmp .next
.in_q:
    cmp eax, r8d
    jne .next
    xor r8d, r8d
    jmp .next
.inc_p:
    inc r9d
    jmp .next
.dec_p:
    test r9d, r9d
    jz .next
    dec r9d
.next:
    inc rbx
    jmp .scan

.got_bang:
    lea rdi, [r12 + rbx + 1]
    mov rsi, r13
    sub rsi, rbx
    dec rsi
    call trim_ws
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [rel cv_imp_word]
    mov ecx, 9
    call str_eq_ci
    test eax, eax
    jz .invalid
    mov rdi, r12
    mov rsi, rbx
    call trim_ws
    mov ecx, 1
    jmp .ret

.no_bang:
    mov rax, r12
    mov rdx, r13
    xor ecx, ecx
    jmp .ret

.invalid:
    mov rax, r12
    xor edx, edx
    mov ecx, -1
.ret:
    pop r13
    pop r12
    pop rbx
    ret

strip_important:
    call strip_important_strict
    ret

; ============================================================================
; Internal: hex_nibble(al=ch) -> eax = 0..15 or -1
; ============================================================================
hex_nibble:
    cmp al, '0'
    jb .bad
    cmp al, '9'
    jbe .dig
    cmp al, 'a'
    jb .up
    cmp al, 'f'
    ja .bad
    movzx eax, al
    sub eax, 'a' - 10
    ret
.up:
    cmp al, 'A'
    jb .bad
    cmp al, 'F'
    ja .bad
    movzx eax, al
    sub eax, 'A' - 10
    ret
.dig:
    movzx eax, al
    sub eax, '0'
    ret
.bad:
    mov eax, -1
    ret

; ============================================================================
; Internal: _css_parse_f64(rdi=ptr, rsi=len) -> xmm0=val, rax=consumed (0 if fail)
; Parses optional +/-, digits, optional .digits, optional e/E exponent.
; ============================================================================
_css_parse_f64:
    xor rcx, rcx                ; pos = 0
    xor r8d, r8d                ; neg = 0
    xor r9d, r9d                ; has_digit = 0
    xorpd xmm0, xmm0            ; val = 0.0
    test rsi, rsi
    jz .fail

    movzx eax, byte [rdi]
    cmp al, '-'
    jne .chk_p
    mov r8d, 1
    inc rcx
    jmp .int_loop
.chk_p:
    cmp al, '+'
    jne .int_loop
    inc rcx

.int_loop:
    cmp rcx, rsi
    jae .chk_dot
    movzx eax, byte [rdi + rcx]
    sub eax, '0'
    cmp eax, 9
    ja .chk_dot
    mov r9d, 1
    mulsd xmm0, [rel f64_ten]
    cvtsi2sd xmm1, eax
    addsd xmm0, xmm1
    inc rcx
    jmp .int_loop

.chk_dot:
    cmp rcx, rsi
    jae .chk_exp
    cmp byte [rdi + rcx], '.'
    jne .chk_exp
    inc rcx
    movsd xmm2, [rel f64_one]   ; scale = 1.0
.frac_loop:
    cmp rcx, rsi
    jae .chk_exp
    movzx eax, byte [rdi + rcx]
    sub eax, '0'
    cmp eax, 9
    ja .chk_exp
    mov r9d, 1
    divsd xmm2, [rel f64_ten]
    cvtsi2sd xmm1, eax
    mulsd xmm1, xmm2
    addsd xmm0, xmm1
    inc rcx
    jmp .frac_loop

.chk_exp:
    test r9d, r9d
    jz .fail
    cmp rcx, rsi
    jae .apply_sign
    movzx eax, byte [rdi + rcx]
    cmp al, 'e'
    je .do_exp
    cmp al, 'E'
    jne .apply_sign
.do_exp:
    lea r10, [rcx + 1]
    cmp r10, rsi
    jae .apply_sign
    xor r11d, r11d              ; exp_neg
    movzx eax, byte [rdi + r10]
    cmp al, '-'
    jne .exp_p
    mov r11d, 1
    inc r10
    jmp .exp_dig
.exp_p:
    cmp al, '+'
    jne .exp_dig
    inc r10
.exp_dig:
    xor edx, edx                ; exp_val
    xor eax, eax                ; exp_has
.exp_loop:
    cmp r10, rsi
    jae .exp_end
    movzx r9d, byte [rdi + r10]
    sub r9d, '0'
    cmp r9d, 9
    ja .exp_end
    mov eax, 1
    cmp edx, 300
    jae .exp_inc
    imul edx, 10
    add edx, r9d
.exp_inc:
    inc r10
    jmp .exp_loop
.exp_end:
    test eax, eax
    jz .apply_sign
    mov rcx, r10
    cmp edx, 300
    jbe .exp_apply
    mov edx, 300
.exp_apply:
    test edx, edx
    jz .apply_sign
    test r11d, r11d
    jnz .exp_div
    mulsd xmm0, [rel f64_ten]
    dec edx
    jmp .exp_apply
.exp_div:
    divsd xmm0, [rel f64_ten]
    dec edx
    jmp .exp_apply

.apply_sign:
    test r8d, r8d
    jz .ok
    xorpd xmm1, xmm1
    subsd xmm1, xmm0
    movsd xmm0, xmm1
.ok:
    mov rax, rcx
    ret
.fail:
    xor eax, eax
    xorpd xmm0, xmm0
    ret

; ============================================================================
; Internal: _css_pow_f64(xmm0=x (>0), xmm1=y) -> xmm0 = x^y
; Uses exact x87 fyl2x + frndint + f2xm1 + fscale.
; ============================================================================
_css_pow_f64:
    ucomisd xmm0, [rel f64_zero]
    jbe .ret_zero
    sub rsp, 24
    movsd [rsp], xmm1           ; y
    movsd [rsp + 8], xmm0       ; x
    fld qword [rsp]             ; st0 = y
    fld qword [rsp + 8]         ; st0 = x, st1 = y
    fyl2x                       ; st0 = y * log2(x)
    fld st0                     ; dup
    frndint                     ; st0 = int, st1 = val
    fsub st1, st0               ; st1 = frac in [-0.5, 0.5]
    fxch st1                    ; st0 = frac, st1 = int
    f2xm1                       ; st0 = 2^frac - 1
    fld1
    faddp st1, st0              ; st0 = 2^frac
    fscale                      ; st0 = 2^frac * 2^int
    fstp st1                    ; discard int
    fstp qword [rsp]
    movsd xmm0, [rsp]
    add rsp, 24
    ret
.ret_zero:
    xorpd xmm0, xmm0
    ret

; ============================================================================
; Internal: _css_sincos_deg(xmm0=deg) -> xmm0=sin(deg), xmm1=cos(deg)
; ============================================================================
_css_sincos_deg:
    mulsd xmm0, [rel f64_deg_to_rad]
    sub rsp, 24
    movsd [rsp], xmm0
    fld qword [rsp]
    fsincos                     ; st0 = cos, st1 = sin
    fstp qword [rsp + 8]        ; cos
    fstp qword [rsp + 16]       ; sin
    movsd xmm0, [rsp + 16]      ; sin
    movsd xmm1, [rsp + 8]       ; cos
    add rsp, 24
    ret

; ============================================================================
; Internal: _css_lin_to_srgb_byte(xmm0=lin) -> eax = 0..255
; ============================================================================
_css_lin_to_srgb_byte:
    ucomisd xmm0, [rel f64_zero]
    jbe .z
    ucomisd xmm0, [rel f64_one]
    jae .ff
    ucomisd xmm0, [rel f64_srgb_thresh]
    ja .gamma
    mulsd xmm0, [rel f64_srgb_12_92]
    jmp .scale
.gamma:
    movsd xmm1, [rel f64_srgb_inv_gam]
    call _css_pow_f64
    mulsd xmm0, [rel f64_srgb_1_055]
    subsd xmm0, [rel f64_srgb_0_055]
.scale:
    mulsd xmm0, [rel f64_255]
    addsd xmm0, [rel f64_half]
    cvttsd2si eax, xmm0
    test eax, eax
    js .z
    cmp eax, 255
    jbe .ret
.ff:
    mov eax, 255
    ret
.z:
    xor eax, eax
.ret:
    ret

; ============================================================================
; Internal: _css_srgb_byte_to_lin(edi=byte 0..255) -> xmm0 = linear [0..1]
; ============================================================================
_css_srgb_byte_to_lin:
    cvtsi2sd xmm0, edi
    divsd xmm0, [rel f64_255]
    ucomisd xmm0, [rel f64_srgb_lin_th]
    ja .gam
    divsd xmm0, [rel f64_srgb_12_92]
    ret
.gam:
    addsd xmm0, [rel f64_srgb_0_055]
    divsd xmm0, [rel f64_srgb_1_055]
    movsd xmm1, [rel f64_srgb_gam]
    jmp _css_pow_f64

; ============================================================================
; Internal: _css_oklab_to_argb(xmm0=L, xmm1=a, xmm2=b, xmm3=alpha[0..1]) -> eax=ARGB
; ============================================================================
_css_oklab_to_argb:
    sub rsp, 56
    ; Save alpha byte first
    movsd xmm4, xmm3
    ucomisd xmm4, [rel f64_zero]
    ja .a_lo_ok
    xorpd xmm4, xmm4
.a_lo_ok:
    ucomisd xmm4, [rel f64_one]
    jb .a_hi_ok
    movsd xmm4, [rel f64_one]
.a_hi_ok:
    mulsd xmm4, [rel f64_255]
    addsd xmm4, [rel f64_half]
    cvttsd2si eax, xmm4
    mov [rsp + 48], eax         ; alpha byte

    ; l_ = L + 0.3963377774*a + 0.2158037573*b
    movsd xmm4, xmm1
    mulsd xmm4, [rel f64_ok_la]
    addsd xmm4, xmm0
    movsd xmm5, xmm2
    mulsd xmm5, [rel f64_ok_lb]
    addsd xmm4, xmm5
    ; m_ = L - 0.1055613458*a - 0.0638541728*b
    movsd xmm5, xmm1
    mulsd xmm5, [rel f64_ok_ma]
    addsd xmm5, xmm0
    movsd xmm6, xmm2
    mulsd xmm6, [rel f64_ok_mb]
    addsd xmm5, xmm6
    ; s_ = L - 0.0894841775*a - 1.2914855480*b
    movsd xmm6, xmm1
    mulsd xmm6, [rel f64_ok_sa]
    addsd xmm6, xmm0
    movsd xmm7, xmm2
    mulsd xmm7, [rel f64_ok_sb]
    addsd xmm6, xmm7

    ; Cube l, m, s
    movsd xmm0, xmm4
    mulsd xmm4, xmm4
    mulsd xmm4, xmm0            ; l = l_^3
    movsd xmm0, xmm5
    mulsd xmm5, xmm5
    mulsd xmm5, xmm0            ; m = m_^3
    movsd xmm0, xmm6
    mulsd xmm6, xmm6
    mulsd xmm6, xmm0            ; s = s_^3

    ; Linear sRGB
    ; r_lin
    movsd xmm0, xmm4
    mulsd xmm0, [rel f64_lms_rl]
    movsd xmm1, xmm5
    mulsd xmm1, [rel f64_lms_rm]
    addsd xmm0, xmm1
    movsd xmm1, xmm6
    mulsd xmm1, [rel f64_lms_rs]
    addsd xmm0, xmm1
    movsd [rsp + 0], xmm0
    ; g_lin
    movsd xmm0, xmm4
    mulsd xmm0, [rel f64_lms_gl]
    movsd xmm1, xmm5
    mulsd xmm1, [rel f64_lms_gm]
    addsd xmm0, xmm1
    movsd xmm1, xmm6
    mulsd xmm1, [rel f64_lms_gs]
    addsd xmm0, xmm1
    movsd [rsp + 8], xmm0
    ; b_lin
    movsd xmm0, xmm4
    mulsd xmm0, [rel f64_lms_bl]
    movsd xmm1, xmm5
    mulsd xmm1, [rel f64_lms_bm]
    addsd xmm0, xmm1
    movsd xmm1, xmm6
    mulsd xmm1, [rel f64_lms_bs]
    addsd xmm0, xmm1
    movsd [rsp + 16], xmm0

    ; Convert each channel to sRGB byte
    movsd xmm0, [rsp + 0]
    call _css_lin_to_srgb_byte
    mov [rsp + 24], eax         ; R
    movsd xmm0, [rsp + 8]
    call _css_lin_to_srgb_byte
    mov [rsp + 28], eax         ; G
    movsd xmm0, [rsp + 16]
    call _css_lin_to_srgb_byte
    mov [rsp + 32], eax         ; B

    mov eax, [rsp + 48]         ; A
    shl eax, 24
    mov ecx, [rsp + 24]         ; R
    shl ecx, 16
    or eax, ecx
    mov ecx, [rsp + 28]         ; G
    shl ecx, 8
    or eax, ecx
    or eax, [rsp + 32]          ; B
    add rsp, 56
    ret

; ============================================================================
; Internal: _css_argb_to_oklab(edi=argb, rsi=out_3_f64)
; Converts sRGB ARGB into Oklab [L, a, b] at rsi[0..23].
; ============================================================================
_css_argb_to_oklab:
    push rbx
    push r12
    sub rsp, 56
    mov ebx, edi
    mov r12, rsi

    mov edi, ebx
    shr edi, 16
    and edi, 0xFF
    call _css_srgb_byte_to_lin
    movsd [rsp + 0], xmm0       ; r
    mov edi, ebx
    shr edi, 8
    and edi, 0xFF
    call _css_srgb_byte_to_lin
    movsd [rsp + 8], xmm0       ; g
    mov edi, ebx
    and edi, 0xFF
    call _css_srgb_byte_to_lin
    movsd [rsp + 16], xmm0      ; b

    ; l, m, s = M * [r, g, b]
    movsd xmm0, [rsp + 0]
    mulsd xmm0, [rel f64_rgb_lr]
    movsd xmm1, [rsp + 8]
    mulsd xmm1, [rel f64_rgb_lg]
    addsd xmm0, xmm1
    movsd xmm1, [rsp + 16]
    mulsd xmm1, [rel f64_rgb_lb]
    addsd xmm0, xmm1
    movsd xmm1, [rel f64_cbrt_exp]
    call _css_pow_f64
    movsd [rsp + 24], xmm0      ; l_

    movsd xmm0, [rsp + 0]
    mulsd xmm0, [rel f64_rgb_mr]
    movsd xmm1, [rsp + 8]
    mulsd xmm1, [rel f64_rgb_mg]
    addsd xmm0, xmm1
    movsd xmm1, [rsp + 16]
    mulsd xmm1, [rel f64_rgb_mb]
    addsd xmm0, xmm1
    movsd xmm1, [rel f64_cbrt_exp]
    call _css_pow_f64
    movsd [rsp + 32], xmm0      ; m_

    movsd xmm0, [rsp + 0]
    mulsd xmm0, [rel f64_rgb_sr]
    movsd xmm1, [rsp + 8]
    mulsd xmm1, [rel f64_rgb_sg]
    addsd xmm0, xmm1
    movsd xmm1, [rsp + 16]
    mulsd xmm1, [rel f64_rgb_sb]
    addsd xmm0, xmm1
    movsd xmm1, [rel f64_cbrt_exp]
    call _css_pow_f64
    movsd [rsp + 40], xmm0      ; s_

    ; L, a, b
    movsd xmm4, [rsp + 24]
    movsd xmm5, [rsp + 32]
    movsd xmm6, [rsp + 40]
    movsd xmm0, xmm4
    mulsd xmm0, [rel f64_lms_Ll]
    movsd xmm1, xmm5
    mulsd xmm1, [rel f64_lms_Lm]
    addsd xmm0, xmm1
    movsd xmm1, xmm6
    mulsd xmm1, [rel f64_lms_Ls]
    addsd xmm0, xmm1
    movsd [r12 + 0], xmm0

    movsd xmm0, xmm4
    mulsd xmm0, [rel f64_lms_al]
    movsd xmm1, xmm5
    mulsd xmm1, [rel f64_lms_am]
    addsd xmm0, xmm1
    movsd xmm1, xmm6
    mulsd xmm1, [rel f64_lms_as]
    addsd xmm0, xmm1
    movsd [r12 + 8], xmm0

    movsd xmm0, xmm4
    mulsd xmm0, [rel f64_lms_bl2]
    movsd xmm1, xmm5
    mulsd xmm1, [rel f64_lms_bm2]
    addsd xmm0, xmm1
    movsd xmm1, xmm6
    mulsd xmm1, [rel f64_lms_bs2]
    addsd xmm0, xmm1
    movsd [r12 + 16], xmm0

    add rsp, 56
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _css_parse_angle_deg(rdi=ptr, rsi=len) -> xmm0=degrees, rax=consumed (0 fail)
; Parses float + optional deg/rad/grad/turn suffix, returning degrees.
; ============================================================================
_css_parse_angle_deg:
    push rbx
    push r12
    sub rsp, 24
    mov rbx, rdi
    mov r12, rsi
    call _css_parse_f64
    test rax, rax
    jz .fail
    movsd [rsp], xmm0
    mov [rsp + 8], rax
    lea r8, [rbx + rax]
    mov r9, r12
    sub r9, rax
    ; Check 4-char units: turn, grad
    cmp r9, 4
    jb .chk3
    mov rdi, r8
    lea rsi, [rel cv_turn]
    mov edx, 4
    call str_casecmp
    test rax, rax
    jz .is_turn
    mov rdi, r8
    lea rsi, [rel cv_grad]
    mov edx, 4
    call str_casecmp
    test rax, rax
    jz .is_grad
.chk3:
    cmp r9, 3
    jb .bare
    mov rdi, r8
    lea rsi, [rel cv_deg]
    mov edx, 3
    call str_casecmp
    test rax, rax
    jz .is_deg
    mov rdi, r8
    lea rsi, [rel cv_rad]
    mov edx, 3
    call str_casecmp
    test rax, rax
    jz .is_rad
.bare:
    movsd xmm0, [rsp]
    mov rax, [rsp + 8]
    jmp .done
.is_deg:
    movsd xmm0, [rsp]
    mov rax, [rsp + 8]
    add rax, 3
    jmp .done
.is_rad:
    movsd xmm0, [rsp]
    mulsd xmm0, [rel f64_rad_to_deg]
    mov rax, [rsp + 8]
    add rax, 3
    jmp .done
.is_grad:
    movsd xmm0, [rsp]
    mulsd xmm0, [rel f64_grad_to_deg]
    mov rax, [rsp + 8]
    add rax, 4
    jmp .done
.is_turn:
    movsd xmm0, [rsp]
    mulsd xmm0, [rel f64_360]
    mov rax, [rsp + 8]
    add rax, 4
    jmp .done
.fail:
    xor eax, eax
    xorpd xmm0, xmm0
.done:
    add rsp, 24
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _css_parse_alpha_tail(rdi=ptr, rsi=len) -> xmm0=alpha[0..1], eax=1 ok/0 fail
; Parses optional ", a" or "/ a" (float or %) up to ')' or end.
; If only whitespace + ')' remains, returns 1.0 and ok=1.
; ============================================================================
_css_parse_alpha_tail:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    xor rcx, rcx
.ws1:
    cmp rcx, r12
    jae .default_one
    movzx eax, byte [rbx + rcx]
    cmp al, ' '
    jbe .ws1_inc
    cmp al, ')'
    je .default_one
    cmp al, '/'
    je .got_sep
    cmp al, ','
    je .got_sep
    jmp .fail
.ws1_inc:
    inc rcx
    jmp .ws1
.got_sep:
    inc rcx
.ws2:
    cmp rcx, r12
    jae .default_one
    movzx eax, byte [rbx + rcx]
    cmp al, ' '
    jbe .ws2_inc
    cmp al, ')'
    je .default_one             ; e.g. rgb(64 71 86 / ) after missing var -> default 1.0
    jmp .parse_num
.ws2_inc:
    inc rcx
    jmp .ws2
.parse_num:
    lea rdi, [rbx + rcx]
    mov rsi, r12
    sub rsi, rcx
    push rcx
    call _css_parse_f64
    pop rcx
    test rax, rax
    jz .fail
    add rcx, rax
    cmp rcx, r12
    jae .clamp
    cmp byte [rbx + rcx], '%'
    jne .clamp
    divsd xmm0, [rel f64_hundred]
    inc rcx
.clamp:
    ucomisd xmm0, [rel f64_zero]
    ja .c_hi
    xorpd xmm0, xmm0
.c_hi:
    ucomisd xmm0, [rel f64_one]
    jb .tail_chk
    movsd xmm0, [rel f64_one]
.tail_chk:
    cmp rcx, r12
    jae .ok
    movzx eax, byte [rbx + rcx]
    cmp al, ' '
    jbe .tc_inc
    cmp al, ')'
    je .ok
    jmp .fail
.tc_inc:
    inc rcx
    jmp .tail_chk
.default_one:
    movsd xmm0, [rel f64_one]
.ok:
    mov eax, 1
    pop r12
    pop rbx
    ret
.fail:
    xor eax, eax
    xorpd xmm0, xmm0
    pop r12
    pop rbx
    ret

; ============================================================================
; css_parse_color(rdi=str_ptr, rsi=str_len, rdx=out_argb_ptr) -> rax = 1 ok, 0 fail
; Supports #rgb, #rgba, #rrggbb, #rrggbbaa, rgb/rgba (comma & space + / alpha),
; hsl/hsla (comma & space + / alpha), oklch, oklab, color-mix, currentColor,
; transparent, 91 named colors, and inline var(--...) expansion!
; ============================================================================
css_parse_color:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 344                ; [rsp+0..63]=scratch f64/dwords, [rsp+64..319]=var_buf[256]
    mov rbx, rdx                ; out_argb_ptr

    call strip_important_strict
    cmp ecx, -1
    je .fail
    mov r12, rax                ; str_ptr
    mov r13, rdx                ; str_len
    test r13, r13
    jz .fail

    ; Expand var(...) if present inside direct css_parse_color call
    cmp r13, 5
    jb .no_var_exp
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cv_var_lp]
    mov ecx, 4
    call str_find_substr_ci
    test rax, rax
    js .no_var_exp
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rsp + 64]
    mov ecx, 255
    call css_expand_vars
    lea rdi, [rsp + 64]
    mov rsi, rax
    call trim_ws
    mov r12, rax
    mov r13, rdx
    test r13, r13
    jz .fail
.no_var_exp:

    cmp byte [r12], '#'
    je .hex

    ; Check currentColor
    cmp r13, 12
    jne .chk_fns
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cv_currentcolor]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jz .chk_fns
    mov rcx, [rel g_css_cur_node_ptr]
    test rcx, rcx
    jz .cc_def
    or byte [rcx + NODE_STYLE_FLAGS], SFLAG_CURRENT_COLOR
    mov eax, [rcx + NODE_STYLE_FG]
    jmp .ok
.cc_def:
    mov eax, 0xFF000000
    jmp .ok

.chk_fns:
    cmp r13, 6
    jb .named
    ; rgb( / rgba(
    mov rdi, r12
    lea rsi, [rel cv_rgb]
    mov edx, 4
    call str_casecmp
    test rax, rax
    jz .parse_rgb
    mov rdi, r12
    lea rsi, [rel cv_rgba]
    mov edx, 5
    call str_casecmp
    test rax, rax
    jz .parse_rgba
    ; hsl( / hsla(
    mov rdi, r12
    lea rsi, [rel cv_hsl]
    mov edx, 4
    call str_casecmp
    test rax, rax
    jz .parse_hsl
    mov rdi, r12
    lea rsi, [rel cv_hsla]
    mov edx, 5
    call str_casecmp
    test rax, rax
    jz .parse_hsla
    ; oklch( / oklab(
    cmp r13, 8
    jb .named
    mov rdi, r12
    lea rsi, [rel cv_oklch]
    mov edx, 6
    call str_casecmp
    test rax, rax
    jz .parse_oklch
    mov rdi, r12
    lea rsi, [rel cv_oklab]
    mov edx, 6
    call str_casecmp
    test rax, rax
    jz .parse_oklab
    ; color-mix(
    cmp r13, 12
    jb .named
    mov rdi, r12
    lea rsi, [rel cv_color_mix]
    mov edx, 10
    call str_casecmp
    test rax, rax
    jz .parse_color_mix
    jmp .named

; --- Hex colors: #rgb, #rgba, #rrggbb, #rrggbbaa ---
.hex:
    cmp r13, 4
    je .hex3
    cmp r13, 5
    je .hex4
    cmp r13, 7
    je .hex6
    cmp r13, 9
    je .hex8
    jmp .fail

.hex3:
    mov al, [r12 + 1]
    call hex_nibble
    test eax, eax
    js .fail
    imul r14d, eax, 17
    mov al, [r12 + 2]
    call hex_nibble
    test eax, eax
    js .fail
    imul r15d, eax, 17
    mov al, [r12 + 3]
    call hex_nibble
    test eax, eax
    js .fail
    imul eax, 17
    shl r14d, 16
    shl r15d, 8
    or eax, r14d
    or eax, r15d
    or eax, 0xFF000000
    jmp .ok

.hex4:
    mov al, [r12 + 1]
    call hex_nibble
    test eax, eax
    js .fail
    imul r14d, eax, 17
    mov al, [r12 + 2]
    call hex_nibble
    test eax, eax
    js .fail
    imul r15d, eax, 17
    mov al, [r12 + 3]
    call hex_nibble
    test eax, eax
    js .fail
    imul r8d, eax, 17
    mov al, [r12 + 4]
    call hex_nibble
    test eax, eax
    js .fail
    imul eax, 17
    shl eax, 24
    shl r14d, 16
    shl r15d, 8
    or eax, r14d
    or eax, r15d
    or eax, r8d
    jmp .ok

.hex6:
    xor ecx, ecx
    xor r14d, r14d
.h6_loop:
    cmp ecx, 6
    jae .h6_done
    mov al, [r12 + rcx + 1]
    call hex_nibble
    test eax, eax
    js .fail
    shl r14d, 4
    or r14d, eax
    inc ecx
    jmp .h6_loop
.h6_done:
    mov eax, r14d
    or eax, 0xFF000000
    jmp .ok

.hex8:
    xor ecx, ecx
    xor r14d, r14d
.h8_loop:
    cmp ecx, 8
    jae .h8_done
    mov al, [r12 + rcx + 1]
    call hex_nibble
    test eax, eax
    js .fail
    shl r14d, 4
    or r14d, eax
    inc ecx
    jmp .h8_loop
.h8_done:
    mov eax, r14d
    shl eax, 24
    shr r14d, 8
    or eax, r14d
    jmp .ok

; --- rgb(...) / rgba(...) (comma & CSS4 space + / alpha) ---
.parse_rgb:
    mov r14, 4
    jmp .rgb_common
.parse_rgba:
    mov r14, 5
.rgb_common:
    xor r15d, r15d              ; comp 0..2
.rgb_loop:
    cmp r15d, 3
    jae .rgb_alpha
.rgb_skip:
    cmp r14, r13
    jae .fail
    movzx eax, byte [r12 + r14]
    cmp al, ' '
    jbe .rgb_sinc
    cmp al, ','
    je .rgb_sinc
    jmp .rgb_num
.rgb_sinc:
    inc r14
    jmp .rgb_skip
.rgb_num:
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    call _css_parse_f64
    test rax, rax
    jz .fail
    add r14, rax
    cmp r14, r13
    jae .rgb_clamp
    cmp byte [r12 + r14], '%'
    jne .rgb_clamp
    mulsd xmm0, [rel f64_2_55]
    inc r14
.rgb_clamp:
    addsd xmm0, [rel f64_half]
    cvttsd2si eax, xmm0
    test eax, eax
    jns .rgb_hi
    xor eax, eax
.rgb_hi:
    cmp eax, 255
    jbe .rgb_st
    mov eax, 255
.rgb_st:
    mov [rsp + r15*4], eax
    inc r15d
    jmp .rgb_loop
.rgb_alpha:
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    call _css_parse_alpha_tail
    test eax, eax
    jz .fail
    mulsd xmm0, [rel f64_255]
    addsd xmm0, [rel f64_half]
    cvttsd2si eax, xmm0
    shl eax, 24
    mov ecx, [rsp + 0]
    shl ecx, 16
    or eax, ecx
    mov ecx, [rsp + 4]
    shl ecx, 8
    or eax, ecx
    or eax, [rsp + 8]
    jmp .ok

; --- hsl(...) / hsla(...) (comma & CSS4 space + / alpha) ---
.parse_hsl:
    mov r14, 4
    jmp .hsl_common
.parse_hsla:
    mov r14, 5
.hsl_common:
    ; 1. Hue angle
.hsl_ws0:
    cmp r14, r13
    jae .fail
    cmp byte [r12 + r14], ' '
    ja .hsl_h
    inc r14
    jmp .hsl_ws0
.hsl_h:
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    call _css_parse_angle_deg
    test rax, rax
    jz .fail
    add r14, rax
    ; Normalize H into [0, 360)
.hsl_h_neg:
    ucomisd xmm0, [rel f64_zero]
    jae .hsl_h_hi
    addsd xmm0, [rel f64_360]
    jmp .hsl_h_neg
.hsl_h_hi:
    ucomisd xmm0, [rel f64_360]
    jb .hsl_h_ok
    subsd xmm0, [rel f64_360]
    jmp .hsl_h_hi
.hsl_h_ok:
    movsd [rsp + 0], xmm0       ; H in [0, 360)

    ; 2. S and L (indices 1, 2)
    mov r15d, 1
.hsl_sl:
    cmp r15d, 3
    jae .hsl_alpha
.hsl_skip:
    cmp r14, r13
    jae .fail
    movzx eax, byte [r12 + r14]
    cmp al, ' '
    jbe .hsl_sinc
    cmp al, ','
    je .hsl_sinc
    jmp .hsl_num
.hsl_sinc:
    inc r14
    jmp .hsl_skip
.hsl_num:
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    call _css_parse_f64
    test rax, rax
    jz .fail
    add r14, rax
    cmp r14, r13
    jae .hsl_pct
    cmp byte [r12 + r14], '%'
    jne .hsl_pct
    inc r14
.hsl_pct:
    divsd xmm0, [rel f64_hundred]
    ucomisd xmm0, [rel f64_zero]
    ja .hsl_c1
    xorpd xmm0, xmm0
.hsl_c1:
    ucomisd xmm0, [rel f64_one]
    jb .hsl_st
    movsd xmm0, [rel f64_one]
.hsl_st:
    movsd [rsp + r15*8], xmm0
    inc r15d
    jmp .hsl_sl

.hsl_alpha:
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    call _css_parse_alpha_tail
    test eax, eax
    jz .fail
    movsd [rsp + 24], xmm0      ; alpha [0..1]

    ; Standard HSL -> sRGB
    ; C = (1 - |2*L - 1|) * S
    movsd xmm0, [rsp + 16]      ; L
    mulsd xmm0, [rel f64_two]
    subsd xmm0, [rel f64_one]
    movsd xmm7, [rel f64_abs_mask]
    andpd xmm0, xmm7
    movsd xmm1, [rel f64_one]
    subsd xmm1, xmm0
    mulsd xmm1, [rsp + 8]       ; xmm1 = C

    ; H' = H / 60.0 -> sextant = floor(H'), X = C * (1 - |(H' mod 2) - 1|)
    movsd xmm2, [rsp + 0]
    divsd xmm2, [rel f64_sixty] ; H' in [0, 6)
    cvttsd2si ecx, xmm2         ; sextant 0..5
    movsd xmm3, xmm2
    mov eax, ecx
    and eax, ~1                 ; even floor
    cvtsi2sd xmm4, eax
    subsd xmm3, xmm4            ; H' mod 2 in [0, 2)
    subsd xmm3, [rel f64_one]
    movsd xmm7, [rel f64_abs_mask]
    andpd xmm3, xmm7
    movsd xmm4, [rel f64_one]
    subsd xmm4, xmm3
    mulsd xmm4, xmm1            ; xmm4 = X

    ; m = L - C/2
    movsd xmm5, xmm1
    mulsd xmm5, [rel f64_half]
    movsd xmm6, [rsp + 16]
    subsd xmm6, xmm5            ; xmm6 = m

    ; Select (r', g', b') in (xmm0, xmm2, xmm3)
    xorpd xmm7, xmm7
    cmp ecx, 0
    je .hs0
    cmp ecx, 1
    je .hs1
    cmp ecx, 2
    je .hs2
    cmp ecx, 3
    je .hs3
    cmp ecx, 4
    je .hs4
    ; sextant 5: (C, 0, X)
    movsd xmm0, xmm1
    movsd xmm2, xmm7
    movsd xmm3, xmm4
    jmp .hsl_pack
.hs0:
    movsd xmm0, xmm1
    movsd xmm2, xmm4
    movsd xmm3, xmm7
    jmp .hsl_pack
.hs1:
    movsd xmm0, xmm4
    movsd xmm2, xmm1
    movsd xmm3, xmm7
    jmp .hsl_pack
.hs2:
    movsd xmm0, xmm7
    movsd xmm2, xmm1
    movsd xmm3, xmm4
    jmp .hsl_pack
.hs3:
    movsd xmm0, xmm7
    movsd xmm2, xmm4
    movsd xmm3, xmm1
    jmp .hsl_pack
.hs4:
    movsd xmm0, xmm4
    movsd xmm2, xmm7
    movsd xmm3, xmm1
.hsl_pack:
    addsd xmm0, xmm6
    addsd xmm2, xmm6
    addsd xmm3, xmm6
    mulsd xmm0, [rel f64_255]
    addsd xmm0, [rel f64_half]
    cvttsd2si r8d, xmm0
    mulsd xmm2, [rel f64_255]
    addsd xmm2, [rel f64_half]
    cvttsd2si r9d, xmm2
    mulsd xmm3, [rel f64_255]
    addsd xmm3, [rel f64_half]
    cvttsd2si r10d, xmm3
    movsd xmm0, [rsp + 24]
    mulsd xmm0, [rel f64_255]
    addsd xmm0, [rel f64_half]
    cvttsd2si eax, xmm0
    shl eax, 24
    shl r8d, 16
    shl r9d, 8
    or eax, r8d
    or eax, r9d
    or eax, r10d
    jmp .ok

; --- oklch(L C H [/ a]) ---
.parse_oklch:
    mov r14, 6
    ; 1. L (0..1 or 0%..100%)
    call .ok_skip_ws
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    call _css_parse_f64
    test rax, rax
    jz .fail
    add r14, rax
    cmp r14, r13
    jae .oklch_L
    cmp byte [r12 + r14], '%'
    jne .oklch_L
    divsd xmm0, [rel f64_hundred]
    inc r14
.oklch_L:
    movsd [rsp + 0], xmm0       ; L
    ; 2. C (0..0.4 or %)
    call .ok_skip_ws
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    call _css_parse_f64
    test rax, rax
    jz .fail
    add r14, rax
    cmp r14, r13
    jae .oklch_C
    cmp byte [r12 + r14], '%'
    jne .oklch_C
    mulsd xmm0, [rel f64_0_004]
    inc r14
.oklch_C:
    movsd [rsp + 8], xmm0       ; C
    ; 3. H (angle or "none")
    call .ok_skip_ws
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    cmp rsi, 4
    jb .oklch_h_num
    push rdi
    lea rsi, [rel cv_none]
    mov edx, 4
    call str_casecmp
    pop rdi
    test rax, rax
    jnz .oklch_h_num
    add r14, 4
    xorpd xmm0, xmm0
    jmp .oklch_H
.oklch_h_num:
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    call _css_parse_angle_deg
    test rax, rax
    jz .fail
    add r14, rax
.oklch_H:
    movsd [rsp + 16], xmm0      ; H deg
    ; 4. Optional / alpha
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    call _css_parse_alpha_tail
    test eax, eax
    jz .fail
    movsd [rsp + 24], xmm0      ; alpha

    movsd xmm0, [rsp + 16]
    call _css_sincos_deg        ; xmm0=sin(H), xmm1=cos(H)
    movsd xmm2, xmm0
    mulsd xmm2, [rsp + 8]       ; b = C * sin(H)
    mulsd xmm1, [rsp + 8]       ; a = C * cos(H)
    movsd xmm0, [rsp + 0]       ; L
    movsd xmm3, [rsp + 24]      ; alpha
    call _css_oklab_to_argb
    jmp .ok

; --- oklab(L a b [/ a]) ---
.parse_oklab:
    mov r14, 6
    ; 1. L
    call .ok_skip_ws
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    call _css_parse_f64
    test rax, rax
    jz .fail
    add r14, rax
    cmp r14, r13
    jae .oklab_L
    cmp byte [r12 + r14], '%'
    jne .oklab_L
    divsd xmm0, [rel f64_hundred]
    inc r14
.oklab_L:
    movsd [rsp + 0], xmm0
    ; 2. a
    call .ok_skip_ws
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    call _css_parse_f64
    test rax, rax
    jz .fail
    add r14, rax
    cmp r14, r13
    jae .oklab_a
    cmp byte [r12 + r14], '%'
    jne .oklab_a
    mulsd xmm0, [rel f64_0_004]
    inc r14
.oklab_a:
    movsd [rsp + 8], xmm0
    ; 3. b
    call .ok_skip_ws
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    call _css_parse_f64
    test rax, rax
    jz .fail
    add r14, rax
    cmp r14, r13
    jae .oklab_b
    cmp byte [r12 + r14], '%'
    jne .oklab_b
    mulsd xmm0, [rel f64_0_004]
    inc r14
.oklab_b:
    movsd [rsp + 16], xmm0
    ; 4. Optional / alpha
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    call _css_parse_alpha_tail
    test eax, eax
    jz .fail
    movsd xmm3, xmm0
    movsd xmm0, [rsp + 0]
    movsd xmm1, [rsp + 8]
    movsd xmm2, [rsp + 16]
    call _css_oklab_to_argb
    jmp .ok

.ok_skip_ws:
.okw_l:
    cmp r14, r13
    jae .okw_r
    cmp byte [r12 + r14], ' '
    ja .okw_r
    inc r14
    jmp .okw_l
.okw_r:
    ret

; --- color-mix(in srgb|oklch|oklab, col1 [p1%], col2 [p2%]) ---
.parse_color_mix:
    cmp dword [rel g_css_mix_depth], 4
    jae .fail
    cmp byte [r12 + r13 - 1], ')'
    jne .fail
    inc dword [rel g_css_mix_depth]
    lea rdi, [r12 + 10]         ; inside "color-mix(" .. ")"
    lea rsi, [r13 - 11]
    lea rdx, [rsp + 0]
    call _css_eval_color_mix
    dec dword [rel g_css_mix_depth]
    test eax, eax
    jz .fail
    mov eax, [rsp + 0]
    jmp .ok

; --- Named colors ---
.named:
    xor r14d, r14d
    lea r15, [rel named_colors]
.nloop:
    cmp r14d, NAMED_COLOR_COUNT
    jae .fail
    mov rax, r14
    shl rax, 4
    mov ecx, [r15 + rax + 12]
    cmp rcx, r13
    jne .nnext
    mov rdi, r12
    mov rsi, [r15 + rax]
    mov rdx, r13
    call str_casecmp
    test rax, rax
    jz .nhit
.nnext:
    inc r14d
    jmp .nloop
.nhit:
    mov rax, r14
    shl rax, 4
    mov eax, [r15 + rax + 8]
    jmp .ok

.ok:
    test rbx, rbx
    jz .ok_ret
    mov [rbx], eax
.ok_ret:
    mov eax, 1
    add rsp, 344
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

.fail:
    xor eax, eax
    add rsp, 344
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: _css_parse_mix_arg(rdi=ptr, rsi=len, rdx=out_argb, rcx=out_pct_f64, r8=out_has_pct) -> eax=1/0
; Parses "<color> [<pct>%]" or "[<pct>%] <color>".
; ============================================================================
_css_parse_mix_arg:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40                 ; [rsp+0]=out_argb, [rsp+8]=out_pct, [rsp+16]=out_has
    mov [rsp + 0], rdx
    mov [rsp + 8], rcx
    mov [rsp + 16], r8
    mov dword [r8], 0
    call trim_ws
    mov r12, rax
    mov r13, rdx
    test r13, r13
    jz .fail

    ; Try whole string as color first (no percentage)
    mov rdi, r12
    mov rsi, r13
    mov rdx, [rsp + 0]
    call css_parse_color
    test eax, eax
    jnz .ok

    ; Scan tokens at paren depth 0: one should end with '%', the other is color
    ; Split at last top-level space OR first top-level space
    xor r14, r14
    xor r15d, r15d              ; paren depth
    mov rbx, -1                 ; split pos
.find_sp:
    cmp r14, r13
    jae .got_sp
    movzx eax, byte [r12 + r14]
    cmp al, '('
    jne .fs_rp
    inc r15d
    jmp .fs_inc
.fs_rp:
    cmp al, ')'
    jne .fs_s
    test r15d, r15d
    jz .fs_inc
    dec r15d
    jmp .fs_inc
.fs_s:
    test r15d, r15d
    jnz .fs_inc
    cmp al, ' '
    ja .fs_inc
    mov rbx, r14                ; last top-level space
.fs_inc:
    inc r14
    jmp .find_sp

.got_sp:
    test rbx, rbx
    js .fail
    ; Try [0..rbx) as color and [rbx+1..r13) as pct%
    lea rdi, [r12 + rbx + 1]
    mov rsi, r13
    sub rsi, rbx
    dec rsi
    call trim_ws
    test rdx, rdx
    jz .try_lead_pct
    cmp byte [rax + rdx - 1], '%'
    jne .try_lead_pct
    mov rdi, rax
    lea rsi, [rdx - 1]
    call _css_parse_f64
    test rax, rax
    jz .try_lead_pct
    mov rcx, [rsp + 8]
    movsd [rcx], xmm0
    mov rdi, r12
    mov rsi, rbx
    mov rdx, [rsp + 0]
    call css_parse_color
    test eax, eax
    jz .fail
    mov r8, [rsp + 16]
    mov dword [r8], 1
    jmp .ok

.try_lead_pct:
    ; Try first token as pct% and rest as color
    xor rbx, rbx
.lp_sp:
    cmp rbx, r13
    jae .fail
    cmp byte [r12 + rbx], ' '
    jbe .lp_got
    inc rbx
    jmp .lp_sp
.lp_got:
    test rbx, rbx
    jz .fail
    cmp byte [r12 + rbx - 1], '%'
    jne .fail
    mov rdi, r12
    lea rsi, [rbx - 1]
    call _css_parse_f64
    test rax, rax
    jz .fail
    mov rcx, [rsp + 8]
    movsd [rcx], xmm0
    lea rdi, [r12 + rbx + 1]
    mov rsi, r13
    sub rsi, rbx
    dec rsi
    mov rdx, [rsp + 0]
    call css_parse_color
    test eax, eax
    jz .fail
    mov r8, [rsp + 16]
    mov dword [r8], 1
.ok:
    mov eax, 1
    jmp .ret
.fail:
    xor eax, eax
.ret:
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _css_eval_color_mix(rdi=inner_ptr, rsi=inner_len, rdx=out_argb) -> eax=1/0
; Evaluates color-mix(in srgb|oklch|oklab, col1 [p1%], col2 [p2%]).
; ============================================================================
_css_eval_color_mix:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 168                ; [rsp+0]=out_argb, [rsp+8]=c1_pos, [rsp+16]=c2_pos,
                                ; [rsp+24]=col1, [rsp+28]=col2, [rsp+32]=has1, [rsp+36]=has2,
                                ; [rsp+40]=p1(f64), [rsp+48]=p2(f64), [rsp+56]=use_oklab,
                                ; [rsp+64..87]=lab1[3], [rsp+96..119]=lab2[3],
                                ; [rsp+128]=w1(f64), [rsp+136]=w2(f64), [rsp+144]=am(f64)
    mov [rsp + 0], rdx
    mov r12, rdi
    mov r13, rsi

    ; Find 2 top-level commas (outside parens)
    xor r14, r14
    xor r15d, r15d              ; paren depth
    mov qword [rsp + 8], -1
    mov qword [rsp + 16], -1
.fc_loop:
    cmp r14, r13
    jae .fc_done
    movzx eax, byte [r12 + r14]
    cmp al, '('
    jne .fc_rp
    inc r15d
    jmp .fc_inc
.fc_rp:
    cmp al, ')'
    jne .fc_cm
    test r15d, r15d
    jz .fc_inc
    dec r15d
    jmp .fc_inc
.fc_cm:
    test r15d, r15d
    jnz .fc_inc
    cmp al, ','
    jne .fc_inc
    cmp qword [rsp + 8], -1
    jne .fc_2
    mov [rsp + 8], r14
    jmp .fc_inc
.fc_2:
    mov [rsp + 16], r14
    jmp .fc_done
.fc_inc:
    inc r14
    jmp .fc_loop
.fc_done:
    cmp qword [rsp + 8], -1
    je .fail
    cmp qword [rsp + 16], -1
    je .fail

    ; Check space arg0 starts with "in "
    mov rdi, r12
    mov rsi, [rsp + 8]
    call trim_ws
    cmp rdx, 4
    jb .fail
    push rax
    push rdx
    mov rdi, rax
    lea rsi, [rel cv_in_sp]
    mov edx, 3
    call str_casecmp
    pop rdx
    pop rdi
    test rax, rax
    jnz .fail
    mov dword [rsp + 56], 0     ; default srgb
    push rdi
    push rdx
    mov rsi, rdx
    lea rdx, [rel cv_oklch_kw]
    mov ecx, 5
    call str_find_substr_ci
    pop rdx
    pop rdi
    test rax, rax
    jns .set_ok
    mov rsi, rdx
    lea rdx, [rel cv_oklab_kw]
    mov ecx, 5
    call str_find_substr_ci
    test rax, rax
    js .parse_c1
.set_ok:
    mov dword [rsp + 56], 1

.parse_c1:
    mov rax, [rsp + 8]
    lea rdi, [r12 + rax + 1]
    mov rsi, [rsp + 16]
    sub rsi, rax
    dec rsi
    lea rdx, [rsp + 24]
    lea rcx, [rsp + 40]
    lea r8, [rsp + 32]
    call _css_parse_mix_arg
    test eax, eax
    jz .fail

    mov rax, [rsp + 16]
    lea rdi, [r12 + rax + 1]
    mov rsi, r13
    sub rsi, rax
    dec rsi
    lea rdx, [rsp + 28]
    lea rcx, [rsp + 48]
    lea r8, [rsp + 36]
    call _css_parse_mix_arg
    test eax, eax
    jz .fail

    ; Normalize percentages per CSS Color 5
    mov eax, [rsp + 32]
    mov ecx, [rsp + 36]
    test eax, eax
    jnz .h1_set
    test ecx, ecx
    jnz .only_h2
    ; Neither set -> 50 / 50
    movsd xmm0, [rel f64_hundred]
    mulsd xmm0, [rel f64_half]
    movsd [rsp + 40], xmm0
    movsd [rsp + 48], xmm0
    jmp .norm_pct
.only_h2:
    movsd xmm0, [rel f64_hundred]
    subsd xmm0, [rsp + 48]
    movsd [rsp + 40], xmm0
    jmp .norm_pct
.h1_set:
    test ecx, ecx
    jnz .norm_pct
    movsd xmm0, [rel f64_hundred]
    subsd xmm0, [rsp + 40]
    movsd [rsp + 48], xmm0

.norm_pct:
    movsd xmm0, [rsp + 40]      ; p1
    movsd xmm1, [rsp + 48]      ; p2
    movsd xmm2, xmm0
    addsd xmm2, xmm1            ; sum = p1 + p2
    ucomisd xmm2, [rel f64_zero]
    jbe .fail
    divsd xmm0, xmm2            ; w1
    divsd xmm1, xmm2            ; w2
    movsd [rsp + 128], xmm0
    movsd [rsp + 136], xmm1
    divsd xmm2, [rel f64_hundred]
    ucomisd xmm2, [rel f64_one]
    jb .am_ok
    movsd xmm2, [rel f64_one]
.am_ok:
    movsd [rsp + 144], xmm2     ; alpha_mult

    cmp dword [rsp + 56], 0
    jne .mix_oklab

    ; sRGB premultiplied mix
    mov eax, [rsp + 24]
    shr eax, 24
    cvtsi2sd xmm4, eax
    divsd xmm4, [rel f64_255]   ; a1
    mov eax, [rsp + 28]
    shr eax, 24
    cvtsi2sd xmm5, eax
    divsd xmm5, [rel f64_255]   ; a2
    mulsd xmm4, [rsp + 128]     ; a1 * w1
    mulsd xmm5, [rsp + 136]     ; a2 * w2
    movsd xmm6, xmm4
    addsd xmm6, xmm5            ; a_sum
    ucomisd xmm6, [rel f64_zero]
    ja .srgb_ch
    xor eax, eax
    jmp .store_res
.srgb_ch:
    ; R
    mov eax, [rsp + 24]
    shr eax, 16
    and eax, 0xFF
    cvtsi2sd xmm0, eax
    mulsd xmm0, xmm4
    mov eax, [rsp + 28]
    shr eax, 16
    and eax, 0xFF
    cvtsi2sd xmm1, eax
    mulsd xmm1, xmm5
    addsd xmm0, xmm1
    divsd xmm0, xmm6
    addsd xmm0, [rel f64_half]
    cvttsd2si r8d, xmm0
    ; G
    mov eax, [rsp + 24]
    shr eax, 8
    and eax, 0xFF
    cvtsi2sd xmm0, eax
    mulsd xmm0, xmm4
    mov eax, [rsp + 28]
    shr eax, 8
    and eax, 0xFF
    cvtsi2sd xmm1, eax
    mulsd xmm1, xmm5
    addsd xmm0, xmm1
    divsd xmm0, xmm6
    addsd xmm0, [rel f64_half]
    cvttsd2si r9d, xmm0
    ; B
    mov eax, [rsp + 24]
    and eax, 0xFF
    cvtsi2sd xmm0, eax
    mulsd xmm0, xmm4
    mov eax, [rsp + 28]
    and eax, 0xFF
    cvtsi2sd xmm1, eax
    mulsd xmm1, xmm5
    addsd xmm0, xmm1
    divsd xmm0, xmm6
    addsd xmm0, [rel f64_half]
    cvttsd2si r10d, xmm0
    ; A
    mulsd xmm6, [rsp + 144]
    mulsd xmm6, [rel f64_255]
    addsd xmm6, [rel f64_half]
    cvttsd2si eax, xmm6
    shl eax, 24
    shl r8d, 16
    shl r9d, 8
    or eax, r8d
    or eax, r9d
    or eax, r10d
    jmp .store_res

.mix_oklab:
    mov edi, [rsp + 24]
    lea rsi, [rsp + 64]
    call _css_argb_to_oklab
    mov edi, [rsp + 28]
    lea rsi, [rsp + 96]
    call _css_argb_to_oklab
    movsd xmm4, [rsp + 128]     ; w1
    movsd xmm5, [rsp + 136]     ; w2
    ; L
    movsd xmm0, [rsp + 64]
    mulsd xmm0, xmm4
    movsd xmm1, [rsp + 96]
    mulsd xmm1, xmm5
    addsd xmm0, xmm1
    ; a
    movsd xmm1, [rsp + 72]
    mulsd xmm1, xmm4
    movsd xmm2, [rsp + 104]
    mulsd xmm2, xmm5
    addsd xmm1, xmm2
    ; b
    movsd xmm2, [rsp + 80]
    mulsd xmm2, xmm4
    movsd xmm3, [rsp + 112]
    mulsd xmm3, xmm5
    addsd xmm2, xmm3
    ; alpha
    mov eax, [rsp + 24]
    shr eax, 24
    cvtsi2sd xmm3, eax
    divsd xmm3, [rel f64_255]
    mulsd xmm3, xmm4
    mov eax, [rsp + 28]
    shr eax, 24
    cvtsi2sd xmm6, eax
    divsd xmm6, [rel f64_255]
    mulsd xmm6, xmm5
    addsd xmm3, xmm6
    mulsd xmm3, [rsp + 144]
    call _css_oklab_to_argb

.store_res:
    mov rdx, [rsp + 0]
    mov [rdx], eax
    mov eax, 1
    jmp .ret
.fail:
    xor eax, eax
.ret:
    add rsp, 168
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: _css_cur_font_px() -> eax = active element font-size in px (default 16)
; ============================================================================
_css_cur_font_px:
    mov rcx, [rel g_css_cur_ext]
    test rcx, rcx
    jz .def
    mov eax, [rcx + CE_FONT_SIZE]
    test eax, eax
    jg .ret
.def:
    mov eax, 16
.ret:
    ret

; ============================================================================
; Internal: css_parse_atom_len_ex(rdi=ptr, rsi=len) -> rax=val, edx=kind
;   kind 0 = invalid
;   kind 1 = valid CSS length in px (signed in rax); unitless allowed ONLY for 0!
;   kind 2 = percentage (signed pct * 100 in rax, e.g. 10.638% -> 1064)
;   kind 3 = unitless non-zero number (signed val * 1000 in rax)
; Supports px, em, ex, ch, rem, vw, vh, dvh, svh, lvh, vmin, vmax, pt, mm, cm, in, %.
; ============================================================================
css_parse_atom_len_ex:
    push rbx
    push r12
    push r13
    push r14
    push r15
    call trim_ws
    mov r12, rax
    mov r13, rdx
    test r13, r13
    jz .inv

    xor rcx, rcx                ; pos = 0
    xor r14d, r14d              ; neg = 0
    movzx eax, byte [r12]
    cmp al, '-'
    jne .chk_plus
    mov r14d, 1
    inc rcx
    jmp .parse_int
.chk_plus:
    cmp al, '+'
    jne .parse_int
    inc rcx

.parse_int:
    xor rbx, rbx
    xor r15d, r15d
.int_loop:
    cmp rcx, r13
    jae .chk_dot
    movzx eax, byte [r12 + rcx]
    sub eax, '0'
    cmp eax, 9
    ja .chk_dot
    mov r15d, 1
    cmp rbx, 1000000
    jae .int_inc
    imul rbx, 10
    add rbx, rax
.int_inc:
    inc rcx
    jmp .int_loop

.chk_dot:
    xor r8, r8
    cmp rcx, r13
    jae .digits_done
    cmp byte [r12 + rcx], '.'
    jne .digits_done
    inc rcx
    mov r9d, 100
.frac_loop:
    cmp rcx, r13
    jae .digits_done
    movzx eax, byte [r12 + rcx]
    sub eax, '0'
    cmp eax, 9
    ja .digits_done
    mov r15d, 1
    test r9d, r9d
    jz .frac_inc
    imul eax, r9d
    add r8, rax
    mov eax, r9d
    xor edx, edx
    mov r10d, 10
    div r10d
    mov r9d, eax
.frac_inc:
    inc rcx
    jmp .frac_loop

.digits_done:
    test r15d, r15d
    jz .inv
    imul rbx, 1000
    add rbx, r8                 ; rbx = abs(val) * 1000

    mov r9, r13
    sub r9, rcx
    lea r10, [r12 + rcx]

    test r9, r9
    jz .unitless
    cmp r9, 1
    je .unit1
    cmp r9, 2
    je .unit2
    cmp r9, 3
    je .unit3
    cmp r9, 4
    je .unit4
    jmp .inv

.unitless:
    test rbx, rbx
    jnz .ret_unitless_nz
    xor eax, eax
    mov edx, 1                  ; 0 without unit is valid 0px
    jmp .done
.ret_unitless_nz:
    mov rax, rbx
    test r14d, r14d
    jz .ru_pos
    neg rax
.ru_pos:
    mov edx, 3
    jmp .done

.unit1:
    cmp byte [r10], '%'
    jne .inv
    lea rax, [rbx + 5]
    xor edx, edx
    mov rcx, 10
    div rcx
    test r14d, r14d
    jz .u1_pos
    neg rax
.u1_pos:
    mov edx, 2
    jmp .done

.unit2:
    mov rdi, r10
    lea rsi, [rel cv_px]
    mov edx, 2
    call str_casecmp
    test rax, rax
    jz .is_px
    mov rdi, r10
    lea rsi, [rel cv_em]
    mov edx, 2
    call str_casecmp
    test rax, rax
    jz .is_em
    mov rdi, r10
    lea rsi, [rel cv_ex]
    mov edx, 2
    call str_casecmp
    test rax, rax
    jz .is_ex
    mov rdi, r10
    lea rsi, [rel cv_ch]
    mov edx, 2
    call str_casecmp
    test rax, rax
    jz .is_ch
    mov rdi, r10
    lea rsi, [rel cv_vw]
    mov edx, 2
    call str_casecmp
    test rax, rax
    jz .is_vw
    mov rdi, r10
    lea rsi, [rel cv_vh]
    mov edx, 2
    call str_casecmp
    test rax, rax
    jz .is_vh
    mov rdi, r10
    lea rsi, [rel cv_pt]
    mov edx, 2
    call str_casecmp
    test rax, rax
    jz .is_pt
    mov rdi, r10
    lea rsi, [rel cv_mm]
    mov edx, 2
    call str_casecmp
    test rax, rax
    jz .is_mm
    mov rdi, r10
    lea rsi, [rel cv_cm]
    mov edx, 2
    call str_casecmp
    test rax, rax
    jz .is_cm
    mov rdi, r10
    lea rsi, [rel cv_in]
    mov edx, 2
    call str_casecmp
    test rax, rax
    jz .is_in
    jmp .inv

.unit3:
    mov rdi, r10
    lea rsi, [rel cv_rem]
    mov edx, 3
    call str_casecmp
    test rax, rax
    jz .is_rem
    mov rdi, r10
    lea rsi, [rel cv_dvh]
    mov edx, 3
    call str_casecmp
    test rax, rax
    jz .is_vh
    mov rdi, r10
    lea rsi, [rel cv_svh]
    mov edx, 3
    call str_casecmp
    test rax, rax
    jz .is_vh
    mov rdi, r10
    lea rsi, [rel cv_lvh]
    mov edx, 3
    call str_casecmp
    test rax, rax
    jz .is_vh
    jmp .inv

.unit4:
    mov rdi, r10
    lea rsi, [rel cv_vmin]
    mov edx, 4
    call str_casecmp
    test rax, rax
    jz .is_vmin
    mov rdi, r10
    lea rsi, [rel cv_vmax]
    mov edx, 4
    call str_casecmp
    test rax, rax
    jz .is_vmax
    jmp .inv

.is_rem:
    mov eax, [rel g_css_root_font_px]
    test eax, eax
    jg .is_rem_ok
    mov eax, 16
.is_rem_ok:
    imul rax, rbx
    jmp .div1000
.is_px:
    mov rax, rbx
    jmp .div1000
.is_em:
    call _css_cur_font_px
    imul rax, rbx
    jmp .div1000
.is_ex:
    call _css_cur_font_px
    imul rax, 50
    imul rax, rbx
    add rax, 50000
    xor edx, edx
    mov rcx, 100000
    div rcx
    jmp .apply_sign
.is_ch:
    call _css_cur_font_px
    imul rax, 55
    imul rax, rbx
    add rax, 50000
    xor edx, edx
    mov rcx, 100000
    div rcx
    jmp .apply_sign
.is_vw:
    call _css_vp_w
    imul rax, rbx
    add rax, 50000
    xor edx, edx
    mov rcx, 100000
    div rcx
    jmp .apply_sign
.is_vh:
    call _css_vp_h
    imul rax, rbx
    add rax, 50000
    xor edx, edx
    mov rcx, 100000
    div rcx
    jmp .apply_sign
.is_vmin:
    call _css_vp_w
    mov r8d, eax
    call _css_vp_h
    cmp eax, r8d
    jle .vm_ok
    mov eax, r8d
.vm_ok:
    imul rax, rbx
    add rax, 50000
    xor edx, edx
    mov rcx, 100000
    div rcx
    jmp .apply_sign
.is_vmax:
    call _css_vp_w
    mov r8d, eax
    call _css_vp_h
    cmp eax, r8d
    jge .vx_ok
    mov eax, r8d
.vx_ok:
    imul rax, rbx
    add rax, 50000
    xor edx, edx
    mov rcx, 100000
    div rcx
    jmp .apply_sign
.is_pt:
    imul rax, rbx, 4
    add rax, 1500
    xor edx, edx
    mov rcx, 3000
    div rcx
    jmp .apply_sign
.is_mm:
    imul rax, rbx, 378
    add rax, 50000
    xor edx, edx
    mov rcx, 100000
    div rcx
    jmp .apply_sign
.is_cm:
    imul rax, rbx, 378
    add rax, 5000
    xor edx, edx
    mov rcx, 10000
    div rcx
    jmp .apply_sign
.is_in:
    imul rax, rbx, 96
.div1000:
    add rax, 500
    xor edx, edx
    mov rcx, 1000
    div rcx
.apply_sign:
    test r14d, r14d
    jz .ret_px
    neg rax
.ret_px:
    mov edx, 1
    jmp .done

.inv:
    xor eax, eax
    xor edx, edx
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _css_is_math_fn(rdi=ptr, rsi=len) -> eax = 0(no), 1(calc), 2(min), 3(max), 4(clamp)
; ============================================================================
_css_is_math_fn:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    cmp r12, 5
    jb .no
    cmp byte [rbx + r12 - 1], ')'
    jne .no
    mov rdi, rbx
    lea rsi, [rel cv_mod_lp]
    mov edx, 4
    call str_casecmp
    test rax, rax
    jz .is_mod
    mov rdi, rbx
    lea rsi, [rel cv_min_lp]
    mov edx, 4
    call str_casecmp
    test rax, rax
    jz .is_min
    mov rdi, rbx
    lea rsi, [rel cv_max_lp]
    mov edx, 4
    call str_casecmp
    test rax, rax
    jz .is_max
    cmp r12, 6
    jb .no
    mov rdi, rbx
    lea rsi, [rel cv_calc_lp]
    mov edx, 5
    call str_casecmp
    test rax, rax
    jz .is_calc
    cmp r12, 7
    jb .no
    mov rdi, rbx
    lea rsi, [rel cv_clamp_lp]
    mov edx, 6
    call str_casecmp
    test rax, rax
    jz .is_clamp
.no:
    xor eax, eax
    pop r12
    pop rbx
    ret
.is_calc:
    mov eax, 1
    pop r12
    pop rbx
    ret
.is_min:
    mov eax, 2
    pop r12
    pop rbx
    ret
.is_max:
    mov eax, 3
    pop r12
    pop rbx
    ret
.is_clamp:
    mov eax, 4
    pop r12
    pop rbx
    ret
.is_mod:
    mov eax, 5
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _css_eval_math_add(rdi=ptr, rsi=len) -> xmm0=val, eax=1 ok / 0 fail
; Recursive-descent CSS math evaluator supporting calc/min/max/clamp, (), + - * /.
; ============================================================================
_css_eval_math_add:
    cmp dword [rel g_css_math_depth], 16
    jae .fail_d
    inc dword [rel g_css_math_depth]
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24
    call trim_ws
    mov r12, rax
    mov r13, rdx
    test r13, r13
    jz .fail

    ; Find rightmost binary '+' or '-' at paren depth 0
    mov r14, -1
    xor rbx, rbx
    xor ecx, ecx                ; paren depth
.scan:
    cmp rbx, r13
    jae .scan_done
    movzx eax, byte [r12 + rbx]
    cmp al, '('
    jne .s_rp
    inc ecx
    jmp .s_inc
.s_rp:
    cmp al, ')'
    jne .s_op
    test ecx, ecx
    jz .s_inc
    dec ecx
    jmp .s_inc
.s_op:
    test ecx, ecx
    jnz .s_inc
    cmp al, '+'
    je .chk_bin
    cmp al, '-'
    jne .s_inc
.chk_bin:
    ; Binary +/- must have rbx > 0 and either whitespace on left or ')'/alnum on left + whitespace on right
    test rbx, rbx
    jz .s_inc
    lea rdx, [rbx + 1]
    cmp rdx, r13
    jae .s_inc
    cmp byte [r12 + rbx - 1], ' '
    ja .s_inc
    cmp byte [r12 + rbx + 1], ' '
    ja .s_inc
    mov r14, rbx
.s_inc:
    inc rbx
    jmp .scan

.scan_done:
    test r14, r14
    js .mul_only
    movzx r15d, byte [r12 + r14]
    mov rdi, r12
    mov rsi, r14
    call _css_eval_math_add
    test eax, eax
    jz .fail
    movsd [rsp], xmm0
    lea rdi, [r12 + r14 + 1]
    mov rsi, r13
    sub rsi, r14
    dec rsi
    call _css_eval_math_mul
    test eax, eax
    jz .fail
    movsd xmm1, xmm0
    movsd xmm0, [rsp]
    cmp r15b, '+'
    je .do_add
    subsd xmm0, xmm1
    jmp .ok
.do_add:
    addsd xmm0, xmm1
    jmp .ok

.mul_only:
    mov rdi, r12
    mov rsi, r13
    call _css_eval_math_mul
    jmp .ret

.ok:
    mov eax, 1
    jmp .ret
.fail:
    xor eax, eax
    xorpd xmm0, xmm0
.ret:
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    dec dword [rel g_css_math_depth]
    ret
.fail_d:
    xor eax, eax
    xorpd xmm0, xmm0
    ret

; ============================================================================
; Internal: _css_eval_math_mul(rdi=ptr, rsi=len) -> xmm0=val, eax=1/0
; ============================================================================
_css_eval_math_mul:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24
    call trim_ws
    mov r12, rax
    mov r13, rdx
    test r13, r13
    jz .fail

    mov r14, -1
    xor rbx, rbx
    xor ecx, ecx
.scan:
    cmp rbx, r13
    jae .scan_done
    movzx eax, byte [r12 + rbx]
    cmp al, '('
    jne .s_rp
    inc ecx
    jmp .s_inc
.s_rp:
    cmp al, ')'
    jne .s_op
    test ecx, ecx
    jz .s_inc
    dec ecx
    jmp .s_inc
.s_op:
    test ecx, ecx
    jnz .s_inc
    cmp al, '*'
    je .mark
    cmp al, '/'
    jne .s_inc
.mark:
    mov r14, rbx
.s_inc:
    inc rbx
    jmp .scan

.scan_done:
    test r14, r14
    js .prim
    movzx r15d, byte [r12 + r14]
    mov rdi, r12
    mov rsi, r14
    call _css_eval_math_mul
    test eax, eax
    jz .fail
    movsd [rsp], xmm0
    lea rdi, [r12 + r14 + 1]
    mov rsi, r13
    sub rsi, r14
    dec rsi
    call _css_eval_math_primary
    test eax, eax
    jz .fail
    movsd xmm1, xmm0
    movsd xmm0, [rsp]
    cmp r15b, '*'
    je .do_mul
    ucomisd xmm1, [rel f64_zero]
    je .fail
    divsd xmm0, xmm1
    jmp .ok
.do_mul:
    mulsd xmm0, xmm1
    jmp .ok

.prim:
    mov rdi, r12
    mov rsi, r13
    call _css_eval_math_primary
    jmp .ret

.ok:
    mov eax, 1
    jmp .ret
.fail:
    xor eax, eax
    xorpd xmm0, xmm0
.ret:
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _css_eval_math_primary(rdi=ptr, rsi=len) -> xmm0=val, eax=1/0
; ============================================================================
_css_eval_math_primary:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40
    call trim_ws
    mov r12, rax
    mov r13, rdx
    test r13, r13
    jz .fail

    ; Check parenthesized group "( ... )"
    cmp byte [r12], '('
    jne .chk_fn
    cmp byte [r12 + r13 - 1], ')'
    jne .chk_fn
    lea rdi, [r12 + 1]
    lea rsi, [r13 - 2]
    call _css_eval_math_add
    jmp .ret

.chk_fn:
    mov rdi, r12
    mov rsi, r13
    call _css_is_math_fn
    test eax, eax
    jz .atom
    cmp eax, 1
    je .fn_calc
    cmp eax, 2
    je .fn_min
    cmp eax, 3
    je .fn_max
    cmp eax, 5
    je .fn_mod
    jmp .fn_clamp

.fn_mod:
    ; CSS Values 4: mod(a, b) = a - floor(a / b) * b
    lea r12, [r12 + 4]
    sub r13, 5
    xor rbx, rbx
    xor ecx, ecx
    mov r14, -1
.md_scan:
    cmp rbx, r13
    jae .md_got
    movzx eax, byte [r12 + rbx]
    cmp al, '('
    jne .md_rp
    inc ecx
    jmp .md_inc
.md_rp:
    cmp al, ')'
    jne .md_cm
    test ecx, ecx
    jz .md_inc
    dec ecx
    jmp .md_inc
.md_cm:
    test ecx, ecx
    jnz .md_inc
    cmp al, ','
    jne .md_inc
    mov r14, rbx
    jmp .md_got
.md_inc:
    inc rbx
    jmp .md_scan
.md_got:
    test r14, r14
    js .fail
    mov rdi, r12
    mov rsi, r14
    call _css_eval_math_add
    test eax, eax
    jz .fail
    movsd [rsp + 0], xmm0       ; a
    lea rdi, [r12 + r14 + 1]
    mov rsi, r13
    sub rsi, r14
    dec rsi
    call _css_eval_math_add
    test eax, eax
    jz .fail
    ucomisd xmm0, [rel f64_zero]
    je .fail
    movsd xmm1, [rsp + 0]       ; a
    movsd xmm2, xmm1
    divsd xmm2, xmm0            ; a / b
    cvttsd2si rax, xmm2         ; trunc(a / b)
    cvtsi2sd xmm3, rax
    ucomisd xmm2, xmm3
    jae .md_fl_ok
    dec rax
    cvtsi2sd xmm3, rax
.md_fl_ok:
    mulsd xmm3, xmm0            ; floor(a/b) * b
    subsd xmm1, xmm3            ; a - floor(a/b) * b
    movsd xmm0, xmm1
    mov eax, 1
    jmp .ret

.fn_calc:
    lea rdi, [r12 + 5]
    lea rsi, [r13 - 6]
    call _css_eval_math_add
    jmp .ret

.fn_min:
    mov r15d, 0                 ; mode 0 = min
    jmp .fn_minmax
.fn_max:
    mov r15d, 1                 ; mode 1 = max
.fn_minmax:
    lea r12, [r12 + 4]
    sub r13, 5
    xor rbx, rbx                ; pos
    xor r14d, r14d              ; has_best
.mm_loop:
    cmp rbx, r13
    jae .mm_done
    mov r8, rbx                 ; arg_start
    xor ecx, ecx
.mm_scan:
    cmp rbx, r13
    jae .mm_arg
    movzx eax, byte [r12 + rbx]
    cmp al, '('
    jne .mm_rp
    inc ecx
    jmp .mm_inc
.mm_rp:
    cmp al, ')'
    jne .mm_cm
    test ecx, ecx
    jz .mm_inc
    dec ecx
    jmp .mm_inc
.mm_cm:
    test ecx, ecx
    jnz .mm_inc
    cmp al, ','
    je .mm_arg
.mm_inc:
    inc rbx
    jmp .mm_scan
.mm_arg:
    push rbx
    lea rdi, [r12 + r8]
    mov rsi, rbx
    sub rsi, r8
    call _css_eval_math_add
    pop rbx
    cmp rbx, r13
    jae .mm_noinc
    inc rbx                     ; skip ','
.mm_noinc:
    test eax, eax
    jz .fail
    test r14d, r14d
    jnz .mm_cmp
    movsd [rsp], xmm0
    mov r14d, 1
    jmp .mm_loop
.mm_cmp:
    movsd xmm1, [rsp]
    test r15d, r15d
    jnz .mm_do_max
    minsd xmm1, xmm0
    jmp .mm_st
.mm_do_max:
    maxsd xmm1, xmm0
.mm_st:
    movsd [rsp], xmm1
    jmp .mm_loop
.mm_done:
    test r14d, r14d
    jz .fail
    movsd xmm0, [rsp]
    mov eax, 1
    jmp .ret

.fn_clamp:
    ; clamp(lo, val, hi) -> split into 3 comma args
    lea r12, [r12 + 6]
    sub r13, 7
    mov qword [rsp + 24], -1    ; c1
    mov qword [rsp + 32], -1    ; c2
    xor rbx, rbx
    xor ecx, ecx
.cl_scan:
    cmp rbx, r13
    jae .cl_got
    movzx eax, byte [r12 + rbx]
    cmp al, '('
    jne .cl_rp
    inc ecx
    jmp .cl_inc
.cl_rp:
    cmp al, ')'
    jne .cl_cm
    test ecx, ecx
    jz .cl_inc
    dec ecx
    jmp .cl_inc
.cl_cm:
    test ecx, ecx
    jnz .cl_inc
    cmp al, ','
    jne .cl_inc
    cmp qword [rsp + 24], -1
    jne .cl_c2
    mov [rsp + 24], rbx
    jmp .cl_inc
.cl_c2:
    mov [rsp + 32], rbx
    jmp .cl_got
.cl_inc:
    inc rbx
    jmp .cl_scan
.cl_got:
    cmp qword [rsp + 24], -1
    je .fail
    cmp qword [rsp + 32], -1
    je .fail
    mov rdi, r12
    mov rsi, [rsp + 24]
    call _css_eval_math_add
    test eax, eax
    jz .fail
    movsd [rsp + 0], xmm0       ; lo
    mov rax, [rsp + 24]
    lea rdi, [r12 + rax + 1]
    mov rsi, [rsp + 32]
    sub rsi, rax
    dec rsi
    call _css_eval_math_add
    test eax, eax
    jz .fail
    movsd [rsp + 8], xmm0       ; val
    mov rax, [rsp + 32]
    lea rdi, [r12 + rax + 1]
    mov rsi, r13
    sub rsi, rax
    dec rsi
    call _css_eval_math_add
    test eax, eax
    jz .fail
    ; clamp = max(lo, min(val, hi))
    movsd xmm1, [rsp + 8]       ; val
    minsd xmm1, xmm0            ; min(val, hi)
    maxsd xmm1, [rsp + 0]       ; max(lo, ...)
    movsd xmm0, xmm1
    mov eax, 1
    jmp .ret

.atom:
    mov rdi, r12
    mov rsi, r13
    call css_parse_atom_len_ex
    cmp edx, 1
    je .at_px
    cmp edx, 3
    je .at_num
    cmp edx, 2
    je .at_pct
    jmp .fail
.at_px:
    cvtsi2sd xmm0, rax
    mov eax, 1
    jmp .ret
.at_num:
    ; val * 1000 -> double
    cvtsi2sd xmm0, rax
    mov ecx, 1000
    cvtsi2sd xmm1, ecx
    divsd xmm0, xmm1
    mov eax, 1
    jmp .ret
.at_pct:
    ; pct * 100 -> resolve against viewport width inside math expressions
    push rax
    call _css_vp_w
    cvtsi2sd xmm1, eax
    pop rax
    cvtsi2sd xmm0, rax
    mulsd xmm0, xmm1
    mov ecx, 10000
    cvtsi2sd xmm2, ecx
    divsd xmm0, xmm2
    mov eax, 1
    jmp .ret

.fail:
    xor eax, eax
    xorpd xmm0, xmm0
.ret:
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: css_eval_math_px(rdi=ptr, rsi=len) -> rax=signed px, edx=1 ok / 0 fail
; ============================================================================
css_eval_math_px:
    call _css_eval_math_primary
    test eax, eax
    jz .fail
    ; Round to nearest signed integer
    ucomisd xmm0, [rel f64_zero]
    jb .neg
    addsd xmm0, [rel f64_half]
    jmp .cvt
.neg:
    subsd xmm0, [rel f64_half]
.cvt:
    cvttsd2si rax, xmm0
    mov edx, 1
    ret
.fail:
    xor eax, eax
    xor edx, edx
    ret

; ============================================================================
; Internal: css_parse_atom_len(rdi=ptr, rsi=len) -> rax = signed px (unclamped)
; ============================================================================
css_parse_atom_len:
    call css_parse_atom_len_ex
    cmp edx, 1
    je .ret
    cmp edx, 3
    jne .zero
    cqo
    mov rcx, 1000
    idiv rcx
.ret:
    ret
.zero:
    xor eax, eax
    ret

; ============================================================================
; Internal: css_parse_strict_signed_px(rdi=ptr, rsi=len) -> rax=signed px, edx=1 ok / 0 fail
; Supports calc/min/max/clamp AND strict CSS2.1 lengths (rejects unitless non-zero!).
; ============================================================================
css_parse_strict_signed_px:
    push rbx
    push r12
    call trim_ws
    mov rbx, rax
    mov r12, rdx
    mov rdi, rbx
    mov rsi, r12
    call _css_is_math_fn
    test eax, eax
    jz .plain
    mov rdi, rbx
    mov rsi, r12
    call css_eval_math_px
    pop r12
    pop rbx
    ret
.plain:
    mov rdi, rbx
    mov rsi, r12
    call css_parse_atom_len_ex
    cmp edx, 1
    je .ok
    xor eax, eax
    xor edx, edx
    pop r12
    pop rbx
    ret
.ok:
    mov edx, 1
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: css_parse_signed_length(rdi=ptr, rsi=len) -> rax = signed px
; ============================================================================
css_parse_signed_length:
    push rbx
    push r12
    call trim_ws
    mov rbx, rax
    mov r12, rdx
    test r12, r12
    jz .zero
    mov rdi, rbx
    mov rsi, r12
    call _css_is_math_fn
    test eax, eax
    jz .plain
    mov rdi, rbx
    mov rsi, r12
    call css_eval_math_px
    pop r12
    pop rbx
    ret
.plain:
    mov rdi, rbx
    mov rsi, r12
    call css_parse_atom_len
    pop r12
    pop rbx
    ret
.zero:
    xor eax, eax
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: css_parse_length(rdi=ptr, rsi=len) -> eax = px (clamped 0..200)
; ============================================================================
css_parse_length:
    call css_parse_signed_length
    test rax, rax
    jns .c_max
    xor eax, eax
    ret
.c_max:
    cmp rax, 200
    jbe .ok
    mov eax, 200
.ok:
    ret

; ============================================================================
; Internal: css_parse_dim_px(rdi=ptr, rsi=len) -> eax = px (clamped 0..4096)
; ============================================================================
css_parse_dim_px:
    call css_parse_signed_length
    test rax, rax
    jns .c_max
    xor eax, eax
    ret
.c_max:
    cmp rax, 4096
    jbe .ok
    mov eax, 4096
.ok:
    ret

; ============================================================================
; _css_parse_aspect(rdi=val, rsi=len) -> eax = height/width * 4096 for "W", "W / H" or "auto W / H"; 0 = auto/invalid
; Numbers keep 3 decimals (thousandths).
; ============================================================================
_css_parse_aspect:
    push rbx
    push r12
    mov rbx, rdi
    lea r12, [rdi + rsi]        ; end
    cmp rsi, 4
    jb .num
    cmp dword [rbx], 'auto'
    jne .num
    add rbx, 4
.num:
    call .milli                 ; eax = W (thousandths), rbx advanced
    mov ecx, eax
    mov r8d, 1000               ; H defaults to 1
.sl:
    cmp rbx, r12
    jae .calc
    cmp byte [rbx], '/'
    je .sl_found
    inc rbx
    jmp .sl
.sl_found:
    inc rbx
    push rcx
    call .milli
    pop rcx
    mov r8d, eax
.calc:
    test ecx, ecx
    jz .zero
    test r8d, r8d
    jz .zero
    mov eax, r8d
    shl rax, 12
    xor edx, edx
    div rcx
    cmp rax, 0x100000           ; refuse absurd ratios
    ja .zero
    pop r12
    pop rbx
    ret
.zero:
    xor eax, eax
    pop r12
    pop rbx
    ret
; rbx = cursor, r12 = end; returns eax = number * 1000, clobbers edx, r9d
.milli:
    xor eax, eax
.m_ws:
    cmp rbx, r12
    jae .m_ret
    cmp byte [rbx], ' '
    ja .m_int
    inc rbx
    jmp .m_ws
.m_int:
    cmp rbx, r12
    jae .m_dot
    movzx edx, byte [rbx]
    sub edx, '0'
    cmp edx, 9
    ja .m_dot
    imul eax, eax, 10
    add eax, edx
    inc rbx
    jmp .m_int
.m_dot:
    imul eax, eax, 1000
    cmp rbx, r12
    jae .m_ret
    cmp byte [rbx], '.'
    jne .m_ret
    inc rbx
    mov r9d, 100
.m_frac:
    cmp rbx, r12
    jae .m_ret
    test r9d, r9d
    jz .m_ret
    movzx edx, byte [rbx]
    sub edx, '0'
    cmp edx, 9
    ja .m_ret
    imul edx, r9d
    add eax, edx
    inc rbx
    mov edx, r9d
    imul edx, edx, 0xCCCD       ; r9d / 10 (exact for 100, 10, 1)
    shr edx, 19
    mov r9d, edx
    jmp .m_frac
.m_ret:
    ret

; ============================================================================
; Internal: parse_box_shorthand(rdi=val, rsi=len, rdx=out_4_dwords, ecx=allow_signed)
; Parses 1..4 space-separated lengths (or "auto", respecting parens for calc/clamp!)
; into [top, bot, left, right]. Sets per-side CEEF_ML_AUTO / CEEF_MR_AUTO!
; ============================================================================
parse_box_shorthand:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 56                 ; [rsp..15]=v0..v3, [rsp+16]=allow_signed, [rsp+20..35]=is_auto[0..3]
    mov r12, rdi
    mov r13, rsi
    mov rbx, rdx
    mov [rsp + 16], ecx
    mov dword [rsp + 20], 0
    mov dword [rsp + 24], 0
    mov dword [rsp + 28], 0
    mov dword [rsp + 32], 0
    xor r14, r14
    xor r15d, r15d

.tok_loop:
    cmp r15d, 4
    jae .assign
.ws:
    cmp r14, r13
    jae .assign
    cmp byte [r12 + r14], ' '
    ja .tok
    inc r14
    jmp .ws
.tok:
    mov r8, r14
    xor ecx, ecx                ; paren depth
.scan:
    cmp r14, r13
    jae .tok_end
    movzx eax, byte [r12 + r14]
    cmp al, '('
    jne .sc_rp
    inc ecx
    jmp .sc_inc
.sc_rp:
    cmp al, ')'
    jne .sc_sp
    test ecx, ecx
    jz .sc_inc
    dec ecx
    jmp .sc_inc
.sc_sp:
    test ecx, ecx
    jnz .sc_inc
    cmp al, ' '
    jbe .tok_end
.sc_inc:
    inc r14
    jmp .scan
.tok_end:
    push r8
    lea rdi, [r12 + r8]
    mov rsi, r14
    sub rsi, r8
    lea rdx, [rel cv_auto]
    mov ecx, 4
    call str_eq_ci
    pop r8
    test eax, eax
    jz .parse_len_tok
    mov dword [rsp + 20 + r15*4], 1
    mov dword [rsp + r15*4], 0
    inc r15d
    jmp .tok_loop

.parse_len_tok:
    lea rdi, [r12 + r8]
    mov rsi, r14
    sub rsi, r8
    call css_parse_strict_signed_px
    test edx, edx
    jz .done
    cmp dword [rsp + 16], 0
    jne .signed_clamp
    test rax, rax
    jns .u_hi
    jmp .done                   ; negative padding invalid in CSS2.1!
.u_hi:
    cmp rax, 2048
    jle .tok_store
    mov eax, 2048
    jmp .tok_store
.signed_clamp:
    cmp rax, -4096
    jge .s_hi
    mov eax, -4096
.s_hi:
    cmp rax, 4096
    jle .tok_store
    mov eax, 4096
.tok_store:
    mov [rsp + r15*4], eax
    inc r15d
    jmp .tok_loop

.assign:
    test r15d, r15d
    jz .done
    ; Update auto margin flags on current ext when allow_signed == 1 (margin)
    cmp dword [rsp + 16], 0
    je .do_assign
    mov rax, [rel g_css_cur_ext]
    test rax, rax
    jz .do_assign
    and byte [rax + CE_EXTRA_FLAGS], ~(CEEF_ML_AUTO | CEEF_MR_AUTO)
    cmp r15d, 1
    je .au_1
    cmp r15d, 4
    je .au_4
    ; 2 or 3 values: v1 controls both left & right
    cmp dword [rsp + 24], 0
    je .do_assign
    or byte [rax + CE_EXTRA_FLAGS], (CEEF_ML_AUTO | CEEF_MR_AUTO)
    or dword [rax + CE_POS_MASK], CEPM_MARGIN_AUTO
    jmp .do_assign
.au_1:
    cmp dword [rsp + 20], 0
    je .do_assign
    or byte [rax + CE_EXTRA_FLAGS], (CEEF_ML_AUTO | CEEF_MR_AUTO)
    or dword [rax + CE_POS_MASK], CEPM_MARGIN_AUTO
    jmp .do_assign
.au_4:
    ; v1=right (rsp+24), v3=left (rsp+32)
    cmp dword [rsp + 24], 0
    je .au_4l
    or byte [rax + CE_EXTRA_FLAGS], CEEF_MR_AUTO
    or dword [rax + CE_POS_MASK], CEPM_MARGIN_AUTO
.au_4l:
    cmp dword [rsp + 32], 0
    je .do_assign
    or byte [rax + CE_EXTRA_FLAGS], CEEF_ML_AUTO
    or dword [rax + CE_POS_MASK], CEPM_MARGIN_AUTO

.do_assign:
    cmp r15d, 1
    je .one
    cmp r15d, 2
    je .two
    cmp r15d, 3
    je .three
    mov eax, [rsp]
    mov [rbx], eax
    mov eax, [rsp + 8]
    mov [rbx + 4], eax
    mov eax, [rsp + 12]
    mov [rbx + 8], eax
    mov eax, [rsp + 4]
    mov [rbx + 12], eax
    jmp .done
.one:
    mov eax, [rsp]
    mov [rbx], eax
    mov [rbx + 4], eax
    mov [rbx + 8], eax
    mov [rbx + 12], eax
    jmp .done
.two:
    mov eax, [rsp]
    mov [rbx], eax
    mov [rbx + 4], eax
    mov eax, [rsp + 4]
    mov [rbx + 8], eax
    mov [rbx + 12], eax
    jmp .done
.three:
    mov eax, [rsp]
    mov [rbx], eax
    mov eax, [rsp + 8]
    mov [rbx + 4], eax
    mov eax, [rsp + 4]
    mov [rbx + 8], eax
    mov [rbx + 12], eax
.done:
    add rsp, 56
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: scan_shorthand_color(rdi=val, rsi=len, rdx=out_argb) -> eax=1/0
; ============================================================================
scan_shorthand_color:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    mov rbx, rdx

    call css_parse_color
    test eax, eax
    jnz .hit

    xor r14, r14
.loop:
    cmp r14, r13
    jae .miss
    cmp byte [r12 + r14], ' '
    jbe .inc
    mov r15, r14
    xor ecx, ecx
.scan:
    cmp r14, r13
    jae .tok_done
    movzx eax, byte [r12 + r14]
    cmp al, '('
    jne .chk_rp
    inc ecx
    jmp .s_inc
.chk_rp:
    cmp al, ')'
    jne .chk_sp
    test ecx, ecx
    jz .s_inc
    dec ecx
    jmp .s_inc
.chk_sp:
    test ecx, ecx
    jnz .s_inc
    cmp al, ' '
    jbe .tok_done
.s_inc:
    inc r14
    jmp .scan
.tok_done:
    lea rdi, [r12 + r15]
    mov rsi, r14
    sub rsi, r15
    mov rdx, rbx
    call css_parse_color
    test eax, eax
    jnz .hit
    jmp .loop
.inc:
    inc r14
    jmp .loop
.hit:
    mov eax, 1
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.miss:
    xor eax, eax
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: Border parsers (width, style, color, shorthands, per-side)
; ============================================================================
css_parse_bdr_width_tok:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    lea rdx, [rel cv_thin]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .is_thin
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rel cv_medium]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .is_med
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rel cv_thick]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .is_thick
    mov rdi, rbx
    mov rsi, r12
    call css_parse_strict_signed_px
    test edx, edx
    jz .fail
    test rax, rax
    js .fail
    cmp rax, 256
    jle .ok
    mov eax, 256
.ok:
    mov edx, 1
    pop r12
    pop rbx
    ret
.is_thin:
    mov eax, 1
    jmp .ok
.is_med:
    mov eax, 3
    jmp .ok
.is_thick:
    mov eax, 5
    jmp .ok
.fail:
    xor eax, eax
    xor edx, edx
    pop r12
    pop rbx
    ret

css_parse_bdr_style_tok:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    lea rdx, [rel cv_none]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .is_none
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rel cv_hidden]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .is_none
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rel cv_solid]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .is_solid
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rel cv_dashed]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .is_solid
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rel cv_dotted]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .is_solid
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rel cv_double]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .is_solid
    xor eax, eax
    xor edx, edx
    pop r12
    pop rbx
    ret
.is_none:
    xor eax, eax
    mov edx, 1
    pop r12
    pop rbx
    ret
.is_solid:
    mov eax, 1
    mov edx, 1
    pop r12
    pop rbx
    ret

css_parse_border_shorthand:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 56
    mov [rsp + 0], rdi
    mov [rsp + 8], rsi
    mov [rsp + 16], r8d
    mov dword [rsp + 20], 0
    mov dword [rsp + 24], 3
    mov dword [rsp + 28], 0
    mov dword [rsp + 32], 0
    mov dword [rsp + 36], 0
    mov dword [rsp + 40], 0
    mov r12, rdx
    mov r13, rcx
    xor r14, r14

.tok_loop:
    cmp r14, r13
    jae .commit
    cmp byte [r12 + r14], ' '
    jbe .ws_inc
    mov r15, r14
    xor ecx, ecx
.scan:
    cmp r14, r13
    jae .tend
    movzx eax, byte [r12 + r14]
    cmp al, '('
    jne .chk_rp
    inc ecx
    jmp .sinc
.chk_rp:
    cmp al, ')'
    jne .chk_sp
    test ecx, ecx
    jz .sinc
    dec ecx
    jmp .sinc
.chk_sp:
    test ecx, ecx
    jnz .sinc
    cmp al, ' '
    jbe .tend
.sinc:
    inc r14
    jmp .scan
.ws_inc:
    inc r14
    jmp .tok_loop

.tend:
    mov rbx, r14
    sub rbx, r15
    lea rdi, [r12 + r15]
    mov rsi, rbx
    call css_parse_bdr_style_tok
    test edx, edx
    jz .try_w
    cmp dword [rsp + 28], 0
    jne .done
    mov dword [rsp + 28], 1
    mov [rsp + 32], eax
    jmp .tok_loop
.try_w:
    lea rdi, [r12 + r15]
    mov rsi, rbx
    call css_parse_bdr_width_tok
    test edx, edx
    jz .try_col
    cmp dword [rsp + 20], 0
    jne .done
    mov dword [rsp + 20], 1
    mov [rsp + 24], eax
    jmp .tok_loop
.try_col:
    lea rdi, [r12 + r15]
    mov rsi, rbx
    lea rdx, [rsp + 44]
    call css_parse_color
    test eax, eax
    jz .done
    cmp dword [rsp + 36], 0
    jne .done
    mov dword [rsp + 36], 1
    mov eax, [rsp + 44]
    mov [rsp + 40], eax
    jmp .tok_loop

.commit:
    mov eax, [rsp + 20]
    or eax, [rsp + 28]
    or eax, [rsp + 36]
    jz .done

    mov r14d, [rsp + 24]
    cmp dword [rsp + 28], 0
    je .st_not_set
    cmp dword [rsp + 32], 0
    jne .st_ok
    xor r14d, r14d
    jmp .st_ok
.st_not_set:
    cmp dword [rsp + 20], 0
    je .st_ok
    cmp dword [rsp + 24], 0
    je .st_ok
.st_ok:
    mov rbx, [rsp + 0]
    mov r15, [rsp + 8]
    mov r8d, [rsp + 16]

    cmp r8d, 0x0F
    jne .apply_sides
    test r14d, r14d
    jz .leg_clr
    cmp dword [rsp + 28], 0
    je .leg_chk_col
    cmp dword [rsp + 32], 0
    je .leg_clr
.leg_chk_col:
    or byte [rbx + NODE_STYLE_FLAGS], SFLAG_HAS_BORDER
    cmp dword [rsp + 36], 0
    je .leg_def_col
    mov eax, [rsp + 40]
    mov [rbx + NODE_STYLE_BORDER_COL], eax
    jmp .leg_bw
.leg_def_col:
    mov eax, [rbx + NODE_STYLE_FG]
    mov [rbx + NODE_STYLE_BORDER_COL], eax
.leg_bw:
    test r15, r15
    jz .done
    mov [r15 + CE_BORDER_W], r14d
    jmp .apply_sides
.leg_clr:
    and byte [rbx + NODE_STYLE_FLAGS], ~SFLAG_HAS_BORDER
    test r15, r15
    jz .done
    mov dword [r15 + CE_BORDER_W], 0

.apply_sides:
    test r15, r15
    jz .done
    xor ecx, ecx
.side_loop:
    cmp ecx, 4
    jae .done
    mov eax, 1
    shl eax, cl
    test r8d, eax
    jz .side_next
    mov [r15 + CE_BT_W + rcx*4], r14d
    mov edx, 1
    shl edx, cl
    mov esi, edx
    shl esi, 4
    or [r15 + CE_BDR_STYLE_MASK], esi
    cmp dword [rsp + 28], 0
    je .s_clr_solid
    cmp dword [rsp + 32], 0
    je .s_clr_solid
    or [r15 + CE_BDR_STYLE_MASK], edx
    test r14d, r14d
    jz .s_col
    or byte [rbx + NODE_STYLE_FLAGS], SFLAG_HAS_BORDER
    jmp .s_col
.s_clr_solid:
    not edx
    and [r15 + CE_BDR_STYLE_MASK], edx
.s_col:
    mov edx, 1
    shl edx, cl
    shl edx, 8
    cmp dword [rsp + 36], 0
    je .s_col_def
    or [r15 + CE_BDR_STYLE_MASK], edx
    mov eax, [rsp + 40]
    mov [r15 + CE_BT_COL + rcx*4], eax
    jmp .side_next
.s_col_def:
    not edx
    and [r15 + CE_BDR_STYLE_MASK], edx
    mov eax, [rbx + NODE_STYLE_FG]
    mov [r15 + CE_BT_COL + rcx*4], eax
.side_next:
    inc ecx
    jmp .side_loop

.done:
    add rsp, 56
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

css_parse_4side_width:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    test rbx, rbx
    jz .done
    xor r14, r14
    xor r15d, r15d
.loop:
    cmp r15d, 4
    jae .assign
.ws:
    cmp r14, r13
    jae .assign
    cmp byte [r12 + r14], ' '
    ja .tok
    inc r14
    jmp .ws
.tok:
    mov r8, r14
.scan:
    cmp r14, r13
    jae .tend
    cmp byte [r12 + r14], ' '
    jbe .tend
    inc r14
    jmp .scan
.tend:
    lea rdi, [r12 + r8]
    mov rsi, r14
    sub rsi, r8
    call css_parse_bdr_width_tok
    test edx, edx
    jz .done
    mov [rsp + r15*4], eax
    inc r15d
    jmp .loop
.assign:
    test r15d, r15d
    jz .done
    cmp r15d, 1
    je .a1
    cmp r15d, 2
    je .a2
    cmp r15d, 3
    je .a3
    mov eax, [rsp]
    mov [rbx + CE_BT_W], eax
    mov eax, [rsp + 4]
    mov [rbx + CE_BR_W], eax
    mov eax, [rsp + 8]
    mov [rbx + CE_BB_W], eax
    mov eax, [rsp + 12]
    mov [rbx + CE_BL_W], eax
    jmp .done
.a1:
    mov eax, [rsp]
    mov [rbx + CE_BT_W], eax
    mov [rbx + CE_BR_W], eax
    mov [rbx + CE_BB_W], eax
    mov [rbx + CE_BL_W], eax
    mov [rbx + CE_BORDER_W], eax
    jmp .done
.a2:
    mov eax, [rsp]
    mov [rbx + CE_BT_W], eax
    mov [rbx + CE_BB_W], eax
    mov eax, [rsp + 4]
    mov [rbx + CE_BR_W], eax
    mov [rbx + CE_BL_W], eax
    jmp .done
.a3:
    mov eax, [rsp]
    mov [rbx + CE_BT_W], eax
    mov eax, [rsp + 4]
    mov [rbx + CE_BR_W], eax
    mov [rbx + CE_BL_W], eax
    mov eax, [rsp + 8]
    mov [rbx + CE_BB_W], eax
.done:
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

css_parse_4side_style:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov [rsp + 16], rdi
    mov rbx, rsi
    mov r12, rdx
    mov r13, rcx
    test rbx, rbx
    jz .done
    xor r14, r14
    xor r15d, r15d
.loop:
    cmp r15d, 4
    jae .assign
.ws:
    cmp r14, r13
    jae .assign
    cmp byte [r12 + r14], ' '
    ja .tok
    inc r14
    jmp .ws
.tok:
    mov r8, r14
.scan:
    cmp r14, r13
    jae .tend
    cmp byte [r12 + r14], ' '
    jbe .tend
    inc r14
    jmp .scan
.tend:
    lea rdi, [r12 + r8]
    mov rsi, r14
    sub rsi, r8
    call css_parse_bdr_style_tok
    test edx, edx
    jz .done
    mov [rsp + r15*4], eax
    inc r15d
    jmp .loop
.assign:
    test r15d, r15d
    jz .done
    mov eax, [rsp]
    cmp r15d, 1
    jne .chk2
    mov ecx, eax
    mov edx, eax
    mov esi, eax
    jmp .apply
.chk2:
    cmp r15d, 2
    jne .chk3
    mov ecx, [rsp + 4]
    mov edx, eax
    mov esi, ecx
    jmp .apply
.chk3:
    cmp r15d, 3
    jne .chk4
    mov ecx, [rsp + 4]
    mov edx, [rsp + 8]
    mov esi, ecx
    jmp .apply
.chk4:
    mov ecx, [rsp + 4]
    mov edx, [rsp + 8]
    mov esi, [rsp + 12]
.apply:
    mov r8d, [rbx + CE_BDR_STYLE_MASK]
    and r8d, ~0x0F
    or r8d, 0xF0
    test eax, eax
    jz .st1
    or r8d, 1
.st1:
    test ecx, ecx
    jz .st2
    or r8d, 2
.st2:
    test edx, edx
    jz .st3
    or r8d, 4
.st3:
    test esi, esi
    jz .st_wr
    or r8d, 8
.st_wr:
    mov [rbx + CE_BDR_STYLE_MASK], r8d
    mov r9, [rsp + 16]
    test r8d, 0x0F
    jz .clr_flag
    or byte [r9 + NODE_STYLE_FLAGS], SFLAG_HAS_BORDER
    jmp .done
.clr_flag:
    and byte [r9 + NODE_STYLE_FLAGS], ~SFLAG_HAS_BORDER
.done:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

css_parse_4side_color:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov [rsp + 16], rdi
    mov rbx, rsi
    mov r12, rdx
    mov r13, rcx
    xor r14, r14
    xor r15d, r15d
.loop:
    cmp r15d, 4
    jae .assign
.ws:
    cmp r14, r13
    jae .assign
    cmp byte [r12 + r14], ' '
    ja .tok
    inc r14
    jmp .ws
.tok:
    mov r8, r14
    xor ecx, ecx
.scan:
    cmp r14, r13
    jae .tend
    movzx eax, byte [r12 + r14]
    cmp al, '('
    jne .s_rp
    inc ecx
    jmp .s_inc
.s_rp:
    cmp al, ')'
    jne .s_sp
    test ecx, ecx
    jz .s_inc
    dec ecx
    jmp .s_inc
.s_sp:
    test ecx, ecx
    jnz .s_inc
    cmp al, ' '
    jbe .tend
.s_inc:
    inc r14
    jmp .scan
.tend:
    lea rdi, [r12 + r8]
    mov rsi, r14
    sub rsi, r8
    lea rdx, [rsp + r15*4]
    call css_parse_color
    test eax, eax
    jz .done
    inc r15d
    jmp .loop
.assign:
    test r15d, r15d
    jz .done
    mov eax, [rsp]
    mov r9, [rsp + 16]
    mov [r9 + NODE_STYLE_BORDER_COL], eax
    test rbx, rbx
    jz .done
    or dword [rbx + CE_BDR_STYLE_MASK], 0x0F00
    cmp r15d, 1
    je .c1
    cmp r15d, 2
    je .c2
    cmp r15d, 3
    je .c3
    mov [rbx + CE_BT_COL], eax
    mov eax, [rsp + 4]
    mov [rbx + CE_BR_COL], eax
    mov eax, [rsp + 8]
    mov [rbx + CE_BB_COL], eax
    mov eax, [rsp + 12]
    mov [rbx + CE_BL_COL], eax
    jmp .done
.c1:
    mov [rbx + CE_BT_COL], eax
    mov [rbx + CE_BR_COL], eax
    mov [rbx + CE_BB_COL], eax
    mov [rbx + CE_BL_COL], eax
    jmp .done
.c2:
    mov [rbx + CE_BT_COL], eax
    mov [rbx + CE_BB_COL], eax
    mov eax, [rsp + 4]
    mov [rbx + CE_BR_COL], eax
    mov [rbx + CE_BL_COL], eax
    jmp .done
.c3:
    mov [rbx + CE_BT_COL], eax
    mov eax, [rsp + 4]
    mov [rbx + CE_BR_COL], eax
    mov [rbx + CE_BL_COL], eax
    mov eax, [rsp + 8]
    mov [rbx + CE_BB_COL], eax
.done:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: css_parse_gradient(rdi=tok_ptr, rsi=tok_len, rdx=ext_ptr, rcx=node_ptr) -> eax=1 ok/0 no
; Parses linear-gradient(...) and radial-gradient(...) into CE_GRAD_* & CEEF_GRAD_*.
; ============================================================================
css_parse_gradient:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 56                 ; [rsp+0]=ext, [rsp+8]=node, [rsp+16]=is_radial,
                                ; [rsp+20]=angle, [rsp+24]=col1, [rsp+28]=col2,
                                ; [rsp+32]=col_cnt, [rsp+36]=tmp_col
    mov [rsp + 0], rdx
    mov [rsp + 8], rcx
    mov dword [rsp + 20], 180   ; default top-to-bottom
    mov dword [rsp + 32], 0
    mov r12, rdi
    mov r13, rsi
    cmp r13, 18
    jb .no
    cmp byte [r12 + r13 - 1], ')'
    jne .no

    ; Detect function prefix
    mov rdi, r12
    lea rsi, [rel cv_lin_grad_lp]
    mov edx, 16
    call str_casecmp
    test rax, rax
    jz .is_lin16
    mov rdi, r12
    lea rsi, [rel cv_rad_grad_lp]
    mov edx, 16
    call str_casecmp
    test rax, rax
    jz .is_rad16
    cmp r13, 28
    jb .no
    mov rdi, r12
    lea rsi, [rel cv_rep_lin_grad_lp]
    mov edx, 26
    call str_casecmp
    test rax, rax
    jz .is_lin26
    mov rdi, r12
    lea rsi, [rel cv_rep_rad_grad_lp]
    mov edx, 26
    call str_casecmp
    test rax, rax
    jz .is_rad26
    jmp .no

.is_lin16:
    mov dword [rsp + 16], 0
    add r12, 16
    sub r13, 17
    jmp .parse_args
.is_rad16:
    mov dword [rsp + 16], 1
    add r12, 16
    sub r13, 17
    jmp .parse_args
.is_lin26:
    mov dword [rsp + 16], 0
    add r12, 26
    sub r13, 27
    jmp .parse_args
.is_rad26:
    mov dword [rsp + 16], 1
    add r12, 26
    sub r13, 27

.parse_args:
    xor r14, r14                ; pos
    xor r15d, r15d              ; arg_idx
.arg_loop:
    cmp r14, r13
    jae .commit
    mov rbx, r14                ; arg_start
    xor ecx, ecx                ; paren depth
.arg_scan:
    cmp r14, r13
    jae .arg_end
    movzx eax, byte [r12 + r14]
    cmp al, '('
    jne .as_rp
    inc ecx
    jmp .as_inc
.as_rp:
    cmp al, ')'
    jne .as_cm
    test ecx, ecx
    jz .as_inc
    dec ecx
    jmp .as_inc
.as_cm:
    test ecx, ecx
    jnz .as_inc
    cmp al, ','
    je .arg_end
.as_inc:
    inc r14
    jmp .arg_scan

.arg_end:
    lea rdi, [r12 + rbx]
    mov rsi, r14
    sub rsi, rbx
    cmp r14, r13
    jae .no_cinc
    inc r14
.no_cinc:
    call trim_ws
    mov r8, rax                 ; aptr
    mov r9, rdx                 ; alen
    test r9, r9
    jz .arg_next

    ; If first arg & linear-gradient, check for angle or "to ..."
    test r15d, r15d
    jnz .try_stop_col
    cmp dword [rsp + 16], 0
    jne .try_stop_col
    ; Check "to "
    cmp r9, 4
    jb .chk_ang
    push r8
    push r9
    mov rdi, r8
    lea rsi, [rel cv_to_sp]
    mov edx, 3
    call str_casecmp
    pop r9
    pop r8
    test rax, rax
    jnz .chk_ang
    ; Parse "to top/bottom/left/right"
    mov eax, 180
    ; Check substrings: right/left/top/bottom
    xor ecx, ecx                ; bit0=top, bit1=right, bit2=bottom, bit3=left
    push r8
    push r9
    push rcx
    mov rdi, r8
    mov rsi, r9
    lea rdx, [rel cv_top]
    mov ecx, 3
    call str_find_substr_ci
    pop rcx
    pop r9
    pop r8
    test rax, rax
    js .to_r
    or ecx, 1
.to_r:
    push r8
    push r9
    push rcx
    mov rdi, r8
    mov rsi, r9
    lea rdx, [rel cv_right]
    mov ecx, 5
    call str_find_substr_ci
    pop rcx
    pop r9
    pop r8
    test rax, rax
    js .to_b
    or ecx, 2
.to_b:
    push r8
    push r9
    push rcx
    mov rdi, r8
    mov rsi, r9
    lea rdx, [rel cv_bottom]
    mov ecx, 6
    call str_find_substr_ci
    pop rcx
    pop r9
    pop r8
    test rax, rax
    js .to_l
    or ecx, 4
.to_l:
    push r8
    push r9
    push rcx
    mov rdi, r8
    mov rsi, r9
    lea rdx, [rel cv_left]
    mov ecx, 4
    call str_find_substr_ci
    pop rcx
    pop r9
    pop r8
    test rax, rax
    js .to_map
    or ecx, 8
.to_map:
    mov eax, 180
    cmp ecx, 1
    je .ang0
    cmp ecx, 2
    je .ang90
    cmp ecx, 4
    je .ang180
    cmp ecx, 8
    je .ang270
    cmp ecx, 3                  ; top right
    je .ang45
    cmp ecx, 6                  ; bottom right
    je .ang135
    cmp ecx, 12                 ; bottom left
    je .ang225
    cmp ecx, 9                  ; top left
    je .ang315
    jmp .store_ang
.ang0:   xor eax, eax
    jmp .store_ang
.ang45:  mov eax, 45
    jmp .store_ang
.ang90:  mov eax, 90
    jmp .store_ang
.ang135: mov eax, 135
    jmp .store_ang
.ang180: mov eax, 180
    jmp .store_ang
.ang225: mov eax, 225
    jmp .store_ang
.ang270: mov eax, 270
    jmp .store_ang
.ang315: mov eax, 315
.store_ang:
    mov [rsp + 20], eax
    jmp .arg_next

.chk_ang:
    ; Try angle (must consume entire arg and have a unit like deg/rad/turn/grad)
    push r8
    push r9
    mov rdi, r8
    mov rsi, r9
    call _css_parse_angle_deg
    pop r9
    pop r8
    cmp rax, r9
    jne .try_stop_col
    ; Ensure it ended with letter (not bare color/number)
    movzx ecx, byte [r8 + r9 - 1]
    cmp cl, 'A'
    jb .try_stop_col
    addsd xmm0, [rel f64_half]
    cvttsd2si eax, xmm0
    ; Normalize 0..359
    cdq
    mov ecx, 360
    idiv ecx
    test edx, edx
    jns .ang_pos
    add edx, 360
.ang_pos:
    mov [rsp + 20], edx
    jmp .arg_next

.try_stop_col:
    ; Extract color from stop (whole arg OR first token before stop position like "50%")
    push r8
    push r9
    mov rdi, r8
    mov rsi, r9
    lea rdx, [rsp + 36 + 16]
    call css_parse_color
    pop r9
    pop r8
    test eax, eax
    jnz .got_stop_col
    ; Try first paren-balanced token of arg
    xor rcx, rcx
    xor edx, edx
.sc_tok:
    cmp rcx, r9
    jae .arg_next
    movzx eax, byte [r8 + rcx]
    cmp al, '('
    jne .sct_rp
    inc edx
    jmp .sct_inc
.sct_rp:
    cmp al, ')'
    jne .sct_sp
    test edx, edx
    jz .sct_inc
    dec edx
    jmp .sct_inc
.sct_sp:
    test edx, edx
    jnz .sct_inc
    cmp al, ' '
    jbe .sct_try
.sct_inc:
    inc rcx
    jmp .sc_tok
.sct_try:
    mov rdi, r8
    mov rsi, rcx
    lea rdx, [rsp + 36]
    call css_parse_color
    test eax, eax
    jz .arg_next

.got_stop_col:
    mov eax, [rsp + 36]
    cmp dword [rsp + 32], 0
    jne .set_col2
    mov [rsp + 24], eax
.set_col2:
    mov [rsp + 28], eax
    inc dword [rsp + 32]

.arg_next:
    inc r15d
    jmp .arg_loop

.commit:
    cmp dword [rsp + 32], 0
    je .no
    mov rbx, [rsp + 0]          ; ext
    test rbx, rbx
    jz .ok_grad
    mov eax, [rsp + 24]
    mov [rbx + CE_GRAD_COL1], eax
    mov eax, [rsp + 28]
    mov [rbx + CE_GRAD_COL2], eax
    mov eax, [rsp + 20]
    mov [rbx + CE_GRAD_ANGLE], eax
    and byte [rbx + CE_EXTRA_FLAGS], ~(CEEF_GRAD_LINEAR | CEEF_GRAD_RADIAL)
    cmp dword [rsp + 16], 0
    jne .set_rad_f
    or byte [rbx + CE_EXTRA_FLAGS], CEEF_GRAD_LINEAR
    jmp .ok_grad
.set_rad_f:
    or byte [rbx + CE_EXTRA_FLAGS], CEEF_GRAD_RADIAL
.ok_grad:
    ; Also set fallback bg color on node if not already colored
    mov rcx, [rsp + 8]
    test rcx, rcx
    jz .ret1
    mov eax, [rsp + 24]
    mov [rcx + NODE_STYLE_BG], eax
    or byte [rcx + NODE_STYLE_FLAGS], SFLAG_HAS_BG
.ret1:
    mov eax, 1
    jmp .done
.no:
    xor eax, eax
.done:
    add rsp, 56
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: css_parse_background(rdi=node, rsi=ext, rdx=val, rcx=len, r8d=is_shorthand)
; Preserves strict CSS2.1 Acid2 multi-color rejection ("red pink") + url(data:...)
; AND parses CSS3/CSS4 linear-gradient() / radial-gradient()!
; ============================================================================
css_parse_background:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 216                ; [rsp+0]=node, [rsp+8]=ext, [rsp+16]=is_shorthand
                                ; [rsp+20]=col_cnt, [rsp+24]=col_val, [rsp+28]=has_none
                                ; [rsp+32]=url_ptr, [rsp+40]=url_len, [rsp+44]=bg_flags
                                ; [rsp+48]=pos_cnt, [rsp+52]=pos_x, [rsp+56]=pos_y,
                                ; [rsp+60]=tmp, [rsp+64]=has_grad, [rsp+68]=seen_slash
                                ; [rsp+72]=bg_size_w, [rsp+80..207]=sz_buf[128]
    mov [rsp + 0], rdi
    mov [rsp + 8], rsi
    mov [rsp + 16], r8d
    mov dword [rsp + 20], 0
    mov dword [rsp + 24], 0
    mov dword [rsp + 28], 0
    mov qword [rsp + 32], 0
    mov dword [rsp + 40], 0
    mov dword [rsp + 44], 0
    mov dword [rsp + 48], 0
    mov dword [rsp + 52], 0
    mov dword [rsp + 56], 0
    mov dword [rsp + 64], 0
    mov dword [rsp + 68], 0
    mov dword [rsp + 72], 0

    mov r12, rdx
    mov r13, rcx

    test r8d, r8d
    jnz .shorthand
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rsp + 60]
    call css_parse_color
    test eax, eax
    jz .done
    mov rbx, [rsp + 0]
    mov eax, [rsp + 60]
    mov [rbx + NODE_STYLE_BG], eax
    test eax, 0xFF000000
    jz .bc_trans
    or byte [rbx + NODE_STYLE_FLAGS], SFLAG_HAS_BG
    jmp .done
.bc_trans:
    and byte [rbx + NODE_STYLE_FLAGS], ~SFLAG_HAS_BG
    jmp .done

.shorthand:
    xor r14, r14
.tok_loop:
    cmp r14, r13
    jae .commit
    cmp byte [r12 + r14], ' '
    jbe .ws_inc
    mov r15, r14
    xor ecx, ecx
.scan:
    cmp r14, r13
    jae .tend
    movzx eax, byte [r12 + r14]
    cmp al, '('
    jne .s_rp
    inc ecx
    jmp .s_inc
.s_rp:
    cmp al, ')'
    jne .s_sp
    test ecx, ecx
    jz .s_inc
    dec ecx
    jmp .s_inc
.s_sp:
    test ecx, ecx
    jnz .s_inc
    cmp al, ' '
    jbe .tend
.s_inc:
    inc r14
    jmp .scan
.ws_inc:
    inc r14
    jmp .tok_loop

.tend:
    mov rbx, r14
    sub rbx, r15

    ; Check gradient
    lea rdi, [r12 + r15]
    mov rsi, rbx
    mov rdx, [rsp + 8]
    mov rcx, [rsp + 0]
    call css_parse_gradient
    test eax, eax
    jz .chk_url
    mov dword [rsp + 64], 1
    jmp .tok_loop

.chk_url:
    cmp rbx, 5
    jb .chk_none
    lea rdi, [r12 + r15]
    lea rsi, [rel cv_url_lp]
    mov edx, 4
    call str_casecmp
    test rax, rax
    jnz .chk_none
    cmp byte [r12 + r14 - 1], ')'
    jne .done
    lea rdi, [r12 + r15 + 4]
    lea rsi, [rbx - 5]
    call trim_ws
    cmp rdx, 2
    jb .url_st
    mov cl, [rax]
    cmp cl, '"'
    je .url_unq
    cmp cl, "'"
    jne .url_st
.url_unq:
    cmp [rax + rdx - 1], cl
    jne .url_st
    inc rax
    sub rdx, 2
.url_st:
    mov [rsp + 32], rax
    mov [rsp + 40], edx
    jmp .tok_loop

.chk_none:
    lea rdi, [r12 + r15]
    mov rsi, rbx
    lea rdx, [rel cv_none]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jz .chk_fixed
    mov dword [rsp + 28], 1
    jmp .tok_loop

.chk_fixed:
    lea rdi, [r12 + r15]
    mov rsi, rbx
    lea rdx, [rel cv_fixed]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jz .chk_norep
    or dword [rsp + 44], CEPM_BG_FIXED
    jmp .tok_loop

.chk_norep:
    lea rdi, [r12 + r15]
    mov rsi, rbx
    lea rdx, [rel cv_no_repeat]
    mov ecx, 9
    call str_eq_ci
    test eax, eax
    jz .chk_col
    or dword [rsp + 44], CEPM_BG_NOREPEAT
    jmp .tok_loop

.chk_col:
    lea rdi, [r12 + r15]
    mov rsi, rbx
    lea rdx, [rsp + 60]
    call css_parse_color
    test eax, eax
    jz .chk_pos_len
    ; Strict CSS2.1: more than one color invalidates entire declaration!
    cmp dword [rsp + 20], 0
    jne .done
    mov dword [rsp + 20], 1
    mov eax, [rsp + 60]
    mov [rsp + 24], eax
    jmp .tok_loop

.chk_pos_len:
    ; Handle CSS3 background shorthand "/ <background-size>" (e.g. "0 50% / calc(100% - 20px) auto")
    cmp rbx, 1
    jne .chk_bg_sz
    cmp byte [r12 + r15], '/'
    jne .chk_bg_sz
    mov dword [rsp + 68], 1
    jmp .tok_loop
.chk_bg_sz:
    cmp dword [rsp + 68], 1
    jne .chk_pos_px
    mov dword [rsp + 68], 2
    ; Expand var() in short background-size token into [rsp+80..207]
    lea rdi, [r12 + r15]
    mov rsi, rbx
    lea rdx, [rsp + 80]
    mov ecx, 127
    call css_expand_vars
    lea rdi, [rsp + 80]
    mov rsi, rax
    call trim_ws
    mov r8, rax                 ; sz_ptr
    mov r9, rdx                 ; sz_len
    ; Check "calc(100% - <len>)" -> store -<len_px> in bg_size_w
    cmp r9, 12
    jb .bgsz_plain
    mov rdi, r8
    lea rsi, [rel cv_calc_lp]
    mov edx, 5
    push r8
    push r9
    call str_casecmp
    pop r9
    pop r8
    test rax, rax
    jnz .bgsz_plain
    ; Scan inside calc(...) for '%' followed by '-'
    mov rcx, 5
.bgsz_f_pct:
    cmp rcx, r9
    jae .tok_loop
    cmp byte [r8 + rcx], '%'
    je .bgsz_f_min
    inc rcx
    jmp .bgsz_f_pct
.bgsz_f_min:
    inc rcx
.bgsz_fm_l:
    cmp rcx, r9
    jae .tok_loop
    movzx eax, byte [r8 + rcx]
    cmp al, ' '
    jbe .bgsz_fm_i
    cmp al, '-'
    je .bgsz_got_min
    jmp .tok_loop
.bgsz_fm_i:
    inc rcx
    jmp .bgsz_fm_l
.bgsz_got_min:
    inc rcx
    ; Trim trailing ')'
    mov rdx, r9
    cmp byte [r8 + rdx - 1], ')'
    jne .bgsz_parse_sub
    dec rdx
.bgsz_parse_sub:
    sub rdx, rcx
    jle .tok_loop
    lea rdi, [r8 + rcx]
    mov rsi, rdx
    call css_parse_strict_signed_px
    test edx, edx
    jz .tok_loop
    cmp eax, 1
    jl .tok_loop
    cmp eax, 512
    jg .tok_loop
    neg eax
    mov [rsp + 72], eax         ; negative = inset from 100% width!
    jmp .tok_loop
.bgsz_plain:
    mov rdi, r8
    mov rsi, r9
    call css_parse_strict_signed_px
    test edx, edx
    jz .tok_loop
    cmp eax, 1
    jl .tok_loop
    cmp eax, 4096
    jg .tok_loop
    mov [rsp + 72], eax         ; positive = explicit bg width px!
    jmp .tok_loop

.chk_pos_px:
    cmp dword [rsp + 68], 0
    jne .tok_loop               ; skip second bg-size token (e.g. "auto")
    lea rdi, [r12 + r15]
    mov rsi, rbx
    call css_parse_strict_signed_px
    test edx, edx
    jz .tok_loop
    mov ecx, [rsp + 48]
    cmp ecx, 2
    jae .tok_loop
    mov [rsp + 52 + rcx*4], eax
    inc dword [rsp + 48]
    jmp .tok_loop

.commit:
    mov rbx, [rsp + 0]
    mov r15, [rsp + 8]
    ; If gradient was parsed and no explicit solid color/none overrides it, preserve gradient
    cmp dword [rsp + 64], 0
    jne .done
    ; Clear any prior gradient flags when background shorthand sets color/none/url
    test r15, r15
    jz .bg_col_chk
    cmp dword [rsp + 20], 0
    jne .clr_grad
    mov eax, [rsp + 28]
    or eax, [rsp + 40]
    jz .bg_col_chk
.clr_grad:
    and byte [r15 + CE_EXTRA_FLAGS], ~(CEEF_GRAD_LINEAR | CEEF_GRAD_RADIAL)
.bg_col_chk:
    ; Non-shorthand background-image (is_shorthand == 2): preserve bg color & repeat/attach flags!
    cmp dword [rsp + 16], 2
    je .bg_img_only
    cmp dword [rsp + 20], 0
    je .bg_no_col
    mov eax, [rsp + 24]
    mov [rbx + NODE_STYLE_BG], eax
    test eax, 0xFF000000
    jz .bg_clr_col
    or byte [rbx + NODE_STYLE_FLAGS], SFLAG_HAS_BG
    jmp .bg_img
.bg_no_col:
    mov eax, [rsp + 28]
    or eax, [rsp + 40]
    jz .done
.bg_clr_col:
    and byte [rbx + NODE_STYLE_FLAGS], ~SFLAG_HAS_BG
    mov dword [rbx + NODE_STYLE_BG], 0

.bg_img:
    test r15, r15
    jz .done
    mov rax, [rsp + 32]
    mov [r15 + CE_BG_URL_PTR], rax
    mov eax, [rsp + 40]
    mov [r15 + CE_BG_URL_LEN], eax
    and dword [r15 + CE_POS_MASK], ~(CEPM_BG_FIXED | CEPM_BG_NOREPEAT)
    mov eax, [rsp + 44]
    or [r15 + CE_POS_MASK], eax
    mov eax, [rsp + 52]
    mov [r15 + CE_BG_POS_X], eax
    mov eax, [rsp + 56]
    mov [r15 + CE_BG_POS_Y], eax
    mov eax, [rsp + 72]
    mov [r15 + CE_BG_SIZE_W], eax
    jmp .done

.bg_img_only:
    test r15, r15
    jz .done
    mov rax, [rsp + 32]
    mov [r15 + CE_BG_URL_PTR], rax
    mov eax, [rsp + 40]
    mov [r15 + CE_BG_URL_LEN], eax

.done:
    add rsp, 216
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: _css_check_mono_family(rdi=val, rsi=len) -> eax = 1 if monospace, 0 no
; ============================================================================
_css_check_mono_family:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    lea rdx, [rel cv_mono]
    mov ecx, 4
    call str_find_substr_ci
    test rax, rax
    jns .yes
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rel cv_consolas]
    mov ecx, 8
    call str_find_substr_ci
    test rax, rax
    jns .yes
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rel cv_menlo]
    mov ecx, 5
    call str_find_substr_ci
    test rax, rax
    jns .yes
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rel cv_courier]
    mov ecx, 7
    call str_find_substr_ci
    test rax, rax
    jns .yes
    xor eax, eax
    pop r12
    pop rbx
    ret
.yes:
    mov eax, 1
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _css_check_serif_family(rdi=val, rsi=len) -> eax = 1 if serif, 0 no
; Detects serif font stacks (e.g. "DM Serif Display", Georgia, serif) while
; explicitly excluding "sans-serif" (checks char before "serif" != '-').
; ============================================================================
_css_check_serif_family:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    ; Check "georgia"
    lea rdx, [rel cv_georgia]
    mov ecx, 7
    call str_find_substr_ci
    test rax, rax
    jns .syes
    ; Check "times"
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rel cv_times]
    mov ecx, 5
    call str_find_substr_ci
    test rax, rax
    jns .syes
    ; Check "garamond"
    mov rdi, rbx
    mov rsi, r12
    lea rdx, [rel cv_garamond]
    mov ecx, 8
    call str_find_substr_ci
    test rax, rax
    jns .syes
    ; Scan all occurrences of "serif" — accept if NOT preceded by '-' (sans-serif)
    xor r13, r13
.sloop:
    cmp r13, r12
    jae .sno
    lea rdi, [rbx + r13]
    mov rsi, r12
    sub rsi, r13
    lea rdx, [rel cv_serif]
    mov ecx, 5
    call str_find_substr_ci
    test rax, rax
    js .sno
    add r13, rax                ; absolute offset of "serif"
    test r13, r13
    jz .syes
    cmp byte [rbx + r13 - 1], '-'
    jne .syes
    add r13, 5
    jmp .sloop
.sno:
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret
.syes:
    mov eax, 1
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: css_parse_font_shorthand(rdi=node, rsi=ext, rdx=val, rcx=len)
; ============================================================================
css_parse_font_shorthand:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r15, rsi
    mov r12, rdx
    mov r13, rcx

    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cv_inherit]
    mov ecx, 7
    call str_eq_ci
    test eax, eax
    jz .chk_mono
    mov rax, [rel g_css_cur_parent]
    test rax, rax
    jz .done
    mov cl, [rax + NODE_STYLE_WEIGHT]
    mov [rbx + NODE_STYLE_WEIGHT], cl
    mov cl, [rax + NODE_STYLE_ITALIC]
    mov [rbx + NODE_STYLE_ITALIC], cl
    mov cl, [rax + NODE_STYLE_SCALE]
    mov [rbx + NODE_STYLE_SCALE], cl
    mov rdx, [rel g_css_cur_pext]
    test rdx, rdx
    jz .done
    test r15, r15
    jz .done
    mov eax, [rdx + CE_FONT_SIZE]
    mov [r15 + CE_FONT_SIZE], eax
    mov eax, [rdx + CE_LINE_HEIGHT]
    mov [r15 + CE_LINE_HEIGHT], eax
    mov eax, [rdx + CE_POS_MASK]
    and eax, CEPM_SERIF
    and dword [r15 + CE_POS_MASK], ~CEPM_SERIF
    or [r15 + CE_POS_MASK], eax
    jmp .done

.chk_mono:
    mov rdi, r12
    mov rsi, r13
    call _css_check_mono_family
    test eax, eax
    jz .chk_serif_sh
    or byte [rbx + NODE_STYLE_FLAGS], SFLAG_MONO
    test r15, r15
    jz .scan_init
    and dword [r15 + CE_POS_MASK], ~CEPM_SERIF
    jmp .scan_init
.chk_serif_sh:
    and byte [rbx + NODE_STYLE_FLAGS], ~SFLAG_MONO
    test r15, r15
    jz .scan_init
    mov rdi, r12
    mov rsi, r13
    call _css_check_serif_family
    test eax, eax
    jz .clr_serif_sh
    or dword [r15 + CE_POS_MASK], CEPM_SERIF
    jmp .scan_init
.clr_serif_sh:
    and dword [r15 + CE_POS_MASK], ~CEPM_SERIF

.scan_init:
    xor r14, r14
.tloop:
    cmp r14, r13
    jae .done
    cmp byte [r12 + r14], ' '
    jbe .tinc
    mov r8, r14
    xor ecx, ecx                ; paren depth (keep clamp(...)/1.2 as one token!)
.tscan:
    cmp r14, r13
    jae .tend
    movzx eax, byte [r12 + r14]
    cmp al, '('
    jne .ts_rp
    inc ecx
    jmp .ts_inc
.ts_rp:
    cmp al, ')'
    jne .ts_sp
    test ecx, ecx
    jz .ts_inc
    dec ecx
    jmp .ts_inc
.ts_sp:
    test ecx, ecx
    jnz .ts_inc
    cmp al, ' '
    jbe .tend
.ts_inc:
    inc r14
    jmp .tscan
.tinc:
    inc r14
    jmp .tloop
.tend:
    mov r9, r14
    sub r9, r8

    push r8
    push r9
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_bold]
    mov ecx, 4
    call str_eq_ci
    pop r9
    pop r8
    test eax, eax
    jz .chk_it
    mov byte [rbx + NODE_STYLE_WEIGHT], 1
    test r15, r15
    jz .tloop
    mov dword [r15 + CE_FONT_WEIGHT], 700
    jmp .tloop
.chk_it:
    push r8
    push r9
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_italic]
    mov ecx, 6
    call str_eq_ci
    pop r9
    pop r8
    test eax, eax
    jz .chk_num_wt
    mov byte [rbx + NODE_STYLE_ITALIC], 1
    jmp .tloop

.chk_num_wt:
    ; Recognize numeric font-weight tokens (100..900) in font shorthand!
    cmp r9, 3
    jne .chk_sz
    movzx eax, byte [r12 + r8]
    cmp al, '1'
    jb .chk_sz
    cmp al, '9'
    ja .chk_sz
    cmp byte [r12 + r8 + 1], '0'
    jne .chk_sz
    cmp byte [r12 + r8 + 2], '0'
    jne .chk_sz
    sub eax, '0'
    imul eax, 100
    test r15, r15
    jz .cnw_b
    mov [r15 + CE_FONT_WEIGHT], eax
.cnw_b:
    cmp eax, 600
    jl .cnw_norm
    mov byte [rbx + NODE_STYLE_WEIGHT], 1
    jmp .tloop
.cnw_norm:
    mov byte [rbx + NODE_STYLE_WEIGHT], 0
    jmp .tloop

.chk_sz:
    movzx eax, byte [r12 + r8]
    cmp al, '.'
    je .is_sz
    cmp al, '0'
    jb .chk_math_sz
    cmp al, '9'
    jbe .is_sz
.chk_math_sz:
    ; Accept clamp(...)/min(...)/max(...)/calc(...) font sizes!
    or al, 0x20
    cmp al, 'c'
    je .is_sz
    cmp al, 'm'
    jne .tloop
.is_sz:
    ; Find top-level '/' (outside parentheses!) for font-size/line-height
    lea rdx, [r12 + r8]
    xor rcx, rcx
    xor esi, esi                ; paren depth
.find_sl:
    cmp rcx, r9
    jae .no_sl
    movzx eax, byte [rdx + rcx]
    cmp al, '('
    jne .fsl_rp
    inc esi
    jmp .fsl_n
.fsl_rp:
    cmp al, ')'
    jne .fsl_sl
    test esi, esi
    jz .fsl_n
    dec esi
    jmp .fsl_n
.fsl_sl:
    test esi, esi
    jnz .fsl_n
    cmp al, '/'
    je .has_sl
.fsl_n:
    inc rcx
    jmp .find_sl
.no_sl:
    lea rdi, [r12 + r8]
    mov rsi, r9
    call css_parse_strict_signed_px
    test edx, edx
    jz .tloop
    cmp eax, 1
    jl .tloop
    cmp eax, 512
    jle .fs_ok1
    mov eax, 512
.fs_ok1:
    test r15, r15
    jz .done
    mov [r15 + CE_FONT_SIZE], eax
    or dword [r15 + CE_POS_MASK], CEPM_FS_SET
    cmp eax, 22
    jge .fs_s2
    mov byte [rbx + NODE_STYLE_SCALE], 1
    jmp .chk_sp_slash
.fs_s2:
    mov byte [rbx + NODE_STYLE_SCALE], 2
.chk_sp_slash:
    ; Handle CSS font shorthand with spaces around '/': e.g. "500 5.4rem / 1.2 Georgia"
    mov rcx, r14
.cssl_ws1:
    cmp rcx, r13
    jae .done
    cmp byte [r12 + rcx], ' '
    ja .cssl_c1
    inc rcx
    jmp .cssl_ws1
.cssl_c1:
    cmp byte [r12 + rcx], '/'
    jne .done
    inc rcx
.cssl_ws2:
    cmp rcx, r13
    jae .done
    cmp byte [r12 + rcx], ' '
    ja .cssl_t
    inc rcx
    jmp .cssl_ws2
.cssl_t:
    mov r8, rcx
    xor edx, edx                ; paren depth (keep calc(1.5 * 1.8rem) as one token!)
.cssl_te:
    cmp rcx, r13
    jae .cssl_go
    movzx eax, byte [r12 + rcx]
    cmp al, '('
    jne .cssl_rp
    inc edx
    jmp .cssl_ti
.cssl_rp:
    cmp al, ')'
    jne .cssl_sp
    test edx, edx
    jz .cssl_ti
    dec edx
    jmp .cssl_ti
.cssl_sp:
    test edx, edx
    jnz .cssl_ti
    cmp al, ' '
    jbe .cssl_go
.cssl_ti:
    inc rcx
    jmp .cssl_te
.cssl_go:
    lea rdi, [r12 + r8]
    mov rsi, rcx
    sub rsi, r8
    jmp .parse_lh_span

.has_sl:
    push r8
    push r9
    push rcx
    lea rdi, [r12 + r8]
    mov rsi, rcx
    call css_parse_strict_signed_px
    pop rcx
    pop r9
    pop r8
    test edx, edx
    jz .tloop
    cmp eax, 1
    jl .tloop
    cmp eax, 512
    jle .fs_ok2
    mov eax, 512
.fs_ok2:
    test r15, r15
    jz .done
    mov [r15 + CE_FONT_SIZE], eax
    or dword [r15 + CE_POS_MASK], CEPM_FS_SET
    cmp eax, 22
    jge .fs2_s2
    mov byte [rbx + NODE_STYLE_SCALE], 1
    jmp .parse_lh
.fs2_s2:
    mov byte [rbx + NODE_STYLE_SCALE], 2

.parse_lh:
    lea rdi, [r12 + r8]
    lea rdi, [rdi + rcx + 1]
    mov rsi, r9
    sub rsi, rcx
    dec rsi
.parse_lh_span:
    ; Try strict length / calc(...) first (e.g. "calc(1.5 * 1.8rem)"), then unitless multiplier!
    push rdi
    push rsi
    call css_parse_strict_signed_px
    pop rsi
    pop rdi
    test edx, edx
    jnz .lh_px
    call css_parse_atom_len_ex
    cmp edx, 1
    je .lh_px
    cmp edx, 3
    jne .done
    mov ecx, [r15 + CE_FONT_SIZE]
    imul rax, rcx
    add rax, 500
    xor edx, edx
    mov rcx, 1000
    div rcx
.lh_px:
    cmp eax, 1
    jl .done
    cmp eax, 512
    jle .lh_st
    mov eax, 512
.lh_st:
    mov [r15 + CE_LINE_HEIGHT], eax
    or dword [r15 + CE_POS_MASK], CEPM_LH_SET

.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; css_parse_inline_prop(rdi=node_ptr, rsi=prop_ptr, rdx=prop_len, rcx=val_ptr, r8=val_len)
; Full CSS2.1/CSS3/CSS4 property dispatcher.
; ============================================================================
css_parse_inline_prop:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 600                ; [rsp..23]=tmp, [rsp+24]=saved_node_ptr, [rsp+32..543]=var_buf[512], [rsp+544..599]=scratch
    mov rbx, rdi                ; node_ptr
    mov rax, [rel g_css_cur_node_ptr]
    mov [rsp + 24], rax
    mov [rel g_css_cur_node_ptr], rbx

    ; Trim prop
    mov rdi, rsi
    mov rsi, rdx
    push rcx
    push r8
    call trim_ws
    mov r12, rax                ; prop_ptr
    mov r13, rdx                ; prop_len
    pop r8
    pop rcx

    ; Trim val & strictly validate !important (reject "! error"!)
    mov rdi, rcx
    mov rsi, r8
    call strip_important_strict
    cmp ecx, -1
    je .done
    mov r14, rax                ; val_ptr
    mov r15, rdx                ; val_len

    test r13, r13
    jz .done
    test r15, r15
    jz .done

    ; CSS Custom Property definition: "--name: value"
    ; Store raw unexpanded token value (CSS Custom Properties §2.1) so out-of-order
    ; @layer / :root / scoped var() chains resolve lazily at usage time!
    ; Only expand eagerly when value self-references the exact same --name being defined.
    cmp r13, 3
    jb .chk_var_expand
    cmp byte [r12], '-'
    jne .chk_var_expand
    cmp byte [r12 + 1], '-'
    jne .chk_var_expand
    cmp r15, 5
    jb .set_var_raw
    mov rdi, r14
    mov rsi, r15
    mov rdx, r12
    mov rcx, r13
    call str_find_substr_ci
    test rax, rax
    js .set_var_raw
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rsp + 32]
    mov ecx, 511
    call css_expand_vars
    test rax, rax
    jz .set_var_raw
    lea r14, [rsp + 32]
    mov r15, rax
.set_var_raw:
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov rcx, r15
    call css_set_var
    jmp .done

.chk_var_expand:
    cmp r15, 5
    jb .after_var_expand
    ; Never truncate large data-URI declarations (>= 512 bytes) into the 512-byte stack var_buf
    ; (also preserves persistent CSS arena pointer for CE_BG_URL_PTR!)
    cmp r15, 512
    jae .after_var_expand
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_var_lp]
    mov ecx, 4
    call str_find_substr_ci
    test rax, rax
    js .after_var_expand
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rsp + 32]
    mov ecx, 511
    call css_expand_vars
    lea r14, [rsp + 32]
    mov r15, rax
    mov rdi, r14
    mov rsi, r15
    call trim_ws
    mov r14, rax
    mov r15, rdx
    test r15, r15
    jz .done
.after_var_expand:

    ; --- color ---
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_color]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .do_color

    ; --- background-color / background / background-image ---
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_bg_color]
    mov ecx, 16
    call str_eq_ci
    test eax, eax
    jnz .do_bg_col
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_bg]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jnz .do_bg
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_bg_image]
    mov ecx, 16
    call str_eq_ci
    test eax, eax
    jnz .do_bg_image
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_bg_repeat]
    mov ecx, 17
    call str_eq_ci
    test eax, eax
    jnz .do_bg_repeat
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_mask_image]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jnz .do_mask_image
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_webkit_mask_img]
    mov ecx, 18
    call str_eq_ci
    test eax, eax
    jnz .do_mask_image
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_mask]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .do_mask_image
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_webkit_mask]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jnz .do_mask_image

    ; --- display ---
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_display]
    mov ecx, 7
    call str_eq_ci
    test eax, eax
    jnz .do_display

    ; --- margin & logical margins ---
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_margin]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .do_margin
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_m_top]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jnz .do_m_top
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_m_bot]
    mov ecx, 13
    call str_eq_ci
    test eax, eax
    jnz .do_m_bot
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_m_left]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jnz .do_m_left
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_m_right]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jnz .do_m_right
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_m_inline]
    mov ecx, 13
    call str_eq_ci
    test eax, eax
    jnz .do_m_inline
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_m_inline_s]
    mov ecx, 19
    call str_eq_ci
    test eax, eax
    jnz .do_m_left
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_m_inline_e]
    mov ecx, 17
    call str_eq_ci
    test eax, eax
    jnz .do_m_right
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_m_block]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jnz .do_m_block
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_m_block_s]
    mov ecx, 18
    call str_eq_ci
    test eax, eax
    jnz .do_m_top
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_m_block_e]
    mov ecx, 16
    call str_eq_ci
    test eax, eax
    jnz .do_m_bot

    ; --- padding & logical paddings ---
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_padding]
    mov ecx, 7
    call str_eq_ci
    test eax, eax
    jnz .do_padding
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_p_top]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jnz .do_p_top
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_p_bot]
    mov ecx, 14
    call str_eq_ci
    test eax, eax
    jnz .do_p_bot
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_p_left]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jnz .do_p_left
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_p_right]
    mov ecx, 13
    call str_eq_ci
    test eax, eax
    jnz .do_p_right
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_p_inline]
    mov ecx, 14
    call str_eq_ci
    test eax, eax
    jnz .do_p_inline
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_p_inline_s]
    mov ecx, 20
    call str_eq_ci
    test eax, eax
    jnz .do_p_left
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_p_inline_e]
    mov ecx, 18
    call str_eq_ci
    test eax, eax
    jnz .do_p_right
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_p_block]
    mov ecx, 13
    call str_eq_ci
    test eax, eax
    jnz .do_p_block
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_p_block_s]
    mov ecx, 19
    call str_eq_ci
    test eax, eax
    jnz .do_p_top
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_p_block_e]
    mov ecx, 17
    call str_eq_ci
    test eax, eax
    jnz .do_p_bot

    ; --- Typography ---
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_font]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .do_font
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_font_size]
    mov ecx, 9
    call str_eq_ci
    test eax, eax
    jnz .do_font_size
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_line_height]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jnz .do_line_height
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_font_weight]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jnz .do_font_weight
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_font_style]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jnz .do_font_style
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_font_family]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jnz .do_font_family
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_text_align]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jnz .do_text_align
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_text_dec]
    mov ecx, 15
    call str_eq_ci
    test eax, eax
    jnz .do_text_dec
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_text_dec_line]
    mov ecx, 20
    call str_eq_ci
    test eax, eax
    jnz .do_text_dec
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_text_transform]
    mov ecx, 14
    call str_eq_ci
    test eax, eax
    jnz .do_text_transform
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_text_overflow]
    mov ecx, 13
    call str_eq_ci
    test eax, eax
    jnz .do_text_overflow
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_letter_spacing]
    mov ecx, 14
    call str_eq_ci
    test eax, eax
    jnz .do_letter_spacing

    ; --- Borders ---
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .do_border
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_top]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jnz .do_border_top
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_right]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jnz .do_border_right
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_bot]
    mov ecx, 13
    call str_eq_ci
    test eax, eax
    jnz .do_border_bot
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_left]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jnz .do_border_left
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_col]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jnz .do_border_col
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_tc]
    mov ecx, 16
    call str_eq_ci
    test eax, eax
    jnz .do_border_tc
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_rc]
    mov ecx, 18
    call str_eq_ci
    test eax, eax
    jnz .do_border_rc
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_bc]
    mov ecx, 19
    call str_eq_ci
    test eax, eax
    jnz .do_border_bc
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_lc]
    mov ecx, 17
    call str_eq_ci
    test eax, eax
    jnz .do_border_lc
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_style]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jnz .do_border_style
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_ts]
    mov ecx, 16
    call str_eq_ci
    test eax, eax
    jnz .do_border_ts
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_rs]
    mov ecx, 18
    call str_eq_ci
    test eax, eax
    jnz .do_border_rs
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_bs]
    mov ecx, 19
    call str_eq_ci
    test eax, eax
    jnz .do_border_bs
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_ls]
    mov ecx, 17
    call str_eq_ci
    test eax, eax
    jnz .do_border_ls
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_w]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jnz .do_border_w
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_tw]
    mov ecx, 16
    call str_eq_ci
    test eax, eax
    jnz .do_border_tw
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_rw]
    mov ecx, 18
    call str_eq_ci
    test eax, eax
    jnz .do_border_rw
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_bw]
    mov ecx, 19
    call str_eq_ci
    test eax, eax
    jnz .do_border_bw
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_lw]
    mov ecx, 17
    call str_eq_ci
    test eax, eax
    jnz .do_border_lw
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_rad]
    mov ecx, 13
    call str_eq_ci
    test eax, eax
    jnz .do_border_rad
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_tl_rad]
    mov ecx, 22
    call str_eq_ci
    test eax, eax
    jnz .do_border_rad_corner
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_tr_rad]
    mov ecx, 23
    call str_eq_ci
    test eax, eax
    jnz .do_border_rad_corner
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_bl_rad]
    mov ecx, 25
    call str_eq_ci
    test eax, eax
    jnz .do_border_rad_corner
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_border_br_rad]
    mov ecx, 26
    call str_eq_ci
    test eax, eax
    jnz .do_border_rad_corner

    ; --- Flexbox & Grid ---
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_flex_dir]
    mov ecx, 14
    call str_eq_ci
    test eax, eax
    jnz .do_flex_dir
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_flex_flow]
    mov ecx, 9
    call str_eq_ci
    test eax, eax
    jnz .do_flex_flow
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_just_cont]
    mov ecx, 15
    call str_eq_ci
    test eax, eax
    jnz .do_just_cont
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_align_items]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jnz .do_align_items
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_align_self]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jnz .do_align_self
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_flex_wrap]
    mov ecx, 9
    call str_eq_ci
    test eax, eax
    jnz .do_flex_wrap
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_flex_grow]
    mov ecx, 9
    call str_eq_ci
    test eax, eax
    jnz .do_flex_grow
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_flex_shrink]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jnz .do_flex_shrink
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_flex_basis]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jnz .do_flex_basis
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_flex]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .do_flex_short
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_order]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .do_order
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_gap]
    mov ecx, 3
    call str_eq_ci
    test eax, eax
    jnz .do_gap
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_col_gap]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jnz .do_col_gap
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_row_gap]
    mov ecx, 7
    call str_eq_ci
    test eax, eax
    jnz .do_row_gap
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_grid_cols]
    mov ecx, 21
    call str_eq_ci
    test eax, eax
    jnz .do_grid_cols
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_grid_template]
    mov ecx, 13
    call str_eq_ci
    test eax, eax
    jnz .do_grid_template
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_grid_areas]
    mov ecx, 19
    call str_eq_ci
    test eax, eax
    jnz .do_grid_areas
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_grid_area]
    mov ecx, 9
    call str_eq_ci
    test eax, eax
    jnz .do_grid_area
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_grid_col]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jnz .do_grid_col_span
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_grid_row]
    mov ecx, 8
    call str_eq_ci
    test eax, eax
    jnz .do_grid_row_span

    ; --- Position, Inset, Clip, Overflow, Box Sizing ---
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_position]
    mov ecx, 8
    call str_eq_ci
    test eax, eax
    jnz .do_position
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_top]
    mov ecx, 3
    call str_eq_ci
    test eax, eax
    jnz .do_top
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_left]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .do_left
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_right]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .do_right
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_bottom]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .do_bottom
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_inset]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .do_inset
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_inset_inline]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jnz .do_inset_inline
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_inset_block]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jnz .do_inset_block
    mov rdi, r12
    mov rsi, r13
    ; logical insets map to physical ones for horizontal-tb ltr (RTL would swap inline-start/end)
    lea rdx, [rel cp_inset_block_start]
    mov ecx, 17
    call str_eq_ci
    test eax, eax
    jnz .do_top
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_inset_block_end]
    mov ecx, 15
    call str_eq_ci
    test eax, eax
    jnz .do_bottom
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_inset_inline_start]
    mov ecx, 18
    call str_eq_ci
    test eax, eax
    jnz .do_left
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_inset_inline_end]
    mov ecx, 16
    call str_eq_ci
    test eax, eax
    jnz .do_right
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_overflow]
    mov ecx, 8
    call str_eq_ci
    test eax, eax
    jnz .do_overflow
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_overflow_x]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jnz .do_overflow
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_overflow_y]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jnz .do_overflow
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_clip]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .do_clip
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_clip_path]
    mov ecx, 9
    call str_eq_ci
    test eax, eax
    jnz .do_clip_path
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_visibility]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jnz .do_visibility
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_white_space]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jnz .do_white_space
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_list_style]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jnz .do_list_style
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_list_style_type]
    mov ecx, 15
    call str_eq_ci
    test eax, eax
    jnz .do_list_style
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_width]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .do_width
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_inline_size]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jnz .do_width
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_min_width]
    mov ecx, 9
    call str_eq_ci
    test eax, eax
    jnz .do_min_width
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_max_width]
    mov ecx, 9
    call str_eq_ci
    test eax, eax
    jnz .do_max_width
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_height]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .do_height
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_block_size]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jnz .do_height
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_min_height]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jnz .do_min_height
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_aspect_ratio]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jnz .do_aspect_ratio
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_max_height]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jnz .do_max_height
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_z_index]
    mov ecx, 7
    call str_eq_ci
    test eax, eax
    jnz .do_z_index
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_opacity]
    mov ecx, 7
    call str_eq_ci
    test eax, eax
    jnz .do_opacity
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_box_shadow]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jnz .do_box_shadow
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_box_sizing]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jnz .do_box_sizing
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_transform]
    mov ecx, 9
    call str_eq_ci
    test eax, eax
    jnz .do_transform
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_float]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .do_float
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cp_clear]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .do_clear
    jmp .done

; ---- Property Handlers ----
.do_color:
    ; CSS Color 4: color: inherit / unset / currentColor inherits parent's foreground!
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_inherit]
    mov ecx, 7
    call str_eq_ci
    test eax, eax
    jnz .col_inherit
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_unset]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .col_inherit
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_currentcolor]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jnz .col_inherit
    mov rdi, r14
    mov rsi, r15
    mov rdx, rsp
    call css_parse_color
    test eax, eax
    jz .done
    mov eax, [rsp]
    mov [rbx + NODE_STYLE_FG], eax
    or byte [rbx + NODE_STYLE_FLAGS], SFLAG_HAS_FG
    jmp .done
.col_inherit:
    mov rax, [rel g_css_cur_parent]
    test rax, rax
    jz .col_inh_def
    mov eax, [rax + NODE_STYLE_FG]
    jmp .col_inh_set
.col_inh_def:
    mov eax, 0xFF1F2328
.col_inh_set:
    mov [rbx + NODE_STYLE_FG], eax
    or byte [rbx + NODE_STYLE_FLAGS], SFLAG_HAS_FG
    jmp .done

.do_mask_image:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    ; Check "none"
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_none]
    mov ecx, 4
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .mi_find_url
    and dword [r8 + CE_POS_MASK], ~CEPM_HAS_MASK
    mov qword [r8 + CE_MASK_URL_PTR], 0
    mov dword [r8 + CE_MASK_URL_LEN], 0
    mov dword [r8 + CE_MASK_IMG_IDX], 0
    jmp .done
.mi_find_url:
    ; Locate "url(" anywhere inside mask / mask-image / -webkit-mask-image value
    push r8
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_url_lp]
    mov ecx, 4
    call str_find_substr_ci
    pop r8
    test rax, rax
    js .done
    lea r9, [r14 + rax + 4]     ; start after "url("
    mov r10, r15
    sub r10, rax
    sub r10, 4                  ; remaining length
    ; Trim leading ws
.mi_lws:
    test r10, r10
    jle .done
    cmp byte [r9], ' '
    ja .mi_chk_q
    inc r9
    dec r10
    jmp .mi_lws
.mi_chk_q:
    movzx ecx, byte [r9]
    cmp cl, '"'
    je .mi_quoted
    cmp cl, "'"
    je .mi_quoted
    ; Unquoted URL: scan until ')' (respecting balanced parens just in case)
    xor r11, r11
.mi_unq:
    cmp r11, r10
    jae .mi_trim_end
    cmp byte [r9 + r11], ')'
    je .mi_trim_end
    inc r11
    jmp .mi_unq
.mi_quoted:
    inc r9
    dec r10
    xor r11, r11
.mi_qscan:
    cmp r11, r10
    jae .mi_trim_end
    movzx eax, byte [r9 + r11]
    cmp al, '\'
    jne .mi_qchk
    lea rdx, [r11 + 1]
    cmp rdx, r10
    jae .mi_trim_end
    add r11, 2
    jmp .mi_qscan
.mi_qchk:
    cmp al, cl
    je .mi_trim_end
    inc r11
    jmp .mi_qscan
.mi_trim_end:
    ; Trim trailing whitespace from [r9 .. r9 + r11)
.mi_rws:
    test r11, r11
    jle .done
    cmp byte [r9 + r11 - 1], ' '
    ja .mi_have_url
    dec r11
    jmp .mi_rws
.mi_have_url:
    ; If r9 is inside the stack var_buf [rsp .. rsp+1024), copy to persistent g_mask_url_pool!
    mov rax, r9
    sub rax, rsp
    cmp rax, 1024
    jae .mi_store_ptr
    mov eax, [rel g_mask_url_pos]
    lea rcx, [rax + r11 + 1]
    cmp rcx, 65536
    ja .done
    lea rdi, [rel g_mask_url_pool]
    add rdi, rax
    push rdi
    push r8
    push r11
    mov rsi, r9
    mov rdx, r11
    call mem_copy
    pop r11
    pop r8
    pop r9
    mov byte [r9 + r11], 0
    mov eax, [rel g_mask_url_pos]
    add eax, r11d
    inc eax
    mov [rel g_mask_url_pos], eax
.mi_store_ptr:
    mov [r8 + CE_MASK_URL_PTR], r9
    mov [r8 + CE_MASK_URL_LEN], r11d
    mov dword [r8 + CE_MASK_IMG_IDX], 0
    or dword [r8 + CE_POS_MASK], CEPM_HAS_MASK
    jmp .done

.do_bg_col:
    mov rdi, rbx
    mov rsi, [rel g_css_cur_ext]
    mov rdx, r14
    mov rcx, r15
    xor r8d, r8d
    call css_parse_background
    jmp .done

.do_bg:
    mov rdi, rbx
    mov rsi, [rel g_css_cur_ext]
    mov rdx, r14
    mov rcx, r15
    mov r8d, 1
    call css_parse_background
    jmp .done

.do_bg_image:
    mov rdi, rbx
    mov rsi, [rel g_css_cur_ext]
    mov rdx, r14
    mov rcx, r15
    mov r8d, 2
    call css_parse_background
    jmp .done

.do_bg_repeat:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_no_repeat]
    mov ecx, 9
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .dbr_clr
    or dword [r8 + CE_POS_MASK], CEPM_BG_NOREPEAT
    jmp .done
.dbr_clr:
    and dword [r8 + CE_POS_MASK], ~CEPM_BG_NOREPEAT
    jmp .done

.do_display:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_none]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jz .d_blk
    mov byte [rbx + NODE_STYLE_DISPLAY], DISPLAY_NONE
    jmp .done
.d_blk:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_block]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .set_blk
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_list_item]
    mov ecx, 9
    call str_eq_ci
    test eax, eax
    jnz .set_blk
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_table]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .set_table
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_table_row]
    mov ecx, 9
    call str_eq_ci
    test eax, eax
    jnz .set_table_row
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_table_cell]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jnz .set_table_cell
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_flex]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .set_flex
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_inline_flex]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jnz .set_inline_flex
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_grid]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .set_grid
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_inline_grid]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jnz .set_grid
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_contents]
    mov ecx, 8
    call str_eq_ci
    test eax, eax
    jnz .set_contents
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_inline]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jz .d_ib
    mov byte [rbx + NODE_STYLE_DISPLAY], DISPLAY_INLINE
    jmp .done
.d_ib:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_inline_block]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jz .done
    mov byte [rbx + NODE_STYLE_DISPLAY], DISPLAY_INLINE_BLOCK
    jmp .done
.set_table:
    mov byte [rbx + NODE_STYLE_DISPLAY], DISPLAY_TABLE
    jmp .done
.set_table_row:
    mov byte [rbx + NODE_STYLE_DISPLAY], DISPLAY_TABLE_ROW
    jmp .done
.set_table_cell:
    mov byte [rbx + NODE_STYLE_DISPLAY], DISPLAY_TABLE_CELL
    jmp .done
.set_flex:
    mov byte [rbx + NODE_STYLE_DISPLAY], DISPLAY_FLEX
    jmp .done
.set_inline_flex:
    mov byte [rbx + NODE_STYLE_DISPLAY], DISPLAY_INLINE_FLEX
    jmp .done
.set_grid:
    mov byte [rbx + NODE_STYLE_DISPLAY], DISPLAY_GRID
    jmp .done
.set_contents:
    mov byte [rbx + NODE_STYLE_DISPLAY], DISPLAY_CONTENTS
    jmp .done
.set_blk:
    mov byte [rbx + NODE_STYLE_DISPLAY], DISPLAY_BLOCK
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    or dword [r8 + CE_POS_MASK], CEPM_LIST_NONE
    jmp .done

.do_margin:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rbx + NODE_STYLE_M_TOP]
    mov ecx, 1
    call parse_box_shorthand
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    or dword [r8 + CE_POS_MASK], (CEPM_MT_SET | CEPM_MB_SET)
    jmp .done
.do_m_top:
    mov rdi, r14
    mov rsi, r15
    call css_parse_strict_signed_px
    test edx, edx
    jz .done
    mov [rbx + NODE_STYLE_M_TOP], eax
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    or dword [r8 + CE_POS_MASK], CEPM_MT_SET
    jmp .done
.do_m_bot:
    mov rdi, r14
    mov rsi, r15
    call css_parse_strict_signed_px
    test edx, edx
    jz .done
    mov [rbx + NODE_STYLE_M_BOT], eax
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    or dword [r8 + CE_POS_MASK], CEPM_MB_SET
    jmp .done
.do_m_left:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_auto]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .ml_auto
    mov rdi, r14
    mov rsi, r15
    call css_parse_strict_signed_px
    test edx, edx
    jz .done
    mov [rbx + NODE_STYLE_M_LEFT], eax
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    and byte [r8 + CE_EXTRA_FLAGS], ~CEEF_ML_AUTO
    and dword [r8 + CE_POS_MASK], ~CEPM_MARGIN_AUTO
    jmp .done
.ml_auto:
    mov dword [rbx + NODE_STYLE_M_LEFT], 0
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    or byte [r8 + CE_EXTRA_FLAGS], CEEF_ML_AUTO
    jmp .done
.do_m_right:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_auto]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .mr_auto
    mov rdi, r14
    mov rsi, r15
    call css_parse_strict_signed_px
    test edx, edx
    jz .done
    mov [rbx + NODE_STYLE_M_RIGHT], eax
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    and byte [r8 + CE_EXTRA_FLAGS], ~CEEF_MR_AUTO
    and dword [r8 + CE_POS_MASK], ~CEPM_MARGIN_AUTO
    jmp .done
.mr_auto:
    mov dword [rbx + NODE_STYLE_M_RIGHT], 0
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    or byte [r8 + CE_EXTRA_FLAGS], CEEF_MR_AUTO
    jmp .done
.do_m_inline:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_auto]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jz .mi_len
    mov dword [rbx + NODE_STYLE_M_LEFT], 0
    mov dword [rbx + NODE_STYLE_M_RIGHT], 0
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    or dword [r8 + CE_POS_MASK], CEPM_MARGIN_AUTO
    or byte [r8 + CE_EXTRA_FLAGS], (CEEF_ML_AUTO | CEEF_MR_AUTO)
    jmp .done
.mi_len:
    mov rdi, r14
    mov rsi, r15
    call css_parse_strict_signed_px
    test edx, edx
    jz .done
    mov [rbx + NODE_STYLE_M_LEFT], eax
    mov [rbx + NODE_STYLE_M_RIGHT], eax
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    and byte [r8 + CE_EXTRA_FLAGS], ~(CEEF_ML_AUTO | CEEF_MR_AUTO)
    jmp .done
.do_m_block:
    ; Supports 1 or 2 values: margin-block: <start> [<end>]
    mov rdi, r14
    mov rsi, r15
    mov rdx, rsp
    mov ecx, 1
    call parse_box_shorthand
    mov eax, [rsp + 0]
    mov [rbx + NODE_STYLE_M_TOP], eax
    mov eax, [rsp + 8]
    mov [rbx + NODE_STYLE_M_BOT], eax
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    or dword [r8 + CE_POS_MASK], (CEPM_MT_SET | CEPM_MB_SET)
    jmp .done

.do_padding:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rbx + NODE_STYLE_P_TOP]
    xor ecx, ecx
    call parse_box_shorthand
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    or dword [r8 + CE_POS_MASK], (CEPM_PT_SET | CEPM_PB_SET | CEPM_PL_SET | CEPM_PR_SET)
    jmp .done
.do_p_top:
    mov rdi, r14
    mov rsi, r15
    call css_parse_strict_signed_px
    test edx, edx
    jz .done
    test eax, eax
    js .done
    mov [rbx + NODE_STYLE_P_TOP], eax
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    or dword [r8 + CE_POS_MASK], CEPM_PT_SET
    jmp .done
.do_p_bot:
    mov rdi, r14
    mov rsi, r15
    call css_parse_strict_signed_px
    test edx, edx
    jz .done
    test eax, eax
    js .done
    mov [rbx + NODE_STYLE_P_BOT], eax
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    or dword [r8 + CE_POS_MASK], CEPM_PB_SET
    jmp .done
.do_p_left:
    mov rdi, r14
    mov rsi, r15
    call css_parse_strict_signed_px
    test edx, edx
    jz .done
    test eax, eax
    js .done
    mov [rbx + NODE_STYLE_P_LEFT], eax
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    or dword [r8 + CE_POS_MASK], CEPM_PL_SET
    jmp .done
.do_p_right:
    mov rdi, r14
    mov rsi, r15
    call css_parse_strict_signed_px
    test edx, edx
    jz .done
    test eax, eax
    js .done
    mov [rbx + NODE_STYLE_P_RIGHT], eax
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    or dword [r8 + CE_POS_MASK], CEPM_PR_SET
    jmp .done
.do_p_inline:
    ; Supports 1 or 2 values: padding-inline: <start> [<end>]
    mov rdi, r14
    mov rsi, r15
    mov rdx, rsp
    xor ecx, ecx
    call parse_box_shorthand
    mov eax, [rsp + 0]
    mov [rbx + NODE_STYLE_P_LEFT], eax
    mov eax, [rsp + 8]
    mov [rbx + NODE_STYLE_P_RIGHT], eax
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    or dword [r8 + CE_POS_MASK], (CEPM_PL_SET | CEPM_PR_SET)
    jmp .done
.do_p_block:
    ; Supports 1 or 2 values: padding-block: <start> [<end>] (e.g. "padding-block: .5rem 0")
    mov rdi, r14
    mov rsi, r15
    mov rdx, rsp
    xor ecx, ecx
    call parse_box_shorthand
    mov eax, [rsp + 0]
    mov [rbx + NODE_STYLE_P_TOP], eax
    mov eax, [rsp + 8]
    mov [rbx + NODE_STYLE_P_BOT], eax
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    or dword [r8 + CE_POS_MASK], (CEPM_PT_SET | CEPM_PB_SET)
    jmp .done

.do_font:
    mov rdi, rbx
    mov rsi, [rel g_css_cur_ext]
    mov rdx, r14
    mov rcx, r15
    call css_parse_font_shorthand
    jmp .done

.do_font_size:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_strict_signed_px
    pop r8
    test edx, edx
    jnz .dfs_have_px
    ; Support percentage font-size (e.g. html { font-size: 62.5%; } -> 10px!)
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_atom_len_ex
    pop r8
    cmp edx, 2
    jne .done
    test eax, eax
    js .done
    mov ecx, [r8 + CE_FONT_SIZE]
    test ecx, ecx
    jg .dfs_pct_base
    mov ecx, 16
.dfs_pct_base:
    imul rax, rcx
    add rax, 5000
    xor edx, edx
    mov rcx, 10000
    div rcx
    test eax, eax
    jnz .dfs_pos
    mov eax, 1
    jmp .dfs_pos
.dfs_have_px:
    test eax, eax
    js .done
    jnz .dfs_pos
    ; Explicit font-size: 0 -> store sentinel -1 (renders 0px text!)
    mov dword [r8 + CE_FONT_SIZE], -1
    or dword [r8 + CE_POS_MASK], CEPM_FS_SET
    mov byte [rbx + NODE_STYLE_SCALE], 1
    jmp .done
.dfs_pos:
    cmp eax, 512
    jle .dfs_ok
    mov eax, 512
.dfs_ok:
    mov [r8 + CE_FONT_SIZE], eax
    or dword [r8 + CE_POS_MASK], CEPM_FS_SET
    cmp eax, 22
    jge .dfs_s2
    mov byte [rbx + NODE_STYLE_SCALE], 1
    jmp .done
.dfs_s2:
    mov byte [rbx + NODE_STYLE_SCALE], 2
    jmp .done

.do_line_height:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_atom_len_ex
    pop r8
    cmp edx, 1
    je .dlh_px
    cmp edx, 3
    jne .done
    mov ecx, [r8 + CE_FONT_SIZE]
    test ecx, ecx
    jg .dlh_mul
    mov ecx, 16
.dlh_mul:
    imul rax, rcx
    add rax, 500
    xor edx, edx
    mov rcx, 1000
    div rcx
.dlh_px:
    cmp eax, 1
    jl .done
    cmp eax, 512
    jle .dlh_st
    mov eax, 512
.dlh_st:
    mov [r8 + CE_LINE_HEIGHT], eax
    or dword [r8 + CE_POS_MASK], CEPM_LH_SET
    jmp .done

.do_font_weight:
    mov r8, [rel g_css_cur_ext]
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_bold]
    mov ecx, 4
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .fw_700
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_bolder]
    mov ecx, 6
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .fw_700
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_normal]
    mov ecx, 6
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .fw_400
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_lighter]
    mov ecx, 7
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .fw_300
    mov rdi, r14
    mov rsi, r15
    mov rdx, rsp
    push r8
    call dec_to_i64
    pop r8
    test rax, rax
    jz .done
    mov rax, [rsp]
    cmp rax, 100
    jl .done
    cmp rax, 900
    jg .done
    test r8, r8
    jz .fw_chk
    mov [r8 + CE_FONT_WEIGHT], eax
.fw_chk:
    cmp rax, 600
    jge .fw_bold
    mov byte [rbx + NODE_STYLE_WEIGHT], 0
    jmp .done
.fw_700:
    test r8, r8
    jz .fw_bold
    mov dword [r8 + CE_FONT_WEIGHT], 700
.fw_bold:
    mov byte [rbx + NODE_STYLE_WEIGHT], 1
    jmp .done
.fw_400:
    test r8, r8
    jz .fw_norm
    mov dword [r8 + CE_FONT_WEIGHT], 400
.fw_norm:
    mov byte [rbx + NODE_STYLE_WEIGHT], 0
    jmp .done
.fw_300:
    test r8, r8
    jz .fw_norm
    mov dword [r8 + CE_FONT_WEIGHT], 300
    jmp .fw_norm

.do_font_style:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_italic]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .fs_it
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_oblique]
    mov ecx, 7
    call str_eq_ci
    test eax, eax
    jnz .fs_it
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_normal]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jz .done
    mov byte [rbx + NODE_STYLE_ITALIC], 0
    jmp .done
.fs_it:
    mov byte [rbx + NODE_STYLE_ITALIC], 1
    jmp .done

.do_font_family:
    mov r8, [rel g_css_cur_ext]
    mov rdi, r14
    mov rsi, r15
    push r8
    call _css_check_mono_family
    pop r8
    test eax, eax
    jz .ff_not_mono
    or byte [rbx + NODE_STYLE_FLAGS], SFLAG_MONO
    test r8, r8
    jz .done
    and dword [r8 + CE_POS_MASK], ~CEPM_SERIF
    jmp .done
.ff_not_mono:
    and byte [rbx + NODE_STYLE_FLAGS], ~SFLAG_MONO
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    push r8
    call _css_check_serif_family
    pop r8
    test eax, eax
    jz .ff_not_serif
    or dword [r8 + CE_POS_MASK], CEPM_SERIF
    ; Display serif faces (e.g. "DM Serif Display", "Playfair Display") have heavy display strokes
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_display_font]
    mov ecx, 7
    push r8
    call str_find_substr_ci
    pop r8
    test rax, rax
    js .done
    mov byte [rbx + NODE_STYLE_WEIGHT], 1
    jmp .done
.ff_not_serif:
    and dword [r8 + CE_POS_MASK], ~CEPM_SERIF
    jmp .done

.do_text_align:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_center]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jz .ta_r
    mov byte [rbx + NODE_STYLE_ALIGN], ALIGN_CENTER
    jmp .done
.ta_r:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_right]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jz .ta_l
    mov byte [rbx + NODE_STYLE_ALIGN], ALIGN_RIGHT
    jmp .done
.ta_l:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_left]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jz .done
    mov byte [rbx + NODE_STYLE_ALIGN], ALIGN_LEFT
    jmp .done

.do_text_dec:
    mov r8, [rel g_css_cur_ext]
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_none]
    mov ecx, 4
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .td_set_none
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_inherit]
    mov ecx, 7
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .td_scan
    ; text-decoration: inherit -> copy parent's underline state (clears UA <a> underline!)
    mov rax, [rel g_css_cur_parent]
    test rax, rax
    jz .td_set_none
    test byte [rax + NODE_STYLE_FLAGS], SFLAG_UNDERLINE
    jnz .td_inh_ul
    mov rcx, [rel g_css_cur_pext]
    test rcx, rcx
    jz .td_set_none
    test dword [rcx + CE_TEXT_DEC], 2
    jz .td_set_none
.td_inh_ul:
    or byte [rbx + NODE_STYLE_FLAGS], SFLAG_UNDERLINE
    test r8, r8
    jz .done
    and dword [r8 + CE_TEXT_DEC], ~1
    or dword [r8 + CE_TEXT_DEC], 2
    jmp .done
.td_set_none:
    and byte [rbx + NODE_STYLE_FLAGS], ~(SFLAG_UNDERLINE | SFLAG_STRIKE)
    test r8, r8
    jz .done
    and dword [r8 + CE_TEXT_DEC], ~7
    or dword [r8 + CE_TEXT_DEC], 1
    jmp .done
.td_scan:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_underline]
    mov ecx, 9
    push r8
    call str_find_substr_ci
    pop r8
    test rax, rax
    js .td_chk_st
    or byte [rbx + NODE_STYLE_FLAGS], SFLAG_UNDERLINE
    test r8, r8
    jz .td_chk_st
    and dword [r8 + CE_TEXT_DEC], ~1
    or dword [r8 + CE_TEXT_DEC], 2
.td_chk_st:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_line_through]
    mov ecx, 12
    push r8
    call str_find_substr_ci
    pop r8
    test rax, rax
    js .done
    or byte [rbx + NODE_STYLE_FLAGS], SFLAG_STRIKE
    test r8, r8
    jz .done
    and dword [r8 + CE_TEXT_DEC], ~1
    or dword [r8 + CE_TEXT_DEC], 4
    jmp .done

.do_text_transform:
    mov r8, [rel g_css_cur_ext]
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_uppercase]
    mov ecx, 9
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .tt_up
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_lowercase]
    mov ecx, 9
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .tt_lo
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_capitalize]
    mov ecx, 10
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .tt_cap
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_none]
    mov ecx, 4
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .done
    and byte [rbx + NODE_STYLE_FLAGS], ~SFLAG_UPPERCASE
    test r8, r8
    jz .done
    and dword [r8 + CE_TEXT_DEC], ~0x38
    jmp .done
.tt_up:
    or byte [rbx + NODE_STYLE_FLAGS], SFLAG_UPPERCASE
    test r8, r8
    jz .done
    and dword [r8 + CE_TEXT_DEC], ~0x38
    or dword [r8 + CE_TEXT_DEC], 0x08
    jmp .done
.tt_lo:
    and byte [rbx + NODE_STYLE_FLAGS], ~SFLAG_UPPERCASE
    test r8, r8
    jz .done
    and dword [r8 + CE_TEXT_DEC], ~0x38
    or dword [r8 + CE_TEXT_DEC], 0x10
    jmp .done
.tt_cap:
    and byte [rbx + NODE_STYLE_FLAGS], ~SFLAG_UPPERCASE
    test r8, r8
    jz .done
    and dword [r8 + CE_TEXT_DEC], ~0x38
    or dword [r8 + CE_TEXT_DEC], 0x20
    jmp .done

.do_text_overflow:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_ellipsis]
    mov ecx, 8
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .to_clr
    or byte [r8 + CE_EXTRA_FLAGS], CEEF_ELLIPSIS
    jmp .done
.to_clr:
    and byte [r8 + CE_EXTRA_FLAGS], ~CEEF_ELLIPSIS
    jmp .done

.do_letter_spacing:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_normal]
    mov ecx, 6
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .ls_len
    mov dword [r8 + CE_LETTER_SP], 0
    jmp .done
.ls_len:
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_strict_signed_px
    pop r8
    test edx, edx
    jz .done
    mov [r8 + CE_LETTER_SP], eax
    jmp .done

; ---- Border handlers ----
.do_border:
    mov rdi, rbx
    mov rsi, [rel g_css_cur_ext]
    mov rdx, r14
    mov rcx, r15
    mov r8d, 0x0F
    call css_parse_border_shorthand
    jmp .done
.do_border_top:
    mov rdi, rbx
    mov rsi, [rel g_css_cur_ext]
    mov rdx, r14
    mov rcx, r15
    mov r8d, 0x01
    call css_parse_border_shorthand
    jmp .done
.do_border_right:
    mov rdi, rbx
    mov rsi, [rel g_css_cur_ext]
    mov rdx, r14
    mov rcx, r15
    mov r8d, 0x02
    call css_parse_border_shorthand
    jmp .done
.do_border_bot:
    mov rdi, rbx
    mov rsi, [rel g_css_cur_ext]
    mov rdx, r14
    mov rcx, r15
    mov r8d, 0x04
    call css_parse_border_shorthand
    jmp .done
.do_border_left:
    mov rdi, rbx
    mov rsi, [rel g_css_cur_ext]
    mov rdx, r14
    mov rcx, r15
    mov r8d, 0x08
    call css_parse_border_shorthand
    jmp .done
.do_border_col:
    mov rdi, rbx
    mov rsi, [rel g_css_cur_ext]
    mov rdx, r14
    mov rcx, r15
    call css_parse_4side_color
    jmp .done
.do_border_tc:
    xor r8d, r8d
    jmp .do_bdr_1c
.do_border_rc:
    mov r8d, 1
    jmp .do_bdr_1c
.do_border_bc:
    mov r8d, 2
    jmp .do_bdr_1c
.do_border_lc:
    mov r8d, 3
.do_bdr_1c:
    mov r9, [rel g_css_cur_ext]
    test r9, r9
    jz .done
    push r8
    push r9
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rsp + 16]
    call css_parse_color
    pop r9
    pop r8
    test eax, eax
    jz .done
    mov eax, [rsp]
    mov [r9 + CE_BT_COL + r8*4], eax
    mov ecx, r8d
    mov edx, 256
    shl edx, cl
    or [r9 + CE_BDR_STYLE_MASK], edx
    jmp .done

.do_border_style:
    mov rdi, rbx
    mov rsi, [rel g_css_cur_ext]
    mov rdx, r14
    mov rcx, r15
    call css_parse_4side_style
    jmp .done
.do_border_ts:
    xor r8d, r8d
    jmp .do_bdr_1s
.do_border_rs:
    mov r8d, 1
    jmp .do_bdr_1s
.do_border_bs:
    mov r8d, 2
    jmp .do_bdr_1s
.do_border_ls:
    mov r8d, 3
.do_bdr_1s:
    mov r9, [rel g_css_cur_ext]
    test r9, r9
    jz .done
    push r8
    push r9
    mov rdi, r14
    mov rsi, r15
    call css_parse_bdr_style_tok
    pop r9
    pop r8
    test edx, edx
    jz .done
    mov ecx, r8d
    mov edx, 16
    shl edx, cl
    or [r9 + CE_BDR_STYLE_MASK], edx
    mov edx, 1
    shl edx, cl
    test eax, eax
    jz .b1s_clr
    or [r9 + CE_BDR_STYLE_MASK], edx
    or byte [rbx + NODE_STYLE_FLAGS], SFLAG_HAS_BORDER
    jmp .done
.b1s_clr:
    not edx
    and [r9 + CE_BDR_STYLE_MASK], edx
    jmp .done

.do_border_w:
    mov rdi, [rel g_css_cur_ext]
    mov rsi, r14
    mov rdx, r15
    call css_parse_4side_width
    jmp .done
.do_border_tw:
    xor r8d, r8d
    jmp .do_bdr_1w
.do_border_rw:
    mov r8d, 1
    jmp .do_bdr_1w
.do_border_bw:
    mov r8d, 2
    jmp .do_bdr_1w
.do_border_lw:
    mov r8d, 3
.do_bdr_1w:
    mov r9, [rel g_css_cur_ext]
    test r9, r9
    jz .done
    push r8
    push r9
    mov rdi, r14
    mov rsi, r15
    call css_parse_bdr_width_tok
    pop r9
    pop r8
    test edx, edx
    jz .done
    mov [r9 + CE_BT_W + r8*4], eax
    jmp .done

.do_border_rad:
    xor r9d, r9d                ; corner_only = 0
    jmp .br_parse
.do_border_rad_corner:
    mov r9d, 1                  ; corner_only = 1 (don't erase existing radius with 0)
.br_parse:
    ; Extract first token (respecting parens for calc/min/max)
    xor rcx, rcx
    xor r8d, r8d
.br_tok:
    cmp rcx, r15
    jae .br_got_tok
    movzx eax, byte [r14 + rcx]
    cmp al, '('
    jne .br_trp
    inc r8d
    jmp .br_tinc
.br_trp:
    cmp al, ')'
    jne .br_tsp
    test r8d, r8d
    jz .br_tinc
    dec r8d
    jmp .br_tinc
.br_tsp:
    test r8d, r8d
    jnz .br_tinc
    cmp al, ' '
    jbe .br_got_tok
    cmp al, '/'
    je .br_got_tok
.br_tinc:
    inc rcx
    jmp .br_tok
.br_got_tok:
    push r9
    mov rdi, r14
    mov rsi, rcx
    call css_parse_atom_len_ex
    pop r9
    cmp edx, 2
    je .br_pct
    cmp edx, 1
    je .br_px
    push r9
    mov rdi, r14
    mov rsi, r15
    call css_parse_length
    pop r9
    jmp .br_clamp
.br_pct:
    ; Percentage radius: >= 50% -> 127 (full circle/pill, clamped to min(w,h)/2 at paint time)
    cmp rax, 5000
    jl .br_pct_sm
    mov eax, 127
    jmp .br_store
.br_pct_sm:
    test rax, rax
    jle .br_zero
    xor edx, edx
    mov ecx, 100
    div rcx
    cmp eax, 1
    jge .br_clamp
    mov eax, 1
    jmp .br_clamp
.br_px:
    test rax, rax
    jg .br_clamp
.br_zero:
    xor eax, eax
    jmp .br_store
.br_clamp:
    cmp rax, 127
    jbe .br_store
    mov eax, 127
.br_store:
    test r9d, r9d
    jz .br_write
    test eax, eax
    jz .done                    ; corner-specific 0px preserves other rounded corners
.br_write:
    mov [rbx + NODE_STYLE_RADIUS], al
    jmp .done

; ---- Flexbox & Grid handlers ----
.do_flex_dir:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_column]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jz .fd_col_rev
    mov byte [rbx + NODE_STYLE_FLEX_DIR], FLEX_DIR_COL
    jmp .done
.fd_col_rev:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_col_reverse]
    mov ecx, 14
    call str_eq_ci
    test eax, eax
    jz .fd_row
    mov byte [rbx + NODE_STYLE_FLEX_DIR], (FLEX_DIR_COL | 0x80)
    jmp .done
.fd_row:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_row]
    mov ecx, 3
    call str_eq_ci
    test eax, eax
    jz .fd_row_rev
    mov byte [rbx + NODE_STYLE_FLEX_DIR], FLEX_DIR_ROW
    jmp .done
.fd_row_rev:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_row_reverse]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jz .done
    mov byte [rbx + NODE_STYLE_FLEX_DIR], (FLEX_DIR_ROW | 0x80)
    jmp .done

.do_flex_flow:
    ; CSS Flexbox: flex-flow: <flex-direction> || <flex-wrap>
    xor r9, r9
.ffw_loop:
    cmp r9, r15
    jae .done
    cmp byte [r14 + r9], ' '
    jbe .ffw_ws
    mov r10, r9
.ffw_sc:
    cmp r9, r15
    jae .ffw_tok
    cmp byte [r14 + r9], ' '
    jbe .ffw_tok
    inc r9
    jmp .ffw_sc
.ffw_ws:
    inc r9
    jmp .ffw_loop
.ffw_tok:
    mov r11, r9
    sub r11, r10
    push r9
    push r10
    push r11
    lea rdi, [r14 + r10]
    mov rsi, r11
    lea rdx, [rel cv_column]
    mov ecx, 6
    call str_eq_ci
    pop r11
    pop r10
    pop r9
    test eax, eax
    jz .ffw_colr
    mov byte [rbx + NODE_STYLE_FLEX_DIR], FLEX_DIR_COL
    jmp .ffw_loop
.ffw_colr:
    push r9
    push r10
    push r11
    lea rdi, [r14 + r10]
    mov rsi, r11
    lea rdx, [rel cv_col_reverse]
    mov ecx, 14
    call str_eq_ci
    pop r11
    pop r10
    pop r9
    test eax, eax
    jz .ffw_row
    mov byte [rbx + NODE_STYLE_FLEX_DIR], (FLEX_DIR_COL | 0x80)
    jmp .ffw_loop
.ffw_row:
    push r9
    push r10
    push r11
    lea rdi, [r14 + r10]
    mov rsi, r11
    lea rdx, [rel cv_row]
    mov ecx, 3
    call str_eq_ci
    pop r11
    pop r10
    pop r9
    test eax, eax
    jz .ffw_rowr
    mov byte [rbx + NODE_STYLE_FLEX_DIR], FLEX_DIR_ROW
    jmp .ffw_loop
.ffw_rowr:
    push r9
    push r10
    push r11
    lea rdi, [r14 + r10]
    mov rsi, r11
    lea rdx, [rel cv_row_reverse]
    mov ecx, 11
    call str_eq_ci
    pop r11
    pop r10
    pop r9
    test eax, eax
    jz .ffw_wrap
    mov byte [rbx + NODE_STYLE_FLEX_DIR], (FLEX_DIR_ROW | 0x80)
    jmp .ffw_loop
.ffw_wrap:
    push r9
    push r10
    push r11
    lea rdi, [r14 + r10]
    mov rsi, r11
    lea rdx, [rel cv_wrap]
    mov ecx, 4
    call str_eq_ci
    pop r11
    pop r10
    pop r9
    test eax, eax
    jnz .ffw_set_w
    push r9
    push r10
    push r11
    lea rdi, [r14 + r10]
    mov rsi, r11
    lea rdx, [rel cv_wrap_reverse]
    mov ecx, 12
    call str_eq_ci
    pop r11
    pop r10
    pop r9
    test eax, eax
    jz .ffw_nowrap
.ffw_set_w:
    or byte [rbx + NODE_STYLE_FLEX_GROW], 0x80
    jmp .ffw_loop
.ffw_nowrap:
    push r9
    push r10
    push r11
    lea rdi, [r14 + r10]
    mov rsi, r11
    lea rdx, [rel cv_nowrap]
    mov ecx, 6
    call str_eq_ci
    pop r11
    pop r10
    pop r9
    test eax, eax
    jz .ffw_loop
    and byte [rbx + NODE_STYLE_FLEX_GROW], 0x7F
    jmp .ffw_loop

.do_just_cont:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_flex_start]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jnz .jc_start
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_start]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .jc_start
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_center]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .jc_center
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_flex_end]
    mov ecx, 8
    call str_eq_ci
    test eax, eax
    jnz .jc_end
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_end]
    mov ecx, 3
    call str_eq_ci
    test eax, eax
    jnz .jc_end
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_space_between]
    mov ecx, 13
    call str_eq_ci
    test eax, eax
    jnz .jc_between
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_space_around]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jnz .jc_around
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_space_evenly]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jz .done
    mov byte [rbx + NODE_STYLE_FLEX_JUST], FLEX_JUST_EVENLY
    jmp .done
.jc_around:
    mov byte [rbx + NODE_STYLE_FLEX_JUST], FLEX_JUST_AROUND
    jmp .done
.jc_start:
    mov byte [rbx + NODE_STYLE_FLEX_JUST], FLEX_JUST_START
    jmp .done
.jc_center:
    mov byte [rbx + NODE_STYLE_FLEX_JUST], FLEX_JUST_CENTER
    jmp .done
.jc_end:
    mov byte [rbx + NODE_STYLE_FLEX_JUST], FLEX_JUST_END
    jmp .done
.jc_between:
    mov byte [rbx + NODE_STYLE_FLEX_JUST], FLEX_JUST_BETWEEN
    jmp .done

.do_align_items:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_flex_start]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jnz .ai_start
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_start]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .ai_start
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_center]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .ai_center
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_flex_end]
    mov ecx, 8
    call str_eq_ci
    test eax, eax
    jnz .ai_end
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_end]
    mov ecx, 3
    call str_eq_ci
    test eax, eax
    jnz .ai_end
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_stretch]
    mov ecx, 7
    call str_eq_ci
    test eax, eax
    jz .done
    mov byte [rbx + NODE_STYLE_FLEX_ALIGN], FLEX_ALIGN_STRETCH
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    and dword [r8 + CE_POS_MASK], ~CEPM_ALIGN_START
    jmp .done
.ai_start:
    mov byte [rbx + NODE_STYLE_FLEX_ALIGN], FLEX_ALIGN_START
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    or dword [r8 + CE_POS_MASK], CEPM_ALIGN_START   ; explicit start (the grid default is stretch)
    jmp .done
.ai_center:
    mov byte [rbx + NODE_STYLE_FLEX_ALIGN], FLEX_ALIGN_CENTER
    jmp .done
.ai_end:
    mov byte [rbx + NODE_STYLE_FLEX_ALIGN], FLEX_ALIGN_END
    jmp .done

.do_align_self:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_auto]
    mov ecx, 4
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .as_0
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_flex_start]
    mov ecx, 10
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .as_1
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_start]
    mov ecx, 5
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .as_1
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_center]
    mov ecx, 6
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .as_2
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_flex_end]
    mov ecx, 8
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .as_3
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_end]
    mov ecx, 3
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .as_3
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_stretch]
    mov ecx, 7
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .done
    mov byte [r8 + CE_ALIGN_SELF], 4
    jmp .done
.as_0: mov byte [r8 + CE_ALIGN_SELF], 0
    jmp .done
.as_1: mov byte [r8 + CE_ALIGN_SELF], 1
    jmp .done
.as_2: mov byte [r8 + CE_ALIGN_SELF], 2
    jmp .done
.as_3: mov byte [r8 + CE_ALIGN_SELF], 3
    jmp .done

.do_flex_wrap:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_wrap]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jz .fw_nowrap
    or byte [rbx + NODE_STYLE_FLEX_GROW], 0x80
    jmp .done
.fw_nowrap:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_nowrap]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jz .done
    and byte [rbx + NODE_STYLE_FLEX_GROW], 0x7F
    jmp .done

.do_flex_grow:
    mov rdi, r14
    mov rsi, r15
    mov rdx, rsp
    call dec_to_i64
    test rax, rax
    jz .done
    mov rax, [rsp]
    test rax, rax
    jns .fg_hi
    xor eax, eax
.fg_hi:
    cmp rax, 15
    jbe .fg_set
    mov eax, 15
.fg_set:
    mov cl, [rbx + NODE_STYLE_FLEX_GROW]
    and cl, 0x80
    or cl, al
    mov [rbx + NODE_STYLE_FLEX_GROW], cl
    jmp .done

.do_flex_shrink:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    mov rdx, rsp
    push r8
    call dec_to_i64
    pop r8
    test rax, rax
    jz .done
    mov rax, [rsp]
    test rax, rax
    jns .fsh_hi
    xor eax, eax
.fsh_hi:
    cmp rax, 15
    jbe .fsh_st
    mov eax, 15
.fsh_st:
    mov [r8 + CE_FLEX_SHRINK], al
    jmp .done

.do_flex_basis:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_auto]
    mov ecx, 4
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .fb_len
    mov dword [r8 + CE_FLEX_BASIS], 0
    and dword [r8 + CE_POS_MASK], ~CEPM_BASIS_ZERO
    jmp .done
.fb_len:
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_atom_len_ex
    pop r8
    cmp edx, 1
    je .fb_px
    cmp edx, 2
    je .fb_pct
    jmp .done
.fb_px:
    test eax, eax
    js .done
    mov [r8 + CE_FLEX_BASIS], eax
    jz .fb_set_zero
    and dword [r8 + CE_POS_MASK], ~CEPM_BASIS_ZERO
    jmp .done
.fb_pct:
    test eax, eax
    js .done
    jz .fb_set_zero
    neg eax
    mov [r8 + CE_FLEX_BASIS], eax
    and dword [r8 + CE_POS_MASK], ~CEPM_BASIS_ZERO
    jmp .done
.fb_set_zero:
    mov dword [r8 + CE_FLEX_BASIS], 0
    or dword [r8 + CE_POS_MASK], CEPM_BASIS_ZERO
    jmp .done

.do_flex_short:
    ; flex: none | auto | initial | <grow> [<shrink>] [<basis>]
    mov r8, [rel g_css_cur_ext]
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_none]
    mov ecx, 4
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .fxs_auto
    and byte [rbx + NODE_STYLE_FLEX_GROW], 0x80
    test r8, r8
    jz .done
    mov byte [r8 + CE_FLEX_SHRINK], 0
    mov dword [r8 + CE_FLEX_BASIS], 0
    and dword [r8 + CE_POS_MASK], ~CEPM_BASIS_ZERO
    jmp .done
.fxs_auto:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_auto]
    mov ecx, 4
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .fxs_init
    mov cl, [rbx + NODE_STYLE_FLEX_GROW]
    and cl, 0x80
    or cl, 1
    mov [rbx + NODE_STYLE_FLEX_GROW], cl
    test r8, r8
    jz .done
    mov byte [r8 + CE_FLEX_SHRINK], 1
    mov dword [r8 + CE_FLEX_BASIS], 0
    and dword [r8 + CE_POS_MASK], ~CEPM_BASIS_ZERO
    jmp .done
.fxs_init:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_initial]
    mov ecx, 7
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .fxs_tokens
    and byte [rbx + NODE_STYLE_FLEX_GROW], 0x80
    test r8, r8
    jz .done
    mov byte [r8 + CE_FLEX_SHRINK], 1
    mov dword [r8 + CE_FLEX_BASIS], 0
    and dword [r8 + CE_POS_MASK], ~CEPM_BASIS_ZERO
    jmp .done
.fxs_tokens:
    ; Tokenize up to 3 tokens: tok0=grow, tok1=shrink, tok2=basis
    xor r9, r9                  ; pos
    xor r10d, r10d              ; tok_idx
.fxs_loop:
    cmp r10d, 3
    jae .done
.fxs_ws:
    cmp r9, r15
    jae .done
    cmp byte [r14 + r9], ' '
    ja .fxs_tok
    inc r9
    jmp .fxs_ws
.fxs_tok:
    mov r11, r9
.fxs_sc:
    cmp r9, r15
    jae .fxs_end
    cmp byte [r14 + r9], ' '
    jbe .fxs_end
    inc r9
    jmp .fxs_sc
.fxs_end:
    cmp r10d, 0
    je .fxs_t0
    cmp r10d, 1
    je .fxs_t1
    ; tok2 = basis
    test r8, r8
    jz .done
    push r8
    push r9
    push r10
    lea rdi, [r14 + r11]
    mov rsi, r9
    sub rsi, r11
    lea rdx, [rel cv_auto]
    mov ecx, 4
    call str_eq_ci
    pop r10
    pop r9
    pop r8
    test eax, eax
    jz .fxs_t2_len
    mov dword [r8 + CE_FLEX_BASIS], 0
    and dword [r8 + CE_POS_MASK], ~CEPM_BASIS_ZERO
    jmp .done
.fxs_t2_len:
    push r8
    push r9
    push r10
    lea rdi, [r14 + r11]
    mov rsi, r9
    sub rsi, r11
    call css_parse_atom_len_ex
    pop r10
    pop r9
    pop r8
    cmp edx, 1
    je .fxs_t2_px
    cmp edx, 2
    jne .done
    test eax, eax
    jz .fxs_t2_zero
    neg eax
    mov [r8 + CE_FLEX_BASIS], eax
    and dword [r8 + CE_POS_MASK], ~CEPM_BASIS_ZERO
    jmp .done
.fxs_t2_px:
    test eax, eax
    jz .fxs_t2_zero
    mov [r8 + CE_FLEX_BASIS], eax
    and dword [r8 + CE_POS_MASK], ~CEPM_BASIS_ZERO
    jmp .done
.fxs_t2_zero:
    mov dword [r8 + CE_FLEX_BASIS], 0
    or dword [r8 + CE_POS_MASK], CEPM_BASIS_ZERO
    jmp .done
.fxs_t0:
    push r8
    push r9
    push r10
    lea rdi, [r14 + r11]
    mov rsi, r9
    sub rsi, r11
    lea rdx, [rsp + 24]
    call dec_to_i64
    pop r10
    pop r9
    pop r8
    test rax, rax
    jz .done
    mov rax, [rsp]
    test rax, rax
    jns .fxs0_hi
    xor eax, eax
.fxs0_hi:
    cmp rax, 15
    jbe .fxs0_st
    mov eax, 15
.fxs0_st:
    mov cl, [rbx + NODE_STYLE_FLEX_GROW]
    and cl, 0x80
    or cl, al
    mov [rbx + NODE_STYLE_FLEX_GROW], cl
    test r8, r8
    jz .fxs_next
    mov byte [r8 + CE_FLEX_SHRINK], 1
    ; Per CSS Flexbox §7.1.1: flex: <number> (1-value or 2-value) defaults flex-basis to 0%!
    mov dword [r8 + CE_FLEX_BASIS], 0
    or dword [r8 + CE_POS_MASK], CEPM_BASIS_ZERO
    jmp .fxs_next
.fxs_t1:
    test r8, r8
    jz .fxs_next
    push r8
    push r9
    push r10
    lea rdi, [r14 + r11]
    mov rsi, r9
    sub rsi, r11
    lea rdx, [rsp + 24]
    call dec_to_i64
    pop r10
    pop r9
    pop r8
    test rax, rax
    jz .fxs_next
    mov rax, [rsp]
    test rax, rax
    jns .fxs1_hi
    xor eax, eax
.fxs1_hi:
    cmp rax, 15
    jbe .fxs1_st
    mov eax, 15
.fxs1_st:
    mov [r8 + CE_FLEX_SHRINK], al
.fxs_next:
    inc r10d
    jmp .fxs_loop

.do_order:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    mov rdx, rsp
    push r8
    call dec_to_i64
    pop r8
    test rax, rax
    jz .done
    mov rax, [rsp]
    cmp rax, -128
    jge .ord_hi
    mov rax, -128
.ord_hi:
    cmp rax, 127
    jle .ord_st
    mov rax, 127
.ord_st:
    mov [r8 + CE_ORDER], al
    jmp .done

.do_gap:
    ; Parse 1 or 2 lengths: gap: <row> [<col>]
    mov r8, [rel g_css_cur_ext]
    xor r9, r9
    xor ecx, ecx
.gap_sp:
    cmp r9, r15
    jae .gap_single
    movzx eax, byte [r14 + r9]
    cmp al, '('
    jne .g_rp
    inc ecx
    jmp .g_inc
.g_rp:
    cmp al, ')'
    jne .g_ws
    test ecx, ecx
    jz .g_inc
    dec ecx
    jmp .g_inc
.g_ws:
    test ecx, ecx
    jnz .g_inc
    cmp al, ' '
    jbe .gap_pair
.g_inc:
    inc r9
    jmp .gap_sp
.gap_single:
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_length
    pop r8
    cmp eax, 255
    jbe .gs_ok
    mov eax, 255
.gs_ok:
    mov [rbx + NODE_STYLE_FLEX_GAP], al
    test r8, r8
    jz .done
    mov [r8 + CE_ROW_GAP], eax
    mov [r8 + CE_COL_GAP], eax
    jmp .done
.gap_pair:
    push r8
    push r9
    mov rdi, r14
    mov rsi, r9
    call css_parse_length
    pop r9
    pop r8
    test r8, r8
    jz .gp_col
    mov [r8 + CE_ROW_GAP], eax
.gp_col:
    lea rdi, [r14 + r9 + 1]
    mov rsi, r15
    sub rsi, r9
    dec rsi
    push r8
    call css_parse_length
    pop r8
    cmp eax, 255
    jbe .gp_ok
    mov eax, 255
.gp_ok:
    mov [rbx + NODE_STYLE_FLEX_GAP], al
    test r8, r8
    jz .done
    mov [r8 + CE_COL_GAP], eax
    jmp .done

.do_col_gap:
    mov r8, [rel g_css_cur_ext]
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_length
    pop r8
    cmp eax, 255
    jbe .cg_ok
    mov eax, 255
.cg_ok:
    mov [rbx + NODE_STYLE_FLEX_GAP], al
    test r8, r8
    jz .done
    mov [r8 + CE_COL_GAP], eax
    jmp .done

.do_row_gap:
    mov r8, [rel g_css_cur_ext]
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_length
    pop r8
    test r8, r8
    jz .done
    mov [r8 + CE_ROW_GAP], eax
    jmp .done

.do_grid_template:
    ; grid-template: <rows> / <cols> -> slice after '/' and parse as grid-template-columns!
    xor rcx, rcx
.gt_slash:
    cmp rcx, r15
    jae .done
    cmp byte [r14 + rcx], '/'
    je .gt_got_cols
    inc rcx
    jmp .gt_slash
.gt_got_cols:
    inc rcx
    lea rdi, [r14 + rcx]
    mov rsi, r15
    sub rsi, rcx
    call trim_ws
    mov r14, rax
    mov r15, rdx
    test r15, r15
    jz .done
    jmp .do_grid_cols

.do_grid_areas:
    ; Record (cur_node_idx, r14, r15) for child grid-area column span resolution
    mov eax, [rel g_css_cur_node]
    test eax, eax
    js .done
    lea rdi, [rel g_grid_areas]
    mov ecx, [rel g_grid_area_cnt]
    xor edx, edx
.ga_find:
    cmp edx, ecx
    jae .ga_add
    imul rsi, rdx, 24
    cmp [rdi + rsi], eax
    je .ga_store_at
    inc edx
    jmp .ga_find
.ga_add:
    cmp ecx, 64
    jae .done
    mov edx, ecx
    inc dword [rel g_grid_area_cnt]
.ga_store_at:
    imul rsi, rdx, 24
    mov [rdi + rsi + 0], eax
    mov [rdi + rsi + 8], r14
    mov [rdi + rsi + 16], r15
    jmp .done

.do_grid_area:
    ; Look up parent's grid-template-areas and count consecutive repeats of area name in its row!
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov eax, [rbx + NODE_PARENT]
    test eax, eax
    js .done
    lea rdi, [rel g_grid_areas]
    mov ecx, [rel g_grid_area_cnt]
    xor edx, edx
.ga_lu:
    cmp edx, ecx
    jae .done
    imul rsi, rdx, 24
    cmp [rdi + rsi], eax
    je .ga_found
    inc edx
    jmp .ga_lu
.ga_found:
    mov r9, [rdi + rsi + 8]     ; areas_ptr
    mov r10, [rdi + rsi + 16]   ; areas_len
    xor rcx, rcx
    ; Track multi-row grid-area spans across ALL quoted rows!
    ; [rsp+544] = best_first_col (-1), [rsp+548] = best_col_span (0)
    ; [rsp+552] = cur_row_idx (0), [rsp+556] = first_row (-1), [rsp+560] = row_span (0)
    mov dword [rsp + 544], -1
    mov dword [rsp + 548], 0
    mov dword [rsp + 552], 0
    mov dword [rsp + 556], -1
    mov dword [rsp + 560], 0
.ga_row_scan:
    cmp rcx, r10
    jae .ga_commit
    movzx eax, byte [r9 + rcx]
    cmp al, '"'
    je .ga_row_open
    cmp al, "'"
    je .ga_row_open
    inc rcx
    jmp .ga_row_scan
.ga_row_open:
    mov dl, al                  ; quote char
    inc rcx
    xor r11d, r11d              ; matches in this row = 0
    xor edi, edi                ; cur_col_idx in this row = 0
    mov dword [rsp + 564], -1   ; row_first_col = -1
.ga_tok_ws:
    cmp rcx, r10
    jae .ga_row_end
    movzx eax, byte [r9 + rcx]
    cmp al, dl
    je .ga_row_close
    cmp al, ' '
    ja .ga_tok_start
    inc rcx
    jmp .ga_tok_ws
.ga_tok_start:
    mov rsi, rcx
.ga_tok_end:
    cmp rcx, r10
    jae .ga_tok_cmp
    movzx eax, byte [r9 + rcx]
    cmp al, dl
    je .ga_tok_cmp
    cmp al, ' '
    jbe .ga_tok_cmp
    inc rcx
    jmp .ga_tok_end
.ga_tok_cmp:
    mov rax, rcx
    sub rax, rsi                ; tok_len
    cmp rax, r15
    jne .ga_tok_next_col
    push rcx
    push rdx
    push rdi
    push r8
    push r9
    push r10
    push r11
    lea rdi, [r9 + rsi]
    mov rsi, r14
    mov rdx, r15
    call str_casecmp
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rdx
    pop rcx
    test rax, rax
    jnz .ga_tok_next_col
    cmp dword [rsp + 564], 0
    jge .ga_inc_m
    mov [rsp + 564], edi        ; record 0-based row_first_col!
.ga_inc_m:
    inc r11d
.ga_tok_next_col:
    inc edi
    jmp .ga_tok_ws
.ga_row_close:
    inc rcx
.ga_row_end:
    test r11d, r11d
    jz .ga_next_row
    cmp dword [rsp + 556], 0
    jge .ga_row_cont
    mov eax, [rsp + 552]
    mov [rsp + 556], eax        ; first_row = cur_row_idx
    mov eax, [rsp + 564]
    mov [rsp + 544], eax        ; best_first_col
    mov [rsp + 548], r11d       ; best_col_span
.ga_row_cont:
    inc dword [rsp + 560]       ; row_span++
.ga_next_row:
    inc dword [rsp + 552]       ; cur_row_idx++
    jmp .ga_row_scan
.ga_commit:
    cmp dword [rsp + 548], 0
    jle .done
    ; Pack ((first_col + 1) << 16) | col_span into CE_GRID_COL_SPAN!
    mov eax, [rsp + 544]
    inc eax
    shl eax, 16
    or eax, [rsp + 548]
    mov [r8 + CE_GRID_COL_SPAN], eax
    ; Pack ((first_row + 1) << 16) | row_span into CE_GRID_ROW_SPAN!
    mov eax, [rsp + 556]
    inc eax
    shl eax, 16
    or eax, [rsp + 560]
    mov [r8 + CE_GRID_ROW_SPAN], eax
    jmp .done

.do_grid_cols:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .gc_chk_rep
    mov dword [r8 + CE_GRID_COL0_PX], 0
.gc_chk_rep:
    cmp r15, 8
    jb .gc_tokens
    mov rdi, r14
    lea rsi, [rel cv_repeat_lp]
    mov edx, 7
    push r8
    call str_casecmp
    pop r8
    test rax, rax
    jnz .gc_tokens
    ; Inside repeat(N|auto-fit|auto-fill, track)
    lea rdi, [r14 + 7]
    lea rsi, [r15 - 7]
    push r8
    call trim_ws
    pop r8
    mov r9, rax
    mov r10, rdx
    ; Check auto-fit / auto-fill -> look for minmax(X, ...)
    cmp r10, 8
    jb .gc_rep_num
    push r8
    push r9
    push r10
    mov rdi, r9
    lea rsi, [rel cv_auto_fit]
    mov edx, 8
    call str_casecmp
    pop r10
    pop r9
    pop r8
    test rax, rax
    jz .gc_autofit
    cmp r10, 9
    jb .gc_rep_num
    push r8
    push r9
    push r10
    mov rdi, r9
    lea rsi, [rel cv_auto_fill]
    mov edx, 9
    call str_casecmp
    pop r10
    pop r9
    pop r8
    test rax, rax
    jnz .gc_rep_num
.gc_autofit:
    ; Find "minmax(" in r14..r15
    push r8
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_minmax_lp]
    mov ecx, 7
    call str_find_substr_ci
    pop r8
    test rax, rax
    js .gc_tokens
    add rax, 7
    lea r9, [r14 + rax]
    mov r10, r15
    sub r10, rax
    ; Scan until a top-level ',' or ')' (min()/max()/calc() inside minmax() keep their own commas)
    xor rcx, rcx
    xor edx, edx
.mm_c:
    cmp rcx, r10
    jae .mm_parse
    movzx eax, byte [r9 + rcx]
    cmp al, '('
    jne .mm_np
    inc edx
    jmp .mm_nx
.mm_np:
    test edx, edx
    jnz .mm_in
    cmp al, ','
    je .mm_parse
    cmp al, ')'
    je .mm_parse
    jmp .mm_nx
.mm_in:
    cmp al, ')'
    jne .mm_nx
    dec edx
.mm_nx:
    inc rcx
    jmp .mm_c
.mm_parse:
    push r8
    mov rdi, r9
    mov rsi, rcx
    call css_parse_dim_px
    pop r8
    test eax, eax
    jle .gc_tokens
    test r8, r8
    jz .gc_af_cols
    mov [r8 + CE_GRID_MIN_PX], eax
.gc_af_cols:
    mov ecx, eax
    call _css_vp_w
    xor edx, edx
    div ecx
    jmp .gc_store

.gc_rep_num:
    mov rdi, r9
    mov rsi, r10
    mov rdx, rsp
    call dec_to_i64
    test rax, rax
    jz .gc_tokens
    mov rax, [rsp]
    jmp .gc_store
.gc_tokens:
    ; Count top-level whitespace-separated tracks (skipping (...) and [...] line names)
    ; and capture first track token to detect fixed-width sidebar tracks (e.g. 15.5rem minmax(0,1fr))!
    xor rax, rax                ; track count
    xor rcx, rcx                ; index
    xor r8d, r8d                ; paren depth
    xor r9d, r9d                ; in_tok
    xor r10d, r10d              ; bracket depth
    mov rsi, -1                 ; tok0_start
    xor rdi, rdi                ; tok0_end
.gc_loop:
    cmp rcx, r15
    jae .gc_chk_col0
    movzx edx, byte [r14 + rcx]
    cmp dl, '['
    jne .gc_rb
    inc r10d
    jmp .gc_next
.gc_rb:
    cmp dl, ']'
    jne .gc_in_br
    test r10d, r10d
    jz .gc_next
    dec r10d
    jmp .gc_next
.gc_in_br:
    test r10d, r10d
    jnz .gc_next
    cmp dl, '('
    jne .gc_rp
    inc r8d
    jmp .gc_char
.gc_rp:
    cmp dl, ')'
    jne .gc_ws
    test r8d, r8d
    jz .gc_char
    dec r8d
    jmp .gc_char
.gc_ws:
    test r8d, r8d
    jnz .gc_char
    cmp dl, ' '
    ja .gc_char
    test r9d, r9d
    jz .gc_ws_next
    cmp rax, 1
    jne .gc_ws_clr
    mov rdi, rcx                ; tok0_end
.gc_ws_clr:
    xor r9d, r9d
.gc_ws_next:
    inc rcx
    jmp .gc_loop
.gc_char:
    test r9d, r9d
    jnz .gc_next
    mov r9d, 1
    inc rax
    cmp rax, 1
    jne .gc_next
    mov rsi, rcx                ; tok0_start
.gc_next:
    inc rcx
    jmp .gc_loop
.gc_chk_col0:
    cmp rax, 2
    jb .gc_store
    test rsi, rsi
    js .gc_store
    test rdi, rdi
    jnz .gc_c0_parse
    mov rdi, r15
.gc_c0_parse:
    sub rdi, rsi                ; tok0_len
    jle .gc_store
    ; Check minmax(min, max) as first track (e.g. minmax(0, 59.25rem) min-content)
    cmp rdi, 10
    jb .gc_c0_num
    push rax
    push rsi
    push rdi
    lea rdi, [r14 + rsi]
    lea rsi, [rel cv_minmax_lp]
    mov edx, 7
    call str_casecmp
    pop rdi
    pop rsi
    pop rcx                     ; track count in rcx
    test rax, rax
    mov rax, rcx
    jnz .gc_c0_num
    ; Find ',' inside minmax(a, b) and parse b as col0 max track width!
    lea r8, [r14 + rsi + 7]
    lea r9, [rdi - 7]
    xor r10, r10
.gc_mm_cm:
    cmp r10, r9
    jae .gc_store
    cmp byte [r8 + r10], ','
    je .gc_mm_arg2
    inc r10
    jmp .gc_mm_cm
.gc_mm_arg2:
    inc r10
    lea r8, [r8 + r10]
    sub r9, r10
    ; Track paren depth so nested calc(...) inside minmax(0, calc(...)) stays intact!
    xor r10, r10
    xor r11d, r11d              ; nested paren depth
.gc_mm_rp:
    cmp r10, r9
    jae .gc_mm_parse
    movzx ecx, byte [r8 + r10]
    cmp cl, '('
    jne .gc_mm_chk_rp
    inc r11d
    jmp .gc_mm_inc
.gc_mm_chk_rp:
    cmp cl, ')'
    jne .gc_mm_inc
    test r11d, r11d
    jz .gc_mm_parse
    dec r11d
.gc_mm_inc:
    inc r10
    jmp .gc_mm_rp
.gc_mm_parse:
    push rax
    mov rdi, r8
    mov rsi, r10
    call trim_ws
    mov rdi, rax
    mov rsi, rdx
    call css_parse_dim_px
    mov edx, eax
    pop rax
    cmp edx, 40
    jl .gc_store
    cmp edx, 1024
    jle .gc_mm_st
    mov edx, 1024
.gc_mm_st:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .gc_store
    mov [r8 + CE_GRID_COL0_PX], edx
    jmp .gc_store
.gc_c0_num:
    ; Detect intrinsic first track (auto / min-content / max-content) -> sentinel -1!
    push rax
    push rsi
    push rdi
    lea rdi, [r14 + rsi]
    mov rsi, [rsp]              ; tok0_len
    lea rdx, [rel cv_auto]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .gc_c0_auto_hit
    mov rsi, [rsp + 8]
    lea rdi, [r14 + rsi]
    mov rsi, [rsp]
    lea rdx, [rel cv_min_content]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jnz .gc_c0_auto_hit
    mov rsi, [rsp + 8]
    lea rdi, [r14 + rsi]
    mov rsi, [rsp]
    lea rdx, [rel cv_max_content]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jz .gc_c0_not_auto
.gc_c0_auto_hit:
    pop rdi
    pop rsi
    pop rax
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .gc_store
    mov dword [r8 + CE_GRID_COL0_PX], -1
    jmp .gc_store
.gc_c0_not_auto:
    pop rdi
    pop rsi
    pop rax
    ; Only parse fixed length for col0 if it starts with a digit
    movzx edx, byte [r14 + rsi]
    sub edx, '0'
    cmp edx, 9
    ja .gc_store
    ; Skip if token ends with 'fr'
    cmp rdi, 2
    jb .gc_c0_dim
    lea r8, [r14 + rsi]
    movzx edx, byte [r8 + rdi - 2]
    or dl, 0x20
    cmp dl, 'f'
    jne .gc_c0_dim
    movzx edx, byte [r8 + rdi - 1]
    or dl, 0x20
    cmp dl, 'r'
    je .gc_store
.gc_c0_dim:
    push rax
    lea rdi, [r14 + rsi]
    ; rdi = ptr, need rsi = len!
    mov rcx, rdi
    sub rcx, r14                ; tok0_start
    pop rax
    push rax
    ; Recompute len cleanly
    xor edx, edx
.gc_c0_len:
    lea r8, [rcx + rdx]
    cmp r8, r15
    jae .gc_c0_call
    cmp byte [r14 + r8], ' '
    jbe .gc_c0_call
    inc rdx
    jmp .gc_c0_len
.gc_c0_call:
    lea rdi, [r14 + rcx]
    mov rsi, rdx
    call css_parse_dim_px
    mov edx, eax
    pop rax
    cmp edx, 40
    jl .gc_store
    cmp edx, 1024
    jg .gc_store
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .gc_store
    mov [r8 + CE_GRID_COL0_PX], edx
.gc_store:
    cmp rax, 1
    jge .gc_hi
    mov eax, 1
.gc_hi:
    cmp rax, 16
    jle .gc_wr
    mov eax, 16
.gc_wr:
    mov [rbx + NODE_GRID_COLS_OFF], al
    jmp .done

.do_grid_col_span:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    ; Search for "span" followed by number
    push r8
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_span]
    mov ecx, 4
    call str_find_substr_ci
    pop r8
    test rax, rax
    js .gcs_slash
    add rax, 4
    lea rdi, [r14 + rax]
    mov rsi, r15
    sub rsi, rax
    push r8
    call trim_ws
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [rsp + 8]
    call dec_to_i64
    pop r8
    test rax, rax
    jz .done
    mov eax, [rsp]
    cmp eax, 1
    jl .done
    mov [r8 + CE_GRID_COL_SPAN], eax
    jmp .done
.gcs_slash:
    ; Check "start / end" (e.g. "1 / 3" -> 2, "1 / -1" -> 16)
    xor rcx, rcx
.gcs_fsl:
    cmp rcx, r15
    jae .done
    cmp byte [r14 + rcx], '/'
    je .gcs_got_sl
    inc rcx
    jmp .gcs_fsl
.gcs_got_sl:
    push r8
    push rcx
    mov rdi, r14
    mov rsi, rcx
    call trim_ws
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [rsp + 16]
    call dec_to_i64
    pop rcx
    pop r8
    test rax, rax
    jz .done
    mov r9, [rsp]               ; start
    push r8
    push r9
    lea rdi, [r14 + rcx + 1]
    mov rsi, r15
    sub rsi, rcx
    dec rsi
    call trim_ws
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [rsp + 16]
    call dec_to_i64
    pop r9
    pop r8
    test rax, rax
    jz .done
    mov rax, [rsp]              ; end
    cmp rax, -1
    je .gcs_full
    sub rax, r9
    cmp rax, 1
    jl .done
    mov [r8 + CE_GRID_COL_SPAN], eax
    jmp .done
.gcs_full:
    mov dword [r8 + CE_GRID_COL_SPAN], 16
    jmp .done

.do_grid_row_span:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    push r8
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_span]
    mov ecx, 4
    call str_find_substr_ci
    pop r8
    test rax, rax
    js .done
    add rax, 4
    lea rdi, [r14 + rax]
    mov rsi, r15
    sub rsi, rax
    push r8
    call trim_ws
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [rsp + 8]
    call dec_to_i64
    pop r8
    test rax, rax
    jz .done
    mov eax, [rsp]
    cmp eax, 1
    jl .done
    mov [r8 + CE_GRID_ROW_SPAN], eax
    jmp .done

; ---- Position, Inset, Clip, Overflow, Dimensions, Shadow, Transform ----
.do_position:
    and dword [rbx + NODE_FLAGS], ~(NFLAG_POS_FIXED | NFLAG_POS_STICKY | NFLAG_POS_ABS | NFLAG_POS_REL)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_fixed]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .pos_fixed
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_sticky]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .pos_sticky
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_absolute]
    mov ecx, 8
    call str_eq_ci
    test eax, eax
    jnz .pos_abs
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_relative]
    mov ecx, 8
    call str_eq_ci
    test eax, eax
    jnz .pos_rel
    jmp .done
.pos_fixed:
    or dword [rbx + NODE_FLAGS], NFLAG_POS_FIXED
    jmp .done
.pos_sticky:
    or dword [rbx + NODE_FLAGS], NFLAG_POS_STICKY
    jmp .done
.pos_abs:
    or dword [rbx + NODE_FLAGS], NFLAG_POS_ABS
    jmp .done
.pos_rel:
    or dword [rbx + NODE_FLAGS], NFLAG_POS_REL
    jmp .done

.do_top:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_strict_signed_px
    pop r8
    test edx, edx
    jz .do_top_pct
    mov [r8 + CE_TOP], eax
    or dword [r8 + CE_POS_MASK], CEPM_TOP
    and dword [r8 + CE_POS_MASK], ~CEPM_TOP_PCT
    jmp .done
.do_top_pct:
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_atom_len_ex
    pop r8
    cmp edx, 2
    jne .done
    mov [r8 + CE_TOP], eax
    or dword [r8 + CE_POS_MASK], (CEPM_TOP | CEPM_TOP_PCT)
    jmp .done

.do_left:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_strict_signed_px
    pop r8
    test edx, edx
    jz .do_left_pct
    mov [r8 + CE_LEFT], eax
    or dword [r8 + CE_POS_MASK], CEPM_LEFT
    and dword [r8 + CE_POS_MASK], ~CEPM_LEFT_PCT
    jmp .done
.do_left_pct:
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_atom_len_ex
    pop r8
    cmp edx, 2
    jne .done
    mov [r8 + CE_LEFT], eax
    or dword [r8 + CE_POS_MASK], (CEPM_LEFT | CEPM_LEFT_PCT)
    jmp .done

.do_right:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_strict_signed_px
    pop r8
    test edx, edx
    jz .done
    mov [r8 + CE_RIGHT], eax
    or dword [r8 + CE_POS_MASK], CEPM_RIGHT
    jmp .done

.do_bottom:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_strict_signed_px
    pop r8
    test edx, edx
    jz .done
    mov [r8 + CE_BOTTOM], eax
    or dword [r8 + CE_POS_MASK], CEPM_BOTTOM
    jmp .done

.do_inset:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    ; Reuse parse_box_shorthand into temporary 4 dwords [top, bot, left, right] at rsp
    mov rdi, r14
    mov rsi, r15
    mov rdx, rsp
    mov ecx, 1
    push r8
    call parse_box_shorthand
    pop r8
    mov eax, [rsp + 0]
    mov [r8 + CE_TOP], eax
    mov eax, [rsp + 4]
    mov [r8 + CE_BOTTOM], eax
    mov eax, [rsp + 8]
    mov [r8 + CE_LEFT], eax
    mov eax, [rsp + 12]
    mov [r8 + CE_RIGHT], eax
    ; If inset starts with "auto" (e.g. "inset: auto 0px 0px"), do NOT set CEPM_TOP!
    mov ecx, (CEPM_TOP | CEPM_RIGHT | CEPM_BOTTOM | CEPM_LEFT)
    cmp r15, 4
    jb .ins_mask_ok
    push r8
    push rcx
    mov rdi, r14
    lea rsi, [rel cv_auto]
    mov edx, 4
    call str_casecmp
    pop rcx
    pop r8
    test rax, rax
    jnz .ins_mask_ok
    cmp r15, 4
    je .ins_clr_t
    cmp byte [r14 + 4], ' '
    ja .ins_mask_ok
.ins_clr_t:
    and ecx, ~CEPM_TOP
    and dword [r8 + CE_POS_MASK], ~CEPM_TOP
.ins_mask_ok:
    or [r8 + CE_POS_MASK], ecx
    jmp .done

.do_inset_inline:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_strict_signed_px
    pop r8
    test edx, edx
    jz .done
    mov [r8 + CE_LEFT], eax
    mov [r8 + CE_RIGHT], eax
    or dword [r8 + CE_POS_MASK], (CEPM_LEFT | CEPM_RIGHT)
    jmp .done

.do_inset_block:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_strict_signed_px
    pop r8
    test edx, edx
    jz .done
    mov [r8 + CE_TOP], eax
    mov [r8 + CE_BOTTOM], eax
    or dword [r8 + CE_POS_MASK], (CEPM_TOP | CEPM_BOTTOM)
    jmp .done

.do_overflow:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_hidden]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .ov_set
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_clip]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jz .ov_clear
.ov_set:
    or dword [rbx + NODE_FLAGS], NFLAG_OVERFLOW_HIDDEN
    jmp .done
.ov_clear:
    and dword [rbx + NODE_FLAGS], ~NFLAG_OVERFLOW_HIDDEN
    jmp .done

.do_clip:
    mov r8, [rel g_css_cur_ext]
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_auto]
    mov ecx, 4
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .clip_rect
    and dword [rbx + NODE_FLAGS], ~NFLAG_SR_ONLY
    test r8, r8
    jz .done
    and byte [r8 + CE_EXTRA_FLAGS], ~CEEF_SR_ONLY
    jmp .done
.clip_rect:
    ; Detect rect(0, 0, 0, 0) / rect(0 0 0 0) / rect(0px, 0px, 0px, 0px)
    cmp r15, 7
    jb .done
    mov rdi, r14
    lea rsi, [rel cv_rect_lp]
    mov edx, 5
    push r8
    call str_casecmp
    pop r8
    test rax, rax
    jnz .done
    ; Check all numeric digits inside rect(...) are '0' (and at least one '0')
    mov rcx, 5
    xor edx, edx                ; has_zero
.cr_scan:
    cmp rcx, r15
    jae .cr_done
    movzx eax, byte [r14 + rcx]
    cmp al, ')'
    je .cr_done
    cmp al, '0'
    jne .cr_nz
    mov edx, 1
    jmp .cr_inc
.cr_nz:
    cmp al, '1'
    jb .cr_inc
    cmp al, '9'
    jbe .done                   ; non-zero rect -> not sr-only
.cr_inc:
    inc rcx
    jmp .cr_scan
.cr_done:
    test edx, edx
    jz .done
    or dword [rbx + NODE_FLAGS], NFLAG_SR_ONLY
    test r8, r8
    jz .done
    or byte [r8 + CE_EXTRA_FLAGS], CEEF_SR_ONLY
    jmp .done

.do_clip_path:
    mov r8, [rel g_css_cur_ext]
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_none]
    mov ecx, 4
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .cp_inset
    and dword [rbx + NODE_FLAGS], ~NFLAG_SR_ONLY
    test r8, r8
    jz .done
    and byte [r8 + CE_EXTRA_FLAGS], ~CEEF_SR_ONLY
    jmp .done
.cp_inset:
    ; clip-path: inset(50%) -> sr-only; clip-path: inset(Ypx 0 Ypx 0 round Rpx) -> visual inset + radius!
    cmp r15, 8
    jb .done
    mov rdi, r14
    lea rsi, [rel cv_inset_lp]
    mov edx, 6
    push r8
    call str_casecmp
    pop r8
    test rax, rax
    jnz .done
    ; Isolate first token inside inset(...)
    lea r9, [r14 + 6]
    lea r10, [r15 - 6]
    cmp r10, 1
    jl .done
    cmp byte [r9 + r10 - 1], ')'
    jne .cpi_trim
    dec r10
.cpi_trim:
    push r8
    mov rdi, r9
    mov rsi, r10
    call trim_ws
    pop r8
    mov r9, rax
    mov r10, rdx
    xor rcx, rcx
.cpi_tok1:
    cmp rcx, r10
    jae .cpi_got1
    cmp byte [r9 + rcx], ' '
    jbe .cpi_got1
    inc rcx
    jmp .cpi_tok1
.cpi_got1:
    push r8
    push r9
    push r10
    mov rdi, r9
    mov rsi, rcx
    call css_parse_atom_len_ex
    pop r10
    pop r9
    pop r8
    cmp edx, 2
    jne .cpi_px
    ; Percentage inset >= 50% -> visually hidden (sr-only)
    cmp rax, 5000
    jl .cpi_chk_round
    or dword [rbx + NODE_FLAGS], NFLAG_SR_ONLY
    test r8, r8
    jz .done
    or byte [r8 + CE_EXTRA_FLAGS], CEEF_SR_ONLY
    jmp .done
.cpi_px:
    cmp edx, 1
    jne .cpi_chk_round
    cmp eax, 1
    jl .cpi_chk_round
    cmp eax, 64
    jg .cpi_chk_round
    test r8, r8
    jz .cpi_chk_round
    mov [r8 + CE_CLIP_INSET_Y], eax
.cpi_chk_round:
    ; Check optional "round <radius>" inside inset(...)
    push r8
    push r9
    push r10
    mov rdi, r9
    mov rsi, r10
    lea rdx, [rel cv_round]
    mov ecx, 5
    call str_find_substr_ci
    pop r10
    pop r9
    pop r8
    test rax, rax
    js .done
    add rax, 5
    cmp rax, r10
    jae .done
    lea rdi, [r9 + rax]
    mov rsi, r10
    sub rsi, rax
    push r8
    call trim_ws
    pop r8
    ; First token after "round"
    xor rcx, rcx
.cpi_rtok:
    cmp rcx, rdx
    jae .cpi_rgot
    cmp byte [rax + rcx], ' '
    jbe .cpi_rgot
    inc rcx
    jmp .cpi_rtok
.cpi_rgot:
    mov rdi, rax
    mov rsi, rcx
    call css_parse_length
    cmp eax, 127
    jbe .cpi_rset
    mov eax, 127
.cpi_rset:
    mov [rbx + NODE_STYLE_RADIUS], al
    jmp .done

.do_visibility:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_hidden]
    mov ecx, 6
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .vis_vis
    or dword [r8 + CE_POS_MASK], CEPM_VIS_HIDDEN
    jmp .done
.vis_vis:
    and dword [r8 + CE_POS_MASK], ~CEPM_VIS_HIDDEN
    jmp .done

.do_white_space:
    mov r8, [rel g_css_cur_ext]
    and dword [rbx + NODE_FLAGS], ~NFLAG_NOWRAP
    test r8, r8
    jz .ws_noext
    and dword [r8 + CE_POS_MASK], ~(CEPM_WS_PRE | CEPM_WS_NOWRAP)
    and byte [r8 + CE_EXTRA_FLAGS], ~CEEF_NOWRAP
.ws_noext:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_pre]
    mov ecx, 3
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .ws_pre
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_pre_wrap]
    mov ecx, 8
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .ws_pre
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_nowrap]
    mov ecx, 6
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .done
    or dword [rbx + NODE_FLAGS], NFLAG_NOWRAP
    test r8, r8
    jz .done
    or dword [r8 + CE_POS_MASK], CEPM_WS_NOWRAP
    or byte [r8 + CE_EXTRA_FLAGS], CEEF_NOWRAP
    jmp .done
.ws_pre:
    test r8, r8
    jz .done
    or dword [r8 + CE_POS_MASK], CEPM_WS_PRE
    jmp .done

.do_list_style:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_none]
    mov ecx, 4
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .done
    or dword [r8 + CE_POS_MASK], CEPM_LIST_NONE
    jmp .done

.do_width:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_auto]
    mov ecx, 4
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .dw_set_auto
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_initial]
    mov ecx, 7
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .dw_set_auto
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_unset]
    mov ecx, 5
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .dw_math
.dw_set_auto:
    mov dword [r8 + CE_WIDTH], 0
    and dword [r8 + CE_POS_MASK], ~CEPM_WIDTH_ZERO
    jmp .done
.dw_math:
    mov rdi, r14
    mov rsi, r15
    push r8
    call _css_is_math_fn
    pop r8
    test eax, eax
    jz .dw_parse
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_eval_math_px
    pop r8
    test edx, edx
    jz .done
    jmp .dw_px
.dw_parse:
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_atom_len_ex
    pop r8
    cmp edx, 1
    je .dw_px
    cmp edx, 2
    je .dw_pct
    jmp .done
.dw_px:
    test eax, eax
    js .done
    cmp eax, 4096
    jle .dw_px_ok
    mov eax, 4096
.dw_px_ok:
    mov [r8 + CE_WIDTH], eax
    test eax, eax
    jnz .dw_nz
    or dword [r8 + CE_POS_MASK], CEPM_WIDTH_ZERO
    jmp .done
.dw_nz:
    and dword [r8 + CE_POS_MASK], ~CEPM_WIDTH_ZERO
    jmp .done
.dw_pct:
    test eax, eax
    jle .done
    neg eax
    mov [r8 + CE_WIDTH], eax
    and dword [r8 + CE_POS_MASK], ~CEPM_WIDTH_ZERO
    jmp .done

.do_min_width:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    ; Support min-width: max-content / fit-content (never shrink below max-content!)
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_max_content]
    mov ecx, 11
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .dmw_maxc
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_fit_content]
    mov ecx, 11
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .dmw_px_chk
.dmw_maxc:
    or dword [rbx + NODE_FLAGS], NFLAG_NOWRAP
    or byte [r8 + CE_EXTRA_FLAGS], CEEF_NOWRAP
    mov byte [r8 + CE_FLEX_SHRINK], 0
    jmp .done
.dmw_px_chk:
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_strict_signed_px
    pop r8
    test edx, edx
    jz .done
    test eax, eax
    js .done
    mov [r8 + CE_MIN_W], eax
    jmp .done

.do_max_width:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_none]
    mov ecx, 4
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .dmw_len
    mov dword [r8 + CE_MAX_W], 0
    jmp .done
.dmw_len:
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_strict_signed_px
    pop r8
    test edx, edx
    jz .done
    test eax, eax
    js .done
    mov [r8 + CE_MAX_W], eax
    jmp .done

.do_height:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_auto]
    mov ecx, 4
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .dh_set_auto
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_initial]
    mov ecx, 7
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .dh_set_auto
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_unset]
    mov ecx, 5
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .dh_math
.dh_set_auto:
    mov dword [r8 + CE_HEIGHT], 0
    and dword [r8 + CE_POS_MASK], ~CEPM_HEIGHT_ZERO
    jmp .done
.dh_math:
    mov rdi, r14
    mov rsi, r15
    push r8
    call _css_is_math_fn
    pop r8
    test eax, eax
    jz .dh_parse
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_eval_math_px
    pop r8
    test edx, edx
    jz .done
    jmp .dh_px
.dh_parse:
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_atom_len_ex
    pop r8
    cmp edx, 1
    je .dh_px
    cmp edx, 2
    jne .done
    ; Percentage height -> negative -(pct*100); layout.asm resolves against definite CB_H or defers LFLAG_ABS_H100!
    test eax, eax
    jle .done
    neg eax
    mov [r8 + CE_HEIGHT], eax
    and dword [r8 + CE_POS_MASK], ~CEPM_HEIGHT_ZERO
    jmp .done
.dh_px:
    test eax, eax
    js .done
    cmp eax, 4096
    jle .dh_ok
    mov eax, 4096
.dh_ok:
    mov [r8 + CE_HEIGHT], eax
    test eax, eax
    jnz .dh_nz
    or dword [r8 + CE_POS_MASK], CEPM_HEIGHT_ZERO
    jmp .done
.dh_nz:
    and dword [r8 + CE_POS_MASK], ~CEPM_HEIGHT_ZERO
    jmp .done

.do_aspect_ratio:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    call _css_parse_aspect
    mov r8, [rel g_css_cur_ext]
    mov [r8 + CE_ASPECT], eax
    jmp .done

.do_min_height:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_strict_signed_px
    pop r8
    test edx, edx
    jz .done
    test eax, eax
    js .done
    mov [r8 + CE_MIN_H], eax
    jmp .done

.do_max_height:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    push r8
    call css_parse_strict_signed_px
    pop r8
    test edx, edx
    jz .done
    test eax, eax
    js .done
    mov [r8 + CE_MAX_H], eax
    jmp .done

.do_z_index:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    mov rdx, rsp
    push r8
    call dec_to_i64
    pop r8
    test rax, rax
    jz .done
    mov eax, [rsp]
    mov [r8 + CE_Z_INDEX], eax
    jmp .done

.do_opacity:
    mov rdi, r14
    mov rsi, r15
    call _css_parse_f64
    test rax, rax
    jz .done
    cmp rax, r15
    jae .op_val
    cmp byte [r14 + rax], '%'
    jne .op_val
    divsd xmm0, [rel f64_hundred]
.op_val:
    ucomisd xmm0, [rel f64_one]
    jae .op_full
    ucomisd xmm0, [rel f64_zero]
    jbe .op_min
    mulsd xmm0, [rel f64_255]
    addsd xmm0, [rel f64_half]
    cvttsd2si eax, xmm0
    cmp eax, 1
    jge .op_hi
    mov eax, 1
.op_hi:
    cmp eax, 254
    jle .op_store
    mov eax, 254
.op_store:
    mov [rbx + NODE_OPACITY_OFF], al
    jmp .done
.op_min:
    mov byte [rbx + NODE_OPACITY_OFF], 1
    jmp .done
.op_full:
    mov byte [rbx + NODE_OPACITY_OFF], 0
    jmp .done

.do_box_shadow:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_none]
    mov ecx, 4
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .bs_parse
    and dword [rbx + NODE_FLAGS], ~NFLAG_HAS_SHADOW
    and dword [r8 + CE_POS_MASK], ~CEPM_SHADOW_INSET
    jmp .done
.bs_parse:
    ; Iterate comma-separated shadow layers (at paren depth 0), picking first VISIBLE layer!
    ; Skips alpha==0 layers (e.g. Tailwind ring-1: rgba(0,0,0,0) 0 0, ..., rgb(...) 0 0 0 1px inset)
    xor r9, r9                  ; layer_start = 0
.bs_layer_loop:
    cmp r9, r15
    jae .bs_no_visible
    ; Find end of current layer (top-level ',' or end of string)
    mov r10, r9
    xor ecx, ecx                ; paren depth
.bs_find_comma:
    cmp r10, r15
    jae .bs_got_layer
    movzx eax, byte [r14 + r10]
    cmp al, '('
    jne .bsfc_rp
    inc ecx
    jmp .bsfc_inc
.bsfc_rp:
    cmp al, ')'
    jne .bsfc_cm
    test ecx, ecx
    jz .bsfc_inc
    dec ecx
    jmp .bsfc_inc
.bsfc_cm:
    test ecx, ecx
    jnz .bsfc_inc
    cmp al, ','
    je .bs_got_layer
.bsfc_inc:
    inc r10
    jmp .bs_find_comma

.bs_got_layer:
    ; Layer slice is [r14 + r9 .. r14 + r10)
    ; Scratch vars at [rsp+544..567] (disjoint from var_buf[512] at [rsp+32..543]!):
    ; [rsp+544]=sx, [rsp+548]=sy, [rsp+552]=blur, [rsp+556]=spread, [rsp+560]=inset, [rsp+564]=col
    mov dword [rsp + 544], 0
    mov dword [rsp + 548], 0
    mov dword [rsp + 552], 0
    mov dword [rsp + 556], 0
    mov dword [rsp + 560], 0
    mov eax, [rbx + NODE_STYLE_FG]
    test eax, 0xFF000000
    jnz .bs_def_col
    mov eax, 0x40000000
.bs_def_col:
    mov [rsp + 564], eax        ; default shadow color = currentColor (CSS Backgrounds 3!)

    ; Scan tokens in layer [r9 .. r10) for inset keyword & up to 4 px lengths
    push r9
    push r10
    mov r11, r9                 ; cursor inside layer
    xor edi, edi                ; num_idx = 0..3
.bs_tok_loop:
    cmp r11, r10
    jae .bs_tok_done
    cmp byte [r14 + r11], ' '
    jbe .bs_tws
    mov rsi, r11                ; tok_start
    xor ecx, ecx
.bs_tscan:
    cmp r11, r10
    jae .bs_tend
    movzx eax, byte [r14 + r11]
    cmp al, '('
    jne .bst_rp
    inc ecx
    jmp .bst_inc
.bst_rp:
    cmp al, ')'
    jne .bst_sp
    test ecx, ecx
    jz .bst_inc
    dec ecx
    jmp .bst_inc
.bst_sp:
    test ecx, ecx
    jnz .bst_inc
    cmp al, ' '
    jbe .bs_tend
.bst_inc:
    inc r11
    jmp .bs_tscan
.bs_tws:
    inc r11
    jmp .bs_tok_loop
.bs_tend:
    ; Token is [r14 + rsi .. r14 + r11)
    mov rax, r11
    sub rax, rsi                ; tok_len
    ; Check "inset"
    cmp rax, 5
    jne .bs_chk_num
    push rdi
    push rsi
    push r8
    push r10
    push r11
    lea rdi, [r14 + rsi]
    mov rsi, rax
    lea rdx, [rel cv_inset_kw]
    mov ecx, 5
    call str_eq_ci
    pop r11
    pop r10
    pop r8
    pop rsi
    pop rdi
    test eax, eax
    jz .bs_chk_num
    mov dword [rsp + 16 + 560], 1
    jmp .bs_tok_loop
.bs_chk_num:
    cmp edi, 4
    jae .bs_tok_loop
    movzx ecx, byte [r14 + rsi]
    cmp cl, '-'
    je .bs_try_px
    cmp cl, '.'
    je .bs_try_px
    cmp cl, 'c'
    je .bs_try_px
    cmp cl, 'C'
    je .bs_try_px
    cmp cl, '0'
    jb .bs_tok_loop
    cmp cl, '9'
    ja .bs_tok_loop
.bs_try_px:
    push rdi
    push r8
    push r10
    push r11
    lea rdi, [r14 + rsi]
    mov rcx, r11
    sub rcx, rsi
    mov rsi, rcx
    call css_parse_strict_signed_px
    pop r11
    pop r10
    pop r8
    pop rdi
    test edx, edx
    jz .bs_tok_loop
    mov [rsp + 16 + 544 + rdi*4], eax
    inc edi
    jmp .bs_tok_loop

.bs_tok_done:
    pop r10                     ; layer_end
    pop r9                      ; layer_start

    ; Parse layer color via scan_shorthand_color on [r14 + r9 .. r14 + r10)
    push r8
    push r9
    push r10
    lea rdi, [r14 + r9]
    mov rsi, r10
    sub rsi, r9
    lea rdx, [rsp + 24 + 564]
    call scan_shorthand_color
    pop r10
    pop r9
    pop r8

    ; Check if this layer is visible: alpha > 0 AND (sx|sy|blur|spread) != 0!
    mov eax, [rsp + 564]
    test eax, 0xFF000000
    jz .bs_next_layer
    mov ecx, [rsp + 544]
    or ecx, [rsp + 548]
    or ecx, [rsp + 552]
    or ecx, [rsp + 556]
    test ecx, ecx
    jz .bs_next_layer

    ; Found visible shadow layer — commit it!
    or dword [rbx + NODE_FLAGS], NFLAG_HAS_SHADOW
    mov eax, [rsp + 544]
    mov [r8 + CE_SHADOW_X], eax
    mov eax, [rsp + 548]
    mov [r8 + CE_SHADOW_Y], eax
    mov eax, [rsp + 552]
    mov [r8 + CE_SHADOW_BLUR], eax
    mov eax, [rsp + 556]
    mov [r8 + CE_SHADOW_SPREAD], eax
    mov eax, [rsp + 564]
    mov [r8 + CE_SHADOW_COL], eax
    cmp dword [rsp + 560], 0
    je .bs_clr_inset
    or dword [r8 + CE_POS_MASK], CEPM_SHADOW_INSET
    jmp .done
.bs_clr_inset:
    and dword [r8 + CE_POS_MASK], ~CEPM_SHADOW_INSET
    jmp .done

.bs_next_layer:
    lea r9, [r10 + 1]           ; advance past ','
    jmp .bs_layer_loop

.bs_no_visible:
    and dword [rbx + NODE_FLAGS], ~NFLAG_HAS_SHADOW
    and dword [r8 + CE_POS_MASK], ~CEPM_SHADOW_INSET
    jmp .done

.do_box_sizing:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_border_box]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jz .bsz_chk_inh
    or dword [rbx + NODE_FLAGS], NFLAG_BOX_BORDER
    jmp .done
.bsz_chk_inh:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_inherit]
    mov ecx, 7
    call str_eq_ci
    test eax, eax
    jz .bsz_content
    mov rax, [rel g_css_cur_parent]
    test rax, rax
    jz .bsz_content
    test dword [rax + NODE_FLAGS], NFLAG_BOX_BORDER
    jz .bsz_content
    or dword [rbx + NODE_FLAGS], NFLAG_BOX_BORDER
    jmp .done
.bsz_content:
    and dword [rbx + NODE_FLAGS], ~NFLAG_BOX_BORDER
    jmp .done

.do_transform:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .done
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_none]
    mov ecx, 4
    push r8
    call str_eq_ci
    pop r8
    test eax, eax
    jz .tr_scan_init
    mov dword [r8 + CE_TX], 0
    mov dword [r8 + CE_TY], 0
    mov dword [r8 + CE_TX_PCT], 0
    mov dword [r8 + CE_TY_PCT], 0
    mov dword [r8 + CE_SCALE_X], 0
    mov dword [r8 + CE_SCALE_Y], 0
    and byte [r8 + CE_EXTRA_FLAGS], ~CEEF_HAS_TX_PCT
    and dword [r8 + CE_POS_MASK], ~CEPM_ROTATED
    jmp .done
.tr_scan_init:
    and dword [r8 + CE_POS_MASK], ~CEPM_ROTATED
    xor r9, r9
.tr_scan:
    cmp r9, r15
    jae .done
    ; translate3d(
    lea rax, [r9 + 12]
    cmp rax, r15
    ja .tr_chk_txy
    push r8
    push r9
    lea rdi, [r14 + r9]
    lea rsi, [rel cv_translate3d_lp]
    mov edx, 12
    call str_casecmp
    pop r9
    pop r8
    test rax, rax
    jz .tr_3d
.tr_chk_txy:
    ; translate(
    lea rax, [r9 + 10]
    cmp rax, r15
    ja .tr_chk_sc
    push r8
    push r9
    lea rdi, [r14 + r9]
    lea rsi, [rel cv_translate_lp]
    mov edx, 10
    call str_casecmp
    pop r9
    pop r8
    test rax, rax
    jz .tr_xy
    ; translateX( / translateY(
    lea rax, [r9 + 11]
    cmp rax, r15
    ja .tr_chk_sc
    push r8
    push r9
    lea rdi, [r14 + r9]
    lea rsi, [rel cv_translatex_lp]
    mov edx, 11
    call str_casecmp
    pop r9
    pop r8
    test rax, rax
    jz .tr_x
    push r8
    push r9
    lea rdi, [r14 + r9]
    lea rsi, [rel cv_translatey_lp]
    mov edx, 11
    call str_casecmp
    pop r9
    pop r8
    test rax, rax
    jz .tr_y
.tr_chk_sc:
    ; rotate( -> mark CEPM_ROTATED (e.g. rotated corner ribbons)
    lea rax, [r9 + 7]
    cmp rax, r15
    ja .tr_chk_sc2
    push r8
    push r9
    lea rdi, [r14 + r9]
    lea rsi, [rel cv_rotate_lp]
    mov edx, 7
    call str_casecmp
    pop r9
    pop r8
    test rax, rax
    jnz .tr_chk_sc2
    or dword [r8 + CE_POS_MASK], CEPM_ROTATED
    add r9, 7
    jmp .tr_scan
.tr_chk_sc2:
    ; scale( / scaleX( / scaleY(
    lea rax, [r9 + 6]
    cmp rax, r15
    ja .tr_next
    push r8
    push r9
    lea rdi, [r14 + r9]
    lea rsi, [rel cv_scale_lp]
    mov edx, 6
    call str_casecmp
    pop r9
    pop r8
    test rax, rax
    jz .tr_sc
    lea rax, [r9 + 7]
    cmp rax, r15
    ja .tr_next
    push r8
    push r9
    lea rdi, [r14 + r9]
    lea rsi, [rel cv_scalex_lp]
    mov edx, 7
    call str_casecmp
    pop r9
    pop r8
    test rax, rax
    jz .tr_scx
    push r8
    push r9
    lea rdi, [r14 + r9]
    lea rsi, [rel cv_scaley_lp]
    mov edx, 7
    call str_casecmp
    pop r9
    pop r8
    test rax, rax
    jz .tr_scy
.tr_next:
    inc r9
    jmp .tr_scan

.tr_3d:
    add r9, 12
    jmp .tr_xy_body
.tr_xy:
    add r9, 10
.tr_xy_body:
    mov r10, r9
.tr_fcm:
    cmp r10, r15
    jae .done
    mov al, [r14 + r10]
    cmp al, ','
    je .tr_got_cm
    cmp al, ')'
    je .tr_only_x
    inc r10
    jmp .tr_fcm
.tr_only_x:
    push r8
    push r10
    lea rdi, [r14 + r9]
    mov rsi, r10
    sub rsi, r9
    call _css_store_tx
    pop r10
    pop r8
    lea r9, [r10 + 1]
    jmp .tr_scan
.tr_got_cm:
    push r8
    push r10
    lea rdi, [r14 + r9]
    mov rsi, r10
    sub rsi, r9
    call _css_store_tx
    pop r10
    pop r8
    lea r9, [r10 + 1]
    mov r10, r9
.tr_frp:
    cmp r10, r15
    jae .tr_ev_y
    mov al, [r14 + r10]
    cmp al, ','
    je .tr_ev_y
    cmp al, ')'
    je .tr_ev_y
    inc r10
    jmp .tr_frp
.tr_ev_y:
    push r8
    push r10
    lea rdi, [r14 + r9]
    mov rsi, r10
    sub rsi, r9
    call _css_store_ty
    pop r10
    pop r8
    ; Advance past ')'
    mov r9, r10
.tr_skip_rp:
    cmp r9, r15
    jae .done
    cmp byte [r14 + r9], ')'
    je .tr_next
    inc r9
    jmp .tr_skip_rp

.tr_x:
    add r9, 11
    mov r10, r9
.trx_rp:
    cmp r10, r15
    jae .trx_ev
    cmp byte [r14 + r10], ')'
    je .trx_ev
    inc r10
    jmp .trx_rp
.trx_ev:
    push r8
    push r10
    lea rdi, [r14 + r9]
    mov rsi, r10
    sub rsi, r9
    call _css_store_tx
    pop r10
    pop r8
    lea r9, [r10 + 1]
    jmp .tr_scan

.tr_y:
    add r9, 11
    mov r10, r9
.try_rp:
    cmp r10, r15
    jae .try_ev
    cmp byte [r14 + r10], ')'
    je .try_ev
    inc r10
    jmp .try_rp
.try_ev:
    push r8
    push r10
    lea rdi, [r14 + r9]
    mov rsi, r10
    sub rsi, r9
    call _css_store_ty
    pop r10
    pop r8
    lea r9, [r10 + 1]
    jmp .tr_scan

.tr_sc:
    add r9, 6
    mov r10, r9
.trsc_end:
    cmp r10, r15
    jae .trsc_ev
    mov al, [r14 + r10]
    cmp al, ','
    je .trsc_2
    cmp al, ')'
    je .trsc_ev
    inc r10
    jmp .trsc_end
.trsc_ev:
    push r8
    push r10
    lea rdi, [r14 + r9]
    mov rsi, r10
    sub rsi, r9
    call _css_parse_scale_1000
    pop r10
    pop r8
    mov [r8 + CE_SCALE_X], eax
    mov [r8 + CE_SCALE_Y], eax
    lea r9, [r10 + 1]
    jmp .tr_scan
.trsc_2:
    push r8
    push r10
    lea rdi, [r14 + r9]
    mov rsi, r10
    sub rsi, r9
    call _css_parse_scale_1000
    pop r10
    pop r8
    mov [r8 + CE_SCALE_X], eax
    lea r9, [r10 + 1]
    mov r10, r9
.trsc2_rp:
    cmp r10, r15
    jae .trsc2_ev
    cmp byte [r14 + r10], ')'
    je .trsc2_ev
    inc r10
    jmp .trsc2_rp
.trsc2_ev:
    push r8
    push r10
    lea rdi, [r14 + r9]
    mov rsi, r10
    sub rsi, r9
    call _css_parse_scale_1000
    pop r10
    pop r8
    mov [r8 + CE_SCALE_Y], eax
    lea r9, [r10 + 1]
    jmp .tr_scan

.tr_scx:
    add r9, 7
    mov r10, r9
.tscx_rp:
    cmp r10, r15
    jae .tscx_ev
    cmp byte [r14 + r10], ')'
    je .tscx_ev
    inc r10
    jmp .tscx_rp
.tscx_ev:
    push r8
    push r10
    lea rdi, [r14 + r9]
    mov rsi, r10
    sub rsi, r9
    call _css_parse_scale_1000
    pop r10
    pop r8
    mov [r8 + CE_SCALE_X], eax
    lea r9, [r10 + 1]
    jmp .tr_scan

.tr_scy:
    add r9, 7
    mov r10, r9
.tscy_rp:
    cmp r10, r15
    jae .tscy_ev
    cmp byte [r14 + r10], ')'
    je .tscy_ev
    inc r10
    jmp .tscy_rp
.tscy_ev:
    push r8
    push r10
    lea rdi, [r14 + r9]
    mov rsi, r10
    sub rsi, r9
    call _css_parse_scale_1000
    pop r10
    pop r8
    mov [r8 + CE_SCALE_Y], eax
    lea r9, [r10 + 1]
    jmp .tr_scan

.do_float:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_left]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .fl_left
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_right]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .fl_right
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_inherit]
    mov ecx, 7
    call str_eq_ci
    test eax, eax
    jnz .fl_inherit
    and dword [rbx + NODE_FLAGS], ~(NFLAG_FLOAT_LEFT | NFLAG_FLOAT_RIGHT)
    jmp .done
.fl_inherit:
    mov rax, [rel g_css_cur_parent]
    test rax, rax
    jz .done
    mov eax, [rax + NODE_FLAGS]
    and eax, (NFLAG_FLOAT_LEFT | NFLAG_FLOAT_RIGHT)
    and dword [rbx + NODE_FLAGS], ~(NFLAG_FLOAT_LEFT | NFLAG_FLOAT_RIGHT)
    or [rbx + NODE_FLAGS], eax
    jmp .done
.fl_left:
    and dword [rbx + NODE_FLAGS], ~NFLAG_FLOAT_RIGHT
    or dword [rbx + NODE_FLAGS], NFLAG_FLOAT_LEFT
    jmp .done
.fl_right:
    and dword [rbx + NODE_FLAGS], ~NFLAG_FLOAT_LEFT
    or dword [rbx + NODE_FLAGS], NFLAG_FLOAT_RIGHT
    jmp .done

.do_clear:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel cv_none]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .cl_none
    or dword [rbx + NODE_FLAGS], NFLAG_CLEAR_BOTH
    jmp .done
.cl_none:
    and dword [rbx + NODE_FLAGS], ~NFLAG_CLEAR_BOTH

.done:
    mov rax, [rsp + 24]
    mov [rel g_css_cur_node_ptr], rax
    add rsp, 600
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; Helpers for transform translate/scale (use g_css_cur_ext)
_css_store_tx:
    push rbx
    mov rbx, [rel g_css_cur_ext]
    test rbx, rbx
    jz .done
    call css_parse_atom_len_ex
    cmp edx, 2
    je .pct
    cmp edx, 1
    jne .done
    mov [rbx + CE_TX], eax
    jmp .done
.pct:
    ; rax = signed pct * 100 -> divide by 100
    cqo
    mov rcx, 100
    idiv rcx
    mov [rbx + CE_TX_PCT], eax
    or byte [rbx + CE_EXTRA_FLAGS], CEEF_HAS_TX_PCT
.done:
    pop rbx
    ret

_css_store_ty:
    push rbx
    mov rbx, [rel g_css_cur_ext]
    test rbx, rbx
    jz .done
    call css_parse_atom_len_ex
    cmp edx, 2
    je .pct
    cmp edx, 1
    jne .done
    mov [rbx + CE_TY], eax
    jmp .done
.pct:
    cqo
    mov rcx, 100
    idiv rcx
    mov [rbx + CE_TY_PCT], eax
    or byte [rbx + CE_EXTRA_FLAGS], CEEF_HAS_TX_PCT
.done:
    pop rbx
    ret

_css_parse_scale_1000:
    call trim_ws
    mov rdi, rax
    mov rsi, rdx
    call css_parse_atom_len_ex
    cmp edx, 3
    je .ret                     ; already val * 1000
    cmp edx, 2
    je .pct                     ; pct * 100 -> * 10 = factor * 1000
    cmp edx, 1
    je .zero
    mov eax, 1000
    ret
.pct:
    imul eax, eax, 10
    ret
.zero:
    xor eax, eax
.ret:
    ret

; ============================================================================
; Internal: css_strip_val_comments(rdi=src, rsi=len, rdx=dst, rcx=cap) -> rax=out_len
; ============================================================================
css_strip_val_comments:
    xor r8, r8
    xor r9, r9
    xor r10d, r10d
.loop:
    cmp r8, rsi
    jae .done
    movzx eax, byte [rdi + r8]
    test r10d, r10d
    jnz .in_q
    cmp al, '"'
    je .set_q
    cmp al, "'"
    je .set_q
    cmp al, '/'
    jne .emit
    lea r11, [r8 + 1]
    cmp r11, rsi
    jae .emit
    cmp byte [rdi + r11], '*'
    jne .emit
    add r8, 2
.cmt:
    lea r11, [r8 + 1]
    cmp r11, rsi
    jae .done
    cmp byte [rdi + r8], '*'
    jne .cmt_inc
    cmp byte [rdi + r11], '/'
    jne .cmt_inc
    add r8, 2
    cmp r9, rcx
    jae .loop
    mov byte [rdx + r9], ' '
    inc r9
    jmp .loop
.cmt_inc:
    inc r8
    jmp .cmt
.set_q:
    mov r10d, eax
    jmp .emit
.in_q:
    cmp eax, r10d
    jne .emit
    xor r10d, r10d
.emit:
    cmp r9, rcx
    jae .inc
    mov [rdx + r9], al
    inc r9
.inc:
    inc r8
    jmp .loop
.done:
    mov rax, r9
    ret

; ============================================================================
; Internal: css_apply_decls_mode(rdi=node_ptr, rsi=decl_ptr, rdx=decl_len, ecx=imp_mode)
; imp_mode: 0=normal only, 1=!important only, 2=all, 3=custom properties (--*) only!
; Safely skips nested CSS4 { ... } blocks so parent rules only apply own declarations!
; ============================================================================
css_apply_decls:
    mov ecx, 2
css_apply_decls_mode:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 4120               ; [rsp+0]=imp_mode, [rsp+24..4119]=clean_val_buf[4096]
    mov [rsp + 0], ecx
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    xor r14, r14

.loop:
    cmp r14, r13
    jae .done
    movzx eax, byte [r12 + r14]
    cmp al, ' '
    jbe .inc
    cmp al, ';'
    je .inc
    cmp al, '}'
    je .inc
    cmp al, '/'
    jne .prop_start
    lea rcx, [r14 + 1]
    cmp rcx, r13
    jae .prop_start
    cmp byte [r12 + rcx], '*'
    jne .prop_start
    add r14, 2
.skip_cmt:
    lea rcx, [r14 + 1]
    cmp rcx, r13
    jae .done
    cmp byte [r12 + r14], '*'
    jne .sc_inc
    cmp byte [r12 + rcx], '/'
    jne .sc_inc
    add r14, 2
    jmp .loop
.sc_inc:
    inc r14
    jmp .skip_cmt

.inc:
    inc r14
    jmp .loop

.prop_start:
    mov r15, r14
    ; If starts with '&' or '@' -> nested rule/at-rule! Skip to matching '}' or ';'
    cmp al, '&'
    je .skip_nested_stmt
    cmp al, '@'
    je .skip_nested_stmt

.find_colon:
    cmp r14, r13
    jae .done
    movzx eax, byte [r12 + r14]
    cmp al, '\'
    jne .fc_noesc
    add r14, 2
    jmp .find_colon
.fc_noesc:
    cmp al, '{'
    je .skip_nested_block       ; nested selector block (e.g. ".child { ... }")!
    cmp al, ':'
    je .got_colon
    cmp al, ';'
    je .inc
    inc r14
    jmp .find_colon

.skip_nested_stmt:
    ; Scan until '{' (then balance braces) or ';'
    xor edx, edx
.sns_loop:
    cmp r14, r13
    jae .done
    movzx eax, byte [r12 + r14]
    test edx, edx
    jnz .sns_q
    cmp al, '\'
    jne .sns_ne
    add r14, 2
    jmp .sns_loop
.sns_ne:
    cmp al, '"'
    je .sns_sq
    cmp al, "'"
    je .sns_sq
    cmp al, '{'
    je .skip_nested_block
    cmp al, ';'
    je .inc
    inc r14
    jmp .sns_loop
.sns_sq:
    mov edx, eax
    inc r14
    jmp .sns_loop
.sns_q:
    cmp al, '\'
    jne .sns_qe
    add r14, 2
    jmp .sns_loop
.sns_qe:
    cmp eax, edx
    jne .sns_qi
    xor edx, edx
.sns_qi:
    inc r14
    jmp .sns_loop

.skip_nested_block:
    inc r14                     ; past '{'
    mov ecx, 1
    xor edx, edx
.snb_loop:
    cmp r14, r13
    jae .done
    movzx eax, byte [r12 + r14]
    test edx, edx
    jnz .snb_q
    cmp al, '\'
    jne .snb_ne
    add r14, 2
    jmp .snb_loop
.snb_ne:
    cmp al, '"'
    je .snb_sq
    cmp al, "'"
    je .snb_sq
    cmp al, '{'
    jne .snb_rb
    inc ecx
    inc r14
    jmp .snb_loop
.snb_rb:
    cmp al, '}'
    jne .snb_inc
    dec ecx
    inc r14
    jnz .snb_loop
    jmp .loop
.snb_sq:
    mov edx, eax
.snb_inc:
    inc r14
    jmp .snb_loop
.snb_q:
    cmp al, '\'
    jne .snb_qe
    add r14, 2
    jmp .snb_loop
.snb_qe:
    cmp eax, edx
    jne .snb_inc
    xor edx, edx
    inc r14
    jmp .snb_loop

.got_colon:
    mov r8, r14
    sub r8, r15                 ; prop_len
    inc r14                     ; skip ':'
    mov r9, r14                 ; val_start
    xor ecx, ecx                ; paren depth
    xor edx, edx                ; quote char
    xor r11d, r11d              ; has_comment
.find_semi:
    cmp r14, r13
    jae .got_val
    movzx eax, byte [r12 + r14]
    test edx, edx
    jnz .fs_in_q
    cmp al, '\'
    jne .fs_no_esc
    add r14, 2                  ; Acid2: error: \}; skips \} safely!
    jmp .find_semi
.fs_no_esc:
    cmp al, '"'
    je .fs_set_q
    cmp al, "'"
    je .fs_set_q
    cmp al, '/'
    jne .fs_no_cmt
    lea r10, [r14 + 1]
    cmp r10, r13
    jae .fs_no_cmt
    cmp byte [r12 + r10], '*'
    jne .fs_no_cmt
    mov r11d, 1
    add r14, 2
.fs_cmt:
    lea r10, [r14 + 1]
    cmp r10, r13
    jae .got_val
    cmp byte [r12 + r14], '*'
    jne .fs_cmt_inc
    cmp byte [r12 + r10], '/'
    jne .fs_cmt_inc
    add r14, 2
    jmp .find_semi
.fs_cmt_inc:
    inc r14
    jmp .fs_cmt
.fs_no_cmt:
    cmp al, '{'
    je .skip_nested_block       ; e.g. ":hover { ... }" or "a:hover { ... }" inside parent!
    cmp al, '('
    jne .fs_chk_rp
    inc ecx
    jmp .fs_inc
.fs_chk_rp:
    cmp al, ')'
    jne .fs_chk_semi
    test ecx, ecx
    jz .fs_inc
    dec ecx
    jmp .fs_inc
.fs_chk_semi:
    test ecx, ecx
    jnz .fs_inc
    cmp al, ';'
    je .got_val
    jmp .fs_inc
.fs_set_q:
    mov edx, eax
    jmp .fs_inc
.fs_in_q:
    cmp al, '\'
    jne .fs_qend
    add r14, 2
    jmp .find_semi
.fs_qend:
    cmp eax, edx
    jne .fs_inc
    xor edx, edx
.fs_inc:
    inc r14
    jmp .find_semi

.got_val:
    mov r10, r14
    sub r10, r9
    lea rax, [r12 + r9]
    test r11d, r11d
    jz .val_clean
    push r8
    mov rdi, rax
    mov rsi, r10
    lea rdx, [rsp + 24 + 8]
    mov ecx, 4095
    call css_strip_val_comments
    pop r8
    mov r10, rax
    lea rax, [rsp + 24]
.val_clean:
    ; Filter by imp_mode (3 = custom props "--*" ONLY!)
    mov r11d, [rsp + 0]
    cmp r11d, 3
    jne .chk_imp_filter
    ; Only allow "--*" custom properties in pass 3
    cmp r8, 3
    jb .loop
    cmp byte [r12 + r15], '-'
    jne .loop
    cmp byte [r12 + r15 + 1], '-'
    jne .loop
    push r8
    mov rdi, rax
    mov rsi, r10
    call strip_important_strict
    pop r8
    cmp ecx, -1
    je .loop
    jmp .call_prop

.chk_imp_filter:
    ; When imp_mode is 0 (normal) or 1 (!important), SKIP "--*" custom properties!
    ; Pass 3a (imp_mode == 3) ALREADY evaluated all "--*" custom properties in full cascade order,
    ; so re-running low-specificity "* { --tw-shadow: 0 0 #0000 }" here would clobber higher-specificity vars!
    cmp r11d, 2
    je .chk_imp_go
    cmp r8, 3
    jb .chk_imp_go
    cmp byte [r12 + r15], '-'
    jne .chk_imp_go
    cmp byte [r12 + r15 + 1], '-'
    je .loop
.chk_imp_go:
    push r8
    mov rdi, rax
    mov rsi, r10
    call strip_important_strict
    pop r8
    cmp ecx, -1
    je .loop
    mov r11d, [rsp + 0]
    cmp r11d, 2
    je .call_prop
    cmp ecx, r11d
    jne .loop
.call_prop:
    mov r9, rdx
    mov rdi, rbx
    lea rsi, [r12 + r15]
    mov rdx, r8
    mov rcx, rax
    mov r8, r9
    call css_parse_inline_prop
    jmp .loop

.done:
    add rsp, 4120
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: css_strip_pseudo(rdi=sel_ptr, rsi=sel_len) -> eax=pseudo(0|1|2), rdx=new_len
; Strips trailing ::before / :before (->1) or ::after / :after (->2).
; ============================================================================
css_strip_pseudo:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    cmp r12, 8
    jb .chk_b1
    lea rdi, [rbx + r12 - 8]
    lea rsi, [rel cv_before2]
    mov edx, 8
    call str_casecmp
    test rax, rax
    jnz .chk_b1
    sub r12, 8
    mov eax, 1
    jmp .ret
.chk_b1:
    cmp r12, 7
    jb .chk_a1
    lea rdi, [rbx + r12 - 7]
    lea rsi, [rel cv_before1]
    mov edx, 7
    call str_casecmp
    test rax, rax
    jnz .chk_a2
    sub r12, 7
    mov eax, 1
    jmp .ret
.chk_a2:
    lea rdi, [rbx + r12 - 7]
    lea rsi, [rel cv_after2]
    mov edx, 7
    call str_casecmp
    test rax, rax
    jnz .chk_a1
    sub r12, 7
    mov eax, 2
    jmp .ret
.chk_a1:
    cmp r12, 6
    jb .none
    lea rdi, [rbx + r12 - 6]
    lea rsi, [rel cv_after1]
    mov edx, 6
    call str_casecmp
    test rax, rax
    jnz .none
    sub r12, 6
    mov eax, 2
    jmp .ret
.none:
    xor eax, eax
.ret:
    mov rdx, r12
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: css_extract_content(rdi=decl_ptr, rsi=decl_len, rdx=out_ptr_ptr, rcx=out_len_ptr) -> eax=1/0
; ============================================================================
css_extract_content:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    xor rbx, rbx
.scan:
    lea rax, [rbx + 7]
    cmp rax, r13
    ja .miss
    lea rdi, [r12 + rbx]
    lea rsi, [rel cp_content]
    mov edx, 7
    call str_casecmp
    test rax, rax
    jz .found_key
    inc rbx
    jmp .scan
.found_key:
    add rbx, 7
.f_colon:
    cmp rbx, r13
    jae .miss
    cmp byte [r12 + rbx], ':'
    je .f_quote
    inc rbx
    jmp .f_colon
.f_quote:
    inc rbx
.fq_ws:
    cmp rbx, r13
    jae .miss
    movzx eax, byte [r12 + rbx]
    cmp al, ' '
    jbe .fq_ws_inc
    cmp al, ';'
    je .miss
    cmp al, '"'
    je .got_q
    cmp al, "'"
    je .got_q
    ; Check "content: none" or "content: normal" (returns eax = 2!)
    lea rax, [rbx + 4]
    cmp rax, r13
    ja .fq_loop
    lea rdi, [r12 + rbx]
    lea rsi, [rel cv_none]
    mov edx, 4
    call str_casecmp
    test rax, rax
    jz .chk_none_end
    lea rax, [rbx + 6]
    cmp rax, r13
    ja .fq_loop
    lea rdi, [r12 + rbx]
    lea rsi, [rel cv_normal]
    mov edx, 6
    call str_casecmp
    test rax, rax
    jnz .fq_loop
    lea rax, [rbx + 6]
    jmp .chk_kw_end
.chk_none_end:
    lea rax, [rbx + 4]
.chk_kw_end:
    cmp rax, r13
    jae .ret_none
    movzx ecx, byte [r12 + rax]
    cmp cl, ' '
    jbe .ret_none
    cmp cl, ';'
    je .ret_none
    cmp cl, '!'
    je .ret_none
    jmp .fq_loop
.ret_none:
    mov eax, 2
    jmp .ret
.fq_ws_inc:
    inc rbx
    jmp .fq_ws
.fq_loop:
    cmp rbx, r13
    jae .miss
    movzx eax, byte [r12 + rbx]
    cmp al, ';'
    je .miss
    cmp al, '"'
    je .got_q
    cmp al, "'"
    je .got_q
    inc rbx
    jmp .fq_loop
.got_q:
    mov dl, al
    inc rbx
    mov r8, rbx
.fq_end:
    cmp rbx, r13
    jae .miss
    cmp [r12 + rbx], dl
    je .got_str
    inc rbx
    jmp .fq_end
.got_str:
    lea rax, [r12 + r8]
    mov rcx, rbx
    sub rcx, r8                 ; raw_len
    ; Decode CSS backslash hex escape (e.g. content: "\25b3" -> UTF-8 △) if present!
    cmp rcx, 2
    jb .gs_raw
    cmp byte [rax], '\'
    jne .gs_raw
    ; Parse 1..6 hex digits after '\'
    push r12
    push r13
    mov r12, rax
    mov r13, rcx
    xor edx, edx                ; codepoint
    mov r9, 1                   ; idx = 1
.gh_loop:
    cmp r9, r13
    jae .gh_done
    cmp r9, 7
    jae .gh_done
    movzx eax, byte [r12 + r9]
    cmp al, '0'
    jb .gh_done
    cmp al, '9'
    jbe .gh_d
    or al, 0x20
    cmp al, 'a'
    jb .gh_done
    cmp al, 'f'
    ja .gh_done
    sub al, 'a' - 10
    jmp .gh_acc
.gh_d:
    sub al, '0'
.gh_acc:
    shl edx, 4
    or edx, eax
    inc r9
    jmp .gh_loop
.gh_done:
    cmp r9, 1
    je .gh_fail
    cmp edx, 0x20
    jb .gh_fail
    cmp edx, 0x10FFFF
    ja .gh_fail
    ; Encode edx as UTF-8 into g_content_esc_buf
    mov eax, [rel g_content_esc_pos]
    cmp eax, 4080
    jae .gh_fail
    lea r10, [rel g_content_esc_buf]
    add r10, rax
    xor r11d, r11d
    cmp edx, 0x80
    jae .gh_u2
    mov [r10], dl
    mov r11d, 1
    jmp .gh_ok
.gh_u2:
    cmp edx, 0x800
    jae .gh_u3
    mov eax, edx
    shr eax, 6
    or eax, 0xC0
    mov [r10], al
    mov eax, edx
    and eax, 0x3F
    or eax, 0x80
    mov [r10 + 1], al
    mov r11d, 2
    jmp .gh_ok
.gh_u3:
    cmp edx, 0x10000
    jae .gh_fail
    mov eax, edx
    shr eax, 12
    or eax, 0xE0
    mov [r10], al
    mov eax, edx
    shr eax, 6
    and eax, 0x3F
    or eax, 0x80
    mov [r10 + 1], al
    mov eax, edx
    and eax, 0x3F
    or eax, 0x80
    mov [r10 + 2], al
    mov r11d, 3
.gh_ok:
    add [rel g_content_esc_pos], r11d
    mov [r14], r10
    mov [r15], r11d
    pop r13
    pop r12
    mov eax, 1
    jmp .ret
.gh_fail:
    mov rax, r12
    mov rcx, r13
    pop r13
    pop r12
.gs_raw:
    mov [r14], rax
    mov [r15], ecx
    mov eax, 1
    jmp .ret
.miss:
    xor eax, eax
.ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: css_apply_pseudo_decls(rdi=node_ptr, rsi=ext_ptr, edx=pseudo(1|2),
;                                  rcx=decl_ptr, r8=decl_len)
; Supports multi-rule merging, content: none clearing, position: absolute offsets,
; inline-block rotated border separators, and styled empty content: "" boxes!
; ============================================================================
css_apply_pseudo_decls:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 552                ; [rsp+0..127]=tmp_node(128), [rsp+128..495]=tmp_ext(368),
                                ; [rsp+496]=host_ext, [rsp+504]=pseudo, [rsp+512]=decl_ptr,
                                ; [rsp+520]=decl_len, [rsp+528]=saved_cur_ext, [rsp+536]=content_res
    mov [rsp + 496], rsi
    mov [rsp + 504], edx
    mov [rsp + 512], rcx
    mov [rsp + 520], r8
    mov r12, rdi
    mov r13, rsi
    test r13, r13
    jz .done

    cmp edx, 1
    jne .ex_aft
    lea rdx, [r13 + CE_BEFORE_PTR]
    lea rcx, [r13 + CE_BEFORE_LEN]
    jmp .ex_go
.ex_aft:
    lea rdx, [r13 + CE_AFTER_PTR]
    lea rcx, [r13 + CE_AFTER_LEN]
.ex_go:
    mov rdi, [rsp + 512]
    mov rsi, [rsp + 520]
    call css_extract_content
    mov [rsp + 536], eax
    cmp eax, 2
    jne .chk_has_cnt

    ; content: none / normal -> completely clear this pseudo-element!
    cmp dword [rsp + 504], 1
    jne .clr_aft
    mov qword [r13 + CE_BEFORE_PTR], 0
    mov dword [r13 + CE_BEFORE_LEN], 0
    and dword [r13 + CE_POS_MASK], ~CEPM_BEF_BOX
    mov dword [r13 + CE_BEF_FLAGS], 0
    mov dword [r13 + CE_BEF_OFF_Y], 0
    lea rdi, [r13 + CE_BEF_BT_W]
    mov esi, 40
    call mem_zero
    jmp .done
.clr_aft:
    mov qword [r13 + CE_AFTER_PTR], 0
    mov dword [r13 + CE_AFTER_LEN], 0
    and dword [r13 + CE_POS_MASK], ~CEPM_AFT_BOX
    mov dword [r13 + CE_AFT_FLAGS], 0
    mov dword [r13 + CE_AFT_OFF_Y], 0
    lea rdi, [r13 + CE_AFT_BT_W]
    mov esi, 40
    call mem_zero
    jmp .done

.chk_has_cnt:
    cmp dword [rsp + 504], 1
    jne .chc_aft
    lea r15, [r13 + CE_BEF_FLAGS]
    jmp .chc_chk
.chc_aft:
    lea r15, [r13 + CE_AFT_FLAGS]
.chc_chk:
    ; Always apply & merge pseudo declarations even if content: "" arrives in a later rule!
    ; (e.g. Rule 1 sets display: inline-block; Rule 2 sets content: ""; border-right: ...!)
    cmp dword [rsp + 536], 1
    jne .run_decls
    or dword [r15], CEPF_HAS_CONTENT

.run_decls:
    ; Zero tmp_node (128) + tmp_ext (368) = 496 bytes (safely below [rsp+496]!)
    mov rdi, rsp
    mov esi, NODE_SIZE + CE_SIZE
    call mem_zero
    mov eax, [r12 + NODE_STYLE_FG]
    mov [rsp + NODE_STYLE_FG], eax
    mov eax, [r13 + CE_FONT_SIZE]
    mov [rsp + NODE_SIZE + CE_FONT_SIZE], eax
    mov byte [rsp + NODE_STYLE_DISPLAY], 0xFF   ; sentinel: display not set by this rule

    mov rax, [rel g_css_cur_ext]
    mov [rsp + 528], rax
    lea rax, [rsp + NODE_SIZE]
    mov [rel g_css_cur_ext], rax

    mov rdi, rsp
    mov rsi, [rsp + 512]
    mov rdx, [rsp + 520]
    mov ecx, 2
    call css_apply_decls_mode

    mov rax, [rsp + 528]
    mov [rel g_css_cur_ext], rax

    lea r14, [rsp + NODE_SIZE]
    mov r8d, [r14 + CE_BDR_STYLE_MASK]
    xor ecx, ecx
.ps_zero:
    cmp ecx, 4
    jae .ps_merge
    mov eax, 16
    shl eax, cl
    test r8d, eax
    jz .ps_znext
    mov eax, 1
    shl eax, cl
    test r8d, eax
    jnz .ps_znext
    mov dword [r14 + CE_BT_W + rcx*4], 0
.ps_znext:
    inc ecx
    jmp .ps_zero

.ps_merge:
    cmp dword [rsp + 504], 1
    jne .dst_aft
    lea r15, [r13 + CE_BEF_BT_W]
    lea rbx, [r13 + CE_BEF_FLAGS]
    jmp .do_merge
.dst_aft:
    lea r15, [r13 + CE_AFT_BT_W]
    lea rbx, [r13 + CE_AFT_FLAGS]

.do_merge:
    ; Merge per-side borders (only overwrite sides actually set in this rule!)
    xor ecx, ecx
.pm_bdr:
    cmp ecx, 4
    jae .pm_bg
    mov eax, [r14 + CE_BT_W + rcx*4]
    test eax, eax
    jnz .pm_set_bdr
    mov edx, 16
    shl edx, cl
    test [r14 + CE_BDR_STYLE_MASK], edx
    jz .pm_bdr_n
.pm_set_bdr:
    mov [r15 + rcx*4], eax
    mov eax, [r14 + CE_BT_COL + rcx*4]
    test eax, 0xFF000000
    jnz .pm_bc_ok
    mov eax, [rsp + NODE_STYLE_FG]
.pm_bc_ok:
    mov [r15 + 16 + rcx*4], eax
.pm_bdr_n:
    inc ecx
    jmp .pm_bdr

.pm_bg:
    ; Merge background-color (if SFLAG_HAS_BG set, update CE_*_BG!)
    ; Also capture translucent gradient stop (e.g. skeleton shimmer linear-gradient) when no solid bg!
    test byte [rsp + NODE_STYLE_FLAGS], SFLAG_HAS_BG
    jz .pm_bg_grad
    mov eax, [rsp + NODE_STYLE_BG]
    mov [r15 + 32], eax
    jmp .pm_h
.pm_bg_grad:
    test byte [r14 + CE_EXTRA_FLAGS], (CEEF_GRAD_LINEAR | CEEF_GRAD_RADIAL)
    jz .pm_h
    mov eax, [r14 + CE_GRAD_COL2]
    test eax, 0xFF000000
    jnz .pm_bg_gs
    mov eax, [r14 + CE_GRAD_COL1]
    test eax, 0xFF000000
    jz .pm_h
.pm_bg_gs:
    cmp dword [r15 + 32], 0
    jne .pm_h
    mov [r15 + 32], eax

.pm_h:
    ; Merge height (if > 0)
    mov eax, [r14 + CE_HEIGHT]
    test eax, eax
    jle .pm_flags
    mov [r15 + 36], eax

.pm_flags:
    ; Merge positioning, inline, and rotation flags into [rbx] (CE_BEF_FLAGS / CE_AFT_FLAGS)
    ; and signed Y offset into [rbx+4] (CE_BEF_OFF_Y / CE_AFT_OFF_Y)!
    test dword [rsp + NODE_FLAGS], NFLAG_POS_ABS
    jz .pm_f_disp
    or dword [rbx], CEPF_ABS
.pm_f_disp:
    movzx eax, byte [rsp + NODE_STYLE_DISPLAY]
    cmp eax, 0xFF
    je .pm_f_rot
    cmp eax, DISPLAY_INLINE
    je .pm_set_inl
    cmp eax, DISPLAY_INLINE_BLOCK
    je .pm_set_inl
    cmp eax, DISPLAY_INLINE_FLEX
    jne .pm_clr_inl
.pm_set_inl:
    or dword [rbx], CEPF_INLINE
    jmp .pm_f_rot
.pm_clr_inl:
    and dword [rbx], ~CEPF_INLINE
.pm_f_rot:
    test dword [r14 + CE_POS_MASK], CEPM_ROTATED
    jz .pm_f_tb
    or dword [rbx], CEPF_ROTATED
.pm_f_tb:
    mov eax, [r14 + CE_POS_MASK]
    test eax, CEPM_TOP
    jz .pm_f_bot
    or dword [rbx], CEPF_TOP
    mov ecx, [r14 + CE_TOP]
    add ecx, [rsp + NODE_STYLE_M_TOP]
    mov [rbx + 4], ecx
.pm_f_bot:
    test eax, CEPM_BOTTOM
    jz .pm_f_mb
    or dword [rbx], CEPF_BOT
    mov ecx, [r14 + CE_BOTTOM]
    add ecx, [rsp + NODE_STYLE_M_BOT]
    mov [rbx + 4], ecx
    jmp .pm_mark_box
.pm_f_mb:
    ; Standalone margin-bottom (e.g. negative margin-bottom on bottom-anchored pseudo)
    test eax, CEPM_MB_SET
    jz .pm_mark_box
    mov ecx, [rsp + NODE_STYLE_M_BOT]
    mov [rbx + 4], ecx

.pm_mark_box:
    ; Mark CEPM_BEF_BOX / CEPM_AFT_BOX ONLY when CEPF_HAS_CONTENT is set AND box has border or bg!
    test dword [rbx], CEPF_HAS_CONTENT
    jz .done
    mov eax, [r15 + 0]
    or eax, [r15 + 4]
    or eax, [r15 + 8]
    or eax, [r15 + 12]
    or eax, [r15 + 32]
    jz .done
    cmp dword [rsp + 504], 1
    jne .mk_aft
    or dword [r13 + CE_POS_MASK], CEPM_BEF_BOX
    jmp .done
.mk_aft:
    or dword [r13 + CE_POS_MASK], CEPM_AFT_BOX

.done:
    add rsp, 552
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: css_layer_find_or_add(rdi=name_ptr, rsi=name_len) -> eax = layer_id (1..63)
; Empty name allocates a fresh anonymous layer_id.
; ============================================================================
css_layer_find_or_add:
    push rbx
    push r12
    push r13
    call trim_ws
    mov r12, rax
    mov r13, rdx
    test r13, r13
    jz .anon
    cmp r13, 63
    jbe .len_ok
    mov r13, 63
.len_ok:
    xor ebx, ebx
.floop:
    cmp ebx, [rel g_layer_count]
    jae .add_named
    lea rax, [rel g_layer_lens]
    cmp [rax + rbx*4], r13d
    jne .fnext
    mov rax, rbx
    shl rax, 6                  ; * 64
    lea rdx, [rel g_layer_names]
    add rdx, rax
    mov rdi, r12
    mov rsi, r13
    mov rcx, r13
    call str_eq
    test eax, eax
    jnz .found
.fnext:
    inc ebx
    jmp .floop
.found:
    lea eax, [ebx + 1]          ; 1-based priority (1..63)
    jmp .ret
.add_named:
    mov ebx, [rel g_layer_count]
    cmp ebx, CSS_MAX_LAYERS - 1
    jae .cap
    mov rax, rbx
    shl rax, 6
    lea rdi, [rel g_layer_names]
    add rdi, rax
    mov rsi, r12
    mov rdx, r13
    call mem_copy
    lea rax, [rel g_layer_lens]
    mov [rax + rbx*4], r13d
    inc dword [rel g_layer_count]
    lea eax, [ebx + 1]
    jmp .ret
.anon:
    mov ebx, [rel g_layer_count]
    cmp ebx, CSS_MAX_LAYERS - 1
    jae .cap
    lea rax, [rel g_layer_lens]
    mov dword [rax + rbx*4], 0
    inc dword [rel g_layer_count]
    lea eax, [ebx + 1]
    jmp .ret
.cap:
    mov eax, CSS_MAX_LAYERS - 1
.ret:
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: css_eval_media_feat(rdi=feat_ptr, rsi=feat_len) -> eax = 1/0
; Evaluates a single parenthesized media/container feature:
;  (min-width: X), (max-width: X), (min-height: X), (max-height: X),
;  (width >= X), (width <= X), (width > X), (width < X),
;  (prefers-color-scheme: light|dark), (prefers-reduced-motion: reduce),
;  (orientation: landscape|portrait).
; ============================================================================
_css_eval_media_feat:
    push rbx
    push r12
    push r13
    push r14
    push r15
    call trim_ws
    mov r12, rax
    mov r13, rdx
    test r13, r13
    jz .yes

    ; Find ':'
    xor r14, r14
.fcol:
    cmp r14, r13
    jae .try_range
    cmp byte [r12 + r14], ':'
    je .has_colon
    inc r14
    jmp .fcol

.has_colon:
    ; Key = trim([0..r14)), Val = trim([r14+1..r13))
    mov rdi, r12
    mov rsi, r14
    call trim_ws
    mov rbx, rax                ; key_ptr
    mov r15, rdx                ; key_len
    lea rdi, [r12 + r14 + 1]
    mov rsi, r13
    sub rsi, r14
    dec rsi
    call trim_ws
    mov r12, rax                ; val_ptr
    mov r13, rdx                ; val_len

    ; min-width
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [rel cv_min_width_c]
    mov ecx, 9
    call str_eq_ci
    test eax, eax
    jz .chk_maxw
    mov rdi, r12
    mov rsi, r13
    call css_parse_dim_px
    mov ecx, eax
    call _css_vp_w
    cmp eax, ecx
    setge al
    movzx eax, al
    jmp .done

.chk_maxw:
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [rel cv_max_width_c]
    mov ecx, 9
    call str_eq_ci
    test eax, eax
    jz .chk_minh
    mov rdi, r12
    mov rsi, r13
    call css_parse_dim_px
    mov ecx, eax
    call _css_vp_w
    cmp eax, ecx
    setle al
    movzx eax, al
    jmp .done

.chk_minh:
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [rel cv_min_height_c]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jz .chk_maxh
    mov rdi, r12
    mov rsi, r13
    call css_parse_dim_px
    mov ecx, eax
    call _css_vp_h
    cmp eax, ecx
    setge al
    movzx eax, al
    jmp .done

.chk_maxh:
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [rel cv_max_height_c]
    mov ecx, 10
    call str_eq_ci
    test eax, eax
    jz .chk_pcs
    mov rdi, r12
    mov rsi, r13
    call css_parse_dim_px
    mov ecx, eax
    call _css_vp_h
    cmp eax, ecx
    setle al
    movzx eax, al
    jmp .done

.chk_pcs:
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [rel cv_prefers_cs]
    mov ecx, 20
    call str_eq_ci
    test eax, eax
    jz .chk_prm
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cv_light]
    mov ecx, 5
    call str_eq_ci
    jmp .done                   ; light -> 1, dark -> 0!

.chk_prm:
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [rel cv_prefers_rm]
    mov ecx, 22
    call str_eq_ci
    test eax, eax
    jz .chk_ori
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cv_reduce]
    mov ecx, 6
    call str_eq_ci
    xor eax, 1                  ; reduce -> 0, no-preference -> 1!
    jmp .done

.chk_ori:
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [rel cv_orientation]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jz .chk_hover
    call _css_vp_w
    mov r14d, eax
    call _css_vp_h
    mov r15d, eax
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cv_landscape]
    mov ecx, 9
    call str_eq_ci
    test eax, eax
    jz .ori_port
    cmp r14d, r15d
    setge al
    movzx eax, al
    jmp .done
.ori_port:
    cmp r15d, r14d
    setg al
    movzx eax, al
    jmp .done

.chk_hover:
    ; (hover: hover) / (any-hover: hover) / (pointer: fine) -> 1; hover:none/pointer:coarse -> 0
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [rel cv_ps_hover]
    mov ecx, 5
    call str_find_substr_ci
    test rax, rax
    js .chk_other_feat
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cv_none]
    mov ecx, 4
    call str_eq_ci
    xor eax, 1
    jmp .done

.chk_other_feat:
    ; Unknown feature like (forced-colors: active) -> 0 safely
    xor eax, eax
    jmp .done

.try_range:
    ; Boolean feature (prefers-reduced-motion) without ':' -> FALSE on desktop!
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cv_prefers_rm]
    mov ecx, 22
    call str_eq_ci
    test eax, eax
    jnz .ret_no
    ; Media Queries Level 4 range syntax: e.g. "width >= 64rem", "width < 768px"
    cmp r13, 8
    jb .yes                     ; e.g. "(color)" -> 1
    mov rdi, r12
    lea rsi, [rel cp_width]
    mov edx, 5
    call str_casecmp
    test rax, rax
    jnz .yes
    lea r14, [r12 + 5]
    lea r15, [r13 - 5]
    mov rdi, r14
    mov rsi, r15
    call trim_ws
    mov r14, rax
    mov r15, rdx
    cmp r15, 2
    jb .yes
    movzx ebx, byte [r14]       ; '<' or '>'
    cmp bl, '>'
    je .rng_op
    cmp bl, '<'
    jne .yes
.rng_op:
    xor ecx, ecx                ; eq_flag
    inc r14
    dec r15
    cmp byte [r14], '='
    jne .rng_val
    mov ecx, 1
    inc r14
    dec r15
.rng_val:
    push rcx
    mov rdi, r14
    mov rsi, r15
    call css_parse_dim_px
    pop rcx
    mov edx, eax                ; threshold
    call _css_vp_w              ; eax = vp_w
    cmp bl, '>'
    je .rng_gt
    test ecx, ecx
    jnz .rng_le
    cmp eax, edx
    setl al
    movzx eax, al
    jmp .done
.rng_le:
    cmp eax, edx
    setle al
    movzx eax, al
    jmp .done
.rng_gt:
    test ecx, ecx
    jnz .rng_ge
    cmp eax, edx
    setg al
    movzx eax, al
    jmp .done
.rng_ge:
    cmp eax, edx
    setge al
    movzx eax, al
    jmp .done

.ret_no:
    xor eax, eax
    jmp .done
.yes:
    mov eax, 1
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _css_eval_media_branch(rdi=ptr, rsi=len) -> eax = 1/0
; Evaluates a single comma-branch (supports leading "not", media types, "and (...)")
; ============================================================================
_css_eval_media_branch:
    push rbx
    push r12
    push r13
    push r14
    push r15
    call trim_ws
    mov r12, rax
    mov r13, rdx
    test r13, r13
    jz .ret_yes

    xor r15d, r15d              ; negate = 0
    mov ebx, 1                  ; result = 1
    xor r14, r14                ; pos = 0

    ; Check leading "not "
    cmp r13, 4
    jb .scan
    mov rdi, r12
    lea rsi, [rel cv_not]
    mov edx, 3
    call str_casecmp
    test rax, rax
    jnz .scan
    cmp byte [r12 + 3], ' '
    ja .scan
    mov r15d, 1
    mov r14, 4

.scan:
    cmp r14, r13
    jae .finish
    movzx eax, byte [r12 + r14]
    cmp al, ' '
    jbe .s_inc
    cmp al, '('
    je .do_paren

    ; Word token
    mov r8, r14
.wscan:
    cmp r14, r13
    jae .wend
    movzx eax, byte [r12 + r14]
    cmp al, ' '
    jbe .wend
    cmp al, '('
    je .wend
    inc r14
    jmp .wscan
.wend:
    mov r9, r14
    sub r9, r8
    ; Check "print" or "speech" -> false
    push r8
    push r9
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_print]
    mov ecx, 5
    call str_eq_ci
    pop r9
    pop r8
    test eax, eax
    jnz .set_false
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_speech]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .set_false
    jmp .scan

.do_paren:
    inc r14                     ; past '('
    mov r8, r14
    mov ecx, 1
.pscan:
    cmp r14, r13
    jae .pend
    movzx eax, byte [r12 + r14]
    cmp al, '('
    jne .p_rp
    inc ecx
    jmp .p_inc
.p_rp:
    cmp al, ')'
    jne .p_inc
    dec ecx
    jz .pend
.p_inc:
    inc r14
    jmp .pscan
.pend:
    lea rdi, [r12 + r8]
    mov rsi, r14
    sub rsi, r8
    cmp r14, r13
    jae .p_eval
    inc r14                     ; past ')'
.p_eval:
    call _css_eval_media_feat
    test eax, eax
    jnz .scan
.set_false:
    xor ebx, ebx
    jmp .finish

.s_inc:
    inc r14
    jmp .scan

.finish:
    mov eax, ebx
    xor eax, r15d               ; apply leading "not"
    jmp .done
.ret_yes:
    mov eax, 1
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: css_eval_media(rdi=cond_ptr, rsi=cond_len) -> eax = 1 match, 0 skip
; Splits media query list by top-level ',' (OR), evaluating each branch.
; ============================================================================
css_eval_media:
    push rbx
    push r12
    push r13
    push r14
    call trim_ws
    mov r12, rax
    mov r13, rdx
    test r13, r13
    jz .yes

    xor r14, r14
.cloop:
    cmp r14, r13
    jae .no
    mov rbx, r14
    xor ecx, ecx
.fcm:
    cmp r14, r13
    jae .eval_b
    movzx eax, byte [r12 + r14]
    cmp al, '('
    jne .f_rp
    inc ecx
    jmp .f_inc
.f_rp:
    cmp al, ')'
    jne .f_c
    test ecx, ecx
    jz .f_inc
    dec ecx
    jmp .f_inc
.f_c:
    test ecx, ecx
    jnz .f_inc
    cmp al, ','
    je .eval_b
.f_inc:
    inc r14
    jmp .fcm
.eval_b:
    lea rdi, [r12 + rbx]
    mov rsi, r14
    sub rsi, rbx
    cmp r14, r13
    jae .no_inc
    inc r14
.no_inc:
    call _css_eval_media_branch
    test eax, eax
    jnz .yes
    jmp .cloop
.yes:
    mov eax, 1
    jmp .done
.no:
    xor eax, eax
.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: css_eval_supports(rdi=cond_ptr, rsi=cond_len) -> eax = 1/0
; Evaluates @supports: not (...), (...) and (...), (...) or (...),
; selector(...), (display: flex|grid), (color: oklch(...)), (--var: ...), etc.
; ============================================================================
css_eval_supports:
    cmp dword [rel g_css_sup_depth], 16
    jae .ret0_d
    inc dword [rel g_css_sup_depth]
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16
    call trim_ws
    mov r12, rax
    mov r13, rdx
    test r13, r13
    jz .no

    ; 1. Check top-level " or " (at paren depth 0)
    xor r14, r14
    xor ecx, ecx
.or_scan:
    lea rax, [r14 + 4]
    cmp rax, r13
    ja .chk_and
    movzx eax, byte [r12 + r14]
    cmp al, '('
    jne .or_rp
    inc ecx
    jmp .or_inc
.or_rp:
    cmp al, ')'
    jne .or_sp
    test ecx, ecx
    jz .or_inc
    dec ecx
    jmp .or_inc
.or_sp:
    test ecx, ecx
    jnz .or_inc
    cmp al, ' '
    ja .or_inc
    ; Check "or" followed by ws or '('
    push rcx
    lea rdi, [r12 + r14 + 1]
    lea rsi, [rel cv_or]
    mov edx, 2
    call str_casecmp
    pop rcx
    test rax, rax
    jnz .or_inc
    movzx eax, byte [r12 + r14 + 3]
    cmp al, ' '
    jbe .do_or
    cmp al, '('
    je .do_or
.or_inc:
    inc r14
    jmp .or_scan
.do_or:
    mov rdi, r12
    mov rsi, r14
    call css_eval_supports
    test eax, eax
    jnz .yes
    lea rdi, [r12 + r14 + 3]
    mov rsi, r13
    sub rsi, r14
    sub rsi, 3
    call css_eval_supports
    jmp .done

.chk_and:
    ; 2. Check top-level " and " (at paren depth 0)
    xor r14, r14
    xor ecx, ecx
.and_scan:
    lea rax, [r14 + 5]
    cmp rax, r13
    ja .chk_not
    movzx eax, byte [r12 + r14]
    cmp al, '('
    jne .and_rp
    inc ecx
    jmp .and_inc
.and_rp:
    cmp al, ')'
    jne .and_sp
    test ecx, ecx
    jz .and_inc
    dec ecx
    jmp .and_inc
.and_sp:
    test ecx, ecx
    jnz .and_inc
    cmp al, ' '
    ja .and_inc
    push rcx
    lea rdi, [r12 + r14 + 1]
    lea rsi, [rel cv_and]
    mov edx, 3
    call str_casecmp
    pop rcx
    test rax, rax
    jnz .and_inc
    movzx eax, byte [r12 + r14 + 4]
    cmp al, ' '
    jbe .do_and
    cmp al, '('
    je .do_and
.and_inc:
    inc r14
    jmp .and_scan
.do_and:
    mov rdi, r12
    mov rsi, r14
    call css_eval_supports
    test eax, eax
    jz .no
    lea rdi, [r12 + r14 + 4]
    mov rsi, r13
    sub rsi, r14
    sub rsi, 4
    call css_eval_supports
    jmp .done

.chk_not:
    ; 3. Leading "not " or "not("
    cmp r13, 4
    jb .chk_sel
    mov rdi, r12
    lea rsi, [rel cv_not]
    mov edx, 3
    call str_casecmp
    test rax, rax
    jnz .chk_sel
    movzx eax, byte [r12 + 3]
    cmp al, ' '
    jbe .do_not
    cmp al, '('
    jne .chk_sel
.do_not:
    lea rdi, [r12 + 3]
    lea rsi, [r13 - 3]
    call css_eval_supports
    xor eax, 1
    jmp .done

.chk_sel:
    ; 4. selector(...)
    cmp r13, 10
    jb .chk_paren
    mov rdi, r12
    lea rsi, [rel cv_selector_lp]
    mov edx, 9
    call str_casecmp
    test rax, rax
    jnz .chk_paren
    cmp byte [r12 + r13 - 1], ')'
    jne .no
    lea rdi, [r12 + 9]
    lea rsi, [r13 - 10]
    call css_calc_specificity
    test eax, eax
    js .no
    jmp .yes

.chk_paren:
    ; 5. Unwrap outer (...) if they match each other
    cmp byte [r12], '('
    jne .no
    cmp byte [r12 + r13 - 1], ')'
    jne .no
    lea r12, [r12 + 1]
    sub r13, 2
    mov rdi, r12
    mov rsi, r13
    call trim_ws
    mov r12, rax
    mov r13, rdx
    test r13, r13
    jz .no

    ; If inner starts with '(' or 'not' or 'selector(', recurse!
    cmp byte [r12], '('
    je .rec_inner
    cmp r13, 4
    jb .prop_val
    mov rdi, r12
    lea rsi, [rel cv_not]
    mov edx, 3
    call str_casecmp
    test rax, rax
    jz .rec_inner
    cmp r13, 10
    jb .prop_val
    mov rdi, r12
    lea rsi, [rel cv_selector_lp]
    mov edx, 9
    call str_casecmp
    test rax, rax
    jz .rec_inner
    jmp .prop_val
.rec_inner:
    mov rdi, r12
    mov rsi, r13
    call css_eval_supports
    jmp .done

.prop_val:
    ; Feature query: prop : val
    xor r14, r14
.pv_col:
    cmp r14, r13
    jae .no
    cmp byte [r12 + r14], ':'
    je .pv_split
    inc r14
    jmp .pv_col
.pv_split:
    mov rdi, r12
    mov rsi, r14
    call trim_ws
    mov rbx, rax                ; prop
    mov r15, rdx                ; prop_len
    lea rdi, [r12 + r14 + 1]
    mov rsi, r13
    sub rsi, r14
    dec rsi
    call trim_ws
    mov r12, rax                ; val
    mov r13, rdx                ; val_len
    test r15, r15
    jz .no
    test r13, r13
    jz .no

    ; Custom properties --foo: bar -> TRUE
    cmp r15, 3
    jb .chk_vendor
    cmp byte [rbx], '-'
    jne .chk_vendor
    cmp byte [rbx + 1], '-'
    je .yes

.chk_vendor:
    ; Vendor-prefixed (-webkit-, -moz-, -ms-, -o-) -> FALSE
    cmp byte [rbx], '-'
    je .no

    ; Check "color" / "background-color" -> validate via css_parse_color!
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [rel cp_color]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .chk_col_val
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [rel cp_bg_color]
    mov ecx, 16
    call str_eq_ci
    test eax, eax
    jz .chk_disp_val
.chk_col_val:
    mov rdi, r12
    mov rsi, r13
    mov rdx, rsp
    call css_parse_color
    jmp .done

.chk_disp_val:
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [rel cp_display]
    mov ecx, 7
    call str_eq_ci
    test eax, eax
    jz .chk_subgrid
    ; Check supported display values (reject unknown/bogus)
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cv_flex]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .yes
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cv_inline_flex]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jnz .yes
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cv_grid]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .yes
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cv_inline_grid]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jnz .yes
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cv_contents]
    mov ecx, 8
    call str_eq_ci
    test eax, eax
    jnz .yes
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cv_block]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .yes
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cv_inline]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .yes
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cv_inline_block]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jnz .yes
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cv_table]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .yes
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cv_none]
    mov ecx, 4
    call str_eq_ci
    jmp .done

.chk_subgrid:
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cv_subgrid]
    mov ecx, 7
    call str_eq_ci
    test eax, eax
    jnz .no
    ; Standard non-vendor CSS property with non-empty value -> TRUE
.yes:
    mov eax, 1
    jmp .done
.no:
    xor eax, eax
.done:
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    dec dword [rel g_css_sup_depth]
    ret
.ret0_d:
    xor eax, eax
    ret

; ============================================================================
; Internal: css_parse_fontface_body(rdi=body_ptr, rsi=body_len)
; ============================================================================
css_parse_fontface_body:
    push rbx
    push r12
    push r13
    mov r12, rdi
    mov r13, rsi
    xor rbx, rbx
.scan:
    lea rax, [rbx + 4]
    cmp rax, r13
    ja .done
    lea rdi, [r12 + rbx]
    lea rsi, [rel cv_url_lp]
    mov edx, 4
    call str_casecmp
    test rax, rax
    jz .found_url
    inc rbx
    jmp .scan
.found_url:
    add rbx, 4
    mov r8, rbx
.find_rp:
    cmp rbx, r13
    jae .done
    cmp byte [r12 + rbx], ')'
    je .got_rp
    inc rbx
    jmp .find_rp
.got_rp:
    lea rdi, [r12 + r8]
    mov rsi, rbx
    sub rsi, r8
    call trim_ws
    mov r8, rax
    mov r9, rdx
    cmp r9, 2
    jb .store
    mov al, [r8]
    cmp al, '"'
    je .strip_q
    cmp al, "'"
    jne .store
.strip_q:
    cmp [r8 + r9 - 1], al
    jne .store
    inc r8
    sub r9, 2
.store:
    test r9, r9
    jz .done
    cmp r9, 511
    jbe .len_ok
    mov r9, 511
.len_ok:
    lea rdi, [rel g_fontface_url]
    mov rsi, r8
    mov rdx, r9
    push r9
    call mem_copy
    pop r9
    lea rax, [rel g_fontface_url]
    mov byte [rax + r9], 0
    mov [rel g_fontface_url_len], r9d
.done:
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _css_skip_esc(rdi=ptr, rsi=len, rdx=bs_pos) -> rax = pos after escape
; Skips \X OR \HHHHHH[ws] per CSS Syntax §4.3.7. Preserves all regs except rax!
; ============================================================================
_css_skip_esc:
    push rcx
    push rdx
    lea rdx, [rdx + 1]          ; past '\'
    cmp rdx, rsi
    jae .eof
    mov al, [rdi + rdx]
    call hex_nibble
    test eax, eax
    js .non_hex
    ; Hex escape: consume 1..6 hex digits + optional single trailing ws
    inc rdx
    mov ecx, 1
.hloop:
    cmp ecx, 6
    jae .chk_ws
    cmp rdx, rsi
    jae .ret_p
    mov al, [rdi + rdx]
    call hex_nibble
    test eax, eax
    js .chk_ws
    inc rdx
    inc ecx
    jmp .hloop
.chk_ws:
    cmp rdx, rsi
    jae .ret_p
    movzx eax, byte [rdi + rdx]
    cmp al, ' '
    je .skip_ws
    cmp al, 9
    je .skip_ws
    cmp al, 10
    je .skip_ws
    cmp al, 13
    je .skip_ws
    cmp al, 12
    jne .ret_p
.skip_ws:
    inc rdx
    jmp .ret_p
.non_hex:
    inc rdx
.ret_p:
    mov rax, rdx
    pop rdx
    pop rcx
    ret
.eof:
    mov rax, rsi
    pop rdx
    pop rcx
    ret

; ============================================================================
; Internal: css_unescape_ident(rdi=src, rsi=len, rdx=dst, rcx=cap) -> rax = out_len
; Unescapes CSS identifier escapes:
;  - \: \/ \[ \] \. \, \( \) \! etc. -> literal char
;  - \32  (1..6 hex digits + optional single trailing ws) -> UTF-8 code point!
; ============================================================================
css_unescape_ident:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi                ; src
    mov r13, rsi                ; len
    mov r14, rdx                ; dst
    mov r15, rcx                ; cap
    xor rbx, rbx                ; in_pos
    xor r8, r8                  ; out_len

.loop:
    cmp rbx, r13
    jae .done
    movzx eax, byte [r12 + rbx]
    cmp al, '\'
    jne .emit1
    inc rbx
    cmp rbx, r13
    jae .done
    movzx eax, byte [r12 + rbx]
    call hex_nibble
    test eax, eax
    js .esc_lit
    ; Parse 1..6 hex digits
    mov edx, eax                ; codepoint
    inc rbx
    mov ecx, 1                  ; digit count
.hex_loop:
    cmp ecx, 6
    jae .hex_ws
    cmp rbx, r13
    jae .hex_emit
    movzx eax, byte [r12 + rbx]
    call hex_nibble
    test eax, eax
    js .hex_ws
    shl edx, 4
    or edx, eax
    inc rbx
    inc ecx
    jmp .hex_loop
.hex_ws:
    ; CSS Syntax §4.3.7: consume ONE optional trailing whitespace after hex escape
    cmp rbx, r13
    jae .hex_emit
    movzx eax, byte [r12 + rbx]
    cmp al, ' '
    je .hw_skip
    cmp al, 9                   ; '\t'
    je .hw_skip
    cmp al, 10                  ; '\n'
    je .hw_skip
    cmp al, 13                  ; '\r'
    je .hw_skip
    cmp al, 12                  ; '\f'
    jne .hex_emit
.hw_skip:
    inc rbx
.hex_emit:
    ; Emit codepoint edx as UTF-8
    cmp edx, 0x80
    jae .utf2
    cmp r8, r15
    jae .loop
    mov [r14 + r8], dl
    inc r8
    jmp .loop
.utf2:
    cmp edx, 0x800
    jae .utf3
    lea rax, [r8 + 2]
    cmp rax, r15
    ja .loop
    mov eax, edx
    shr eax, 6
    or eax, 0xC0
    mov [r14 + r8], al
    mov eax, edx
    and eax, 0x3F
    or eax, 0x80
    mov [r14 + r8 + 1], al
    add r8, 2
    jmp .loop
.utf3:
    cmp edx, 0x10000
    jae .loop
    lea rax, [r8 + 3]
    cmp rax, r15
    ja .loop
    mov eax, edx
    shr eax, 12
    or eax, 0xE0
    mov [r14 + r8], al
    mov eax, edx
    shr eax, 6
    and eax, 0x3F
    or eax, 0x80
    mov [r14 + r8 + 1], al
    mov eax, edx
    and eax, 0x3F
    or eax, 0x80
    mov [r14 + r8 + 2], al
    add r8, 3
    jmp .loop

.esc_lit:
    movzx eax, byte [r12 + rbx]
.emit1:
    cmp r8, r15
    jae .inc_in
    mov [r14 + r8], al
    inc r8
.inc_in:
    inc rbx
    jmp .loop

.done:
    mov rax, r8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: css_class_list_contains(rdi=cls_attr, rsi=cls_len, rdx=needle, rcx=nlen) -> eax=1/0
; Case-sensitive whitespace-separated token membership test.
; ============================================================================
css_class_list_contains:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    test r15, r15
    jz .no
    xor rbx, rbx
.loop:
    cmp rbx, r13
    jae .no
    cmp byte [r12 + rbx], ' '
    jbe .inc
    mov r8, rbx
.scan:
    cmp rbx, r13
    jae .cmp
    cmp byte [r12 + rbx], ' '
    jbe .cmp
    inc rbx
    jmp .scan
.cmp:
    mov r9, rbx
    sub r9, r8
    cmp r9, r15
    jne .loop
    lea rdi, [r12 + r8]
    mov rsi, r9
    mov rdx, r14
    mov rcx, r15
    call str_eq
    test eax, eax
    jnz .yes
    jmp .loop
.inc:
    inc rbx
    jmp .loop
.yes:
    mov eax, 1
    jmp .ret
.no:
    xor eax, eax
.ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: css_calc_specificity(rdi=sel_ptr, rsi=sel_len) -> eax = (id<<16)|(cls<<8)|tag, or -1 invalid
; Full CSS4 selector validator & specificity calculator:
;  - Supports tag, *, #id (with \ escapes), .class (with \ escapes),
;    [attr]/[attr=v]/[attr~=v]/[attr|=v]/[attr^=v]/[attr$=v]/[attr*=v] (+ i/s flag),
;    :is() (max), :where() (0), :not() (max), :has() (max), :nth-child(), all modern pseudos.
;  - Preserves 100% Acid2 strict rejections: leading '\' (e.g. \.parser), ';', '{', '}',
;    invalid [class=second two], [class="one" "two"]!
; ============================================================================
css_calc_specificity:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32                 ; [rsp+0]=id_cnt, [rsp+4]=cls_cnt, [rsp+8]=tag_cnt, [rsp+12]=expect_tag
    mov r12, rdi
    mov r13, rsi
    mov dword [rsp + 0], 0
    mov dword [rsp + 4], 0
    mov dword [rsp + 8], 0
    mov dword [rsp + 12], 1
    xor rbx, rbx                ; i = 0
    test r13, r13
    jz .reject

.loop:
    cmp rbx, r13
    jae .pack
    movzx eax, byte [r12 + rbx]
    cmp al, ';'
    je .reject
    cmp al, '{'
    je .reject
    cmp al, '}'
    je .reject
    cmp al, '['
    je .attr_sel
    cmp al, ':'
    je .pseudo_sel
    cmp al, '#'
    je .id_sel
    cmp al, '.'
    je .cls_sel
    cmp al, ' '
    jbe .sep
    cmp al, '>'
    je .sep
    cmp al, '+'
    je .sep
    cmp al, '~'
    je .sep
    cmp al, '*'
    je .star
    cmp al, '\'
    je .reject                  ; Acid2: leading \.parser (tag starting with '\') rejected!
    ; Tag name
    cmp dword [rsp + 12], 0
    je .next
    inc dword [rsp + 8]
    mov dword [rsp + 12], 0
    jmp .next

.star:
    mov dword [rsp + 12], 0
    jmp .next
.sep:
    mov dword [rsp + 12], 1
.next:
    inc rbx
    jmp .loop

.id_sel:
    inc rbx
    cmp rbx, r13
    jae .reject
    inc dword [rsp + 0]
    mov dword [rsp + 12], 0
    jmp .scan_ident
.cls_sel:
    inc rbx
    cmp rbx, r13
    jae .reject
    inc dword [rsp + 4]
    mov dword [rsp + 12], 0
.scan_ident:
    ; Scan class/id identifier allowing CSS backslash escapes (\:, \/, \[, \], \32 )!
    mov r8, rbx
.si_loop:
    cmp rbx, r13
    jae .si_done
    movzx eax, byte [r12 + rbx]
    cmp al, '\'
    jne .si_delim
    lea rax, [rbx + 1]
    cmp rax, r13
    jae .reject
    mov rdi, r12
    mov rsi, r13
    mov rdx, rbx
    call _css_skip_esc
    mov rbx, rax
    jmp .si_loop
.si_delim:
    cmp al, ' '
    jbe .si_done
    cmp al, '.'
    je .si_done
    cmp al, '#'
    je .si_done
    cmp al, '['
    je .si_done
    cmp al, ':'
    je .si_done
    cmp al, '>'
    je .si_done
    cmp al, '+'
    je .si_done
    cmp al, '~'
    je .si_done
    cmp al, ';'
    je .reject
    cmp al, '{'
    je .reject
    cmp al, '}'
    je .reject
    inc rbx
    jmp .si_loop
.si_done:
    cmp rbx, r8
    je .reject
    jmp .loop

.attr_sel:
    inc rbx                     ; skip '['
    inc dword [rsp + 4]
    mov dword [rsp + 12], 0
.as_ws1:
    cmp rbx, r13
    jae .reject
    cmp byte [r12 + rbx], ' '
    ja .as_name
    inc rbx
    jmp .as_ws1
.as_name:
    mov r8, rbx
.as_nscan:
    cmp rbx, r13
    jae .reject
    movzx eax, byte [r12 + rbx]
    cmp al, ']'
    je .as_close
    cmp al, '='
    je .as_op
    cmp al, '~'
    je .as_op2
    cmp al, '|'
    je .as_op2
    cmp al, '^'
    je .as_op2
    cmp al, '$'
    je .as_op2
    cmp al, '*'
    je .as_op2
    cmp al, ' '
    jbe .as_ws2
    inc rbx
    jmp .as_nscan
.as_ws2:
    cmp rbx, r13
    jae .reject
    movzx eax, byte [r12 + rbx]
    cmp al, ']'
    je .as_close
    cmp al, '='
    je .as_op
    cmp al, '~'
    je .as_op2
    cmp al, '|'
    je .as_op2
    cmp al, '^'
    je .as_op2
    cmp al, '$'
    je .as_op2
    cmp al, '*'
    je .as_op2
    cmp al, ' '
    ja .reject
    inc rbx
    jmp .as_ws2
.as_op2:
    cmp rbx, r8
    je .reject
    inc rbx
    cmp rbx, r13
    jae .reject
    cmp byte [r12 + rbx], '='
    jne .reject
.as_op:
    cmp rbx, r8
    je .reject
    inc rbx                     ; past '='
.as_vws:
    cmp rbx, r13
    jae .reject
    cmp byte [r12 + rbx], ' '
    ja .as_val
    inc rbx
    jmp .as_vws
.as_val:
    movzx eax, byte [r12 + rbx]
    cmp al, '"'
    je .as_q
    cmp al, "'"
    je .as_q
.as_unq:
    cmp rbx, r13
    jae .reject
    movzx eax, byte [r12 + rbx]
    cmp al, ']'
    je .as_close
    cmp al, ' '
    jbe .as_tail
    cmp al, '"'
    je .reject
    cmp al, "'"
    je .reject
    cmp al, '\'
    jne .as_uinc
    inc rbx
    cmp rbx, r13
    jae .reject
.as_uinc:
    inc rbx
    jmp .as_unq
.as_q:
    mov cl, al
    inc rbx
.as_ql:
    cmp rbx, r13
    jae .reject
    movzx eax, byte [r12 + rbx]
    cmp al, cl
    je .as_qend
    cmp al, '\'
    jne .as_qinc
    inc rbx
    cmp rbx, r13
    jae .reject
.as_qinc:
    inc rbx
    jmp .as_ql
.as_qend:
    inc rbx
.as_tail:
    ; Allow only whitespace + optional single 'i'/'I'/'s'/'S' flag + ']'
    ; Strictly rejects Acid2 [class=second two] and [class="one" "two"]!
.as_tws:
    cmp rbx, r13
    jae .reject
    movzx eax, byte [r12 + rbx]
    cmp al, ']'
    je .as_close
    cmp al, ' '
    jbe .as_tinc
    cmp al, 'i'
    je .as_flag
    cmp al, 'I'
    je .as_flag
    cmp al, 's'
    je .as_flag
    cmp al, 'S'
    je .as_flag
    jmp .reject
.as_flag:
    inc rbx
.as_fws:
    cmp rbx, r13
    jae .reject
    movzx eax, byte [r12 + rbx]
    cmp al, ']'
    je .as_close
    cmp al, ' '
    ja .reject
    inc rbx
    jmp .as_fws
.as_tinc:
    inc rbx
    jmp .as_tws
.as_close:
    inc rbx
    jmp .loop

.pseudo_sel:
    inc rbx
    mov dword [rsp + 12], 0
    ; Double colon "::" (pseudo-element like ::placeholder) -> tag specificity +1 (won't match statically)
    xor r14d, r14d              ; is_dbl = 0
    cmp rbx, r13
    jae .reject
    cmp byte [r12 + rbx], ':'
    jne .ps_name
    mov r14d, 1
    inc rbx
.ps_name:
    mov r8, rbx
.ps_scan:
    cmp rbx, r13
    jae .ps_end
    movzx eax, byte [r12 + rbx]
    cmp al, '('
    je .ps_fn
    cmp al, ' '
    jbe .ps_end
    cmp al, '.'
    je .ps_end
    cmp al, '#'
    je .ps_end
    cmp al, '['
    je .ps_end
    cmp al, ':'
    je .ps_end
    cmp al, '>'
    je .ps_end
    cmp al, '+'
    je .ps_end
    cmp al, '~'
    je .ps_end
    cmp al, ';'
    je .reject
    inc rbx
    jmp .ps_scan

.ps_end:
    cmp rbx, r8
    je .reject
    test r14d, r14d
    jnz .ps_add_tag
    inc dword [rsp + 4]         ; pseudo-class +1 class spec
    jmp .loop
.ps_add_tag:
    inc dword [rsp + 8]         ; pseudo-element +1 tag spec
    jmp .loop

.ps_fn:
    ; Functional pseudo-class name=[r8..rbx), followed by '(' ... ')'
    mov r9, rbx
    sub r9, r8                  ; fname_len
    inc rbx                     ; past '('
    mov r10, rbx                ; arg_start
    mov ecx, 1                  ; paren depth
    xor edx, edx                ; quote char
.pf_bal:
    cmp rbx, r13
    jae .reject                 ; unbalanced '('
    movzx eax, byte [r12 + rbx]
    test edx, edx
    jnz .pf_q
    cmp al, '\'
    jne .pf_ne
    add rbx, 2
    jmp .pf_bal
.pf_ne:
    cmp al, '"'
    je .pf_sq
    cmp al, "'"
    je .pf_sq
    cmp al, '('
    jne .pf_rp
    inc ecx
    jmp .pf_inc
.pf_rp:
    cmp al, ')'
    jne .pf_inc
    dec ecx
    jz .pf_got_rp
    jmp .pf_inc
.pf_sq:
    mov edx, eax
    jmp .pf_inc
.pf_q:
    cmp al, '\'
    jne .pf_qe
    add rbx, 2
    jmp .pf_bal
.pf_qe:
    cmp eax, edx
    jne .pf_inc
    xor edx, edx
.pf_inc:
    inc rbx
    jmp .pf_bal

.pf_got_rp:
    mov r11, rbx
    sub r11, r10                ; arg_len
    inc rbx                     ; past ')'

    ; :where(...) -> 0 specificity!
    push r8
    push r9
    push r10
    push r11
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_where]
    mov ecx, 5
    call str_eq_ci
    pop r11
    pop r10
    pop r9
    pop r8
    test eax, eax
    jnz .loop                   ; adds 0!

    ; :is(...), :not(...), :has(...) -> max specificity of comma-separated selector args!
    push r8
    push r9
    push r10
    push r11
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_is]
    mov ecx, 2
    call str_eq_ci
    pop r11
    pop r10
    pop r9
    pop r8
    test eax, eax
    jnz .pf_max_list

    push r8
    push r9
    push r10
    push r11
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_not]
    mov ecx, 3
    call str_eq_ci
    pop r11
    pop r10
    pop r9
    pop r8
    test eax, eax
    jnz .pf_max_list

    push r8
    push r9
    push r10
    push r11
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_has]
    mov ecx, 3
    call str_eq_ci
    pop r11
    pop r10
    pop r9
    pop r8
    test eax, eax
    jnz .pf_max_list

    ; Other functional pseudo (e.g. :nth-child(...), :lang(...)) -> +1 class spec
    inc dword [rsp + 4]
    jmp .loop

.pf_max_list:
    ; Compute max specificity among comma-separated selectors in [r12+r10 .. +r11)
    cmp dword [rel g_css_sel_depth], 16
    jae .loop
    inc dword [rel g_css_sel_depth]
    push rbx
    mov r14, r10
    lea r15, [r10 + r11]        ; arg_end
    xor ebx, ebx                ; best_spec = 0
.pml_loop:
    cmp r14, r15
    jae .pml_done
    mov r8, r14
    xor ecx, ecx                ; paren/bracket depth
.pml_scan:
    cmp r14, r15
    jae .pml_seg
    movzx eax, byte [r12 + r14]
    cmp al, '\'
    jne .pml_ne
    add r14, 2
    jmp .pml_scan
.pml_ne:
    cmp al, '('
    je .pml_inc_d
    cmp al, '['
    je .pml_inc_d
    cmp al, ')'
    je .pml_dec_d
    cmp al, ']'
    je .pml_dec_d
    test ecx, ecx
    jnz .pml_inc
    cmp al, ','
    je .pml_seg
    jmp .pml_inc
.pml_inc_d:
    inc ecx
    jmp .pml_inc
.pml_dec_d:
    test ecx, ecx
    jz .pml_inc
    dec ecx
.pml_inc:
    inc r14
    jmp .pml_scan
.pml_seg:
    lea rdi, [r12 + r8]
    mov rsi, r14
    sub rsi, r8
    cmp r14, r15
    jae .pml_trim
    inc r14
.pml_trim:
    call trim_ws
    test rdx, rdx
    jz .pml_loop
    ; Strip leading combinator (> / + / ~) for :has(> foo)
    movzx ecx, byte [rax]
    cmp cl, '>'
    je .pml_strip_c
    cmp cl, '+'
    je .pml_strip_c
    cmp cl, '~'
    jne .pml_eval
.pml_strip_c:
    inc rax
    dec rdx
    mov rdi, rax
    mov rsi, rdx
    call trim_ws
    test rdx, rdx
    jz .pml_loop
.pml_eval:
    mov rdi, rax
    mov rsi, rdx
    call css_calc_specificity
    test eax, eax
    js .pml_loop
    cmp eax, ebx
    jbe .pml_loop
    mov ebx, eax
    jmp .pml_loop
.pml_done:
    ; Add best_spec's (id, cls, tag) components into [rsp+8], [rsp+12], [rsp+16] (shifted by push rbx!)
    mov eax, ebx
    shr eax, 16
    and eax, 0xFF
    add [rsp + 8 + 0], eax
    mov eax, ebx
    shr eax, 8
    and eax, 0xFF
    add [rsp + 8 + 4], eax
    mov eax, ebx
    and eax, 0xFF
    add [rsp + 8 + 8], eax
    pop rbx
    dec dword [rel g_css_sel_depth]
    jmp .loop

.pack:
    mov eax, [rsp + 0]          ; id
    cmp eax, 255
    jbe .p_id_ok
    mov eax, 255
.p_id_ok:
    shl eax, 16
    mov ecx, [rsp + 4]          ; cls
    cmp ecx, 255
    jbe .p_cls_ok
    mov ecx, 255
.p_cls_ok:
    shl ecx, 8
    or eax, ecx
    mov ecx, [rsp + 8]          ; tag
    cmp ecx, 255
    jbe .p_tag_ok
    mov ecx, 255
.p_tag_ok:
    or eax, ecx
    jmp .ret

.reject:
    mov eax, -1
.ret:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: _css_compute_rule_filter(rdi=sel_ptr, rsi=sel_len, rdx=rule_ptr)
; Populates RULE_CLS_MASK (64-bit bloom), RULE_TAG_REQ, and RFLAG_REQ_ID from
; the rightmost compound selector (only when (RULE_PSEUDO & 4) == 0!).
; Zero false negatives: only records top-level tag/.class/#id outside () and []!
; ============================================================================
_css_compute_rule_filter:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 264                ; [rsp..255]=unesc_buf[256]
    mov rbx, rdx
    mov qword [rbx + RULE_CLS_MASK], 0
    mov dword [rbx + RULE_TAG_REQ], 0
    test dword [rbx + RULE_PSEUDO], 4
    jnz .done                   ; implied descendant (A :after) -> no rightmost filter

    ; Find rightmost combinator (' ', '>', '+', '~') outside (), [], quotes, escapes
    mov r12, rdi
    mov r13, rsi
    mov r14, -1
    xor rcx, rcx
    xor r8d, r8d                ; bracket/paren depth
    xor r9d, r9d                ; quote
.fsep:
    cmp rcx, r13
    jae .fsep_done
    movzx eax, byte [r12 + rcx]
    test r9d, r9d
    jnz .fs_q
    cmp al, '\'
    jne .fs_ne
    mov rdi, r12
    mov rsi, r13
    mov rdx, rcx
    call _css_skip_esc
    mov rcx, rax
    jmp .fsep
.fs_ne:
    cmp al, '"'
    je .fs_sq
    cmp al, "'"
    je .fs_sq
    cmp al, '('
    je .fs_id
    cmp al, '['
    je .fs_id
    cmp al, ')'
    je .fs_dd
    cmp al, ']'
    je .fs_dd
    test r8d, r8d
    jnz .fs_inc
    cmp al, ' '
    jbe .fs_mk
    cmp al, '>'
    je .fs_mk
    cmp al, '+'
    je .fs_mk
    cmp al, '~'
    je .fs_mk
    jmp .fs_inc
.fs_id:
    inc r8d
    jmp .fs_inc
.fs_dd:
    test r8d, r8d
    jz .fs_inc
    dec r8d
    jmp .fs_inc
.fs_mk:
    mov r14, rcx
    jmp .fs_inc
.fs_sq:
    mov r9d, eax
    jmp .fs_inc
.fs_q:
    cmp al, '\'
    jne .fs_qe
    add rcx, 2
    jmp .fsep
.fs_qe:
    cmp eax, r9d
    jne .fs_inc
    xor r9d, r9d
.fs_inc:
    inc rcx
    jmp .fsep

.fsep_done:
    lea r15, [r14 + 1]          ; compound start (0 if r14 == -1)
    cmp r15, r13
    jae .done

    ; Optional leading tag
    movzx eax, byte [r12 + r15]
    cmp al, '.'
    je .scan_parts
    cmp al, '#'
    je .scan_parts
    cmp al, '['
    je .scan_parts
    cmp al, ':'
    je .scan_parts
    cmp al, '*'
    je .skip_star
    mov r8, r15
.tscan:
    cmp r15, r13
    jae .tend
    movzx eax, byte [r12 + r15]
    cmp al, '.'
    je .tend
    cmp al, '#'
    je .tend
    cmp al, '['
    je .tend
    cmp al, ':'
    je .tend
    inc r15
    jmp .tscan
.tend:
    lea rdi, [r12 + r8]
    mov rsi, r15
    sub rsi, r8
    call dom_tag_from_name
    cmp eax, TAG_NONE
    je .scan_parts
    cmp eax, TAG_UNKNOWN
    je .scan_parts
    mov [rbx + RULE_TAG_REQ], eax
    jmp .scan_parts
.skip_star:
    inc r15

.scan_parts:
    cmp r15, r13
    jae .done
    movzx eax, byte [r12 + r15]
    cmp al, '.'
    je .part_cls
    cmp al, '#'
    je .part_id
    cmp al, '['
    je .skip_br
    cmp al, ':'
    je .skip_ps
    inc r15
    jmp .scan_parts

.part_cls:
    inc r15
    mov r8, r15
.pc_sc:
    cmp r15, r13
    jae .pc_end
    movzx eax, byte [r12 + r15]
    cmp al, '\'
    jne .pc_dl
    mov rdi, r12
    mov rsi, r13
    mov rdx, r15
    call _css_skip_esc
    mov r15, rax
    jmp .pc_sc
.pc_dl:
    cmp al, '.'
    je .pc_end
    cmp al, '#'
    je .pc_end
    cmp al, '['
    je .pc_end
    cmp al, ':'
    je .pc_end
    inc r15
    jmp .pc_sc
.pc_end:
    mov rsi, r15
    cmp rsi, r13
    jbe .pc_len
    mov rsi, r13
.pc_len:
    sub rsi, r8
    jle .scan_parts
    lea rdi, [r12 + r8]
    mov rdx, rsp
    mov ecx, 255
    call css_unescape_ident
    mov rdi, rsp
    mov rsi, rax
    call _css_hash_exact
    mov ecx, eax
    and ecx, 63
    mov rax, 1
    shl rax, cl
    or [rbx + RULE_CLS_MASK], rax
    jmp .scan_parts

.part_id:
    or dword [rbx + RULE_FLAGS], RFLAG_REQ_ID
    inc r15
.pi_sc:
    cmp r15, r13
    jae .scan_parts
    movzx eax, byte [r12 + r15]
    cmp al, '\'
    jne .pi_dl
    mov rdi, r12
    mov rsi, r13
    mov rdx, r15
    call _css_skip_esc
    mov r15, rax
    jmp .pi_sc
.pi_dl:
    cmp al, '.'
    je .scan_parts
    cmp al, '#'
    je .scan_parts
    cmp al, '['
    je .scan_parts
    cmp al, ':'
    je .scan_parts
    inc r15
    jmp .pi_sc

.skip_br:
    inc r15
    xor ecx, ecx
.sb_l:
    cmp r15, r13
    jae .done
    movzx eax, byte [r12 + r15]
    test ecx, ecx
    jnz .sb_q
    cmp al, '"'
    je .sb_sq
    cmp al, "'"
    je .sb_sq
    cmp al, ']'
    je .sb_end
    inc r15
    jmp .sb_l
.sb_sq:
    mov ecx, eax
    inc r15
    jmp .sb_l
.sb_q:
    cmp al, '\'
    jne .sb_qe
    add r15, 2
    jmp .sb_l
.sb_qe:
    cmp eax, ecx
    jne .sb_qi
    xor ecx, ecx
.sb_qi:
    inc r15
    jmp .sb_l
.sb_end:
    inc r15
    jmp .scan_parts

.skip_ps:
    inc r15
    xor ecx, ecx
.sp_l:
    cmp r15, r13
    jae .done
    movzx eax, byte [r12 + r15]
    cmp al, '('
    jne .sp_rp
    inc ecx
    inc r15
    jmp .sp_l
.sp_rp:
    cmp al, ')'
    jne .sp_dl
    test ecx, ecx
    jz .sp_inc
    dec ecx
    inc r15
    jmp .sp_l
.sp_dl:
    test ecx, ecx
    jnz .sp_inc
    cmp al, '.'
    je .scan_parts
    cmp al, '#'
    je .scan_parts
    cmp al, '['
    je .scan_parts
    cmp al, ':'
    je .scan_parts
.sp_inc:
    inc r15
    jmp .sp_l

.done:
    add rsp, 264
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: css_register_rule(rdi=doc, rsi=sel_ptr, rdx=sel_len, rcx=decl_ptr, r8=decl_len)
; Splits comma-separated selector list (respecting (), [], quotes, escapes),
; strips ::before/::after, computes packed (layer<<24)|(id<<16)|(cls<<8)|tag,
; computes fast filter masks, and appends CssRule entries!
; ============================================================================
css_register_rule:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40                 ; [rsp+0]=decl_ptr, [rsp+8]=decl_len, [rsp+16]=has_imp_flag, [rsp+24]=sel_end
    mov rbx, rdi                ; doc
    mov r12, rsi                ; sel_ptr
    mov r13, rdx                ; sel_len
    mov [rsp + 0], rcx          ; decl_ptr
    mov [rsp + 8], r8           ; decl_len
    mov [rsp + 24], rdx

    ; Quick scan decl for '!' (RFLAG_HAS_IMP)
    xor eax, eax
    xor r9, r9
.imp_sc:
    cmp r9, r8
    jae .imp_done
    cmp byte [rcx + r9], '!'
    je .imp_yes
    inc r9
    jmp .imp_sc
.imp_yes:
    mov eax, RFLAG_HAS_IMP
.imp_done:
    mov [rsp + 16], eax

    xor r15, r15                ; pos in sel_ptr
.comma_loop:
    cmp r15, [rsp + 24]
    jae .done
    mov r8, r15
    xor ecx, ecx                ; bracket/paren depth
    xor edx, edx                ; quote char
.find_comma:
    cmp r15, [rsp + 24]
    jae .seg_done
    movzx eax, byte [r12 + r15]
    test edx, edx
    jnz .fc_q
    cmp al, '\'
    jne .fc_ne
    mov rdi, r12
    mov rsi, [rsp + 24]
    mov rdx, r15
    call _css_skip_esc
    mov r15, rax
    jmp .find_comma
.fc_ne:
    cmp al, '"'
    je .fc_sq
    cmp al, "'"
    je .fc_sq
    cmp al, '['
    je .fc_id
    cmp al, '('
    je .fc_id
    cmp al, ']'
    je .fc_dd
    cmp al, ')'
    je .fc_dd
    test ecx, ecx
    jnz .fc_inc
    cmp al, ','
    je .seg_done
    jmp .fc_inc
.fc_id:
    inc ecx
    jmp .fc_inc
.fc_dd:
    test ecx, ecx
    jz .fc_inc
    dec ecx
    jmp .fc_inc
.fc_sq:
    mov edx, eax
    jmp .fc_inc
.fc_q:
    cmp al, '\'
    jne .fc_qe
    add r15, 2
    jmp .find_comma
.fc_qe:
    cmp eax, edx
    jne .fc_inc
    xor edx, edx
.fc_inc:
    inc r15
    jmp .find_comma

.seg_done:
    mov r9, r15
    cmp r9, [rsp + 24]
    jbe .sd_len
    mov r9, [rsp + 24]
.sd_len:
    lea rdi, [r12 + r8]
    mov rsi, r9
    sub rsi, r8
    cmp r15, [rsp + 24]
    jae .no_cinc
    inc r15
.no_cinc:
    call trim_ws
    test rdx, rdx
    jz .comma_loop
    push rax
    mov rdi, rax
    mov rsi, rdx
    call css_strip_pseudo
    pop rcx                     ; sel_ptr
    test rdx, rdx
    jz .comma_loop
    test eax, eax
    jz .no_pdesc
    cmp byte [rcx + rdx - 1], ' '
    ja .no_pdesc
    or eax, 4
.no_pdesc:
    push rax
    mov rdi, rcx
    mov rsi, rdx
    call trim_ws
    mov rcx, rax
    pop rax
    test rdx, rdx
    jz .comma_loop
    push rax                    ; pseudo
    push rcx                    ; sel_ptr
    push rdx                    ; sel_len
    mov rdi, rcx
    mov rsi, rdx
    call css_calc_specificity
    pop rdx
    pop rcx
    pop r11                     ; pseudo
    test eax, eax
    js .comma_loop

    ; Pack layer priority in top byte: (g_cur_layer << 24) | spec
    mov r9d, [rel g_cur_layer]
    test r9d, r9d
    jnz .lyr_ok
    mov r9d, CSS_LAYER_UNLAYERED
.lyr_ok:
    shl r9d, 24
    or eax, r9d

    mov r8d, [rbx + DOC_CSS_RULE_COUNT]
    cmp r8d, [rbx + DOC_CSS_RULE_CAP]
    jae .comma_loop
    mov r9, [rbx + DOC_CSS_RULES_PTR]
    imul r10, r8, RULE_SIZE
    add r9, r10
    mov [r9 + RULE_SEL_PTR], rcx
    mov [r9 + RULE_SEL_LEN], edx
    mov [r9 + RULE_SPEC], eax
    mov rax, [rsp + 0]
    mov [r9 + RULE_DECL_PTR], rax
    mov eax, [rsp + 8]
    mov [r9 + RULE_DECL_LEN], eax
    mov [r9 + RULE_ORDER], r8d
    mov [r9 + RULE_PSEUDO], r11d
    mov eax, [rsp + 16]
    mov [r9 + RULE_FLAGS], eax
    inc r8d
    mov [rbx + DOC_CSS_RULE_COUNT], r8d

    ; Compute fast filter (RULE_CLS_MASK, RULE_TAG_REQ, RFLAG_REQ_ID)
    mov rdi, rcx
    mov rsi, rdx
    mov rdx, r9
    call _css_compute_rule_filter
    jmp .comma_loop

.done:
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: _css_resolve_nested_sel(rdi=doc, rsi=par_ptr, rdx=par_len,
;                                   rcx=child_ptr, r8=child_len, r9=out_len_ptr) -> rax=new_ptr
; Resolves single parent P and single child C into DOC_ARENA:
;  - If C contains '&', replaces every '&' with P (e.g. "&.active" -> ".card.active")
;  - Otherwise emits "P C" (e.g. ".nav" + "> li" -> ".nav > li")
; ============================================================================
_css_resolve_nested_sel:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24                 ; [rsp+0]=doc, [rsp+8]=out_len_ptr, [rsp+16]=amp_cnt
    mov [rsp + 0], rdi
    mov [rsp + 8], r9
    mov r12, rsi                ; par_ptr
    mov r13, rdx                ; par_len
    mov r14, rcx                ; child_ptr
    mov r15, r8                 ; child_len

    ; Count '&' in child
    xor ebx, ebx
    xor ecx, ecx
.cnt_amp:
    cmp rcx, r15
    jae .cnt_done
    cmp byte [r14 + rcx], '&'
    jne .ca_inc
    inc ebx
.ca_inc:
    inc rcx
    jmp .cnt_amp
.cnt_done:
    mov [rsp + 16], ebx
    ; Compute output length
    test ebx, ebx
    jz .no_amp_len
    imul rax, rbx, 1
    imul rax, r13
    add rax, r15
    sub rax, rbx
    jmp .alloc_buf
.no_amp_len:
    lea rax, [r13 + r15 + 1]
.alloc_buf:
    cmp rax, 1024
    ja .fail
    test rax, rax
    jz .fail
    push rax                    ; save out_len
    mov rdi, [rsp + 8]          ; doc
    add rdi, DOC_ARENA
    lea rsi, [rax + 1]
    call arena_alloc_unaligned
    pop rdx                     ; out_len
    test rax, rax
    jz .fail
    mov rbx, rax                ; dst
    mov r9, [rsp + 8]
    mov [r9], rdx

    cmp dword [rsp + 16], 0
    je .build_desc

    ; Replace every '&' in child with par
    xor r8, r8                  ; out_pos
    xor r9, r9                  ; in_pos
.rep_loop:
    cmp r9, r15
    jae .finish
    movzx eax, byte [r14 + r9]
    cmp al, '&'
    jne .rep_ch
    push r8
    push r9
    lea rdi, [rbx + r8]
    mov rsi, r12
    mov rdx, r13
    call mem_copy
    pop r9
    pop r8
    add r8, r13
    inc r9
    jmp .rep_loop
.rep_ch:
    mov [rbx + r8], al
    inc r8
    inc r9
    jmp .rep_loop

.build_desc:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call mem_copy
    mov byte [rbx + r13], ' '
    lea rdi, [rbx + r13 + 1]
    mov rsi, r14
    mov rdx, r15
    call mem_copy
    lea r8, [r13 + r15 + 1]

.finish:
    mov byte [rbx + r8], 0
    mov rax, rbx
    jmp .ret
.fail:
    xor eax, eax
.ret:
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: css_process_nested(rdi=doc, rsi=par_sel, rdx=par_len, rcx=body, r8=body_len)
; Scans a rule body for nested selector blocks (&:hover {}, & .child {}, > li {})
; and nested @media/@supports/@layer blocks, resolving and registering them!
; Depth-capped at 16 for fuzz safety.
; ============================================================================
css_process_nested:
    cmp dword [rel g_css_nest_depth], 16
    jae .ret_cap
    inc dword [rel g_css_nest_depth]
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 56                 ; [rsp+0]=doc, [rsp+8]=par_sel, [rsp+16]=par_len,
                                ; [rsp+24]=stmt_start, [rsp+32]=sub_hdr_end,
                                ; [rsp+40]=sub_body_start, [rsp+48]=sub_body_len
    mov [rsp + 0], rdi
    mov [rsp + 8], rsi
    mov [rsp + 16], rdx
    mov r12, rcx                ; body
    mov r13, r8                 ; body_len
    xor r14, r14                ; pos = 0
    mov qword [rsp + 24], 0     ; stmt_start = 0

.scan:
    cmp r14, r13
    jae .done
    movzx eax, byte [r12 + r14]
    cmp al, '\'
    jne .sc_ne
    add r14, 2
    jmp .scan
.sc_ne:
    cmp al, '"'
    je .skip_q
    cmp al, "'"
    je .skip_q
    cmp al, '/'
    jne .sc_nc
    lea rcx, [r14 + 1]
    cmp rcx, r13
    jae .sc_nc
    cmp byte [r12 + rcx], '*'
    jne .sc_nc
    add r14, 2
.sc_cmt:
    lea rcx, [r14 + 1]
    cmp rcx, r13
    jae .done
    cmp byte [r12 + r14], '*'
    jne .scc_i
    cmp byte [r12 + rcx], '/'
    jne .scc_i
    add r14, 2
    jmp .scan
.scc_i:
    inc r14
    jmp .sc_cmt
.sc_nc:
    cmp al, ';'
    je .reset_stmt
    cmp al, '{'
    je .found_nested
    inc r14
    jmp .scan

.skip_q:
    mov dl, al
    inc r14
.sq_l:
    cmp r14, r13
    jae .done
    movzx eax, byte [r12 + r14]
    cmp al, '\'
    jne .sq_e
    add r14, 2
    jmp .sq_l
.sq_e:
    inc r14
    cmp al, dl
    jne .sq_l
    jmp .scan

.reset_stmt:
    inc r14
    mov [rsp + 24], r14
    jmp .scan

.found_nested:
    mov [rsp + 32], r14         ; sub_hdr_end
    inc r14
    mov [rsp + 40], r14         ; sub_body_start
    mov ecx, 1
    xor edx, edx
.bal_rb:
    cmp r14, r13
    jae .got_sub
    movzx eax, byte [r12 + r14]
    test edx, edx
    jnz .br_q
    cmp al, '\'
    jne .br_ne
    add r14, 2
    jmp .bal_rb
.br_ne:
    cmp al, '"'
    je .br_sq
    cmp al, "'"
    je .br_sq
    cmp al, '{'
    jne .br_rb
    inc ecx
    inc r14
    jmp .bal_rb
.br_rb:
    cmp al, '}'
    jne .br_inc
    dec ecx
    jz .got_sub
    inc r14
    jmp .bal_rb
.br_sq:
    mov edx, eax
.br_inc:
    inc r14
    jmp .bal_rb
.br_q:
    cmp al, '\'
    jne .br_qe
    add r14, 2
    jmp .bal_rb
.br_qe:
    cmp eax, edx
    jne .br_inc
    xor edx, edx
    inc r14
    jmp .bal_rb

.got_sub:
    mov rax, r14
    sub rax, [rsp + 40]
    mov [rsp + 48], rax         ; sub_body_len
    cmp r14, r13
    jae .proc_sub
    inc r14                     ; past '}'

.proc_sub:
    ; Trim sub_hdr [stmt_start .. sub_hdr_end)
    mov rax, [rsp + 24]
    lea rdi, [r12 + rax]
    mov rsi, [rsp + 32]
    sub rsi, rax
    mov [rsp + 24], r14         ; next stmt starts after '}'
    call trim_ws
    mov rbx, rax                ; hdr_ptr
    mov r15, rdx                ; hdr_len
    test r15, r15
    jz .scan

    ; Check nested @media / @supports / @container / @scope / @layer
    cmp byte [rbx], '@'
    jne .nested_sel
    cmp r15, 6
    jb .scan
    mov rdi, rbx
    lea rsi, [rel cv_at_media]
    mov edx, 6
    call str_casecmp
    test rax, rax
    jnz .chk_nat_sup
    lea rdi, [rbx + 6]
    lea rsi, [r15 - 6]
    call css_eval_media
    test eax, eax
    jz .scan
    jmp .emit_nat_body
.chk_nat_sup:
    cmp r15, 9
    jb .chk_nat_lyr
    mov rdi, rbx
    lea rsi, [rel cv_at_supports]
    mov edx, 9
    call str_casecmp
    test rax, rax
    jnz .chk_nat_lyr
    lea rdi, [rbx + 9]
    lea rsi, [r15 - 9]
    call css_eval_supports
    test eax, eax
    jz .scan
    jmp .emit_nat_body
.chk_nat_lyr:
    mov rdi, rbx
    lea rsi, [rel cv_at_container]
    mov edx, 10
    call str_casecmp
    test rax, rax
    jz .emit_nat_body
    jmp .scan

.emit_nat_body:
    ; Register parent selector with sub_body, AND check for deeper nested blocks!
    mov rax, [rsp + 40]
    lea rcx, [r12 + rax]
    mov r8, [rsp + 48]
    mov rdi, [rsp + 0]
    mov rsi, [rsp + 8]
    mov rdx, [rsp + 16]
    call css_register_rule
    mov rax, [rsp + 40]
    lea rcx, [r12 + rax]
    mov r8, [rsp + 48]
    mov rdi, [rsp + 0]
    mov rsi, [rsp + 8]
    mov rdx, [rsp + 16]
    call css_process_nested
    jmp .scan

.nested_sel:
    ; For each comma-separated P in parent_sel and C in hdr_ptr, resolve & register!
    ; Split C by top-level ','
    xor r8, r8                  ; c_pos
.c_loop:
    cmp r8, r15
    jae .scan
    mov r9, r8                  ; c_start
    xor ecx, ecx
.c_fcm:
    cmp r8, r15
    jae .c_got
    movzx eax, byte [rbx + r8]
    cmp al, '('
    je .c_id
    cmp al, '['
    je .c_id
    cmp al, ')'
    je .c_dd
    cmp al, ']'
    je .c_dd
    test ecx, ecx
    jnz .c_inc
    cmp al, ','
    je .c_got
    jmp .c_inc
.c_id:
    inc ecx
    jmp .c_inc
.c_dd:
    test ecx, ecx
    jz .c_inc
    dec ecx
.c_inc:
    inc r8
    jmp .c_fcm
.c_got:
    lea rdi, [rbx + r9]
    mov rsi, r8
    sub rsi, r9
    cmp r8, r15
    jae .c_noinc
    inc r8
.c_noinc:
    push r8
    call trim_ws
    test rdx, rdx
    jz .c_next
    ; Resolve against each comma-separated P in [rsp+8+8 .. +16]
    mov r10, rax                ; C_ptr
    mov r11, rdx                ; C_len
    push r10
    push r11
    mov rdi, [rsp + 24 + 8]     ; par_sel
    mov rsi, [rsp + 24 + 16]    ; par_len
    xor r8, r8                  ; p_pos
.p_loop:
    cmp r8, rsi
    jae .p_done
    mov r9, r8
    xor ecx, ecx
.p_fcm:
    cmp r8, rsi
    jae .p_got
    movzx eax, byte [rdi + r8]
    cmp al, '('
    je .p_id
    cmp al, '['
    je .p_id
    cmp al, ')'
    je .p_dd
    cmp al, ']'
    je .p_dd
    test ecx, ecx
    jnz .p_inc
    cmp al, ','
    je .p_got
    jmp .p_inc
.p_id:
    inc ecx
    jmp .p_inc
.p_dd:
    test ecx, ecx
    jz .p_inc
    dec ecx
.p_inc:
    inc r8
    jmp .p_fcm
.p_got:
    push rdi
    push rsi
    push r8
    lea rdi, [rdi + r9]
    mov rsi, r8
    sub rsi, r9
    call trim_ws
    test rdx, rdx
    jz .p_next
    ; Call _css_resolve_nested_sel(doc, P, P_len, C, C_len, &new_len)
    sub rsp, 16
    mov rdi, [rsp + 16 + 24 + 24 + 0]   ; doc
    mov rsi, rax                ; P
    ; rdx = P_len
    mov rcx, [rsp + 16 + 24 + 8]        ; C_ptr
    mov r8, [rsp + 16 + 24 + 0]         ; C_len
    mov r9, rsp                 ; &new_len
    call _css_resolve_nested_sel
    mov rdx, [rsp]              ; new_len
    add rsp, 16
    test rax, rax
    jz .p_next
    ; Register resolved rule AND recurse for deeper nesting!
    push rax
    push rdx
    mov rdi, [rsp + 16 + 24 + 24 + 0]   ; doc
    mov rsi, rax
    ; rdx = new_len
    mov r10, [rsp + 16 + 24 + 24 + 40]  ; sub_body_start
    lea rcx, [r12 + r10]
    mov r8, [rsp + 16 + 24 + 24 + 48]   ; sub_body_len
    call css_register_rule
    pop rdx
    pop rsi
    mov rdi, [rsp + 24 + 24 + 0]        ; doc
    mov r10, [rsp + 24 + 24 + 40]       ; sub_body_start
    lea rcx, [r12 + r10]
    mov r8, [rsp + 24 + 24 + 48]        ; sub_body_len
    call css_process_nested
.p_next:
    pop r8
    pop rsi
    pop rdi
    cmp r8, rsi
    jae .p_done
    inc r8
    jmp .p_loop
.p_done:
    pop r11
    pop r10
.c_next:
    pop r8
    jmp .c_loop

.done:
    add rsp, 56
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    dec dword [rel g_css_nest_depth]
.ret_cap:
    ret

; ============================================================================
; Internal: css_parse_stylesheet(rdi=doc, rsi=css_ptr, rdx=css_len)
; Full CSS4 stylesheet parser:
;  - @layer (statement order & block unwrapping), @supports, @container, @scope,
;    @media, @import, @font-face, @keyframes, CSS Nesting (&)
;  - Preserves 100% Acid2 forward-compatible recovery (comments, \}, stray ';')!
; ============================================================================
css_parse_stylesheet:
    cmp dword [rel g_css_parse_depth], 32
    jae .depth_ret
    inc dword [rel g_css_parse_depth]
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40                 ; [rsp+0]=sel_start, [rsp+8]=sel_end, [rsp+16]=decl_ptr,
                                ; [rsp+24]=decl_len, [rsp+32]=has_inner_brace
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    xor r14, r14
    test r12, r12
    jz .done
    test r13, r13
    jle .done

.top_loop:
    cmp r14, r13
    jae .done
    movzx eax, byte [r12 + r14]
    cmp al, ' '
    jbe .t_inc
    cmp al, '/'
    jne .chk_at
    lea rcx, [r14 + 1]
    cmp rcx, r13
    jae .chk_at
    cmp byte [r12 + rcx], '*'
    jne .chk_at
    add r14, 2
.t_cmt:
    lea rcx, [r14 + 1]
    cmp rcx, r13
    jae .done
    cmp byte [r12 + r14], '*'
    jne .t_cmt_inc
    cmp byte [r12 + rcx], '/'
    jne .t_cmt_inc
    add r14, 2
    jmp .top_loop
.t_cmt_inc:
    inc r14
    jmp .t_cmt

.t_inc:
    inc r14
    jmp .top_loop

.chk_at:
    cmp al, '@'
    jne .read_rule
    mov r15, r14                ; at_start
    xor edx, edx                ; quote char
.at_scan:
    cmp r14, r13
    jae .done
    movzx eax, byte [r12 + r14]
    test edx, edx
    jnz .at_q
    cmp al, '"'
    je .at_sq
    cmp al, "'"
    je .at_sq
    cmp al, '/'
    jne .at_nc
    lea rcx, [r14 + 1]
    cmp rcx, r13
    jae .at_nc
    cmp byte [r12 + rcx], '*'
    jne .at_nc
    add r14, 2
.at_cmt:
    lea rcx, [r14 + 1]
    cmp rcx, r13
    jae .done
    cmp byte [r12 + r14], '*'
    jne .atc_i
    cmp byte [r12 + rcx], '/'
    jne .atc_i
    add r14, 2
    jmp .at_scan
.atc_i:
    inc r14
    jmp .at_cmt
.at_nc:
    inc r14
    cmp al, ';'
    je .at_stmt
    cmp al, '{'
    je .at_block
    jmp .at_scan
.at_sq:
    mov edx, eax
    inc r14
    jmp .at_scan
.at_q:
    cmp al, '\'
    jne .at_qe
    add r14, 2
    jmp .at_scan
.at_qe:
    cmp eax, edx
    jne .at_qi
    xor edx, edx
.at_qi:
    inc r14
    jmp .at_scan

; --- Statement-form at-rule (@layer a, b, c; or @import url(...);) ---
.at_stmt:
    lea r8, [r14 - 1]
    sub r8, r15                 ; stmt_len
    cmp r8, 7
    jb .top_loop
    ; Check @layer statement
    push r8
    lea rdi, [r12 + r15]
    lea rsi, [rel cv_at_layer]
    mov edx, 6
    call str_casecmp
    pop r8
    test rax, rax
    jnz .chk_at_import
    ; Split [r15+6 .. r15+r8) by ',' and register each layer name in order!
    lea r9, [r15 + 6]
    lea r10, [r15 + r8]
.ls_loop:
    cmp r9, r10
    jae .top_loop
    mov r11, r9
.ls_cm:
    cmp r9, r10
    jae .ls_reg
    cmp byte [r12 + r9], ','
    je .ls_reg
    inc r9
    jmp .ls_cm
.ls_reg:
    push r9
    push r10
    lea rdi, [r12 + r11]
    mov rsi, r9
    sub rsi, r11
    call css_layer_find_or_add
    pop r10
    pop r9
    cmp r9, r10
    jae .top_loop
    inc r9
    jmp .ls_loop

.chk_at_import:
    cmp r8, 8
    jb .top_loop
    push r8
    lea rdi, [r12 + r15]
    lea rsi, [rel cv_at_import]
    mov edx, 7
    call str_casecmp
    pop r8
    test rax, rax
    jnz .top_loop
    ; Extract URL from @import url("...") [media-query] or @import "..." [media-query]
    push rbx                    ; preserve rbx = DomDoc* across @import parsing!
    lea rdi, [r12 + r15 + 7]
    lea rsi, [r8 - 7]
    call trim_ws
    mov r9, rax
    mov r10, rdx
    cmp r10, 3
    jb .imp_pop_top
    xor rbx, rbx                ; media_ptr = 0
    xor r11, r11                ; media_len = 0
    ; Check url(
    cmp r10, 6
    jb .imp_quote
    push r9
    push r10
    mov rdi, r9
    lea rsi, [rel cv_url_lp]
    mov edx, 4
    call str_casecmp
    pop r10
    pop r9
    test rax, rax
    jnz .imp_quote
    add r9, 4
    sub r10, 4
    xor rcx, rcx
.imp_rp:
    cmp rcx, r10
    jae .imp_pop_top
    cmp byte [r9 + rcx], ')'
    je .imp_got_u
    inc rcx
    jmp .imp_rp
.imp_got_u:
    ; Trailing media query sits at [r9 + rcx + 1 .. r9 + r10)
    lea rbx, [r9 + rcx + 1]
    mov r11, r10
    sub r11, rcx
    dec r11
    mov rdi, r9
    mov rsi, rcx
    call trim_ws
    mov r9, rax
    mov r10, rdx
    cmp r10, 2
    jb .imp_chk_media
    mov al, [r9]
    cmp al, '"'
    je .imp_strip
    cmp al, "'"
    jne .imp_chk_media
.imp_strip:
    cmp [r9 + r10 - 1], al
    jne .imp_chk_media
    inc r9
    sub r10, 2
    jmp .imp_chk_media
.imp_quote:
    mov al, [r9]
    cmp al, '"'
    je .iq_go
    cmp al, "'"
    jne .imp_pop_top
.iq_go:
    inc r9
    dec r10
    xor rcx, rcx
.iq_end:
    cmp rcx, r10
    jae .imp_pop_top
    cmp [r9 + rcx], al
    je .iq_found
    inc rcx
    jmp .iq_end
.iq_found:
    lea rbx, [r9 + rcx + 1]
    mov r11, r10
    sub r11, rcx
    dec r11
    mov r10, rcx
.imp_chk_media:
    test rbx, rbx
    jz .imp_store
    test r11, r11
    jle .imp_store
    push r9
    push r10
    mov rdi, rbx
    mov rsi, r11
    call trim_ws
    mov rdi, rax
    mov rsi, rdx
    test rsi, rsi
    jz .imp_m_ok
    call css_eval_media
    test eax, eax
    jnz .imp_m_ok
    pop r10
    pop r9
    pop rbx
    jmp .top_loop
.imp_m_ok:
    pop r10
    pop r9
.imp_store:
    mov rdi, r9
    mov rsi, r10
    call css_add_import_url
.imp_pop_top:
    pop rbx
    jmp .top_loop

; --- Block-form at-rule (@media, @layer, @supports, @container, @scope, @font-face, @keyframes) ---
.at_block:
    lea r8, [r14 - 1]           ; hdr_end
    mov r9, r14                 ; body_start
    mov ecx, 1
    xor edx, edx
.at_bloop:
    cmp r14, r13
    jae .at_body_eof
    movzx eax, byte [r12 + r14]
    test edx, edx
    jnz .ab_q
    cmp al, '\'
    jne .ab_ne
    add r14, 2
    jmp .at_bloop
.ab_ne:
    cmp al, '"'
    je .ab_sq
    cmp al, "'"
    je .ab_sq
    cmp al, '/'
    jne .ab_nc
    lea r10, [r14 + 1]
    cmp r10, r13
    jae .ab_nc
    cmp byte [r12 + r10], '*'
    jne .ab_nc
    add r14, 2
.ab_cmt:
    lea r10, [r14 + 1]
    cmp r10, r13
    jae .at_body_eof
    cmp byte [r12 + r14], '*'
    jne .abc_i
    cmp byte [r12 + r10], '/'
    jne .abc_i
    add r14, 2
    jmp .at_bloop
.abc_i:
    inc r14
    jmp .ab_cmt
.ab_nc:
    inc r14
    cmp al, '{'
    jne .ab_rb
    inc ecx
    jmp .at_bloop
.ab_rb:
    cmp al, '}'
    jne .at_bloop
    dec ecx
    jnz .at_bloop
    lea r10, [r14 - 1]
    jmp .at_body_ready
.ab_sq:
    mov edx, eax
    inc r14
    jmp .at_bloop
.ab_q:
    cmp al, '\'
    jne .ab_qe
    add r14, 2
    jmp .at_bloop
.ab_qe:
    cmp eax, edx
    jne .ab_qi
    xor edx, edx
.ab_qi:
    inc r14
    jmp .at_bloop
.at_body_eof:
    mov r10, r14
.at_body_ready:
    mov r11, r8
    sub r11, r15                ; hdr_len

    ; @media
    cmp r11, 6
    jb .top_loop
    push r8
    push r9
    push r10
    push r11
    lea rdi, [r12 + r15]
    lea rsi, [rel cv_at_media]
    mov edx, 6
    call str_casecmp
    pop r11
    pop r10
    pop r9
    pop r8
    test rax, rax
    jnz .chk_at_layer_blk
    push r9
    push r10
    lea rdi, [r12 + r15 + 6]
    lea rsi, [r11 - 6]
    call css_eval_media
    pop r10
    pop r9
    test eax, eax
    jz .top_loop
    cmp r10, r9
    jbe .top_loop
    mov rdi, rbx
    lea rsi, [r12 + r9]
    mov rdx, r10
    sub rdx, r9
    call css_parse_stylesheet
    jmp .top_loop

.chk_at_layer_blk:
    ; @layer [name] { ... }
    push r9
    push r10
    push r11
    lea rdi, [r12 + r15]
    lea rsi, [rel cv_at_layer]
    mov edx, 6
    call str_casecmp
    pop r11
    pop r10
    pop r9
    test rax, rax
    jnz .chk_at_supports_blk
    cmp r10, r9
    jbe .top_loop
    push r9
    push r10
    lea rdi, [r12 + r15 + 6]
    lea rsi, [r11 - 6]
    call css_layer_find_or_add
    pop r10
    pop r9
    mov ecx, [rel g_cur_layer]
    push rcx
    mov [rel g_cur_layer], eax
    mov rdi, rbx
    lea rsi, [r12 + r9]
    mov rdx, r10
    sub rdx, r9
    call css_parse_stylesheet
    pop rcx
    mov [rel g_cur_layer], ecx
    jmp .top_loop

.chk_at_supports_blk:
    cmp r11, 9
    jb .chk_at_scope_blk
    push r9
    push r10
    push r11
    lea rdi, [r12 + r15]
    lea rsi, [rel cv_at_supports]
    mov edx, 9
    call str_casecmp
    pop r11
    pop r10
    pop r9
    test rax, rax
    jnz .chk_at_container_blk
    push r9
    push r10
    lea rdi, [r12 + r15 + 9]
    lea rsi, [r11 - 9]
    call css_eval_supports
    pop r10
    pop r9
    test eax, eax
    jz .top_loop
    cmp r10, r9
    jbe .top_loop
    mov rdi, rbx
    lea rsi, [r12 + r9]
    mov rdx, r10
    sub rdx, r9
    call css_parse_stylesheet
    jmp .top_loop

.chk_at_container_blk:
    cmp r11, 10
    jb .chk_at_scope_blk
    push r9
    push r10
    push r11
    lea rdi, [r12 + r15]
    lea rsi, [rel cv_at_container]
    mov edx, 10
    call str_casecmp
    pop r11
    pop r10
    pop r9
    test rax, rax
    jnz .chk_at_ff
    ; Evaluate any (min-width)/(max-width) in container query against viewport fallback
    push r9
    push r10
    lea rdi, [r12 + r15 + 10]
    lea rsi, [r11 - 10]
    call css_eval_media
    pop r10
    pop r9
    test eax, eax
    jz .top_loop
    cmp r10, r9
    jbe .top_loop
    mov rdi, rbx
    lea rsi, [r12 + r9]
    mov rdx, r10
    sub rdx, r9
    call css_parse_stylesheet
    jmp .top_loop

.chk_at_scope_blk:
    cmp r11, 6
    jb .top_loop
    push r9
    push r10
    push r11
    lea rdi, [r12 + r15]
    lea rsi, [rel cv_at_scope]
    mov edx, 6
    call str_casecmp
    pop r11
    pop r10
    pop r9
    test rax, rax
    jnz .top_loop
    cmp r10, r9
    jbe .top_loop
    mov rdi, rbx
    lea rsi, [r12 + r9]
    mov rdx, r10
    sub rdx, r9
    call css_parse_stylesheet
    jmp .top_loop

.chk_at_ff:
    push r9
    push r10
    push r11
    lea rdi, [r12 + r15]
    lea rsi, [rel cv_at_fontface]
    mov edx, 10
    call str_casecmp
    pop r11
    pop r10
    pop r9
    test rax, rax
    jnz .chk_at_kf
    cmp r10, r9
    jbe .top_loop
    lea rdi, [r12 + r9]
    mov rsi, r10
    sub rsi, r9
    call css_parse_fontface_body
    jmp .top_loop

.chk_at_kf:
    lea rdi, [r12 + r15]
    lea rsi, [rel cv_at_keyframes]
    mov edx, 10
    call str_casecmp
    test rax, rax
    jnz .chk_at_scope_blk
    inc dword [rel g_css_keyframes]
    jmp .top_loop

; --- Normal Style Rule: selector { declarations [nested rules] } ---
.read_rule:
    mov [rsp + 0], r14          ; sel_start
    xor edx, edx
.find_lb:
    cmp r14, r13
    jae .done
    movzx eax, byte [r12 + r14]
    test edx, edx
    jnz .flb_q
    cmp al, '\'
    jne .flb_noesc
    add r14, 2
    jmp .find_lb
.flb_noesc:
    cmp al, '"'
    je .flb_setq
    cmp al, "'"
    je .flb_setq
    cmp al, '/'
    jne .flb_nocmt
    lea rcx, [r14 + 1]
    cmp rcx, r13
    jae .flb_nocmt
    cmp byte [r12 + rcx], '*'
    jne .flb_nocmt
    add r14, 2
.flb_cmt:
    lea rcx, [r14 + 1]
    cmp rcx, r13
    jae .done
    cmp byte [r12 + r14], '*'
    jne .flb_cinc
    cmp byte [r12 + rcx], '/'
    jne .flb_cinc
    add r14, 2
    jmp .find_lb
.flb_cinc:
    inc r14
    jmp .flb_cmt
.flb_nocmt:
    cmp al, '{'
    je .got_lb
    cmp al, '}'
    je .t_inc
    inc r14
    jmp .find_lb
.flb_setq:
    mov edx, eax
    inc r14
    jmp .find_lb
.flb_q:
    cmp al, '\'
    jne .flb_qend
    add r14, 2
    jmp .find_lb
.flb_qend:
    cmp eax, edx
    jne .flb_qinc
    xor edx, edx
.flb_qinc:
    inc r14
    jmp .find_lb

.got_lb:
    mov [rsp + 8], r14          ; sel_end
    inc r14
    lea rax, [r12 + r14]
    mov [rsp + 16], rax         ; decl_ptr
    mov r15, r14                ; decl_start
    mov dword [rsp + 32], 0     ; has_inner_brace = 0
    mov ecx, 1
    xor edx, edx
.find_rb:
    cmp r14, r13
    jae .got_rb
    movzx eax, byte [r12 + r14]
    test edx, edx
    jnz .frb_q
    cmp al, '\'
    jne .frb_noesc
    add r14, 2                  ; Acid2: error: \}; does NOT close block!
    jmp .find_rb
.frb_noesc:
    cmp al, '"'
    je .frb_setq
    cmp al, "'"
    je .frb_setq
    cmp al, '/'
    jne .frb_nocmt
    lea r8, [r14 + 1]
    cmp r8, r13
    jae .frb_nocmt
    cmp byte [r12 + r8], '*'
    jne .frb_nocmt
    add r14, 2
.frb_cmt:
    lea r8, [r14 + 1]
    cmp r8, r13
    jae .got_rb
    cmp byte [r12 + r14], '*'
    jne .frb_cinc
    cmp byte [r12 + r8], '/'
    jne .frb_cinc
    add r14, 2
    jmp .find_rb
.frb_cinc:
    inc r14
    jmp .frb_cmt
.frb_nocmt:
    cmp al, '{'
    jne .frb_chk_rb
    mov dword [rsp + 32], 1     ; detected CSS Nesting!
    inc ecx
    inc r14
    jmp .find_rb
.frb_chk_rb:
    cmp al, '}'
    jne .frb_inc
    dec ecx
    jz .got_rb
    inc r14
    jmp .find_rb
.frb_setq:
    mov edx, eax
.frb_inc:
    inc r14
    jmp .find_rb
.frb_q:
    cmp al, '\'
    jne .frb_qend
    add r14, 2
    jmp .find_rb
.frb_qend:
    cmp eax, edx
    jne .frb_inc
    xor edx, edx
    inc r14
    jmp .find_rb

.got_rb:
    mov rax, r14
    sub rax, r15
    mov [rsp + 24], rax
    cmp r14, r13
    jae .reg_rule
    inc r14

.reg_rule:
    mov rax, [rsp + 0]
    lea rsi, [r12 + rax]
    mov rdx, [rsp + 8]
    sub rdx, rax
    mov rdi, rbx
    mov rcx, [rsp + 16]
    mov r8, [rsp + 24]
    call css_register_rule

    ; If nested '{ ... }' was present, resolve and register nested rules!
    cmp dword [rsp + 32], 0
    je .top_loop
    mov rax, [rsp + 0]
    lea rsi, [r12 + rax]
    mov rdx, [rsp + 8]
    sub rdx, rax
    mov rdi, rbx
    mov rcx, [rsp + 16]
    mov r8, [rsp + 24]
    call css_process_nested
    jmp .top_loop

.done:
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    dec dword [rel g_css_parse_depth]
.depth_ret:
    ret

; ============================================================================
; Internal: css_prev_elem_sibling(rdi=doc, esi=node_idx) -> eax = prev_elem_idx or -1
; ============================================================================
css_prev_elem_sibling:
    mov r8, [rdi + DOC_NODES_PTR]
    movsxd rcx, esi
    shl rcx, 7
    mov eax, [r8 + rcx + NODE_PARENT]
    test eax, eax
    js .none
    shl rax, 7
    mov ecx, [r8 + rax + NODE_FIRST_CHILD]
    mov edx, -1
.walk:
    test ecx, ecx
    js .none
    cmp ecx, esi
    je .found
    movsxd r9, ecx
    shl r9, 7
    cmp dword [r8 + r9 + NODE_TYPE], NODE_ELEMENT
    jne .next
    mov edx, ecx
.next:
    mov ecx, [r8 + r9 + NODE_NEXT_SIBLING]
    jmp .walk
.found:
    mov eax, edx
    ret
.none:
    mov eax, -1
    ret

; ============================================================================
; Internal: css_next_elem_sibling(rdi=doc, esi=node_idx) -> eax = next_elem_idx or -1
; ============================================================================
css_next_elem_sibling:
    test esi, esi
    js .none
    cmp esi, [rdi + DOC_NODE_COUNT]
    jae .none
    mov r8, [rdi + DOC_NODES_PTR]
    movsxd rcx, esi
    shl rcx, 7
    mov ecx, [r8 + rcx + NODE_NEXT_SIBLING]
.walk:
    test ecx, ecx
    js .none
    movsxd r9, ecx
    shl r9, 7
    cmp dword [r8 + r9 + NODE_TYPE], NODE_ELEMENT
    je .found
    mov ecx, [r8 + r9 + NODE_NEXT_SIBLING]
    jmp .walk
.found:
    mov eax, ecx
    ret
.none:
    mov eax, -1
    ret

; ============================================================================
; Internal: css_match_nth(edi=index_1based, rsi=expr_ptr, rdx=expr_len) -> eax=1/0
; Matches odd, even, B, An, An+B, An-B, n+B, -n+B, 2n + 1, etc.
; ============================================================================
css_match_nth:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24                 ; [rsp+0]=idx, [rsp+8]=tmp_i64
    mov [rsp + 0], edi
    mov rdi, rsi
    mov rsi, rdx
    call trim_ws
    mov r12, rax
    mov r13, rdx
    test r13, r13
    jz .no

    ; Check "odd" / "even"
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cv_odd]
    mov ecx, 3
    call str_eq_ci
    test eax, eax
    jz .chk_even
    mov eax, [rsp + 0]
    and eax, 1
    jmp .ret
.chk_even:
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel cv_even]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jz .find_n
    mov eax, [rsp + 0]
    and eax, 1
    xor eax, 1
    jmp .ret

.find_n:
    ; Strip optional " of ..." suffix
    xor rcx, rcx
.f_of:
    lea rax, [rcx + 3]
    cmp rax, r13
    jae .scan_n
    cmp byte [r12 + rcx], ' '
    ja .f_of_i
    movzx eax, byte [r12 + rcx + 1]
    or al, 32
    cmp al, 'o'
    jne .f_of_i
    movzx eax, byte [r12 + rcx + 2]
    or al, 32
    cmp al, 'f'
    jne .f_of_i
    cmp byte [r12 + rcx + 3], ' '
    ja .f_of_i
    mov r13, rcx
    jmp .scan_n
.f_of_i:
    inc rcx
    jmp .f_of

.scan_n:
    mov r14, -1                 ; pos of 'n'/'N'
    xor rcx, rcx
.sn_l:
    cmp rcx, r13
    jae .sn_done
    movzx eax, byte [r12 + rcx]
    cmp al, 'n'
    je .sn_hit
    cmp al, 'N'
    je .sn_hit
    inc rcx
    jmp .sn_l
.sn_hit:
    mov r14, rcx
.sn_done:
    test r14, r14
    jns .has_n
    ; Pure integer B
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rsp + 8]
    call dec_to_i64
    test rax, rax
    jz .no
    mov eax, [rsp + 8]
    cmp eax, [rsp + 0]
    sete al
    movzx eax, al
    jmp .ret

.has_n:
    ; Parse A from [0..r14)
    mov rdi, r12
    mov rsi, r14
    call trim_ws
    test rdx, rdx
    jz .a_one
    cmp rdx, 1
    jne .a_num
    cmp byte [rax], '+'
    je .a_one
    cmp byte [rax], '-'
    je .a_neg1
.a_num:
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [rsp + 8]
    call dec_to_i64
    test rax, rax
    jz .no
    mov r15, [rsp + 8]          ; A
    jmp .parse_b
.a_one:
    mov r15, 1
    jmp .parse_b
.a_neg1:
    mov r15, -1

.parse_b:
    ; Parse B from [r14+1..r13), allowing space after '+' or '-' (e.g. "2n + 1")
    lea rdi, [r12 + r14 + 1]
    mov rsi, r13
    sub rsi, r14
    dec rsi
    call trim_ws
    xor rbx, rbx                ; B = 0
    test rdx, rdx
    jz .eval_ab
    mov r8, rax
    mov r9, rdx
    xor r10d, r10d              ; b_neg
    movzx eax, byte [r8]
    cmp al, '-'
    je .b_set_neg
    cmp al, '+'
    je .b_skip_s
    jmp .b_num
.b_set_neg:
    mov r10d, 1
.b_skip_s:
    inc r8
    dec r9
    mov rdi, r8
    mov rsi, r9
    call trim_ws
    mov r8, rax
    mov r9, rdx
.b_num:
    test r9, r9
    jz .no
    mov rdi, r8
    mov rsi, r9
    lea rdx, [rsp + 8]
    call dec_to_i64
    test rax, rax
    jz .no
    mov rbx, [rsp + 8]
    test r10d, r10d
    jz .eval_ab
    neg rbx

.eval_ab:
    ; diff = index - B
    movsxd rax, dword [rsp + 0]
    sub rax, rbx
    test r15, r15
    jz .a_zero
    jg .a_pos
    ; A < 0: need diff <= 0 and (-diff) % (-A) == 0
    test rax, rax
    jg .no
    neg rax
    neg r15
    xor edx, edx
    div r15
    test rdx, rdx
    setz al
    movzx eax, al
    jmp .ret
.a_pos:
    test rax, rax
    js .no
    xor edx, edx
    div r15
    test rdx, rdx
    setz al
    movzx eax, al
    jmp .ret
.a_zero:
    test rax, rax
    setz al
    movzx eax, al
    jmp .ret
.no:
    xor eax, eax
.ret:
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _css_str_eq_opt(rdi=a, rsi=alen, rdx=b, rcx=blen, r8d=ci) -> eax=1/0
; ============================================================================
_css_str_eq_opt:
    test r8d, r8d
    jnz str_eq_ci
    jmp str_eq

; ============================================================================
; Internal: _css_attr_match(rdi=aval, rsi=alen, rdx=exp, rcx=elen, r8d=op, r9d=ci) -> eax=1/0
; op: 1='=', 2='~=', 3='|=', 4='^=', 5='$=', 6='*='
; ============================================================================
_css_attr_match:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi                ; aval
    mov r13, rsi                ; alen
    mov r14, rdx                ; exp
    mov r15, rcx                ; elen
    mov ebx, r9d                ; ci

    cmp r8d, 1
    je .op_eq
    cmp r8d, 2
    je .op_tilde
    cmp r8d, 3
    je .op_pipe
    cmp r8d, 4
    je .op_caret
    cmp r8d, 5
    je .op_dollar
    cmp r8d, 6
    je .op_star
    jmp .no

.op_eq:
    mov r8d, ebx
    call _css_str_eq_opt
    jmp .ret

.op_tilde:
    test r15, r15
    jz .no
    test ebx, ebx
    jz .ot_cs
    ; Case-insensitive word scan
    xor r8, r8
.ot_loop:
    cmp r8, r13
    jae .no
    cmp byte [r12 + r8], ' '
    jbe .ot_inc
    mov r9, r8
.ot_sc:
    cmp r8, r13
    jae .ot_cmp
    cmp byte [r12 + r8], ' '
    jbe .ot_cmp
    inc r8
    jmp .ot_sc
.ot_cmp:
    mov rax, r8
    sub rax, r9
    cmp rax, r15
    jne .ot_loop
    push r8
    lea rdi, [r12 + r9]
    mov rsi, rax
    mov rdx, r14
    mov rcx, r15
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .yes
    jmp .ot_loop
.ot_inc:
    inc r8
    jmp .ot_loop
.ot_cs:
    call css_class_list_contains
    jmp .ret

.op_pipe:
    ; Exact match OR prefix followed by '-'
    cmp r13, r15
    jb .no
    mov rdi, r12
    mov rsi, r15
    mov rdx, r14
    mov rcx, r15
    mov r8d, ebx
    call _css_str_eq_opt
    test eax, eax
    jz .no
    cmp r13, r15
    je .yes
    cmp byte [r12 + r15], '-'
    je .yes
    jmp .no

.op_caret:
    test r15, r15
    jz .no
    cmp r13, r15
    jb .no
    mov rdi, r12
    mov rsi, r15
    mov rdx, r14
    mov rcx, r15
    mov r8d, ebx
    call _css_str_eq_opt
    jmp .ret

.op_dollar:
    test r15, r15
    jz .no
    cmp r13, r15
    jb .no
    mov rax, r13
    sub rax, r15
    lea rdi, [r12 + rax]
    mov rsi, r15
    mov rdx, r14
    mov rcx, r15
    mov r8d, ebx
    call _css_str_eq_opt
    jmp .ret

.op_star:
    test r15, r15
    jz .no
    cmp r13, r15
    jb .no
    test ebx, ebx
    jz .os_cs
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov rcx, r15
    call str_find_substr_ci
    test rax, rax
    setns al
    movzx eax, al
    jmp .ret
.os_cs:
    xor r8, r8
    mov r9, r13
    sub r9, r15
.os_loop:
    cmp r8, r9
    ja .no
    push r8
    push r9
    lea rdi, [r12 + r8]
    mov rsi, r15
    mov rdx, r14
    mov rcx, r15
    call str_eq
    pop r9
    pop r8
    test eax, eax
    jnz .yes
    inc r8
    jmp .os_loop

.yes:
    mov eax, 1
    jmp .ret
.no:
    xor eax, eax
.ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _css_has_dfs(rdi=doc, esi=cur_node, rdx=sel_ptr, rcx=sel_len, r8d=direct_only) -> eax=1/0
; Searches descendants (or direct children) for a match, capped by g_css_has_budget!
; ============================================================================
_css_has_dfs:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rdx
    mov r13, rcx
    mov r14d, r8d

    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, esi
    shl rcx, 7
    mov r15d, [rax + rcx + NODE_FIRST_CHILD]
.loop:
    test r15d, r15d
    js .no
    cmp dword [rel g_css_has_budget], 0
    jle .no
    dec dword [rel g_css_has_budget]

    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r15d
    shl rcx, 7
    cmp dword [rax + rcx + NODE_TYPE], NODE_ELEMENT
    jne .next

    mov rdi, rbx
    mov esi, r15d
    mov rdx, r12
    mov rcx, r13
    call css_selector_matches
    test eax, eax
    jnz .yes

    test r14d, r14d
    jnz .next                   ; direct_only -> don't recurse deeper!
    mov rdi, rbx
    mov esi, r15d
    mov rdx, r12
    mov rcx, r13
    xor r8d, r8d
    call _css_has_dfs
    test eax, eax
    jnz .yes

.next:
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r15d
    shl rcx, 7
    mov r15d, [rax + rcx + NODE_NEXT_SIBLING]
    jmp .loop

.yes:
    mov eax, 1
    jmp .ret
.no:
    xor eax, eax
.ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: css_match_compound(rdi=doc, rsi=node_idx, rdx=sel_ptr, rcx=sel_len) -> eax=1/0
; Full CSS4 compound selector matcher:
;  - tag / *
;  - #id / .class with full CSS backslash & hex unescaping (\:, \/, \[, \], \32 xl)!
;  - [attr], [attr=v], [attr~=v], [attr|=v], [attr^=v], [attr$=v], [attr*=v] (+ i/s flag)
;  - :is(...), :where(...), :not(...), :has(...)
;  - :root, :empty, :first-child, :last-child, :only-child, :nth-child, :nth-last-child,
;    :first-of-type, :last-of-type, :only-of-type, :nth-of-type
;  - :link, :any-link, :checked, :disabled, :enabled, :open
;  - Dynamic pseudos (:hover, :focus, :active, :focus-within, :visited, etc.) -> FALSE!
; ============================================================================
css_match_compound:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 344                ; [rsp+0]=vp, [rsp+8]=vl, [rsp+16]=node_idx, [rsp+24]=op,
                                ; [rsp+32]=aname_ptr, [rsp+40]=aname_len, [rsp+48]=ci_flag,
                                ; [rsp+56..311]=unesc_buf[256]
    mov rbx, rdi                ; doc
    mov [rsp + 16], rsi         ; node_idx
    mov rdi, rdx
    mov rsi, rcx
    call trim_ws
    mov r12, rax                ; sel_ptr
    mov r13, rdx                ; sel_len
    test r13, r13
    jz .no

    mov rax, [rbx + DOC_NODES_PTR]
    mov rcx, [rsp + 16]
    shl rcx, 7
    lea r14, [rax + rcx]        ; node_ptr
    cmp dword [r14 + NODE_TYPE], NODE_ELEMENT
    jne .no

    xor r15, r15                ; pos = 0
    movzx eax, byte [r12]
    cmp al, '.'
    je .parts
    cmp al, '#'
    je .parts
    cmp al, '['
    je .parts
    cmp al, ':'
    je .parts
    cmp al, ';'
    je .no
    cmp al, '\'
    je .no                      ; Acid2: \.parser rejected!

    ; Scan tag name
.tag_scan:
    cmp r15, r13
    jae .tag_check
    movzx eax, byte [r12 + r15]
    cmp al, '.'
    je .tag_check
    cmp al, '#'
    je .tag_check
    cmp al, '['
    je .tag_check
    cmp al, ':'
    je .tag_check
    cmp al, ';'
    je .no
    cmp al, '\'
    je .no
    inc r15
    jmp .tag_scan
.tag_check:
    cmp r15, 1
    jne .tag_cmp
    cmp byte [r12], '*'
    je .parts
.tag_cmp:
    mov rdi, r12
    mov rsi, r15
    call dom_tag_from_name
    cmp eax, [r14 + NODE_TAG_ID]
    jne .no
    cmp eax, TAG_UNKNOWN
    jne .parts
    mov rdi, [r14 + NODE_TEXT_PTR]
    mov esi, [r14 + NODE_TEXT_LEN]
    mov rdx, r12
    mov rcx, r15
    call str_eq_ci
    test eax, eax
    jz .no

.parts:
    cmp r15, r13
    jae .yes
    movzx eax, byte [r12 + r15]
    inc r15
    cmp al, '#'
    je .part_id_cls
    cmp al, '.'
    je .part_id_cls
    cmp al, '['
    je .part_attr
    cmp al, ':'
    je .part_pseudo
    jmp .no

; --- #id and .class with CSS backslash unescaping! ---
.part_id_cls:
    mov [rsp + 24], eax         ; '#' or '.'
    mov r8, r15                 ; tok_start
.pic_scan:
    cmp r15, r13
    jae .pic_end
    movzx ecx, byte [r12 + r15]
    cmp cl, '\'
    jne .pic_dl
    mov rdi, r12
    mov rsi, r13
    mov rdx, r15
    call _css_skip_esc
    mov r15, rax
    jmp .pic_scan
.pic_dl:
    cmp cl, '.'
    je .pic_end
    cmp cl, '#'
    je .pic_end
    cmp cl, '['
    je .pic_end
    cmp cl, ':'
    je .pic_end
    cmp cl, ';'
    je .no
    inc r15
    jmp .pic_scan
.pic_end:
    mov r9, r15
    cmp r9, r13
    jbe .pic_len
    mov r9, r13
.pic_len:
    sub r9, r8
    jle .no
    ; Unescape into [rsp + 56 .. 311]
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rsp + 56]
    mov ecx, 255
    call css_unescape_ident
    mov r9, rax                 ; unesc_len
    test r9, r9
    jz .no

    cmp dword [rsp + 24], '#'
    je .chk_id
    ; Class match
    push r9
    mov rdi, rbx
    mov rsi, [rsp + 16 + 8]
    lea rdx, [rel cs_attr_class]
    mov ecx, 5
    lea r8, [rsp + 8]
    lea r9, [rsp + 8 + 8]
    call dom_get_attr
    pop r9
    test eax, eax
    jz .no
    mov rdi, [rsp + 0]
    mov rsi, [rsp + 8]
    lea rdx, [rsp + 56]
    mov rcx, r9
    call css_class_list_contains
    test eax, eax
    jz .no
    jmp .parts

.chk_id:
    push r9
    mov rdi, rbx
    mov rsi, [rsp + 16 + 8]
    lea rdx, [rel cs_attr_id]
    mov ecx, 2
    lea r8, [rsp + 8]
    lea r9, [rsp + 8 + 8]
    call dom_get_attr
    pop r9
    test eax, eax
    jz .no
    mov rdi, [rsp + 0]
    mov rsi, [rsp + 8]
    lea rdx, [rsp + 56]
    mov rcx, r9
    call str_eq
    test eax, eax
    jz .no
    jmp .parts

; --- Attribute selectors: [attr], [attr=v], [attr~=v], [attr|=v], [attr^=v], [attr$=v], [attr*=v] (+ i/s) ---
.part_attr:
.pa_ws1:
    cmp r15, r13
    jae .no
    cmp byte [r12 + r15], ' '
    ja .pa_name
    inc r15
    jmp .pa_ws1
.pa_name:
    mov r8, r15
.pa_nscan:
    cmp r15, r13
    jae .no
    movzx eax, byte [r12 + r15]
    cmp al, ']'
    je .pa_ndone
    cmp al, '='
    je .pa_ndone
    cmp al, '~'
    je .pa_ndone
    cmp al, '|'
    je .pa_ndone
    cmp al, '^'
    je .pa_ndone
    cmp al, '$'
    je .pa_ndone
    cmp al, '*'
    je .pa_ndone
    cmp al, ' '
    jbe .pa_ndone
    inc r15
    jmp .pa_nscan
.pa_ndone:
    mov r9, r15
    sub r9, r8
    test r9, r9
    jz .no
    lea rax, [r12 + r8]
    mov [rsp + 32], rax
    mov [rsp + 40], r9
.pa_ws2:
    cmp r15, r13
    jae .no
    cmp byte [r12 + r15], ' '
    ja .pa_op
    inc r15
    jmp .pa_ws2
.pa_op:
    movzx eax, byte [r12 + r15]
    cmp al, ']'
    je .pa_exists
    cmp al, '='
    je .pa_op_eq
    mov ecx, 2                  ; ~=
    cmp al, '~'
    je .pa_op2
    mov ecx, 3                  ; |=
    cmp al, '|'
    je .pa_op2
    mov ecx, 4                  ; ^=
    cmp al, '^'
    je .pa_op2
    mov ecx, 5                  ; $=
    cmp al, '$'
    je .pa_op2
    mov ecx, 6                  ; *=
    cmp al, '*'
    jne .no
.pa_op2:
    inc r15
    cmp r15, r13
    jae .no
    cmp byte [r12 + r15], '='
    jne .no
    mov [rsp + 24], ecx
    inc r15
    jmp .pa_val_ws
.pa_op_eq:
    mov dword [rsp + 24], 1
    inc r15
    jmp .pa_val_ws
.pa_exists:
    inc r15
    mov rdi, rbx
    mov rsi, [rsp + 16]
    mov rdx, [rsp + 32]
    mov rcx, [rsp + 40]
    lea r8, [rsp + 0]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .no
    jmp .parts

.pa_val_ws:
    cmp r15, r13
    jae .no
    cmp byte [r12 + r15], ' '
    ja .pa_val
    inc r15
    jmp .pa_val_ws
.pa_val:
    mov dword [rsp + 48], 0     ; ci_flag = 0
    xor r9, r9
    movzx eax, byte [r12 + r15]
    cmp al, '"'
    je .pa_quoted
    cmp al, "'"
    je .pa_quoted
    ; Unquoted IDENT value (allows \x escape!)
.pa_unq:
    cmp r15, r13
    jae .no
    movzx eax, byte [r12 + r15]
    cmp al, ']'
    je .pa_val_end
    cmp al, ' '
    jbe .pa_tail
    cmp al, '"'
    je .no
    cmp al, "'"
    je .no
    cmp al, '\'
    jne .pa_uemit
    inc r15
    cmp r15, r13
    jae .no
    movzx eax, byte [r12 + r15]
.pa_uemit:
    cmp r9, 254
    jae .pa_uinc
    mov [rsp + 56 + r9], al
    inc r9
.pa_uinc:
    inc r15
    jmp .pa_unq
.pa_quoted:
    mov dl, al
    inc r15
.pa_qloop:
    cmp r15, r13
    jae .no
    movzx eax, byte [r12 + r15]
    cmp al, dl
    je .pa_qclose
    cmp al, '\'
    jne .pa_qemit
    inc r15
    cmp r15, r13
    jae .no
    movzx eax, byte [r12 + r15]
.pa_qemit:
    cmp r9, 254
    jae .pa_qinc
    mov [rsp + 56 + r9], al
    inc r9
.pa_qinc:
    inc r15
    jmp .pa_qloop
.pa_qclose:
    inc r15
.pa_tail:
    cmp r15, r13
    jae .no
    movzx eax, byte [r12 + r15]
    cmp al, ']'
    je .pa_val_end
    cmp al, ' '
    jbe .pa_tinc
    cmp al, 'i'
    je .pa_set_ci
    cmp al, 'I'
    je .pa_set_ci
    cmp al, 's'
    je .pa_set_cs
    cmp al, 'S'
    je .pa_set_cs
    jmp .no                     ; Acid2: [class=second two] / [class="one" "two"] rejected!
.pa_set_ci:
    mov dword [rsp + 48], 1
.pa_set_cs:
    inc r15
.pa_fws:
    cmp r15, r13
    jae .no
    movzx eax, byte [r12 + r15]
    cmp al, ']'
    je .pa_val_end
    cmp al, ' '
    ja .no
    inc r15
    jmp .pa_fws
.pa_tinc:
    inc r15
    jmp .pa_tail

.pa_val_end:
    inc r15
    push r9
    mov rdi, rbx
    mov rsi, [rsp + 16 + 8]
    mov rdx, [rsp + 32 + 8]
    mov rcx, [rsp + 40 + 8]
    lea r8, [rsp + 8]
    lea r9, [rsp + 8 + 8]
    call dom_get_attr
    pop r9
    test eax, eax
    jz .no
    mov rdi, [rsp + 0]
    mov rsi, [rsp + 8]
    lea rdx, [rsp + 56]
    mov rcx, r9
    mov r8d, [rsp + 24]
    mov r9d, [rsp + 48]
    call _css_attr_match
    test eax, eax
    jz .no
    jmp .parts

; --- Modern Pseudo-Classes & Pseudo-Elements ---
.part_pseudo:
    cmp r15, r13
    jae .no
    ; Double-colon pseudo-element (e.g. ::placeholder, ::selection, ::-webkit-*) -> FALSE in static pass!
    cmp byte [r12 + r15], ':'
    je .no
    mov r8, r15                 ; pname_start
.ps_scan:
    cmp r15, r13
    jae .ps_nonfn
    movzx eax, byte [r12 + r15]
    cmp al, '('
    je .ps_fn
    cmp al, '.'
    je .ps_nonfn
    cmp al, '#'
    je .ps_nonfn
    cmp al, '['
    je .ps_nonfn
    cmp al, ':'
    je .ps_nonfn
    inc r15
    jmp .ps_scan

.ps_nonfn:
    mov r9, r15
    sub r9, r8                  ; pname_len
    ; :root
    push r8
    push r9
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_root]
    mov ecx, 4
    call str_eq_ci
    pop r9
    pop r8
    test eax, eax
    jz .ps_chk_host
    mov eax, [r14 + NODE_PARENT]
    test eax, eax
    js .parts
    mov rcx, [rbx + DOC_NODES_PTR]
    shl rax, 7
    cmp dword [rcx + rax + NODE_TYPE], NODE_DOCUMENT
    je .parts
    jmp .no

.ps_chk_host:
    ; :host matches only the active Shadow DOM host node during shadow style cascade!
    push r8
    push r9
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_host]
    mov ecx, 4
    call str_eq_ci
    pop r9
    pop r8
    test eax, eax
    jz .ps_chk_empty
    mov eax, [rel g_css_shadow_host]
    test eax, eax
    js .no
    cmp eax, [rsp + 16]
    je .parts
    jmp .no

.ps_chk_empty:
    push r8
    push r9
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_empty]
    mov ecx, 5
    call str_eq_ci
    pop r9
    pop r8
    test eax, eax
    jz .ps_chk_fc
    mov ecx, [r14 + NODE_FIRST_CHILD]
    mov r10, [rbx + DOC_NODES_PTR]
.emp_l:
    test ecx, ecx
    js .parts                   ; empty!
    movsxd rax, ecx
    shl rax, 7
    cmp dword [r10 + rax + NODE_TYPE], NODE_ELEMENT
    je .no
    cmp dword [r10 + rax + NODE_TEXT_LEN], 0
    jg .no
    mov ecx, [r10 + rax + NODE_NEXT_SIBLING]
    jmp .emp_l

.ps_chk_fc:
    push r8
    push r9
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_fchild]
    mov ecx, 11
    call str_eq_ci
    pop r9
    pop r8
    test eax, eax
    jz .ps_chk_lc
    mov rdi, rbx
    mov esi, [rsp + 16]
    call css_prev_elem_sibling
    test eax, eax
    js .parts
    jmp .no

.ps_chk_lc:
    push r8
    push r9
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_lchild]
    mov ecx, 10
    call str_eq_ci
    pop r9
    pop r8
    test eax, eax
    jz .ps_chk_oc
    mov rdi, rbx
    mov esi, [rsp + 16]
    call css_next_elem_sibling
    test eax, eax
    js .parts
    jmp .no

.ps_chk_oc:
    push r8
    push r9
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_ochild]
    mov ecx, 10
    call str_eq_ci
    pop r9
    pop r8
    test eax, eax
    jz .ps_chk_fot
    mov rdi, rbx
    mov esi, [rsp + 16]
    call css_prev_elem_sibling
    test eax, eax
    jns .no
    mov rdi, rbx
    mov esi, [rsp + 16]
    call css_next_elem_sibling
    test eax, eax
    js .parts
    jmp .no

.ps_chk_fot:
    push r8
    push r9
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_ftype]
    mov ecx, 13
    call str_eq_ci
    pop r9
    pop r8
    test eax, eax
    jz .ps_chk_lot
    ; No preceding element sibling with same TAG_ID
    mov ecx, [rsp + 16]
    mov r10d, [r14 + NODE_TAG_ID]
.fot_l:
    push r10
    mov rdi, rbx
    mov esi, ecx
    call css_prev_elem_sibling
    pop r10
    test eax, eax
    js .parts
    mov ecx, eax
    mov rdx, [rbx + DOC_NODES_PTR]
    shl rax, 7
    cmp [rdx + rax + NODE_TAG_ID], r10d
    je .no
    jmp .fot_l

.ps_chk_lot:
    push r8
    push r9
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_ltype]
    mov ecx, 12
    call str_eq_ci
    pop r9
    pop r8
    test eax, eax
    jz .ps_chk_oot
    mov ecx, [rsp + 16]
    mov r10d, [r14 + NODE_TAG_ID]
.lot_l:
    push r10
    mov rdi, rbx
    mov esi, ecx
    call css_next_elem_sibling
    pop r10
    test eax, eax
    js .parts
    mov ecx, eax
    mov rdx, [rbx + DOC_NODES_PTR]
    shl rax, 7
    cmp [rdx + rax + NODE_TAG_ID], r10d
    je .no
    jmp .lot_l

.ps_chk_oot:
    push r8
    push r9
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_otype]
    mov ecx, 12
    call str_eq_ci
    pop r9
    pop r8
    test eax, eax
    jz .ps_chk_link
    mov ecx, [rsp + 16]
    mov r10d, [r14 + NODE_TAG_ID]
.oot_p:
    push r10
    mov rdi, rbx
    mov esi, ecx
    call css_prev_elem_sibling
    pop r10
    test eax, eax
    js .oot_n0
    mov ecx, eax
    mov rdx, [rbx + DOC_NODES_PTR]
    shl rax, 7
    cmp [rdx + rax + NODE_TAG_ID], r10d
    je .no
    jmp .oot_p
.oot_n0:
    mov ecx, [rsp + 16]
.oot_n:
    push r10
    mov rdi, rbx
    mov esi, ecx
    call css_next_elem_sibling
    pop r10
    test eax, eax
    js .parts
    mov ecx, eax
    mov rdx, [rbx + DOC_NODES_PTR]
    shl rax, 7
    cmp [rdx + rax + NODE_TAG_ID], r10d
    je .no
    jmp .oot_n

.ps_chk_link:
    push r8
    push r9
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_link]
    mov ecx, 4
    call str_eq_ci
    pop r9
    pop r8
    test eax, eax
    jnz .do_link
    push r8
    push r9
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_any_link]
    mov ecx, 8
    call str_eq_ci
    pop r9
    pop r8
    test eax, eax
    jz .ps_chk_checked
.do_link:
    cmp dword [r14 + NODE_TAG_ID], TAG_A
    jne .no
    mov rdi, rbx
    mov rsi, [rsp + 16]
    lea rdx, [rel cs_attr_href]
    mov ecx, 4
    xor r8d, r8d
    xor r9d, r9d
    call dom_get_attr
    test eax, eax
    jz .no
    jmp .parts

.ps_chk_checked:
    push r8
    push r9
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_checked]
    mov ecx, 7
    call str_eq_ci
    pop r9
    pop r8
    test eax, eax
    jz .ps_chk_disabled
    mov rdi, rbx
    mov rsi, [rsp + 16]
    lea rdx, [rel cs_attr_checked]
    mov ecx, 7
    xor r8d, r8d
    xor r9d, r9d
    call dom_get_attr
    test eax, eax
    jz .no
    jmp .parts

.ps_chk_disabled:
    push r8
    push r9
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_disabled]
    mov ecx, 8
    call str_eq_ci
    pop r9
    pop r8
    test eax, eax
    jz .ps_chk_enabled
    mov rdi, rbx
    mov rsi, [rsp + 16]
    lea rdx, [rel cs_attr_disabled]
    mov ecx, 8
    xor r8d, r8d
    xor r9d, r9d
    call dom_get_attr
    test eax, eax
    jz .no
    jmp .parts

.ps_chk_enabled:
    push r8
    push r9
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_enabled]
    mov ecx, 7
    call str_eq_ci
    pop r9
    pop r8
    test eax, eax
    jz .ps_chk_open
    mov eax, [r14 + NODE_TAG_ID]
    cmp eax, TAG_INPUT
    je .en_chk
    cmp eax, TAG_BUTTON
    je .en_chk
    cmp eax, TAG_SELECT
    je .en_chk
    cmp eax, TAG_TEXTAREA
    jne .no
.en_chk:
    mov rdi, rbx
    mov rsi, [rsp + 16]
    lea rdx, [rel cs_attr_disabled]
    mov ecx, 8
    xor r8d, r8d
    xor r9d, r9d
    call dom_get_attr
    test eax, eax
    jnz .no
    jmp .parts

.ps_chk_open:
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_open]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jz .no                      ; :hover, :focus, :active, :focus-within, :visited, etc. -> FALSE!
    mov rdi, rbx
    mov rsi, [rsp + 16]
    lea rdx, [rel cs_attr_open]
    mov ecx, 4
    xor r8d, r8d
    xor r9d, r9d
    call dom_get_attr
    test eax, eax
    jz .no
    jmp .parts

; --- Functional pseudo-classes: :is(), :where(), :not(), :has(), :nth-child(), :nth-last-child(), :nth-of-type() ---
.ps_fn:
    mov r9, r15
    sub r9, r8                  ; fname_len
    inc r15                     ; past '('
    mov r10, r15                ; arg_start
    mov ecx, 1
    xor edx, edx
.pfn_bal:
    cmp r15, r13
    jae .no
    movzx eax, byte [r12 + r15]
    test edx, edx
    jnz .pfn_q
    cmp al, '\'
    jne .pfn_ne
    add r15, 2
    jmp .pfn_bal
.pfn_ne:
    cmp al, '"'
    je .pfn_sq
    cmp al, "'"
    je .pfn_sq
    cmp al, '('
    jne .pfn_rp
    inc ecx
    jmp .pfn_inc
.pfn_rp:
    cmp al, ')'
    jne .pfn_inc
    dec ecx
    jz .pfn_got
    jmp .pfn_inc
.pfn_sq:
    mov edx, eax
    jmp .pfn_inc
.pfn_q:
    cmp al, '\'
    jne .pfn_qe
    add r15, 2
    jmp .pfn_bal
.pfn_qe:
    cmp eax, edx
    jne .pfn_inc
    xor edx, edx
.pfn_inc:
    inc r15
    jmp .pfn_bal

.pfn_got:
    mov r11, r15
    sub r11, r10                ; arg_len
    inc r15                     ; past ')'

    ; :is(...) or :where(...)
    push r8
    push r9
    push r10
    push r11
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_is]
    mov ecx, 2
    call str_eq_ci
    pop r11
    pop r10
    pop r9
    pop r8
    test eax, eax
    jnz .do_is_where
    push r8
    push r9
    push r10
    push r11
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_where]
    mov ecx, 5
    call str_eq_ci
    pop r11
    pop r10
    pop r9
    pop r8
    test eax, eax
    jnz .do_is_where

    ; :host(compound-selector)
    push r8
    push r9
    push r10
    push r11
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_host]
    mov ecx, 4
    call str_eq_ci
    pop r11
    pop r10
    pop r9
    pop r8
    test eax, eax
    jz .ps_fn_chk_not
    mov eax, [rel g_css_shadow_host]
    test eax, eax
    js .no
    cmp eax, [rsp + 16]
    jne .no
    jmp .do_is_where

.ps_fn_chk_not:
    ; :not(...)
    push r8
    push r9
    push r10
    push r11
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_not]
    mov ecx, 3
    call str_eq_ci
    pop r11
    pop r10
    pop r9
    pop r8
    test eax, eax
    jnz .do_not

    ; :has(...)
    push r8
    push r9
    push r10
    push r11
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_has]
    mov ecx, 3
    call str_eq_ci
    pop r11
    pop r10
    pop r9
    pop r8
    test eax, eax
    jnz .do_has

    ; :nth-child(...)
    push r8
    push r9
    push r10
    push r11
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_nth_child]
    mov ecx, 9
    call str_eq_ci
    pop r11
    pop r10
    pop r9
    pop r8
    test eax, eax
    jnz .do_nth_child

    ; :nth-last-child(...)
    push r8
    push r9
    push r10
    push r11
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_nth_lchild]
    mov ecx, 14
    call str_eq_ci
    pop r11
    pop r10
    pop r9
    pop r8
    test eax, eax
    jnz .do_nth_lchild

    ; :nth-of-type(...)
    push r10
    push r11
    lea rdi, [r12 + r8]
    mov rsi, r9
    lea rdx, [rel cv_ps_nth_type]
    mov ecx, 11
    call str_eq_ci
    pop r11
    pop r10
    test eax, eax
    jnz .do_nth_type
    jmp .no

.do_is_where:
    ; Match if ANY comma-separated selector in [r12+r10..+r11) matches node_idx
    mov rdi, rbx
    mov rsi, [rsp + 16]
    lea rdx, [r12 + r10]
    mov rcx, r11
    call _css_match_sel_list
    test eax, eax
    jz .no
    jmp .parts

.do_not:
    ; Match if NONE of comma-separated selectors in [r12+r10..+r11) match node_idx
    mov rdi, rbx
    mov rsi, [rsp + 16]
    lea rdx, [r12 + r10]
    mov rcx, r11
    call _css_match_sel_list
    test eax, eax
    jnz .no
    jmp .parts

.do_has:
    ; Evaluate relative selector list inside :has(...)
    mov dword [rel g_css_has_budget], 256
    lea rdi, [r12 + r10]
    mov rsi, r11
    call trim_ws
    mov r10, rax
    mov r11, rdx
    test r11, r11
    jz .no
    movzx eax, byte [r10]
    cmp al, '>'
    je .has_child
    cmp al, '+'
    je .has_adj
    cmp al, '~'
    je .has_gen
    ; Descendant :has(sel)
    mov rdi, rbx
    mov esi, [rsp + 16]
    mov rdx, r10
    mov rcx, r11
    xor r8d, r8d
    call _css_has_dfs
    test eax, eax
    jz .no
    jmp .parts
.has_child:
    mov rdi, rbx
    mov esi, [rsp + 16]
    lea rdx, [r10 + 1]
    lea rcx, [r11 - 1]
    mov r8d, 1
    call _css_has_dfs
    test eax, eax
    jz .no
    jmp .parts
.has_adj:
    mov esi, [rsp + 16]
    push r10
    push r11
    mov rdi, rbx
    call css_next_elem_sibling
    pop r11
    pop r10
    test eax, eax
    js .no
    mov rdi, rbx
    mov esi, eax
    lea rdx, [r10 + 1]
    lea rcx, [r11 - 1]
    call css_selector_matches
    test eax, eax
    jz .no
    jmp .parts
.has_gen:
    mov ecx, [rsp + 16]
.hg_l:
    push r10
    push r11
    mov rdi, rbx
    mov esi, ecx
    call css_next_elem_sibling
    pop r11
    pop r10
    test eax, eax
    js .no
    mov ecx, eax
    push rcx
    push r10
    push r11
    mov rdi, rbx
    mov esi, ecx
    lea rdx, [r10 + 1]
    lea rcx, [r11 - 1]
    call css_selector_matches
    pop r11
    pop r10
    pop rcx
    test eax, eax
    jnz .parts
    jmp .hg_l

.do_nth_child:
    ; Compute 1-based element child index
    mov edi, 1
    mov ecx, [rsp + 16]
.nc_l:
    push rdi
    push r10
    push r11
    mov rdi, rbx
    mov esi, ecx
    call css_prev_elem_sibling
    pop r11
    pop r10
    pop rdi
    test eax, eax
    js .nc_eval
    inc edi
    mov ecx, eax
    jmp .nc_l
.nc_eval:
    lea rsi, [r12 + r10]
    mov rdx, r11
    call css_match_nth
    test eax, eax
    jz .no
    jmp .parts

.do_nth_lchild:
    mov edi, 1
    mov ecx, [rsp + 16]
.nlc_l:
    push rdi
    push r10
    push r11
    mov rdi, rbx
    mov esi, ecx
    call css_next_elem_sibling
    pop r11
    pop r10
    pop rdi
    test eax, eax
    js .nc_eval
    inc edi
    mov ecx, eax
    jmp .nlc_l

.do_nth_type:
    mov edi, 1
    mov ecx, [rsp + 16]
    mov r8d, [r14 + NODE_TAG_ID]
.nt_l:
    push rdi
    push r8
    push r10
    push r11
    mov rdi, rbx
    mov esi, ecx
    call css_prev_elem_sibling
    pop r11
    pop r10
    pop r8
    pop rdi
    test eax, eax
    js .nc_eval
    mov ecx, eax
    mov rdx, [rbx + DOC_NODES_PTR]
    shl rax, 7
    cmp [rdx + rax + NODE_TAG_ID], r8d
    jne .nt_l
    inc edi
    jmp .nt_l

.yes:
    mov eax, 1
    jmp .ret
.no:
    xor eax, eax
.ret:
    add rsp, 344
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: _css_match_sel_list(rdi=doc, rsi=node_idx, rdx=list_ptr, rcx=list_len) -> eax=1/0
; Splits comma-separated selector list (respecting (), [], quotes, escapes) and returns 1
; if ANY selector matches node_idx!
; ============================================================================
_css_match_sel_list:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r14, rsi                ; node_idx
    mov r12, rdx                ; list_ptr
    mov r13, rcx                ; list_len
    xor r15, r15                ; pos
.loop:
    cmp r15, r13
    jae .no
    mov r8, r15
    xor ecx, ecx                ; ()/[] depth
    xor edx, edx                ; quote
.scan:
    cmp r15, r13
    jae .seg
    movzx eax, byte [r12 + r15]
    test edx, edx
    jnz .sq
    cmp al, '\'
    jne .sne
    add r15, 2
    jmp .scan
.sne:
    cmp al, '"'
    je .ssq
    cmp al, "'"
    je .ssq
    cmp al, '('
    je .sid
    cmp al, '['
    je .sid
    cmp al, ')'
    je .sdd
    cmp al, ']'
    je .sdd
    test ecx, ecx
    jnz .sinc
    cmp al, ','
    je .seg
    jmp .sinc
.sid:
    inc ecx
    jmp .sinc
.sdd:
    test ecx, ecx
    jz .sinc
    dec ecx
    jmp .sinc
.ssq:
    mov edx, eax
    jmp .sinc
.sq:
    cmp al, '\'
    jne .sqe
    add r15, 2
    jmp .scan
.sqe:
    cmp eax, edx
    jne .sinc
    xor edx, edx
.sinc:
    inc r15
    jmp .scan
.seg:
    mov r9, r15
    cmp r9, r13
    jbe .slen
    mov r9, r13
.slen:
    lea rdx, [r12 + r8]
    mov rcx, r9
    sub rcx, r8
    cmp r15, r13
    jae .match
    inc r15
.match:
    mov rdi, rbx
    mov rsi, r14
    call css_selector_matches
    test eax, eax
    jnz .yes
    jmp .loop
.yes:
    mov eax, 1
    jmp .ret
.no:
    xor eax, eax
.ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: css_selector_matches(rdi=doc, rsi=node_idx, rdx=sel_ptr, rcx=sel_len) -> eax=1/0
; Recursive right-to-left CSS4 combinator matcher (' ', '>', '+', '~')
; respecting (), [], quotes, and '\' escapes, with depth cap 16!
; ============================================================================
css_selector_matches:
    cmp dword [rel g_css_sel_depth], 16
    jae .no_d
    inc dword [rel g_css_sel_depth]
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24                 ; [rsp]=node_idx, [rsp+8]=comb_kind, [rsp+16]=left_len
    mov rbx, rdi
    mov [rsp], rsi
    mov rdi, rdx
    mov rsi, rcx
    call trim_ws
    mov r12, rax
    mov r13, rdx
    test r13, r13
    jz .no

    ; Find rightmost combinator (' ', '>', '+', '~') OUTSIDE (), [], quotes, escapes!
    mov r14, -1
    xor rcx, rcx
    xor r8d, r8d                ; paren/bracket depth
    xor r9d, r9d                ; quote
.fsep_loop:
    cmp rcx, r13
    jae .fsep_done
    movzx eax, byte [r12 + rcx]
    test r9d, r9d
    jnz .fsep_q
    cmp al, '\'
    jne .fsep_noesc
    mov rdi, r12
    mov rsi, r13
    mov rdx, rcx
    call _css_skip_esc
    mov rcx, rax
    jmp .fsep_loop
.fsep_noesc:
    cmp al, '"'
    je .fsep_sq
    cmp al, "'"
    je .fsep_sq
    cmp al, '['
    je .fsep_id
    cmp al, '('
    je .fsep_id
    cmp al, ']'
    je .fsep_dd
    cmp al, ')'
    je .fsep_dd
    test r8d, r8d
    jnz .fsep_inc
    cmp al, ' '
    jbe .fsep_mark
    cmp al, '>'
    je .fsep_mark
    cmp al, '+'
    je .fsep_mark
    cmp al, '~'
    je .fsep_mark
    jmp .fsep_inc
.fsep_id:
    inc r8d
    jmp .fsep_inc
.fsep_dd:
    test r8d, r8d
    jz .fsep_inc
    dec r8d
    jmp .fsep_inc
.fsep_mark:
    mov r14, rcx
    jmp .fsep_inc
.fsep_sq:
    mov r9d, eax
    jmp .fsep_inc
.fsep_q:
    cmp al, '\'
    jne .fsep_qend
    add rcx, 2
    jmp .fsep_loop
.fsep_qend:
    cmp eax, r9d
    jne .fsep_inc
    xor r9d, r9d
.fsep_inc:
    inc rcx
    jmp .fsep_loop

.fsep_done:
    test r14, r14
    js .simple_only

    lea rdx, [r12 + r14 + 1]
    mov rcx, r13
    sub rcx, r14
    dec rcx
    mov rdi, rbx
    mov rsi, [rsp]
    call css_match_compound
    test eax, eax
    jz .no

    mov qword [rsp + 8], 0
    mov r15, r14
    inc r15
.trim_comb:
    test r15, r15
    jz .no
    movzx eax, byte [r12 + r15 - 1]
    cmp al, '>'
    je .set_child
    cmp al, '+'
    je .set_adj
    cmp al, '~'
    je .set_gen
    cmp al, ' '
    jbe .tc_dec
    jmp .comb_ready
.set_child:
    mov qword [rsp + 8], 1
    dec r15
    jmp .trim_comb
.set_adj:
    mov qword [rsp + 8], 2
    dec r15
    jmp .trim_comb
.set_gen:
    mov qword [rsp + 8], 3
    dec r15
    jmp .trim_comb
.tc_dec:
    dec r15
    jmp .trim_comb

.comb_ready:
    mov [rsp + 16], r15
    mov rax, [rsp + 8]
    cmp rax, 2
    je .match_adj
    cmp rax, 3
    je .match_gen

    mov rax, [rbx + DOC_NODES_PTR]
    mov rcx, [rsp]
    shl rcx, 7
    mov r14d, [rax + rcx + NODE_PARENT]
.anc_loop:
    test r14d, r14d
    js .no
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r14d
    shl rcx, 7
    cmp dword [rax + rcx + NODE_TYPE], NODE_ELEMENT
    jne .no                     ; Acid2: "* html" stops at NODE_DOCUMENT!
    mov rdi, rbx
    mov esi, r14d
    mov rdx, r12
    mov rcx, [rsp + 16]
    call css_selector_matches
    test eax, eax
    jnz .yes
    cmp qword [rsp + 8], 1
    je .no
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r14d
    shl rcx, 7
    mov r14d, [rax + rcx + NODE_PARENT]
    jmp .anc_loop

.match_adj:
    mov rdi, rbx
    mov esi, [rsp]
    call css_prev_elem_sibling
    test eax, eax
    js .no
    mov rdi, rbx
    mov esi, eax
    mov rdx, r12
    mov rcx, [rsp + 16]
    call css_selector_matches
    jmp .ret

.match_gen:
    mov r14d, [rsp]
.gen_loop:
    mov rdi, rbx
    mov esi, r14d
    call css_prev_elem_sibling
    test eax, eax
    js .no
    mov r14d, eax
    mov rdi, rbx
    mov esi, r14d
    mov rdx, r12
    mov rcx, [rsp + 16]
    call css_selector_matches
    test eax, eax
    jnz .yes
    jmp .gen_loop

.simple_only:
    mov rdi, rbx
    mov rsi, [rsp]
    mov rdx, r12
    mov rcx, r13
    call css_match_compound
    jmp .ret

.yes:
    mov eax, 1
    jmp .ret
.no:
    xor eax, eax
.ret:
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    dec dword [rel g_css_sel_depth]
    ret
.no_d:
    xor eax, eax
    ret

; ============================================================================
; Internal: css_apply_ua_defaults(rdi=doc, rsi=node_idx, rdx=node_ptr)
; Applies HTML5 User-Agent default styles BEFORE author CSS!
;  - [hidden] attribute -> DISPLAY_NONE (author CSS can override!)
;  - <template>, <source> -> DISPLAY_NONE
;  - <dialog> without open -> DISPLAY_NONE
;  - <code> / <pre> -> SFLAG_MONO
; ============================================================================
css_apply_ua_defaults:
    push rbx
    push r12
    push r13
    sub rsp, 24
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx

    mov eax, [r13 + NODE_TAG_ID]

    ; Hidden metadata / HTML5 template / source elements
    cmp eax, TAG_HEAD
    je .ua_none
    cmp eax, TAG_STYLE
    je .ua_none
    cmp eax, TAG_SCRIPT
    je .ua_none
    cmp eax, TAG_TITLE
    je .ua_none
    cmp eax, TAG_LINK
    je .ua_none
    cmp eax, TAG_TEMPLATE
    je .ua_none
    cmp eax, TAG_SOURCE
    je .ua_none
    cmp eax, TAG_NOSCRIPT
    je .ua_none
    cmp eax, TAG_SLOT
    je .ua_slot

    ; <dialog> without open attribute -> DISPLAY_NONE
    cmp eax, TAG_DIALOG
    je .ua_dialog

    ; Inline elements
    cmp eax, TAG_A
    je .ua_a
    cmp eax, TAG_SPAN
    je .ua_inline
    cmp eax, TAG_B
    je .ua_b
    cmp eax, TAG_I
    je .ua_i
    cmp eax, TAG_CODE
    je .ua_code
    cmp eax, TAG_LABEL
    je .ua_inline
    cmp eax, TAG_IMG
    je .ua_inline
    cmp eax, TAG_OBJECT
    je .ua_inline
    cmp eax, TAG_SVG
    je .ua_inline
    cmp eax, TAG_PICTURE
    je .ua_inline
    cmp eax, TAG_VIDEO
    je .ua_video
    cmp eax, TAG_INPUT
    je .ua_input
    cmp eax, TAG_BUTTON
    je .ua_button
    cmp eax, TAG_SELECT
    je .ua_button
    cmp eax, TAG_TEXTAREA
    je .ua_button
    cmp eax, TAG_BR
    je .ua_inline
    cmp eax, TAG_TH
    je .ua_th
    cmp eax, TAG_TD
    je .ua_inline
    cmp eax, TAG_UNKNOWN
    je .ua_unknown_tag

    ; Block elements default
    mov byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_BLOCK

    cmp eax, TAG_BODY
    je .ua_body
    cmp eax, TAG_H1
    je .ua_h1
    cmp eax, TAG_H2
    je .ua_h2
    cmp eax, TAG_H3
    je .ua_h3
    cmp eax, TAG_H4
    je .ua_h46
    cmp eax, TAG_H5
    je .ua_h46
    cmp eax, TAG_H6
    je .ua_h46
    cmp eax, TAG_P
    je .ua_p
    cmp eax, TAG_CENTER
    je .ua_center
    cmp eax, TAG_UL
    je .ua_list
    cmp eax, TAG_OL
    je .ua_list
    cmp eax, TAG_LI
    je .ua_li
    cmp eax, TAG_PRE
    je .ua_pre
    cmp eax, TAG_BLOCKQUOTE
    je .ua_bq
    cmp eax, TAG_HR
    je .ua_hr
    cmp eax, TAG_TABLE
    je .ua_table
    jmp .chk_hidden_attr

.ua_dialog:
    mov byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_BLOCK
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel cs_attr_open]
    mov ecx, 4
    xor r8d, r8d
    xor r9d, r9d
    call dom_get_attr
    test eax, eax
    jnz .chk_hidden_attr
    mov byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_NONE
    jmp .done

.ua_table:
    mov byte [r13 + NODE_STYLE_ALIGN], ALIGN_LEFT
    jmp .chk_hidden_attr

.ua_none:
    mov byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_NONE
    jmp .done

.ua_slot:
    mov byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_CONTENTS
    jmp .chk_hidden_attr

.ua_inline:
    mov byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_INLINE
    jmp .chk_hidden_attr

.ua_unknown_tag:
    ; HTML5 spec: unknown/phrasing elements (<time>, <abbr>, <small>, <mark>, etc.) default to DISPLAY_INLINE,
    ; while standard HTML5 block/table-group tags (aside, figure, figcaption, dl, dt, dd, fieldset, address,
    ; hgroup, search, thead, tbody, tfoot, caption) default to DISPLAY_BLOCK!
    mov rdi, [r13 + NODE_TEXT_PTR]
    mov rsi, [r13 + NODE_TEXT_LEN]
    test rdi, rdi
    jz .ua_inline
    test rsi, rsi
    jle .ua_inline
    cmp rsi, 2
    jne .uau_3
    mov ax, [rdi]
    or ax, 0x2020
    cmp ax, 0x6C64              ; "dl"
    je .uau_blk
    cmp ax, 0x7464              ; "dt"
    je .uau_blk
    cmp ax, 0x6464              ; "dd"
    je .uau_blk
    jmp .ua_inline
.uau_3:
    cmp rsi, 5
    jne .uau_6
    mov eax, [rdi]
    or eax, 0x20202020
    mov cl, [rdi + 4]
    or cl, 0x20
    cmp eax, 0x64697361         ; "asid" + 'e'
    jne .uau_th
    cmp cl, 'e'
    je .uau_blk
.uau_th:
    cmp eax, 0x61656874         ; "thea" + 'd'
    jne .uau_tb
    cmp cl, 'd'
    je .uau_blk
.uau_tb:
    cmp eax, 0x646F6274         ; "tbod" + 'y'
    jne .uau_tf
    cmp cl, 'y'
    je .uau_blk
.uau_tf:
    cmp eax, 0x6F6F6674         ; "tfoo" + 't'
    jne .ua_inline
    cmp cl, 't'
    je .uau_blk
    jmp .ua_inline
.uau_6:
    cmp rsi, 6
    jne .uau_7
    mov eax, [rdi]
    or eax, 0x20202020
    cmp eax, 0x75676966         ; "figu" (figure)
    je .uau_blk
    cmp eax, 0x72616573         ; "sear" (search)
    je .uau_blk
    cmp eax, 0x6F726768         ; "hgro" (hgroup)
    je .uau_blk
    jmp .ua_inline
.uau_7:
    cmp rsi, 7
    jne .uau_8
    mov eax, [rdi]
    or eax, 0x20202020
    cmp eax, 0x72646461         ; "addr" (address)
    je .uau_blk
    cmp eax, 0x74706163         ; "capt" (caption)
    je .uau_blk
    jmp .ua_inline
.uau_8:
    cmp rsi, 8
    jne .uau_10
    mov eax, [rdi]
    or eax, 0x20202020
    cmp eax, 0x6C656966         ; "fiel" (fieldset)
    je .uau_blk
    jmp .ua_inline
.uau_10:
    cmp rsi, 10
    jne .ua_inline
    mov eax, [rdi]
    or eax, 0x20202020
    cmp eax, 0x61636769         ; nope: "figc" = 0x63676966
    je .uau_blk
    cmp eax, 0x63676966         ; "figc" (figcaption)
    je .uau_blk
    jmp .ua_inline
.uau_blk:
    mov byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_BLOCK
    jmp .chk_hidden_attr

.ua_video:
    mov byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_INLINE_BLOCK
    jmp .chk_hidden_attr

.ua_a:
    mov byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_INLINE
    mov dword [r13 + NODE_STYLE_FG], 0xFF0969DA
    or byte [r13 + NODE_STYLE_FLAGS], SFLAG_HAS_FG | SFLAG_UNDERLINE
    jmp .chk_hidden_attr

.ua_b:
    mov byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_INLINE
    mov byte [r13 + NODE_STYLE_WEIGHT], 1
    jmp .chk_hidden_attr

.ua_i:
    mov byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_INLINE
    mov byte [r13 + NODE_STYLE_ITALIC], 1
    jmp .chk_hidden_attr

.ua_code:
    mov byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_INLINE
    mov dword [r13 + NODE_STYLE_BG], 0xFFF0F2F5
    mov dword [r13 + NODE_STYLE_FG], 0xFF0F172A
    or byte [r13 + NODE_STYLE_FLAGS], SFLAG_HAS_BG | SFLAG_HAS_FG | SFLAG_MONO
    jmp .chk_hidden_attr

.ua_th:
    mov byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_INLINE
    mov byte [r13 + NODE_STYLE_WEIGHT], 1
    jmp .chk_hidden_attr

.ua_input:
    mov byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_INLINE
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel cs_attr_type]
    mov ecx, 4
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .chk_hidden_attr
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    lea rdx, [rel cs_val_hidden]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .ua_none
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    lea rdx, [rel cs_val_submit]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .ua_button
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    lea rdx, [rel cs_val_button]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .ua_button
    jmp .chk_hidden_attr

.ua_button:
    mov byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_INLINE_BLOCK
    mov dword [r13 + NODE_STYLE_P_TOP], 6
    mov dword [r13 + NODE_STYLE_P_BOT], 6
    mov dword [r13 + NODE_STYLE_P_LEFT], 12
    mov dword [r13 + NODE_STYLE_P_RIGHT], 12
    jmp .chk_hidden_attr

.ua_body:
    mov dword [r13 + NODE_STYLE_BG], 0xFFFFFFFF
    mov dword [r13 + NODE_STYLE_FG], 0xFF1F2328
    or byte [r13 + NODE_STYLE_FLAGS], SFLAG_HAS_BG | SFLAG_HAS_FG
    mov dword [r13 + NODE_STYLE_M_TOP], 12
    mov dword [r13 + NODE_STYLE_M_BOT], 12
    mov dword [r13 + NODE_STYLE_M_LEFT], 12
    mov dword [r13 + NODE_STYLE_M_RIGHT], 12
    jmp .chk_hidden_attr

.ua_h1:
    mov byte [r13 + NODE_STYLE_WEIGHT], 1
    mov byte [r13 + NODE_STYLE_SCALE], 2
    mov dword [r13 + NODE_STYLE_M_TOP], 14
    mov dword [r13 + NODE_STYLE_M_BOT], 10
    jmp .chk_hidden_attr

.ua_h2:
    mov byte [r13 + NODE_STYLE_WEIGHT], 1
    mov byte [r13 + NODE_STYLE_SCALE], 1
    mov dword [r13 + NODE_STYLE_M_TOP], 14
    mov dword [r13 + NODE_STYLE_M_BOT], 8
    jmp .chk_hidden_attr

.ua_h3:
    mov byte [r13 + NODE_STYLE_WEIGHT], 1
    mov byte [r13 + NODE_STYLE_SCALE], 1
    mov dword [r13 + NODE_STYLE_M_TOP], 12
    mov dword [r13 + NODE_STYLE_M_BOT], 6
    jmp .chk_hidden_attr

.ua_h46:
    mov byte [r13 + NODE_STYLE_WEIGHT], 1
    mov byte [r13 + NODE_STYLE_SCALE], 1
    mov dword [r13 + NODE_STYLE_M_TOP], 10
    mov dword [r13 + NODE_STYLE_M_BOT], 4
    jmp .chk_hidden_attr

.ua_p:
    mov dword [r13 + NODE_STYLE_M_TOP], 6
    mov dword [r13 + NODE_STYLE_M_BOT], 10
    jmp .chk_hidden_attr

.ua_center:
    mov byte [r13 + NODE_STYLE_ALIGN], ALIGN_CENTER
    jmp .chk_hidden_attr

.ua_list:
    mov dword [r13 + NODE_STYLE_M_TOP], 6
    mov dword [r13 + NODE_STYLE_M_BOT], 8
    mov dword [r13 + NODE_STYLE_P_LEFT], 24
    jmp .chk_hidden_attr

.ua_li:
    mov dword [r13 + NODE_STYLE_M_BOT], 4
    jmp .chk_hidden_attr

.ua_pre:
    mov dword [r13 + NODE_STYLE_BG], 0xFFF3F4F6
    mov dword [r13 + NODE_STYLE_BORDER_COL], 0xFFD0D7DE
    or byte [r13 + NODE_STYLE_FLAGS], SFLAG_HAS_BG | SFLAG_HAS_BORDER | SFLAG_MONO
    mov dword [r13 + NODE_STYLE_P_TOP], 10
    mov dword [r13 + NODE_STYLE_P_BOT], 10
    mov dword [r13 + NODE_STYLE_P_LEFT], 10
    mov dword [r13 + NODE_STYLE_P_RIGHT], 10
    mov dword [r13 + NODE_STYLE_M_TOP], 8
    mov dword [r13 + NODE_STYLE_M_BOT], 8
    jmp .chk_hidden_attr

.ua_bq:
    mov dword [r13 + NODE_STYLE_BG], 0xFFF8FAFC
    mov dword [r13 + NODE_STYLE_FG], 0xFF475569
    or byte [r13 + NODE_STYLE_FLAGS], SFLAG_HAS_BG | SFLAG_HAS_FG
    mov dword [r13 + NODE_STYLE_P_LEFT], 14
    mov dword [r13 + NODE_STYLE_P_TOP], 6
    mov dword [r13 + NODE_STYLE_P_BOT], 6
    mov dword [r13 + NODE_STYLE_M_TOP], 8
    mov dword [r13 + NODE_STYLE_M_BOT], 8
    jmp .chk_hidden_attr

.ua_hr:
    mov dword [r13 + NODE_STYLE_M_TOP], 10
    mov dword [r13 + NODE_STYLE_M_BOT], 10

.chk_hidden_attr:
    ; HTML5 [hidden] UA rule: sets DISPLAY_NONE BEFORE author CSS so author CSS can override!
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel cs_attr_hidden]
    mov ecx, 6
    xor r8d, r8d
    xor r9d, r9d
    call dom_get_attr
    test eax, eax
    jz .done
    mov byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_NONE

.done:
    add rsp, 24
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _css_build_node_cls_mask(rdi=doc, esi=node_idx) -> rax = 64-bit class bloom mask
; ============================================================================
_css_build_node_cls_mask:
    push rbx
    push r12
    push r13
    sub rsp, 16
    lea rdx, [rel cs_attr_class]
    mov ecx, 5
    lea r8, [rsp + 0]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .zero
    mov r12, [rsp + 0]
    mov r13, [rsp + 8]
    xor rbx, rbx                ; mask = 0
    xor r8, r8                  ; pos = 0
.loop:
    cmp r8, r13
    jae .ret_mask
    cmp byte [r12 + r8], ' '
    jbe .inc
    mov r9, r8
.scan:
    cmp r8, r13
    jae .hash
    cmp byte [r12 + r8], ' '
    jbe .hash
    inc r8
    jmp .scan
.hash:
    push r8
    lea rdi, [r12 + r9]
    mov rsi, r8
    sub rsi, r9
    call _css_hash_exact
    pop r8
    mov ecx, eax
    and ecx, 63
    mov rax, 1
    shl rax, cl
    or rbx, rax
    jmp .loop
.inc:
    inc r8
    jmp .loop
.ret_mask:
    mov rax, rbx
    jmp .done
.zero:
    xor eax, eax
.done:
    add rsp, 16
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: css_style_subtree(rdi=doc, rsi=node_idx, edx=parent_idx, ecx=depth)
; Top-down DFS cascade with:
;  - Scoped CSS custom property push/unwind
;  - Closed <details> child hiding (except <summary>)
;  - 64-bit class bloom + tag + id fast rule filtering
;  - Exact (RULE_SPEC, RULE_ORDER) insertion-sorted cascade!
;  - Custom-property pre-pass (--*), normal pass, inline normal, !important pass, inline !important
;  - sr-only (overflow:hidden + 1px x 1px) + Acid2 border/min-max-height finalization!
; ============================================================================
%define CSS_MAX_MATCHED     256

css_style_subtree:
    cmp ecx, 256
    jae .depth_ret
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; Frame: 1128 bytes (5 saved regs + rbp = 48; 48 + 1128 = 1176? Wait: push rbp -> aligned!
    ; 5 pushes = 40 -> need sub rsp = 16*k + 8 -> 1128 = 70*16 + 8 -> 16-byte aligned!)
    sub rsp, 1128
    ; Locals:
    ; [rsp+0]    = vp (inline style ptr / temp attr ptr)
    ; [rsp+8]    = vl (inline style len / temp attr len)
    ; [rsp+16]   = parent_hidden (qword)
    ; [rsp+24]   = has_inline (qword)
    ; [rsp+32]   = depth (dword)
    ; [rsp+36]   = saved_var_count (dword)
    ; [rsp+40]   = matched_count (dword)
    ; [rsp+44]   = node_has_id (dword)
    ; [rsp+48]   = node_cls_mask (qword)
    ; [rsp+56]   = node_tag_id (dword)
    ; [rsp+60]   = pad
    ; [rsp+64..1087] = matched_rules[256] (dwords, 1024 bytes)
    ; [rsp+1088] = saved_cur_node (dword)
    ; [rsp+1096] = saved_cur_ext (qword)
    ; [rsp+1104] = saved_cur_parent (qword)
    ; [rsp+1112] = saved_cur_pext (qword)

    mov rbx, rdi                ; doc
    mov r12d, esi               ; node_idx
    mov r13d, edx               ; parent_idx
    mov [rsp + 32], ecx         ; depth
    mov qword [rsp + 16], 0
    mov qword [rsp + 24], 0
    mov dword [rsp + 40], 0
    mov eax, [rel g_css_var_count]
    mov [rsp + 36], eax         ; saved_var_count

    ; Save outer node/ext/parent context for clean recursion
    mov eax, [rel g_css_cur_node]
    mov [rsp + 1088], eax
    mov rax, [rel g_css_cur_ext]
    mov [rsp + 1096], rax
    mov rax, [rel g_css_cur_parent]
    mov [rsp + 1104], rax
    mov rax, [rel g_css_cur_pext]
    mov [rsp + 1112], rax

    test r12d, r12d
    js .done
    cmp r12d, [rbx + DOC_NODE_COUNT]
    jae .done

    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r12d
    shl rcx, 7
    lea r14, [rax + rcx]        ; node_ptr

    ; Reset computed style fields
    mov dword [r14 + NODE_STYLE_FG], 0xFF1F2328
    mov dword [r14 + NODE_STYLE_BG], 0
    mov byte [r14 + NODE_STYLE_DISPLAY], DISPLAY_BLOCK
    mov byte [r14 + NODE_STYLE_WEIGHT], 0
    mov byte [r14 + NODE_STYLE_ITALIC], 0
    mov byte [r14 + NODE_STYLE_ALIGN], ALIGN_LEFT
    mov byte [r14 + NODE_STYLE_SCALE], 1
    mov byte [r14 + NODE_STYLE_FLAGS], 0
    mov byte [r14 + NODE_STYLE_FLEX_DIR], 0
    mov byte [r14 + NODE_STYLE_FLEX_JUST], 0
    mov byte [r14 + NODE_STYLE_FLEX_ALIGN], 0
    mov byte [r14 + NODE_STYLE_FLEX_GROW], 0
    mov byte [r14 + NODE_STYLE_RADIUS], 0
    mov byte [r14 + NODE_STYLE_FLEX_GAP], 0
    mov dword [r14 + NODE_STYLE_BORDER_COL], 0
    mov dword [r14 + NODE_STYLE_M_TOP], 0
    mov dword [r14 + NODE_STYLE_M_BOT], 0
    mov dword [r14 + NODE_STYLE_M_LEFT], 0
    mov dword [r14 + NODE_STYLE_M_RIGHT], 0
    mov dword [r14 + NODE_STYLE_P_TOP], 0
    mov dword [r14 + NODE_STYLE_P_BOT], 0
    mov dword [r14 + NODE_STYLE_P_LEFT], 0
    mov dword [r14 + NODE_STYLE_P_RIGHT], 0
    and dword [r14 + NODE_FLAGS], ~(NFLAG_HIDDEN | NFLAG_POS_FIXED | NFLAG_POS_STICKY | NFLAG_POS_ABS | NFLAG_POS_REL | NFLAG_OVERFLOW_HIDDEN | NFLAG_BOX_BORDER | NFLAG_HAS_SHADOW | NFLAG_FLOAT_LEFT | NFLAG_FLOAT_RIGHT | NFLAG_CLEAR_BOTH | NFLAG_NOWRAP | NFLAG_SR_ONLY)
    mov byte [r14 + NODE_GRID_COLS_OFF], 0
    mov byte [r14 + NODE_OPACITY_OFF], 0

    ; Bind active node & CssExt
    mov [rel g_css_cur_node], r12d
    mov [rel g_css_cur_node_ptr], r14
    mov edi, r12d
    call css_get_ext
    mov [rel g_css_cur_ext], rax
    test rax, rax
    jz .no_ext_init
    mov dword [rax + CE_FONT_SIZE], 16
    mov byte [rax + CE_FLEX_SHRINK], 0xFF   ; default shrink = 1
.no_ext_init:
    mov qword [rel g_css_cur_parent], 0
    mov qword [rel g_css_cur_pext], 0
    mov rax, [rbx + DOC_NODES_PTR]

    ; 1. Inherit from parent
    test r13d, r13d
    js .after_inherit
    movsxd rcx, r13d
    shl rcx, 7
    lea r15, [rax + rcx]        ; parent_ptr
    mov [rel g_css_cur_parent], r15
    mov ecx, [r15 + NODE_STYLE_FG]
    mov [r14 + NODE_STYLE_FG], ecx
    mov cl, [r15 + NODE_STYLE_WEIGHT]
    mov [r14 + NODE_STYLE_WEIGHT], cl
    mov cl, [r15 + NODE_STYLE_ITALIC]
    mov [r14 + NODE_STYLE_ITALIC], cl
    mov cl, [r15 + NODE_STYLE_ALIGN]
    mov [r14 + NODE_STYLE_ALIGN], cl
    mov cl, [r15 + NODE_STYLE_SCALE]
    mov [r14 + NODE_STYLE_SCALE], cl
    mov cl, [r15 + NODE_STYLE_FLAGS]
    and cl, (SFLAG_UNDERLINE | SFLAG_MONO | SFLAG_UPPERCASE | SFLAG_STRIKE)
    mov [r14 + NODE_STYLE_FLAGS], cl
    mov ecx, [r15 + NODE_FLAGS]
    and ecx, NFLAG_NOWRAP
    or [r14 + NODE_FLAGS], ecx

    mov edi, r13d
    call css_get_ext
    mov [rel g_css_cur_pext], rax
    test rax, rax
    jz .inh_disp
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .inh_disp
    mov ecx, [rax + CE_FONT_SIZE]
    test ecx, ecx
    jz .inh_lh
    mov [r8 + CE_FONT_SIZE], ecx
.inh_lh:
    mov ecx, [rax + CE_LINE_HEIGHT]
    mov [r8 + CE_LINE_HEIGHT], ecx
    mov ecx, [rax + CE_LETTER_SP]
    mov [r8 + CE_LETTER_SP], ecx
    mov ecx, [rax + CE_FONT_WEIGHT]
    mov [r8 + CE_FONT_WEIGHT], ecx
    mov ecx, [rax + CE_TEXT_DEC]
    and ecx, 0x38               ; text-transform bits
    or [r8 + CE_TEXT_DEC], ecx
    mov cl, [rax + CE_EXTRA_FLAGS]
    and cl, CEEF_NOWRAP
    or [r8 + CE_EXTRA_FLAGS], cl
    mov ecx, [rax + CE_POS_MASK]
    and ecx, (CEPM_VIS_HIDDEN | CEPM_LIST_NONE | CEPM_WS_PRE | CEPM_WS_NOWRAP | CEPM_SERIF)
    or [r8 + CE_POS_MASK], ecx

.inh_disp:
    cmp byte [r15 + NODE_STYLE_DISPLAY], DISPLAY_NONE
    jne .chk_closed_details
    mov qword [rsp + 16], 1
    jmp .after_inherit

.chk_closed_details:
    ; HTML5 <details> without open attribute hides all direct children except <summary>!
    cmp dword [r15 + NODE_TYPE], NODE_ELEMENT
    jne .after_inherit
    cmp dword [r15 + NODE_TAG_ID], TAG_DETAILS
    jne .after_inherit
    ; If current child IS <summary>, keep visible!
    cmp dword [r14 + NODE_TYPE], NODE_ELEMENT
    jne .det_chk_open
    cmp dword [r14 + NODE_TAG_ID], TAG_SUMMARY
    je .after_inherit
.det_chk_open:
    mov rdi, rbx
    mov esi, r13d               ; parent <details>
    lea rdx, [rel cs_attr_open]
    mov ecx, 4
    xor r8d, r8d
    xor r9d, r9d
    call dom_get_attr
    test eax, eax
    jnz .after_inherit          ; has open -> visible!
    mov qword [rsp + 16], 1     ; closed <details> -> hide child!

.after_inherit:
    mov eax, [r14 + NODE_TYPE]
    cmp eax, NODE_TEXT
    je .style_text
    cmp eax, NODE_DOCUMENT
    je .recurse

    ; NODE_ELEMENT
    cmp qword [rsp + 16], 1
    je .force_hidden

    ; 2. Apply HTML5 UA defaults (includes [hidden], <template>, <dialog>, <code>/<pre> SFLAG_MONO)
    mov rdi, rbx
    mov esi, r12d
    mov rdx, r14
    call css_apply_ua_defaults

    ; 3. Collect ALL matching rules in a single fast-filtered pass!
    mov eax, [rbx + DOC_CSS_RULE_COUNT]
    cmp eax, [rel g_css_rule_start]
    jbe .after_rules

    mov eax, [r14 + NODE_TAG_ID]
    mov [rsp + 56], eax
    mov rdi, rbx
    mov esi, r12d
    call _css_build_node_cls_mask
    mov [rsp + 48], rax         ; node_cls_mask
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel cs_attr_id]
    mov ecx, 2
    xor r8d, r8d
    xor r9d, r9d
    call dom_get_attr
    mov [rsp + 44], eax         ; node_has_id

    mov r15, [rbx + DOC_CSS_RULES_PTR]
    mov ecx, [rel g_css_rule_start] ; rule_idx = g_css_rule_start
.collect_loop:
    cmp ecx, [rbx + DOC_CSS_RULE_COUNT]
    jae .sort_matched
    imul r8, rcx, RULE_SIZE
    add r8, r15                 ; rule_ptr

    ; Fast filter 1: required tag
    mov eax, [r8 + RULE_TAG_REQ]
    test eax, eax
    jz .cf_cls
    cmp eax, [rsp + 56]
    jne .cf_next
.cf_cls:
    ; Fast filter 2: 64-bit class bloom mask
    mov rax, [r8 + RULE_CLS_MASK]
    test rax, rax
    jz .cf_id
    mov rdx, rax
    and rdx, [rsp + 48]
    cmp rdx, rax
    jne .cf_next
.cf_id:
    ; Fast filter 3: requires id attribute
    test dword [r8 + RULE_FLAGS], RFLAG_REQ_ID
    jz .cf_full
    cmp dword [rsp + 44], 0
    je .cf_next

.cf_full:
    push rcx
    push r8
    test dword [r8 + RULE_PSEUDO], 4
    jnz .cf_pdesc
    mov rdi, rbx
    mov esi, r12d
    mov rdx, [r8 + RULE_SEL_PTR]
    mov ecx, [r8 + RULE_SEL_LEN]
    call css_selector_matches
    jmp .cf_res
.cf_pdesc:
    ; Walk strict ancestors for implied universal descendant before ::before/::after (Acid2 "A :after")
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rdx, r12d
    shl rdx, 7
    mov esi, [rax + rdx + NODE_PARENT]
.cf_pd_l:
    test esi, esi
    js .cf_pd_no
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rdx, esi
    shl rdx, 7
    cmp dword [rax + rdx + NODE_TYPE], NODE_ELEMENT
    jne .cf_pd_no
    push rsi
    mov r8, [rsp + 8]           ; saved rule_ptr
    mov rdi, rbx
    mov rdx, [r8 + RULE_SEL_PTR]
    mov ecx, [r8 + RULE_SEL_LEN]
    call css_selector_matches
    pop rsi
    test eax, eax
    jnz .cf_res
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rdx, esi
    shl rdx, 7
    mov esi, [rax + rdx + NODE_PARENT]
    jmp .cf_pd_l
.cf_pd_no:
    xor eax, eax
.cf_res:
    pop r8
    pop rcx
    test eax, eax
    jz .cf_next
    mov eax, [rsp + 40]
    cmp eax, CSS_MAX_MATCHED
    jae .cf_next
    mov [rsp + 64 + rax*4], ecx
    inc dword [rsp + 40]
.cf_next:
    inc ecx
    jmp .collect_loop

.sort_matched:
    ; Insertion-sort matched_rules[0..m_cnt-1] by (RULE_SPEC, RULE_ORDER) ascending!
    mov ecx, [rsp + 40]
    cmp ecx, 2
    jb .apply_var_pass
    mov r8d, 1                  ; i = 1
.ins_outer:
    cmp r8d, ecx
    jae .apply_var_pass
    mov r9d, [rsp + 64 + r8*4]  ; key_idx
    imul rax, r9, RULE_SIZE
    mov r10d, [r15 + rax + RULE_SPEC]
    mov r11d, [r15 + rax + RULE_ORDER]
    movsxd rax, r8d
    dec rax                     ; j = i - 1 (64-bit signed!)
.ins_inner:
    test rax, rax
    js .ins_place
    mov edx, [rsp + 64 + rax*4]
    imul rsi, rdx, RULE_SIZE
    mov edi, [r15 + rsi + RULE_SPEC]
    cmp edi, r10d
    jb .ins_place
    ja .ins_shift
    cmp [r15 + rsi + RULE_ORDER], r11d
    jbe .ins_place
.ins_shift:
    mov [rsp + 64 + rax*4 + 4], edx
    dec rax
    jmp .ins_inner
.ins_place:
    mov [rsp + 64 + rax*4 + 4], r9d
    inc r8d
    jmp .ins_outer

.apply_var_pass:
    ; Pass 3a: Apply custom properties (--*) from all matched rules FIRST so var() works on same node!
    xor ecx, ecx
.vp_loop:
    cmp ecx, [rsp + 40]
    jae .apply_normal_pass
    mov eax, [rsp + 64 + rcx*4]
    imul r8, rax, RULE_SIZE
    add r8, r15
    test dword [r8 + RULE_PSEUDO], 3
    jnz .vp_next
    push rcx
    mov rdi, r14
    mov rsi, [r8 + RULE_DECL_PTR]
    mov edx, [r8 + RULE_DECL_LEN]
    mov ecx, 3                  ; imp_mode = 3 (--* custom properties only)
    call css_apply_decls_mode
    pop rcx
.vp_next:
    inc ecx
    jmp .vp_loop

.apply_normal_pass:
    ; Also pre-apply any inline style="--x: ..." custom props before normal rules?
    ; First check inline style attribute so we know if inline exists (and apply its --* vars!)
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel cs_attr_style]
    mov ecx, 5
    lea r8, [rsp + 0]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .norm_rules
    mov qword [rsp + 24], 1
    mov rdi, r14
    mov rsi, [rsp + 0]
    mov rdx, [rsp + 8]
    mov ecx, 3                  ; inline --* vars
    call css_apply_decls_mode

.norm_rules:
    ; Pass 3b: Apply normal declarations from sorted matched_rules
    xor ecx, ecx
.np_loop:
    cmp ecx, [rsp + 40]
    jae .after_rules
    mov eax, [rsp + 64 + rcx*4]
    imul r8, rax, RULE_SIZE
    add r8, r15
    mov edx, [r8 + RULE_PSEUDO]
    and edx, 3
    test edx, edx
    jnz .np_pseudo
    push rcx
    mov rdi, r14
    mov rsi, [r8 + RULE_DECL_PTR]
    mov edx, [r8 + RULE_DECL_LEN]
    xor ecx, ecx                ; imp_mode = 0 (normal)
    call css_apply_decls_mode
    pop rcx
    jmp .np_next
.np_pseudo:
    push rcx
    mov rdi, r14
    mov rsi, [rel g_css_cur_ext]
    ; edx = pseudo (1 or 2)
    mov rcx, [r8 + RULE_DECL_PTR]
    mov r8d, [r8 + RULE_DECL_LEN]
    call css_apply_pseudo_decls
    pop rcx
.np_next:
    inc ecx
    jmp .np_loop

.after_rules:
    ; 3c. Legacy HTML bgcolor="..." attribute
    sub rsp, 16
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel cs_attr_bgcolor]
    mov ecx, 7
    lea r8, [rsp + 0]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .chk_align_attr
    mov rdi, [rsp + 0]
    mov rsi, [rsp + 8]
    lea rdx, [r14 + NODE_STYLE_BG]
    call css_parse_color
    test eax, eax
    jz .chk_align_attr
    or byte [r14 + NODE_STYLE_FLAGS], SFLAG_HAS_BG

.chk_align_attr:
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel cs_attr_align]
    mov ecx, 5
    lea r8, [rsp + 0]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .after_leg_attrs
    mov rdi, [rsp + 0]
    mov rsi, [rsp + 8]
    lea rdx, [rel cv_center]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jz .after_leg_attrs
    mov byte [r14 + NODE_STYLE_ALIGN], ALIGN_CENTER
.after_leg_attrs:
    add rsp, 16

    ; 4. Inline style="..." attribute (normal pass)
    cmp qword [rsp + 24], 0
    jne .apply_inline_norm
    ; If there were 0 rules, we didn't fetch inline style yet
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel cs_attr_style]
    mov ecx, 5
    lea r8, [rsp + 0]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .important_pass
    mov qword [rsp + 24], 1
    mov rdi, r14
    mov rsi, [rsp + 0]
    mov rdx, [rsp + 8]
    mov ecx, 3                  ; inline --* vars
    call css_apply_decls_mode
.apply_inline_norm:
    mov rdi, r14
    mov rsi, [rsp + 0]
    mov rdx, [rsp + 8]
    xor ecx, ecx                ; normal inline declarations
    call css_apply_decls_mode

.important_pass:
    ; 5. Apply !important stylesheet rules (sorted by exact specificity + order!)
    cmp dword [rsp + 40], 0
    je .inline_imp
    mov r15, [rbx + DOC_CSS_RULES_PTR]
    xor ecx, ecx
.ip_loop:
    cmp ecx, [rsp + 40]
    jae .inline_imp
    mov eax, [rsp + 64 + rcx*4]
    imul r8, rax, RULE_SIZE
    add r8, r15
    test dword [r8 + RULE_FLAGS], RFLAG_HAS_IMP
    jz .ip_next
    test dword [r8 + RULE_PSEUDO], 3
    jnz .ip_next
    push rcx
    mov rdi, r14
    mov rsi, [r8 + RULE_DECL_PTR]
    mov edx, [r8 + RULE_DECL_LEN]
    mov ecx, 1                  ; imp_mode = 1 (!important)
    call css_apply_decls_mode
    pop rcx
.ip_next:
    inc ecx
    jmp .ip_loop

.inline_imp:
    cmp qword [rsp + 24], 0
    je .finalize_elem
    mov rdi, r14
    mov rsi, [rsp + 0]
    mov rdx, [rsp + 8]
    mov ecx, 1
    call css_apply_decls_mode

.finalize_elem:
    mov r8, [rel g_css_cur_ext]
    test r8, r8
    jz .fin_disp

    ; CSS line-height inheritance: if this element set a larger font-size without an explicit
    ; line-height, never inherit a smaller ancestor pixel line-height (prevents big heading overlap)!
    test dword [r8 + CE_POS_MASK], CEPM_LH_SET
    jnz .fin_lh_ok
    mov eax, [r8 + CE_LINE_HEIGHT]
    test eax, eax
    jle .fin_lh_ok
    mov ecx, [r8 + CE_FONT_SIZE]
    cmp eax, ecx
    jge .fin_lh_ok
    mov dword [r8 + CE_LINE_HEIGHT], 0
.fin_lh_ok:

    ; Finalize CSS2.1 per-side border widths/styles/colors on CssExt
    mov r9d, [r8 + CE_BDR_STYLE_MASK]
    xor ecx, ecx
    xor r10d, r10d
.fin_bdr_loop:
    cmp ecx, 4
    jae .fin_bdr_done
    mov eax, 16
    shl eax, cl
    test r9d, eax
    jz .fin_bdr_next
    mov eax, 1
    shl eax, cl
    test r9d, eax
    jnz .fin_bdr_vis
    mov dword [r8 + CE_BT_W + rcx*4], 0
    jmp .fin_bdr_next
.fin_bdr_vis:
    mov eax, 256
    shl eax, cl
    test r9d, eax
    jnz .fin_bdr_chk_w
    mov eax, [r14 + NODE_STYLE_FG]
    mov [r8 + CE_BT_COL + rcx*4], eax
.fin_bdr_chk_w:
    cmp dword [r8 + CE_BT_W + rcx*4], 0
    jle .fin_bdr_next
    mov r10d, 1
.fin_bdr_next:
    inc ecx
    jmp .fin_bdr_loop
.fin_bdr_done:
    ; CSS2.1 §10.7: min-height overrides max-height
    mov eax, [r8 + CE_MIN_H]
    test eax, eax
    jle .fin_chk_bw
    mov ecx, [r8 + CE_MAX_H]
    test ecx, ecx
    jle .fin_chk_bw
    cmp eax, ecx
    jle .fin_chk_bw
    mov [r8 + CE_MAX_H], eax
.fin_chk_bw:
    test r10d, r10d
    jz .fin_sr_only
    or byte [r14 + NODE_STYLE_FLAGS], SFLAG_HAS_BORDER

.fin_sr_only:
    ; Update root rem unit from <html> computed font-size (CSS Values Level 3)
    cmp dword [r14 + NODE_TAG_ID], TAG_HTML
    jne .fin_chk_sr
    mov eax, [r8 + CE_FONT_SIZE]
    cmp eax, 6
    jl .fin_chk_sr
    cmp eax, 64
    jle .fin_set_rem
    mov eax, 64
.fin_set_rem:
    mov [rel g_css_root_font_px], eax
.fin_chk_sr:
    ; Visually-hidden (sr-only) detection: overflow:hidden AND 0 < width <= 1px AND 0 < height <= 1px
    test dword [r14 + NODE_FLAGS], NFLAG_OVERFLOW_HIDDEN
    jz .fin_disp
    mov eax, [r8 + CE_WIDTH]
    cmp eax, 1
    jne .fin_disp
    mov eax, [r8 + CE_HEIGHT]
    cmp eax, 1
    jne .fin_disp
    or dword [r14 + NODE_FLAGS], NFLAG_SR_ONLY
    or byte [r8 + CE_EXTRA_FLAGS], CEEF_SR_ONLY

.fin_disp:
    ; CSS2.1 §9.7: floated or abs/fixed inline elements compute to block
    ; CSS Display Level 3 §2.7: direct children of flex/grid containers (through display:contents)
    ; blockify inline -> block AND inline-flex -> flex!
    movzx eax, byte [r14 + NODE_STYLE_DISPLAY]
    cmp eax, DISPLAY_INLINE
    je .fin_chk_blk
    cmp eax, DISPLAY_INLINE_FLEX
    jne .fin_hid
.fin_chk_blk:
    mov eax, [r14 + NODE_FLAGS]
    test eax, (NFLAG_FLOAT_LEFT | NFLAG_FLOAT_RIGHT | NFLAG_POS_ABS | NFLAG_POS_FIXED)
    jnz .fin_blockify
    mov rcx, [rel g_css_cur_parent]
    mov edx, 8
.fin_blk_anc:
    test rcx, rcx
    jz .fin_hid
    test edx, edx
    jz .fin_hid
    movzx eax, byte [rcx + NODE_STYLE_DISPLAY]
    cmp eax, DISPLAY_FLEX
    je .fin_blockify
    cmp eax, DISPLAY_INLINE_FLEX
    je .fin_blockify
    cmp eax, DISPLAY_GRID
    je .fin_blockify
    cmp eax, DISPLAY_CONTENTS
    jne .fin_hid
    mov eax, [rcx + NODE_PARENT]
    test eax, eax
    js .fin_hid
    movsxd rcx, eax
    shl rcx, 7
    add rcx, [rbx + DOC_NODES_PTR]
    dec edx
    jmp .fin_blk_anc
.fin_blockify:
    cmp byte [r14 + NODE_STYLE_DISPLAY], DISPLAY_INLINE_FLEX
    jne .fin_blk_b
    mov byte [r14 + NODE_STYLE_DISPLAY], DISPLAY_FLEX
    jmp .fin_hid
.fin_blk_b:
    mov byte [r14 + NODE_STYLE_DISPLAY], DISPLAY_BLOCK
.fin_hid:
    cmp byte [r14 + NODE_STYLE_DISPLAY], DISPLAY_NONE
    jne .recurse
    or dword [r14 + NODE_FLAGS], NFLAG_HIDDEN
    jmp .recurse

.force_hidden:
    mov byte [r14 + NODE_STYLE_DISPLAY], DISPLAY_NONE
    or dword [r14 + NODE_FLAGS], NFLAG_HIDDEN
    jmp .recurse

.style_text:
    cmp qword [rsp + 16], 1
    je .force_hidden
    mov byte [r14 + NODE_STYLE_DISPLAY], DISPLAY_INLINE
    jmp .done

.recurse:
    ; If this element hosts a ShadowRoot, parse its scoped <style> rules, apply :host / :host(...)
    ; to this host node, and cascade the shadow subtree BEFORE walking light-DOM children!
    cmp dword [r14 + NODE_TYPE], NODE_ELEMENT
    jne .rec_children
    mov rdi, rbx
    mov esi, r12d
    call dom_get_shadow_root
    test eax, eax
    js .rec_children
    mov rdi, rbx
    mov esi, r12d
    mov edx, eax
    mov ecx, [rsp + 32]
    call _css_style_shadow_root

.rec_children:
    mov r15d, [r14 + NODE_FIRST_CHILD]
.cloop:
    test r15d, r15d
    js .done
    mov rdi, rbx
    mov esi, r15d
    mov edx, r12d
    mov ecx, [rsp + 32]
    inc ecx
    call css_style_subtree
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r15d
    shl rcx, 7
    mov r15d, [rax + rcx + NODE_NEXT_SIBLING]
    jmp .cloop

.done:
    ; Unwind scoped custom properties added by this subtree (preserve :root/<html> vars!)
    cmp dword [r14 + NODE_TYPE], NODE_ELEMENT
    jne .restore_ctx
    cmp dword [r14 + NODE_TAG_ID], TAG_HTML
    je .restore_ctx
    mov edi, [rsp + 36]
    cmp edi, [rel g_css_var_count]
    jae .restore_ctx
    call css_vars_unwind

.restore_ctx:
    mov eax, [rsp + 1088]
    mov [rel g_css_cur_node], eax
    mov rax, [rsp + 1096]
    mov [rel g_css_cur_ext], rax
    mov rax, [rsp + 1104]
    mov [rel g_css_cur_parent], rax
    mov rax, [rsp + 1112]
    mov [rel g_css_cur_pext], rax
    add rsp, 1128
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
.depth_ret:
    ret

; ============================================================================
; css_parse_external_sheet(rdi=doc_ptr, rsi=css_ptr, rdx=css_len) -> rax=0 ok, -1 err
; ============================================================================
css_parse_external_sheet:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    test r12, r12
    jz .ok
    test r13, r13
    jz .ok

    lea rdi, [rbx + DOC_ARENA]
    mov rsi, r12
    mov rdx, r13
    call arena_strdup
    test rax, rax
    jz .fail

    mov ecx, [rbx + DOC_EXT_CSS_COUNT]
    test ecx, ecx
    jnz .ext_keep
    mov dword [rel g_layer_count], 0
    mov dword [rel g_import_count], 0
.ext_keep:
    mov dword [rel g_cur_layer], CSS_LAYER_UNLAYERED
    mov dword [rel g_css_root_font_px], 16
    mov [rbx + DOC_CSS_RULE_COUNT], ecx
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r13
    call css_parse_stylesheet
    mov ecx, [rbx + DOC_CSS_RULE_COUNT]
    mov [rbx + DOC_EXT_CSS_COUNT], ecx
    mov eax, [rel g_layer_count]
    mov [rel g_ext_layer_count], eax
    mov eax, [rel g_import_count]
    mov [rel g_ext_import_count], eax
.ok:
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret
.fail:
    mov rax, -1
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; css_apply_document(rdi=doc_ptr)
; Allocates/zeroes demand-paged CssExt & CVar arenas, parses <style> and
; <link rel="...stylesheet..." href="data:text/css,...">, and cascades styles.
; ============================================================================
css_apply_document:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 24
    mov rbx, rdi

    call _css_ensure_ext
    test rax, rax
    jz .done
    call _css_ensure_vars
    call css_vars_reset

    mov dword [rel g_css_keyframes], 0
    mov dword [rel g_css_root_font_px], 16
    mov dword [rel g_fontface_url_len], 0
    mov dword [rel g_grid_area_cnt], 0
    mov dword [rel g_content_esc_pos], 0
    mov dword [rel g_mask_url_pos], 0
    mov dword [rel g_css_cur_node], -1
    mov qword [rel g_css_cur_node_ptr], 0
    mov qword [rel g_css_cur_ext], 0
    mov dword [rel g_css_rule_start], 0
    mov dword [rel g_css_shadow_host], -1
    mov dword [rel g_cur_layer], CSS_LAYER_UNLAYERED

    ; Zero only touched CssExt pages (min(node_count, CSS_EXT_MAX_NODES) * CE_SIZE)
    mov eax, [rbx + DOC_NODE_COUNT]
    cmp eax, CSS_EXT_MAX_NODES
    jbe .ext_clr_cnt
    mov eax, CSS_EXT_MAX_NODES
.ext_clr_cnt:
    test eax, eax
    jz .ext_clr_done
    movsxd rsi, eax
    imul rsi, rsi, CE_SIZE
    mov rdi, [rel g_css_ext_ptr]
    call mem_zero
.ext_clr_done:

    mov eax, [rbx + DOC_EXT_CSS_COUNT]
    mov [rbx + DOC_CSS_RULE_COUNT], eax
    test eax, eax
    jnz .keep_ext_meta
    mov dword [rel g_layer_count], 0
    mov dword [rel g_import_count], 0
    jmp .scan_start
.keep_ext_meta:
    mov eax, [rel g_ext_layer_count]
    mov [rel g_layer_count], eax
    mov eax, [rel g_ext_import_count]
    mov [rel g_import_count], eax

.scan_start:
    mov r12d, [rbx + DOC_NODE_COUNT]
    test r12d, r12d
    jz .done

    xor r13d, r13d
.style_scan:
    cmp r13d, r12d
    jae .cascade
    mov rax, [rbx + DOC_NODES_PTR]
    mov rcx, r13
    shl rcx, 7
    cmp dword [rax + rcx + NODE_TYPE], NODE_ELEMENT
    jne .style_next
    mov edx, [rax + rcx + NODE_TAG_ID]
    cmp edx, TAG_STYLE
    je .chk_sh_style
    cmp edx, TAG_LINK
    je .chk_sh_link
    jmp .style_next

.chk_sh_style:
    mov rdi, rbx
    mov esi, r13d
    call _css_node_in_shadow
    test eax, eax
    jnz .style_next
    mov rax, [rbx + DOC_NODES_PTR]
    mov rcx, r13
    shl rcx, 7
    jmp .do_style_tag

.chk_sh_link:
    mov rdi, rbx
    mov esi, r13d
    call _css_node_in_shadow
    test eax, eax
    jnz .style_next
    jmp .do_link_data_css

.do_link_data_css:
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel cs_attr_rel]
    mov ecx, 3
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .style_next
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    lea rdx, [rel cs_stylesheet]
    mov ecx, 10
    call str_find_substr_ci
    test rax, rax
    js .style_next
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel cs_attr_href]
    mov ecx, 4
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .style_next
    cmp qword [rsp + 8], 14
    jb .style_next
    mov rdi, [rsp]
    lea rsi, [rel cs_data_css]
    mov edx, 13
    call str_casecmp
    test rax, rax
    jnz .style_next
    mov r14, [rsp + 8]
    inc r14
    lea rdi, [rbx + DOC_ARENA]
    mov rsi, r14
    call arena_alloc
    test rax, rax
    jz .style_next
    push rax
    mov rdi, [rsp + 8]
    mov rsi, [rsp + 16]
    mov rdx, rax
    mov rcx, r14
    call data_uri_decode
    pop rdi
    test rax, rax
    jle .style_next
    mov rsi, rdi
    mov rdx, rax
    mov rdi, rbx
    call css_parse_stylesheet
    jmp .style_next

.do_style_tag:
    mov r14d, [rax + rcx + NODE_FIRST_CHILD]
.st_child:
    test r14d, r14d
    js .style_next
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r14d
    shl rcx, 7
    cmp dword [rax + rcx + NODE_TYPE], NODE_TEXT
    jne .st_cnext
    mov rdi, rbx
    mov rsi, [rax + rcx + NODE_TEXT_PTR]
    mov edx, [rax + rcx + NODE_TEXT_LEN]
    call css_parse_stylesheet
.st_cnext:
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r14d
    shl rcx, 7
    mov r14d, [rax + rcx + NODE_NEXT_SIBLING]
    jmp .st_child
.style_next:
    inc r13d
    jmp .style_scan

.cascade:
    mov rdi, rbx
    xor esi, esi
    mov edx, -1
    xor ecx, ecx                ; depth = 0
    call css_style_subtree

.done:
    add rsp, 24
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _css_node_in_shadow(rdi=doc, esi=node_idx) -> eax=1 if inside ShadowRoot, 0 else
; Fast 1-check exit when page uses no Shadow DOM.
; ============================================================================
_css_node_in_shadow:
    cmp qword [rdi + DOC_SHADOW_HOST_PTR], 0
    je .no
    mov r8, [rdi + DOC_NODES_PTR]
    mov ecx, esi
    mov edx, 128
.walk:
    test ecx, ecx
    js .no
    test edx, edx
    jz .no
    push rdi
    push rcx
    push rdx
    push r8
    mov esi, ecx
    call dom_get_shadow_host
    pop r8
    pop rdx
    pop rcx
    pop rdi
    test eax, eax
    jns .yes
    movsxd rax, ecx
    shl rax, 7
    mov ecx, [r8 + rax + NODE_PARENT]
    dec edx
    jmp .walk
.yes:
    mov eax, 1
    ret
.no:
    xor eax, eax
    ret

; ============================================================================
; Internal: _css_parse_shadow_styles(rdi=doc, esi=node_idx)
; Recursively parses all <style> elements inside a ShadowRoot subtree.
; ============================================================================
_css_parse_shadow_styles:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12d, esi
    test r12d, r12d
    js .done
    cmp r12d, [rbx + DOC_NODE_COUNT]
    jae .done

    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r12d
    shl rcx, 7
    cmp dword [rax + rcx + NODE_TYPE], NODE_ELEMENT
    jne .walk_ch
    cmp dword [rax + rcx + NODE_TAG_ID], TAG_STYLE
    jne .walk_ch

    mov r13d, [rax + rcx + NODE_FIRST_CHILD]
.st_l:
    test r13d, r13d
    js .done
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r13d
    shl rcx, 7
    cmp dword [rax + rcx + NODE_TYPE], NODE_TEXT
    jne .st_n
    mov rdi, rbx
    mov rsi, [rax + rcx + NODE_TEXT_PTR]
    mov edx, [rax + rcx + NODE_TEXT_LEN]
    call css_parse_stylesheet
.st_n:
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r13d
    shl rcx, 7
    mov r13d, [rax + rcx + NODE_NEXT_SIBLING]
    jmp .st_l

.walk_ch:
    mov r13d, [rax + rcx + NODE_FIRST_CHILD]
.ch_l:
    test r13d, r13d
    js .done
    mov rdi, rbx
    mov esi, r13d
    call _css_parse_shadow_styles
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r13d
    shl rcx, 7
    mov r13d, [rax + rcx + NODE_NEXT_SIBLING]
    jmp .ch_l
.done:
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _css_style_shadow_root(rdi=doc, esi=host_idx, edx=sr_idx, ecx=depth)
; Parses shadow-scoped <style> rules, applies :host / :host(...) rules to host,
; cascades shadow root subtree with scoped rules, then restores outer rule set.
; ============================================================================
_css_style_shadow_root:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; [rsp+0]=saved_rc, [rsp+4]=saved_rstart, [rsp+8]=saved_shost, [rsp+12]=depth
    ; [rsp+16]=host_node_ptr, [rsp+24]=new_rc
    sub rsp, 40
    mov rbx, rdi
    mov r12d, esi               ; host_idx
    mov r13d, edx               ; sr_idx
    mov [rsp + 12], ecx

    mov eax, [rbx + DOC_CSS_RULE_COUNT]
    mov [rsp + 0], eax          ; saved_rc
    mov ecx, [rel g_css_rule_start]
    mov [rsp + 4], ecx
    mov edx, [rel g_css_shadow_host]
    mov [rsp + 8], edx

    mov [rel g_css_rule_start], eax
    mov [rel g_css_shadow_host], r12d

    ; 1. Parse all <style> elements inside the shadow root
    mov rdi, rbx
    mov esi, r13d
    call _css_parse_shadow_styles

    ; 2. Apply any matching :host / :host(...) shadow rules to the host element
    mov eax, [rbx + DOC_CSS_RULE_COUNT]
    mov [rsp + 24], eax
    cmp eax, [rsp + 0]
    jbe .cascade_sr

    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r12d
    shl rcx, 7
    lea r14, [rax + rcx]
    mov [rsp + 16], r14
    mov [rel g_css_cur_node], r12d
    mov [rel g_css_cur_node_ptr], r14
    mov edi, r12d
    call css_get_ext
    mov [rel g_css_cur_ext], rax

    mov r15d, [rsp + 0]         ; rule_idx = saved_rc
.host_loop:
    cmp r15d, [rsp + 24]
    jae .host_fin
    mov rax, [rbx + DOC_CSS_RULES_PTR]
    imul rcx, r15, RULE_SIZE
    lea r8, [rax + rcx]
    ; Quick skip if selector doesn't contain ':' (cannot be :host)
    push r8
    mov rdi, rbx
    mov esi, r12d
    mov rdx, [r8 + RULE_SEL_PTR]
    mov ecx, [r8 + RULE_SEL_LEN]
    call css_selector_matches
    pop r8
    test eax, eax
    jz .host_next
    ; Apply custom properties (--*), normal declarations, and !important
    push r8
    mov rdi, r14
    mov rsi, [r8 + RULE_DECL_PTR]
    mov edx, [r8 + RULE_DECL_LEN]
    mov ecx, 3
    call css_apply_decls_mode
    mov r8, [rsp]
    mov rdi, r14
    mov rsi, [r8 + RULE_DECL_PTR]
    mov edx, [r8 + RULE_DECL_LEN]
    xor ecx, ecx
    call css_apply_decls_mode
    pop r8
    test dword [r8 + RULE_FLAGS], RFLAG_HAS_IMP
    jz .host_next
    mov rdi, r14
    mov rsi, [r8 + RULE_DECL_PTR]
    mov edx, [r8 + RULE_DECL_LEN]
    mov ecx, 1
    call css_apply_decls_mode
.host_next:
    inc r15d
    jmp .host_loop

.host_fin:
    cmp byte [r14 + NODE_STYLE_DISPLAY], DISPLAY_NONE
    jne .cascade_sr
    or dword [r14 + NODE_FLAGS], NFLAG_HIDDEN

.cascade_sr:
    ; 3. Style shadow root subtree with shadow-scoped rules & host inheritance
    mov rdi, rbx
    mov esi, r13d
    mov edx, r12d               ; inherit from shadow host!
    mov ecx, [rsp + 12]
    inc ecx
    call css_style_subtree

    ; 4. Restore outer document stylesheet state
    mov eax, [rsp + 0]
    mov [rbx + DOC_CSS_RULE_COUNT], eax
    mov eax, [rsp + 4]
    mov [rel g_css_rule_start], eax
    mov eax, [rsp + 8]
    mov [rel g_css_shadow_host], eax

    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

%ifidn __OUTPUT_FORMAT__, elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
