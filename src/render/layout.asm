; src/render/layout.asm - DOM Box/Inline Layout, Painting, Browser Chrome & Telemetry Bar
; Zero libc, zero external libraries. Pure x86-64 NASM Assembly.

%include "abi.inc"

extern mem_alloc_pages, mem_free_pages, mem_copy, mem_zero
extern str_eq_ci, str_casecmp, str_eq, u64_to_dec, dec_to_i64
extern fb_clear, fb_fill_rect, fb_fill_rect_clipped, fb_draw_rect_outline
extern fb_fill_rounded_rect, fb_fill_rounded_rect_r, fb_draw_rounded_rect_outline, fb_draw_hline, fb_draw_slant_line, fb_draw_text
extern fb_blit_image_scaled, fb_blit_image_scaled_r, fb_blit_image_tiled, fb_blit_alpha_mask, fb_measure_text
extern fb_set_clip, fb_clear_clip
extern fb_fill_linear_gradient, fb_fill_radial_gradient, fb_draw_box_shadow
extern fb_draw_text_styled, fb_measure_text_styled
extern devtools_paint, devtools_paint_picker_overlay
extern pdf_view_render_page
extern mp4_video_get_state
extern mse_find_by_node, mse_get_video_frame
extern canvas_find_by_node, canvas_create, canvas_get_info
extern dom_get_shadow_root, dom_get_shadow_host
extern css_get_ext
extern data_uri_decode, png_decode, gif_decode, inflate_zlib, svg_decode_xml

%define LFLAG_FIXED         0x40
%define LFLAG_STICKY        0x80
%define LFLAG_SHADOW_INSET  0x00010000      ; LKIND_BOX_SHADOW: CSS inset shadow flag
%define LFLAG_DEFER_C       0x00040000      ; temporary: deferred center align inside auto-width STF box
%define LFLAG_DEFER_R       0x00080000      ; temporary: deferred right align inside auto-width STF box
%define LFLAG_FLOAT_FG      0x00100000      ; CSS2.1 Appendix E Step 5 float layer
%define LFLAG_INLINE_FG     0x00200000      ; CSS2.1 Appendix E Step 7 inline foreground layer
%define LFLAG_CLIPPED       0x00400000      ; per-item clip_y0/clip_y1 at LITEM+52/+56
%define LFLAG_ELEVATED      0x00800000      ; z-index > 0 paint pass
%define LFLAG_ABS_H100      0x01000000      ; temporary: abs child with height:100% awaiting rel-parent height
%define LITEM_TEXT_STYLE    28              ; dword: TSTYLE_* flags for LKIND_TEXT
%define LITEM_CLIP_Y0       52
%define LITEM_CLIP_Y1       56
%define LKIND_BG_IMAGE      9               ; tiled/fixed/no-repeat CSS background-image
%define LKIND_GRADIENT_LIN  10              ; linear-gradient (FG=col1, BG=col2, LEN=angle, FLAGS>>8=r)
%define LKIND_GRADIENT_RAD  11              ; radial-gradient (FG=col1, BG=col2, FLAGS>>8=r)
%define LKIND_BOX_SHADOW    12              ; box-shadow (FG=col, PTR_lo=sx, PTR_hi=sy, LEN=blur, BG=spread)
%define LKIND_CLIP_PUSH     13              ; push overflow clip rect (X, Y, W, H in doc coords)
%define LKIND_CLIP_POP      14              ; pop overflow clip rect
%define LKIND_MASK_IMAGE    15              ; CSS mask-image alpha-tinted icon (FG=tint_argb, LEN=img_idx)
%define LKIND_SLANT_LINE    16              ; Crisp 1px AA slanted "/" line (W=slant_dx, H=h, FG=col)
%define LKIND_MSE_VIDEO     17              ; MSE decoded BGRA video frame (LEN=mse_id)
%define COL_FIND_MATCH      0xFFFFEB3B
%define COL_FIND_ACTIVE     0xFFFF9800

; fb_draw_text_styled / fb_measure_text_styled style_flags
%define TSTYLE_BOLD         0x01
%define TSTYLE_MONO         0x02
%define TSTYLE_ITALIC       0x04
%define TSTYLE_UPPERCASE    0x08
%define TSTYLE_UNDERLINE    0x10
%define TSTYLE_STRIKE       0x20
%define TSTYLE_SERIF        0x40
%define LCTX_TS_NOWRAP      0x80            ; internal LCTX_TSTYLE flag: white-space: nowrap

; Note: CE_* and CEEF_* (CE_SIZE = 320) are defined in include/abi.inc!

; CE_POS_MASK bits (matching src/dom/css.asm)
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

section .bss
align 8
g_flt_left_w:       resd 1
g_flex_ie:          resd 1      ; end of in-flow items / hits of the last flex container
g_flex_he:          resd 1
g_imgbox:           resd 8      ; see lay_img_box
g_flt_left_end_y:   resd 1
g_flt_right_w:      resd 1
g_flt_right_end_y:  resd 1
g_paint_page_bg:    resd 1
g_tbl_col_cnt:      resd 1
g_tbl_col_spec:     resd 12     ; CE_WIDTH of visible <th>/<td> in table's first row (0=auto, >0=px, <0=-pct*100)

; ============================================================================
; Color Palette (0xAARRGGBB)
; ============================================================================
%define COL_WHITE           0xFFFFFFFF
%define COL_TEXT_DEFAULT    0xFF1F2328
%define COL_TEXT_MUTED      0xFF656D76
%define COL_LINK_BLUE       0xFF0969DA
%define COL_BORDER_LIGHT    0xFFD0D7DE
%define COL_CODE_BG         0xFFF3F4F6
%define COL_QUOTE_BG        0xFFF6F8FA
%define COL_BTN_LIGHT_BG    0xFFF6F8FA
%define COL_BTN_ACCENT_BG   0xFF0969DA
%define COL_INPUT_FOCUS     0xFF0969DA
%define COL_SCROLL_TRACK    0xFFEAECEF
%define COL_SCROLL_THUMB    0xFF8B949E

; Dark Chrome Palette
%define COL_CHROME_TAB_BG   0xFF0D1117
%define COL_CHROME_TAB_IN   0xFF161B22
%define COL_CHROME_TOP_BG   0xFF1E242B
%define COL_CHROME_BOT_BG   0xFF161B22
%define COL_CHROME_BORDER   0xFF30363D
%define COL_CHROME_BTN_BG   0xFF2D333B
%define COL_CHROME_URL_BG   0xFF0D1117
%define COL_CHROME_TEXT     0xFFE6EDF3
%define COL_CHROME_MUTED    0xFF8B949E
%define COL_CHROME_DIM      0xFF6E7681
%define COL_CHROME_ACCENT   0xFF58A6FF
%define COL_CHROME_F12_ON   0xFF1F6FEB
%define COL_CHROME_GREEN    0xFF7EE787
%define COL_CHROME_TLS_BG   0xFF238636
%define COL_CHROME_TLS_WARN 0xFF9E6A03
%define COL_CHROME_WARN     0xFFD29922

; ============================================================================
; Layout Context Struct (on stack during layout_build, 128 bytes)
; ============================================================================
%define LCTX_STATE          0       ; qword: BrowserState*
%define LCTX_DOC            8       ; qword: DomDoc*
%define LCTX_LAY            16      ; qword: LayoutState*
%define LCTX_NODES          24      ; qword: DomNode*
%define LCTX_ATTRS          32      ; qword: DomAttr*
%define LCTX_IMAGES         40      ; qword: ImageAsset*
%define LCTX_CUR_X          48      ; dword
%define LCTX_CUR_Y          52      ; dword
%define LCTX_LINE_H         56      ; dword
%define LCTX_LINE_MAX_X     60      ; dword
%define LCTX_LINE_START_I   64      ; dword
%define LCTX_LINE_START_H   68      ; dword
%define LCTX_LEFT_X         72      ; dword
%define LCTX_RIGHT_X        76      ; dword
%define LCTX_FG             80      ; dword
%define LCTX_BG             84      ; dword
%define LCTX_BOLD           88      ; dword
%define LCTX_UNDERLINE      92      ; dword
%define LCTX_SCALE          96      ; dword (1 or 2)
%define LCTX_ALIGN          100     ; dword (ALIGN_*)
%define LCTX_IN_PRE         104     ; dword
%define LCTX_LINK_NODE      108     ; dword (-1 if none)
%define LCTX_LIST_TYPE      112     ; dword (0=none, 1=ul, 2=ol)
%define LCTX_LIST_NUM       116     ; dword
%define LCTX_DEPTH          120     ; dword
%define LCTX_IN_CODE        124     ; dword
%define LCTX_CB_X           128     ; dword: containing block X (for position:absolute)
%define LCTX_CB_Y           132     ; dword: containing block Y
%define LCTX_CB_W           136     ; dword: containing block W
%define LCTX_CB_H           140     ; dword: containing block H
%define LCTX_FONT_PX        144     ; dword: active inherited font-size (default 16)
%define LCTX_LINE_MIN_H     148     ; dword: active line-height (0 = default 20/36)
%define LCTX_ABS_STF        152     ; dword: 1 inside auto-width shrink-to-fit abs/float container
%define LCTX_MC_POS         156     ; dword: CSS2.1 §8.3.1 pending collapsed positive margin (>=0)
%define LCTX_MC_NEG         160     ; dword: CSS2.1 §8.3.1 pending collapsed negative margin (<=0)
%define LCTX_STF_MAX_R      164     ; dword: max outer right X of child boxes for shrink-to-fit
%define LCTX_TSTYLE         168     ; dword: inheritable text style flags (TSTYLE_* | LCTX_TS_NOWRAP)
%define LCTX_SIZE           176

section .rodata
str_space:          db " "
str_src:            db "src"
str_data:           db "data"
str_data_img_pfx:   db "data:image/"
adam7_x0:           dd 0, 4, 0, 2, 0, 1, 0
adam7_y0:           dd 0, 0, 4, 0, 2, 0, 1
adam7_dx:           dd 8, 8, 4, 4, 2, 2, 1
adam7_dy:           dd 8, 8, 8, 4, 4, 2, 2
str_type:           db "type"
str_hidden:         db "hidden"
str_checkbox:       db "checkbox"
str_radio:          db "radio"
str_submit:         db "submit"
str_button:         db "button"
str_reset:          db "reset"
str_open:           db "open"
str_v_caret:        db "v"
str_value:          db "value"
str_placeholder:    db "placeholder"
str_size:           db "size"
str_width:          db "width"
str_height:         db "height"
str_alt:            db "alt"
str_colspan:        db "colspan"
str_name:           db "name"
str_slot:           db "slot"
str_default_submit: db "Submit"
str_default_btn:    db "Button"
str_bullet:         db "* "
str_ol_fallback:    db "- "
str_back_lbl:       db "<"
str_fwd_lbl:        db ">"
str_plus_lbl:       db "+"
str_close_lbl:      db "x"
str_f12_lbl:        db "F12"
str_mv3_lbl:        db "MV3:"
str_mp4_bar:        db "|| H.264 MP4 (ASM)"
str_audio_bar:      db "> ALSA PCM Audio Track (44.1 kHz)"
str_mp4_paused:     db ">  H.264 MP4 (ASM)"
str_new_tab:        db "New Tab"
str_x509_badge:     db "X.509"
str_tls_badge:      db "TLS"
str_brand:          db "Assemblium v0.10.1"
str_brand_len       equ $ - str_brand
str_kb_elf:         db " KB ELF | "
str_us_boot:        db " us boot | "
str_ms_boot:        db " ms boot | "
str_mb_rss:         db " MB RSS | "
str_tls_x509_ok:    db "TLS 1.3 (X.509 OK)"
str_tls_unver:      db "TLS 1.3 (unverified)"
str_tls_h2_ok:      db "TLS 1.3 (h2 ", 0xB7, " X.509 OK)"
str_tls_h2_unver:   db "TLS 1.3 (h2 ", 0xB7, " unverified)"
str_tls_h3_ok:      db "TLS 1.3 (h3 ", 0xB7, " X.509 OK)"
str_tls_h3_unver:   db "TLS 1.3 (h3 ", 0xB7, " unverified)"
str_pq_h3_ok:       db "PQ X25519MLKEM768 ", 0xB7, " h3 ", 0xB7, " X.509 OK"
str_pq_h3_ok_len    equ $ - str_pq_h3_ok
str_pq_h3_unver:    db "PQ X25519MLKEM768 ", 0xB7, " h3 ", 0xB7, " unverified"
str_pq_h3_unver_len equ $ - str_pq_h3_unver
str_pq_h2_ok:       db "PQ ", 0xB7, " h2 ", 0xB7, " X.509 OK"
str_pq_h2_ok_len    equ $ - str_pq_h2_ok
str_pq_h2_unver:    db "PQ ", 0xB7, " h2 ", 0xB7, " unverified"
str_pq_h2_unver_len equ $ - str_pq_h2_unver
str_pq_h1_ok:       db "PQ X25519MLKEM768 ", 0xB7, " X.509 OK"
str_pq_h1_ok_len    equ $ - str_pq_h1_ok
str_http_loc:       db "HTTP/Local"
str_h2_tag:         db " | h2"
str_jit_tag:        db " | JIT"
str_ttf_tag:        db " | TTF"
str_sandbox_tag:    db " | sandbox"
str_iso_tag:        db " | ISO"
str_br_tag:         db " | br"
str_cache_tag:      db " | cache"
str_video_bar:      db "> VP8 WebM (ASM)"
str_mse_bar:        db "> MSE H.264/AAC (ASM)"
str_crash_banner:   db "Renderer Process Crashed (Isolated Tab) ", 0x97, " Press R or click Reload to recover"
str_find_lbl:       db "Find: "
str_find_zero:      db "0/0"

; Pre-formatted ordered list prefixes " 1. " .. "20. " (4 bytes each)
ol_prefixes:
    db " 1. ", " 2. ", " 3. ", " 4. ", " 5. "
    db " 6. ", " 7. ", " 8. ", " 9. ", "10. "
    db "11. ", "12. ", "13. ", "14. ", "15. "
    db "16. ", "17. ", "18. ", "19. ", "20. "

section .text

global layout_init, layout_free, layout_build, layout_paint, layout_hit_test

; ============================================================================
; layout_init(rdi=layout_ptr) -> rax (0 ok, -1 err)
; ============================================================================
layout_init:
    push rbx
    mov rbx, rdi
    mov rsi, LAY_SIZE
    call mem_zero

    mov rdi, LAYOUT_MAX_ITEMS * LITEM_SIZE
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rbx + LAY_ITEMS_PTR], rax
    mov dword [rbx + LAY_ITEM_CAP], LAYOUT_MAX_ITEMS

    mov rdi, LAYOUT_MAX_HITS * HIT_SIZE
    call mem_alloc_pages
    test rax, rax
    jz .fail_items
    mov [rbx + LAY_HITS_PTR], rax
    mov dword [rbx + LAY_HIT_CAP], LAYOUT_MAX_HITS

    xor eax, eax
    pop rbx
    ret
.fail_items:
    mov rdi, [rbx + LAY_ITEMS_PTR]
    mov rsi, LAYOUT_MAX_ITEMS * LITEM_SIZE
    call mem_free_pages
    mov qword [rbx + LAY_ITEMS_PTR], 0
.fail:
    mov rax, -1
    pop rbx
    ret

; ============================================================================
; layout_free(rdi=layout_ptr)
; ============================================================================
layout_free:
    push rbx
    mov rbx, rdi
    mov rdi, [rbx + LAY_ITEMS_PTR]
    test rdi, rdi
    jz .f_hits
    mov rsi, LAYOUT_MAX_ITEMS * LITEM_SIZE
    call mem_free_pages
    mov qword [rbx + LAY_ITEMS_PTR], 0
.f_hits:
    mov rdi, [rbx + LAY_HITS_PTR]
    test rdi, rdi
    jz .done
    mov rsi, LAYOUT_MAX_HITS * HIT_SIZE
    call mem_free_pages
    mov qword [rbx + LAY_HITS_PTR], 0
.done:
    mov dword [rbx + LAY_ITEM_COUNT], 0
    mov dword [rbx + LAY_HIT_COUNT], 0
    pop rbx
    ret

; ============================================================================
; Internal helper: lay_get_attr(rdi=ctx, esi=node_idx, rdx=name_ptr, rcx=name_len,
;                               r8=out_val_ptr_ptr, r9=out_val_len_ptr) -> eax (1 found, 0 not)
; ============================================================================
lay_get_attr:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    mov rbx, rdi                ; ctx
    mov r12, rdx                ; name_ptr
    mov r13, rcx                ; name_len
    mov r14, r8                 ; out_val_ptr_ptr
    mov r15, r9                 ; out_val_len_ptr

    mov rax, [rbx + LCTX_NODES]
    movsxd rdx, esi
    shl rdx, 7                  ; * NODE_SIZE (128)
    mov ebp, [rax + rdx + NODE_FIRST_ATTR]
    mov r8, [rbx + LCTX_ATTRS]
    mov rax, [rbx + LCTX_DOC]
    mov r9d, [rax + DOC_ATTR_COUNT]

.loop:
    test ebp, ebp
    js .not_found
    cmp ebp, r9d
    jge .not_found
    movsxd rdx, ebp
    shl rdx, 5                  ; * ATTR_SIZE (32)
    lea r10, [r8 + rdx]         ; attr ptr

    push r8
    push r9
    push r10
    mov rdi, [r10 + ATTR_NAME_PTR]
    mov esi, [r10 + ATTR_NAME_LEN]
    mov rdx, r12
    mov rcx, r13
    call str_eq_ci
    pop r10
    pop r9
    pop r8
    test eax, eax
    jnz .found
    mov ebp, [r10 + ATTR_NEXT]
    jmp .loop

.found:
    test r14, r14
    jz .f_len
    mov rax, [r10 + ATTR_VAL_PTR]
    mov [r14], rax
.f_len:
    test r15, r15
    jz .f_ret
    mov eax, [r10 + ATTR_VAL_LEN]
    mov [r15], eax
.f_ret:
    mov eax, 1
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.not_found:
    xor eax, eax
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal helper: lay_alloc_item(rbx=ctx) -> rax = LayoutItem* (or 0 if full), edx = index
; ============================================================================
lay_alloc_item:
    mov rcx, [rbx + LCTX_LAY]
    mov edx, [rcx + LAY_ITEM_COUNT]
    cmp edx, [rcx + LAY_ITEM_CAP]
    jae .full
    mov eax, edx
    inc dword [rcx + LAY_ITEM_COUNT]
    shl rax, 6                  ; * LITEM_SIZE (64)
    add rax, [rcx + LAY_ITEMS_PTR]
    ; Zero the 64-byte item quickly
    xor r8d, r8d
    mov [rax], r8
    mov [rax + 8], r8
    mov [rax + 16], r8
    mov [rax + 24], r8
    mov [rax + 32], r8
    mov [rax + 40], r8
    mov [rax + 48], r8
    mov [rax + 56], r8
    ret
.full:
    xor eax, eax
    mov edx, -1
    ret

; ============================================================================
; Internal helper: lay_add_hit(rbx=ctx, edi=kind, esi=x, edx=y, ecx=w, r8d=h, r9d=node_idx)
; ============================================================================
lay_add_hit:
    mov rax, [rbx + LCTX_LAY]
    mov r10d, [rax + LAY_HIT_COUNT]
    cmp r10d, [rax + LAY_HIT_CAP]
    jae .done
    inc dword [rax + LAY_HIT_COUNT]
    shl r10, 5                  ; * HIT_SIZE (32)
    add r10, [rax + LAY_HITS_PTR]
    mov [r10 + HIT_KIND], edi
    mov [r10 + HIT_X], esi
    mov [r10 + HIT_Y], edx
    mov [r10 + HIT_W], ecx
    mov [r10 + HIT_H], r8d
    mov [r10 + HIT_NODE_IDX], r9d
.done:
    ret

; ============================================================================
; Internal helper: lay_flush_line(rbx=ctx, edi=force_advance)
; Centers/right-aligns all items & hits emitted on the current line, then
; advances cur_y by line_h and resets cur_x = left_x.
; ============================================================================
lay_flush_line:
    mov eax, [rbx + LCTX_LINE_H]
    test eax, eax
    jnz .has_content
    test edi, edi
    jz .reset_markers
    ; Empty line forced break (e.g. <br>)
    mov eax, 20
    cmp dword [rbx + LCTX_SCALE], 2
    jne .adv_empty
    mov eax, 36
.adv_empty:
    add [rbx + LCTX_CUR_Y], eax
    jmp .reset_markers

.has_content:
    ; Non-empty inline line is a CSS2.1 §8.3.1 vertical margin-collapsing barrier
    mov dword [rbx + LCTX_MC_POS], 0
    mov dword [rbx + LCTX_MC_NEG], 0
    ; Record inline max_x for parent shrink-to-fit
    mov eax, [rbx + LCTX_LINE_MAX_X]
    cmp eax, [rbx + LCTX_STF_MAX_R]
    jle .hc_align
    mov [rbx + LCTX_STF_MAX_R], eax
.hc_align:
    ; Check horizontal alignment (ALIGN_CENTER=1, ALIGN_RIGHT=2)
    mov ecx, [rbx + LCTX_ALIGN]
    test ecx, ecx
    jz .adv_y
    ; Inside width:auto shrink-to-fit container, defer alignment until container width is known!
    cmp dword [rbx + LCTX_ABS_STF], 0
    je .hc_align_now
    mov r8d, LFLAG_DEFER_R
    cmp ecx, ALIGN_CENTER
    jne .defer_tag
    mov r8d, LFLAG_DEFER_C
.defer_tag:
    mov r9, [rbx + LCTX_LAY]
    mov r10d, [rbx + LCTX_LINE_START_I]
    mov r11d, [r9 + LAY_ITEM_COUNT]
    mov rsi, [r9 + LAY_ITEMS_PTR]
.dt_loop:
    cmp r10d, r11d
    jge .adv_y
    mov rax, r10
    shl rax, 6
    or [rsi + rax + LITEM_FLAGS], r8d
    inc r10d
    jmp .dt_loop

.hc_align_now:
    mov edx, [rbx + LCTX_LINE_MAX_X]
    sub edx, [rbx + LCTX_LEFT_X]    ; line_w
    test edx, edx
    jle .adv_y
    mov r8d, [rbx + LCTX_RIGHT_X]
    sub r8d, [rbx + LCTX_LEFT_X]    ; avail_w
    sub r8d, edx                    ; extra = avail_w - line_w
    test r8d, r8d
    jle .adv_y
    cmp ecx, ALIGN_CENTER
    jne .shift_items
    shr r8d, 1                      ; dx = extra / 2

.shift_items:
    ; Shift LITEM_X += r8d for [line_start_i .. item_count)
    mov r9, [rbx + LCTX_LAY]
    mov r10d, [rbx + LCTX_LINE_START_I]
    mov r11d, [r9 + LAY_ITEM_COUNT]
    mov rsi, [r9 + LAY_ITEMS_PTR]
.si_loop:
    cmp r10d, r11d
    jge .shift_hits
    mov rax, r10
    shl rax, 6
    add [rsi + rax + LITEM_X], r8d
    inc r10d
    jmp .si_loop

.shift_hits:
    mov r10d, [rbx + LCTX_LINE_START_H]
    mov r11d, [r9 + LAY_HIT_COUNT]
    mov rsi, [r9 + LAY_HITS_PTR]
.sh_loop:
    cmp r10d, r11d
    jge .adv_y
    mov rax, r10
    shl rax, 5
    add [rsi + rax + HIT_X], r8d
    inc r10d
    jmp .sh_loop

.adv_y:
    mov eax, [rbx + LCTX_LINE_H]
    add [rbx + LCTX_CUR_Y], eax

.reset_markers:
    mov eax, [rbx + LCTX_LEFT_X]
    mov [rbx + LCTX_CUR_X], eax
    mov [rbx + LCTX_LINE_MAX_X], eax
    mov dword [rbx + LCTX_LINE_H], 0
    mov rax, [rbx + LCTX_LAY]
    mov ecx, [rax + LAY_ITEM_COUNT]
    mov [rbx + LCTX_LINE_START_I], ecx
    mov ecx, [rax + LAY_HIT_COUNT]
    mov [rbx + LCTX_LINE_START_H], ecx
    ret

; ============================================================================
; Internal helper: lay_get_text_params(rbx=ctx)
;   -> eax = px_size (clamped 6..96)
;   -> edx = style_flags (TSTYLE_*: bit0=bold, bit1=mono, bit2=italic, bit3=upper, bit4=ul, bit5=strike)
;   -> ecx = legacy LFLAG_* mask (for pdf.asm compatibility)
; ============================================================================
lay_get_text_params:
    mov eax, [rbx + LCTX_FONT_PX]
    test eax, eax
    jg .px_chk_sc
    mov eax, 16
.px_chk_sc:
    cmp eax, 16
    jne .px_clamp
    cmp dword [rbx + LCTX_SCALE], 2
    jne .px_clamp
    mov eax, 32
.px_clamp:
    cmp eax, 6
    jge .px_cmax
    mov eax, 6
.px_cmax:
    cmp eax, 96
    jle .build_flags
    mov eax, 96
.build_flags:
    xor edx, edx
    xor ecx, ecx
    cmp eax, 26
    jl .f_bold
    or ecx, LFLAG_SCALE2
.f_bold:
    cmp dword [rbx + LCTX_BOLD], 0
    je .f_ul
    or edx, TSTYLE_BOLD
    or ecx, LFLAG_BOLD
.f_ul:
    cmp dword [rbx + LCTX_UNDERLINE], 0
    je .f_mono
    or edx, TSTYLE_UNDERLINE
    or ecx, LFLAG_UNDERLINE
.f_mono:
    mov r8d, [rbx + LCTX_IN_PRE]
    or r8d, [rbx + LCTX_IN_CODE]
    test r8d, r8d
    jnz .set_mono
    test dword [rbx + LCTX_TSTYLE], TSTYLE_MONO
    jz .f_extra
.set_mono:
    or edx, TSTYLE_MONO
    or ecx, LFLAG_MONO
.f_extra:
    mov r8d, [rbx + LCTX_TSTYLE]
    and r8d, (TSTYLE_ITALIC | TSTYLE_UPPERCASE | TSTYLE_STRIKE | TSTYLE_SERIF)
    or edx, r8d
    ret

; ============================================================================
; Internal helper: lay_text_flags(rbx=ctx) -> eax = LFLAG_* mask
; ============================================================================
lay_text_flags:
    call lay_get_text_params
    mov eax, ecx
    ret

; ============================================================================
; Internal helper: lay_emit_text_slice(rbx=ctx, rdi=ptr, esi=len, edx=node_idx)
; Emits a single-line LKIND_TEXT item at (cur_x, cur_y) using styled typography
; (fb_measure_text_styled / fb_draw_text_styled).
; ============================================================================
lay_emit_text_slice:
    test esi, esi
    jle .ret_now
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24                 ; 4 pushes + ret + 24 = 64 (16-byte aligned)
    ; [rsp+0] = px_size, [rsp+4] = style_flags, [rsp+8] = legacy_lflags
    mov r12, rdi                ; ptr
    mov r13d, esi               ; len
    mov r14d, edx               ; node_idx

    call lay_get_text_params
    mov [rsp + 0], eax          ; px_size
    mov [rsp + 4], edx          ; style_flags
    mov [rsp + 8], ecx          ; legacy_lflags

    ; Measure exact pixel width via fb_measure_text_styled(str, len, px_size, style_flags)
    mov rdi, r12
    mov esi, r13d
    mov edx, [rsp + 0]
    mov ecx, [rsp + 4]
    call fb_measure_text_styled
    mov r15d, eax               ; pixel_w

    ; Compute line height (exact 20/36 for default 16/32px, dynamic for other sizes, overridden by CSS line-height)
    mov eax, [rsp + 0]          ; px_size
    mov r8d, 20
    cmp eax, 16
    je .lh_chk_css
    cmp eax, 32
    jne .lh_dyn
    cmp dword [rbx + LCTX_SCALE], 2
    jne .lh_dyn
    mov r8d, 36
    jmp .lh_chk_css
.lh_dyn:
    mov ecx, eax
    shr ecx, 2
    cmp ecx, 4
    jge .lh_d_ok
    mov ecx, 4
.lh_d_ok:
    lea r8d, [eax + ecx]
.lh_chk_css:
    mov eax, [rbx + LCTX_LINE_MIN_H]
    test eax, eax
    jle .lh_ok
    ; Protect large headings (>24px) from an inherited tiny body line-height (< font_size)
    cmp dword [rsp + 0], 24
    jle .lh_use_css
    cmp eax, [rsp + 0]
    jl .lh_ok
.lh_use_css:
    mov r8d, eax
.lh_ok:
    push r8
    sub rsp, 8
    call lay_alloc_item
    add rsp, 8
    pop r8
    test rax, rax
    jz .done

    mov dword [rax + LITEM_KIND], LKIND_TEXT
    mov esi, [rbx + LCTX_CUR_X]
    mov edx, [rbx + LCTX_CUR_Y]
    ; CSS2.1 §10.8.1 half-leading: vertically center text inside explicit tall CSS line-height!
    mov ecx, [rbx + LCTX_LINE_MIN_H]
    test ecx, ecx
    jle .ets_no_lead
    mov edi, [rsp + 0]          ; px_size
    lea ecx, [edi + 4]
    cmp r8d, ecx
    jle .ets_no_lead
    mov ecx, r8d
    sub ecx, edi
    sar ecx, 1                  ; half_lead = (line_h - px_size) / 2
    add edx, ecx
.ets_no_lead:
    mov [rax + LITEM_X], esi
    mov [rax + LITEM_Y], edx
    mov [rax + LITEM_W], r15d
    mov [rax + LITEM_H], r8d
    mov edi, [rbx + LCTX_FG]
    mov [rax + LITEM_FG], edi
    mov edi, [rsp + 0]
    mov [rax + LITEM_BG], edi           ; px_size
    mov edi, [rsp + 4]
    mov [rax + LITEM_TEXT_STYLE], edi   ; style_flags
    mov [rax + LITEM_PTR], r12
    mov [rax + LITEM_LEN], r13d
    mov edi, [rsp + 8]
    mov [rax + LITEM_FLAGS], edi        ; legacy LFLAG_*
    mov [rax + LITEM_NODE_IDX], r14d

    ; Register HKIND_LINK hit region if inside <a>
    mov r9d, [rbx + LCTX_LINK_NODE]
    test r9d, r9d
    js .adv_cursor
    push r8
    sub rsp, 8
    mov edi, HKIND_LINK
    mov ecx, r15d
    ; esi=x, edx=y, ecx=w, r8d=h, r9d=link_node
    call lay_add_hit
    add rsp, 8
    pop r8

.adv_cursor:
    add [rbx + LCTX_CUR_X], r15d
    mov eax, [rbx + LCTX_CUR_X]
    cmp eax, [rbx + LCTX_LINE_MAX_X]
    jle .chk_lh
    mov [rbx + LCTX_LINE_MAX_X], eax
.chk_lh:
    cmp r8d, [rbx + LCTX_LINE_H]
    jle .done
    mov [rbx + LCTX_LINE_H], r8d

.done:
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
.ret_now:
    ret

; ============================================================================
; Internal helper: lay_flow_text(rbx=ctx, rdi=text_ptr, esi=text_len, edx=node_idx)
; Word-wraps text cleanly using fb_measure_text_styled, respecting white-space:
; pre and white-space: nowrap.
; ============================================================================
lay_flow_text:
    test rdi, rdi
    jz .ret_now
    test esi, esi
    jle .ret_now
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 48                 ; 5 pushes + ret + 48 = 96 (16-byte aligned!)

    ; Locals:
    ; [rsp + 0]  = px_size (dword)
    ; [rsp + 4]  = style_flags (dword)
    ; [rsp + 8]  = space_w (dword)
    ; [rsp + 12] = run_start (dword)
    ; [rsp + 16] = run_end (dword)
    ; [rsp + 20] = word_end (dword)
    ; [rsp + 24] = avail_w (dword)
    ; [rsp + 28] = is_nowrap (dword)
    mov r12, rdi                ; text_ptr
    mov r13d, esi               ; text_len
    mov r14d, edx               ; node_idx

    ; Check <pre> mode
    cmp dword [rbx + LCTX_IN_PRE], 0
    jne .pre_mode

    call lay_get_text_params
    mov [rsp + 0], eax          ; px_size
    mov [rsp + 4], edx          ; style_flags
    mov eax, [rbx + LCTX_TSTYLE]
    and eax, LCTX_TS_NOWRAP
    mov [rsp + 28], eax         ; is_nowrap

    ; Measure styled space width once
    lea rdi, [rel str_space]
    mov esi, 1
    mov edx, [rsp + 0]
    mov ecx, [rsp + 4]
    call fb_measure_text_styled
    cmp eax, 2
    jge .spw_ok
    mov eax, 4
.spw_ok:
    mov [rsp + 8], eax          ; space_w

    xor r15d, r15d              ; pos = 0

.w_loop:
    cmp r15d, r13d
    jge .done

    ; Check if leading whitespace
    xor ebp, ebp                ; had_ws = 0
.skip_ws:
    cmp r15d, r13d
    jge .trailing_ws
    movzx eax, byte [r12 + r15]
    cmp al, ' '
    je .is_ws
    cmp al, 9
    je .is_ws
    cmp al, 10
    je .is_ws
    cmp al, 13
    je .is_ws
    jmp .ws_done
.is_ws:
    mov ebp, 1
    inc r15d
    jmp .skip_ws

.trailing_ws:
    ; Preserve trailing inline space before next sibling inline element
    test ebp, ebp
    jz .done
    mov eax, [rbx + LCTX_CUR_X]
    cmp eax, [rbx + LCTX_LEFT_X]
    jle .done
    mov ecx, [rsp + 8]
    add [rbx + LCTX_CUR_X], ecx
    jmp .done

.ws_done:
    ; If we had whitespace and we are NOT at line start, advance by 1 space
    test ebp, ebp
    jz .scan_word
    mov eax, [rbx + LCTX_CUR_X]
    cmp eax, [rbx + LCTX_LEFT_X]
    jle .scan_word
    mov ecx, [rsp + 8]
    add [rbx + LCTX_CUR_X], ecx
    cmp dword [rsp + 28], 0
    jne .scan_word              ; nowrap: never flush on whitespace!
    mov eax, [rbx + LCTX_CUR_X]
    cmp eax, [rbx + LCTX_RIGHT_X]
    jl .scan_word
    xor edi, edi
    call lay_flush_line

.scan_word:
    ; Start a contiguous run of words separated by single ' ' that fit on current line
    mov [rsp + 12], r15d        ; run_start = pos
    mov [rsp + 16], r15d        ; run_end = pos

.word_in_run:
    ; Measure next word [r15d .. word_end)
    mov ecx, r15d
.find_wend:
    cmp ecx, r13d
    jge .got_wend
    movzx eax, byte [r12 + rcx]
    cmp al, ' '
    je .got_wend
    cmp al, 9
    je .got_wend
    cmp al, 10
    je .got_wend
    cmp al, 13
    je .got_wend
    inc ecx
    jmp .find_wend
.got_wend:
    mov [rsp + 20], ecx         ; word_end
    ; white-space: nowrap -> never wrap or split!
    cmp dword [rsp + 28], 0
    jne .word_fits
    ; Candidate run is [run_start .. word_end)
    mov r9d, [rsp + 12]
    lea rdi, [r12 + r9]
    mov esi, ecx
    sub esi, r9d                ; cand_len
    mov edx, [rsp + 0]          ; px_size
    mov ecx, [rsp + 4]          ; style_flags
    call fb_measure_text_styled
    add eax, [rbx + LCTX_CUR_X]
    cmp eax, [rbx + LCTX_RIGHT_X]
    jle .word_fits

    ; Word didn't fit in candidate run!
    mov r10d, [rsp + 16]        ; run_end
    cmp r10d, [rsp + 12]
    jg .emit_run_wrap           ; emit what fit so far, then wrap
    ; Even the first word doesn't fit on current line:
    mov eax, [rbx + LCTX_CUR_X]
    cmp eax, [rbx + LCTX_LEFT_X]
    jle .force_split_word       ; already at line start -> split long word!
    ; Wrap to new line and retry this word
    xor edi, edi
    call lay_flush_line
    jmp .word_in_run

.force_split_word:
    ; CSS Text Level 3 overflow-wrap: normal (default): never split normal-length words (<=24B)
    ; mid-word at line start! Only break ultra-long unbreakable tokens (>24B, e.g. long URLs).
    mov r9d, [rsp + 12]         ; run_start
    mov ecx, [rsp + 20]         ; word_end
    mov eax, ecx
    sub eax, r9d
    cmp eax, 24
    jle .fsw_whole
    lea eax, [r9d + 1]
    cmp eax, ecx
    jge .fsw_start
    cmp byte [r12 + r9], 0xC2
    jne .fsw_start
    cmp byte [r12 + r9 + 1], 0xA0
    jne .fsw_start
.fsw_whole:
    lea rdi, [r12 + r9]
    mov esi, ecx
    sub esi, r9d
    mov edx, r14d
    call lay_emit_text_slice
    mov r15d, [rsp + 20]        ; pos = word_end
    jmp .w_loop
.fsw_start:
    ; Binary search max k in [1 .. word_end - run_start] that fits in avail_w
    mov eax, [rbx + LCTX_RIGHT_X]
    sub eax, [rbx + LCTX_LEFT_X]
    cmp eax, 8
    jge .fsw_av_ok
    mov eax, 8
.fsw_av_ok:
    mov [rsp + 24], eax         ; avail_w
    mov r9d, [rsp + 12]         ; run_start
    mov ecx, [rsp + 20]         ; word_end
    sub ecx, r9d                ; hi = word_len
    mov ebp, 1                  ; best = 1
    mov r15d, 1                 ; lo = 1
.fsw_bs:
    cmp r15d, ecx
    jg .fsw_emit
    mov eax, r15d
    add eax, ecx
    shr eax, 1                  ; mid
    push rcx
    push rax
    mov r9d, [rsp + 12 + 16]    ; run_start
    lea rdi, [r12 + r9]
    mov esi, eax
    mov edx, [rsp + 0 + 16]     ; px_size
    mov ecx, [rsp + 4 + 16]     ; style_flags
    call fb_measure_text_styled
    mov r8d, eax                ; measured_w
    pop rax                     ; mid
    pop rcx                     ; hi
    cmp r8d, [rsp + 24]
    jg .fsw_too_wide
    mov ebp, eax                ; best = mid
    lea r15d, [eax + 1]         ; lo = mid + 1
    jmp .fsw_bs
.fsw_too_wide:
    lea ecx, [eax - 1]          ; hi = mid - 1
    jmp .fsw_bs
.fsw_emit:
    mov r9d, [rsp + 12]         ; run_start
    lea rdi, [r12 + r9]
    mov esi, ebp                ; best len
    mov edx, r14d
    call lay_emit_text_slice
    mov r15d, [rsp + 12]
    add r15d, ebp               ; pos = run_start + best
    xor edi, edi
    call lay_flush_line
    jmp .w_loop

.word_fits:
    mov ecx, [rsp + 20]         ; word_end
    mov [rsp + 16], ecx         ; run_end = word_end
    mov r15d, ecx               ; pos = word_end
    ; Can we include a following single ' ' + next word in the same slice?
    lea eax, [r15d + 1]
    cmp eax, r13d
    jge .emit_run_done
    cmp byte [r12 + r15], ' '
    jne .emit_run_done
    movzx eax, byte [r12 + r15 + 1]
    cmp al, ' '
    je .emit_run_done
    cmp al, 9
    je .emit_run_done
    cmp al, 10
    je .emit_run_done
    cmp al, 13
    je .emit_run_done
    ; Advance past single space and try to pull next word into same run!
    inc r15d
    jmp .word_in_run

.emit_run_wrap:
    ; Emit [run_start .. run_end), then flush line and continue from r15d
    mov r9d, [rsp + 12]
    mov r10d, [rsp + 16]
    lea rdi, [r12 + r9]
    mov esi, r10d
    sub esi, r9d
    mov edx, r14d
    call lay_emit_text_slice
    xor edi, edi
    call lay_flush_line
    jmp .w_loop

.emit_run_done:
    mov r9d, [rsp + 12]
    mov r10d, [rsp + 16]
    lea rdi, [r12 + r9]
    mov esi, r10d
    sub esi, r9d
    mov edx, r14d
    call lay_emit_text_slice
    jmp .w_loop

    ; --- <pre> literal line-by-line mode ---
.pre_mode:
    xor r15d, r15d
.pre_loop:
    cmp r15d, r13d
    jge .done
    mov ebp, r15d               ; line_start (callee-saved!)
.pre_scan:
    cmp r15d, r13d
    jge .pre_emit
    mov al, [r12 + r15]
    cmp al, 10
    je .pre_nl
    cmp al, 13
    je .pre_cr
    inc r15d
    jmp .pre_scan
.pre_cr:
    mov esi, r15d
    sub esi, ebp
    lea rdi, [r12 + rbp]
    mov edx, r14d
    call lay_emit_text_slice
    inc r15d
    jmp .pre_loop
.pre_nl:
    mov esi, r15d
    sub esi, ebp
    lea rdi, [r12 + rbp]
    mov edx, r14d
    call lay_emit_text_slice
    mov edi, 1
    call lay_flush_line
    inc r15d
    jmp .pre_loop
.pre_emit:
    mov esi, r15d
    sub esi, ebp
    lea rdi, [r12 + rbp]
    mov edx, r14d
    call lay_emit_text_slice

.done:
    add rsp, 48
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
.ret_now:
    ret

; ============================================================================
; Internal helper: lay_find_first_text(rbx=ctx, edi=node_idx, rsi=out_ptr_ptr, rdx=out_len_ptr) -> eax (1/0)
; Finds first non-empty text node inside an element (used for <button> labels).
; ============================================================================
lay_find_first_text:
    push r12
    mov r8, [rbx + LCTX_NODES]
    mov rax, [rbx + LCTX_DOC]
    mov r9d, [rax + DOC_NODE_COUNT]
    movsxd rcx, edi
    shl rcx, 7
    mov r12d, [r8 + rcx + NODE_FIRST_CHILD]
.loop:
    test r12d, r12d
    js .not_found
    cmp r12d, r9d
    jge .not_found
    movsxd rcx, r12d
    shl rcx, 7
    cmp dword [r8 + rcx + NODE_TYPE], NODE_TEXT
    jne .next
    mov eax, [r8 + rcx + NODE_TEXT_LEN]
    test eax, eax
    jle .next
    mov r10, [r8 + rcx + NODE_TEXT_PTR]
    mov [rsi], r10
    mov [rdx], eax
    mov eax, 1
    pop r12
    ret
.next:
    mov r12d, [r8 + rcx + NODE_NEXT_SIBLING]
    jmp .loop
.not_found:
    xor eax, eax
    pop r12
    ret

; ============================================================================
; Internal helper: lay_find_first_text_deep(rbx=ctx, edi=node_idx, rsi=out_ptr_ptr,
;                                           rdx=out_len_ptr, ecx=depth) -> eax (1/0)
; Recursively finds first non-whitespace text node inside an element subtree
; (used for <select> first option and unstyled <button> text detection).
; ============================================================================
lay_find_first_text_deep:
    cmp ecx, 8
    jge .ret0
    test edi, edi
    js .ret0
    mov rax, [rbx + LCTX_DOC]
    cmp edi, [rax + DOC_NODE_COUNT]
    jge .ret0
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8                  ; 4 pushes + ret + 8 = 48 (16-byte aligned)
    mov r13, rsi                ; out_ptr_ptr
    mov r14, rdx                ; out_len_ptr
    mov r15d, ecx               ; depth

    mov r8, [rbx + LCTX_NODES]
    movsxd rax, edi
    shl rax, 7
    mov r12d, [r8 + rax + NODE_FIRST_CHILD]
.loop:
    test r12d, r12d
    js .nf
    mov rax, [rbx + LCTX_DOC]
    cmp r12d, [rax + DOC_NODE_COUNT]
    jge .nf
    mov r8, [rbx + LCTX_NODES]
    movsxd rcx, r12d
    shl rcx, 7
    lea r9, [r8 + rcx]
    test dword [r9 + NODE_FLAGS], (NFLAG_HIDDEN | NFLAG_SR_ONLY)
    jnz .next
    mov eax, [r9 + NODE_TYPE]
    cmp eax, NODE_TEXT
    je .chk_txt
    cmp eax, NODE_ELEMENT
    jne .next
    cmp byte [r9 + NODE_STYLE_DISPLAY], DISPLAY_NONE
    je .next
    mov eax, [r9 + NODE_TAG_ID]
    cmp eax, TAG_SCRIPT
    je .next
    cmp eax, TAG_STYLE
    je .next
    cmp eax, TAG_TEMPLATE
    je .next
    mov edi, r12d
    mov rsi, r13
    mov rdx, r14
    lea ecx, [r15d + 1]
    call lay_find_first_text_deep
    test eax, eax
    jnz .found_ret
    jmp .next

.chk_txt:
    mov r10, [r9 + NODE_TEXT_PTR]
    mov r11d, [r9 + NODE_TEXT_LEN]
    test r10, r10
    jz .next
    ; Trim leading/trailing ASCII whitespace
.tl:
    test r11d, r11d
    jle .next
    cmp byte [r10], ' '
    ja .tr
    inc r10
    dec r11d
    jmp .tl
.tr:
    test r11d, r11d
    jle .next
    cmp byte [r10 + r11 - 1], ' '
    ja .have_txt
    dec r11d
    jmp .tr
.have_txt:
    test r13, r13
    jz .ht_len
    mov [r13], r10
.ht_len:
    test r14, r14
    jz .found_ret
    mov [r14], r11d
.found_ret:
    mov eax, 1
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    ret
.next:
    mov r8, [rbx + LCTX_NODES]
    movsxd rcx, r12d
    shl rcx, 7
    mov r12d, [r8 + rcx + NODE_NEXT_SIBLING]
    jmp .loop
.nf:
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
.ret0:
    xor eax, eax
    ret

; ============================================================================
; Internal helper: lay_node_should_skip(rbx=ctx, edi=node_idx, rsi=node_ptr, rdx=ext_ptr) -> eax (1=skip, 0=keep)
; General HTML5/CSS4 hidden, screen-reader, template, closed dialog, and offscreen drawer filter.
; ============================================================================
lay_node_should_skip:
    test rsi, rsi
    jz .skip
    mov eax, [rsi + NODE_FLAGS]
    test eax, (NFLAG_HIDDEN | NFLAG_SR_ONLY)
    jnz .skip
    cmp dword [rsi + NODE_TYPE], NODE_ELEMENT
    jne .keep
    cmp byte [rsi + NODE_STYLE_DISPLAY], DISPLAY_NONE
    je .skip
    mov ecx, [rsi + NODE_TAG_ID]
    cmp ecx, TAG_HEAD
    je .skip
    cmp ecx, TAG_TITLE
    je .skip
    cmp ecx, TAG_STYLE
    je .skip
    cmp ecx, TAG_SCRIPT
    je .skip
    cmp ecx, TAG_TEMPLATE
    je .skip
    cmp ecx, TAG_SOURCE
    je .skip
    cmp ecx, TAG_NOSCRIPT
    je .skip

    ; Check CssExt: CEEF_SR_ONLY and offscreen / hidden fixed/absolute popovers & drawers
    test rdx, rdx
    jz .chk_attrs
    test byte [rdx + CE_EXTRA_FLAGS], CEEF_SR_ONLY
    jnz .skip
    test eax, (NFLAG_POS_FIXED | NFLAG_POS_ABS)
    jz .chk_attrs
    ; Out-of-flow hidden popovers/dropdowns (visibility:hidden or opacity:0) occupy zero flow & paint nothing!
    test dword [rdx + CE_POS_MASK], CEPM_VIS_HIDDEN
    jnz .skip
    cmp byte [rsi + NODE_OPACITY_OFF], 1
    je .skip
    cmp dword [rdx + CE_TX_PCT], -90
    jle .skip
    cmp dword [rdx + CE_TY_PCT], -90
    jle .skip
    cmp dword [rdx + CE_TX], -500
    jle .skip
    cmp dword [rdx + CE_TY], -500
    jle .skip
    ; Offscreen-anchored rotated corner ribbons (e.g. top:-64px; right:-64px; transform:rotate(45deg))
    test dword [rdx + CE_POS_MASK], CEPM_ROTATED
    jz .chk_attrs
    cmp dword [rdx + CE_TOP], -16
    jg .chk_attrs
    cmp dword [rdx + CE_RIGHT], -16
    jle .skip
    cmp dword [rdx + CE_LEFT], -16
    jle .skip

.chk_attrs:
    ; Closed <dialog> without open attribute -> skip!
    cmp ecx, TAG_DIALOG
    je .chk_dialog
    ; Fast exit if element has no attributes at all
    cmp dword [rsi + NODE_FIRST_ATTR], 0
    jl .keep
    ; Check HTML [hidden] attribute (unless author CSS explicitly set flex/grid/inline-flex)
    movzx eax, byte [rsi + NODE_STYLE_DISPLAY]
    cmp eax, DISPLAY_FLEX
    je .keep
    cmp eax, DISPLAY_GRID
    je .keep
    cmp eax, DISPLAY_INLINE_FLEX
    je .keep
    push r12
    mov r12d, edi
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel str_hidden]
    mov ecx, 6
    xor r8d, r8d
    xor r9d, r9d
    call lay_get_attr
    pop r12
    test eax, eax
    jnz .skip
    jmp .keep

.chk_dialog:
    push r12
    mov r12d, edi
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel str_open]
    mov ecx, 4
    xor r8d, r8d
    xor r9d, r9d
    call lay_get_attr
    pop r12
    test eax, eax
    jz .skip
.keep:
    xor eax, eax
    ret
.skip:
    mov eax, 1
    ret

; ============================================================================
; Internal helper: lay_measure_intrinsic_w(rbx=ctx, edi=node_idx, esi=avail_w, edx=depth)
;   -> eax = max_content border-box width (px)
;   -> edx = min_content border-box width (px)
; General intrinsic sizing for Flexbox, inline-flex, inline-block, and buttons.
; ============================================================================
lay_measure_intrinsic_w:
    cmp edx, 10
    jge .ret_zero
    test edi, edi
    js .ret_zero
    mov rcx, [rbx + LCTX_DOC]
    cmp edi, [rcx + DOC_NODE_COUNT]
    jge .ret_zero
    jmp .start
.ret_zero:
    xor eax, eax
    xor edx, edx
    ret
.start:

    push rbp
    mov rbp, rsp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 128                ; 5 pushes + ret + 128 = 176 (16-byte aligned!)

    ; Locals:
    ; [rsp+0]   = node_idx
    ; [rsp+4]   = avail_w
    ; [rsp+8]   = depth
    ; [rsp+12]  = chrome_w (p_left + p_right + bl_w + br_w)
    ; [rsp+16]  = saved_font_px
    ; [rsp+20]  = saved_scale
    ; [rsp+24]  = saved_bold
    ; [rsp+28]  = saved_tstyle
    ; [rsp+32]  = is_horiz (1=sum children horizontally, 0=block/vertical lines)
    ; [rsp+36]  = col_gap (for horizontal flex)
    ; [rsp+40]  = best_max
    ; [rsp+44]  = best_min
    ; [rsp+48]  = cur_line_max
    ; [rsp+52]  = child_cnt
    ; [rsp+56]  = px_size
    ; [rsp+60]  = style_flags
    ; [rsp+64]  = tmp_ptr (qword)
    ; [rsp+72]  = tmp_len (dword)
    ; [rsp+80]  = tmp_i64 (qword)
    ; [rsp+88]  = ext_ptr (qword)
    ; [rsp+96]  = is_nowrap_node (dword)
    ; [rsp+100] = space_w (dword)
    mov [rsp + 0], edi
    cmp esi, 32
    jge .av_ok
    mov esi, 32
.av_ok:
    mov [rsp + 4], esi
    mov [rsp + 8], edx

    movsxd r12, edi
    shl r12, 7
    add r12, [rbx + LCTX_NODES] ; r12 = DomNode*

    ; --- Text node measurement ---
    cmp dword [r12 + NODE_TYPE], NODE_TEXT
    jne .not_text
    cmp dword [rbx + LCTX_FONT_PX], 0
    jl .ret_0_pop
    mov r14, [r12 + NODE_TEXT_PTR]
    mov r15d, [r12 + NODE_TEXT_LEN]
    test r14, r14
    jz .ret_0_pop
    test r15d, r15d
    jle .ret_0_pop
    ; Trim leading/trailing ASCII whitespace
.t_tl:
    test r15d, r15d
    jle .ret_0_pop
    cmp byte [r14], ' '
    ja .t_tr
    inc r14
    dec r15d
    jmp .t_tl
.t_tr:
    test r15d, r15d
    jle .ret_0_pop
    cmp byte [r14 + r15 - 1], ' '
    ja .t_meas
    dec r15d
    jmp .t_tr
.t_meas:
    call lay_get_text_params
    mov [rsp + 56], eax         ; px_size
    mov [rsp + 60], edx         ; style_flags
    ; Measure max-content width (capped at 512 chars for speed)
    mov esi, r15d
    cmp esi, 512
    jle .t_len_ok
    mov esi, 512
.t_len_ok:
    mov rdi, r14
    mov edx, [rsp + 56]
    mov ecx, [rsp + 60]
    call fb_measure_text_styled
    mov r13d, eax               ; max_w

    ; If white-space: nowrap -> min_w = max_w!
    test dword [rbx + LCTX_TSTYLE], LCTX_TS_NOWRAP
    jz .t_find_min
    mov eax, r13d
    mov edx, r13d
    jmp .ret_pop

.t_find_min:
    ; Scan words (up to 256 bytes) to find longest single word width = min_w
    mov r10d, r15d
    cmp r10d, 256
    jle .t_mw_go
    mov r10d, 256
.t_mw_go:
    xor r8d, r8d                ; pos = 0
    xor r9d, r9d                ; max_word_w = 0
.t_mw_loop:
    cmp r8d, r10d
    jge .t_mw_done
.t_mw_ws:
    cmp r8d, r10d
    jge .t_mw_done
    cmp byte [r14 + r8], ' '
    ja .t_mw_ws_end
    inc r8d
    jmp .t_mw_ws
.t_mw_ws_end:
    mov r11d, r8d               ; wstart
.t_mw_scan:
    cmp r8d, r10d
    jge .t_mw_wlen
    cmp byte [r14 + r8], ' '
    jbe .t_mw_wlen
    inc r8d
    jmp .t_mw_scan
.t_mw_wlen:
    mov esi, r8d
    sub esi, r11d
    jle .t_mw_loop
    push r8
    push r9
    push r10
    sub rsp, 8
    lea rdi, [r14 + r11]
    mov edx, [rsp + 56 + 32]
    mov ecx, [rsp + 60 + 32]
    call fb_measure_text_styled
    add rsp, 8
    pop r10
    pop r9
    pop r8
    cmp eax, r9d
    jle .t_mw_loop
    mov r9d, eax
    jmp .t_mw_loop
.t_mw_done:
    cmp r9d, r13d
    jle .t_mw_ok
    mov r9d, r13d
.t_mw_ok:
    mov eax, r13d
    mov edx, r9d
    jmp .ret_pop

    ; --- Element node measurement ---
.not_text:
    cmp dword [r12 + NODE_TYPE], NODE_ELEMENT
    jne .ret_0_pop
    mov edi, [rsp + 0]
    call css_get_ext
    mov [rsp + 88], rax         ; ext_ptr
    mov r13, rax                ; r13 = ext_ptr

    ; Skip hidden / sr-only / template / closed dialog / offscreen drawers
    mov edi, [rsp + 0]
    mov rsi, r12
    mov rdx, r13
    call lay_node_should_skip
    test eax, eax
    jnz .ret_0_pop

    ; Compute box chrome = p_left + p_right + bl_w + br_w
    mov eax, [r12 + NODE_STYLE_P_LEFT]
    add eax, [r12 + NODE_STYLE_P_RIGHT]
    test r13, r13
    jz .chr_done
    add eax, [r13 + CE_BL_W]
    add eax, [r13 + CE_BR_W]
.chr_done:
    mov [rsp + 12], eax         ; chrome_w

    ; Check if this element itself forces nowrap / flex-shrink:0
    xor ecx, ecx
    test dword [r12 + NODE_FLAGS], NFLAG_NOWRAP
    jz .nw_c1
    mov ecx, 1
.nw_c1:
    test r13, r13
    jz .nw_set
    test byte [r13 + CE_EXTRA_FLAGS], CEEF_NOWRAP
    jnz .nw_yes
    test dword [r13 + CE_POS_MASK], CEPM_WS_NOWRAP
    jnz .nw_yes
    cmp dword [rsp + 8], 0
    jne .nw_set
    cmp byte [r13 + CE_FLEX_SHRINK], 0
    jne .nw_set
.nw_yes:
    mov ecx, 1
.nw_set:
    mov [rsp + 96], ecx         ; is_nowrap_node

    ; Check explicit CE_FLEX_BASIS (at depth==0) or CE_WIDTH
    test r13, r13
    jz .chk_leaf_tags
    xor eax, eax
    cmp dword [rsp + 8], 0
    jne .chk_ce_w
    ; CSS Flexbox §9.2: flex-basis: 0px / 0% (CEPM_BASIS_ZERO) overrides width: 100%!
    test dword [r13 + CE_POS_MASK], CEPM_BASIS_ZERO
    jz .chk_fb_nz
    mov eax, [r13 + CE_MIN_W]
    cmp eax, 1
    jge .fbz_ret
    mov eax, 1
.fbz_ret:
    mov edx, eax
    jmp .ret_pop
.chk_fb_nz:
    mov eax, [r13 + CE_FLEX_BASIS]
    test eax, eax
    jnz .resolve_expl_w
.chk_ce_w:
    mov eax, [r13 + CE_WIDTH]
    test eax, eax
    jz .chk_leaf_tags
    jns .resolve_expl_w
    ; CSS Sizing Level 3 §5.2: percentage width (e.g. width: 100%) cannot resolve at depth > 0
    ; (indefinite parent) or on flex-grow items (grow distributes free space from content/basis).
    ; For grow == 0 flex items (e.g. width: 100% wrapper or flex-wrap row breaker), honor avail_w
    ; as hypothetical main size while keeping min_w shrinkable!
    cmp dword [rsp + 8], 0
    jg .chk_leaf_tags
    movzx ecx, byte [r12 + NODE_STYLE_FLEX_GROW]
    and ecx, 0x0F
    test ecx, ecx
    jnz .chk_leaf_tags
.resolve_expl_w:
    test eax, eax
    jns .expl_px
    ; Negative: -(pct * 100) relative to avail_w
    neg eax
    mov ecx, [rsp + 4]
    imul rax, rcx
    add rax, 5000
    xor edx, edx
    mov rcx, 10000
    div rcx
.expl_px:
    test dword [r12 + NODE_FLAGS], NFLAG_BOX_BORDER
    jnz .expl_clamp
    add eax, [rsp + 12]         ; + chrome_w
.expl_clamp:
    mov ecx, [r13 + CE_MAX_W]
    test ecx, ecx
    jle .ec_min
    test dword [r12 + NODE_FLAGS], NFLAG_BOX_BORDER
    jnz .ec_mx_cmp
    add ecx, [rsp + 12]
.ec_mx_cmp:
    cmp eax, ecx
    jle .ec_min
    mov eax, ecx
.ec_min:
    mov ecx, [r13 + CE_MIN_W]
    test ecx, ecx
    jle .ec_done
    test dword [r12 + NODE_FLAGS], NFLAG_BOX_BORDER
    jnz .ec_mn_cmp
    add ecx, [rsp + 12]
.ec_mn_cmp:
    cmp eax, ecx
    jge .ec_done
    mov eax, ecx
.ec_done:
    mov edx, eax                ; min_w = explicit w (or CE_MIN_W if shrinkable)
    cmp dword [rsp + 96], 0
    jne .ret_pop
    mov ecx, [r13 + CE_MIN_W]
    test ecx, ecx
    jg .ec_min_ret
    ; Allow flex-basis or percentage-width items with shrink!=0 to shrink gracefully down to 48px
    cmp dword [rsp + 8], 0
    jne .ret_pop
    cmp dword [r13 + CE_FLEX_BASIS], 0
    jne .ec_sh_48
    cmp dword [r13 + CE_WIDTH], 0
    jge .ret_pop
.ec_sh_48:
    mov edx, 48
    cmp edx, eax
    jle .ret_pop
    mov edx, eax
    jmp .ret_pop
.ec_min_ret:
    mov edx, ecx
    jmp .ret_pop

    ; --- Leaf / Replaced HTML Tags ---
.chk_leaf_tags:
    mov r14d, [r12 + NODE_TAG_ID]
    cmp r14d, TAG_BR
    je .ret_0_pop
    cmp r14d, TAG_HR
    je .ret_0_pop
    cmp r14d, TAG_IMG
    je .leaf_img
    cmp r14d, TAG_SVG
    je .leaf_img
    cmp r14d, TAG_INPUT
    je .leaf_input
    cmp r14d, TAG_SELECT
    je .leaf_select
    cmp r14d, TAG_TEXTAREA
    je .leaf_textarea
    cmp r14d, TAG_CANVAS
    je .leaf_canvas
    cmp r14d, TAG_VIDEO
    je .leaf_video
    jmp .container_meas

.leaf_img:
    mov eax, [r12 + NODE_IMG_INDEX]
    xor r15d, r15d
    test eax, eax
    js .limg_attr
    mov rcx, [rbx + LCTX_DOC]
    cmp eax, [rcx + DOC_IMAGE_COUNT]
    jge .limg_attr
    mov rcx, [rbx + LCTX_IMAGES]
    test rcx, rcx
    jz .limg_attr
    imul rax, IMG_SIZE
    cmp dword [rcx + rax + IMG_VALID], 0
    je .limg_attr
    mov r15d, [rcx + rax + IMG_WIDTH]
.limg_attr:
    ; For rasterized <svg>, svg_render_dom_node already computed final pixel width from CSS/viewBox!
    cmp r14d, TAG_SVG
    jne .limg_attr_go
    test r15d, r15d
    jg .limg_fin
.limg_attr_go:
    mov rdi, rbx
    mov esi, [rsp + 0]
    lea rdx, [rel str_width]
    mov ecx, 5
    lea r8, [rsp + 64]
    lea r9, [rsp + 72]
    call lay_get_attr
    test eax, eax
    jz .limg_fin
    ; Ignore percentage width attributes like width="100%"
    mov rcx, [rsp + 64]
    mov edx, [rsp + 72]
    test edx, edx
    jle .limg_fin
    cmp byte [rcx + rdx - 1], '%'
    je .limg_fin
    mov rdi, rcx
    mov rsi, rdx
    lea rdx, [rsp + 80]
    call dec_to_i64
    mov rax, [rsp + 80]
    cmp rax, 1
    jl .limg_fin
    cmp rax, 2048
    jg .limg_fin
    mov r15d, eax
.limg_fin:
    ; Honor CSS explicit height with width:auto (e.g. aspect-ratio SVG height: 54px; width: auto!)
    test r13, r13
    jz .limg_fin2
    cmp dword [r13 + CE_WIDTH], 0
    jne .limg_fin2
    mov ecx, [r13 + CE_HEIGHT]
    test ecx, ecx
    jle .limg_fin2
    mov eax, [r12 + NODE_IMG_INDEX]
    test eax, eax
    js .limg_fin2
    mov rdx, [rbx + LCTX_IMAGES]
    test rdx, rdx
    jz .limg_fin2
    imul rax, IMG_SIZE
    mov edi, [rdx + rax + IMG_HEIGHT]
    test edi, edi
    jle .limg_fin2
    mov eax, [rdx + rax + IMG_WIDTH]
    imul eax, ecx
    xor edx, edx
    div edi
    cmp eax, 1
    jl .limg_fin2
    mov r15d, eax
.limg_fin2:
    test r15d, r15d
    jg .limg_ok
    cmp r14d, TAG_SVG
    je .ret_0_pop
    mov r15d, 24
.limg_ok:
    mov eax, r15d
    add eax, [rsp + 12]
    mov edx, eax
    jmp .apply_minmax_ret

.leaf_canvas:
    mov eax, 300
    add eax, [rsp + 12]
    mov edx, eax
    jmp .apply_minmax_ret

.leaf_video:
    mov eax, 320
    add eax, [rsp + 12]
    mov edx, eax
    jmp .apply_minmax_ret

.leaf_select:
    mov edi, [rsp + 0]
    lea rsi, [rsp + 64]
    lea rdx, [rsp + 72]
    xor ecx, ecx
    call lay_find_first_text_deep
    mov r15d, 120
    test eax, eax
    jz .lsel_fin
    call lay_get_text_params
    mov ecx, edx
    mov edx, eax
    mov rdi, [rsp + 64]
    mov esi, [rsp + 72]
    call fb_measure_text_styled
    add eax, 36
    cmp eax, 90
    jge .lsel_cmax
    mov eax, 90
.lsel_cmax:
    cmp eax, 260
    jle .lsel_set
    mov eax, 260
.lsel_set:
    mov r15d, eax
.lsel_fin:
    mov eax, r15d
    mov edx, r15d
    jmp .apply_minmax_ret

.leaf_textarea:
    mov eax, [rsp + 4]
    cmp eax, 320
    jle .lta_ok
    mov eax, 320
.lta_ok:
    mov edx, 120
    cmp edx, eax
    jle .apply_minmax_ret
    mov edx, eax
    jmp .apply_minmax_ret

.leaf_input:
    mov rdi, rbx
    mov esi, [rsp + 0]
    lea rdx, [rel str_type]
    mov ecx, 4
    lea r8, [rsp + 64]
    lea r9, [rsp + 72]
    call lay_get_attr
    test eax, eax
    jz .linp_text
    mov rdi, [rsp + 64]
    mov esi, [rsp + 72]
    lea rdx, [rel str_hidden]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .ret_0_pop
    mov rdi, [rsp + 64]
    mov esi, [rsp + 72]
    lea rdx, [rel str_checkbox]
    mov ecx, 8
    call str_eq_ci
    test eax, eax
    jnz .linp_chk
    mov rdi, [rsp + 64]
    mov esi, [rsp + 72]
    lea rdx, [rel str_radio]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .linp_chk
    mov rdi, [rsp + 64]
    mov esi, [rsp + 72]
    lea rdx, [rel str_submit]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .linp_btn
    mov rdi, [rsp + 64]
    mov esi, [rsp + 72]
    lea rdx, [rel str_button]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .linp_btn
    mov rdi, [rsp + 64]
    mov esi, [rsp + 72]
    lea rdx, [rel str_reset]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .linp_btn
.linp_text:
    mov eax, [rsp + 4]
    cmp eax, 240
    jle .linp_t_ok
    mov eax, 240
.linp_t_ok:
    mov edx, 100
    cmp edx, eax
    jle .apply_minmax_ret
    mov edx, eax
    jmp .apply_minmax_ret
.linp_chk:
    mov eax, 16
    mov edx, 16
    jmp .apply_minmax_ret
.linp_btn:
    mov rdi, rbx
    mov esi, [rsp + 0]
    lea rdx, [rel str_value]
    mov ecx, 5
    lea r8, [rsp + 64]
    lea r9, [rsp + 72]
    call lay_get_attr
    test eax, eax
    jnz .linp_b_meas
    lea rax, [rel str_default_submit]
    mov [rsp + 64], rax
    mov dword [rsp + 72], 6
.linp_b_meas:
    call lay_get_text_params
    mov ecx, edx
    mov edx, eax
    mov rdi, [rsp + 64]
    mov esi, [rsp + 72]
    call fb_measure_text_styled
    add eax, 28
    cmp eax, 64
    jge .linp_b_ok
    mov eax, 64
.linp_b_ok:
    mov edx, eax
    jmp .apply_minmax_ret

    ; --- Container element: save/apply inherited font styles and walk children ---
.container_meas:
    mov eax, [rbx + LCTX_FONT_PX]
    mov [rsp + 16], eax
    mov eax, [rbx + LCTX_SCALE]
    mov [rsp + 20], eax
    mov eax, [rbx + LCTX_BOLD]
    mov [rsp + 24], eax
    mov eax, [rbx + LCTX_TSTYLE]
    mov [rsp + 28], eax

    ; Apply this node's font-size, weight, italic, mono, uppercase, nowrap
    test r13, r13
    jz .cm_style_node
    mov ecx, [r13 + CE_FONT_SIZE]
    test ecx, ecx
    jz .cm_fw
    mov [rbx + LCTX_FONT_PX], ecx
.cm_fw:
    mov ecx, [r13 + CE_FONT_WEIGHT]
    test ecx, ecx
    jle .cm_td
    cmp ecx, 600
    jl .cm_fw_norm
    mov dword [rbx + LCTX_BOLD], 1
    jmp .cm_td
.cm_fw_norm:
    mov dword [rbx + LCTX_BOLD], 0
.cm_td:
    test dword [r13 + CE_TEXT_DEC], 8
    jz .cm_nw
    or dword [rbx + LCTX_TSTYLE], TSTYLE_UPPERCASE
.cm_nw:
    test dword [r13 + CE_POS_MASK], CEPM_SERIF
    jz .cm_clr_serif
    or dword [rbx + LCTX_TSTYLE], TSTYLE_SERIF
    cmp dword [r13 + CE_FONT_SIZE], 36
    jl .cm_nw2
    cmp dword [r13 + CE_FONT_WEIGHT], 500
    jl .cm_nw2
    mov dword [rbx + LCTX_BOLD], 1
    jmp .cm_nw2
.cm_clr_serif:
    and dword [rbx + LCTX_TSTYLE], ~TSTYLE_SERIF
.cm_nw2:
    test byte [r13 + CE_EXTRA_FLAGS], CEEF_NOWRAP
    jnz .cm_set_nw
    test dword [r13 + CE_POS_MASK], CEPM_WS_NOWRAP
    jz .cm_style_node
.cm_set_nw:
    or dword [rbx + LCTX_TSTYLE], LCTX_TS_NOWRAP

.cm_style_node:
    cmp byte [r12 + NODE_STYLE_WEIGHT], 0
    je .cm_sc
    mov dword [rbx + LCTX_BOLD], 1
.cm_sc:
    cmp byte [r12 + NODE_STYLE_SCALE], 2
    jne .cm_sc1
    mov dword [rbx + LCTX_SCALE], 2
    jmp .cm_fl
.cm_sc1:
    test r13, r13
    jz .cm_fl
    test dword [r13 + CE_POS_MASK], CEPM_FS_SET
    jz .cm_fl
    mov dword [rbx + LCTX_SCALE], 1
.cm_fl:
    movzx eax, byte [r12 + NODE_STYLE_FLAGS]
    test al, SFLAG_MONO
    jz .cm_up
    or dword [rbx + LCTX_TSTYLE], TSTYLE_MONO
.cm_up:
    test al, SFLAG_UPPERCASE
    jz .cm_it
    or dword [rbx + LCTX_TSTYLE], TSTYLE_UPPERCASE
.cm_it:
    cmp byte [r12 + NODE_STYLE_ITALIC], 0
    je .cm_nwf
    or dword [rbx + LCTX_TSTYLE], TSTYLE_ITALIC
.cm_nwf:
    test dword [r12 + NODE_FLAGS], NFLAG_NOWRAP
    jz .cm_tag_adj
    or dword [rbx + LCTX_TSTYLE], LCTX_TS_NOWRAP
.cm_tag_adj:
    cmp r14d, TAG_B
    jne .cm_t_c
    mov dword [rbx + LCTX_BOLD], 1
.cm_t_c:
    cmp r14d, TAG_CODE
    je .cm_set_m
    cmp r14d, TAG_PRE
    jne .cm_t_i
.cm_set_m:
    or dword [rbx + LCTX_TSTYLE], TSTYLE_MONO
.cm_t_i:
    cmp r14d, TAG_I
    jne .cm_mode
    or dword [rbx + LCTX_TSTYLE], TSTYLE_ITALIC

.cm_mode:
    ; Determine horizontal summing mode vs block line-stacking mode
    mov dword [rsp + 32], 0     ; is_horiz = 0
    mov dword [rsp + 36], 0     ; col_gap = 0
    movzx eax, byte [r12 + NODE_STYLE_DISPLAY]
    cmp eax, DISPLAY_FLEX
    je .cm_is_flex
    cmp eax, DISPLAY_INLINE_FLEX
    je .cm_is_flex
    cmp eax, DISPLAY_INLINE
    je .cm_set_h
    cmp eax, DISPLAY_INLINE_BLOCK
    je .cm_set_h
    cmp eax, DISPLAY_CONTENTS
    je .cm_set_h
    cmp eax, DISPLAY_TABLE
    je .cm_set_h
    cmp eax, DISPLAY_TABLE_ROW
    je .cm_set_h
    cmp eax, DISPLAY_BLOCK
    je .cm_walk
    cmp eax, DISPLAY_GRID
    je .cm_is_grid
    cmp r14d, TAG_BUTTON
    je .cm_set_h
    cmp r14d, TAG_A
    je .cm_set_h
    cmp r14d, TAG_SPAN
    je .cm_set_h
    cmp r14d, TAG_B
    je .cm_set_h
    cmp r14d, TAG_I
    je .cm_set_h
    cmp r14d, TAG_CODE
    je .cm_set_h
    cmp r14d, TAG_LABEL
    je .cm_set_h
    jmp .cm_walk

.cm_is_grid:
    ; Multi-column CSS Grid: measure columns horizontally (with column-gap)!
    cmp byte [r12 + NODE_GRID_COLS_OFF], 2
    jb .cm_walk
    mov dword [rsp + 32], 1
    movzx ecx, byte [r12 + NODE_STYLE_FLEX_GAP]
    test r13, r13
    jz .cm_gg_st
    cmp dword [r13 + CE_COL_GAP], 0
    jle .cm_gg_st
    mov ecx, [r13 + CE_COL_GAP]
.cm_gg_st:
    mov [rsp + 36], ecx
    jmp .cm_walk
.cm_is_flex:
    movzx ecx, byte [r12 + NODE_STYLE_FLEX_DIR]
    and ecx, 0x7F
    cmp ecx, FLEX_DIR_COL
    je .cm_walk
    mov dword [rsp + 32], 1     ; horizontal flex row!
    movzx ecx, byte [r12 + NODE_STYLE_FLEX_GAP]
    test r13, r13
    jz .cm_fg_st
    cmp dword [r13 + CE_COL_GAP], 0
    jle .cm_fg_st
    mov ecx, [r13 + CE_COL_GAP]
.cm_fg_st:
    mov [rsp + 36], ecx
    jmp .cm_walk
.cm_set_h:
    mov dword [rsp + 32], 1

.cm_walk:
    mov dword [rsp + 40], 0     ; best_max = 0
    mov dword [rsp + 44], 0     ; best_min = 0
    mov dword [rsp + 48], 0     ; cur_line_max = 0
    mov dword [rsp + 52], 0     ; child_cnt = 0
    mov r15d, [r12 + NODE_FIRST_CHILD]

.cm_ch_loop:
    test r15d, r15d
    js .cm_ch_done
    mov rax, [rbx + LCTX_DOC]
    cmp r15d, [rax + DOC_NODE_COUNT]
    jge .cm_ch_done

    movsxd rcx, r15d
    shl rcx, 7
    add rcx, [rbx + LCTX_NODES] ; child DomNode*

    ; Skip out-of-flow positioned children
    cmp dword [rcx + NODE_TYPE], NODE_ELEMENT
    jne .cm_ch_go
    test dword [rcx + NODE_FLAGS], (NFLAG_POS_ABS | NFLAG_POS_FIXED)
    jnz .cm_ch_next

    ; Break virtual line on <br>
    cmp dword [rcx + NODE_TAG_ID], TAG_BR
    jne .cm_ch_go
    mov eax, [rsp + 48]
    cmp eax, [rsp + 40]
    jle .cm_br_rst
    mov [rsp + 40], eax
.cm_br_rst:
    mov dword [rsp + 48], 0
    jmp .cm_ch_next

.cm_ch_go:
    push rcx
    mov edi, r15d
    mov esi, [rsp + 4 + 8]
    mov edx, [rsp + 8 + 8]
    inc edx
    call lay_measure_intrinsic_w ; eax = ch_max, edx = ch_min
    pop rcx

    ; Add child horizontal margins (if positive) for elements
    cmp dword [rcx + NODE_TYPE], NODE_ELEMENT
    jne .cm_ch_comb
    mov r8d, [rcx + NODE_STYLE_M_LEFT]
    test r8d, r8d
    jle .cm_cmr
    add eax, r8d
    add edx, r8d
.cm_cmr:
    mov r8d, [rcx + NODE_STYLE_M_RIGHT]
    test r8d, r8d
    jle .cm_ch_comb
    add eax, r8d
    add edx, r8d

.cm_ch_comb:
    test eax, eax
    jle .cm_ch_next

    cmp dword [rsp + 32], 0
    jne .cm_comb_horiz

    ; Block container: check if child is block-level vs inline
    cmp dword [rcx + NODE_TYPE], NODE_TEXT
    je .cm_comb_inline
    movzx r8d, byte [rcx + NODE_STYLE_DISPLAY]
    cmp r8d, DISPLAY_INLINE
    je .cm_comb_inline
    cmp r8d, DISPLAY_INLINE_BLOCK
    je .cm_comb_inline
    cmp r8d, DISPLAY_INLINE_FLEX
    je .cm_comb_inline
    cmp r8d, DISPLAY_CONTENTS
    je .cm_comb_inline
    ; Block child: flush cur_line_max, take max(best_max, ch_max)
    mov r9d, [rsp + 48]
    cmp r9d, [rsp + 40]
    jle .cm_blk_m
    mov [rsp + 40], r9d
.cm_blk_m:
    mov dword [rsp + 48], 0
    cmp eax, [rsp + 40]
    jle .cm_blk_min
    mov [rsp + 40], eax
.cm_blk_min:
    cmp edx, [rsp + 44]
    jle .cm_ch_next
    mov [rsp + 44], edx
    jmp .cm_ch_next

.cm_comb_inline:
    add [rsp + 48], eax
    cmp edx, [rsp + 44]
    jle .cm_ch_next
    mov [rsp + 44], edx
    jmp .cm_ch_next

.cm_comb_horiz:
    ; Add gap before 2nd+ child
    cmp dword [rsp + 52], 0
    je .cm_h_add
    mov r8d, [rsp + 36]
    add [rsp + 40], r8d
    add [rsp + 44], r8d
.cm_h_add:
    add [rsp + 40], eax
    ; For horizontal flex/inline: accumulate min_w if nowrap or flex-row, else max(min_w)
    cmp dword [rsp + 96], 0
    jne .cm_h_min_sum
    cmp dword [rsp + 36], 0
    jg .cm_h_min_sum
    cmp byte [r12 + NODE_STYLE_DISPLAY], DISPLAY_FLEX
    je .cm_h_min_sum
    cmp byte [r12 + NODE_STYLE_DISPLAY], DISPLAY_INLINE_FLEX
    je .cm_h_min_sum
    cmp edx, [rsp + 44]
    jle .cm_h_cnt
    mov [rsp + 44], edx
    jmp .cm_h_cnt
.cm_h_min_sum:
    add [rsp + 44], edx
.cm_h_cnt:
    inc dword [rsp + 52]

.cm_ch_next:
    movsxd rax, r15d
    shl rax, 7
    add rax, [rbx + LCTX_NODES]
    mov r15d, [rax + NODE_NEXT_SIBLING]
    jmp .cm_ch_loop

.cm_ch_done:
    ; Flush final virtual line
    mov eax, [rsp + 48]
    cmp eax, [rsp + 40]
    jle .cm_chk_aft
    mov [rsp + 40], eax
.cm_chk_aft:
    ; Account for inline ::after text content (e.g. dropdown caret) or inline-block pseudo separator
    mov r13, [rsp + 88]
    test r13, r13
    jz .cm_restore_st
    test dword [r13 + CE_POS_MASK], CEPM_AFT_BOX
    jz .cm_chk_aft_txt
    test dword [r13 + CE_AFT_FLAGS], CEPF_INLINE
    jz .cm_chk_aft_txt
    add dword [rsp + 40], 15
    add dword [rsp + 44], 15
    jmp .cm_restore_st
.cm_chk_aft_txt:
    mov esi, [r13 + CE_AFTER_LEN]
    test esi, esi
    jle .cm_restore_st
    mov rdi, [r13 + CE_AFTER_PTR]
    test rdi, rdi
    jz .cm_restore_st
    push rdi
    push rsi
    call lay_get_text_params
    mov ecx, edx
    mov edx, eax
    pop rsi
    pop rdi
    call fb_measure_text_styled
    add eax, 6
    add [rsp + 40], eax
    add [rsp + 44], eax

.cm_restore_st:
    mov eax, [rsp + 16]
    mov [rbx + LCTX_FONT_PX], eax
    mov eax, [rsp + 20]
    mov [rbx + LCTX_SCALE], eax
    mov eax, [rsp + 24]
    mov [rbx + LCTX_BOLD], eax
    mov eax, [rsp + 28]
    mov [rbx + LCTX_TSTYLE], eax

    mov eax, [rsp + 40]         ; max_w
    mov edx, [rsp + 44]         ; min_w
    ; For unstyled text <button> with zero explicit padding, add default 20px horiz padding
    cmp r14d, TAG_BUTTON
    jne .cm_add_chr
    cmp dword [rsp + 12], 0
    jne .cm_add_chr
    test eax, eax
    jle .cm_add_chr
    add eax, 20
    add edx, 20
.cm_add_chr:
    add eax, [rsp + 12]         ; + chrome_w
    add edx, [rsp + 12]

    ; If nowrap / flex-shrink:0 / button -> min_w = max_w!
    cmp dword [rsp + 96], 0
    jne .cm_min_eq_max
    cmp r14d, TAG_BUTTON
    jne .apply_minmax_ret
.cm_min_eq_max:
    mov edx, eax

.apply_minmax_ret:
    mov r13, [rsp + 88]
    test r13, r13
    jz .cap_ret
    mov ecx, [r13 + CE_MAX_W]
    test ecx, ecx
    jle .amr_min
    test dword [r12 + NODE_FLAGS], NFLAG_BOX_BORDER
    jnz .amr_mx_c
    add ecx, [rsp + 12]
.amr_mx_c:
    cmp eax, ecx
    jle .amr_mx_m
    mov eax, ecx
.amr_mx_m:
    cmp edx, ecx
    jle .amr_min
    mov edx, ecx
.amr_min:
    mov ecx, [r13 + CE_MIN_W]
    test ecx, ecx
    jle .cap_ret
    test dword [r12 + NODE_FLAGS], NFLAG_BOX_BORDER
    jnz .amr_mn_c
    add ecx, [rsp + 12]
.amr_mn_c:
    cmp eax, ecx
    jge .amr_mn_m
    mov eax, ecx
.amr_mn_m:
    cmp edx, ecx
    jge .cap_ret
    mov edx, ecx

.cap_ret:
    mov ecx, [rsp + 4]
    shl ecx, 2                  ; cap at 4 * avail_w
    cmp eax, ecx
    jle .cap_min
    mov eax, ecx
.cap_min:
    cmp edx, eax
    jle .ret_pop
    mov edx, eax
    jmp .ret_pop

.ret_0_pop:
    xor eax, eax
    xor edx, edx
.ret_pop:
    add rsp, 128
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    ret

; ============================================================================
; Internal helper: lay_tr_has_nested_table(rbx=ctx, edi=tr_node_idx) -> eax (1 if wrapper table row)
; Checks if any direct <td>/<th> child of <tr> contains a direct <table> child.
; ============================================================================
lay_tr_has_nested_table:
    mov r8, [rbx + LCTX_NODES]
    mov rax, [rbx + LCTX_DOC]
    mov r9d, [rax + DOC_NODE_COUNT]
    movsxd rcx, edi
    shl rcx, 7
    mov edx, [r8 + rcx + NODE_FIRST_CHILD]
.td_loop:
    test edx, edx
    js .no
    cmp edx, r9d
    jge .no
    movsxd rcx, edx
    shl rcx, 7
    mov eax, [r8 + rcx + NODE_TAG_ID]
    cmp eax, TAG_TD
    je .chk_td
    cmp eax, TAG_TH
    jne .td_next
.chk_td:
    mov r10d, [r8 + rcx + NODE_FIRST_CHILD]
.ch_loop:
    test r10d, r10d
    js .td_next
    cmp r10d, r9d
    jge .td_next
    movsxd r11, r10d
    shl r11, 7
    cmp dword [r8 + r11 + NODE_TAG_ID], TAG_TABLE
    je .yes
    mov r10d, [r8 + r11 + NODE_NEXT_SIBLING]
    jmp .ch_loop
.td_next:
    mov edx, [r8 + rcx + NODE_NEXT_SIBLING]
    jmp .td_loop
.yes:
    mov eax, 1
    ret
.no:
    xor eax, eax
    ret

; ============================================================================
; Internal helper: lay_cell_measure(rbx=ctx, edi=node_idx, esi=depth)
;   -> eax = visible non-ws char count (capped at 64)
;   -> edx = ctrl_kind (0=none, 1=small img <=40px, 2=input/button/canvas/large img)
; Lightweight bounded subtree inspection for horizontal <tr> column sizing.
; ============================================================================
lay_cell_measure:
    xor eax, eax
    xor edx, edx
    cmp esi, 8
    jge .ret_now
    test edi, edi
    js .ret_now
    mov rcx, [rbx + LCTX_DOC]
    cmp edi, [rcx + DOC_NODE_COUNT]
    jge .ret_now

    push r12
    push r13
    push r14
    push r15
    sub rsp, 24                 ; 4 pushes + ret + 24 = 64 (16-byte aligned)
    ; [rsp+0] = total_chars, [rsp+4] = ctrl_kind, [rsp+8] = depth, [rsp+16] = tmp_val
    mov dword [rsp], 0
    mov dword [rsp + 4], 0
    mov [rsp + 8], esi

    mov r12, [rbx + LCTX_NODES]
    ; Shadow DOM v1: if container hosts a ShadowRoot, collect shadow root's children!
    push rdi
    mov esi, edi
    mov rdi, [rbx + LCTX_DOC]
    call dom_get_shadow_root
    pop rdi
    test eax, eax
    js .cf_use_self
    mov edi, eax
.cf_use_self:
    movsxd rax, edi
    shl rax, 7
    mov r13d, [r12 + rax + NODE_FIRST_CHILD]

.loop:
    test r13d, r13d
    js .done
    mov rax, [rbx + LCTX_DOC]
    cmp r13d, [rax + DOC_NODE_COUNT]
    jge .done
    cmp dword [rsp], 64
    jl .chk_node
    cmp dword [rsp + 4], 2
    jge .done

.chk_node:
    movsxd rcx, r13d
    shl rcx, 7
    lea r14, [r12 + rcx]
    test dword [r14 + NODE_FLAGS], NFLAG_HIDDEN
    jnz .next

    mov eax, [r14 + NODE_TYPE]
    cmp eax, NODE_TEXT
    je .is_text
    cmp eax, NODE_ELEMENT
    jne .next

    cmp byte [r14 + NODE_STYLE_DISPLAY], DISPLAY_NONE
    je .next
    mov eax, [r14 + NODE_TAG_ID]
    cmp eax, TAG_SCRIPT
    je .next
    cmp eax, TAG_STYLE
    je .next
    cmp eax, TAG_HEAD
    je .next
    cmp eax, TAG_TITLE
    je .next

    cmp eax, TAG_BUTTON
    je .mark_ctrl2
    cmp eax, TAG_CANVAS
    je .mark_ctrl2
    cmp eax, TAG_INPUT
    je .chk_input
    cmp eax, TAG_IMG
    je .chk_img
    cmp eax, TAG_SVG
    je .chk_img
    test byte [r14 + NODE_STYLE_FLAGS], SFLAG_HAS_BG
    jz .recurse
    cmp dword [rsp + 4], 1
    jge .recurse
    mov dword [rsp + 4], 1
    jmp .recurse

.chk_input:
    ; Skip type="hidden"
    lea rdx, [rel str_type]
    mov ecx, 4
    lea r8, [rsp + 16]
    lea r9, [rsp + 12]
    mov rdi, rbx
    mov esi, r13d
    call lay_get_attr
    test eax, eax
    jz .mark_ctrl2
    mov rdi, [rsp + 16]
    mov esi, [rsp + 12]
    lea rdx, [rel str_hidden]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .next
.mark_ctrl2:
    mov dword [rsp + 4], 2
    jmp .recurse

.chk_img:
    ; Check if valid decoded image with width > 40 -> ctrl_kind=2, else 1
    mov eax, [r14 + NODE_IMG_INDEX]
    test eax, eax
    js .img_small
    mov rcx, [rbx + LCTX_DOC]
    cmp eax, [rcx + DOC_IMAGE_COUNT]
    jge .img_small
    mov rcx, [rbx + LCTX_IMAGES]
    test rcx, rcx
    jz .img_small
    imul rax, IMG_SIZE
    cmp dword [rcx + rax + IMG_VALID], 0
    je .img_small
    cmp dword [rcx + rax + IMG_WIDTH], 40
    jg .mark_ctrl2
.img_small:
    cmp dword [rsp + 4], 1
    jge .next
    mov dword [rsp + 4], 1
    jmp .next

.is_text:
    mov rsi, [r14 + NODE_TEXT_PTR]
    mov ecx, [r14 + NODE_TEXT_LEN]
    test rsi, rsi
    jz .next
    xor r8d, r8d
    mov r9d, [rsp]
.t_cnt:
    cmp r8d, ecx
    jge .t_done
    cmp r9d, 64
    jge .t_done
    cmp byte [rsi + r8], ' '
    jbe .t_inc
    inc r9d
.t_inc:
    inc r8d
    jmp .t_cnt
.t_done:
    mov [rsp], r9d
    jmp .next

.recurse:
    mov edi, r13d
    mov esi, [rsp + 8]
    inc esi
    call lay_cell_measure
    add [rsp], eax
    cmp dword [rsp], 64
    jle .r_c
    mov dword [rsp], 64
.r_c:
    cmp edx, [rsp + 4]
    jle .next
    mov [rsp + 4], edx

.next:
    mov r13d, [r14 + NODE_NEXT_SIBLING]
    jmp .loop

.done:
    mov eax, [rsp]
    mov edx, [rsp + 4]
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
.ret_now:
    ret

; ============================================================================
; Internal helper: lay_layout_tr_row(rbx=ctx, edi=tr_node_idx) -> eax (1 handled, 0 fallback)
; Lays out >= 2 direct visible <td>/<th> children side-by-side in independent
; horizontal columns starting at the same row_y so inner block elements
; (<center>, <div>) in one cell never push sibling cells onto the next line.
; ============================================================================
lay_layout_tr_row:
    push rbp
    mov rbp, rsp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 768                ; 5 pushes + ret = 48B; 768 % 16 == 0 -> aligned!
    mov [rbp - 512], edi        ; save tr_node_idx
    mov dword [rbp - 760], 0    ; tr_min_h = 0

    ; Locals:
    ; [rbp - 40]  = n_cells (i32)
    ; [rbp - 44]  = row_y (i32)
    ; [rbp - 48]  = row_left (i32)
    ; [rbp - 52]  = row_right (i32)
    ; [rbp - 56]  = row_w (i32)
    ; [rbp - 60]  = max_y (i32)
    ; [rbp - 64]  = gap (i32)
    ; [rbp - 68]  = has_long (i32)
    ; [rbp - 72]  = fixed_sum (i32)
    ; [rbp - 76]  = weight_sum (i32)
    ; [rbp - 80]  = flex_count (i32)
    ; [rbp - 84]  = rem_w (i32)
    ; [rbp - 96]  = tmp_ptr (qword)
    ; [rbp - 104] = tmp_len (i32)
    ; [rbp - 112] = tmp_i64 (qword)
    ; Arrays (12 dwords = 48 bytes each):
    ; [rbp - 160] = cell_idx[12]
    ; [rbp - 208] = cell_chars[12]
    ; [rbp - 256] = cell_ctrl[12]
    ; [rbp - 304] = cell_flags[12] (bit0=is_th, bit1=has_colspan2)
    ; [rbp - 352] = col_w[12]
    ; [rbp - 400] = col_x[12]
    ; [rbp - 448] = cell_weight[12]
    ; [rbp - 504] = saved_ctx (48B) + [rbp - 456] = saved_in_code (4B)

    mov r12, [rbx + LCTX_NODES]
    mov rax, [rbx + LCTX_DOC]
    mov r13d, [rax + DOC_NODE_COUNT]
    movsxd rcx, edi
    shl rcx, 7
    mov r14d, [r12 + rcx + NODE_FIRST_CHILD]
    xor r15d, r15d              ; n_cells = 0

.collect:
    test r14d, r14d
    js .collect_done
    cmp r14d, r13d
    jge .collect_done
    cmp r15d, 12
    jge .collect_done
    movsxd rcx, r14d
    shl rcx, 7
    lea r8, [r12 + rcx]
    test dword [r8 + NODE_FLAGS], NFLAG_HIDDEN
    jnz .col_next
    cmp dword [r8 + NODE_TYPE], NODE_ELEMENT
    jne .col_next
    cmp byte [r8 + NODE_STYLE_DISPLAY], DISPLAY_NONE
    je .col_next
    mov eax, [r8 + NODE_TAG_ID]
    cmp eax, TAG_TD
    je .col_add
    cmp eax, TAG_TH
    jne .col_next
.col_add:
    lea r9, [rbp - 160]
    mov [r9 + r15 * 4], r14d
    xor edx, edx
    cmp eax, TAG_TH
    jne .col_flg
    mov edx, 1
.col_flg:
    lea r9, [rbp - 304]
    mov [r9 + r15 * 4], edx
    inc r15d
.col_next:
    mov r14d, [r8 + NODE_NEXT_SIBLING]
    jmp .collect

.collect_done:
    cmp r15d, 2
    jl .fallback
    mov [rbp - 40], r15d        ; n_cells

    mov eax, [rbx + LCTX_LEFT_X]
    mov [rbp - 48], eax
    mov ecx, [rbx + LCTX_RIGHT_X]
    mov [rbp - 52], ecx
    sub ecx, eax                ; row_w
    cmp ecx, 80
    jl .fallback
    mov [rbp - 56], ecx
    mov eax, [rbx + LCTX_CUR_Y]
    mov [rbp - 44], eax         ; row_y
    mov [rbp - 60], eax         ; max_y = row_y

    mov eax, 8
    cmp r15d, 6
    jle .gap_ok
    mov eax, 4
.gap_ok:
    mov [rbp - 64], eax         ; gap

    ; Measure every cell's content and check colspan >= 2
    mov dword [rbp - 68], 0     ; has_long = 0
    xor r14d, r14d              ; k = 0
.meas_loop:
    cmp r14d, [rbp - 40]
    jge .meas_done
    lea r9, [rbp - 160]
    mov edi, [r9 + r14 * 4]
    xor esi, esi
    call lay_cell_measure       ; eax=chars, edx=ctrl
    lea r9, [rbp - 208]
    mov [r9 + r14 * 4], eax
    lea r9, [rbp - 256]
    mov [r9 + r14 * 4], edx
    cmp eax, 8
    jg .set_long
    cmp edx, 2
    jne .chk_cs
.set_long:
    mov dword [rbp - 68], 1
.chk_cs:
    lea r9, [rbp - 160]
    mov esi, [r9 + r14 * 4]
    mov rdi, rbx
    lea rdx, [rel str_colspan]
    mov ecx, 7
    lea r8, [rbp - 96]
    lea r9, [rbp - 104]
    call lay_get_attr
    test eax, eax
    jz .meas_next
    mov rdi, [rbp - 96]
    mov esi, [rbp - 104]
    lea rdx, [rbp - 112]
    call dec_to_i64
    cmp qword [rbp - 112], 2
    jl .meas_next
    lea r9, [rbp - 304]
    or dword [r9 + r14 * 4], 2
.meas_next:
    inc r14d
    jmp .meas_loop

.meas_done:
    ; Check CSS table fixed column widths from <thead> / first <tr> (g_tbl_col_cnt == n_cells)
    mov eax, [rel g_tbl_col_cnt]
    cmp eax, [rbp - 40]
    jne .chk_kv_row
    ; Verify at least one column has an explicit width (>0 px or <0 pct)
    xor ecx, ecx
    xor edx, edx
    lea r8, [rel g_tbl_col_spec]
.tblc_chk:
    cmp ecx, eax
    jge .tblc_chk_done
    or edx, [r8 + rcx * 4]
    inc ecx
    jmp .tblc_chk
.tblc_chk_done:
    test edx, edx
    jz .chk_kv_row
    ; Use 0 gap so adjacent table cells meet edge-to-edge cleanly (CSS border-spacing: 0)
    mov dword [rbp - 64], 0
    mov r10d, [rbp - 56]        ; rem_w = row_w
    xor r11d, r11d              ; auto_cnt = 0
    xor ecx, ecx
    lea r9, [rbp - 352]         ; col_w
.tblc_res:
    cmp ecx, [rbp - 40]
    jge .tblc_auto
    mov eax, [r8 + rcx * 4]
    test eax, eax
    jz .tblc_is_auto
    jg .tblc_is_px
    ; Percentage width: -(pct * 100)
    neg eax
    imul eax, [rbp - 56]
    xor edx, edx
    mov esi, 10000
    div esi
.tblc_is_px:
    cmp eax, 24
    jge .tblc_st
    mov eax, 24
.tblc_st:
    mov [r9 + rcx * 4], eax
    sub r10d, eax
    jmp .tblc_rn
.tblc_is_auto:
    mov dword [r9 + rcx * 4], 0
    inc r11d
.tblc_rn:
    inc ecx
    jmp .tblc_res
.tblc_auto:
    test r11d, r11d
    jz .assign_x
    cmp r10d, 32
    jge .tblc_rem_ok
    mov r10d, 32
.tblc_rem_ok:
    mov eax, r10d
    xor edx, edx
    div r11d                    ; auto_w = rem_w / auto_cnt
    cmp eax, 24
    jge .tblc_aw_ok
    mov eax, 24
.tblc_aw_ok:
    xor ecx, ecx
.tblc_afill:
    cmp ecx, [rbp - 40]
    jge .assign_x
    cmp dword [r9 + rcx * 4], 0
    jne .tblc_afn
    mov [r9 + rcx * 4], eax
.tblc_afn:
    inc ecx
    jmp .tblc_afill

.chk_kv_row:
    ; Special Case 1: 2-column [<th>, <td>] key-value row (Wikipedia infobox etc.) -> 35% / 65%
    cmp dword [rbp - 40], 2
    jne .general_cols
    lea r9, [rbp - 304]
    test dword [r9], 1          ; cell 0 is <th>?
    jz .general_cols
    test dword [r9 + 4], 1      ; cell 1 is <td>?
    jnz .general_cols
    mov eax, [rbp - 56]         ; row_w
    imul eax, 35
    xor edx, edx
    mov ecx, 100
    div ecx
    cmp eax, 80
    jge .kv_min
    mov eax, 80
.kv_min:
    cmp eax, 280
    jle .kv_max
    mov eax, 280
.kv_max:
    mov ecx, [rbp - 56]
    sub ecx, 64
    cmp eax, ecx
    jle .kv_fit
    mov eax, ecx
.kv_fit:
    lea r9, [rbp - 352]         ; col_w
    mov [r9], eax
    mov ecx, [rbp - 56]
    sub ecx, eax
    sub ecx, [rbp - 64]
    cmp ecx, 48
    jge .kv_w1
    mov ecx, 48
.kv_w1:
    mov [r9 + 4], ecx
    jmp .assign_x

.general_cols:
    mov dword [rbp - 72], 0     ; fixed_sum
    mov dword [rbp - 76], 0     ; weight_sum
    mov dword [rbp - 80], 0     ; flex_count
    xor r14d, r14d
.cls_loop:
    cmp r14d, [rbp - 40]
    jge .cls_done
    lea r9, [rbp - 208]
    mov eax, [r9 + r14 * 4]     ; chars
    lea r9, [rbp - 256]
    mov ecx, [r9 + r14 * 4]     ; ctrl
    lea r9, [rbp - 304]
    mov edx, [r9 + r14 * 4]     ; flags

    ; Empty cell: 48px if colspan>=2, else 16px
    test eax, eax
    jnz .cls_nonempty
    test ecx, ecx
    jnz .cls_img_only
    mov esi, 16
    test edx, 2
    jz .cls_fixed
    mov esi, 48
    jmp .cls_fixed
.cls_img_only:
    cmp ecx, 1
    jne .cls_flex
    mov esi, 28
    jmp .cls_fixed

.cls_nonempty:
    ; Short rank/index cell (1..4 chars, no ctrl, row has a substantive cell) -> 36px
    cmp eax, 4
    jg .cls_flex
    test ecx, ecx
    jnz .cls_flex
    cmp dword [rbp - 68], 0
    je .cls_flex
    mov esi, 36
    jmp .cls_fixed

.cls_fixed:
    lea r9, [rbp - 352]
    mov [r9 + r14 * 4], esi
    lea r9, [rbp - 448]
    mov dword [r9 + r14 * 4], 0
    add [rbp - 72], esi
    jmp .cls_next

.cls_flex:
    ; Weight = clamp(chars, 8, 64), boosted to 48 if ctrl_kind == 2
    cmp eax, 8
    jge .cw_min
    mov eax, 8
.cw_min:
    cmp eax, 64
    jle .cw_max
    mov eax, 64
.cw_max:
    cmp ecx, 2
    jne .cw_set
    cmp eax, 48
    jge .cw_set
    mov eax, 48
.cw_set:
    lea r9, [rbp - 448]
    mov [r9 + r14 * 4], eax
    lea r9, [rbp - 352]
    mov dword [r9 + r14 * 4], 0
    add [rbp - 76], eax
    inc dword [rbp - 80]

.cls_next:
    inc r14d
    jmp .cls_loop

.cls_done:
    ; Compute net_w = row_w - (n_cells - 1) * gap
    mov eax, [rbp - 40]
    dec eax
    imul eax, [rbp - 64]
    mov ecx, [rbp - 56]
    sub ecx, eax                ; net_w
    cmp dword [rbp - 80], 0
    je .all_equal               ; all cells were compact -> distribute evenly

    ; rem_w = net_w - fixed_sum
    sub ecx, [rbp - 72]
    mov eax, [rbp - 80]
    imul eax, 48
    cmp ecx, eax
    jl .all_equal               ; not enough room for fixed+flex -> distribute evenly
    mov [rbp - 84], ecx         ; rem_w
    mov r10d, ecx               ; remaining flex pixels
    mov r11d, [rbp - 80]        ; flex cells left
    xor r14d, r14d
.dist_loop:
    cmp r14d, [rbp - 40]
    jge .assign_x
    lea r9, [rbp - 448]
    mov eax, [r9 + r14 * 4]
    test eax, eax
    jz .dist_next
    dec r11d
    jz .dist_last
    imul eax, [rbp - 84]
    xor edx, edx
    div dword [rbp - 76]
    cmp eax, 48
    jge .dist_store
    mov eax, 48
    jmp .dist_store
.dist_last:
    mov eax, r10d
    cmp eax, 48
    jge .dist_store
    mov eax, 48
.dist_store:
    lea r9, [rbp - 352]
    mov [r9 + r14 * 4], eax
    sub r10d, eax
.dist_next:
    inc r14d
    jmp .dist_loop

.all_equal:
    mov eax, [rbp - 40]
    dec eax
    imul eax, [rbp - 64]
    mov ecx, [rbp - 56]
    sub ecx, eax
    mov eax, ecx
    xor edx, edx
    div dword [rbp - 40]
    cmp eax, 24
    jge .eq_ok
    mov eax, 24
.eq_ok:
    xor r14d, r14d
    lea r9, [rbp - 352]
.eq_loop:
    cmp r14d, [rbp - 40]
    jge .assign_x
    mov [r9 + r14 * 4], eax
    inc r14d
    jmp .eq_loop

.assign_x:
    mov r10d, [rbp - 48]        ; cur_x = row_left
    xor r14d, r14d
    lea r8, [rbp - 400]         ; col_x
    lea r9, [rbp - 352]         ; col_w
.ax_loop:
    cmp r14d, [rbp - 40]
    jge .layout_cells
    mov [r8 + r14 * 4], r10d
    add r10d, [r9 + r14 * 4]
    add r10d, [rbp - 64]
    inc r14d
    jmp .ax_loop

.layout_cells:
    ; Check <tr> explicit height (e.g. .react-directory-row { height: 40px })
    mov edi, [rbp - 512]
    call css_get_ext
    test rax, rax
    jz .lc_save_ctx
    mov ecx, [rax + CE_HEIGHT]
    cmp ecx, 1
    jl .lc_save_ctx
    cmp ecx, 256
    jg .lc_save_ctx
    mov [rbp - 760], ecx        ; tr_min_h
.lc_save_ctx:
    ; Save inheritable context once before laying out cells
    lea rdi, [rbp - 504]
    lea rsi, [rbx + LCTX_LEFT_X]
    mov edx, 48
    call mem_copy
    mov eax, [rbx + LCTX_IN_CODE]
    mov [rbp - 456], eax
    mov eax, [rbx + LCTX_TSTYLE]
    mov [rbp - 452], eax

    xor r14d, r14d              ; k = 0
.cell_loop:
    cmp r14d, [rbp - 40]
    jge .cells_done

    ; Restore clean row inheritable context before each cell
    lea rdi, [rbx + LCTX_LEFT_X]
    lea rsi, [rbp - 504]
    mov edx, 48
    call mem_copy
    mov eax, [rbp - 456]
    mov [rbx + LCTX_IN_CODE], eax
    mov eax, [rbp - 452]
    mov [rbx + LCTX_TSTYLE], eax

    ; Set cell horizontal bounds and reset Y to row_y
    lea r8, [rbp - 400]
    mov eax, [r8 + r14 * 4]     ; cx
    lea r9, [rbp - 352]
    mov ecx, [r9 + r14 * 4]     ; cw
    add ecx, eax                ; cr = cx + cw
    cmp ecx, [rbp - 52]
    jle .cr_ok
    mov ecx, [rbp - 52]
.cr_ok:
    mov [rbx + LCTX_LEFT_X], eax
    mov [rbx + LCTX_RIGHT_X], ecx
    mov [rbx + LCTX_CUR_X], eax
    mov [rbx + LCTX_LINE_MAX_X], eax
    mov edx, [rbp - 44]
    mov [rbx + LCTX_CUR_Y], edx
    mov dword [rbx + LCTX_LINE_H], 0

    ; Emit cell border-top (CSS2.1 table cell divider) spanning full cell + inter-col gap at row_y
    lea r8, [rbp - 160]
    mov edi, [r8 + r14 * 4]     ; cell_node_idx
    call css_get_ext
    test rax, rax
    jz .c_apply_pad
    mov r10, rax                ; cell_ext
    mov ecx, [r10 + CE_BT_W]
    test ecx, ecx
    jle .c_apply_pad
    mov esi, [r10 + CE_BT_COL]
    test esi, 0xFF000000
    jz .c_apply_pad
    push r10
    push rcx
    push rsi
    call lay_alloc_item
    pop rsi
    pop rcx
    pop r10
    test rax, rax
    jz .c_apply_pad
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov edx, [rbx + LCTX_LEFT_X]
    mov [rax + LITEM_X], edx
    mov edi, [rbp - 44]
    mov [rax + LITEM_Y], edi
    mov edi, [rbx + LCTX_RIGHT_X]
    add edi, [rbp - 64]         ; bridge inter-col gap cleanly!
    cmp edi, [rbp - 52]
    jle .cb_w_ok
    mov edi, [rbp - 52]
.cb_w_ok:
    sub edi, edx
    mov [rax + LITEM_W], edi
    mov [rax + LITEM_H], ecx
    mov [rax + LITEM_BG], esi
    lea r8, [rbp - 160]
    mov edi, [r8 + r14 * 4]
    mov [rax + LITEM_NODE_IDX], edi
    add [rbx + LCTX_CUR_Y], ecx

.c_apply_pad:
    ; Apply cell CSS padding (p_left, p_right, p_top) & style (align, th bold, fg, weight)
    lea r8, [rbp - 160]
    mov eax, [r8 + r14 * 4]     ; cell_node_idx
    shl rax, 7
    add rax, [rbx + LCTX_NODES] ; cell DomNode*
    mov edx, [rax + NODE_STYLE_P_LEFT]
    mov ecx, [rax + NODE_STYLE_P_RIGHT]
    mov esi, [rbx + LCTX_LEFT_X]
    add esi, edx
    mov edi, [rbx + LCTX_RIGHT_X]
    sub edi, ecx
    lea r9d, [esi + 16]
    cmp r9d, edi
    jg .c_pad_y
    mov [rbx + LCTX_LEFT_X], esi
    mov [rbx + LCTX_CUR_X], esi
    mov [rbx + LCTX_LINE_MAX_X], esi
    mov [rbx + LCTX_RIGHT_X], edi
.c_pad_y:
    mov edx, [rax + NODE_STYLE_P_TOP]
    test edx, edx
    jle .c_rec_start
    add [rbx + LCTX_CUR_Y], edx

.c_rec_start:
    ; Snapshot istart/hstart AFTER cell border-top so vertical-align:middle only shifts cell content!
    mov r10, [rbx + LCTX_LAY]
    mov edx, [r10 + LAY_ITEM_COUNT]
    mov [rbx + LCTX_LINE_START_I], edx
    lea r8, [rbp - 560]
    mov [r8 + r14 * 4], edx
    mov edx, [r10 + LAY_HIT_COUNT]
    mov [rbx + LCTX_LINE_START_H], edx
    lea r8, [rbp - 656]
    mov [r8 + r14 * 4], edx

    movzx ecx, byte [rax + NODE_STYLE_ALIGN]
    mov [rbx + LCTX_ALIGN], ecx
    cmp dword [rax + NODE_TAG_ID], TAG_TH
    jne .c_wt
    mov dword [rbx + LCTX_BOLD], 1
.c_wt:
    cmp byte [rax + NODE_STYLE_WEIGHT], 0
    je .c_fg
    mov dword [rbx + LCTX_BOLD], 1
.c_fg:
    test byte [rax + NODE_STYLE_FLAGS], SFLAG_HAS_FG
    jz .c_walk
    mov ecx, [rax + NODE_STYLE_FG]
    mov [rbx + LCTX_FG], ecx

.c_walk:
    mov r15d, [rax + NODE_FIRST_CHILD]
.c_ch:
    test r15d, r15d
    js .c_done
    mov edi, r15d
    call lay_walk_node
    movsxd rax, r15d
    shl rax, 7
    add rax, [rbx + LCTX_NODES]
    mov r15d, [rax + NODE_NEXT_SIBLING]
    jmp .c_ch

.c_done:
    xor edi, edi
    call lay_flush_line
    ; Add cell p_bot
    lea r8, [rbp - 160]
    mov eax, [r8 + r14 * 4]
    shl rax, 7
    add rax, [rbx + LCTX_NODES]
    mov edx, [rax + NODE_STYLE_P_BOT]
    test edx, edx
    jle .c_rec_end
    add [rbx + LCTX_CUR_Y], edx
.c_rec_end:
    mov r10, [rbx + LCTX_LAY]
    mov edx, [r10 + LAY_ITEM_COUNT]
    lea r8, [rbp - 608]
    mov [r8 + r14 * 4], edx
    mov edx, [r10 + LAY_HIT_COUNT]
    lea r8, [rbp - 704]
    mov [r8 + r14 * 4], edx
    mov eax, [rbx + LCTX_CUR_Y]
    mov edx, eax
    sub edx, [rbp - 44]         ; cell_h = cur_y - row_y
    lea r8, [rbp - 752]
    mov [r8 + r14 * 4], edx
    cmp eax, [rbp - 60]
    jle .c_next
    mov [rbp - 60], eax
.c_next:
    inc r14d
    jmp .cell_loop

.cells_done:
    ; Honor <tr> explicit height (e.g. 40px) if taller than natural max_y
    mov eax, [rbp - 44]
    add eax, [rbp - 760]
    cmp eax, [rbp - 60]
    jle .c_valign
    mov [rbp - 60], eax
.c_valign:
    ; CSS2.1 §17.5.3: default vertical-align: middle on table cells!
    mov r15d, [rbp - 60]
    sub r15d, [rbp - 44]        ; row_h
    xor r14d, r14d
.c_va_loop:
    cmp r14d, [rbp - 40]
    jge .c_restore
    lea r8, [rbp - 752]
    mov eax, r15d
    sub eax, [r8 + r14 * 4]     ; diff = row_h - cell_h[k]
    cmp eax, 2
    jl .c_va_next
    shr eax, 1                  ; dy = diff / 2
    mov r9d, eax
    xor r8d, r8d                ; dx = 0
    lea rax, [rbp - 560]
    mov edi, [rax + r14 * 4]    ; istart
    lea rax, [rbp - 608]
    mov esi, [rax + r14 * 4]    ; iend
    lea rax, [rbp - 656]
    mov edx, [rax + r14 * 4]    ; hstart
    lea rax, [rbp - 704]
    mov ecx, [rax + r14 * 4]    ; hend
    call lay_shift_range
.c_va_next:
    inc r14d
    jmp .c_va_loop

.c_restore:
    ; Restore row context and advance cur_y to max_y
    lea rdi, [rbx + LCTX_LEFT_X]
    lea rsi, [rbp - 504]
    mov edx, 48
    call mem_copy
    mov eax, [rbp - 456]
    mov [rbx + LCTX_IN_CODE], eax
    mov eax, [rbp - 452]
    mov [rbx + LCTX_TSTYLE], eax

    mov eax, [rbp - 48]
    mov [rbx + LCTX_LEFT_X], eax
    mov [rbx + LCTX_CUR_X], eax
    mov [rbx + LCTX_LINE_MAX_X], eax
    mov eax, [rbp - 52]
    mov [rbx + LCTX_RIGHT_X], eax
    mov eax, [rbp - 60]
    mov [rbx + LCTX_CUR_Y], eax
    mov dword [rbx + LCTX_LINE_H], 0
    mov rax, [rbx + LCTX_LAY]
    mov ecx, [rax + LAY_ITEM_COUNT]
    mov [rbx + LCTX_LINE_START_I], ecx
    mov ecx, [rax + LAY_HIT_COUNT]
    mov [rbx + LCTX_LINE_START_H], ecx

    mov eax, 1
    jmp .ret

.fallback:
    xor eax, eax
.ret:
    add rsp, 768
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    ret

; ============================================================================
; Internal helper: lay_shift_range(rbx=ctx, edi=istart, esi=iend, edx=hstart, ecx=hend, r8d=dx, r9d=dy)
; Shifts X/Y of all LayoutItems in [istart..iend) and HitRegions in [hstart..hend).
; ============================================================================
lay_shift_range:
    mov r10, [rbx + LCTX_LAY]
    mov r11, [r10 + LAY_ITEMS_PTR]
.i_loop:
    cmp edi, esi
    jge .h_init
    movsxd rax, edi
    shl rax, 6
    add [r11 + rax + LITEM_X], r8d
    add [r11 + rax + LITEM_Y], r9d
    inc edi
    jmp .i_loop
.h_init:
    mov r11, [r10 + LAY_HITS_PTR]
.h_loop:
    cmp edx, ecx
    jge .done
    movsxd rax, edx
    shl rax, 5
    add [r11 + rax + HIT_X], r8d
    add [r11 + rax + HIT_Y], r9d
    inc edx
    jmp .h_loop
.done:
    ret

; ============================================================================
; Internal helper: lay_collect_flat(rbx=ctx, edi=container_idx, rsi=out_arr,
;   edx=cur_cnt, ecx=max_cnt, r8=abs_arr, r9=abs_cnt_ptr) -> eax = new_cnt
; Collects visible direct children, skipping hidden/sr-only/template/closed dialog/
; offscreen drawers, flattening DISPLAY_CONTENTS children, and optionally separating
; out-of-flow position:absolute/fixed children into abs_arr[0..15].
; ============================================================================
lay_collect_flat:
    push rbp
    mov rbp, rsp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48                 ; 5 pushes + ret + 48 = 96 (16-byte aligned!)
    ; [rsp+0]  = out_arr
    ; [rsp+8]  = cur_cnt (dword), [rsp+12] = max_cnt (dword)
    ; [rsp+16] = abs_arr
    ; [rsp+24] = abs_cnt_ptr
    ; [rsp+32] = doc_node_count
    mov [rsp + 0], rsi
    mov [rsp + 8], edx
    mov [rsp + 12], ecx
    mov [rsp + 16], r8
    mov [rsp + 24], r9
    mov rax, [rbx + LCTX_DOC]
    mov eax, [rax + DOC_NODE_COUNT]
    mov [rsp + 32], eax

    mov r12, [rbx + LCTX_NODES]
    ; Shadow DOM v1: if container hosts a ShadowRoot, collect shadow root's children!
    push rdi
    mov esi, edi
    mov rdi, [rbx + LCTX_DOC]
    call dom_get_shadow_root
    pop rdi
    test eax, eax
    js .cf_use_self
    mov edi, eax
.cf_use_self:
    movsxd rax, edi
    shl rax, 7
    mov r13d, [r12 + rax + NODE_FIRST_CHILD]

.loop:
    test r13d, r13d
    js .done
    cmp r13d, [rsp + 32]
    jge .done
    mov eax, [rsp + 8]
    cmp eax, [rsp + 12]
    jge .done

    movsxd rcx, r13d
    shl rcx, 7
    lea r14, [r12 + rcx]        ; child DomNode*

    mov eax, [r14 + NODE_TYPE]
    cmp eax, NODE_ELEMENT
    je .is_elem
    cmp eax, NODE_TEXT
    jne .next

    ; Skip whitespace-only text children
    mov rdi, [r14 + NODE_TEXT_PTR]
    mov edx, [r14 + NODE_TEXT_LEN]
    test rdi, rdi
    jz .next
    xor r10d, r10d
.ws_chk:
    cmp r10d, edx
    jge .next
    cmp byte [rdi + r10], ' '
    ja .add_item
    inc r10d
    jmp .ws_chk

.is_elem:
    mov edi, r13d
    call css_get_ext
    mov r15, rax                ; ext_ptr
    mov edi, r13d
    mov rsi, r14
    mov rdx, r15
    call lay_node_should_skip
    test eax, eax
    jnz .next

    ; Flatten DISPLAY_CONTENTS transparently (with Shadow DOM <slot> projection!)
    cmp dword [r14 + NODE_TAG_ID], TAG_SLOT
    je .cf_slot
    cmp byte [r14 + NODE_STYLE_DISPLAY], DISPLAY_CONTENTS
    jne .chk_oof
    mov edi, r13d
    mov rsi, [rsp + 0]
    mov edx, [rsp + 8]
    mov ecx, [rsp + 12]
    mov r8, [rsp + 16]
    mov r9, [rsp + 24]
    call lay_collect_flat
    mov [rsp + 8], eax
    jmp .next

.cf_slot:
    mov edi, r13d
    mov rsi, [rsp + 0]
    mov edx, [rsp + 8]
    mov ecx, [rsp + 12]
    mov r8, [rsp + 16]
    mov r9, [rsp + 24]
    call lay_collect_slot
    mov [rsp + 8], eax
    jmp .next

.chk_oof:
    ; Separate out-of-flow position:absolute/fixed children if abs_arr provided
    mov rax, [rsp + 16]
    test rax, rax
    jz .add_item
    test dword [r14 + NODE_FLAGS], (NFLAG_POS_ABS | NFLAG_POS_FIXED)
    jz .add_item
    mov rdx, [rsp + 24]
    mov ecx, [rdx]
    cmp ecx, 16
    jge .next
    mov [rax + rcx * 4], r13d
    inc dword [rdx]
    jmp .next

.add_item:
    mov eax, [rsp + 8]
    cmp eax, [rsp + 12]
    jge .done
    mov rsi, [rsp + 0]
    mov [rsi + rax * 4], r13d
    inc dword [rsp + 8]

.next:
    mov r13d, [r14 + NODE_NEXT_SIBLING]
    jmp .loop

.done:
    mov eax, [rsp + 8]
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    ret

; ============================================================================
; Internal helper: lay_layout_flex(rbx=ctx, rdi=container_node_ptr)
; Full CSS Flexbox layout with intrinsic max-content / min-content sizing,
; flex-basis, flex-grow, flex-shrink:0, white-space:nowrap protection,
; margin:auto (left/right), order sorting, align-self, col/row gap,
; justify-content (start/center/end/between/around/evenly), wrap, and
; DISPLAY_CONTENTS flattening.
; ============================================================================
lay_layout_flex:
    push rbp
    mov rbp, rsp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 2176               ; 5 pushes + ret = 48B; 2176 % 16 == 0 -> aligned!

    ; Scalar locals [rbp - 40 .. rbp - 160]:
    ; [rbp - 40]  = container_node_ptr (qword)
    ; [rbp - 44]  = dir (i32)
    ; [rbp - 48]  = just (i32)
    ; [rbp - 52]  = align (i32)
    ; [rbp - 56]  = col_gap (i32)
    ; [rbp - 60]  = wrap (i32)
    ; [rbp - 64]  = count (i32)
    ; [rbp - 68]  = orig_left (i32)
    ; [rbp - 72]  = orig_right (i32)
    ; [rbp - 76]  = avail_w (i32)
    ; [rbp - 80]  = row_start (i32)
    ; [rbp - 84]  = row_end (i32)
    ; [rbp - 88]  = row_y (i32)
    ; [rbp - 92]  = max_row_h (i32)
    ; [rbp - 96]  = row_n (i32)
    ; [rbp - 100] = row_gap (i32)
    ; [rbp - 104] = abs_cnt (i32)
    ; [rbp - 108] = free_space (i32)
    ; [rbp - 112] = container_idx (i32)
    ; [rbp - 116] = flex_max_r (i32)
    ;
    ; Arrays (32 dwords = 128 bytes each, except abs_idx = 16 dwords = 64 bytes):
    ; [rbp - 256]  = child_idx[32]
    ; [rbp - 384]  = slot_x[32]
    ; [rbp - 512]  = slot_w[32]
    ; [rbp - 640]  = istart[32]
    ; [rbp - 768]  = iend[32]
    ; [rbp - 896]  = hstart[32]
    ; [rbp - 1024] = hend[32]
    ; [rbp - 1152] = ch_h[32]
    ; [rbp - 1280] = item_max_w[32] (margin-box max-content width)
    ; [rbp - 1408] = item_min_w[32] (margin-box min-content width)
    ; [rbp - 1536] = item_grow[32]
    ; [rbp - 1664] = item_shrink[32] (0=no-shrink, 1..15=shrink)
    ; [rbp - 1792] = item_align[32] (0=start, 1=center, 2=end, 3=stretch)
    ; [rbp - 1920] = item_auto_m[32] (bit0=ml_auto, bit1=mr_auto)
    ; [rbp - 2048] = item_order[32] (signed int32)
    ; [rbp - 2112] = abs_idx[16] (64 bytes)

    mov [rbp - 40], rdi
    mov rax, rdi
    sub rax, [rbx + LCTX_NODES]
    shr rax, 7
    mov [rbp - 112], eax        ; container_idx

    movzx eax, byte [rdi + NODE_STYLE_FLEX_DIR]
    mov ecx, eax
    shr ecx, 7
    mov [rbp - 120], ecx        ; rev (1 for row-reverse / column-reverse)
    and eax, 0x7F
    mov [rbp - 44], eax         ; dir (FLEX_DIR_ROW / FLEX_DIR_COL)
    movzx eax, byte [rdi + NODE_STYLE_FLEX_JUST]
    mov [rbp - 48], eax         ; just
    movzx eax, byte [rdi + NODE_STYLE_FLEX_ALIGN]
    mov [rbp - 52], eax         ; align
    movzx eax, byte [rdi + NODE_STYLE_FLEX_GROW]
    and eax, 0x80
    mov [rbp - 60], eax         ; wrap

    ; Gaps: CE_COL_GAP / CE_ROW_GAP falling back to NODE_STYLE_FLEX_GAP
    movzx r12d, byte [rdi + NODE_STYLE_FLEX_GAP]
    mov [rbp - 56], r12d        ; col_gap
    mov [rbp - 100], r12d       ; row_gap
    mov edi, [rbp - 112]
    call css_get_ext
    test rax, rax
    jz .gaps_ok
    mov ecx, [rax + CE_COL_GAP]
    test ecx, ecx
    jle .chk_rgap
    mov [rbp - 56], ecx
.chk_rgap:
    mov ecx, [rax + CE_ROW_GAP]
    test ecx, ecx
    jle .gaps_ok
    mov [rbp - 100], ecx
.gaps_ok:

    ; Collect visible children (flattening DISPLAY_CONTENTS, separating abs/fixed)
    mov dword [rbp - 104], 0    ; abs_cnt = 0
    mov edi, [rbp - 112]
    lea rsi, [rbp - 256]        ; child_idx
    xor edx, edx                ; cur_cnt = 0
    mov ecx, 32                 ; max_cnt = 32
    lea r8, [rbp - 2112]        ; abs_idx
    lea r9, [rbp - 104]         ; &abs_cnt
    call lay_collect_flat
    mov [rbp - 64], eax         ; count

    ; Save container bounds
    mov eax, [rbx + LCTX_LEFT_X]
    mov [rbp - 68], eax         ; orig_left
    mov [rbp - 116], eax        ; flex_max_r = orig_left
    mov ecx, [rbx + LCTX_RIGHT_X]
    mov [rbp - 72], ecx         ; orig_right
    sub ecx, eax
    cmp ecx, 1
    jge .av_ok
    mov ecx, 1
.av_ok:
    mov [rbp - 76], ecx         ; avail_w

    cmp dword [rbp - 64], 0
    jle .walk_abs_children

    ; --- Fetch CE_ORDER and stable-sort children if any order != 0 ---
    xor r12d, r12d              ; k = 0
    xor r13d, r13d              ; has_nonzero_order = 0
.ord_fetch:
    cmp r12d, [rbp - 64]
    jge .ord_chk
    lea rax, [rbp - 256]
    mov edi, [rax + r12 * 4]
    call css_get_ext
    xor ecx, ecx
    test rax, rax
    jz .ord_st
    movsx ecx, byte [rax + CE_ORDER]
    or r13d, ecx
.ord_st:
    lea rax, [rbp - 2048]
    mov [rax + r12 * 4], ecx
    inc r12d
    jmp .ord_fetch
.ord_chk:
    test r13d, r13d
    jz .ord_done
    ; Stable insertion sort over child_idx[] and item_order[]
    mov r12d, 1                 ; i = 1
.sort_outer:
    cmp r12d, [rbp - 64]
    jge .ord_done
    lea r8, [rbp - 256]
    mov r14d, [r8 + r12 * 4]    ; key_node
    lea r9, [rbp - 2048]
    mov r15d, [r9 + r12 * 4]    ; key_ord
    lea r13d, [r12d - 1]        ; j = i - 1
.sort_inner:
    test r13d, r13d
    js .sort_put
    cmp [r9 + r13 * 4], r15d
    jle .sort_put
    mov eax, [r8 + r13 * 4]
    mov [r8 + r13 * 4 + 4], eax
    mov eax, [r9 + r13 * 4]
    mov [r9 + r13 * 4 + 4], eax
    dec r13d
    jmp .sort_inner
.sort_put:
    mov [r8 + r13 * 4 + 4], r14d
    mov [r9 + r13 * 4 + 4], r15d
    inc r12d
    jmp .sort_outer
.ord_done:
    ; Apply flex-direction: row-reverse / column-reverse by reversing child_idx[0..count-1]
    cmp dword [rbp - 120], 0
    je .rev_done
    mov ecx, [rbp - 64]
    cmp ecx, 2
    jl .rev_done
    xor r8d, r8d                ; lo = 0
    lea r9d, [ecx - 1]          ; hi = count - 1
    lea r10, [rbp - 256]        ; child_idx
.rev_loop:
    cmp r8d, r9d
    jge .rev_done
    mov eax, [r10 + r8 * 4]
    mov edx, [r10 + r9 * 4]
    mov [r10 + r8 * 4], edx
    mov [r10 + r9 * 4], eax
    inc r8d
    dec r9d
    jmp .rev_loop
.rev_done:

    ; Dispatch direction: column vs row
    cmp dword [rbp - 44], FLEX_DIR_COL
    jne .flex_row

    ; --- FLEX_DIR_COL: stack direct children vertically with row_gap ---
    xor r14d, r14d              ; k = 0
.col_dir_loop:
    cmp r14d, [rbp - 64]
    jge .walk_abs_children
    test r14d, r14d
    jz .col_no_gap
    mov eax, [rbp - 100]        ; row_gap
    add [rbx + LCTX_CUR_Y], eax
.col_no_gap:
    mov eax, [rbp - 68]
    mov [rbx + LCTX_LEFT_X], eax
    mov [rbx + LCTX_CUR_X], eax
    mov [rbx + LCTX_LINE_MAX_X], eax
    mov eax, [rbp - 72]
    mov [rbx + LCTX_RIGHT_X], eax
    mov dword [rbx + LCTX_LINE_H], 0
    mov r10, [rbx + LCTX_LAY]
    mov ecx, [r10 + LAY_ITEM_COUNT]
    mov [rbx + LCTX_LINE_START_I], ecx
    mov r12d, ecx               ; istart
    mov ecx, [r10 + LAY_HIT_COUNT]
    mov [rbx + LCTX_LINE_START_H], ecx
    mov r13d, ecx               ; hstart

    lea rax, [rbp - 256]
    mov edi, [rax + r14 * 4]
    mov r15d, edi               ; child_node_idx
    call lay_walk_node
    xor edi, edi
    call lay_flush_line

    ; Horizontal align-items / align-self in FLEX_DIR_COL (center / flex-end)
    mov edi, r15d
    call css_get_ext
    mov ecx, [rbp - 52]         ; container align
    test rax, rax
    jz .col_al_chk
    movzx edx, byte [rax + CE_ALIGN_SELF]
    test edx, edx
    jz .col_al_chk
    lea ecx, [edx - 1]
.col_al_chk:
    cmp ecx, FLEX_ALIGN_CENTER
    je .col_al_do
    cmp ecx, FLEX_ALIGN_END
    jne .col_next_k
.col_al_do:
    ; An item with an explicit CSS width is a box of that width: align the box, not its text
    ; (text extent would move a width:100% item). Auto margins on both sides already centre it.
    push rcx
    push rcx
    mov edi, r15d
    call css_get_ext
    mov rdi, rax
    pop rcx
    pop rcx
    test rdi, rdi
    jz .col_scan
    movzx eax, byte [rdi + CE_EXTRA_FLAGS]
    and eax, (CEEF_ML_AUTO | CEEF_MR_AUTO)
    cmp eax, (CEEF_ML_AUTO | CEEF_MR_AUTO)
    je .col_next_k
    push rcx
    push rcx
    mov esi, [rbp - 76]
    call lay_resolve_width      ; rdi kept; eax = content width or 0 (auto)
    pop rcx
    pop rcx
    test eax, eax
    jle .col_scan
    movsxd rdx, r15d
    shl rdx, 7
    add rdx, [rbx + LCTX_NODES]
    test dword [rdx + NODE_FLAGS], NFLAG_BOX_BORDER
    jnz .col_bw_m
    add eax, [rdx + NODE_STYLE_P_LEFT]
    add eax, [rdx + NODE_STYLE_P_RIGHT]
    add eax, [rdi + CE_BL_W]
    add eax, [rdi + CE_BR_W]
.col_bw_m:
    add eax, [rdx + NODE_STYLE_M_LEFT]
    add eax, [rdx + NODE_STYLE_M_RIGHT]
    add eax, [rbp - 68]         ; box right edge = orig_left + margin box width
    mov edx, eax
    mov r10, [rbx + LCTX_LAY]
    jmp .col_mr_done
.col_scan:
    ; Find actual bounding right X of child items [r12d .. iend)
    mov r10, [rbx + LCTX_LAY]
    mov r8d, [r10 + LAY_ITEM_COUNT]
    mov rsi, [r10 + LAY_ITEMS_PTR]
    mov edx, [rbp - 68]         ; max_r = orig_left
    mov r9d, r12d
.col_mr:
    cmp r9d, r8d
    jge .col_mr_done
    movsxd rax, r9d
    shl rax, 6
    cmp dword [rsi + rax + LITEM_KIND], 0
    je .col_mr_n
    mov edi, [rsi + rax + LITEM_X]
    add edi, [rsi + rax + LITEM_W]
    cmp edi, edx
    jle .col_mr_n
    mov edx, edi
.col_mr_n:
    inc r9d
    jmp .col_mr
.col_mr_done:
    mov eax, [rbp - 72]
    sub eax, edx                ; extra = orig_right - max_r
    test eax, eax
    jle .col_next_k
    cmp ecx, FLEX_ALIGN_CENTER
    jne .col_al_sh
    shr eax, 1
.col_al_sh:
    mov r8d, eax                ; dx
    xor r9d, r9d                ; dy
    mov edi, r12d
    mov esi, [r10 + LAY_ITEM_COUNT]
    mov edx, r13d
    mov ecx, [r10 + LAY_HIT_COUNT]
    call lay_shift_range

.col_next_k:
    inc r14d
    jmp .col_dir_loop

    ; ========================================================================
    ; FLEX_DIR_ROW: Real Intrinsic Sizing + Grow/Shrink + Margin:Auto + Justify + Align-Self
    ; ========================================================================
.flex_row:
    ; Pre-measure every child k = 0 .. count - 1
    xor r12d, r12d
.meas_all:
    cmp r12d, [rbp - 64]
    jge .meas_all_done
    lea rax, [rbp - 256]
    mov r14d, [rax + r12 * 4]   ; child_idx
    mov edi, r14d
    mov esi, [rbp - 76]         ; avail_w
    xor edx, edx                ; depth = 0
    call lay_measure_intrinsic_w ; eax = raw_max, edx = raw_min
    mov r13d, eax               ; raw_max
    mov r15d, edx               ; raw_min

    ; Fetch child DomNode* and CssExt*
    movsxd rcx, r14d
    shl rcx, 7
    add rcx, [rbx + LCTX_NODES] ; rcx = child DomNode*
    push rcx
    mov edi, r14d
    call css_get_ext            ; rax = child CssExt*
    pop rcx

    ; Defaults: grow=0, shrink=1, align=container_align, auto_m=0
    xor r8d, r8d                ; grow
    mov r9d, 1                  ; shrink
    mov r10d, [rbp - 52]        ; align_self = container align
    xor r11d, r11d              ; auto_m flags (bit0=ml_auto, bit1=mr_auto)

    cmp dword [rcx + NODE_TYPE], NODE_ELEMENT
    jne .ma_store

    movzx r8d, byte [rcx + NODE_STYLE_FLEX_GROW]
    and r8d, 0x0F               ; grow (0..15)

    test rax, rax
    jz .ma_chk_nw_node
    ; flex-shrink: 0=no-shrink, 1..15=shrink, 0xFF=default(1)
    movzx edx, byte [rax + CE_FLEX_SHRINK]
    cmp edx, 0xFF
    je .ma_chk_as
    mov r9d, edx
.ma_chk_as:
    movzx edx, byte [rax + CE_ALIGN_SELF]
    test edx, edx
    jz .ma_chk_am
    lea r10d, [edx - 1]         ; 1..4 -> 0..3
.ma_chk_am:
    movzx edx, byte [rax + CE_EXTRA_FLAGS]
    test edx, CEEF_ML_AUTO
    jz .ma_am_r
    or r11d, 1
.ma_am_r:
    test edx, CEEF_MR_AUTO
    jz .ma_am_pm
    or r11d, 2
.ma_am_pm:
    test dword [rax + CE_POS_MASK], CEPM_MARGIN_AUTO
    jz .ma_chk_nw_ext
    or r11d, 3
.ma_chk_nw_ext:
    test edx, CEEF_NOWRAP
    jnz .ma_noshrink
    test dword [rax + CE_POS_MASK], CEPM_WS_NOWRAP
    jnz .ma_noshrink
.ma_chk_nw_node:
    test dword [rcx + NODE_FLAGS], NFLAG_NOWRAP
    jz .ma_margins
.ma_noshrink:
    xor r9d, r9d                ; nowrap -> never shrink below max-content!

.ma_margins:
    ; Add non-auto positive margins to form margin-box width
    test r11d, 1
    jnz .ma_mr
    mov edx, [rcx + NODE_STYLE_M_LEFT]
    test edx, edx
    jle .ma_mr
    add r13d, edx
    add r15d, edx
.ma_mr:
    test r11d, 2
    jnz .ma_store
    mov edx, [rcx + NODE_STYLE_M_RIGHT]
    test edx, edx
    jle .ma_store
    add r13d, edx
    add r15d, edx

.ma_store:
    ; Ensure min_w <= max_w; if shrink == 0, min_w = max_w!
    test r9d, r9d
    jnz .ma_min_ok
    mov r15d, r13d
.ma_min_ok:
    cmp r15d, r13d
    jle .ma_wr
    mov r15d, r13d
.ma_wr:
    lea rax, [rbp - 1280]
    mov [rax + r12 * 4], r13d   ; item_max_w
    lea rax, [rbp - 1408]
    mov [rax + r12 * 4], r15d   ; item_min_w
    lea rax, [rbp - 1536]
    mov [rax + r12 * 4], r8d    ; item_grow
    lea rax, [rbp - 1664]
    mov [rax + r12 * 4], r9d    ; item_shrink
    lea rax, [rbp - 1792]
    mov [rax + r12 * 4], r10d   ; item_align
    lea rax, [rbp - 1920]
    mov [rax + r12 * 4], r11d   ; item_auto_m
    inc r12d
    jmp .meas_all

.meas_all_done:
    mov dword [rbp - 80], 0     ; row_start = 0

.row_pass:
    mov r14d, [rbp - 80]        ; row_start
    cmp r14d, [rbp - 64]
    jge .walk_abs_children

    ; Determine row_end: all items if nowrap, else greedily pack by intrinsic item_max_w!
    mov r15d, [rbp - 64]
    cmp dword [rbp - 60], 0
    je .got_row_end
    lea r8, [rbp - 1280]
    mov r15d, r14d
    xor ecx, ecx                ; line_w = 0
.wrap_pack:
    cmp r15d, [rbp - 64]
    jge .got_row_end
    mov eax, [r8 + r15 * 4]     ; item_max_w[r15d]
    mov edx, ecx
    cmp r15d, r14d
    je .wp_first
    add edx, [rbp - 56]         ; + col_gap
.wp_first:
    add edx, eax
    cmp r15d, r14d
    je .wp_take                 ; always take at least 1 item per row!
    cmp edx, [rbp - 76]         ; <= avail_w?
    jg .got_row_end
.wp_take:
    mov ecx, edx
    inc r15d
    jmp .wrap_pack

.got_row_end:
    mov [rbp - 84], r15d        ; row_end
    mov eax, r15d
    sub eax, r14d
    mov [rbp - 96], eax         ; row_n = row_end - row_start

    ; Add row_gap between wrapped rows
    test r14d, r14d
    jz .no_row_gap
    mov eax, [rbp - 100]
    add [rbx + LCTX_CUR_Y], eax
.no_row_gap:
    mov eax, [rbx + LCTX_CUR_Y]
    mov [rbp - 88], eax         ; row_y

    ; Copy initial slot_w[k] = item_max_w[row_start + k] and sum total_base + grow_sum
    xor r8d, r8d                ; total_base = 0
    xor r9d, r9d                ; grow_sum = 0
    xor ecx, ecx                ; k = 0
    lea r10, [rbp - 1280]       ; item_max_w
    lea r11, [rbp - 512]        ; slot_w
    lea rsi, [rbp - 1536]       ; item_grow
.init_sw:
    cmp ecx, [rbp - 96]
    jge .init_sw_done
    lea eax, [r14d + ecx]
    mov edx, [r10 + rax * 4]
    mov [r11 + rcx * 4], edx
    add r8d, edx
    add r9d, [rsi + rax * 4]
    inc ecx
    jmp .init_sw
.init_sw_done:
    ; free_space = avail_w - (row_n - 1) * col_gap - total_base
    mov eax, [rbp - 96]
    dec eax
    imul eax, [rbp - 56]
    mov edx, [rbp - 76]
    sub edx, eax
    sub edx, r8d                ; edx = free_space
    mov [rbp - 108], edx

    ; Case A: free_space > 0 and grow_sum > 0 -> distribute proportionally to flex-grow!
    test edx, edx
    jle .chk_overflow
    test r9d, r9d
    jz .assign_positions
    mov r10d, edx               ; rem_free = free_space
    mov r11d, r9d               ; rem_grow = grow_sum
    xor ecx, ecx
.dist_grow:
    cmp ecx, [rbp - 96]
    jge .grow_zero_free
    lea eax, [r14d + ecx]
    lea rsi, [rbp - 1536]
    mov edi, [rsi + rax * 4]    ; grow[k]
    test edi, edi
    jz .dg_next
    sub r11d, edi
    jz .dg_last
    mov eax, [rbp - 108]        ; total free_space
    imul eax, edi
    xor edx, edx
    div r9d                     ; extra = free_space * grow / grow_sum
    jmp .dg_add
.dg_last:
    mov eax, r10d
.dg_add:
    lea rsi, [rbp - 512]
    add [rsi + rcx * 4], eax
    sub r10d, eax
.dg_next:
    inc ecx
    jmp .dist_grow
.grow_zero_free:
    mov dword [rbp - 108], 0
    jmp .assign_positions

    ; Case B: free_space < 0 -> shrink ONLY shrinkable items!
.chk_overflow:
    jge .assign_positions
    neg edx                     ; edx = overflow (> 0)
    mov r12d, edx               ; r12d = remaining overflow

    ; Pass 1: shrink down to item_min_w (never breaks words!)
    xor r8d, r8d                ; cap_sum = 0
    xor ecx, ecx
.sh1_sum:
    cmp ecx, [rbp - 96]
    jge .sh1_apply
    lea eax, [r14d + ecx]
    lea rsi, [rbp - 1664]
    cmp dword [rsi + rax * 4], 0
    je .sh1_sn
    lea rsi, [rbp - 512]
    mov edi, [rsi + rcx * 4]    ; slot_w[k]
    lea rsi, [rbp - 1408]
    sub edi, [rsi + rax * 4]    ; cap = slot_w - item_min_w
    test edi, edi
    jle .sh1_sn
    add r8d, edi
.sh1_sn:
    inc ecx
    jmp .sh1_sum

.sh1_apply:
    test r8d, r8d
    jle .sh2_start
    mov r9d, r12d               ; target_shrink = min(overflow, cap_sum)
    cmp r9d, r8d
    jle .sh1_t_ok
    mov r9d, r8d
.sh1_t_ok:
    xor ecx, ecx
.sh1_loop:
    cmp ecx, [rbp - 96]
    jge .sh2_start
    lea eax, [r14d + ecx]
    lea rsi, [rbp - 1664]
    cmp dword [rsi + rax * 4], 0
    je .sh1_ln
    lea rsi, [rbp - 512]
    mov edi, [rsi + rcx * 4]
    lea rsi, [rbp - 1408]
    sub edi, [rsi + rax * 4]    ; cap
    test edi, edi
    jle .sh1_ln
    mov eax, edi
    imul eax, r9d
    xor edx, edx
    div r8d                     ; cut = cap * target_shrink / cap_sum
    cmp eax, edi
    jle .sh1_cut_ok
    mov eax, edi
.sh1_cut_ok:
    lea rsi, [rbp - 512]
    sub [rsi + rcx * 4], eax
    sub r12d, eax
.sh1_ln:
    inc ecx
    jmp .sh1_loop

.sh2_start:
    ; Pass 2 (CSS Flexbox §4.5): ONLY shrink items with overflow:hidden or percentage width below item_min_w!
    ; Auto-width overflow:visible items keep min-width:auto = item_min_w so nav links NEVER overlap!
    test r12d, r12d
    jle .sh_recalc
    xor r8d, r8d                ; rem_cap_sum
    xor ecx, ecx
.sh2_sum:
    cmp ecx, [rbp - 96]
    jge .sh2_apply
    lea eax, [r14d + ecx]
    lea rsi, [rbp - 1664]
    cmp dword [rsi + rax * 4], 0
    je .sh2_sn
    ; Check if child has overflow:hidden or percentage width (CE_WIDTH < 0)
    lea rsi, [rbp - 256]
    mov edi, [rsi + rax * 4]
    movsxd rdx, edi
    shl rdx, 7
    add rdx, [rbx + LCTX_NODES]
    test dword [rdx + NODE_FLAGS], NFLAG_OVERFLOW_HIDDEN
    jnz .sh2_s_ok
    push rcx
    push r8
    call css_get_ext
    pop r8
    pop rcx
    test rax, rax
    jz .sh2_sn
    cmp dword [rax + CE_WIDTH], 0
    jge .sh2_sn
.sh2_s_ok:
    lea rsi, [rbp - 512]
    mov edi, [rsi + rcx * 4]
    sub edi, 24
    test edi, edi
    jle .sh2_sn
    add r8d, edi
.sh2_sn:
    inc ecx
    jmp .sh2_sum
.sh2_apply:
    test r8d, r8d
    jle .sh_recalc
    mov r9d, r12d
    cmp r9d, r8d
    jle .sh2_t_ok
    mov r9d, r8d
.sh2_t_ok:
    xor ecx, ecx
.sh2_loop:
    cmp ecx, [rbp - 96]
    jge .sh_recalc
    lea eax, [r14d + ecx]
    lea rsi, [rbp - 1664]
    cmp dword [rsi + rax * 4], 0
    je .sh2_ln
    lea rsi, [rbp - 256]
    mov edi, [rsi + rax * 4]
    movsxd rdx, edi
    shl rdx, 7
    add rdx, [rbx + LCTX_NODES]
    test dword [rdx + NODE_FLAGS], NFLAG_OVERFLOW_HIDDEN
    jnz .sh2_l_ok
    push rcx
    push r8
    push r9
    call css_get_ext
    pop r9
    pop r8
    pop rcx
    test rax, rax
    jz .sh2_ln
    cmp dword [rax + CE_WIDTH], 0
    jge .sh2_ln
.sh2_l_ok:
    lea rsi, [rbp - 512]
    mov edi, [rsi + rcx * 4]
    sub edi, 24
    test edi, edi
    jle .sh2_ln
    mov eax, edi
    imul eax, r9d
    xor edx, edx
    div r8d
    cmp eax, edi
    jle .sh2_cut_ok
    mov eax, edi
.sh2_cut_ok:
    lea rsi, [rbp - 512]
    sub [rsi + rcx * 4], eax
.sh2_ln:
    inc ecx
    jmp .sh2_loop

.sh_recalc:
    ; Recompute free_space after shrink
    xor r8d, r8d
    xor ecx, ecx
    lea r11, [rbp - 512]
.shr_loop:
    cmp ecx, [rbp - 96]
    jge .shr_done
    add r8d, [r11 + rcx * 4]
    inc ecx
    jmp .shr_loop
.shr_done:
    mov eax, [rbp - 96]
    dec eax
    imul eax, [rbp - 56]
    mov edx, [rbp - 76]
    sub edx, eax
    sub edx, r8d
    mov [rbp - 108], edx

    ; --- Compute final horizontal slot_x[k] (margin:auto takes priority over justify-content!) ---
.assign_positions:
    ; Count auto margins on this row
    xor r8d, r8d                ; auto_m_cnt = 0
    xor ecx, ecx
    lea rsi, [rbp - 1920]       ; item_auto_m
.am_cnt_loop:
    cmp ecx, [rbp - 96]
    jge .am_cnt_done
    lea eax, [r14d + ecx]
    mov edx, [rsi + rax * 4]
    test edx, 1
    jz .am_c2
    inc r8d
.am_c2:
    test edx, 2
    jz .am_cn
    inc r8d
.am_cn:
    inc ecx
    jmp .am_cnt_loop
.am_cnt_done:

    mov eax, [rbp - 108]        ; free_space
    test eax, eax
    jle .pos_plain
    test r8d, r8d
    jz .pos_justify

    ; Auto margins absorb free_space!
    xor edx, edx
    div r8d                     ; eax = auto_unit
    mov r9d, eax
    mov r10d, [rbp - 68]        ; cur_x = orig_left
    xor ecx, ecx
.am_pos_loop:
    cmp ecx, [rbp - 96]
    jge .slots_ready
    lea eax, [r14d + ecx]
    lea rsi, [rbp - 1920]
    mov edx, [rsi + rax * 4]
    test edx, 1
    jz .am_pl_st
    add r10d, r9d
.am_pl_st:
    lea rsi, [rbp - 384]        ; slot_x
    mov [rsi + rcx * 4], r10d
    lea rsi, [rbp - 512]        ; slot_w
    add r10d, [rsi + rcx * 4]
    test edx, 2
    jz .am_pl_gap
    add r10d, r9d
.am_pl_gap:
    add r10d, [rbp - 56]        ; + col_gap
    inc ecx
    jmp .am_pos_loop

.pos_justify:
    ; No auto margins, free_space > 0 -> apply justify-content!
    mov r10d, [rbp - 68]        ; start_x = orig_left
    mov r11d, [rbp - 56]        ; step_gap = col_gap
    mov ecx, [rbp - 48]         ; just
    cmp ecx, FLEX_JUST_CENTER
    je .pj_center
    cmp ecx, FLEX_JUST_END
    je .pj_end
    cmp ecx, FLEX_JUST_BETWEEN
    je .pj_between
    cmp ecx, FLEX_JUST_AROUND
    je .pj_around
    cmp ecx, FLEX_JUST_EVENLY
    je .pj_evenly
    jmp .pos_fill
.pj_center:
    shr eax, 1
    add r10d, eax
    jmp .pos_fill
.pj_end:
    add r10d, eax
    jmp .pos_fill
.pj_between:
    cmp dword [rbp - 96], 1
    jle .pos_fill
    mov ecx, [rbp - 96]
    dec ecx
    xor edx, edx
    div ecx
    add r11d, eax
    jmp .pos_fill
.pj_around:
    mov ecx, [rbp - 96]
    shl ecx, 1
    xor edx, edx
    div ecx                     ; pad = free / (2 * n)
    add r10d, eax
    shl eax, 1
    add r11d, eax
    jmp .pos_fill
.pj_evenly:
    mov ecx, [rbp - 96]
    inc ecx
    xor edx, edx
    div ecx                     ; pad = free / (n + 1)
    add r10d, eax
    add r11d, eax
    jmp .pos_fill

.pos_plain:
    mov r10d, [rbp - 68]        ; start_x = orig_left
    mov r11d, [rbp - 56]        ; step_gap = col_gap

.pos_fill:
    xor ecx, ecx
    lea rsi, [rbp - 384]        ; slot_x
    lea rdi, [rbp - 512]        ; slot_w
.pf_loop:
    cmp ecx, [rbp - 96]
    jge .slots_ready
    mov [rsi + rcx * 4], r10d
    add r10d, [rdi + rcx * 4]
    add r10d, r11d
    inc ecx
    jmp .pf_loop

.slots_ready:
    ; Lay out each child k = 0 .. row_n - 1 into [slot_x[k] .. slot_x[k] + slot_w[k]]
    mov dword [rbp - 92], 0     ; max_row_h = 0
    xor r12d, r12d              ; k = 0
.child_lay_loop:
    cmp r12d, [rbp - 96]
    jge .apply_align

    lea r8, [rbp - 384]
    mov eax, [r8 + r12 * 4]     ; sx = slot_x[k]
    lea r9, [rbp - 512]
    mov ecx, [r9 + r12 * 4]     ; sw = slot_w[k]
    cmp ecx, 1
    jge .csw_ok
    mov ecx, 1
.csw_ok:
    add ecx, eax                ; sr = sx + sw
    cmp ecx, [rbp - 116]
    jle .cmr_ok
    mov [rbp - 116], ecx        ; track flex_max_r for inline-flex shrink-to-fit!
.cmr_ok:
    mov [rbx + LCTX_LEFT_X], eax
    mov [rbx + LCTX_RIGHT_X], ecx
    mov [rbx + LCTX_CUR_X], eax
    mov [rbx + LCTX_LINE_MAX_X], eax
    mov edx, [rbp - 88]
    mov [rbx + LCTX_CUR_Y], edx
    mov dword [rbx + LCTX_LINE_H], 0

    mov r10, [rbx + LCTX_LAY]
    mov eax, [r10 + LAY_ITEM_COUNT]
    mov [rbx + LCTX_LINE_START_I], eax
    lea r8, [rbp - 640]         ; istart
    mov [r8 + r12 * 4], eax
    mov eax, [r10 + LAY_HIT_COUNT]
    mov [rbx + LCTX_LINE_START_H], eax
    lea r8, [rbp - 896]         ; hstart
    mov [r8 + r12 * 4], eax

    ; Walk child node
    lea eax, [r14d + r12d]
    lea r8, [rbp - 256]
    mov edi, [r8 + rax * 4]
    call lay_walk_node
    xor edi, edi
    call lay_flush_line

    ; Record item_end, hit_end, child_h
    mov r10, [rbx + LCTX_LAY]
    mov eax, [r10 + LAY_ITEM_COUNT]
    lea r8, [rbp - 768]         ; iend
    mov [r8 + r12 * 4], eax
    mov eax, [r10 + LAY_HIT_COUNT]
    lea r8, [rbp - 1024]        ; hend
    mov [r8 + r12 * 4], eax

    mov eax, [rbx + LCTX_CUR_Y]
    sub eax, [rbp - 88]         ; ch_h
    cmp eax, 1
    jge .chh_ok
    mov eax, 1
.chh_ok:
    lea r8, [rbp - 1152]        ; ch_h
    mov [r8 + r12 * 4], eax
    cmp eax, [rbp - 92]
    jle .cl_next
    mov [rbp - 92], eax
.cl_next:
    inc r12d
    jmp .child_lay_loop

    ; --- Apply per-item align-self / align-items (start/center/end/stretch) ---
.apply_align:
    ; CSS Flexbox §9.4: single-row flex container with explicit height/min-height aligns items within that height!
    cmp dword [rbp - 80], 0
    jne .al_go
    mov eax, [rbp - 84]
    cmp eax, [rbp - 64]
    jne .al_go
    mov edi, [rbp - 112]
    call css_get_ext
    test rax, rax
    jz .al_go
    mov ecx, [rax + CE_HEIGHT]
    cmp ecx, 0
    jg .al_ch_h
    jl .al_ch_pct
    mov ecx, [rax + CE_MIN_H]
    cmp ecx, 0
    jle .al_go
    jmp .al_ch_h
.al_ch_pct:
    ; Resolve percentage height (e.g. height: 100%) against active LCTX_CB_H!
    mov edx, [rbx + LCTX_CB_H]
    test edx, edx
    jle .al_go
    neg ecx
    push rax
    mov eax, ecx
    imul eax, edx
    xor edx, edx
    mov ecx, 10000
    div ecx
    mov ecx, eax
    pop rax
    test ecx, ecx
    jle .al_go
.al_ch_h:
    cmp ecx, 2048
    jg .al_go
    mov r8, [rbp - 40]          ; container_node_ptr
    test dword [r8 + NODE_FLAGS], NFLAG_BOX_BORDER
    jz .al_ch_cmp
    sub ecx, [r8 + NODE_STYLE_P_TOP]
    sub ecx, [r8 + NODE_STYLE_P_BOT]
    sub ecx, [rax + CE_BT_W]
    sub ecx, [rax + CE_BB_W]
.al_ch_cmp:
    cmp ecx, [rbp - 92]
    jle .al_go
    mov [rbp - 92], ecx
.al_go:
    xor r12d, r12d              ; k = 0
.al_loop:
    cmp r12d, [rbp - 96]
    jge .finish_row

    lea eax, [r14d + r12d]
    lea r8, [rbp - 1792]        ; item_align
    mov ecx, [r8 + rax * 4]     ; eff_align (0=start, 1=center, 2=end, 3=stretch)
    cmp ecx, FLEX_ALIGN_START
    je .al_next

    lea r8, [rbp - 1152]
    mov edx, [rbp - 92]         ; max_row_h
    sub edx, [r8 + r12 * 4]     ; diff = max_row_h - child_h[k]
    test edx, edx
    jle .al_next

    cmp ecx, FLEX_ALIGN_STRETCH
    je .al_stretch
    cmp ecx, FLEX_ALIGN_CENTER
    jne .al_do_shift
    shr edx, 1                  ; dy = diff / 2
.al_do_shift:
    test edx, edx
    jle .al_next
    lea rax, [rbp - 640]
    mov edi, [rax + r12 * 4]
    lea rax, [rbp - 768]
    mov esi, [rax + r12 * 4]
    lea rax, [rbp - 896]
    mov r10d, [rax + r12 * 4]
    lea rax, [rbp - 1024]
    mov ecx, [rax + r12 * 4]
    xor r8d, r8d                ; dx = 0
    mov r9d, edx                ; dy
    mov edx, r10d
    call lay_shift_range
    jmp .al_next

.al_stretch:
    ; Stretch child background (rect/gradient/shadow) & paired outline at row_y to max_row_h
    lea rax, [rbp - 640]
    mov edi, [rax + r12 * 4]
    lea rax, [rbp - 768]
    mov r11d, [rax + r12 * 4]
    mov r10, [rbx + LCTX_LAY]
    mov rsi, [r10 + LAY_ITEMS_PTR]
    mov r9d, [rbp - 92]         ; max_row_h
    mov r8d, [rbp - 88]         ; row_y
    ; Scan first few background/border items belonging to child's outer box
    xor ecx, ecx                ; checked = 0
.als_loop:
    cmp edi, r11d
    jge .al_next
    cmp ecx, 6
    jge .al_next
    movsxd rdx, edi
    shl rdx, 6
    mov eax, [rsi + rdx + LITEM_KIND]
    cmp eax, LKIND_RECT
    je .als_chk_y
    cmp eax, LKIND_GRADIENT_LIN
    je .als_chk_y
    cmp eax, LKIND_GRADIENT_RAD
    je .als_chk_y
    cmp eax, LKIND_BOX_SHADOW
    je .als_chk_y
    cmp eax, LKIND_RECT_OUTLINE
    je .als_chk_y
    jmp .al_next
.als_chk_y:
    cmp [rsi + rdx + LITEM_Y], r8d
    jne .als_next
    cmp [rsi + rdx + LITEM_H], r9d
    jge .als_next
    mov [rsi + rdx + LITEM_H], r9d
.als_next:
    inc edi
    inc ecx
    jmp .als_loop

.al_next:
    inc r12d
    jmp .al_loop

.finish_row:
    mov eax, [rbp - 88]         ; row_y
    add eax, [rbp - 92]         ; + max_row_h
    mov [rbx + LCTX_CUR_Y], eax

    mov eax, [rbp - 84]         ; row_end
    mov [rbp - 80], eax         ; row_start = row_end
    jmp .row_pass

.walk_abs_children:
    ; Emit text ::after pseudo-element inline on the flex row (CSS Flexbox §4)
    cmp dword [rbp - 44], FLEX_DIR_ROW
    jne .walk_abs_go
    cmp dword [rbp - 64], 0
    jle .walk_abs_go
    mov edi, [rbp - 112]
    call css_get_ext
    test rax, rax
    jz .walk_abs_go
    test dword [rax + CE_POS_MASK], CEPM_AFT_BOX
    jnz .walk_abs_go
    mov r13d, [rax + CE_AFTER_LEN]
    test r13d, r13d
    jle .walk_abs_go
    mov r12, [rax + CE_AFTER_PTR]
    test r12, r12
    jz .walk_abs_go
    call lay_get_text_params
    mov r14d, eax               ; px_size
    mov r15d, edx               ; style_flags
    mov rdi, r12
    mov esi, r13d
    mov edx, r14d
    mov ecx, r15d
    call fb_measure_text_styled
    mov r8d, eax                ; tw
    push r8
    call lay_alloc_item
    pop r8
    test rax, rax
    jz .walk_abs_go
    mov dword [rax + LITEM_KIND], LKIND_TEXT
    mov ecx, [rbp - 116]        ; flex_max_r
    add ecx, 4
    mov [rax + LITEM_X], ecx
    add ecx, r8d
    mov [rbp - 116], ecx        ; extend flex_max_r for shrink-to-fit!
    ; Align ::after text Y to the first rendered text/image child on the row!
    mov edx, [rbp - 88]         ; fallback: row_y
    mov r9, [rbx + LCTX_LAY]
    mov r10, [r9 + LAY_ITEMS_PTR]
    lea rsi, [rbp - 640]
    mov ecx, [rsi]              ; istart[0]
    lea rsi, [rbp - 768]
    mov edi, [rsi]              ; iend[0]
.fa_find_y:
    cmp ecx, edi
    jge .fa_y_ready
    movsxd r11, ecx
    shl r11, 6
    mov esi, [r10 + r11 + LITEM_KIND]
    cmp esi, LKIND_TEXT
    je .fa_use_y
    cmp esi, LKIND_IMAGE
    je .fa_use_y
    inc ecx
    jmp .fa_find_y
.fa_use_y:
    mov edx, [r10 + r11 + LITEM_Y]
.fa_y_ready:
    mov [rax + LITEM_Y], edx
    mov [rax + LITEM_W], r8d
    mov [rax + LITEM_H], r14d
    mov ecx, [rbx + LCTX_FG]
    mov [rax + LITEM_FG], ecx
    mov [rax + LITEM_BG], r14d
    mov [rax + LITEM_TEXT_STYLE], r15d
    mov [rax + LITEM_PTR], r12
    mov [rax + LITEM_LEN], r13d
    mov ecx, [rbp - 112]
    mov [rax + LITEM_NODE_IDX], ecx
.walk_abs_go:
    ; Remember where in-flow content ends: justify-content (in lay_walk_node) must not move abs children
    mov rax, [rbx + LCTX_LAY]
    mov ecx, [rax + LAY_ITEM_COUNT]
    mov [rbp - 2116], ecx
    mov ecx, [rax + LAY_HIT_COUNT]
    mov [rbp - 2120], ecx
    ; Lay out any deferred position:absolute/fixed children inside this flex container
    xor r12d, r12d
.abs_loop:
    cmp r12d, [rbp - 104]
    jge .restore_bounds
    lea rax, [rbp - 2112]
    mov edi, [rax + r12 * 4]
    call lay_walk_node
    inc r12d
    jmp .abs_loop

.restore_bounds:
    mov eax, [rbp - 2116]
    mov [rel g_flex_ie], eax
    mov eax, [rbp - 2120]
    mov [rel g_flex_he], eax
    mov eax, [rbp - 116]
    cmp eax, [rbx + LCTX_STF_MAX_R]
    jle .rb_set
    mov [rbx + LCTX_STF_MAX_R], eax
.rb_set:
    mov eax, [rbp - 68]
    mov [rbx + LCTX_LEFT_X], eax
    mov [rbx + LCTX_CUR_X], eax
    mov [rbx + LCTX_LINE_MAX_X], eax
    mov eax, [rbp - 72]
    mov [rbx + LCTX_RIGHT_X], eax
    mov dword [rbx + LCTX_LINE_H], 0
    mov rax, [rbx + LCTX_LAY]
    mov ecx, [rax + LAY_ITEM_COUNT]
    mov [rbx + LCTX_LINE_START_I], ecx
    mov ecx, [rax + LAY_HIT_COUNT]
    mov [rbx + LCTX_LINE_START_H], ecx

.done:
    add rsp, 2176
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    ret

; ============================================================================
; Internal helper: lay_layout_grid(rbx=ctx, rdi=container_node_ptr)
; 2D CSS Grid layout: fixed columns, repeat(auto-fit/fill, minmax(Xpx, 1fr))
; via CE_GRID_MIN_PX, CE_GRID_COL_SPAN multi-track spanning, CE_COL_GAP / CE_ROW_GAP,
; DISPLAY_CONTENTS flattening, and hidden/sr-only filtering.
; ============================================================================
lay_layout_grid:
    push rbp
    mov rbp, rsp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 800                ; 5 pushes + ret = 48B; 800 % 16 == 0 -> aligned!

    ; Locals:
    ; [rbp-40]  = cols (i32)
    ; [rbp-44]  = col_gap (i32)
    ; [rbp-48]  = count (i32)
    ; [rbp-52]  = orig_left (i32)
    ; [rbp-56]  = orig_right (i32)
    ; [rbp-60]  = col_w (i32)
    ; [rbp-64]  = row_y (i32)
    ; [rbp-68]  = max_row_h (i32)
    ; [rbp-72]  = cur_col (i32)
    ; [rbp-76]  = row_gap (i32)
    ; [rbp-80]  = container_idx (i32)
    ; [rbp-84]  = abs_cnt (i32)
    ; [rbp-88]  = grid_min_px (i32)
    ; [rbp-92]  = grid_col0_px (i32) (fixed col 0 track width for mixed tracks like 15.5rem 1fr)
    ; [rbp-352..rbp-97]  = child_idx[64] (256 bytes)
    ; [rbp-416..rbp-353] = abs_idx[16] (64 bytes)
    ; [rbp-420] = g_align (NODE_STYLE_FLEX_ALIGN)
    ; [rbp-424] = row_item_cnt (0..16)
    ; [rbp-428] = orig_y (initial cur_y)
    ; [rbp-496..rbp-433] = r_istart[16]
    ; [rbp-560..rbp-497] = r_iend[16]
    ; [rbp-624..rbp-561] = r_hstart[16]
    ; [rbp-688..rbp-625] = r_hend[16]
    ; [rbp-752..rbp-689] = r_item_h[16]
    ; [rbp-760] = container_node_ptr (qword)
    mov [rbp - 760], rdi
    movzx eax, byte [rdi + NODE_STYLE_FLEX_ALIGN]
    mov [rbp - 420], eax
    mov dword [rbp - 424], 0
    mov eax, [rbx + LCTX_CUR_Y]
    mov [rbp - 428], eax
    mov rax, rdi
    sub rax, [rbx + LCTX_NODES]
    shr rax, 7
    mov [rbp - 80], eax         ; container_idx

    movzx eax, byte [rdi + NODE_GRID_COLS_OFF]
    mov [rbp - 40], eax
    movzx eax, byte [rdi + NODE_STYLE_FLEX_GAP]
    mov [rbp - 44], eax         ; col_gap
    mov [rbp - 76], eax         ; row_gap
    mov dword [rbp - 88], 0     ; grid_min_px
    mov dword [rbp - 92], 0     ; grid_col0_px

    mov edi, [rbp - 80]
    call css_get_ext
    ; grid align-items defaults to stretch: only an explicit start/flex-start keeps FLEX_ALIGN_START
    cmp dword [rbp - 420], FLEX_ALIGN_START
    jne .g_al_set
    test rax, rax
    jz .g_al_stretch
    test dword [rax + CE_POS_MASK], CEPM_ALIGN_START
    jnz .g_al_set
.g_al_stretch:
    mov dword [rbp - 420], FLEX_ALIGN_STRETCH
.g_al_set:
    test rax, rax
    jz .g_ext_done
    mov ecx, [rax + CE_COL_GAP]
    test ecx, ecx
    jle .g_chk_rg
    mov [rbp - 44], ecx
.g_chk_rg:
    mov ecx, [rax + CE_ROW_GAP]
    test ecx, ecx
    jle .g_chk_mp
    mov [rbp - 76], ecx
.g_chk_mp:
    mov ecx, [rax + CE_GRID_MIN_PX]
    test ecx, ecx
    jle .g_chk_c0
    mov [rbp - 88], ecx
.g_chk_c0:
    mov ecx, [rax + CE_GRID_COL0_PX]
    test ecx, ecx
    jz .g_ext_done
    mov [rbp - 92], ecx
.g_ext_done:

    mov eax, [rbx + LCTX_LEFT_X]
    mov [rbp - 52], eax
    mov ecx, [rbx + LCTX_RIGHT_X]
    mov [rbp - 56], ecx
    sub ecx, eax                ; avail_w

    ; Responsive repeat(auto-fit/fill, minmax(Xpx, 1fr)) via CE_GRID_MIN_PX!
    mov edx, [rbp - 88]
    test edx, edx
    jle .g_cols_clamp
    mov eax, ecx
    add eax, [rbp - 44]         ; avail_w + col_gap
    add edx, [rbp - 44]         ; min_px + col_gap
    push rcx
    xor ecx, ecx
    xchg ecx, edx
    xor edx, edx
    div ecx                     ; eax = (avail_w + col_gap) / (min_px + col_gap)
    pop rcx
    mov [rbp - 40], eax

.g_cols_clamp:
    mov eax, [rbp - 40]
    cmp eax, 1
    jge .cols_ok
    mov eax, 1
.cols_ok:
    cmp eax, 16
    jle .cols_cap
    mov eax, 16
.cols_cap:
    mov [rbp - 40], eax

    ; Collect up to 64 visible children (flattening DISPLAY_CONTENTS, separating abs/fixed)
    mov dword [rbp - 84], 0     ; abs_cnt = 0
    mov edi, [rbp - 80]
    lea rsi, [rbp - 352]
    xor edx, edx
    mov ecx, 64
    lea r8, [rbp - 416]
    lea r9, [rbp - 84]
    call lay_collect_flat
    mov [rbp - 48], eax         ; count
    test eax, eax
    jle .g_walk_abs

    ; Compute col_w: if grid_col0_px == -1 (auto/min-content/max-content), measure child 0!
    ; Also shrink unused trailing template tracks when count < cols on intrinsic grids!
    mov eax, [rbp - 40]
    cmp dword [rbp - 92], -1
    jne .g_cnt_ok
    mov edx, [rbp - 48]         ; count
    cmp edx, eax
    jge .g_cnt_ok
    cmp edx, 1
    jl .g_cnt_ok
    mov [rbp - 40], edx
.g_cnt_ok:
    mov ecx, [rbp - 56]
    sub ecx, [rbp - 52]         ; avail_w
    mov eax, [rbp - 40]
    dec eax
    imul eax, [rbp - 44]
    sub ecx, eax                ; net_w = avail_w - (cols - 1) * col_gap
    cmp dword [rbp - 40], 2
    jl .g_no_col0
    mov edx, [rbp - 92]
    cmp edx, -1
    jne .g_chk_c0_pos
    ; Measure first grid child's intrinsic width for auto/min-content track 0
    push rcx
    lea rax, [rbp - 352]
    mov edi, [rax]
    mov esi, ecx
    xor edx, edx
    call lay_measure_intrinsic_w
    pop rcx
    cmp eax, 8
    jl .g_no_col0
    ; Include child 0 horizontal margins
    lea r8, [rbp - 352]
    movsxd r8, dword [r8]
    shl r8, 7
    add r8, [rbx + LCTX_NODES]
    mov r9d, [r8 + NODE_STYLE_M_LEFT]
    test r9d, r9d
    jle .g_c0_mr
    add eax, r9d
.g_c0_mr:
    mov r9d, [r8 + NODE_STYLE_M_RIGHT]
    test r9d, r9d
    jle .g_c0_set
    add eax, r9d
.g_c0_set:
    mov edx, eax
    mov [rbp - 92], edx
    ; For compact 3-column intrinsic control grids (e.g. icon | label | trailing-icon),
    ; also measure child 2 so the middle label column gets full net_w - col0 - col2!
    cmp dword [rbp - 40], 3
    jne .g_chk_c0_pos
    cmp dword [rbp - 48], 3
    jne .g_chk_c0_pos
    cmp ecx, 280
    jg .g_chk_c0_pos
    push rcx
    push rdx
    lea rax, [rbp - 352]
    mov edi, [rax + 8]          ; child_idx[2]
    mov esi, ecx
    xor edx, edx
    call lay_measure_intrinsic_w
    pop rdx
    pop rcx
    cmp eax, 4
    jl .g_chk_c0_pos
    mov esi, ecx
    sub esi, edx                ; remaining = net_w - col0
    sub esi, eax                ; col1_w = net_w - col0 - col2
    cmp esi, 24
    jl .g_chk_c0_pos
    mov eax, esi
    jmp .gcw_ok
.g_chk_c0_pos:
    test edx, edx
    jle .g_no_col0
    ; If grid_col0_px is larger than net_w - 40, clamp only when net_w >= 320!
    lea eax, [edx + 40]
    cmp eax, ecx
    jl .g_col0_fit
    cmp ecx, 320
    jl .g_no_col0
    mov edx, ecx
    sub edx, 160
    mov [rbp - 92], edx
.g_col0_fit:
    sub ecx, edx                ; remaining for cols 1..N-1
    mov eax, ecx
    xor edx, edx
    mov esi, [rbp - 40]
    dec esi
    div esi                     ; col_w for cols 1..N-1
    cmp eax, 24
    jge .gcw_ok
    mov eax, 24
    jmp .gcw_ok
.g_no_col0:
    mov dword [rbp - 92], 0
    cmp ecx, 24
    jge .gn_ok
    mov ecx, 24
.gn_ok:
    mov eax, ecx
    xor edx, edx
    div dword [rbp - 40]
    cmp eax, 24
    jge .gcw_ok
    mov eax, 24
.gcw_ok:
    mov [rbp - 60], eax         ; col_w

    mov eax, [rbx + LCTX_CUR_Y]
    mov [rbp - 64], eax         ; row_y
    mov dword [rbp - 68], 0     ; max_row_h = 0
    mov dword [rbp - 72], 0     ; cur_col = 0

    ; Check if any child has an explicit multi-row grid-area span (row_start > 0 && row_span >= 2)
    xor r12d, r12d
    xor r13d, r13d              ; has_mrow = 0
.g_chk_mrow:
    cmp r12d, [rbp - 48]
    jge .g_mrow_dec
    lea rax, [rbp - 352]
    mov edi, [rax + r12 * 4]
    call css_get_ext
    test rax, rax
    jz .g_cm_n
    mov ecx, [rax + CE_GRID_ROW_SPAN]
    mov edx, ecx
    shr edx, 16
    test edx, edx
    jz .g_cm_n
    and ecx, 0xFFFF
    cmp ecx, 2
    jl .g_cm_n
    mov r13d, 1
.g_cm_n:
    inc r12d
    jmp .g_chk_mrow

.g_mrow_dec:
    test r13d, r13d
    jz .g_single_pass

    ; --- CSS Grid Level 1 Multi-Row Area Layout (2-pass: single-row tracks, then multi-row spanners) ---
    sub rsp, 160                ; [rsp+0..63]=row_y[16], [rsp+64..127]=row_h[16], [rsp+128]=cur_y, [rsp+132]=max_bot, [rsp+136]=start_y, [rsp+140]=pass_r
    mov eax, [rbp - 64]
    mov [rsp + 128], eax        ; cur_y
    mov [rsp + 132], eax        ; max_bot
    mov [rsp + 136], eax        ; start_y
    xor ecx, ecx
.gmr_init:
    cmp ecx, 16
    jge .gmr_pass1
    mov dword [rsp + rcx * 4], -1
    mov dword [rsp + 64 + rcx * 4], 0
    inc ecx
    jmp .gmr_init

.gmr_pass1:
    ; Pass 1: place single-row items grouped by explicit row_idx r = 0..15
    mov dword [rsp + 140], 0    ; r = 0
.gmr_rloop:
    mov r14d, [rsp + 140]       ; r
    cmp r14d, 16
    jge .gmr_pass1_auto
    mov eax, [rsp + 128]        ; cur_y
    mov [rsp + r14 * 4], eax    ; row_y[r] = cur_y
    xor r12d, r12d              ; k = 0
    xor r15d, r15d              ; row_has_item = 0
.gmr_p1_k:
    cmp r12d, [rbp - 48]
    jge .gmr_r_done
    lea rax, [rbp - 352]
    mov r13d, [rax + r12 * 4]
    mov edi, r13d
    call css_get_ext
    test rax, rax
    jz .gmr_p1_kn
    mov ecx, [rax + CE_GRID_ROW_SPAN]
    mov edx, ecx
    shr edx, 16                 ; first_row + 1
    test edx, edx
    jz .gmr_p1_kn
    dec edx                     ; first_row (0-based)
    cmp edx, r14d
    jne .gmr_p1_kn
    and ecx, 0xFFFF             ; row_span
    cmp ecx, 2
    jge .gmr_p1_kn              ; defer multi-row spanners to Pass 2!

    ; Compute column range from CE_GRID_COL_SPAN
    mov ecx, [rax + CE_GRID_COL_SPAN]
    mov esi, ecx
    shr esi, 16                 ; col_start + 1
    and ecx, 0xFFFF             ; span
    cmp ecx, 1
    jge .gmr1_sp_ok
    mov ecx, 1
.gmr1_sp_ok:
    cmp ecx, [rbp - 40]
    jle .gmr1_sp_c
    mov ecx, [rbp - 40]
.gmr1_sp_c:
    test esi, esi
    jz .gmr1_c0
    dec esi
    cmp esi, [rbp - 40]
    jl .gmr1_col_ok
    mov esi, [rbp - 40]
    dec esi
    jmp .gmr1_col_ok
.gmr1_c0:
    xor esi, esi
.gmr1_col_ok:
    ; Compute [cell_x (eax), cell_r (edx)] for (col=esi, span=ecx)
    cmp dword [rbp - 92], 0
    jle .gmr1_eq
    test esi, esi
    jnz .gmr1_c1
    mov eax, [rbp - 52]
    mov edx, [rbp - 92]
    lea edi, [ecx - 1]
    test edi, edi
    jle .gmr1_c0r
    mov r8d, [rbp - 60]
    add r8d, [rbp - 44]
    imul r8d, edi
    add edx, r8d
.gmr1_c0r:
    add edx, eax
    jmp .gmr1_snap
.gmr1_c1:
    mov eax, [rbp - 52]
    add eax, [rbp - 92]
    add eax, [rbp - 44]
    lea edi, [esi - 1]
    mov r8d, [rbp - 60]
    add r8d, [rbp - 44]
    imul edi, r8d
    add eax, edi
    mov edx, [rbp - 60]
    imul edx, ecx
    lea edi, [ecx - 1]
    imul edi, [rbp - 44]
    add edx, edi
    add edx, eax
    jmp .gmr1_snap
.gmr1_eq:
    mov eax, [rbp - 60]
    add eax, [rbp - 44]
    imul eax, esi
    add eax, [rbp - 52]
    mov edx, [rbp - 60]
    imul edx, ecx
    lea edi, [ecx - 1]
    imul edi, [rbp - 44]
    add edx, edi
    add edx, eax
.gmr1_snap:
    lea edi, [esi + ecx]
    cmp edi, [rbp - 40]
    jl .gmr1_walk
    mov edx, [rbp - 56]
.gmr1_walk:
    mov [rbx + LCTX_LEFT_X], eax
    mov [rbx + LCTX_RIGHT_X], edx
    mov [rbx + LCTX_CUR_X], eax
    mov [rbx + LCTX_LINE_MAX_X], eax
    mov eax, [rsp + 128]        ; cur_y
    mov [rbx + LCTX_CUR_Y], eax
    mov dword [rbx + LCTX_LINE_H], 0
    mov r10, [rbx + LCTX_LAY]
    mov eax, [r10 + LAY_ITEM_COUNT]
    mov [rbx + LCTX_LINE_START_I], eax
    mov eax, [r10 + LAY_HIT_COUNT]
    mov [rbx + LCTX_LINE_START_H], eax

    mov edi, r13d
    call lay_walk_node
    xor edi, edi
    call lay_flush_line

    mov r15d, 1
    mov eax, [rbx + LCTX_CUR_Y]
    cmp eax, [rsp + 132]
    jle .gmr1_rh
    mov [rsp + 132], eax        ; max_bot
.gmr1_rh:
    sub eax, [rsp + 128]
    cmp eax, [rsp + 64 + r14 * 4]
    jle .gmr_p1_kn
    mov [rsp + 64 + r14 * 4], eax
.gmr_p1_kn:
    inc r12d
    jmp .gmr_p1_k

.gmr_r_done:
    test r15d, r15d
    jz .gmr_r_next
    mov eax, [rsp + 128]
    add eax, [rsp + 64 + r14 * 4]
    add eax, [rbp - 76]         ; + row_gap
    mov [rsp + 128], eax
    cmp eax, [rsp + 132]
    jle .gmr_r_next
    mov [rsp + 132], eax
.gmr_r_next:
    inc dword [rsp + 140]
    jmp .gmr_rloop

.gmr_pass1_auto:
    ; Place any children without explicit grid-area row below single-row tracks
    xor r12d, r12d
.gmr_auto_k:
    cmp r12d, [rbp - 48]
    jge .gmr_pass2
    lea rax, [rbp - 352]
    mov r13d, [rax + r12 * 4]
    mov edi, r13d
    call css_get_ext
    test rax, rax
    jz .gmr_auto_do
    mov ecx, [rax + CE_GRID_ROW_SPAN]
    shr ecx, 16
    test ecx, ecx
    jnz .gmr_auto_kn
.gmr_auto_do:
    mov eax, [rbp - 52]
    mov [rbx + LCTX_LEFT_X], eax
    mov [rbx + LCTX_CUR_X], eax
    mov [rbx + LCTX_LINE_MAX_X], eax
    mov eax, [rbp - 56]
    mov [rbx + LCTX_RIGHT_X], eax
    mov eax, [rsp + 128]
    mov [rbx + LCTX_CUR_Y], eax
    mov dword [rbx + LCTX_LINE_H], 0
    mov edi, r13d
    call lay_walk_node
    xor edi, edi
    call lay_flush_line
    mov eax, [rbx + LCTX_CUR_Y]
    add eax, [rbp - 76]
    mov [rsp + 128], eax
    cmp eax, [rsp + 132]
    jle .gmr_auto_kn
    mov [rsp + 132], eax
.gmr_auto_kn:
    inc r12d
    jmp .gmr_auto_k

.gmr_pass2:
    ; Pass 2: place all multi-row spanning items (row_span >= 2) at row_y[first_row]!
    xor r12d, r12d
.gmr_p2_k:
    cmp r12d, [rbp - 48]
    jge .gmr_done
    lea rax, [rbp - 352]
    mov r13d, [rax + r12 * 4]
    mov edi, r13d
    call css_get_ext
    test rax, rax
    jz .gmr_p2_kn
    mov ecx, [rax + CE_GRID_ROW_SPAN]
    mov r14d, ecx
    shr r14d, 16
    test r14d, r14d
    jz .gmr_p2_kn
    and ecx, 0xFFFF
    cmp ecx, 2
    jl .gmr_p2_kn
    dec r14d                    ; first_row (0..15)
    cmp r14d, 15
    jle .gmr2_rf_ok
    mov r14d, 15
.gmr2_rf_ok:
    mov r15d, [rsp + r14 * 4]   ; start_y = row_y[first_row]
    cmp r15d, 0
    jge .gmr2_y_ok
    mov r15d, [rsp + 136]
.gmr2_y_ok:
    ; Compute column range from CE_GRID_COL_SPAN
    mov ecx, [rax + CE_GRID_COL_SPAN]
    mov esi, ecx
    shr esi, 16
    and ecx, 0xFFFF
    cmp ecx, 1
    jge .gmr2_sp_ok
    mov ecx, 1
.gmr2_sp_ok:
    cmp ecx, [rbp - 40]
    jle .gmr2_sp_c
    mov ecx, [rbp - 40]
.gmr2_sp_c:
    test esi, esi
    jz .gmr2_c0
    dec esi
    cmp esi, [rbp - 40]
    jl .gmr2_col_ok
    mov esi, [rbp - 40]
    dec esi
    jmp .gmr2_col_ok
.gmr2_c0:
    xor esi, esi
.gmr2_col_ok:
    cmp dword [rbp - 92], 0
    jle .gmr2_eq
    test esi, esi
    jnz .gmr2_c1
    mov eax, [rbp - 52]
    mov edx, [rbp - 92]
    lea edi, [ecx - 1]
    test edi, edi
    jle .gmr2_c0r
    mov r8d, [rbp - 60]
    add r8d, [rbp - 44]
    imul r8d, edi
    add edx, r8d
.gmr2_c0r:
    add edx, eax
    jmp .gmr2_snap
.gmr2_c1:
    mov eax, [rbp - 52]
    add eax, [rbp - 92]
    add eax, [rbp - 44]
    lea edi, [esi - 1]
    mov r8d, [rbp - 60]
    add r8d, [rbp - 44]
    imul edi, r8d
    add eax, edi
    mov edx, [rbp - 60]
    imul edx, ecx
    lea edi, [ecx - 1]
    imul edi, [rbp - 44]
    add edx, edi
    add edx, eax
    jmp .gmr2_snap
.gmr2_eq:
    mov eax, [rbp - 60]
    add eax, [rbp - 44]
    imul eax, esi
    add eax, [rbp - 52]
    mov edx, [rbp - 60]
    imul edx, ecx
    lea edi, [ecx - 1]
    imul edi, [rbp - 44]
    add edx, edi
    add edx, eax
.gmr2_snap:
    lea edi, [esi + ecx]
    cmp edi, [rbp - 40]
    jl .gmr2_walk
    mov edx, [rbp - 56]
.gmr2_walk:
    mov [rbx + LCTX_LEFT_X], eax
    mov [rbx + LCTX_RIGHT_X], edx
    mov [rbx + LCTX_CUR_X], eax
    mov [rbx + LCTX_LINE_MAX_X], eax
    mov [rbx + LCTX_CUR_Y], r15d
    mov dword [rbx + LCTX_LINE_H], 0
    mov r10, [rbx + LCTX_LAY]
    mov eax, [r10 + LAY_ITEM_COUNT]
    mov [rbx + LCTX_LINE_START_I], eax
    mov eax, [r10 + LAY_HIT_COUNT]
    mov [rbx + LCTX_LINE_START_H], eax

    mov edi, r13d
    call lay_walk_node
    xor edi, edi
    call lay_flush_line

    mov eax, [rbx + LCTX_CUR_Y]
    cmp eax, [rsp + 132]
    jle .gmr_p2_kn
    mov [rsp + 132], eax
.gmr_p2_kn:
    inc r12d
    jmp .gmr_p2_k

.gmr_done:
    mov eax, [rsp + 132]
    add rsp, 160
    mov [rbx + LCTX_CUR_Y], eax
    jmp .g_walk_abs

.g_single_pass:
    xor r12d, r12d              ; k = 0
.gitem_loop:
    cmp r12d, [rbp - 48]
    jge .g_finish_last_row

    lea rax, [rbp - 352]
    mov r13d, [rax + r12 * 4]   ; child_idx

    ; Determine CE_GRID_COL_SPAN: lower 16 bits = span (1..cols), upper 16 bits = col_start + 1 (0 = auto)!
    mov edi, r13d
    call css_get_ext
    mov r14d, 1                 ; span = 1
    xor esi, esi                ; explicit col_start_1 = 0
    test rax, rax
    jz .g_span_ok
    mov ecx, [rax + CE_GRID_COL_SPAN]
    mov esi, ecx
    shr esi, 16                 ; col_start + 1 (0 if auto)
    and ecx, 0xFFFF
    cmp ecx, 1
    jle .g_span_ok
    mov r14d, ecx
    cmp r14d, [rbp - 40]
    jle .g_span_ok
    mov r14d, [rbp - 40]
.g_span_ok:

    mov r15d, [rbp - 72]        ; cur_col
    ; Honor explicit grid-area column start (CSS Grid Level 1!)
    test esi, esi
    jz .g_auto_wrap
    dec esi                     ; target_col (0-based)
    cmp esi, [rbp - 40]
    jl .g_tc_ok
    mov esi, [rbp - 40]
    dec esi
.g_tc_ok:
    cmp r15d, esi
    jle .g_tc_set
    ; cur_col > target_col -> start new row at target_col!
    mov eax, [rbp - 64]
    add eax, [rbp - 68]
    add eax, [rbp - 76]
    mov [rbp - 64], eax
    mov dword [rbp - 68], 0
.g_tc_set:
    mov r15d, esi
    mov [rbp - 72], r15d
    jmp .g_place

.g_auto_wrap:
    ; Wrap to next grid row if cur_col > 0 and cur_col + span > cols
    test r15d, r15d
    jz .g_place
    lea eax, [r15d + r14d]
    cmp eax, [rbp - 40]
    jle .g_place
    ; Finish current row + row_gap
    mov eax, [rbp - 64]
    add eax, [rbp - 68]
    add eax, [rbp - 76]
    mov [rbp - 64], eax
    mov dword [rbp - 68], 0
    xor r15d, r15d
    mov [rbp - 72], r15d

.g_place:
    ; Support mixed fixed col0 + flex remaining columns via grid_col0_px!
    cmp dword [rbp - 92], 0
    jle .g_place_eq
    test r15d, r15d
    jnz .g_place_c1
    ; Starting at column 0: cell_x = orig_left, cell_w = col0_px + (span-1)*(col_w + col_gap)
    mov eax, [rbp - 52]         ; cell_x
    mov ecx, [rbp - 92]         ; col0_px
    lea edx, [r14d - 1]
    test edx, edx
    jle .g_c0_r
    mov esi, [rbp - 60]
    add esi, [rbp - 44]
    imul esi, edx
    add ecx, esi
.g_c0_r:
    add ecx, eax                ; cell_r
    jmp .g_place_snap
.g_place_c1:
    ; Starting at column >= 1: cell_x = orig_left + col0_px + col_gap + (cur_col - 1)*(col_w + col_gap)
    mov eax, [rbp - 52]
    add eax, [rbp - 92]
    add eax, [rbp - 44]
    lea edx, [r15d - 1]
    mov esi, [rbp - 60]
    add esi, [rbp - 44]
    imul edx, esi
    add eax, edx                ; cell_x
    mov ecx, [rbp - 60]
    imul ecx, r14d
    lea edx, [r14d - 1]
    imul edx, [rbp - 44]
    add ecx, edx
    add ecx, eax                ; cell_r
    jmp .g_place_snap

.g_place_eq:
    ; cell_x = orig_left + cur_col * (col_w + col_gap)
    mov eax, [rbp - 60]
    add eax, [rbp - 44]
    imul eax, r15d
    add eax, [rbp - 52]         ; cell_x

    ; cell_w = span * col_w + (span - 1) * col_gap
    mov ecx, [rbp - 60]
    imul ecx, r14d
    lea edx, [r14d - 1]
    imul edx, [rbp - 44]
    add ecx, edx
    add ecx, eax                ; cell_r = cell_x + cell_w

.g_place_snap:
    ; Snap to orig_right if reaching final column
    lea edx, [r15d + r14d]
    cmp edx, [rbp - 40]
    jl .gcr_ok
    mov ecx, [rbp - 56]
.gcr_ok:
    mov [rbx + LCTX_LEFT_X], eax
    mov [rbx + LCTX_RIGHT_X], ecx
    mov [rbx + LCTX_CUR_X], eax
    mov [rbx + LCTX_LINE_MAX_X], eax
    mov edx, [rbp - 64]
    mov [rbx + LCTX_CUR_Y], edx
    mov dword [rbx + LCTX_LINE_H], 0
    mov r10, [rbx + LCTX_LAY]
    mov eax, [r10 + LAY_ITEM_COUNT]
    mov [rbx + LCTX_LINE_START_I], eax
    mov ecx, [rbp - 424]
    cmp ecx, 16
    jae .g_rec_h
    lea r8, [rbp - 496]
    mov [r8 + rcx * 4], eax     ; r_istart
.g_rec_h:
    mov eax, [r10 + LAY_HIT_COUNT]
    mov [rbx + LCTX_LINE_START_H], eax
    mov ecx, [rbp - 424]
    cmp ecx, 16
    jae .g_do_walk
    lea r8, [rbp - 624]
    mov [r8 + rcx * 4], eax     ; r_hstart
.g_do_walk:
    mov edi, r13d
    call lay_walk_node
    xor edi, edi
    call lay_flush_line

    ; remember whether the cell has a definite height (it is not stretched) in the [rbp-832] flags
    mov edi, r13d
    call css_get_ext
    xor ecx, ecx
    test rax, rax
    jz .g_fx_set
    cmp dword [rax + CE_HEIGHT], 0
    jne .g_fx_one
    test dword [rax + CE_POS_MASK], CEPM_HEIGHT_ZERO
    jz .g_fx_set
.g_fx_one:
    mov ecx, 1
.g_fx_set:
    mov edx, [rbp - 424]
    cmp edx, 16
    jae .g_fx_done
    lea r8, [rbp - 832]
    mov [r8 + rdx * 4], ecx
.g_fx_done:
    mov eax, [rbx + LCTX_CUR_Y]
    sub eax, [rbp - 64]
    mov ecx, [rbp - 424]
    cmp ecx, 16
    jae .g_chk_mh
    mov r10, [rbx + LCTX_LAY]
    mov edx, [r10 + LAY_ITEM_COUNT]
    lea r8, [rbp - 560]
    mov [r8 + rcx * 4], edx     ; r_iend
    mov edx, [r10 + LAY_HIT_COUNT]
    lea r8, [rbp - 688]
    mov [r8 + rcx * 4], edx     ; r_hend
    lea r8, [rbp - 752]
    mov [r8 + rcx * 4], eax     ; r_item_h
    inc dword [rbp - 424]
.g_chk_mh:
    cmp eax, [rbp - 68]
    jle .g_adv_col
    mov [rbp - 68], eax
.g_adv_col:
    add r15d, r14d
    cmp r15d, [rbp - 40]
    jl .g_store_col
    ; Completed row -> apply align-items: stretch / center / end on this grid row!
    call .g_stretch_row
    cmp dword [rbp - 420], FLEX_ALIGN_CENTER
    je .g_row_al
    cmp dword [rbp - 420], FLEX_ALIGN_END
    jne .g_row_al_done
.g_row_al:
    ; For single-row grids, also honor container explicit height/min-height!
    lea edx, [r12d + 1]
    cmp edx, [rbp - 48]
    jl .g_ra_go
    mov eax, [rbp - 64]
    cmp eax, [rbp - 428]
    jne .g_ra_go
    mov edi, [rbp - 80]
    call css_get_ext
    test rax, rax
    jz .g_ra_go
    mov ecx, [rax + CE_HEIGHT]
    cmp ecx, 0
    jg .g_ra_ch
    mov ecx, [rax + CE_MIN_H]
    cmp ecx, 0
    jle .g_ra_go
.g_ra_ch:
    mov r8, [rbp - 760]
    test dword [r8 + NODE_FLAGS], NFLAG_BOX_BORDER
    jz .g_ra_cmp
    sub ecx, [r8 + NODE_STYLE_P_TOP]
    sub ecx, [r8 + NODE_STYLE_P_BOT]
    sub ecx, [rax + CE_BT_W]
    sub ecx, [rax + CE_BB_W]
.g_ra_cmp:
    cmp ecx, [rbp - 68]
    jle .g_ra_go
    mov [rbp - 68], ecx
.g_ra_go:
    xor r14d, r14d
.g_ra_loop:
    cmp r14d, [rbp - 424]
    jge .g_row_al_done
    lea rax, [rbp - 752]
    mov edx, [rbp - 68]
    sub edx, [rax + r14 * 4]
    test edx, edx
    jle .g_ra_next
    cmp dword [rbp - 420], FLEX_ALIGN_CENTER
    jne .g_ra_sh
    shr edx, 1
.g_ra_sh:
    test edx, edx
    jle .g_ra_next
    mov r9d, edx
    xor r8d, r8d
    lea rax, [rbp - 496]
    mov edi, [rax + r14 * 4]
    lea rax, [rbp - 560]
    mov esi, [rax + r14 * 4]
    lea rax, [rbp - 624]
    mov edx, [rax + r14 * 4]
    lea rax, [rbp - 688]
    mov ecx, [rax + r14 * 4]
    call lay_shift_range
.g_ra_next:
    inc r14d
    jmp .g_ra_loop
.g_row_al_done:
    mov dword [rbp - 424], 0
    ; Completed row!
    mov eax, [rbp - 64]
    add eax, [rbp - 68]
    lea edx, [r12d + 1]
    cmp edx, [rbp - 48]
    jge .g_row_end_nogap
    add eax, [rbp - 76]         ; + row_gap before next row
.g_row_end_nogap:
    mov [rbp - 64], eax
    mov dword [rbp - 68], 0
    xor r15d, r15d
.g_store_col:
    mov [rbp - 72], r15d
    inc r12d
    jmp .gitem_loop

.g_stretch_row:
    ; align-items:stretch - grow the background/border boxes of cells shorter than the row to the row height
    cmp dword [rbp - 420], FLEX_ALIGN_STRETCH
    jne .gsr_ret
    push r14
    xor r14d, r14d
.gsr_k:
    cmp r14d, [rbp - 424]
    jge .gsr_done
    lea rax, [rbp - 832]
    cmp dword [rax + r14 * 4], 0
    jne .gsr_next
    lea rax, [rbp - 752]
    mov r9d, [rbp - 68]         ; row height
    mov r10d, [rax + r14 * 4]   ; cell height
    cmp r9d, r10d
    jle .gsr_next
    lea rax, [rbp - 496]
    mov edi, [rax + r14 * 4]
    lea rax, [rbp - 560]
    mov r11d, [rax + r14 * 4]
    mov rax, [rbx + LCTX_LAY]
    mov rsi, [rax + LAY_ITEMS_PTR]
    mov r8d, [rbp - 64]         ; row_y
    xor ecx, ecx
.gsr_loop:
    cmp edi, r11d
    jge .gsr_next
    cmp ecx, 6
    jge .gsr_next
    movsxd rdx, edi
    shl rdx, 6
    mov eax, [rsi + rdx + LITEM_KIND]
    cmp eax, LKIND_RECT
    je .gsr_chk
    cmp eax, LKIND_GRADIENT_LIN
    je .gsr_chk
    cmp eax, LKIND_BOX_SHADOW
    je .gsr_chk
    cmp eax, LKIND_RECT_OUTLINE
    je .gsr_chk
    jmp .gsr_next
.gsr_chk:
    cmp [rsi + rdx + LITEM_Y], r8d
    jne .gsr_inc
    cmp [rsi + rdx + LITEM_H], r10d     ; only the cell's own outer box, not a nested box
    jne .gsr_inc
    mov [rsi + rdx + LITEM_H], r9d
.gsr_inc:
    inc edi
    inc ecx
    jmp .gsr_loop
.gsr_next:
    inc r14d
    jmp .gsr_k
.gsr_done:
    pop r14
.gsr_ret:
    ret

.g_finish_last_row:
    cmp dword [rbp - 72], 0
    je .g_flr_y
    call .g_stretch_row
    ; Apply align-items on partial final row!
    cmp dword [rbp - 420], FLEX_ALIGN_CENTER
    je .g_flr_al
    cmp dword [rbp - 420], FLEX_ALIGN_END
    jne .g_flr_y
.g_flr_al:
    mov eax, [rbp - 64]
    cmp eax, [rbp - 428]
    jne .g_flr_go
    mov edi, [rbp - 80]
    call css_get_ext
    test rax, rax
    jz .g_flr_go
    mov ecx, [rax + CE_HEIGHT]
    cmp ecx, 0
    jg .g_flr_ch
    mov ecx, [rax + CE_MIN_H]
    cmp ecx, 0
    jle .g_flr_go
.g_flr_ch:
    mov r8, [rbp - 760]
    test dword [r8 + NODE_FLAGS], NFLAG_BOX_BORDER
    jz .g_flr_cmp
    sub ecx, [r8 + NODE_STYLE_P_TOP]
    sub ecx, [r8 + NODE_STYLE_P_BOT]
    sub ecx, [rax + CE_BT_W]
    sub ecx, [rax + CE_BB_W]
.g_flr_cmp:
    cmp ecx, [rbp - 68]
    jle .g_flr_go
    mov [rbp - 68], ecx
.g_flr_go:
    xor r14d, r14d
.g_flr_loop:
    cmp r14d, [rbp - 424]
    jge .g_flr_y
    lea rax, [rbp - 752]
    mov edx, [rbp - 68]
    sub edx, [rax + r14 * 4]
    test edx, edx
    jle .g_flr_next
    cmp dword [rbp - 420], FLEX_ALIGN_CENTER
    jne .g_flr_sh
    shr edx, 1
.g_flr_sh:
    test edx, edx
    jle .g_flr_next
    mov r9d, edx
    xor r8d, r8d
    lea rax, [rbp - 496]
    mov edi, [rax + r14 * 4]
    lea rax, [rbp - 560]
    mov esi, [rax + r14 * 4]
    lea rax, [rbp - 624]
    mov edx, [rax + r14 * 4]
    lea rax, [rbp - 688]
    mov ecx, [rax + r14 * 4]
    call lay_shift_range
.g_flr_next:
    inc r14d
    jmp .g_flr_loop
.g_flr_y:
    mov eax, [rbp - 64]
    cmp dword [rbp - 72], 0
    je .g_set_cur_y
    add eax, [rbp - 68]
.g_set_cur_y:
    mov [rbx + LCTX_CUR_Y], eax

.g_walk_abs:
    xor r12d, r12d
.g_abs_loop:
    cmp r12d, [rbp - 84]
    jge .restore
    lea rax, [rbp - 416]
    mov edi, [rax + r12 * 4]
    call lay_walk_node
    inc r12d
    jmp .g_abs_loop

.restore:
    mov eax, [rbp - 52]
    mov [rbx + LCTX_LEFT_X], eax
    mov [rbx + LCTX_CUR_X], eax
    mov [rbx + LCTX_LINE_MAX_X], eax
    mov eax, [rbp - 56]
    mov [rbx + LCTX_RIGHT_X], eax
    mov dword [rbx + LCTX_LINE_H], 0
    mov rax, [rbx + LCTX_LAY]
    mov ecx, [rax + LAY_ITEM_COUNT]
    mov [rbx + LCTX_LINE_START_I], ecx
    mov ecx, [rax + LAY_HIT_COUNT]
    mov [rbx + LCTX_LINE_START_H], ecx
.done:
    add rsp, 800
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    ret

; ============================================================================
; Internal helper: lay_load_data_uri_image(rbx=ctx, rdi=uri_ptr, esi=uri_len) -> eax=img_idx or -1
; Decodes data:image/png;base64,... or data:image/gif;base64,... via data_uri_decode +
; png_decode / gif_decode, caching into DOC_IMAGES_PTR (deduped by URI content).
; ============================================================================
lay_load_data_uri_image:
    test rdi, rdi
    jz .fail_early
    cmp esi, 16
    jl .fail_early
    push rbp
    mov rbp, rsp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64                 ; [rsp+0]=tmp_buf, [rsp+8]=tmp_cap, [rsp+16]=pixels,
                                ; [rsp+24]=w(d)/h(d), [rsp+32]=alloc_sz, [rsp+40]=slot_idx
    mov r12, rdi                ; uri_ptr
    movsxd r13, esi             ; uri_len

    ; Verify "data:image/" prefix (CI)
    mov rdi, r12
    lea rsi, [rel str_data_img_pfx]
    mov edx, 11
    call str_casecmp
    test rax, rax
    jnz .fail

    ; Check existing DOC_IMAGES_PTR cache for matching URI
    mov r14, [rbx + LCTX_DOC]
    mov r15, [rbx + LCTX_IMAGES]
    test r15, r15
    jz .fail
    mov ecx, [r14 + DOC_IMAGE_COUNT]
    xor edx, edx
.cache_loop:
    cmp edx, ecx
    jae .cache_miss
    imul rax, rdx, IMG_SIZE
    lea r8, [r15 + rax]
    cmp dword [r8 + IMG_VALID], 0
    je .cnext
    cmp [r8 + IMG_SRC_LEN], r13d
    jne .cnext
    push rcx
    push rdx
    mov rdi, [r8 + IMG_SRC_PTR]
    mov rsi, r13
    mov rdx, r12
    mov rcx, r13
    call str_eq
    pop rdx
    pop rcx
    test eax, eax
    jnz .cache_hit
.cnext:
    inc edx
    jmp .cache_loop

.cache_hit:
    mov eax, edx
    jmp .ret

.cache_miss:
    cmp ecx, [r14 + DOC_IMAGE_CAP]
    jae .fail
    mov [rsp + 40], ecx         ; new slot_idx

    ; Allocate temporary decode buffer
    lea rax, [r13 + 4096]
    and rax, ~4095
    mov [rsp + 8], rax          ; tmp_cap
    mov rdi, rax
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rsp + 0], rax          ; tmp_buf

    ; Decode data: URI (percent-decode + base64 decode)
    mov rdi, r12
    mov rsi, r13
    mov rdx, rax
    mov rcx, [rsp + 8]
    call data_uri_decode
    cmp rax, 8
    jl .fail_free
    mov r8, rax                 ; raw_len
    mov r9, [rsp + 0]           ; raw_ptr

    ; Check PNG signature: 89 50 4E 47
    cmp dword [r9], 0x474E5089
    je .try_png
    ; Check GIF signature: 'GIF8'
    cmp dword [r9], 'GIF8'
    je .try_gif
    ; Check SVG XML data URI (data:image/svg+xml,... -> "<svg" or "<?xml")
    xor rcx, rcx
.svg_ws:
    cmp rcx, r8
    jae .fail_free
    cmp byte [r9 + rcx], ' '
    ja .svg_chk_lt
    inc rcx
    jmp .svg_ws
.svg_chk_lt:
    cmp byte [r9 + rcx], '<'
    jne .fail_free
    lea rax, [rcx + 4]
    cmp rax, r8
    ja .fail_free
    movzx eax, byte [r9 + rcx + 1]
    or al, 0x20
    cmp al, 's'
    je .try_svg
    cmp byte [r9 + rcx + 1], '?'
    je .try_svg
    jmp .fail_free

.try_svg:
    mov ecx, [rsp + 40]         ; slot_idx
    imul rax, rcx, IMG_SIZE
    lea rdx, [r15 + rax]        ; ImageAsset*
    push rdx
    mov rdi, r9
    mov rsi, r8
    xor ecx, ecx                ; req_w = 0 (use viewBox)
    xor r8d, r8d                ; req_h = 0
    call svg_decode_xml
    pop r8                      ; ImageAsset*
    push rax
    push r8
    mov rdi, [rsp + 16]
    mov rsi, [rsp + 24]
    call mem_free_pages
    pop r8
    pop rax
    test rax, rax
    js .fail
    mov [r8 + IMG_SRC_PTR], r12
    mov [r8 + IMG_SRC_LEN], r13d
    mov dword [r8 + IMG_VALID], 1
    mov eax, [rsp + 40]
    inc dword [r14 + DOC_IMAGE_COUNT]
    jmp .ret

.try_png:
    mov [rsp + 48], r9          ; save raw_ptr
    mov [rsp + 56], r8          ; save raw_len
    mov rdi, r9
    mov rsi, r8
    lea rdx, [rsp + 16]         ; &pixels
    lea rcx, [rsp + 24]         ; &w
    lea r8, [rsp + 28]          ; &h
    lea r9, [rsp + 32]          ; &alloc_sz
    call png_decode
    test rax, rax
    jns .png_post_trns
    ; Fallback: standard RFC 2083 Adam7 interlaced PNG (interlace == 1)!
    mov rdi, [rsp + 48]
    mov rsi, [rsp + 56]
    lea rdx, [rsp + 16]
    lea rcx, [rsp + 24]
    lea r8, [rsp + 28]
    lea r9, [rsp + 32]
    call lay_png_decode_adam7
    test rax, rax
    js .fail_free
    jmp .png_commit

.png_post_trns:
    ; Standard RFC 2083 RGB tRNS color-key transparency (color_type == 2 + 6-byte tRNS chunk)
    mov rdi, [rsp + 48]
    mov rsi, [rsp + 56]
    mov rdx, [rsp + 16]         ; pixels
    mov ecx, [rsp + 24]         ; w
    mov r8d, [rsp + 28]         ; h
    call lay_png_apply_rgb_trns

.png_commit:
    mov rdi, [rsp + 0]
    mov rsi, [rsp + 8]
    call mem_free_pages

    mov ecx, [rsp + 40]         ; slot_idx
    imul rax, rcx, IMG_SIZE
    lea r8, [r15 + rax]
    mov rax, [rsp + 16]
    mov [r8 + IMG_PIXELS], rax
    mov rax, [rsp + 32]
    mov [r8 + IMG_ALLOC_SIZE], rax
    mov eax, [rsp + 24]
    mov [r8 + IMG_WIDTH], eax
    mov eax, [rsp + 28]
    mov [r8 + IMG_HEIGHT], eax
    mov [r8 + IMG_SRC_PTR], r12
    mov [r8 + IMG_SRC_LEN], r13d
    mov dword [r8 + IMG_VALID], 1
    inc dword [r14 + DOC_IMAGE_COUNT]
    mov eax, ecx
    jmp .ret

.try_gif:
    mov ecx, [rsp + 40]         ; slot_idx
    imul rax, rcx, IMG_SIZE
    lea rdx, [r15 + rax]        ; ImageAsset*
    push rdx
    mov rdi, r9
    mov rsi, r8
    ; rdx = ImageAsset*, ecx = slot_idx
    call gif_decode
    pop r8                      ; ImageAsset*
    push rax
    push r8
    mov rdi, [rsp + 16]
    mov rsi, [rsp + 24]
    call mem_free_pages
    pop r8
    pop rax
    test rax, rax
    js .fail
    mov [r8 + IMG_SRC_PTR], r12
    mov [r8 + IMG_SRC_LEN], r13d
    mov dword [r8 + IMG_VALID], 1
    mov eax, [rsp + 40]
    inc dword [r14 + DOC_IMAGE_COUNT]
    jmp .ret

.fail_free:
    mov rdi, [rsp + 0]
    mov rsi, [rsp + 8]
    call mem_free_pages
.fail:
    mov eax, -1
.ret:
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    ret
.fail_early:
    mov eax, -1
    ret

; ============================================================================
; Internal helper: lay_png_apply_rgb_trns(rdi=png, rsi=len, rdx=pixels, ecx=w, r8d=h)
; Applies RFC 2083 color_type=2 RGB tRNS color-key transparency (6-byte R16,G16,B16).
; Sets BGRA pixel alpha to 0 where (R, G, B) matches the tRNS transparent key!
; ============================================================================
lay_png_apply_rgb_trns:
    cmp rsi, 45
    jb .done
    ; Only applies to 8-bit RGB (IHDR bit_depth=8 at +24, color_type=2 at +25)
    cmp byte [rdi + 24], 8
    jne .done
    cmp byte [rdi + 25], 2
    jne .done
    ; Scan PNG chunks for 'tRNS' of length 6
    mov r9, 8
.scan:
    lea rax, [r9 + 12]
    cmp rax, rsi
    ja .done
    mov r10d, [rdi + r9]
    bswap r10d                  ; chunk_len
    mov r11d, [rdi + r9 + 4]    ; chunk_type
    lea rax, [r9 + 12]
    add rax, r10
    cmp rax, rsi
    ja .done
    cmp r11d, 'tRNS'
    jne .next
    cmp r10d, 6
    jne .done
    ; Transparent RGB (low byte of each u16 BE: R=[+9], G=[+11], B=[+13])
    movzx eax, byte [rdi + r9 + 9]   ; R
    shl eax, 16
    movzx r10d, byte [rdi + r9 + 11] ; G
    shl r10d, 8
    or eax, r10d
    movzx r10d, byte [rdi + r9 + 13] ; B
    or eax, r10d
    or eax, 0xFF000000               ; target opaque BGRA pixel
    imul rcx, r8                     ; total pixels
    xor r9, r9
.px_loop:
    cmp r9, rcx
    jae .done
    cmp [rdx + r9*4], eax
    jne .px_next
    mov dword [rdx + r9*4], 0        ; fully transparent!
.px_next:
    inc r9
    jmp .px_loop
.next:
    add r9, 12
    add r9, r10
    jmp .scan
.done:
    ret

; ============================================================================
; Internal helper: lay_paeth(edi=a, esi=b, edx=c) -> eax
; ============================================================================
lay_paeth:
    mov eax, edi
    add eax, esi
    sub eax, edx                ; p = a + b - c
    mov r8d, eax
    sub r8d, edi
    jns .pa_ok
    neg r8d                     ; pa = |p - a|
.pa_ok:
    mov r9d, eax
    sub r9d, esi
    jns .pb_ok
    neg r9d                     ; pb = |p - b|
.pb_ok:
    mov r10d, eax
    sub r10d, edx
    jns .pc_ok
    neg r10d                    ; pc = |p - c|
.pc_ok:
    cmp r8d, r9d
    jg .chk_bc
    cmp r8d, r10d
    jg .ret_c
    mov eax, edi
    ret
.chk_bc:
    cmp r9d, r10d
    jg .ret_c
    mov eax, esi
    ret
.ret_c:
    mov eax, edx
    ret

; ============================================================================
; Internal helper: lay_png_decode_adam7(rdi=png, rsi=len, rdx=out_px, rcx=out_w,
;                                       r8=out_h, r9=out_alloc) -> rax (0 ok, -1 err)
; Standard RFC 2083 7-pass Adam7 interlaced PNG decoder (8-bit RGB/RGBA/Gray/GrayA).
; ============================================================================
lay_png_decode_adam7:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 168                ; 6 pushes + ret + 168 = 224 (16-byte aligned!)

    ; Locals:
    ; [rsp+0]   = png, [rsp+8] = len
    ; [rsp+16]  = out_px, [rsp+24] = out_w, [rsp+32] = out_h, [rsp+40] = out_alloc
    ; [rsp+48]  = width, [rsp+52] = height, [rsp+56] = color_type, [rsp+60] = bpp
    ; [rsp+64]  = idat_buf, [rsp+72] = idat_len, [rsp+80] = idat_cap
    ; [rsp+88]  = raw_buf, [rsp+96] = raw_cap, [rsp+104] = raw_len
    ; [rsp+112] = out_buf, [rsp+120] = out_cap
    ; [rsp+128] = pass (0..6), [rsp+132] = pw, [rsp+136] = ph
    ; [rsp+140] = stride, [rsp+144] = raw_pos, [rsp+152] = prev_row_ptr
    mov [rsp + 0], rdi
    mov [rsp + 8], rsi
    mov [rsp + 16], rdx
    mov [rsp + 24], rcx
    mov [rsp + 32], r8
    mov [rsp + 40], r9
    mov qword [rsp + 64], 0
    mov qword [rsp + 88], 0
    mov qword [rsp + 112], 0

    cmp rsi, 33
    jb .fail
    cmp dword [rdi], 0x474E5089
    jne .fail
    cmp dword [rdi + 12], 'IHDR'
    jne .fail
    ; Require bit_depth == 8 and interlace == 1
    cmp byte [rdi + 24], 8
    jne .fail
    cmp byte [rdi + 28], 1
    jne .fail
    mov eax, [rdi + 16]
    bswap eax                   ; width
    mov ecx, [rdi + 20]
    bswap ecx                   ; height
    test eax, eax
    jle .fail
    cmp eax, 2048
    ja .fail
    test ecx, ecx
    jle .fail
    cmp ecx, 2048
    ja .fail
    mov [rsp + 48], eax
    mov [rsp + 52], ecx
    movzx edx, byte [rdi + 25]  ; color_type
    mov [rsp + 56], edx
    cmp edx, 6
    je .bpp4
    cmp edx, 2
    je .bpp3
    cmp edx, 4
    je .bpp2
    cmp edx, 0
    je .bpp1
    jmp .fail
.bpp4: mov dword [rsp + 60], 4
    jmp .collect_idat
.bpp3: mov dword [rsp + 60], 3
    jmp .collect_idat
.bpp2: mov dword [rsp + 60], 2
    jmp .collect_idat
.bpp1: mov dword [rsp + 60], 1

.collect_idat:
    ; Allocate idat_buf = page-aligned len
    mov rax, [rsp + 8]
    add rax, 4095
    and rax, ~4095
    mov [rsp + 80], rax
    mov rdi, rax
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rsp + 64], rax
    mov qword [rsp + 72], 0

    mov r12, [rsp + 0]
    mov r13, [rsp + 8]
    mov r14, 8
.cloop:
    lea rax, [r14 + 12]
    cmp rax, r13
    ja .do_inflate
    mov r15d, [r12 + r14]
    bswap r15d                  ; chunk_len
    mov eax, [r12 + r14 + 4]    ; chunk_type
    lea rcx, [r14 + 12]
    add rcx, r15
    cmp rcx, r13
    ja .do_inflate
    cmp eax, 'IDAT'
    jne .cnext
    mov rax, [rsp + 72]
    lea rcx, [rax + r15]
    cmp rcx, [rsp + 80]
    ja .fail
    mov rdi, [rsp + 64]
    add rdi, rax
    lea rsi, [r12 + r14 + 8]
    mov rdx, r15
    call mem_copy
    add [rsp + 72], r15
.cnext:
    add r14, 12
    add r14, r15
    jmp .cloop

.do_inflate:
    cmp qword [rsp + 72], 2
    jb .fail
    ; Allocate raw_buf (upper bound: (w*bpp + 8) * (h + 16))
    mov eax, [rsp + 48]
    imul eax, [rsp + 60]
    add eax, 8
    mov ecx, [rsp + 52]
    add ecx, 16
    imul rax, rcx
    add rax, 4095
    and rax, ~4095
    mov [rsp + 96], rax
    mov rdi, rax
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rsp + 88], rax

    mov rdi, [rsp + 64]
    mov rsi, [rsp + 72]
    mov rdx, [rsp + 88]
    mov rcx, [rsp + 96]
    lea r8, [rsp + 104]         ; &raw_len
    call inflate_zlib
    test rax, rax
    js .fail

    ; Allocate output BGRA buffer
    mov eax, [rsp + 48]
    mov ecx, [rsp + 52]
    imul rax, rcx
    shl rax, 2
    add rax, 4095
    and rax, ~4095
    mov [rsp + 120], rax
    mov rdi, rax
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rsp + 112], rax

    ; 7-pass Adam7 unfilter + scatter
    mov qword [rsp + 144], 0    ; raw_pos = 0
    mov dword [rsp + 128], 0    ; pass = 0

.pass_loop:
    mov eax, [rsp + 128]
    cmp eax, 7
    jae .success
    lea r8, [rel adam7_x0]
    mov ecx, [r8 + rax*4]       ; x0
    lea r8, [rel adam7_dx]
    mov edx, [r8 + rax*4]       ; dx
    mov esi, [rsp + 48]         ; w
    sub esi, ecx
    jle .next_pass
    lea esi, [esi + edx - 1]
    push rax
    mov eax, esi
    xor edx, edx
    lea r8, [rel adam7_dx]
    mov r9d, [rsp]
    div dword [r8 + r9*4]
    mov [rsp + 132 + 8], eax    ; pw
    pop rax
    cmp dword [rsp + 132], 0
    jle .next_pass

    lea r8, [rel adam7_y0]
    mov ecx, [r8 + rax*4]       ; y0
    lea r8, [rel adam7_dy]
    mov edx, [r8 + rax*4]       ; dy
    mov esi, [rsp + 52]         ; h
    sub esi, ecx
    jle .next_pass
    lea esi, [esi + edx - 1]
    push rax
    mov eax, esi
    xor edx, edx
    lea r8, [rel adam7_dy]
    mov r9d, [rsp]
    div dword [r8 + r9*4]
    mov [rsp + 136 + 8], eax    ; ph
    pop rax
    cmp dword [rsp + 136], 0
    jle .next_pass

    mov eax, [rsp + 132]        ; pw
    imul eax, [rsp + 60]        ; * bpp
    mov [rsp + 140], eax        ; stride
    mov qword [rsp + 152], 0    ; prev_row = NULL

    xor r12d, r12d              ; py = 0..ph-1
.row_loop:
    cmp r12d, [rsp + 136]
    jge .next_pass
    mov r13, [rsp + 144]        ; raw_pos
    mov eax, [rsp + 140]        ; stride
    lea rcx, [r13 + rax + 1]
    cmp rcx, [rsp + 104]
    ja .fail
    mov r14, [rsp + 88]
    add r14, r13                ; &raw_buf[raw_pos]
    movzx r15d, byte [r14]      ; filter_type (0..4)
    inc r14                     ; cur_row bytes (in-place unfilter!)
    mov [rsp + 144], rcx        ; advance raw_pos

    ; Unfilter cur_row[0..stride-1] in place!
    xor ebx, ebx                ; i = 0
    mov r11d, [rsp + 60]        ; bpp
.uf_loop:
    cmp ebx, [rsp + 140]
    jge .scatter_row
    movzx eax, byte [r14 + rbx]
    test r15d, r15d
    jz .uf_next
    ; a = (i >= bpp) ? cur[i-bpp] : 0
    xor edi, edi
    cmp ebx, r11d
    jl .uf_b
    mov ecx, ebx
    sub ecx, r11d
    movzx edi, byte [r14 + rcx]
.uf_b:
    ; b = prev_row ? prev[i] : 0
    xor esi, esi
    mov rdx, [rsp + 152]
    test rdx, rdx
    jz .uf_c
    movzx esi, byte [rdx + rbx]
.uf_c:
    ; c = (prev_row && i >= bpp) ? prev[i-bpp] : 0
    xor edx, edx
    cmp qword [rsp + 152], 0
    je .uf_apply
    cmp ebx, r11d
    jl .uf_apply
    mov rcx, [rsp + 152]
    mov r8d, ebx
    sub r8d, r11d
    movzx edx, byte [rcx + r8]
.uf_apply:
    cmp r15d, 1
    je .uf_sub
    cmp r15d, 2
    je .uf_up
    cmp r15d, 3
    je .uf_avg
    ; Paeth (4)
    push rax
    call lay_paeth
    pop rcx
    add al, cl
    mov [r14 + rbx], al
    jmp .uf_next
.uf_sub:
    add al, dil
    mov [r14 + rbx], al
    jmp .uf_next
.uf_up:
    add al, sil
    mov [r14 + rbx], al
    jmp .uf_next
.uf_avg:
    add edi, esi
    shr edi, 1
    add al, dil
    mov [r14 + rbx], al
.uf_next:
    inc ebx
    jmp .uf_loop

.scatter_row:
    ; Destination y = y0[pass] + py * dy[pass]
    mov edx, [rsp + 48]
    mov eax, [rsp + 128]
    lea r8, [rel adam7_dy]
    mov ecx, [r8 + rax*4]
    imul ecx, r12d
    lea r8, [rel adam7_y0]
    add ecx, [r8 + rax*4]
    imul rcx, rdx
    shl rcx, 2
    add rcx, [rsp + 112]        ; dst_row = out_buf + dst_y * w * 4

    mov eax, [rsp + 128]
    lea r8, [rel adam7_x0]
    mov r9d, [r8 + rax*4]       ; dst_x = x0[pass]
    lea r8, [rel adam7_dx]
    mov r10d, [r8 + rax*4]      ; step_x = dx[pass]
    mov r11d, [rsp + 60]        ; bpp
    xor ebx, ebx                ; px = 0..pw-1
    mov rsi, r14                ; src pixel ptr
.sc_loop:
    cmp ebx, [rsp + 132]
    jge .row_done
    mov eax, [rsp + 56]         ; color_type
    cmp eax, 6
    je .sc_rgba
    cmp eax, 2
    je .sc_rgb
    cmp eax, 4
    je .sc_ga
    ; Gray (0)
    movzx edx, byte [rsi]
    mov eax, edx
    shl eax, 16
    mov r8d, edx
    shl r8d, 8
    or eax, r8d
    or eax, edx
    or eax, 0xFF000000
    jmp .sc_put
.sc_ga:
    movzx edx, byte [rsi]
    movzx r8d, byte [rsi + 1]
    shl r8d, 24
    mov eax, edx
    shl eax, 16
    or eax, r8d
    mov r8d, edx
    shl r8d, 8
    or eax, r8d
    or eax, edx
    jmp .sc_put
.sc_rgb:
    movzx eax, byte [rsi]       ; R
    shl eax, 16
    movzx edx, byte [rsi + 1]   ; G
    shl edx, 8
    or eax, edx
    movzx edx, byte [rsi + 2]   ; B
    or eax, edx
    or eax, 0xFF000000
    jmp .sc_put
.sc_rgba:
    movzx eax, byte [rsi]       ; R
    shl eax, 16
    movzx edx, byte [rsi + 1]   ; G
    shl edx, 8
    or eax, edx
    movzx edx, byte [rsi + 2]   ; B
    or eax, edx
    movzx edx, byte [rsi + 3]   ; A
    shl edx, 24
    or eax, edx
.sc_put:
    movsxd rdx, r9d
    mov [rcx + rdx*4], eax
    add r9d, r10d
    add rsi, r11
    inc ebx
    jmp .sc_loop

.row_done:
    mov [rsp + 152], r14        ; prev_row = cur_row
    inc r12d
    jmp .row_loop

.next_pass:
    inc dword [rsp + 128]
    jmp .pass_loop

.success:
    ; Free scratch idat + raw buffers, return out_buf
    mov rdi, [rsp + 64]
    mov rsi, [rsp + 80]
    call mem_free_pages
    mov rdi, [rsp + 88]
    mov rsi, [rsp + 96]
    call mem_free_pages
    mov rdx, [rsp + 16]
    mov rax, [rsp + 112]
    mov [rdx], rax
    mov rcx, [rsp + 24]
    mov eax, [rsp + 48]
    mov [rcx], eax
    mov r8, [rsp + 32]
    mov eax, [rsp + 52]
    mov [r8], eax
    mov r9, [rsp + 40]
    mov rax, [rsp + 120]
    mov [r9], rax
    xor eax, eax
    jmp .ret

.fail:
    mov rdi, [rsp + 64]
    test rdi, rdi
    jz .f1
    mov rsi, [rsp + 80]
    call mem_free_pages
.f1:
    mov rdi, [rsp + 88]
    test rdi, rdi
    jz .f2
    mov rsi, [rsp + 96]
    call mem_free_pages
.f2:
    mov rdi, [rsp + 112]
    test rdi, rdi
    jz .f3
    mov rsi, [rsp + 120]
    call mem_free_pages
.f3:
    mov rax, -1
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
; Internal helper: lay_img_box(r13=img node, r10=CssExt* or 0) -> fills g_imgbox (dwords):
;   0 ox = margin-left + padding-left + border-left     1 oy = same for the top
;   2 wx = margins + padding + borders, width            3 hx = same, height
;   4 pbw = padding + border width                       5 pbh = padding + border height
;   6 ml = margin-left                                   7 mt = margin-top
; An <img> box has margin, padding and border like any other box. Negative margins count as 0.
; Clobbers eax ecx edx esi edi r10 r11.
; ============================================================================
%macro IMG_POS 2
    mov ecx, %2
    test ecx, ecx
    cmovs ecx, r11d
    add %1, ecx
%endmacro
lay_img_box:
    xor eax, eax                ; left  = pl + bl
    xor edx, edx                ; top   = pt + bt
    xor esi, esi                ; right = pr + br
    xor edi, edi                ; bottom
    xor r11d, r11d              ; zero for the clamp
    IMG_POS eax, [r13 + NODE_STYLE_P_LEFT]
    IMG_POS edx, [r13 + NODE_STYLE_P_TOP]
    IMG_POS esi, [r13 + NODE_STYLE_P_RIGHT]
    IMG_POS edi, [r13 + NODE_STYLE_P_BOT]
    test r10, r10
    jz .no_bdr
    IMG_POS eax, [r10 + CE_BL_W]
    IMG_POS edx, [r10 + CE_BT_W]
    IMG_POS esi, [r10 + CE_BR_W]
    IMG_POS edi, [r10 + CE_BB_W]
.no_bdr:
    lea r10d, [eax + esi]
    mov [rel g_imgbox + 16], r10d
    lea r10d, [edx + edi]
    mov [rel g_imgbox + 20], r10d
    xor r11d, r11d
    IMG_POS eax, [r13 + NODE_STYLE_M_LEFT]
    mov ecx, eax
    IMG_POS esi, [r13 + NODE_STYLE_M_RIGHT]
    IMG_POS edx, [r13 + NODE_STYLE_M_TOP]
    mov r10d, edx
    IMG_POS edi, [r13 + NODE_STYLE_M_BOT]
    add esi, eax
    add edi, edx
    ; ml = ox - (pl + bl) is not kept apart, so rebuild it from the margin field
    mov [rel g_imgbox + 0], eax
    mov [rel g_imgbox + 4], edx
    mov [rel g_imgbox + 8], esi
    mov [rel g_imgbox + 12], edi
    mov ecx, [r13 + NODE_STYLE_M_LEFT]
    test ecx, ecx
    cmovs ecx, r11d
    mov [rel g_imgbox + 24], ecx
    mov ecx, [r13 + NODE_STYLE_M_TOP]
    test ecx, ecx
    cmovs ecx, r11d
    mov [rel g_imgbox + 28], ecx
    ret

; ============================================================================
; Internal helper: lay_resolve_width(rdi=ext_ptr, esi=avail_w) -> eax = px (0 if auto)
; Resolves CSS width (px or negative pct*100), clamped by min-width & max-width.
; ============================================================================
lay_resolve_width:
    test rdi, rdi
    jz .auto
    mov eax, [rdi + CE_WIDTH]
    test eax, eax
    jz .chk_minmax_auto
    jns .have_w
    ; Negative: -(pct * 100) relative to avail_w
    neg eax
    imul rax, rsi
    add rax, 5000
    xor edx, edx
    mov rcx, 10000
    div rcx
.have_w:
    ; Clamp by max-width then min-width (min-width wins per CSS2.1 10.4)
    mov ecx, [rdi + CE_MAX_W]
    test ecx, ecx
    jle .chk_min
    cmp eax, ecx
    jle .chk_min
    mov eax, ecx
.chk_min:
    mov ecx, [rdi + CE_MIN_W]
    test ecx, ecx
    jle .ret
    cmp eax, ecx
    jge .ret
    mov eax, ecx
.ret:
    ret
.chk_minmax_auto:
    ; Even if width is auto, honor max-width if smaller than avail_w
    mov ecx, [rdi + CE_MAX_W]
    test ecx, ecx
    jle .auto
    cmp ecx, esi
    jge .auto
    mov eax, ecx
    jmp .chk_min
.auto:
    xor eax, eax
    ret

; ============================================================================
; Internal helper: lay_emit_pseudo_box(rbx=ctx, rdi=pbox_ptr, esi=node_idx)
; Emits a CSS2.1 block ::before / ::after box with per-side border geometry
; (top/bottom/left/right borders + optional bg) at (left_x, cur_y), advancing cur_y.
; pbox_ptr layout: +0=bt_w, +4=br_w, +8=bb_w, +12=bl_w, +16=bt_c, +20=br_c,
;                  +24=bb_c, +28=bl_c, +32=bg_col, +36=h
; ============================================================================
lay_emit_pseudo_box:
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24                 ; [rsp+0]=x0, [rsp+4]=y0, [rsp+8]=w, [rsp+12]=h, [rsp+16]=node_idx
    mov r12, rdi
    mov [rsp + 16], esi

    mov eax, [rbx + LCTX_LEFT_X]
    mov [rsp + 0], eax
    mov ecx, [rbx + LCTX_RIGHT_X]
    sub ecx, eax
    mov [rsp + 8], ecx          ; total_w
    mov edx, [rbx + LCTX_CUR_Y]
    mov [rsp + 4], edx          ; y0

    ; total_h = bt_w + bb_w + h
    mov r13d, [r12 + 0]         ; bt_w
    add r13d, [r12 + 8]         ; + bb_w
    add r13d, [r12 + 36]        ; + h
    mov [rsp + 12], r13d
    test r13d, r13d
    jle .done

    ; Optional background fill
    mov eax, [r12 + 32]
    test eax, 0xFF000000
    jz .pb_top
    call lay_alloc_item
    test rax, rax
    jz .pb_top
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov ecx, [rsp + 0]
    mov [rax + LITEM_X], ecx
    mov ecx, [rsp + 4]
    mov [rax + LITEM_Y], ecx
    mov ecx, [rsp + 8]
    mov [rax + LITEM_W], ecx
    mov ecx, [rsp + 12]
    mov [rax + LITEM_H], ecx
    mov ecx, [r12 + 32]
    mov [rax + LITEM_BG], ecx
    mov ecx, [rsp + 16]
    mov [rax + LITEM_NODE_IDX], ecx

.pb_top:
    ; CSS2.1 mitered triangle borders when height == 0 and left/right borders meet top/bottom!
    cmp dword [r12 + 36], 0
    jne .pb_rect_mode
    mov eax, [r12 + 0]
    or eax, [r12 + 8]
    jz .pb_rect_mode
    mov eax, [r12 + 12]
    or eax, [r12 + 4]
    jz .pb_rect_mode
    ; Draw 1px scanline strips with 45-degree CSS2.1 border miter!
    ; [rsp+0]=x0, [rsp+4]=y0, [rsp+8]=total_w, [rsp+12]=total_h, [rsp+16]=node_idx
    xor r14d, r14d              ; dy = 0 .. total_h - 1
.miter_row:
    cmp r14d, [rsp + 12]
    jge .pb_adv
    ; Compute inset = (bt_w > 0 ? dy : total_h - 1 - dy), clamped to [0 .. bl_w]
    mov r15d, r14d
    cmp dword [r12 + 0], 0
    jg .m_got_in
    mov r15d, [rsp + 12]
    dec r15d
    sub r15d, r14d
.m_got_in:
    ; Full row in left/right border color (yellow), then center mitered span in top/bottom color!
    mov ecx, [r12 + 28]         ; bl_col
    test ecx, 0xFF000000
    jz .m_mid
    push rcx
    call lay_alloc_item
    pop rcx
    test rax, rax
    jz .m_mid
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov edx, [rsp + 0]
    mov [rax + LITEM_X], edx
    mov edx, [rsp + 4]
    add edx, r14d
    mov [rax + LITEM_Y], edx
    mov edx, [rsp + 8]
    mov [rax + LITEM_W], edx
    mov dword [rax + LITEM_H], 1
    mov [rax + LITEM_BG], ecx
    mov edx, [rsp + 16]
    mov [rax + LITEM_NODE_IDX], edx
.m_mid:
    ; Center span: x = x0 + inset, w = total_w - 2*inset, col = (bt_w > 0 ? bt_col : bb_col)
    mov ecx, [r12 + 16]         ; bt_col
    cmp dword [r12 + 0], 0
    jg .m_col_ok
    mov ecx, [r12 + 24]         ; bb_col
.m_col_ok:
    test ecx, 0xFF000000
    jz .m_next
    mov edx, [rsp + 8]
    sub edx, r15d
    sub edx, r15d               ; mid_w
    test edx, edx
    jle .m_next
    push rcx
    push rdx
    call lay_alloc_item
    pop rdx
    pop rcx
    test rax, rax
    jz .m_next
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov esi, [rsp + 0]
    add esi, r15d
    mov [rax + LITEM_X], esi
    mov esi, [rsp + 4]
    add esi, r14d
    mov [rax + LITEM_Y], esi
    mov [rax + LITEM_W], edx
    mov dword [rax + LITEM_H], 1
    mov [rax + LITEM_BG], ecx
    mov esi, [rsp + 16]
    mov [rax + LITEM_NODE_IDX], esi
.m_next:
    inc r14d
    jmp .miter_row

.pb_rect_mode:
    ; Top border (if bt_w > 0 && opaque)
    mov r14d, [r12 + 0]
    test r14d, r14d
    jle .pb_bot
    mov r15d, [r12 + 16]
    test r15d, 0xFF000000
    jz .pb_bot
    call lay_alloc_item
    test rax, rax
    jz .pb_bot
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov ecx, [rsp + 0]
    mov [rax + LITEM_X], ecx
    mov ecx, [rsp + 4]
    mov [rax + LITEM_Y], ecx
    mov ecx, [rsp + 8]
    mov [rax + LITEM_W], ecx
    mov [rax + LITEM_H], r14d
    mov [rax + LITEM_BG], r15d
    mov ecx, [rsp + 16]
    mov [rax + LITEM_NODE_IDX], ecx

.pb_bot:
    ; Bottom border (if bb_w > 0 && opaque)
    mov r14d, [r12 + 8]
    test r14d, r14d
    jle .pb_left
    mov r15d, [r12 + 24]
    test r15d, 0xFF000000
    jz .pb_left
    call lay_alloc_item
    test rax, rax
    jz .pb_left
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov ecx, [rsp + 0]
    mov [rax + LITEM_X], ecx
    mov ecx, [rsp + 4]
    add ecx, [rsp + 12]
    sub ecx, r14d
    mov [rax + LITEM_Y], ecx
    mov ecx, [rsp + 8]
    mov [rax + LITEM_W], ecx
    mov [rax + LITEM_H], r14d
    mov [rax + LITEM_BG], r15d
    mov ecx, [rsp + 16]
    mov [rax + LITEM_NODE_IDX], ecx

.pb_left:
    ; Left border (if bl_w > 0 && opaque)
    ; For CSS2.1 mitered borders when height==0 and both left & top/bottom meet,
    ; draw side border over half of width so center top/bottom border triangle stays visible!
    mov r14d, [r12 + 12]        ; bl_w
    test r14d, r14d
    jle .pb_right
    mov r15d, [r12 + 28]
    test r15d, 0xFF000000
    jz .pb_right
    ; If top or bottom border is also non-zero and box height==0, trim width to bl_w/2 for clean CSS triangle look
    cmp dword [r12 + 36], 0
    jne .pbl_emit
    mov eax, [r12 + 0]
    or eax, [r12 + 8]
    jz .pbl_emit
    shr r14d, 1
    test r14d, r14d
    jnz .pbl_emit
    mov r14d, 1
.pbl_emit:
    call lay_alloc_item
    test rax, rax
    jz .pb_right
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov ecx, [rsp + 0]
    mov [rax + LITEM_X], ecx
    mov ecx, [rsp + 4]
    mov [rax + LITEM_Y], ecx
    mov [rax + LITEM_W], r14d
    mov ecx, [rsp + 12]
    mov [rax + LITEM_H], ecx
    mov [rax + LITEM_BG], r15d
    mov ecx, [rsp + 16]
    mov [rax + LITEM_NODE_IDX], ecx

.pb_right:
    mov r14d, [r12 + 4]         ; br_w
    test r14d, r14d
    jle .pb_adv
    mov r15d, [r12 + 20]
    test r15d, 0xFF000000
    jz .pb_adv
    cmp dword [r12 + 36], 0
    jne .pbr_emit
    mov eax, [r12 + 0]
    or eax, [r12 + 8]
    jz .pbr_emit
    shr r14d, 1
    test r14d, r14d
    jnz .pbr_emit
    mov r14d, 1
.pbr_emit:
    call lay_alloc_item
    test rax, rax
    jz .pb_adv
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov ecx, [rsp + 0]
    add ecx, [rsp + 8]
    sub ecx, r14d
    mov [rax + LITEM_X], ecx
    mov ecx, [rsp + 4]
    mov [rax + LITEM_Y], ecx
    mov [rax + LITEM_W], r14d
    mov ecx, [rsp + 12]
    mov [rax + LITEM_H], ecx
    mov [rax + LITEM_BG], r15d
    mov ecx, [rsp + 16]
    mov [rax + LITEM_NODE_IDX], ecx

.pb_adv:
    mov eax, [rsp + 12]
    add [rbx + LCTX_CUR_Y], eax

.done:
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    ret

; ============================================================================
; Internal helper: lay_clip_items(rbx=ctx, edi=istart, esi=iend, edx=cx0, ecx=cy0, r8d=cx1, r9d=cy1)
; General CSS overflow:hidden clipping over LayoutItems [istart..iend).
; Discards completely out-of-bounds items, clamps rectangles, and tags partial
; images/text with LFLAG_CLIPPED + LITEM_CLIP_Y0/Y1 for pixel-accurate painting.
; ============================================================================
lay_clip_items:
    push r12
    push r13
    mov r10, [rbx + LCTX_LAY]
    mov r11, [r10 + LAY_ITEMS_PTR]
.loop:
    cmp edi, esi
    jge .done
    movsxd rax, edi
    shl rax, 6
    lea r12, [r11 + rax]        ; LayoutItem*
    mov eax, [r12 + LITEM_KIND]
    test eax, eax
    jz .next
    cmp eax, LKIND_CLIP_PUSH
    je .next
    cmp eax, LKIND_CLIP_POP
    je .next

    ; Check if completely outside [cx0..cx1) x [cy0..cy1)
    mov r13d, [r12 + LITEM_X]
    cmp r13d, r8d
    jge .discard
    add r13d, [r12 + LITEM_W]
    cmp r13d, edx
    jle .discard
    mov r13d, [r12 + LITEM_Y]
    cmp r13d, r9d
    jge .discard
    add r13d, [r12 + LITEM_H]
    cmp r13d, ecx
    jle .discard

    ; For solid rectangles / bg images, clamp bounds directly!
    cmp eax, LKIND_RECT
    je .clamp_rect
    cmp eax, LKIND_BG_IMAGE
    je .clamp_rect
    ; For text / images / outlines, attach vertical clip bounds
    or dword [r12 + LITEM_FLAGS], LFLAG_CLIPPED
    mov [r12 + LITEM_CLIP_Y0], ecx
    mov [r12 + LITEM_CLIP_Y1], r9d
    jmp .next

.clamp_rect:
    ; Clamp X to [edx..r8d]
    mov r13d, [r12 + LITEM_X]
    mov eax, r13d
    add eax, [r12 + LITEM_W]
    cmp r13d, edx
    jge .cx0_ok
    mov r13d, edx
.cx0_ok:
    cmp eax, r8d
    jle .cx1_ok
    mov eax, r8d
.cx1_ok:
    sub eax, r13d
    jle .discard
    mov [r12 + LITEM_X], r13d
    mov [r12 + LITEM_W], eax
    ; Clamp Y to [ecx..r9d]
    mov r13d, [r12 + LITEM_Y]
    mov eax, r13d
    add eax, [r12 + LITEM_H]
    cmp r13d, ecx
    jge .cy0_ok
    mov r13d, ecx
.cy0_ok:
    cmp eax, r9d
    jle .cy1_ok
    mov eax, r9d
.cy1_ok:
    sub eax, r13d
    jle .discard
    mov [r12 + LITEM_Y], r13d
    mov [r12 + LITEM_H], eax
    jmp .next

.discard:
    mov dword [r12 + LITEM_KIND], 0
.next:
    inc edi
    jmp .loop
.done:
    pop r13
    pop r12
    ret

; ============================================================================
; Internal helper: lay_layout_css_table(rbx=ctx, rdi=node_ptr) -> eax = total_table_w
; General CSS2.1 display:table / table-row / table-cell horizontal layout!
; Works for ANY tag (e.g. <ul><li> with display:table / table-cell in Acid2!).
; Stretches all cells in a row to the row's maximum height.
; ============================================================================
lay_layout_css_table:
    push rbp
    mov rbp, rsp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 320                ; [rsp+0..127]=cell_nodes[32], [rsp+128..255]=cell_istarts[32],
                                ; [rsp+256]=row_y, [rsp+260]=cur_cell_x, [rsp+264]=row_max_h,
                                ; [rsp+268]=saved_lx, [rsp+272]=saved_rx, [rsp+276]=saved_list_type,
                                ; [rsp+280]=cell_cnt, [rsp+284]=i, [rsp+288]=total_w
    mov r12, rdi                ; table/row node_ptr
    mov eax, [rbx + LCTX_LEFT_X]
    mov [rsp + 268], eax
    mov [rsp + 260], eax        ; cur_cell_x
    mov eax, [rbx + LCTX_RIGHT_X]
    mov [rsp + 272], eax
    mov eax, [rbx + LCTX_CUR_Y]
    mov [rsp + 256], eax        ; row_y
    mov eax, [rbx + LCTX_LIST_TYPE]
    mov [rsp + 276], eax
    mov dword [rbx + LCTX_LIST_TYPE], 0  ; suppress list bullets inside display:table!
    mov dword [rsp + 264], 0    ; row_max_h = 0
    mov dword [rsp + 280], 0    ; cell_cnt = 0

    ; Collect direct element children (up to 32)
    mov r13d, [r12 + NODE_FIRST_CHILD]
.collect:
    test r13d, r13d
    js .layout_cells
    movsxd rax, r13d
    shl rax, 7
    add rax, [rbx + LCTX_NODES]
    cmp dword [rax + NODE_TYPE], NODE_ELEMENT
    jne .col_next
    cmp byte [rax + NODE_STYLE_DISPLAY], DISPLAY_NONE
    je .col_next
    mov ecx, [rsp + 280]
    cmp ecx, 32
    jae .layout_cells
    mov [rsp + rcx*4], r13d
    inc ecx
    mov [rsp + 280], ecx
.col_next:
    movsxd rax, r13d
    shl rax, 7
    add rax, [rbx + LCTX_NODES]
    mov r13d, [rax + NODE_NEXT_SIBLING]
    jmp .collect

.layout_cells:
    mov r14d, [rsp + 280]       ; cell_cnt
    test r14d, r14d
    jz .done
    mov dword [rsp + 284], 0    ; i = 0
.cloop:
    mov r15d, [rsp + 284]
    cmp r15d, r14d
    jge .stretch_cells
    mov r13d, [rsp + r15*4]     ; child node_idx

    ; Check if child is DISPLAY_TABLE_ROW -> recurse cleanly!
    movsxd rax, r13d
    shl rax, 7
    add rax, [rbx + LCTX_NODES]
    cmp byte [rax + NODE_STYLE_DISPLAY], DISPLAY_TABLE_ROW
    jne .is_cell
    mov eax, [rsp + 268]
    mov [rbx + LCTX_LEFT_X], eax
    mov eax, [rsp + 272]
    mov [rbx + LCTX_RIGHT_X], eax
    mov eax, [rsp + 256]
    mov [rbx + LCTX_CUR_Y], eax
    mov rdi, rax
    movsxd rax, r13d
    shl rax, 7
    add rax, [rbx + LCTX_NODES]
    mov rdi, rax
    call lay_layout_css_table
    mov eax, [rbx + LCTX_CUR_Y]
    mov [rsp + 256], eax
    inc dword [rsp + 284]
    jmp .cloop

.is_cell:
    ; Determine cell width from CssExt (or equal split of remaining width)
    mov edi, r13d
    call css_get_ext
    mov edx, [rsp + 272]
    sub edx, [rsp + 268]        ; total avail
    mov r8d, edx
    mov ecx, r14d
    mov eax, edx
    xor edx, edx
    div ecx                     ; default_w = avail / cell_cnt
    mov ecx, eax
    test rax, rax
    jnz .cw_chk_ext
    mov ecx, 16
.cw_chk_ext:
    push rcx
    mov rdi, rax                ; wait: rax was overwritten by div! Re-fetch ext
    pop rcx
    push rcx
    mov edi, r13d
    call css_get_ext
    pop rcx
    test rax, rax
    jz .cw_ready
    mov r9d, [rax + CE_WIDTH]
    test r9d, r9d
    jle .cw_ready
    ; Add cell horizontal padding & borders
    movsxd rdx, r13d
    shl rdx, 7
    add rdx, [rbx + LCTX_NODES]
    add r9d, [rdx + NODE_STYLE_P_LEFT]
    add r9d, [rdx + NODE_STYLE_P_RIGHT]
    add r9d, [rax + CE_BL_W]
    add r9d, [rax + CE_BR_W]
    mov ecx, r9d
.cw_ready:
    ; Set cell box horizontal bounds [cur_cell_x .. cur_cell_x + cw] at row_y
    mov eax, [rsp + 260]        ; cur_cell_x
    mov [rbx + LCTX_LEFT_X], eax
    mov [rbx + LCTX_CUR_X], eax
    mov [rbx + LCTX_LINE_MAX_X], eax
    lea edx, [eax + ecx]
    mov [rbx + LCTX_RIGHT_X], edx
    mov [rsp + 260], edx        ; advance cur_cell_x for next cell
    mov eax, [rsp + 256]        ; row_y
    mov [rbx + LCTX_CUR_Y], eax
    mov dword [rbx + LCTX_LINE_H], 0

    mov rax, [rbx + LCTX_LAY]
    mov edx, [rax + LAY_ITEM_COUNT]
    mov [rsp + 128 + r15*4], edx ; cell_istart[i]
    mov [rbx + LCTX_LINE_START_I], edx
    mov edx, [rax + LAY_HIT_COUNT]
    mov [rbx + LCTX_LINE_START_H], edx

    ; Lay out cell node
    mov edi, r13d
    call lay_walk_node
    xor edi, edi
    call lay_flush_line

    ; Track max row height
    mov eax, [rbx + LCTX_CUR_Y]
    sub eax, [rsp + 256]
    cmp eax, [rsp + 264]
    jle .cnext
    mov [rsp + 264], eax
.cnext:
    inc dword [rsp + 284]
    jmp .cloop

.stretch_cells:
    ; Stretch every cell's background LKIND_RECT at row_y to row_max_h (CSS2.1 table-cell height!)
    mov r8d, [rsp + 264]        ; row_max_h
    test r8d, r8d
    jle .finish_row
    mov r9, [rbx + LCTX_LAY]
    mov r10, [r9 + LAY_ITEMS_PTR]
    mov r11d, [r9 + LAY_ITEM_COUNT]
    mov r12d, [rsp + 256]       ; row_y
    mov ecx, [rsp + 128]        ; first cell istart
.str_loop:
    cmp ecx, r11d
    jge .finish_row
    movsxd rax, ecx
    shl rax, 6
    cmp dword [r10 + rax + LITEM_KIND], LKIND_RECT
    jne .str_next
    cmp [r10 + rax + LITEM_Y], r12d
    jne .str_next
    cmp [r10 + rax + LITEM_H], r8d
    jge .str_next
    mov [r10 + rax + LITEM_H], r8d
.str_next:
    inc ecx
    jmp .str_loop

.finish_row:
    mov eax, [rsp + 256]
    add eax, [rsp + 264]
    mov [rbx + LCTX_CUR_Y], eax

.done:
    ; Return total horizontal table width = cur_cell_x - saved_lx
    mov eax, [rsp + 260]
    sub eax, [rsp + 268]
    mov ecx, [rsp + 268]
    mov [rbx + LCTX_LEFT_X], ecx
    mov [rbx + LCTX_CUR_X], ecx
    mov [rbx + LCTX_LINE_MAX_X], ecx
    mov ecx, [rsp + 272]
    mov [rbx + LCTX_RIGHT_X], ecx
    mov ecx, [rsp + 276]
    mov [rbx + LCTX_LIST_TYPE], ecx
    add rsp, 320
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    ret

; ============================================================================
; Internal helper: lay_collapse_margin(rbx=ctx, edi=margin_px)
; General CSS2.1 §8.3.1 vertical margin collapsing (positive + negative).
; Maintains invariant that (LCTX_MC_POS + LCTX_MC_NEG) is already reflected in LCTX_CUR_Y.
; ============================================================================
lay_collapse_margin:
    mov eax, [rbx + LCTX_MC_POS]
    mov ecx, [rbx + LCTX_MC_NEG]
    lea edx, [eax + ecx]        ; old_delta
    test edi, edi
    jz .done
    js .is_neg
    cmp edi, eax
    jle .done
    mov eax, edi
    mov [rbx + LCTX_MC_POS], eax
    jmp .apply
.is_neg:
    cmp edi, ecx
    jge .done
    mov ecx, edi
    mov [rbx + LCTX_MC_NEG], ecx
.apply:
    add eax, ecx                ; new_delta
    sub eax, edx                ; delta_diff
    add [rbx + LCTX_CUR_Y], eax
.done:
    ret

; ============================================================================
; Internal helper: lay_apply_mtop_and_clear(rbx=ctx, r13=node, edi=m_top, esi=is_out_of_flow)
; Applies top margin with CSS2.1 §8.3.1 collapsing and §9.5.2 clear:both clearance.
; ============================================================================
lay_apply_mtop_and_clear:
    test esi, esi
    jnz .out_of_flow
    push rdi
    call lay_collapse_margin
    pop rdi
    test dword [r13 + NODE_FLAGS], NFLAG_CLEAR_BOTH
    jz .done
    ; CSS2.1 §9.5.2: place border-top at max(hypothetical_y, max_float_bottom)
    mov eax, [rel g_flt_left_end_y]
    cmp eax, [rel g_flt_right_end_y]
    jge .clr_have
    mov eax, [rel g_flt_right_end_y]
.clr_have:
    mov dword [rel g_flt_left_w], 0
    mov dword [rel g_flt_left_end_y], 0
    mov dword [rel g_flt_right_w], 0
    mov dword [rel g_flt_right_end_y], 0
    cmp [rbx + LCTX_CUR_Y], eax
    jge .done
    mov [rbx + LCTX_CUR_Y], eax
    ; Clearance absorbed m_top: first child's m_top collapses against this element's m_top
    mov dword [rbx + LCTX_MC_POS], 0
    mov dword [rbx + LCTX_MC_NEG], 0
    test edi, edi
    jz .done
    js .clr_neg
    mov [rbx + LCTX_MC_POS], edi
    ret
.clr_neg:
    mov [rbx + LCTX_MC_NEG], edi
    ret
.out_of_flow:
    add [rbx + LCTX_CUR_Y], edi
    mov dword [rbx + LCTX_MC_POS], 0
    mov dword [rbx + LCTX_MC_NEG], 0
.done:
    ret

; ============================================================================
; Internal recursive DOM walker: lay_walk_node(rbx=ctx, edi=node_idx)
; ============================================================================
lay_walk_node:
    test edi, edi
    js .ret_early
    mov rax, [rbx + LCTX_DOC]
    cmp edi, [rax + DOC_NODE_COUNT]
    jge .ret_early
    cmp dword [rbx + LCTX_DEPTH], 64
    jge .ret_early

    push rbp
    mov rbp, rsp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 368                ; saved ctx state (48B) + locals + CSS2.1/BFC/STF/Phase7 tracking

    ; Saved inheritable context at [rsp..rsp+47]
    ; Locals at [rsp+48..rsp+351]:
    ;   [rsp+316] = clip_push_idx (i32, -1 if none)
    ;   [rsp+320] = box_total_h (i32)
    ;   [rsp+324] = container_mode (i32: 0=normal, 1=flex, 2=grid)
    ;   [rsp+328] = saved_tstyle (i32)
    ;   [rsp+332] = is_details_closed (i32)
    ;   [rsp+336] = is_unstyled_text_btn (i32)
    inc dword [rbx + LCTX_DEPTH]

    mov r12d, edi               ; node_idx
    movsxd r13, r12d
    shl r13, 7
    add r13, [rbx + LCTX_NODES] ; r13 = DomNode*

    ; Skip hidden / sr-only nodes early
    test dword [r13 + NODE_FLAGS], (NFLAG_HIDDEN | NFLAG_SR_ONLY)
    jnz .epilogue
    cmp dword [r13 + NODE_TYPE], NODE_ELEMENT
    jne .chk_text

    ; Fetch CssExt* and apply full HTML5/CSS4 skip filter (display:none, sr-only, [hidden],
    ; <template>, <source>, closed <dialog>, offscreen fixed/abs drawers)
    mov edi, r12d
    call css_get_ext
    mov [rsp + 144], rax        ; node_ext_ptr
    mov edi, r12d
    mov rsi, r13
    mov rdx, rax
    call lay_node_should_skip
    test eax, eax
    jnz .epilogue

    mov r14d, [r13 + NODE_TAG_ID]
    jmp .handle_elem

.chk_text:
    cmp dword [r13 + NODE_TYPE], NODE_TEXT
    jne .walk_doc_children
    cmp dword [rbx + LCTX_FONT_PX], 0
    jl .epilogue
    mov rdi, [r13 + NODE_TEXT_PTR]
    mov esi, [r13 + NODE_TEXT_LEN]
    mov edx, r12d
    call lay_flow_text
    jmp .epilogue

.walk_doc_children:
    mov r15d, [r13 + NODE_FIRST_CHILD]
.doc_ch:
    test r15d, r15d
    js .epilogue
    mov edi, r15d
    call lay_walk_node
    movsxd rax, r15d
    shl rax, 7
    add rax, [rbx + LCTX_NODES]
    mov r15d, [rax + NODE_NEXT_SIBLING]
    jmp .doc_ch

    ; ------------------------------------------------------------------------
    ; Element Node Handling
    ; ------------------------------------------------------------------------
.handle_elem:
    ; Save inheritable context fields [LCTX_LEFT_X .. LCTX_LIST_NUM] (48 bytes) + LCTX_IN_CODE
    mov rdi, rsp
    lea rsi, [rbx + LCTX_LEFT_X]
    mov edx, 48
    call mem_copy
    mov eax, [rbx + LCTX_IN_CODE]
    mov [rsp + 104], eax

    mov dword [rsp + 48], -1    ; box_item_idx
    mov dword [rsp + 52], -1    ; border_item_idx
    mov dword [rsp + 136], -1   ; shadow_item_idx
    mov dword [rsp + 172], -1   ; bdr_t_idx
    mov dword [rsp + 176], -1   ; bdr_r_idx
    mov dword [rsp + 180], -1   ; bdr_b_idx
    mov dword [rsp + 184], -1   ; bdr_l_idx
    mov dword [rsp + 188], -1   ; bg_img_idx
    mov dword [rsp + 60], 0     ; is_block
    mov dword [rsp + 64], 0     ; m_bot
    mov dword [rsp + 68], 0     ; p_bot
    mov dword [rsp + 108], 0    ; inline_mr
    mov dword [rsp + 112], 0    ; is_tr_row
    mov dword [rsp + 124], 0    ; pos_flags (must be 0 even for display:contents!)
    mov dword [rsp + 128], 0    ; pos_istart
    mov dword [rsp + 132], 0    ; pos_saved_y
    mov rcx, [rbx + LCTX_LAY]
    mov edx, [rcx + LAY_ITEM_COUNT]
    mov [rsp + 168], edx        ; istart
    mov edx, [rcx + LAY_HIT_COUNT]
    mov [rsp + 164], edx        ; hstart
    mov dword [rsp + 152], 0    ; float_mode = 0
    mov dword [rsp + 240], 0    ; is_abs_pos = 0
    mov dword [rsp + 244], 0    ; is_inline_blk = 0
    mov dword [rsp + 260], 0    ; bdr_bot_w = 0
    mov dword [rsp + 280], 0    ; has_bfc = 0
    mov dword [rsp + 284], 0    ; children_istart = 0
    mov dword [rsp + 308], 0    ; flt_is_stf = 0
    mov dword [rsp + 312], 0    ; saved_mc_valid = 0
    mov dword [rsp + 316], -1   ; clip_push_idx = -1
    mov dword [rsp + 320], 0    ; box_total_h = 0
    mov dword [rsp + 324], 0    ; container_mode = 0
    mov dword [rsp + 332], 0    ; is_details_closed = 0
    mov dword [rsp + 336], 0    ; is_unstyled_text_btn = 0
    mov dword [rsp + 340], -1   ; bef_box_idx = -1
    mov dword [rsp + 344], 0    ; saved_tbl_col_cnt = 0 (bit31 = active flag)

    ; Save containing block, font/line-height, text style, and shrink-to-fit tracking state
    mov eax, [rbx + LCTX_TSTYLE]
    mov [rsp + 328], eax
    mov eax, [rbx + LCTX_ABS_STF]
    mov [rsp + 288], eax
    mov eax, [rbx + LCTX_STF_MAX_R]
    mov [rsp + 292], eax
    mov eax, [rbx + LCTX_CB_X]
    mov [rsp + 200], eax
    mov eax, [rbx + LCTX_CB_Y]
    mov [rsp + 204], eax
    mov eax, [rbx + LCTX_CB_W]
    mov [rsp + 208], eax
    mov eax, [rbx + LCTX_CB_H]
    mov [rsp + 212], eax
    mov eax, [rbx + LCTX_FONT_PX]
    mov [rsp + 248], eax
    mov eax, [rbx + LCTX_LINE_MIN_H]
    mov [rsp + 252], eax

    ; Apply CSS2.1/CSS4 CssExt* inheritable font/text properties (already loaded in [rsp+144])
    mov rax, [rsp + 144]
    test rax, rax
    jz .ext_ctx_done
    mov ecx, [rax + CE_FONT_SIZE]
    test ecx, ecx
    jz .ext_chk_lh
    mov [rbx + LCTX_FONT_PX], ecx
.ext_chk_lh:
    mov ecx, [rax + CE_LINE_HEIGHT]
    test ecx, ecx
    jle .ext_chk_pre
    ; CSS2.1 §10.8.1: inline element cannot shrink block container's minimum line-box strut!
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_INLINE
    jne .ext_set_lh
    cmp ecx, [rbx + LCTX_LINE_MIN_H]
    jle .ext_chk_pre
.ext_set_lh:
    mov [rbx + LCTX_LINE_MIN_H], ecx
.ext_chk_pre:
    test dword [rax + CE_POS_MASK], CEPM_WS_PRE
    jz .ext_chk_nw
    mov dword [rbx + LCTX_IN_PRE], 1
.ext_chk_nw:
    test dword [rax + CE_POS_MASK], CEPM_WS_NOWRAP
    jnz .ext_set_nw
    test byte [rax + CE_EXTRA_FLAGS], CEEF_NOWRAP
    jz .ext_ctx_done
.ext_set_nw:
    or dword [rbx + LCTX_TSTYLE], LCTX_TS_NOWRAP
.ext_ctx_done:
    test dword [r13 + NODE_FLAGS], NFLAG_NOWRAP
    jz .ext_nw_done
    or dword [rbx + LCTX_TSTYLE], LCTX_TS_NOWRAP
.ext_nw_done:

    ; Fast transparent path for display: contents (no box, no float/abs, just inherit styles + walk children!)
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_CONTENTS
    je .apply_styles_contents

    ; Snapshot item/hit start indices for transform / z-index / opacity / position / overflow
    mov rcx, [rbx + LCTX_LAY]
    mov edx, [rcx + LAY_ITEM_COUNT]
    mov [rsp + 168], edx
    mov edx, [rcx + LAY_HIT_COUNT]
    mov [rsp + 164], edx

    ; Check position: absolute FIRST (out-of-flow: does not affect floats or siblings!)
    test dword [r13 + NODE_FLAGS], NFLAG_POS_ABS
    jz .chk_clear_normal

    ; Save normal flow cursor + pending collapsed margins so position:absolute has ZERO flow impact!
    mov dword [rsp + 240], 1    ; is_abs_pos = 1
    mov eax, [rbx + LCTX_MC_POS]
    mov [rsp + 296], eax
    mov eax, [rbx + LCTX_MC_NEG]
    mov [rsp + 300], eax
    mov dword [rsp + 312], 1    ; saved_mc_valid = 1
    mov dword [rbx + LCTX_MC_POS], 0
    mov dword [rbx + LCTX_MC_NEG], 0
    mov eax, [rbx + LCTX_CUR_X]
    mov [rsp + 216], eax
    mov eax, [rbx + LCTX_CUR_Y]
    mov [rsp + 220], eax
    mov eax, [rbx + LCTX_LINE_H]
    mov [rsp + 224], eax
    mov eax, [rbx + LCTX_LINE_MAX_X]
    mov [rsp + 228], eax
    mov eax, [rbx + LCTX_LINE_START_I]
    mov [rsp + 232], eax
    mov eax, [rbx + LCTX_LINE_START_H]
    mov [rsp + 236], eax

    ; Position relative to containing block (LCTX_CB_X/Y/W/H)
    mov r8, [rsp + 144]
    mov ecx, [rbx + LCTX_CB_X]  ; abs_x
    mov edx, [rbx + LCTX_CB_Y]  ; abs_y
    mov esi, [rbx + LCTX_CB_W]  ; cb_w
    test esi, esi
    jg .abs_cbw_ok
    mov esi, [rbx + LCTX_RIGHT_X]
    sub esi, [rbx + LCTX_LEFT_X]
.abs_cbw_ok:
    test r8, r8
    jz .abs_apply_pos
    mov eax, [r8 + CE_POS_MASK]
    test eax, CEPM_LEFT
    jz .abs_chk_right
    mov r9d, [r8 + CE_LEFT]
    test eax, CEPM_LEFT_PCT
    jz .abs_add_left
    ; left: X% -> (cb_w * (X*100)) / 10000
    push rdx
    mov eax, esi
    imul eax, r9d
    cdq
    mov r9d, 10000
    idiv r9d
    mov r9d, eax
    pop rdx
.abs_add_left:
    add ecx, r9d
    jmp .abs_chk_top
.abs_chk_right:
    test eax, CEPM_RIGHT
    jz .abs_chk_top
    ; Right-anchored: compute tentative width if known, else anchor right edge!
    push rcx
    push rdx
    push rsi
    mov rdi, r8
    call lay_resolve_width
    pop rsi
    pop rdx
    pop rcx
    ; Add borders + padding to tentative width
    mov r9d, eax
    add r9d, [r13 + NODE_STYLE_P_LEFT]
    add r9d, [r13 + NODE_STYLE_P_RIGHT]
    add r9d, [r8 + CE_BL_W]
    add r9d, [r8 + CE_BR_W]
    test eax, eax
    jnz .abs_r_anchor
    ; Auto width right-anchored: shrink right_x to cb_x + cb_w - CE_RIGHT
    mov eax, esi
    sub eax, [r8 + CE_RIGHT]
    mov esi, eax
    jmp .abs_chk_top
.abs_r_anchor:
    add ecx, esi
    sub ecx, [r8 + CE_RIGHT]
    sub ecx, r9d
.abs_chk_top:
    mov eax, [r8 + CE_POS_MASK]
    test eax, CEPM_TOP
    jz .abs_chk_bot
    mov r9d, [r8 + CE_TOP]
    test eax, CEPM_TOP_PCT
    jz .abs_add_top
    ; CSS2.1 §10.6.4: percentage top resolves only against definite containing-block height!
    mov eax, [rbx + LCTX_CB_H]
    test eax, eax
    jg .abs_top_cbh
    xor r9d, r9d
    jmp .abs_add_top
.abs_top_cbh:
    push rdx
    imul eax, r9d
    cdq
    mov r9d, 10000
    idiv r9d
    mov r9d, eax
    pop rdx
.abs_add_top:
    add edx, r9d
    jmp .abs_apply_pos
.abs_chk_bot:
    test eax, CEPM_BOTTOM
    jz .abs_static_y
    add edx, [rbx + LCTX_CB_H]
    sub edx, [r8 + CE_BOTTOM]
    jmp .abs_apply_pos
.abs_static_y:
    mov edx, [rsp + 220]        ; static Y
.abs_apply_pos:
    mov [rbx + LCTX_LEFT_X], ecx
    mov [rbx + LCTX_CUR_X], ecx
    mov [rbx + LCTX_LINE_MAX_X], ecx
    mov [rbx + LCTX_STF_MAX_R], ecx
    ; If width:auto on position:absolute, defer inner right/center alignment until STF width is known!
    test r8, r8
    jz .abs_set_stf
    cmp dword [r8 + CE_WIDTH], 0
    jne .abs_no_stf
.abs_set_stf:
    mov dword [rbx + LCTX_ABS_STF], 1
    jmp .abs_set_rx
.abs_no_stf:
    mov dword [rbx + LCTX_ABS_STF], 0
.abs_set_rx:
    lea eax, [ecx + esi]
    mov [rbx + LCTX_RIGHT_X], eax
    mov [rbx + LCTX_CUR_Y], edx
    mov dword [rbx + LCTX_LINE_H], 0
    mov rax, [rbx + LCTX_LAY]
    mov ecx, [rax + LAY_ITEM_COUNT]
    mov [rbx + LCTX_LINE_START_I], ecx
    mov ecx, [rax + LAY_HIT_COUNT]
    mov [rbx + LCTX_LINE_START_H], ecx
    jmp .after_float_setup

.chk_clear_normal:
    ; Expire completed floats when cur_y >= float_end_y
    ; (CSS2.1 §9.5.2 clear:both is applied AFTER top-margin collapsing inside lay_apply_mtop_and_clear!)
.chk_flt_expire:
    mov eax, [rbx + LCTX_CUR_Y]
    cmp dword [rel g_flt_left_w], 0
    je .exp_r
    cmp eax, [rel g_flt_left_end_y]
    jl .exp_r
    mov dword [rel g_flt_left_w], 0
.exp_r:
    cmp dword [rel g_flt_right_w], 0
    je .chk_float_enter
    cmp eax, [rel g_flt_right_end_y]
    jl .chk_float_enter
    mov dword [rel g_flt_right_w], 0

.chk_float_enter:
    ; Handle CSS float: left / float: right
    mov eax, [r13 + NODE_FLAGS]
    test eax, (NFLAG_FLOAT_LEFT | NFLAG_FLOAT_RIGHT)
    jz .after_float_setup
    xor edi, edi
    call lay_flush_line
    ; Save outer pending collapsed margins (floats never collapse margins with outer boxes!)
    mov eax, [rbx + LCTX_MC_POS]
    mov [rsp + 296], eax
    mov eax, [rbx + LCTX_MC_NEG]
    mov [rsp + 300], eax
    mov dword [rsp + 312], 1    ; saved_mc_valid = 1
    mov dword [rbx + LCTX_MC_POS], 0
    mov dword [rbx + LCTX_MC_NEG], 0

    mov ecx, [rbx + LCTX_CUR_Y]
    mov [rsp + 156], ecx        ; float_start_y

    ; Compute float box width: explicit CE_WIDTH (+pad+borders), OR full available width + shrink-to-fit!
    mov esi, [rbx + LCTX_RIGHT_X]
    sub esi, [rbx + LCTX_LEFT_X]
    mov edx, esi
    mov r8, [rsp + 144]
    test r8, r8
    jz .flt_auto_stf
    push rdx
    mov rdi, r8
    call lay_resolve_width      ; eax = resolved content px (0 if auto)
    pop rdx
    test eax, eax
    jle .flt_auto_stf
    mov edx, eax
    test dword [r13 + NODE_FLAGS], NFLAG_BOX_BORDER
    jnz .flt_w_set
    add edx, [r13 + NODE_STYLE_P_LEFT]
    add edx, [r13 + NODE_STYLE_P_RIGHT]
    add edx, [r8 + CE_BL_W]
    add edx, [r8 + CE_BR_W]
    jmp .flt_w_set
.flt_auto_stf:
    ; CSS Tables (§17.5.2.2): width:auto floated display:table (e.g. <figure> with <img> + <figcaption>)
    ; sizes to its non-caption replaced media width so caption text wraps cleanly underneath!
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_TABLE
    jne .flt_do_stf_flag
    mov r9d, [r13 + NODE_FIRST_CHILD]
    xor r10d, r10d              ; found_img_w = 0
.flt_tbl_scan:
    test r9d, r9d
    js .flt_tbl_done
    movsxd rax, r9d
    shl rax, 7
    add rax, [rbx + LCTX_NODES]
    cmp dword [rax + NODE_TYPE], NODE_ELEMENT
    jne .flt_tbl_next
    movzx ecx, byte [rax + NODE_STYLE_DISPLAY]
    cmp ecx, DISPLAY_TABLE_ROW
    je .flt_do_stf_flag
    cmp ecx, DISPLAY_TABLE_CELL
    je .flt_do_stf_flag
    mov ecx, [rax + NODE_TAG_ID]
    cmp ecx, TAG_IMG
    je .flt_tbl_img
    cmp ecx, TAG_A
    jne .flt_tbl_next
    ; Check first element child inside <a> for <img>
    mov r11d, [rax + NODE_FIRST_CHILD]
.flt_a_scan:
    test r11d, r11d
    js .flt_tbl_next
    movsxd rcx, r11d
    shl rcx, 7
    add rcx, [rbx + LCTX_NODES]
    cmp dword [rcx + NODE_TYPE], NODE_ELEMENT
    jne .flt_a_next
    cmp dword [rcx + NODE_TAG_ID], TAG_IMG
    jne .flt_a_next
    mov rax, rcx
    jmp .flt_tbl_img
.flt_a_next:
    mov r11d, [rcx + NODE_NEXT_SIBLING]
    jmp .flt_a_scan
.flt_tbl_img:
    mov ecx, [rax + NODE_IMG_INDEX]
    test ecx, ecx
    js .flt_tbl_next
    mov r11, [rbx + LCTX_DOC]
    cmp ecx, [r11 + DOC_IMAGE_COUNT]
    jge .flt_tbl_next
    mov r11, [rbx + LCTX_IMAGES]
    test r11, r11
    jz .flt_tbl_next
    imul rcx, IMG_SIZE
    cmp dword [r11 + rcx + IMG_VALID], 0
    je .flt_tbl_next
    mov ecx, [r11 + rcx + IMG_WIDTH]
    cmp ecx, r10d
    jle .flt_tbl_next
    mov r10d, ecx
.flt_tbl_next:
    movsxd rax, r9d
    shl rax, 7
    add rax, [rbx + LCTX_NODES]
    mov r9d, [rax + NODE_NEXT_SIBLING]
    jmp .flt_tbl_scan
.flt_tbl_done:
    cmp r10d, 32
    jl .flt_do_stf_flag
    ; Add box padding + borders and verify it's narrower than avail_w
    add r10d, [r13 + NODE_STYLE_P_LEFT]
    add r10d, [r13 + NODE_STYLE_P_RIGHT]
    add r10d, 10                ; inner image margin/border allowance
    mov r8, [rsp + 144]
    test r8, r8
    jz .flt_tbl_cmp
    add r10d, [r8 + CE_BL_W]
    add r10d, [r8 + CE_BR_W]
.flt_tbl_cmp:
    cmp r10d, edx
    jge .flt_do_stf_flag
    mov edx, r10d
    jmp .flt_w_set
.flt_do_stf_flag:
    ; CSS2.1 §10.3.5: width:auto float uses full available width, then shrink-to-fits in .do_stf!
    mov dword [rsp + 308], 1    ; flt_is_stf = 1
    mov dword [rbx + LCTX_ABS_STF], 1
    cmp edx, 24
    jge .flt_w_set
    mov edx, 24
.flt_w_set:
    mov [rsp + 160], edx        ; float_box_w

    mov eax, [r13 + NODE_FLAGS]
    test eax, NFLAG_FLOAT_LEFT
    jz .flt_is_right
    mov dword [rsp + 152], 1    ; float_mode = left
    ; CSS2.1 §9.5.2: clear on a floated element drops ONLY that float's own top edge
    ; below prior floats without advancing the normal-flow cursor ([rsp + 156])!
    test eax, NFLAG_CLEAR_BOTH
    jz .flt_l_try
    cmp dword [rel g_flt_left_w], 0
    je .flt_l_try
    mov ecx, [rel g_flt_left_end_y]
    cmp ecx, [rbx + LCTX_CUR_Y]
    jle .flt_l_clr_rst
    mov [rbx + LCTX_CUR_Y], ecx
.flt_l_clr_rst:
    mov dword [rel g_flt_left_w], 0
.flt_l_try:
    ; CSS2.1 §9.5: wrap left float to next row if it overflows container right edge!
    mov ecx, [rbx + LCTX_LEFT_X]
    add ecx, [rel g_flt_left_w]
    add ecx, [r13 + NODE_STYLE_M_LEFT]
    lea esi, [ecx + edx]
    cmp dword [rel g_flt_left_w], 0
    je .flt_l_place
    cmp esi, [rbx + LCTX_RIGHT_X]
    jle .flt_l_place
    ; Drop below current float row!
    mov eax, [rel g_flt_left_end_y]
    cmp eax, [rbx + LCTX_CUR_Y]
    jle .flt_l_rst
    mov [rbx + LCTX_CUR_Y], eax
    mov [rsp + 156], eax        ; float_start_y = new row y
.flt_l_rst:
    mov dword [rel g_flt_left_w], 0
    mov ecx, [rbx + LCTX_LEFT_X]
    add ecx, [r13 + NODE_STYLE_M_LEFT]
    lea esi, [ecx + edx]
.flt_l_place:
    mov [rbx + LCTX_LEFT_X], ecx
    mov [rbx + LCTX_RIGHT_X], esi
    mov [rbx + LCTX_CUR_X], ecx
    mov [rbx + LCTX_LINE_MAX_X], ecx
    mov [rbx + LCTX_STF_MAX_R], ecx
    jmp .after_float_setup

.flt_is_right:
    mov dword [rsp + 152], 2    ; float_mode = right
    ; CSS2.1 §9.5.2: clear on a floated element drops ONLY that float's own top edge
    ; below prior floats without advancing the normal-flow cursor ([rsp + 156])!
    test eax, NFLAG_CLEAR_BOTH
    jz .flt_r_try
    cmp dword [rel g_flt_right_w], 0
    je .flt_r_try
    mov ecx, [rel g_flt_right_end_y]
    cmp ecx, [rbx + LCTX_CUR_Y]
    jle .flt_r_clr_rst
    mov [rbx + LCTX_CUR_Y], ecx
.flt_r_clr_rst:
    mov dword [rel g_flt_right_w], 0
.flt_r_try:
    mov esi, [rbx + LCTX_RIGHT_X]
    sub esi, [rel g_flt_right_w]
    sub esi, [r13 + NODE_STYLE_M_RIGHT]
    mov [rsp + 304], esi        ; flt_orig_right (target right edge for STF float:right!)
    mov ecx, esi
    sub ecx, edx
    cmp dword [rel g_flt_right_w], 0
    je .flt_r_place
    cmp ecx, [rbx + LCTX_LEFT_X]
    jge .flt_r_place
    mov eax, [rel g_flt_right_end_y]
    cmp eax, [rbx + LCTX_CUR_Y]
    jle .flt_r_rst
    mov [rbx + LCTX_CUR_Y], eax
    mov [rsp + 156], eax
.flt_r_rst:
    mov dword [rel g_flt_right_w], 0
    mov esi, [rbx + LCTX_RIGHT_X]
    sub esi, [r13 + NODE_STYLE_M_RIGHT]
    mov [rsp + 304], esi
    mov ecx, esi
    sub ecx, edx
.flt_r_place:
    mov [rbx + LCTX_LEFT_X], ecx
    mov [rbx + LCTX_RIGHT_X], esi
    mov [rbx + LCTX_CUR_X], ecx
    mov [rbx + LCTX_LINE_MAX_X], ecx
    mov [rbx + LCTX_STF_MAX_R], ecx

.after_float_setup:

    ; Track position: fixed / sticky state
    mov eax, [r13 + NODE_FLAGS]
    and eax, (NFLAG_POS_FIXED | NFLAG_POS_STICKY)
    mov [rsp + 124], eax        ; pos_flags
    mov rcx, [rbx + LCTX_LAY]
    mov edx, [rcx + LAY_ITEM_COUNT]
    mov [rsp + 128], edx        ; pos_istart
    mov edx, [rbx + LCTX_CUR_Y]
    mov [rsp + 132], edx        ; pos_saved_y
    test eax, NFLAG_POS_FIXED
    jz .pos_not_fixed
    ; Lay out position:fixed relative to viewport (0, 0) + CE_LEFT / CE_TOP!
    xor edi, edi
    call lay_flush_line
    mov eax, [rbx + LCTX_CUR_Y]
    mov [rsp + 132], eax        ; preserve document cur_y after flush
    xor ecx, ecx                ; fix_x = 0
    xor edx, edx                ; fix_y = 0
    mov r8, [rsp + 144]
    test r8, r8
    jz .fix_apply
    test dword [r8 + CE_POS_MASK], CEPM_LEFT
    jz .fix_chk_top
    mov ecx, [r8 + CE_LEFT]
.fix_chk_top:
    test dword [r8 + CE_POS_MASK], CEPM_TOP
    jz .fix_apply
    mov edx, [r8 + CE_TOP]
.fix_apply:
    mov [rbx + LCTX_LEFT_X], ecx
    mov [rbx + LCTX_CUR_X], ecx
    mov [rbx + LCTX_LINE_MAX_X], ecx
    mov [rbx + LCTX_CUR_Y], edx
    mov rax, [rbx + LCTX_LAY]
    mov esi, [rax + LAY_VIEWPORT_W]
    mov [rbx + LCTX_RIGHT_X], esi
    mov edx, [rax + LAY_ITEM_COUNT]
    mov [rsp + 128], edx
.pos_not_fixed:

.apply_styles_contents:
    ; Apply CSS computed style overrides from DomNode & CssExt (also used by display:contents!)
    movzx eax, byte [r13 + NODE_STYLE_FLAGS]
    test al, SFLAG_HAS_FG
    jz .st_w
    mov ecx, [r13 + NODE_STYLE_FG]
    mov [rbx + LCTX_FG], ecx
.st_w:
    cmp byte [r13 + NODE_STYLE_WEIGHT], 0
    je .st_ce_fw
    mov dword [rbx + LCTX_BOLD], 1
    jmp .st_sc
.st_ce_fw:
    mov r8, [rsp + 144]
    test r8, r8
    jz .st_sc
    mov ecx, [r8 + CE_FONT_WEIGHT]
    test ecx, ecx
    jle .st_sc
    cmp ecx, 600
    jl .st_fw_norm
    mov dword [rbx + LCTX_BOLD], 1
    jmp .st_sc
.st_fw_norm:
    mov dword [rbx + LCTX_BOLD], 0
.st_sc:
    cmp byte [r13 + NODE_STYLE_SCALE], 2
    jne .st_sc1
    mov dword [rbx + LCTX_SCALE], 2
    jmp .st_ul
.st_sc1:
    mov r8, [rsp + 144]
    test r8, r8
    jz .st_ul
    test dword [r8 + CE_POS_MASK], CEPM_FS_SET
    jz .st_ul
    mov dword [rbx + LCTX_SCALE], 1
.st_ul:
    test al, SFLAG_UNDERLINE
    jz .st_extra_flags
    mov dword [rbx + LCTX_UNDERLINE], 1
.st_extra_flags:
    test al, SFLAG_MONO
    jz .st_up
    or dword [rbx + LCTX_TSTYLE], TSTYLE_MONO
.st_up:
    test al, SFLAG_UPPERCASE
    jz .st_st
    or dword [rbx + LCTX_TSTYLE], TSTYLE_UPPERCASE
.st_st:
    test al, SFLAG_STRIKE
    jz .st_it
    or dword [rbx + LCTX_TSTYLE], TSTYLE_STRIKE
.st_it:
    cmp byte [r13 + NODE_STYLE_ITALIC], 0
    je .st_tdec
    or dword [rbx + LCTX_TSTYLE], TSTYLE_ITALIC
.st_tdec:
    mov r8, [rsp + 144]
    test r8, r8
    jz .st_link_pre
    test dword [r8 + CE_POS_MASK], CEPM_SERIF
    jz .st_clr_serif
    or dword [rbx + LCTX_TSTYLE], TSTYLE_SERIF
    cmp dword [r8 + CE_FONT_SIZE], 36
    jl .st_tdec_go
    cmp dword [r8 + CE_FONT_WEIGHT], 500
    jl .st_tdec_go
    mov dword [rbx + LCTX_BOLD], 1
    jmp .st_tdec_go
.st_clr_serif:
    and dword [rbx + LCTX_TSTYLE], ~TSTYLE_SERIF
.st_tdec_go:
    mov ecx, [r8 + CE_TEXT_DEC]
    test ecx, ecx
    jz .st_link_pre
    test ecx, 1                 ; text-decoration: none
    jz .st_td_ul
    mov dword [rbx + LCTX_UNDERLINE], 0
.st_td_ul:
    test ecx, 2                 ; underline
    jz .st_td_st
    mov dword [rbx + LCTX_UNDERLINE], 1
.st_td_st:
    test ecx, 4                 ; line-through / strike
    jz .st_td_up
    or dword [rbx + LCTX_TSTYLE], TSTYLE_STRIKE
.st_td_up:
    test ecx, 8                 ; uppercase
    jz .st_link_pre
    or dword [rbx + LCTX_TSTYLE], TSTYLE_UPPERCASE

.st_link_pre:
    ; Ensure <a> sets link target & default link style BEFORE flex/grid/contents dispatch!
    cmp r14d, TAG_A
    jne .chk_contents_disp
    test byte [r13 + NODE_STYLE_FLAGS], SFLAG_HAS_FG
    jnz .a_pre_ul
    mov dword [rbx + LCTX_FG], COL_LINK_BLUE
.a_pre_ul:
    mov r8, [rsp + 144]
    test r8, r8
    jz .a_set_ul
    test dword [r8 + CE_TEXT_DEC], 1
    jnz .a_set_node
.a_set_ul:
    mov dword [rbx + LCTX_UNDERLINE], 1
.a_set_node:
    mov [rbx + LCTX_LINK_NODE], r12d

.chk_contents_disp:
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_CONTENTS
    je .walk_children

    ; Replaced / atomic HTML elements MUST render their native content even when CSS sets display:flex/grid!
    cmp r14d, TAG_BR
    je .tag_br
    cmp r14d, TAG_HR
    je .tag_hr
    cmp r14d, TAG_IMG
    je .tag_img
    cmp r14d, TAG_OBJECT
    je .tag_object
    cmp r14d, TAG_SVG
    je .tag_svg
    cmp r14d, TAG_VIDEO
    je .tag_video
    cmp r14d, TAG_AUDIO
    je .tag_audio
    cmp r14d, TAG_CANVAS
    je .tag_canvas
    cmp r14d, TAG_INPUT
    je .tag_input
    cmp r14d, TAG_SELECT
    je .tag_select
    cmp r14d, TAG_TEXTAREA
    je .tag_textarea

.chk_flex_disp:
    ; CSS Flexbox / Inline-Flex / Grid / Table containers (for non-replaced tags!)
    movzx eax, byte [r13 + NODE_STYLE_DISPLAY]
    cmp eax, DISPLAY_FLEX
    je .tag_flex
    cmp eax, DISPLAY_INLINE_FLEX
    je .tag_inline_flex
    cmp eax, DISPLAY_GRID
    je .tag_grid
    cmp eax, DISPLAY_TABLE
    je .tag_css_table

.dispatch_tag:
    cmp r14d, TAG_BUTTON
    je .tag_button
    cmp r14d, TAG_DETAILS
    je .tag_details
    cmp r14d, TAG_SUMMARY
    je .tag_summary
    cmp r14d, TAG_PICTURE
    je .inline_walk
    cmp r14d, TAG_CENTER
    je .tag_center
    cmp r14d, TAG_A
    je .tag_a
    cmp r14d, TAG_B
    je .tag_b
    cmp r14d, TAG_I
    je .tag_i
    cmp r14d, TAG_CODE
    je .tag_code
    cmp r14d, TAG_H1
    je .tag_h1
    cmp r14d, TAG_H2
    je .tag_h2_6
    cmp r14d, TAG_H3
    je .tag_h2_6
    cmp r14d, TAG_H4
    je .tag_h2_6
    cmp r14d, TAG_H5
    je .tag_h2_6
    cmp r14d, TAG_H6
    je .tag_h2_6
    cmp r14d, TAG_UL
    je .tag_ul
    cmp r14d, TAG_OL
    je .tag_ol
    cmp r14d, TAG_LI
    je .tag_li
    cmp r14d, TAG_PRE
    je .tag_pre
    cmp r14d, TAG_BLOCKQUOTE
    je .tag_blockquote
    cmp r14d, TAG_TABLE
    je .tag_table
    cmp r14d, TAG_TR
    je .tag_tr
    cmp r14d, TAG_TD
    je .tag_td
    cmp r14d, TAG_TH
    je .tag_th
    cmp r14d, TAG_P
    je .tag_p

    ; Check if generic block, inline-block, or inline element
    ; CSS2.1: explicit display: block / inline-block / table-cell ALWAYS overrides tag default (even on <span>)!
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_INLINE_BLOCK
    je .inline_block_walk
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_TABLE_CELL
    je .generic_block
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_BLOCK
    je .generic_block
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_INLINE
    je .inline_walk
    cmp r14d, TAG_SPAN
    je .inline_walk
    cmp r14d, TAG_DIV
    je .generic_block
    cmp r14d, TAG_SECTION
    je .generic_block
    cmp r14d, TAG_ARTICLE
    je .generic_block
    cmp r14d, TAG_MAIN
    je .generic_block
    cmp r14d, TAG_HEADER
    je .generic_block
    cmp r14d, TAG_NAV
    je .generic_block
    cmp r14d, TAG_FOOTER
    je .generic_block
    cmp r14d, TAG_FORM
    je .generic_block
    cmp r14d, TAG_BODY
    je .generic_block
    ; Otherwise inline (span, code, i, label, unknown...)
    jmp .inline_walk

    ; --- CSS display: table (for ANY element, e.g. <ul> in Acid2!) ---
.tag_css_table:
    ; Real HTML <table> elements always use .tag_table (extracts <thead> column widths!)
    cmp r14d, TAG_TABLE
    je .tag_table
    ; CSS2.1 §17.2.1: if display:table has NO table-row/table-cell children (e.g. <figure> with <a> + <figcaption>),
    ; treat children as stacked anonymous rows via .generic_block (preserves shrink-to-fit float:right!)
    mov edx, [r13 + NODE_FIRST_CHILD]
.csst_chk_ch:
    test edx, edx
    js .generic_block
    movsxd rax, edx
    shl rax, 7
    add rax, [rbx + LCTX_NODES]
    cmp dword [rax + NODE_TYPE], NODE_ELEMENT
    jne .csst_chk_n
    movzx ecx, byte [rax + NODE_STYLE_DISPLAY]
    cmp ecx, DISPLAY_TABLE_ROW
    je .csst_real_tbl
    cmp ecx, DISPLAY_TABLE_CELL
    je .csst_real_tbl
.csst_chk_n:
    mov edx, [rax + NODE_NEXT_SIBLING]
    jmp .csst_chk_ch
.csst_real_tbl:
    xor edi, edi
    call lay_flush_line
    mov dword [rsp + 60], 1
    mov edi, [r13 + NODE_STYLE_M_TOP]
    mov esi, [rsp + 152]
    or esi, [rsp + 240]
    or esi, [rsp + 124]
    call lay_apply_mtop_and_clear
    mov dword [rbx + LCTX_MC_POS], 0
    mov dword [rbx + LCTX_MC_NEG], 0
    mov eax, [r13 + NODE_STYLE_M_BOT]
    mov [rsp + 64], eax
    ; Apply left/right margins
    mov eax, [r13 + NODE_STYLE_M_LEFT]
    add [rbx + LCTX_LEFT_X], eax
    mov ecx, [r13 + NODE_STYLE_M_RIGHT]
    sub [rbx + LCTX_RIGHT_X], ecx
    mov eax, [rbx + LCTX_LEFT_X]
    mov [rbx + LCTX_CUR_X], eax
    mov [rbx + LCTX_LINE_MAX_X], eax
    mov [rsp + 192], eax        ; box_x0
    mov ecx, [rbx + LCTX_RIGHT_X]
    sub ecx, eax
    mov [rsp + 196], ecx        ; box_w
    mov eax, [rbx + LCTX_CUR_Y]
    mov [rsp + 56], eax
    mov rcx, [rbx + LCTX_LAY]
    mov eax, [rcx + LAY_ITEM_COUNT]
    mov [rsp + 284], eax        ; children_istart
    ; Optional table bg (width patched to actual table width after cells!)
    test byte [r13 + NODE_STYLE_FLAGS], SFLAG_HAS_BG
    jz .csst_run
    call lay_alloc_item
    test rax, rax
    jz .csst_run
    mov [rsp + 48], edx
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov ecx, [rbx + LCTX_LEFT_X]
    mov [rax + LITEM_X], ecx
    mov esi, [rbx + LCTX_CUR_Y]
    mov [rax + LITEM_Y], esi
    mov dword [rax + LITEM_W], 16
    mov dword [rax + LITEM_H], 16
    mov ecx, [r13 + NODE_STYLE_BG]
    mov [rax + LITEM_BG], ecx
    mov [rax + LITEM_NODE_IDX], r12d
.csst_run:
    mov rdi, r13
    call lay_layout_css_table   ; eax = actual total_table_w
    mov edx, [rsp + 48]
    test edx, edx
    js .after_children
    test eax, eax
    jle .after_children
    mov rcx, [rbx + LCTX_LAY]
    mov rsi, [rcx + LAY_ITEMS_PTR]
    movsxd rdx, edx
    shl rdx, 6
    mov [rsi + rdx + LITEM_W], eax
    jmp .after_children

    ; --- CSS display: inline-block / inline-flex (horizontal inline flow + box layout!) ---
.inline_block_walk:
    ; Save line cursor & line start indices so inline-block sits cleanly on current horizontal line!
    mov dword [rsp + 244], 1    ; is_inline_blk = 1
    mov eax, [rbx + LCTX_CUR_X]
    add eax, [r13 + NODE_STYLE_M_LEFT]
    mov [rsp + 256], eax        ; ib_start_x
    mov eax, [rbx + LCTX_CUR_Y]
    mov [rsp + 220], eax        ; saved line y
    mov eax, [rbx + LCTX_LINE_H]
    mov [rsp + 224], eax
    mov eax, [rbx + LCTX_LINE_MAX_X]
    mov [rsp + 228], eax
    mov eax, [rbx + LCTX_LINE_START_I]
    mov [rsp + 232], eax
    mov eax, [rbx + LCTX_LINE_START_H]
    mov [rsp + 236], eax
    ; Compute inline-block width: explicit CE_WIDTH or intrinsic-measured auto width
    mov esi, [rbx + LCTX_RIGHT_X]
    sub esi, [rsp + 256]
    mov r8, [rsp + 144]
    xor eax, eax
    test r8, r8
    jz .ib_auto_w
    push rsi
    mov rdi, r8
    call lay_resolve_width
    pop rsi
    test eax, eax
    jle .ib_auto_w
    test dword [r13 + NODE_FLAGS], NFLAG_BOX_BORDER
    jnz .ib_chk_wrap
    add eax, [r13 + NODE_STYLE_P_LEFT]
    add eax, [r13 + NODE_STYLE_P_RIGHT]
    add eax, [r8 + CE_BL_W]
    add eax, [r8 + CE_BR_W]
.ib_chk_wrap:
    ; Wrap to next line if doesn't fit on current line
    mov ecx, [rsp + 256]
    cmp ecx, [rbx + LCTX_LEFT_X]
    jle .ib_set_bounds
    lea edx, [ecx + eax]
    cmp edx, [rbx + LCTX_RIGHT_X]
    jle .ib_set_bounds
    push rax
    xor edi, edi
    call lay_flush_line
    pop rax
    mov ecx, [rbx + LCTX_LEFT_X]
    add ecx, [r13 + NODE_STYLE_M_LEFT]
    mov [rsp + 256], ecx
    mov ecx, [rbx + LCTX_CUR_Y]
    mov [rsp + 220], ecx
    mov dword [rsp + 224], 0
    mov ecx, [rbx + LCTX_LEFT_X]
    mov [rsp + 228], ecx
    mov rcx, [rbx + LCTX_LAY]
    mov edx, [rcx + LAY_ITEM_COUNT]
    mov [rsp + 232], edx
    mov edx, [rcx + LAY_HIT_COUNT]
    mov [rsp + 236], edx
    jmp .ib_set_bounds
.ib_auto_w:
    ; Measure intrinsic width for auto-width inline-block / inline-flex / button
    push rsi
    mov edi, r12d
    mov esi, [rbx + LCTX_RIGHT_X]
    sub esi, [rbx + LCTX_LEFT_X]
    xor edx, edx
    call lay_measure_intrinsic_w ; eax = max_w
    pop rsi
    mov [rsp + 116], eax        ; save measured_max_w
    ; If mid-line and it won't fit on current line, flush line cleanly!
    mov ecx, [rsp + 256]
    cmp ecx, [rbx + LCTX_LEFT_X]
    jle .ib_auto_rem
    cmp eax, esi
    jle .ib_auto_rem
    xor edi, edi
    call lay_flush_line
    mov ecx, [rbx + LCTX_LEFT_X]
    add ecx, [r13 + NODE_STYLE_M_LEFT]
    mov [rsp + 256], ecx
    mov ecx, [rbx + LCTX_CUR_Y]
    mov [rsp + 220], ecx
    mov dword [rsp + 224], 0
    mov ecx, [rbx + LCTX_LEFT_X]
    mov [rsp + 228], ecx
    mov rcx, [rbx + LCTX_LAY]
    mov edx, [rcx + LAY_ITEM_COUNT]
    mov [rsp + 232], edx
    mov edx, [rcx + LAY_HIT_COUNT]
    mov [rsp + 236], edx
    mov esi, [rbx + LCTX_RIGHT_X]
    sub esi, [rsp + 256]
.ib_auto_rem:
    ; CSS2.1 §10.3.9 shrink-to-fit: cap auto-width inline-block & inline-flex to min(max_w, avail_w)!
    mov eax, esi
    mov ecx, [rsp + 116]
    test ecx, ecx
    jle .ib_auto_min
    cmp ecx, eax
    jge .ib_auto_min
    mov eax, ecx
.ib_auto_min:
    cmp eax, 16
    jge .ib_set_bounds
    mov eax, 16
.ib_set_bounds:
    mov ecx, [rsp + 256]
    mov [rbx + LCTX_LEFT_X], ecx
    mov [rbx + LCTX_CUR_X], ecx
    mov [rbx + LCTX_LINE_MAX_X], ecx
    mov [rbx + LCTX_STF_MAX_R], ecx
    lea edx, [ecx + eax]
    mov [rbx + LCTX_RIGHT_X], edx
    mov dword [rbx + LCTX_LINE_H], 0
    mov dword [rsp + 60], 1
    jmp .check_box_bg

    ; --- <object> (Acid2 nested <object> fallback + data:image/ PNG/GIF support!) ---
.tag_object:
    ; Check "data" attribute
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel str_data]
    mov ecx, 4
    lea r8, [rsp + 72]
    lea r9, [rsp + 80]
    call lay_get_attr
    test eax, eax
    jz .obj_fallback
    ; Try decoding data:image/... URI!
    mov rdi, [rsp + 72]
    mov esi, [rsp + 80]
    call lay_load_data_uri_image
    test eax, eax
    js .obj_fallback            ; not a valid decodable image -> render fallback inner children!
    mov r15d, eax               ; decoded img_idx!
    mov [r13 + NODE_IMG_INDEX], r15d
    ; Emit optional inline CSS background/padding/border around decoded object image
    ; (e.g. Acid2 #eyes-a object object object: border-right + padding + fixed bg!)
    mov r8, [rsp + 144]
    mov rax, [rbx + LCTX_IMAGES]
    imul rcx, r15, IMG_SIZE
    add rax, rcx
    mov r9d, [rax + IMG_WIDTH]
    mov r10d, [rax + IMG_HEIGHT]
    ; Compute inline box outer x/w/h including padding & per-side borders
    mov ecx, [rbx + LCTX_CUR_X]
    mov edx, [rbx + LCTX_CUR_Y]
    mov esi, r9d
    add esi, [r13 + NODE_STYLE_P_LEFT]
    add esi, [r13 + NODE_STYLE_P_RIGHT]
    test r8, r8
    jz .obj_no_bdr
    add esi, [r8 + CE_BL_W]
    add esi, [r8 + CE_BR_W]
.obj_no_bdr:
    ; If parent align is right (e.g. #eyes-a { text-align: right }), place nicely inside box
    push r9
    push r10
    push rcx
    push rdx
    push rsi
    ; Optional background-image (e.g. 2x2 yellow fixed pattern!)
    test r8, r8
    jz .obj_img_only
    cmp dword [r8 + CE_BG_URL_LEN], 0
    jle .obj_chk_br
    mov rdi, [r8 + CE_BG_URL_PTR]
    mov esi, [r8 + CE_BG_URL_LEN]
    push r8
    call lay_load_data_uri_image
    pop r8
    test eax, eax
    js .obj_chk_br
    push rax
    push r8
    call lay_alloc_item
    pop r8
    pop r11                     ; bg_img_idx
    test rax, rax
    jz .obj_chk_br
    mov dword [rax + LITEM_KIND], LKIND_BG_IMAGE
    mov ecx, [rsp + 16]         ; box_x
    mov [rax + LITEM_X], ecx
    mov edx, [rsp + 8]          ; box_y
    mov [rax + LITEM_Y], edx
    mov esi, [rsp + 0]          ; box_w
    mov [rax + LITEM_W], esi
    mov edi, [rsp + 24]         ; img_h
    mov [rax + LITEM_H], edi
    mov [rax + LITEM_LEN], r11d
    mov ecx, [r8 + CE_BG_POS_X]
    mov [rax + LITEM_FG], ecx
    mov ecx, [r8 + CE_BG_POS_Y]
    mov [rax + LITEM_BG], ecx
    mov ecx, [r8 + CE_POS_MASK]
    and ecx, (CEPM_BG_FIXED | CEPM_BG_NOREPEAT)
    or ecx, LFLAG_INLINE_FG
    mov [rax + LITEM_FLAGS], ecx
    mov [rax + LITEM_NODE_IDX], r12d
.obj_chk_br:
    ; Optional right border (e.g. border-right: solid 1em black)
    mov edi, [r8 + CE_BR_W]
    test edi, edi
    jle .obj_img_only
    mov esi, [r8 + CE_BR_COL]
    test esi, 0xFF000000
    jz .obj_img_only
    push rdi
    push rsi
    call lay_alloc_item
    pop rsi
    pop rdi
    test rax, rax
    jz .obj_img_only
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov ecx, [rsp + 16]         ; box_x
    add ecx, [rsp + 0]          ; + box_w
    sub ecx, edi                ; - br_w
    mov [rax + LITEM_X], ecx
    mov edx, [rsp + 8]          ; box_y
    mov [rax + LITEM_Y], edx
    mov [rax + LITEM_W], edi
    mov ecx, [rsp + 24]         ; img_h
    mov [rax + LITEM_H], ecx
    mov [rax + LITEM_BG], esi
    mov dword [rax + LITEM_FLAGS], LFLAG_INLINE_FG
    mov [rax + LITEM_NODE_IDX], r12d
.obj_img_only:
    pop rsi                     ; total_box_w
    pop rdx                     ; box_y
    pop rcx                     ; box_x
    pop r10                     ; img_h
    pop r9                      ; img_w
    ; Emit the decoded object image at (box_x + p_left + bl_w, box_y)
    push r9
    push r10
    push rsi
    push rcx
    push rdx
    call lay_alloc_item
    pop rdx
    pop rcx
    pop rsi
    pop r10
    pop r9
    test rax, rax
    jz .restore_ctx
    mov dword [rax + LITEM_KIND], LKIND_IMAGE
    add ecx, [r13 + NODE_STYLE_P_LEFT]
    mov r8, [rsp + 144]
    test r8, r8
    jz .obj_ix_ok
    add ecx, [r8 + CE_BL_W]
.obj_ix_ok:
    mov [rax + LITEM_X], ecx
    mov [rax + LITEM_Y], edx
    mov [rax + LITEM_W], r9d
    mov [rax + LITEM_H], r10d
    mov [rax + LITEM_LEN], r15d
    mov dword [rax + LITEM_FLAGS], LFLAG_INLINE_FG
    mov [rax + LITEM_NODE_IDX], r12d
    ; Advance inline cursor by total_box_w
    add [rbx + LCTX_CUR_X], esi
    mov eax, [rbx + LCTX_CUR_X]
    cmp eax, [rbx + LCTX_LINE_MAX_X]
    jle .obj_lh
    mov [rbx + LCTX_LINE_MAX_X], eax
.obj_lh:
    cmp r10d, [rbx + LCTX_LINE_H]
    jle .restore_ctx
    mov [rbx + LCTX_LINE_H], r10d
    jmp .restore_ctx

.obj_fallback:
    ; Fallback: walk inner children of <object> (standard HTML4/HTML5 behavior!)
    jmp .inline_walk

    ; --- <br> ---
.tag_br:
    mov edi, 1
    call lay_flush_line
    jmp .restore_ctx

    ; --- <hr> ---
.tag_hr:
    xor edi, edi
    call lay_flush_line
    add dword [rbx + LCTX_CUR_Y], 8
    call lay_alloc_item
    test rax, rax
    jz .hr_done
    mov dword [rax + LITEM_KIND], LKIND_HLINE
    mov ecx, [rbx + LCTX_LEFT_X]
    mov [rax + LITEM_X], ecx
    mov edx, [rbx + LCTX_CUR_Y]
    mov [rax + LITEM_Y], edx
    mov esi, [rbx + LCTX_RIGHT_X]
    sub esi, ecx
    mov [rax + LITEM_W], esi
    mov dword [rax + LITEM_H], 1
    mov dword [rax + LITEM_FG], COL_BORDER_LIGHT
    mov [rax + LITEM_NODE_IDX], r12d
.hr_done:
    add dword [rbx + LCTX_CUR_Y], 9
    jmp .restore_ctx

    ; --- <center> ---
.tag_center:
    xor edi, edi
    call lay_flush_line
    mov dword [rbx + LCTX_ALIGN], ALIGN_CENTER
    mov dword [rsp + 60], 1
    jmp .walk_children

    ; --- <a> ---
.tag_a:
    ; Link color/underline/node already initialized in .st_link_pre
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_BLOCK
    je .generic_block
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_INLINE_BLOCK
    je .inline_block_walk
    ; Prevent adjacent <a><a> siblings with zero gap from mashing together
    mov eax, [rbx + LCTX_CUR_X]
    cmp eax, [rbx + LCTX_LEFT_X]
    jle .inline_walk
    mov ecx, [r13 + NODE_STYLE_M_LEFT]
    add ecx, [r13 + NODE_STYLE_P_LEFT]
    test ecx, ecx
    jg .inline_walk
    mov rdx, [rbx + LCTX_LAY]
    mov ecx, [rdx + LAY_HIT_COUNT]
    cmp ecx, [rbx + LCTX_LINE_START_H]
    jle .inline_walk
    dec ecx
    shl rcx, 5
    add rcx, [rdx + LAY_HITS_PTR]
    cmp dword [rcx + HIT_KIND], HKIND_LINK
    jne .inline_walk
    cmp [rcx + HIT_NODE_IDX], r12d
    je .inline_walk
    mov esi, [rcx + HIT_X]
    add esi, [rcx + HIT_W]
    cmp esi, eax
    jne .inline_walk
    add dword [rbx + LCTX_CUR_X], 8
    jmp .inline_walk

    ; --- <b>, <strong> ---
.tag_b:
    mov dword [rbx + LCTX_BOLD], 1
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_BLOCK
    je .generic_block
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_INLINE_BLOCK
    je .inline_block_walk
    jmp .inline_walk

    ; --- <i>, <em> ---
.tag_i:
    or dword [rbx + LCTX_TSTYLE], TSTYLE_ITALIC
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_BLOCK
    je .generic_block
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_INLINE_BLOCK
    je .inline_block_walk
    jmp .inline_walk

    ; --- <code> ---
.tag_code:
    mov dword [rbx + LCTX_IN_CODE], 1
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_BLOCK
    je .generic_block
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_INLINE_BLOCK
    je .inline_block_walk
    jmp .inline_walk

    ; --- <details> (if no open attribute, render ONLY its <summary> child!) ---
.tag_details:
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel str_open]
    mov ecx, 4
    xor r8d, r8d
    xor r9d, r9d
    call lay_get_attr
    test eax, eax
    jnz .tag_summary
    mov dword [rsp + 332], 1    ; is_details_closed = 1
.tag_summary:
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_INLINE
    je .inline_walk
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_INLINE_BLOCK
    je .inline_block_walk
    jmp .generic_block

    ; --- CSS Flexbox Container (display: flex / inline-flex) ---
.tag_flex:
    mov dword [rsp + 324], 1    ; container_mode = flex
    jmp .generic_block

.tag_inline_flex:
    mov dword [rsp + 324], 1    ; container_mode = flex
    jmp .inline_block_walk

    ; --- CSS Grid Container (display: grid) ---
.tag_grid:
    mov dword [rsp + 324], 2    ; container_mode = grid
    jmp .generic_block

    ; --- <h1> ---
.tag_h1:
    xor edi, edi
    call lay_flush_line
    mov r8, [rsp + 144]
    mov eax, [r13 + NODE_STYLE_M_TOP]
    test r8, r8
    jz .h1_def_mt
    test dword [r8 + CE_POS_MASK], CEPM_MT_SET
    jnz .h1_mt_ok
.h1_def_mt:
    test eax, eax
    jnz .h1_mt_ok
    mov eax, 12
.h1_mt_ok:
    mov edi, eax
    mov esi, [rsp + 152]
    or esi, [rsp + 240]
    or esi, [rsp + 124]
    call lay_apply_mtop_and_clear
    mov r8, [rsp + 144]
    mov eax, [r13 + NODE_STYLE_M_BOT]
    test r8, r8
    jz .h1_def_mb
    test dword [r8 + CE_POS_MASK], CEPM_MB_SET
    jnz .h1_mb_ok
.h1_def_mb:
    test eax, eax
    jnz .h1_mb_ok
    mov eax, 8
.h1_mb_ok:
    mov [rsp + 64], eax
    ; Honor CSS font-size / font-weight overrides on <h1>!
    cmp byte [r13 + NODE_STYLE_SCALE], 2
    jne .h1_sc1
    mov dword [rbx + LCTX_SCALE], 2
    jmp .h1_wt
.h1_sc1:
    mov dword [rbx + LCTX_SCALE], 1
.h1_wt:
    movzx eax, byte [r13 + NODE_STYLE_WEIGHT]
    mov [rbx + LCTX_BOLD], eax
    mov dword [rsp + 60], 1
    jmp .gb_flt_check

    ; --- <h2>..<h6> ---
.tag_h2_6:
    xor edi, edi
    call lay_flush_line
    mov r8, [rsp + 144]
    mov eax, [r13 + NODE_STYLE_M_TOP]
    test r8, r8
    jz .h2_def_mt
    test dword [r8 + CE_POS_MASK], CEPM_MT_SET
    jnz .h2_mt_ok
.h2_def_mt:
    test eax, eax
    jnz .h2_mt_ok
    mov eax, 10
.h2_mt_ok:
    mov edi, eax
    mov esi, [rsp + 152]
    or esi, [rsp + 240]
    or esi, [rsp + 124]
    call lay_apply_mtop_and_clear
    mov r8, [rsp + 144]
    mov eax, [r13 + NODE_STYLE_M_BOT]
    test r8, r8
    jz .h2_def_mb
    test dword [r8 + CE_POS_MASK], CEPM_MB_SET
    jnz .h2_mb_ok
.h2_def_mb:
    test eax, eax
    jnz .h2_mb_ok
    mov eax, 6
.h2_mb_ok:
    mov [rsp + 64], eax
    movzx eax, byte [r13 + NODE_STYLE_WEIGHT]
    mov [rbx + LCTX_BOLD], eax
    mov dword [rsp + 60], 1
    jmp .gb_flt_check

    ; --- <p> ---
.tag_p:
    xor edi, edi
    call lay_flush_line
    movzx ecx, byte [r13 + NODE_STYLE_ALIGN]
    test ecx, ecx
    jz .p_mt_chk
    mov [rbx + LCTX_ALIGN], ecx
.p_mt_chk:
    mov r8, [rsp + 144]
    mov eax, [r13 + NODE_STYLE_M_TOP]
    test r8, r8
    jz .p_def_mt
    test dword [r8 + CE_POS_MASK], CEPM_MT_SET
    jnz .p_mt
.p_def_mt:
    test eax, eax
    jnz .p_mt
    mov eax, 6
.p_mt:
    mov edi, eax
    mov esi, [rsp + 152]
    or esi, [rsp + 240]
    or esi, [rsp + 124]
    call lay_apply_mtop_and_clear
    mov r8, [rsp + 144]
    mov eax, [r13 + NODE_STYLE_M_BOT]
    test r8, r8
    jz .p_def_mb
    test dword [r8 + CE_POS_MASK], CEPM_MB_SET
    jnz .p_mb
.p_def_mb:
    test eax, eax
    jnz .p_mb
    mov eax, 8
.p_mb:
    mov [rsp + 64], eax
    mov dword [rsp + 60], 1
    jmp .gb_flt_check

    ; --- <ul> / <ol> ---
.tag_ul:
    xor edi, edi
    call lay_flush_line
    mov r8, [rsp + 144]
    mov eax, [r13 + NODE_STYLE_M_TOP]
    test r8, r8
    jz .ul_def_mt
    test dword [r8 + CE_POS_MASK], CEPM_MT_SET
    jnz .ul_mt_ok
.ul_def_mt:
    mov eax, 4
.ul_mt_ok:
    mov edi, eax
    mov esi, [rsp + 152]
    or esi, [rsp + 240]
    or esi, [rsp + 124]
    call lay_apply_mtop_and_clear
    mov r8, [rsp + 144]
    test r8, r8
    jz .ul_def_pl
    test dword [r8 + CE_POS_MASK], CEPM_PL_SET
    jz .ul_def_pl
    mov eax, [r13 + NODE_STYLE_P_LEFT]
    add [rbx + LCTX_LEFT_X], eax
    jmp .ul_pl_ok
.ul_def_pl:
    add dword [rbx + LCTX_LEFT_X], 20
.ul_pl_ok:
    mov eax, [rbx + LCTX_LEFT_X]
    mov [rbx + LCTX_CUR_X], eax
    mov dword [rbx + LCTX_LIST_TYPE], 1
    mov dword [rsp + 60], 1
    mov eax, [r13 + NODE_STYLE_M_BOT]
    test r8, r8
    jz .ul_def_mb
    test dword [r8 + CE_POS_MASK], CEPM_MB_SET
    jnz .ul_mb_ok
.ul_def_mb:
    mov eax, 4
.ul_mb_ok:
    mov [rsp + 64], eax
    jmp .check_box_bg

.tag_ol:
    xor edi, edi
    call lay_flush_line
    add dword [rbx + LCTX_CUR_Y], 4
    add dword [rbx + LCTX_LEFT_X], 24
    mov eax, [rbx + LCTX_LEFT_X]
    mov [rbx + LCTX_CUR_X], eax
    mov dword [rbx + LCTX_LIST_TYPE], 2
    mov dword [rbx + LCTX_LIST_NUM], 1
    mov dword [rsp + 60], 1
    mov dword [rsp + 64], 4
    jmp .walk_children

    ; --- <li> ---
.tag_li:
    ; Respect CSS display: inline / inline-block / table-cell on <li>
    movzx eax, byte [r13 + NODE_STYLE_DISPLAY]
    cmp eax, DISPLAY_INLINE
    je .li_inline
    cmp eax, DISPLAY_INLINE_BLOCK
    je .inline_block_walk
    cmp eax, DISPLAY_TABLE_CELL
    je .generic_block
    ; Suppress bullet if list-style: none, explicit display: block, or inside display:table!
    mov r8, [rsp + 144]
    test r8, r8
    jz .li_chk_lt
    test dword [r8 + CE_POS_MASK], CEPM_LIST_NONE
    jnz .generic_block
.li_chk_lt:
    cmp dword [rbx + LCTX_LIST_TYPE], 0
    je .generic_block
    xor edi, edi
    call lay_flush_line
    mov dword [rsp + 60], 1
    mov dword [rsp + 64], 2
    cmp dword [rbx + LCTX_LIST_TYPE], 2
    je .li_ordered
    ; Unordered bullet "* "
    lea rdi, [rel str_bullet]
    mov esi, 2
    mov edx, r12d
    call lay_emit_text_slice
    jmp .walk_children
.li_inline:
    mov eax, [rbx + LCTX_CUR_X]
    cmp eax, [rbx + LCTX_LEFT_X]
    jle .inline_walk
    mov ecx, [r13 + NODE_STYLE_M_LEFT]
    add ecx, [r13 + NODE_STYLE_P_LEFT]
    test ecx, ecx
    jg .inline_walk
    add dword [rbx + LCTX_CUR_X], 8
    jmp .inline_walk
.li_ordered:
    mov eax, [rbx + LCTX_LIST_NUM]
    ; Increment parent's list_num on saved stack copy too!
    mov ecx, eax
    inc ecx
    mov [rsp + 44], ecx         ; saved LCTX_LIST_NUM is at offset 116-72 = 44!
    cmp eax, 1
    jl .li_ol_fb
    cmp eax, 20
    jg .li_ol_fb
    dec eax
    shl eax, 2
    lea rdi, [rel ol_prefixes]
    add rdi, rax
    mov esi, 4
    mov edx, r12d
    call lay_emit_text_slice
    jmp .walk_children
.li_ol_fb:
    lea rdi, [rel str_ol_fallback]
    mov esi, 2
    mov edx, r12d
    call lay_emit_text_slice
    jmp .walk_children

    ; --- <pre> ---
.tag_pre:
    xor edi, edi
    call lay_flush_line
    add dword [rbx + LCTX_CUR_Y], 6
    mov eax, [rbx + LCTX_CUR_Y]
    mov [rsp + 56], eax         ; box_start_y
    ; Emit background box + border (heights patched after children)
    call lay_alloc_item
    test rax, rax
    jz .pre_no_bg
    mov [rsp + 48], edx
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov ecx, [rbx + LCTX_LEFT_X]
    mov [rax + LITEM_X], ecx
    mov esi, [rbx + LCTX_CUR_Y]
    mov [rax + LITEM_Y], esi
    mov edi, [rbx + LCTX_RIGHT_X]
    sub edi, ecx
    mov [rax + LITEM_W], edi
    mov dword [rax + LITEM_H], 20
    mov dword [rax + LITEM_BG], COL_CODE_BG
    movzx ecx, byte [r13 + NODE_STYLE_RADIUS]
    test ecx, ecx
    jnz .pre_rad
    mov ecx, 6
.pre_rad:
    shl ecx, 8
    or ecx, LFLAG_ROUNDED
    mov [rax + LITEM_FLAGS], ecx
    test byte [r13 + NODE_STYLE_FLAGS], SFLAG_HAS_BG
    jz .pre_border
    mov ecx, [r13 + NODE_STYLE_BG]
    mov [rax + LITEM_BG], ecx
.pre_border:
    call lay_alloc_item
    test rax, rax
    jz .pre_no_bg
    mov [rsp + 52], edx
    mov dword [rax + LITEM_KIND], LKIND_RECT_OUTLINE
    mov ecx, [rbx + LCTX_LEFT_X]
    mov [rax + LITEM_X], ecx
    mov esi, [rbx + LCTX_CUR_Y]
    mov [rax + LITEM_Y], esi
    mov edi, [rbx + LCTX_RIGHT_X]
    sub edi, ecx
    mov [rax + LITEM_W], edi
    mov dword [rax + LITEM_H], 20
    mov dword [rax + LITEM_FG], COL_BORDER_LIGHT
.pre_no_bg:
    add dword [rbx + LCTX_LEFT_X], 12
    sub dword [rbx + LCTX_RIGHT_X], 12
    mov eax, [rbx + LCTX_LEFT_X]
    mov [rbx + LCTX_CUR_X], eax
    add dword [rbx + LCTX_CUR_Y], 8
    mov dword [rbx + LCTX_IN_PRE], 1
    mov dword [rbx + LCTX_IN_CODE], 1
    mov dword [rsp + 60], 1
    mov dword [rsp + 68], 8     ; p_bot
    mov dword [rsp + 64], 6     ; m_bot
    jmp .walk_children

    ; --- <blockquote> ---
.tag_blockquote:
    ; If author CSS styled this blockquote (border, float, abs/fixed pos, or explicit width),
    ; render it as a normal CSS block box without hardcoded UA blue accent bar!
    mov eax, [r13 + NODE_FLAGS]
    test eax, (NFLAG_FLOAT_LEFT | NFLAG_FLOAT_RIGHT | NFLAG_POS_ABS | NFLAG_POS_FIXED)
    jnz .generic_block
    mov r8, [rsp + 144]
    test r8, r8
    jz .bq_ua
    mov eax, [r8 + CE_BDR_STYLE_MASK]
    or eax, [r8 + CE_WIDTH]
    or eax, [r8 + CE_HEIGHT]
    test eax, eax
    jnz .generic_block
.bq_ua:
    xor edi, edi
    call lay_flush_line
    add dword [rbx + LCTX_CUR_Y], 6
    mov eax, [rbx + LCTX_CUR_Y]
    mov [rsp + 56], eax
    call lay_alloc_item
    test rax, rax
    jz .bq_no_bg
    mov [rsp + 48], edx
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov ecx, [rbx + LCTX_LEFT_X]
    mov [rax + LITEM_X], ecx
    mov esi, [rbx + LCTX_CUR_Y]
    mov [rax + LITEM_Y], esi
    mov edi, [rbx + LCTX_RIGHT_X]
    sub edi, ecx
    mov [rax + LITEM_W], edi
    mov dword [rax + LITEM_H], 20
    mov dword [rax + LITEM_BG], COL_QUOTE_BG
    ; 4px left accent bar (stored in border_item_idx so height gets patched too!)
    call lay_alloc_item
    test rax, rax
    jz .bq_no_bg
    mov [rsp + 52], edx
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov ecx, [rbx + LCTX_LEFT_X]
    mov [rax + LITEM_X], ecx
    mov esi, [rbx + LCTX_CUR_Y]
    mov [rax + LITEM_Y], esi
    mov dword [rax + LITEM_W], 4
    mov dword [rax + LITEM_H], 20
    mov dword [rax + LITEM_BG], COL_LINK_BLUE
.bq_no_bg:
    add dword [rbx + LCTX_LEFT_X], 16
    mov eax, [rbx + LCTX_LEFT_X]
    mov [rbx + LCTX_CUR_X], eax
    add dword [rbx + LCTX_CUR_Y], 6
    mov dword [rsp + 60], 1
    mov dword [rsp + 68], 6
    mov dword [rsp + 64], 6
    jmp .walk_children

    ; --- <table> ---
.tag_table:
    xor edi, edi
    call lay_flush_line
    mov r8, [rsp + 144]
    mov eax, [r13 + NODE_STYLE_M_TOP]
    test r8, r8
    jz .tbl_def_mt
    test dword [r8 + CE_POS_MASK], CEPM_MT_SET
    jnz .tbl_mt_ok
.tbl_def_mt:
    ; Only add legacy 2px top margin on unstyled borderless HTML tables
    xor eax, eax
    test r8, r8
    jz .tbl_m2
    mov ecx, [r8 + CE_BT_W]
    or ecx, [r8 + CE_BR_W]
    or ecx, [r8 + CE_BB_W]
    or ecx, [r8 + CE_BL_W]
    test ecx, ecx
    jnz .tbl_mt_ok
.tbl_m2:
    mov eax, 2
.tbl_mt_ok:
    mov edi, eax
    mov esi, [rsp + 152]
    or esi, [rsp + 240]
    or esi, [rsp + 124]
    call lay_apply_mtop_and_clear
    mov r8, [rsp + 144]
    ; If inside <center> (saved parent align at [rsp+28] == ALIGN_CENTER), inset table to ~85% centered width
    cmp dword [rsp + 28], ALIGN_CENTER
    jne .tbl_no_center
    mov eax, [rbx + LCTX_RIGHT_X]
    sub eax, [rbx + LCTX_LEFT_X]
    cmp eax, 500
    jl .tbl_no_center
    shr eax, 4                  ; ~6.25% inset each side (~87.5% width)
    add [rbx + LCTX_LEFT_X], eax
    sub [rbx + LCTX_RIGHT_X], eax
    mov ecx, [rbx + LCTX_LEFT_X]
    mov [rbx + LCTX_CUR_X], ecx
    mov [rbx + LCTX_LINE_MAX_X], ecx
.tbl_no_center:
    mov dword [rbx + LCTX_ALIGN], ALIGN_LEFT
    mov dword [rsp + 60], 1
    mov eax, [r13 + NODE_STYLE_M_BOT]
    test r8, r8
    jz .tbl_def_mb
    test dword [r8 + CE_POS_MASK], CEPM_MB_SET
    jnz .tbl_mb_ok
.tbl_def_mb:
    mov eax, 4
.tbl_mb_ok:
    mov [rsp + 64], eax
    ; Extract column widths from table's first <tr> (inside <thead> or direct child) for CSS table-layout:fixed!
    mov eax, [rel g_tbl_col_cnt]
    or eax, 0x80000000          ; mark that this <table> node owns g_tbl_col_cnt restore
    mov [rsp + 344], eax
    mov dword [rel g_tbl_col_cnt], 0
    mov edx, [r13 + NODE_FIRST_CHILD]
.tbl_find_tr:
    test edx, edx
    js .check_box_bg
    movsxd rax, edx
    shl rax, 7
    add rax, [rbx + LCTX_NODES]
    cmp dword [rax + NODE_TYPE], NODE_ELEMENT
    jne .tbl_ft_next
    cmp dword [rax + NODE_TAG_ID], TAG_TR
    je .tbl_got_tr
    ; Descend 1 level into <thead> / <tbody> (TAG_UNKNOWN)
    mov ecx, [rax + NODE_FIRST_CHILD]
.tbl_sub_tr:
    test ecx, ecx
    js .tbl_ft_next
    movsxd r8, ecx
    shl r8, 7
    add r8, [rbx + LCTX_NODES]
    cmp dword [r8 + NODE_TYPE], NODE_ELEMENT
    jne .tbl_st_n
    cmp dword [r8 + NODE_TAG_ID], TAG_TR
    je .tbl_got_tr_sub
.tbl_st_n:
    mov ecx, [r8 + NODE_NEXT_SIBLING]
    jmp .tbl_sub_tr
.tbl_got_tr_sub:
    mov rax, r8
.tbl_got_tr:
    ; Collect CE_WIDTH of visible <th>/<td> children of first <tr> into g_tbl_col_spec[]
    mov ecx, [rax + NODE_FIRST_CHILD]
    xor esi, esi                ; col_i = 0
.tbl_col_loop:
    test ecx, ecx
    js .tbl_col_done
    cmp esi, 12
    jge .tbl_col_done
    movsxd r8, ecx
    shl r8, 7
    add r8, [rbx + LCTX_NODES]
    cmp dword [r8 + NODE_TYPE], NODE_ELEMENT
    jne .tbl_cn
    cmp byte [r8 + NODE_STYLE_DISPLAY], DISPLAY_NONE
    je .tbl_cn
    test dword [r8 + NODE_FLAGS], NFLAG_HIDDEN
    jnz .tbl_cn
    mov edi, [r8 + NODE_TAG_ID]
    cmp edi, TAG_TH
    je .tbl_c_add
    cmp edi, TAG_TD
    jne .tbl_cn
.tbl_c_add:
    push rcx
    push rsi
    push r8
    mov edi, ecx
    call css_get_ext
    pop r8
    pop rsi
    pop rcx
    xor edx, edx
    test rax, rax
    jz .tbl_c_st
    mov edx, [rax + CE_WIDTH]
.tbl_c_st:
    lea r9, [rel g_tbl_col_spec]
    mov [r9 + rsi * 4], edx
    inc esi
.tbl_cn:
    mov ecx, [r8 + NODE_NEXT_SIBLING]
    jmp .tbl_col_loop
.tbl_col_done:
    mov [rel g_tbl_col_cnt], esi
    jmp .check_box_bg
.tbl_ft_next:
    mov edx, [rax + NODE_NEXT_SIBLING]
    jmp .tbl_find_tr

    ; --- <tr> ---
.tag_tr:
    xor edi, edi
    call lay_flush_line
    ; CSS2.1 §17.5: table-row with height:0 !important collapses cleanly with zero visual output!
    mov r8, [rsp + 144]
    test r8, r8
    jz .tr_vis
    test dword [r8 + CE_POS_MASK], CEPM_HEIGHT_ZERO
    jnz .restore_ctx
.tr_vis:
    ; CSS2.1 §17.5.1: padding does not apply to table-row (<tr>)!
    mov dword [r13 + NODE_STYLE_P_TOP], 0
    mov dword [r13 + NODE_STYLE_P_BOT], 0
    mov dword [r13 + NODE_STYLE_P_LEFT], 0
    mov dword [r13 + NODE_STYLE_P_RIGHT], 0
    mov dword [rsp + 60], 1
    mov dword [rsp + 64], 0
    ; Propagate bgcolor from first <td> child if <tr> itself has no bg (e.g. HN orange header)
    test byte [r13 + NODE_STYLE_FLAGS], SFLAG_HAS_BG
    jnz .tr_chk_nested
    mov eax, [r13 + NODE_FIRST_CHILD]
    test eax, eax
    js .tr_chk_nested
    movsxd rcx, eax
    shl rcx, 7
    add rcx, [rbx + LCTX_NODES]
    test byte [rcx + NODE_STYLE_FLAGS], SFLAG_HAS_BG
    jz .tr_chk_nested
    mov edx, [rcx + NODE_STYLE_BG]
    mov [r13 + NODE_STYLE_BG], edx
    or byte [r13 + NODE_STYLE_FLAGS], SFLAG_HAS_BG
.tr_chk_nested:
    ; Check if wrapper table row (contains nested <table>) or content row
    mov edi, r12d
    call lay_tr_has_nested_table
    test eax, eax
    jnz .check_box_bg
    ; Content row: emit optional row bg/padding, then lay out cells side-by-side!
    mov dword [rsp + 112], 1    ; is_tr_row = 1
    jmp .check_box_bg

    ; --- <td> / <th> ---
.tag_th:
    mov dword [rbx + LCTX_BOLD], 1
.tag_td:
    ; If cell has colspan >= 2 and no children, add slight horizontal indent (for HN subtext rows)
    cmp dword [r13 + NODE_FIRST_CHILD], -1
    jne .td_has_kids
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel str_colspan]
    mov ecx, 7
    lea r8, [rsp + 72]
    lea r9, [rsp + 80]
    call lay_get_attr
    test eax, eax
    jz .restore_ctx
    add dword [rbx + LCTX_CUR_X], 24
    jmp .restore_ctx
.td_has_kids:
    ; Respect explicit <td align="center"> (e.g. Google search box cell)
    cmp byte [r13 + NODE_STYLE_ALIGN], ALIGN_CENTER
    jne .td_gap
    xor edi, edi
    call lay_flush_line
    mov dword [rbx + LCTX_ALIGN], ALIGN_CENTER
    mov dword [rsp + 60], 1
    jmp .walk_children
.td_gap:
    ; If we're already partway along a row, add clean cell gap (8px)
    mov eax, [rbx + LCTX_CUR_X]
    cmp eax, [rbx + LCTX_LEFT_X]
    jle .walk_children
    add dword [rbx + LCTX_CUR_X], 8
    jmp .walk_children

    ; --- <audio> (compact horizontal audio player controls bar) ---
.tag_audio:
    mov r8d, 380
    mov r9d, 40
    mov ecx, [rbx + LCTX_RIGHT_X]
    sub ecx, [rbx + LCTX_LEFT_X]
    cmp r8d, ecx
    jle .aud_emit
    mov r8d, ecx
.aud_emit:
    ; Background pill bar
    push r8
    push r9
    call lay_alloc_item
    pop r9
    pop r8
    test rax, rax
    jz .restore_ctx
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov esi, [rbx + LCTX_CUR_X]
    mov edx, [rbx + LCTX_CUR_Y]
    mov [rax + LITEM_X], esi
    mov [rax + LITEM_Y], edx
    mov [rax + LITEM_W], r8d
    mov [rax + LITEM_H], r9d
    mov dword [rax + LITEM_BG], 0xFF0D1117
    mov [rax + LITEM_NODE_IDX], r12d

    ; Progress bar track
    push r8
    push r9
    call lay_alloc_item
    pop r9
    pop r8
    test rax, rax
    jz .aud_lbl
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov esi, [rbx + LCTX_CUR_X]
    add esi, 12
    mov edx, [rbx + LCTX_CUR_Y]
    add edx, 29
    mov [rax + LITEM_X], esi
    mov [rax + LITEM_Y], edx
    lea ecx, [r8d - 24]
    mov [rax + LITEM_W], ecx
    mov dword [rax + LITEM_H], 4
    mov dword [rax + LITEM_BG], 0xFF1E293B
    mov [rax + LITEM_NODE_IDX], r12d

    ; Active blue progress indicator
    push r8
    push r9
    call lay_alloc_item
    pop r9
    pop r8
    test rax, rax
    jz .aud_lbl
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov esi, [rbx + LCTX_CUR_X]
    add esi, 12
    mov edx, [rbx + LCTX_CUR_Y]
    add edx, 29
    mov [rax + LITEM_X], esi
    mov [rax + LITEM_Y], edx
    mov ecx, r8d
    shr ecx, 2
    mov [rax + LITEM_W], ecx
    mov dword [rax + LITEM_H], 4
    mov dword [rax + LITEM_BG], 0xFF38BDF8
    mov [rax + LITEM_NODE_IDX], r12d
.aud_lbl:
    push r8
    push r9
    call lay_alloc_item
    pop r9
    pop r8
    test rax, rax
    jz .vid_adv
    mov dword [rax + LITEM_KIND], LKIND_TEXT
    mov esi, [rbx + LCTX_CUR_X]
    add esi, 12
    mov edx, [rbx + LCTX_CUR_Y]
    add edx, 8
    mov [rax + LITEM_X], esi
    mov [rax + LITEM_Y], edx
    lea ecx, [r8d - 24]
    mov [rax + LITEM_W], ecx
    mov dword [rax + LITEM_H], 16
    mov dword [rax + LITEM_FG], COL_CHROME_GREEN
    lea rcx, [rel str_audio_bar]
    mov [rax + LITEM_PTR], rcx
    mov dword [rax + LITEM_LEN], 33
    mov dword [rax + LITEM_FLAGS], LFLAG_BOLD
    mov [rax + LITEM_NODE_IDX], r12d
    jmp .vid_adv

    ; --- <video> (VP8 WebM player with play-bar overlay!) ---
.tag_video:
    mov r15d, [r13 + NODE_IMG_INDEX]
    ; Default video dimensions 320x200 (or from decoded ImageAsset / MSE frame / HTML attrs)
    mov r8d, 320
    mov r9d, 200
    test r15d, r15d
    jns .vid_img_dims
    ; Check if attached MSE stream has a decoded video frame with known dimensions
    push r8
    push r9
    mov edi, r12d
    call mse_find_by_node
    pop r9
    pop r8
    test eax, eax
    js .vid_attrs
    sub rsp, 32
    mov qword [rsp + 0], 0
    mov dword [rsp + 8], 0
    mov dword [rsp + 12], 0
    mov edi, eax
    lea rsi, [rsp + 0]
    lea rdx, [rsp + 8]
    lea rcx, [rsp + 12]
    call mse_get_video_frame
    test eax, eax
    jz .vid_mse_d_end
    mov eax, [rsp + 8]
    mov ecx, [rsp + 12]
    cmp eax, 16
    jl .vid_mse_d_end
    cmp ecx, 16
    jl .vid_mse_d_end
    mov r8d, eax
    mov r9d, ecx
.vid_mse_d_end:
    add rsp, 32
    jmp .vid_attrs
.vid_img_dims:
    mov rax, [rbx + LCTX_DOC]
    cmp r15d, [rax + DOC_IMAGE_COUNT]
    jge .vid_attrs
    mov rax, [rbx + LCTX_IMAGES]
    test rax, rax
    jz .vid_attrs
    imul rcx, r15, IMG_SIZE
    add rax, rcx
    cmp dword [rax + IMG_VALID], 0
    je .vid_attrs
    mov r8d, [rax + IMG_WIDTH]
    mov r9d, [rax + IMG_HEIGHT]
.vid_attrs:
    ; Check optional HTML width / height attributes
    push r8
    push r9
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel str_width]
    mov ecx, 5
    lea r8, [rsp + 72 + 16]
    lea r9, [rsp + 80 + 16]
    call lay_get_attr
    pop r9
    pop r8
    test eax, eax
    jz .vid_chk_h
    push r8
    push r9
    mov rdi, [rsp + 72 + 16]
    mov esi, [rsp + 80 + 16]
    lea rdx, [rsp + 96 + 16]
    call dec_to_i64
    pop r9
    pop r8
    mov rax, [rsp + 96]
    cmp rax, 32
    jl .vid_chk_h
    cmp rax, 1280
    jg .vid_chk_h
    mov r8d, eax
.vid_chk_h:
    push r8
    push r9
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel str_height]
    mov ecx, 6
    lea r8, [rsp + 72 + 16]
    lea r9, [rsp + 80 + 16]
    call lay_get_attr
    pop r9
    pop r8
    test eax, eax
    jz .vid_clamp
    push r8
    push r9
    mov rdi, [rsp + 72 + 16]
    mov esi, [rsp + 80 + 16]
    lea rdx, [rsp + 96 + 16]
    call dec_to_i64
    pop r9
    pop r8
    mov rax, [rsp + 96]
    cmp rax, 32
    jl .vid_clamp
    cmp rax, 1024
    jg .vid_clamp
    mov r9d, eax
.vid_clamp:
    mov ecx, [rbx + LCTX_RIGHT_X]
    sub ecx, [rbx + LCTX_LEFT_X]
    cmp r8d, ecx
    jle .vid_fit
    mov eax, r9d
    imul eax, ecx
    xor edx, edx
    div r8d
    test eax, eax
    jnz .vid_cl_nz
    mov eax, 1
.vid_cl_nz:
    mov r8d, ecx
    mov r9d, eax
.vid_fit:
    mov eax, [rbx + LCTX_CUR_X]
    cmp eax, [rbx + LCTX_LEFT_X]
    jle .vid_emit
    add eax, r8d
    cmp eax, [rbx + LCTX_RIGHT_X]
    jle .vid_emit
    push r8
    push r9
    xor edi, edi
    call lay_flush_line
    pop r9
    pop r8
.vid_emit:
    ; Emit video frame (LKIND_IMAGE if decoded, else dark screen rect)
    push r8
    push r9
    call lay_alloc_item
    pop r9
    pop r8
    test rax, rax
    jz .restore_ctx
    mov esi, [rbx + LCTX_CUR_X]
    mov edx, [rbx + LCTX_CUR_Y]
    mov [rax + LITEM_X], esi
    mov [rax + LITEM_Y], edx
    mov [rax + LITEM_W], r8d
    mov [rax + LITEM_H], r9d
    mov [rax + LITEM_NODE_IDX], r12d
    test r15d, r15d
    js .vid_chk_mse
    mov dword [rax + LITEM_KIND], LKIND_IMAGE
    mov [rax + LITEM_LEN], r15d
    jmp .vid_playbar
.vid_chk_mse:
    push rax
    push r8
    push r9
    mov edi, r12d
    call mse_find_by_node
    mov ecx, eax
    pop r9
    pop r8
    pop rax
    test ecx, ecx
    js .vid_placeholder
    mov dword [rax + LITEM_KIND], LKIND_MSE_VIDEO
    mov [rax + LITEM_LEN], ecx
    jmp .vid_playbar
.vid_placeholder:
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov dword [rax + LITEM_BG], 0xFF111827
.vid_playbar:
    ; Sleek dark play-bar overlay along bottom 22px of the video frame
    push r8
    push r9
    call lay_alloc_item
    pop r9
    pop r8
    test rax, rax
    jz .vid_adv
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov esi, [rbx + LCTX_CUR_X]
    mov edx, [rbx + LCTX_CUR_Y]
    add edx, r9d
    sub edx, 22
    mov [rax + LITEM_X], esi
    mov [rax + LITEM_Y], edx
    mov [rax + LITEM_W], r8d
    mov dword [rax + LITEM_H], 22
    mov dword [rax + LITEM_BG], 0xFF0D1117
    mov [rax + LITEM_NODE_IDX], r12d

    ; Register HKIND_VIDEO_PLAY hit region on bottom play bar
    push r8
    push r9
    mov edi, HKIND_VIDEO_PLAY
    mov esi, [rbx + LCTX_CUR_X]
    mov edx, [rbx + LCTX_CUR_Y]
    add edx, r9d
    sub edx, 22
    mov ecx, r8d
    mov r8d, 22
    mov r9d, r15d
    test r9d, r9d
    jns .vh_ok
    xor r9d, r9d
.vh_ok:
    call lay_add_hit
    pop r9
    pop r8

    ; Check if MP4 H.264 playback state is active for slot r15d
    sub rsp, 64
    mov edi, r15d
    test edi, edi
    jns .vm_call
    xor edi, edi
.vm_call:
    mov rsi, rsp
    call mp4_video_get_state
    test eax, eax
    jnz .vid_webm_lbl
    ; Draw sleek scrubber progress bar along top 3px of play bar!
    mov ecx, [rsp + 16]         ; dur_ms
    mov eax, [rsp + 12]         ; cur_ms
    push rax
    push rcx
    push r8
    push r9
    call lay_alloc_item
    pop r9
    pop r8
    pop rcx
    pop r10                     ; cur_ms
    test rax, rax
    jz .vid_mp4_txt
    mov r11, rax                ; preserve LayoutItem* across div ecx!
    mov dword [r11 + LITEM_KIND], LKIND_RECT
    mov esi, [rbx + LCTX_CUR_X]
    mov edx, [rbx + LCTX_CUR_Y]
    add edx, r9d
    sub edx, 22
    mov [r11 + LITEM_X], esi
    mov [r11 + LITEM_Y], edx
    mov edi, r8d
    test ecx, ecx
    jle .vsc_w
    mov eax, r10d
    imul eax, r8d
    xor edx, edx
    div ecx
    cmp eax, 8
    jge .vsc_clamp
    mov eax, 8
.vsc_clamp:
    cmp eax, r8d
    jle .vsc_set
    mov eax, r8d
.vsc_set:
    mov edi, eax
.vsc_w:
    mov [r11 + LITEM_W], edi
    mov dword [r11 + LITEM_H], 3
    mov dword [r11 + LITEM_BG], 0xFF58A6FF
    mov [r11 + LITEM_NODE_IDX], r12d
.vid_mp4_txt:
    mov r10d, [rsp + 0]         ; playing
    add rsp, 64
    push r8
    push r9
    push r10
    sub rsp, 8
    call lay_alloc_item
    add rsp, 8
    pop r10
    pop r9
    pop r8
    test rax, rax
    jz .vid_adv
    mov dword [rax + LITEM_KIND], LKIND_TEXT
    mov esi, [rbx + LCTX_CUR_X]
    add esi, 10
    mov edx, [rbx + LCTX_CUR_Y]
    add edx, r9d
    sub edx, 18
    mov [rax + LITEM_X], esi
    mov [rax + LITEM_Y], edx
    lea ecx, [r8d - 16]
    mov [rax + LITEM_W], ecx
    mov dword [rax + LITEM_H], 16
    mov dword [rax + LITEM_FG], COL_CHROME_GREEN
    lea rcx, [rel str_mp4_bar]
    test r10d, r10d
    jnz .vmp_lbl_ok
    lea rcx, [rel str_mp4_paused]
.vmp_lbl_ok:
    mov [rax + LITEM_PTR], rcx
    mov dword [rax + LITEM_LEN], 18
    mov dword [rax + LITEM_FLAGS], LFLAG_BOLD
    mov [rax + LITEM_NODE_IDX], r12d
    jmp .vid_adv

.vid_webm_lbl:
    add rsp, 64
    ; Play-bar label "> VP8 WebM (ASM)" in bright emerald green
    push r8
    push r9
    call lay_alloc_item
    pop r9
    pop r8
    test rax, rax
    jz .vid_adv
    mov dword [rax + LITEM_KIND], LKIND_TEXT
    mov esi, [rbx + LCTX_CUR_X]
    add esi, 10
    mov edx, [rbx + LCTX_CUR_Y]
    add edx, r9d
    sub edx, 19
    mov [rax + LITEM_X], esi
    mov [rax + LITEM_Y], edx
    lea ecx, [r8d - 16]
    mov [rax + LITEM_W], ecx
    mov dword [rax + LITEM_H], 16
    mov dword [rax + LITEM_FG], COL_CHROME_GREEN
    push rax
    push r8
    push r9
    mov edi, r12d
    call mse_find_by_node
    mov edx, eax
    pop r9
    pop r8
    pop rax
    test edx, edx
    js .vid_lbl_webm
    lea rcx, [rel str_mse_bar]
    mov [rax + LITEM_PTR], rcx
    mov dword [rax + LITEM_LEN], 21
    jmp .vid_lbl_done
.vid_lbl_webm:
    lea rcx, [rel str_video_bar]
    mov [rax + LITEM_PTR], rcx
    mov dword [rax + LITEM_LEN], 16
.vid_lbl_done:
    mov dword [rax + LITEM_FLAGS], LFLAG_BOLD
    mov [rax + LITEM_NODE_IDX], r12d

.vid_adv:
    mov eax, [rbx + LCTX_CUR_X]
    add eax, r8d
    cmp eax, [rbx + LCTX_LINE_MAX_X]
    jle .vid_cx
    mov [rbx + LCTX_LINE_MAX_X], eax
.vid_cx:
    add eax, 8
    mov [rbx + LCTX_CUR_X], eax
    lea eax, [r9d + 8]
    cmp eax, [rbx + LCTX_LINE_H]
    jle .restore_ctx
    mov [rbx + LCTX_LINE_H], eax
    jmp .restore_ctx

    ; --- Inline <svg> (pre-rasterized via svg_render_dom_node into NODE_IMG_INDEX) ---
.tag_svg:
    cmp dword [r13 + NODE_IMG_INDEX], 0
    jl .restore_ctx
    ; Fall through to .tag_img to emit LKIND_IMAGE with exact aspect-ratio scaling!

    ; --- <img> ---
.tag_img:
    mov r15d, [r13 + NODE_IMG_INDEX]
    test r15d, r15d
    jns .img_have_idx
    ; Check for inline data:image/png;base64,... or data:image/gif;base64,... src!
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel str_src]
    mov ecx, 3
    lea r8, [rsp + 72]
    lea r9, [rsp + 80]
    call lay_get_attr
    test eax, eax
    jz .img_alt_fallback
    mov rdi, [rsp + 72]
    mov esi, [rsp + 80]
    call lay_load_data_uri_image
    test eax, eax
    js .img_alt_fallback
    mov r15d, eax
    mov [r13 + NODE_IMG_INDEX], r15d
.img_have_idx:
    mov rax, [rbx + LCTX_DOC]
    cmp r15d, [rax + DOC_IMAGE_COUNT]
    jge .img_alt_fallback
    mov rax, [rbx + LCTX_IMAGES]
    test rax, rax
    jz .img_alt_fallback
    imul rcx, r15, IMG_SIZE
    add rax, rcx                ; ImageAsset*
    cmp dword [rax + IMG_VALID], 0
    je .img_alt_fallback
    mov r8d, [rax + IMG_WIDTH]  ; iw
    mov r9d, [rax + IMG_HEIGHT] ; ih
    test r8d, r8d
    jle .img_alt_fallback
    test r9d, r9d
    jle .img_alt_fallback

    ; Check optional HTML width/height attributes
    push r8
    push r9
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel str_width]
    mov ecx, 5
    lea r8, [rsp + 72 + 16]
    lea r9, [rsp + 80 + 16]
    call lay_get_attr
    pop r9
    pop r8
    test eax, eax
    jz .img_chk_clamp
    push r8
    push r9
    mov rdi, [rsp + 72 + 16]
    mov esi, [rsp + 80 + 16]
    lea rdx, [rsp + 96 + 16]
    call dec_to_i64
    pop r9
    pop r8
    mov rax, [rsp + 96]
    cmp rax, 1
    jl .img_chk_clamp
    cmp rax, 2048
    jg .img_chk_clamp
    ; Scale ih proportionally if width attribute set: ih = ih * attr_w / iw
    mov r10d, eax
    mov eax, r9d
    imul eax, r10d
    xor edx, edx
    div r8d
    test eax, eax
    jnz .img_h_nz
    mov eax, 1
.img_h_nz:
    mov r8d, r10d
    mov r9d, eax

.img_chk_clamp:
    mov r10, [rsp + 144]
    call lay_img_box            ; margin / padding / border sizes -> g_imgbox
    ; Honor CSS explicit CE_WIDTH / CE_HEIGHT (preserving aspect ratio when one axis is auto!)
    mov r10, [rsp + 144]
    test r10, r10
    jz .img_chk_vp
    mov ecx, [r10 + CE_WIDTH]
    mov esi, [r10 + CE_HEIGHT]
    ; box-sizing: border-box -> explicit width / height include padding + border
    test dword [r13 + NODE_FLAGS], NFLAG_BOX_BORDER
    jz .img_bs_done
    test ecx, ecx
    jle .img_bs_h
    sub ecx, [rel g_imgbox + 16]
    cmp ecx, 1
    jge .img_bs_h
    mov ecx, 1
.img_bs_h:
    test esi, esi
    jle .img_bs_done
    sub esi, [rel g_imgbox + 20]
    cmp esi, 1
    jge .img_bs_done
    mov esi, 1
.img_bs_done:
    cmp ecx, 0
    jg .img_css_w
    jl .img_css_wpct
    test esi, esi
    jle .img_chk_vp
    jmp .img_css_honly
.img_css_wpct:
    ; Negative CE_WIDTH = percentage * -100 (e.g. -10000 = 100% of containing width)
    neg ecx
    mov eax, [rbx + LCTX_RIGHT_X]
    sub eax, [rbx + LCTX_LEFT_X]
    imul eax, ecx
    mov ecx, 10000
    xor edx, edx
    div ecx
    cmp eax, 1
    jge .img_wp_ok
    mov eax, 1
.img_wp_ok:
    test dword [r13 + NODE_FLAGS], NFLAG_BOX_BORDER
    jz .img_wp_set
    sub eax, [rel g_imgbox + 16]
    cmp eax, 1
    jge .img_wp_set
    mov eax, 1
.img_wp_set:
    mov ecx, eax
    jmp .img_css_w
.img_css_honly:
    ; width: auto, height: explicit -> iw = max(1, iw * CE_HEIGHT / ih), ih = CE_HEIGHT
    mov eax, r8d
    imul eax, esi
    xor edx, edx
    div r9d
    cmp eax, 1
    jge .img_cw_ok
    mov eax, 1
.img_cw_ok:
    mov r8d, eax
    mov r9d, esi
    jmp .img_chk_vp
.img_css_w:
    test esi, esi
    jg .img_css_both
    ; width: explicit, height: auto -> ih = max(1, ih * CE_WIDTH / iw), iw = CE_WIDTH
    mov eax, r9d
    imul eax, ecx
    xor edx, edx
    div r8d
    cmp eax, 1
    jge .img_ch_ok
    mov eax, 1
.img_ch_ok:
    mov r8d, ecx
    mov r9d, eax
    jmp .img_chk_vp
.img_css_both:
    mov r8d, ecx
    mov r9d, esi

.img_chk_vp:
    ; Clamp iw to available viewport width preserving aspect ratio
    mov ecx, [rbx + LCTX_RIGHT_X]
    sub ecx, [rbx + LCTX_LEFT_X]
    cmp r8d, ecx
    jle .img_fit_line
    mov eax, r9d
    imul eax, ecx
    xor edx, edx
    div r8d
    test eax, eax
    jnz .img_cl_nz
    mov eax, 1
.img_cl_nz:
    mov r8d, ecx
    mov r9d, eax

.img_fit_line:
    mov eax, [rbx + LCTX_CUR_X]
    cmp eax, [rbx + LCTX_LEFT_X]
    jle .img_emit
    add eax, r8d
    add eax, [rel g_imgbox + 8]
    cmp eax, [rbx + LCTX_RIGHT_X]
    jle .img_emit
    push r8
    push r9
    xor edi, edi
    call lay_flush_line
    pop r9
    pop r8

.img_emit:
    ; Box background (under a transparent image) and uniform border, painted before the image
    test byte [r13 + NODE_STYLE_FLAGS], SFLAG_HAS_BG
    jz .img_bdr
    push r8
    push r9
    call lay_alloc_item
    pop r9
    pop r8
    test rax, rax
    jz .img_bdr
    mov dword [rax + LITEM_KIND], LKIND_RECT
    call .img_box_geom
    mov ecx, [r13 + NODE_STYLE_BG]
    mov [rax + LITEM_BG], ecx
    mov [rax + LITEM_NODE_IDX], r12d
    movzx ecx, byte [r13 + NODE_STYLE_RADIUS]
    test ecx, ecx
    jz .img_bdr
    shl ecx, 8
    or ecx, LFLAG_ROUNDED
    mov [rax + LITEM_FLAGS], ecx
.img_bdr:
    mov r10, [rsp + 144]
    test r10, r10
    jz .img_do_emit
    mov ecx, [r10 + CE_BT_W]
    test ecx, ecx
    jle .img_do_emit
    cmp ecx, [r10 + CE_BR_W]
    jne .img_do_emit            ; shortcut: only a uniform border is drawn, no per-side borders
    cmp ecx, [r10 + CE_BB_W]
    jne .img_do_emit
    cmp ecx, [r10 + CE_BL_W]
    jne .img_do_emit
    mov edi, [r10 + CE_BT_COL]
    test edi, 0xFF000000
    jz .img_do_emit
    cmp edi, [r10 + CE_BR_COL]
    jne .img_do_emit
    cmp edi, [r10 + CE_BB_COL]
    jne .img_do_emit
    cmp edi, [r10 + CE_BL_COL]
    jne .img_do_emit
    push r8
    push r9
    push rcx
    push rdi
    call lay_alloc_item
    pop rdi
    pop rcx
    pop r9
    pop r8
    test rax, rax
    jz .img_do_emit
    mov dword [rax + LITEM_KIND], LKIND_RECT_OUTLINE
    call .img_box_geom
    mov [rax + LITEM_FG], edi
    mov [rax + LITEM_NODE_IDX], r12d
    cmp ecx, 15
    jle .img_bw_ok
    mov ecx, 15
.img_bw_ok:
    shl ecx, 16
    movzx esi, byte [r13 + NODE_STYLE_RADIUS]
    test esi, esi
    jz .img_bw_set
    shl esi, 8
    or ecx, esi
    or ecx, LFLAG_ROUNDED
.img_bw_set:
    mov [rax + LITEM_FLAGS], ecx
    jmp .img_do_emit
.img_box_geom:
    ; rax = item: X/Y/W/H of the padding+border box (margin excluded)
    mov edx, [rbx + LCTX_CUR_X]
    add edx, [rel g_imgbox + 24]
    mov [rax + LITEM_X], edx
    mov edx, [rbx + LCTX_CUR_Y]
    add edx, [rel g_imgbox + 28]
    mov [rax + LITEM_Y], edx
    lea edx, [r8d]
    add edx, [rel g_imgbox + 16]
    mov [rax + LITEM_W], edx
    lea edx, [r9d]
    add edx, [rel g_imgbox + 20]
    mov [rax + LITEM_H], edx
    ret
.img_do_emit:
    push r8
    push r9
    call lay_alloc_item
    pop r9
    pop r8
    test rax, rax
    jz .restore_ctx
    mov dword [rax + LITEM_KIND], LKIND_IMAGE
    mov esi, [rbx + LCTX_CUR_X]
    add esi, [rel g_imgbox + 0]
    mov edx, [rbx + LCTX_CUR_Y]
    add edx, [rel g_imgbox + 4]
    ; CSS2.1 inline baseline alignment: when font-size is large (e.g. font: 20em in Acid2),
    ; place inline image on the line baseline (cur_y + ascent - img_h)!
    mov ecx, [rbx + LCTX_FONT_PX]
    cmp ecx, 32
    jle .img_y_ok
    imul ecx, 4
    shr ecx, 2                  ; approx ascent = font_px * 0.8 (use 4/5)
    mov ecx, [rbx + LCTX_FONT_PX]
    imul ecx, 4
    push rax
    push rdx
    mov eax, ecx
    xor edx, edx
    mov ecx, 5
    div ecx
    mov ecx, eax                ; ascent_px
    pop rdx
    pop rax
    sub ecx, r9d                ; baseline_offset = ascent - img_h
    test ecx, ecx
    jle .img_y_ok
    add edx, ecx
.img_y_ok:
    mov [rax + LITEM_X], esi
    mov [rax + LITEM_Y], edx
    mov [rax + LITEM_W], r8d
    mov [rax + LITEM_H], r9d
    mov [rax + LITEM_LEN], r15d     ; image index
    mov [rax + LITEM_NODE_IDX], r12d
    movzx ecx, byte [r13 + NODE_STYLE_RADIUS]
    test ecx, ecx
    jz .img_chk_link
    shl ecx, 8
    or ecx, LFLAG_ROUNDED
    mov [rax + LITEM_FLAGS], ecx

.img_chk_link:
    ; Register HKIND_LINK if inside <a>
    mov ecx, [rbx + LCTX_LINK_NODE]
    test ecx, ecx
    js .img_adv
    push r8
    push r9
    mov edi, HKIND_LINK
    ; esi=x, edx=y
    mov r10d, r8d
    mov r11d, r9d
    mov ecx, r10d
    mov r8d, r11d
    mov r9d, [rbx + LCTX_LINK_NODE]
    call lay_add_hit
    pop r9
    pop r8

.img_adv:
    mov eax, [rbx + LCTX_CUR_X]
    add eax, r8d
    add eax, [rel g_imgbox + 8]
    cmp eax, [rbx + LCTX_LINE_MAX_X]
    jle .img_cx
    mov [rbx + LCTX_LINE_MAX_X], eax
.img_cx:
    add eax, 4
    mov [rbx + LCTX_CUR_X], eax
    lea eax, [r9d + 4]
    add eax, [rel g_imgbox + 12]
    cmp eax, [rbx + LCTX_LINE_H]
    jle .restore_ctx
    mov [rbx + LCTX_LINE_H], eax
    jmp .restore_ctx

.img_alt_fallback:
    ; Show alt text only if non-empty (skips invisible spacer GIFs)
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel str_alt]
    mov ecx, 3
    lea r8, [rsp + 72]
    lea r9, [rsp + 80]
    call lay_get_attr
    test eax, eax
    jz .restore_ctx
    cmp dword [rsp + 80], 0
    jle .restore_ctx
    mov dword [rbx + LCTX_FG], COL_TEXT_MUTED
    mov rdi, [rsp + 72]
    mov esi, [rsp + 80]
    mov edx, r12d
    call lay_flow_text
    jmp .restore_ctx

    ; --- <canvas> ---
.tag_canvas:
    ; Default dimensions: 300 x 150
    mov dword [rsp + 116], 300  ; cw
    mov dword [rsp + 120], 150  ; ch
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel str_width]
    mov ecx, 5
    lea r8, [rsp + 72]
    lea r9, [rsp + 80]
    call lay_get_attr
    test eax, eax
    jz .cv_attr_h
    mov rdi, [rsp + 72]
    mov esi, [rsp + 80]
    lea rdx, [rsp + 96]
    call dec_to_i64
    mov rax, [rsp + 96]
    cmp rax, 1
    jl .cv_attr_h
    cmp rax, 2048
    jg .cv_attr_h
    mov [rsp + 116], eax
.cv_attr_h:
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel str_height]
    mov ecx, 6
    lea r8, [rsp + 72]
    lea r9, [rsp + 80]
    call lay_get_attr
    test eax, eax
    jz .cv_lookup
    mov rdi, [rsp + 72]
    mov esi, [rsp + 80]
    lea rdx, [rsp + 96]
    call dec_to_i64
    mov rax, [rsp + 96]
    cmp rax, 1
    jl .cv_lookup
    cmp rax, 2048
    jg .cv_lookup
    mov [rsp + 120], eax
.cv_lookup:
    movsxd rdi, r12d
    call canvas_find_by_node
    test rax, rax
    jns .cv_got_id
    movsxd rdi, r12d
    mov esi, [rsp + 116]
    mov edx, [rsp + 120]
    call canvas_create
    test rax, rax
    js .restore_ctx
.cv_got_id:
    mov r15d, eax               ; canvas_id
    ; Query live canvas dimensions (in case JS created/resized it)
    mov qword [rsp + 72], 0
    mov dword [rsp + 80], 0
    mov dword [rsp + 84], 0
    movsxd rdi, r15d
    lea rsi, [rsp + 72]
    lea rdx, [rsp + 80]
    lea rcx, [rsp + 84]
    call canvas_get_info
    test rax, rax
    js .cv_dims_ok
    cmp dword [rsp + 80], 0
    jle .cv_dims_ok
    cmp dword [rsp + 84], 0
    jle .cv_dims_ok
    mov eax, [rsp + 80]
    mov [rsp + 116], eax
    mov eax, [rsp + 84]
    mov [rsp + 120], eax
.cv_dims_ok:
    mov r8d, [rsp + 116]        ; disp_w
    mov r9d, [rsp + 120]        ; disp_h
    ; Clamp disp_w to available viewport width preserving aspect ratio
    mov ecx, [rbx + LCTX_RIGHT_X]
    sub ecx, [rbx + LCTX_LEFT_X]
    cmp r8d, ecx
    jle .cv_fit_line
    mov eax, r9d
    imul eax, ecx
    xor edx, edx
    div r8d
    test eax, eax
    jnz .cv_cl_nz
    mov eax, 1
.cv_cl_nz:
    mov r8d, ecx
    mov r9d, eax
.cv_fit_line:
    mov eax, [rbx + LCTX_CUR_X]
    cmp eax, [rbx + LCTX_LEFT_X]
    jle .cv_emit
    add eax, r8d
    cmp eax, [rbx + LCTX_RIGHT_X]
    jle .cv_emit
    push r8
    push r9
    xor edi, edi
    call lay_flush_line
    pop r9
    pop r8
.cv_emit:
    push r8
    push r9
    call lay_alloc_item
    pop r9
    pop r8
    test rax, rax
    jz .restore_ctx
    mov dword [rax + LITEM_KIND], LKIND_CANVAS
    mov esi, [rbx + LCTX_CUR_X]
    mov edx, [rbx + LCTX_CUR_Y]
    mov [rax + LITEM_X], esi
    mov [rax + LITEM_Y], edx
    mov [rax + LITEM_W], r8d
    mov [rax + LITEM_H], r9d
    mov [rax + LITEM_LEN], r15d     ; canvas_id
    mov [rax + LITEM_NODE_IDX], r12d
    mov eax, [rbx + LCTX_CUR_X]
    add eax, r8d
    cmp eax, [rbx + LCTX_LINE_MAX_X]
    jle .cv_cx
    mov [rbx + LCTX_LINE_MAX_X], eax
.cv_cx:
    add eax, 4
    mov [rbx + LCTX_CUR_X], eax
    lea eax, [r9d + 4]
    cmp eax, [rbx + LCTX_LINE_H]
    jle .restore_ctx
    mov [rbx + LCTX_LINE_H], eax
    jmp .restore_ctx

    ; --- <input> ---
.tag_input:
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel str_type]
    mov ecx, 4
    lea r8, [rsp + 72]
    lea r9, [rsp + 80]
    call lay_get_attr
    test eax, eax
    jz .input_text_box

    ; Check type == "hidden"
    mov rdi, [rsp + 72]
    mov esi, [rsp + 80]
    lea rdx, [rel str_hidden]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .restore_ctx

    ; Check type == "checkbox" or "radio" -> draw compact 14x14 control instead of 440px text box
    mov rdi, [rsp + 72]
    mov esi, [rsp + 80]
    lea rdx, [rel str_checkbox]
    mov ecx, 8
    call str_eq_ci
    test eax, eax
    jnz .input_chk_box
    mov rdi, [rsp + 72]
    mov esi, [rsp + 80]
    lea rdx, [rel str_radio]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .input_chk_box
    jmp .input_chk_sub

.input_chk_box:
    call lay_alloc_item
    test rax, rax
    jz .restore_ctx
    mov dword [rax + LITEM_KIND], LKIND_RECT_OUTLINE
    mov esi, [rbx + LCTX_CUR_X]
    mov edx, [rbx + LCTX_CUR_Y]
    add edx, 3
    mov [rax + LITEM_X], esi
    mov [rax + LITEM_Y], edx
    mov dword [rax + LITEM_W], 13
    mov dword [rax + LITEM_H], 13
    mov dword [rax + LITEM_FG], COL_BORDER_LIGHT
    mov [rax + LITEM_NODE_IDX], r12d
    add dword [rbx + LCTX_CUR_X], 18
    mov eax, [rbx + LCTX_CUR_X]
    cmp eax, [rbx + LCTX_LINE_MAX_X]
    jle .icb_lh
    mov [rbx + LCTX_LINE_MAX_X], eax
.icb_lh:
    cmp dword [rbx + LCTX_LINE_H], 20
    jge .restore_ctx
    mov dword [rbx + LCTX_LINE_H], 20
    jmp .restore_ctx

.input_chk_sub:

    ; Check type == "submit", "button", or "reset"
    mov rdi, [rsp + 72]
    mov esi, [rsp + 80]
    lea rdx, [rel str_submit]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .input_submit_btn

    mov rdi, [rsp + 72]
    mov esi, [rsp + 80]
    lea rdx, [rel str_button]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .input_submit_btn

    mov rdi, [rsp + 72]
    mov esi, [rsp + 80]
    lea rdx, [rel str_reset]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .input_submit_btn
    jmp .input_text_box

.input_submit_btn:
    ; Label from "value" attr (trim spaces; fallback "Submit" if empty)
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel str_value]
    mov ecx, 5
    lea r8, [rsp + 72]
    lea r9, [rsp + 80]
    call lay_get_attr
    test eax, eax
    jz .isb_fallback
    mov rsi, [rsp + 72]
    mov ecx, [rsp + 80]
.isb_tl:
    test ecx, ecx
    jle .isb_fallback
    cmp byte [rsi], ' '
    ja .isb_tr
    inc rsi
    dec ecx
    jmp .isb_tl
.isb_tr:
    test ecx, ecx
    jle .isb_fallback
    cmp byte [rsi + rcx - 1], ' '
    ja .isb_store
    dec ecx
    jmp .isb_tr
.isb_store:
    mov [rsp + 72], rsi
    mov [rsp + 80], ecx
    jmp .isb_has_lbl
.isb_fallback:
    lea rax, [rel str_default_submit]
    mov [rsp + 72], rax
    mov dword [rsp + 80], 6
.isb_has_lbl:
    ; Respect CSS background & foreground
    mov r14d, COL_BTN_LIGHT_BG
    mov r15d, COL_TEXT_DEFAULT
    test byte [r13 + NODE_STYLE_FLAGS], SFLAG_HAS_BG
    jz .isb_fg_chk
    mov r14d, [r13 + NODE_STYLE_BG]
.isb_fg_chk:
    test byte [r13 + NODE_STYLE_FLAGS], SFLAG_HAS_FG
    jz .isb_measure
    mov r15d, [r13 + NODE_STYLE_FG]
.isb_measure:
    ; Measure actual value text width via fb_measure_text_styled + horizontal padding (never clip!)
    call lay_get_text_params    ; eax=px_size, edx=style_flags
    mov [rsp + 116], eax        ; btn_px
    mov [rsp + 120], edx        ; btn_tstyle
    mov rdi, [rsp + 72]
    mov esi, [rsp + 80]
    mov ecx, edx
    mov edx, eax
    call fb_measure_text_styled
    mov ecx, [r13 + NODE_STYLE_P_LEFT]
    add ecx, [r13 + NODE_STYLE_P_RIGHT]
    cmp ecx, 28
    jge .isb_pad_ok
    mov ecx, 28
.isb_pad_ok:
    add eax, ecx                ; text_w + horiz_pad
    cmp eax, 64
    jge .isb_min_ok
    mov eax, 64
.isb_min_ok:
    ; Honor explicit CSS width if wider than text
    mov r8, [rsp + 144]
    test r8, r8
    jz .isb_clamp_vp
    push rax
    mov rdi, r8
    mov esi, [rbx + LCTX_RIGHT_X]
    sub esi, [rbx + LCTX_LEFT_X]
    call lay_resolve_width
    mov ecx, eax
    pop rax
    cmp ecx, eax
    jle .isb_clamp_vp
    mov eax, ecx
.isb_clamp_vp:
    mov ecx, [rbx + LCTX_RIGHT_X]
    sub ecx, [rbx + LCTX_LEFT_X]
    cmp eax, ecx
    jle .isb_h
    mov eax, ecx
.isb_h:
    mov r10d, eax               ; bw
    mov r11d, 32                ; bh
    mov r8, [rsp + 144]
    test r8, r8
    jz .isb_blk_chk
    mov ecx, [r8 + CE_HEIGHT]
    cmp ecx, 22
    jl .isb_blk_chk
    cmp ecx, 64
    jg .isb_blk_chk
    mov r11d, ecx
.isb_blk_chk:
    ; Flush before if display:block
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_BLOCK
    jne .isb_wrap
    push r10
    push r11
    xor edi, edi
    call lay_flush_line
    pop r11
    pop r10
    jmp .isb_emit
.isb_wrap:
    ; Wrap to next line if doesn't fit cleanly on current line
    mov ecx, [rbx + LCTX_CUR_X]
    cmp ecx, [rbx + LCTX_LEFT_X]
    jle .isb_emit
    add ecx, [r13 + NODE_STYLE_M_LEFT]
    add ecx, r10d
    cmp ecx, [rbx + LCTX_RIGHT_X]
    jle .isb_emit
    push r10
    push r11
    xor edi, edi
    call lay_flush_line
    pop r11
    pop r10
.isb_emit:
    mov eax, [r13 + NODE_STYLE_M_LEFT]
    test eax, eax
    jle .isb_alloc
    add [rbx + LCTX_CUR_X], eax
.isb_alloc:
    push r10
    push r11
    call lay_alloc_item
    pop r11
    pop r10
    test rax, rax
    jz .restore_ctx
    mov dword [rax + LITEM_KIND], LKIND_BUTTON
    mov esi, [rbx + LCTX_CUR_X]
    mov edx, [rbx + LCTX_CUR_Y]
    mov [rax + LITEM_X], esi
    mov [rax + LITEM_Y], edx
    mov [rax + LITEM_W], r10d
    mov [rax + LITEM_H], r11d
    mov [rax + LITEM_FG], r15d
    mov [rax + LITEM_BG], r14d
    mov ecx, [rsp + 120]        ; btn_tstyle
    mov [rax + LITEM_TEXT_STYLE], ecx
    mov rcx, [rsp + 72]
    mov [rax + LITEM_PTR], rcx
    mov ecx, [rsp + 80]
    mov [rax + LITEM_LEN], ecx
    movzx ecx, byte [r13 + NODE_STYLE_RADIUS]
    test ecx, ecx
    jnz .isb_rad_ok
    mov ecx, 6
.isb_rad_ok:
    shl ecx, 8
    or ecx, LFLAG_ROUNDED
    mov [rax + LITEM_FLAGS], ecx
    mov [rax + LITEM_NODE_IDX], r12d

    push r10
    push r11
    mov edi, HKIND_BUTTON
    mov ecx, r10d
    mov r8d, r11d
    mov r9d, r12d
    call lay_add_hit
    pop r11
    pop r10

    mov eax, [rbx + LCTX_CUR_X]
    add eax, r10d
    cmp eax, [rbx + LCTX_LINE_MAX_X]
    jle .isb_cx
    mov [rbx + LCTX_LINE_MAX_X], eax
.isb_cx:
    mov ecx, [r13 + NODE_STYLE_M_RIGHT]
    cmp ecx, 8
    jge .isb_mr_ok
    mov ecx, 8
.isb_mr_ok:
    add eax, ecx
    mov [rbx + LCTX_CUR_X], eax
    lea eax, [r11d + 8]
    cmp eax, [rbx + LCTX_LINE_H]
    jle .isb_after_blk
    mov [rbx + LCTX_LINE_H], eax
.isb_after_blk:
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_BLOCK
    jne .restore_ctx
    xor edi, edi
    call lay_flush_line
    jmp .restore_ctx

.input_text_box:
    ; Respect CSS width first, else HTML size attr, else sensible min(avail_w, 420)
    mov eax, [rbx + LCTX_RIGHT_X]
    sub eax, [rbx + LCTX_LEFT_X] ; avail_w
    mov r14d, eax
    mov r15d, 420
    cmp r15d, r14d
    jle .itb_def_ok
    mov r15d, r14d
.itb_def_ok:
    mov r8, [rsp + 144]
    test r8, r8
    jz .itb_chk_size
    mov rdi, r8
    mov esi, r14d
    call lay_resolve_width
    test eax, eax
    jle .itb_chk_size
    test dword [r13 + NODE_FLAGS], NFLAG_BOX_BORDER
    jnz .itb_css_w_set
    add eax, [r13 + NODE_STYLE_P_LEFT]
    add eax, [r13 + NODE_STYLE_P_RIGHT]
    mov r8, [rsp + 144]
    add eax, [r8 + CE_BL_W]
    add eax, [r8 + CE_BR_W]
.itb_css_w_set:
    mov r15d, eax
    jmp .itb_cvp

.itb_chk_size:
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel str_size]
    mov ecx, 4
    lea r8, [rsp + 72]
    lea r9, [rsp + 80]
    call lay_get_attr
    test eax, eax
    jz .itb_cvp
    mov rdi, [rsp + 72]
    mov esi, [rsp + 80]
    lea rdx, [rsp + 96]
    call dec_to_i64
    mov rax, [rsp + 96]
    cmp rax, 4
    jl .itb_cvp
    shl rax, 3                  ; size * 8
    cmp eax, 120
    jge .itb_s_max
    mov eax, 120
.itb_s_max:
    cmp eax, 480
    jle .itb_s_set
    mov eax, 480
.itb_s_set:
    mov r15d, eax

.itb_cvp:
    cmp r15d, 48
    jge .itb_cvp2
    mov r15d, 48
.itb_cvp2:
    cmp r15d, r14d
    jle .itb_height
    mov r15d, r14d

.itb_height:
    mov r10d, 32                ; default bordered input height
    mov r8, [rsp + 144]
    test r8, r8
    jz .itb_blk_chk
    mov eax, [r8 + CE_HEIGHT]
    cmp eax, 18
    jl .itb_nat_h
    cmp eax, 64
    jg .itb_nat_h
    mov r10d, eax
    jmp .itb_blk_chk
.itb_nat_h:
    ; Borderless <input> inside styled wrapper (e.g. Go to file): size to line-height + padding (26..30px)!
    mov ecx, [r8 + CE_BT_W]
    or ecx, [r8 + CE_BB_W]
    test ecx, ecx
    jnz .itb_blk_chk
    mov eax, [r8 + CE_LINE_HEIGHT]
    test eax, eax
    jg .itb_nh_add
    mov eax, [r8 + CE_FONT_SIZE]
    test eax, eax
    jg .itb_nh_fs
    mov eax, 14
.itb_nh_fs:
    add eax, 6
.itb_nh_add:
    add eax, [r13 + NODE_STYLE_P_TOP]
    add eax, [r13 + NODE_STYLE_P_BOT]
    cmp eax, 24
    jge .itb_nh_max
    mov eax, 24
.itb_nh_max:
    cmp eax, 32
    jle .itb_nh_set
    mov eax, 32
.itb_nh_set:
    mov r10d, eax
.itb_blk_chk:
    mov [rsp + 116], r10d       ; save inp_h
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_BLOCK
    jne .itb_wrap
    xor edi, edi
    call lay_flush_line
    mov eax, [r13 + NODE_STYLE_M_TOP]
    test eax, eax
    jle .itb_placeholder
    add [rbx + LCTX_CUR_Y], eax
    jmp .itb_placeholder

.itb_wrap:
    mov eax, [rbx + LCTX_CUR_X]
    cmp eax, [rbx + LCTX_LEFT_X]
    jle .itb_placeholder
    add eax, [r13 + NODE_STYLE_M_LEFT]
    add eax, r15d
    cmp eax, [rbx + LCTX_RIGHT_X]
    jle .itb_placeholder
    xor edi, edi
    call lay_flush_line

.itb_placeholder:
    mov qword [rsp + 72], 0
    mov dword [rsp + 80], 0
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel str_placeholder]
    mov ecx, 11
    lea r8, [rsp + 72]
    lea r9, [rsp + 80]
    call lay_get_attr

    mov eax, [r13 + NODE_STYLE_M_LEFT]
    test eax, eax
    jle .itb_alloc
    add [rbx + LCTX_CUR_X], eax
.itb_alloc:
    call lay_alloc_item
    test rax, rax
    jz .restore_ctx
    mov dword [rax + LITEM_KIND], LKIND_INPUT
    mov esi, [rbx + LCTX_CUR_X]
    mov edx, [rbx + LCTX_CUR_Y]
    mov [rax + LITEM_X], esi
    mov [rax + LITEM_Y], edx
    mov [rax + LITEM_W], r15d
    mov r8d, [rsp + 116]        ; inp_h
    mov [rax + LITEM_H], r8d
    mov ecx, COL_TEXT_DEFAULT
    test byte [r13 + NODE_STYLE_FLAGS], SFLAG_HAS_FG
    jz .itb_fg_st
    mov ecx, [r13 + NODE_STYLE_FG]
.itb_fg_st:
    mov [rax + LITEM_FG], ecx
    mov ecx, COL_WHITE
    test byte [r13 + NODE_STYLE_FLAGS], SFLAG_HAS_BG
    jz .itb_bg_st
    mov ecx, [r13 + NODE_STYLE_BG]
.itb_bg_st:
    mov [rax + LITEM_BG], ecx
    mov rcx, [rsp + 72]
    mov [rax + LITEM_PTR], rcx
    mov ecx, [rsp + 80]
    mov [rax + LITEM_LEN], ecx
    movzx ecx, byte [r13 + NODE_STYLE_RADIUS]
    test ecx, ecx
    jnz .itb_rad_ok
    mov ecx, 6
.itb_rad_ok:
    shl ecx, 8
    or ecx, LFLAG_ROUNDED
    mov [rax + LITEM_FLAGS], ecx
    mov [rax + LITEM_NODE_IDX], r12d

    mov edi, HKIND_INPUT
    mov ecx, r15d
    ; esi=x, edx=y, r8d=inp_h
    mov r9d, r12d
    call lay_add_hit

    mov eax, [rbx + LCTX_CUR_X]
    add eax, r15d
    cmp eax, [rbx + LCTX_LINE_MAX_X]
    jle .itb_cx
    mov [rbx + LCTX_LINE_MAX_X], eax
.itb_cx:
    mov ecx, [r13 + NODE_STYLE_M_RIGHT]
    cmp ecx, 8
    jge .itb_mr_ok
    mov ecx, 8
.itb_mr_ok:
    add eax, ecx
    mov [rbx + LCTX_CUR_X], eax
    mov eax, [rsp + 116]
    cmp eax, [rbx + LCTX_LINE_H]
    jle .itb_after_blk
    mov [rbx + LCTX_LINE_H], eax
.itb_after_blk:
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_BLOCK
    jne .restore_ctx
    xor edi, edi
    call lay_flush_line
    mov eax, [r13 + NODE_STYLE_M_BOT]
    test eax, eax
    jle .restore_ctx
    add [rbx + LCTX_CUR_Y], eax
    jmp .restore_ctx

    ; --- <select> (compact form dropdown with first <option> text + caret) ---
.tag_select:
    mov qword [rsp + 72], 0
    mov dword [rsp + 80], 0
    mov edi, r12d
    lea rsi, [rsp + 72]
    lea rdx, [rsp + 80]
    xor ecx, ecx
    call lay_find_first_text_deep
    ; Compute width: CSS width or measured first option + 36 (clamped 90..min(260, avail_w))
    mov r14d, [rbx + LCTX_RIGHT_X]
    sub r14d, [rbx + LCTX_LEFT_X]
    mov r15d, 130
    cmp dword [rsp + 80], 0
    jle .sel_chk_cssw
    call lay_get_text_params
    mov ecx, edx
    mov edx, eax
    mov rdi, [rsp + 72]
    mov esi, [rsp + 80]
    call fb_measure_text_styled
    add eax, 36
    cmp eax, 90
    jge .sel_wmax
    mov eax, 90
.sel_wmax:
    cmp eax, 260
    jle .sel_wset
    mov eax, 260
.sel_wset:
    mov r15d, eax
.sel_chk_cssw:
    mov r8, [rsp + 144]
    test r8, r8
    jz .sel_clamp
    mov rdi, r8
    mov esi, r14d
    call lay_resolve_width
    test eax, eax
    jle .sel_clamp
    mov r15d, eax
.sel_clamp:
    cmp r15d, r14d
    jle .sel_wrap
    mov r15d, r14d
.sel_wrap:
    mov eax, [rbx + LCTX_CUR_X]
    cmp eax, [rbx + LCTX_LEFT_X]
    jle .sel_emit
    add eax, r15d
    cmp eax, [rbx + LCTX_RIGHT_X]
    jle .sel_emit
    xor edi, edi
    call lay_flush_line
.sel_emit:
    ; Rounded background fill
    call lay_alloc_item
    test rax, rax
    jz .restore_ctx
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov esi, [rbx + LCTX_CUR_X]
    mov edx, [rbx + LCTX_CUR_Y]
    mov [rax + LITEM_X], esi
    mov [rax + LITEM_Y], edx
    mov [rax + LITEM_W], r15d
    mov dword [rax + LITEM_H], 30
    mov ecx, COL_WHITE
    test byte [r13 + NODE_STYLE_FLAGS], SFLAG_HAS_BG
    jz .sel_bg_st
    mov ecx, [r13 + NODE_STYLE_BG]
.sel_bg_st:
    mov [rax + LITEM_BG], ecx
    mov dword [rax + LITEM_FLAGS], (4 << 8) | LFLAG_ROUNDED
    mov [rax + LITEM_NODE_IDX], r12d
    ; Border outline
    call lay_alloc_item
    test rax, rax
    jz .sel_txt
    mov dword [rax + LITEM_KIND], LKIND_RECT_OUTLINE
    mov esi, [rbx + LCTX_CUR_X]
    mov edx, [rbx + LCTX_CUR_Y]
    mov [rax + LITEM_X], esi
    mov [rax + LITEM_Y], edx
    mov [rax + LITEM_W], r15d
    mov dword [rax + LITEM_H], 30
    mov dword [rax + LITEM_FG], COL_BORDER_LIGHT
    mov [rax + LITEM_NODE_IDX], r12d
.sel_txt:
    cmp dword [rsp + 80], 0
    jle .sel_caret
    mov rdi, [rsp + 72]
    mov esi, [rsp + 80]
    xor edx, edx
    lea ecx, [r15d - 28]
    call lay_fit_text_len
    test eax, eax
    jle .sel_caret
    push rax
    sub rsp, 8
    call lay_alloc_item
    add rsp, 8
    pop rcx                     ; fit_len
    test rax, rax
    jz .sel_caret
    mov dword [rax + LITEM_KIND], LKIND_TEXT
    mov esi, [rbx + LCTX_CUR_X]
    add esi, 8
    mov edx, [rbx + LCTX_CUR_Y]
    add edx, 7
    mov [rax + LITEM_X], esi
    mov [rax + LITEM_Y], edx
    lea edi, [r15d - 28]
    mov [rax + LITEM_W], edi
    mov dword [rax + LITEM_H], 16
    mov edi, [rbx + LCTX_FG]
    mov [rax + LITEM_FG], edi
    mov dword [rax + LITEM_BG], 14
    mov rdi, [rsp + 72]
    mov [rax + LITEM_PTR], rdi
    mov [rax + LITEM_LEN], ecx
    mov [rax + LITEM_NODE_IDX], r12d
.sel_caret:
    call lay_alloc_item
    test rax, rax
    jz .sel_adv
    mov dword [rax + LITEM_KIND], LKIND_TEXT
    mov esi, [rbx + LCTX_CUR_X]
    add esi, r15d
    sub esi, 16
    mov edx, [rbx + LCTX_CUR_Y]
    add edx, 7
    mov [rax + LITEM_X], esi
    mov [rax + LITEM_Y], edx
    mov dword [rax + LITEM_W], 10
    mov dword [rax + LITEM_H], 16
    mov dword [rax + LITEM_FG], COL_TEXT_MUTED
    mov dword [rax + LITEM_BG], 12
    lea rcx, [rel str_v_caret]
    mov [rax + LITEM_PTR], rcx
    mov dword [rax + LITEM_LEN], 1
    mov [rax + LITEM_NODE_IDX], r12d
.sel_adv:
    mov eax, [rbx + LCTX_CUR_X]
    add eax, r15d
    cmp eax, [rbx + LCTX_LINE_MAX_X]
    jle .sel_cx
    mov [rbx + LCTX_LINE_MAX_X], eax
.sel_cx:
    add eax, 8
    mov [rbx + LCTX_CUR_X], eax
    cmp dword [rbx + LCTX_LINE_H], 36
    jge .restore_ctx
    mov dword [rbx + LCTX_LINE_H], 36
    jmp .restore_ctx

    ; --- <textarea> (compact multi-line editable form box) ---
.tag_textarea:
    mov r14d, [rbx + LCTX_RIGHT_X]
    sub r14d, [rbx + LCTX_LEFT_X]
    mov r15d, 320
    cmp r15d, r14d
    jle .ta_css
    mov r15d, r14d
.ta_css:
    mov r10d, 76                ; default textarea height
    mov r8, [rsp + 144]
    test r8, r8
    jz .ta_wrap
    push r10
    mov rdi, r8
    mov esi, r14d
    call lay_resolve_width
    pop r10
    test eax, eax
    jle .ta_h
    mov r15d, eax
    cmp r15d, r14d
    jle .ta_h
    mov r15d, r14d
.ta_h:
    mov r8, [rsp + 144]
    mov eax, [r8 + CE_HEIGHT]
    cmp eax, 36
    jl .ta_wrap
    cmp eax, 300
    jg .ta_wrap
    mov r10d, eax
.ta_wrap:
    mov [rsp + 116], r10d
    mov eax, [rbx + LCTX_CUR_X]
    cmp eax, [rbx + LCTX_LEFT_X]
    jle .ta_emit
    add eax, r15d
    cmp eax, [rbx + LCTX_RIGHT_X]
    jle .ta_emit
    xor edi, edi
    call lay_flush_line
.ta_emit:
    mov qword [rsp + 72], 0
    mov dword [rsp + 80], 0
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel str_placeholder]
    mov ecx, 11
    lea r8, [rsp + 72]
    lea r9, [rsp + 80]
    call lay_get_attr
    test eax, eax
    jnz .ta_alloc
    mov edi, r12d
    lea rsi, [rsp + 72]
    lea rdx, [rsp + 80]
    xor ecx, ecx
    call lay_find_first_text_deep
.ta_alloc:
    call lay_alloc_item
    test rax, rax
    jz .restore_ctx
    mov dword [rax + LITEM_KIND], LKIND_INPUT
    mov esi, [rbx + LCTX_CUR_X]
    mov edx, [rbx + LCTX_CUR_Y]
    mov [rax + LITEM_X], esi
    mov [rax + LITEM_Y], edx
    mov [rax + LITEM_W], r15d
    mov r8d, [rsp + 116]
    mov [rax + LITEM_H], r8d
    mov dword [rax + LITEM_FG], COL_TEXT_DEFAULT
    mov dword [rax + LITEM_BG], COL_WHITE
    mov rcx, [rsp + 72]
    mov [rax + LITEM_PTR], rcx
    mov ecx, [rsp + 80]
    mov [rax + LITEM_LEN], ecx
    mov dword [rax + LITEM_FLAGS], (6 << 8) | LFLAG_ROUNDED
    mov [rax + LITEM_NODE_IDX], r12d

    mov edi, HKIND_INPUT
    mov ecx, r15d
    mov r9d, r12d
    call lay_add_hit

    mov eax, [rbx + LCTX_CUR_X]
    add eax, r15d
    cmp eax, [rbx + LCTX_LINE_MAX_X]
    jle .ta_cx
    mov [rbx + LCTX_LINE_MAX_X], eax
.ta_cx:
    add eax, 8
    mov [rbx + LCTX_CUR_X], eax
    mov eax, [rsp + 116]
    add eax, 8
    cmp eax, [rbx + LCTX_LINE_H]
    jle .restore_ctx
    mov [rbx + LCTX_LINE_H], eax
    jmp .restore_ctx

    ; --- <button>: Real Styled Container (NO fake blue pill, NO hardcoded "Button" text!) ---
.tag_button:
    ; Check if author CSS already gave this button a background, gradient, or border
    movzx eax, byte [r13 + NODE_STYLE_FLAGS]
    test al, (SFLAG_HAS_BG | SFLAG_HAS_BORDER)
    jnz .btn_styled
    mov r8, [rsp + 144]
    test r8, r8
    jz .btn_chk_txt
    test byte [r8 + CE_EXTRA_FLAGS], (CEEF_GRAD_LINEAR | CEEF_GRAD_RADIAL)
    jnz .btn_styled
    mov ecx, [r8 + CE_BT_W]
    or ecx, [r8 + CE_BR_W]
    or ecx, [r8 + CE_BB_W]
    or ecx, [r8 + CE_BL_W]
    test ecx, ecx
    jnz .btn_styled
.btn_chk_txt:
    ; Unstyled button: subtle neutral light box ONLY if it has real text; transparent for icon-only buttons!
    mov edi, r12d
    xor esi, esi
    xor edx, edx
    xor ecx, ecx
    call lay_find_first_text_deep
    test eax, eax
    jz .btn_styled
    mov dword [rsp + 336], 1    ; is_unstyled_text_btn = 1
.btn_styled:
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_BLOCK
    je .generic_block
    jmp .inline_block_walk

    ; --- Generic Block Element ---
.generic_block:
    xor edi, edi
    call lay_flush_line
    movzx ecx, byte [r13 + NODE_STYLE_ALIGN]
    test ecx, ecx
    jz .gb_flags
    mov [rbx + LCTX_ALIGN], ecx
.gb_flags:
    mov dword [rsp + 60], 1
    mov edi, [r13 + NODE_STYLE_M_TOP]
    mov esi, [rsp + 152]
    or esi, [rsp + 240]
    or esi, [rsp + 124]
    call lay_apply_mtop_and_clear
    mov eax, [r13 + NODE_STYLE_M_BOT]
    mov [rsp + 64], eax

    ; CSS2.1 §9.5: Normal-flow block boxes with explicit width, background, or border
    ; NEVER shift their border edge past floats; only plain auto-width text blocks inset!
.gb_flt_check:
    cmp dword [rsp + 152], 0
    jne .gb_margins
    test byte [r13 + NODE_STYLE_FLAGS], (SFLAG_HAS_BG | SFLAG_HAS_BORDER)
    jnz .gb_margins
    mov r8, [rsp + 144]
    test r8, r8
    jz .gb_flt_inset
    mov eax, [r8 + CE_WIDTH]
    or eax, [r8 + CE_BL_W]
    or eax, [r8 + CE_BR_W]
    or eax, [r8 + CE_BT_W]
    or eax, [r8 + CE_BB_W]
    test eax, eax
    jnz .gb_margins
.gb_flt_inset:
    mov eax, [rbx + LCTX_CUR_Y]
    mov ecx, [rel g_flt_left_w]
    test ecx, ecx
    jz .gb_chk_rflt
    cmp eax, [rel g_flt_left_end_y]
    jge .gb_chk_rflt
    mov edx, [rbx + LCTX_LEFT_X]
    add edx, ecx
    lea esi, [edx + 80]
    cmp esi, [rbx + LCTX_RIGHT_X]
    jg .gb_chk_rflt
    mov [rbx + LCTX_LEFT_X], edx
    mov [rbx + LCTX_CUR_X], edx
    mov [rbx + LCTX_LINE_MAX_X], edx
.gb_chk_rflt:
    mov ecx, [rel g_flt_right_w]
    test ecx, ecx
    jz .gb_margins
    cmp eax, [rel g_flt_right_end_y]
    jge .gb_margins
    mov edx, [rbx + LCTX_RIGHT_X]
    sub edx, ecx
    mov esi, [rbx + LCTX_LEFT_X]
    add esi, 80
    cmp edx, esi
    jl .gb_margins
    mov [rbx + LCTX_RIGHT_X], edx

.gb_margins:
    ; Apply left/right margins (signed, allowing negative margins!)
    ; Skip if floated (already applied in float setup) or inline-block
    cmp dword [rsp + 152], 0
    jne .gb_explicit_w
    cmp dword [rsp + 244], 0
    jne .gb_explicit_w
    mov eax, [r13 + NODE_STYLE_M_LEFT]
    mov ecx, [r13 + NODE_STYLE_M_RIGHT]
    mov edx, [rbx + LCTX_LEFT_X]
    add edx, eax
    mov esi, [rbx + LCTX_RIGHT_X]
    sub esi, ecx
    ; Only enforce minimum width if positive margins crushed an auto-width box
    mov r8, [rsp + 144]
    test r8, r8
    jz .gb_m_chk
    cmp dword [r8 + CE_WIDTH], 0
    jne .gb_m_set
.gb_m_chk:
    lea edi, [edx + 16]
    cmp edi, esi
    jg .gb_explicit_w
.gb_m_set:
    mov [rbx + LCTX_LEFT_X], edx
    mov [rbx + LCTX_RIGHT_X], esi
    mov [rbx + LCTX_CUR_X], edx
    mov [rbx + LCTX_LINE_MAX_X], edx

.gb_explicit_w:
    ; Honor CSS explicit width (px or percentage, clamped by min/max-width) & margin:auto!
    cmp dword [rsp + 152], 0
    jne .check_box_bg
    cmp dword [rsp + 244], 0
    jne .check_box_bg
    mov r8, [rsp + 144]
    test r8, r8
    jz .check_box_bg
    mov esi, [rbx + LCTX_RIGHT_X]
    sub esi, [rbx + LCTX_LEFT_X] ; avail_w
    mov rdi, r8
    push rsi
    call lay_resolve_width      ; eax = resolved content px (0 if auto)
    pop rsi
    test eax, eax
    jle .check_box_bg
    ; If content-box (default), add horizontal padding & left/right borders to box width
    test dword [r13 + NODE_FLAGS], NFLAG_BOX_BORDER
    jnz .gb_ew_auto
    add eax, [r13 + NODE_STYLE_P_LEFT]
    add eax, [r13 + NODE_STYLE_P_RIGHT]
    add eax, [r8 + CE_BL_W]
    add eax, [r8 + CE_BR_W]
.gb_ew_auto:
    ; Handle margin: auto horizontal centering (CEPM_MARGIN_AUTO or CEEF_ML_AUTO/CEEF_MR_AUTO)!
    cmp eax, esi
    jge .gb_ew_set
    movzx ecx, byte [r8 + CE_EXTRA_FLAGS]
    test dword [r8 + CE_POS_MASK], CEPM_MARGIN_AUTO
    jnz .gb_ew_center
    test ecx, CEEF_ML_AUTO
    jz .gb_ew_set
    test ecx, CEEF_MR_AUTO
    jnz .gb_ew_center
    ; margin-left: auto ONLY -> push flush right!
    mov edx, esi
    sub edx, eax
    jmp .gb_ew_apply_dx
.gb_ew_center:
    mov edx, esi
    sub edx, eax
    sar edx, 1
.gb_ew_apply_dx:
    add [rbx + LCTX_LEFT_X], edx
    mov ecx, [rbx + LCTX_LEFT_X]
    mov [rbx + LCTX_CUR_X], ecx
    mov [rbx + LCTX_LINE_MAX_X], ecx
.gb_ew_set:
    mov ecx, [rbx + LCTX_LEFT_X]
    add ecx, eax
    mov [rbx + LCTX_RIGHT_X], ecx

.check_box_bg:
    mov ecx, [rbx + LCTX_CUR_Y]
    mov [rsp + 56], ecx         ; box_start_y
    mov ecx, [rbx + LCTX_LEFT_X]
    mov [rsp + 192], ecx        ; box_x0
    mov edi, [rbx + LCTX_RIGHT_X]
    sub edi, ecx
    mov [rsp + 196], edi        ; box_w

    ; If positioned (relative/absolute/fixed), establish containing block for abs descendants!
    ; Even for static boxes, propagate definite CE_HEIGHT into LCTX_CB_H so height:100% chains resolve!
    test dword [r13 + NODE_FLAGS], (NFLAG_POS_REL | NFLAG_POS_ABS | NFLAG_POS_FIXED)
    jnz .set_pos_cb
    mov r8, [rsp + 144]
    test r8, r8
    jz .chk_body_box
    mov eax, [r8 + CE_HEIGHT]
    test eax, eax
    jz .chk_body_box
    jg .scb_px
    ; Percentage height on static box -> resolve against parent LCTX_CB_H ([rsp + 212])!
    neg eax
    mov edx, [rsp + 212]
    test edx, edx
    jle .chk_body_box
    imul eax, edx
    xor edx, edx
    mov ecx, 10000
    div ecx
    test eax, eax
    jle .chk_body_box
.scb_px:
    test dword [r13 + NODE_FLAGS], NFLAG_BOX_BORDER
    jz .scb_st
    sub eax, [r13 + NODE_STYLE_P_TOP]
    sub eax, [r13 + NODE_STYLE_P_BOT]
    sub eax, [r8 + CE_BT_W]
    sub eax, [r8 + CE_BB_W]
    test eax, eax
    jns .scb_st
    xor eax, eax
.scb_st:
    mov [rbx + LCTX_CB_H], eax
    jmp .chk_body_box

.set_pos_cb:
    mov eax, [rsp + 192]
    mov r8, [rsp + 144]
    test r8, r8
    jz .cb_no_bl
    add eax, [r8 + CE_BL_W]
.cb_no_bl:
    mov [rbx + LCTX_CB_X], eax
    mov eax, [rsp + 56]
    test r8, r8
    jz .cb_no_bt
    add eax, [r8 + CE_BT_W]
.cb_no_bt:
    mov [rbx + LCTX_CB_Y], eax
    mov eax, [rsp + 196]
    test r8, r8
    jz .cb_w_st
    sub eax, [r8 + CE_BL_W]
    sub eax, [r8 + CE_BR_W]
.cb_w_st:
    mov [rbx + LCTX_CB_W], eax
    mov eax, 0
    test r8, r8
    jz .cb_h_st
    mov eax, [r8 + CE_HEIGHT]
    test eax, eax
    jg .cb_h_st
    jz .cb_h_zero
    ; Resolve percentage height against parent CB_H ([rsp + 212]) for nested height:100% children!
    neg eax
    mov edx, [rsp + 212]
    test edx, edx
    jle .cb_h_zero
    imul eax, edx
    xor edx, edx
    mov ecx, 10000
    div ecx
    jmp .cb_h_st
.cb_h_zero:
    ; Fall back to CE_MIN_H (e.g. min-height: 32px on relative input wrappers) for top: 50% abs icons,
    ; or preserve parent fixed-height bar CB_H (<= 128px) for static-flow height:100% chains inside pos:rel!
    xor eax, eax
    mov r8, [rsp + 144]
    test r8, r8
    jz .cb_h_st
    mov ecx, [r8 + CE_MIN_H]
    test ecx, ecx
    jg .cb_h_use_c
    test dword [r13 + NODE_FLAGS], NFLAG_POS_REL
    jz .cb_h_st
    mov ecx, [rsp + 212]
    test ecx, ecx
    jle .cb_h_st
    cmp ecx, 128
    jg .cb_h_st
.cb_h_use_c:
    mov eax, ecx
.cb_h_st:
    mov [rbx + LCTX_CB_H], eax

.chk_body_box:
    ; Skip TAG_BODY box UNLESS body has explicit width or border (like Acid1!)
    cmp r14d, TAG_BODY
    jne .chk_any_box
    mov r8, [rsp + 144]
    test r8, r8
    jz .walk_children
    mov eax, [r8 + CE_WIDTH]
    mov ecx, [r8 + CE_BT_W]
    or ecx, [r8 + CE_BR_W]
    or ecx, [r8 + CE_BB_W]
    or ecx, [r8 + CE_BL_W]
    or eax, ecx
    jz .walk_children

.chk_any_box:
    movzx eax, byte [r13 + NODE_STYLE_FLAGS]
    mov ecx, [r13 + NODE_FLAGS]
    mov r8, [rsp + 144]
    mov edx, 0
    test r8, r8
    jz .cab_test
    mov edx, [r8 + CE_BG_URL_LEN]
    or edx, [r8 + CE_BT_W]
    or edx, [r8 + CE_BR_W]
    or edx, [r8 + CE_BB_W]
    or edx, [r8 + CE_BL_W]
    or edx, [r8 + CE_HEIGHT]
    or edx, [r8 + CE_MIN_H]
    or edx, [r8 + CE_MAX_H]
    movzx esi, byte [r8 + CE_EXTRA_FLAGS]
    and esi, (CEEF_GRAD_LINEAR | CEEF_GRAD_RADIAL)
    or edx, esi
    mov esi, [r8 + CE_POS_MASK]
    and esi, CEPM_HAS_MASK
    or edx, esi
.cab_test:
    cmp dword [rsp + 336], 0
    jne .emit_box_bg
    test al, (SFLAG_HAS_BG | SFLAG_HAS_BORDER)
    jnz .emit_box_bg
    test ecx, (NFLAG_HAS_SHADOW | NFLAG_OVERFLOW_HIDDEN)
    jnz .emit_box_bg
    test edx, edx
    jz .box_pad_no_bg

.emit_box_bg:
    ; Optional CSS3 box-shadow (LKIND_BOX_SHADOW painted via fb_draw_box_shadow BEFORE background!)
    test dword [r13 + NODE_FLAGS], NFLAG_HAS_SHADOW
    jz .chk_real_bg
    mov r9, [rsp + 144]
    test r9, r9
    jz .chk_real_bg
    push rax
    push r9
    call lay_alloc_item
    mov r8, rax
    pop r9
    pop rax
    test r8, r8
    jz .chk_real_bg
    mov [rsp + 136], edx        ; shadow_item_idx
    mov dword [r8 + LITEM_KIND], LKIND_BOX_SHADOW
    mov ecx, [rbx + LCTX_LEFT_X]
    mov [r8 + LITEM_X], ecx
    mov esi, [rbx + LCTX_CUR_Y]
    mov [r8 + LITEM_Y], esi
    mov edi, [rbx + LCTX_RIGHT_X]
    sub edi, ecx
    mov [r8 + LITEM_W], edi
    mov dword [r8 + LITEM_H], 0
    mov ecx, [r9 + CE_SHADOW_COL]
    test ecx, ecx
    jnz .sh_col_ok
    mov ecx, 0x33000000
.sh_col_ok:
    mov [r8 + LITEM_FG], ecx
    mov ecx, [r9 + CE_SHADOW_SPREAD]
    mov [r8 + LITEM_BG], ecx
    mov ecx, [r9 + CE_SHADOW_X]
    mov [r8 + 32], ecx          ; PTR_lo = sx
    mov ecx, [r9 + CE_SHADOW_Y]
    mov [r8 + 36], ecx          ; PTR_hi = sy
    mov ecx, [r9 + CE_SHADOW_BLUR]
    mov [r8 + LITEM_LEN], ecx
    mov [r8 + LITEM_NODE_IDX], r12d
    xor edi, edi
    movzx ecx, byte [r13 + NODE_STYLE_RADIUS]
    test ecx, ecx
    jz .sh_chk_inset
    shl ecx, 8
    or edi, ecx
    or edi, LFLAG_ROUNDED
.sh_chk_inset:
    test dword [r9 + CE_POS_MASK], CEPM_SHADOW_INSET
    jz .sh_set_fl
    or edi, LFLAG_SHADOW_INSET
.sh_set_fl:
    mov [r8 + LITEM_FLAGS], edi

.chk_real_bg:
    ; Check CSS4 linear-gradient / radial-gradient BEFORE solid background!
    mov r9, [rsp + 144]
    test r9, r9
    jz .chk_solid_bg
    movzx ecx, byte [r9 + CE_EXTRA_FLAGS]
    test ecx, (CEEF_GRAD_LINEAR | CEEF_GRAD_RADIAL)
    jz .chk_solid_bg
    push rax
    push r9
    push rcx
    call lay_alloc_item
    mov r8, rax
    pop rcx
    pop r9
    pop rax
    test r8, r8
    jz .chk_bg_image
    mov [rsp + 48], edx         ; box_item_idx
    test ecx, CEEF_GRAD_LINEAR
    jz .emit_grad_rad
    mov dword [r8 + LITEM_KIND], LKIND_GRADIENT_LIN
    mov ecx, [r9 + CE_GRAD_ANGLE]
    mov [r8 + LITEM_LEN], ecx
    jmp .emit_grad_common
.emit_grad_rad:
    mov dword [r8 + LITEM_KIND], LKIND_GRADIENT_RAD
.emit_grad_common:
    mov ecx, [rbx + LCTX_LEFT_X]
    mov [r8 + LITEM_X], ecx
    mov esi, [rbx + LCTX_CUR_Y]
    mov [r8 + LITEM_Y], esi
    mov edi, [rbx + LCTX_RIGHT_X]
    sub edi, ecx
    mov [r8 + LITEM_W], edi
    mov dword [r8 + LITEM_H], 0
    mov ecx, [r9 + CE_GRAD_COL1]
    mov [r8 + LITEM_FG], ecx
    mov ecx, [r9 + CE_GRAD_COL2]
    mov [r8 + LITEM_BG], ecx
    mov [r8 + LITEM_NODE_IDX], r12d
    movzx ecx, byte [r13 + NODE_STYLE_RADIUS]
    test ecx, ecx
    jz .chk_bg_image
    shl ecx, 8
    or ecx, LFLAG_ROUNDED
    mov [r8 + LITEM_FLAGS], ecx
    jmp .chk_bg_image

.chk_solid_bg:
    ; CSS mask-image: NEVER paint an opaque solid rectangle when mask-image is active!
    mov r9, [rsp + 144]
    test r9, r9
    jz .chk_solid_bg_go
    test dword [r9 + CE_POS_MASK], CEPM_HAS_MASK
    jnz .chk_bg_image
.chk_solid_bg_go:
    test al, SFLAG_HAS_BG
    jz .chk_unstyled_btn_bg
    push rax
    call lay_alloc_item
    mov r8, rax
    pop rax
    test r8, r8
    jz .chk_bg_image
    mov [rsp + 48], edx
    mov dword [r8 + LITEM_KIND], LKIND_RECT
    mov ecx, [rbx + LCTX_LEFT_X]
    mov [r8 + LITEM_X], ecx
    mov esi, [rbx + LCTX_CUR_Y]
    mov [r8 + LITEM_Y], esi
    mov edi, [rbx + LCTX_RIGHT_X]
    sub edi, ecx
    mov [r8 + LITEM_W], edi
    mov dword [r8 + LITEM_H], 0
    mov ecx, [r13 + NODE_STYLE_BG]
    mov [r8 + LITEM_BG], ecx
    mov [r8 + LITEM_NODE_IDX], r12d
    movzx ecx, byte [r13 + NODE_STYLE_RADIUS]
    test ecx, ecx
    jz .chk_bg_image
    shl ecx, 8
    or ecx, LFLAG_ROUNDED
    mov [r8 + LITEM_FLAGS], ecx
    jmp .chk_bg_image

.chk_unstyled_btn_bg:
    cmp dword [rsp + 336], 0
    je .chk_bg_image
    push rax
    call lay_alloc_item
    mov r8, rax
    pop rax
    test r8, r8
    jz .chk_bg_image
    mov [rsp + 48], edx
    mov dword [r8 + LITEM_KIND], LKIND_RECT
    mov ecx, [rbx + LCTX_LEFT_X]
    mov [r8 + LITEM_X], ecx
    mov esi, [rbx + LCTX_CUR_Y]
    mov [r8 + LITEM_Y], esi
    mov edi, [rbx + LCTX_RIGHT_X]
    sub edi, ecx
    mov [r8 + LITEM_W], edi
    mov dword [r8 + LITEM_H], 0
    mov dword [r8 + LITEM_BG], COL_BTN_LIGHT_BG
    mov dword [r8 + LITEM_FLAGS], (6 << 8) | LFLAG_ROUNDED
    mov [r8 + LITEM_NODE_IDX], r12d
    ; Subtle 1px light border for unstyled text button
    push rax
    call lay_alloc_item
    mov r8, rax
    pop rax
    test r8, r8
    jz .chk_bg_image
    mov [rsp + 52], edx
    mov dword [r8 + LITEM_KIND], LKIND_RECT_OUTLINE
    mov ecx, [rbx + LCTX_LEFT_X]
    mov [r8 + LITEM_X], ecx
    mov esi, [rbx + LCTX_CUR_Y]
    mov [r8 + LITEM_Y], esi
    mov edi, [rbx + LCTX_RIGHT_X]
    sub edi, ecx
    mov [r8 + LITEM_W], edi
    mov dword [r8 + LITEM_H], 0
    mov dword [r8 + LITEM_FG], COL_BORDER_LIGHT
    mov [r8 + LITEM_NODE_IDX], r12d

.chk_bg_image:
    ; Optional CSS mask-image / -webkit-mask-image (external or data:image/svg+xml)!
    mov r9, [rsp + 144]
    test r9, r9
    jz .chk_box_bdr
    test dword [r9 + CE_POS_MASK], CEPM_HAS_MASK
    jz .chk_bg_url
    mov ecx, [r9 + CE_MASK_IMG_IDX]
    test ecx, ecx
    jg .mi_have_idx
    ; Try inline data: URI decode (e.g. data:image/svg+xml,...)
    cmp dword [r9 + CE_MASK_URL_LEN], 0
    jle .chk_box_bdr
    push rax
    push r9
    mov rdi, [r9 + CE_MASK_URL_PTR]
    mov esi, [r9 + CE_MASK_URL_LEN]
    call lay_load_data_uri_image
    pop r9
    mov ecx, eax
    pop rax
    test ecx, ecx
    js .chk_box_bdr             ; mask failed to load -> omit solid square cleanly!
    jmp .mi_emit
.mi_have_idx:
    dec ecx                     ; CE_MASK_IMG_IDX stores img_idx + 1
.mi_emit:
    push rax
    push r9
    push rcx
    call lay_alloc_item
    pop rcx                     ; img_idx
    pop r9
    mov r8, rax
    pop rax
    test r8, r8
    jz .chk_box_bdr
    mov [rsp + 188], edx        ; reuse bg_img_idx so width/height gets patched cleanly!
    mov dword [r8 + LITEM_KIND], LKIND_MASK_IMAGE
    ; Inset CSS mask-image by element horizontal padding (preserving ecx = img_idx!)
    mov eax, [rbx + LCTX_RIGHT_X]
    sub eax, [rbx + LCTX_LEFT_X]
    mov edi, [rbx + LCTX_LEFT_X]
    mov r10d, [r13 + NODE_STYLE_P_LEFT]
    mov r11d, [r13 + NODE_STYLE_P_RIGHT]
    add r11d, r10d
    cmp eax, r11d
    jle .mi_box_raw
    test r11d, r11d
    jle .mi_box_raw
    add edi, r10d
    sub eax, r11d
.mi_box_raw:
    mov [r8 + LITEM_X], edi
    mov esi, [rbx + LCTX_CUR_Y]
    mov [r8 + LITEM_Y], esi
    mov [r8 + LITEM_W], eax
    mov dword [r8 + LITEM_H], 0
    mov [r8 + LITEM_LEN], ecx   ; img_idx
    ; Tint color = element background-color (fallback foreground color if bg alpha==0)
    mov edi, [r13 + NODE_STYLE_BG]
    test edi, 0xFF000000
    jnz .mi_tint_ok
    mov edi, [r13 + NODE_STYLE_FG]
    test edi, 0xFF000000
    jnz .mi_tint_ok
    mov edi, 0xFF202122
.mi_tint_ok:
    mov [r8 + LITEM_FG], edi
    mov [r8 + LITEM_NODE_IDX], r12d
    jmp .chk_box_bdr

.chk_bg_url:
    ; Optional CSS background-image: url(data:...)!
    cmp dword [r9 + CE_BG_URL_LEN], 0
    jle .chk_box_bdr
    push rax
    push r9
    mov rdi, [r9 + CE_BG_URL_PTR]
    mov esi, [r9 + CE_BG_URL_LEN]
    call lay_load_data_uri_image
    pop r9
    mov ecx, eax
    pop rax
    test ecx, ecx
    js .chk_box_bdr
    push rax
    push r9
    push rcx
    call lay_alloc_item
    pop rcx                     ; img_idx
    pop r9
    mov r8, rax
    pop rax
    test r8, r8
    jz .chk_box_bdr
    mov [rsp + 188], edx        ; bg_img_idx
    mov dword [r8 + LITEM_KIND], LKIND_BG_IMAGE
    mov edi, [rbx + LCTX_LEFT_X]
    mov [r8 + LITEM_X], edi
    mov esi, [rbx + LCTX_CUR_Y]
    mov [r8 + LITEM_Y], esi
    mov edi, [rbx + LCTX_RIGHT_X]
    sub edi, [rbx + LCTX_LEFT_X]
    mov [r8 + LITEM_W], edi
    mov dword [r8 + LITEM_H], 0
    mov [r8 + LITEM_LEN], ecx
    mov edi, [r9 + CE_BG_POS_X]
    mov [r8 + LITEM_FG], edi
    mov edi, [r9 + CE_BG_POS_Y]
    mov [r8 + LITEM_BG], edi
    mov edi, [r9 + CE_POS_MASK]
    and edi, (CEPM_BG_FIXED | CEPM_BG_NOREPEAT)
    mov [r8 + LITEM_FLAGS], edi
    mov [r8 + LITEM_NODE_IDX], r12d

.chk_box_bdr:
    ; Check if per-side borders are specified on CssExt!
    mov r9, [rsp + 144]
    test r9, r9
    jz .legacy_bdr
    mov ecx, [r9 + CE_BT_W]
    or ecx, [r9 + CE_BR_W]
    or ecx, [r9 + CE_BB_W]
    or ecx, [r9 + CE_BL_W]
    test ecx, ecx
    jz .legacy_bdr

    ; Uniform 4-side rounded border (border-radius > 0): emit crisp LKIND_RECT_OUTLINE with LFLAG_ROUNDED!
    movzx esi, byte [r13 + NODE_STYLE_RADIUS]
    test esi, esi
    jz .per_side_bdr
    mov ecx, [r9 + CE_BT_W]
    test ecx, ecx
    jle .per_side_bdr
    cmp ecx, [r9 + CE_BR_W]
    jne .per_side_bdr
    cmp ecx, [r9 + CE_BB_W]
    jne .per_side_bdr
    cmp ecx, [r9 + CE_BL_W]
    jne .per_side_bdr
    mov edi, [r9 + CE_BT_COL]
    test edi, 0xFF000000
    jz .per_side_bdr
    cmp edi, [r9 + CE_BR_COL]
    jne .per_side_bdr
    cmp edi, [r9 + CE_BB_COL]
    jne .per_side_bdr
    cmp edi, [r9 + CE_BL_COL]
    jne .per_side_bdr
    push r9
    push rcx
    push rdi
    push rsi
    call lay_alloc_item
    pop rsi                     ; radius
    pop rdi                     ; border_col
    pop rcx                     ; border_w
    pop r9
    test rax, rax
    jz .box_pad
    mov [rsp + 52], edx         ; border_item_idx (height/width patched cleanly in .ac_block!)
    mov dword [rax + LITEM_KIND], LKIND_RECT_OUTLINE
    mov edx, [rsp + 192]
    mov [rax + LITEM_X], edx
    mov edx, [rsp + 56]
    mov [rax + LITEM_Y], edx
    mov edx, [rsp + 196]
    mov [rax + LITEM_W], edx
    mov dword [rax + LITEM_H], 0
    mov [rax + LITEM_FG], edi
    mov [rax + LITEM_NODE_IDX], r12d
    cmp ecx, 15
    jle .rbw_ok
    mov ecx, 15
.rbw_ok:
    shl ecx, 16
    shl esi, 8
    or ecx, esi
    or ecx, LFLAG_ROUNDED
    mov [rax + LITEM_FLAGS], ecx
    jmp .box_pad

.per_side_bdr:
    ; Emit up to 4 per-side border rects (heights/bottom-Y patched in .ac_block!)
    ; Top border
    mov ecx, [r9 + CE_BT_W]
    test ecx, ecx
    jle .pb_r
    mov esi, [r9 + CE_BT_COL]
    test esi, 0xFF000000
    jz .pb_r
    push r9
    call lay_alloc_item
    pop r9
    test rax, rax
    jz .pb_r
    mov [rsp + 172], edx        ; bdr_t_idx
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov ecx, [rsp + 192]
    mov [rax + LITEM_X], ecx
    mov ecx, [rsp + 56]
    mov [rax + LITEM_Y], ecx
    mov ecx, [rsp + 196]
    mov [rax + LITEM_W], ecx
    mov ecx, [r9 + CE_BT_W]
    mov [rax + LITEM_H], ecx
    mov ecx, [r9 + CE_BT_COL]
    mov [rax + LITEM_BG], ecx
    mov [rax + LITEM_NODE_IDX], r12d
.pb_r:
    ; Right border
    mov ecx, [r9 + CE_BR_W]
    test ecx, ecx
    jle .pb_b
    mov esi, [r9 + CE_BR_COL]
    test esi, 0xFF000000
    jz .pb_b
    push r9
    call lay_alloc_item
    pop r9
    test rax, rax
    jz .pb_b
    mov [rsp + 176], edx        ; bdr_r_idx
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov ecx, [rsp + 192]
    add ecx, [rsp + 196]
    sub ecx, [r9 + CE_BR_W]
    mov [rax + LITEM_X], ecx
    mov ecx, [rsp + 56]
    mov [rax + LITEM_Y], ecx
    mov ecx, [r9 + CE_BR_W]
    mov [rax + LITEM_W], ecx
    mov dword [rax + LITEM_H], 0
    mov ecx, [r9 + CE_BR_COL]
    mov [rax + LITEM_BG], ecx
    mov [rax + LITEM_NODE_IDX], r12d
.pb_b:
    ; Bottom border
    mov ecx, [r9 + CE_BB_W]
    mov [rsp + 260], ecx        ; bdr_bot_w
    test ecx, ecx
    jle .pb_l
    mov esi, [r9 + CE_BB_COL]
    test esi, 0xFF000000
    jz .pb_l
    push r9
    call lay_alloc_item
    pop r9
    test rax, rax
    jz .pb_l
    mov [rsp + 180], edx        ; bdr_b_idx
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov ecx, [rsp + 192]
    mov [rax + LITEM_X], ecx
    mov ecx, [rsp + 56]
    mov [rax + LITEM_Y], ecx
    mov ecx, [rsp + 196]
    mov [rax + LITEM_W], ecx
    mov ecx, [r9 + CE_BB_W]
    mov [rax + LITEM_H], ecx
    mov ecx, [r9 + CE_BB_COL]
    mov [rax + LITEM_BG], ecx
    mov [rax + LITEM_NODE_IDX], r12d
.pb_l:
    ; Left border
    mov ecx, [r9 + CE_BL_W]
    test ecx, ecx
    jle .box_pad
    mov esi, [r9 + CE_BL_COL]
    test esi, 0xFF000000
    jz .box_pad
    push r9
    call lay_alloc_item
    pop r9
    test rax, rax
    jz .box_pad
    mov [rsp + 184], edx        ; bdr_l_idx
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov ecx, [rsp + 192]
    mov [rax + LITEM_X], ecx
    mov ecx, [rsp + 56]
    mov [rax + LITEM_Y], ecx
    mov ecx, [r9 + CE_BL_W]
    mov [rax + LITEM_W], ecx
    mov dword [rax + LITEM_H], 0
    mov ecx, [r9 + CE_BL_COL]
    mov [rax + LITEM_BG], ecx
    mov [rax + LITEM_NODE_IDX], r12d
    jmp .box_pad

.legacy_bdr:
    test al, SFLAG_HAS_BORDER
    jz .box_pad
    call lay_alloc_item
    test rax, rax
    jz .box_pad
    mov [rsp + 52], edx
    mov dword [rax + LITEM_KIND], LKIND_RECT_OUTLINE
    mov ecx, [rbx + LCTX_LEFT_X]
    mov [rax + LITEM_X], ecx
    mov esi, [rbx + LCTX_CUR_Y]
    mov [rax + LITEM_Y], esi
    mov edi, [rbx + LCTX_RIGHT_X]
    sub edi, ecx
    mov [rax + LITEM_W], edi
    mov dword [rax + LITEM_H], 16
    mov ecx, [r13 + NODE_STYLE_BORDER_COL]
    mov [rax + LITEM_FG], ecx
    mov r9, [rsp + 144]
    test r9, r9
    jz .box_pad
    mov ecx, [r9 + CE_BORDER_W]
    cmp ecx, 1
    jle .box_pad
    cmp ecx, 15
    jle .bw_enc
    mov ecx, 15
.bw_enc:
    shl ecx, 16
    or [rax + LITEM_FLAGS], ecx

.box_pad:
    ; Advance LINE_START_I past the full-width box/border items so inline centering never shifts them!
    mov rax, [rbx + LCTX_LAY]
    mov ecx, [rax + LAY_ITEM_COUNT]
    mov [rbx + LCTX_LINE_START_I], ecx
    mov r9, [rsp + 144]
    ; Top border + top padding (honor CEPM_PT_SET so explicit padding: 0 stays 0!)
    xor edx, edx
    test r9, r9
    jz .bp_pt
    mov edx, [r9 + CE_BT_W]
.bp_pt:
    mov eax, [r13 + NODE_STYLE_P_TOP]
    test r9, r9
    jz .bp_pt_def
    test dword [r9 + CE_POS_MASK], CEPM_PT_SET
    jnz .bp_t
.bp_pt_def:
    test eax, eax
    jnz .bp_t
    ; Flex/Grid/Button containers use exact CSS padding (except 4px for unstyled text button)
    cmp dword [rsp + 324], 0
    jne .bp_t
    cmp r14d, TAG_BUTTON
    jne .bp_pt_leg
    cmp dword [rsp + 336], 0
    je .bp_t
    mov eax, 4
    jmp .bp_t
.bp_pt_leg:
    ; Only inject legacy default 6px vertical padding for <pre>/<blockquote> without explicit CSS padding
    cmp r14d, TAG_PRE
    je .bp_pt_chk
    cmp r14d, TAG_BLOCKQUOTE
    jne .bp_t
.bp_pt_chk:
    test r9, r9
    jz .bp_t6
    mov ecx, [r9 + CE_HEIGHT]
    or ecx, [r9 + CE_BT_W]
    or ecx, [r9 + CE_BB_W]
    or ecx, [r9 + CE_BL_W]
    or ecx, [r9 + CE_BR_W]
    test ecx, ecx
    jnz .bp_t
.bp_t6:
    mov eax, 6
.bp_t:
    add eax, edx
    test eax, eax
    jle .bp_t_no_mc
    ; Non-zero top border or top padding prevents parent/child top-margin collapsing!
    mov dword [rbx + LCTX_MC_POS], 0
    mov dword [rbx + LCTX_MC_NEG], 0
.bp_t_no_mc:
    add [rbx + LCTX_CUR_Y], eax

    ; Bottom padding + bottom border
    xor edx, edx
    test r9, r9
    jz .bp_pb
    mov edx, [r9 + CE_BB_W]
.bp_pb:
    mov eax, [r13 + NODE_STYLE_P_BOT]
    test r9, r9
    jz .bp_pb_def
    test dword [r9 + CE_POS_MASK], CEPM_PB_SET
    jnz .bp_b
.bp_pb_def:
    test eax, eax
    jnz .bp_b
    cmp dword [rsp + 324], 0
    jne .bp_b
    cmp r14d, TAG_BUTTON
    jne .bp_pb_leg
    cmp dword [rsp + 336], 0
    je .bp_b
    mov eax, 4
    jmp .bp_b
.bp_pb_leg:
    cmp r14d, TAG_PRE
    je .bp_pb_chk
    cmp r14d, TAG_BLOCKQUOTE
    jne .bp_b
.bp_pb_chk:
    test r9, r9
    jz .bp_b6
    mov ecx, [r9 + CE_HEIGHT]
    or ecx, [r9 + CE_BT_W]
    or ecx, [r9 + CE_BB_W]
    or ecx, [r9 + CE_BL_W]
    or ecx, [r9 + CE_BR_W]
    test ecx, ecx
    jnz .bp_b
.bp_b6:
    mov eax, 6
.bp_b:
    add eax, edx
    mov [rsp + 68], eax

    ; Left/Right padding + Left/Right borders (honor CEPM_PL_SET/CEPM_PR_SET!)
    mov eax, [r13 + NODE_STYLE_P_LEFT]
    mov ecx, [r13 + NODE_STYLE_P_RIGHT]
    cmp dword [rsp + 324], 0
    jne .bp_add_hbdr
    cmp r14d, TAG_BUTTON
    jne .bp_h_leg
    cmp dword [rsp + 336], 0
    je .bp_add_hbdr
    mov r8d, eax
    or r8d, ecx
    jnz .bp_add_hbdr
    mov eax, 10
    mov ecx, 10
    jmp .bp_add_hbdr
.bp_h_leg:
    ; Only inject legacy default 8px horizontal padding for <pre>/<blockquote> without explicit CSS padding
    cmp r14d, TAG_PRE
    je .bp_h_chk_css
    cmp r14d, TAG_BLOCKQUOTE
    jne .bp_add_hbdr
.bp_h_chk_css:
    test r9, r9
    jz .bp_hdef
    test dword [r9 + CE_POS_MASK], (CEPM_PL_SET | CEPM_PR_SET)
    jnz .bp_add_hbdr
    mov edx, [r9 + CE_WIDTH]
    or edx, [r9 + CE_HEIGHT]
    or edx, [r9 + CE_BT_W]
    or edx, [r9 + CE_BB_W]
    or edx, [r9 + CE_BL_W]
    or edx, [r9 + CE_BR_W]
    test edx, edx
    jnz .bp_add_hbdr
.bp_hdef:
    mov r8d, eax
    or r8d, ecx
    jnz .bp_add_hbdr
    mov eax, 8
    mov ecx, 8
.bp_add_hbdr:
    test r9, r9
    jz .bp_hpad
    add eax, [r9 + CE_BL_W]
    add ecx, [r9 + CE_BR_W]
.bp_hpad:
    mov edx, [rbx + LCTX_LEFT_X]
    add edx, eax
    mov esi, [rbx + LCTX_RIGHT_X]
    sub esi, ecx
    cmp edx, esi
    jg .emit_clip_push
    mov [rbx + LCTX_LEFT_X], edx
    mov [rbx + LCTX_RIGHT_X], esi
    mov [rbx + LCTX_CUR_X], edx
    mov [rbx + LCTX_LINE_MAX_X], edx
    jmp .emit_clip_push

.box_pad_no_bg:
    ; Even without bg/border, honor explicit CSS padding!
    mov eax, [r13 + NODE_STYLE_P_TOP]
    test eax, eax
    jle .bpnb_pt0
    mov dword [rbx + LCTX_MC_POS], 0
    mov dword [rbx + LCTX_MC_NEG], 0
.bpnb_pt0:
    add [rbx + LCTX_CUR_Y], eax
    mov eax, [r13 + NODE_STYLE_P_BOT]
    mov [rsp + 68], eax
    mov eax, [r13 + NODE_STYLE_P_LEFT]
    mov ecx, [r13 + NODE_STYLE_P_RIGHT]
    mov r8d, eax
    or r8d, ecx
    jz .emit_clip_push
    add [rbx + LCTX_LEFT_X], eax
    sub [rbx + LCTX_RIGHT_X], ecx
    mov edx, [rbx + LCTX_LEFT_X]
    mov [rbx + LCTX_CUR_X], edx
    mov [rbx + LCTX_LINE_MAX_X], edx

.emit_clip_push:
    ; Emit LKIND_CLIP_PUSH for overflow:hidden boxes (excluding <body>/<html>)
    test dword [r13 + NODE_FLAGS], NFLAG_OVERFLOW_HIDDEN
    jz .walk_children
    cmp r14d, TAG_BODY
    je .walk_children
    cmp r14d, TAG_HTML
    je .walk_children
    call lay_alloc_item
    test rax, rax
    jz .walk_children
    mov [rsp + 316], edx        ; clip_push_idx
    mov dword [rax + LITEM_KIND], LKIND_CLIP_PUSH
    mov ecx, [rsp + 192]
    mov [rax + LITEM_X], ecx
    mov ecx, [rsp + 56]
    mov [rax + LITEM_Y], ecx
    mov ecx, [rsp + 196]
    mov [rax + LITEM_W], ecx
    mov dword [rax + LITEM_H], 0
    mov [rax + LITEM_NODE_IDX], r12d
    mov rax, [rbx + LCTX_LAY]
    mov ecx, [rax + LAY_ITEM_COUNT]
    mov [rbx + LCTX_LINE_START_I], ecx
    jmp .walk_children

    ; ------------------------------------------------------------------------
    ; Inline Horizontal Margin/Padding Helper (<a>, <b>, <span>, inline divs)
    ; ------------------------------------------------------------------------
.inline_walk:
    ; Inline background pill (e.g. <span style="background: #262626; padding: 2px 6px; border-radius: 4px">)
    test byte [r13 + NODE_STYLE_FLAGS], SFLAG_HAS_BG
    jz .iw_ml
    mov ecx, [r13 + NODE_STYLE_BG]
    test ecx, 0xFF000000
    jz .iw_ml
    push rcx
    call lay_alloc_item
    pop rcx
    test rax, rax
    jz .iw_ml
    mov [rsp + 48], edx         ; box_item_idx (patched tightly around inline text in .after_children!)
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov dword [rax + LITEM_X], 0
    mov dword [rax + LITEM_Y], 0
    mov dword [rax + LITEM_W], 0
    mov dword [rax + LITEM_H], 0
    mov [rax + LITEM_BG], ecx
    mov [rax + LITEM_NODE_IDX], r12d
    movzx ecx, byte [r13 + NODE_STYLE_RADIUS]
    test ecx, ecx
    jz .iw_ml
    shl ecx, 8
    or ecx, LFLAG_ROUNDED
    mov [rax + LITEM_FLAGS], ecx
.iw_ml:
    mov eax, [r13 + NODE_STYLE_M_LEFT]
    add eax, [r13 + NODE_STYLE_P_LEFT]
    test eax, eax
    jle .iw_mr
    cmp eax, 64
    jle .iw_ml_ok
    mov eax, 64
.iw_ml_ok:
    mov ecx, [rbx + LCTX_CUR_X]
    add ecx, eax
    cmp ecx, [rbx + LCTX_RIGHT_X]
    jge .iw_mr
    mov [rbx + LCTX_CUR_X], ecx
.iw_mr:
    mov eax, [r13 + NODE_STYLE_M_RIGHT]
    add eax, [r13 + NODE_STYLE_P_RIGHT]
    test eax, eax
    jle .walk_children
    cmp eax, 64
    jle .iw_mr_ok
    mov eax, 64
.iw_mr_ok:
    mov [rsp + 108], eax

    ; ------------------------------------------------------------------------
    ; Walk all child nodes (or horizontal <tr> column layout)
    ; ------------------------------------------------------------------------
.walk_children:
    ; Snapshot item index where children start (for shrink-to-fit & empty block detection)
    mov rax, [rbx + LCTX_LAY]
    mov ecx, [rax + LAY_ITEM_COUNT]
    mov [rsp + 284], ecx

    ; CSS2.1 §9.4.1 / Flexbox / Grid: Establish a new Block Formatting Context (BFC)
    mov eax, [r13 + NODE_FLAGS]
    test eax, (NFLAG_FLOAT_LEFT | NFLAG_FLOAT_RIGHT | NFLAG_POS_ABS | NFLAG_POS_FIXED | NFLAG_OVERFLOW_HIDDEN)
    jnz .enter_bfc
    cmp dword [rsp + 244], 0
    jne .enter_bfc
    cmp dword [rsp + 324], 0
    jne .enter_bfc
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_TABLE
    je .enter_bfc
    cmp byte [r13 + NODE_STYLE_DISPLAY], DISPLAY_TABLE_CELL
    je .enter_bfc
    jmp .wc_before_pseudo

.enter_bfc:
    mov dword [rsp + 280], 1    ; has_bfc = 1
    mov eax, [rel g_flt_left_w]
    mov [rsp + 264], eax
    mov eax, [rel g_flt_left_end_y]
    mov [rsp + 268], eax
    mov eax, [rel g_flt_right_w]
    mov [rsp + 272], eax
    mov eax, [rel g_flt_right_end_y]
    mov [rsp + 276], eax
    mov dword [rel g_flt_left_w], 0
    mov dword [rel g_flt_left_end_y], 0
    mov dword [rel g_flt_right_w], 0
    mov dword [rel g_flt_right_end_y], 0

.wc_before_pseudo:
    ; Emit optional ::before pseudo-element!
    ; CEPF_ABS ::before boxes are allocated BEFORE children (painting BEHIND them per CSS Appendix E!)
    ; and patched with finalized box geometry in .ac_block!
    mov r8, [rsp + 144]
    test r8, r8
    jz .wc_dispatch
    test dword [r8 + CE_POS_MASK], CEPM_BEF_BOX
    jz .wc_bef_txt
    test dword [r8 + CE_BEF_FLAGS], CEPF_ABS
    jnz .wc_bef_abs
    lea rdi, [r8 + CE_BEF_BT_W]
    mov esi, r12d
    call lay_emit_pseudo_box
    mov r8, [rsp + 144]
    jmp .wc_bef_txt
.wc_bef_abs:
    mov edi, [r8 + CE_BEF_BG]
    test edi, 0xFF000000
    jz .wc_bef_txt
    push r8
    push rdi
    call lay_alloc_item
    pop rdi                     ; bg_col
    pop r8
    test rax, rax
    jz .wc_bef_txt
    mov [rsp + 340], edx        ; bef_box_idx (patched in .ac_block!)
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov ecx, [rsp + 192]        ; box_x0
    mov [rax + LITEM_X], ecx
    mov ecx, [rsp + 56]         ; box_start_y
    mov [rax + LITEM_Y], ecx
    mov ecx, [rsp + 196]        ; box_w
    mov [rax + LITEM_W], ecx
    mov dword [rax + LITEM_H], 0
    mov [rax + LITEM_BG], edi
    mov [rax + LITEM_NODE_IDX], r12d
    movzx ecx, byte [r13 + NODE_STYLE_RADIUS]
    test ecx, ecx
    jz .wc_bef_txt
    shl ecx, 8
    or ecx, LFLAG_ROUNDED
    mov [rax + LITEM_FLAGS], ecx
.wc_bef_txt:
    mov esi, [r8 + CE_BEFORE_LEN]
    test esi, esi
    jle .wc_dispatch
    mov rdi, [r8 + CE_BEFORE_PTR]
    test rdi, rdi
    jz .wc_dispatch
    mov edx, r12d
    call lay_flow_text

.wc_dispatch:
    cmp dword [rsp + 324], 1
    je .wc_flex
    cmp dword [rsp + 324], 2
    je .wc_grid
    cmp dword [rsp + 112], 0
    je .wc_normal
    mov edi, r12d
    call lay_layout_tr_row
    test eax, eax
    jnz .wc_after_pseudo
    jmp .wc_normal
.wc_flex:
    mov rdi, r13
    call lay_layout_flex
    jmp .wc_after_pseudo
.wc_grid:
    mov rdi, r13
    call lay_layout_grid
    jmp .wc_after_pseudo
.wc_normal:
    ; Shadow DOM v1: <slot> projects matching light-DOM children from enclosing shadow host!
    cmp r14d, TAG_SLOT
    jne .wc_chk_shadow
    mov edi, r12d
    call lay_walk_slot
    jmp .wc_after_pseudo
.wc_chk_shadow:
    ; Shadow DOM v1: if this host has an attached ShadowRoot, traverse ShadowRoot's children!
    mov rdi, [rbx + LCTX_DOC]
    mov esi, r12d
    call dom_get_shadow_root
    test eax, eax
    js .wc_light
    movsxd rax, eax
    shl rax, 7
    add rax, [rbx + LCTX_NODES]
    mov r15d, [rax + NODE_FIRST_CHILD]
    jmp .ch_loop
.wc_light:
    mov r15d, [r13 + NODE_FIRST_CHILD]
.ch_loop:
    test r15d, r15d
    js .wc_after_pseudo
    ; Closed <details> without open attribute: render ONLY its <summary> child!
    cmp dword [rsp + 332], 0
    je .ch_walk
    movsxd rax, r15d
    shl rax, 7
    add rax, [rbx + LCTX_NODES]
    cmp dword [rax + NODE_TAG_ID], TAG_SUMMARY
    jne .ch_skip_details
.ch_walk:
    mov edi, r15d
    call lay_walk_node
.ch_skip_details:
    movsxd rax, r15d
    shl rax, 7
    add rax, [rbx + LCTX_NODES]
    mov r15d, [rax + NODE_NEXT_SIBLING]
    jmp .ch_loop

.wc_after_pseudo:
    ; Emit optional ::after pseudo-element (defer CEPF_ABS and CEPF_INLINE boxes to .ac_block!)
    mov r8, [rsp + 144]
    test r8, r8
    jz .after_children
    test dword [r8 + CE_POS_MASK], CEPM_AFT_BOX
    jz .wc_aft_txt
    test dword [r8 + CE_AFT_FLAGS], (CEPF_ABS | CEPF_INLINE)
    jnz .wc_aft_txt             ; deferred to .ac_block!
    lea rdi, [r8 + CE_AFT_BT_W]
    mov esi, r12d
    call lay_emit_pseudo_box
    mov r8, [rsp + 144]
.wc_aft_txt:
    ; Text ::after for horizontal flex containers was already placed inline in lay_layout_flex!
    cmp dword [rsp + 324], 1
    jne .wc_aft_txt_go
    movzx eax, byte [r13 + NODE_STYLE_FLEX_DIR]
    and eax, 0x7F
    cmp eax, FLEX_DIR_ROW
    je .after_children
.wc_aft_txt_go:
    mov esi, [r8 + CE_AFTER_LEN]
    test esi, esi
    jle .after_children
    mov rdi, [r8 + CE_AFTER_PTR]
    test rdi, rdi
    jz .after_children
    mov edx, r12d
    call lay_flow_text

.after_children:
    cmp dword [rsp + 60], 0     ; is_block?
    jne .ac_block
    ; Patch inline background pill rect (if allocated in .inline_walk) to wrap emitted inline text!
    mov edx, [rsp + 48]
    test edx, edx
    js .ac_inl_mr
    mov r9, [rbx + LCTX_LAY]
    mov r10, [r9 + LAY_ITEMS_PTR]
    mov ecx, [rsp + 284]        ; children_istart
    mov r11d, [r9 + LAY_ITEM_COUNT]
    mov r14d, 0x7FFFFFFF        ; min_x
    mov r15d, -0x7FFFFFFF       ; max_r
    mov esi, 0x7FFFFFFF         ; min_y
    mov edi, -0x7FFFFFFF        ; max_b
.ibp_scan:
    cmp ecx, r11d
    jge .ibp_done
    movsxd rax, ecx
    shl rax, 6
    cmp dword [r10 + rax + LITEM_KIND], LKIND_TEXT
    jne .ibp_next
    mov r8d, [r10 + rax + LITEM_X]
    cmp r8d, r14d
    cmovl r14d, r8d
    add r8d, [r10 + rax + LITEM_W]
    cmp r8d, r15d
    cmovg r15d, r8d
    mov r8d, [r10 + rax + LITEM_Y]
    cmp r8d, esi
    cmovl esi, r8d
    add r8d, [r10 + rax + LITEM_H]
    cmp r8d, edi
    cmovg edi, r8d
.ibp_next:
    inc ecx
    jmp .ibp_scan
.ibp_done:
    cmp r14d, r15d
    jge .ibp_kill
    movsxd rdx, edx
    shl rdx, 6
    mov eax, [r13 + NODE_STYLE_P_LEFT]
    sub r14d, eax
    mov ecx, [r13 + NODE_STYLE_P_RIGHT]
    add r15d, ecx
    sub r15d, r14d              ; pill_w
    mov eax, [r13 + NODE_STYLE_P_TOP]
    sub esi, eax
    mov ecx, [r13 + NODE_STYLE_P_BOT]
    add edi, ecx
    sub edi, esi                ; pill_h
    mov [r10 + rdx + LITEM_X], r14d
    mov [r10 + rdx + LITEM_Y], esi
    mov [r10 + rdx + LITEM_W], r15d
    mov [r10 + rdx + LITEM_H], edi
    jmp .ac_inl_mr
.ibp_kill:
    movsxd rdx, edx
    shl rdx, 6
    mov dword [r10 + rdx + LITEM_KIND], 0
.ac_inl_mr:
    ; Apply trailing inline margin-right + padding-right
    mov eax, [rsp + 108]
    test eax, eax
    jle .restore_ctx
    mov ecx, [rbx + LCTX_CUR_X]
    cmp ecx, [rbx + LCTX_LEFT_X]
    jle .restore_ctx
    add ecx, eax
    cmp ecx, [rbx + LCTX_RIGHT_X]
    jg .restore_ctx
    mov [rbx + LCTX_CUR_X], ecx
    jmp .restore_ctx
.ac_block:
    xor edi, edi
    call lay_flush_line

    ; CSS2.1 §10.6.7: BFC auto height includes its floated children, then restore outer BFC floats!
    cmp dword [rsp + 280], 0
    je .ac_after_bfc
    mov eax, [rbx + LCTX_CUR_Y]
    cmp eax, [rel g_flt_left_end_y]
    jge .bfc_chk_r
    mov eax, [rel g_flt_left_end_y]
.bfc_chk_r:
    cmp eax, [rel g_flt_right_end_y]
    jge .bfc_set_y
    mov eax, [rel g_flt_right_end_y]
.bfc_set_y:
    mov [rbx + LCTX_CUR_Y], eax
    ; Restore outer BFC float tracker
    mov eax, [rsp + 264]
    mov [rel g_flt_left_w], eax
    mov eax, [rsp + 268]
    mov [rel g_flt_left_end_y], eax
    mov eax, [rsp + 272]
    mov [rel g_flt_right_w], eax
    mov eax, [rsp + 276]
    mov [rel g_flt_right_end_y], eax
    mov dword [rsp + 280], 0
.ac_after_bfc:

    ; CSS2.1 §10.3.5 / §10.3.7 / §10.3.9: Shrink-to-fit width for width:auto abs/inline-block/float!
    mov eax, [rsp + 240]        ; is_abs_pos
    or eax, [rsp + 244]         ; is_inline_blk
    or eax, [rsp + 308]         ; flt_is_stf
    jz .ac_add_pbot
    mov r8, [rsp + 144]
    test r8, r8
    jz .do_stf
    cmp dword [r8 + CE_WIDTH], 0
    jne .ac_add_pbot            ; explicit width already applied!
.do_stf:
    ; Compute min_x and max_r across all child items [children_istart .. LAY_ITEM_COUNT)
    mov r9, [rbx + LCTX_LAY]
    mov r10, [r9 + LAY_ITEMS_PTR]
    mov ecx, [rsp + 284]        ; children_istart
    mov edx, [r9 + LAY_ITEM_COUNT]
    mov r11d, 0x7FFFFFFF        ; min_x
    mov r15d, -0x7FFFFFFF       ; max_r
.stf_scan:
    cmp ecx, edx
    jge .stf_scan_done
    movsxd rax, ecx
    shl rax, 6
    cmp dword [r10 + rax + LITEM_KIND], 0
    je .stf_snext
    mov esi, [r10 + rax + LITEM_X]
    cmp esi, r11d
    jge .stf_chk_r
    mov r11d, esi
.stf_chk_r:
    add esi, [r10 + rax + LITEM_W]
    cmp esi, r15d
    jle .stf_snext
    mov r15d, esi
.stf_snext:
    inc ecx
    jmp .stf_scan

.stf_scan_done:
    ; Also include explicit-width zero-item children recorded in LCTX_STF_MAX_R (e.g. strong { width: 6em })!
    mov eax, [rbx + LCTX_STF_MAX_R]
    cmp eax, [rsp + 192]
    jle .stf_chk_empty
    cmp eax, r15d
    jle .stf_chk_empty
    mov r15d, eax
    mov esi, [rsp + 192]
    add esi, [r13 + NODE_STYLE_P_LEFT]
    mov r8, [rsp + 144]
    test r8, r8
    jz .stf_min_st
    add esi, [r8 + CE_BL_W]
.stf_min_st:
    cmp r11d, esi
    jle .stf_chk_empty
    mov r11d, esi
.stf_chk_empty:
    cmp r11d, r15d
    jg .stf_empty
    ; Desired inner left = box_x0 + p_left + bl_w
    mov eax, [rsp + 192]        ; box_x0
    add eax, [r13 + NODE_STYLE_P_LEFT]
    mov r8, [rsp + 144]
    test r8, r8
    jz .stf_no_bl
    add eax, [r8 + CE_BL_W]
.stf_no_bl:
    ; If children (e.g. float:right inside width:auto abs box) started right of inner_left, pull them snug!
    cmp r11d, eax
    jle .stf_calc_w
    mov r8d, eax
    sub r8d, r11d               ; dx = inner_left - min_x (negative)
    xor r9d, r9d                ; dy = 0
    push r11
    push r15
    push r8
    mov r10, [rbx + LCTX_LAY]
    mov edi, [rsp + 284 + 24]   ; children_istart
    mov esi, [r10 + LAY_ITEM_COUNT]
    mov edx, [rsp + 164 + 24]
    mov ecx, [r10 + LAY_HIT_COUNT]
    call lay_shift_range
    pop r8
    pop r15
    pop r11
    add r11d, r8d
    add r15d, r8d
.stf_calc_w:
    ; stf_w = (max_r - box_x0) + p_right + br_w (+ 10px fallback for unstyled text button)
    mov eax, r15d
    sub eax, [rsp + 192]
    mov edx, [r13 + NODE_STYLE_P_RIGHT]
    cmp dword [rsp + 336], 0
    je .stf_pr_ok
    mov ecx, edx
    or ecx, [r13 + NODE_STYLE_P_LEFT]
    jnz .stf_pr_ok
    mov edx, 10
.stf_pr_ok:
    add eax, edx
    mov r8, [rsp + 144]
    test r8, r8
    jz .stf_patch
    add eax, [r8 + CE_BR_W]
    jmp .stf_patch
.stf_empty:
    mov eax, [r13 + NODE_STYLE_P_LEFT]
    add eax, [r13 + NODE_STYLE_P_RIGHT]
    mov r8, [rsp + 144]
    test r8, r8
    jz .stf_patch
    add eax, [r8 + CE_BL_W]
    add eax, [r8 + CE_BR_W]
.stf_patch:
    mov [rsp + 196], eax        ; box_w = stf_w
    mov r9, [rbx + LCTX_LAY]
    mov r10, [r9 + LAY_ITEMS_PTR]
    mov edx, [rsp + 136]        ; shadow_item_idx
    test edx, edx
    js .stf_p0
    movsxd rdx, edx
    shl rdx, 6
    mov [r10 + rdx + LITEM_W], eax
.stf_p0:
    mov edx, [rsp + 48]         ; box_item_idx
    test edx, edx
    js .stf_p1
    movsxd rdx, edx
    shl rdx, 6
    mov [r10 + rdx + LITEM_W], eax
.stf_p1:
    mov edx, [rsp + 188]        ; bg_img_idx
    test edx, edx
    js .stf_p2
    movsxd rdx, edx
    shl rdx, 6
    mov ecx, eax
    cmp dword [r10 + rdx + LITEM_KIND], LKIND_MASK_IMAGE
    jne .stf_bg_w
    mov esi, [r13 + NODE_STYLE_P_LEFT]
    add esi, [r13 + NODE_STYLE_P_RIGHT]
    cmp ecx, esi
    jle .stf_bg_w
    sub ecx, esi
.stf_bg_w:
    mov [r10 + rdx + LITEM_W], ecx
.stf_p2:
    mov edx, [rsp + 52]         ; border_item_idx
    test edx, edx
    js .stf_p3
    movsxd rdx, edx
    shl rdx, 6
    mov [r10 + rdx + LITEM_W], eax
.stf_p3:
    mov edx, [rsp + 172]        ; bdr_t_idx
    test edx, edx
    js .stf_p4
    movsxd rdx, edx
    shl rdx, 6
    mov [r10 + rdx + LITEM_W], eax
.stf_p4:
    mov edx, [rsp + 180]        ; bdr_b_idx
    test edx, edx
    js .stf_p5
    movsxd rdx, edx
    shl rdx, 6
    mov [r10 + rdx + LITEM_W], eax
.stf_p5:
    mov edx, [rsp + 176]        ; bdr_r_idx
    test edx, edx
    js .stf_resolve_defer
    movsxd rdx, edx
    shl rdx, 6
    mov ecx, [rsp + 192]
    add ecx, eax
    sub ecx, [r10 + rdx + LITEM_W]
    mov [r10 + rdx + LITEM_X], ecx

.stf_resolve_defer:
    ; Resolve deferred text-align:right/center items now that stf_w (eax) is known!
    push rax                    ; save stf_w
    mov ecx, [rsp + 284 + 8]    ; children_istart
    mov edx, [r9 + LAY_ITEM_COUNT]
    mov r11d, -0x7FFFFFFF       ; defer_max_r
    xor r15d, r15d              ; defer_mode (0=none, 1=center, 2=right)
.sdef_scan:
    cmp ecx, edx
    jge .sdef_apply
    movsxd r8, ecx
    shl r8, 6
    mov esi, [r10 + r8 + LITEM_FLAGS]
    test esi, (LFLAG_DEFER_R | LFLAG_DEFER_C)
    jz .sdef_snext
    test esi, LFLAG_DEFER_R
    jz .sdef_c
    mov r15d, 2
    jmp .sdef_mr
.sdef_c:
    mov r15d, 1
.sdef_mr:
    mov esi, [r10 + r8 + LITEM_X]
    add esi, [r10 + r8 + LITEM_W]
    cmp esi, r11d
    jle .sdef_snext
    mov r11d, esi
.sdef_snext:
    inc ecx
    jmp .sdef_scan
.sdef_apply:
    test r15d, r15d
    jz .sdef_done
    ; inner_right = box_x0 + stf_w - p_right - br_w
    mov esi, [rsp + 192 + 8]
    add esi, [rsp]              ; + stf_w
    sub esi, [r13 + NODE_STYLE_P_RIGHT]
    mov r8, [rsp + 144 + 8]
    test r8, r8
    jz .sdef_dx
    sub esi, [r8 + CE_BR_W]
.sdef_dx:
    sub esi, r11d               ; dx = inner_right - defer_max_r
    cmp r15d, 1
    jne .sdef_shift
    sar esi, 1
.sdef_shift:
    mov ecx, [rsp + 284 + 8]
    mov edx, [r9 + LAY_ITEM_COUNT]
.sdef_sloop:
    cmp ecx, edx
    jge .sdef_done
    movsxd r8, ecx
    shl r8, 6
    test dword [r10 + r8 + LITEM_FLAGS], (LFLAG_DEFER_R | LFLAG_DEFER_C)
    jz .sdef_shn
    and dword [r10 + r8 + LITEM_FLAGS], ~(LFLAG_DEFER_R | LFLAG_DEFER_C)
    test esi, esi
    jle .sdef_shn
    add [r10 + r8 + LITEM_X], esi
.sdef_shn:
    inc ecx
    jmp .sdef_sloop
.sdef_done:
    pop rax                     ; restore stf_w

    ; If width:auto float, update float_box_w and right-align if float:right!
    cmp dword [rsp + 308], 0
    je .stf_chk_ranchor
    mov [rsp + 160], eax        ; float_box_w = stf_w
    cmp dword [rsp + 152], 2    ; float: right?
    jne .stf_chk_ranchor
    mov ecx, [rsp + 304]        ; flt_orig_right
    sub ecx, eax                ; desired_x0 = flt_orig_right - stf_w
    sub ecx, [rsp + 192]        ; dx = desired_x0 - box_x0
    test ecx, ecx
    jz .stf_chk_ranchor
    add [rsp + 192], ecx
    mov r8d, ecx
    xor r9d, r9d
    mov r10, [rbx + LCTX_LAY]
    mov edi, [rsp + 168]
    mov esi, [r10 + LAY_ITEM_COUNT]
    mov edx, [rsp + 164]
    mov ecx, [r10 + LAY_HIT_COUNT]
    push rax
    call lay_shift_range
    pop rax

.stf_chk_ranchor:
    ; If position:absolute with right:... and NO left:..., right-anchor box to cb_x + cb_w - CE_RIGHT!
    cmp dword [rsp + 240], 0
    je .ac_add_pbot
    mov r8, [rsp + 144]
    test r8, r8
    jz .ac_add_pbot
    mov ecx, [r8 + CE_POS_MASK]
    test ecx, CEPM_LEFT
    jnz .ac_add_pbot
    test ecx, CEPM_RIGHT
    jz .ac_add_pbot
    ; desired_x0 = saved_cb_x + saved_cb_w - CE_RIGHT - m_right - stf_w
    mov ecx, [rsp + 200]        ; outer cb_x
    add ecx, [rsp + 208]        ; + outer cb_w
    sub ecx, [r8 + CE_RIGHT]
    sub ecx, [r13 + NODE_STYLE_M_RIGHT]
    sub ecx, eax                ; - stf_w
    sub ecx, [rsp + 192]        ; dx = desired_x0 - current box_x0
    test ecx, ecx
    jz .ac_add_pbot
    add [rsp + 192], ecx
    mov r8d, ecx
    xor r9d, r9d
    mov r10, [rbx + LCTX_LAY]
    mov edi, [rsp + 168]        ; node_istart
    mov esi, [r10 + LAY_ITEM_COUNT]
    mov edx, [rsp + 164]
    mov ecx, [r10 + LAY_HIT_COUNT]
    call lay_shift_range

.ac_add_pbot:
    ; Clamp inner height >= 0 before adding p_bot + bb_w (CSS2.1: child negative margins
    ; cannot shrink a bordered/padded parent below its own borders + padding!)
    mov eax, [rsp + 68]         ; p_bot + bb_w
    mov edx, [rsp + 56]         ; box_start_y
    add edx, [r13 + NODE_STYLE_P_TOP]
    mov r8, [rsp + 144]
    test r8, r8
    jz .ac_chk_neg_in
    add edx, [r8 + CE_BT_W]
.ac_chk_neg_in:
    ; Only clamp if this box has its own border or padding (so empty zero-height margin-only divs still collapse!)
    mov esi, eax
    add esi, [r13 + NODE_STYLE_P_TOP]
    test r8, r8
    jz .ac_cn_t
    add esi, [r8 + CE_BT_W]
.ac_cn_t:
    test esi, esi
    jle .ac_do_pbot
    cmp [rbx + LCTX_CUR_Y], edx
    jge .ac_do_pbot
    mov [rbx + LCTX_CUR_Y], edx
.ac_do_pbot:
    add [rbx + LCTX_CUR_Y], eax

    ; Compute final box height (honoring CE_HEIGHT, CEPM_HEIGHT_ZERO, CE_MIN_H, CE_MAX_H!)
    mov ecx, [rbx + LCTX_CUR_Y]
    sub ecx, [rsp + 56]         ; natural total_h
    mov r8, [rsp + 144]
    test r8, r8
    jz .patch_h_ready
    ; Extra vertical chrome = p_top + p_bot + bt_w + bb_w
    mov r9d, [r13 + NODE_STYLE_P_TOP]
    add r9d, [r13 + NODE_STYLE_P_BOT]
    add r9d, [r8 + CE_BT_W]
    add r9d, [r8 + CE_BB_W]
    ; Explicit height: 0 (e.g. .nose > div { padding: 1em 1em 3em; height: 0; })!
    test dword [r8 + CE_POS_MASK], CEPM_HEIGHT_ZERO
    jz .chk_expl_h
    mov ecx, r9d
    jmp .chk_minmax_h
.chk_expl_h:
    mov eax, [r8 + CE_HEIGHT]
    test eax, eax
    jnz .chk_expl_h2
    mov edx, [r8 + CE_ASPECT]  ; height:auto + aspect-ratio -> height from the box width
    test edx, edx
    jz .chk_minmax_h
    mov eax, [rsp + 196]        ; box_w (border box)
    test dword [r13 + NODE_FLAGS], NFLAG_BOX_BORDER
    jnz .asp_mul
    sub eax, [r13 + NODE_STYLE_P_LEFT]
    sub eax, [r13 + NODE_STYLE_P_RIGHT]
    sub eax, [r8 + CE_BL_W]
    sub eax, [r8 + CE_BR_W]
.asp_mul:
    test eax, eax
    jle .chk_minmax_h
    imul eax, edx
    shr eax, 12
    test dword [r13 + NODE_FLAGS], NFLAG_BOX_BORDER
    jnz .asp_cmp
    add eax, r9d
.asp_cmp:
    cmp eax, ecx                ; content taller than the ratio box still grows it (min-height:auto)
    jle .chk_minmax_h
    mov ecx, eax
    jmp .chk_minmax_h
.chk_expl_h2:
    test eax, eax
    jg .eh_pos
    ; Percentage height (negative: -(pct * 100)): resolve against PARENT containing block height ([rsp+212])!
    neg eax
    mov edx, [rsp + 212]
    test edx, edx
    jle .eh_pct_defer
    imul eax, edx
    xor edx, edx
    mov esi, 10000
    div esi
    test eax, eax
    jle .chk_minmax_h
    jmp .eh_pos
.eh_pct_defer:
    ; position:absolute with height:100% inside auto-height position:relative parent -> tag bg for parent patch!
    cmp dword [rsp + 240], 0
    je .chk_minmax_h
    mov edx, [rsp + 48]         ; box_item_idx
    test edx, edx
    js .chk_minmax_h
    mov rax, [rbx + LCTX_LAY]
    mov rsi, [rax + LAY_ITEMS_PTR]
    movsxd rdx, edx
    shl rdx, 6
    or dword [rsi + rdx + LITEM_FLAGS], LFLAG_ABS_H100
    jmp .chk_minmax_h
.eh_pos:
    ; Content-box adds padding+borders to explicit height
    test dword [r13 + NODE_FLAGS], NFLAG_BOX_BORDER
    jnz .eh_set
    add eax, r9d
.eh_set:
    mov ecx, eax
.chk_minmax_h:
    ; Clamp by max-height then min-height (CSS2.1 10.7: min-height wins!)
    mov eax, [r8 + CE_MAX_H]
    test eax, eax
    jle .chk_min_h2
    test dword [r13 + NODE_FLAGS], NFLAG_BOX_BORDER
    jnz .mxh_cmp
    add eax, r9d
.mxh_cmp:
    cmp ecx, eax
    jle .chk_min_h2
    mov ecx, eax
.chk_min_h2:
    mov eax, [r8 + CE_MIN_H]
    test eax, eax
    jle .sync_cur_y
    test dword [r13 + NODE_FLAGS], NFLAG_BOX_BORDER
    jnz .mnh_cmp
    add eax, r9d
.mnh_cmp:
    cmp ecx, eax
    jge .sync_cur_y
    mov ecx, eax
.sync_cur_y:
    mov eax, [rsp + 56]
    add eax, ecx
    ; justify-content center/end on a column flex box taller than its content (height, min-height,
    ; 100vh): the lines were stacked from the top, so move them down by the free space.
    cmp dword [rsp + 324], 1
    jne .sc_set
    movzx edx, byte [r13 + NODE_STYLE_FLEX_DIR]
    cmp edx, FLEX_DIR_COL       ; reverse bit set -> not handled
    jne .sc_set
    movzx esi, byte [r13 + NODE_STYLE_FLEX_JUST]
    mov edx, eax
    sub edx, [rbx + LCTX_CUR_Y] ; free space below the stacked content
    jle .sc_set
    cmp esi, FLEX_JUST_CENTER
    jne .sc_chk_end
    shr edx, 1
    jmp .sc_shift
.sc_chk_end:
    cmp esi, FLEX_JUST_END
    jne .sc_set
.sc_shift:
    push rax
    push rcx
    mov r9d, edx                ; dy
    xor r8d, r8d                ; dx
    mov edi, [rsp + 16 + 284]   ; children_istart (two pushes above)
    mov esi, [rel g_flex_ie]
    mov edx, [rsp + 16 + 164]   ; hstart
    mov ecx, [rel g_flex_he]
    call lay_shift_range
    pop rcx
    pop rax
.sc_set:
    mov [rbx + LCTX_CUR_Y], eax

.patch_h_ready:
    ; Non-zero height OR bottom padding/border is a CSS2.1 §8.3.1 margin-collapsing barrier!
    mov eax, ecx
    or eax, [rsp + 68]
    test eax, eax
    jle .patch_h_clamp
    mov dword [rbx + LCTX_MC_POS], 0
    mov dword [rbx + LCTX_MC_NEG], 0
.patch_h_clamp:
    test ecx, ecx
    jns .patch_h_ok
    xor ecx, ecx
.patch_h_ok:
    mov [rsp + 320], ecx        ; save box_total_h for % transforms & hit rects!
    mov rax, [rbx + LCTX_LAY]
    mov rsi, [rax + LAY_ITEMS_PTR]
    mov edx, [rsp + 136]        ; shadow_item_idx
    test edx, edx
    js .patch_bg
    movsxd rdx, edx
    shl rdx, 6
    mov [rsi + rdx + LITEM_H], ecx
.patch_bg:
    mov edx, [rsp + 48]         ; box_item_idx
    test edx, edx
    js .patch_bg_img
    movsxd rdx, edx
    shl rdx, 6
    mov eax, ecx                ; total_h
    ; Honor CSS clip-path: inset(Ypx ... round Rpx) on background rect!
    mov r8, [rsp + 144]
    test r8, r8
    jz .pbg_st
    mov edi, [r8 + CE_CLIP_INSET_Y]
    test edi, edi
    jle .pbg_st
    lea r9d, [edi + edi]
    cmp eax, r9d
    jle .pbg_st
    add [rsi + rdx + LITEM_Y], edi
    sub eax, r9d
.pbg_st:
    mov [rsi + rdx + LITEM_H], eax
.patch_bg_img:
    mov edx, [rsp + 188]        ; bg_img_idx
    test edx, edx
    js .patch_bdr_sides
    movsxd rdx, edx
    shl rdx, 6
    mov eax, ecx
    cmp dword [rsi + rdx + LITEM_KIND], LKIND_MASK_IMAGE
    jne .pbi_set_h
    test eax, eax
    jg .pbi_set_h
    ; Empty CSS mask-image icon box with unresolved percentage height -> use square min(w, 48)!
    mov eax, [rsi + rdx + LITEM_W]
    cmp eax, 48
    jle .pbi_mh_ok
    mov eax, 48
.pbi_mh_ok:
    test eax, eax
    jle .pbi_set_h
    mov ecx, eax
    mov [rsp + 320], ecx
    mov edi, [rsp + 56]
    add edi, ecx
    cmp edi, [rbx + LCTX_CUR_Y]
    jle .pbi_set_h
    mov [rbx + LCTX_CUR_Y], edi
.pbi_set_h:
    mov [rsi + rdx + LITEM_H], eax
.patch_bdr_sides:
    ; Patch left/right border heights & bottom border Y!
    mov edx, [rsp + 176]        ; bdr_r_idx
    test edx, edx
    js .patch_bdr_l
    movsxd rdx, edx
    shl rdx, 6
    mov [rsi + rdx + LITEM_H], ecx
.patch_bdr_l:
    mov edx, [rsp + 184]        ; bdr_l_idx
    test edx, edx
    js .patch_bdr_b
    movsxd rdx, edx
    shl rdx, 6
    mov [rsi + rdx + LITEM_H], ecx
.patch_bdr_b:
    mov edx, [rsp + 180]        ; bdr_b_idx
    test edx, edx
    js .patch_bdr
    movsxd rdx, edx
    shl rdx, 6
    mov eax, [rsp + 56]
    add eax, ecx
    sub eax, [rsp + 260]        ; box_start_y + total_h - bdr_bot_w
    mov [rsi + rdx + LITEM_Y], eax
.patch_bdr:
    mov edx, [rsp + 52]         ; border_item_idx
    test edx, edx
    js .emit_deferred_pseudo
    movsxd rdx, edx
    shl rdx, 6
    mov [rsi + rdx + LITEM_H], ecx

.emit_deferred_pseudo:
    ; Patch pre-allocated CEPF_ABS ::before box (painted BEHIND children!) and emit deferred ::after!
    mov r8, [rsp + 144]
    test r8, r8
    jz .patch_abs_h100

    ; --- Patch pre-allocated ::before (CEPF_ABS) ---
    mov edx, [rsp + 340]        ; bef_box_idx
    test edx, edx
    js .edp_aft
    mov r9, [rbx + LCTX_LAY]
    mov r10, [r9 + LAY_ITEMS_PTR]
    movsxd rdx, edx
    shl rdx, 6
    add r10, rdx                ; LayoutItem* for ::before
    mov eax, [rsp + 192]        ; box_x0
    mov [r10 + LITEM_X], eax
    mov eax, [rsp + 196]        ; box_w
    mov [r10 + LITEM_W], eax
    mov esi, [r8 + CE_BEF_H]
    test esi, esi
    jg .edpb_h_ok
    mov esi, ecx                ; top:0; bottom:0 -> fill full box_total_h!
.edpb_h_ok:
    mov [r10 + LITEM_H], esi
    mov r9d, [r8 + CE_BEF_FLAGS]
    mov edx, [rsp + 56]         ; box_start_y
    test r9d, CEPF_TOP
    jnz .edpb_top
    test r9d, CEPF_BOT
    jz .edpb_y_ok
    add edx, ecx
    sub edx, esi
    sub edx, [r8 + CE_BEF_OFF_Y]
    jmp .edpb_y_ok
.edpb_top:
    test r9d, CEPF_BOT
    jnz .edpb_y_ok
    add edx, [r8 + CE_BEF_OFF_Y]
.edpb_y_ok:
    mov [r10 + LITEM_Y], edx

.edp_aft:
    test dword [r8 + CE_POS_MASK], CEPM_AFT_BOX
    jz .patch_abs_h100
    mov eax, [r8 + CE_AFT_FLAGS]
    test eax, CEPF_ABS
    jnz .edpa_abs
    test eax, CEPF_INLINE
    jz .patch_abs_h100

    ; --- Deferred inline-block ::after separator (e.g. rotated 1px border-right "/") ---
    mov edi, [r8 + CE_AFT_BR_COL]
    mov esi, [r8 + CE_AFT_BR_W]
    test esi, esi
    jg .edpa_i_col
    mov edi, [r8 + CE_AFT_BL_COL]
    mov esi, [r8 + CE_AFT_BL_W]
.edpa_i_col:
    test esi, esi
    jle .patch_abs_h100
    test edi, 0xFF000000
    jz .patch_abs_h100
    ; Compute max child right X inside [children_istart .. LAY_ITEM_COUNT)
    mov r9, [rbx + LCTX_LAY]
    mov r10, [r9 + LAY_ITEMS_PTR]
    mov edx, [rsp + 284]        ; children_istart
    mov r11d, [r9 + LAY_ITEM_COUNT]
    mov r15d, [rsp + 192]       ; fallback box_x0
.edpa_mr_loop:
    cmp edx, r11d
    jge .edpa_mr_done
    movsxd rax, edx
    shl rax, 6
    cmp dword [r10 + rax + LITEM_KIND], 0
    je .edpa_mr_n
    mov esi, [r10 + rax + LITEM_X]
    add esi, [r10 + rax + LITEM_W]
    cmp esi, r15d
    cmovg r15d, esi
.edpa_mr_n:
    inc edx
    jmp .edpa_mr_loop
.edpa_mr_done:
    mov esi, [r8 + CE_AFT_H]
    cmp esi, 4
    jge .edpa_ih_ok
    mov esi, 11
.edpa_ih_ok:
    push rcx
    push r8
    push rdi
    push rsi
    push r15
    call lay_alloc_item
    pop r15                     ; max_r
    pop rsi                     ; sep_h
    pop rdi                     ; col
    pop r8                      ; ext
    pop rcx                     ; box_total_h
    test rax, rax
    jz .patch_abs_h100
    ; Vertically center sep_h inside box_total_h
    mov edx, ecx
    sub edx, esi
    sar edx, 1
    add edx, [rsp + 56]         ; y_top
    add r15d, 6                 ; 6px leading gap
    test dword [r8 + CE_AFT_FLAGS], CEPF_ROTATED
    jz .edpa_vert
    mov dword [rax + LITEM_KIND], LKIND_SLANT_LINE
    mov [rax + LITEM_X], r15d
    mov [rax + LITEM_Y], edx
    mov dword [rax + LITEM_W], 3 ; 15-deg slant over ~11px
    mov [rax + LITEM_H], esi
    mov [rax + LITEM_FG], edi
    mov [rax + LITEM_NODE_IDX], r12d
    jmp .patch_abs_h100
.edpa_vert:
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov [rax + LITEM_X], r15d
    mov [rax + LITEM_Y], edx
    mov dword [rax + LITEM_W], 1
    mov [rax + LITEM_H], esi
    mov [rax + LITEM_BG], edi
    mov [rax + LITEM_NODE_IDX], r12d
    jmp .patch_abs_h100

.edpa_abs:
    ; --- Deferred position:absolute ::after (e.g. active tab #fd8c73 underline!) ---
    mov edi, [r8 + CE_AFT_BG]
    test edi, 0xFF000000
    jz .patch_abs_h100
    push rcx
    push r8
    push rdi
    push rax
    call lay_alloc_item
    pop r9                      ; aft_flags
    pop rdi                     ; bg_col
    pop r8                      ; ext
    pop rcx                     ; box_total_h
    test rax, rax
    jz .patch_abs_h100
    mov dword [rax + LITEM_KIND], LKIND_RECT
    mov edx, [rsp + 192]        ; box_x0
    mov [rax + LITEM_X], edx
    mov edx, [rsp + 196]        ; box_w
    mov [rax + LITEM_W], edx
    mov esi, [r8 + CE_AFT_H]
    test esi, esi
    jg .edpaa_h_ok
    mov esi, ecx
.edpaa_h_ok:
    mov edx, [rsp + 56]         ; box_start_y
    test r9d, CEPF_TOP
    jnz .edpaa_top
    test r9d, CEPF_BOT
    jz .edpaa_y_ok
    add edx, ecx
    sub edx, esi
    sub edx, [r8 + CE_AFT_OFF_Y]
    jmp .edpaa_y_ok
.edpaa_top:
    test r9d, CEPF_BOT
    jnz .edpaa_y_ok
    add edx, [r8 + CE_AFT_OFF_Y]
.edpaa_y_ok:
    ; Honor host CE_CLIP_INSET_Y & border-radius on full-box ::after overlays (e.g. skeleton shimmer)
    cmp dword [r8 + CE_AFT_H], 0
    jg .edpaa_st
    mov r10d, [r8 + CE_CLIP_INSET_Y]
    test r10d, r10d
    jle .edpaa_rad
    lea r11d, [r10d + r10d]
    cmp esi, r11d
    jle .edpaa_rad
    add edx, r10d
    sub esi, r11d
.edpaa_rad:
    movzx r10d, byte [r13 + NODE_STYLE_RADIUS]
    test r10d, r10d
    jz .edpaa_st
    shl r10d, 8
    or r10d, LFLAG_ROUNDED
    mov [rax + LITEM_FLAGS], r10d
.edpaa_st:
    mov [rax + LITEM_H], esi
    mov [rax + LITEM_Y], edx
    mov [rax + LITEM_BG], edi
    mov [rax + LITEM_NODE_IDX], r12d

.patch_abs_h100:
    ; CSS2.1 §10.6.4: if this is a positioned containing block, resolve any deferred abs height:100% backdrops!
    test dword [r13 + NODE_FLAGS], (NFLAG_POS_REL | NFLAG_POS_ABS | NFLAG_POS_FIXED)
    jz .chk_overflow_clip
    test ecx, ecx
    jle .chk_overflow_clip
    mov r10, [rbx + LCTX_LAY]
    mov r11, [r10 + LAY_ITEMS_PTR]
    mov edx, [rsp + 168]        ; istart
    mov eax, [r10 + LAY_ITEM_COUNT]
.pah_loop:
    cmp edx, eax
    jge .chk_overflow_clip
    cmp edx, [rsp + 48]         ; NEVER clear our OWN deferred LFLAG_ABS_H100!
    je .pah_next
    movsxd r8, edx
    shl r8, 6
    test dword [r11 + r8 + LITEM_FLAGS], LFLAG_ABS_H100
    jz .pah_next
    and dword [r11 + r8 + LITEM_FLAGS], ~LFLAG_ABS_H100
    mov [r11 + r8 + LITEM_H], ecx
.pah_next:
    inc edx
    jmp .pah_loop

.chk_overflow_clip:
    ; Record clickable HKIND_BUTTON hit-rect for <button> containers (inline-block/block/flex)!
    cmp r14d, TAG_BUTTON
    jne .chk_ovf_go
    push rcx
    sub rsp, 8
    mov edi, HKIND_BUTTON
    mov esi, [rsp + 192 + 16]   ; box_x0
    mov edx, [rsp + 56 + 16]    ; box_start_y
    mov r8d, ecx                ; total_h
    mov ecx, [rsp + 196 + 16]   ; box_w
    mov r9d, r12d
    call lay_add_hit
    add rsp, 8
    pop rcx
.chk_ovf_go:
    ; General CSS2.1 overflow: hidden clipping (LKIND_CLIP_PUSH/POP + lay_clip_items!)
    test dword [r13 + NODE_FLAGS], NFLAG_OVERFLOW_HIDDEN
    jz .add_mbot
    ; Patch LKIND_CLIP_PUSH to padding box & emit LKIND_CLIP_POP
    mov eax, [rsp + 316]        ; clip_push_idx
    test eax, eax
    js .ovf_legacy_clip
    push rcx                    ; save total_h
    mov r10, [rbx + LCTX_LAY]
    mov rsi, [r10 + LAY_ITEMS_PTR]
    movsxd rax, eax
    shl rax, 6
    mov edx, [rsp + 192 + 8]    ; box_x0
    mov edi, [rsp + 56 + 8]     ; box_start_y
    mov r8d, [rsp + 196 + 8]    ; box_w
    mov r9d, ecx                ; total_h
    mov r11, [rsp + 144 + 8]    ; ext_ptr
    test r11, r11
    jz .cp_patch
    add edx, [r11 + CE_BL_W]
    sub r8d, [r11 + CE_BL_W]
    sub r8d, [r11 + CE_BR_W]
    add edi, [r11 + CE_BT_W]
    sub r9d, [r11 + CE_BT_W]
    sub r9d, [r11 + CE_BB_W]
.cp_patch:
    test r8d, r8d
    jns .cp_w_ok
    xor r8d, r8d
.cp_w_ok:
    test r9d, r9d
    jns .cp_h_ok
    xor r9d, r9d
.cp_h_ok:
    mov [rsi + rax + LITEM_X], edx
    mov [rsi + rax + LITEM_Y], edi
    mov [rsi + rax + LITEM_W], r8d
    mov [rsi + rax + LITEM_H], r9d
    ; Emit matching LKIND_CLIP_POP
    call lay_alloc_item
    test rax, rax
    jz .cp_pop_done
    mov dword [rax + LITEM_KIND], LKIND_CLIP_POP
    mov [rax + LITEM_NODE_IDX], r12d
.cp_pop_done:
    pop rcx                     ; restore total_h
.ovf_legacy_clip:
    mov r10, [rbx + LCTX_LAY]
    mov edi, [rsp + 168]        ; node_istart
    mov esi, [r10 + LAY_ITEM_COUNT]
    mov edx, [rsp + 192]        ; cx0 = box_x0
    mov r8d, edx
    add r8d, [rsp + 196]        ; cx1 = box_x0 + box_w
    mov r9d, [rsp + 56]         ; cy0 = box_start_y
    push rcx                    ; save total_h
    mov ecx, r9d                ; cy0
    add r9d, [rsp]              ; cy1 = box_start_y + total_h
    call lay_clip_items
    pop rcx

.add_mbot:
    ; Handle display: inline-block completion (advance horizontal line cursor instead of vertical!)
    cmp dword [rsp + 244], 0
    je .add_mbot_blk
    mov eax, [rsp + 196]        ; ib_w
    add eax, [rsp + 256]        ; ib_start_x + ib_w
    mov [rsp + 216], eax        ; new cur_x
    add eax, [r13 + NODE_STYLE_M_RIGHT]
    mov [rsp + 228], eax        ; save line_max_x update
    mov [rsp + 256], ecx        ; save ib_h
    jmp .restore_ctx
.add_mbot_blk:
    ; Propagate explicit-width / floated block outer right edge to parent shrink-to-fit!
    mov r8, [rsp + 144]
    test r8, r8
    jz .stf_prop_chk_flt
    cmp dword [r8 + CE_WIDTH], 0
    jne .stf_prop_do
.stf_prop_chk_flt:
    cmp dword [rsp + 152], 0
    je .stf_prop_done
.stf_prop_do:
    mov eax, [rsp + 192]
    add eax, [rsp + 196]
    cmp eax, [rsp + 292]
    jle .stf_prop_done
    mov [rsp + 292], eax        ; update parent's saved LCTX_STF_MAX_R!
.stf_prop_done:
    ; Apply bottom margin with CSS2.1 §8.3.1 collapsing (plain add for floats!)
    mov edi, [rsp + 64]         ; m_bot
    cmp dword [rsp + 152], 0
    jne .add_mbot_flt
    call lay_collapse_margin
    jmp .restore_ctx
.add_mbot_flt:
    add [rbx + LCTX_CUR_Y], edi

.restore_ctx:
    ; Finalize active float placement: tag items with LFLAG_FLOAT_FG (CSS2.1 Appendix E Step 5),
    ; record float rect & restore cur_y to float_start_y
    mov eax, [rsp + 152]
    test eax, eax
    jz .after_float_done
    ; Tag all items emitted inside this float with LFLAG_FLOAT_FG!
    mov r8, [rbx + LCTX_LAY]
    mov r9, [r8 + LAY_ITEMS_PTR]
    mov edx, [rsp + 168]        ; node_istart
    mov esi, [r8 + LAY_ITEM_COUNT]
.flt_tag_loop:
    cmp edx, esi
    jge .flt_tag_done
    movsxd r10, edx
    shl r10, 6
    or dword [r9 + r10 + LITEM_FLAGS], LFLAG_FLOAT_FG
    inc edx
    jmp .flt_tag_loop
.flt_tag_done:
    mov ecx, [rbx + LCTX_CUR_Y]
    mov edx, [rsp + 160]        ; float_box_w
    add edx, [r13 + NODE_STYLE_M_LEFT]
    add edx, [r13 + NODE_STYLE_M_RIGHT]
    cmp eax, 1
    jne .flt_fin_r
    add [rel g_flt_left_w], edx
    cmp ecx, [rel g_flt_left_end_y]
    jle .flt_restore_y
    mov [rel g_flt_left_end_y], ecx
    jmp .flt_restore_y
.flt_fin_r:
    add [rel g_flt_right_w], edx
    cmp ecx, [rel g_flt_right_end_y]
    jle .flt_restore_y
    mov [rel g_flt_right_end_y], ecx
.flt_restore_y:
    mov eax, [rsp + 156]
    mov [rbx + LCTX_CUR_Y], eax
.after_float_done:

    ; Apply CSS visibility: hidden (keep layout space, zero out painted item kinds!)
    mov r9, [rsp + 144]
    test r9, r9
    jz .after_vis
    test dword [r9 + CE_POS_MASK], CEPM_VIS_HIDDEN
    jz .after_vis
    mov r10, [rbx + LCTX_LAY]
    mov r11, [r10 + LAY_ITEMS_PTR]
    mov edx, [rsp + 168]
    mov esi, [r10 + LAY_ITEM_COUNT]
.vis_loop:
    cmp edx, esi
    jge .after_vis
    movsxd rcx, edx
    shl rcx, 6
    mov dword [r11 + rcx + LITEM_KIND], 0
    inc edx
    jmp .vis_loop
.after_vis:

    ; Apply CSS3 opacity (NODE_OPACITY_OFF), z-index (CE_Z_INDEX > 0), and transform: translate(tx,ty)
    movzx r8d, byte [r13 + NODE_OPACITY_OFF]
    shl r8d, 24                 ; opacity in bits 24..31
    mov r9, [rsp + 144]
    test r9, r9
    jz .css3_tag_items
    cmp dword [r9 + CE_Z_INDEX], 0
    jle .css3_tag_items
    or r8d, LFLAG_ELEVATED
.css3_tag_items:
    test r8d, r8d
    jz .css3_transform
    mov r10, [rbx + LCTX_LAY]
    mov r11, [r10 + LAY_ITEMS_PTR]
    mov edx, [rsp + 168]
    mov esi, [r10 + LAY_ITEM_COUNT]
.c3t_loop:
    cmp edx, esi
    jge .css3_transform
    movsxd rcx, edx
    shl rcx, 6
    or [r11 + rcx + LITEM_FLAGS], r8d
    inc edx
    jmp .c3t_loop

.css3_transform:
    ; Combine transform: translate(tx,ty) + translate(tx%,ty%) + CSS2.1 position: relative!
    xor r8d, r8d                ; total dx
    xor r9d, r9d                ; total dy
    mov r10, [rsp + 144]
    test r10, r10
    jz .pos_tag_start
    add r8d, [r10 + CE_TX]
    add r9d, [r10 + CE_TY]
    ; Percentage transforms: dx += (box_w * CE_TX_PCT) / 100, dy += (box_h * CE_TY_PCT) / 100
    mov eax, [r10 + CE_TX_PCT]
    or eax, [r10 + CE_TY_PCT]
    test eax, eax
    jnz .tx_pct_apply
    test byte [r10 + CE_EXTRA_FLAGS], CEEF_HAS_TX_PCT
    jz .rel_pos_chk
.tx_pct_apply:
    mov eax, [r10 + CE_TX_PCT]
    test eax, eax
    jz .ty_pct_apply
    imul eax, [rsp + 196]       ; box_w * tx_pct
    cdq
    mov ecx, 100
    idiv ecx
    add r8d, eax
.ty_pct_apply:
    mov eax, [r10 + CE_TY_PCT]
    test eax, eax
    jz .rel_pos_chk
    imul eax, [rsp + 320]       ; box_total_h * ty_pct
    cdq
    mov ecx, 100
    idiv ecx
    add r9d, eax
.rel_pos_chk:
    ; bottom-anchored absolute/fixed box (top:auto): its height is known only now, lift it by that height
    test dword [r13 + NODE_FLAGS], (NFLAG_POS_ABS | NFLAG_POS_FIXED)
    jz .rel_pos_chk2
    mov eax, [r10 + CE_POS_MASK]
    test eax, CEPM_TOP
    jnz .rel_pos_chk2
    test eax, CEPM_BOTTOM
    jz .rel_pos_chk2
    sub r9d, [rsp + 320]
.rel_pos_chk2:
    test dword [r13 + NODE_FLAGS], NFLAG_POS_REL
    jz .do_shift_chk
    mov eax, [r10 + CE_POS_MASK]
    test eax, CEPM_LEFT
    jz .rel_chk_r
    add r8d, [r10 + CE_LEFT]
    jmp .rel_chk_t
.rel_chk_r:
    test eax, CEPM_RIGHT
    jz .rel_chk_t
    sub r8d, [r10 + CE_RIGHT]
.rel_chk_t:
    test eax, CEPM_TOP
    jz .rel_chk_b
    add r9d, [r10 + CE_TOP]
    jmp .do_shift_chk
.rel_chk_b:
    test eax, CEPM_BOTTOM
    jz .do_shift_chk
    sub r9d, [r10 + CE_BOTTOM]
.do_shift_chk:
    mov eax, r8d
    or eax, r9d
    jz .pos_tag_start
    mov r10, [rbx + LCTX_LAY]
    mov edi, [rsp + 168]        ; istart
    mov esi, [r10 + LAY_ITEM_COUNT]
    mov edx, [rsp + 164]        ; hstart
    mov ecx, [r10 + LAY_HIT_COUNT]
    call lay_shift_range

.pos_tag_start:
    ; Tag emitted items with LFLAG_FIXED / LFLAG_STICKY if positioned
    mov eax, [rsp + 124]
    test eax, eax
    jz .pos_tag_done
    mov ecx, LFLAG_FIXED
    test eax, NFLAG_POS_FIXED
    jnz .pos_mark
    mov ecx, LFLAG_STICKY
.pos_mark:
    mov r8, [rbx + LCTX_LAY]
    mov r9, [r8 + LAY_ITEMS_PTR]
    mov edx, [rsp + 128]        ; pos_istart
    mov esi, [r8 + LAY_ITEM_COUNT]
.pm_loop:
    cmp edx, esi
    jge .pos_after_mark
    movsxd r10, edx
    shl r10, 6
    or [r9 + r10 + LITEM_FLAGS], ecx
    inc edx
    jmp .pm_loop
.pos_after_mark:
    test dword [rsp + 124], NFLAG_POS_FIXED
    jz .pos_tag_done
    mov eax, [rsp + 132]
    mov [rbx + LCTX_CUR_Y], eax
.pos_tag_done:
    ; Restore shrink-to-fit state, containing block, font/line-height & text style state
    mov eax, [rsp + 328]
    mov [rbx + LCTX_TSTYLE], eax
    mov eax, [rsp + 288]
    mov [rbx + LCTX_ABS_STF], eax
    mov eax, [rsp + 292]
    mov [rbx + LCTX_STF_MAX_R], eax
    cmp dword [rsp + 312], 0
    je .mc_no_restore
    mov eax, [rsp + 296]
    mov [rbx + LCTX_MC_POS], eax
    mov eax, [rsp + 300]
    mov [rbx + LCTX_MC_NEG], eax
.mc_no_restore:
    mov eax, [rsp + 200]
    mov [rbx + LCTX_CB_X], eax
    mov eax, [rsp + 204]
    mov [rbx + LCTX_CB_Y], eax
    mov eax, [rsp + 208]
    mov [rbx + LCTX_CB_W], eax
    mov eax, [rsp + 212]
    mov [rbx + LCTX_CB_H], eax
    mov eax, [rsp + 248]
    mov [rbx + LCTX_FONT_PX], eax
    mov eax, [rsp + 252]
    mov [rbx + LCTX_LINE_MIN_H], eax

    lea rdi, [rbx + LCTX_LEFT_X]
    mov rsi, rsp
    mov edx, 48
    call mem_copy
    mov eax, [rsp + 104]
    mov [rbx + LCTX_IN_CODE], eax

    ; If position: absolute, restore saved normal flow cursor completely!
    cmp dword [rsp + 240], 0
    je .chk_ib_restore
    mov eax, [rsp + 216]
    mov [rbx + LCTX_CUR_X], eax
    mov eax, [rsp + 220]
    mov [rbx + LCTX_CUR_Y], eax
    mov eax, [rsp + 224]
    mov [rbx + LCTX_LINE_H], eax
    mov eax, [rsp + 228]
    mov [rbx + LCTX_LINE_MAX_X], eax
    mov eax, [rsp + 232]
    mov [rbx + LCTX_LINE_START_I], eax
    mov eax, [rsp + 236]
    mov [rbx + LCTX_LINE_START_H], eax
    jmp .epilogue

.chk_ib_restore:
    ; If display: inline-block / inline-flex, restore line Y & line_start indices and advance cur_x / line_h!
    cmp dword [rsp + 244], 0
    je .chk_blk_restore
    mov eax, [rsp + 220]
    mov [rbx + LCTX_CUR_Y], eax
    mov eax, [rsp + 232]
    mov [rbx + LCTX_LINE_START_I], eax
    mov eax, [rsp + 236]
    mov [rbx + LCTX_LINE_START_H], eax
    mov eax, [rsp + 228]        ; ib_end_x + m_right
    mov [rbx + LCTX_CUR_X], eax
    cmp eax, [rbx + LCTX_LINE_MAX_X]
    jle .ib_lh
    mov [rbx + LCTX_LINE_MAX_X], eax
.ib_lh:
    mov eax, [rsp + 224]        ; saved line_h
    cmp eax, [rsp + 256]        ; ib_h
    jge .ib_lh_st
    mov eax, [rsp + 256]
.ib_lh_st:
    mov [rbx + LCTX_LINE_H], eax
    jmp .epilogue

.chk_blk_restore:
    cmp dword [rsp + 60], 0
    je .epilogue
    mov eax, [rbx + LCTX_LEFT_X]
    mov [rbx + LCTX_CUR_X], eax
    mov [rbx + LCTX_LINE_MAX_X], eax

.epilogue:
    ; Restore outer table fixed column count if this node was a <table>
    mov eax, [rsp + 344]
    test eax, 0x80000000
    jz .ep_dec
    and eax, 0x7FFFFFFF
    mov [rel g_tbl_col_cnt], eax
.ep_dec:
    dec dword [rbx + LCTX_DEPTH]
    add rsp, 368
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
.ret_early:
    ret

; ============================================================================
; layout_build(rdi=state_ptr)
; Builds all LayoutItems and HitRegions from BrowserState's DomDoc.
; ============================================================================
layout_build:
    push rbx
    push r12
    sub rsp, LCTX_SIZE + 8      ; aligned

    mov rbx, rsp                ; rbx = LayoutCtx*
    mov r12, rdi                ; BrowserState*
    mov rdi, rbx
    mov esi, LCTX_SIZE
    call mem_zero

    mov [rbx + LCTX_STATE], r12
    lea rax, [r12 + BS_DOC]
    mov [rbx + LCTX_DOC], rax
    mov rcx, [rax + DOC_NODES_PTR]
    mov [rbx + LCTX_NODES], rcx
    mov rcx, [rax + DOC_ATTRS_PTR]
    mov [rbx + LCTX_ATTRS], rcx
    mov rcx, [rax + DOC_IMAGES_PTR]
    mov [rbx + LCTX_IMAGES], rcx

    lea rdx, [r12 + BS_LAYOUT]
    mov [rbx + LCTX_LAY], rdx
    mov dword [rdx + LAY_ITEM_COUNT], 0
    mov dword [rdx + LAY_HIT_COUNT], 0

    ; Viewport dimensions from framebuffer
    mov eax, [r12 + BS_FB + FB_WIDTH]
    test eax, eax
    jnz .w_ok
    mov eax, ASSEMBLIUM_DEFAULT_W
.w_ok:
    mov [rdx + LAY_VIEWPORT_W], eax
    mov ecx, [r12 + BS_FB + FB_HEIGHT]
    test ecx, ecx
    jnz .h_ok
    mov ecx, ASSEMBLIUM_DEFAULT_H
.h_ok:
    cmp dword [r12 + BS_DRAW_CHROME], 0
    je .vp_set
    sub ecx, CHROME_HEADER_H + CHROME_BOT_H
    cmp dword [r12 + BS_DEVTOOLS_OPEN], 0
    je .vp_chk_min
    sub ecx, DEVTOOLS_H
.vp_chk_min:
    cmp ecx, 64
    jge .vp_set
    mov ecx, 64
.vp_set:
    mov [rdx + LAY_VIEWPORT_H], ecx

    ; Initialize initial containing block (0, 0, vp_w, vp_h) and defaults
    mov dword [rbx + LCTX_CB_X], 0
    mov dword [rbx + LCTX_CB_Y], 0
    mov [rbx + LCTX_CB_W], eax
    mov [rbx + LCTX_CB_H], ecx
    mov dword [rbx + LCTX_FONT_PX], 16
    mov dword [rbx + LCTX_LINE_MIN_H], 0

    ; If <body> has explicit CSS margin/width/border, start at (0,0) so CSS margins are exact!
    ; Otherwise keep cozy default 24px/20px viewport margins for plain pages.
    mov edi, 24                 ; default left_x
    mov esi, 20                 ; default cur_y
    mov r8, [rbx + LCTX_DOC]
    mov r9d, [r8 + DOC_BODY_NODE]
    test r9d, r9d
    js .init_margins
    push rax
    push rdi
    push rsi
    mov edi, r9d
    call css_get_ext
    pop rsi
    pop rdi
    mov r10, rax
    pop rax
    test r10, r10
    jz .init_margins
    mov r11d, [r10 + CE_POS_MASK]
    test r11d, (CEPM_MT_SET | CEPM_MB_SET)
    jnz .zero_vp_margins
    cmp dword [r10 + CE_WIDTH], 0
    jne .zero_vp_margins
    jmp .init_margins
.zero_vp_margins:
    xor edi, edi
    xor esi, esi
.init_margins:
    mov [rbx + LCTX_LEFT_X], edi
    sub eax, edi
    cmp eax, 88
    jge .rx_ok
    mov eax, 88
.rx_ok:
    mov [rbx + LCTX_RIGHT_X], eax
    mov [rbx + LCTX_CUR_X], edi
    mov [rbx + LCTX_LINE_MAX_X], edi
    mov [rbx + LCTX_CUR_Y], esi
    mov dword [rbx + LCTX_FG], COL_TEXT_DEFAULT
    mov dword [rbx + LCTX_BG], COL_WHITE
    mov dword [rbx + LCTX_SCALE], 1
    mov dword [rbx + LCTX_LINK_NODE], -1

    ; Reset active CSS float tracker
    mov dword [rel g_flt_left_w], 0
    mov dword [rel g_flt_left_end_y], 0
    mov dword [rel g_flt_right_w], 0
    mov dword [rel g_flt_right_end_y], 0

    ; Walk from DOC_BODY_NODE if valid, else node 0
    mov rax, [rbx + LCTX_DOC]
    cmp dword [rax + DOC_NODE_COUNT], 0
    jle .finish
    mov edi, [rax + DOC_BODY_NODE]
    test edi, edi
    jns .do_walk
    xor edi, edi
.do_walk:
    call lay_walk_node
    xor edi, edi
    call lay_flush_line

.finish:
    mov eax, [rbx + LCTX_CUR_Y]
    cmp eax, [rel g_flt_left_end_y]
    jge .fin_rflt
    mov eax, [rel g_flt_left_end_y]
.fin_rflt:
    cmp eax, [rel g_flt_right_end_y]
    jge .fin_h
    mov eax, [rel g_flt_right_end_y]
.fin_h:
    mov rdx, [rbx + LCTX_LAY]
    cmp eax, [rdx + LAY_VIEWPORT_H]
    jle .fin_set                ; content fits the viewport (e.g. height:100vh): no scrollbar, as in other browsers
    add eax, 32                 ; bottom breathing room
.fin_set:
    mov [rdx + LAY_CONTENT_H], eax

    add rsp, LCTX_SIZE + 8
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal helper: append_bytes(rdi=dst_ptr_ptr, rsi=src, rdx=len)
; ============================================================================
append_bytes:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rdx
    mov rdi, [rbx]
    call mem_copy
    add [rbx], r12
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal helper: append_fixed1(rdi=dst_ptr_ptr, rsi=val_x10)
; Formats val_x10 (tenths) as "<int>.<frac>" into *dst_ptr_ptr.
; ============================================================================
append_fixed1:
    push rbx
    sub rsp, 40
    mov rbx, rdi
    mov rax, rsi
    xor edx, edx
    mov rcx, 10
    div rcx                     ; rax = int part, rdx = frac (0..9)
    push rdx
    mov rdi, rax
    lea rsi, [rsp + 8]
    call u64_to_dec
    mov rdi, [rbx]
    lea rsi, [rsp + 8]
    mov rdx, rax
    push rax
    call mem_copy
    pop rax
    add [rbx], rax
    pop rdx
    mov rcx, [rbx]
    mov byte [rcx], '.'
    add dl, '0'
    mov [rcx + 1], dl
    add qword [rbx], 2
    add rsp, 40
    pop rbx
    ret

; ============================================================================
; Internal helper: lay_fit_text_len(rdi=ptr, esi=len, edx=flags, ecx=max_px) -> eax = fit_len
; Binary searches max prefix length whose font_measure_text width <= max_px.
; ============================================================================
lay_fit_text_len:
    test rdi, rdi
    jz .ret0
    test esi, esi
    jle .ret0
    test ecx, ecx
    jle .ret0
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                ; ptr
    mov r12d, edx               ; flags
    mov r13d, ecx               ; max_px
    mov r14d, esi               ; hi = len

    ; Fast check: does whole string already fit?
    mov rdi, rbx
    mov esi, r14d
    mov edx, r12d
    call fb_measure_text
    cmp eax, r13d
    jle .fits_all

    ; Binary search [0 .. hi]
    xor r15d, r15d              ; best = 0
    mov ecx, 1                  ; lo = 1
.bs:
    cmp ecx, r14d
    jg .bs_done
    mov eax, ecx
    add eax, r14d
    shr eax, 1                  ; mid
    push rcx
    push rax
    mov rdi, rbx
    mov esi, eax
    mov edx, r12d
    call fb_measure_text
    mov edx, eax
    pop rax                     ; mid
    pop rcx                     ; lo
    cmp edx, r13d
    jg .too_wide
    mov r15d, eax               ; best = mid
    lea ecx, [eax + 1]
    jmp .bs
.too_wide:
    lea r14d, [eax - 1]
    jmp .bs
.bs_done:
    mov eax, r15d
    jmp .out
.fits_all:
    mov eax, r14d
.out:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.ret0:
    xor eax, eax
    ret

; ============================================================================
; Internal helper: lay_tail_fit_text(rdi=ptr, esi=len, edx=flags, ecx=max_px,
;                                    r8=out_start_off_ptr) -> eax = vis_len
; Finds shortest tail-scroll start offset so ptr[start..len) fits in max_px.
; ============================================================================
lay_tail_fit_text:
    test r8, r8
    jz .tf_chk
    mov dword [r8], 0
.tf_chk:
    test rdi, rdi
    jz .ret0
    test esi, esi
    jle .ret0
    test ecx, ecx
    jle .ret0
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 8                  ; 6 pushes + ret + 8 = 64 (16-byte aligned)

    mov rbx, rdi                ; ptr
    mov r12d, esi               ; total_len
    mov r13d, edx               ; flags
    mov r14d, ecx               ; max_px
    mov rbp, r8                 ; out_start_off_ptr

    ; Fast check: does full string fit?
    mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    call fb_measure_text
    cmp eax, r14d
    jle .tf_all

    ; Binary search smallest start in [1 .. total_len] whose suffix fits <= max_px
    mov ecx, 1                  ; lo = 1
    mov r15d, r12d              ; hi = total_len, best_start = total_len
    mov r8d, r12d               ; best_start
.bs:
    cmp ecx, r15d
    jg .bs_done
    mov eax, ecx
    add eax, r15d
    shr eax, 1                  ; mid = start candidate
    sub rsp, 8
    push rcx
    push r8
    push rax
    lea rdi, [rbx + rax]
    mov esi, r12d
    sub esi, eax
    mov edx, r13d
    call fb_measure_text
    mov edx, eax
    pop rax                     ; mid
    pop r8                      ; best_start
    pop rcx                     ; lo
    add rsp, 8
    cmp edx, r14d
    jg .need_more_skip
    mov r8d, eax                ; mid fits -> try smaller start
    lea r15d, [eax - 1]
    jmp .bs
.need_more_skip:
    lea ecx, [eax + 1]
    jmp .bs
.bs_done:
    test rbp, rbp
    jz .tf_ret
    mov [rbp], r8d
.tf_ret:
    mov eax, r12d
    sub eax, r8d                ; vis_len
    jmp .out
.tf_all:
    mov eax, r12d
.out:
    add rsp, 8
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.ret0:
    xor eax, eax
    ret

; ============================================================================
; Internal helper: chrome_tab_width(edi=fb_w, esi=tab_count) -> eax = tab_w
; Shared exact tab pill stride between layout_paint and layout_hit_test.
; ============================================================================
chrome_tab_width:
    cmp esi, 1
    jge .tc_ok
    mov esi, 1
.tc_ok:
    mov eax, edi
    sub eax, 60
    cmp eax, 64
    jge .av_ok
    mov eax, 64
.av_ok:
    xor edx, edx
    div esi
    cmp eax, 210
    jle .max_ok
    mov eax, 210
.max_ok:
    cmp eax, 64
    jge .min_ok
    mov eax, 64
.min_ok:
    ret

; ============================================================================
; Internal helper: lay_find_ci(rdi=hay, esi=hay_len, rdx=needle, ecx=nlen, r8d=start) -> eax
; Case-insensitive substring search starting at offset r8d. Returns offset or -1.
; ============================================================================
lay_find_ci:
    test rdi, rdi
    jz .miss
    test rdx, rdx
    jz .miss
    test ecx, ecx
    jle .miss
    mov r9d, esi
    sub r9d, ecx                ; max_pos = hay_len - nlen
    cmp r8d, r9d
    jg .miss
.outer:
    cmp r8d, r9d
    jg .miss
    xor r10d, r10d              ; j = 0
.inner:
    cmp r10d, ecx
    jge .hit
    lea eax, [r8d + r10d]
    movzx eax, byte [rdi + rax]
    movzx r11d, byte [rdx + r10]
    cmp al, 'A'
    jb .a_ok
    cmp al, 'Z'
    ja .a_ok
    add al, 32
.a_ok:
    cmp r11b, 'A'
    jb .b_ok
    cmp r11b, 'Z'
    ja .b_ok
    add r11b, 32
.b_ok:
    cmp al, r11b
    jne .next_pos
    inc r10d
    jmp .inner
.next_pos:
    inc r8d
    jmp .outer
.hit:
    mov eax, r8d
    ret
.miss:
    mov eax, -1
    ret

; ============================================================================
; Internal helper: lay_blend_opacity(eax=color_argb, ecx=litem_flags) -> eax
; Multiplies ARGB alpha channel by NODE_OPACITY_OFF (bits 24..31, 1..254) so
; fb.asm composites translucent backgrounds, borders, gradients, shadows, and text.
; Preserves all registers except eax, ecx, r10, r11.
; ============================================================================
lay_blend_opacity:
    shr ecx, 24
    test ecx, ecx
    jz .done
    cmp ecx, 255
    jae .done
    mov r10d, eax
    shr r10d, 24                ; existing alpha (0..255)
    test r10d, r10d
    jz .done
    imul r10d, ecx
    add r10d, 128
    shr r10d, 8                 ; new_a = (a * op + 128) >> 8
    shl r10d, 24
    and eax, 0x00FFFFFF
    or eax, r10d
.done:
    ret

; ============================================================================
; layout_paint(rdi=state_ptr, rsi=draw_chrome)
; Paints page background, clipped LayoutItems (4 CSS2.1 Appendix E passes +
; hardware-like clip stack, gradients, box-shadows, styled typography, opacity),
; Ctrl+F match highlights + Find Bar, scrollbar, Multi-Tab Chrome,
; Split-Pane F12 DevTools drawer, and Bottom Live Telemetry HUD.
; ============================================================================
layout_paint:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 712                ; 6 pushes + ret + 712 = 768 (16-byte aligned!)

    ; Locals:
    ; [rbp - 48]  = state_ptr
    ; [rbp - 56]  = draw_chrome (i32)
    ; [rbp - 60]  = vp_y0 (i32)
    ; [rbp - 64]  = vp_y1 (i32)
    ; [rbp - 72]  = fb_ptr
    ; [rbp - 80]  = cur_ptr (for telemetry formatting)
    ; [rbp - 84]  = tmp_start_off (i32)
    ; [rbp - 88]  = tab_count (i32)
    ; [rbp - 92]  = active_tab (i32)
    ; [rbp - 96]  = tab_w (i32)
    ; [rbp - 100] = tab_idx (i32)
    ; [rbp - 104] = tab_x (i32)
    ; [rbp - 108] = paint_pass (0..3)
    ; [rbp - 112] = find_match_cursor (running match index across LKIND_TEXT)
    ; [rbp - 116] = find_active_flag (1 if BS_FIND_OPEN && BS_FIND_LEN > 0)
    ; [rbp - 120] = tmp_item_flags
    ; [rbp - 124] = tmp_screen_y
    ; [rbp - 128] = tmp_search_off
    ; [rbp - 384] = telem_buf[256]
    ; [rbp - 432] = find_cnt_buf[32]
    ; [rbp - 440] = clip_depth (i32, 0..16)
    ; [rbp - 444] = tmp_px_size (i32)
    ; [rbp - 448] = tmp_style_flags (i32)
    ; [rbp - 704 .. rbp - 449] = clip_stack[16] (16 * 16B: x0, y0, x1, y1)
    mov [rbp - 48], rdi
    mov [rbp - 56], esi
    mov rbx, rdi                ; BrowserState*
    lea r12, [rbx + BS_FB]      ; Framebuffer*
    mov [rbp - 72], r12

    ; Determine viewport [vp_y0, vp_y1)
    xor eax, eax
    mov ecx, [r12 + FB_HEIGHT]
    test esi, esi
    jz .vp_ok
    mov eax, CHROME_HEADER_H
    sub ecx, CHROME_BOT_H
    cmp dword [rbx + BS_DEVTOOLS_OPEN], 0
    je .vp_ok
    sub ecx, DEVTOOLS_H
    lea edx, [eax + 32]
    cmp ecx, edx
    jge .vp_ok
    mov ecx, edx
.vp_ok:
    mov [rbp - 60], eax
    mov [rbp - 64], ecx

    ; Fill page background: check <html> first if <body> has explicit box (width/border), else <body>!
    mov esi, COL_WHITE
    mov rdx, [rbx + BS_DOC + DOC_NODES_PTR]
    test rdx, rdx
    jz .do_clear
    mov eax, [rbx + BS_DOC + DOC_BODY_NODE]
    test eax, eax
    js .do_clear
    cmp eax, [rbx + BS_DOC + DOC_NODE_COUNT]
    jge .do_clear
    push rdx
    push rax
    mov edi, eax
    call css_get_ext
    mov r8, rax                 ; body_ext
    pop rax
    pop rdx
    test r8, r8
    jz .body_bg
    mov ecx, [r8 + CE_WIDTH]
    or ecx, [r8 + CE_BT_W]
    or ecx, [r8 + CE_BR_W]
    or ecx, [r8 + CE_BB_W]
    or ecx, [r8 + CE_BL_W]
    test ecx, ecx
    jz .body_bg
    ; Body is a styled box -> use <html> (body's parent) background for viewport canvas!
    mov r9, rax
    shl r9, 7
    mov ecx, [rdx + r9 + NODE_PARENT]
    test ecx, ecx
    js .body_bg
    movsxd r9, ecx
    shl r9, 7
    test byte [rdx + r9 + NODE_STYLE_FLAGS], SFLAG_HAS_BG
    jz .body_bg
    mov esi, [rdx + r9 + NODE_STYLE_BG]
    jmp .do_clear
.body_bg:
    shl rax, 7
    test byte [rdx + rax + NODE_STYLE_FLAGS], SFLAG_HAS_BG
    jz .do_clear
    mov esi, [rdx + rax + NODE_STYLE_BG]
.do_clear:
    mov [rel g_paint_page_bg], esi
    mov rdi, r12
    call fb_clear

    ; Ctrl+F pre-pass: count total matches across all LKIND_TEXT items
    mov dword [rbp - 116], 0
    mov dword [rbp - 112], 0
    cmp dword [rbx + BS_FIND_OPEN], 0
    je .start_passes
    cmp dword [rbx + BS_FIND_LEN], 0
    jle .find_zero_cnt
    mov dword [rbp - 116], 1
    mov r13, [rbx + BS_LAYOUT + LAY_ITEMS_PTR]
    test r13, r13
    jz .find_zero_cnt
    xor r14d, r14d              ; i = 0
    mov r15d, [rbx + BS_LAYOUT + LAY_ITEM_COUNT]
    xor ecx, ecx                ; total_matches = 0
.fcnt_item:
    cmp r14d, r15d
    jge .fcnt_done
    mov rax, r14
    shl rax, 6
    lea r9, [r13 + rax]
    cmp dword [r9 + LITEM_KIND], LKIND_TEXT
    jne .fcnt_next
    xor r8d, r8d                ; off = 0
.fcnt_sub:
    push rcx
    push r9
    mov rdi, [r9 + LITEM_PTR]
    mov esi, [r9 + LITEM_LEN]
    lea rdx, [rbx + BS_FIND_BUF]
    mov ecx, [rbx + BS_FIND_LEN]
    call lay_find_ci
    pop r9
    pop rcx
    test eax, eax
    js .fcnt_next
    inc ecx
    mov r8d, eax
    add r8d, [rbx + BS_FIND_LEN]
    jmp .fcnt_sub
.fcnt_next:
    inc r14d
    jmp .fcnt_item
.fcnt_done:
    mov [rbx + BS_FIND_MATCH_CNT], ecx
    test ecx, ecx
    jz .find_clamp0
    mov eax, [rbx + BS_FIND_MATCH_IDX]
    test eax, eax
    js .find_clamp0
    cmp eax, ecx
    jl .start_passes
    xor edx, edx
    div ecx
    mov [rbx + BS_FIND_MATCH_IDX], edx
    jmp .start_passes
.find_zero_cnt:
    mov dword [rbx + BS_FIND_MATCH_CNT], 0
.find_clamp0:
    mov dword [rbx + BS_FIND_MATCH_IDX], 0

.start_passes:
    ; Native Built-In PDF Viewer Mode (renders PDF toolbar + page directly into viewport!)
    cmp dword [rbx + BS_PDF_MODE], 0
    je .start_html_passes
    mov rdi, r12
    mov esi, [rbp - 60]         ; vp_y0
    mov edx, [rbp - 64]         ; vp_y1
    sub edx, esi                ; vp_h
    mov ecx, [rbx + BS_SCROLL_Y]
    call pdf_view_render_page
    mov [rbx + BS_LAYOUT + LAY_CONTENT_H], eax
    jmp .after_items

.start_html_passes:
    ; Iterate over all LayoutItems in 4 CSS2.1 Appendix E stacking passes:
    ;   pass 0 = blocks & positioned z <= 0 (including fixed/sticky in DOM order!)
    ;   pass 1 = floats (LFLAG_FLOAT_FG, z <= 0, not inline_fg)
    ;   pass 2 = inline foreground content (LFLAG_INLINE_FG, z <= 0)
    ;   pass 3 = elevated z-index > 0 (LFLAG_ELEVATED, whether normal, float, or fixed!)
    mov r13, [rbx + BS_LAYOUT + LAY_ITEMS_PTR]
    test r13, r13
    jz .after_items
    mov dword [rbp - 108], 0    ; paint_pass = 0
    mov dword [rbp - 440], 0    ; clip_depth = 0

.pass_loop:
    xor r14d, r14d              ; i = 0
    mov r15d, [rbx + BS_LAYOUT + LAY_ITEM_COUNT]

.item_loop:
    cmp r14d, r15d
    jge .pass_next
    mov rax, r14
    shl rax, 6
    lea rcx, [r13 + rax]        ; LayoutItem*
    mov edx, [rcx + LITEM_KIND]
    test edx, edx
    jz .next_item
    ; Process overflow clip push/pop in ALL passes before culling so clip stack stays balanced!
    cmp edx, LKIND_CLIP_PUSH
    je .paint_clip_push
    cmp edx, LKIND_CLIP_POP
    je .paint_clip_pop

    mov eax, [rcx + LITEM_FLAGS]
    mov r8d, eax
    and r8d, (LFLAG_FIXED | LFLAG_STICKY)
    mov r9d, [rbp - 108]        ; paint_pass (0..3)

    cmp r9d, 3
    je .pass3_elev
    test eax, LFLAG_ELEVATED
    jnz .next_item              ; defer z > 0 to pass 3!
    cmp r9d, 2
    je .pass2_inline
    test eax, LFLAG_INLINE_FG
    jnz .next_item              ; defer inline foreground to pass 2!
    cmp r9d, 1
    je .pass1_float
    test eax, LFLAG_FLOAT_FG
    jnz .next_item              ; defer floats to pass 1!
    jmp .calc_screen_y

.pass1_float:
    test eax, LFLAG_FLOAT_FG
    jz .next_item
    jmp .calc_screen_y

.pass2_inline:
    test eax, LFLAG_INLINE_FG
    jz .next_item
    jmp .calc_screen_y

.pass3_elev:
    test eax, LFLAG_ELEVATED
    jz .next_item

.calc_screen_y:
    test r8d, LFLAG_FIXED
    jnz .fixed_y
    test r8d, LFLAG_STICKY
    jnz .sticky_y
.norm_y:
    ; Normal scrolled screen_y = LITEM_Y - BS_SCROLL_Y + vp_y0
    mov edx, [rcx + LITEM_Y]
    sub edx, [rbx + BS_SCROLL_Y]
    add edx, [rbp - 60]
    jmp .cull_item
.fixed_y:
    ; position:fixed -> pinned to viewport top (no scroll subtraction!)
    mov edx, [rcx + LITEM_Y]
    add edx, [rbp - 60]
    jmp .cull_item
.sticky_y:
    ; position:sticky -> max(vp_y0, LITEM_Y - scroll_y + vp_y0)
    mov edx, [rcx + LITEM_Y]
    sub edx, [rbx + BS_SCROLL_Y]
    add edx, [rbp - 60]
    cmp edx, [rbp - 60]
    jge .cull_item
    mov edx, [rbp - 60]

.cull_item:
    ; Cull items completely outside [vp_y0, vp_y1) (pad 64px for box-shadows!)
    mov eax, edx
    add eax, [rcx + LITEM_H]
    cmp dword [rcx + LITEM_KIND], LKIND_BOX_SHADOW
    jne .cull_std
    add eax, 64
    cmp eax, [rbp - 60]
    jle .culled_item
    lea eax, [edx - 64]
    cmp eax, [rbp - 64]
    jge .culled_item
    jmp .dispatch_paint
.cull_std:
    cmp eax, [rbp - 60]
    jle .culled_item
    cmp edx, [rbp - 64]
    jge .culled_item
    jmp .dispatch_paint

.culled_item:
    ; Keep Ctrl+F global match_cursor in sync for off-screen LKIND_TEXT items!
    cmp dword [rbp - 116], 0
    je .next_item
    cmp dword [rcx + LITEM_KIND], LKIND_TEXT
    jne .next_item
    xor r8d, r8d
.cull_fcnt:
    push rcx
    mov rdi, [rcx + LITEM_PTR]
    mov esi, [rcx + LITEM_LEN]
    lea rdx, [rbx + BS_FIND_BUF]
    mov ecx, [rbx + BS_FIND_LEN]
    call lay_find_ci
    pop rcx
    test eax, eax
    js .next_item
    inc dword [rbp - 112]
    mov r8d, eax
    add r8d, [rbx + BS_FIND_LEN]
    jmp .cull_fcnt

.dispatch_paint:

    mov eax, [rcx + LITEM_KIND]
    cmp eax, LKIND_RECT
    je .paint_rect
    cmp eax, LKIND_GRADIENT_LIN
    je .paint_grad_lin
    cmp eax, LKIND_GRADIENT_RAD
    je .paint_grad_rad
    cmp eax, LKIND_BOX_SHADOW
    je .paint_box_shadow
    cmp eax, LKIND_RECT_OUTLINE
    je .paint_outline
    cmp eax, LKIND_HLINE
    je .paint_hline
    cmp eax, LKIND_TEXT
    je .paint_text
    cmp eax, LKIND_IMAGE
    je .paint_image
    cmp eax, LKIND_BG_IMAGE
    je .paint_bg_image
    cmp eax, LKIND_MASK_IMAGE
    je .paint_mask_image
    cmp eax, LKIND_SLANT_LINE
    je .paint_slant_line
    cmp eax, LKIND_CANVAS
    je .paint_canvas
    cmp eax, LKIND_MSE_VIDEO
    je .paint_mse_video
    cmp eax, LKIND_INPUT
    je .paint_input
    cmp eax, LKIND_BUTTON
    je .paint_button
    jmp .next_item

.paint_clip_push:
    ; Compute screen_y for clip rect (honoring fixed/sticky/scroll!)
    mov eax, [rcx + LITEM_FLAGS]
    test eax, LFLAG_FIXED
    jnz .pcp_fixed
    test eax, LFLAG_STICKY
    jnz .pcp_sticky
    mov edx, [rcx + LITEM_Y]
    sub edx, [rbx + BS_SCROLL_Y]
    add edx, [rbp - 60]
    jmp .pcp_rect
.pcp_fixed:
    mov edx, [rcx + LITEM_Y]
    add edx, [rbp - 60]
    jmp .pcp_rect
.pcp_sticky:
    mov edx, [rcx + LITEM_Y]
    sub edx, [rbx + BS_SCROLL_Y]
    add edx, [rbp - 60]
    cmp edx, [rbp - 60]
    jge .pcp_rect
    mov edx, [rbp - 60]
.pcp_rect:
    ; [r8d=x0, r9d=y0, r10d=x1, r11d=y1] intersected with viewport [0, vp_y0, fb_w, vp_y1]
    mov r8d, [rcx + LITEM_X]
    mov r9d, edx
    mov r10d, r8d
    add r10d, [rcx + LITEM_W]
    mov r11d, r9d
    add r11d, [rcx + LITEM_H]
    test r8d, r8d
    jns .pcp_vx0
    xor r8d, r8d
.pcp_vx0:
    cmp r9d, [rbp - 60]
    jge .pcp_vy0
    mov r9d, [rbp - 60]
.pcp_vy0:
    cmp r10d, [r12 + FB_WIDTH]
    jle .pcp_vx1
    mov r10d, [r12 + FB_WIDTH]
.pcp_vx1:
    cmp r11d, [rbp - 64]
    jle .pcp_parent
    mov r11d, [rbp - 64]
.pcp_parent:
    mov eax, [rbp - 440]        ; clip_depth
    test eax, eax
    jle .pcp_clamp
    lea edx, [eax - 1]
    cmp edx, 15
    jle .pcp_pidx
    mov edx, 15
.pcp_pidx:
    shl edx, 4                  ; * 16 bytes
    lea rsi, [rbp - 704]
    add rsi, rdx
    cmp r8d, [rsi + 0]
    jge .pcp_py0
    mov r8d, [rsi + 0]
.pcp_py0:
    cmp r9d, [rsi + 4]
    jge .pcp_px1
    mov r9d, [rsi + 4]
.pcp_px1:
    cmp r10d, [rsi + 8]
    jle .pcp_py1
    mov r10d, [rsi + 8]
.pcp_py1:
    cmp r11d, [rsi + 12]
    jle .pcp_clamp
    mov r11d, [rsi + 12]
.pcp_clamp:
    cmp r10d, r8d
    jge .pcp_ch
    mov r10d, r8d
.pcp_ch:
    cmp r11d, r9d
    jge .pcp_push
    mov r11d, r9d
.pcp_push:
    mov eax, [rbp - 440]
    cmp eax, 16
    jge .pcp_inc
    mov edx, eax
    shl edx, 4
    lea rsi, [rbp - 704]
    add rsi, rdx
    mov [rsi + 0], r8d
    mov [rsi + 4], r9d
    mov [rsi + 8], r10d
    mov [rsi + 12], r11d
.pcp_inc:
    inc dword [rbp - 440]
    mov rdi, r12
    mov esi, r8d
    mov edx, r9d
    mov ecx, r10d
    sub ecx, r8d                ; cw
    mov r8d, r11d
    sub r8d, r9d                ; ch
    call fb_set_clip
    jmp .next_item

.paint_clip_pop:
    mov eax, [rbp - 440]
    test eax, eax
    jle .next_item
    dec eax
    mov [rbp - 440], eax
    test eax, eax
    jz .pcp_clear
    dec eax
    cmp eax, 15
    jle .pcp_rest
    mov eax, 15
.pcp_rest:
    shl eax, 4
    lea r9, [rbp - 704]
    add r9, rax
    mov rdi, r12
    mov esi, [r9 + 0]
    mov edx, [r9 + 4]
    mov ecx, [r9 + 8]
    sub ecx, esi
    mov r8d, [r9 + 12]
    sub r8d, edx
    call fb_set_clip
    jmp .next_item
.pcp_clear:
    mov rdi, r12
    call fb_clear_clip
    jmp .next_item

.paint_grad_lin:
    ; fb_fill_linear_gradient(rdi=fb, esi=x, edx=y, ecx=w, r8d=h, r9d=col1,
    ;                         [rsp+8]=col2, [rsp+16]=angle_deg, [rsp+24]=radius)
    push rcx
    mov eax, [rcx + LITEM_FG]
    mov ecx, [rcx + LITEM_FLAGS]
    call lay_blend_opacity
    mov r9d, eax                ; col1
    pop rcx
    push rcx
    push r9
    mov eax, [rcx + LITEM_BG]
    mov ecx, [rcx + LITEM_FLAGS]
    call lay_blend_opacity
    mov r10d, eax               ; col2
    pop r9
    pop rcx
    mov eax, [rcx + LITEM_FLAGS]
    shr eax, 8
    and eax, 0xFF               ; radius
    mov r11d, [rcx + LITEM_LEN] ; angle_deg
    mov rdi, r12
    mov esi, [rcx + LITEM_X]
    ; edx = screen_y
    mov r8d, [rcx + LITEM_H]
    mov ecx, [rcx + LITEM_W]
    sub rsp, 32
    mov [rsp + 0], r10          ; col2
    mov [rsp + 8], r11          ; angle_deg
    mov [rsp + 16], rax         ; radius
    call fb_fill_linear_gradient
    add rsp, 32
    jmp .next_item

.paint_grad_rad:
    ; fb_fill_radial_gradient(rdi=fb, esi=x, edx=y, ecx=w, r8d=h, r9d=col1,
    ;                         [rsp+8]=col2, [rsp+16]=radius)
    push rcx
    mov eax, [rcx + LITEM_FG]
    mov ecx, [rcx + LITEM_FLAGS]
    call lay_blend_opacity
    mov r9d, eax                ; col1
    pop rcx
    push rcx
    push r9
    mov eax, [rcx + LITEM_BG]
    mov ecx, [rcx + LITEM_FLAGS]
    call lay_blend_opacity
    mov r10d, eax               ; col2
    pop r9
    pop rcx
    mov eax, [rcx + LITEM_FLAGS]
    shr eax, 8
    and eax, 0xFF               ; radius
    mov rdi, r12
    mov esi, [rcx + LITEM_X]
    mov r8d, [rcx + LITEM_H]
    mov ecx, [rcx + LITEM_W]
    sub rsp, 16
    mov [rsp + 0], r10          ; col2
    mov [rsp + 8], rax          ; radius
    call fb_fill_radial_gradient
    add rsp, 16
    jmp .next_item

.paint_box_shadow:
    ; fb_draw_box_shadow(rdi=fb, esi=x, edx=y, ecx=w, r8d=h, r9d=sx,
    ;                    [rsp+8]=sy, [rsp+16]=blur, [rsp+24]=spread, [rsp+32]=col, [rsp+40]=radius)
    push rcx
    mov eax, [rcx + LITEM_FG]
    mov ecx, [rcx + LITEM_FLAGS]
    call lay_blend_opacity
    mov r10d, eax               ; col
    pop rcx
    mov r9d, [rcx + 32]         ; sx
    movsxd rax, dword [rcx + 36]; sy
    movsxd r11, dword [rcx + LITEM_LEN] ; blur
    movsxd rdi, dword [rcx + LITEM_BG]  ; spread
    sub rsp, 48
    mov [rsp + 0], rax          ; sy
    mov [rsp + 8], r11          ; blur
    mov [rsp + 16], rdi         ; spread
    mov [rsp + 24], r10         ; col
    mov eax, [rcx + LITEM_FLAGS]
    mov edi, eax
    shr eax, 8
    and eax, 0xFF
    test edi, LFLAG_SHADOW_INSET
    jz .pbs_rad_st
    or eax, 0x10000
.pbs_rad_st:
    mov [rsp + 32], rax         ; radius | (inset << 16)
    mov rdi, r12
    mov esi, [rcx + LITEM_X]
    ; edx = screen_y
    mov r8d, [rcx + LITEM_H]
    mov ecx, [rcx + LITEM_W]
    call fb_draw_box_shadow
    add rsp, 48
    jmp .next_item

.paint_rect:
    mov eax, [rcx + LITEM_BG]
    push rcx
    mov ecx, [rcx + LITEM_FLAGS]
    call lay_blend_opacity
    pop rcx
    mov r9d, eax
    mov rdi, r12
    mov esi, [rcx + LITEM_X]
    ; edx = screen_y
    mov r8d, [rcx + LITEM_H]
    test dword [rcx + LITEM_FLAGS], LFLAG_ROUNDED
    jnz .pr_round
    mov ecx, [rcx + LITEM_W]
    mov eax, [rbp - 64]
    push rax                    ; clip_y1
    mov eax, [rbp - 60]
    push rax                    ; clip_y0
    call fb_fill_rect_clipped
    add rsp, 16
    jmp .next_item
.pr_round:
    mov eax, [rcx + LITEM_FLAGS]
    shr eax, 8
    and eax, 0xFF
    test eax, eax
    jnz .pr_r_ok
    mov eax, 4
.pr_r_ok:
    mov ecx, [rcx + LITEM_W]
    sub rsp, 16
    mov [rsp], rax              ; radius
    call fb_fill_rounded_rect_r
    add rsp, 16
    jmp .next_item

.paint_outline:
    ; Support rounded outline (LFLAG_ROUNDED + radius in bits 8..15), multi-pixel border-width (bits 16..19) + opacity
    mov eax, [rcx + LITEM_FG]
    push rcx
    mov ecx, [rcx + LITEM_FLAGS]
    call lay_blend_opacity
    pop rcx
    mov r9d, eax                ; blended border color
    mov eax, [rcx + LITEM_FLAGS]
    test eax, LFLAG_ROUNDED
    jz .po_sharp
    mov r10d, eax
    shr r10d, 8
    and r10d, 0xFF              ; radius
    mov r11d, eax
    shr r11d, 16
    and r11d, 0x0F              ; border_w
    test r11d, r11d
    jnz .po_r_go
    mov r11d, 1
.po_r_go:
    sub rsp, 16
    mov [rsp + 0], r10          ; radius
    mov [rsp + 8], r11          ; thickness
    mov rdi, r12
    mov esi, [rcx + LITEM_X]
    mov r8d, [rcx + LITEM_H]
    mov ecx, [rcx + LITEM_W]
    call fb_draw_rounded_rect_outline
    add rsp, 16
    jmp .next_item
.po_sharp:
    shr eax, 16
    and eax, 0x0F               ; border_w (0 or 1 = 1px, 2..15 = thick border)
    cmp eax, 1
    jg .po_thick
    mov rdi, r12
    mov esi, [rcx + LITEM_X]
    mov r8d, [rcx + LITEM_H]
    mov ecx, [rcx + LITEM_W]
    call fb_draw_rect_outline
    jmp .next_item
.po_thick:
    ; Draw eax concentric 1px outlines
    push rbx
    push r14
    push r15
    sub rsp, 24                 ; [rsp]=x, [rsp+4]=y, [rsp+8]=w, [rsp+12]=h, [rsp+16]=col
    mov esi, [rcx + LITEM_X]
    mov [rsp + 0], esi
    mov [rsp + 4], edx
    mov esi, [rcx + LITEM_W]
    mov [rsp + 8], esi
    mov esi, [rcx + LITEM_H]
    mov [rsp + 12], esi
    mov [rsp + 16], r9d
    mov r14d, eax               ; remaining rings
    xor r15d, r15d              ; inset = 0
.po_ring:
    test r14d, r14d
    jle .po_done
    mov ecx, [rsp + 8]
    sub ecx, r15d
    sub ecx, r15d
    jle .po_done
    mov r8d, [rsp + 12]
    sub r8d, r15d
    sub r8d, r15d
    jle .po_done
    mov rdi, r12
    mov esi, [rsp + 0]
    add esi, r15d
    mov edx, [rsp + 4]
    add edx, r15d
    mov r9d, [rsp + 16]
    call fb_draw_rect_outline
    inc r15d
    dec r14d
    jmp .po_ring
.po_done:
    add rsp, 24
    pop r15
    pop r14
    pop rbx
    jmp .next_item

.paint_hline:
    cmp edx, [rbp - 60]
    jl .next_item
    cmp edx, [rbp - 64]
    jge .next_item
    mov rdi, r12
    mov esi, [rcx + LITEM_X]
    mov r8d, [rcx + LITEM_FG]
    mov ecx, [rcx + LITEM_W]
    call fb_draw_hline
    jmp .next_item

.paint_text:
    ; Resolve px_size (LITEM_BG) and style_flags (LITEM_TEXT_STYLE), with fallback for legacy items
    mov eax, [rcx + LITEM_BG]
    mov r10d, [rcx + LITEM_TEXT_STYLE]
    test eax, eax
    jg .pt_params_ok
    mov eax, 16
    xor r10d, r10d
    mov r11d, [rcx + LITEM_FLAGS]
    test r11d, LFLAG_SCALE2
    jz .pt_lf_b
    mov eax, 32
.pt_lf_b:
    test r11d, LFLAG_BOLD
    jz .pt_lf_m
    or r10d, TSTYLE_BOLD
.pt_lf_m:
    test r11d, LFLAG_MONO
    jz .pt_lf_u
    or r10d, TSTYLE_MONO
.pt_lf_u:
    test r11d, LFLAG_UNDERLINE
    jz .pt_params_ok
    or r10d, TSTYLE_UNDERLINE
.pt_params_ok:
    mov [rbp - 444], eax        ; tmp_px_size
    mov [rbp - 448], r10d       ; tmp_style_flags

    ; If Ctrl+F active, highlight every matching substring behind the text
    cmp dword [rbp - 116], 0
    je .pt_draw_txt
    mov [rbp - 124], edx        ; save screen_y
    mov dword [rbp - 128], 0    ; search_off = 0
.pt_find_loop:
    push rcx
    mov rdi, [rcx + LITEM_PTR]
    mov esi, [rcx + LITEM_LEN]
    lea rdx, [rbx + BS_FIND_BUF]
    mov ecx, [rbx + BS_FIND_LEN]
    mov r8d, [rbp - 128]
    call lay_find_ci
    pop rcx
    test eax, eax
    js .pt_find_done

    ; Measure prefix_w = fb_measure_text_styled(ptr, m_off, px_size, style_flags)
    push rcx
    push rax                    ; m_off
    mov rdi, [rcx + LITEM_PTR]
    mov esi, eax
    mov edx, [rbp - 444]
    mov ecx, [rbp - 448]
    call fb_measure_text_styled
    mov r10d, eax               ; prefix_w
    pop rax                     ; m_off
    pop rcx

    ; Measure match_w = fb_measure_text_styled(ptr + m_off, q_len, px_size, style_flags)
    push rcx
    push rax                    ; m_off
    push r10                    ; prefix_w
    sub rsp, 8
    mov rdi, [rcx + LITEM_PTR]
    add rdi, rax
    mov esi, [rbx + BS_FIND_LEN]
    mov edx, [rbp - 444]
    mov ecx, [rbp - 448]
    call fb_measure_text_styled
    mov r11d, eax               ; match_w
    add rsp, 8
    pop r10
    pop rax
    pop rcx

    ; Choose bright orange for active match, bright yellow for all other matches
    mov r9d, COL_FIND_MATCH
    mov edx, [rbp - 112]
    cmp edx, [rbx + BS_FIND_MATCH_IDX]
    jne .pt_hl_col
    mov r9d, COL_FIND_ACTIVE
.pt_hl_col:
    inc dword [rbp - 112]
    ; Advance search_off past this match
    add eax, [rbx + BS_FIND_LEN]
    mov [rbp - 128], eax

    ; Draw clipped highlight rectangle behind matched substring
    push rcx
    sub rsp, 8
    mov rdi, r12
    mov esi, [rcx + LITEM_X]
    add esi, r10d               ; hx
    mov edx, [rbp - 124]        ; hy = screen_y
    mov r8d, [rcx + LITEM_H]    ; hh
    mov ecx, r11d               ; hw
    mov eax, [rbp - 64]
    push rax                    ; clip_y1
    mov eax, [rbp - 60]
    push rax                    ; clip_y0
    call fb_fill_rect_clipped
    add rsp, 16
    add rsp, 8
    pop rcx
    jmp .pt_find_loop

.pt_find_done:
    mov edx, [rbp - 124]        ; restore screen_y
.pt_draw_txt:
    mov eax, [rcx + LITEM_FG]
    push rcx
    mov ecx, [rcx + LITEM_FLAGS]
    call lay_blend_opacity
    pop rcx
    mov r9d, eax
    mov rdi, r12
    mov esi, [rcx + LITEM_X]
    mov r8d, [rcx + LITEM_LEN]
    mov rcx, [rcx + LITEM_PTR]
    mov eax, [rbp - 444]        ; px_size
    mov r10d, [rbp - 448]       ; style_flags
    sub rsp, 16
    mov [rsp + 0], rax
    mov [rsp + 8], r10
    call fb_draw_text_styled
    add rsp, 16
    jmp .next_item

.paint_image:
    mov eax, [rcx + LITEM_LEN]  ; img_index
    test eax, eax
    js .next_item
    cmp eax, [rbx + BS_DOC + DOC_IMAGE_COUNT]
    jge .next_item
    mov r10, [rbx + BS_DOC + DOC_IMAGES_PTR]
    test r10, r10
    jz .next_item
    imul rax, IMG_SIZE
    add r10, rax                ; ImageAsset*
    cmp dword [r10 + IMG_VALID], 0
    je .next_item
    mov rdi, r12
    mov esi, [rcx + LITEM_X]
    mov r8d, [rcx + LITEM_H]
    mov r9, [r10 + IMG_PIXELS]
    mov eax, [rcx + LITEM_FLAGS]
    test eax, LFLAG_ROUNDED
    jnz .pimg_rounded
    mov ecx, [rcx + LITEM_W]
    mov eax, [r10 + IMG_HEIGHT]
    push rax                    ; [rsp+16] = src_h
    mov eax, [r10 + IMG_WIDTH]
    push rax                    ; [rsp+8] = src_w
    call fb_blit_image_scaled
    add rsp, 16
    jmp .next_item
.pimg_rounded:
    shr eax, 8
    and eax, 0xFF               ; radius
    sub rsp, 32                 ; 16-byte aligned!
    mov r11d, [r10 + IMG_WIDTH]
    mov [rsp + 0], r11          ; [rsp+8] at callee = src_w
    mov r11d, [r10 + IMG_HEIGHT]
    mov [rsp + 8], r11          ; [rsp+16] at callee = src_h
    mov [rsp + 16], rax         ; [rsp+24] at callee = radius
    mov ecx, [rcx + LITEM_W]
    call fb_blit_image_scaled_r
    add rsp, 32
    jmp .next_item

.paint_slant_line:
    mov eax, [rcx + LITEM_FG]
    push rcx
    mov ecx, [rcx + LITEM_FLAGS]
    call lay_blend_opacity
    pop rcx
    mov r9d, eax                ; color
    mov rdi, r12
    mov esi, [rcx + LITEM_X]
    ; edx = screen_y
    mov r8d, [rcx + LITEM_W]    ; slant_dx
    mov ecx, [rcx + LITEM_H]    ; h
    call fb_draw_slant_line
    jmp .next_item

.paint_bg_image:
    ; CSS background-image: url(data:...) (tiled or fixed/no-repeat!)
    mov eax, [rcx + LITEM_LEN]  ; img_index
    test eax, eax
    js .next_item
    cmp eax, [rbx + BS_DOC + DOC_IMAGE_COUNT]
    jge .next_item
    mov r10, [rbx + BS_DOC + DOC_IMAGES_PTR]
    test r10, r10
    jz .next_item
    imul rax, IMG_SIZE
    add r10, rax                ; ImageAsset*
    cmp dword [r10 + IMG_VALID], 0
    je .next_item
    ; Compute tile origin: fixed -> (bg_pos_x, vp_y0 + bg_pos_y), else (item_x + bg_pos_x, screen_y + bg_pos_y)
    mov r11d, [rcx + LITEM_FLAGS]
    mov eax, [rcx + LITEM_FG]   ; bg_pos_x
    mov edi, [rcx + LITEM_BG]   ; bg_pos_y
    test r11d, CEPM_BG_FIXED
    jnz .pbi_fixed
    add eax, [rcx + LITEM_X]
    add edi, edx
    jmp .pbi_go
.pbi_fixed:
    add edi, [rbp - 60]         ; vp_y0 + bg_pos_y
.pbi_go:
    xor esi, esi                ; flags = 0 (repeat)
    test r11d, CEPM_BG_NOREPEAT
    jz .pbi_push
    ; If no-repeat background image is larger than its box (e.g. SVG logo with viewBox),
    ; scale preserving aspect ratio to fit cleanly inside the box (vertically centered)!
    mov r8d, [r10 + IMG_WIDTH]
    mov r9d, [r10 + IMG_HEIGHT]
    test r8d, r8d
    jle .pbi_nr_tile
    test r9d, r9d
    jle .pbi_nr_tile
    cmp r8d, [rcx + LITEM_W]
    jg .pbi_scale_fit
    cmp r9d, [rcx + LITEM_H]
    jle .pbi_nr_tile
.pbi_scale_fit:
    ; Compute contain box (dst_w, dst_h) inside (LITEM_W, LITEM_H), honoring CE_BG_SIZE_W!
    mov eax, [rcx + LITEM_W]
    mov edi, [rcx + LITEM_NODE_IDX]
    test edi, edi
    js .pbi_w_ready
    push rax
    push rcx
    push rdx
    push r8
    push r9
    push r10
    call css_get_ext
    mov r11, rax
    pop r10
    pop r9
    pop r8
    pop rdx
    pop rcx
    pop rax
    test r11, r11
    jz .pbi_w_ready
    mov esi, [r11 + CE_BG_SIZE_W]
    test esi, esi
    jz .pbi_w_ready
    jg .pbi_bgsz_pos
    ; Negative CE_BG_SIZE_W: calc(100% - Xpx) -> subtract -esi from box_w!
    add eax, esi
    jmp .pbi_w_ready
.pbi_bgsz_pos:
    cmp esi, eax
    jge .pbi_w_ready
    mov eax, esi
.pbi_w_ready:
    cmp eax, 8
    jl .pbi_nr_tile
    mov esi, [rcx + LITEM_H]
    cmp esi, 8
    jl .pbi_nr_tile
    ; Try fitting by width: cand_h = dst_w * src_h / src_w
    push rax                    ; [rsp+8] = box_w
    push rsi                    ; [rsp+0] = box_h
    imul eax, r9d
    push rdx
    xor edx, edx
    div r8d                     ; eax = cand_h
    pop rdx
    cmp eax, [rsp + 0]
    jle .pbi_fit_w
    ; Too tall -> fit by height: fit_w = box_h * src_w / src_h, fit_h = box_h
    mov eax, [rsp + 0]
    imul eax, r8d
    push rdx
    xor edx, edx
    div r9d                     ; eax = fit_w
    pop rdx
    mov r11d, [rsp + 0]         ; fit_h = box_h
    mov esi, eax                ; fit_w
    jmp .pbi_blit_fit
.pbi_fit_w:
    mov esi, [rsp + 8]          ; fit_w = box_w
    mov r11d, eax               ; fit_h = cand_h
.pbi_blit_fit:
    ; Vertically center fit_h inside box_h
    mov eax, [rsp + 0]
    sub eax, r11d
    sar eax, 1
    add edx, eax                ; draw_y = screen_y + (box_h - fit_h)/2
    add rsp, 16
    test esi, esi
    jle .next_item
    test r11d, r11d
    jle .next_item
    mov eax, r9d
    push rax                    ; [rsp+16] = src_h
    mov eax, r8d
    push rax                    ; [rsp+8] = src_w
    mov rdi, r12
    mov eax, [rcx + LITEM_X]
    mov r8d, r11d               ; dst_h = fit_h
    mov ecx, esi                ; dst_w = fit_w
    mov esi, eax                ; dst_x = item_x
    mov r9, [r10 + IMG_PIXELS]
    call fb_blit_image_scaled
    add rsp, 16
    jmp .next_item
.pbi_nr_tile:
    mov esi, 1                  ; no_repeat = 1
.pbi_push:
    ; Stack args for fb_blit_image_tiled:
    ; [rsp+8]=src_w, [rsp+16]=src_h, [rsp+24]=origin_x, [rsp+32]=origin_y,
    ; [rsp+40]=flags, [rsp+48]=clip_y0, [rsp+56]=clip_y1
    mov r8d, [rbp - 64]
    push r8                     ; clip_y1
    mov r8d, [rbp - 60]
    push r8                     ; clip_y0
    push rsi                    ; flags
    push rdi                    ; origin_y
    push rax                    ; origin_x
    mov eax, [r10 + IMG_HEIGHT]
    push rax                    ; src_h
    mov eax, [r10 + IMG_WIDTH]
    push rax                    ; src_w
    mov rdi, r12
    mov esi, [rcx + LITEM_X]
    ; edx = screen_y
    mov r8d, [rcx + LITEM_H]
    mov r9, [r10 + IMG_PIXELS]
    mov ecx, [rcx + LITEM_W]
    call fb_blit_image_tiled
    add rsp, 56
    jmp .next_item

.paint_mask_image:
    mov eax, [rcx + LITEM_LEN]  ; img_idx
    test eax, eax
    js .next_item
    cmp eax, [rbx + BS_DOC + DOC_IMAGE_COUNT]
    jae .next_item
    mov r10, [rbx + BS_DOC + DOC_IMAGES_PTR]
    imul rax, rax, IMG_SIZE
    add r10, rax
    cmp dword [r10 + IMG_VALID], 0
    je .next_item
    cmp qword [r10 + IMG_PIXELS], 0
    je .next_item
    push rcx
    push rdx
    push r10
    sub rsp, 8
    mov eax, [rcx + LITEM_FG]   ; tint_argb
    mov ecx, [rcx + LITEM_FLAGS]
    call lay_blend_opacity
    mov r11d, eax               ; final tint_argb
    add rsp, 8
    pop r10
    pop rdx
    pop rcx
    ; fb_blit_alpha_mask(rdi=fb, rsi=x, rdx=screen_y, rcx=w, r8=h, r9=pixels,
    ;                    [rsp+8]=src_w, [rsp+16]=src_h, [rsp+24]=tint_argb)
    sub rsp, 32
    mov eax, [r10 + IMG_WIDTH]
    mov [rsp + 0], rax          ; src_w
    mov eax, [r10 + IMG_HEIGHT]
    mov [rsp + 8], rax          ; src_h
    mov [rsp + 16], r11         ; tint_argb
    mov rdi, r12                ; fb
    mov esi, [rcx + LITEM_X]
    ; edx = screen_y
    mov r8d, [rcx + LITEM_H]
    mov r9, [r10 + IMG_PIXELS]
    mov ecx, [rcx + LITEM_W]
    call fb_blit_alpha_mask
    add rsp, 32
    jmp .next_item

.paint_canvas:
    push rcx                    ; [rsp+24] = LayoutItem*
    push rdx                    ; [rsp+16] = screen_y
    sub rsp, 16                 ; [rsp+0]=pixels, [rsp+8]=cw, [rsp+12]=ch (16-byte aligned!)
    mov qword [rsp], 0
    mov dword [rsp + 8], 0
    mov dword [rsp + 12], 0
    movsxd rdi, dword [rcx + LITEM_LEN]
    lea rsi, [rsp]
    lea rdx, [rsp + 8]
    lea rcx, [rsp + 12]
    call canvas_get_info
    test rax, rax
    js .pc_done
    mov r9, [rsp]
    test r9, r9
    jz .pc_done
    mov r10d, [rsp + 8]
    mov r11d, [rsp + 12]
    test r10d, r10d
    jle .pc_done
    test r11d, r11d
    jle .pc_done
    mov rcx, [rsp + 24]
    mov edx, [rsp + 16]
    mov rdi, r12
    mov esi, [rcx + LITEM_X]
    mov r8d, [rcx + LITEM_H]
    mov ecx, [rcx + LITEM_W]
    push r11                    ; [rsp+16] = src_h
    push r10                    ; [rsp+8]  = src_w
    call fb_blit_image_scaled
    add rsp, 16
.pc_done:
    add rsp, 32
    jmp .next_item

.paint_mse_video:
    push rcx                    ; [rsp+24] = LayoutItem*
    push rdx                    ; [rsp+16] = screen_y
    sub rsp, 16                 ; [rsp+0]=pixels, [rsp+8]=vw, [rsp+12]=vh (16-byte aligned!)
    mov qword [rsp + 0], 0
    mov dword [rsp + 8], 0
    mov dword [rsp + 12], 0
    mov edi, [rcx + LITEM_LEN]  ; mse_id
    lea rsi, [rsp + 0]
    lea rdx, [rsp + 8]
    lea rcx, [rsp + 12]
    call mse_get_video_frame
    test eax, eax
    jz .pmse_fallback
    mov r9, [rsp + 0]
    test r9, r9
    jz .pmse_fallback
    mov r10d, [rsp + 8]
    mov r11d, [rsp + 12]
    test r10d, r10d
    jle .pmse_fallback
    test r11d, r11d
    jle .pmse_fallback
    mov rcx, [rsp + 24]
    mov edx, [rsp + 16]
    mov rdi, r12
    mov esi, [rcx + LITEM_X]
    mov r8d, [rcx + LITEM_H]
    mov ecx, [rcx + LITEM_W]
    push r11                    ; [rsp+16] = src_h
    push r10                    ; [rsp+8]  = src_w
    call fb_blit_image_scaled
    add rsp, 16
    jmp .pmse_done
.pmse_fallback:
    mov rcx, [rsp + 24]
    mov edx, [rsp + 16]
    mov rdi, r12
    mov esi, [rcx + LITEM_X]
    mov r8d, [rcx + LITEM_H]
    mov ecx, [rcx + LITEM_W]
    mov r9d, 0xFF111827
    call fb_fill_rect
.pmse_done:
    add rsp, 32
    jmp .next_item

.paint_input:
    push rcx                    ; [rsp+8] = LayoutItem*
    push rdx                    ; [rsp+0] = screen_y
    ; Outer rounded border ring (2px blue if focused, 1px light gray otherwise)
    mov eax, [rcx + LITEM_FLAGS]
    shr eax, 8
    and eax, 0xFF
    test eax, eax
    jnz .pin_r_ok
    mov eax, 6
.pin_r_ok:
    mov r10d, eax               ; radius
    mov r9d, COL_BORDER_LIGHT
    mov r11d, 1                 ; inset = 1px
    mov eax, [rcx + LITEM_NODE_IDX]
    cmp eax, [rbx + BS_FOCUSED_NODE]
    jne .pin_chk_nobdr
    mov r9d, COL_INPUT_FOCUS
    mov r11d, 2                 ; 2px focus ring
    jmp .pin_outer
.pin_chk_nobdr:
    ; Respect CSS border: none / border: 0 on <input> (avoids double border inside wrapper!)
    test eax, eax
    js .pin_outer
    push rcx
    push rdx
    push r10
    mov edi, eax
    call css_get_ext
    pop r10
    pop rdx
    pop rcx
    test rax, rax
    jz .pin_outer
    mov edi, [rax + CE_BDR_STYLE_MASK]
    test edi, 0xF0              ; explicit border-style set?
    jz .pin_outer
    test edi, 0x0F              ; any side solid?
    jnz .pin_outer
    mov edi, [rax + CE_BT_W]
    or edi, [rax + CE_BR_W]
    or edi, [rax + CE_BB_W]
    or edi, [rax + CE_BL_W]
    test edi, edi
    jnz .pin_outer
    xor r11d, r11d              ; border: none -> 0px inset, skip UA outer border!
    jmp .pin_inner
.pin_outer:
    push r10
    push r11
    mov rdi, r12
    mov esi, [rcx + LITEM_X]
    mov r8d, [rcx + LITEM_H]
    mov ecx, [rcx + LITEM_W]
    sub rsp, 16
    mov [rsp], r10
    call fb_fill_rounded_rect_r
    add rsp, 16
    pop r11
    pop r10

.pin_inner:
    ; Inner rounded fill inset by r11d (respecting CSS background color!)
    mov rcx, [rsp + 8]
    mov edx, [rsp]
    mov r9d, [rcx + LITEM_BG]
    test r9d, r9d
    jnz .pin_bg_ok
    mov r9d, COL_WHITE
.pin_bg_ok:
    mov rdi, r12
    mov esi, [rcx + LITEM_X]
    add esi, r11d
    add edx, r11d
    mov eax, [rcx + LITEM_W]
    sub eax, r11d
    sub eax, r11d
    mov r8d, [rcx + LITEM_H]
    sub r8d, r11d
    sub r8d, r11d
    mov ecx, eax
    sub r10d, 1
    test r10d, r10d
    jns .pin_ir_ok
    xor r10d, r10d
.pin_ir_ok:
    sub rsp, 16
    mov [rsp], r10
    call fb_fill_rounded_rect_r
    add rsp, 16

    ; Measure and draw input text (or placeholder)
    mov rcx, [rsp + 8]
    mov edx, [rsp]
    mov r10d, [rcx + LITEM_W]
    sub r10d, 20                ; avail_px
    cmp r10d, 16
    jge .it_m_ok
    mov r10d, 16
.it_m_ok:
    ; Check live NODE_INPUT_BUF on DomNode
    mov eax, [rcx + LITEM_NODE_IDX]
    test eax, eax
    js .inp_try_ph
    cmp eax, [rbx + BS_DOC + DOC_NODE_COUNT]
    jge .inp_try_ph
    mov r11, [rbx + BS_DOC + DOC_NODES_PTR]
    test r11, r11
    jz .inp_try_ph
    shl rax, 7
    mov rsi, [r11 + rax + NODE_INPUT_BUF]
    mov r8d, [r11 + rax + NODE_INPUT_LEN]
    test rsi, rsi
    jz .inp_try_ph
    test r8d, r8d
    jg .inp_clip_txt

.inp_try_ph:
    mov rsi, [rcx + LITEM_PTR]
    mov r8d, [rcx + LITEM_LEN]
    xor r11d, r11d              ; cursor_px = 0 (placeholder)
    test rsi, rsi
    jz .inp_cursor
    test r8d, r8d
    jle .inp_cursor
    push rsi
    sub rsp, 8
    mov rdi, rsi
    mov esi, r8d
    xor edx, edx
    mov ecx, r10d
    call lay_fit_text_len
    add rsp, 8
    pop rsi
    test eax, eax
    jle .inp_cursor
    mov rcx, [rsp + 8]
    mov edx, [rsp]
    mov rdi, r12
    mov r8d, eax
    mov eax, [rcx + LITEM_H]
    cmp eax, 50
    jge .inp_ph_top
    sub eax, 16
    sar eax, 1
    cmp eax, 3
    jge .inp_ph_y
    mov eax, 3
    jmp .inp_ph_y
.inp_ph_top:
    mov eax, 8
.inp_ph_y:
    add edx, eax
    mov eax, [rcx + LITEM_X]
    add eax, 10
    mov rcx, rsi
    mov esi, eax
    mov r9d, COL_TEXT_MUTED
    sub rsp, 16
    mov qword [rsp], 0
    call fb_draw_text
    add rsp, 16
    xor r11d, r11d
    jmp .inp_cursor

.inp_clip_txt:
    ; Tail-scroll input text proportionally so end is always visible
    push rsi
    sub rsp, 8
    mov rdi, rsi
    mov esi, r8d
    xor edx, edx
    mov ecx, r10d
    lea r8, [rbp - 84]
    call lay_tail_fit_text
    add rsp, 8
    pop rsi
    mov r8d, eax                ; vis_len
    mov eax, [rbp - 84]
    add rsi, rax                ; vis_ptr
    test r8d, r8d
    jle .inp_zero_cur

    ; Measure visible text width for exact cursor x
    push rsi
    push r8
    mov rdi, rsi
    mov esi, r8d
    xor edx, edx
    call fb_measure_text
    mov r11d, eax               ; cursor_px
    pop r8
    pop rsi

    push r11
    sub rsp, 8
    mov rcx, [rsp + 8 + 16]
    mov edx, [rsp + 16]
    mov eax, [rcx + LITEM_H]
    cmp eax, 50
    jge .inp_tx_top
    sub eax, 16
    sar eax, 1
    cmp eax, 3
    jge .inp_tx_y
    mov eax, 3
    jmp .inp_tx_y
.inp_tx_top:
    mov eax, 8
.inp_tx_y:
    add edx, eax
    mov r9d, [rcx + LITEM_FG]
    test r9d, r9d
    jnz .inp_fg_ok
    mov r9d, COL_TEXT_DEFAULT
.inp_fg_ok:
    mov rdi, r12
    mov eax, [rcx + LITEM_X]
    add eax, 10
    mov rcx, rsi
    mov esi, eax
    sub rsp, 16
    mov qword [rsp], 0
    call fb_draw_text
    add rsp, 16
    add rsp, 8
    pop r11
    jmp .inp_cursor
.inp_zero_cur:
    xor r11d, r11d

.inp_cursor:
    mov rcx, [rsp + 8]
    mov edx, [rsp]
    mov eax, [rcx + LITEM_NODE_IDX]
    cmp eax, [rbx + BS_FOCUSED_NODE]
    jne .inp_pop
    mov rdi, r12
    mov esi, [rcx + LITEM_X]
    add esi, 10
    add esi, r11d
    add edx, 8
    mov ecx, 2
    mov r8d, 18
    mov r9d, COL_INPUT_FOCUS
    call fb_fill_rect
.inp_pop:
    add rsp, 16
    jmp .next_item

.paint_button:
    push rcx                    ; [rsp+8] = LayoutItem*
    push rdx                    ; [rsp+0] = screen_y
    mov eax, [rcx + LITEM_FLAGS]
    shr eax, 8
    and eax, 0xFF
    test eax, eax
    jnz .pbtn_r_ok
    mov eax, 6
.pbtn_r_ok:
    mov r10d, eax               ; radius

    ; Light button gets crisp 1px rounded border
    cmp dword [rcx + LITEM_BG], COL_BTN_LIGHT_BG
    jne .pbtn_solid
    push r10
    sub rsp, 8
    mov rdi, r12
    mov esi, [rcx + LITEM_X]
    mov r8d, [rcx + LITEM_H]
    mov r9d, COL_BORDER_LIGHT
    mov ecx, [rcx + LITEM_W]
    sub rsp, 16
    mov [rsp], r10
    call fb_fill_rounded_rect_r
    add rsp, 16
    add rsp, 8
    pop r10

    mov rcx, [rsp + 8]
    mov edx, [rsp]
    mov rdi, r12
    mov esi, [rcx + LITEM_X]
    inc esi
    inc edx
    mov eax, [rcx + LITEM_W]
    sub eax, 2
    mov r8d, [rcx + LITEM_H]
    sub r8d, 2
    mov r9d, [rcx + LITEM_BG]
    mov ecx, eax
    dec r10d
    test r10d, r10d
    jns .pbtn_ir_ok
    xor r10d, r10d
.pbtn_ir_ok:
    sub rsp, 16
    mov [rsp], r10
    call fb_fill_rounded_rect_r
    add rsp, 16
    jmp .pbtn_txt

.pbtn_solid:
    mov rdi, r12
    mov esi, [rcx + LITEM_X]
    mov r8d, [rcx + LITEM_H]
    mov r9d, [rcx + LITEM_BG]
    mov ecx, [rcx + LITEM_W]
    sub rsp, 16
    mov [rsp], r10
    call fb_fill_rounded_rect_r
    add rsp, 16

.pbtn_txt:
    mov rcx, [rsp + 8]
    ; Measure styled label width for pixel-perfect centering!
    mov r10d, [rcx + LITEM_TEXT_STYLE]
    mov rdi, [rcx + LITEM_PTR]
    mov esi, [rcx + LITEM_LEN]
    mov edx, 16
    mov ecx, r10d
    push r10
    sub rsp, 8
    call fb_measure_text_styled
    add rsp, 8
    pop r10
    mov rcx, [rsp + 8]
    mov edx, [rsp]
    mov esi, [rcx + LITEM_W]
    sub esi, eax
    sar esi, 1
    test esi, esi
    jns .pbtn_xok
    xor esi, esi
.pbtn_xok:
    add esi, [rcx + LITEM_X]
    mov eax, [rcx + LITEM_H]
    sub eax, 16
    sar eax, 1
    cmp eax, 2
    jge .pbtn_yok
    mov eax, 2
.pbtn_yok:
    add edx, eax
    mov rdi, r12
    mov r8d, [rcx + LITEM_LEN]
    mov r9d, [rcx + LITEM_FG]
    mov rcx, [rcx + LITEM_PTR]
    sub rsp, 16
    mov qword [rsp + 0], 16
    mov [rsp + 8], r10
    call fb_draw_text_styled
    add rsp, 16
    add rsp, 16

.next_item:
    inc r14d
    jmp .item_loop

.pass_next:
    ; Reset clip stack at end of every stacking pass
    cmp dword [rbp - 440], 0
    je .pn_inc
    mov dword [rbp - 440], 0
    mov rdi, r12
    call fb_clear_clip
.pn_inc:
    inc dword [rbp - 108]
    cmp dword [rbp - 108], 4
    jl .pass_loop

.after_items:
    cmp dword [rbp - 440], 0
    je .after_clip_reset
    mov dword [rbp - 440], 0
    mov rdi, r12
    call fb_clear_clip
.after_clip_reset:
    ; ------------------------------------------------------------------------
    ; Crash Recovery Banner (when isolated tab renderer crashed!)
    ; ------------------------------------------------------------------------
    cmp dword [rbx + BS_RENDERER_CRASHED], 0
    je .after_crash_banner
    mov r13d, [r12 + FB_WIDTH]
    sub r13d, 32                ; banner_w = FB_WIDTH - 32
    cmp r13d, 160
    jge .cb_w_ok
    mov r13d, 160
.cb_w_ok:
    mov r14d, [rbp - 60]
    add r14d, 12                ; banner_y = vp_y0 + 12

    ; Outer crimson border (r=8)
    mov rdi, r12
    mov esi, 15
    lea edx, [r14d - 1]
    lea ecx, [r13d + 2]
    mov r8d, 50
    mov r9d, 0xFFF85149
    sub rsp, 16
    mov qword [rsp], 8
    call fb_fill_rounded_rect_r
    add rsp, 16

    ; Inner dark crimson-slate body (r=7)
    mov rdi, r12
    mov esi, 16
    mov edx, r14d
    mov ecx, r13d
    mov r8d, 48
    mov r9d, 0xFF2D1117
    sub rsp, 16
    mov qword [rsp], 7
    call fb_fill_rounded_rect_r
    add rsp, 16

    ; Bright amber left accent stripe
    mov rdi, r12
    mov esi, 16
    lea edx, [r14d + 4]
    mov ecx, 5
    mov r8d, 40
    mov r9d, COL_CHROME_WARN
    call fb_fill_rect

    ; Banner message text
    lea rdi, [rel str_crash_banner]
    mov esi, 77
    mov edx, LFLAG_BOLD
    lea ecx, [r13d - 32]
    call lay_fit_text_len
    test eax, eax
    jle .after_crash_banner
    mov rdi, r12
    mov esi, 32
    lea edx, [r14d + 16]
    lea rcx, [rel str_crash_banner]
    mov r8d, eax
    mov r9d, 0xFFFFE5B4
    sub rsp, 16
    mov qword [rsp], LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

.after_crash_banner:
    ; Chrome Box-Model DOM Picker Overlay (when BS_PICKER_ACTIVE != 0)
    cmp dword [rbx + BS_PICKER_ACTIVE], 0
    je .after_picker_ovl
    mov rdi, rbx
    mov esi, [rbp - 60]         ; vp_y0
    mov edx, [rbp - 64]
    sub edx, esi                ; vp_h
    call devtools_paint_picker_overlay
.after_picker_ovl:
    ; ------------------------------------------------------------------------
    ; Floating Ctrl+F Find Bar (top-right of viewport when BS_FIND_OPEN != 0)
    ; ------------------------------------------------------------------------
    cmp dword [rbx + BS_FIND_OPEN], 0
    je .after_find_bar
    mov r13d, [r12 + FB_WIDTH]
    sub r13d, 338               ; bar_x = FB_WIDTH - 320 - 18
    cmp r13d, 12
    jge .fbx_ok
    mov r13d, 12
.fbx_ok:
    mov r14d, [rbp - 60]
    add r14d, 10                ; bar_y = vp_y0 + 10

    ; Outer accent border pill (322 x 36, r=9)
    mov rdi, r12
    lea esi, [r13d - 1]
    lea edx, [r14d - 1]
    mov ecx, 322
    mov r8d, 36
    mov r9d, COL_CHROME_ACCENT
    sub rsp, 16
    mov qword [rsp], 9
    call fb_fill_rounded_rect_r
    add rsp, 16

    ; Inner dark pill (320 x 34, r=8)
    mov rdi, r12
    mov esi, r13d
    mov edx, r14d
    mov ecx, 320
    mov r8d, 34
    mov r9d, COL_CHROME_TOP_BG
    sub rsp, 16
    mov qword [rsp], 8
    call fb_fill_rounded_rect_r
    add rsp, 16

    ; Draw "Find: " label
    mov rdi, r12
    lea esi, [r13d + 12]
    lea edx, [r14d + 9]
    lea rcx, [rel str_find_lbl]
    mov r8d, 6
    mov r9d, COL_CHROME_MUTED
    sub rsp, 16
    mov qword [rsp], 0
    call fb_draw_text
    add rsp, 16

    ; Format match count "<idx+1>/<cnt>" or "0/0" into [rbp - 432]
    lea r15, [rbp - 432]
    cmp dword [rbx + BS_FIND_MATCH_CNT], 0
    jg .fmt_find_nz
    mov dword [r15], '0/0'
    mov ecx, 3
    jmp .draw_find_cnt
.fmt_find_nz:
    mov eax, [rbx + BS_FIND_MATCH_IDX]
    inc eax
    mov edi, eax
    mov rsi, r15
    call u64_to_dec
    mov rcx, rax
    mov byte [r15 + rcx], '/'
    inc rcx
    push rcx
    mov edi, [rbx + BS_FIND_MATCH_CNT]
    lea rsi, [r15 + rcx]
    call u64_to_dec
    pop rcx
    add rcx, rax
.draw_find_cnt:
    push rcx
    mov rdi, r15
    mov esi, ecx
    xor edx, edx
    call fb_measure_text
    pop rcx
    mov esi, r13d
    add esi, 308
    sub esi, eax                ; right-aligned x inside bar
    mov rdi, r12
    lea edx, [r14d + 9]
    mov r8d, ecx
    mov rcx, r15
    mov r9d, COL_CHROME_ACCENT
    cmp dword [rbx + BS_FIND_MATCH_CNT], 0
    jg .fc_col_ok
    mov r9d, COL_CHROME_MUTED
.fc_col_ok:
    sub rsp, 16
    mov qword [rsp], 0
    call fb_draw_text
    add rsp, 16

    ; Draw query string (tail-fitted to 180px) + blue caret
    xor r15d, r15d              ; query_w = 0
    mov eax, [rbx + BS_FIND_LEN]
    test eax, eax
    jle .find_caret
    lea rdi, [rbx + BS_FIND_BUF]
    mov esi, eax
    xor edx, edx
    mov ecx, 180
    lea r8, [rbp - 84]
    call lay_tail_fit_text
    test eax, eax
    jle .find_caret
    mov r8d, eax                ; vis_len
    lea rcx, [rbx + BS_FIND_BUF]
    mov eax, [rbp - 84]
    add rcx, rax
    mov rdi, r12
    lea esi, [r13d + 54]
    lea edx, [r14d + 9]
    mov r9d, COL_CHROME_TEXT
    sub rsp, 16
    mov qword [rsp], 0
    call fb_draw_text
    add rsp, 16
    mov r15d, eax               ; exact drawn width

.find_caret:
    mov rdi, r12
    lea esi, [r13d + 55]
    add esi, r15d
    lea edx, [r14d + 8]
    mov ecx, 2
    mov r8d, 18
    mov r9d, COL_CHROME_ACCENT
    call fb_fill_rect

.after_find_bar:
    ; ------------------------------------------------------------------------
    ; Vertical Scrollbar (if LAY_CONTENT_H > vp_h)
    ; ------------------------------------------------------------------------
    mov r13d, [rbp - 64]
    sub r13d, [rbp - 60]        ; vp_h
    mov r14d, [rbx + BS_LAYOUT + LAY_CONTENT_H]
    cmp r14d, r13d
    jle .paint_chrome

    ; Scrollbar track
    mov rdi, r12
    mov esi, [r12 + FB_WIDTH]
    sub esi, 8
    mov edx, [rbp - 60]
    add edx, 2
    mov ecx, 6
    lea r8d, [r13d - 4]
    mov r9d, COL_SCROLL_TRACK
    call fb_fill_rect

    ; Thumb height = max(24, vp_h * vp_h / content_h)
    mov eax, r13d
    imul eax, r13d
    xor edx, edx
    div r14d
    cmp eax, 24
    jge .th_ok
    mov eax, 24
.th_ok:
    cmp eax, r13d
    jle .th_cap
    mov eax, r13d
.th_cap:
    mov r15d, eax               ; thumb_h

    ; Thumb y = vp_y0 + 2 + scroll_y * (vp_h - 4 - thumb_h) / max(1, content_h - vp_h)
    mov ecx, r14d
    sub ecx, r13d               ; max_scroll
    cmp ecx, 1
    jge .ms_ok
    mov ecx, 1
.ms_ok:
    mov eax, [rbx + BS_SCROLL_Y]
    test eax, eax
    jns .sy_pos
    xor eax, eax
.sy_pos:
    cmp eax, ecx
    jle .sy_cap
    mov eax, ecx
.sy_cap:
    mov edx, r13d
    sub edx, 4
    sub edx, r15d
    test edx, edx
    jns .sp_ok
    xor edx, edx
.sp_ok:
    imul rax, rdx
    xor edx, edx
    div rcx                     ; offset in track
    add eax, [rbp - 60]
    add eax, 2

    mov rdi, r12
    mov esi, [r12 + FB_WIDTH]
    sub esi, 8
    mov edx, eax
    mov ecx, 6
    mov r8d, r15d
    mov r9d, COL_SCROLL_THUMB
    sub rsp, 16
    mov qword [rsp], 3
    call fb_fill_rounded_rect_r
    add rsp, 16

    ; ------------------------------------------------------------------------
    ; Browser Chrome (Row 0 Multi-Tab Strip + Row 1 Toolbar + DevTools + Bottom HUD)
    ; Drawn AFTER page content so scrolled content clips cleanly at bar edges!
    ; ------------------------------------------------------------------------
.paint_chrome:
    cmp dword [rbp - 56], 0
    je .done

    ; === Row 0: Multi-Tab Strip (y = 0..30, bg #0D1117) ===
    mov rdi, r12
    xor esi, esi
    xor edx, edx
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, CHROME_TAB_H
    mov r9d, COL_CHROME_TAB_BG
    call fb_fill_rect

    mov eax, [rbx + BS_TAB_COUNT]
    cmp eax, 1
    jge .tc_min_ok
    mov eax, 1
.tc_min_ok:
    cmp eax, MAX_TABS
    jle .tc_max_ok
    mov eax, MAX_TABS
.tc_max_ok:
    mov [rbp - 88], eax         ; tab_count

    mov ecx, [rbx + BS_ACTIVE_TAB]
    test ecx, ecx
    jns .at_min_ok
    xor ecx, ecx
.at_min_ok:
    cmp ecx, eax
    jl .at_max_ok
    lea ecx, [eax - 1]
.at_max_ok:
    mov [rbp - 92], ecx         ; active_tab

    mov edi, [r12 + FB_WIDTH]
    mov esi, eax
    call chrome_tab_width
    mov [rbp - 96], eax         ; tab_w

    mov dword [rbp - 100], 0    ; t = 0
.tab_loop:
    mov r13d, [rbp - 100]
    cmp r13d, [rbp - 88]
    jge .tab_plus

    ; tx = 8 + t * tab_w, pill_w = tab_w - 4
    mov eax, r13d
    imul eax, [rbp - 96]
    add eax, 8
    mov [rbp - 104], eax        ; tab_x
    mov r14d, [rbp - 96]
    sub r14d, 4                 ; pill_w

    cmp r13d, [rbp - 92]
    jne .tab_inactive

    ; Active tab: #1E242B rounded top merged into toolbar + #58A6FF 2px top bar
    mov rdi, r12
    mov esi, eax
    mov edx, 4
    mov ecx, r14d
    mov r8d, 26
    mov r9d, COL_CHROME_TOP_BG
    sub rsp, 16
    mov qword [rsp], 6
    call fb_fill_rounded_rect_r
    add rsp, 16

    mov rdi, r12
    mov esi, [rbp - 104]
    mov edx, 22
    mov ecx, r14d
    mov r8d, 8
    mov r9d, COL_CHROME_TOP_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, [rbp - 104]
    add esi, 4
    mov edx, 4
    lea ecx, [r14d - 8]
    mov r8d, 2
    mov r9d, COL_CHROME_ACCENT
    call fb_fill_rect
    mov r15d, COL_CHROME_TEXT
    jmp .tab_title

.tab_inactive:
    mov rdi, r12
    mov esi, eax
    mov edx, 5
    mov ecx, r14d
    mov r8d, 23
    mov r9d, COL_CHROME_TAB_IN
    sub rsp, 16
    mov qword [rsp], 6
    call fb_fill_rounded_rect_r
    add rsp, 16
    mov r15d, COL_CHROME_MUTED

.tab_title:
    ; Resolve title ptr/len for tab t
    xor rsi, rsi
    xor ecx, ecx
    cmp r13d, [rbp - 92]
    jne .tt_from_tabs
    mov eax, [rbx + BS_DOC + DOC_TITLE_LEN]
    test eax, eax
    jle .tt_from_tabs
    mov rdx, [rbx + BS_DOC + DOC_TITLE_PTR]
    test rdx, rdx
    jz .tt_from_tabs
    mov rsi, rdx
    mov ecx, eax
    jmp .tt_have

.tt_from_tabs:
    mov rdx, [rbx + BS_TABS_PTR]
    test rdx, rdx
    jz .tt_fallback_url
    movsxd rax, r13d
    imul rax, TAB_SIZE
    add rdx, rax                ; TabInfo*
    mov eax, [rdx + TAB_TITLE_LEN]
    test eax, eax
    jle .tt_tab_url
    lea rsi, [rdx + TAB_TITLE]
    mov ecx, eax
    jmp .tt_have
.tt_tab_url:
    mov eax, [rdx + TAB_URL_LEN]
    test eax, eax
    jle .tt_default
    lea rsi, [rdx + TAB_URL]
    mov ecx, eax
    jmp .tt_have

.tt_fallback_url:
    mov eax, [rbx + BS_URL_LEN]
    test eax, eax
    jle .tt_default
    lea rsi, [rbx + BS_URL_BUF]
    mov ecx, eax
    jmp .tt_have

.tt_default:
    lea rsi, [rel str_new_tab]
    mov ecx, 7

.tt_have:
    ; Max title width = pill_w - (tab_count > 1 ? 34 : 18)
    mov eax, r14d
    sub eax, 18
    cmp dword [rbp - 88], 1
    jle .tt_max_ok
    sub eax, 16
.tt_max_ok:
    push rsi
    sub rsp, 8
    mov rdi, rsi
    mov esi, ecx
    xor edx, edx
    mov ecx, eax
    call lay_fit_text_len
    add rsp, 8
    pop rsi
    test eax, eax
    jle .tab_close_x

    mov rdi, r12
    mov rcx, rsi
    mov esi, [rbp - 104]
    add esi, 10
    mov edx, 9
    mov r8d, eax
    mov r9d, r15d
    sub rsp, 16
    mov qword [rsp], 0
    call fb_draw_text
    add rsp, 16

.tab_close_x:
    cmp dword [rbp - 88], 1
    jle .tab_next
    mov rdi, r12
    mov esi, [rbp - 104]
    add esi, [rbp - 96]
    sub esi, 22
    mov edx, 9
    lea rcx, [rel str_close_lbl]
    mov r8d, 1
    mov r9d, COL_CHROME_MUTED
    sub rsp, 16
    mov qword [rsp], 0
    call fb_draw_text
    add rsp, 16

.tab_next:
    inc dword [rbp - 100]
    jmp .tab_loop

    ; [+] New Tab button right after last tab
.tab_plus:
    mov eax, [rbp - 88]
    imul eax, [rbp - 96]
    add eax, 10                 ; plus_x = 8 + tab_count * tab_w + 2
    mov r13d, eax
    mov ecx, [r12 + FB_WIDTH]
    sub ecx, 28
    cmp r13d, ecx
    jg .row1_toolbar

    mov rdi, r12
    mov esi, r13d
    mov edx, 5
    mov ecx, 24
    mov r8d, 22
    mov r9d, COL_CHROME_TAB_IN
    sub rsp, 16
    mov qword [rsp], 6
    call fb_fill_rounded_rect_r
    add rsp, 16

    mov rdi, r12
    lea esi, [r13d + 8]
    mov edx, 8
    lea rcx, [rel str_plus_lbl]
    mov r8d, 1
    mov r9d, COL_CHROME_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    ; === Row 1: Navigation Toolbar (y = 30..74, bg #1E242B) ===
.row1_toolbar:
    mov rdi, r12
    xor esi, esi
    mov edx, CHROME_TAB_H
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, CHROME_TOP_H
    mov r9d, COL_CHROME_TOP_BG
    call fb_fill_rect

    ; Bottom 1px border of header at y = 73
    mov rdi, r12
    xor esi, esi
    mov edx, CHROME_HEADER_H - 1
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, COL_CHROME_BORDER
    call fb_draw_hline

    ; Back button [<] at (10, 38, 30, 28)
    mov rdi, r12
    mov esi, 10
    mov edx, 38
    mov ecx, 30
    mov r8d, 28
    mov r9d, COL_CHROME_BTN_BG
    sub rsp, 16
    mov qword [rsp], 6
    call fb_fill_rounded_rect_r
    add rsp, 16

    mov r9d, COL_CHROME_TEXT
    cmp dword [rbx + BS_HIST_POS], 0
    jg .back_col_ok
    mov r9d, COL_CHROME_DIM
.back_col_ok:
    mov rdi, r12
    mov esi, 21
    mov edx, 44
    lea rcx, [rel str_back_lbl]
    mov r8d, 1
    sub rsp, 16
    mov qword [rsp], LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    ; Forward button [>] at (46, 38, 30, 28)
    mov rdi, r12
    mov esi, 46
    mov edx, 38
    mov ecx, 30
    mov r8d, 28
    mov r9d, COL_CHROME_BTN_BG
    sub rsp, 16
    mov qword [rsp], 6
    call fb_fill_rounded_rect_r
    add rsp, 16

    mov r9d, COL_CHROME_TEXT
    mov eax, [rbx + BS_HIST_POS]
    inc eax
    cmp eax, [rbx + BS_HIST_COUNT]
    jl .fwd_col_ok
    mov r9d, COL_CHROME_DIM
.fwd_col_ok:
    mov rdi, r12
    mov esi, 57
    mov edx, 44
    lea rcx, [rel str_fwd_lbl]
    mov r8d, 1
    sub rsp, 16
    mov qword [rsp], LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    ; Rounded Pill URL Bar at (86, 37, FB_WIDTH - 156, 30), radius 14
    mov r13d, [r12 + FB_WIDTH]
    sub r13d, 156               ; url_bar_w
    cmp r13d, 64
    jge .ubw_ok
    mov r13d, 64
.ubw_ok:
    ; Outer rounded border ring (1px)
    mov r9d, COL_CHROME_BORDER
    cmp dword [rbx + BS_URL_FOCUSED], 0
    je .ub_ring
    mov r9d, COL_CHROME_ACCENT
.ub_ring:
    mov rdi, r12
    mov esi, 85
    mov edx, 36
    lea ecx, [r13d + 2]
    mov r8d, 32
    sub rsp, 16
    mov qword [rsp], 15
    call fb_fill_rounded_rect_r
    add rsp, 16

    ; Inner dark pill
    mov rdi, r12
    mov esi, 86
    mov edx, 37
    mov ecx, r13d
    mov r8d, 30
    mov r9d, COL_CHROME_URL_BG
    sub rsp, 16
    mov qword [rsp], 14
    call fb_fill_rounded_rect_r
    add rsp, 16

    ; Security badge inside left edge of URL pill when BS_USED_TLS != 0
    mov r14d, 100               ; url text start x
    cmp dword [rbx + BS_USED_TLS], 0
    je .url_text
    cmp dword [rbx + BS_CERT_VERIFIED], 0
    je .tls_unver_badge

    ; Green X.509 verified pill
    mov rdi, r12
    mov esi, 92
    mov edx, 41
    mov ecx, 56
    mov r8d, 22
    mov r9d, COL_CHROME_TLS_BG
    sub rsp, 16
    mov qword [rsp], 10
    call fb_fill_rounded_rect_r
    add rsp, 16
    mov rdi, r12
    mov esi, 99
    mov edx, 44
    lea rcx, [rel str_x509_badge]
    mov r8d, 5
    mov r9d, COL_WHITE
    sub rsp, 16
    mov qword [rsp], LFLAG_BOLD
    call fb_draw_text
    add rsp, 16
    mov r14d, 158
    jmp .url_text

.tls_unver_badge:
    mov rdi, r12
    mov esi, 92
    mov edx, 41
    mov ecx, 36
    mov r8d, 22
    mov r9d, COL_CHROME_TLS_WARN
    sub rsp, 16
    mov qword [rsp], 10
    call fb_fill_rounded_rect_r
    add rsp, 16
    mov rdi, r12
    mov esi, 99
    mov edx, 44
    lea rcx, [rel str_tls_badge]
    mov r8d, 3
    mov r9d, COL_WHITE
    sub rsp, 16
    mov qword [rsp], LFLAG_BOLD
    call fb_draw_text
    add rsp, 16
    mov r14d, 136

.url_text:
    ; Available px inside URL pill = 86 + url_bar_w - r14d - 14
    mov eax, 86
    add eax, r13d
    sub eax, r14d
    sub eax, 14
    cmp eax, 16
    jge .uav_ok
    mov eax, 16
.uav_ok:
    mov ecx, eax                ; avail_px
    xor r15d, r15d              ; cursor_px = 0
    mov eax, [rbx + BS_URL_LEN]
    test eax, eax
    jle .url_cursor

    cmp dword [rbx + BS_URL_FOCUSED], 0
    je .url_fit_left

    ; Focused: tail-scroll URL proportionally
    lea rdi, [rbx + BS_URL_BUF]
    mov esi, eax
    xor edx, edx
    lea r8, [rbp - 84]
    call lay_tail_fit_text
    mov r8d, eax                ; vis_len
    lea rsi, [rbx + BS_URL_BUF]
    mov eax, [rbp - 84]
    add rsi, rax
    jmp .url_draw

.url_fit_left:
    lea rdi, [rbx + BS_URL_BUF]
    mov esi, eax
    xor edx, edx
    call lay_fit_text_len
    mov r8d, eax
    lea rsi, [rbx + BS_URL_BUF]

.url_draw:
    test r8d, r8d
    jle .url_cursor
    push rsi
    push r8
    mov rdi, rsi
    mov esi, r8d
    xor edx, edx
    call fb_measure_text
    mov r15d, eax               ; cursor_px
    pop r8
    pop rsi

    mov rdi, r12
    mov rcx, rsi
    mov esi, r14d
    mov edx, 44
    mov r9d, COL_CHROME_TEXT
    sub rsp, 16
    mov qword [rsp], 0
    call fb_draw_text
    add rsp, 16

.url_cursor:
    cmp dword [rbx + BS_URL_FOCUSED], 0
    je .f12_btn
    mov rdi, r12
    mov esi, r14d
    add esi, r15d
    inc esi
    mov edx, 43
    mov ecx, 2
    mov r8d, 18
    mov r9d, COL_CHROME_ACCENT
    call fb_fill_rect

    ; [MV3: N] Active Manifest V3 Extension Shield Badge (left of F12 button when BS_EXT_LOADED > 0)
.f12_btn:
    cmp dword [rbx + BS_EXT_LOADED], 0
    je .f12_btn_go
    mov r13d, [r12 + FB_WIDTH]
    sub r13d, 148               ; 80px wide badge right next to F12!
    mov rdi, r12
    mov esi, r13d
    mov edx, 38
    mov ecx, 78
    mov r8d, 28
    mov r9d, 0xFF1F6FEB
    cmp dword [rbx + BS_EXT_BLOCKED], 0
    je .mv3_bg_draw
    mov r9d, 0xFF238636         ; emerald green when actively blocking trackers!
.mv3_bg_draw:
    sub rsp, 16
    mov qword [rsp], 6
    call fb_fill_rounded_rect_r
    add rsp, 16
    ; Format "MV3:<N>" into stack buffer
    sub rsp, 32
    mov dword [rsp], "MV3:"
    mov eax, [rbx + BS_EXT_BLOCKED]
    mov rdi, rax
    lea rsi, [rsp + 4]
    call u64_to_dec
    lea r8d, [eax + 4]
    mov rdi, r12
    lea esi, [r13d + 10]
    mov edx, 44
    mov rcx, rsp
    mov r9d, COL_WHITE
    sub rsp, 16
    mov qword [rsp], LFLAG_BOLD
    call fb_draw_text
    add rsp, 16
    add rsp, 32

.f12_btn_go:
    mov r13d, [r12 + FB_WIDTH]
    sub r13d, 62
    mov r9d, COL_CHROME_BTN_BG
    mov r14d, COL_CHROME_TEXT
    cmp dword [rbx + BS_DEVTOOLS_OPEN], 0
    je .f12_draw
    mov r9d, COL_CHROME_F12_ON
    mov r14d, COL_WHITE
.f12_draw:
    mov rdi, r12
    mov esi, r13d
    mov edx, 38
    mov ecx, 52
    mov r8d, 28
    sub rsp, 16
    mov qword [rsp], 6
    call fb_fill_rounded_rect_r
    add rsp, 16

    lea rdi, [rel str_f12_lbl]
    mov esi, 3
    mov edx, LFLAG_BOLD
    call fb_measure_text
    mov esi, 52
    sub esi, eax
    sar esi, 1
    add esi, r13d
    mov rdi, r12
    mov edx, 44
    lea rcx, [rel str_f12_lbl]
    mov r8d, 3
    mov r9d, r14d
    sub rsp, 16
    mov qword [rsp], LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    ; === Split-Pane DevTools Drawer (when BS_DEVTOOLS_OPEN != 0) ===
    cmp dword [rbx + BS_DEVTOOLS_OPEN], 0
    je .bot_bar
    mov rdi, rbx
    call devtools_paint

    ; === Bottom Live Telemetry Status Bar (y = FB_HEIGHT - 26 .. FB_HEIGHT) ===
.bot_bar:
    mov r13d, [r12 + FB_HEIGHT]
    sub r13d, CHROME_BOT_H      ; bot_y

    mov rdi, r12
    xor esi, esi
    mov edx, r13d
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, CHROME_BOT_H
    mov r9d, COL_CHROME_BOT_BG
    call fb_fill_rect

    ; Top 1px border of status bar
    mov rdi, r12
    xor esi, esi
    mov edx, r13d
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, COL_CHROME_BORDER
    call fb_draw_hline

    ; Format live telemetry string into [rbp - 384]
    lea rax, [rbp - 384]
    mov [rbp - 80], rax         ; cur_ptr

    ; 1) "<elf_kb> KB ELF | "
    mov rax, [rbx + BS_ELF_SIZE]
    shr rax, 10                 ; / 1024
    mov rdi, rax
    mov rsi, [rbp - 80]
    call u64_to_dec
    add [rbp - 80], rax
    lea rdi, [rbp - 80]
    lea rsi, [rel str_kb_elf]
    mov edx, 10
    call append_bytes

    ; 2) "<boot_us> us boot | " when < 1000 us, else "<boot_ms.1> ms boot | "
    mov rax, [rbx + BS_BOOT_US]
    cmp rax, 1000
    jae .boot_ms
    mov rdi, rax
    mov rsi, [rbp - 80]
    call u64_to_dec
    add [rbp - 80], rax
    lea rdi, [rbp - 80]
    lea rsi, [rel str_us_boot]
    mov edx, 11
    call append_bytes
    jmp .boot_done
.boot_ms:
    xor edx, edx
    mov rcx, 100
    div rcx
    lea rdi, [rbp - 80]
    mov rsi, rax
    call append_fixed1
    lea rdi, [rbp - 80]
    lea rsi, [rel str_ms_boot]
    mov edx, 11
    call append_bytes
.boot_done:

    ; 3) "<rss_mb.1> MB RSS | "
    mov rax, [rbx + BS_RSS_KB]
    imul rax, 10
    shr rax, 10
    lea rdi, [rbp - 80]
    mov rsi, rax
    call append_fixed1
    lea rdi, [rbp - 80]
    lea rsi, [rel str_mb_rss]
    mov edx, 10
    call append_bytes

    ; 4) TLS / Post-Quantum X25519MLKEM768 / HTTP/3 / HTTP/2 / X.509 / HTTP status
    cmp dword [rbx + BS_USED_TLS], 0
    je .t_http
    cmp dword [rbx + BS_USED_PQ], 0
    jne .t_pq
    cmp dword [rbx + BS_USED_H3], 0
    jne .t_tls_h3
    cmp dword [rbx + BS_USED_H2], 0
    jne .t_tls_h2
    cmp dword [rbx + BS_CERT_VERIFIED], 0
    je .t_tls_unver
    lea rdi, [rbp - 80]
    lea rsi, [rel str_tls_x509_ok]
    mov edx, 18
    call append_bytes
    jmp .t_jit
.t_pq:
    cmp dword [rbx + BS_USED_H3], 0
    jne .t_pq_h3
    cmp dword [rbx + BS_USED_H2], 0
    jne .t_pq_h2
    lea rdi, [rbp - 80]
    lea rsi, [rel str_pq_h1_ok]
    mov edx, str_pq_h1_ok_len
    call append_bytes
    jmp .t_jit
.t_pq_h3:
    cmp dword [rbx + BS_CERT_VERIFIED], 0
    je .t_pq_h3_u
    lea rdi, [rbp - 80]
    lea rsi, [rel str_pq_h3_ok]
    mov edx, str_pq_h3_ok_len
    call append_bytes
    jmp .t_jit
.t_pq_h3_u:
    lea rdi, [rbp - 80]
    lea rsi, [rel str_pq_h3_unver]
    mov edx, str_pq_h3_unver_len
    call append_bytes
    jmp .t_jit
.t_pq_h2:
    cmp dword [rbx + BS_CERT_VERIFIED], 0
    je .t_pq_h2_u
    lea rdi, [rbp - 80]
    lea rsi, [rel str_pq_h2_ok]
    mov edx, str_pq_h2_ok_len
    call append_bytes
    jmp .t_jit
.t_pq_h2_u:
    lea rdi, [rbp - 80]
    lea rsi, [rel str_pq_h2_unver]
    mov edx, str_pq_h2_unver_len
    call append_bytes
    jmp .t_jit
.t_tls_unver:
    lea rdi, [rbp - 80]
    lea rsi, [rel str_tls_unver]
    mov edx, 20
    call append_bytes
    jmp .t_jit
.t_tls_h3:
    cmp dword [rbx + BS_CERT_VERIFIED], 0
    je .t_tls_h3_u
    lea rdi, [rbp - 80]
    lea rsi, [rel str_tls_h3_ok]
    mov edx, 23
    call append_bytes
    jmp .t_jit
.t_tls_h3_u:
    lea rdi, [rbp - 80]
    lea rsi, [rel str_tls_h3_unver]
    mov edx, 25
    call append_bytes
    jmp .t_jit
.t_tls_h2:
    cmp dword [rbx + BS_CERT_VERIFIED], 0
    je .t_tls_h2_u
    lea rdi, [rbp - 80]
    lea rsi, [rel str_tls_h2_ok]
    mov edx, 23
    call append_bytes
    jmp .t_jit
.t_tls_h2_u:
    lea rdi, [rbp - 80]
    lea rsi, [rel str_tls_h2_unver]
    mov edx, 25
    call append_bytes
    jmp .t_jit
.t_http:
    lea rdi, [rbp - 80]
    lea rsi, [rel str_http_loc]
    mov edx, 10
    call append_bytes

.t_jit:
    ; 5) Optional " | JIT"
    cmp dword [rbx + BS_JIT_USED], 0
    je .t_ttf
    lea rdi, [rbp - 80]
    lea rsi, [rel str_jit_tag]
    mov edx, 6
    call append_bytes

.t_ttf:
    ; 6) Optional " | TTF"
    cmp dword [rbx + BS_TTF_ACTIVE], 0
    je .t_sandbox
    lea rdi, [rbp - 80]
    lea rsi, [rel str_ttf_tag]
    mov edx, 6
    call append_bytes

.t_sandbox:
    ; 7) Optional " | sandbox"
    cmp dword [rbx + BS_SANDBOX_ACTIVE], 0
    je .t_iso
    lea rdi, [rbp - 80]
    lea rsi, [rel str_sandbox_tag]
    mov edx, 10
    call append_bytes

.t_iso:
    ; 8) Optional " | ISO" (site-isolated multi-process renderer)
    cmp dword [rbx + BS_ISOLATION_ACTIVE], 0
    je .t_br
    lea rdi, [rbp - 80]
    lea rsi, [rel str_iso_tag]
    mov edx, 6
    call append_bytes

.t_br:
    ; 9) Optional " | br" (Brotli RFC 7932)
    cmp dword [rbx + BS_USED_BR], 0
    je .t_cache
    lea rdi, [rbp - 80]
    lea rsi, [rel str_br_tag]
    mov edx, 5
    call append_bytes

.t_cache:
    ; 10) Optional " | cache" (Disk Cache / ServiceWorker hit)
    cmp dword [rbx + BS_FROM_CACHE], 0
    je .t_measure
    lea rdi, [rbp - 80]
    lea rsi, [rel str_cache_tag]
    mov edx, 8
    call append_bytes

.t_measure:
    ; Measure proportional telemetry width & draw right-aligned
    mov r14, [rbp - 80]
    lea rcx, [rbp - 384]
    sub r14, rcx                ; telem_len
    lea rdi, [rbp - 384]
    mov esi, r14d
    xor edx, edx
    call fb_measure_text
    mov r15d, [r12 + FB_WIDTH]
    sub r15d, eax
    sub r15d, 12                ; telem_x
    cmp r15d, 12
    jge .tx_ok
    mov r15d, 12
.tx_ok:
    mov rdi, r12
    mov esi, r15d
    lea edx, [r13d + 5]
    lea rcx, [rbp - 384]
    mov r8d, r14d
    mov r9d, COL_CHROME_GREEN
    sub rsp, 16
    mov qword [rsp], 0
    call fb_draw_text
    add rsp, 16

    ; Left side of status bar (clipped to max_left_px = telem_x - 28)
    mov r14d, r15d
    sub r14d, 28
    cmp r14d, 16
    jl .done

    cmp dword [rbx + BS_HOVER_URL_LEN], 0
    jg .bot_hover
    cmp dword [rbx + BS_STATUS_MSG_LEN], 0
    jg .bot_status

    ; Default: "Assemblium v0.10.1" + page title
    lea rdi, [rel str_brand]
    mov esi, str_brand_len
    mov edx, LFLAG_BOLD
    mov ecx, r14d
    call lay_fit_text_len
    test eax, eax
    jle .done
    push rax
    sub rsp, 8
    mov rdi, r12
    mov esi, 12
    lea edx, [r13d + 5]
    lea rcx, [rel str_brand]
    mov r8d, eax
    mov r9d, COL_CHROME_ACCENT
    sub rsp, 16
    mov qword [rsp], LFLAG_BOLD
    call fb_draw_text
    add rsp, 16
    add rsp, 8
    pop rax
    cmp eax, str_brand_len
    jl .done

    ; Measure brand width to place title cleanly after it
    lea rdi, [rel str_brand]
    mov esi, str_brand_len
    mov edx, LFLAG_BOLD
    call fb_measure_text
    add eax, 14                 ; gap after brand
    sub r14d, eax
    cmp r14d, 16
    jl .done
    add eax, 12                 ; title_x
    mov r15d, eax

    mov esi, [rbx + BS_DOC + DOC_TITLE_LEN]
    test esi, esi
    jle .done
    mov rdi, [rbx + BS_DOC + DOC_TITLE_PTR]
    test rdi, rdi
    jz .done
    xor edx, edx
    mov ecx, r14d
    call lay_fit_text_len
    test eax, eax
    jle .done

    mov rdi, r12
    mov esi, r15d
    lea edx, [r13d + 5]
    mov rcx, [rbx + BS_DOC + DOC_TITLE_PTR]
    mov r8d, eax
    mov r9d, COL_CHROME_TEXT
    sub rsp, 16
    mov qword [rsp], 0
    call fb_draw_text
    add rsp, 16
    jmp .done

.bot_hover:
    lea rdi, [rbx + BS_HOVER_URL]
    mov esi, [rbx + BS_HOVER_URL_LEN]
    xor edx, edx
    mov ecx, r14d
    call lay_fit_text_len
    test eax, eax
    jle .done
    mov rdi, r12
    mov esi, 12
    lea edx, [r13d + 5]
    lea rcx, [rbx + BS_HOVER_URL]
    mov r8d, eax
    mov r9d, COL_CHROME_ACCENT
    sub rsp, 16
    mov qword [rsp], 0
    call fb_draw_text
    add rsp, 16
    jmp .done

.bot_status:
    lea rdi, [rbx + BS_STATUS_MSG]
    mov esi, [rbx + BS_STATUS_MSG_LEN]
    xor edx, edx
    mov ecx, r14d
    call lay_fit_text_len
    test eax, eax
    jle .done
    mov rdi, r12
    mov esi, 12
    lea edx, [r13d + 5]
    lea rcx, [rbx + BS_STATUS_MSG]
    mov r8d, eax
    mov r9d, COL_CHROME_WARN
    sub rsp, 16
    mov qword [rsp], 0
    call fb_draw_text
    add rsp, 16

.done:
    add rsp, 712
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; layout_hit_test(rdi=state_ptr, rsi=mouse_x, rdx=mouse_y,
;                 rcx=out_kind_ptr, r8=out_node_ptr) -> rax (1 hit, 0 none)
; ============================================================================
layout_hit_test:
    ; Initialize outputs to NONE / -1
    test rcx, rcx
    jz .init_node
    mov dword [rcx], HKIND_NONE
.init_node:
    test r8, r8
    jz .chk_chrome
    mov dword [r8], -1

.chk_chrome:
    cmp dword [rdi + BS_DRAW_CHROME], 0
    je .doc_test_nochrome

    ; === Row 0: Multi-Tab Strip [0 .. CHROME_TAB_H) ===
    cmp edx, CHROME_TAB_H
    jge .chk_toolbar
    cmp edx, 3
    jl .miss
    cmp esi, 8
    jl .miss

    ; Compute tab_count (clamped 1..MAX_TABS) and tab_w matching chrome_tab_width
    mov r9d, [rdi + BS_TAB_COUNT]
    cmp r9d, 1
    jge .ht_tc1
    mov r9d, 1
.ht_tc1:
    cmp r9d, MAX_TABS
    jle .ht_tc2
    mov r9d, MAX_TABS
.ht_tc2:
    ; tab_w = clamp((FB_WIDTH - 60) / tab_count, 64, 210)
    push rdx
    mov eax, [rdi + BS_FB + FB_WIDTH]
    sub eax, 60
    cmp eax, 64
    jge .ht_av
    mov eax, 64
.ht_av:
    xor edx, edx
    div r9d
    pop rdx
    cmp eax, 210
    jle .ht_tw1
    mov eax, 210
.ht_tw1:
    cmp eax, 64
    jge .ht_tw2
    mov eax, 64
.ht_tw2:
    mov r10d, eax               ; r10d = tab_w

    ; Check [+] New Tab button: plus_x = 8 + tab_count * tab_w + 2, w = 24
    mov r11d, r9d
    imul r11d, r10d
    add r11d, 10                ; plus_x
    cmp esi, r11d
    jl .ht_check_tabs
    add r11d, 24
    cmp esi, r11d
    jge .miss
    mov eax, HKIND_CHROME_TAB_NEW
    jmp .hit_chrome

.ht_check_tabs:
    ; Determine tab index t = (mouse_x - 8) / tab_w
    push rdx
    mov eax, esi
    sub eax, 8
    xor edx, edx
    div r10d                    ; eax = t, edx = offset_in_tab
    mov r11d, edx               ; offset_in_tab
    pop rdx
    cmp eax, r9d
    jge .miss
    ; Check within visible pill [0 .. tab_w - 4)
    lea r9d, [r10d - 4]
    cmp r11d, r9d
    jge .miss
    ; Write tab index into out_node_ptr
    test r8, r8
    jz .ht_chk_close
    mov [r8], eax
.ht_chk_close:
    ; Check close 'x' region when tab_count > 1: offset_in_tab >= tab_w - 26
    mov eax, [rdi + BS_TAB_COUNT]
    cmp eax, 1
    jle .ht_tab_body
    mov r9d, r10d
    sub r9d, 26
    cmp r11d, r9d
    jl .ht_tab_body
    mov eax, HKIND_CHROME_TAB_CLOSE
    jmp .hit_chrome
.ht_tab_body:
    mov eax, HKIND_CHROME_TAB
    jmp .hit_chrome

    ; === Row 1: Navigation Toolbar [CHROME_TAB_H .. CHROME_HEADER_H) ===
.chk_toolbar:
    cmp edx, CHROME_HEADER_H
    jge .chk_bot_bar
    cmp edx, 37
    jl .miss
    cmp edx, 67
    jg .miss

    ; Back button: (10, 38, 30, 28) -> x in [10..40)
    cmp esi, 10
    jl .miss
    cmp esi, 40
    jge .chk_fwd
    mov eax, HKIND_CHROME_BACK
    jmp .hit_chrome

.chk_fwd:
    ; Forward button: (46, 38, 30, 28) -> x in [46..76)
    cmp esi, 46
    jl .miss
    cmp esi, 76
    jge .chk_url
    mov eax, HKIND_CHROME_FWD
    jmp .hit_chrome

.chk_url:
    ; URL bar: (86, 37, FB_WIDTH - 156, 30) -> x in [86 .. FB_WIDTH - 70)
    cmp esi, 86
    jl .miss
    mov r9d, [rdi + BS_FB + FB_WIDTH]
    sub r9d, 70
    cmp esi, r9d
    jge .chk_f12
    mov eax, HKIND_CHROME_URL
    jmp .hit_chrome

.chk_f12:
    ; [F12] DevTools button: (FB_WIDTH - 62, 38, 52, 28) -> x in [FB_WIDTH - 62 .. FB_WIDTH - 10)
    mov r9d, [rdi + BS_FB + FB_WIDTH]
    sub r9d, 62
    cmp esi, r9d
    jl .miss
    add r9d, 52
    cmp esi, r9d
    jge .miss
    mov eax, HKIND_CHROME_DEVTOOLS

.hit_chrome:
    test rcx, rcx
    jz .hc_ret
    mov [rcx], eax
.hc_ret:
    mov eax, 1
    ret

.chk_bot_bar:
    ; Reject hits at or below vp_y1 (DevTools drawer when open + bottom HUD)
    mov r9d, [rdi + BS_FB + FB_HEIGHT]
    sub r9d, CHROME_BOT_H
    cmp dword [rdi + BS_DEVTOOLS_OPEN], 0
    je .chk_vp1
    sub r9d, DEVTOOLS_H
.chk_vp1:
    cmp edx, r9d
    jge .miss
    ; Convert screen Y to document Y
    sub edx, CHROME_HEADER_H
    add edx, [rdi + BS_SCROLL_Y]
    jmp .scan_hits

.doc_test_nochrome:
    add edx, [rdi + BS_SCROLL_Y]

.scan_hits:
    mov r9, [rdi + BS_LAYOUT + LAY_HITS_PTR]
    test r9, r9
    jz .miss
    mov r10d, [rdi + BS_LAYOUT + LAY_HIT_COUNT]
    test r10d, r10d
    jle .miss

    ; Scan in reverse so topmost region wins
.hloop:
    dec r10d
    js .miss
    mov rax, r10
    shl rax, 5                  ; * HIT_SIZE (32)
    lea r11, [r9 + rax]

    mov eax, [r11 + HIT_X]
    cmp esi, eax
    jl .hloop
    add eax, [r11 + HIT_W]
    cmp esi, eax
    jge .hloop

    mov eax, [r11 + HIT_Y]
    cmp edx, eax
    jl .hloop
    add eax, [r11 + HIT_H]
    cmp edx, eax
    jge .hloop

    ; Hit!
    test rcx, rcx
    jz .set_node
    mov eax, [r11 + HIT_KIND]
    mov [rcx], eax
.set_node:
    test r8, r8
    jz .hit_ok
    mov eax, [r11 + HIT_NODE_IDX]
    mov [r8], eax
.hit_ok:
    mov eax, 1
    ret

.miss:
    xor eax, eax
    ret

; ============================================================================
; Shadow DOM v1 <slot> Projection Helpers
; ============================================================================

; lay_find_enclosing_shadow_host(rbx=ctx, edi=node_idx) -> eax = host_idx or -1
lay_find_enclosing_shadow_host:
    push r12
    mov r12d, edi
    mov ecx, 128
.walk:
    test r12d, r12d
    js .none
    test ecx, ecx
    jz .none
    push rcx
    mov rdi, [rbx + LCTX_DOC]
    mov esi, r12d
    call dom_get_shadow_host
    pop rcx
    test eax, eax
    jns .found
    mov rax, [rbx + LCTX_NODES]
    movsxd rdx, r12d
    shl rdx, 7
    mov r12d, [rax + rdx + NODE_PARENT]
    dec ecx
    jmp .walk
.found:
    pop r12
    ret
.none:
    mov eax, -1
    pop r12
    ret

; lay_slot_child_matches(rbx=ctx, edi=child_idx, rsi=sname_ptr, rdx=sname_len) -> eax = 1/0
lay_slot_child_matches:
    push r12
    push r13
    push r14
    sub rsp, 16                 ; [rsp+0]=vp, [rsp+8]=vl
    mov r12d, edi
    mov r13, rsi
    mov r14, rdx
    mov rax, [rbx + LCTX_NODES]
    movsxd rcx, r12d
    shl rcx, 7
    mov ecx, [rax + rcx + NODE_TYPE]
    cmp ecx, NODE_TEXT
    je .is_text
    cmp ecx, NODE_ELEMENT
    jne .no

    ; Check child's slot="..." attribute
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel str_slot]
    mov ecx, 4
    lea r8, [rsp + 0]
    lea r9, [rsp + 8]
    call lay_get_attr
    test r14, r14
    jz .default_slot
    ; Named slot: child must have slot == sname
    test eax, eax
    jz .no
    mov rdi, [rsp + 0]
    mov rsi, [rsp + 8]
    mov rdx, r13
    mov rcx, r14
    call str_eq
    jmp .ret
.default_slot:
    ; Unnamed default slot: child must have NO slot attr (or empty slot="")
    test eax, eax
    jz .yes
    cmp qword [rsp + 8], 0
    je .yes
    jmp .no

.is_text:
    ; Text nodes match only default unnamed <slot>
    test r14, r14
    jnz .no
    ; Check if text has at least one non-whitespace char (so pure whitespace doesn't override fallback)
    mov rax, [rbx + LCTX_NODES]
    movsxd rcx, r12d
    shl rcx, 7
    mov rdi, [rax + rcx + NODE_TEXT_PTR]
    mov esi, [rax + rcx + NODE_TEXT_LEN]
    test rdi, rdi
    jz .no
    xor ecx, ecx
.tws:
    cmp ecx, esi
    jge .no
    cmp byte [rdi + rcx], ' '
    ja .yes
    inc ecx
    jmp .tws

.yes:
    mov eax, 1
    jmp .ret
.no:
    xor eax, eax
.ret:
    add rsp, 16
    pop r14
    pop r13
    pop r12
    ret

; lay_walk_slot(rbx=ctx, edi=slot_idx)
; Projects matching light-DOM children from enclosing shadow host; falls back to <slot>'s own children.
lay_walk_slot:
    push rbp
    mov rbp, rsp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32                 ; [rsp+0]=sname_ptr, [rsp+8]=sname_len, [rsp+16]=projected_cnt
    mov r12d, edi               ; slot_idx
    mov qword [rsp + 0], 0
    mov qword [rsp + 8], 0
    mov dword [rsp + 16], 0

    mov edi, r12d
    call lay_find_enclosing_shadow_host
    mov r13d, eax               ; host_idx
    test r13d, r13d
    js .fallback

    ; Fetch optional name="..." attribute on <slot>
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel str_name]
    mov ecx, 4
    lea r8, [rsp + 0]
    lea r9, [rsp + 8]
    call lay_get_attr
    test eax, eax
    jnz .scan_host
    mov qword [rsp + 0], 0
    mov qword [rsp + 8], 0

.scan_host:
    mov rax, [rbx + LCTX_NODES]
    movsxd rcx, r13d
    shl rcx, 7
    mov r15d, [rax + rcx + NODE_FIRST_CHILD]
.hloop:
    test r15d, r15d
    js .after_host
    mov edi, r15d
    mov rsi, [rsp + 0]
    mov rdx, [rsp + 8]
    call lay_slot_child_matches
    test eax, eax
    jz .hnext
    inc dword [rsp + 16]
    mov edi, r15d
    call lay_walk_node
.hnext:
    mov rax, [rbx + LCTX_NODES]
    movsxd rcx, r15d
    shl rcx, 7
    mov r15d, [rax + rcx + NODE_NEXT_SIBLING]
    jmp .hloop

.after_host:
    cmp dword [rsp + 16], 0
    jg .done

.fallback:
    mov rax, [rbx + LCTX_NODES]
    movsxd rcx, r12d
    shl rcx, 7
    mov r15d, [rax + rcx + NODE_FIRST_CHILD]
.floop:
    test r15d, r15d
    js .done
    mov edi, r15d
    call lay_walk_node
    mov rax, [rbx + LCTX_NODES]
    movsxd rcx, r15d
    shl rcx, 7
    mov r15d, [rax + rcx + NODE_NEXT_SIBLING]
    jmp .floop

.done:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    ret

; lay_collect_slot(rbx=ctx, edi=slot_idx, rsi=out_arr, edx=cur_cnt, ecx=max_cnt, r8=abs_arr, r9=abs_cnt_ptr) -> eax=new_cnt
lay_collect_slot:
    push rbp
    mov rbp, rsp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64
    ; [rsp+0]=out_arr, [rsp+8]=cur_cnt, [rsp+12]=max_cnt, [rsp+16]=abs_arr, [rsp+24]=abs_cnt_ptr
    ; [rsp+32]=sname_ptr, [rsp+40]=sname_len, [rsp+48]=projected_cnt
    mov r12d, edi
    mov [rsp + 0], rsi
    mov [rsp + 8], edx
    mov [rsp + 12], ecx
    mov [rsp + 16], r8
    mov [rsp + 24], r9
    mov qword [rsp + 32], 0
    mov qword [rsp + 40], 0
    mov dword [rsp + 48], 0

    mov edi, r12d
    call lay_find_enclosing_shadow_host
    mov r13d, eax
    test r13d, r13d
    js .fb

    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel str_name]
    mov ecx, 4
    lea r8, [rsp + 32]
    lea r9, [rsp + 40]
    call lay_get_attr
    test eax, eax
    jnz .scan_h
    mov qword [rsp + 32], 0
    mov qword [rsp + 40], 0

.scan_h:
    mov rax, [rbx + LCTX_NODES]
    movsxd rcx, r13d
    shl rcx, 7
    mov r15d, [rax + rcx + NODE_FIRST_CHILD]
.hl:
    test r15d, r15d
    js .chk_fb
    mov eax, [rsp + 8]
    cmp eax, [rsp + 12]
    jge .done
    mov edi, r15d
    mov rsi, [rsp + 32]
    mov rdx, [rsp + 40]
    call lay_slot_child_matches
    test eax, eax
    jz .hn
    inc dword [rsp + 48]
    ; Skip hidden / display:none elements
    mov rax, [rbx + LCTX_NODES]
    movsxd rcx, r15d
    shl rcx, 7
    lea r14, [rax + rcx]
    cmp dword [r14 + NODE_TYPE], NODE_ELEMENT
    jne .hadd
    mov edi, r15d
    call css_get_ext
    mov edi, r15d
    mov rsi, r14
    mov rdx, rax
    call lay_node_should_skip
    test eax, eax
    jnz .hn
.hadd:
    mov eax, [rsp + 8]
    mov rsi, [rsp + 0]
    mov [rsi + rax * 4], r15d
    inc dword [rsp + 8]
.hn:
    mov rax, [rbx + LCTX_NODES]
    movsxd rcx, r15d
    shl rcx, 7
    mov r15d, [rax + rcx + NODE_NEXT_SIBLING]
    jmp .hl

.chk_fb:
    cmp dword [rsp + 48], 0
    jg .done
.fb:
    mov edi, r12d
    mov rsi, [rsp + 0]
    mov edx, [rsp + 8]
    mov ecx, [rsp + 12]
    mov r8, [rsp + 16]
    mov r9, [rsp + 24]
    call lay_collect_flat
    mov [rsp + 8], eax
.done:
    mov eax, [rsp + 8]
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    ret

%ifidn __OUTPUT_FORMAT__, elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
