; include/abi.inc - Shared data structures, constants, and module ABI
; Assemblium - 100% Pure x86-64 Assembly Web Browser

%ifndef ABI_INC
%define ABI_INC

; ============================================================================
; Version & Limits
; ============================================================================
%define ASSEMBLIUM_DEFAULT_W    1280
%define ASSEMBLIUM_DEFAULT_H    800
%define CHROME_TAB_H            30
%define CHROME_TOP_H            44
%define CHROME_HEADER_H         (CHROME_TAB_H + CHROME_TOP_H)
%define CHROME_BOT_H            26
%define DEVTOOLS_H              276
%define MAX_TABS                8
%define NETLOG_MAX              64
%define NETLOG_ENTRY_SIZE       128

%define URL_MAX_LEN             1024
%define HOST_MAX_LEN            256
%define PATH_MAX_LEN            768
%define CTYPE_MAX_LEN           128
%define HISTORY_MAX             32

%define DOM_MAX_NODES           131072
%define DOM_MAX_ATTRS           131072
%define DOM_MAX_IMAGES          128
%define DOM_MAX_CSS_RULES       65536
%define DOM_ARENA_CAP           (8 * 1024 * 1024)   ; 8 MB virtual (demand-paged)

%define LAYOUT_MAX_ITEMS        32768
%define LAYOUT_MAX_HITS         4096

; ============================================================================
; Arena Allocator Struct (24 bytes)
; ============================================================================
%define ARENA_BASE              0       ; qword: mmap base pointer
%define ARENA_USED              8       ; qword: bytes allocated
%define ARENA_CAP               16      ; qword: capacity in bytes
%define ARENA_SIZE              24

; ============================================================================
; Url Struct (1088 bytes)
; ============================================================================
%define SCHEME_HTTP             1
%define SCHEME_HTTPS            2
%define SCHEME_FILE             3

%define URL_SCHEME              0       ; dword: SCHEME_*
%define URL_PORT                4       ; dword: host byte order (80, 443, ...)
%define URL_HOST_LEN            8       ; dword
%define URL_PATH_LEN            12      ; dword
%define URL_HOST                16      ; 256 bytes (NUL-terminated)
%define URL_PATH                272     ; 768 bytes (NUL-terminated, includes query)
%define URL_SIZE                1088

; ============================================================================
; HttpResponse Struct (1280 bytes)
; ============================================================================
%define HTTP_GET                0
%define HTTP_POST               1

%define RESP_STATUS             0       ; dword: HTTP status code (200, 404, ...)
%define RESP_USED_TLS           4       ; dword: 1 if HTTPS/TLS1.3, 0 otherwise
%define RESP_BODY_PTR           8       ; qword: mmap'd response body
%define RESP_BODY_LEN           16      ; qword: body length in bytes
%define RESP_BODY_CAP           24      ; qword: mmap allocation size
%define RESP_ELAPSED_US         32      ; qword: fetch duration in microseconds
%define RESP_FINAL_URL_LEN      40      ; dword
%define RESP_CTYPE_LEN          44      ; dword
%define RESP_FINAL_URL          48      ; 1024 bytes (NUL-terminated)
%define RESP_CTYPE              1072    ; 128 bytes (NUL-terminated)
%define RESP_USED_H2            1280    ; dword: 1 if HTTP/2, 0 if HTTP/1.1
%define RESP_CERT_VERIFIED      1284    ; dword: 1 if X.509 verified
%define RESP_DNS_US             1288    ; dword: DNS lookup microseconds
%define RESP_TLS_US             1292    ; dword: TLS+X.509 microseconds
%define RESP_RAW_WIRE_LEN       1296    ; qword: compressed bytes on wire
%define RESP_USED_H3            1304    ; dword: 1 if HTTP/3 (QUIC v1 over UDP)
%define RESP_USED_PQ            1308    ; dword: 1 if Post-Quantum X25519MLKEM768
%define RESP_USED_BR            1312    ; dword: 1 if Content-Encoding: br (Brotli)
%define RESP_FROM_CACHE         1316    ; dword: 1 if served from disk cache / ServiceWorker
%define RESP_SIZE               1344

; ============================================================================
; TlsConn Struct (320 bytes + internal buffers allocated on demand)
; ============================================================================
%define SHA256_CTX_SIZE         112     ; state[32] + bitlen[8] + buf[64] + buflen[4] + pad[4]

%define TLS_FD                  0       ; dword: TCP socket fd
%define TLS_STATE               4       ; dword: 0=init, 1=hs_keys, 2=app_keys, 3=closed
%define TLS_CLIENT_KEY          8       ; 32 bytes: active client ChaCha20 key
%define TLS_CLIENT_IV           40      ; 12 bytes: active client IV
%define TLS_SERVER_KEY          52      ; 32 bytes: active server ChaCha20 key
%define TLS_SERVER_IV           84      ; 12 bytes: active server IV
%define TLS_CLIENT_SEQ          96      ; qword: client record sequence number
%define TLS_SERVER_SEQ          104     ; qword: server record sequence number
%define TLS_HS_SECRET           112     ; 32 bytes: handshake_secret
%define TLS_MASTER_SECRET       144     ; 32 bytes: master_secret
%define TLS_C_HS_SECRET         176     ; 32 bytes: client_handshake_traffic_secret
%define TLS_S_HS_SECRET         208     ; 32 bytes: server_handshake_traffic_secret
%define TLS_TRANSCRIPT          240     ; 112 bytes: running SHA-256 transcript ctx
%define TLS_IO_BUF              352     ; qword: mmap'd 64KB scratch/plaintext buffer
%define TLS_PT_OFF              360     ; dword: unread plaintext offset in io_buf+32768
%define TLS_PT_LEN              364     ; dword: unread plaintext length
%define TLS_ALPN_PROTO          368     ; dword: 0=http/1.1, 1=h2
%define TLS_CERT_VERIFIED       372     ; dword: 1 if X.509 verified
%define TLS_INSECURE            376     ; dword: 1 to skip X.509 (--insecure)
%define TLS_HS_US               380     ; dword: TLS+X.509 handshake duration in us
%define TLS_USED_PQ             384     ; dword: 1 if X25519MLKEM768 negotiated
%define TLS_SIZE                448

; ============================================================================
; HTTP/2 Connection & Batch Request Structs
; ============================================================================
%define H2REQ_PATH_PTR          0       ; qword
%define H2REQ_PATH_LEN          8       ; dword
%define H2REQ_METHOD            12      ; dword (HTTP_GET / HTTP_POST)
%define H2REQ_BODY_PTR          16      ; qword
%define H2REQ_BODY_LEN          24      ; qword
%define H2REQ_RESP_PTR          32      ; qword (HttpResponse*)
%define H2REQ_STREAM_ID         40      ; dword
%define H2REQ_DONE              44      ; dword
%define H2REQ_SIZE              48

%define H2CONN_TLS_PTR          0       ; qword (TlsConn*)
%define H2CONN_NEXT_STREAM      8       ; dword (1, 3, 5, ...)
%define H2CONN_PEER_WIN         12      ; dword
%define H2CONN_LOCAL_WIN        16      ; dword
%define H2CONN_MAX_FRAME        20      ; dword (default 16384)
%define H2CONN_ACTIVE           24      ; dword (1 if initialized)
%define H2CONN_DYNTAB_PTR       32      ; qword (mmap'd HPACK dynamic table)
%define H2CONN_DYNTAB_LEN       40      ; dword
%define H2CONN_DYNTAB_CAP       44      ; dword
%define H2CONN_DYNTAB_CNT       48      ; dword
%define H2CONN_SIZE             64

; ============================================================================
; DOM Node Types & Tag IDs
; ============================================================================
%define NODE_ELEMENT            1
%define NODE_TEXT               2
%define NODE_DOCUMENT           3

%define TAG_NONE                0
%define TAG_HTML                1
%define TAG_HEAD                2
%define TAG_TITLE               3
%define TAG_STYLE               4
%define TAG_SCRIPT              5
%define TAG_BODY                6
%define TAG_H1                  7
%define TAG_H2                  8
%define TAG_H3                  9
%define TAG_H4                  10
%define TAG_H5                  11
%define TAG_H6                  12
%define TAG_P                   13
%define TAG_DIV                 14
%define TAG_SECTION             15
%define TAG_ARTICLE             16
%define TAG_MAIN                17
%define TAG_HEADER              18
%define TAG_NAV                 19
%define TAG_FOOTER              20
%define TAG_A                   21
%define TAG_UL                  22
%define TAG_OL                  23
%define TAG_LI                  24
%define TAG_PRE                 25
%define TAG_CODE                26
%define TAG_BLOCKQUOTE          27
%define TAG_B                   28      ; b, strong
%define TAG_I                   29      ; i, em
%define TAG_HR                  30
%define TAG_BR                  31
%define TAG_TABLE               32
%define TAG_TR                  33
%define TAG_TH                  34
%define TAG_TD                  35
%define TAG_IMG                 36
%define TAG_SPAN                37
%define TAG_FORM                38
%define TAG_INPUT               39
%define TAG_BUTTON              40
%define TAG_LABEL               41
%define TAG_CENTER              42
%define TAG_LINK                43
%define TAG_CANVAS              44
%define TAG_SVG                 45
%define TAG_VIDEO               46
%define TAG_OBJECT              47
%define TAG_DETAILS             48
%define TAG_SUMMARY             49
%define TAG_DIALOG              50
%define TAG_TEMPLATE            51
%define TAG_SELECT              52
%define TAG_TEXTAREA            53
%define TAG_PICTURE             54
%define TAG_SOURCE              55
%define TAG_UNKNOWN             56
%define TAG_AUDIO               57
%define TAG_SLOT                58
%define TAG_ASIDE               59
%define TAG_NOSCRIPT            60

; CSS Display & Alignment
%define DISPLAY_NONE            0
%define DISPLAY_BLOCK           1
%define DISPLAY_INLINE          2
%define DISPLAY_INLINE_BLOCK    3
%define DISPLAY_FLEX            4
%define DISPLAY_GRID            5
%define DISPLAY_TABLE           6
%define DISPLAY_TABLE_ROW       7
%define DISPLAY_TABLE_CELL      8
%define DISPLAY_INLINE_FLEX     9
%define DISPLAY_CONTENTS        10

; CSS Flexbox Constants
%define FLEX_DIR_ROW            0
%define FLEX_DIR_COL            1
%define FLEX_JUST_START         0
%define FLEX_JUST_CENTER        1
%define FLEX_JUST_END           2
%define FLEX_JUST_BETWEEN       3
%define FLEX_JUST_AROUND        4
%define FLEX_JUST_EVENLY        5
%define FLEX_ALIGN_START        0
%define FLEX_ALIGN_CENTER       1
%define FLEX_ALIGN_END          2
%define FLEX_ALIGN_STRETCH      3
%define FLEX_FLAG_WRAP          0x01

%define ALIGN_LEFT              0
%define ALIGN_CENTER            1
%define ALIGN_RIGHT             2

; Style flags
%define SFLAG_HAS_FG            0x01
%define SFLAG_HAS_BG            0x02
%define SFLAG_UNDERLINE         0x04
%define SFLAG_HAS_BORDER        0x08
%define SFLAG_MONO              0x10
%define SFLAG_UPPERCASE         0x20
%define SFLAG_STRIKE            0x40
%define SFLAG_CURRENT_COLOR     0x80

; Node flags (low byte = flags, byte+1 = CSS Grid cols, byte+2 = float/clear/pos/overflow, byte+3 = opacity 0=255)
%define NFLAG_HIDDEN            0x01
%define NFLAG_IMG_LOADED        0x02
%define NFLAG_HAS_CLICK         0x04
%define NFLAG_POS_FIXED         0x08
%define NFLAG_POS_STICKY        0x10
%define NFLAG_IS_SVG            0x20
%define NFLAG_BOX_BORDER        0x40
%define NFLAG_HAS_SHADOW        0x80
%define NFLAG_FLOAT_LEFT        0x00010000
%define NFLAG_FLOAT_RIGHT       0x00020000
%define NFLAG_CLEAR_BOTH        0x00040000
%define NFLAG_POS_ABS           0x00080000
%define NFLAG_POS_REL           0x00100000
%define NFLAG_OVERFLOW_HIDDEN   0x00200000
%define NFLAG_NOWRAP            0x00400000
%define NFLAG_SR_ONLY           0x00800000
%define NODE_GRID_COLS_OFF      (NODE_FLAGS + 1)
%define NODE_OPACITY_OFF        (NODE_FLAGS + 3)

; ============================================================================
; Extended Per-Node CSS Struct (CssExt, 320 bytes exact, shared by css.asm & layout.asm)
; ============================================================================
%define CE_WIDTH                0       ; dword (>0 = px, 0 = auto, <0 = -(pct*100))
%define CE_HEIGHT               4       ; dword (>0 = px, 0 = auto, <0 = -(pct*100))
%define CE_BORDER_W             8       ; dword (uniform border width legacy)
%define CE_Z_INDEX              12      ; dword (signed)
%define CE_SHADOW_X             16      ; dword (signed)
%define CE_SHADOW_Y             20      ; dword (signed)
%define CE_SHADOW_BLUR          24      ; dword
%define CE_SHADOW_COL           28      ; dword (ARGB)
%define CE_TX                   32      ; dword (signed px)
%define CE_TY                   36      ; dword (signed px)
%define CE_BEFORE_PTR           40      ; qword
%define CE_BEFORE_LEN           48      ; dword
%define CE_AFTER_LEN            52      ; dword
%define CE_AFTER_PTR            56      ; qword
%define CE_TOP                  64      ; dword (signed px)
%define CE_LEFT                 68      ; dword (signed px)
%define CE_RIGHT                72      ; dword (signed px)
%define CE_BOTTOM               76      ; dword (signed px)
%define CE_POS_MASK             80      ; dword (CEPM_* flags)
%define CE_MIN_W                84      ; dword (px)
%define CE_MAX_W                88      ; dword (px, 0=none)
%define CE_MIN_H                92      ; dword (px)
%define CE_MAX_H                96      ; dword (px, 0=none)
%define CE_FONT_SIZE            100     ; dword (px, default 16, inherited)
%define CE_LINE_HEIGHT          104     ; dword (px, 0=auto, inherited)
%define CE_BT_W                 108     ; dword (border-top-width px)
%define CE_BR_W                 112     ; dword (border-right-width px)
%define CE_BB_W                 116     ; dword (border-bottom-width px)
%define CE_BL_W                 120     ; dword (border-left-width px)
%define CE_BT_COL               124     ; dword (border-top-color ARGB)
%define CE_BR_COL               128     ; dword (border-right-color ARGB)
%define CE_BB_COL               132     ; dword (border-bottom-color ARGB)
%define CE_BL_COL               136     ; dword (border-left-color ARGB)
%define CE_BDR_STYLE_MASK       140     ; dword (bits 0..3=T/R/B/L solid, 4..7=style set, 8..11=col set)
%define CE_BG_URL_PTR           144     ; qword (url(...) string)
%define CE_BG_URL_LEN           152     ; dword
%define CE_BG_POS_X             156     ; dword (signed px)
%define CE_BG_POS_Y             160     ; dword (signed px)
%define CE_BEF_BT_W             164     ; dword
%define CE_BEF_BR_W             168     ; dword
%define CE_BEF_BB_W             172     ; dword
%define CE_BEF_BL_W             176     ; dword
%define CE_BEF_BT_COL           180     ; dword
%define CE_BEF_BR_COL           184     ; dword
%define CE_BEF_BB_COL           188     ; dword
%define CE_BEF_BL_COL           192     ; dword
%define CE_BEF_BG               196     ; dword
%define CE_BEF_H                200     ; dword
%define CE_AFT_BT_W             204     ; dword
%define CE_AFT_BR_W             208     ; dword
%define CE_AFT_BB_W             212     ; dword
%define CE_AFT_BL_W             216     ; dword
%define CE_AFT_BT_COL           220     ; dword
%define CE_AFT_BR_COL           224     ; dword
%define CE_AFT_BB_COL           228     ; dword
%define CE_AFT_BL_COL           232     ; dword
%define CE_AFT_BG               236     ; dword
%define CE_AFT_H                240     ; dword
; Phase 7 (v0.7.0) CSS4 Extensions (244..319)
%define CE_FLEX_BASIS           244     ; dword (>0 = px, 0 = auto, <0 = -(pct*100))
%define CE_FLEX_SHRINK          248     ; byte  (0=no-shrink, 1..15=shrink, 0xFF=default(1))
%define CE_ORDER                249     ; sbyte (flex order -128..127)
%define CE_ALIGN_SELF           250     ; byte  (0=auto, 1=start, 2=center, 3=end, 4=stretch)
%define CE_EXTRA_FLAGS          251     ; byte  (CEEF_* flags)
%define CE_GRAD_COL1            252     ; dword (ARGB)
%define CE_GRAD_COL2            256     ; dword (ARGB)
%define CE_GRAD_ANGLE           260     ; dword (degrees 0..359, default 180)
%define CE_TX_PCT               264     ; dword (signed %, e.g. -50 for translateX(-50%))
%define CE_TY_PCT               268     ; dword (signed %, e.g. -50 for translateY(-50%))
%define CE_GRID_COL_SPAN        272     ; dword (0/1=1 col, N=span N)
%define CE_GRID_ROW_SPAN        276     ; dword (0/1=1 row, N=span N)
%define CE_COL_GAP              280     ; dword (px)
%define CE_ROW_GAP              284     ; dword (px)
%define CE_SCALE_X              288     ; dword (fixed-point 1000=1.0, 0=1.0)
%define CE_SCALE_Y              292     ; dword (fixed-point 1000=1.0, 0=1.0)
%define CE_TEXT_DEC             296     ; dword (bit0=none, bit1=underline, bit2=strike, bit3=upper, bit4=lower, bit5=cap)
%define CE_LETTER_SP            300     ; dword (signed px)
%define CE_FONT_WEIGHT          304     ; dword (100..900, 0=inherit/default 400)
%define CE_SHADOW_SPREAD        308     ; dword (signed px)
%define CE_GRID_MIN_PX          312     ; dword (px for repeat(auto-fit/fill, minmax(Xpx, 1fr)))
%define CE_GRID_COL0_PX         316     ; dword (fixed px width of column 0 in mixed tracks e.g. 15.5rem 1fr)
%define CE_MASK_URL_PTR         320     ; qword (CSS mask-image / -webkit-mask-image url(...) string)
%define CE_MASK_URL_LEN         328     ; dword (length of mask URL string)
%define CE_MASK_IMG_IDX         332     ; dword (0=unloaded, img_idx+1=loaded ImageAsset slot)
%define CE_BEF_FLAGS            336     ; dword (CEPF_* pseudo-element flags for ::before)
%define CE_BEF_OFF_Y            340     ; dword (signed px vertical offset for ::before)
%define CE_AFT_FLAGS            344     ; dword (CEPF_* pseudo-element flags for ::after)
%define CE_AFT_OFF_Y            348     ; dword (signed px vertical offset for ::after)
%define CE_CLIP_INSET_Y         352     ; dword (clip-path: inset(Ypx ...) top/bottom clip inset)
%define CE_BG_SIZE_W            356     ; dword (>0 = explicit px, <0 = -(inset_px from 100%))
%define CE_ASPECT               360     ; dword (aspect-ratio as height/width * 4096, 0 = auto)
%define CE_SIZE                 368

; Pseudo-element box flags (CE_BEF_FLAGS / CE_AFT_FLAGS)
%define CEPF_ABS                0x01
%define CEPF_TOP                0x02
%define CEPF_BOT                0x04
%define CEPF_INLINE             0x08
%define CEPF_ROTATED            0x10
%define CEPF_HAS_CONTENT        0x20

; CE_EXTRA_FLAGS bits
%define CEEF_ML_AUTO            0x01
%define CEEF_MR_AUTO            0x02
%define CEEF_NOWRAP             0x04
%define CEEF_SR_ONLY            0x08
%define CEEF_ELLIPSIS           0x10
%define CEEF_GRAD_LINEAR        0x20
%define CEEF_GRAD_RADIAL        0x40
%define CEEF_HAS_TX_PCT         0x80

; ============================================================================
; DomNode Struct (128 bytes exact, shift by 7)
; ============================================================================
%define NODE_TYPE               0       ; dword
%define NODE_TAG_ID             4       ; dword
%define NODE_PARENT             8       ; dword (-1 if root)
%define NODE_FIRST_CHILD        12      ; dword (-1 if none)
%define NODE_LAST_CHILD         16      ; dword (-1 if none)
%define NODE_NEXT_SIBLING       20      ; dword (-1 if none)
%define NODE_TEXT_PTR           24      ; qword (text content or unknown tag name)
%define NODE_TEXT_LEN           32      ; dword
%define NODE_FLAGS              36      ; dword
%define NODE_FIRST_ATTR         40      ; dword (-1 if none)
%define NODE_STYLE_FLEX_DIR     44      ; byte (FLEX_DIR_*)
%define NODE_STYLE_FLEX_JUST    45      ; byte (FLEX_JUST_*)
%define NODE_STYLE_FLEX_ALIGN   46      ; byte (FLEX_ALIGN_*)
%define NODE_STYLE_FLEX_GROW    47      ; byte (low nibble=grow 0..15, bit7=wrap)
; Embedded Computed CSS Style (48..99)
%define NODE_STYLE_FG           48      ; dword (0xAARRGGBB)
%define NODE_STYLE_BG           52      ; dword (0xAARRGGBB)
%define NODE_STYLE_DISPLAY      56      ; byte
%define NODE_STYLE_WEIGHT       57      ; byte (0=normal, 1=bold)
%define NODE_STYLE_ITALIC       58      ; byte (0=normal, 1=italic)
%define NODE_STYLE_ALIGN        59      ; byte (ALIGN_*)
%define NODE_STYLE_SCALE        60      ; byte (1=normal, 2=2x)
%define NODE_STYLE_FLAGS        61      ; byte (SFLAG_*)
%define NODE_STYLE_RADIUS       62      ; byte (border-radius px, 0..64)
%define NODE_STYLE_FLEX_GAP     63      ; byte (flex gap px, 0..255)
%define NODE_STYLE_BORDER_COL   64      ; dword
%define NODE_STYLE_M_TOP        68      ; dword
%define NODE_STYLE_M_BOT        72      ; dword
%define NODE_STYLE_M_LEFT       76      ; dword
%define NODE_STYLE_M_RIGHT      80      ; dword
%define NODE_STYLE_P_TOP        84      ; dword
%define NODE_STYLE_P_BOT        88      ; dword
%define NODE_STYLE_P_LEFT       92      ; dword
%define NODE_STYLE_P_RIGHT      96      ; dword
; Interactive / Image / JS fields (100..127)
%define NODE_IMG_INDEX          100     ; dword (-1 if none)
%define NODE_JS_CLICK_FN        104     ; dword (callback fn index or -1)
%define NODE_INPUT_BUF          108     ; qword (256-byte editable buffer in arena)
%define NODE_INPUT_LEN          116     ; dword
%define NODE_JS_CLICK_SRC       120     ; qword (optional JS callback source ptr)
%define NODE_SIZE               128

; ============================================================================
; DomAttr Struct (32 bytes exact, shift by 5)
; ============================================================================
%define ATTR_NAME_PTR           0       ; qword
%define ATTR_NAME_LEN           8       ; dword
%define ATTR_NEXT               12      ; dword (-1 if none)
%define ATTR_VAL_PTR            16      ; qword
%define ATTR_VAL_LEN            24      ; dword
%define ATTR_PAD                28      ; dword
%define ATTR_SIZE               32

; ============================================================================
; ImageAsset Struct (48 bytes)
; ============================================================================
%define IMG_PIXELS              0       ; qword: mmap'd BGRA pixels
%define IMG_ALLOC_SIZE          8       ; qword: mmap allocation size
%define IMG_WIDTH               16      ; dword
%define IMG_HEIGHT              20      ; dword
%define IMG_SRC_PTR             24      ; qword: src url string
%define IMG_SRC_LEN             32      ; dword
%define IMG_VALID               36      ; dword: 1 if decoded ok
%define IMG_SIZE                48

; ============================================================================
; DomDoc Struct (256 bytes)
; ============================================================================
%define DOC_ARENA               0       ; Arena (24 bytes: 0..23)
%define DOC_NODES_PTR           24      ; qword
%define DOC_NODE_COUNT          32      ; dword
%define DOC_NODE_CAP            36      ; dword
%define DOC_ATTRS_PTR           40      ; qword
%define DOC_ATTR_COUNT          48      ; dword
%define DOC_ATTR_CAP            52      ; dword
%define DOC_TITLE_PTR           56      ; qword
%define DOC_TITLE_LEN           64      ; dword
%define DOC_BODY_NODE           68      ; dword
%define DOC_IMAGES_PTR          72      ; qword
%define DOC_IMAGE_COUNT         80      ; dword
%define DOC_IMAGE_CAP           84      ; dword
%define DOC_CSS_RULES_PTR       88      ; qword
%define DOC_CSS_RULE_COUNT      96      ; dword
%define DOC_CSS_RULE_CAP        100     ; dword
%define DOC_JS_VM_PTR           104     ; qword
%define DOC_BASE_URL_PTR        112     ; qword
%define DOC_RAW_HTML_PTR        120     ; qword
%define DOC_RAW_HTML_LEN        128     ; dword
%define DOC_DIRTY               132     ; dword (1 if JS mutated DOM/style)
%define DOC_SHADOW_MAP_PTR      136     ; qword (int32[DOM_MAX_NODES] host -> shadow_root, -1=none)
%define DOC_SHADOW_HOST_PTR     144     ; qword (int32[DOM_MAX_NODES] shadow_root -> host, -1=none)
%define DOC_SIZE                256

; ============================================================================
; Framebuffer Struct (32 bytes)
; ============================================================================
%define FB_PIXELS               0       ; qword: 32-bit BGRA buffer
%define FB_ALLOC_SIZE           8       ; qword: mmap byte size
%define FB_WIDTH                16      ; dword
%define FB_HEIGHT               20      ; dword
%define FB_STRIDE               24      ; dword: width * 4
%define FB_SIZE                 32

; ============================================================================
; Layout & HitRegion Structs
; ============================================================================
; LayoutItem (64 bytes each): pre-laid-out paint commands in doc coordinates
%define LITEM_KIND              0       ; dword: 1=RECT, 2=TEXT, 3=IMAGE, 4=HLINE, 5=INPUT, 6=BUTTON, 7=RECT_OUTLINE
%define LITEM_X                 4       ; dword (int32)
%define LITEM_Y                 8       ; dword (int32)
%define LITEM_W                 12      ; dword (int32)
%define LITEM_H                 16      ; dword (int32)
%define LITEM_FG                20      ; dword (0xAARRGGBB)
%define LITEM_BG                24      ; dword (0xAARRGGBB)
%define LITEM_PTR               32      ; qword (text ptr, or ImageAsset index in low 32)
%define LITEM_LEN               40      ; dword (text len or img index)
%define LITEM_FLAGS             44      ; dword (bit0=bold, bit1=underline, bit2=scale2, bit3=rounded, bit4=focused)
%define LITEM_NODE_IDX          48      ; dword (associated DomNode index)
%define LITEM_SIZE              64

%define LKIND_RECT              1
%define LKIND_TEXT              2
%define LKIND_IMAGE             3
%define LKIND_HLINE             4
%define LKIND_INPUT             5
%define LKIND_BUTTON            6
%define LKIND_RECT_OUTLINE      7
%define LKIND_CANVAS            8

; HitRegion (32 bytes each): clickable/focusable regions in doc coordinates
%define HIT_KIND                0       ; dword: 1=LINK, 2=INPUT, 3=BUTTON, 4=CHROME_BACK, 5=CHROME_FWD, 6=CHROME_URL
%define HIT_X                   4       ; dword
%define HIT_Y                   8       ; dword
%define HIT_W                   12      ; dword
%define HIT_H                   16      ; dword
%define HIT_NODE_IDX            20      ; dword
%define HIT_SIZE                32

%define HKIND_NONE              0
%define HKIND_LINK              1
%define HKIND_INPUT             2
%define HKIND_BUTTON            3
%define HKIND_CHROME_BACK       4
%define HKIND_CHROME_FWD        5
%define HKIND_CHROME_URL        6
%define HKIND_CHROME_DEVTOOLS   7
%define HKIND_CHROME_TAB        8
%define HKIND_CHROME_TAB_CLOSE  9
%define HKIND_CHROME_TAB_NEW    10
%define HKIND_CHROME_EXT        11
%define HKIND_CHROME_PICKER     12
%define HKIND_VIDEO_PLAY        13
%define HKIND_VIDEO_SEEK        14
%define HKIND_VIDEO_MUTE        15
%define HKIND_PDF_PREV          16
%define HKIND_PDF_NEXT          17
%define HKIND_PDF_ZOUT          18
%define HKIND_PDF_ZIN           19

; LITEM_FLAGS bits
%define LFLAG_BOLD              0x01
%define LFLAG_UNDERLINE         0x02
%define LFLAG_SCALE2            0x04
%define LFLAG_ROUNDED           0x08
%define LFLAG_FOCUSED           0x10
%define LFLAG_MONO              0x20

; LayoutState Struct (48 bytes)
%define LAY_ITEMS_PTR           0       ; qword
%define LAY_ITEM_COUNT          8       ; dword
%define LAY_ITEM_CAP            12      ; dword
%define LAY_HITS_PTR            16      ; qword
%define LAY_HIT_COUNT           24      ; dword
%define LAY_HIT_CAP             28      ; dword
%define LAY_CONTENT_H           32      ; dword: total document height in px
%define LAY_VIEWPORT_W          36      ; dword
%define LAY_VIEWPORT_H          40      ; dword
%define LAY_SIZE                48

; ============================================================================
; X11 Client State & Event Structs
; ============================================================================
%define X11_FD                  0       ; dword
%define X11_ROOT_WIN            4       ; dword
%define X11_WIN_ID              8       ; dword
%define X11_GC_ID               12      ; dword
%define X11_RES_BASE            16      ; dword
%define X11_RES_MASK            20      ; dword
%define X11_MAX_REQ_LEN         24      ; dword (in 4-byte units)
%define X11_ROOT_DEPTH          28      ; dword
%define X11_ROOT_VISUAL         32      ; dword
%define X11_WM_PROTOCOLS        36      ; dword (atom)
%define X11_WM_DELETE_WIN       40      ; dword (atom)
%define X11_WIDTH               44      ; dword
%define X11_HEIGHT              48      ; dword
%define X11_MIN_KEYCODE         52      ; dword
%define X11_MAX_KEYCODE         56      ; dword
%define X11_KEYSYMS_PER_CODE    60      ; dword
%define X11_KEYMAP_PTR          64      ; qword (mmap'd keysym table)
%define X11_KEYMAP_SIZE         72      ; qword
%define X11_SIZE                96

; Normalized UI Event (32 bytes)
%define EV_TYPE                 0       ; dword
%define EV_X                    4       ; dword
%define EV_Y                    8       ; dword
%define EV_KEY                  12      ; dword (ASCII or special UIKEY_*)
%define EV_MODS                 16      ; dword (bit0=Shift, bit1=Ctrl, bit2=Alt)
%define EV_BUTTON               20      ; dword (1=left, 4=wheel_up, 5=wheel_down)
%define EV_W                    24      ; dword (for resize)
%define EV_H                    28      ; dword (for resize)
%define EV_SIZE                 32

%define EV_NONE                 0
%define EV_EXPOSE               1
%define EV_RESIZE               2
%define EV_KEYPRESS             3
%define EV_MOUSE_DOWN           4
%define EV_MOUSE_MOVE           5
%define EV_CLOSE                6

%define MOD_SHIFT               1
%define MOD_CTRL                2
%define MOD_ALT                 4

%define UIKEY_BACKSPACE         0x101
%define UIKEY_ENTER             0x102
%define UIKEY_ESCAPE            0x103
%define UIKEY_TAB               0x104
%define UIKEY_UP                0x105
%define UIKEY_DOWN              0x106
%define UIKEY_LEFT              0x107
%define UIKEY_RIGHT             0x108
%define UIKEY_PGUP              0x109
%define UIKEY_PGDN              0x10A
%define UIKEY_HOME              0x10B
%define UIKEY_END               0x10C
%define UIKEY_DELETE            0x10D
%define UIKEY_F12               0x10E

; ============================================================================
; Network Log Entry Struct (128 bytes each, stored in BS_NETLOG_PTR)
; ============================================================================
%define NLOG_STATUS             0       ; dword
%define NLOG_USED_H2            4       ; dword (0=h1.1, 1=h2, 2=file, 3=h3)
%define NLOG_PROTO              4       ; alias for NLOG_USED_H2
%define NLOG_CERT_OK            8       ; dword (bit0=X.509 verified, bit1=PQ X25519MLKEM768)
%define NLOG_DNS_US             12      ; dword
%define NLOG_TLS_US             16      ; dword
%define NLOG_TOTAL_US           20      ; dword
%define NLOG_WIRE_BYTES         24      ; dword
%define NLOG_BODY_BYTES         28      ; dword
%define NLOG_URL_LEN            32      ; dword
%define NLOG_URL                36      ; 92 bytes (NUL-terminated)

; DevTools sub-tabs
%define DTAB_ELEMENTS           0
%define DTAB_NETWORK            1
%define DTAB_CONSOLE            2
%define DTAB_JIT                3
%define DTAB_SYS                4
%define DTAB_PERF               5

; ============================================================================
; Canvas 2D Struct (64 bytes, managed by src/render/canvas.asm)
; ============================================================================
%define MAX_CANVASES            8
%define CANVAS_PIXELS           0       ; qword: mmap'd 32-bit BGRA pixels
%define CANVAS_ALLOC_SIZE       8       ; qword
%define CANVAS_WIDTH            16      ; dword
%define CANVAS_HEIGHT           20      ; dword
%define CANVAS_FILL_COL         24      ; dword (0xAARRGGBB)
%define CANVAS_NODE_IDX         28      ; dword
%define CANVAS_DIRTY            32      ; dword
%define CANVAS_SIZE             64

; ============================================================================
; JIT Function Inspection Struct (64 bytes, returned by js_jit_get_entry)
; ============================================================================
%define JITINFO_NAME_PTR        0       ; qword
%define JITINFO_NAME_LEN        8       ; dword
%define JITINFO_CODE_SIZE       12      ; dword
%define JITINFO_CODE_PTR        16      ; qword
%define JITINFO_CALL_COUNT      24      ; qword
%define JITINFO_LAST_US         32      ; qword
%define JITINFO_PROT_FLAGS      40      ; dword (PROT_RX = 5)
%define JITINFO_KIND            44      ; dword (0=[JS JIT], 1=[WASM JIT])
%define JITINFO_INTERP_US       48      ; qword (optional interpreter reference us)
%define JITINFO_SIZE            64

%define JITKIND_JS              0
%define JITKIND_WASM            1
%define JITKIND_WGSL            2

; ============================================================================
; CDP Server State Struct (64 bytes)
; ============================================================================
%define CDP_LISTEN_FD           0       ; dword (-1 if inactive)
%define CDP_CLIENT_FD           4       ; dword (-1 if none)
%define CDP_PORT                8       ; dword
%define CDP_IS_WS               12      ; dword (1 if upgraded to WebSocket)
%define CDP_IO_BUF              16      ; qword (mmap'd 256 KB buffer)
%define CDP_IO_CAP              24      ; qword
%define CDP_SIZE                64

; ============================================================================
; BrowserState Struct (Master Application State)
; ============================================================================
%define BS_DOC                  0       ; DomDoc (256 bytes: 0..255)
%define BS_FB                   256     ; Framebuffer (32 bytes: 256..287)
%define BS_LAYOUT               288     ; LayoutState (48 bytes: 288..335)
%define BS_X11                  336     ; X11State (96 bytes: 336..431)
%define BS_CDP                  432     ; CdpState (64 bytes: 432..495)
%define BS_CUR_URL              496     ; Url (1088 bytes: 496..1583)

%define BS_SCROLL_Y             1584    ; dword
%define BS_FOCUSED_NODE         1588    ; dword (-1 if none)
%define BS_URL_FOCUSED          1592    ; dword (1 if URL bar has keyboard focus)
%define BS_URL_LEN              1596    ; dword (editable URL bar string len)
%define BS_HOVER_NODE           1600    ; dword (-1 if none)
%define BS_NEEDS_REPAINT        1604    ; dword
%define BS_USED_TLS             1608    ; dword (1 if last page loaded via TLS 1.3)
%define BS_HTTP_STATUS          1612    ; dword
%define BS_BOOT_START_US        1616    ; qword
%define BS_BOOT_US              1624    ; qword (cold boot elapsed us)
%define BS_LOAD_US              1632    ; qword (last page load elapsed us)
%define BS_ELF_SIZE             1640    ; qword (binary size in bytes)
%define BS_RSS_KB               1648    ; qword (current VmRSS in KB)
%define BS_HIST_POS             1656    ; dword (current history index, -1 if empty)
%define BS_HIST_COUNT           1660    ; dword (total valid history entries)
%define BS_HIST_BUF             1664    ; qword (mmap'd HISTORY_MAX * URL_MAX_LEN)
%define BS_URL_BUF              1672    ; 1024 bytes: editable URL bar text (1672..2695)
%define BS_HOVER_URL            2696    ; 512 bytes: hovered link URL for status bar (2696..3207)
%define BS_HOVER_URL_LEN        3208    ; dword
%define BS_STATUS_MSG           3212    ; 256 bytes: transient status/error message (3212..3467)
%define BS_STATUS_MSG_LEN       3468    ; dword
%define BS_HEADLESS             3472    ; dword
%define BS_DRAW_CHROME          3476    ; dword
; Phase 2 Extensions (3480..4095)
%define BS_USED_H2              3480    ; dword (1 if last load used HTTP/2)
%define BS_CERT_VERIFIED        3484    ; dword (1 if X.509 verified)
%define BS_JIT_USED             3488    ; dword (1 if x86-64 JIT compiled/ran a fn)
%define BS_DEVTOOLS_OPEN        3492    ; dword (1 if F12 drawer open)
%define BS_DEVTOOLS_TAB         3496    ; dword (DTAB_ELEMENTS / NETWORK / CONSOLE)
%define BS_DEVTOOLS_SCROLL      3500    ; dword (scroll offset inside DevTools pane)
%define BS_CONSOLE_FOCUSED      3504    ; dword (1 if DevTools console input focused)
%define BS_CONSOLE_IN_LEN       3508    ; dword
%define BS_NETLOG_PTR           3512    ; qword (mmap'd NETLOG_MAX * NETLOG_ENTRY_SIZE)
%define BS_NETLOG_COUNT         3520    ; dword
%define BS_CONSOLE_LOG_PTR      3524    ; qword (mmap'd 16KB console history buffer)
%define BS_CONSOLE_LOG_LEN      3532    ; dword
%define BS_TAB_COUNT            3536    ; dword (1..MAX_TABS)
%define BS_ACTIVE_TAB           3540    ; dword (0..TAB_COUNT-1)
%define BS_TABS_PTR             3544    ; qword (pointer to TabInfo array in main.asm)
%define BS_CONSOLE_IN           3552    ; 256 bytes: DevTools console input line (3552..3807)
; Phase 4 Extensions (3808..4095)
%define BS_USED_H3              3808    ; dword (1 if last load used HTTP/3 QUIC v1)
%define BS_SANDBOX_ACTIVE       3812    ; dword (1 if seccomp-bpf sandbox installed)
%define BS_TTF_ACTIVE           3816    ; dword (1 if TrueType .ttf font loaded)
%define BS_FIND_OPEN            3820    ; dword (1 if Ctrl+F Find Bar open)
%define BS_FIND_LEN             3824    ; dword (length of Ctrl+F query)
%define BS_FIND_MATCH_IDX       3828    ; dword (0-based active match index)
%define BS_FIND_MATCH_CNT       3832    ; dword (total matches on current page)
%define BS_PREFER_H3            3836    ; dword (1 to prefer HTTP/3 QUIC v1)
%define BS_FIND_BUF             3840    ; 128 bytes: Ctrl+F query string (3840..3967)
%define BS_THREAD_COUNT         3968    ; dword (active clone+futex worker count)
; Phase 5 Extensions (3972..4095)
%define BS_USED_PQ              3972    ; dword (1 if PQ X25519MLKEM768 negotiated)
%define BS_ISOLATION_ACTIVE     3976    ; dword (1 if multi-process site isolation active)
%define BS_RENDERER_PID         3980    ; dword (active tab isolated renderer PID)
%define BS_RENDERER_CRASHED     3984    ; dword (1 if active tab renderer crashed)
%define BS_LANDLOCK_ACTIVE      3988    ; dword (1 if Landlock LSM active)
%define BS_DISPLAY_BACKEND      3992    ; dword (0=X11, 1=Wayland)
%define BS_MEMFD_BYTES          4000    ; qword (zero-copy memfd shared framebuffer bytes)
; Phase 6 (v0.6.0) Extensions (4008..4039)
%define BS_USED_BR              4008    ; dword (1 if last load used Brotli br)
%define BS_FROM_CACHE           4012    ; dword (1 if served from disk cache / SW)
%define BS_ALSA_ACTIVE          4016    ; dword (1 if raw Linux ALSA PCM active)
%define BS_DATA_DIR_PTR         4024    ; qword (--data-dir path)
%define BS_WAD_PATH_PTR         4032    ; qword (--wad path for DOOM1.WAD / freedoom1.wad)
; Phase 8 (v0.8.0) Extensions (4040..4607)
%define BS_EXT_LOADED           4040    ; dword (count of loaded MV3 extensions)
%define BS_EXT_BLOCKED          4044    ; dword (count of MV3 DNR blocked requests)
%define BS_PICKER_ACTIVE        4048    ; dword (1 if Ctrl+Shift+C box-model picker active)
%define BS_PICKER_NODE          4052    ; dword (hovered node index, -1 if none)
%define BS_SELECTED_NODE        4056    ; dword (selected node index in Elements/Styles, -1 if none)
%define BS_STYLE_EDIT_FOCUSED   4060    ; dword (1 if live CSS editor focused)
%define BS_STYLE_EDIT_LEN       4064    ; dword
%define BS_PDF_MODE             4068    ; dword (1 if native PDF viewer active in current tab)
; Per-stage Perf Flamegraph timings (microseconds, 10 dwords: 4072..4111)
%define BS_PERF_DNS_US          4072    ; dword
%define BS_PERF_TLS_US          4076    ; dword
%define BS_PERF_HTTP_US         4080    ; dword
%define BS_PERF_DECOMP_US       4084    ; dword
%define BS_PERF_HTML_US         4088    ; dword
%define BS_PERF_CSS_US          4092    ; dword
%define BS_PERF_LAYOUT_US       4096    ; dword
%define BS_PERF_JS_US           4100    ; dword
%define BS_PERF_JIT_US          4104    ; dword
%define BS_PERF_PAINT_US        4108    ; dword
; Interactive JS/WASM Debugger state (4112..4127)
%define BS_DBG_PAUSED           4112    ; dword
%define BS_DBG_LINE             4116    ; dword
%define BS_DBG_BP_LINE          4120    ; dword
%define BS_DBG_STEP_COUNT       4124    ; dword
%define BS_STYLE_EDIT_BUF       4128    ; 256 bytes: live CSS declaration edit line (4128..4383)
%define BS_MOUSE_X              4384    ; dword (last mouse X in window coords)
%define BS_MOUSE_Y              4388    ; dword (last mouse Y in window coords)
; Phase 10 (v0.10.0) Agent, Scraping & Sandbox Extensions (4392..4607)
%define BS_BLOCK_FLAGS          4392    ; dword (BS_BLOCK_* bitmask)
%define BS_MAIN_ONLY            4396    ; dword (1 for --main-only Readability mode)
%define BS_SOM_ACTIVE           4400    ; dword (1 to paint Set-of-Mark badges)
%define BS_NO_SANDBOX           4404    ; dword (1 for --no-sandbox explicit opt-out)
%define BS_WAIT_IDLE_MS         4408    ; dword (--wait-network-idle ms)
%define BS_TIMEOUT_MS           4412    ; dword (--timeout ms, 0=default)
%define BS_SELECT_PTR           4416    ; qword (--select CSS selector cstr)
%define BS_WAIT_SEL_PTR         4424    ; qword (--wait-for CSS selector cstr)
%define BS_A11Y_PTR             4432    ; qword (optional A11y state ptr)
%define BS_SIZE                 4608

%define BS_BLOCK_IMG            0x01
%define BS_BLOCK_FONT           0x02
%define BS_BLOCK_MEDIA          0x04
%define BS_BLOCK_CSS            0x08
%define BS_BLOCK_ALL            0x0F

; Per-Tab Snapshot Struct (stored in main.asm, 1536 bytes per tab)
%define TAB_ACTIVE              0       ; dword (1 if slot used)
%define TAB_SCROLL_Y            4       ; dword
%define TAB_USED_TLS            8       ; dword
%define TAB_USED_H2             12      ; dword
%define TAB_CERT_VERIFIED       16      ; dword
%define TAB_HTTP_STATUS         20      ; dword
%define TAB_LOAD_US             24      ; qword
%define TAB_HIST_POS            32      ; dword
%define TAB_HIST_COUNT          36      ; dword
%define TAB_HIST_BUF            40      ; qword
%define TAB_NETLOG_PTR          48      ; qword
%define TAB_NETLOG_COUNT        56      ; dword
%define TAB_URL_LEN             60      ; dword
%define TAB_TITLE_LEN           64      ; dword
%define TAB_TITLE               68      ; 124 bytes (NUL-terminated)
%define TAB_URL                 192     ; 1024 bytes (NUL-terminated)
%define TAB_DOC                 1216    ; DomDoc (256 bytes: 1216..1471)
%define TAB_USED_H3             1472    ; dword
%define TAB_USED_PQ             1476    ; dword
%define TAB_RENDERER_PID        1480    ; dword
%define TAB_CRASHED             1484    ; dword
%define TAB_SIZE                1536

%endif
